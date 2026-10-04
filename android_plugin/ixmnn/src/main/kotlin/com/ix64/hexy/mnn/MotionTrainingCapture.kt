package com.ix64.hexy.mnn

import android.content.Context
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.os.Handler
import android.os.Looper
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.io.FileOutputStream
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.security.MessageDigest
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.acos
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sqrt

/**
 * Foreground-only ordered motion capture for personal temporal training.
 *
 * This class owns listeners only between start/stop. It does not claim labels,
 * train a model, or alter Watcher's existing summary source. IxMnn registers
 * the approved JSON methods/signals separately.
 */
class MotionTrainingCapture(
    private val contextProvider: () -> Context?,
    private val onState: (String) -> Unit,
    private val onReady: (String) -> Unit,
    private val onError: (String) -> Unit,
) : SensorEventListener {

    companion object {
        const val SCHEMA_ID = "motion.temporal.v1"
        const val DTYPE = "float32_le"
        const val LAYOUT = "CT1"
        const val CHANNELS = 9
        const val SAMPLE_COUNT = 100
        const val TARGET_HZ = 50
        const val TARGET_STEP_NS = 20_000_000L
        const val WINDOW_SPAN_NS = (SAMPLE_COUNT - 1L) * TARGET_STEP_NS
        const val MAX_INTERPOLATION_GAP_NS = 80_000_000L
        const val MAX_RAW_EVENTS_PER_SENSOR = 1_024
        const val MAX_SESSION_DURATION_NS = 15_000_000_000L
        const val WINDOW_SELECTION_POLICY = "max-motion-energy-v1"
        const val WINDOW_SCORE_TIE_EPSILON = 1e-9
        private val SAFE_ID = Regex("^[A-Za-z0-9_-]{1,128}$")

        /** Absent/empty window_policy is the legacy fixed-block capture, byte for byte. */
        const val WINDOW_POLICY_DEFAULT = "default"
        const val WINDOW_POLICY_MOTION_ONSET = "motion_onset"
        const val ONSET_SELECTION_POLICY = "motion-onset-v1+max-motion-energy-v1"

        /**
         * An armed watching trial is foreground-only but must outlive the 15 s
         * lesson deadline: it may sit quiet for a long time waiting for a
         * gesture. 120 s is still a hard bound, so nothing can leak, and the
         * GDScript caller simply re-arms after it fires.
         */
        const val MAX_ONSET_SESSION_DURATION_NS = 120_000_000_000L

        /**
         * After a motion_onset trial materializes a window the listeners stay
         * registered for this long, so the immediately following motion_onset
         * trial re-arms with zero dead time and an already-warm quiet baseline.
         * Any other start, stop, pause, consent revocation or destroy releases
         * the grace holder at once.
         */
        const val ONSET_GRACE_NS = 3_000_000_000L

        internal fun normalizeWindowPolicy(value: String): String =
            if (value.isEmpty()) WINDOW_POLICY_DEFAULT else value

        internal fun knownWindowPolicy(value: String): Boolean =
            normalizeWindowPolicy(value) in listOf(WINDOW_POLICY_DEFAULT, WINDOW_POLICY_MOTION_ONSET)

        /**
         * motion_onset is only legal for foreground watching: it never carries a
         * human label, so it can never be mistaken for training evidence.
         */
        internal fun windowPolicyAllowed(policy: String, labelProvenance: String, provenance: String): Boolean {
            if (!knownWindowPolicy(policy)) return false
            if (normalizeWindowPolicy(policy) != WINDOW_POLICY_MOTION_ONSET) return true
            return labelProvenance == "unlabeled_perform" && provenance == "live"
        }

        internal fun windowPolicies(): JSONArray =
            JSONArray(listOf(WINDOW_POLICY_DEFAULT, WINDOW_POLICY_MOTION_ONSET))

        fun tensorContract(): JSONObject = JSONObject()
            .put("dtype", DTYPE)
            .put("shape", JSONArray(listOf(CHANNELS, SAMPLE_COUNT, 1)))
            .put("layout", LAYOUT)
            .put("sample_count", SAMPLE_COUNT)
            .put("target_hz", TARGET_HZ)
            .put("required_sensor_types", JSONArray(listOf(
                Sensor.TYPE_ACCELEROMETER, Sensor.TYPE_GYROSCOPE, Sensor.TYPE_GRAVITY,
            )))
            .put("linear_acceleration_derivation", "accelerometer_minus_gravity")
            .put("channels", JSONArray(listOf(
                "linear_accel_x", "linear_accel_y", "linear_accel_z",
                "gyro_x", "gyro_y", "gyro_z",
                "gravity_unit_x", "gravity_unit_y", "gravity_unit_z",
            )))

        internal fun safeId(value: String): Boolean = SAFE_ID.matches(value)

        // Mirrors Contracts.LABEL_PROVENANCE in scripts/core/learning/contracts.gd.
        // "unlabeled_perform" is what perform and foreground watching send: those
        // windows carry no human label and are never training evidence.
        private val LABEL_PROVENANCE = listOf("human_confirmed", "validated_external", "unlabeled_perform")

        internal fun validLabelProvenance(value: String): Boolean = value in LABEL_PROVENANCE
    }

    private data class Request(
        val sessionId: String,
        val trialId: String,
        val skillId: String,
        val recordingGroupId: String,
        val label: String,
        val labelProvenance: String,
        val provenance: String,
        val placementId: String,
        val calibrationId: String,
        val windowPolicy: String,
    ) {
        val motionOnset: Boolean get() = windowPolicy == WINDOW_POLICY_MOTION_ONSET
        val sessionDurationNs: Long
            get() = if (motionOnset) MAX_ONSET_SESSION_DURATION_NS else MAX_SESSION_DURATION_NS
    }

    private data class Active(
        val request: Request,
        val manager: SensorManager,
        val accelerometer: Sensor,
        val gyroscope: Sensor,
        val gravity: Sensor,
        val startedElapsedNs: Long,
        val accelerometerEvents: MutableList<MotionTensorBuilder.TimedVector> = mutableListOf(),
        val gyroscopeEvents: MutableList<MotionTensorBuilder.TimedVector> = mutableListOf(),
        val gravityEvents: MutableList<MotionTensorBuilder.TimedVector> = mutableListOf(),
        var accelerometerAccuracy: Int = SensorManager.SENSOR_STATUS_UNRELIABLE,
        var gyroscopeAccuracy: Int = SensorManager.SENSOR_STATUS_UNRELIABLE,
        var gravityAccuracy: Int = SensorManager.SENSOR_STATUS_UNRELIABLE,
        var accelerometerAccuracyReceived: Boolean = false,
        var gyroscopeAccuracyReceived: Boolean = false,
        var gravityAccuracyReceived: Boolean = false,
        val onset: MotionOnsetSession? = null,
        var announcedOnset: Boolean = false,
        var announcedCollecting: Boolean = false,
    )

    /** Listeners kept registered between consecutive motion_onset trials. */
    private class GraceHolder(val manager: SensorManager, val onset: MotionOnsetSession)

    private val lock = Any()
    private var active: Active? = null
    private val deadlineHandler = Handler(Looper.getMainLooper())
    private var deadlineRunnable: Runnable? = null
    private var grace: GraceHolder? = null
    private var graceRunnable: Runnable? = null

    fun capabilities(): String {
        val context = contextProvider()
        val manager = context?.getSystemService(Context.SENSOR_SERVICE) as? SensorManager
        val accelerometer = manager?.getDefaultSensor(Sensor.TYPE_ACCELEROMETER)
        val gyroscope = manager?.getDefaultSensor(Sensor.TYPE_GYROSCOPE)
        val gravity = manager?.getDefaultSensor(Sensor.TYPE_GRAVITY)
        val sensors = JSONObject()
            .put("accelerometer", sensorInfo(accelerometer))
            .put("gyroscope", sensorInfo(gyroscope))
            .put("gravity", sensorInfo(gravity))
        val available = context != null && manager != null && accelerometer != null && gyroscope != null && gravity != null
        return JSONObject()
            .put("schema_version", 1)
            .put("provider", "android_sensor_manager")
            .put("available", available)
            .put("reason_code", if (available) "" else "required_motion_sensor_missing")
            .put("schema_id", SCHEMA_ID)
            .put("tensor", tensorContract())
            .put("required_sensor_types", JSONArray(listOf(
                Sensor.TYPE_ACCELEROMETER, Sensor.TYPE_GYROSCOPE, Sensor.TYPE_GRAVITY,
            )))
            .put("linear_acceleration_derivation", "accelerometer_minus_gravity")
            .put("window_selection", JSONObject()
                .put("policy_id", WINDOW_SELECTION_POLICY)
                .put("label_independent", true))
            .put("window_policies", windowPolicies())
            .put("window_policy_detail", JSONObject()
                .put(WINDOW_POLICY_DEFAULT, JSONObject()
                    .put("policy_id", WINDOW_SELECTION_POLICY)
                    .put("max_session_ms", MAX_SESSION_DURATION_NS / 1_000_000L))
                .put(WINDOW_POLICY_MOTION_ONSET, JSONObject()
                    .put("policy_id", ONSET_SELECTION_POLICY)
                    .put("label_independent", true)
                    .put("requires_label_provenance", "unlabeled_perform")
                    .put("requires_provenance", "live")
                    .put("continuous_listeners", true)
                    .put("max_session_ms", MAX_ONSET_SESSION_DURATION_NS / 1_000_000L)
                    .put("grace_ms", ONSET_GRACE_NS / 1_000_000L)
                    .put("detector", MotionOnsetSession.detectorContract())))
            .put("sensors", sensors)
            .put("foreground_only", true)
            .toString()
    }

    fun start(requestJson: String): String {
        val request = parseRequest(requestJson)
            ?: return failure("invalid_request", "Motion trial request is invalid.")
        val context = contextProvider()
            ?: return failure("context_unavailable", "Android context is unavailable.")
        val manager = context.getSystemService(Context.SENSOR_SERVICE) as? SensorManager
            ?: return failure("sensor_manager_unavailable", "Android SensorManager is unavailable.")
        val accelerometer = manager.getDefaultSensor(Sensor.TYPE_ACCELEROMETER)
            ?: return failure("accelerometer_missing", "Accelerometer is unavailable.")
        val gyroscope = manager.getDefaultSensor(Sensor.TYPE_GYROSCOPE)
            ?: return failure("gyroscope_missing", "Gyroscope is unavailable.")
        val gravity = manager.getDefaultSensor(Sensor.TYPE_GRAVITY)
            ?: return failure("gravity_missing", "Gravity sensor is unavailable.")
        synchronized(lock) {
            if (active != null) return failure("capture_busy", "Another motion trial is active.")
            // A warm grace holder is only reusable by the next motion_onset trial
            // on the same SensorManager; anything else releases it first so the
            // default policy keeps its exact historical registration behaviour.
            val warm = grace
            val reusable = warm != null && request.motionOnset && warm.manager === manager
            if (!reusable) releaseGraceLocked()
            val carried = if (reusable) warm!!.onset else if (request.motionOnset) MotionOnsetSession() else null
            carried?.rearm()
            if (reusable) {
                graceRunnable?.let(deadlineHandler::removeCallbacks)
                graceRunnable = null
                grace = null
            }
            val next = Active(request, manager, accelerometer, gyroscope, gravity,
                android.os.SystemClock.elapsedRealtimeNanos(), onset = carried)
            active = next
            val registered = reusable ||
                (manager.registerListener(this, accelerometer, SensorManager.SENSOR_DELAY_GAME) &&
                    manager.registerListener(this, gyroscope, SensorManager.SENSOR_DELAY_GAME) &&
                    manager.registerListener(this, gravity, SensorManager.SENSOR_DELAY_GAME))
            if (!registered) {
                manager.unregisterListener(this)
                active = null
                return failure("sensor_registration_failed", "Required motion listeners could not be registered.")
            }
            val deadline = Runnable { expire(next) }
            deadlineRunnable = deadline
            deadlineHandler.postDelayed(deadline, request.sessionDurationNs / 1_000_000L)
        }
        onState(stateJson(if (request.motionOnset) "armed" else "capturing", request, ""))
        return JSONObject().put("ok", true).put("session_id", request.sessionId)
            .put("trial_id", request.trialId)
            .put("window_policy", request.windowPolicy).toString()
    }

    /** reason=complete is the only path allowed to emit a tensor. */
    fun stop(sessionId: String, reason: String): String {
        val stopped = synchronized(lock) {
            val current = active ?: return failure("capture_idle", "No motion trial is active.")
            if (sessionId != current.request.sessionId) {
                return failure("session_mismatch", "Stop belongs to another motion session.")
            }
            current.manager.unregisterListener(this)
            current.onset?.clear()
            releaseGraceLocked()
            deadlineRunnable?.let(deadlineHandler::removeCallbacks)
            deadlineRunnable = null
            active = null
            current
        }
        if (stopped.request.motionOnset && reason == "complete") {
            // A motion_onset trial materializes its own window the moment the
            // gesture ends; there is no caller-driven completion for it.
            return terminalFailure(stopped.request, "onset_completion_is_native",
                "A motion_onset trial emits its window on gesture end and cannot be completed by the caller.")
        }
        if (reason != "complete") {
            onState(stateJson("stopped", stopped.request, reason))
            return JSONObject().put("ok", true).put("session_id", sessionId)
                .put("state", "stopped").put("reason", reason).toString()
        }
        val unreliable = buildList {
            if (stopped.accelerometerAccuracyReceived && stopped.accelerometerAccuracy == SensorManager.SENSOR_STATUS_UNRELIABLE) add("accelerometer")
            if (stopped.gyroscopeAccuracyReceived && stopped.gyroscopeAccuracy == SensorManager.SENSOR_STATUS_UNRELIABLE) add("gyroscope")
            if (stopped.gravityAccuracyReceived && stopped.gravityAccuracy == SensorManager.SENSOR_STATUS_UNRELIABLE) add("gravity")
        }
        if (unreliable.isNotEmpty()) {
            return terminalFailure(stopped.request, "sensor_accuracy_unreliable",
                "Android reported unreliable accuracy for ${unreliable.joinToString()}.")
        }
        val built = MotionTensorBuilder.build(
            stopped.accelerometerEvents,
            stopped.gyroscopeEvents,
            stopped.gravityEvents,
        )
        if (!built.ok || built.tensor == null) {
            val code = built.errorCode.ifEmpty { "invalid_motion_window" }
            return terminalFailure(stopped.request, code, built.message)
        }
        return persist(stopped, built)
    }

    fun isRunning(): Boolean = synchronized(lock) { active != null }

    /** Releases the foreground sensor owner without ever materializing a trial. */
    fun shutdown(reason: String = "plugin_destroyed") {
        val stopped = synchronized(lock) {
            releaseGraceLocked()
            val current = active ?: return
            current.manager.unregisterListener(this)
            current.onset?.clear()
            deadlineRunnable?.let(deadlineHandler::removeCallbacks)
            deadlineRunnable = null
            active = null
            current
        }
        onState(stateJson("stopped", stopped.request, reason))
    }

    /** Must be called while holding [lock]. Unregisters any warm listeners. */
    private fun releaseGraceLocked() {
        val held = grace ?: return
        held.manager.unregisterListener(this)
        held.onset.clear()
        graceRunnable?.let(deadlineHandler::removeCallbacks)
        graceRunnable = null
        grace = null
    }

    override fun onSensorChanged(event: SensorEvent) {
        if (event.values.size < 3 || event.timestamp <= 0L) return
        val sample = MotionTensorBuilder.TimedVector(event.timestamp, event.values[0], event.values[1], event.values[2])
        if (!sample.finite()) return
        val kind = when (event.sensor.type) {
            Sensor.TYPE_ACCELEROMETER -> MotionOnsetSession.KIND_ACCELEROMETER
            Sensor.TYPE_GYROSCOPE -> MotionOnsetSession.KIND_GYROSCOPE
            Sensor.TYPE_GRAVITY -> MotionOnsetSession.KIND_GRAVITY
            else -> return
        }
        var expired: Active? = null
        var emitted: Active? = null
        var emittedWindow: MotionOnsetSession.Ready? = null
        var announce = ""
        var announceFor: Request? = null
        synchronized(lock) {
            val current = active
            if (current == null) {
                // Between consecutive motion_onset trials the listeners stay warm
                // so the quiet baseline never has to be relearned. Nothing is
                // ever emitted from this path.
                grace?.onset?.observeQuiet(kind, event.timestamp, sample.x, sample.y, sample.z)
                return
            }
            if (event.timestamp < current.startedElapsedNs) return
            val onset = current.onset
            if (onset != null) {
                if (event.timestamp - current.startedElapsedNs > current.request.sessionDurationNs) {
                    current.manager.unregisterListener(this)
                    onset.clear()
                    deadlineRunnable?.let(deadlineHandler::removeCallbacks)
                    deadlineRunnable = null
                    active = null
                    expired = current
                    return@synchronized
                }
                val ready = onset.offer(kind, event.timestamp, sample.x, sample.y, sample.z)
                if (!current.announcedOnset && onset.onsetConfirmed()) {
                    current.announcedOnset = true
                    announce = "onset"; announceFor = current.request
                }
                if (!current.announcedCollecting && onset.collecting()) {
                    current.announcedCollecting = true
                    announce = "collecting"; announceFor = current.request
                }
                if (ready != null) {
                    // One window per trial: GDScript consumes exactly one ready
                    // event per trial identity, and the tensor file is keyed by
                    // trial_id, so a second window inside the same trial could
                    // never be persisted. The listeners stay registered for the
                    // grace period so the caller's next trial re-arms instantly.
                    deadlineRunnable?.let(deadlineHandler::removeCallbacks)
                    deadlineRunnable = null
                    active = null
                    emitted = current
                    emittedWindow = ready
                    grace = GraceHolder(current.manager, onset)
                    val release = Runnable { releaseGrace() }
                    graceRunnable = release
                    deadlineHandler.postDelayed(release, ONSET_GRACE_NS / 1_000_000L)
                }
                return@synchronized
            }
            if (event.timestamp - current.startedElapsedNs > MAX_SESSION_DURATION_NS) {
                current.manager.unregisterListener(this)
                deadlineRunnable?.let(deadlineHandler::removeCallbacks)
                deadlineRunnable = null
                active = null
                expired = current
                return@synchronized
            }
            val target = when (event.sensor.type) {
                Sensor.TYPE_ACCELEROMETER -> current.accelerometerEvents
                Sensor.TYPE_GYROSCOPE -> current.gyroscopeEvents
                Sensor.TYPE_GRAVITY -> current.gravityEvents
                else -> return
            }
            if (target.isNotEmpty() && event.timestamp <= target.last().timestampNs) return
            target.add(sample)
            if (target.size > MAX_RAW_EVENTS_PER_SENSOR) target.removeAt(0)
        }
        if (announce.isNotEmpty()) announceFor?.let { onState(stateJson(announce, it, "")) }
        expired?.let {
            onError(errorJson(it.request, "capture_deadline_exceeded", deadlineMessage(it.request)))
            onState(stateJson("failed", it.request, "capture_deadline_exceeded"))
        }
        val window = emittedWindow
        emitted?.let { if (window != null) finalizeOnsetWindow(it, window) }
    }

    private fun releaseGrace() {
        synchronized(lock) { releaseGraceLocked() }
    }

    /** Runs the unchanged selection over the onset-bounded observation span. */
    private fun finalizeOnsetWindow(session: Active, ready: MotionOnsetSession.Ready) {
        val built = MotionTensorBuilder.build(ready.accelerometer, ready.gyroscope, ready.gravity)
        if (!built.ok || built.tensor == null) {
            val code = built.errorCode.ifEmpty { "invalid_motion_window" }
            terminalFailure(session.request, code, built.message)
            return
        }
        persist(session, built, ready)
    }

    private fun deadlineMessage(request: Request): String =
        "Motion capture exceeded its ${request.sessionDurationNs / 1_000_000_000L} second foreground deadline."

    override fun onAccuracyChanged(sensor: Sensor, accuracy: Int) {
        synchronized(lock) {
            val current = active ?: return
            when (sensor.type) {
                Sensor.TYPE_ACCELEROMETER -> {
                    current.accelerometerAccuracy = accuracy; current.accelerometerAccuracyReceived = true
                }
                Sensor.TYPE_GYROSCOPE -> {
                    current.gyroscopeAccuracy = accuracy; current.gyroscopeAccuracyReceived = true
                }
                Sensor.TYPE_GRAVITY -> {
                    current.gravityAccuracy = accuracy; current.gravityAccuracyReceived = true
                }
            }
        }
    }

    private fun persist(session: Active, built: MotionTensorBuilder.Result,
        ready: MotionOnsetSession.Ready? = null): String {
        val context = contextProvider()
            ?: return terminalFailure(session.request, "context_unavailable", "Android context disappeared before persistence.")
        val dir = File(context.filesDir, "learning/v1/${session.request.skillId}/capture")
        if (!dir.exists() && !dir.mkdirs()) return terminalFailure(session.request, "persistence_failure", "Capture directory could not be created.")
        val destination = File(dir, "${session.request.trialId}.f32")
        if (destination.exists()) return terminalFailure(session.request, "immutable_trial_collision", "Trial tensor already exists.")
        val temporary = File(dir, ".${session.request.trialId}.f32.tmp")
        val bytes = MotionTensorBuilder.toLittleEndianBytes(built.tensor!!)
        try {
            FileOutputStream(temporary).use { output ->
                output.write(bytes)
                output.fd.sync()
            }
            if (!temporary.renameTo(destination)) throw IllegalStateException("rename failed")
        } catch (t: Throwable) {
            temporary.delete()
            return terminalFailure(session.request, "persistence_failure", "Motion tensor could not be persisted.")
        }
        val sha256 = MotionTensorBuilder.sha256(bytes)
        val qualityFlags = built.qualityFlags.toMutableList()
        if (!session.accelerometerAccuracyReceived) qualityFlags += "accelerometer_accuracy_not_reported"
        if (!session.gyroscopeAccuracyReceived) qualityFlags += "gyroscope_accuracy_not_reported"
        if (!session.gravityAccuracyReceived) qualityFlags += "gravity_accuracy_not_reported"
        val metadata = JSONObject()
            .put("version", "hexy/motion-capture/1")
            .put("session_id", session.request.sessionId)
            .put("trial_id", session.request.trialId)
            .put("skill_id", session.request.skillId)
            .put("recording_group_id", session.request.recordingGroupId)
            .put("label", session.request.label)
            .put("label_provenance", session.request.labelProvenance)
            .put("provenance", session.request.provenance)
            .put("placement_id", session.request.placementId)
            .put("calibration_id", session.request.calibrationId)
            .put("schema_id", SCHEMA_ID)
            .put("clock_domain", "elapsed_realtime")
            .put("start_elapsed_ns", built.startElapsedNs)
            .put("end_elapsed_ns", built.endElapsedNs)
            .put("window_selection", JSONObject()
                .put("policy_id", if (ready == null) MotionTrainingCapture.WINDOW_SELECTION_POLICY
                    else MotionTrainingCapture.ONSET_SELECTION_POLICY)
                .put("window_policy", session.request.windowPolicy)
                .apply {
                    if (ready != null) put("onset", JSONObject()
                        .put("detector_id", MotionOnsetSession.DETECTOR_ID)
                        .put("onset_elapsed_ns", ready.onsetElapsedNs)
                        .put("gesture_end_elapsed_ns", ready.gestureEndElapsedNs)
                        .put("end_reason", ready.endReason)
                        .put("onset_threshold", ready.onsetThreshold)
                        .put("release_threshold", ready.releaseThreshold)
                        .put("baseline_median", ready.baselineMedian)
                        .put("baseline_mad", ready.baselineMad)
                        .put("trigger_activity", ready.triggerActivity))
                }
                .put("observation_start_elapsed_ns", built.observationStartElapsedNs)
                .put("observation_end_elapsed_ns", built.observationEndElapsedNs)
                .put("selected_start_elapsed_ns", built.startElapsedNs)
                .put("selected_end_elapsed_ns", built.endElapsedNs)
                .put("candidate_count", built.candidateCount)
                .put("activity", JSONObject()
                    .put("score", built.activityScore)
                    .put("linear_accel_std_norm", built.linearAccelStdNorm)
                    .put("gyro_std_norm", built.gyroStdNorm)
                    .put("gravity_path_radians", built.gravityPathRadians)))
            .put("tensor", tensorContract())
            .put("tensor_path", destination.absolutePath)
            .put("tensor_sha256", sha256)
            .put("tensor_bytes", bytes.size)
            .put("sensor_rates_hz", JSONObject(built.sensorRatesHz))
            .put("max_gaps_ns", JSONObject(built.maxGapsNs))
            .put("sensor_accuracy", JSONObject()
                .put("accelerometer", JSONObject().put("reported", session.accelerometerAccuracyReceived).put("value", session.accelerometerAccuracy))
                .put("gyroscope", JSONObject().put("reported", session.gyroscopeAccuracyReceived).put("value", session.gyroscopeAccuracy))
                .put("gravity", JSONObject().put("reported", session.gravityAccuracyReceived).put("value", session.gravityAccuracy)))
            .put("capture_quality", JSONObject()
                .put("score", built.qualityScore)
                .put("status", "valid")
                .put("flags", JSONArray(qualityFlags)))
            .put("unit_fixture", false)
        onReady(metadata.toString())
        onState(stateJson("ready", session.request, ""))
        return JSONObject().put("ok", true).put("state", "ready")
            .put("session_id", session.request.sessionId).put("trial_id", session.request.trialId).toString()
    }

    private fun parseRequest(json: String): Request? = try {
        val value = JSONObject(json)
        fun id(name: String): String = value.optString(name, "")
        val request = Request(
            id("session_id"), id("trial_id"), id("skill_id"), id("recording_group_id"),
            id("label"), id("label_provenance"), id("provenance"),
            id("placement_id"), id("calibration_id"),
            normalizeWindowPolicy(id("window_policy")),
        )
        if (!listOf(request.sessionId, request.trialId, request.skillId, request.recordingGroupId,
                request.label, request.placementId, request.calibrationId).all(::safeId)) null
        else if (!validLabelProvenance(request.labelProvenance)) null
        else if (request.provenance !in listOf("live", "recording_heldout")) null
        else if (!windowPolicyAllowed(request.windowPolicy, request.labelProvenance, request.provenance)) null
        else request
    } catch (_: Throwable) { null }

    private fun stateJson(state: String, request: Request, reason: String): String = JSONObject()
        .put("version", "hexy/motion-capture-state/1").put("state", state)
        .put("session_id", request.sessionId).put("trial_id", request.trialId)
        .put("window_policy", request.windowPolicy)
        .put("reason", reason).toString()

    private fun failure(code: String, message: String): String = JSONObject()
        .put("ok", false).put("error", JSONObject().put("code", code).put("message", message)).toString()

    private fun terminalFailure(request: Request, code: String, message: String): String {
        onError(errorJson(request, code, message))
        onState(stateJson("failed", request, code))
        return failure(code, message)
    }

    private fun errorJson(request: Request, code: String, message: String): String = JSONObject()
        .put("session_id", request.sessionId).put("trial_id", request.trialId)
        .put("code", code).put("message", message).toString()

    private fun expire(expected: Active) {
        val expired = synchronized(lock) {
            val current = active
            if (current == null || current !== expected) null
            else {
                current.manager.unregisterListener(this)
                current.onset?.clear()
                active = null
                deadlineRunnable = null
                current
            }
        } ?: return
        onError(errorJson(expired.request, "capture_deadline_exceeded", deadlineMessage(expired.request)))
        onState(stateJson("failed", expired.request, "capture_deadline_exceeded"))
    }

    private fun sensorInfo(sensor: Sensor?): JSONObject = JSONObject()
        .put("available", sensor != null)
        .put("type", sensor?.type ?: JSONObject.NULL)
        .put("name", sensor?.name ?: "")
        .put("vendor", sensor?.vendor ?: "")
        .put("min_delay_us", sensor?.minDelay ?: 0)
}


