package com.ix64.hexy.voice

import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.roundToInt
import kotlin.math.sin
import kotlin.math.sqrt
import java.util.Locale

/**
 * THE MATCHED FILTER — lane ck1, the pair clock out of air.
 *
 * PURE ARITHMETIC, NO ANDROID. Samples in, sample positions out. Nothing here
 * opens a microphone or reads a clock, so the JVM unit test
 * (src/test/kotlin/.../ChirpMatchTest.kt) proves it on synthesized PCM without
 * a phone. [Chirp.round] is the only caller on a device.
 *
 * TWO SHAPES, ONE PER PHONE. The phone with the smaller Hexy id plays the
 * RISING sweep (2 -> 6 kHz, [Chirp.reference]'s contract, unchanged); the other
 * plays the same samples backwards, a FALLING sweep. A rising and a falling
 * linear sweep over the same band correlate at about 1/sqrt(B*T) = 0.07 of a
 * match, so each phone can pick its own sound and the other's out of one
 * recording, even where they overlap.
 *
 * A TRAIN OF THREE. Each phone plays [TRAIN] sweeps [TRAIN_GAP_MS] apart. The
 * train is found as one thing (three times the matched-filter gain of one
 * sweep) and then each sweep is placed on its own, so one round gives three
 * offsets and their spread is a measured precision, not a claim.
 *
 * THE ENVELOPE, NOT THE CARRIER. The correlation is taken against the sweep
 * and its quadrature (w*sin and w*cos of the same phase), and the arrival is
 * the peak of sqrt(I^2 + Q^2). The bare |I| curve ripples at the carrier, and
 * a "first arrival" rule run on it would land one ripple (0.1 ms) early; the
 * envelope has one smooth hump per arrival.
 *
 * THE FIRST ARRIVAL, NOT THE LOUDEST. A wall or a table can hand the
 * microphone an echo stronger than the direct sound. An echo is always LATER,
 * so the chosen arrival is the earliest hump within [FIRST_LOOKBACK_MS] before
 * the strongest one that reaches [FIRST_FRACTION] of it.
 *
 * TWO STAGES, FOR THE SAME REASON AS THE FIRST PROTOTYPE'S
 * (ix64-hexy scripts/net/chirp_clock.gd, DECIMATION / REFINE_RADIUS): a coarse
 * search at RATE/[DECIMATION] over the whole window (the box average is the
 * anti-alias filter), then the full-rate envelope over +/-[REFINE_RADIUS]
 * samples around each coarse answer. The returned number is always the
 * full-rate one, interpolated between samples with a parabola.
 */
internal object ChirpMatch {
	const val RATE = 48000
	const val F0 = 18000.0
	const val F1 = 20000.0
	// (b196) 50 -> 100 ms: the matched filter's processing gain is the time-bandwidth
	// product, 2 kHz x 0.1 s = 200 (was 100): +3 dB against the A22's weak 18-20 kHz band
	const val DURATION_MS = 100
	/** 2400. One sweep, in samples. */
	const val REF_SAMPLES = RATE * DURATION_MS / 1000

	/** Three sweeps per phone per round, 200 ms apart (9600 samples, a whole
	 * number of decimated samples). */
	// (b196) 3 -> 4 sweeps, summed coherently by find: +1.2 dB more
	const val TRAIN = 4
	const val TRAIN_GAP_MS = 200
	const val TRAIN_GAP = RATE * TRAIN_GAP_MS / 1000

	/** QUIET, on the owner's word ("a short quiet chirp"): 0.3 of full scale,
	 * a third of the 2-6 kHz energy a 0 dBFS sweep would have. The train's
	 * gain of 3 x 2400 samples keeps a metre-away sweep far above the room. */
	// (b196) 0.3 -> 0.95 of full scale (Hann-windowed, never clips): +9.8 dB, the
	// track's own level at its maximum; the phone's media volume is never touched
	const val AMPLITUDE = 0.95

