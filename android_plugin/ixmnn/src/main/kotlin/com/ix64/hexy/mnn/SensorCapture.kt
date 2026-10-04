package com.ix64.hexy.mnn

import android.Manifest
import android.app.Activity
import android.content.Context
import android.content.pm.PackageManager
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.hardware.TriggerEvent
import android.hardware.TriggerEventListener
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import org.json.JSONArray
import org.json.JSONObject
import java.util.Locale
import java.util.concurrent.atomic.AtomicLong
import kotlin.math.max

internal data class SensorDescriptor(
    val sensorId: String,
    val type: Int,
    val stringType: String,
    val name: String,
    val vendor: String,
    val version: Int,
    val minDelayUs: Int,
    val maxDelayUs: Int,
    val maxRange: Float,
    val resolution: Float,
    val powerMa: Float,
    val reportingMode: Int,
    val wakeUp: Boolean,
)

internal data class CapturedSensorEvent(
    val timestampNs: Long,
    val receivedElapsedNs: Long,
    val accuracy: Int,
    val values: FloatArray,
)

internal interface SensorCapturePlatform {
    fun inventory(): List<SensorDescriptor>?
    fun nowElapsedNs(): Long
    fun permissionStatus(permission: String): String
    fun requestPermission(permission: String, requestCode: Int): Boolean
    fun register(
        descriptor: SensorDescriptor,
        samplingPeriodUs: Int,
        oneShot: Boolean,
        generation: Long,
        onEvent: (Long, CapturedSensorEvent) -> Unit,
        onAccuracy: (Long, Int) -> Unit,
    ): Boolean
    fun unregister(generation: Long)
    fun schedule(delayMs: Long, generation: Long, callback: (Long) -> Unit): Any
    fun cancelScheduled(token: Any)
}