/**
 * Fixed-capacity per-sensor ring of raw timed vectors.
 *
 * Preallocated primitive arrays: adding an event allocates nothing, which keeps
 * the continuously-registered watching path free of per-event garbage.
 */
internal class MotionRing(private val capacity: Int) {
    private val timestamps = LongArray(capacity)
    private val xs = FloatArray(capacity)
    private val ys = FloatArray(capacity)
    private val zs = FloatArray(capacity)
    private var head = 0
    var size = 0
        private set

    fun clear() { head = 0; size = 0 }

    fun lastTimestamp(): Long =
        if (size == 0) Long.MIN_VALUE else timestamps[(head + size - 1) % capacity]

    fun add(timestampNs: Long, x: Float, y: Float, z: Float) {
        if (size > 0 && timestampNs <= lastTimestamp()) return
        val index = (head + size) % capacity
        timestamps[index] = timestampNs; xs[index] = x; ys[index] = y; zs[index] = z
        if (size == capacity) head = (head + 1) % capacity else size++
    }

    fun pruneBefore(cutoffNs: Long) {
        while (size > 0 && timestamps[head] < cutoffNs) {
            head = (head + 1) % capacity
            size--
        }
    }

    fun copyRange(fromNs: Long, toNs: Long): MutableList<MotionTensorBuilder.TimedVector> {
        val out = ArrayList<MotionTensorBuilder.TimedVector>(size)
        for (offset in 0 until size) {
            val index = (head + offset) % capacity
            val timestamp = timestamps[index]
            if (timestamp in fromNs..toNs) {
                out.add(MotionTensorBuilder.TimedVector(timestamp, xs[index], ys[index], zs[index]))
            }
        }
        return out
    }
}