	const val DECIMATION = 4
	const val REFINE_RADIUS = 64
	const val WIDE_RADIUS = 480
	/** Half the envelope's main lobe at 4 kHz of band is ~0.25 ms (12 samples):
	 * a hump nearer than this to the strongest one is the same arrival. */
	const val LOBE_SAMPLES = 24
	/** The runner-up is looked for this far outside the train (5 ms). */
	const val GUARD_SAMPLES = 240
	/** Same thresholds as the first prototype's correlator (chirp_clock.gd
	 * QUALITY_MIN, SILENCE_RMS), with the same field reasons. */
	const val QUALITY_MIN = 1.8
	const val SILENCE_RMS = 0.0004
	/**
	 * (ck2) THE TRAIN OVER ITS OWN NOISE FLOOR, not an absolute peak. The
	 * envelope is normalized by the window's whole energy, so its value is how
	 * much of the window's sound has the sweep's shape: room noise below 2 kHz
	 * (a voice, traffic, handling) fills the window without matching, and a
	 * clean but quiet sweep then reads 0.014 (the A22 in r7d, against the old
	 * absolute 0.05). The floor is the MEDIAN train score over every lag of
	 * the window, the level noise alone gives at this window. Measured
	 * (numpy port of this filter, 6 s windows, 30 seeds each): noise alone,
	 * white / pink / brown, never above 2.8 / 3.3 / 4.1 times its floor (and
	 * quality never above 1.4); a sweep 0.1 of the noise's rms in brown noise
	 * reads 12 to 22 times its floor, quality 3.8 to 6.8, with an absolute
	 * peak of 0.03 to 0.05 that the old rule refused. 6.0 sits over every
	 * noise-only window; QUALITY_MIN still applies.
	 */
	const val SNR_MIN = 6.0
	/** (ck2) The absolute floor kept only against a digitally silent window
	 * (a muted path hands back dither): a twentieth of the old 0.05. */
	const val PEAK_ABS_MIN = 0.0025
	/** (ck2) THE SHAPE, said twice: at the found train the opposite sweep's
	 * score must be at most 1 / SHAPE_RATIO of this one's. A rising and a
	 * falling sweep correlate at about 0.07, so the right shape wins by about
	 * 14; the other phone's loud train under a quiet own one (or no own one)
	 * loses by the same, where the floor rule alone took it (numpy: a loud
	 * falling train in brown noise read 44 times the rising one's floor). */
	const val SHAPE_RATIO = 2.0
	/**
	 * (ck4) THE OTHER PHONE'S TRAIN, AWAY FROM MY OWN. On r11c the A22's own
	 * falling train (self_snr 185.6, at 4201 ms) left a rising-template match
	 * 51 ms after it (other_snr 31.9, at 4252 ms): the room's reverberation of
	 * a loud sweep reads as a sweep of either shape under a window normalized
	 * by its own energy. It beat the Fold's real, quieter train, and the shape
	 * check then rightly refused it, so the round failed. The other train is
	 * looked for only outside a guard around this phone's own train: from
	 * [GUARD_BEFORE_MS] before the own train's first sweep to [GUARD_AFTER_MS]
	 * after it, its three sweeps (400 ms), one more sweep on each side (the
	 * opposite shape meets a sweep across one sweep's length), and 650 ms of
	 * reverberation after the last one. The guard is kept out of the
	 * runner-up and the floor too: the own train's echo is not "another
	 * candidate" of the other's train. The tail's length: a sweep 40 dB over
	 * the room's noise stays above it for 40/60 of the room's reverberation
	 * time. Numpy port of this filter, a loud own train and no other train:
	 * with 350 ms of tail (800 in all) a 0.9 s room left matches up to 5.8
	 * times the floor just past the guard and a 1.2 s room locked; with 650 ms
	 * (1100 in all) nothing outside the guard passed 3.4, up to 1.2 s. The
	 * pair round's plan keeps the other train at least 1250 ms from the own
	 * one (air_round.gd TRAIN_MS + SPACE_MS), so the guard never hides it.
	 */
	const val GUARD_BEFORE_MS = 500
	const val GUARD_AFTER_MS = 1100
	/**
	 * (ck4) THE OTHER TRAIN'S SHAPE, honest under reverberation. The other
	 * phone's sweep crosses a room: at a metre or more most of what reaches
	 * the microphone is reverberation (direct-to-reverberant -5 to -10 dB),
	 * which the opposite template reads about as well as the right one. In
	 * the numpy port the right train read 0.30 to 0.57 (-5 dB) and 0.47 to
	 * 0.86 (-10 dB) of its own score in the opposite shape, so [SHAPE_RATIO]'s
	 * one half refused real trains: the Fold's on r11c (other_snr 43 at
	 * 4239 ms, refused on shape). Once the own train and its tail are out of
	 * the search, the rule for the other train is that the opposite shape must
	 * not match BETTER (a ratio of 1); a sound of this phone's own shape still
	 * reads 2.8 to 6 times better in its own shape and is refused. The own
	 * train is heard from centimetres (0.15 to 0.22 in the port) and keeps
	 * [SHAPE_RATIO].
	 */
	const val OTHER_SHAPE_RATIO = 1.0
	const val FIRST_LOOKBACK_MS = 15
	const val FIRST_FRACTION = 0.5

