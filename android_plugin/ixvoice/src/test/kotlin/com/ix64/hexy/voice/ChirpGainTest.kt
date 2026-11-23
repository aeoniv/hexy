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
import kotlin.math.sqrt

/**
 * (b196) REAL GAIN, NOT A LOWER BAR. b195: the range rounds failed on the
 * other phone's snr ~3.0 (needs 6.0), the A22's 18-20 kHz band being weak.
 * The bar stays at 6.0; the train earns it: 100 ms sweeps (time-bandwidth
 * 200, was 100), four of them summed, played at 0.95 of full scale (was 0.3).
 * Noise must still be refused: the snr floor and the peak-to-sidelobe
 * (quality) check stand as they were.
 */
class ChirpGainTest {
	private val rate = ChirpMatch.RATE.toDouble()

	private fun sweepAt(t: Double, up: Boolean, durMs: Int): Double {
		val dur = (rate * durMs / 1000.0 - 1) / rate
		if (t < 0.0 || t > dur) return 0.0
		val tt = if (up) t else dur - t
		val k = (ChirpMatch.F1 - ChirpMatch.F0) / (durMs / 1000.0)
		val phase = 2.0 * PI * (ChirpMatch.F0 * tt + 0.5 * k * tt * tt)
		return 0.5 * (1.0 - cos(2.0 * PI * tt / dur)) * sin(phase)
	}

	private fun addTrain(x: DoubleArray, startS: Double, gain: Double, count: Int, durMs: Int) {
		for (j in 0 until count) {
			val t0 = startS + j * ChirpMatch.TRAIN_GAP_MS / 1000.0
			val from = maxOf(0, (t0 * rate).toInt() - 2)
			val to = minOf(x.size, (t0 * rate + rate * durMs / 1000.0).toInt() + 3)
			for (n in from until to) x[n] += gain * sweepAt(n / rate - t0, true, durMs)
		}
	}

	/** White noise of rms `level` (its share in 18-20 kHz is 1/12 of the power). */
	private fun noise(seconds: Double, level: Double, seed: Long, low: Boolean = false): DoubleArray {
		val r = Random(seed)
		val n = (seconds * rate).toInt()
		val x = DoubleArray(n)
		var y = 0.0
		for (i in 0 until n) { val g = r.nextGaussian(); y = if (low) 0.995 * y + g else g; x[i] = y }
		var ss = 0.0
		for (v in x) ss += v * v
		val k = level / sqrt(ss / n)
		for (i in 0 until n) x[i] *= k
		return x
	}

	private fun floats(x: DoubleArray) = FloatArray(x.size) { x[it].toFloat() }

	/** The weak band, simulated: the arriving sweep is 30x under the noise rms
	 * (a 0.3 -> 0.95 level step is already in that 30x as the speaker's loss). */
	@Test
	fun theLongTrainLocksWhereTheShortOneDrowned() {
		var shortSnr = 0.0
		for (seed in 1L..6L) {
			val at = 1.0 + seed * 0.0731
			val gain = 0.005
			val x = noise(6.0, 0.01, seed)
			addTrain(x, at, gain, ChirpMatch.TRAIN, ChirpMatch.DURATION_MS)
			val f = ChirpMatch.find(floats(x), true)
			assertTrue("seed $seed: " + f.why, f.ok)
			assertTrue("seed $seed snr ${f.snr}", f.snr >= ChirpMatch.SNR_MIN)
			for (j in 0 until ChirpMatch.TRAIN) {
				val want = (at + j * ChirpMatch.TRAIN_GAP_MS / 1000.0) * rate
				assertEquals("seed $seed sweep $j", want, f.positions[j], 12.0)
			}
			// the b195 train (3 x 50 ms at 0.3 of the level) in the same noise
			val y = noise(6.0, 0.01, seed)
			addTrain(y, at, gain * 0.3 / 0.95, 3, 50)
			shortSnr += ChirpMatch.find(floats(y), true).snr
		}
		assertTrue("the old train in this noise should sit near b195's ~3 (mean ${shortSnr / 6})", shortSnr / 6 < ChirpMatch.SNR_MIN)
	}

	/** False detects stay at zero over 40 noise windows, white and low. */
	@Test
	fun noiseIsStillRefused() {
		var hits = 0
		for (seed in 100L..139L) {
			val f = ChirpMatch.find(floats(noise(12.0, 0.01, seed, seed % 2L == 0L)), seed % 3L != 0L)
			if (f.ok) hits++
		}
		assertEquals("noise read as a chirp", 0, hits)
	}

	/** The played train stays under full scale: no clipping at 0.95. */
	@Test
	fun theTrainIsLoudButNeverClips() {
		val pcm = ChirpMatch.trainPcm16(true)
		var top = 0
		for (v in pcm) top = maxOf(top, abs(v.toInt()))
		assertTrue("peak $top", top > 30000 && top <= 32767)
		assertEquals((ChirpMatch.TRAIN - 1) * ChirpMatch.TRAIN_GAP + ChirpMatch.REF_SAMPLES, pcm.size)
	}

	/** The clock chirp stays 50 ms: chirp_clock.gd mirrors it sample for sample. */
	@Test
	fun theClockChirpIsUnchanged() {
		assertEquals(Chirp.REF_SAMPLES, Chirp.reference().size)
		assertEquals(2400, Chirp.reference().size)
	}
}
