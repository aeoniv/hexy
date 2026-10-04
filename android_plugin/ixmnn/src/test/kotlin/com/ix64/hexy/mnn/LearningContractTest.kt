package com.ix64.hexy.mnn

import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class LearningContractTest {
	@Test
	fun inferenceOnlyBuildReportsTrainerUnavailable() {
		val root = JSONObject(LearningContract.capabilities(nativeRuntimeLoaded = true))
		assertEquals(1, root.getInt("schema_version"))
		assertEquals("ixmnn", root.getString("provider"))
		// The stray "ixmnn/8" (the plugin answers ixmnn/9): pinned to the one constant.
		assertEquals(PLUGIN_VERSION, root.getString("plugin_version"))
		assertFalse(root.getBoolean("available"))
		assertEquals("mnn_train_runtime_missing", root.getString("reason_code"))

		val runtime = root.getJSONObject("runtime")
		assertTrue(runtime.getBoolean("native_runtime_loaded"))
		assertEquals("3.6.1", runtime.getString("mnn_header_version"))
		assertFalse(runtime.getBoolean("train_runtime_linked"))
		assertFalse(runtime.getBoolean("trainer_bridge_implemented"))

		val hashes = root.getJSONObject("artifact_contract").getJSONArray("requires_hashes")
		assertEquals("artifact_sha256", hashes.getString(0))
		assertEquals("model_sha256", hashes.getString(1))
		assertEquals("feature_manifest_sha256", hashes.getString(2))
	}

	@Test
	fun trainAndCancelRejectWithoutInventingJobs() {
		for ((operation, argument) in listOf("learning_train" to true, "learning_cancel" to false)) {
			val root = JSONObject(LearningContract.unavailable(operation, argument))
			assertFalse(root.getBoolean("ok"))
			assertEquals(operation, root.getString("operation"))
			assertEquals("mnn_train_runtime_missing", root.getJSONObject("error").getString("code"))
			assertFalse(root.has("job_id"))
			assertFalse(root.has("candidate_id"))
		}
	}
}
