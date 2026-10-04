// ixmnn_jni.cpp — JNI Bridge for Alibaba MNN LLM (Qwen) and Embeddings (GTE).

#include <jni.h>
#include <android/log.h>

#include <sstream>
#include <streambuf>
#include <string>
#include <vector>

#include <algorithm>
#include <cmath>
#include <cstdlib>
#include <mutex>
#include <atomic>
#include <memory>
#include <new>
#include <limits>
#include <type_traits>
#include <unordered_map>
#include <map>
#include <set>
#include <functional>
#include <cctype>

#include <MNN/expr/Expr.hpp>
#include <MNN/expr/ExprCreator.hpp>
#include <MNN/MNNDefine.h>
#include <llm/llm.hpp>

#include "q6/q6.hpp"
#include "ffbrain/ffbrain.hpp"

#if IXMNN_MNN_TRAIN_LINKED
#include "learning/temporal_job.hpp"
#endif

#define LOGI(...) __android_log_print(ANDROID_LOG_INFO, "IxMnnNative", __VA_ARGS__)
#define LOGE(...) __android_log_print(ANDROID_LOG_ERROR, "IxMnnNative", __VA_ARGS__)

using MNN::Transformer::Embedding;
using MNN::Transformer::Llm;

namespace {

std::string toStd(JNIEnv* env, jstring s) {
    if (s == nullptr) return {};
    const char* raw = env->GetStringUTFChars(s, nullptr);
    std::string out(raw ? raw : "");
    if (raw) env->ReleaseStringUTFChars(s, raw);
    return out;
}

std::string stripThink(const std::string& s) {
    const std::string open = "<think>", close = "</think>";
    auto b = s.find(open);
    auto e = s.find(close);
    std::string out;
    if (e == std::string::npos) {
        if (b == std::string::npos) return s;
        out = s.substr(0, b);
    } else if (b == std::string::npos || b > e) {
        out = s.substr(e + close.size());
    } else {
        out = s.substr(0, b) + s.substr(e + close.size());
    }
    auto first = out.find_first_not_of(" \t\r\n");
    if (first == std::string::npos) return {};
    auto last = out.find_last_not_of(" \t\r\n");
    return out.substr(first, last - first + 1);
}

class TokenStream : public std::streambuf {
public:
    using Callback = void (*)(const char*, size_t, void*);
    TokenStream(Callback cb, void* user) : cb_(cb), user_(user) {}

    const std::string& text() const { return full_; }

    void finish() {
        if (!hold_.empty()) {
            if (cb_) cb_(hold_.data(), hold_.size(), user_);
            full_.append(hold_);
            hold_.clear();
        }
    }

protected:
    int_type overflow(int_type ch) override {
        if (ch != traits_type::eof()) {
            char c = static_cast<char>(ch);
            xsputn(&c, 1);
        }
        return ch;
    }

    std::streamsize xsputn(const char* s, std::streamsize count) override {
        if (count <= 0) return 0;
        hold_.append(s, static_cast<size_t>(count));
        _drain(false);
        return count;
    }

private:
    void _drain(bool flushAll) {
        while (!hold_.empty()) {
            if (inThink_) {
                auto close = hold_.find("</think>");
                if (close != std::string::npos) {
                    hold_.erase(0, close + 8);
                    inThink_ = false;
                    continue;
                }
                hold_.clear();
                return;
            }

            auto open = hold_.find("<think>");
            if (open != std::string::npos) {
                if (open > 0) {
                    _emitSafe(hold_.substr(0, open));
                }
                hold_.erase(0, open + 7);
                inThink_ = true;
                continue;
            }

            if (!flushAll && hold_.size() < 7 && std::string("<think>").rfind(hold_, 0) == 0) {
                return;
            }

            _emitSafe(hold_);
            hold_.clear();
        }
    }

    void _emitSafe(const std::string& text) {
        if (text.empty()) return;
        if (cb_) cb_(text.data(), text.size(), user_);
        full_.append(text);
    }