	/** One sweep, as floats. Rising: s(n) = w(n) sin(phi(n)); falling: the
	 * same samples in reverse order. `quadrature` gives w(n) cos(phi(n)). */
	fun sweep(up: Boolean, quadrature: Boolean = false, samples: Int = REF_SAMPLES): FloatArray {
		val n = samples
		val out = FloatArray(n)
		val durS = n.toDouble() / RATE
		val k = (F1 - F0) / durS
		for (i in 0 until n) {
			val t = i.toDouble() / RATE
			val phase = 2.0 * PI * (F0 * t + 0.5 * k * t * t)
			val w = 0.5 * (1.0 - cos(2.0 * PI * i / (n - 1).toDouble()))
			val v = if (quadrature) w * cos(phase) else w * sin(phase)
			out[if (up) i else n - 1 - i] = v.toFloat()
		}
		return out
	}

	/** The train a phone plays: [TRAIN] sweeps, [TRAIN_GAP] apart, PCM16. */
	fun trainPcm16(up: Boolean, amplitude: Double = AMPLITUDE): ShortArray {
		val s = sweep(up)
		val out = ShortArray((TRAIN - 1) * TRAIN_GAP + s.size)
		for (j in 0 until TRAIN) {
			for (i in s.indices) {
				out[j * TRAIN_GAP + i] = (s[i] * amplitude * 32767.0).roundToInt()
					.coerceIn(-32767, 32767).toShort()
			}
		}
		return out
	}

	/** What [find] answers. `positions`: each sweep's first sample, in
	 * (fractional) samples from the window's first frame, earliest first. */
	class Found(
		val ok: Boolean,
		val positions: DoubleArray,
		val quality: Double,
		val peak: Double,
		val rms: Double,
		val why: String,
		/** (ck2) The train's score over the window's median score (the floor). */
		val snr: Double = 0.0,
		/** (ck3) The best train's first sample (coarse, in samples from frame 0),
		 * kept on a refusal too: where in the window the best match sat. -1 none. */
		val at: Double = -1.0
	)

	private fun refuse(why: String, rms: Double = 0.0, quality: Double = 0.0, peak: Double = 0.0, snr: Double = 0.0, at: Double = -1.0) =
		Found(false, DoubleArray(0), quality, peak, rms, why, snr, at)

	/** PCM16 little-endian bytes to floats in -1..1. */
	fun fromPcm16(pcm: ByteArray, frames: Int = pcm.size / 2): FloatArray {
		val n = minOf(frames, pcm.size / 2)
		val out = FloatArray(n)
		for (i in 0 until n) {
			val lo = pcm[2 * i].toInt() and 0xff
			val hi = pcm[2 * i + 1].toInt()
			out[i] = ((hi shl 8) or lo).toShort() / 32767.0f
		}
		return out
	}

