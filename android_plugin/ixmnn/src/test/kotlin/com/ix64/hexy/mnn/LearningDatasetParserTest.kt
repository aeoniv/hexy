package com.ix64.hexy.mnn

import org.json.JSONArray
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.nio.file.Files

internal object LearningTestFixture {
    // feature_manifest_sha256 is now natively verified against the actual
    // feature_manifest bytes (see LearningDatasetParser.parseTraining), so the
    // fixture must use the real computed hash rather than an arbitrary constant.
    val FEATURE_SHA: String by lazy {
        LearningDatasetParser.sha256(LearningDatasetParser.canonicalJsonBytes(featureManifest()))
    }
    const val MODEL_SHA = "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"
    const val DATASET_SHA = "cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc"

    fun request(filesDir: File): JSONObject {
        val evidence = JSONObject()
        listOf(
            Triple("train-a", "group-train-a", "left"),
            Triple("train-b", "group-train-b", "right"),
            Triple("validation-a", "group-validation-a", "left"),
            Triple("validation-b", "group-validation-b", "right"),
        ).forEachIndexed { index, item ->
            val tensor = File(filesDir, "learning/v1/skill/capture/${item.first}.f32")
            tensor.parentFile!!.mkdirs()
            val values = FloatArray(LearningDatasetParser.VALUES_PER_SAMPLE) {
                (index + 1).toFloat()
            }
            val bytes = ByteBuffer.allocate(LearningDatasetParser.TENSOR_BYTES)
                .order(ByteOrder.LITTLE_ENDIAN)
            values.forEach(bytes::putFloat)
            tensor.writeBytes(bytes.array())
            evidence.put(item.first, JSONObject()
                .put("evidence_id", item.first)
                .put("recording_group_id", item.second)
                .put("schema_id", LearningDatasetParser.SCHEMA_ID)
                .put("feature_manifest_hash", FEATURE_SHA)
                .put("label", item.third)
                .put("provenance", "live")
                .put("unit_fixture", false)
                .put("tensor_ref", tensor.absolutePath)
                .put("tensor_sha256", LearningDatasetParser.sha256(bytes.array())))
        }
        return JSONObject()
            .put("candidate_id", "candidate-1")
            .put("revision_id", "revision-1")
            .put("dataset_hash", DATASET_SHA)
            .put("model_sha256", MODEL_SHA)
            .put("feature_manifest_sha256", FEATURE_SHA)
            .put("feature_manifest", featureManifest())
            .put("model_manifest", JSONObject()
                .put("architecture_id", LearningDatasetParser.ARCHITECTURE_ID)
                .put("labels", JSONArray(listOf("left", "right"))))
            .put("split", JSONObject()
                .put("training", JSONArray(listOf("train-a", "train-b")))
                .put("validation", JSONArray(listOf("validation-a", "validation-b"))))
            .put("evidence", evidence)
    }

    fun featureManifest(): JSONObject = JSONObject()
        .put("schema_id", LearningDatasetParser.SCHEMA_ID)
        .put("dtype", "float32_le")
        .put("layout", "CT1")
        .put("shape", JSONArray(listOf(9, 100, 1)))
        .put("target_hz", 50)
        .put("sample_count", 100)
        .put("channels", JSONArray(listOf(
            "linear_accel_x", "linear_accel_y", "linear_accel_z",
            "gyro_x", "gyro_y", "gyro_z",
            "gravity_unit_x", "gravity_unit_y", "gravity_unit_z",
        )))
        .put("normalization_id", LearningDatasetParser.NORMALIZATION_ID)
}

class LearningDatasetParserTest {
    @Test
    fun rejectsTensorPathEscape() = withTempDir { filesDir ->
        val request = LearningTestFixture.request(filesDir)
        val escaped = File(filesDir.parentFile, "escaped.f32")
        escaped.writeBytes(ByteArray(LearningDatasetParser.TENSOR_BYTES))
        request.getJSONObject("evidence").getJSONObject("train-a")
            .put("tensor_ref", escaped.absolutePath)
            .put("tensor_sha256", LearningDatasetParser.sha256(escaped.readBytes()))

        assertFailure("tensor_path_escape") {
            LearningDatasetParser.parseTraining(request.toString(), filesDir)
        }
    }

    @Test
    fun rejectsTensorHashMismatch() = withTempDir { filesDir ->
        val request = LearningTestFixture.request(filesDir)
        request.getJSONObject("evidence").getJSONObject("train-a")
            .put("tensor_sha256", "0".repeat(64))

        assertFailure("tensor_hash_mismatch") {
            LearningDatasetParser.parseTraining(request.toString(), filesDir)
        }
    }

    @Test
    fun rejectsSplitOverlapAndTestKey() = withTempDir { filesDir ->
        val overlapping = LearningTestFixture.request(filesDir)
        overlapping.getJSONObject("split").getJSONArray("validation").put("train-a")
        assertFailure("split_overlap") {
            LearningDatasetParser.parseTraining(overlapping.toString(), filesDir)
        }

        val testSplit = LearningTestFixture.request(filesDir)
        testSplit.getJSONObject("split").put("test", JSONArray())
        assertFailure("invalid_split_keys") {
            LearningDatasetParser.parseTraining(testSplit.toString(), filesDir)
        }
    }

