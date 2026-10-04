package com.ix64.hexy.mnn

import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File
import java.nio.file.Files
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicInteger
import java.util.concurrent.atomic.AtomicReference
import java.util.Collections

class LearningTrainingServiceTest {
    private class FakeNative : LearningNativeApi {
        var artifactPath = ""
        var runBody: () -> String = { "" }
        var predictBody: () -> String = { "{\"ok\":true}" }
        val runStarted = CountDownLatch(1)
        val releaseCount = AtomicInteger(0)
        val cancelCount = AtomicInteger(0)
        var trainValueCount = 0
        var validationValueCount = 0

        override fun createJob(
            trainValues: FloatArray,
            trainLabels: IntArray,
            validationValues: FloatArray,
            validationLabels: IntArray,
            classCount: Int,
            artifactPath: String,
            configJson: String,
        ): Long {
            this.artifactPath = artifactPath
            trainValueCount = trainValues.size
            validationValueCount = validationValues.size
            return 7L
        }

        override fun runJob(handle: Long): String {
            runStarted.countDown()
            return runBody()
        }

        override fun cancelJob(handle: Long): Boolean {
            cancelCount.incrementAndGet()
            return true
        }

        override fun releaseJob(handle: Long) {
            releaseCount.incrementAndGet()
        }

        override fun predict(artifactPath: String, values: FloatArray): String = predictBody()
    }

    @Test
    fun acknowledgedCancelKeepsHandleUntilRunReturnsAndCannotPublishSuccess() =
        withTempDir { filesDir ->
            val native = FakeNative()
            val allowReturn = CountDownLatch(1)
            native.runBody = {
                allowReturn.await(5, TimeUnit.SECONDS)
                File(native.artifactPath).writeBytes("candidate".toByteArray())
                JSONObject().put("ok", true).put("update_count", 3)
                    .put("artifact_path", native.artifactPath).toString()
            }
            val completed = AtomicReference<String>()
            val completionLatch = CountDownLatch(1)
            val service = LearningTrainingService(
                { filesDir }, native, {}, {
                    completed.set(it)
                    completionLatch.countDown()
                },
            )
            try {
                val accepted = JSONObject(service.train(
                    LearningTestFixture.request(filesDir).toString(),
                ))
                assertTrue(accepted.getBoolean("ok"))
                assertTrue(native.runStarted.await(5, TimeUnit.SECONDS))
                val cancelled = JSONObject(service.cancel(accepted.getString("job_id")))
                assertTrue(cancelled.getBoolean("ok"))
                assertEquals(0, native.releaseCount.get())

                allowReturn.countDown()
                assertTrue(completionLatch.await(5, TimeUnit.SECONDS))
                assertEquals(1, native.releaseCount.get())
                val result = JSONObject(completed.get())
                assertFalse(result.getBoolean("ok"))
                assertEquals("cancelled", result.getJSONObject("error").getString("code"))
                assertFalse(result.has("artifact_sha256"))
            } finally {
                service.close()
            }
        }

    @Test
    fun successfulCompletionEchoesIdentityAndHashesVerifiedArtifact() =
        withTempDir { filesDir ->
            val native = FakeNative()
            native.runBody = {
                File(native.artifactPath).writeBytes("serialized-mnn".toByteArray())
                JSONObject().put("ok", true).put("update_count", 5)
                    .put("artifact_path", native.artifactPath)
                    .put("best_validation_accuracy", 1.0).toString()
            }
            val progress = AtomicReference<String>()
            val completed = AtomicReference<String>()
            val completionLatch = CountDownLatch(1)
            val service = LearningTrainingService(
                { filesDir }, native, { progress.set(it) }, {
                    completed.set(it)
                    completionLatch.countDown()
                },
            )
            try {
                val accepted = JSONObject(service.train(
                    LearningTestFixture.request(filesDir).toString(),
                ))
                assertTrue(accepted.getBoolean("ok"))
                assertTrue(completionLatch.await(5, TimeUnit.SECONDS))
                val result = JSONObject(completed.get())
                assertTrue(result.getBoolean("ok"))
                assertEquals(accepted.getString("job_id"), result.getString("job_id"))
                assertEquals("candidate-1", result.getString("candidate_id"))
                assertEquals("revision-1", result.getString("revision_id"))
                assertEquals(LearningTestFixture.DATASET_SHA, result.getString("dataset_hash"))
                assertEquals(LearningTestFixture.MODEL_SHA, result.getString("model_sha256"))
                // model_sha256 is not natively verifiable (no request-time model bytes
                // exist to hash), so it is also surfaced under requested_model_sha256
                // to make that explicit without breaking the old field name.
                assertEquals(LearningTestFixture.MODEL_SHA,
                    result.getString("requested_model_sha256"))
                assertEquals(LearningTestFixture.FEATURE_SHA,
                    result.getString("feature_manifest_sha256"))
                // Unlike model_sha256, feature_manifest_sha256 IS verified against the
                // supplied feature_manifest bytes before the job is even created.
                assertTrue(result.getBoolean("feature_manifest_sha256_verified"))
                assertEquals(
                    LearningDatasetParser.sha256(File(result.getString("artifact_path"))),
                    result.getString("artifact_sha256"),
                )
                assertEquals(2 * LearningDatasetParser.VALUES_PER_SAMPLE,
                    native.trainValueCount)
                assertEquals(2 * LearningDatasetParser.VALUES_PER_SAMPLE,
                    native.validationValueCount)
                val progressJson = JSONObject(progress.get())
                assertEquals(accepted.getString("job_id"), progressJson.getString("job_id"))
                assertEquals(LearningTestFixture.DATASET_SHA,
                    progressJson.getString("dataset_hash"))
            } finally {
                service.close()
            }
        }