/**
 * Label-independent motion-onset window source, policy id "motion-onset-v1".
 *
 * Why it exists: foreground watching used to be driven as back-to-back fixed
 * capture blocks, so a gesture starting near a block boundary was split across
 * two blocks and neither block's selected window contained the whole gesture.
 * This session keeps the sensors registered continuously and cuts the
 * observation span around the gesture instead of around the clock.
 *
 * The activity measure is exactly the three components the shipped
 * `max-motion-energy-v1` window score is built from, evaluated over a short
 * sliding span instead of over a 1.98 s window:
 *
 *   activity = accel_std_norm + gyro_std_norm + gravity_unit_path_radians / PI
 *
 * Accelerometer std-norm stands in for linear-acceleration std-norm: gravity is
 * a constant within a 200 ms span, and subtracting a constant does not change a
 * standard deviation. Nothing in the measure depends on any label.
 *
 * Because the span length differs from the window length, the measure is never
 * compared against a window score; it is only compared against its own running
 * quiet baseline (median / MAD of recent quiet spans), so the span length
 * cancels. Hysteresis separates the onset and release thresholds.
 */
internal class MotionOnsetSession {
    companion object {
        const val DETECTOR_ID = "motion-onset-v1"
        const val KIND_ACCELEROMETER = 0
        const val KIND_GYROSCOPE = 1
        const val KIND_GRAVITY = 2

        /** 200 ms = 10 samples at the 50 Hz contract rate: long enough for a
         *  stable std, short enough to notice a gesture within a fifth of a second. */
        const val SPAN_NS = 200_000_000L
        /** Thresholds are re-evaluated at 10 Hz, i.e. once per half span. */
        const val STRIDE_NS = 100_000_000L
        /** 64 ticks = 6.4 s of quiet history behind the robust baseline. */
        const val BASELINE_TICKS = 64
        /** 0.8 s of quiet before the baseline is trusted at all. */
        const val MIN_BASELINE_TICKS = 8
        /** If the device never looks quiet, seed the baseline anyway after 4 s
         *  so a phone that was already moving when the trial armed can still fire. */
        const val BOOTSTRAP_TICKS = 40
        /** MAD -> sigma for a normal distribution. */
        const val MAD_TO_SIGMA = 1.4826
        /** 6 sigma above quiet: a deliberate gesture clears this by an order of
         *  magnitude, sensor noise and breathing do not. */
        const val ONSET_SIGMA = 6.0
        const val RELEASE_SIGMA = 2.0
        /** Multiplicative guard for baselines whose MAD collapses to ~0. */
        const val ONSET_RATIO = 3.0
        const val RELEASE_RATIO = 1.5
        /**
         * The one absolute constant, and it is a floor, never a trigger on its
         * own. A still baseline has MAD ~ 0, so a purely relative rule would
         * fire on sensor LSB noise. Scale: quiet handheld accel std is under
         * 0.05 m/s^2 and quiet gyro std under 0.02 rad/s, while a deliberate
         * hand gesture reaches several m/s^2 and ~1 rad/s. 0.35 sits roughly
         * 5x above quiet noise and about an order of magnitude below a gesture.
         */
        const val ACTIVITY_FLOOR = 0.35
        const val RELEASE_FLOOR_RATIO = 0.5
        /** Two consecutive ticks (200 ms) of excess: rejects single-sample spikes. */
        const val ONSET_CONFIRM_TICKS = 2
        /** Quiet must hold 400 ms before a gesture counts as finished. */
        const val RELEASE_HOLD_NS = 400_000_000L
        /** Captured before the confirmed onset so the gesture's ramp-in survives. */
        const val PRE_ROLL_NS = 500_000_000L
        const val POST_ROLL_NS = 300_000_000L
        /** Hard bound on one gesture: 4 s covers a 1.98 s gesture with margin
         *  and stops continuous shaking from growing the observation forever. */
        const val MAX_ACTIVE_NS = 4_000_000_000L
        /** The selection needs 1.98 s; 2.6 s always leaves it real candidates. */
        const val MIN_OBSERVATION_NS = 2_600_000_000L
        /** Worst case observation is 0.5 + 4.0 + 0.3 s, so 10 s of ring is ample. */
        const val RING_SPAN_NS = 10_000_000_000L
        const val RING_CAPACITY = 1_024
        const val SPAN_CAPACITY = 64

        fun detectorContract(): JSONObject = JSONObject()
            .put("detector_id", DETECTOR_ID)
            .put("label_independent", true)
            .put("activity_components", JSONArray(listOf(
                "accel_std_norm", "gyro_std_norm", "gravity_unit_path_radians_over_pi")))
            .put("span_ms", SPAN_NS / 1_000_000L)
            .put("stride_ms", STRIDE_NS / 1_000_000L)
            .put("baseline", "median_mad_of_recent_quiet_spans")
            .put("onset_sigma", ONSET_SIGMA)
            .put("release_sigma", RELEASE_SIGMA)
            .put("activity_floor", ACTIVITY_FLOOR)
            .put("pre_roll_ms", PRE_ROLL_NS / 1_000_000L)
            .put("post_roll_ms", POST_ROLL_NS / 1_000_000L)
            .put("max_active_ms", MAX_ACTIVE_NS / 1_000_000L)
            .put("min_observation_ms", MIN_OBSERVATION_NS / 1_000_000L)
    }

