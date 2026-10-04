package com.ix64.hexy.mnn

import android.Manifest
import android.content.pm.PackageManager
import android.hardware.Sensor
import android.hardware.SensorManager
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File

class SensorCaptureServiceTest {
    private class FakePlatform(
        var descriptors: List<SensorDescriptor> = listOf(sensor()),
    ) : SensorCapturePlatform {
        var now = 1_000_000_000L
        var permission = "granted"
        var requestAccepted = true
        var registered = false
        var unregistered = 0
        var registeredOneShot = false
        var periodUs = -1
        var generation = 0L
        var eventCallback: ((Long, CapturedSensorEvent) -> Unit)? = null
        var accuracyCallback: ((Long, Int) -> Unit)? = null
        var deadlineCallback: ((Long) -> Unit)? = null

        override fun inventory(): List<SensorDescriptor>? = descriptors
        override fun nowElapsedNs(): Long = now
        override fun permissionStatus(permission: String): String = this.permission
        override fun requestPermission(permission: String, requestCode: Int): Boolean = requestAccepted
        override fun register(
            descriptor: SensorDescriptor,
            samplingPeriodUs: Int,
            oneShot: Boolean,
            generation: Long,
            onEvent: (Long, CapturedSensorEvent) -> Unit,
            onAccuracy: (Long, Int) -> Unit,
        ): Boolean {
            registered = true
            registeredOneShot = oneShot
            periodUs = samplingPeriodUs
            this.generation = generation
            eventCallback = onEvent
            accuracyCallback = onAccuracy
            return true
        }
        override fun unregister(generation: Long) { if (generation == this.generation) unregistered++ }
        override fun schedule(delayMs: Long, generation: Long, callback: (Long) -> Unit): Any {
            deadlineCallback = callback
            return Any()
        }
        override fun cancelScheduled(token: Any) {}

        fun event(
            timestamp: Long,
            values: FloatArray = floatArrayOf(1f, 2f, 3f),
            callbackGeneration: Long = generation,
            accuracy: Int = SensorManager.SENSOR_STATUS_ACCURACY_HIGH,
        ) {
            now = maxOf(now + 1_000_000L, timestamp + 1_000_000L)
            eventCallback?.invoke(callbackGeneration, CapturedSensorEvent(
                timestamp, now, accuracy, values,
            ))
        }
    }

    private data class Harness(
        val platform: FakePlatform,
        val service: SensorCaptureService,
        val states: MutableList<JSONObject>,
        val samples: MutableList<JSONObject>,
        val ready: MutableList<JSONObject>,
        val errors: MutableList<JSONObject>,
    )

    private fun harness(platform: FakePlatform = FakePlatform(), foreground: () -> Boolean = { true }): Harness {
        val states = mutableListOf<JSONObject>()
        val samples = mutableListOf<JSONObject>()
        val ready = mutableListOf<JSONObject>()
        val errors = mutableListOf<JSONObject>()
        val service = SensorCaptureService(
            platform, foreground,
            { states += JSONObject(it) }, { samples += JSONObject(it) },
            { ready += JSONObject(it) }, { errors += JSONObject(it) },
        )
        return Harness(platform, service, states, samples, ready, errors)
    }

    @Test
    fun capabilitiesSeparateSupportedPrivateBiosensorAndAbsentTypes() {
        val platform = FakePlatform(listOf(
            sensor(type = 6, id = "android:6:6", mode = Sensor.REPORTING_MODE_CONTINUOUS),
            sensor(type = 21, id = "android:21:21"),
            sensor(type = Sensor.TYPE_DEVICE_PRIVATE_BASE, id = "android:65536:9"),
        ))
        val root = JSONObject(harness(platform).service.capabilities())
        assertEquals("complete", root.getString("status"))
        assertTrue(root.getBoolean("available"))
        val rows = root.getJSONArray("sensors")
        assertEquals("supported", rows.getJSONObject(0).getString("disposition"))
        assertEquals("hPa", rows.getJSONObject(0).getJSONObject("value_schema")
            .getJSONArray("channels").getJSONObject(0).getString("unit"))
        assertEquals("unsupported_biosensor", rows.getJSONObject(1).getString("disposition"))
        assertEquals("unsupported_private", rows.getJSONObject(2).getString("disposition"))
        val types = root.getJSONArray("standard_types")
        val humidity = (0 until types.length()).map { types.getJSONObject(it) }.first { it.getInt("type") == 12 }
        assertFalse(humidity.getBoolean("present"))
    }

    @Test
    fun startRequiresForegroundExplicitConsentAndKnownSensor() {
        val background = harness(foreground = { false })
        assertEquals("app_not_foreground", errorCode(background.service.start(request())))
        val foreground = harness()
        assertEquals("invalid_request", errorCode(foreground.service.start(request(consent = false))))
        assertEquals("unknown_sensor", errorCode(foreground.service.start(request(sensorId = "android:6:99"))))
    }

