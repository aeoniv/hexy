package com.ix64.hexy.mnn

import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.security.MessageDigest

internal class LearningRequestException(
    val code: String,
    message: String,
) : IllegalArgumentException(message)

internal data class ParsedLearningDataset(
    val candidateId: String,
    val revisionId: String,
    val datasetHash: String,
    val modelSha256: String,
    val featureManifestSha256: String,
    val classCount: Int,
    val trainValues: FloatArray,
    val trainLabels: IntArray,
    val validationValues: FloatArray,
    val validationLabels: IntArray,
    val learningRoot: File,
    val artifactFile: File,
    val configJson: String,
)

internal data class ParsedLearningPrediction(
    val artifactFile: File,
    val values: FloatArray,
    val echo: Map<String, String>,
)

internal object LearningDatasetParser {
    const val SCHEMA_ID = "motion.temporal.v1"
    const val ARCHITECTURE_ID = "ix64.temporal-cnn.v1"
    const val NORMALIZATION_ID = "per-channel-population-v1"
    const val VALUES_PER_SAMPLE = 900
    const val TENSOR_BYTES = VALUES_PER_SAMPLE * 4
    const val MAX_EXAMPLES_PER_SPLIT = 4_096
    const val MAX_ARTIFACT_BYTES = 16L * 1024L * 1024L
    private const val MAX_REQUEST_CHARS = 8 * 1024 * 1024
    private val SAFE_ID = Regex("^[A-Za-z0-9_-]{1,128}$")
    private val SHA256 = Regex("^[0-9a-fA-F]{64}$")
    private val ACCEPTED_PROVENANCE = setOf("live", "recording_heldout")
    private val TRAINING_CONFIG_KEYS = setOf(
        "seed", "max_epochs", "max_steps", "batch_size", "patience",
        "max_duration_ms", "learning_rate", "beta1", "beta2", "epsilon",
        "l2_weight_penalty",
        // Opt-in, default-off train-time augmentation (never applied to
        // validation/test). Omitting these keeps augmentation disabled.
        "augmentation_enabled", "augmentation_max_shift_samples",
        "augmentation_min_amplitude_scale", "augmentation_max_amplitude_scale",
        "augmentation_noise_sigma",
    )
    private val CHANNEL_ORDER = listOf(
        "linear_accel_x", "linear_accel_y", "linear_accel_z",
        "gyro_x", "gyro_y", "gyro_z",
        "gravity_unit_x", "gravity_unit_y", "gravity_unit_z",
    )

