package com.ix64.hexy.mnn

import android.Manifest
import android.content.Context
import android.content.pm.PackageManager
import android.media.AudioFormat
import android.media.AudioManager
import android.media.AudioRecord
import android.media.MediaRecorder
import android.os.Build
import android.os.SystemClock
import android.util.Log
import org.json.JSONArray
import org.json.JSONObject
import java.util.concurrent.atomic.AtomicBoolean
import kotlin.math.cos
import kotlin.math.log10
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sin

/**
 * Rate-adaptive spectral feature computation.
 * Implements frame-averaged power spectrum over a 0.5 s window
 * using periodic (DFT-even) Hann-windowed Radix-2 FFT blocks
 * with 50% overlap. Supports 48000, 44100, and 16000 Hz sample rates
 * with proportionally scaled FFT frame sizes (2048/1024/512).
 */
object SpectralEnergy {
    const val SAMPLE_RATE_HZ = 16000
    const val FRAME_SIZE = 512
    const val HOP_SIZE = 256
    const val NUM_BANDS = 4

    /**
     * Returns the FFT frame size (power-of-2) for a given sample rate.
     * Chosen to keep frequency resolution reasonable (~23-43 Hz/bin).
     */
    fun frameSizeForRate(rate: Int): Int = when {
        rate >= 48000 -> 2048   // 23.4 Hz/bin at 48 kHz
        rate >= 44100 -> 1024   // 43.1 Hz/bin at 44.1 kHz
        else -> 512             // 31.25 Hz/bin at 16 kHz
    }

    // Precomputed periodic (DFT-even) Hann window for legacy 512-point FFT
    val hannWindow = FloatArray(FRAME_SIZE) { i ->
        (0.5 * (1.0 - cos(2.0 * Math.PI * i / FRAME_SIZE))).toFloat()
    }

    // Cached Hann windows per frame size (seeded with the legacy 512-point window)
    private val hannWindowCache = HashMap<Int, FloatArray>().apply {
        put(FRAME_SIZE, hannWindow)
    }

    @Synchronized
    fun hannWindowForSize(size: Int): FloatArray {
        return hannWindowCache.getOrPut(size) {
            FloatArray(size) { i ->
                (0.5 * (1.0 - cos(2.0 * Math.PI * i / size))).toFloat()
            }
        }
    }

    /**
     * In-place Radix-2 Cooley-Tukey FFT.
     * Arrays real and imag must have length equal to FRAME_SIZE (512).
     */
    fun fft(real: FloatArray, imag: FloatArray) {
        val n = real.size
        var j = 0
        for (i in 0 until n - 1) {
            if (i < j) {
                val tr = real[i]
                real[i] = real[j]
                real[j] = tr
                val ti = imag[i]
                imag[i] = imag[j]
                imag[j] = ti
            }
            var k = n shr 1
            while (k <= j) {
                j -= k
                k = k shr 1
            }
            j += k
        }

        var l = 2
        while (l <= n) {
            val halfL = l shr 1
            val angle = -2.0 * Math.PI / l
            val wStepR = cos(angle).toFloat()
            val wStepI = sin(angle).toFloat()

            var i = 0
            while (i < n) {
                var wR = 1.0f
                var wI = 0.0f
                for (m in 0 until halfL) {
                    val pos = i + m
                    val match = pos + halfL
                    val uR = real[pos]
                    val uI = imag[pos]
                    val vR = real[match] * wR - imag[match] * wI
                    val vI = real[match] * wI + imag[match] * wR

                    real[pos] = uR + vR
                    imag[pos] = uI + vI
                    real[match] = uR - vR
                    imag[match] = uI - vI

                    val nextWR = wR * wStepR - wI * wStepI
                    val nextWI = wR * wStepI + wI * wStepR
                    wR = nextWR
                    wI = nextWI
                }
                i += l
            }
            l = l shl 1
        }
    }