    @Test
    fun continuousCaptureDropsOldOutOfOrderAndUnreliableThenSummarizes() {
        val h = harness()
        val accepted = JSONObject(h.service.start(request(maxSamples = 2, rate = 200.0)))
        assertTrue(accepted.getBoolean("ok"))
        assertEquals(10_000, h.platform.periodUs)
        val generation = h.platform.generation
        h.platform.event(999_999_999L)
        h.platform.event(1_010_000_000L)
        h.platform.event(1_005_000_000L)
        h.platform.accuracyCallback?.invoke(generation, SensorManager.SENSOR_STATUS_UNRELIABLE)
        h.platform.event(1_020_000_000L)
        h.platform.accuracyCallback?.invoke(generation, SensorManager.SENSOR_STATUS_ACCURACY_HIGH)
        h.platform.event(1_030_000_000L)
        assertEquals(2, h.samples.size)
        assertEquals("1010000000", h.samples.first().getString("sensor_timestamp_ns"))
        assertEquals(1, h.ready.size)
        assertEquals(3, h.ready.single().getInt("dropped_count"))
        assertEquals("max_samples_reached", h.ready.single().getString("reason"))
        assertEquals(1, h.platform.unregistered)
    }

    @Test
    fun oneShotUsesTriggerAndIgnoresLateGeneration() {
        val platform = FakePlatform(listOf(sensor(type = 17, id = "android:17:1", mode = Sensor.REPORTING_MODE_ONE_SHOT)))
        val h = harness(platform)
        assertTrue(JSONObject(h.service.start(request(sensorId = "android:17:1"))).getBoolean("ok"))
        assertTrue(platform.registeredOneShot)
        val generation = platform.generation
        platform.event(1_100_000_000L, floatArrayOf(1f))
        assertEquals(1, h.ready.size)
        platform.event(1_200_000_000L, floatArrayOf(1f), generation)
        assertEquals(1, h.samples.size)
    }

    @Test
    fun oneShotUnknownAccuracyIsReportedWithoutInventingConfidence() {
        val platform = FakePlatform(listOf(sensor(type = 17, id = "android:17:1", mode = Sensor.REPORTING_MODE_ONE_SHOT)))
        val h = harness(platform)
        assertTrue(JSONObject(h.service.start(request(sensorId = "android:17:1"))).getBoolean("ok"))
        platform.event(1_100_000_000L, floatArrayOf(1f), accuracy = -1)
        assertTrue(h.samples.single().isNull("accuracy"))
        assertEquals("unknown", h.samples.single().getString("accuracy_status"))
        assertEquals("captured_unvalidated", h.ready.single().getJSONObject("capture_quality").getString("status"))
    }

    @Test
    fun completedSessionWithNoEventsEmitsHonestZeroEventSummary() {
        val h = harness()
        assertTrue(JSONObject(h.service.start(request())).getBoolean("ok"))
        h.platform.deadlineCallback!!.invoke(h.platform.generation)
        val summary = h.ready.single()
        assertEquals(0, summary.getInt("sample_count"))
        assertTrue(summary.isNull("start_sensor_timestamp_ns"))
        assertTrue(summary.isNull("max_gap_ms"))
        assertEquals("no_event_observed", summary.getJSONObject("capture_quality").getString("status"))
        assertEquals("ready", h.states.last().getString("state"))
    }

    @Test
    fun legacyThreeSlotScalarEventRetainsOpaquePadding() {
        val platform = FakePlatform(listOf(sensor(type = 6, id = "android:6:1")))
        val h = harness(platform)
        val row = JSONObject(h.service.capabilities()).getJSONArray("sensors").getJSONObject(0)
        assertEquals(listOf(1, 3), (0 until row.getJSONObject("value_schema")
            .getJSONArray("allowed_arities").length()).map {
                row.getJSONObject("value_schema").getJSONArray("allowed_arities").getInt(it)
            })
        assertTrue(JSONObject(h.service.start(request(sensorId = "android:6:1"))).getBoolean("ok"))
        platform.event(1_010_000_000L, floatArrayOf(1000f, 0f, 0f))
        assertEquals(3, h.samples.single().getJSONArray("values").length())
        assertTrue(JSONObject(h.service.stop("session-1", "complete")).getBoolean("ok"))
    }