    @Test
    fun thrownNativeRunStillReleasesAndClearsActiveJob() = withTempDir { filesDir ->
        val native = FakeNative()
        native.runBody = { throw IllegalStateException("fixture failure") }
        val completions = AtomicInteger(0)
        val firstCompletion = CountDownLatch(1)
        val completionLatch = CountDownLatch(2)
        val service = LearningTrainingService(
            { filesDir }, native, {}, {
                if (completions.incrementAndGet() == 1) firstCompletion.countDown()
                completionLatch.countDown()
            },
        )
        try {
            val first = JSONObject(service.train(LearningTestFixture.request(filesDir).toString()))
            assertTrue(first.getBoolean("ok"))
            assertTrue(firstCompletion.await(5, TimeUnit.SECONDS))
            assertEquals(1, native.releaseCount.get())
            val second = JSONObject(service.train(LearningTestFixture.request(filesDir).toString()))
            assertTrue(second.getBoolean("ok"))
            assertTrue(completionLatch.await(5, TimeUnit.SECONDS))
            assertEquals(2, native.releaseCount.get())
            assertEquals(2, completions.get())
        } finally {
            service.close()
        }
    }

    @Test
    fun nativeProgressIgnoresStaleHandleAndBindsCurrentIdentity() =
        withTempDir { filesDir ->
            val native = FakeNative()
            val allowReturn = CountDownLatch(1)
            native.runBody = {
                allowReturn.await(5, TimeUnit.SECONDS)
                JSONObject().put("ok", false).put("error", JSONObject()
                    .put("code", "cancelled")).toString()
            }
            val progress = Collections.synchronizedList(mutableListOf<String>())
            val completion = CountDownLatch(1)
            val service = LearningTrainingService(
                { filesDir }, native, { progress += it }, { completion.countDown() },
            )
            try {
                val accepted = JSONObject(service.train(
                    LearningTestFixture.request(filesDir).toString(),
                ))
                assertTrue(native.runStarted.await(5, TimeUnit.SECONDS))
                val before = progress.size
                val update = JSONObject()
                    .put("epoch", 2)
                    .put("update_count", 17)
                    .put("train_loss", 0.4)
                    .put("validation_loss", 0.5)
                    .put("validation_accuracy", 0.75)
                    .put("untrusted_extra", "must-not-cross")
                    .toString()
                service.nativeProgress(999L, update)
                service.nativeProgress(7L, "not-json")
                assertEquals(before, progress.size)
                service.nativeProgress(7L, update)
                assertEquals(before + 1, progress.size)
                val delivered = JSONObject(progress.last())
                assertEquals(accepted.getString("job_id"), delivered.getString("job_id"))
                assertEquals("candidate-1", delivered.getString("candidate_id"))
                assertEquals("revision-1", delivered.getString("revision_id"))
                assertEquals(LearningTestFixture.DATASET_SHA,
                    delivered.getString("dataset_hash"))
                assertEquals("optimizing", delivered.getString("state"))
                assertEquals(17L, delivered.getLong("update_count"))
                assertFalse(delivered.has("untrusted_extra"))

                assertTrue(JSONObject(service.cancel(accepted.getString("job_id")))
                    .getBoolean("ok"))
                allowReturn.countDown()
                assertTrue(completion.await(5, TimeUnit.SECONDS))
            } finally {
                service.close()
            }
        }

    @Test
    fun normalizesFlatNativeFailureForCoordinator() = withTempDir { filesDir ->
        val native = FakeNative()
        native.runBody = {
            JSONObject()
                .put("ok", false)
                .put("status", "numerical_failure")
                .put("error", "loss became non-finite")
                .toString()
        }
        val completed = AtomicReference<String>()
        val completion = CountDownLatch(1)
        val service = LearningTrainingService(
            { filesDir }, native, {}, {
                completed.set(it)
                completion.countDown()
            },
        )
        try {
            val accepted = JSONObject(service.train(
                LearningTestFixture.request(filesDir).toString(),
            ))
            assertTrue(accepted.getBoolean("ok"))
            assertTrue(completion.await(5, TimeUnit.SECONDS))
            val result = JSONObject(completed.get())
            val error = result.getJSONObject("error")
            assertEquals("numerical_failure", error.getString("code"))
            assertEquals("loss became non-finite", error.getString("message"))
            assertEquals(accepted.getString("job_id"), result.getString("job_id"))
        } finally {
            service.close()
        }
    }

    private fun withTempDir(block: (File) -> Unit) {
        val directory = Files.createTempDirectory("hexy-learning-service").toFile()
        try {
            block(directory)
        } finally {
            directory.deleteRecursively()
        }
    }
}
