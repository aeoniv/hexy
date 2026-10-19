package com.ix64.hexy.voice

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import java.util.Random
import kotlin.math.PI
import kotlin.math.cos
import kotlin.math.exp
import kotlin.math.sin
import kotlin.math.sqrt

/**
 * (lane ck4) THE r11c PAIR IN A ROOM. Both phones heard their own train
 * (A22 self_snr 185.6 at 4201 ms, Fold 86.8 at 1591 ms) and both refused the
 * other's: on the A22 the best rising match sat 51 ms after its own loud
 * falling train (the room's echo of it), on the Fold the A22's real train
 * (other_snr 43 at 4239 ms) failed the one-half shape rule. Every sound here
 * passes through a room: the direct path plus a reverberant tail (Gaussian,
 * decaying to -60 dB in `rt60`) at a stated direct-to-reverberant ratio.
 * The own train is heard from centimetres (+15 dB), the other's from a metre
 * or more (-5 to -10 dB). Room noise is low (a leaky integral of white).
 */
class ChirpReverbTest {
	private val rate = ChirpMatch.RATE.toDouble()
	private val dur = (ChirpMatch.REF_SAMPLES - 1) / rate
	private val windowS = 5.893
	private val ownAt = 4.201
	private val otherAt = 1.556

	private fun sweepAt(t: Double, up: Boolean): Double {
		if (t < 0.0 || t > dur) return 0.0
		val tt = if (up) t else dur - t
		val k = (ChirpMatch.F1 - ChirpMatch.F0) / (ChirpMatch.DURATION_MS / 1000.0)
		val phase = 2.0 * PI * (ChirpMatch.F0 * tt + 0.5 * k * tt * tt)
		val w = 0.5 * (1.0 - cos(2.0 * PI * tt / dur))
		return w * sin(phase)
	}

	/** A room's impulse response: 1 at 0, then a tail starting at 2 ms whose
	 * energy is `drrDb` under the direct path's. */
	private fun room(r: Random, drrDb: Double, rt60: Double): DoubleArray {
		val n = (rt60 * rate).toInt()
		val tau = rt60 / 6.9
		val h = DoubleArray(n)
		var e = 0.0
		for (i in (0.002 * rate).toInt() until n) {
			h[i] = r.nextGaussian() * exp(-i / rate / tau)
			e += h[i] * h[i]
		}
		val k = sqrt(Math.pow(10.0, -drrDb / 10.0) / e)
		for (i in h.indices) h[i] *= k
		h[0] += 1.0
		return h
	}

	/** A train started `startS` into the window, `gain` loud, through `h`
	 * (the same room for its three sweeps). */
	private fun addTrain(x: DoubleArray, startS: Double, up: Boolean, gain: Double, h: DoubleArray) {
		val s = DoubleArray(ChirpMatch.REF_SAMPLES + 2) { sweepAt(it / rate, up) }
		val y = DoubleArray(s.size + h.size)
		for (i in s.indices) {
			if (s[i] == 0.0) continue
			for (j in h.indices) y[i + j] += s[i] * h[j]
		}
		for (j in 0 until ChirpMatch.TRAIN) {
			val from = ((startS + j * ChirpMatch.TRAIN_GAP_MS / 1000.0) * rate).toInt()
			for (i in y.indices) if (from + i < x.size) x[from + i] += gain * y[i]
		}
	}

	private fun lowNoise(level: Double, r: Random): DoubleArray {
		val n = (windowS * rate).toInt()
		val x = DoubleArray(n)
		var y = 0.0
		var ss = 0.0
		for (i in 0 until n) {
			y = 0.995 * y + r.nextGaussian()
			x[i] = y
			ss += y * y
		}
		val k = level / sqrt(ss / n)
		for (i in 0 until n) x[i] *= k
		return x
	}

	/** The A22's window on r11c: its own falling train loud at 4201 ms, the
	 * Fold's rising one `otherGain` loud from across the room (or none). */
	private fun a22Window(seed: Long, otherGain: Double, otherDrr: Double, rt60: Double = 0.4): FloatArray {
		val r = Random(seed)
		val x = lowNoise(0.003, r)
		addTrain(x, ownAt, false, 0.3, room(r, 15.0, rt60))
		if (otherGain > 0.0) addTrain(x, otherAt, true, otherGain, room(r, otherDrr, rt60))
		return FloatArray(x.size) { x[it].toFloat() }
	}