	/**
	 * WHERE IN THIS WINDOW DID THE TRAIN OF SHAPE `up` ARRIVE? Never silent: a
	 * refusal carries its reason (silence, no match, a weak match, a peak
	 * pinned to its search edge).
	 *
	 * (ck4) `avoid`: the first sample of a train of the OTHER shape already
	 * found in this window (this phone's own); no lag in its guard
	 * ([GUARD_BEFORE_MS], [GUARD_AFTER_MS]) is a candidate, the runner-up or
	 * the floor. -1: none. `shapeRatio`: how much better this shape must match
	 * than the opposite one ([SHAPE_RATIO], [OTHER_SHAPE_RATIO]).
	 * Every reason begins with its decisive numbers (a proof line keeps 120
	 * characters): the gate, its value and its limit, and where it sat.
	 */
	fun find(x: FloatArray, up: Boolean, count: Int = TRAIN, gap: Int = TRAIN_GAP,
			avoid: Double = -1.0, shapeRatio: Double = SHAPE_RATIO): Found {
		val refI = sweep(up, false)
		val refQ = sweep(up, true)
		val m = refI.size
		if (count < 1 || gap % DECIMATION != 0 || x.size < (count - 1) * gap + m + GUARD_SAMPLES) {
			return refuse("window shorter than the chirps it should hold")
		}
		var sum = 0.0
		for (v in x) sum += v.toDouble() * v
		val level = sqrt(sum / x.size)
		if (level < SILENCE_RMS) {
			return refuse(fmt("rms %.4f: the window is silent: the microphone delivered nothing", level), level)
		}

		// ── coarse: the envelope at RATE/DECIMATION, then the train's sum ──
		val dx = decimate(x)
		val dI = decimate(refI)
		val dQ = decimate(refQ)
		val curve = envelope(dx, dI, dQ, 0, dx.size - dI.size)
		val gD = gap / DECIMATION
		val span = (count - 1) * gD
		val lags = curve.size - span
		if (lags <= 0) return refuse("window shorter than the chirps it should hold", level)
		val score = DoubleArray(lags)
		// (ck4) the guard around the own train, in coarse lags (empty when none)
		val avoidLo = if (avoid >= 0.0) Math.floor((avoid - GUARD_BEFORE_MS * RATE / 1000.0) / DECIMATION).toInt() else Int.MAX_VALUE
		val avoidHi = if (avoid >= 0.0) Math.ceil((avoid + GUARD_AFTER_MS * RATE / 1000.0) / DECIMATION).toInt() else Int.MIN_VALUE
		fun open(l: Int) = l < avoidLo || l > avoidHi
		var best = -1
		for (l in 0 until lags) {
			var s = 0.0
			for (j in 0 until count) s += curve[l + j * gD]
			score[l] = s
			if (open(l) && (best < 0 || s > score[best])) best = l
		}
		if (best < 0) return refuse("the own train's guard covers the whole window", level)
		val lobeD = LOBE_SAMPLES / DECIMATION
		var first = firstArrival(score, best, FIRST_LOOKBACK_MS * RATE / 1000 / DECIMATION, lobeD)
		if (!open(first)) first = best
		// The runner-up: the best train score outside the train's own reach. A
		// lag one gap early or late still lines two of the three sweeps up
		// (2/3 of the peak), so the reach is the train's span on BOTH sides.
		val guardD = GUARD_SAMPLES / DECIMATION
		var runner = 0.0
		var opened = 0
		for (l in 0 until lags) {
			if (!open(l)) continue
			opened++
			if (l >= first - span - guardD && l <= first + span + guardD) continue
			if (score[l] > runner) runner = score[l]
		}
		val top = score[best]
		val quality = if (runner <= 1e-12) 999.0 else top / runner
		val floor = if (opened == lags) median(score) else median(score.filterIndexed { l, _ -> open(l) }.toDoubleArray())
		val snr = if (floor <= 1e-12) 999.0 else top / floor
		val bestAt = (first * DECIMATION).toDouble()
		val atMs = bestAt * 1000.0 / RATE
		if (top / count < PEAK_ABS_MIN || snr < SNR_MIN) {
			return refuse(fmt("snr %.1f (needs %.1f) peak %.3f at %.0f ms: no chirp in this window", snr, SNR_MIN, top / count, atMs),
				level, quality, top / count, snr, bestAt)
		}
		if (quality < QUALITY_MIN) {
			return refuse(fmt("quality %.2f (needs %.2f) snr %.1f at %.0f ms: no chirp in this window", quality, QUALITY_MIN, snr, atMs),
				level, quality, top / count, snr, bestAt)
		}
		// THE SHAPE: the opposite sweep's best train within one sweep of this
		// one (a rising template meets a falling sweep off its start, so the
		// opposite is looked for around the place, not only at it), against
		// (ck4) the train's own best score: the first-arrival rule may place
		// the train on an earlier, weaker hump (a direct path under a louder
		// echo), which is the timing, not how well the shape matched.
		val oI = decimate(sweep(!up, false))
		val oQ = decimate(sweep(!up, true))
		val reach = m / DECIMATION
		val oLo = maxOf(0, first - reach)
		val oCurve = envelope(dx, oI, oQ, oLo, minOf(dx.size - oI.size, first + reach + span))
		var opposite = 0.0
		for (l in 0..(2 * reach)) {
			if (l + span >= oCurve.size) break
			var s = 0.0
			for (j in 0 until count) s += oCurve[l + j * gD]
			if (s > opposite) opposite = s
		}
		if (opposite * shapeRatio > top) {
			return refuse(fmt("shape %.2f (max %.2f) snr %.1f at %.0f ms: no chirp of this shape in this window (the opposite sweep matches as well)",
					opposite / maxOf(top, 1e-12), 1.0 / shapeRatio, snr, atMs),
				level, quality, top / count, snr, bestAt)
		}

		// ── fine: each sweep at full rate, around its coarse place ──
		val positions = DoubleArray(count)
		var peakSum = 0.0
		for (j in 0 until count) {
			val centre = (first + j * gD) * DECIMATION
			// (b201, b200 A22: "other sweep 1 ... the refined peak is pinned to the edge of its
			// search" three rounds running) the 100 ms sweep's coarse peak can sit a few ms off
			// the full-rate one; the search widens once (WIDE_RADIUS) before it refuses
			var radius = REFINE_RADIUS
			var lo = maxOf(0, centre - radius)
			var hi = minOf(x.size - m, centre + radius)
			val centreMs = centre * 1000.0 / RATE
			if (hi - lo < 3) return refuse(fmt("sweep %d at %.0f ms: a chirp sits past the end of the window", j + 1, centreMs), level, quality, at = bestAt)
			var fine = envelope(x, refI, refQ, lo, hi)
			var p = 0
			for (i in fine.indices) if (fine[i] > fine[p]) p = i
			p = firstArrival(fine, p, radius, LOBE_SAMPLES)
			if ((p == 0 && lo > 0) || (p == fine.size - 1 && hi < x.size - m)) {
				radius = WIDE_RADIUS
				lo = maxOf(0, centre - radius)
				hi = minOf(x.size - m, centre + radius)
				fine = envelope(x, refI, refQ, lo, hi)
				p = 0
				for (i in fine.indices) if (fine[i] > fine[p]) p = i
				p = firstArrival(fine, p, radius, LOBE_SAMPLES)
			}
			if ((p == 0 && lo > 0) || (p == fine.size - 1 && hi < x.size - m)) {
				return refuse(fmt("sweep %d at %.0f ms: the refined peak is pinned to the edge of its search", j + 1, centreMs), level, quality, at = bestAt)
			}
			if (fine[p] < PEAK_ABS_MIN) {
				return refuse(fmt("peak %.4f (needs %.4f) sweep %d at %.0f ms: a chirp is too weak", fine[p], PEAK_ABS_MIN, j + 1, centreMs), level, quality, at = bestAt)
			}
			peakSum += fine[p]
			positions[j] = lo + p + parabola(fine, p)
		}
		return Found(true, positions, quality, peakSum / count, level, "", snr, positions[0])
	}

