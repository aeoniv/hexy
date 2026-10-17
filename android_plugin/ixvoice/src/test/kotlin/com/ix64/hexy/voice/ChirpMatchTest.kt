package com.ix64.hexy.voice

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import java.util.Random
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.sin

/**
 * The matched filter on synthesized PCM (lane ck1): two sweep trains at known
 * fractional delays, room noise and an echo stronger than the direct sound.
 * Every sound is generated from the continuous sweep formula at t - delay, so
 * the delays are not whole samples and the filter's interpolation is tested.
 */
class ChirpMatchTest {
	private val rate = ChirpMatch.RATE.toDouble()
	private val dur = (ChirpMatch.REF_SAMPLES - 1) / rate

	/** The sweep at continuous time t (seconds from its first sample). */
	private fun sweepAt(t: Double, up: Boolean): Double {
		if (t < 0.0 || t > dur) return 0.0
		val tt = if (up) t else dur - t
		val k = (ChirpMatch.F1 - ChirpMatch.F0) / (ChirpMatch.DURATION_MS / 1000.0)
		val phase = 2.0 * PI * (ChirpMatch.F0 * tt + 0.5 * k * tt * tt)
		val w = 0.5 * (1.0 - cos(2.0 * PI * tt / dur))
		return w * sin(phase)
	}

	/** Add a train starting `startS` seconds into the window, `gain` loud. */
	private fun addTrain(x: DoubleArray, startS: Double, up: Boolean, gain: Double) {
		for (j in 0 until ChirpMatch.TRAIN) {
			val t0 = startS + j * ChirpMatch.TRAIN_GAP_MS / 1000.0
			val from = maxOf(0, (t0 * rate).toInt() - 2)
			val to = minOf(x.size, ((t0 + dur) * rate).toInt() + 3)
			for (n in from until to) x[n] += gain * sweepAt(n / rate - t0, up)
		}
	}

	private fun window(seconds: Double, noise: Double, seed: Long): DoubleArray {
		val r = Random(seed)
		return DoubleArray((seconds * rate).toInt()) { r.nextGaussian() * noise }
	}

	private fun floats(x: DoubleArray) = FloatArray(x.size) { x[it].toFloat() }

	@Test
	fun findsBothShapesThroughNoiseAndAStrongerEcho() {
		val x = window(4.0, 0.01, 7)
		val own = 0.6123456
		val other = 2.1037891
		addTrain(x, own, true, 0.27)
		addTrain(x, other, false, 0.03)
		// The echo of the other phone, 7.3 ms later and LOUDER than the direct.
		addTrain(x, other + 0.0073, false, 0.045)
		val a = ChirpMatch.find(floats(x), true)
		val b = ChirpMatch.find(floats(x), false)
		assertTrue(a.why, a.ok)
		assertTrue(b.why, b.ok)
		for (j in 0 until ChirpMatch.TRAIN) {
			val gapS = j * ChirpMatch.TRAIN_GAP_MS / 1000.0
			assertEquals("own sweep $j", (own + gapS) * rate, a.positions[j], 0.5)
			// Within 1 ms is the lane's gate; the direct path, not the echo.
			assertEquals("other sweep $j", (other + gapS) * rate, b.positions[j], 48.0)
			assertTrue("other sweep $j is the direct path", abs(b.positions[j] - (other + gapS) * rate) < 2.0)
		}
	}

	@Test
	fun silenceAndNoiseAreRefusedWithAReason() {
		val silent = ChirpMatch.find(FloatArray(96000), true)
		assertFalse(silent.ok)
		assertTrue(silent.why, silent.why.contains("silent"))
		val noise = ChirpMatch.find(floats(window(2.0, 0.02, 3)), false)
		assertFalse(noise.ok)
		assertTrue(noise.why, noise.why.startsWith("no chirp"))
	}

	@Test
	fun theWrongShapeIsNotTakenForTheRightOne() {
		val x = window(2.0, 0.005, 11)
		addTrain(x, 0.5, true, 0.3)
		val down = ChirpMatch.find(floats(x), false)
		assertFalse("a rising train must not be read as a falling one", down.ok)
	}

	/**
	 * TWO PHONES, ONE ROUND, KNOWN ANSWER. Phone B's clock runs 431.25 ms
	 * ahead of A's; the phones are 1.7 m apart; each records its own window,
	 * started at a different instant. The four mic arrivals give the offset
	 * with the distance and both speakers' output delays cancelled.
	 */
	@Test
	fun fourArrivalsGiveTheOffsetWithinAMillisecond() {
		val offsetB = 0.43125
		val flight = 1.7 / 343.0
		val body = 0.0002
		val emitA = 1.30
		val emitB = 3.95
		// Speaker output delays the software never sees: they must cancel.
		val outA = 0.0213
		val outB = 0.0377
		val recA = 0.20
		val recB = 0.85
		val xa = window(5.0, 0.008, 21)
		val xb = window(5.0, 0.008, 22)
		addTrain(xa, emitA + outA + body - recA, true, 0.25)
		addTrain(xa, emitB + outB + flight - recA, false, 0.04)
		addTrain(xb, emitB + outB + body - recB, false, 0.25)
		addTrain(xb, emitA + outA + flight - recB, true, 0.04)
		// Each window's first frame, on its own phone's clock, in seconds.
		val a0 = recA
		val b0 = recB + offsetB
		val aSelf = ChirpMatch.find(floats(xa), true)
		val aOther = ChirpMatch.find(floats(xa), false)
		val bSelf = ChirpMatch.find(floats(xb), false)
		val bOther = ChirpMatch.find(floats(xb), true)
		for (f in listOf(aSelf, aOther, bSelf, bOther)) assertTrue(f.why, f.ok)
		for (j in 0 until ChirpMatch.TRAIN) {
			val t1 = a0 + aSelf.positions[j] / rate
			val t2 = b0 + bOther.positions[j] / rate
			val t3 = b0 + bSelf.positions[j] / rate
			val t4 = a0 + aOther.positions[j] / rate
			val theta = ((t2 - t1) + (t3 - t4)) / 2.0
			assertEquals("offset from sweep $j", offsetB, theta, 0.001)
		}
	}
}