    enum class Phase { ARMED, COLLECTING, DRAINING, REFRACTORY }

    data class Ready(
        val observationStartElapsedNs: Long,
        val observationEndElapsedNs: Long,
        val onsetElapsedNs: Long,
        val gestureEndElapsedNs: Long,
        val endReason: String,
        val onsetThreshold: Double,
        val releaseThreshold: Double,
        val baselineMedian: Double,
        val baselineMad: Double,
        val triggerActivity: Double,
        val accelerometer: MutableList<MotionTensorBuilder.TimedVector>,
        val gyroscope: MutableList<MotionTensorBuilder.TimedVector>,
        val gravity: MutableList<MotionTensorBuilder.TimedVector>,
    )

    /** Sliding-span running sums; add/evict are O(1) and allocation free. */
    private class SpanAccumulator(private val unitPath: Boolean) {
        private val timestamps = LongArray(SPAN_CAPACITY)
        private val xs = DoubleArray(SPAN_CAPACITY)
        private val ys = DoubleArray(SPAN_CAPACITY)
        private val zs = DoubleArray(SPAN_CAPACITY)
        private val angles = DoubleArray(SPAN_CAPACITY)
        private var head = 0
        private var count = 0
        private var sumX = 0.0; private var sumY = 0.0; private var sumZ = 0.0
        private var sumXX = 0.0; private var sumYY = 0.0; private var sumZZ = 0.0
        private var sumAngle = 0.0
        private var lastX = 0.0; private var lastY = 0.0; private var lastZ = 0.0
        private var hasLast = false