    fun parseTraining(requestJson: String, filesDir: File): ParsedLearningDataset {
        val request = parseObject(requestJson)
        val candidateId = requiredSafeId(request, "candidate_id")
        val revisionId = requiredSafeId(request, "revision_id")
        val datasetHash = requiredSha(request, "dataset_hash")
        val modelSha = requiredSha(request, "model_sha256")
        val featureSha = requiredSha(request, "feature_manifest_sha256")

        val featureManifest = request.objectValue("feature_manifest")
        validateFeatureManifest(featureManifest)
        // feature_manifest_sha256 is presented to native/GDScript callers as a verified
        // fact, not an echo: the manifest bytes are present in this request, so we hash
        // the canonical (key-sorted) serialization ourselves and fail the request if the
        // caller's declared hash does not match what was actually supplied.
        val computedFeatureManifestSha = sha256(canonicalJsonBytes(featureManifest))
        if (!computedFeatureManifestSha.equals(featureSha, ignoreCase = true)) {
            fail("feature_manifest_hash_mismatch",
                "feature_manifest_sha256 does not match the supplied feature_manifest bytes.")
        }
        val modelManifest = request.objectValue("model_manifest")
        if (modelManifest.optString("architecture_id") != ARCHITECTURE_ID) {
            fail("architecture_mismatch", "Only $ARCHITECTURE_ID is accepted.")
        }
        val labels = stringArray(modelManifest.arrayValue("labels"), "labels")
        if (labels.size !in 2..32 || labels.toSet().size != labels.size ||
            labels.any { it.isBlank() }) {
            fail("invalid_labels", "Model labels must contain 2..32 unique names.")
        }
        val labelIndices = labels.withIndex().associate { it.value to it.index }

        val split = request.objectValue("split")
        val splitKeys = buildSet {
            val keys = split.keys()
            while (keys.hasNext()) add(keys.next())
        }
        if (splitKeys != setOf("training", "validation")) {
            fail("invalid_split_keys", "Only training and validation split keys are accepted.")
        }
        val trainingIds = idArray(split.arrayValue("training"), "training")
        val validationIds = idArray(split.arrayValue("validation"), "validation")
        val overlap = trainingIds.toSet().intersect(validationIds.toSet())
        if (overlap.isNotEmpty()) {
            fail("split_overlap", "An evidence id occurs in both training and validation.")
        }

        val evidence = request.objectValue("evidence")
        val referencedIds = (trainingIds + validationIds).toSet()
        val suppliedIds = buildSet {
            val keys = evidence.keys()
            while (keys.hasNext()) add(keys.next())
        }
        if (suppliedIds != referencedIds) {
            fail("evidence_scope_mismatch",
                "Evidence must contain exactly the training and validation references.")
        }

        val canonicalFilesDir = filesDir.canonicalFile
        val learningRoot = File(canonicalFilesDir, "learning").canonicalFile
        if (!isStrictChild(learningRoot, canonicalFilesDir)) {
            fail("learning_root_escape", "Learning root escapes app-private files storage.")
        }
        val training = decodeSplit(
            trainingIds, evidence, labelIndices, learningRoot, featureSha,
        )
        val validation = decodeSplit(
            validationIds, evidence, labelIndices, learningRoot, featureSha,
        )
        requireEveryClass(training.labels, labels.size, "training")
        requireEveryClass(validation.labels, labels.size, "validation")
        if (training.recordingGroups.intersect(validation.recordingGroups).isNotEmpty()) {
            fail("recording_group_leakage",
                "A recording group occurs in both training and validation.")
        }

        val artifactDirectory = File(
            learningRoot,
            "v1${File.separator}$candidateId${File.separator}artifacts",
        ).canonicalFile
        if (!isStrictChild(artifactDirectory, learningRoot)) {
            fail("artifact_path_escape", "Artifact directory escapes app-private learning storage.")
        }
        if (!artifactDirectory.exists() && !artifactDirectory.mkdirs()) {
            fail("artifact_directory_failure", "Artifact directory could not be created.")
        }
        val canonicalArtifactDirectory = artifactDirectory.canonicalFile
        if (!isStrictChild(canonicalArtifactDirectory, learningRoot)) {
            fail("artifact_path_escape", "Artifact directory escapes app-private learning storage.")
        }
        val artifactFile = File(canonicalArtifactDirectory, "$revisionId.mnn").canonicalFile
        if (!isStrictChild(artifactFile, learningRoot)) {
            fail("artifact_path_escape", "Artifact path escapes app-private learning storage.")
        }
        if (artifactFile.exists()) {
            fail("immutable_artifact_collision", "The candidate artifact already exists.")
        }

        val configJson = canonicalTrainingConfig(request).toString()
        return ParsedLearningDataset(
            candidateId = candidateId,
            revisionId = revisionId,
            datasetHash = datasetHash,
            modelSha256 = modelSha,
            featureManifestSha256 = featureSha,
            classCount = labels.size,
            trainValues = training.values,
            trainLabels = training.labels,
            validationValues = validation.values,
            validationLabels = validation.labels,
            learningRoot = learningRoot,
            artifactFile = artifactFile,
            configJson = configJson,
        )
    }

