// N11 step 2b move 3 -- the wide finder: D-FINE-S / Objects365 on MNN.
//
// One Interpreter, one Session, guarded by one mutex. Input: packed RGB8 of any
// size, letterboxed to 640x640 (pad 114), [0,1], NCHW, no mean/std. Outputs:
// "logits" [1,300,366] pre-sigmoid, "boxes" [1,300,4] cxcywh on the letterboxed
// frame. D-FINE is a set predictor (one query per object), so no NMS is needed:
// per-query max class, threshold, top 20, un-letterbox to the original frame.

#include <jni.h>
#include <android/log.h>

#include <algorithm>
#include <chrono>
#include <cmath>
#include <cstdint>
#include <cstdio>
#include <fstream>
#include <memory>
#include <mutex>
#include <string>
#include <vector>

#include <MNN/Interpreter.hpp>
#include <MNN/Tensor.hpp>

#define FLOG(...) __android_log_print(ANDROID_LOG_INFO, "ixmnn-find", __VA_ARGS__)
#define FERR(...) __android_log_print(ANDROID_LOG_ERROR, "ixmnn-find", __VA_ARGS__)

namespace {

constexpr int kSide = 640;
constexpr float kMinScore = 0.35f;
constexpr int kMaxBoxes = 20;
constexpr float kPad = 114.0f / 255.0f;

const char* kNotStarted = "{\"ok\":false,\"reason\":\"not_started\"}";
const char* kBadFrame = "{\"ok\":false,\"reason\":\"bad_frame\"}";
const char* kInferFailed = "{\"ok\":false,\"reason\":\"infer_failed\"}";

struct Finder {
	std::shared_ptr<MNN::Interpreter> net;
	MNN::Session* session = nullptr;
	std::vector<std::string> labels;
	std::vector<float> input; // 3*640*640, NCHW
};

std::mutex gFindMutex;
std::unique_ptr<Finder> gFind;

std::string jstr(JNIEnv* env, jstring s) {
	if (!s) return {};
	const char* c = env->GetStringUTFChars(s, nullptr);
	std::string out = c ? c : "";
	if (c) env->ReleaseStringUTFChars(s, c);
	return out;
}

std::string jsonEscape(const std::string& s) {
	std::string o;
	o.reserve(s.size() + 2);
	for (unsigned char c : s) {
		if (c == '"' || c == '\\') { o += '\\'; o += (char)c; }
		else if (c < 0x20) { char b[8]; std::snprintf(b, sizeof b, "\\u%04x", c); o += b; }
		else o += (char)c;
	}
	return o;
}

bool startLocked(const std::string& modelPath, const std::string& labelsPath) {
	std::ifstream lf(labelsPath);
	if (!lf) { FERR("find_start: labels missing: %s", labelsPath.c_str()); return false; }
	std::vector<std::string> labels;
	for (std::string line; std::getline(lf, line);) {
		if (!line.empty() && line.back() == '\r') line.pop_back();
		labels.push_back(line);
	}
	while (!labels.empty() && labels.back().empty()) labels.pop_back();
	if (labels.size() < 2) { FERR("find_start: labels too short (%zu)", labels.size()); return false; }

	{
		std::ifstream mf(modelPath, std::ios::binary);
		if (!mf) { FERR("find_start: model missing: %s", modelPath.c_str()); return false; }
	}

	std::shared_ptr<MNN::Interpreter> net(MNN::Interpreter::createFromFile(modelPath.c_str()),
		MNN::Interpreter::destroy);
	if (!net) { FERR("find_start: createFromFile failed: %s", modelPath.c_str()); return false; }

	MNN::ScheduleConfig cfg;
	cfg.type = MNN_FORWARD_OPENCL;
	cfg.backupType = MNN_FORWARD_CPU;
	cfg.numThread = 4;
	MNN::Session* session = net->createSession(cfg);
	if (!session) {
		FLOG("find_start: OpenCL session failed, CPU fallback");
		cfg.type = MNN_FORWARD_CPU;
		session = net->createSession(cfg);
	}
	if (!session) { FERR("find_start: createSession failed"); return false; }

	MNN::Tensor* in = net->getSessionInput(session, "images");
	if (!in) { FERR("find_start: no input 'images'"); return false; }
	auto shape = in->shape();
	if (shape.size() != 4 || shape[0] != 1 || shape[1] != 3 || shape[2] != kSide || shape[3] != kSide) {
		net->resizeTensor(in, {1, 3, kSide, kSide});
		net->resizeSession(session);
	}
	MNN::Tensor* logits = net->getSessionOutput(session, "logits");
	MNN::Tensor* boxes = net->getSessionOutput(session, "boxes");
	if (!logits || !boxes) { FERR("find_start: missing output logits/boxes"); return false; }
	auto ls = logits->shape();
	auto bs = boxes->shape();
	if (ls.size() != 3 || bs.size() != 3 || bs[2] != 4 || ls[1] != bs[1]) {
		FERR("find_start: unexpected output shapes");
		return false;
	}
	if (ls[2] != (int)labels.size()) {
		FERR("find_start: logits classes %d != labels %zu", ls[2], labels.size());
		return false;
	}
	net->releaseModel();

	auto f = std::make_unique<Finder>();
	f->net = net;
	f->session = session;
	f->labels = std::move(labels);
	f->input.assign((size_t)3 * kSide * kSide, kPad);
	gFind = std::move(f);
	FLOG("find_start: ready, %zu labels", gFind->labels.size());
	return true;
}

struct Hit { int id; float score, x, y, w, h; };

std::string frameLocked(const uint8_t* rgb, int w, int h) {
	Finder& f = *gFind;
	// LETTERBOX: scale to fit 640, centre, pad 114 grey. Nearest-neighbour
	// sampling keeps this a single pass over the destination.
	const float r = std::min((float)kSide / w, (float)kSide / h);
	const int nw = std::min(kSide, std::max(1, (int)std::lround(w * r)));
	const int nh = std::min(kSide, std::max(1, (int)std::lround(h * r)));
	const int px = (kSide - nw) / 2;
	const int py = (kSide - nh) / 2;
	const size_t plane = (size_t)kSide * kSide;
	float* R = f.input.data();
	float* G = R + plane;
	float* B = G + plane;
	std::fill(f.input.begin(), f.input.end(), kPad);
	constexpr float inv = 1.0f / 255.0f;
	for (int y = 0; y < nh; ++y) {
		int sy = std::min(h - 1, (int)((y + 0.5f) / r));
		const uint8_t* row = rgb + (size_t)sy * w * 3;
		size_t o = (size_t)(y + py) * kSide + px;
		for (int x = 0; x < nw; ++x, ++o) {
			int sx = std::min(w - 1, (int)((x + 0.5f) / r));
			const uint8_t* p = row + (size_t)sx * 3;
			R[o] = p[0] * inv;
			G[o] = p[1] * inv;
			B[o] = p[2] * inv;
		}
	}

	MNN::Tensor* in = f.net->getSessionInput(f.session, "images");
	if (!in) return kInferFailed;
	MNN::Tensor host(in, MNN::Tensor::CAFFE);
	std::copy(f.input.begin(), f.input.end(), host.host<float>());
	in->copyFromHostTensor(&host);

	auto t0 = std::chrono::steady_clock::now();
	if (f.net->runSession(f.session) != MNN::NO_ERROR) return kInferFailed;

	MNN::Tensor* lt = f.net->getSessionOutput(f.session, "logits");
	MNN::Tensor* bt = f.net->getSessionOutput(f.session, "boxes");
	if (!lt || !bt) return kInferFailed;
	MNN::Tensor lh(lt, MNN::Tensor::CAFFE);
	MNN::Tensor bh(bt, MNN::Tensor::CAFFE);
	lt->copyToHostTensor(&lh);
	bt->copyToHostTensor(&bh);
	double ms = std::chrono::duration<double, std::milli>(std::chrono::steady_clock::now() - t0).count();

	const int Q = lh.shape()[1];
	const int C = lh.shape()[2];
	const float* L = lh.host<float>();
	const float* Bx = bh.host<float>();
	std::vector<Hit> hits;
	for (int q = 0; q < Q; ++q) {
		const float* row = L + (size_t)q * C;
		int best = 0;
		for (int c = 1; c < C; ++c) if (row[c] > row[best]) best = c;
		if (best == 0) continue;
		float s = 1.0f / (1.0f + std::exp(-row[best]));
		if (!(s >= kMinScore)) continue;
		const float* b = Bx + (size_t)q * 4;
		// cxcywh on the 640 letterbox -> x,y,w,h top-left in the original, [0,1].
		float cx = b[0] * kSide - px, cy = b[1] * kSide - py;
		float bw = b[2] * kSide, bhh = b[3] * kSide;
		float x0 = std::clamp((cx - bw * 0.5f) / nw, 0.0f, 1.0f);
		float y0 = std::clamp((cy - bhh * 0.5f) / nh, 0.0f, 1.0f);
		float x1 = std::clamp((cx + bw * 0.5f) / nw, 0.0f, 1.0f);
		float y1 = std::clamp((cy + bhh * 0.5f) / nh, 0.0f, 1.0f);
		if (x1 <= x0 || y1 <= y0) continue;
		hits.push_back({best, s, x0, y0, x1 - x0, y1 - y0});
	}
	std::sort(hits.begin(), hits.end(), [](const Hit& a, const Hit& b) { return a.score > b.score; });
	if ((int)hits.size() > kMaxBoxes) hits.resize(kMaxBoxes);

	std::string out;
	char buf[256];
	std::snprintf(buf, sizeof buf, "{\"ok\":true,\"ms\":%.1f,\"boxes\":[", ms);
	out += buf;
	for (size_t i = 0; i < hits.size(); ++i) {
		const Hit& k = hits[i];
		const std::string name = k.id < (int)f.labels.size() ? f.labels[k.id] : std::string();
		if (i) out += ',';
		out += "{\"label\":\"" + jsonEscape(name) + "\"";
		std::snprintf(buf, sizeof buf, ",\"id\":%d,\"score\":%.4f,\"x\":%.5f,\"y\":%.5f,\"w\":%.5f,\"h\":%.5f}",
			k.id, k.score, k.x, k.y, k.w, k.h);
		out += buf;
	}
	out += "]}";
	return out;
}

} // namespace