internal class AndroidSensorCapturePlatform(
    private val contextProvider: () -> Context?,
) : SensorCapturePlatform {
    private val lock = Any()
    private val handler = Handler(Looper.getMainLooper())
    private val sensors = mutableMapOf<String, Sensor>()
    private var listener: SensorEventListener? = null
    private var triggerListener: TriggerEventListener? = null
    private var activeSensor: Sensor? = null
    private var activeGeneration = 0L

    override fun inventory(): List<SensorDescriptor>? {
        val context = contextProvider() ?: return null
        val manager = context.getSystemService(Context.SENSOR_SERVICE) as? SensorManager ?: return null
        val discovered = manager.getSensorList(Sensor.TYPE_ALL).sortedWith(
            compareBy<Sensor> { it.type }.thenBy { it.id }.thenBy { it.name }
        )
        val baseCounts = discovered.groupingBy { "android:${it.type}:${it.id}" }.eachCount()
        val occurrences = mutableMapOf<String, Int>()
        synchronized(lock) {
            sensors.clear()
            return discovered.map { sensor ->
                val baseId = "android:${sensor.type}:${sensor.id}"
                val occurrence = (occurrences[baseId] ?: 0) + 1
                occurrences[baseId] = occurrence
                // Sensor.getId() may be zero when stable IDs are unsupported. Preserve
                // every enumerated sensor rather than silently overwriting a collision.
                val id = if (baseCounts[baseId] == 1) baseId else "$baseId:$occurrence"
                sensors[id] = sensor
                SensorDescriptor(
                    id, sensor.type, sensor.stringType ?: "", sensor.name ?: "",
                    sensor.vendor ?: "", sensor.version, sensor.minDelay, sensor.maxDelay,
                    sensor.maximumRange, sensor.resolution, sensor.power,
                    sensor.reportingMode, sensor.isWakeUpSensor,
                )
            }
        }
    }

    override fun nowElapsedNs(): Long = SystemClock.elapsedRealtimeNanos()

    override fun permissionStatus(permission: String): String {
        val context = contextProvider() ?: return "unknown"
        if (permission == Manifest.permission.ACTIVITY_RECOGNITION && Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) {
            return "granted"
        }
        return if (context.checkSelfPermission(permission) == PackageManager.PERMISSION_GRANTED) "granted" else "denied"
    }

    override fun requestPermission(permission: String, requestCode: Int): Boolean {
        val activity = contextProvider() as? Activity ?: return false
        if (permission != Manifest.permission.ACTIVITY_RECOGNITION || Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) {
            return false
        }
        activity.runOnUiThread { activity.requestPermissions(arrayOf(permission), requestCode) }
        return true
    }

    override fun register(
        descriptor: SensorDescriptor,
        samplingPeriodUs: Int,
        oneShot: Boolean,
        generation: Long,
        onEvent: (Long, CapturedSensorEvent) -> Unit,
        onAccuracy: (Long, Int) -> Unit,
    ): Boolean {
        val context = contextProvider() ?: return false
        val manager = context.getSystemService(Context.SENSOR_SERVICE) as? SensorManager ?: return false
        val sensor = synchronized(lock) { sensors[descriptor.sensorId] } ?: return false
        synchronized(lock) {
            if (activeSensor != null) return false
            activeSensor = sensor
            activeGeneration = generation
            return if (oneShot) {
                val next = object : TriggerEventListener() {
                    override fun onTrigger(event: TriggerEvent) {
                        onEvent(generation, CapturedSensorEvent(
                            event.timestamp, nowElapsedNs(), -1,
                            event.values.copyOf(minOf(event.values.size, SensorCaptureService.MAX_VALUES)),
                        ))
                    }
                }
                triggerListener = next
                manager.requestTriggerSensor(next, sensor).also { if (!it) clearRegistration() }
            } else {
                val next = object : SensorEventListener {
                    override fun onSensorChanged(event: SensorEvent) {
                        onEvent(generation, CapturedSensorEvent(
                            event.timestamp, nowElapsedNs(), event.accuracy,
                            event.values.copyOf(minOf(event.values.size, SensorCaptureService.MAX_VALUES)),
                        ))
                    }
                    override fun onAccuracyChanged(changed: Sensor, accuracy: Int) {
                        if (changed === sensor) onAccuracy(generation, accuracy)
                    }
                }
                listener = next
                manager.registerListener(next, sensor, samplingPeriodUs, 0).also { if (!it) clearRegistration() }
            }
        }
    }

    override fun unregister(generation: Long) {
        val context = contextProvider() ?: return clearRegistration()
        val manager = context.getSystemService(Context.SENSOR_SERVICE) as? SensorManager ?: return clearRegistration()
        synchronized(lock) {
            if (activeGeneration != generation) return
            listener?.let(manager::unregisterListener)
            val sensor = activeSensor
            val trigger = triggerListener
            if (trigger != null && sensor != null) manager.cancelTriggerSensor(trigger, sensor)
            clearRegistration()
        }
    }

    override fun schedule(delayMs: Long, generation: Long, callback: (Long) -> Unit): Any {
        val runnable = Runnable { callback(generation) }
        handler.postDelayed(runnable, delayMs)
        return runnable
    }

    override fun cancelScheduled(token: Any) {
        (token as? Runnable)?.let(handler::removeCallbacks)
    }

    private fun clearRegistration() {
        listener = null
        triggerListener = null
        activeSensor = null
        activeGeneration = 0L
    }
}