    @Test
    fun eventPathRejectsFutureClockAndEnforcesDurationWithoutHandler() {
        val h = harness()
        assertTrue(JSONObject(h.service.start(request())).getBoolean("ok"))
        val generation = h.platform.generation
        h.platform.eventCallback!!.invoke(generation, CapturedSensorEvent(
            1_100_000_000L, 1_050_000_000L, SensorManager.SENSOR_STATUS_ACCURACY_HIGH,
            floatArrayOf(1f, 2f, 3f),
        ))
        h.platform.eventCallback!!.invoke(generation, CapturedSensorEvent(
            11_000_000_001L, 11_000_000_001L, SensorManager.SENSOR_STATUS_ACCURACY_HIGH,
            floatArrayOf(1f, 2f, 3f),
        ))
        assertTrue(h.samples.isEmpty())
        assertEquals("duration_complete", h.ready.single().getString("reason"))
        assertEquals(1, h.ready.single().getInt("dropped_count"))
    }

    @Test
    fun shutdownUnregistersWithoutReadyEvidence() {
        val h = harness()
        assertTrue(JSONObject(h.service.start(request())).getBoolean("ok"))
        h.platform.event(1_010_000_000L)
        h.service.shutdown("lifecycle_pause")
        assertEquals(1, h.platform.unregistered)
        assertTrue(h.ready.isEmpty())
        assertEquals("stopped", h.states.last().getString("state"))
        assertEquals("lifecycle_pause", h.states.last().getString("reason"))
    }

    @Test
    fun stepPermissionIsExplicitRequestedAndRevocationStopsCapture() {
        val platform = FakePlatform(listOf(sensor(type = 18, id = "android:18:1", mode = Sensor.REPORTING_MODE_SPECIAL_TRIGGER)))
        platform.permission = "denied"
        val h = harness(platform)
        val capability = JSONObject(h.service.capabilities()).getJSONArray("sensors").getJSONObject(0)
        assertEquals(Manifest.permission.ACTIVITY_RECOGNITION, capability.getString("required_permission"))
        assertTrue(capability.getBoolean("permission_request_supported"))
        assertEquals("permission_denied", errorCode(h.service.start(request(sensorId = "android:18:1"))))
        val request = JSONObject(h.service.requestPermission("android:18:1"))
        assertTrue(request.getBoolean("request_started"))
        val result = h.service.onPermissionResult(
            SensorCaptureService.PERMISSION_REQUEST_CODE,
            arrayOf(Manifest.permission.ACTIVITY_RECOGNITION),
            intArrayOf(PackageManager.PERMISSION_GRANTED),
        )
        assertNotNull(result)
        assertTrue(JSONObject(result!!).getBoolean("granted"))
        platform.permission = "granted"
        assertTrue(JSONObject(h.service.start(request(sensorId = "android:18:1"))).getBoolean("ok"))
        platform.permission = "denied"
        platform.event(1_100_000_000L, floatArrayOf(1f))
        assertEquals("permission_revoked", h.errors.single().getString("code"))
        assertTrue(h.ready.isEmpty())
    }

    @Test
    fun emitsActualServiceExchangeFixture() {
        val h = harness()
        val capabilities = JSONObject(h.service.capabilities())
        val start = JSONObject(h.service.start(request(maxSamples = 8)))
        h.platform.event(1_010_000_000L)
        val stop = JSONObject(h.service.stop("session-1", "complete"))

        val zero = harness()
        val zeroStart = JSONObject(zero.service.start(request()))
        zero.platform.deadlineCallback!!.invoke(zero.platform.generation)

        val exchange = JSONObject()
            .put("fixture_kind", "jvm_emitted_service_exchange")
            .put("physical_validation", false)
            .put("capabilities", capabilities)
            .put("start", start)
            .put("sample", h.samples.single())
            .put("ready", h.ready.single())
            .put("stop", stop)
            .put("zero_event_start", zeroStart)
            .put("zero_event_ready", zero.ready.single())
        val directory = File("build/test-fixtures").apply { mkdirs() }
        File(directory, "sensor-capture-service-v1.json").writeText(exchange.toString(2) + "\n")
    }

    companion object {
        private fun sensor(
            type: Int = 1,
            id: String = "android:1:1",
            mode: Int = Sensor.REPORTING_MODE_CONTINUOUS,
        ) = SensorDescriptor(id, type, "android.sensor.test", "Test", "ix64", 1,
            5_000, 1_000_000, 100f, 0.1f, 0.2f, mode, false)

        private fun request(
            sensorId: String = "android:1:1",
            consent: Boolean = true,
            maxSamples: Int = 8,
            rate: Double = 50.0,
        ): String = JSONObject().put("session_id", "session-1").put("sensor_id", sensorId)
            .put("consent_key", "sensor.capture").put("consent_granted", consent)
            .put("max_samples", maxSamples).put("max_duration_ms", 10_000)
            .put("requested_rate_hz", rate).toString()

        private fun errorCode(text: String): String = JSONObject(text).getJSONObject("error").getString("code")
    }
}