	/** (ck3) How much one read of the pair round asks for, bytes: 20 ms of
	 * mono PCM16 (960 frames), or the recorder's own minimum when larger. A
	 * read never asks for the whole window: a blocking read returns only
	 * when it is full, and the train is scheduled after the first read. */
	fun readChunkBytes(minBuf: Int): Int = maxOf(RATE / 50 * 2, if (minBuf > 0) minBuf else 0)

	/** (ck4) The other phone's train, in a window where this phone's own train
	 * was found at `own`: the guard keeps the own train and its echo out of
	 * the search, and the shape rule is the far one. With no own train found
	 * there is no guard, and the strict rule stays (the round fails on the
	 * own train anyway; this is evidence only). */
	fun findOther(x: FloatArray, up: Boolean, own: Found): Found =
		if (own.ok) find(x, up, avoid = own.at, shapeRatio = OTHER_SHAPE_RATIO) else find(x, up)

	/** (ck3) Whether a train that left the speaker `playedMs` into a window of
	 * `windowMs` lies wholly inside it (the train is [TRAIN] sweeps). */
	fun trainInWindow(playedMs: Double, windowMs: Double): Boolean {
		val trainMs = (TRAIN - 1) * TRAIN_GAP_MS + DURATION_MS
		return playedMs >= 0.0 && playedMs + trainMs <= windowMs
	}