    Callback cb_;
    void* user_;
    std::string hold_;
    std::string full_;
    bool inThink_ = false;
};

// --- THE CUBE, AND THE PRIOR IT IS -----------------------------------------
//
// ONE Q6 lives here, beside the Qwen decode loop and the MNN runtime, and it is
// the same state Godot moves through q6_step: the mass over the 64 hexagrams
// that chooses which line of the BODY figure turns. Three readers, one state.
//
// THE PRIOR. Godot hands down 64 ASCII figure words indexed by hexagram bits
// (the King Wen pinyin out of scripts/core/iching/king_wen.gd, so this file
// keeps no second copy of a table that would then be free to drift). The first
// time a decode runs, each word is tokenized once and its FIRST token id kept.
// Every token after that, the logit of each of those 64 ids gets
//
//     logits[id] += weight * p[h] * 64
//
// so a cube that has made up its mind pushes its own word by weight * 64, and a
// cube with nothing to say (uniform, p[h] = 1/64) pushes all 64 words by
// exactly `weight`, which is the same for every one of them and therefore
// changes no ranking at all. The prior LEANS; it never decides.
//
// AT WEIGHT 0 NOTHING IS TOUCHED and the old path runs: MNN's own
// Llm::response(), byte for byte the behaviour before this file grew a cube.
std::mutex gQ6Mutex;
ix64::q6::Q6 gQ6;
double gPriorWeight = 0.0;
std::vector<std::string> gFigureWords;  // indexed by hexagram bits, 0..63
std::vector<int> gFigureTokens;         // first token id per figure, or -1
bool gFigureTokensReady = false;

// HOW OFTEN A CHAT ASKED FOR A VERSION THE CUBE DID NOT HAVE. Counted, logged,
// and never acted on: see staleAgainst() in q6/q6.hpp. Atomic because the
// decode loop bumps it on the worker thread while Godot reads it on its own.
std::atomic<int> gPriorMismatches{0};

void resetFigureTokens() {
    gFigureTokens.clear();
    gFigureTokensReady = false;
}

// Tokenize the 64 figure words once, against the LLM that will decode them.
void ensureFigureTokens(Llm* llm) {
    if (gFigureTokensReady || llm == nullptr) return;
    gFigureTokens.assign(ix64::q6::kStates, -1);
    for (int h = 0; h < ix64::q6::kStates && h < static_cast<int>(gFigureWords.size()); ++h) {
        const std::string& w = gFigureWords[static_cast<size_t>(h)];
        if (w.empty()) continue;
        try {
            // A leading space is what a word in the MIDDLE of a sentence looks
            // like to a BPE tokenizer. Without it the id kept would be the one
            // that only ever starts a line.
            std::vector<int> ids = llm->tokenizer_encode(" " + w);
            if (!ids.empty()) gFigureTokens[static_cast<size_t>(h)] = ids.front();
        } catch (...) {
        }
    }
    gFigureTokensReady = true;
}

// Add the cube's lean to one step's logits, in place.
void applyPrior(MNN::Express::VARP logits) {
    if (gPriorWeight == 0.0 || !gFigureTokensReady || logits.get() == nullptr) return;
    auto info = logits->getInfo();
    if (info == nullptr || info->size <= 0 || info->dim.empty()) return;
    const int vocab = info->dim.back();
    if (vocab <= 0 || vocab > static_cast<int>(info->size)) return;
    // Only the LAST row matters: that is the distribution over the next token.
    const int base = static_cast<int>(info->size) - vocab;
    auto* p = const_cast<float*>(logits->readMap<float>());
    if (p == nullptr) return;
    std::lock_guard<std::mutex> lock(gQ6Mutex);
    for (int h = 0; h < ix64::q6::kStates && h < static_cast<int>(gFigureTokens.size()); ++h) {
        const int id = gFigureTokens[static_cast<size_t>(h)];
        if (id < 0 || id >= vocab) continue;
        p[base + id] += static_cast<float>(ix64::q6::priorLogit(gQ6, h, gPriorWeight));
    }
}

// THE DECODE LOOP, OPENED UP.
//
// MNN's Llm::response() runs prefill, sampling and the stop check behind one
// call with no hook in the middle -- llm.hpp exposes no logit processor and no
// sampler callback -- so when the prior is on we run those same three steps
// ourselves out of the PUBLIC api (forward / sample / tokenizer_decode) and add
// the cube's lean to the logits in the one place it belongs: between forward
// and sample. Everything else stays MNN's -- its module, its KV cache, its
// sampler, its tokenizer, its stop tokens.
//
// Returns false if anything at all goes wrong, and the caller falls back to
// Llm::response(). A cube that cannot lean must never cost the user an answer.
bool generateWithPrior(Llm* llm, const std::string& prompt, int maxTokens, std::ostream* os,
                       int expectVersion) {
    if (llm == nullptr || os == nullptr) return false;
    if (gPriorWeight == 0.0) return false;  // weight 0 is the old path, exactly
    {
        // A STALE CUBE IS REPORTED, NOT REFUSED. If the chat was opened against
        // one cast and the cube has since been re-stamped by another, say so in
        // the log, count it, and lean anyway -- the answer is still the user's.
        std::lock_guard<std::mutex> lock(gQ6Mutex);
        const int have = gQ6.version();
        if (ix64::q6::staleAgainst(expectVersion, have)) {
            gPriorMismatches.fetch_add(1);
            LOGE("q6 prior stale: chat expects v%d, cube has v%d", expectVersion, have);
        }
    }
    try {
        ensureFigureTokens(llm);
        llm->reset();
        std::vector<int> ids = llm->tokenizer_encode(llm->apply_chat_template(prompt));
        if (ids.empty()) return false;
        llm->generate_init(os, nullptr);
        MNN::Express::VARP logits = llm->forward(ids, true);
        const int cap = maxTokens > 0 ? maxTokens : 1;
        for (int n = 0; n < cap; ++n) {
            if (logits.get() == nullptr) return n > 0;
            applyPrior(logits);
            const int token = llm->sample(logits, 0, 0);
            if (llm->is_stop(token)) break;
            *os << llm->tokenizer_decode(token);
            logits = llm->forward(std::vector<int>{token}, false);
        }
        os->flush();
        return true;
    } catch (...) {
        return false;
    }
}

jbyteArray toBytes(JNIEnv* env, const std::string& s) {
    jbyteArray arr = env->NewByteArray(static_cast<jsize>(s.size()));
    if (arr != nullptr && !s.empty()) {
        env->SetByteArrayRegion(arr, 0, static_cast<jsize>(s.size()),
                                reinterpret_cast<const jbyte*>(s.data()));
    }
    return arr;
}

JavaVM* gVm = nullptr;
jclass gIxMnnNativeClass = nullptr;
jmethodID gOnChatToken = nullptr;
jmethodID gOnLearningProgress = nullptr;

std::string jsonEscape(const std::string& value) {
    std::ostringstream out;
    for (const unsigned char c : value) {
        switch (c) {
            case '\"': out << "\\\""; break;
            case '\\': out << "\\\\"; break;
            case '\b': out << "\\b"; break;
            case '\f': out << "\\f"; break;
            case '\n': out << "\\n"; break;
            case '\r': out << "\\r"; break;
            case '\t': out << "\\t"; break;
            default:
                if (c < 0x20) {
                    static constexpr char hex[] = "0123456789abcdef";
                    out << "\\u00" << hex[c >> 4] << hex[c & 0xf];
                } else {
                    out << static_cast<char>(c);
                }
        }
    }
    return out.str();
}

#if IXMNN_MNN_TRAIN_LINKED
using ix64::learning::TemporalDataset;
using ix64::learning::TemporalJob;
using ix64::learning::TemporalPrediction;
using ix64::learning::TemporalProgress;
using ix64::learning::TemporalSample;
using ix64::learning::TemporalStatus;
using ix64::learning::TemporalTrainConfig;
using ix64::learning::TemporalTrainResult;
using ix64::learning::TemporalTrainer;

struct NativeLearningJob {
    jlong handle = 0;
    std::unique_ptr<TemporalJob> job;
};

std::mutex gLearningJobsMutex;
std::unordered_map<jlong, std::shared_ptr<NativeLearningJob>> gLearningJobs;
std::atomic<jlong> gNextLearningJobHandle{1};

std::shared_ptr<NativeLearningJob> findLearningJob(jlong handle) {
    std::lock_guard<std::mutex> lock(gLearningJobsMutex);
    const auto found = gLearningJobs.find(handle);
    return found == gLearningJobs.end() ? nullptr : found->second;
}

struct JsonTopLevelScalars {
    std::map<std::string, double> numbers;
    std::map<std::string, bool> bools;
};

// Extracts every top-level ("depth == 1", i.e. immediately inside the outer
// `{...}`) scalar `"key": <value>` pair from a JSON object into `out`.
// Numeric values land in out->numbers, `true`/`false` in out->bools. Returns
// false (a hard parse failure) on malformed JSON, a duplicate top-level key
// (of any value type, since a duplicate anywhere makes the object
// ambiguous), or a non-finite (NaN/Infinity) numeric literal. Keys and
// values that occur inside a JSON string, or inside a nested object/array,
// are never matched — this walks the text with proper string/escape and
// brace/bracket tracking instead of doing substring search over the raw
// bytes.
bool parseJsonTopLevelScalars(const std::string& json, JsonTopLevelScalars* out) {
    out->numbers.clear();
    out->bools.clear();
    std::set<std::string> seen_keys;
    std::size_t i = 0;
    const std::size_t n = json.size();
    auto skip_ws = [&]() {
        while (i < n && std::isspace(static_cast<unsigned char>(json[i]))) ++i;
    };
    auto parse_string = [&](std::string* value) -> bool {
        if (i >= n || json[i] != '"') return false;
        ++i;
        std::string result;
        while (true) {
            if (i >= n) return false;
            const char c = json[i];
            if (c == '"') { ++i; break; }
            if (c == '\\') {
                if (i + 1 >= n) return false;
                result.push_back(json[i]);
                result.push_back(json[i + 1]);
                i += 2;
                continue;
            }
            result.push_back(c);
            ++i;
        }
        if (value != nullptr) *value = result;
        return true;
    };
    // Skip a well-formed JSON value (string/object/array/number/bool/null)
    // without interpreting it, used for values we are not extracting.
    std::function<bool()> skip_value = [&]() -> bool {
        skip_ws();
        if (i >= n) return false;
        const char c = json[i];
        if (c == '"') return parse_string(nullptr);
        if (c == '{' || c == '[') {
            const char open = c;
            const char close = open == '{' ? '}' : ']';
            int depth = 0;
            do {
                if (i >= n) return false;
                if (json[i] == '"') {
                    if (!parse_string(nullptr)) return false;
                    continue;
                }
                if (json[i] == open) ++depth;
                else if (json[i] == close) --depth;
                ++i;
            } while (depth > 0);
            return true;
        }
        // number, true, false, or null: consume until a structural character.
        const std::size_t begin = i;
        while (i < n && json[i] != ',' && json[i] != '}' && json[i] != ']' &&
               !std::isspace(static_cast<unsigned char>(json[i]))) {
            ++i;
        }
        return i > begin;
    };
    skip_ws();
    if (i >= n || json[i] != '{') return false;
    ++i;
    skip_ws();
    if (i < n && json[i] == '}') return true;  // empty object
    while (true) {
        skip_ws();
        std::string key;
        if (!parse_string(&key)) return false;
        skip_ws();
        if (i >= n || json[i] != ':') return false;
        ++i;
        if (seen_keys.count(key) != 0) return false;  // duplicate top-level key
        seen_keys.insert(key);
        skip_ws();
        if (i < n && (json[i] == '{' || json[i] == '[' || json[i] == '"')) {
            // Nested/string values are not numeric or boolean config fields;
            // skip them without recording, but still validate they are
            // well-formed.
            if (!skip_value()) return false;
        } else {
            const std::size_t value_begin = i;
            if (!skip_value()) return false;
            const std::string token = json.substr(value_begin, i - value_begin);
            if (token == "true" || token == "false") {
                out->bools[key] = (token == "true");
            } else if (token == "null") {
                // Recognized but not recorded as a scalar value.
            } else {
                char* end = nullptr;
                const double parsed = std::strtod(token.c_str(), &end);
                if (end != token.c_str() + token.size() || !std::isfinite(parsed)) {
                    return false;  // NaN/Infinity literals and malformed numbers are rejected.
                }
                out->numbers[key] = parsed;
            }
        }
        skip_ws();
        if (i >= n) return false;
        if (json[i] == ',') { ++i; continue; }
        if (json[i] == '}') { ++i; break; }
        return false;
    }
    return true;
}

template <typename T>
bool jsonNumber(const std::map<std::string, double>& values, const char* key, T* output) {
    const auto found = values.find(key);
    if (found == values.end()) return false;
    const double parsed = found->second;
    if constexpr (std::is_integral_v<T>) {
        if (std::floor(parsed) != parsed ||
            parsed < static_cast<double>(std::numeric_limits<T>::min()) ||
            parsed > static_cast<double>(std::numeric_limits<T>::max())) return false;
    } else if (parsed < -static_cast<double>(std::numeric_limits<T>::max()) ||
               parsed > static_cast<double>(std::numeric_limits<T>::max())) {
        return false;
    }
    *output = static_cast<T>(parsed);
    return true;
}

bool jsonBool(const std::map<std::string, bool>& values, const char* key, bool* output) {
    const auto found = values.find(key);
    if (found == values.end()) return false;
    *output = found->second;
    return true;
}

const char* statusName(TemporalStatus status) {
    switch (status) {
        case TemporalStatus::kOk: return "ok";
        case TemporalStatus::kInvalidArgument: return "invalid_argument";
        case TemporalStatus::kCancelled: return "cancelled";
        case TemporalStatus::kTimeLimit: return "time_limit";
        case TemporalStatus::kNumericalFailure: return "numerical_failure";
        case TemporalStatus::kOptimizationFailure: return "optimization_failure";
        case TemporalStatus::kPersistenceFailure: return "persistence_failure";
        case TemporalStatus::kModelLoadFailure: return "model_load_failure";
        case TemporalStatus::kNotReady: return "not_ready";
    }
    return "unknown";
}

void emitLearningProgress(NativeLearningJob* owner, const TemporalProgress& progress) {
    if (!gVm || !gIxMnnNativeClass || !gOnLearningProgress || !owner) return;
    JNIEnv* env = nullptr;
    if (gVm->GetEnv(reinterpret_cast<void**>(&env), JNI_VERSION_1_6) != JNI_OK || !env) return;
    std::ostringstream os;
    os << "{\"epoch\":" << progress.epoch
       << ",\"update_count\":" << progress.update_count
       << ",\"train_loss\":" << progress.train_loss
       << ",\"validation_loss\":" << progress.validation_loss
       << ",\"validation_accuracy\":" << progress.validation_accuracy << "}";
    jstring json = env->NewStringUTF(os.str().c_str());
    if (!json) return;
    env->CallStaticVoidMethod(gIxMnnNativeClass, gOnLearningProgress,
                              owner->handle, json);
    env->DeleteLocalRef(json);
    if (env->ExceptionCheck()) {
        env->ExceptionClear();
    }
}

std::vector<float> copyFloats(JNIEnv* env, jfloatArray input) {
    if (!input) return {};
    std::vector<float> output(static_cast<size_t>(env->GetArrayLength(input)));
    if (!output.empty()) env->GetFloatArrayRegion(input, 0, static_cast<jsize>(output.size()), output.data());
    return output;
}

std::vector<jint> copyInts(JNIEnv* env, jintArray input) {
    if (!input) return {};
    std::vector<jint> output(static_cast<size_t>(env->GetArrayLength(input)));
    if (!output.empty()) env->GetIntArrayRegion(input, 0, static_cast<jsize>(output.size()), output.data());
    return output;
}

bool appendSamples(const std::vector<float>& values, const std::vector<jint>& labels,
                   std::vector<TemporalSample>* output) {
    constexpr size_t width = ix64::learning::kTemporalValuesPerSample;
    if (!output || labels.empty() || values.size() != labels.size() * width) return false;
    output->reserve(labels.size());
    for (size_t index = 0; index < labels.size(); ++index) {
        TemporalSample sample;
        sample.values.assign(values.begin() + static_cast<ptrdiff_t>(index * width),
                             values.begin() + static_cast<ptrdiff_t>((index + 1) * width));
        sample.label = static_cast<std::uint32_t>(labels[index]);
        output->push_back(std::move(sample));
    }
    return true;
}
#endif

struct JniSink {
    JNIEnv* env;
};

void jniEmit(const char* bytes, size_t count, void* user) {
    auto* sink = reinterpret_cast<JniSink*>(user);
    if (!sink || !sink->env || !gIxMnnNativeClass || !gOnChatToken) return;
    jbyteArray arr = sink->env->NewByteArray(static_cast<jsize>(count));
    if (!arr) return;
    sink->env->SetByteArrayRegion(arr, 0, static_cast<jsize>(count),
                                  reinterpret_cast<const jbyte*>(bytes));
    sink->env->CallStaticVoidMethod(gIxMnnNativeClass, gOnChatToken, arr);
    sink->env->DeleteLocalRef(arr);
}

}  // namespace