	@Test
	fun theOwnTrainsEchoIsNotTheOtherPhonesTrain() {
		for (seed in 1L..3L) {
			// the Fold's train quieter than the echo of the A22's own (the r11c A22)
			val x = a22Window(seed, 0.001, -5.0)
			val own = ChirpMatch.find(x, false)
			assertTrue("seed $seed: " + own.why, own.ok)
			assertEquals("seed $seed own", ownAt * rate, own.positions[0], 2.0)
			// The old search: the best rising match is the room's echo of the own
			// train, about one sweep after it, and the round refused.
			val old = ChirpMatch.find(x, true)
			assertFalse("seed $seed: the echo was taken for the other train", old.ok)
			val echoMs = (old.at - own.at) * 1000.0 / rate
			assertTrue("seed $seed: the old best sat $echoMs ms after the own train", echoMs > 0.0 && echoMs < ChirpMatch.GUARD_AFTER_MS)
			// The guard keeps the echo out: the Fold's real train is found.
			val other = ChirpMatch.findOther(x, true, own)
			assertTrue("seed $seed: " + other.why, other.ok)
			for (j in 0 until ChirpMatch.TRAIN) {
				val want = (otherAt + j * ChirpMatch.TRAIN_GAP_MS / 1000.0) * rate
				assertEquals("seed $seed other sweep $j (within 1 ms)", want, other.positions[j], 48.0)
			}
		}
	}

	@Test
	fun aFarTrainInAReverberantRoomKeepsItsShape() {
		for (drr in listOf(-5.0, -8.0, -10.0)) {
			for (seed in 11L..13L) {
				val x = a22Window(seed, 0.0025, drr)
				val own = ChirpMatch.find(x, false)
				assertTrue("drr $drr seed $seed: " + own.why, own.ok)
				val other = ChirpMatch.findOther(x, true, own)
				assertTrue("drr $drr seed $seed: " + other.why, other.ok)
				assertEquals("drr $drr seed $seed (within 1 ms)", otherAt * rate, other.positions[0], 48.0)
			}
		}
		// The r11c Fold: the one-half rule refused a real train in such a room.
		var strictRefused = 0
		for (seed in 11L..13L) {
			val x = a22Window(seed, 0.0025, -10.0)
			val own = ChirpMatch.find(x, false)
			val strict = ChirpMatch.find(x, true, avoid = own.at, shapeRatio = ChirpMatch.SHAPE_RATIO)
			if (!strict.ok && strict.why.startsWith("shape ")) strictRefused++
		}
		assertTrue("the one-half shape rule refused a real far train ($strictRefused of 3)", strictRefused >= 1)
	}

	@Test
	fun noOtherTrainIsStillRefused() {
		for (rt60 in listOf(0.3, 0.6, 0.9, 1.2)) {
			for (seed in 21L..23L) {
				// the own train alone, with all its echo: nothing outside the guard
				val x = a22Window(seed, 0.0, 0.0, rt60)
				val own = ChirpMatch.find(x, false)
				assertTrue("rt60 $rt60 seed $seed: " + own.why, own.ok)
				val other = ChirpMatch.findOther(x, true, own)
				assertFalse("rt60 $rt60 seed $seed: an echo or the room was taken for the other train (snr ${other.snr})", other.ok)
			}
		}
	}

	@Test
	fun aSoundOfMyOwnShapeAwayFromMineIsNotTheOthers() {
		for (seed in 31L..33L) {
			val r = Random(seed)
			val raw = lowNoise(0.003, r)
			addTrain(raw, ownAt, false, 0.3, room(r, 15.0, 0.4))
			// a falling train where the rising one should be
			addTrain(raw, otherAt, false, 0.0025, room(r, 0.0, 0.4))
			val x = FloatArray(raw.size) { raw[it].toFloat() }
			val own = ChirpMatch.find(x, false)
			assertTrue(own.why, own.ok)
			assertEquals("the own train is the loud one", ownAt * rate, own.positions[0], 2.0)
			val other = ChirpMatch.findOther(x, true, own)
			assertFalse("seed $seed: a falling train was taken for the rising one", other.ok)
		}
	}

	@Test
	fun everyReasonBeginsWithItsNumbers() {
		val numbersFirst = Regex("^(rms|snr|quality|shape|peak|sweep) [0-9]")
		val quiet = ChirpMatch.find(FloatArray(ChirpMatch.RATE * 3), true)
		assertTrue(quiet.why, numbersFirst.containsMatchIn(quiet.why) && quiet.why.contains("silent"))
		val noise = ChirpMatch.find(a22Window(41, 0.0, 0.0).copyOfRange(0, ChirpMatch.RATE * 3), true)
		assertFalse(noise.ok)
		assertTrue(noise.why, numbersFirst.containsMatchIn(noise.why) && noise.why.contains(" at ") && noise.why.contains(" ms: "))
		// the r11c A22 in the old search: the shape gate, its number first
		val x = a22Window(1, 0.001, -5.0)
		val old = ChirpMatch.find(x, true)
		assertFalse(old.ok)
		assertTrue(old.why, numbersFirst.containsMatchIn(old.why))
		// a proof line keeps 120 characters, "chirp_sync failed source=mic why=other " takes 39:
		// the gate and its number are inside the cut
		assertTrue(old.why, Regex("^[a-z]+ [0-9.]+ \\((needs|max) [0-9.]+\\)").containsMatchIn(old.why.take(120 - 39)))
	}
}