        fun samples(): Int = count

        fun clear() {
            head = 0; count = 0
            sumX = 0.0; sumY = 0.0; sumZ = 0.0
            sumXX = 0.0; sumYY = 0.0; sumZZ = 0.0
            sumAngle = 0.0; hasLast = false
        }

        fun add(timestampNs: Long, rawX: Float, rawY: Float, rawZ: Float) {
            var x = rawX.toDouble(); var y = rawY.toDouble(); var z = rawZ.toDouble()
            var angle = 0.0
            if (unitPath) {
                val norm = sqrt(x * x + y * y + z * z)
                if (!norm.isFinite() || norm < 1e-6) return
                x /= norm; y /= norm; z /= norm
                if (hasLast) {
                    angle = acos(((lastX * x) + (lastY * y) + (lastZ * z)).coerceIn(-1.0, 1.0))
                }
                lastX = x; lastY = y; lastZ = z; hasLast = true
            }
            if (count == SPAN_CAPACITY) evictOldest()
            val index = (head + count) % SPAN_CAPACITY
            timestamps[index] = timestampNs
            xs[index] = x; ys[index] = y; zs[index] = z; angles[index] = angle
            sumX += x; sumY += y; sumZ += z
            sumXX += x * x; sumYY += y * y; sumZZ += z * z
            sumAngle += angle
            count++
            prune(timestampNs - SPAN_NS)
        }

        private fun evictOldest() {
            val index = head
            sumX -= xs[index]; sumY -= ys[index]; sumZ -= zs[index]
            sumXX -= xs[index] * xs[index]; sumYY -= ys[index] * ys[index]; sumZZ -= zs[index] * zs[index]
            sumAngle -= angles[index]
            head = (head + 1) % SPAN_CAPACITY
            count--
        }

