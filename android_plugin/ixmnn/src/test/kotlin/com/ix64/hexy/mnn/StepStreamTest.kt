package com.ix64.hexy.mnn

import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/** (sf5) The phone's own steps, drained as ages on the event's own clock. */
class StepStreamTest {
	@Test
	fun stepsAreDrainedOnceAsTheirAges() {
		val s = StepStream()
		val base = 5_000_000_000_000L
		for (i in 0 until 4) s.add(base + i * 540_000_000L)
		val now = base + 3 * 540_000_000L + 120_000_000L
		val a = JSONObject(s.drain(now, true, "granted", true))
		val steps = a.getJSONArray("steps")
		assertEquals(4, steps.length())
		assertEquals(1740.0, steps.getDouble(0), 1e-6)
		assertEquals(120.0, steps.getDouble(3), 1e-6)
		assertTrue(a.getBoolean("present") && a.getBoolean("registered"))
		assertEquals("granted", a.getString("permission"))
		val b = JSONObject(s.drain(now + 1_000_000_000L, true, "granted", true))
		assertEquals("a drained step is never answered again", 0, b.getJSONArray("steps").length())
	}

	@Test
	fun aDuplicatedEventIsOneStepAndTheHoldIsBounded() {
		val s = StepStream()
		s.add(1_000_000_000L)
		s.add(1_050_000_000L)  // 50 ms later: the same step
		assertEquals(1, JSONObject(s.drain(2_000_000_000L, true, "granted", true)).getJSONArray("steps").length())
		for (i in 0 until StepStream.MAX_HELD + 10) s.add(3_000_000_000L + i * 300_000_000L)
		val d = JSONObject(s.drain(Long.MAX_VALUE / 2, true, "granted", true))
		assertEquals(StepStream.MAX_HELD, d.getJSONArray("steps").length())
		assertEquals(10, d.getInt("dropped"))
	}

	@Test
	fun noSensorOrNoGrantIsSaid() {
		val s = StepStream()
		val d = JSONObject(s.drain(0L, false, "denied", false))
		assertFalse(d.getBoolean("present"))
		assertEquals("denied", d.getString("permission"))
		assertFalse(d.getBoolean("registered"))
	}
}