    fun parsePrediction(requestJson: String, filesDir: File): ParsedLearningPrediction {
        val request = parseObject(requestJson)
        if (request.optString("schema_id") != SCHEMA_ID) {
            fail("schema_mismatch", "Only $SCHEMA_ID is accepted.")
        }
        val artifactSha = requiredSha(request, "artifact_sha256")
        val canonicalFilesDir = filesDir.canonicalFile
        val learningRoot = File(canonicalFilesDir, "learning").canonicalFile
        if (!isStrictChild(learningRoot, canonicalFilesDir)) {
            fail("learning_root_escape", "Learning root escapes app-private files storage.")
        }
        val path = request.optString("artifact_path", "")
        if (path.isBlank()) fail("missing_artifact_path", "artifact_path is required.")
        val artifact = File(path).canonicalFile
        if (!isStrictChild(artifact, learningRoot) || !artifact.isFile) {
            fail("artifact_path_escape", "Artifact must be a file under app-private learning storage.")
        }
        if (artifact.length() !in 1..MAX_ARTIFACT_BYTES) {
            fail("invalid_artifact_size", "Artifact is empty or exceeds the bounded model size.")
        }
        if (!sha256(artifact).equals(artifactSha, ignoreCase = true)) {
            fail("artifact_hash_mismatch", "Artifact bytes do not match artifact_sha256.")
        }
        val valuesJson = request.arrayValue("values")
        if (valuesJson.length() != VALUES_PER_SAMPLE) {
            fail("invalid_tensor_size", "Prediction input must contain exactly 900 values.")
        }
        val values = FloatArray(VALUES_PER_SAMPLE)
        for (index in values.indices) {
            val value = try {
                valuesJson.getDouble(index)
            } catch (_: Throwable) {
                fail("invalid_tensor_value", "Prediction input contains a non-number.")
            }
            if (!value.isFinite()) {
                fail("invalid_tensor_value", "Prediction input contains a non-finite value.")
            }
            values[index] = value.toFloat()
            if (!values[index].isFinite()) {
                fail("invalid_tensor_value", "Prediction input exceeds float32 range.")
            }
        }
        val echo = linkedMapOf(
            "candidate_id" to requiredSafeId(request, "candidate_id"),
            "revision_id" to requiredSafeId(request, "revision_id"),
            "artifact_sha256" to artifactSha.lowercase(),
            "model_sha256" to requiredSha(request, "model_sha256").lowercase(),
            "feature_manifest_sha256" to requiredSha(request, "feature_manifest_sha256").lowercase(),
            "schema_id" to SCHEMA_ID,
        )
        return ParsedLearningPrediction(artifact, values, echo)
    }

    // Deterministic, key-sorted JSON serialization so the same logical manifest always
    // hashes to the same bytes regardless of the caller's field order.
    fun canonicalJsonBytes(value: JSONObject): ByteArray = canonicalJson(value).toByteArray(Charsets.UTF_8)

    private fun canonicalJson(value: Any?): String = when (value) {
        null, JSONObject.NULL -> "null"
        is JSONObject -> {
            val keys = value.keys().asSequence().sorted().toList()
            keys.joinToString(",", "{", "}") { key ->
                "${jsonString(key)}:${canonicalJson(value.get(key))}"
            }
        }
        is JSONArray -> (0 until value.length()).joinToString(",", "[", "]") { index ->
            canonicalJson(value.get(index))
        }
        is String -> jsonString(value)
        is Boolean -> value.toString()
        is Int, is Long -> value.toString()
        is Double, is Float -> {
            val number = (value as Number).toDouble()
            if (!number.isFinite()) fail("invalid_feature_manifest", "Feature manifest contains a non-finite number.")
            if (number == kotlin.math.floor(number) && kotlin.math.abs(number) < 1e15) {
                number.toLong().toString()
            } else {
                number.toString()
            }
        }
        else -> jsonString(value.toString())
    }

    private fun jsonString(text: String): String = JSONObject.quote(text)

    fun sha256(bytes: ByteArray): String = MessageDigest.getInstance("SHA-256")
        .digest(bytes).joinToString("") { "%02x".format(it) }

