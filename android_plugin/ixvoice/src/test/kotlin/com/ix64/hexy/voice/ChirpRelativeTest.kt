package com.ix64.hexy.voice

import android.media.MediaRecorder
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import java.util.Locale
import java.util.Random
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.sin
import kotlin.math.sqrt

/**
 * (lane ck2) THE QUIET SWEEP AND THE ROAD. The r7d pair heard its own sweep
 * at 0.014 and 0.047 of the window's energy, under the old absolute 0.05:
 * the train is now judged against the window's own noise floor (median
 * score) and its shape against the opposite sweep. Room noise is mostly low
 * (a voice, traffic, handling): "low" here is a leaky integral of white noise
 * (corner about 40 Hz), the shape of a room's rumble.
 */
class ChirpRelativeTest {
	private val rate = ChirpMatch.RATE.toDouble()
	private val dur = (ChirpMatch.REF_SAMPLES - 1) / rate

	private fun sweepAt(t: Double, up: Boolean): Double {
		if (t < 0.0 || t > dur) return 0.0
		val tt = if (up) t else dur - t
		val k = (ChirpMatch.F1 - ChirpMatch.F0) / (ChirpMatch.DURATION_MS / 1000.0)
		val phase = 2.0 * PI * (ChirpMatch.F0 * tt + 0.5 * k * tt * tt)
		val w = 0.5 * (1.0 - cos(2.0 * PI * tt / dur))
		return w * sin(phase)
	}

	private fun addTrain(x: DoubleArray, startS: Double, up: Boolean, gain: Double) {
		for (j in 0 until ChirpMatch.TRAIN) {
			val t0 = startS + j * ChirpMatch.TRAIN_GAP_MS / 1000.0
			val from = maxOf(0, (t0 * rate).toInt() - 2)
			val to = minOf(x.size, ((t0 + dur) * rate).toInt() + 3)
			for (n in from until to) x[n] += gain * sweepAt(n / rate - t0, up)
		}
	}

	/** Noise of rms `level`: white, or low (a leaky integral of white). */
	private fun noise(seconds: Double, level: Double, seed: Long, low: Boolean): DoubleArray {
		val r = Random(seed)
		val n = (seconds * rate).toInt()
		val x = DoubleArray(n)
		var y = 0.0
		for (i in 0 until n) {
			val g = r.nextGaussian()
			y = if (low) 0.995 * y + g else g
			x[i] = y
		}
		var ss = 0.0
		for (v in x) ss += v * v
		val k = level / sqrt(ss / n)
		for (i in 0 until n) x[i] *= k
		return x
	}

	private fun floats(x: DoubleArray) = FloatArray(x.size) { x[it].toFloat() }

	@Test
	fun aQuietCleanSweepLocksOnItsFloor() {
		for (seed in 1L..4L) {
			val x = noise(6.0, 0.01, seed, true)
			val at = 1.2345678 + seed * 0.1
			addTrain(x, at, true, 0.0008)
			val f = ChirpMatch.find(floats(x), true)
			assertTrue("seed $seed: " + f.why, f.ok)
			// The old absolute rule (0.05) would have refused this train.
			assertTrue("seed $seed: peak ${f.peak} is under the old 0.05", f.peak < 0.05)
			assertTrue("seed $seed: snr ${f.snr}", f.snr >= ChirpMatch.SNR_MIN)
			for (j in 0 until ChirpMatch.TRAIN) {
				val want = (at + j * ChirpMatch.TRAIN_GAP_MS / 1000.0) * rate
				// within 12 samples (0.25 ms, a tenth of the round's stated 2.3 ms bound)
				assertEquals("seed $seed sweep $j", want, f.positions[j], 12.0)
			}
		}
	}

	@Test
	fun noiseAloneIsRefusedWhiteOrLow() {
		for (low in listOf(false, true)) {
			for (seed in 10L..15L) {
				val f = ChirpMatch.find(floats(noise(6.0, 0.01, seed, low)), seed % 2L == 0L)
				assertFalse("noise (low=$low, seed $seed) read as a chirp (snr ${f.snr})", f.ok)
				assertTrue(f.why, f.why.contains("no chirp"))
			}
		}
	}

	@Test
	fun theOtherPhonesLoudTrainAloneIsNotMine() {
		for (seed in 20L..23L) {
			val x = noise(6.0, 0.01, seed, true)
			addTrain(x, 2.0, false, 0.05)
			val mine = ChirpMatch.find(floats(x), true)
			assertFalse("seed $seed: the falling train was taken for the rising one", mine.ok)
			val theirs = ChirpMatch.find(floats(x), false)
			assertTrue("seed $seed: " + theirs.why, theirs.ok)
		}
	}

	@Test
	fun reasonsWriteNumbersWithADotInEveryLocale() {
		val was = Locale.getDefault()
		try {
			Locale.setDefault(Locale.GERMANY)
			val f = ChirpMatch.find(floats(noise(6.0, 0.01, 31, true)), true)
			assertFalse(f.ok)
			assertTrue(f.why, Regex("peak [0-9]+\\.[0-9]+").containsMatchIn(f.why))
			assertFalse(f.why, Regex("[0-9],[0-9]").containsMatchIn(f.why))
		} finally {
			Locale.setDefault(was)
		}
	}

	@Test
	fun theRoadsInOrderAndTheStepAfterAMiss() {
		val mic = MediaRecorder.AudioSource.MIC
		val cam = MediaRecorder.AudioSource.CAMCORDER
		val vr = MediaRecorder.AudioSource.VOICE_RECOGNITION
		val un = MediaRecorder.AudioSource.UNPROCESSED
		val plain = ChirpSource.order(false)
		assertArrayEquals(intArrayOf(mic, cam, vr), plain)
		assertArrayEquals(intArrayOf(un, mic, cam, vr), ChirpSource.order(true))
		assertFalse(plain.contains(MediaRecorder.AudioSource.VOICE_COMMUNICATION))
		assertArrayEquals(intArrayOf(cam, vr, mic), ChirpSource.from(plain, 1))
		assertArrayEquals(intArrayOf(mic, cam, vr), ChirpSource.from(plain, 3))
		// heard: stay; not heard: the next road, wrapping
		assertEquals(0, ChirpSource.next(plain, mic, true))
		assertEquals(1, ChirpSource.next(plain, mic, false))
		assertEquals(0, ChirpSource.next(plain, vr, false))
		// (b202) a silent window stays on its road; own heard, other not: back to the best road
		assertEquals(0, ChirpSource.next(plain, mic, false, false, true))
		assertEquals(0, ChirpSource.next(plain, cam, true, false))
		assertEquals(1, ChirpSource.next(plain, cam, true, true))
		assertEquals("mic", ChirpSource.name(mic))
		assertEquals("voice_recognition", ChirpSource.name(vr))
		assertEquals("the media volume is 5 of 15: turn it up to half or more", ChirpSource.volumeWhy(5, 15))
		assertEquals("", ChirpSource.volumeWhy(8, 15))
		assertEquals("", ChirpSource.volumeWhy(15, 15))
		assertEquals("", ChirpSource.volumeWhy(-1, -1))
		assertTrue(abs(ChirpSource.VOLUME_HALF - 0.5) < 1e-9)
	}
}