        private fun prune(cutoffNs: Long) {
            while (count > 0 && timestamps[head] < cutoffNs) evictOldest()
        }

        fun stdNorm(): Double {
            if (count < 2) return 0.0
            val n = count.toDouble()
            val meanX = sumX / n; val meanY = sumY / n; val meanZ = sumZ / n
            val variance = max(0.0, sumXX / n - meanX * meanX) +
                max(0.0, sumYY / n - meanY * meanY) +
                max(0.0, sumZZ / n - meanZ * meanZ)
            return sqrt(max(0.0, variance))
        }

        /** Total unit-vector travel inside the span, in radians. */
        fun pathRadians(): Double = if (count < 2) 0.0 else max(0.0, sumAngle)
    }

    private val accelRing = MotionRing(RING_CAPACITY)
    private val gyroRing = MotionRing(RING_CAPACITY)
    private val gravityRing = MotionRing(RING_CAPACITY)
    private val accelSpan = SpanAccumulator(false)
    private val gyroSpan = SpanAccumulator(false)
    private val gravitySpan = SpanAccumulator(true)

    private val baseline = DoubleArray(BASELINE_TICKS)
    private val scratch = DoubleArray(BASELINE_TICKS)
    private var baselineHead = 0
    private var baselineCount = 0
    private var baselineVersion = 0L
    private var robustVersion = -1L
    private var median = 0.0
    private var mad = 0.0

    var phase = Phase.ARMED
        private set
    private var ticks = 0
    private var nextTickNs = Long.MIN_VALUE
    private var confirmTicks = 0
    private var candidateOnsetNs = 0L
    private var onsetNs = 0L
    private var gestureEndNs = 0L
    private var quietSinceNs = Long.MIN_VALUE
    private var pendingStartNs = 0L
    private var pendingEndNs = 0L
    private var endReason = ""
    private var triggerActivity = 0.0
    private var triggerOnsetThreshold = 0.0
    private var triggerReleaseThreshold = 0.0

    /** True once an onset is confirmed and the gesture is still running. */
    fun onsetConfirmed(): Boolean = phase == Phase.COLLECTING
    /** True while the bounded tail of an ended gesture is still being gathered. */
    fun collecting(): Boolean = phase == Phase.DRAINING

    /** Re-arms for a new trial, keeping the warm ring and quiet baseline. */
    fun rearm() {
        phase = Phase.ARMED
        confirmTicks = 0
        quietSinceNs = Long.MIN_VALUE
        endReason = ""
    }

    fun clear() {
        accelRing.clear(); gyroRing.clear(); gravityRing.clear()
        accelSpan.clear(); gyroSpan.clear(); gravitySpan.clear()
        baselineHead = 0; baselineCount = 0; baselineVersion = 0; robustVersion = -1
        ticks = 0; nextTickNs = Long.MIN_VALUE
        rearm()
    }

    /** Keeps the baseline and ring warm between trials; never yields a window. */
    fun observeQuiet(kind: Int, timestampNs: Long, x: Float, y: Float, z: Float) {
        offer(kind, timestampNs, x, y, z)
    }

    /** O(1) amortised, allocation free except on the tick that yields a window. */
    fun offer(kind: Int, timestampNs: Long, x: Float, y: Float, z: Float): Ready? {
        val ring = when (kind) {
            KIND_ACCELEROMETER -> accelRing
            KIND_GYROSCOPE -> gyroRing
            KIND_GRAVITY -> gravityRing
            else -> return null
        }
        if (ring.size > 0 && timestampNs <= ring.lastTimestamp()) return null
        ring.add(timestampNs, x, y, z)
        when (kind) {
            KIND_ACCELEROMETER -> accelSpan.add(timestampNs, x, y, z)
            KIND_GYROSCOPE -> gyroSpan.add(timestampNs, x, y, z)
            else -> gravitySpan.add(timestampNs, x, y, z)
        }
        var cutoff = timestampNs - RING_SPAN_NS
        if (phase == Phase.COLLECTING) cutoff = min(cutoff, onsetNs - PRE_ROLL_NS)
        if (phase == Phase.DRAINING) cutoff = min(cutoff, pendingStartNs)
        ring.pruneBefore(cutoff)
        if (kind != KIND_ACCELEROMETER) return null
        if (nextTickNs == Long.MIN_VALUE) { nextTickNs = timestampNs + STRIDE_NS; return null }
        if (timestampNs < nextTickNs) return null
        nextTickNs = timestampNs + STRIDE_NS
        return tick(timestampNs)
    }

    private fun tick(nowNs: Long): Ready? {
        if (accelSpan.samples() < 2 || gyroSpan.samples() < 2 || gravitySpan.samples() < 2) return null
        val activity = accelSpan.stdNorm() + gyroSpan.stdNorm() + gravitySpan.pathRadians() / PI
        ticks++
        when (phase) {
            Phase.ARMED -> {
                val onsetThreshold = onsetThreshold()
                if (activity > onsetThreshold) {
                    if (confirmTicks == 0) candidateOnsetNs = nowNs - SPAN_NS
                    confirmTicks++
                    if (confirmTicks >= ONSET_CONFIRM_TICKS) {
                        phase = Phase.COLLECTING
                        onsetNs = candidateOnsetNs
                        triggerActivity = activity
                        triggerOnsetThreshold = onsetThreshold
                        triggerReleaseThreshold = releaseThreshold()
                        quietSinceNs = Long.MIN_VALUE
                    }
                } else {
                    confirmTicks = 0
                    if (activity <= releaseThreshold() ||
                        (baselineCount < MIN_BASELINE_TICKS && ticks > BOOTSTRAP_TICKS)) {
                        pushBaseline(activity)
                    }
                }
            }
            Phase.COLLECTING -> {
                if (activity <= triggerReleaseThreshold) {
                    if (quietSinceNs == Long.MIN_VALUE) quietSinceNs = nowNs
                } else {
                    quietSinceNs = Long.MIN_VALUE
                }
                val forced = nowNs - onsetNs >= MAX_ACTIVE_NS
                val released = quietSinceNs != Long.MIN_VALUE && nowNs - quietSinceNs >= RELEASE_HOLD_NS
                if (forced || released) {
                    gestureEndNs = nowNs
                    endReason = if (forced) "max_active_span" else "returned_to_baseline"
                    pendingStartNs = onsetNs - PRE_ROLL_NS
                    pendingEndNs = max(nowNs + POST_ROLL_NS, pendingStartNs + MIN_OBSERVATION_NS)
                    quietSinceNs = Long.MIN_VALUE
                    phase = Phase.DRAINING
                }
            }
            Phase.DRAINING -> if (nowNs >= pendingEndNs) return materialize()
            Phase.REFRACTORY -> {
                // Never re-arm straight into the tail of the gesture that just
                // fired: quiet has to hold first, which also refreshes the baseline.
                if (activity <= releaseThreshold()) {
                    if (quietSinceNs == Long.MIN_VALUE) quietSinceNs = nowNs
                    pushBaseline(activity)
                    if (nowNs - quietSinceNs >= RELEASE_HOLD_NS) {
                        phase = Phase.ARMED
                        confirmTicks = 0
                        quietSinceNs = Long.MIN_VALUE
                    }
                } else {
                    quietSinceNs = Long.MIN_VALUE
                }
            }
        }
        return null
    }

    private fun materialize(): Ready {
        val ready = Ready(
            pendingStartNs, pendingEndNs, onsetNs, gestureEndNs, endReason,
            triggerOnsetThreshold, triggerReleaseThreshold, median, mad, triggerActivity,
            accelRing.copyRange(pendingStartNs, pendingEndNs),
            gyroRing.copyRange(pendingStartNs, pendingEndNs),
            gravityRing.copyRange(pendingStartNs, pendingEndNs),
        )
        phase = Phase.REFRACTORY
        confirmTicks = 0
        quietSinceNs = Long.MIN_VALUE
        return ready
    }

