package com.ix64.hexy.mnn

import org.json.JSONArray
import org.json.JSONObject

/**
 * THE PHONE'S OWN STEPS (lane sf5): the instants Android's step detector
 * (Sensor.TYPE_STEP_DETECTOR) reported, held until GDScript drains them.
 *
 * PURE: no Android. [IxMnn] registers the sensor on screen (it needs
 * ACTIVITY_RECOGNITION from Android 10) and hands each event's own timestamp
 * (SensorEvent.timestamp, the elapsedRealtimeNanos base) to [add]; [drain]
 * answers each step not drained yet as its AGE at the drain (ms), the way the
 * keep service hands its samples (HexyKeepService age_ms): GDScript stamps it
 * on the one clock as its own now minus the age, so no boot clock is ever
 * compared with the engine's ticks.
 *
 * At most [MAX_HELD] steps wait (a minute at a run's pace, read at least once a
 * second); older ones are dropped and counted.
 */
internal class StepStream {
	companion object {
		const val MAX_HELD = 256
		/** Two events closer than this are one step (a duplicated batch). */
		const val SAME_STEP_NS = 150_000_000L
	}

	private val held = ArrayDeque<Long>()
	private var dropped = 0
	private var lastNs = -1L

	@Synchronized
	fun add(timestampNs: Long) {
		if (lastNs >= 0L && timestampNs - lastNs < SAME_STEP_NS) return
		lastNs = timestampNs
		held.addLast(timestampNs)
		while (held.size > MAX_HELD) {
			held.removeFirst()
			dropped += 1
		}
	}

	/** {present, permission, registered, steps: [age_ms, oldest first], dropped}. */
	@Synchronized
	fun drain(nowNs: Long, present: Boolean, permission: String, registered: Boolean): String {
		val steps = JSONArray()
		for (t in held) steps.put(maxOf(0.0, (nowNs - t) / 1e6))
		held.clear()
		val out = JSONObject()
			.put("present", present)
			.put("permission", permission)
			.put("registered", registered)
			.put("steps", steps)
			.put("dropped", dropped)
		dropped = 0
		return out.toString()
	}
}