    fun sha256(file: File): String {
        val digest = MessageDigest.getInstance("SHA-256")
        file.inputStream().buffered().use { input ->
            val buffer = ByteArray(DEFAULT_BUFFER_SIZE)
            while (true) {
                val count = input.read(buffer)
                if (count < 0) break
                if (count > 0) digest.update(buffer, 0, count)
            }
        }
        return digest.digest().joinToString("") { "%02x".format(it) }
    }

    private data class DecodedSplit(
        val values: FloatArray,
        val labels: IntArray,
        val recordingGroups: Set<String>,
    )

    private fun decodeSplit(
        ids: List<String>,
        evidence: JSONObject,
        labelIndices: Map<String, Int>,
        learningRoot: File,
        featureManifestSha: String,
    ): DecodedSplit {
        val values = FloatArray(ids.size * VALUES_PER_SAMPLE)
        val labels = IntArray(ids.size)
        val recordingGroups = linkedSetOf<String>()
        ids.forEachIndexed { sampleIndex, evidenceId ->
            val record = evidence.optJSONObject(evidenceId)
                ?: fail("missing_evidence", "Split references missing evidence $evidenceId.")
            if (record.optString("evidence_id") != evidenceId) {
                fail("evidence_identity_mismatch", "Evidence map key does not match evidence_id.")
            }
            if (record.optString("schema_id") != SCHEMA_ID) {
                fail("schema_mismatch", "Evidence $evidenceId uses another schema.")
            }
            if (!record.optString("feature_manifest_hash", "")
                    .equals(featureManifestSha, ignoreCase = true)) {
                fail("feature_manifest_mismatch",
                    "Evidence $evidenceId belongs to another feature manifest.")
            }
            val recordingGroup = record.optString("recording_group_id", "")
            if (!SAFE_ID.matches(recordingGroup)) {
                fail("invalid_recording_group", "Evidence recording_group_id is invalid.")
            }
            recordingGroups += recordingGroup
            if (record.optString("provenance") !in ACCEPTED_PROVENANCE) {
                fail("invalid_provenance", "Evidence $evidenceId has unsupported provenance.")
            }
            if (record.opt("unit_fixture") !is Boolean || record.optBoolean("unit_fixture")) {
                fail("unit_fixture_rejected", "Unit fixtures cannot train a real candidate.")
            }
            val label = record.optString("label", "")
            labels[sampleIndex] = labelIndices[label]
                ?: fail("label_absent", "Evidence label is absent from model_manifest.labels.")
            val expectedSha = record.optString("tensor_sha256", "")
            if (!SHA256.matches(expectedSha)) {
                fail("invalid_tensor_hash", "Evidence tensor_sha256 is invalid.")
            }
            val tensorPath = record.optString("tensor_ref", "")
            if (tensorPath.isBlank()) {
                fail("missing_tensor_ref", "Evidence tensor_ref is missing.")
            }
            val tensorFile = File(tensorPath).canonicalFile
            if (!isStrictChild(tensorFile, learningRoot) || !tensorFile.isFile) {
                fail("tensor_path_escape", "Evidence tensor must remain under app-private learning storage.")
            }
            if (tensorFile.length() != TENSOR_BYTES.toLong()) {
                fail("invalid_tensor_size", "Evidence tensor must be exactly 3600 bytes.")
            }
            val bytes = tensorFile.readBytes()
            if (bytes.size != TENSOR_BYTES ||
                !sha256(bytes).equals(expectedSha, ignoreCase = true)) {
                fail("tensor_hash_mismatch", "Evidence tensor bytes do not match tensor_sha256.")
            }
            val decoded = ByteBuffer.wrap(bytes).order(ByteOrder.LITTLE_ENDIAN)
            val offset = sampleIndex * VALUES_PER_SAMPLE
            repeat(VALUES_PER_SAMPLE) { valueIndex ->
                val value = decoded.float
                if (!value.isFinite()) {
                    fail("invalid_tensor_value", "Evidence tensor contains a non-finite float32 value.")
                }
                values[offset + valueIndex] = value
            }
        }
        return DecodedSplit(values, labels, recordingGroups)
    }