    private fun pushBaseline(activity: Double) {
        val index = (baselineHead + baselineCount) % BASELINE_TICKS
        baseline[index] = activity
        if (baselineCount == BASELINE_TICKS) baselineHead = (baselineHead + 1) % BASELINE_TICKS
        else baselineCount++
        baselineVersion++
    }

    /** Recomputed at most once per tick over at most 64 preallocated doubles. */
    private fun computeRobust() {
        if (robustVersion == baselineVersion) return
        robustVersion = baselineVersion
        val n = baselineCount
        if (n == 0) { median = 0.0; mad = 0.0; return }
        for (offset in 0 until n) scratch[offset] = baseline[(baselineHead + offset) % BASELINE_TICKS]
        java.util.Arrays.sort(scratch, 0, n)
        median = middle(n)
        for (offset in 0 until n) scratch[offset] = abs(baseline[(baselineHead + offset) % BASELINE_TICKS] - median)
        java.util.Arrays.sort(scratch, 0, n)
        mad = middle(n)
    }

    private fun middle(n: Int): Double =
        if (n % 2 == 1) scratch[n / 2] else (scratch[n / 2 - 1] + scratch[n / 2]) / 2.0

    fun onsetThreshold(): Double {
        if (baselineCount < MIN_BASELINE_TICKS) return Double.MAX_VALUE
        computeRobust()
        return max(max(median + ONSET_SIGMA * MAD_TO_SIGMA * mad, median * ONSET_RATIO), ACTIVITY_FLOOR)
    }

    fun releaseThreshold(): Double {
        val floor = ACTIVITY_FLOOR * RELEASE_FLOOR_RATIO
        if (baselineCount < MIN_BASELINE_TICKS) return floor
        computeRobust()
        return max(max(median + RELEASE_SIGMA * MAD_TO_SIGMA * mad, median * RELEASE_RATIO), floor)
    }
}

/** Pure, deterministic C×T tensor construction; unit fixtures test this only. */
object MotionTensorBuilder {
    data class TimedVector(val timestampNs: Long, val x: Float, val y: Float, val z: Float) {
        fun finite(): Boolean = x.isFinite() && y.isFinite() && z.isFinite()
    }

    data class Result(
        val ok: Boolean,
        val tensor: FloatArray? = null,
        val startElapsedNs: Long = 0L,
        val endElapsedNs: Long = 0L,
        val sensorRatesHz: Map<String, Double> = emptyMap(),
        val maxGapsNs: Map<String, Long> = emptyMap(),
        val qualityScore: Double = 0.0,
        val qualityFlags: List<String> = emptyList(),
        val observationStartElapsedNs: Long = 0L,
        val observationEndElapsedNs: Long = 0L,
        val candidateCount: Int = 0,
        val activityScore: Double = 0.0,
        val linearAccelStdNorm: Double = 0.0,
        val gyroStdNorm: Double = 0.0,
        val gravityPathRadians: Double = 0.0,
        val errorCode: String = "",
        val message: String = "",
    )

    private data class Window(
        val tensor: FloatArray,
        val startElapsedNs: Long,
        val endElapsedNs: Long,
        val sensorRatesHz: Map<String, Double>,
        val maxGapsNs: Map<String, Long>,
        val activityScore: Double,
        val linearAccelStdNorm: Double,
        val gyroStdNorm: Double,
        val gravityPathRadians: Double,
    )

    private data class WindowAttempt(
        val window: Window? = null,
        val errorCode: String = "",
        val message: String = "",
    )

    fun build(accel: List<TimedVector>, gyro: List<TimedVector>, gravity: List<TimedVector>): Result {
        val streams = listOf(accel, gyro, gravity)
        if (streams.any { it.size < 2 || it.any { sample -> !sample.finite() } }) {
            return Result(false, errorCode = "insufficient_sensor_samples", message = "All three sensor streams need finite ordered samples.")
        }
        if (streams.any { stream -> stream.zipWithNext().any { (a, b) -> b.timestampNs <= a.timestampNs } }) {
            return Result(false, errorCode = "non_monotonic_sensor_time", message = "Sensor timestamps must increase.")
        }
        val overlapStart = streams.maxOf { it.first().timestampNs }
        val overlapEnd = streams.minOf { it.last().timestampNs }
        if (overlapEnd - overlapStart < MotionTrainingCapture.WINDOW_SPAN_NS) {
            return Result(false, errorCode = "short_motion_window", message = "Overlapping real sensor time is shorter than 2 seconds.")
        }
        val candidateStarts = mutableListOf<Long>()
        val latestStart = overlapEnd - MotionTrainingCapture.WINDOW_SPAN_NS
        var candidateStart = overlapStart
        while (candidateStart <= latestStart) {
            candidateStarts += candidateStart
            if (latestStart - candidateStart < MotionTrainingCapture.TARGET_STEP_NS) break
            candidateStart += MotionTrainingCapture.TARGET_STEP_NS
        }
        if (candidateStarts.lastOrNull() != latestStart) candidateStarts += latestStart

        var best: Window? = null
        var lastFailure = WindowAttempt(errorCode = "interpolation_failed",
            message = "No complete motion window can be reconstructed within the bounded gap.")
        for (start in candidateStarts) {
            val attempt = materializeWindow(accel, gyro, gravity, start)
            val candidate = attempt.window
            if (candidate == null) {
                lastFailure = attempt
                continue
            }
            val current = best
            // Exact-score ties select the latest viable span. This retains the
            // legacy tail for stationary/background captures while allowing a
            // real gesture anywhere in the observation to win by activity.
            if (current == null ||
                candidate.activityScore > current.activityScore + MotionTrainingCapture.WINDOW_SCORE_TIE_EPSILON ||
                (abs(candidate.activityScore - current.activityScore) <=
                    MotionTrainingCapture.WINDOW_SCORE_TIE_EPSILON &&
                    candidate.startElapsedNs > current.startElapsedNs)) {
                best = candidate
            }
        }
        val selected = best ?: return Result(false, errorCode = lastFailure.errorCode,
            message = lastFailure.message)
        val gaps = selected.maxGapsNs
        val rates = selected.sensorRatesHz
        val flags = mutableListOf<String>()
        if (gaps.values.any { it > 40_000_000L }) flags += "interpolated_gap_over_40ms"
        if (rates.values.any { it < 45.0 }) flags += "achieved_rate_below_45hz"
        val rateScore = rates.values.minOf { min(1.0, it / MotionTrainingCapture.TARGET_HZ.toDouble()) }
        val gapScore = 1.0 - gaps.values.maxOrNull()!!.toDouble() / (MotionTrainingCapture.MAX_INTERPOLATION_GAP_NS * 2.0)
        return Result(true, selected.tensor, selected.startElapsedNs, selected.endElapsedNs, rates, gaps,
            qualityScore = max(0.0, min(1.0, min(rateScore, gapScore))), qualityFlags = flags,
            observationStartElapsedNs = overlapStart, observationEndElapsedNs = overlapEnd,
            candidateCount = candidateStarts.size, activityScore = selected.activityScore,
            linearAccelStdNorm = selected.linearAccelStdNorm,
            gyroStdNorm = selected.gyroStdNorm,
            gravityPathRadians = selected.gravityPathRadians)
    }

