package com.ix64.hexy.mnn

/**
 * Raw JNI surface over ixmnn_jni.cpp for Alibaba MNN inference.
 */
internal object IxMnnNative {
	external fun nativeLearningCapabilities(): String
	external fun nativeLearningCreateJob(
		trainValues: FloatArray,
		trainLabels: IntArray,
		validationValues: FloatArray,
		validationLabels: IntArray,
		classCount: Int,
		artifactPath: String,
		configJson: String,
	): Long
	external fun nativeLearningRunJob(handle: Long): String
	external fun nativeLearningCancelJob(handle: Long): Boolean
	external fun nativeLearningReleaseJob(handle: Long)
	external fun nativeLearningPredict(artifactPath: String, values: FloatArray): String

	@Volatile
	@JvmStatic
	var learningProgressSink: ((Long, String) -> Unit)? = null

	@JvmStatic
	fun onLearningProgress(handle: Long, resultJson: String) {
		learningProgressSink?.invoke(handle, resultJson)
	}

	external fun nativeEmbeddingCreate(configPath: String): Long
	external fun nativeEmbeddingDim(handle: Long): Int
	external fun nativeEmbed(handle: Long, text: String): FloatArray
	external fun nativeEmbeddingRelease(handle: Long)

	external fun nativeLlmCreate(configPath: String): Long
	external fun nativeChat(handle: Long, prompt: String, maxTokens: Int, expectVersion: Int): String
	external fun nativeChatStream(handle: Long, prompt: String, maxTokens: Int, expectVersion: Int): ByteArray

	@Volatile
	@JvmStatic
	var tokenSink: ((String) -> Unit)? = null

	@JvmStatic
	fun onChatToken(utf8: ByteArray) {
		if (utf8.isEmpty()) return
		tokenSink?.invoke(String(utf8, Charsets.UTF_8))
	}

	external fun nativeLlmRelease(handle: Long)

	// --- THE ENGINE SURFACE ---------------------------------------------------
	//
	// MNN's own `llm.hpp`, handed straight through: tokenizer_encode/decode,
	// apply_chat_template, set_config for sampling, getContext() for the
	// counters and getCurrentHistory/eraseHistory for the kv-cache window.
	// Worker thread only, like everything else in here.

	external fun nativeTokenize(handle: Long, text: String): IntArray
	external fun nativeDetokenize(handle: Long, tokenId: Int): String
	external fun nativeGetPerf(handle: Long): String
	external fun nativeSetSampling(handle: Long, temperature: Float, topP: Float, repetitionPenalty: Float): Boolean
	external fun nativeHistoryCount(handle: Long): Int
	external fun nativeEraseHistory(handle: Long, begin: Int, end: Int): Boolean
	external fun nativeApplyTemplate(handle: Long, prompt: String): String

	// --- Q6: the six-bit cube -------------------------------------------------
	//
	// One state p[64] over the 64 hexagrams, living in q6/q6.cpp beside the Qwen
	// decode loop that reads it as a prior. No handle: there is exactly one cube.

	external fun nativeQ6Reset(bits: Int)
	external fun nativeQ6Inject(bits: Int)
	external fun nativeQ6Uniform()
	external fun nativeQ6Anchor(bits: Int, amount: Float)
	external fun nativeQ6Step(bias: FloatArray, t: Float, beta: Float)
	external fun nativeQ6State(): FloatArray
	external fun nativeQ6SetState(state: FloatArray)
	external fun nativeQ6Argmax(): Int
	external fun nativeQ6Tension(): Float
	external fun nativeQ6BestNeighbour(bits: Int): Int
	external fun nativeQ6Embed(): FloatArray
	external fun nativeQ6SetPriorWeight(w: Float)
	external fun nativeQ6PriorWeight(): Float
	external fun nativeQ6SetFigureWords(words: Array<String>, version: Int)

	// The cast version stamped on the current figure-word push, and how many
	// times a chat has asked for one the cube did not have.
	external fun nativeQ6PriorMismatches(): Int
	external fun nativeQ6FigureVersion(): Int

	// --- FFBRAIN: the N7 sparse rate network ----------------------------------
	//
	// ONE network, like the cube: no handle. Lives in ffbrain/ffbrain.cpp, pure
	// C++17, bit-exact against tests/golden/ffbrain_fixture.json. A step walks
	// nnz edges, so unlike the Q6 calls these are posted to the worker thread by
	// IxMnn.kt -- the native side takes no lock and relies on that.

	external fun nativeFfbrainLoad(dir: String): Boolean
	external fun nativeFfbrainStep(input: FloatArray, dtMs: Float): FloatArray

	// N10 step 4: `frames` steps of the same input from a reset potential, the
	// rates after the last one. The living brain's own `v` is put back by the
	// native side, so an encode does not wipe the frame the creature is on.
	external fun nativeFfbrainEncode(input: FloatArray, frames: Int, dtMs: Float): FloatArray
	external fun nativeFfbrainCount(): Int
	external fun nativeFfbrainRelease()

	// --- FIND: the wide finder (N11 step 2b) ----------------------------------
	//
	// D-FINE-S / Objects365 in find.cpp. ONE interpreter, no handle; the native
	// side holds its own mutex, so these are safe from any thread.

	external fun nativeFindStart(modelPath: String, labelsPath: String): Boolean
	external fun nativeFindReady(): Boolean
	external fun nativeFindFrame(rgb: ByteArray, width: Int, height: Int): String
	external fun nativeFindStop()
}