    private fun requireEveryClass(labels: IntArray, classCount: Int, split: String) {
        val present = BooleanArray(classCount)
        labels.forEach { present[it] = true }
        if (present.any { !it }) {
            fail("missing_split_class", "Every model class must occur in the $split split.")
        }
    }

    private fun validateFeatureManifest(manifest: JSONObject) {
        val shape = manifest.optJSONArray("shape")
        val channels = manifest.optJSONArray("channels")
        val shapeMatches = shape != null && shape.length() == 3 &&
            shape.optInt(0, -1) == 9 && shape.optInt(1, -1) == 100 &&
            shape.optInt(2, -1) == 1
        val channelsMatch = channels != null &&
            stringArray(channels, "channels") == CHANNEL_ORDER
        if (manifest.optString("schema_id") != SCHEMA_ID ||
            manifest.optString("dtype") != "float32_le" ||
            manifest.optString("layout") != "CT1" || !shapeMatches ||
            manifest.optInt("target_hz", -1) != 50 ||
            manifest.optInt("sample_count", -1) != 100 || !channelsMatch ||
            manifest.optString("normalization_id") != NORMALIZATION_ID) {
            fail("feature_manifest_mismatch",
                "Feature manifest does not match the fixed temporal-v1 preprocessing contract.")
        }
    }

    private fun canonicalTrainingConfig(request: JSONObject): JSONObject {
        if (!request.has("training_config")) return JSONObject()
        val supplied = request.optJSONObject("training_config")
            ?: fail("invalid_training_config", "training_config must be an object.")
        val keys = buildSet {
            val iterator = supplied.keys()
            while (iterator.hasNext()) add(iterator.next())
        }
        val unknown = keys - TRAINING_CONFIG_KEYS
        if (unknown.isNotEmpty()) {
            fail("invalid_training_config", "training_config contains unsupported fields.")
        }
        val canonical = JSONObject()
        putBoundedInteger(supplied, canonical, "seed", 0L, 2_147_483_647L)
        putBoundedInteger(supplied, canonical, "max_epochs", 1L, 50L)
        putBoundedInteger(supplied, canonical, "max_steps", 1L, 2_000L)
        putBoundedInteger(supplied, canonical, "batch_size", 1L, 32L)
        putBoundedInteger(supplied, canonical, "patience", 1L, 50L)
        putBoundedInteger(supplied, canonical, "max_duration_ms", 1L, 120_000L)
        putBoundedDouble(supplied, canonical, "learning_rate", 0.0, 1.0)
        putBoundedDouble(supplied, canonical, "beta1", 0.0, 1.0,
            upperInclusive = false)
        putBoundedDouble(supplied, canonical, "beta2", 0.0, 1.0,
            upperInclusive = false)
        putBoundedDouble(supplied, canonical, "epsilon", 0.0, 0.01)
        putBoundedDouble(supplied, canonical, "l2_weight_penalty", 0.0, 1.0,
            lowerInclusive = true)
        if (supplied.has("augmentation_enabled")) {
            val value = supplied.opt("augmentation_enabled") as? Boolean
                ?: fail("invalid_training_config", "augmentation_enabled must be a boolean.")
            canonical.put("augmentation_enabled", value)
        }
        putBoundedInteger(supplied, canonical, "augmentation_max_shift_samples", 0L, 20L)
        putBoundedDouble(supplied, canonical, "augmentation_min_amplitude_scale", 0.1, 1.0,
            lowerInclusive = true, upperInclusive = true)
        putBoundedDouble(supplied, canonical, "augmentation_max_amplitude_scale", 1.0, 3.0,
            lowerInclusive = true, upperInclusive = true)
        putBoundedDouble(supplied, canonical, "augmentation_noise_sigma", 0.0, 10.0,
            lowerInclusive = true, upperInclusive = true)
        return canonical
    }

