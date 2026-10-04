package com.ix64.hexy.mnn

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import kotlin.math.PI
import kotlin.math.sin

/**
 * JVM unit tests for Hexy Watcher SpectralEnergy band computation.
 * Verifies synthetic sine waves in each of the 4 frequency bands
 * show clear band dominance without saturation.
 */
class AudioCaptureTest {

    private fun generateSine(freqHz: Float, amplitude: Float, numSamples: Int = 8000, sampleRate: Int = SpectralEnergy.SAMPLE_RATE_HZ): ShortArray {
        val samples = ShortArray(numSamples)
        val rate = sampleRate.toDouble()
        for (i in 0 until numSamples) {
            val t = i / rate
            val v = amplitude * sin(2.0 * PI * freqHz * t)
            samples[i] = (v * 32767.0).toInt().coerceIn(-32768, 32767).toShort()
        }
        return samples
    }

    @Test
    fun testBand0Dominance_250Hz() {
        // 250 Hz is inside Band 0: [0, 500 Hz)
        val samples = generateSine(freqHz = 250f, amplitude = 0.25f)
        val features = FloatArray(4)
        SpectralEnergy.computeBands(samples, features)

        println("250 Hz features: ${features.joinToString { "%.3f".format(it) }}")

        // Assert Band 0 is dominant
        assertTrue("Band 0 must exceed Band 1", features[0] > features[1])
        assertTrue("Band 0 must exceed Band 2", features[0] > features[2])
        assertTrue("Band 0 must exceed Band 3", features[0] > features[3])

        // Assert non-saturating (within [0.4, 0.95])
        assertTrue("Band 0 must not saturate (was ${features[0]})", features[0] < 0.95f)
        assertTrue("Band 0 must be audible (was ${features[0]})", features[0] > 0.40f)
    }

    @Test
    fun testBand1Dominance_1000Hz() {
        // 1000 Hz is inside Band 1: [500, 1500 Hz)
        val samples = generateSine(freqHz = 1000f, amplitude = 0.25f)
        val features = FloatArray(4)
        SpectralEnergy.computeBands(samples, features)

        println("1000 Hz features: ${features.joinToString { "%.3f".format(it) }}")

        assertTrue("Band 1 must exceed Band 0", features[1] > features[0])
        assertTrue("Band 1 must exceed Band 2", features[1] > features[2])
        assertTrue("Band 1 must exceed Band 3", features[1] > features[3])
        assertTrue("Band 1 must not saturate", features[1] < 0.95f)
        assertTrue("Band 1 must be audible", features[1] > 0.40f)
    }

    @Test
    fun testBand2Dominance_2500Hz() {
        // 2500 Hz is inside Band 2: [1500, 4000 Hz)
        val samples = generateSine(freqHz = 2500f, amplitude = 0.25f)
        val features = FloatArray(4)
        SpectralEnergy.computeBands(samples, features)

        println("2500 Hz features: ${features.joinToString { "%.3f".format(it) }}")

        assertTrue("Band 2 must exceed Band 0", features[2] > features[0])
        assertTrue("Band 2 must exceed Band 1", features[2] > features[1])
        assertTrue("Band 2 must exceed Band 3", features[2] > features[3])
        assertTrue("Band 2 must not saturate", features[2] < 0.95f)
        assertTrue("Band 2 must be audible", features[2] > 0.40f)
    }

    @Test
    fun testBand3Dominance_6000Hz() {
        // 6000 Hz is inside Band 3: [4000, 8000 Hz]
        val samples = generateSine(freqHz = 6000f, amplitude = 0.25f)
        val features = FloatArray(4)
        SpectralEnergy.computeBands(samples, features)

        println("6000 Hz features: ${features.joinToString { "%.3f".format(it) }}")

        assertTrue("Band 3 must exceed Band 0", features[3] > features[0])
        assertTrue("Band 3 must exceed Band 1", features[3] > features[1])
        assertTrue("Band 3 must exceed Band 2", features[3] > features[2])
        assertTrue("Band 3 must not saturate", features[3] < 0.95f)
        assertTrue("Band 3 must be audible", features[3] > 0.40f)
    }

    @Test
    fun testBand3Dominance_6000Hz_at48kHz() {
        // 6000 Hz sine at 48 kHz sample rate — verifies rate-adaptive spectral analysis
        val rate = 48000
        val numSamples = rate / 2  // 0.5 s = 24000 samples
        val samples = generateSine(freqHz = 6000f, amplitude = 0.25f, numSamples = numSamples, sampleRate = rate)
        val features = FloatArray(4)
        SpectralEnergy.computeBands(samples, features, rate)

        println("6000 Hz @48kHz features: ${features.joinToString { "%.3f".format(it) }}")

        assertTrue("Band 3 must exceed Band 0 at 48kHz", features[3] > features[0])
        assertTrue("Band 3 must exceed Band 1 at 48kHz", features[3] > features[1])
        assertTrue("Band 3 must exceed Band 2 at 48kHz", features[3] > features[2])
        assertTrue("Band 3 must not saturate at 48kHz", features[3] < 0.95f)
        assertTrue("Band 3 must be audible at 48kHz", features[3] > 0.40f)
    }