    private fun materializeWindow(accel: List<TimedVector>, gyro: List<TimedVector>,
        gravity: List<TimedVector>, start: Long): WindowAttempt {
        val end = start + MotionTrainingCapture.WINDOW_SPAN_NS
        val streams = listOf(accel, gyro, gravity)
        val gaps = linkedMapOf(
            "accelerometer" to maxGapInWindow(accel, start, end),
            "gyroscope" to maxGapInWindow(gyro, start, end),
            "gravity" to maxGapInWindow(gravity, start, end),
        )
        if (gaps.values.any { it > MotionTrainingCapture.MAX_INTERPOLATION_GAP_NS }) {
            return WindowAttempt(errorCode = "sensor_gap_too_large",
                message = "A real sensor gap exceeds the interpolation bound.")
        }
        val tensor = FloatArray(MotionTrainingCapture.CHANNELS * MotionTrainingCapture.SAMPLE_COUNT)
        for (t in 0 until MotionTrainingCapture.SAMPLE_COUNT) {
            val timestamp = start + t * MotionTrainingCapture.TARGET_STEP_NS
            val a = sampleAt(accel, timestamp) ?: return WindowAttempt(
                errorCode = "interpolation_failed",
                message = "A target timestamp cannot be reconstructed within the bounded gap.")
            val w = sampleAt(gyro, timestamp) ?: return WindowAttempt(
                errorCode = "interpolation_failed",
                message = "A target timestamp cannot be reconstructed within the bounded gap.")
            val g = sampleAt(gravity, timestamp) ?: return WindowAttempt(
                errorCode = "interpolation_failed",
                message = "A target timestamp cannot be reconstructed within the bounded gap.")
            val norm = sqrt(g.x * g.x + g.y * g.y + g.z * g.z)
            if (!norm.isFinite() || norm < 1e-4f) {
                return WindowAttempt(errorCode = "invalid_gravity",
                    message = "Gravity vector is not physically usable.")
            }
            put(tensor, 0, t, a.x - g.x); put(tensor, 1, t, a.y - g.y); put(tensor, 2, t, a.z - g.z)
            put(tensor, 3, t, w.x); put(tensor, 4, t, w.y); put(tensor, 5, t, w.z)
            put(tensor, 6, t, g.x / norm); put(tensor, 7, t, g.y / norm); put(tensor, 8, t, g.z / norm)
        }
        val rates = linkedMapOf(
            "accelerometer" to rateHzInWindow(accel, start, end),
            "gyroscope" to rateHzInWindow(gyro, start, end),
            "gravity" to rateHzInWindow(gravity, start, end),
        )
        val linear = channelStdNorm(tensor, 0)
        val angular = channelStdNorm(tensor, 3)
        val gravityPath = gravityPathRadians(tensor)
        // The versioned score is label-independent. Fixed reference units keep
        // acceleration, angular velocity and orientation travel comparable.
        val score = linear + angular + gravityPath / PI
        return WindowAttempt(Window(tensor, start, end, rates, gaps, score,
            linear, angular, gravityPath))
    }

    private fun channelStdNorm(tensor: FloatArray, firstChannel: Int): Double {
        var varianceSum = 0.0
        for (channel in firstChannel until firstChannel + 3) {
            var mean = 0.0
            for (time in 0 until MotionTrainingCapture.SAMPLE_COUNT) {
                mean += tensor[channel * MotionTrainingCapture.SAMPLE_COUNT + time]
            }
            mean /= MotionTrainingCapture.SAMPLE_COUNT.toDouble()
            var variance = 0.0
            for (time in 0 until MotionTrainingCapture.SAMPLE_COUNT) {
                val delta = tensor[channel * MotionTrainingCapture.SAMPLE_COUNT + time] - mean
                variance += delta * delta
            }
            varianceSum += variance / MotionTrainingCapture.SAMPLE_COUNT.toDouble()
        }
        return sqrt(varianceSum)
    }

    private fun gravityPathRadians(tensor: FloatArray): Double {
        var path = 0.0
        for (time in 1 until MotionTrainingCapture.SAMPLE_COUNT) {
            var dot = 0.0
            for (channel in 6..8) {
                val offset = channel * MotionTrainingCapture.SAMPLE_COUNT
                dot += tensor[offset + time - 1] * tensor[offset + time]
            }
            path += acos(dot.coerceIn(-1.0, 1.0))
        }
        return path
    }

    internal fun toLittleEndianBytes(tensor: FloatArray): ByteArray {
        val buffer = ByteBuffer.allocate(tensor.size * 4).order(ByteOrder.LITTLE_ENDIAN)
        tensor.forEach(buffer::putFloat)
        return buffer.array()
    }

    internal fun sha256(bytes: ByteArray): String = MessageDigest.getInstance("SHA-256")
        .digest(bytes).joinToString("") { "%02x".format(it) }

    private fun put(tensor: FloatArray, channel: Int, time: Int, value: Float) {
        tensor[channel * MotionTrainingCapture.SAMPLE_COUNT + time] = value
    }

    /** Box-average events within one half-bin; otherwise bounded linear interpolation. */
    private fun sampleAt(stream: List<TimedVector>, timestamp: Long): TimedVector? {
        val half = MotionTrainingCapture.TARGET_STEP_NS / 2
        val binStart = lowerBound(stream, timestamp - half)
        val binEnd = upperBound(stream, timestamp + half)
        if (binStart < binEnd) {
            var x = 0.0; var y = 0.0; var z = 0.0
            for (index in binStart until binEnd) {
                x += stream[index].x; y += stream[index].y; z += stream[index].z
            }
            val count = (binEnd - binStart).toDouble()
            return TimedVector(timestamp, (x / count).toFloat(), (y / count).toFloat(),
                (z / count).toFloat())
        }
        val rightIndex = lowerBound(stream, timestamp)
        if (rightIndex <= 0 || rightIndex >= stream.size) return null
        val left = stream[rightIndex - 1]; val right = stream[rightIndex]
        val span = right.timestampNs - left.timestampNs
        if (span <= 0L || span > MotionTrainingCapture.MAX_INTERPOLATION_GAP_NS) return null
        val f = (timestamp - left.timestampNs).toDouble() / span.toDouble()
        return TimedVector(timestamp,
            (left.x + (right.x - left.x) * f).toFloat(),
            (left.y + (right.y - left.y) * f).toFloat(),
            (left.z + (right.z - left.z) * f).toFloat())
    }

    /** Largest source interval intersecting the selected span, including boundary brackets. */
    private fun maxGapInWindow(stream: List<TimedVector>, start: Long, end: Long): Long {
        var leftIndex = lowerBound(stream, start)
        if (leftIndex > 0) leftIndex--
        val exclusiveEnd = min(stream.size, upperBound(stream, end) + 1)
        if (exclusiveEnd - leftIndex < 2) return Long.MAX_VALUE
        var largest = 0L
        for (index in leftIndex until exclusiveEnd - 1) {
            val left = stream[index].timestampNs
            val right = stream[index + 1].timestampNs
            if (right >= start && left <= end) largest = max(largest, right - left)
        }
        return if (largest > 0L) largest else Long.MAX_VALUE
    }

    private fun lowerBound(stream: List<TimedVector>, timestamp: Long): Int {
        var low = 0; var high = stream.size
        while (low < high) {
            val middle = (low + high) ushr 1
            if (stream[middle].timestampNs < timestamp) low = middle + 1 else high = middle
        }
        return low
    }

    private fun upperBound(stream: List<TimedVector>, timestamp: Long): Int {
        var low = 0; var high = stream.size
        while (low < high) {
            val middle = (low + high) ushr 1
            if (stream[middle].timestampNs <= timestamp) low = middle + 1 else high = middle
        }
        return low
    }

    private fun rateHz(stream: List<TimedVector>): Double {
        val duration = stream.last().timestampNs - stream.first().timestampNs
        return if (duration <= 0L) 0.0 else (stream.size - 1).toDouble() * 1_000_000_000.0 / duration
    }

    private fun rateHzInWindow(stream: List<TimedVector>, start: Long, end: Long): Double {
        val selected = stream.filter { it.timestampNs in start..end }
        return if (selected.size < 2) 0.0 else rateHz(selected)
    }

}
