// ffbrain.cpp — the arithmetic. See ffbrain.hpp for why it is written flat.
//
// THE ORDER, WRITTEN DOWN ONCE (a GDScript twin must match it exactly):
//
//   pass 1:  for j in 0..n-1        r[j] = max(0, v[j])          // v BEFORE the step
//   pass 2:  for j in 0..n-1
//              i  = bias[j] + (j < n_in ? input[j] : 0)
//              for k in indptr[j] .. indptr[j+1]-1               // ascending k
//                  i += data[k] * r[indices[k]]                  // accumulate in float32
//              v[j] = v[j] + (dt_ms / tau_ms[j]) * (-v[j] + i)   // gain = 1.0 in v1
//              v[j] = clamp(v[j], -8, 8)
//   pass 3:  for j in 0..n-1        rates[j] = max(0, v[j])      // v AFTER the step
//
// Every intermediate is a float (not a double). `dt_ms / tau_ms[j]` is one
// float division computed per neuron, then one multiply — not folded.

#include "ffbrain/ffbrain.hpp"

#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <fstream>
#include <sstream>

namespace ix64 {
namespace ffbrain {

namespace {

constexpr float kClamp = 8.0f;

template <typename T>
bool readAll(std::ifstream& in, std::vector<T>& out, size_t count) {
    out.resize(count);
    if (count == 0) return true;
    in.read(reinterpret_cast<char*>(out.data()),
            static_cast<std::streamsize>(count * sizeof(T)));
    return static_cast<size_t>(in.gcount()) == count * sizeof(T);
}

// The smallest thing that can answer "n", "nnz", "dt_ms", "hash" out of a flat
// config.json we write ourselves. No nesting, no escapes, no json library.
bool findKey(const std::string& src, const std::string& key, std::string& value) {
    const std::string needle = "\"" + key + "\"";
    size_t at = src.find(needle);
    if (at == std::string::npos) return false;
    at = src.find(':', at + needle.size());
    if (at == std::string::npos) return false;
    ++at;
    while (at < src.size() && (src[at] == ' ' || src[at] == '\t' || src[at] == '\n' || src[at] == '\r')) ++at;
    if (at >= src.size()) return false;
    if (src[at] == '"') {
        size_t end = src.find('"', at + 1);
        if (end == std::string::npos) return false;
        value = src.substr(at + 1, end - at - 1);
        return true;
    }
    size_t end = at;
    while (end < src.size() && src[end] != ',' && src[end] != '}' && src[end] != '\n' && src[end] != '\r') ++end;
    value = src.substr(at, end - at);
    return true;
}

}  // namespace

FFBrain& gFF() {
    static FFBrain brain;
    return brain;
}

void FFBrain::release() {
    n_ = 0;
    dt_ms_ = 16.0f;
    hash_.clear();
    indptr_.clear();
    indices_.clear();
    data_.clear();
    tau_ms_.clear();
    bias_.clear();
    mod_class_.clear();
    v_.clear();
    rates_.clear();
}

bool FFBrain::validate() {
    if (n_ <= 0) { error_ = "ffbrain: n must be > 0"; return false; }
    if (static_cast<int>(indptr_.size()) != n_ + 1) { error_ = "ffbrain: indptr size != n+1"; return false; }
    if (indptr_[0] != 0) { error_ = "ffbrain: indptr[0] != 0"; return false; }
    const int32_t nnz = indptr_[n_];
    if (nnz < 0 || static_cast<size_t>(nnz) != indices_.size() || indices_.size() != data_.size()) {
        error_ = "ffbrain: nnz does not match indices/data";
        return false;
    }
    for (int j = 0; j < n_; ++j) {
        if (indptr_[j] > indptr_[j + 1]) { error_ = "ffbrain: indptr not monotonic"; return false; }
    }
    for (size_t k = 0; k < indices_.size(); ++k) {
        if (indices_[k] < 0 || indices_[k] >= n_) { error_ = "ffbrain: index out of range"; return false; }
    }
    if (static_cast<int>(tau_ms_.size()) != n_ || static_cast<int>(bias_.size()) != n_ ||
        static_cast<int>(mod_class_.size()) != n_) {
        error_ = "ffbrain: per-neuron array size != n";
        return false;
    }
    for (int j = 0; j < n_; ++j) {
        if (!(tau_ms_[j] > 0.0f)) { error_ = "ffbrain: tau_ms must be > 0"; return false; }
    }
    v_.assign(static_cast<size_t>(n_), 0.0f);
    rates_.assign(static_cast<size_t>(n_), 0.0f);
    error_.clear();
    return true;
}

bool FFBrain::load_from_arrays(int n,
                               const std::vector<int32_t>& indptr,
                               const std::vector<int32_t>& indices,
                               const std::vector<float>& data,
                               const std::vector<float>& tau_ms,
                               const std::vector<float>& bias,
                               const std::vector<uint8_t>& mod_class,
                               float dt_ms) {
    release();
    n_ = n;
    dt_ms_ = dt_ms;
    indptr_ = indptr;
    indices_ = indices;
    data_ = data;
    tau_ms_ = tau_ms;
    bias_ = bias;
    mod_class_ = mod_class;
    if (!validate()) {
        const std::string keep = error_;
        release();
        error_ = keep;
        return false;
    }
    return true;
}

bool FFBrain::load(const std::string& dir) {
    release();

    const std::string weightsPath = dir + "/weights.csr";
    std::ifstream in(weightsPath, std::ios::binary);
    if (!in) { error_ = "ffbrain: cannot open " + weightsPath; return false; }

    char magic[4] = {0, 0, 0, 0};
    in.read(magic, 4);
    if (in.gcount() != 4 || std::memcmp(magic, "FFB1", 4) != 0) {
        error_ = "ffbrain: bad magic in " + weightsPath;
        release();
        return false;
    }
    int32_t n = 0, nnz = 0;
    in.read(reinterpret_cast<char*>(&n), 4);
    in.read(reinterpret_cast<char*>(&nnz), 4);
    if (in.gcount() != 4 || n <= 0 || nnz < 0) {
        error_ = "ffbrain: bad header in " + weightsPath;
        release();
        return false;
    }
    n_ = n;
    bool ok = readAll(in, indptr_, static_cast<size_t>(n) + 1) &&
              readAll(in, indices_, static_cast<size_t>(nnz)) &&
              readAll(in, data_, static_cast<size_t>(nnz)) &&
              readAll(in, tau_ms_, static_cast<size_t>(n)) &&
              readAll(in, bias_, static_cast<size_t>(n)) &&
              readAll(in, mod_class_, static_cast<size_t>(n));
    if (!ok) {
        error_ = "ffbrain: truncated " + weightsPath;
        release();
        return false;
    }
    if (!validate()) {
        const std::string keep = error_;
        release();
        error_ = keep;
        return false;
    }

    // config.json is advisory: it carries dt_ms and the hash the Godot side
    // logs, and it is the cross-check on n/nnz. A missing one is an error
    // because the pair is what "a network on disk" means here.
    const std::string configPath = dir + "/config.json";
    std::ifstream cfg(configPath);
    if (!cfg) {
        error_ = "ffbrain: cannot open " + configPath;
        release();
        return false;
    }
    std::stringstream ss;
    ss << cfg.rdbuf();
    const std::string text = ss.str();
    std::string value;
    if (findKey(text, "n", value)) {
        const int cfgN = std::atoi(value.c_str());
        if (cfgN != n_) { error_ = "ffbrain: config n != weights n"; release(); return false; }
    }
    if (findKey(text, "nnz", value)) {
        const int cfgNnz = std::atoi(value.c_str());
        if (cfgNnz != nnz) { error_ = "ffbrain: config nnz != weights nnz"; release(); return false; }
    }
    if (findKey(text, "dt_ms", value)) {
        dt_ms_ = static_cast<float>(std::atof(value.c_str()));
        if (!(dt_ms_ > 0.0f)) dt_ms_ = 16.0f;
    }
    if (findKey(text, "hash", value)) hash_ = value;
    error_.clear();
    return true;
}

void FFBrain::step(const float* input, int n_in, float dt_ms) {
    if (n_ <= 0) return;
    if (!(dt_ms > 0.0f)) dt_ms = dt_ms_;
    if (input == nullptr) n_in = 0;
    if (n_in > n_) n_in = n_;

    const int n = n_;
    float* v = v_.data();
    float* r = rates_.data();
    const int32_t* indptr = indptr_.data();
    const int32_t* indices = indices_.data();
    const float* data = data_.data();
    const float* tau = tau_ms_.data();
    const float* bias = bias_.data();

    // pass 1 — the rates the whole step reads, taken BEFORE any v moves.
    for (int j = 0; j < n; ++j) {
        const float vj = v[j];
        r[j] = vj > 0.0f ? vj : 0.0f;
    }

    // pass 2 — one neuron at a time, in index order, accumulating in float32.
    for (int j = 0; j < n; ++j) {
        float in_j = bias[j];
        if (j < n_in) in_j = in_j + input[j];
        const int32_t k0 = indptr[j];
        const int32_t k1 = indptr[j + 1];
        for (int32_t k = k0; k < k1; ++k) {
            in_j = in_j + data[k] * r[indices[k]];
        }
        const float vj = v[j];
        const float alpha = dt_ms / tau[j];
        float nv = vj + alpha * (-vj + in_j);
        if (nv < -kClamp) nv = -kClamp;
        if (nv > kClamp) nv = kClamp;
        v[j] = nv;
    }

    // pass 3 — what rates() answers is the NEW v.
    for (int j = 0; j < n; ++j) {
        const float vj = v[j];
        r[j] = vj > 0.0f ? vj : 0.0f;
    }
}

void FFBrain::reset() {
    if (n_ <= 0) return;
    v_.assign(static_cast<size_t>(n_), 0.0f);
    rates_.assign(static_cast<size_t>(n_), 0.0f);
}

// N10 step 4 — ENCODE. See ffbrain.hpp for the contract. The body is literally
// "reset, then step() `frames` times", because the whole point is that it is
// the same arithmetic in the same order as `frames` consecutive ffbrain_step
// calls on a freshly reset network. The save/restore around it is bookkeeping
// for the one shared lease and touches no float the encode produces.
void FFBrain::encode(const float* input, int n_in, int frames, float dt_ms, float* out) {
    if (n_ <= 0 || frames <= 0) return;

    // The creature's frame, parked while the window is encoded.
    const std::vector<float> keep_v = v_;
    const std::vector<float> keep_rates = rates_;

    reset();
    for (int f = 0; f < frames; ++f) {
        step(input, n_in, dt_ms);
    }

    if (out != nullptr) {
        const float* r = rates_.empty() ? nullptr : rates_.data();
        if (r != nullptr) {
            for (int j = 0; j < n_; ++j) out[j] = r[j];
        }
    }

    v_ = keep_v;
    rates_ = keep_rates;
}

}  // namespace ffbrain
}  // namespace ix64