internal class SensorCaptureService(
    private val platform: SensorCapturePlatform,
    private val isForeground: () -> Boolean,
    private val onState: (String) -> Unit,
    private val onSample: (String) -> Unit,
    private val onReady: (String) -> Unit,
    private val onError: (String) -> Unit,
) {
    companion object {
        const val SCHEMA_ID = "android.sensor-event.v1"
        const val MAX_SAMPLES = 2_048
        const val MAX_DURATION_MS = 120_000L
        const val MAX_RATE_HZ = 100.0
        const val MAX_VALUES = 32
        const val PERMISSION_REQUEST_CODE = 6421
        private const val MAX_REQUEST_CHARS = 64 * 1024
        private val SAFE_ID = Regex("^[A-Za-z0-9._:-]{1,160}$")

        private val TYPE_NAMES = linkedMapOf(
            1 to "accelerometer", 2 to "magnetic_field", 3 to "orientation_deprecated",
            4 to "gyroscope", 5 to "light", 6 to "pressure", 7 to "temperature_deprecated",
            8 to "proximity", 9 to "gravity", 10 to "linear_acceleration", 11 to "rotation_vector",
            12 to "relative_humidity", 13 to "ambient_temperature", 14 to "magnetic_field_uncalibrated",
            15 to "game_rotation_vector", 16 to "gyroscope_uncalibrated", 17 to "significant_motion",
            18 to "step_detector", 19 to "step_counter", 20 to "geomagnetic_rotation_vector",
            21 to "heart_rate", 22 to "tilt_detector", 23 to "wake_gesture", 24 to "glance_gesture",
            25 to "pick_up_gesture", 26 to "wrist_tilt_gesture", 27 to "device_orientation",
            28 to "pose_6dof", 29 to "stationary_detect", 30 to "motion_detect", 31 to "heart_beat",
            32 to "dynamic_sensor_meta", 33 to "additional_info", 34 to "low_latency_offbody_detect",
            35 to "accelerometer_uncalibrated", 36 to "hinge_angle", 37 to "head_tracker",
            38 to "accelerometer_limited_axes", 39 to "gyroscope_limited_axes",
            40 to "accelerometer_limited_axes_uncalibrated", 41 to "gyroscope_limited_axes_uncalibrated",
            42 to "heading",
        )
        private val DEPRECATED = setOf(3, 7)
        private val SYSTEM_EVENTS = setOf(32, 33)
        private val BIOSENSORS = setOf(21, 31, 34)
        // Scoped public surface from the live-learning sensor plan. Other public
        // IDs remain inventoried but are not silently assigned generic semantics.
        private val SUPPORTED = setOf(
            1, 2, 4, 5, 6, 8, 9, 10, 11, 12, 13, 15, 17, 18, 19, 20, 22, 27, 29, 30, 36,
        )
        private val generationSequence = AtomicLong(1)

        internal fun typeName(type: Int): String = TYPE_NAMES[type] ?: "android_type_$type"
        internal fun disposition(type: Int): String = when {
            type >= Sensor.TYPE_DEVICE_PRIVATE_BASE -> "unsupported_private"
            type in DEPRECATED -> "unsupported_deprecated"
            type in SYSTEM_EVENTS -> "unsupported_system_event"
            type in BIOSENSORS -> "unsupported_biosensor"
            type in SUPPORTED -> "supported"
            type in TYPE_NAMES -> "unsupported_not_scoped"
            else -> "unsupported_unknown_public"
        }
        internal fun reportingMode(mode: Int): String = when (mode) {
            Sensor.REPORTING_MODE_CONTINUOUS -> "continuous"
            Sensor.REPORTING_MODE_ON_CHANGE -> "on_change"
            Sensor.REPORTING_MODE_ONE_SHOT -> "one_shot"
            Sensor.REPORTING_MODE_SPECIAL_TRIGGER -> "special_trigger"
            else -> "unknown"
        }
        internal fun requiredPermission(type: Int): String? =
            if (type == 18 || type == 19) Manifest.permission.ACTIVITY_RECOGNITION else null
    }

    private data class Request(
        val sessionId: String,
        val sensorId: String,
        val consentKey: String,
        val maxSamples: Int,
        val maxDurationMs: Long,
        val requestedRateHz: Double,
    )

    private data class Retained(val timestampNs: Long, val receivedNs: Long, val accuracy: Int)

    private data class Active(
        val generation: Long,
        val request: Request,
        val descriptor: SensorDescriptor,
        val startedNs: Long,
        val samplingPeriodUs: Int,
        val effectiveRateHz: Double?,
        val oneShot: Boolean,
        val retained: MutableList<Retained> = mutableListOf(),
        var deadlineToken: Any? = null,
        var dropped: Int = 0,
        var lastTimestampNs: Long = -1L,
        var accuracyReceived: Boolean = false,
        var accuracy: Int = SensorManager.SENSOR_STATUS_UNRELIABLE,
    )

    private data class PendingPermission(val sensorId: String, val permission: String)

    private val lock = Any()
    private var active: Active? = null
    private var pendingPermission: PendingPermission? = null

    fun capabilities(): String {
        val inventory = try { platform.inventory() } catch (_: Throwable) { null }
        if (inventory == null) {
            return JSONObject().put("schema_version", 1).put("provider", "android_sensor_manager")
                .put("plugin_version", PLUGIN_VERSION).put("status", "unavailable")
                .put("available", false)
                .put("reason_code", "sensor_manager_unavailable").put("foreground_only", true)
                .put("schema_id", SCHEMA_ID).put("limits", limitsJson())
                .put("sensors", JSONArray()).put("standard_types", JSONArray()).toString()
        }
        val rows = JSONArray()
        for (sensor in inventory) rows.put(descriptorJson(sensor))
        val standard = JSONArray()
        for ((type, name) in TYPE_NAMES) {
            val ids = inventory.filter { it.type == type }.map { it.sensorId }
            standard.put(JSONObject().put("type", type).put("type_name", name)
                .put("present", ids.isNotEmpty()).put("sensor_ids", JSONArray(ids))
                .put("disposition", disposition(type)))
        }
        return JSONObject().put("schema_version", 1).put("provider", "android_sensor_manager")
            .put("plugin_version", PLUGIN_VERSION).put("status", "complete").put("reason_code", "")
            .put("available", true)
            .put("foreground_only", true).put("schema_id", SCHEMA_ID).put("limits", limitsJson())
            .put("sensors", rows).put("standard_types", standard).toString()
    }

    fun start(requestJson: String): String {
        if (!isForeground()) return failure("app_not_foreground", "Sensor capture requires the foreground app.")
        val request = parseRequest(requestJson) ?: return failure("invalid_request", "Sensor capture request is invalid.")
        val inventory = try { platform.inventory() } catch (_: Throwable) { null }
            ?: return failure("sensor_manager_unavailable", "Android SensorManager is unavailable.")
        val descriptor = inventory.firstOrNull { it.sensorId == request.sensorId }
            ?: return failure("unknown_sensor", "The requested sensor_id is not present.")
        val sensorDisposition = disposition(descriptor.type)
        if (sensorDisposition != "supported") return failure(sensorDisposition, "This sensor has no public capture adapter.")
        val permission = requiredPermission(descriptor.type)
        if (permission != null && platform.permissionStatus(permission) != "granted") {
            return failure("permission_denied", "Required Android sensor permission is not granted.")
        }
        val mode = reportingMode(descriptor.reportingMode)
        if (mode == "unknown") return failure("unsupported_reporting_mode", "Sensor reporting mode is unknown.")
        val periodUs = samplingPeriodUs(descriptor, request.requestedRateHz)
        val generation = generationSequence.getAndIncrement()
        val started = platform.nowElapsedNs()
        val next = Active(
            generation, request, descriptor, started, periodUs,
            if (mode == "continuous") 1_000_000.0 / periodUs.toDouble() else null,
            mode == "one_shot",
        )
        synchronized(lock) {
            if (active != null) return failure("capture_busy", "Another sensor capture session is active.")
            active = next
        }
        val registered = try {
            platform.register(descriptor, periodUs, next.oneShot, generation, ::onEvent, ::onAccuracy)
        } catch (_: Throwable) { false }
        if (!registered) {
            synchronized(lock) { if (active === next) active = null }
            return failure("sensor_registration_failed", "Android rejected sensor registration.")
        }
        next.deadlineToken = platform.schedule(request.maxDurationMs, generation) { finish(it, "duration_complete", true) }
        onState(stateJson(next, "capturing", ""))
        return JSONObject().put("ok", true).put("session_id", request.sessionId)
            .put("sensor_id", request.sensorId).put("generation", generation)
            .put("reporting_mode", mode).put("effective_limits", effectiveLimits(next)).toString()
    }

    fun stop(sessionId: String, reason: String): String {
        val current = synchronized(lock) {
            val value = active ?: return failure("capture_idle", "No sensor capture session is active.")
            if (value.request.sessionId != sessionId) return failure("session_mismatch", "Stop belongs to another session.")
            value
        }
        val completed = reason == "complete"
        finish(current.generation, if (completed) "explicit_complete" else reason.ifBlank { "stopped" }, completed)
        return JSONObject().put("ok", true).put("session_id", current.request.sessionId)
            .put("sensor_id", current.request.sensorId).put("state", if (completed) "ready" else "stopped")
            .put("reason", reason).toString()
    }

    fun shutdown(reason: String) {
        val generation = synchronized(lock) { active?.generation } ?: return
        finish(generation, reason, false)
    }

    fun requestPermission(sensorId: String): String {
        val descriptor = platform.inventory()?.firstOrNull { it.sensorId == sensorId }
            ?: return failure("unknown_sensor", "The requested sensor_id is not present.")
        if (disposition(descriptor.type) != "supported") return failure("unsupported_sensor", "Sensor is not supported.")
        val permission = requiredPermission(descriptor.type)
            ?: return failure("permission_not_required", "This sensor has no runtime permission request.")
        if (platform.permissionStatus(permission) == "granted") {
            return JSONObject().put("ok", true).put("sensor_id", sensorId).put("permission", permission)
                .put("status", "granted").put("request_started", false).toString()
        }
        synchronized(lock) {
            if (pendingPermission != null) return failure("permission_request_busy", "Another sensor permission request is pending.")
            pendingPermission = PendingPermission(sensorId, permission)
        }
        val started = try { platform.requestPermission(permission, PERMISSION_REQUEST_CODE) } catch (_: Throwable) { false }
        if (!started) {
            synchronized(lock) { pendingPermission = null }
            return failure("permission_request_unsupported", "Android cannot request this sensor permission here.")
        }
        return JSONObject().put("ok", true).put("sensor_id", sensorId).put("permission", permission)
            .put("status", "pending").put("request_started", true).toString()
    }

    fun onPermissionResult(requestCode: Int, permissions: Array<out String>?, grantResults: IntArray?): String? {
        if (requestCode != PERMISSION_REQUEST_CODE) return null
        val pending = synchronized(lock) { pendingPermission.also { pendingPermission = null } } ?: return null
        val index = permissions?.indexOf(pending.permission) ?: -1
        val granted = index >= 0 && grantResults != null && index < grantResults.size &&
            grantResults[index] == PackageManager.PERMISSION_GRANTED
        return JSONObject().put("sensor_id", pending.sensorId).put("permission", pending.permission)
            .put("granted", granted).put("status", if (granted) "granted" else "denied").toString()
    }

    private fun onAccuracy(generation: Long, accuracy: Int) {
        synchronized(lock) {
            val current = active ?: return
            if (current.generation != generation) return
            current.accuracyReceived = true
            current.accuracy = accuracy
        }
    }

    private fun onEvent(generation: Long, event: CapturedSensorEvent) {
        var sampleJson: String? = null
        var terminalReason: String? = null
        var permissionRevoked = false
        synchronized(lock) {
            val current = active ?: return
            if (current.generation != generation || !isForeground()) return
            val permission = requiredPermission(current.descriptor.type)
            if (permission != null && platform.permissionStatus(permission) != "granted") {
                permissionRevoked = true
            } else if (event.receivedElapsedNs < current.startedNs || event.timestampNs > event.receivedElapsedNs ||
                event.timestampNs < current.startedNs || event.timestampNs <= current.lastTimestampNs ||
                !validValueArity(current.descriptor.type, event.values.size) || event.values.any { !it.isFinite() } ||
                (current.accuracyReceived && current.accuracy == SensorManager.SENSOR_STATUS_UNRELIABLE)) {
                current.dropped++
                return
            } else if (event.receivedElapsedNs - current.startedNs > current.request.maxDurationMs * 1_000_000L) {
                terminalReason = "duration_complete"
            } else {
                current.lastTimestampNs = event.timestampNs
                val accuracy = if (current.accuracyReceived) current.accuracy else event.accuracy
                current.retained += Retained(event.timestampNs, event.receivedElapsedNs, accuracy)
                val sequence = current.retained.size
                sampleJson = JSONObject().put("schema_id", SCHEMA_ID)
                    .put("session_id", current.request.sessionId).put("sensor_id", current.request.sensorId)
                    .put("generation", generation).put("sequence", sequence)
                    .put("sensor_timestamp_ns", event.timestampNs.toString())
                    .put("received_elapsed_ns", event.receivedElapsedNs.toString())
                    .put("accuracy", if (accuracy >= 0) accuracy else JSONObject.NULL)
                    .put("accuracy_status", accuracyStatus(accuracy))
                    .put("values", JSONArray(event.values.toList())).toString()
                if (current.oneShot) terminalReason = "one_shot_complete"
                else if (current.retained.size >= current.request.maxSamples) terminalReason = "max_samples_reached"
            }
        }
        if (permissionRevoked) {
            failActive(generation, "permission_revoked", "Sensor permission was revoked during capture.")
            return
        }
        sampleJson?.let(onSample)
        terminalReason?.let { finish(generation, it, true) }
    }

    private fun failActive(generation: Long, code: String, message: String) {
        val current = synchronized(lock) { active?.takeIf { it.generation == generation } } ?: return
        finish(generation, code, false)
        onError(JSONObject().put("session_id", current.request.sessionId).put("sensor_id", current.request.sensorId)
            .put("generation", generation).put("code", code).put("message", message).toString())
    }

    private fun finish(generation: Long, reason: String, completed: Boolean) {
        val current = synchronized(lock) {
            val value = active ?: return
            if (value.generation != generation) return
            active = null
            value
        }
        current.deadlineToken?.let(platform::cancelScheduled)
        platform.unregister(generation)
        if (completed) {
            onReady(summaryJson(current, reason))
            onState(stateJson(current, "ready", reason))
        } else {
            onState(stateJson(current, "stopped", reason))
        }
    }

    private fun summaryJson(current: Active, reason: String): String {
        val first = current.retained.firstOrNull()?.timestampNs
        val last = current.retained.lastOrNull()?.timestampNs
        var maxGapNs = 0L
        var totalGapNs = 0L
        for (index in 1 until current.retained.size) {
            val gap = current.retained[index].timestampNs - current.retained[index - 1].timestampNs
            maxGapNs = max(maxGapNs, gap)
            totalGapNs += gap
        }
        val rate = if (current.retained.size > 1 && first != null && last != null && last > first) {
            (current.retained.size - 1) * 1_000_000_000.0 / (last - first).toDouble()
        } else 0.0
        val meanGapMs = if (current.retained.size > 1) {
            totalGapNs.toDouble() / (current.retained.size - 1) / 1_000_000.0
        } else null
        val qualityStatus = if (current.retained.isEmpty()) "no_event_observed" else "captured_unvalidated"
        val qualityFlags = JSONArray().also {
            if (current.retained.isEmpty()) it.put("zero_samples")
            if (current.dropped > 0) it.put("events_dropped")
        }
        return JSONObject().put("schema_id", SCHEMA_ID)
            .put("session_id", current.request.sessionId).put("sensor_id", current.request.sensorId)
            .put("generation", current.generation).put("reason", reason)
            .put("reporting_mode", reportingMode(current.descriptor.reportingMode))
            .put("sample_count", current.retained.size).put("dropped_count", current.dropped)
            .put("start_sensor_timestamp_ns", first?.toString() ?: JSONObject.NULL)
            .put("end_sensor_timestamp_ns", last?.toString() ?: JSONObject.NULL)
            .put("achieved_rate_hz", rate)
            .put("max_gap_ms", if (current.retained.size > 1) maxGapNs / 1_000_000.0 else JSONObject.NULL)
            .put("mean_gap_ms", meanGapMs ?: JSONObject.NULL)
            .put("capture_quality", JSONObject().put("status", qualityStatus).put("flags", qualityFlags))
            .put("retention", "memory_bounded_until_ready").put("effective_limits", effectiveLimits(current)).toString()
    }

    private fun descriptorJson(sensor: SensorDescriptor): JSONObject {
        val permission = requiredPermission(sensor.type)
        val sensorDisposition = disposition(sensor.type)
        val supported = sensorDisposition == "supported"
        return JSONObject().put("input_id", sensor.sensorId).put("sensor_id", sensor.sensorId)
            .put("type", sensor.type).put("string_type", sensor.stringType).put("type_name", typeName(sensor.type))
            .put("name", sensor.name).put("vendor", sensor.vendor).put("version", sensor.version)
            .put("min_delay_us", sensor.minDelayUs).put("max_delay_us", sensor.maxDelayUs)
            .put("max_range", sensor.maxRange.toDouble()).put("resolution", sensor.resolution.toDouble())
            .put("power_ma", sensor.powerMa.toDouble()).put("reporting_mode", reportingMode(sensor.reportingMode))
            .put("wake_up", sensor.wakeUp).put("present", true).put("disposition", sensorDisposition)
            .put("registration_status", if (supported) "registered" else "unregistered")
            .put("validation_status", "unvalidated").put("schema_id", if (supported) SCHEMA_ID else JSONObject.NULL)
            .put("required_permission", permission ?: JSONObject.NULL)
            .put("permission_status", permission?.let(platform::permissionStatus) ?: "not_applicable")
            .put("permission_request_supported", permission == Manifest.permission.ACTIVITY_RECOGNITION)
            .put("value_schema", if (supported) valueSchema(sensor.type) else JSONObject.NULL)
            .put("unavailable_reason", if (supported) "" else sensorDisposition)
    }

    private fun accuracyStatus(accuracy: Int): String = when (accuracy) {
        SensorManager.SENSOR_STATUS_UNRELIABLE -> "unreliable"
        SensorManager.SENSOR_STATUS_ACCURACY_LOW -> "low"
        SensorManager.SENSOR_STATUS_ACCURACY_MEDIUM -> "medium"
        SensorManager.SENSOR_STATUS_ACCURACY_HIGH -> "high"
        else -> "unknown"
    }

    private fun valueSchema(type: Int): JSONObject {
        fun channel(name: String, unit: String, semantics: String = ""): JSONObject =
            JSONObject().put("name", name).put("unit", unit).put("semantics", semantics)
        fun schema(min: Int, max: Int, vararg channels: JSONObject, note: String = ""): JSONObject =
            JSONObject().put("arity_min", min).put("arity_max", max)
                .put("channels", JSONArray(channels.toList())).put("note", note)
        fun scalar(channel: JSONObject, note: String = ""): JSONObject = schema(1, 1, channel, note = note)
        fun legacyPaddedScalar(channel: JSONObject, note: String = ""): JSONObject = schema(
            1, 3, channel,
            note = listOf(note, "Android may provide length 1 or legacy length 3; only values[0] is interpreted and padding is opaque.")
                .filter { it.isNotEmpty() }.joinToString(" "),
        ).put("allowed_arities", JSONArray(listOf(1, 3)))
        return when (type) {
            1 -> schema(3, 3, channel("x", "m/s^2"), channel("y", "m/s^2"), channel("z", "m/s^2"))
            2 -> schema(3, 3, channel("x", "uT"), channel("y", "uT"), channel("z", "uT"))
            4 -> schema(3, 3, channel("x", "rad/s"), channel("y", "rad/s"), channel("z", "rad/s"))
            5 -> legacyPaddedScalar(channel("illuminance", "lux"))
            6 -> legacyPaddedScalar(channel("pressure", "hPa"))
            8 -> legacyPaddedScalar(channel("distance", "cm", "May be a binary near/far value using the device maximum range."))
            9 -> schema(3, 3, channel("x", "m/s^2"), channel("y", "m/s^2"), channel("z", "m/s^2"))
            10 -> schema(3, 3, channel("x", "m/s^2"), channel("y", "m/s^2"), channel("z", "m/s^2"))
            11, 20 -> schema(3, 5,
                channel("x_sin_theta_over_2", "1"), channel("y_sin_theta_over_2", "1"),
                channel("z_sin_theta_over_2", "1"), channel("cos_theta_over_2_optional", "1"),
                channel("heading_accuracy_optional", "rad"),
                note = "Fourth and fifth values are optional according to the Android rotation-vector contract.")
            12 -> legacyPaddedScalar(channel("relative_humidity", "%"))
            13 -> legacyPaddedScalar(channel("temperature", "degC"))
            15 -> schema(3, 4,
                channel("x_sin_theta_over_2", "1"), channel("y_sin_theta_over_2", "1"),
                channel("z_sin_theta_over_2", "1"), channel("cos_theta_over_2_optional", "1"),
                note = "Game rotation vector has no heading-accuracy value.")
            17, 18, 22, 29, 30 -> scalar(channel("trigger", "event", "A value of 1 denotes the event."))
            19 -> scalar(channel("steps_since_reboot", "count"))
            27 -> scalar(channel("orientation", "android_enum"))
            36 -> scalar(channel("hinge_angle", "deg", "Angle in the [0, 360] range."))
            else -> schema(0, MAX_VALUES, note = "No stable public value schema is assigned.")
        }
    }

    private fun validValueArity(type: Int, size: Int): Boolean = when (type) {
        1, 2, 4, 9, 10 -> size == 3
        11, 20 -> size in 3..5
        15 -> size in 3..4
        5, 6, 8, 12, 13 -> size == 1 || size == 3
        17, 18, 19, 22, 27, 29, 30, 36 -> size == 1
        else -> size in 1..MAX_VALUES
    }

    private fun parseRequest(text: String): Request? {
        if (text.isBlank() || text.length > MAX_REQUEST_CHARS) return null
        return try {
            val json = JSONObject(text)
            val session = json.optString("session_id", "")
            val sensor = json.optString("sensor_id", "")
            val consent = json.optString("consent_key", "")
            if (!SAFE_ID.matches(session) || !SAFE_ID.matches(sensor) || !SAFE_ID.matches(consent) ||
                json.opt("consent_granted") != true) return null
            val maxSamples = clampedIntegral(json, "max_samples", 256L, 1L, MAX_SAMPLES.toLong())?.toInt() ?: return null
            val duration = clampedIntegral(json, "max_duration_ms", 10_000L, 100L, MAX_DURATION_MS) ?: return null
            val requestedRate = clampedDouble(json, "requested_rate_hz", 50.0, 0.1, MAX_RATE_HZ) ?: return null
            Request(session, sensor, consent, maxSamples, duration, requestedRate)
        } catch (_: Throwable) { null }
    }

    private fun clampedIntegral(json: JSONObject, key: String, default: Long, minimum: Long, maximum: Long): Long? {
        if (!json.has(key)) return default
        val number = json.opt(key) as? Number ?: return null
        val value = number.toDouble()
        if (!value.isFinite() || value % 1.0 != 0.0 || value <= 0.0) return null
        return value.toLong().coerceIn(minimum, maximum)
    }

    private fun clampedDouble(json: JSONObject, key: String, default: Double, minimum: Double, maximum: Double): Double? {
        if (!json.has(key)) return default
        val number = json.opt(key) as? Number ?: return null
        val value = number.toDouble()
        return if (value.isFinite() && value > 0.0) value.coerceIn(minimum, maximum) else null
    }

    private fun samplingPeriodUs(sensor: SensorDescriptor, requestedRateHz: Double): Int {
        if (sensor.reportingMode != Sensor.REPORTING_MODE_CONTINUOUS) return max(sensor.minDelayUs, 200_000)
        var period = (1_000_000.0 / requestedRateHz).toInt().coerceAtLeast(10_000)
        if (sensor.minDelayUs > 0) period = max(period, sensor.minDelayUs)
        if (sensor.maxDelayUs > 0) period = period.coerceAtMost(sensor.maxDelayUs)
        return period
    }

    private fun effectiveLimits(current: Active): JSONObject = JSONObject()
        .put("max_samples", current.request.maxSamples).put("max_duration_ms", current.request.maxDurationMs)
        .put("requested_rate_hz", current.request.requestedRateHz)
        .put("effective_rate_hz", current.effectiveRateHz ?: JSONObject.NULL)
        .put("sampling_period_us", current.samplingPeriodUs)

    private fun limitsJson(): JSONObject = JSONObject().put("max_samples", MAX_SAMPLES)
        .put("max_duration_ms", MAX_DURATION_MS).put("max_rate_hz", MAX_RATE_HZ)

    private fun stateJson(current: Active, state: String, reason: String): String = JSONObject()
        .put("session_id", current.request.sessionId).put("sensor_id", current.request.sensorId)
        .put("generation", current.generation).put("state", state).put("reason", reason).toString()

    private fun failure(code: String, message: String): String = JSONObject().put("ok", false)
        .put("error", JSONObject().put("code", code).put("message", message)).toString()
}
