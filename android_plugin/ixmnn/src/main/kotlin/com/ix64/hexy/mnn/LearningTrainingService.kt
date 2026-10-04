package com.ix64.hexy.mnn

import org.json.JSONObject
import java.io.File
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors
import java.util.concurrent.RejectedExecutionException
import java.util.UUID

internal interface LearningNativeApi {
    fun createJob(
        trainValues: FloatArray,
        trainLabels: IntArray,
        validationValues: FloatArray,
        validationLabels: IntArray,
        classCount: Int,
        artifactPath: String,
        configJson: String,
    ): Long

    fun runJob(handle: Long): String
    fun cancelJob(handle: Long): Boolean
    fun releaseJob(handle: Long)
    fun predict(artifactPath: String, values: FloatArray): String
}

internal class LearningTrainingService(
    private val filesDirProvider: () -> File?,
    private val nativeApi: LearningNativeApi,
    private val onProgress: (String) -> Unit,
    private val onCompleted: (String) -> Unit,
) : AutoCloseable {
    private data class ActiveJob(
        val handle: Long,
        val jobId: String,
        val request: ParsedLearningDataset,
        var runReturned: Boolean = false,
        var cancellationAccepted: Boolean = false,
    )

    private val lock = Any()
    private val worker: ExecutorService = Executors.newSingleThreadExecutor { runnable ->
        Thread(runnable, "ixmnn-personal-training").apply { isDaemon = true }
    }
    private var active: ActiveJob? = null
    private var closed = false

    fun train(requestJson: String): String {
        synchronized(lock) {
            if (closed) return failure("service_closed", "Training service is closed.")
            if (active != null) return failure("training_busy", "Another training job is active.")
        }
        val filesDir = filesDirProvider()
            ?: return failure("files_dir_unavailable", "App-private files storage is unavailable.")
        val request = try {
            LearningDatasetParser.parseTraining(requestJson, filesDir)
        } catch (error: LearningRequestException) {
            return failure(error.code, error.message ?: "Training request is invalid.")
        } catch (_: Throwable) {
            return failure("invalid_training_request", "Training request could not be decoded.")
        }

        synchronized(lock) {
            if (closed) return failure("service_closed", "Training service is closed.")
            if (active != null) return failure("training_busy", "Another training job is active.")
            val handle = try {
                nativeApi.createJob(
                    request.trainValues,
                    request.trainLabels,
                    request.validationValues,
                    request.validationLabels,
                    request.classCount,
                    request.artifactFile.absolutePath,
                    request.configJson,
                )
            } catch (_: Throwable) {
                return failure("native_job_creation_failed", "Native training job creation failed.")
            }
            if (handle <= 0L) {
                return failure("native_job_creation_failed", "Native training returned an invalid handle.")
            }
            val job = ActiveJob(handle, "mnn-job-${UUID.randomUUID()}", request)
            active = job
            try {
                worker.execute { run(job) }
            } catch (_: RejectedExecutionException) {
                active = null
                try {
                    nativeApi.releaseJob(handle)
                } catch (_: Throwable) {
                    // Creation succeeded, so release is attempted exactly once even on shutdown.
                }
                return failure("training_worker_unavailable", "Training worker rejected the job.")
            }
            return JSONObject()
                .put("ok", true)
                .put("job_id", job.jobId)
                .put("candidate_id", request.candidateId)
                .put("revision_id", request.revisionId)
                .put("dataset_hash", request.datasetHash)
                .toString()
        }
    }

    fun cancel(jobId: String): String {
        val cancellation = synchronized(lock) {
            val current = active
            if (current == null || current.jobId != jobId) {
                return failure("unknown_job", "No active training job has this id.")
            }
            if (current.runReturned) {
                return failure("job_already_finished", "Training has already returned from native code.")
            }
            val nativeAccepted = try {
                nativeApi.cancelJob(current.handle)
            } catch (_: Throwable) {
                false
            }
            if (nativeAccepted) current.cancellationAccepted = true
            current to nativeAccepted
        }
        val job = cancellation.first
        val accepted = cancellation.second
        if (!accepted) {
            return failure("cancel_rejected", "Native training did not accept cancellation.")
        }
        emitProgress(job, "cancellation_requested")
        return JSONObject()
            .put("ok", true)
            .put("job_id", job.jobId)
            .put("candidate_id", job.request.candidateId)
            .put("revision_id", job.request.revisionId)
            .put("dataset_hash", job.request.datasetHash)
            .put("state", "cancellation_requested")
            .toString()
    }

    fun predict(requestJson: String): String {
        synchronized(lock) {
            if (closed) return failure("service_closed", "Training service is closed.")
        }
        val filesDir = filesDirProvider()
            ?: return failure("files_dir_unavailable", "App-private files storage is unavailable.")
        val request = try {
            LearningDatasetParser.parsePrediction(requestJson, filesDir)
        } catch (error: LearningRequestException) {
            return failure(error.code, error.message ?: "Prediction request is invalid.")
        } catch (_: Throwable) {
            return failure("invalid_prediction_request", "Prediction request could not be decoded.")
        }
        val nativeResult = try {
            JSONObject(nativeApi.predict(request.artifactFile.absolutePath, request.values))
        } catch (_: Throwable) {
            return failure("native_prediction_failed", "Native prediction failed.")
        }
        request.echo.forEach { (key, value) -> nativeResult.put(key, value) }
        nativeResult.put("artifact_path", request.artifactFile.absolutePath)
        return nativeResult.toString()
    }

    fun nativeProgress(handle: Long, nativeJson: String) {
        val payload = synchronized(lock) {
            val current = active
            if (closed || current == null || current.handle != handle || current.runReturned) {
                return
            }
            val native = try {
                JSONObject(nativeJson)
            } catch (_: Throwable) {
                return
            }
            val epoch = nonnegativeLong(native, "epoch") ?: return
            val updateCount = nonnegativeLong(native, "update_count") ?: return
            val trainLoss = finiteDouble(native, "train_loss") ?: return
            val validationLoss = finiteDouble(native, "validation_loss") ?: return
            val validationAccuracy = finiteDouble(native, "validation_accuracy") ?: return
            JSONObject()
                .put("job_id", current.jobId)
                .put("candidate_id", current.request.candidateId)
                .put("revision_id", current.request.revisionId)
                .put("dataset_hash", current.request.datasetHash)
                .put("state", "optimizing")
                .put("epoch", epoch)
                .put("update_count", updateCount)
                .put("train_loss", trainLoss)
                .put("validation_loss", validationLoss)
                .put("validation_accuracy", validationAccuracy)
                .toString()
        }
        safeCallback(onProgress, payload)
    }

    override fun close() {
        val cancelled = synchronized(lock) {
            if (closed) return
            closed = true
            val current = active
            if (current == null || current.runReturned) {
                null
            } else {
                val accepted = try {
                    nativeApi.cancelJob(current.handle)
                } catch (_: Throwable) {
                    false
                }
                if (accepted) current.cancellationAccepted = true
                if (accepted) current else null
            }
        }
        if (cancelled != null) emitProgress(cancelled, "cancellation_requested")
        worker.shutdown()
    }

    private fun run(job: ActiveJob) {
        emitProgress(job, "running")
        var completion = identityFailure(job, "native_training_failed",
            "Native training did not produce a result.")
        try {
            val nativeText = try {
                nativeApi.runJob(job.handle)
            } catch (_: Throwable) {
                ""
            }
            synchronized(lock) {
                if (active === job) job.runReturned = true
            }
            val nativeResult = try {
                JSONObject(nativeText)
            } catch (_: Throwable) {
                JSONObject()
                    .put("ok", false)
                    .put("error", JSONObject()
                        .put("code", "native_training_failed")
                        .put("message", "Native training failed or returned malformed JSON."))
            }
            completion = try {
                buildCompletion(job, nativeResult)
            } catch (_: Throwable) {
                identityFailure(job, "completion_validation_failed",
                    "Native training result could not be validated.")
            }
            val cancellationAccepted = synchronized(lock) { job.cancellationAccepted }
            if (cancellationAccepted && completion.optBoolean("ok", false)) {
                completion = completionFailure(completion, "cancelled",
                    "Cancellation was acknowledged before completion.")
            }
        } finally {
            synchronized(lock) {
                if (active === job) job.runReturned = true
            }
            try {
                nativeApi.releaseJob(job.handle)
            } catch (_: Throwable) {
                completion = completionFailure(completion, "native_job_release_failed",
                    "Native training handle could not be released.")
            }
            synchronized(lock) {
                if (active === job) active = null
            }
        }
        safeCallback(onCompleted, completion.toString())
    }

    private fun buildCompletion(job: ActiveJob, nativeResult: JSONObject): JSONObject {
        val nativeArtifactPath = nativeResult.optString("artifact_path", "")
        val result = JSONObject()
        val keys = nativeResult.keys()
        while (keys.hasNext()) {
            val key = keys.next()
            result.put(key, nativeResult.opt(key))
        }
        result.put("job_id", job.jobId)
            .put("candidate_id", job.request.candidateId)
            .put("revision_id", job.request.revisionId)
            .put("dataset_hash", job.request.datasetHash)
            // model_sha256 is kept for backward compatibility, but it is never natively
            // verified: the architecture is fixed native code with no request-time byte
            // representation to hash against. requested_model_sha256 makes that explicit
            // for new callers; both carry the caller's declared (unverified) value.
            .put("model_sha256", job.request.modelSha256)
            .put("requested_model_sha256", job.request.modelSha256)
            // feature_manifest_sha256, unlike model_sha256, IS verified: LearningDatasetParser
            // hashes the supplied feature_manifest bytes at request-parse time and rejects the
            // request before a job is even created if the declared hash does not match.
            .put("feature_manifest_sha256", job.request.featureManifestSha256)
            .put("feature_manifest_sha256_verified", true)
            .put("artifact_path", job.request.artifactFile.absolutePath)

        if (!result.optBoolean("ok", false)) return normalizeNativeFailure(result)
        if (result.optLong("update_count", 0L) <= 0L) {
            return completionFailure(result, "zero_optimizer_updates",
                "Native training reported no successful optimizer updates.")
        }
        val expected = job.request.artifactFile.canonicalFile
        val reported = try {
            File(nativeArtifactPath).canonicalFile
        } catch (_: Throwable) {
            return completionFailure(result, "artifact_path_mismatch",
                "Native training returned an invalid artifact path.")
        }
        if (reported != expected || !expected.isFile) {
            return completionFailure(result, "artifact_unavailable",
                "Native training did not create the expected immutable artifact.")
        }
        if (!isStrictChild(expected, job.request.learningRoot)) {
            return completionFailure(result, "artifact_path_escape",
                "Native artifact escaped app-private learning storage.")
        }
        val artifactHash = try {
            if (expected.length() !in 1..LearningDatasetParser.MAX_ARTIFACT_BYTES) {
                return completionFailure(result, "invalid_artifact_size",
                    "Native artifact is empty or exceeds the bounded model size.")
            }
            LearningDatasetParser.sha256(expected)
        } catch (_: Throwable) {
            return completionFailure(result, "artifact_hash_failure",
                "Native artifact could not be hashed.")
        }
        result.put("artifact_sha256", artifactHash)
        return result
    }

    private fun completionFailure(result: JSONObject, code: String, message: String): JSONObject {
        result.put("ok", false)
        result.put("error", JSONObject().put("code", code).put("message", message))
        result.remove("artifact_sha256")
        return result
    }

    private fun normalizeNativeFailure(result: JSONObject): JSONObject {
        val nested = result.optJSONObject("error")
        val nestedCode = nested?.optString("code", "").orEmpty()
        val nestedMessage = nested?.optString("message", "").orEmpty()
        if (ERROR_CODE.matches(nestedCode) && nestedMessage.isNotBlank()) {
            result.put("error", JSONObject()
                .put("code", nestedCode)
                .put("message", nestedMessage.take(MAX_ERROR_MESSAGE_CHARS)))
            return result
        }
        val flatMessage = (result.opt("error") as? String).orEmpty()
        val status = result.optString("status", "")
        if (ERROR_CODE.matches(status) && flatMessage.isNotBlank()) {
            result.put("error", JSONObject()
                .put("code", status)
                .put("message", flatMessage.take(MAX_ERROR_MESSAGE_CHARS)))
            return result
        }
        result.put("error", JSONObject()
            .put("code", "native_training_failed")
            .put("message", "Native training failed without a valid error result."))
        return result
    }

    private fun identityFailure(job: ActiveJob, code: String, message: String): JSONObject =
        JSONObject()
            .put("ok", false)
            .put("job_id", job.jobId)
            .put("candidate_id", job.request.candidateId)
            .put("revision_id", job.request.revisionId)
            .put("dataset_hash", job.request.datasetHash)
            .put("model_sha256", job.request.modelSha256)
            .put("requested_model_sha256", job.request.modelSha256)
            .put("feature_manifest_sha256", job.request.featureManifestSha256)
            .put("feature_manifest_sha256_verified", true)
            .put("artifact_path", job.request.artifactFile.absolutePath)
            .put("error", JSONObject().put("code", code).put("message", message))

    private fun emitProgress(job: ActiveJob, state: String) {
        val value = JSONObject()
            .put("job_id", job.jobId)
            .put("candidate_id", job.request.candidateId)
            .put("revision_id", job.request.revisionId)
            .put("dataset_hash", job.request.datasetHash)
            .put("state", state)
            .toString()
        safeCallback(onProgress, value)
    }

    private fun safeCallback(callback: (String) -> Unit, value: String) {
        try {
            callback(value)
        } catch (_: Throwable) {
            // UI callback failure cannot leak the native job handle.
        }
    }

    private fun nonnegativeLong(value: JSONObject, key: String): Long? {
        val number = value.opt(key) as? Number ?: return null
        val doubleValue = number.toDouble()
        if (!doubleValue.isFinite() || doubleValue < 0.0 ||
            doubleValue != kotlin.math.floor(doubleValue) || doubleValue > Long.MAX_VALUE.toDouble()) {
            return null
        }
        return number.toLong()
    }

    private fun finiteDouble(value: JSONObject, key: String): Double? {
        val number = value.opt(key) as? Number ?: return null
        return number.toDouble().takeIf { it.isFinite() }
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

    private fun failure(code: String, message: String): String = JSONObject()
        .put("ok", false)
        .put("error", JSONObject().put("code", code).put("message", message))
        .toString()

    private companion object {
        val ERROR_CODE = Regex("^[a-z][a-z0-9_]{0,63}$")
        const val MAX_ERROR_MESSAGE_CHARS = 1_024
    }
}