    /**
     * Computes 4-band normalized log energy averaged across the full window.
     * Bands:
     *   Band 0: [0, 500 Hz)
     *   Band 1: [500, 1500 Hz)
     *   Band 2: [1500, 4000 Hz)
     *   Band 3: [4000, 8000 Hz]
     *
     * dB mapping:
     *   dB = 10 * log10(energy + 1e-12)
     *   norm = clamp((dB + 80.0) / 80.0, 0.0, 1.0)
     *
     * @param sampleRate Sample rate of the input window (default 16000 Hz).
     *   Frame size and Hann window are scaled automatically.
     */
    fun computeBands(window: ShortArray, outFeatures: FloatArray, sampleRate: Int = SAMPLE_RATE_HZ) {
        val frameSize = frameSizeForRate(sampleRate)
        val hopSize = frameSize / 2
        val hann = hannWindowForSize(frameSize)

        val numFrames = (window.size - frameSize) / hopSize + 1
        if (numFrames <= 0) {
            outFeatures.fill(0f)
            return
        }

        val real = FloatArray(frameSize)
        val imag = FloatArray(frameSize)
        val avgPower = FloatArray(frameSize / 2)
        val hzPerBin = sampleRate.toFloat() / frameSize.toFloat()

        for (f in 0 until numFrames) {
            val offset = f * hopSize
            for (i in 0 until frameSize) {
                val s = window[offset + i] / 32768.0f
                real[i] = s * hann[i]
                imag[i] = 0.0f
            }

            fft(real, imag)

            // Accumulate power normalized by frame size squared and number of frames
            val normFactor = frameSize.toFloat() * frameSize.toFloat() * numFrames.toFloat()
            for (b in 0 until frameSize / 2) {
                val r = real[b]
                val im = imag[b]
                avgPower[b] += (r * r + im * im) / normFactor
            }
        }

        var e0 = 1e-12f
        var e1 = 1e-12f
        var e2 = 1e-12f
        var e3 = 1e-12f

        // Cap at 8 kHz regardless of Nyquist frequency
        val maxBinFreq = min(8000f, sampleRate.toFloat() / 2f)
        for (b in 1 until frameSize / 2) {
            val freq = b * hzPerBin
            if (freq > maxBinFreq) break
            val p = avgPower[b]
            when {
                freq < 500f -> e0 += p
                freq < 1500f -> e1 += p
                freq < 4000f -> e2 += p
                else -> e3 += p
            }
        }

        outFeatures[0] = normDb(e0)
        outFeatures[1] = normDb(e1)
        outFeatures[2] = normDb(e2)
        outFeatures[3] = normDb(e3)
    }

    fun normDb(energy: Float): Float {
        val db = 10.0f * log10(max(1e-12f, energy))
        val norm = (db + 80.0f) / 80.0f
        return max(0.0f, min(1.0f, norm))
    }
}

/**
 * Native PCM Audio Capture for Hexy Watcher (mono 16-bit PCM).
 * Tries capture at 48000 Hz, falls back to 44100, then 16000.
 * Continuous capture streaming with 0.5 s sliding window and 0.25 s hop,
 * emitting v3 Observation JSON records with rate-adaptive spectral features.
 */