    @Test
    fun testSilenceEnergy() {
        val samples = ShortArray(8000) // All zero
        val features = FloatArray(4)
        SpectralEnergy.computeBands(samples, features)

        assertEquals(0.0f, features[0], 0.001f)
        assertEquals(0.0f, features[1], 0.001f)
        assertEquals(0.0f, features[2], 0.001f)
        assertEquals(0.0f, features[3], 0.001f)
    }

    // --- Timestamp Math Tests ---

    @Test
    fun testTimestampMath_monotonicAndAge() {
        val anchorMonoS = 1000.0
        val anchorElapsedNs = 50_000_000_000L // 50s
        val readElapsedNs = 50_250_000_000L   // +250ms
        val nowElapsedNs = 50_255_000_000L    // +255ms (5ms processing latency)

        val tsMono = AudioCapture.computeTsMono(anchorMonoS, anchorElapsedNs, readElapsedNs)
        val receiveMono = AudioCapture.computeReceiveMono(anchorMonoS, anchorElapsedNs, nowElapsedNs)
        val sampleAgeS = AudioCapture.computeLastSampleAgeS(nowElapsedNs, readElapsedNs)

        // 1000.0 + 0.250 = 1000.250
        assertEquals(1000.250, tsMono, 0.000001)
        // 1000.0 + 0.255 = 1000.255
        assertEquals(1000.255, receiveMono, 0.000001)
        // receive_ts_mono >= ts_mono contract
        assertTrue("receive_ts_mono must be >= ts_mono", receiveMono >= tsMono)
        // Age is exactly 5ms (0.005s)
        assertEquals(0.005, sampleAgeS, 0.000001)
    }

    @Test
    fun testTimestampMath_clockJitter() {
        // If clock jitter reports nowElapsedNs slightly earlier than readElapsedNs,
        // last_sample_age_s must clamp to 0.0, never negative
        val readElapsedNs = 50_000_000_000L
        val nowElapsedNs = 49_999_999_000L // -1 microsecond jitter
        val age = AudioCapture.computeLastSampleAgeS(nowElapsedNs, readElapsedNs)
        assertEquals(0.0, age, 0.0)
    }

    // --- Observation JSON Contract Tests ---

    @Test
    fun testObservationJson_clean() {
        val features = floatArrayOf(0.5f, 0.2f, 0.1f, 0.05f)
        val jsonStr = AudioCapture.formatObservationJson(
            sessionId = "sess_clean",
            obsId = "sess_clean-obs-1",
            elapsedNs = 123456789L,
            tsMono = 100.5,
            receiveMono = 100.51,
            tsWall = 1773000000.0,
            features = features,
            sampleCount = 8000,
            lastSampleAgeS = 0.01,
            quality = 0.98f,
            missing = false,
            statusReason = ""
        )

        val json = org.json.JSONObject(jsonStr)
        assertEquals("watcher/observation/3", json.getString("version"))
        assertEquals("sess_clean-obs-1", json.getString("id"))
        assertEquals("sess_clean", json.getString("session_id"))
        assertEquals("cap-mic-builtin-01", json.getString("capability_id"))
        assertEquals("mic", json.getString("source"))
        assertEquals("live", json.getString("provenance"))
        assertEquals("elapsed_realtime", json.getString("clock_domain"))
        assertEquals(123456789L, json.getLong("source_elapsed_ns"))
        assertEquals(100.5, json.getDouble("ts_mono"), 0.0001)
        assertEquals(100.51, json.getDouble("receive_ts_mono"), 0.0001)
        assertEquals("watcher/features/band_energy/1", json.getString("feature_schema"))
        assertEquals(8000, json.getInt("sample_count"))
        assertEquals(0.98, json.getDouble("quality"), 0.001)
        assertFalse(json.getBoolean("missing"))
        assertEquals("", json.getString("status_reason"))
        assertEquals(4, json.getJSONArray("features").length())
    }

    @Test
    fun testObservationJson_silenced() {
        val jsonStr = AudioCapture.formatObservationJson(
            sessionId = "sess_silence",
            obsId = "sess_silence-obs-2",
            elapsedNs = 123456789L,
            tsMono = 100.5,
            receiveMono = 100.5,
            tsWall = 1773000000.0,
            features = floatArrayOf(0f, 0f, 0f, 0f),
            sampleCount = 8000,
            lastSampleAgeS = 0.0,
            quality = 0.0f,
            missing = true,
            statusReason = "os_silenced"
        )

        val json = org.json.JSONObject(jsonStr)
        assertEquals(0.0, json.getDouble("quality"), 0.0001)
        assertTrue(json.getBoolean("missing"))
        assertEquals("os_silenced", json.getString("status_reason"))
    }