	/** (ck2) Numbers in a reason, the same on every phone: "0.014", never
	 * "0,014" (the A22's locale wrote a comma into the r7d log). */
	fun fmt(pattern: String, vararg args: Any): String = String.format(Locale.ROOT, pattern, *args)

	/** The median of `v` (a copy is sorted). */
	private fun median(v: DoubleArray): Double {
		if (v.isEmpty()) return 0.0
		val c = v.copyOf()
		c.sort()
		return if (c.size % 2 == 1) c[c.size / 2] else 0.5 * (c[c.size / 2 - 1] + c[c.size / 2])
	}

	/** The earliest hump within `lookback` before `best` that reaches
	 * [FIRST_FRACTION] of it and is at least `lobe` earlier; `best` if none. */
	private fun firstArrival(c: DoubleArray, best: Int, lookback: Int, lobe: Int): Int {
		val floor = c[best] * FIRST_FRACTION
		val from = maxOf(1, best - lookback)
		for (l in from until best - lobe) {
			if (c[l] >= floor && c[l] >= c[l - 1] && c[l] >= c[l + 1]) return l
		}
		return best
	}

	/** The vertex of the parabola through c[p-1], c[p], c[p+1], in -0.5..0.5. */
	private fun parabola(c: DoubleArray, p: Int): Double {
		if (p <= 0 || p >= c.size - 1) return 0.0
		val a = c[p - 1]
		val b = c[p]
		val d = c[p + 1]
		val den = a - 2.0 * b + d
		if (abs(den) < 1e-12) return 0.0
		return (0.5 * (a - d) / den).coerceIn(-0.5, 0.5)
	}

	/** Box average by [DECIMATION]: the average IS the anti-alias filter. */
	private fun decimate(x: FloatArray): FloatArray {
		val n = x.size / DECIMATION
		val out = FloatArray(n)
		for (i in 0 until n) {
			var s = 0f
			// (b176) sign-alternated: (-1)^n moves the 18-20 kHz sweep to 4-6 kHz and the
			// room's low band up to 18-24 kHz, where the box average then removes it
			for (j in 0 until DECIMATION) s += if (j % 2 == 0) x[i * DECIMATION + j] else -x[i * DECIMATION + j]
			out[i] = s / DECIMATION
		}
		return out
	}

	/**
	 * The normalized envelope sqrt(I^2 + Q^2) / (|window| |ref|) over lags
	 * lo..hi inclusive. The window energy is a rolling sum. A shape match in
	 * about 0..1, so one threshold holds from a hand's breadth to a room.
	 */
	private fun envelope(sig: FloatArray, refI: FloatArray, refQ: FloatArray, lo: Int, hi: Int): DoubleArray {
		val m = refI.size
		val last = minOf(hi, sig.size - m)
		if (last < lo) return DoubleArray(0)
		var refEnergy = 0.0
		for (v in refI) refEnergy += v.toDouble() * v
		val refNorm = sqrt(refEnergy)
		val out = DoubleArray(last - lo + 1)
		var energy = 0.0
		for (i in lo until lo + m) energy += sig[i].toDouble() * sig[i]
		for (lag in lo..last) {
			var di = 0.0
			var dq = 0.0
			for (i in 0 until m) {
				val v = sig[lag + i]
				di += v * refI[i]
				dq += v * refQ[i]
			}
			val den = sqrt(maxOf(energy, 0.0)) * refNorm
			out[lag - lo] = if (den <= 1e-12) 0.0 else sqrt(di * di + dq * dq) / den
			energy -= sig[lag].toDouble() * sig[lag]
			if (lag + m < sig.size) energy += sig[lag + m].toDouble() * sig[lag + m]
		}
		return out
	}
}