class AudioCapture(
    private val activityProvider: () -> android.app.Activity?,
    private val onObservation: (String) -> Unit,
    private val onState: (String) -> Unit,
    private val onError: (Int, String) -> Unit
) {

    companion object {
        private const val TAG = "HexyAudioCapture"
        // Legacy constants (kept for backward compat with tests)
        const val SAMPLE_RATE_HZ = 16000
        const val WINDOW_SAMPLES = 8000   // 0.5 s window at 16 kHz
        const val HOP_SAMPLES = 4000      // 0.25 s hop at 16 kHz

        // Preferred capture rates in priority order
        val PREFERRED_RATES = intArrayOf(48000, 44100, 16000)
        const val FEATURE_DIM = 4

        const val ERROR_NO_PERMISSION = -101
        const val ERROR_INIT_FAILED = -102
        const val ERROR_READ_FAILED = -103
        const val ERROR_STOP_TIMEOUT = -104
        const val ERROR_FOREGROUND_SERVICE = -105

        const val MAX_CONSECUTIVE_ERRORS = 5

        fun computeTsMono(anchorMonoS: Double, anchorElapsedNs: Long, elapsedNs: Long): Double {
            return anchorMonoS + ((elapsedNs - anchorElapsedNs) / 1_000_000_000.0)
        }

        fun computeReceiveMono(anchorMonoS: Double, anchorElapsedNs: Long, nowElapsedNs: Long): Double {
            return anchorMonoS + ((nowElapsedNs - anchorElapsedNs) / 1_000_000_000.0)
        }

        fun computeLastSampleAgeS(nowElapsedNs: Long, elapsedNs: Long): Double {
            return max(0.0, (nowElapsedNs - elapsedNs) / 1_000_000_000.0)
        }

        fun formatObservationJson(
            sessionId: String,
            obsId: String,
            elapsedNs: Long,
            tsMono: Double,
            receiveMono: Double,
            tsWall: Double,
            features: FloatArray,
            sampleCount: Int,
            lastSampleAgeS: Double,
            quality: Float,
            missing: Boolean,
            statusReason: String
        ): String {
            val json = JSONObject().apply {
                put("version", "watcher/observation/3")
                put("id", obsId)
                put("session_id", sessionId)
                put("capability_id", "cap-mic-builtin-01")
                put("source", "mic")
                put("provenance", "live")
                put("clock_domain", "elapsed_realtime")
                put("source_elapsed_ns", elapsedNs)
                put("ts_mono", tsMono)
                put("receive_ts_mono", max(tsMono, receiveMono))
                put("ts_wall", tsWall)
                put("feature_schema", "watcher/features/band_energy/1")
                put("features", JSONArray().apply {
                    features.forEach { put(it.toDouble()) }
                })
                put("sample_count", sampleCount)
                put("last_sample_age_s", lastSampleAgeS)
                put("quality", quality.toDouble())
                put("accuracy", JSONObject.NULL)
                put("missing", missing)
                put("status_reason", statusReason)
            }
            return json.toString()
        }
    }

    internal class CaptureRun<T>(val resource: T) {
        val running = AtomicBoolean(false)
        val cleaned = AtomicBoolean(false)
        @Volatile var worker: Thread? = null
    }

    private val lifecycleLock = Any()
    private val activeRunLock = Any()
    @Volatile private var activeRun: CaptureRun<AudioRecord>? = null

    @Volatile
    private var isPreempted: Boolean = false

    private var currentSessionId: String = ""
    private var obsCounter: Long = 0L
    private var lastObsTsMono: Double = 0.0

    // Clock anchor pair between elapsedRealtimeNanos and monotonic seconds
    private var sessionAnchorElapsedNs: Long = 0L
    private var sessionAnchorMonoS: Double = 0.0

    // Rate-dependent parameters (set in start())
    private var effectiveRate: Int = SAMPLE_RATE_HZ
    private var windowSamples: Int = WINDOW_SAMPLES
    private var hopSamples: Int = HOP_SAMPLES

    // Sliding ring buffer for 0.5 s window (allocated in start())
    private var slidingBuffer = ShortArray(WINDOW_SAMPLES)
    private var bufferFilled = 0

    internal fun appendReadToHop(
        hopBuffer: ShortArray,
        hopFilled: Int,
        readBuffer: ShortArray,
        samplesRead: Int
    ): Int {
        require(hopFilled in 0..hopSamples)
        require(samplesRead in 0..readBuffer.size)
        require(hopFilled + samplesRead <= hopSamples)
        if (samplesRead > 0) {
            System.arraycopy(readBuffer, 0, hopBuffer, hopFilled, samplesRead)
        }
        return hopFilled + samplesRead
    }

    fun isRunning(): Boolean = activeRun?.running?.get() == true

    fun setPreempted(preempted: Boolean) {
        isPreempted = preempted
    }

    fun getClockAnchorMono(): Double = sessionAnchorMonoS
    fun getClockAnchorElapsedNs(): Long = sessionAnchorElapsedNs

    /**
     * Starts continuous audio capture for the given session with injected clock anchor pair.
     */
    fun start(sessionId: String, anchorMonoS: Double, anchorElapsedNs: Long): Boolean =
        synchronized(lifecycleLock) { startLocked(sessionId, anchorMonoS, anchorElapsedNs) }

    private fun startLocked(sessionId: String, anchorMonoS: Double, anchorElapsedNs: Long): Boolean {
        val previousRun = activeRun
        if (previousRun?.running?.get() == true) {
            Log.w(TAG, "AudioCapture already running")
            return true
        }
        if (previousRun?.worker?.isAlive == true) {
            Log.e(TAG, "AudioCapture cannot restart while the previous worker is still stopping")
            onError(ERROR_STOP_TIMEOUT, "Previous audio capture worker has not terminated")
            return false
        }
        if (previousRun != null) {
            cleanupRun(previousRun)
            clearActiveRun(previousRun)
        }

        val activity = activityProvider() ?: run {
            onError(ERROR_INIT_FAILED, "Godot activity is null")
            return false
        }

        if (activity.checkSelfPermission(Manifest.permission.RECORD_AUDIO) != PackageManager.PERMISSION_GRANTED) {
            onError(ERROR_NO_PERMISSION, "RECORD_AUDIO permission not granted")
            return false
        }

        currentSessionId = sessionId
        obsCounter = 0L
        lastObsTsMono = 0.0
        isPreempted = false

        // Injected clock anchor pair
        sessionAnchorMonoS = anchorMonoS
        sessionAnchorElapsedNs = anchorElapsedNs

        val audioManager = activity.getSystemService(Context.AUDIO_SERVICE) as? AudioManager
        val supportUnprocessedProp = audioManager?.getProperty(AudioManager.PROPERTY_SUPPORT_AUDIO_SOURCE_UNPROCESSED)
        val supportsUnprocessed = supportUnprocessedProp?.equals("true", ignoreCase = true) == true

        Log.i(TAG, "Audio source: UNPROCESSED=$supportsUnprocessed (PROPERTY=$supportUnprocessedProp), trying rates=${PREFERRED_RATES.joinToString()}")

        var record: AudioRecord? = null
        var chosenRate = PREFERRED_RATES.last()
        var chosenSourceName = "MIC"

        for (rate in PREFERRED_RATES) {
            val wSamples = rate / 2  // 0.5 s
            val minBufSize = AudioRecord.getMinBufferSize(
                rate, AudioFormat.CHANNEL_IN_MONO, AudioFormat.ENCODING_PCM_16BIT
            )
            if (minBufSize <= 0) {
                Log.d(TAG, "Rate $rate Hz not supported (minBufSize=$minBufSize)")
                continue
            }
            val bufSize = max(minBufSize, wSamples * 2)

            // Try UNPROCESSED first if supported
            if (supportsUnprocessed) {
                try {
                    record = AudioRecord(
                        MediaRecorder.AudioSource.UNPROCESSED, rate,
                        AudioFormat.CHANNEL_IN_MONO, AudioFormat.ENCODING_PCM_16BIT, bufSize
                    )
                    if (record.state == AudioRecord.STATE_INITIALIZED) {
                        chosenRate = rate
                        chosenSourceName = "UNPROCESSED"
                        break
                    }
                    record.release()
                    record = null
                } catch (t: Throwable) {
                    Log.w(TAG, "UNPROCESSED at $rate Hz failed", t)
                    try { record?.release() } catch (_: Throwable) {}
                    record = null
                }
            }

            // Try MIC
            try {
                record = AudioRecord(
                    MediaRecorder.AudioSource.MIC, rate,
                    AudioFormat.CHANNEL_IN_MONO, AudioFormat.ENCODING_PCM_16BIT, bufSize
                )
                if (record.state == AudioRecord.STATE_INITIALIZED) {
                    chosenRate = rate
                    chosenSourceName = "MIC"
                    break
                }
                record.release()
                record = null
            } catch (t: Throwable) {
                Log.w(TAG, "MIC at $rate Hz failed", t)
                try { record?.release() } catch (_: Throwable) {}
                record = null
            }
        }

        if (record == null || record.state != AudioRecord.STATE_INITIALIZED) {
            Log.e(TAG, "AudioRecord not initialized at any rate")
            onError(ERROR_INIT_FAILED, "AudioRecord not initialized")
            onState("stopped")
            return false
        }

        // Set rate-dependent parameters
        effectiveRate = chosenRate
        windowSamples = effectiveRate / 2   // 0.5 s
        hopSamples = effectiveRate / 4      // 0.25 s
        slidingBuffer = ShortArray(windowSamples)
        bufferFilled = 0

        Log.i(TAG, "AudioRecord initialized: source=$chosenSourceName, rate=$effectiveRate Hz (actual=${record.sampleRate}), window=$windowSamples hop=$hopSamples")

        try {
            record.startRecording()
        } catch (t: Throwable) {
            Log.e(TAG, "AudioRecord startRecording failed", t)
            onError(ERROR_INIT_FAILED, "startRecording failed: ${t.message}")
            releaseRecord(record)
            onState("stopped")
            return false
        }

        val run = CaptureRun(record)
        run.running.set(true)
        val worker = Thread({ captureLoop(run) }, "hexy-audio-capture").apply {
            isDaemon = true
        }
        run.worker = worker
        synchronized(activeRunLock) { activeRun = run }
        worker.start()
        onState("running")

        Log.i(TAG, "AudioCapture started successfully for session: $sessionId at $effectiveRate Hz")
        return true
    }

    private fun releaseRecord(record: AudioRecord) {
        try {
            if (record.recordingState == AudioRecord.RECORDSTATE_RECORDING) {
                record.stop()
            }
            record.release()
        } catch (t: Throwable) {
            Log.w(TAG, "Exception releasing AudioRecord", t)
        }
    }

    internal fun <T> cleanupRunOnce(run: CaptureRun<T>, cleanup: (T) -> Unit): Boolean {
        if (!run.cleaned.compareAndSet(false, true)) return false
        cleanup(run.resource)
        return true
    }

    private fun cleanupRun(run: CaptureRun<AudioRecord>) {
        if (!cleanupRunOnce(run, ::releaseRecord)) return
        onState("stopped")
        Log.i(TAG, "AudioCapture resources released cleanly")
    }

    internal fun cleanupResources() {
        val run = activeRun ?: return
        cleanupRun(run)
        clearActiveRun(run)
    }

    private fun clearActiveRun(run: CaptureRun<AudioRecord>) {
        synchronized(activeRunLock) {
            if (activeRun === run) activeRun = null
        }
    }

    /**
     * Stops continuous audio capture cleanly without releasing in-flight reads.
     */
    fun stop(emitStoppedIfIdle: Boolean = false): Boolean =
        synchronized(lifecycleLock) { stopLocked(emitStoppedIfIdle) }

    private fun stopLocked(emitStoppedIfIdle: Boolean): Boolean {
        val run = activeRun
        if (run == null) {
            if (emitStoppedIfIdle) onState("stopped")
            return true
        }
        run.running.set(false)

        // 1. Stop record first to unblock any blocking read
        try {
            run.resource.apply {
                if (recordingState == AudioRecord.RECORDSTATE_RECORDING) stop()
            }
        } catch (t: Throwable) {
            Log.w(TAG, "Exception calling record.stop()", t)
        }

        // 2. Wait for capture thread to exit
        val thread = run.worker
        if (thread != null && thread !== Thread.currentThread()) {
            try {
                thread.interrupt()
                thread.join(1000)
            } catch (t: Throwable) {
                Log.w(TAG, "Exception joining capture thread", t)
            }
        }
        if (thread?.isAlive == true) {
            Log.e(TAG, "Audio capture worker did not terminate within 1000 ms; deferring AudioRecord release")
            onError(ERROR_STOP_TIMEOUT, "Audio capture worker did not terminate within 1000 ms")
            return false
        }
        run.worker = null

        // 3. Safe to release record now that thread has terminated
        cleanupRun(run)
        clearActiveRun(run)
        return true
    }

    private fun captureLoop(run: CaptureRun<AudioRecord>) {
        val readBuffer = ShortArray(hopSamples)
        val hopBuffer = ShortArray(hopSamples)
        var hopFilled = 0
        var consecutiveErrors = 0

        try {
            while (run.running.get()) {
                val record = run.resource

                val readStartElapsedNs = SystemClock.elapsedRealtimeNanos()
                val samplesRead = record.read(readBuffer, 0, hopSamples - hopFilled)
                val readEndElapsedNs = SystemClock.elapsedRealtimeNanos()

                if (!run.running.get()) break

                if (samplesRead < 0) {
                    consecutiveErrors++
                    Log.e(TAG, "AudioRecord.read error: $samplesRead (consecutive: $consecutiveErrors)")

                    if (consecutiveErrors >= MAX_CONSECUTIVE_ERRORS) {
                        Log.e(TAG, "Exceeded max consecutive read errors. Terminating capture.")
                        emitErrorObservation(readEndElapsedNs, "adapter_error")
                        onError(ERROR_READ_FAILED, "AudioRecord.read sustained error: $samplesRead")
                        run.running.set(false)
                        break
                    }

                    try {
                        Thread.sleep(50)
                    } catch (_: InterruptedException) {
                        break
                    }
                    continue
                }
                if (samplesRead == 0) continue
                consecutiveErrors = 0

                hopFilled = appendReadToHop(hopBuffer, hopFilled, readBuffer, samplesRead)
                if (hopFilled < hopSamples) continue

                // Append only after a complete hop has been freshly read.
                System.arraycopy(slidingBuffer, hopSamples, slidingBuffer, 0, windowSamples - hopSamples)
                System.arraycopy(hopBuffer, 0, slidingBuffer, windowSamples - hopSamples, hopSamples)
                bufferFilled = min(windowSamples, bufferFilled + hopSamples)
                hopFilled = 0

                if (bufferFilled >= windowSamples) {
                    obsCounter++
                    val isSilenced = checkSilenced(record, slidingBuffer, windowSamples)
                    val obsJson = processWindow(readEndElapsedNs, slidingBuffer, isSilenced)
                    val readDurationMs = (readEndElapsedNs - readStartElapsedNs) / 1_000_000.0
                    val tsMono = computeTsMono(sessionAnchorMonoS, sessionAnchorElapsedNs, readEndElapsedNs)
                    val deltaMonoS = if (obsCounter > 1 && lastObsTsMono > 0.0) tsMono - lastObsTsMono else 0.0
                    lastObsTsMono = tsMono
                    Log.d(TAG, "obs #$obsCounter emitted: tsMono=%.4f deltaMono=%.4fs readDur=%.1fms".format(tsMono, deltaMonoS, readDurationMs))
                    onObservation(obsJson)
                }
            }
        } finally {
            run.running.set(false)
            cleanupRun(run)
            run.worker = null
            clearActiveRun(run)
        }
    }

    private fun checkSilenced(record: AudioRecord, buffer: ShortArray, count: Int): Boolean {
        // Platform check: Android 10+ (API 29+) isClientSilenced
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            try {
                val config = record.activeRecordingConfiguration
                if (config != null && config.isClientSilenced) {
                    return true
                }
            } catch (_: Throwable) {}
        }

        // Bitwise-zero energy check across full count (8000 samples)
        var allZero = true
        for (i in 0 until count) {
            if (buffer[i] != 0.toShort()) {
                allZero = false
                break
            }
        }
        return allZero
    }

    /**
     * Extracts 4-band spectral log-energy features at effectiveRate and formats v3 Observation JSON.
     */
    internal fun processWindow(elapsedNs: Long, window: ShortArray, isSilenced: Boolean): String {
        val nowElapsedNs = SystemClock.elapsedRealtimeNanos()
        val lastSampleAgeS = computeLastSampleAgeS(nowElapsedNs, elapsedNs)
        val tsMono = computeTsMono(sessionAnchorMonoS, sessionAnchorElapsedNs, elapsedNs)
        val receiveMono = computeReceiveMono(sessionAnchorMonoS, sessionAnchorElapsedNs, nowElapsedNs)
        val tsWall = System.currentTimeMillis() / 1000.0

        val features = FloatArray(FEATURE_DIM)
        var quality = 0.98f
        var missing = false
        var statusReason = ""

        if (isSilenced) {
            features.fill(0.0f)
            quality = 0.0f
            missing = true
            statusReason = "os_silenced"
        } else if (isPreempted) {
            features.fill(0.0f)
            quality = 0.0f
            missing = true
            statusReason = "mic_preempted"
        } else {
            SpectralEnergy.computeBands(window, features, effectiveRate)
        }

        return formatObservationJson(
            sessionId = currentSessionId,
            obsId = "$currentSessionId-obs-$obsCounter",
            elapsedNs = elapsedNs,
            tsMono = tsMono,
            receiveMono = receiveMono,
            tsWall = tsWall,
            features = features,
            sampleCount = windowSamples,
            lastSampleAgeS = lastSampleAgeS,
            quality = quality,
            missing = missing,
            statusReason = statusReason
        )
    }

    private fun emitErrorObservation(elapsedNs: Long, reason: String) {
        val nowElapsedNs = SystemClock.elapsedRealtimeNanos()
        val lastSampleAgeS = computeLastSampleAgeS(nowElapsedNs, elapsedNs)
        val tsMono = computeTsMono(sessionAnchorMonoS, sessionAnchorElapsedNs, elapsedNs)
        val receiveMono = computeReceiveMono(sessionAnchorMonoS, sessionAnchorElapsedNs, nowElapsedNs)
        val tsWall = System.currentTimeMillis() / 1000.0

        val errorJson = formatObservationJson(
            sessionId = currentSessionId,
            obsId = "$currentSessionId-obs-err-$obsCounter",
            elapsedNs = elapsedNs,
            tsMono = tsMono,
            receiveMono = receiveMono,
            tsWall = tsWall,
            features = FloatArray(FEATURE_DIM),
            sampleCount = 0,
            lastSampleAgeS = lastSampleAgeS,
            quality = 0.0f,
            missing = true,
            statusReason = reason
        )
        onObservation(errorJson)
    }
}