    @Test
    fun testObservationJson_preempted() {
        val jsonStr = AudioCapture.formatObservationJson(
            sessionId = "sess_preempt",
            obsId = "sess_preempt-obs-3",
            elapsedNs = 123456789L,
            tsMono = 100.5,
            receiveMono = 100.5,
            tsWall = 1773000000.0,
            features = floatArrayOf(0f, 0f, 0f, 0f),
            sampleCount = 8000,
            lastSampleAgeS = 0.0,
            quality = 0.0f,
            missing = true,
            statusReason = "mic_preempted"
        )

        val json = org.json.JSONObject(jsonStr)
        assertEquals(0.0, json.getDouble("quality"), 0.0001)
        assertTrue(json.getBoolean("missing"))
        assertEquals("mic_preempted", json.getString("status_reason"))
    }

    // --- Lifecycle & Idempotency Tests ---

    @Test
    fun testPartialReadsAccumulateWithoutStalePcm() {
        val capture = AudioCapture(
            activityProvider = { null },
            onObservation = {},
            onState = {},
            onError = { _, _ -> }
        )
        val hop = ShortArray(AudioCapture.HOP_SAMPLES) { (-7).toShort() }
        val firstRead = ShortArray(1500) { 11 }
        val secondRead = ShortArray(AudioCapture.HOP_SAMPLES - firstRead.size) { 22 }

        var filled = capture.appendReadToHop(hop, 0, firstRead, firstRead.size)
        assertEquals(1500, filled)
        assertTrue(hop.take(firstRead.size).all { it == 11.toShort() })
        assertTrue(hop.drop(firstRead.size).all { it == (-7).toShort() })

        filled = capture.appendReadToHop(hop, filled, secondRead, secondRead.size)
        assertEquals(AudioCapture.HOP_SAMPLES, filled)
        assertTrue(hop.take(firstRead.size).all { it == 11.toShort() })
        assertTrue(hop.drop(firstRead.size).all { it == 22.toShort() })
    }

    @Test
    fun testCaptureRunCleanupOwnsOnlyItsResource() {
        val capture = AudioCapture(
            activityProvider = { null },
            onObservation = {},
            onState = {},
            onError = { _, _ -> }
        )
        val oldRun = AudioCapture.CaptureRun("old")
        val newRun = AudioCapture.CaptureRun("new")
        val released = mutableListOf<String>()

        assertTrue(capture.cleanupRunOnce(oldRun) { released.add(it) })
        assertFalse(capture.cleanupRunOnce(oldRun) { released.add(it) })
        assertEquals(listOf("old"), released)

        assertTrue(capture.cleanupRunOnce(newRun) { released.add(it) })
        assertEquals(listOf("old", "new"), released)
    }

    @Test
    fun testGenerationRegistryIgnoresStaleStopAndDestroy() {
        val registry = GenerationRegistry<Any>()
        val oldOwner = Any()
        val newOwner = Any()
        val oldGeneration = registry.register(oldOwner) {}
        val newGeneration = registry.register(newOwner) {}

        assertFalse(registry.clear(oldGeneration))
        assertEquals(null, registry.consume(oldGeneration))
        assertTrue(registry.ownerFor(newGeneration) === newOwner)
        assertTrue(registry.matches(newOwner, newGeneration))
        assertTrue(registry.clear(newGeneration))
        assertEquals(null, registry.ownerFor(newGeneration))
    }

    @Test
    fun testPendingStopEmitsTerminalStopped() {
        val states = mutableListOf<String>()
        val capture = AudioCapture(
            activityProvider = { null },
            onObservation = {},
            onState = { states.add(it) },
            onError = { _, _ -> }
        )

        assertTrue(capture.stop(emitStoppedIfIdle = true))
        assertEquals(listOf("stopped"), states)
    }

    @Test
    fun testLifecycle_initFailedWithoutActivity() {
        var errorCode = 0
        var errorMsg = ""
        val capture = AudioCapture(
            activityProvider = { null },
            onObservation = {},
            onState = {},
            onError = { code, msg ->
                errorCode = code
                errorMsg = msg
            }
        )

        assertFalse("Capture must not be running initially", capture.isRunning())
        val started = capture.start("test_session", 10.0, 1000L)
        assertFalse("Start must fail when activity is null", started)
        assertFalse("Capture must not be running on failed start", capture.isRunning())
        assertEquals(AudioCapture.ERROR_INIT_FAILED, errorCode)
        assertTrue(errorMsg.contains("Godot activity is null"))
    }

    @Test
    fun testLifecycle_cleanupResourcesIdempotent() {
        val stateCount = java.util.concurrent.atomic.AtomicInteger(0)
        val capture = AudioCapture(
            activityProvider = { null },
            onObservation = {},
            onState = { state ->
                if (state == "stopped") {
                    stateCount.incrementAndGet()
                }
            },
            onError = { _, _ -> }
        )

        // Multiple calls to cleanupResources or stop
        capture.cleanupResources()
        capture.cleanupResources()
        capture.stop()
        capture.stop()

        // Initially stopped, isCleanedUp is true so it won't fire state changes repeatedly
        assertEquals(0, stateCount.get())
    }

    @Test
    fun testLifecycle_preemptionToggle() {
        val capture = AudioCapture(
            activityProvider = { null },
            onObservation = {},
            onState = {},
            onError = { _, _ -> }
        )

        capture.setPreempted(true)
        capture.setPreempted(false)
        assertFalse(capture.isRunning())
    }
}