    @Test
    fun decodesOnlyBoundedTrainAndValidationTensors() = withTempDir { filesDir ->
        val parsed = LearningDatasetParser.parseTraining(
            LearningTestFixture.request(filesDir).toString(), filesDir,
        )
        assertEquals(2, parsed.classCount)
        assertEquals(2 * LearningDatasetParser.VALUES_PER_SAMPLE, parsed.trainValues.size)
        assertEquals(2 * LearningDatasetParser.VALUES_PER_SAMPLE, parsed.validationValues.size)
        assertTrue(parsed.artifactFile.absolutePath.contains("candidate-1"))
    }

    @Test
    fun canonicalizesSupportedTrainingConfig() = withTempDir { filesDir ->
        val request = LearningTestFixture.request(filesDir).put("training_config", JSONObject()
            .put("seed", 2_147_483_647L)
            .put("max_epochs", 50)
            .put("max_steps", 2_000)
            .put("batch_size", 32)
            .put("patience", 50)
            .put("max_duration_ms", 120_000)
            .put("learning_rate", 1.0)
            .put("beta1", 0.9)
            .put("beta2", 0.999)
            .put("epsilon", 0.01)
            .put("l2_weight_penalty", 1.0))

        val parsed = LearningDatasetParser.parseTraining(request.toString(), filesDir)
        val canonical = JSONObject(parsed.configJson)
        assertEquals(11, canonical.length())
        assertEquals(2_147_483_647L, canonical.getLong("seed"))
        assertEquals(50L, canonical.getLong("max_epochs"))
        assertEquals(0.9, canonical.getDouble("beta1"), 0.0)
    }

    @Test
    fun rejectsFeatureManifestHashMismatch() = withTempDir { filesDir ->
        val request = LearningTestFixture.request(filesDir)
            .put("feature_manifest_sha256", "0".repeat(64))
        assertFailure("feature_manifest_hash_mismatch") {
            LearningDatasetParser.parseTraining(request.toString(), filesDir)
        }
    }

    @Test
    fun canonicalizesOptInAugmentationConfig() = withTempDir { filesDir ->
        val request = LearningTestFixture.request(filesDir).put("training_config", JSONObject()
            .put("augmentation_enabled", true)
            .put("augmentation_max_shift_samples", 5)
            .put("augmentation_min_amplitude_scale", 0.9)
            .put("augmentation_max_amplitude_scale", 1.1)
            .put("augmentation_noise_sigma", 0.01))

        val parsed = LearningDatasetParser.parseTraining(request.toString(), filesDir)
        val canonical = JSONObject(parsed.configJson)
        assertEquals(true, canonical.getBoolean("augmentation_enabled"))
        assertEquals(5L, canonical.getLong("augmentation_max_shift_samples"))
        assertEquals(0.9, canonical.getDouble("augmentation_min_amplitude_scale"), 0.0)
        assertEquals(1.1, canonical.getDouble("augmentation_max_amplitude_scale"), 0.0)
        assertEquals(0.01, canonical.getDouble("augmentation_noise_sigma"), 0.0)
    }

    @Test
    fun defaultTrainingConfigOmitsAugmentation() = withTempDir { filesDir ->
        val parsed = LearningDatasetParser.parseTraining(
            LearningTestFixture.request(filesDir).toString(), filesDir,
        )
        val canonical = JSONObject(parsed.configJson)
        assertTrue(!canonical.has("augmentation_enabled"))
    }

    @Test
    fun rejectsUnsafeTrainingConfigValuesAndUnknownKeys() = withTempDir { filesDir ->
        listOf(
            JSONObject().put("max_epochs", 1.5),
            JSONObject().put("max_steps", true),
            JSONObject().put("max_duration_ms", 120_001),
            JSONObject().put("learning_rate", 0.0),
            JSONObject().put("beta1", 1.0),
            JSONObject().put("epsilon", "1e-8"),
            JSONObject().put("unknown", 1),
            JSONObject().put("augmentation_enabled", "yes"),
            JSONObject().put("augmentation_max_shift_samples", 21),
            JSONObject().put("augmentation_min_amplitude_scale", 0.0),
            JSONObject().put("augmentation_max_amplitude_scale", 3.5),
            JSONObject().put("augmentation_noise_sigma", -0.1),
        ).forEach { config ->
            val request = LearningTestFixture.request(filesDir)
                .put("training_config", config)
            assertFailure("invalid_training_config") {
                LearningDatasetParser.parseTraining(request.toString(), filesDir)
            }
        }
    }

    private fun assertFailure(code: String, block: () -> Unit) {
        try {
            block()
            throw AssertionError("Expected LearningRequestException($code)")
        } catch (error: LearningRequestException) {
            assertEquals(code, error.code)
        }
    }

    private fun withTempDir(block: (File) -> Unit) {
        val directory = Files.createTempDirectory("hexy-learning-parser").toFile()
        try {
            block(directory)
        } finally {
            directory.deleteRecursively()
        }
    }
}