JNIEXPORT jint JNI_OnLoad(JavaVM* vm, void*) {
    JNIEnv* env = nullptr;
    if (vm->GetEnv(reinterpret_cast<void**>(&env), JNI_VERSION_1_6) != JNI_OK) {
        return JNI_ERR;
    }
    gVm = vm;
    jclass local = env->FindClass("com/ix64/hexy/mnn/IxMnnNative");
    if (!local) return JNI_ERR;
    gIxMnnNativeClass = reinterpret_cast<jclass>(env->NewGlobalRef(local));
    env->DeleteLocalRef(local);
    gOnChatToken = env->GetStaticMethodID(gIxMnnNativeClass, "onChatToken", "([B)V");
    if (!gOnChatToken) return JNI_ERR;
    gOnLearningProgress = env->GetStaticMethodID(gIxMnnNativeClass, "onLearningProgress", "(JLjava/lang/String;)V");
    if (!gOnLearningProgress) return JNI_ERR;
    return JNI_VERSION_1_6;
}

extern "C" {

JNIEXPORT jstring JNICALL
Java_com_ix64_hexy_mnn_IxMnnNative_nativeLearningCapabilities(JNIEnv* env, jobject) {
#if IXMNN_MNN_TRAIN_LINKED
    constexpr bool trainLinked = true;
    constexpr bool available = true;
    constexpr const char* reasonCode = "";
    constexpr const char* reason = "";
#else
    constexpr bool trainLinked = false;
    constexpr bool available = false;
    constexpr const char* reasonCode = "mnn_train_runtime_missing";
    constexpr const char* reason = "This build contains MNN inference libraries but no pinned MNNTrain runtime.";
#endif
    std::ostringstream os;
    os << "{\"schema_version\":1,\"provider\":\"ixmnn\",\"plugin_version\":\"ixmnn/7\",";
    os << "\"available\":" << (available ? "true" : "false") << ",\"reason_code\":\"" << reasonCode << "\",";
    os << "\"reason\":\"" << reason << "\",\"runtime\":{";
    os << "\"native_runtime_loaded\":true,\"mnn_header_version\":\"" << MNN_VERSION << "\",";
    os << "\"mnn_source_revision\":\"d407447ed56c4121a11ccbd266dc184ca1ead0c2\",";
    os << "\"train_runtime_linked\":" << (trainLinked ? "true" : "false") << ",";
    os << "\"trainer_bridge_implemented\":" << (available ? "true" : "false") << ",";
    os << "\"trainer_version\":\"ix64.temporal-cnn.v1/native-1\"},";
    if (available) {
        os << "\"backends\":[\"cpu_float32_adam\"],\"schemas\":[\"motion.temporal.v1\"],";
        os << "\"architectures\":[\"ix64.temporal-cnn.v1\"],\"operators\":[\"train\",\"cancel\",\"predict\"],";
    } else {
        os << "\"backends\":[],\"schemas\":[],\"architectures\":[],\"operators\":[],";
    }
    os << "\"artifact_contract\":{\"requires_update_count\":true,\"requires_hashes\":[";
    os << "\"artifact_sha256\",\"model_sha256\",\"feature_manifest_sha256\"]}}";
    return env->NewStringUTF(os.str().c_str());
}

JNIEXPORT jlong JNICALL
Java_com_ix64_hexy_mnn_IxMnnNative_nativeLearningCreateJob(
        JNIEnv* env, jobject, jfloatArray trainValues, jintArray trainLabels,
        jfloatArray validationValues, jintArray validationLabels, jint classCount,
        jstring artifactPath, jstring configJson) {
#if IXMNN_MNN_TRAIN_LINKED
    try {
    if (!trainValues || !trainLabels || !validationValues || !validationLabels) return 0;
    constexpr jsize width = static_cast<jsize>(ix64::learning::kTemporalValuesPerSample);
    constexpr jsize max_examples = 4096;
    const jsize train_count = env->GetArrayLength(trainLabels);
    const jsize validation_count = env->GetArrayLength(validationLabels);
    if (train_count <= 0 || train_count > max_examples || validation_count <= 0 ||
        validation_count > max_examples || env->GetArrayLength(trainValues) != train_count * width ||
        env->GetArrayLength(validationValues) != validation_count * width) return 0;
    auto train_values = copyFloats(env, trainValues);
    auto train_labels = copyInts(env, trainLabels);
    auto validation_values = copyFloats(env, validationValues);
    auto validation_labels = copyInts(env, validationLabels);
    if (env->ExceptionCheck()) {
        env->ExceptionClear();
        return 0;
    }
    TemporalDataset dataset;
    dataset.class_count = classCount > 0 ? static_cast<std::uint32_t>(classCount) : 0;
    if (!appendSamples(train_values, train_labels, &dataset.train) ||
        !appendSamples(validation_values, validation_labels, &dataset.validation)) {
        return 0;
    }

    auto owner = std::make_shared<NativeLearningJob>();
    owner->handle = gNextLearningJobHandle.fetch_add(1, std::memory_order_relaxed);
    if (owner->handle <= 0) return 0;
    TemporalTrainConfig config;
    config.artifact_path = toStd(env, artifactPath);
    const std::string raw_config = toStd(env, configJson);
    JsonTopLevelScalars config_values;
    if (!parseJsonTopLevelScalars(raw_config, &config_values)) {
        // Malformed JSON, a duplicate top-level key, or a NaN/Infinity literal
        // anywhere in the config makes the whole config untrustworthy: fail
        // the job instead of silently training with defaults.
        return 0;
    }
    jsonNumber(config_values.numbers, "seed", &config.seed);
    jsonNumber(config_values.numbers, "max_epochs", &config.max_epochs);
    jsonNumber(config_values.numbers, "max_steps", &config.max_steps);
    jsonNumber(config_values.numbers, "batch_size", &config.batch_size);
    jsonNumber(config_values.numbers, "patience", &config.patience);
    jsonNumber(config_values.numbers, "max_duration_ms", &config.max_duration_ms);
    jsonNumber(config_values.numbers, "learning_rate", &config.learning_rate);
    jsonNumber(config_values.numbers, "beta1", &config.beta1);
    jsonNumber(config_values.numbers, "beta2", &config.beta2);
    jsonNumber(config_values.numbers, "epsilon", &config.epsilon);
    jsonNumber(config_values.numbers, "l2_weight_penalty", &config.l2_weight_penalty);
    // Opt-in, default-off train-time augmentation. Leaving the flag absent
    // (or false) keeps training behavior and artifact hashes unchanged.
    jsonBool(config_values.bools, "augmentation_enabled", &config.augmentation_enabled);
    jsonNumber(config_values.numbers, "augmentation_max_shift_samples",
              &config.augmentation_max_shift_samples);
    jsonNumber(config_values.numbers, "augmentation_min_amplitude_scale",
              &config.augmentation_min_amplitude_scale);
    jsonNumber(config_values.numbers, "augmentation_max_amplitude_scale",
              &config.augmentation_max_amplitude_scale);
    jsonNumber(config_values.numbers, "augmentation_noise_sigma",
              &config.augmentation_noise_sigma);
    config.on_progress = [raw_owner = owner.get()](const TemporalProgress& progress) {
        emitLearningProgress(raw_owner, progress);
    };
    try {
        owner->job = std::make_unique<TemporalJob>(std::move(dataset), std::move(config));
        std::lock_guard<std::mutex> lock(gLearningJobsMutex);
        gLearningJobs.emplace(owner->handle, owner);
        return owner->handle;
    } catch (...) {
        return 0;
    }
    } catch (...) {
        if (env->ExceptionCheck()) env->ExceptionClear();
        return 0;
    }
#else
    (void)env; (void)trainValues; (void)trainLabels; (void)validationValues;
    (void)validationLabels; (void)classCount; (void)artifactPath; (void)configJson;
    return 0;
#endif
}

JNIEXPORT jstring JNICALL
Java_com_ix64_hexy_mnn_IxMnnNative_nativeLearningRunJob(JNIEnv* env, jobject, jlong handle) {
#if IXMNN_MNN_TRAIN_LINKED
    auto owner = findLearningJob(handle);
    if (!owner || !owner->job) {
        return env->NewStringUTF("{\"ok\":false,\"status\":\"invalid_argument\",\"error\":\"invalid native learning job handle\"}");
    }
    TemporalTrainResult result;
    try {
        result = owner->job->run();
    } catch (const std::exception& error) {
        std::string json = "{\"ok\":false,\"status\":\"optimization_failure\",\"error\":\"" +
                           jsonEscape(error.what()) + "\"}";
        return env->NewStringUTF(json.c_str());
    } catch (...) {
        return env->NewStringUTF("{\"ok\":false,\"status\":\"optimization_failure\",\"error\":\"unknown native training exception\"}");
    }
    std::ostringstream os;
    os << "{\"ok\":" << (result.status == TemporalStatus::kOk ? "true" : "false")
       << ",\"status\":\"" << statusName(result.status) << "\""
       << ",\"error\":\"" << jsonEscape(result.error) << "\""
       << ",\"epochs_completed\":" << result.epochs_completed
       << ",\"update_count\":" << result.update_count
       << ",\"initial_train_loss\":" << result.initial_train_loss
       << ",\"initial_validation_loss\":" << result.initial_validation_loss
       << ",\"best_validation_loss\":" << result.best_validation_loss
       << ",\"best_validation_accuracy\":" << result.best_validation_accuracy
       << ",\"final_train_loss\":" << result.final_train_loss
       << ",\"weight_delta_l2\":" << result.weight_delta_l2
       << ",\"artifact_path\":\"" << jsonEscape(result.artifact_path) << "\""
       << ",\"augmentation_applied\":" << (result.augmentation_applied ? "true" : "false")
       << ",\"augmentation_seed\":" << result.augmentation_seed << "}";
    return env->NewStringUTF(os.str().c_str());
#else
    (void)handle;
    return env->NewStringUTF("{\"ok\":false,\"status\":\"not_ready\",\"error\":\"pinned MNNTrain runtime is not linked\"}");
#endif
}

JNIEXPORT jboolean JNICALL
Java_com_ix64_hexy_mnn_IxMnnNative_nativeLearningCancelJob(JNIEnv*, jobject, jlong handle) {
#if IXMNN_MNN_TRAIN_LINKED
    auto owner = findLearningJob(handle);
    if (!owner || !owner->job) return JNI_FALSE;
    owner->job->cancel();
    return JNI_TRUE;
#else
    (void)handle;
    return JNI_FALSE;
#endif
}

JNIEXPORT void JNICALL
Java_com_ix64_hexy_mnn_IxMnnNative_nativeLearningReleaseJob(JNIEnv*, jobject, jlong handle) {
#if IXMNN_MNN_TRAIN_LINKED
    std::lock_guard<std::mutex> lock(gLearningJobsMutex);
    gLearningJobs.erase(handle);
#else
    (void)handle;
#endif
}

JNIEXPORT jstring JNICALL
Java_com_ix64_hexy_mnn_IxMnnNative_nativeLearningPredict(
        JNIEnv* env, jobject, jstring artifactPath, jfloatArray values) {
#if IXMNN_MNN_TRAIN_LINKED
    try {
        TemporalTrainer trainer;
        std::string error;
        const auto loaded = trainer.load_artifact(toStd(env, artifactPath), &error);
        if (loaded != TemporalStatus::kOk) {
            const std::string json = "{\"ok\":false,\"status\":\"" +
                std::string(statusName(loaded)) + "\",\"error\":\"" + jsonEscape(error) + "\"}";
            return env->NewStringUTF(json.c_str());
        }
        const TemporalPrediction prediction = trainer.predict_raw(copyFloats(env, values));
        std::ostringstream os;
        os << "{\"ok\":" << (prediction.status == TemporalStatus::kOk ? "true" : "false")
           << ",\"status\":\"" << statusName(prediction.status) << "\""
           << ",\"error\":\"" << jsonEscape(prediction.error) << "\""
           << ",\"predicted_class\":" << prediction.predicted_class << ",\"probabilities\":[";
        for (size_t i = 0; i < prediction.probabilities.size(); ++i) {
            if (i) os << ',';
            os << prediction.probabilities[i];
        }
        os << "]}";
        return env->NewStringUTF(os.str().c_str());
    } catch (const std::exception& error) {
        const std::string json = "{\"ok\":false,\"status\":\"model_load_failure\",\"error\":\"" +
            jsonEscape(error.what()) + "\"}";
        return env->NewStringUTF(json.c_str());
    } catch (...) {
        return env->NewStringUTF("{\"ok\":false,\"status\":\"model_load_failure\",\"error\":\"unknown native prediction exception\"}");
    }
#else
    (void)artifactPath; (void)values;
    return env->NewStringUTF("{\"ok\":false,\"status\":\"not_ready\",\"error\":\"pinned MNNTrain runtime is not linked\"}");
#endif
}

JNIEXPORT jlong JNICALL
Java_com_ix64_hexy_mnn_IxMnnNative_nativeEmbeddingCreate(JNIEnv* env, jobject, jstring configPath) {
    const std::string path = toStd(env, configPath);
    try {
        auto* e = Embedding::createEmbedding(path);
        return reinterpret_cast<jlong>(e);
    } catch (...) {
        return 0;
    }
}

JNIEXPORT jint JNICALL
Java_com_ix64_hexy_mnn_IxMnnNative_nativeEmbeddingDim(JNIEnv*, jobject, jlong handle) {
    auto* e = reinterpret_cast<Embedding*>(handle);
    return e ? static_cast<jint>(e->dim()) : 0;
}

JNIEXPORT jfloatArray JNICALL
Java_com_ix64_hexy_mnn_IxMnnNative_nativeEmbed(JNIEnv* env, jobject, jlong handle, jstring text) {
    auto* e = reinterpret_cast<Embedding*>(handle);
    if (!e) return env->NewFloatArray(0);
    std::vector<float> out;
    try {
        auto var = e->txt_embedding(toStd(env, text));
        if (var.get()) {
            auto info = var->getInfo();
            if (info && info->size > 0) {
                out.resize(info->size);
                auto* ptr = var->readMap<float>();
                if (ptr) {
                    std::copy(ptr, ptr + info->size, out.begin());
                }
            }
        }
    } catch (...) {}
    jfloatArray arr = env->NewFloatArray(static_cast<jsize>(out.size()));
    env->SetFloatArrayRegion(arr, 0, static_cast<jsize>(out.size()), out.data());
    return arr;
}

JNIEXPORT void JNICALL
Java_com_ix64_hexy_mnn_IxMnnNative_nativeEmbeddingRelease(JNIEnv*, jobject, jlong handle) {
    auto* e = reinterpret_cast<Embedding*>(handle);
    if (e) Llm::destroy(e);
}

JNIEXPORT jlong JNICALL
Java_com_ix64_hexy_mnn_IxMnnNative_nativeLlmCreate(JNIEnv* env, jobject, jstring configPath) {
    const std::string path = toStd(env, configPath);
    try {
        resetFigureTokens();
        auto* llm = Llm::createLLM(path);
        if (llm && !llm->load()) {
            Llm::destroy(llm);
            return 0;
        }
        return reinterpret_cast<jlong>(llm);
    } catch (...) {
        return 0;
    }
}

JNIEXPORT jstring JNICALL
Java_com_ix64_hexy_mnn_IxMnnNative_nativeChat(JNIEnv* env, jobject, jlong handle, jstring prompt, jint maxTokens, jint expectVersion) {
    auto* llm = reinterpret_cast<Llm*>(handle);
    if (!llm) return env->NewStringUTF("");
    try {
        std::ostringstream os;
        const std::string text = toStd(env, prompt);
        if (!generateWithPrior(llm, text, static_cast<int>(maxTokens), &os,
                               static_cast<int>(expectVersion))) {
            os.str(std::string());
            llm->reset();
            llm->response(text, &os, nullptr, static_cast<int>(maxTokens));
        }
        std::string reply = stripThink(os.str());
        return env->NewStringUTF(reply.c_str());
    } catch (...) {
        return env->NewStringUTF("");
    }
}

JNIEXPORT jbyteArray JNICALL
Java_com_ix64_hexy_mnn_IxMnnNative_nativeChatStream(JNIEnv* env, jobject, jlong handle, jstring prompt, jint maxTokens, jint expectVersion) {
    auto* llm = reinterpret_cast<Llm*>(handle);
    if (!llm) return toBytes(env, "");
    JniSink sink{env};
    try {
        TokenStream buf(&jniEmit, &sink);
        std::ostream os(&buf);
        const std::string text = toStd(env, prompt);
        if (!generateWithPrior(llm, text, static_cast<int>(maxTokens), &os,
                               static_cast<int>(expectVersion))) {
            llm->reset();
            llm->response(text, &os, nullptr, static_cast<int>(maxTokens));
        }
        os.flush();
        buf.finish();
        return toBytes(env, buf.text());
    } catch (...) {
        return toBytes(env, "");
    }
}

JNIEXPORT void JNICALL
Java_com_ix64_hexy_mnn_IxMnnNative_nativeLlmRelease(JNIEnv*, jobject, jlong handle) {
    auto* llm = reinterpret_cast<Llm*>(handle);
    if (llm) Llm::destroy(llm);
}


// --- THE ENGINE SURFACE -----------------------------------------------------
//
// MNN's `llm.hpp` handed through, nothing more. Every one of these needs a
// loaded Llm and nothing else -- no model file is opened, no decode runs -- and
// every one answers a safe empty on a null handle or a throw, because a seam
// that has to branch on "did the engine survive" is a seam that will forget to.

JNIEXPORT jintArray JNICALL
Java_com_ix64_hexy_mnn_IxMnnNative_nativeTokenize(JNIEnv* env, jobject, jlong handle, jstring text) {
    auto* llm = reinterpret_cast<Llm*>(handle);
    std::vector<int> ids;
    if (llm) {
        try {
            ids = llm->tokenizer_encode(toStd(env, text));
        } catch (...) {
            ids.clear();
        }
    }
    jintArray arr = env->NewIntArray(static_cast<jsize>(ids.size()));
    if (!ids.empty()) {
        env->SetIntArrayRegion(arr, 0, static_cast<jsize>(ids.size()),
                               reinterpret_cast<const jint*>(ids.data()));
    }
    return arr;
}

JNIEXPORT jstring JNICALL
Java_com_ix64_hexy_mnn_IxMnnNative_nativeDetokenize(JNIEnv* env, jobject, jlong handle, jint tokenId) {
    auto* llm = reinterpret_cast<Llm*>(handle);
    if (!llm) return env->NewStringUTF("");
    try {
        return env->NewStringUTF(llm->tokenizer_decode(static_cast<int>(tokenId)).c_str());
    } catch (...) {
        return env->NewStringUTF("");
    }
}

JNIEXPORT jstring JNICALL
Java_com_ix64_hexy_mnn_IxMnnNative_nativeGetPerf(JNIEnv* env, jobject, jlong handle) {
    auto* llm = reinterpret_cast<Llm*>(handle);
    if (!llm) return env->NewStringUTF("{}");
    try {
        const auto* ctx = llm->getContext();
        if (!ctx) return env->NewStringUTF("{}");
        std::ostringstream os;
        os << "{\"prompt_len\":" << ctx->prompt_len
           << ",\"gen_seq_len\":" << ctx->gen_seq_len
           << ",\"all_seq_len\":" << ctx->all_seq_len
           << ",\"prefill_us\":" << static_cast<long long>(ctx->prefill_us)
           << ",\"decode_us\":" << static_cast<long long>(ctx->decode_us)
           << ",\"status\":" << static_cast<int>(ctx->status)
           << "}";
        return env->NewStringUTF(os.str().c_str());
    } catch (...) {
        return env->NewStringUTF("{}");
    }
}

JNIEXPORT jboolean JNICALL
Java_com_ix64_hexy_mnn_IxMnnNative_nativeSetSampling(JNIEnv*, jobject, jlong handle,
                                                     jfloat temperature, jfloat topP,
                                                     jfloat repetitionPenalty) {
    auto* llm = reinterpret_cast<Llm*>(handle);
    if (!llm) return JNI_FALSE;
    try {
        std::ostringstream os;
        os << "{\"sampler_type\":\"mixed\",\"temperature\":" << temperature
           << ",\"topP\":" << topP
           << ",\"penalty\":" << repetitionPenalty << "}";
        return llm->set_config(os.str()) ? JNI_TRUE : JNI_FALSE;
    } catch (...) {
        return JNI_FALSE;
    }
}

JNIEXPORT jint JNICALL
Java_com_ix64_hexy_mnn_IxMnnNative_nativeHistoryCount(JNIEnv*, jobject, jlong handle) {
    auto* llm = reinterpret_cast<Llm*>(handle);
    if (!llm) return 0;
    try {
        return static_cast<jint>(llm->getCurrentHistory());
    } catch (...) {
        return 0;
    }
}

JNIEXPORT jboolean JNICALL
Java_com_ix64_hexy_mnn_IxMnnNative_nativeEraseHistory(JNIEnv*, jobject, jlong handle,
                                                      jint begin, jint end) {
    auto* llm = reinterpret_cast<Llm*>(handle);
    if (!llm || begin < 0 || end < begin) return JNI_FALSE;
    try {
        llm->eraseHistory(static_cast<size_t>(begin), static_cast<size_t>(end));
        return JNI_TRUE;
    } catch (...) {
        return JNI_FALSE;
    }
}

JNIEXPORT jstring JNICALL
Java_com_ix64_hexy_mnn_IxMnnNative_nativeApplyTemplate(JNIEnv* env, jobject, jlong handle, jstring prompt) {
    auto* llm = reinterpret_cast<Llm*>(handle);
    if (!llm) return env->NewStringUTF("");
    try {
        return env->NewStringUTF(llm->apply_chat_template(toStd(env, prompt)).c_str());
    } catch (...) {
        return env->NewStringUTF("");
    }
}


// --- Q6: THE SIX-BIT CUBE ---------------------------------------------------
//
// The same state the decode loop reads as a prior, moved from Godot. All of it
// is arithmetic over 64 doubles, so none of it needs a loaded model; the mutex
// is only there because the decode loop reads it on the worker thread while
// Godot writes it from its own.

JNIEXPORT void JNICALL
Java_com_ix64_hexy_mnn_IxMnnNative_nativeQ6Reset(JNIEnv*, jobject, jint bits) {
    std::lock_guard<std::mutex> lock(gQ6Mutex);
    gQ6.reset(static_cast<int>(bits));
}

JNIEXPORT void JNICALL
Java_com_ix64_hexy_mnn_IxMnnNative_nativeQ6Inject(JNIEnv*, jobject, jint bits) {
    std::lock_guard<std::mutex> lock(gQ6Mutex);
    gQ6.inject(static_cast<int>(bits));
}

JNIEXPORT void JNICALL
Java_com_ix64_hexy_mnn_IxMnnNative_nativeQ6Uniform(JNIEnv*, jobject) {
    std::lock_guard<std::mutex> lock(gQ6Mutex);
    gQ6.uniform();
}

JNIEXPORT void JNICALL
Java_com_ix64_hexy_mnn_IxMnnNative_nativeQ6Anchor(JNIEnv*, jobject, jint bits, jfloat amount) {
    std::lock_guard<std::mutex> lock(gQ6Mutex);
    gQ6.anchor(static_cast<int>(bits), static_cast<double>(amount));
}

JNIEXPORT void JNICALL
Java_com_ix64_hexy_mnn_IxMnnNative_nativeQ6Step(JNIEnv* env, jobject, jfloatArray bias,
                                                jfloat t, jfloat beta) {
    double b[ix64::q6::kLines] = {0, 0, 0, 0, 0, 0};
    if (bias != nullptr) {
        const jsize n = std::min<jsize>(env->GetArrayLength(bias), ix64::q6::kLines);
        if (n > 0) {
            std::vector<jfloat> tmp(static_cast<size_t>(n));
            env->GetFloatArrayRegion(bias, 0, n, tmp.data());
            for (jsize i = 0; i < n; ++i) {
                b[i] = static_cast<double>(tmp[static_cast<size_t>(i)]);
            }
        }
    }
    std::lock_guard<std::mutex> lock(gQ6Mutex);
    gQ6.step(b, static_cast<double>(t), static_cast<double>(beta));
}

JNIEXPORT jfloatArray JNICALL
Java_com_ix64_hexy_mnn_IxMnnNative_nativeQ6State(JNIEnv* env, jobject) {
    float out[ix64::q6::kStates];
    {
        std::lock_guard<std::mutex> lock(gQ6Mutex);
        for (int h = 0; h < ix64::q6::kStates; ++h) out[h] = static_cast<float>(gQ6.p[h]);
    }
    jfloatArray arr = env->NewFloatArray(ix64::q6::kStates);
    if (arr) env->SetFloatArrayRegion(arr, 0, ix64::q6::kStates, out);
    return arr;
}

JNIEXPORT void JNICALL
Java_com_ix64_hexy_mnn_IxMnnNative_nativeQ6SetState(JNIEnv* env, jobject, jfloatArray state) {
    if (state == nullptr) return;
    if (env->GetArrayLength(state) != ix64::q6::kStates) return;
    std::vector<jfloat> tmp(ix64::q6::kStates);
    env->GetFloatArrayRegion(state, 0, ix64::q6::kStates, tmp.data());
    std::lock_guard<std::mutex> lock(gQ6Mutex);
    for (int h = 0; h < ix64::q6::kStates; ++h) {
        gQ6.p[h] = static_cast<double>(tmp[static_cast<size_t>(h)]);
    }
}

JNIEXPORT jint JNICALL
Java_com_ix64_hexy_mnn_IxMnnNative_nativeQ6Argmax(JNIEnv*, jobject) {
    std::lock_guard<std::mutex> lock(gQ6Mutex);
    return static_cast<jint>(gQ6.argmax());
}

JNIEXPORT jfloat JNICALL
Java_com_ix64_hexy_mnn_IxMnnNative_nativeQ6Tension(JNIEnv*, jobject) {
    std::lock_guard<std::mutex> lock(gQ6Mutex);
    return static_cast<jfloat>(gQ6.tension());
}

JNIEXPORT jint JNICALL
Java_com_ix64_hexy_mnn_IxMnnNative_nativeQ6BestNeighbour(JNIEnv*, jobject, jint bits) {
    std::lock_guard<std::mutex> lock(gQ6Mutex);
    return static_cast<jint>(gQ6.bestNeighbour(static_cast<int>(bits)));
}

JNIEXPORT jfloatArray JNICALL
Java_com_ix64_hexy_mnn_IxMnnNative_nativeQ6Embed(JNIEnv* env, jobject) {
    float out[ix64::q6::kEmbedDim];
    {
        std::lock_guard<std::mutex> lock(gQ6Mutex);
        gQ6.embed(out);
    }
    jfloatArray arr = env->NewFloatArray(ix64::q6::kEmbedDim);
    if (arr) env->SetFloatArrayRegion(arr, 0, ix64::q6::kEmbedDim, out);
    return arr;
}

JNIEXPORT void JNICALL
Java_com_ix64_hexy_mnn_IxMnnNative_nativeQ6SetPriorWeight(JNIEnv*, jobject, jfloat w) {
    std::lock_guard<std::mutex> lock(gQ6Mutex);
    gPriorWeight = static_cast<double>(w);
}

JNIEXPORT jfloat JNICALL
Java_com_ix64_hexy_mnn_IxMnnNative_nativeQ6PriorWeight(JNIEnv*, jobject) {
    std::lock_guard<std::mutex> lock(gQ6Mutex);
    return static_cast<jfloat>(gPriorWeight);
}

// The 64 figure words, indexed by hexagram bits, handed down from
// scripts/core/iching/king_wen.gd. Setting them drops any token ids cached
// against the old list.
JNIEXPORT void JNICALL
Java_com_ix64_hexy_mnn_IxMnnNative_nativeQ6SetFigureWords(JNIEnv* env, jobject,
                                                          jobjectArray words,
                                                          jint version) {
    std::lock_guard<std::mutex> lock(gQ6Mutex);
    gFigureWords.assign(ix64::q6::kStates, std::string());
    if (words != nullptr) {
        const jsize n = std::min<jsize>(env->GetArrayLength(words), ix64::q6::kStates);
        for (jsize i = 0; i < n; ++i) {
            auto s = reinterpret_cast<jstring>(env->GetObjectArrayElement(words, i));
            gFigureWords[static_cast<size_t>(i)] = toStd(env, s);
            if (s) env->DeleteLocalRef(s);
        }
    }
    gQ6.setVersion(static_cast<int>(version));
    resetFigureTokens();
}

// How many times a chat has declared a version the cube did not have. Never
// resets on its own; it is a counter for the dashboard, not a gate.
JNIEXPORT jint JNICALL
Java_com_ix64_hexy_mnn_IxMnnNative_nativeQ6PriorMismatches(JNIEnv*, jobject) {
    return static_cast<jint>(gPriorMismatches.load());
}

// The version stamped on the cube's current figure-word push, or -1 if none.
JNIEXPORT jint JNICALL
Java_com_ix64_hexy_mnn_IxMnnNative_nativeQ6FigureVersion(JNIEnv*, jobject) {
    std::lock_guard<std::mutex> lock(gQ6Mutex);
    return static_cast<jint>(gQ6.version());
}

// --- FFBRAIN: THE N7 SPARSE RATE NETWORK ------------------------------------
//
// ONE network, the same one-lease rule as the cube above, living in
// ffbrain/ffbrain.cpp: pure C++17, no MNN, bit-exact against
// tests/golden/ffbrain_fixture.json. Unlike Q6 these calls are NOT cheap --
// a step walks nnz edges -- so IxMnn.kt posts every one of them to the single
// worker thread, which is also why nothing here takes a lock: the network has
// exactly one caller at a time by construction.

JNIEXPORT jboolean JNICALL
Java_com_ix64_hexy_mnn_IxMnnNative_nativeFfbrainLoad(JNIEnv* env, jobject, jstring dir) {
    auto& ff = ix64::ffbrain::gFF();
    const std::string path = toStd(env, dir);
    bool ok = false;
    try {
        ok = ff.load(path);
    } catch (...) {
        ok = false;
    }
    if (ok) {
        LOGI("ffbrain loaded n=%d nnz=%d hash=%s", ff.n(), ff.nnz(), ff.hash().c_str());
    } else {
        LOGE("%s", ff.last_error().empty() ? "ffbrain: load failed" : ff.last_error().c_str());
    }
    return ok ? JNI_TRUE : JNI_FALSE;
}

// One frame. Answers an EMPTY array when no network is loaded, so the GDScript
// client can read "empty means no brain" and never has to ask a second method.
JNIEXPORT jfloatArray JNICALL
Java_com_ix64_hexy_mnn_IxMnnNative_nativeFfbrainStep(JNIEnv* env, jobject, jfloatArray input,
                                                     jfloat dtMs) {
    auto& ff = ix64::ffbrain::gFF();
    if (!ff.ready()) return env->NewFloatArray(0);
    std::vector<jfloat> in;
    if (input != nullptr) {
        const jsize n = env->GetArrayLength(input);
        if (n > 0) {
            in.resize(static_cast<size_t>(n));
            env->GetFloatArrayRegion(input, 0, n, in.data());
        }
    }
    try {
        ff.step(in.empty() ? nullptr : in.data(), static_cast<int>(in.size()),
                static_cast<float>(dtMs));
    } catch (...) {
        return env->NewFloatArray(0);
    }
    const int n = ff.n();
    const float* r = ff.rates();
    jfloatArray arr = env->NewFloatArray(static_cast<jsize>(n));
    if (arr && r && n > 0) env->SetFloatArrayRegion(arr, 0, static_cast<jsize>(n), r);
    return arr;
}

// N10 step 4 — ENCODE. `frames` steps of the same input from a reset potential,
// answering the rates after the last of them. Same "empty means no network"
// rule as the step above, and the same rule for frames <= 0: there is no rate
// vector to speak of, so the caller gets an empty array and runs the ref path.
// The living brain's own `v` is restored inside FFBrain::encode, so a window
// encoded mid-frame does not wipe the creature.
JNIEXPORT jfloatArray JNICALL
Java_com_ix64_hexy_mnn_IxMnnNative_nativeFfbrainEncode(JNIEnv* env, jobject, jfloatArray input,
                                                      jint frames, jfloat dtMs) {
    auto& ff = ix64::ffbrain::gFF();
    if (!ff.ready() || frames <= 0) return env->NewFloatArray(0);
    std::vector<jfloat> in;
    if (input != nullptr) {
        const jsize n = env->GetArrayLength(input);
        if (n > 0) {
            in.resize(static_cast<size_t>(n));
            env->GetFloatArrayRegion(input, 0, n, in.data());
        }
    }
    const int n = ff.n();
    std::vector<float> out(static_cast<size_t>(n), 0.0f);
    try {
        ff.encode(in.empty() ? nullptr : in.data(), static_cast<int>(in.size()),
                  static_cast<int>(frames), static_cast<float>(dtMs), out.data());
    } catch (...) {
        return env->NewFloatArray(0);
    }
    jfloatArray arr = env->NewFloatArray(static_cast<jsize>(n));
    if (arr && n > 0) env->SetFloatArrayRegion(arr, 0, static_cast<jsize>(n), out.data());
    return arr;
}

// How many neurons the loaded network has, or 0 when there is none.
JNIEXPORT jint JNICALL
Java_com_ix64_hexy_mnn_IxMnnNative_nativeFfbrainCount(JNIEnv*, jobject) {
    return static_cast<jint>(ix64::ffbrain::gFF().n());
}

JNIEXPORT void JNICALL
Java_com_ix64_hexy_mnn_IxMnnNative_nativeFfbrainRelease(JNIEnv*, jobject) {
    ix64::ffbrain::gFF().release();
}

} // extern "C"