extern "C" {

JNIEXPORT jboolean JNICALL
Java_com_ix64_hexy_mnn_IxMnnNative_nativeFindStart(JNIEnv* env, jobject, jstring model, jstring labels) {
	std::lock_guard<std::mutex> g(gFindMutex);
	if (gFind) return JNI_TRUE;
	try {
		return startLocked(jstr(env, model), jstr(env, labels)) ? JNI_TRUE : JNI_FALSE;
	} catch (...) {
		FERR("find_start: exception");
		gFind.reset();
		return JNI_FALSE;
	}
}

JNIEXPORT jboolean JNICALL
Java_com_ix64_hexy_mnn_IxMnnNative_nativeFindReady(JNIEnv*, jobject) {
	std::lock_guard<std::mutex> g(gFindMutex);
	return gFind ? JNI_TRUE : JNI_FALSE;
}

JNIEXPORT jstring JNICALL
Java_com_ix64_hexy_mnn_IxMnnNative_nativeFindFrame(JNIEnv* env, jobject, jbyteArray rgb, jint w, jint h) {
	std::lock_guard<std::mutex> g(gFindMutex);
	if (!gFind) return env->NewStringUTF(kNotStarted);
	if (!rgb || w <= 0 || h <= 0 || (int64_t)env->GetArrayLength(rgb) < (int64_t)w * h * 3)
		return env->NewStringUTF(kBadFrame);
	jbyte* data = env->GetByteArrayElements(rgb, nullptr);
	if (!data) return env->NewStringUTF(kBadFrame);
	std::string out;
	try {
		out = frameLocked(reinterpret_cast<const uint8_t*>(data), w, h);
	} catch (...) {
		out = kInferFailed;
	}
	env->ReleaseByteArrayElements(rgb, data, JNI_ABORT);
	return env->NewStringUTF(out.c_str());
}

JNIEXPORT void JNICALL
Java_com_ix64_hexy_mnn_IxMnnNative_nativeFindStop(JNIEnv*, jobject) {
	std::lock_guard<std::mutex> g(gFindMutex);
	if (gFind && gFind->net && gFind->session) gFind->net->releaseSession(gFind->session);
	gFind.reset();
}

} // extern "C"
