package com.ix64.hexy.mnn

import org.json.JSONArray
import org.json.JSONObject

/** JSON boundary shared with the engine-independent learning coordinator. */
internal object LearningContract {
	private const val MNN_VERSION = "3.6.1"
	private const val MNN_REVISION = "d407447ed56c4121a11ccbd266dc184ca1ead0c2"
	private const val MISSING = "mnn_train_runtime_missing"

	fun capabilities(
		nativeRuntimeLoaded: Boolean,
		reasonCode: String = MISSING
	): String = JSONObject()
		.put("schema_version", 1)
		.put("provider", "ixmnn")
		.put("plugin_version", PLUGIN_VERSION)
		.put("available", false)
		.put("reason_code", reasonCode)
		.put("reason", reason(reasonCode))
		.put("runtime", JSONObject()
			.put("native_runtime_loaded", nativeRuntimeLoaded)
			.put("mnn_header_version", MNN_VERSION)
			.put("mnn_source_revision", MNN_REVISION)
			.put("train_runtime_linked", false)
			.put("trainer_bridge_implemented", false))
		.put("backends", JSONArray())
		.put("schemas", JSONArray())
		.put("operators", JSONArray())
		.put("artifact_contract", JSONObject()
			.put("requires_update_count", true)
			.put("requires_hashes", JSONArray(listOf(
				"artifact_sha256",
				"model_sha256",
				"feature_manifest_sha256"
			))))
		.toString()

	fun unavailable(operation: String, argumentPresent: Boolean): String = JSONObject()
		.put("ok", false)
		.put("operation", operation)
		.put("argument_present", argumentPresent)
		.put("error", JSONObject()
			.put("code", MISSING)
			.put("message", reason(MISSING)))
		.toString()

	private fun reason(code: String): String = when (code) {
		MISSING -> "This build contains MNN inference libraries but no pinned MNNTrain runtime."
		"native_capability_symbol_missing" -> "The loaded native bridge does not expose the versioned learning capability symbol."
		else -> "Native learning is unavailable in this build."
	}
}