    private fun putBoundedInteger(
        supplied: JSONObject,
        canonical: JSONObject,
        key: String,
        minimum: Long,
        maximum: Long,
    ) {
        if (!supplied.has(key)) return
        val number = supplied.opt(key) as? Number
            ?: fail("invalid_training_config", "$key must be an integer.")
        val value = number.toDouble()
        if (!value.isFinite() || value != kotlin.math.floor(value) ||
            value < minimum.toDouble() || value > maximum.toDouble()) {
            fail("invalid_training_config", "$key is outside its supported integer bounds.")
        }
        canonical.put(key, value.toLong())
    }

    private fun putBoundedDouble(
        supplied: JSONObject,
        canonical: JSONObject,
        key: String,
        minimum: Double,
        maximum: Double,
        lowerInclusive: Boolean = false,
        upperInclusive: Boolean = true,
    ) {
        if (!supplied.has(key)) return
        val number = supplied.opt(key) as? Number
            ?: fail("invalid_training_config", "$key must be numeric.")
        val value = number.toDouble()
        val lowerValid = if (lowerInclusive) value >= minimum else value > minimum
        val upperValid = if (upperInclusive) value <= maximum else value < maximum
        if (!value.isFinite() || !lowerValid || !upperValid) {
            fail("invalid_training_config", "$key is outside its supported numeric bounds.")
        }
        canonical.put(key, value)
    }

    private fun parseObject(json: String): JSONObject {
        if (json.length > MAX_REQUEST_CHARS) {
            fail("request_too_large", "Request exceeds the bounded JSON size.")
        }
        return try {
            JSONObject(json)
        } catch (_: Throwable) {
            fail("invalid_json", "Request is not a JSON object.")
        }
    }

    private fun JSONObject.objectValue(name: String): JSONObject =
        optJSONObject(name) ?: fail("missing_$name", "$name must be an object.")

    private fun JSONObject.arrayValue(name: String): JSONArray =
        optJSONArray(name) ?: fail("missing_$name", "$name must be an array.")

    private fun requiredSafeId(value: JSONObject, name: String): String {
        val id = value.optString(name, "")
        if (!SAFE_ID.matches(id)) fail("invalid_$name", "$name is invalid.")
        return id
    }

    private fun requiredSha(value: JSONObject, name: String): String {
        val hash = value.optString(name, "")
        if (!SHA256.matches(hash)) fail("invalid_$name", "$name must be a SHA-256 digest.")
        return hash
    }

    private fun idArray(array: JSONArray, name: String): List<String> {
        if (array.length() !in 1..MAX_EXAMPLES_PER_SPLIT) {
            fail("invalid_${name}_size", "$name must contain 1..4096 evidence ids.")
        }
        val ids = stringArray(array, name)
        if (ids.any { !SAFE_ID.matches(it) } || ids.toSet().size != ids.size) {
            fail("invalid_${name}_ids", "$name must contain unique safe evidence ids.")
        }
        return ids
    }

    private fun stringArray(array: JSONArray, name: String): List<String> {
        val result = ArrayList<String>(array.length())
        for (index in 0 until array.length()) {
            val value = array.opt(index)
            if (value !is String) fail("invalid_$name", "$name must contain strings.")
            result += value
        }
        return result
    }

    private fun isStrictChild(file: File, root: File): Boolean {
        val filePath = file.path
        val rootPrefix = root.path.trimEnd(File.separatorChar) + File.separator
        return if (File.separatorChar == '\\') {
            filePath.startsWith(rootPrefix, ignoreCase = true)
        } else {
            filePath.startsWith(rootPrefix)
        }
    }

    private fun fail(code: String, message: String): Nothing =
        throw LearningRequestException(code, message)
}
