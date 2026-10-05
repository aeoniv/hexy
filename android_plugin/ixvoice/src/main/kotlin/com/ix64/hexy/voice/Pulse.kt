package com.ix64.hexy.voice

import android.content.Context
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager
import android.util.Log

/**
 * THE SIX-PULSE HAPTIC CODEC — a hexagram felt through denim. Phase 13.
 *
 * WHY THIS LIVES IN ixvoice AND NOT IN A SIXTH AAR. ixvoice already owns the
 * mouth: it is the module whose whole job is "the creature makes something a
 * person can perceive without looking". A vibrator is a second mouth — same
 * lane, same lifecycle, same seam discipline — and a whole extra AAR (its own
 * gradle module, its own manifest, its own .gdap, its own export plugin, its
 * own copy step in the runbook) for one system service that needs no weights,
 * no permission dialog and no threads would be overweight by every measure this
 * repo uses. The AAR count is a cost paid at every build and every release.
 *
 * THE ENCODING, AND THE DESIGN INSIGHT. A hexagram is six lines, read bottom to
 * top, each either YANG (unbroken) or YIN (broken in the middle). The codec does
 * not represent that difference with a length or a strength a body has to
 * measure against a remembered other — it represents it with the SHAPE of the
 * line itself:
 *
 *   YANG  ───────   one long pulse, 260 ms, full amplitude
 *   YIN   ──   ──   two short ticks, 70 ms each, with a 70 ms hole between
 *
 * A BROKEN LINE FEELS BROKEN. That is the whole insight and it is why this can
 * be learned through a pocket at all: the hole in the middle of a yin line is
 * the same hole the drawn line has, and a thigh can count holes without being
 * taught a code. Amplitude is a second, redundant cue (255 vs ~180), never the
 * only one — which is exactly why the codec still works on a phone with no
 * amplitude control at all (see [degraded]).
 *
 * Lines are separated by [GAP_MS], long enough to be a boundary and short
 * enough that six of them are one gesture rather than six events. The whole
 * hexagram runs about two and a half seconds.
 */
internal class Pulse(
	private val context: Context,
	/** Every fault and every state change goes out through here. Never silent. */
	private val emit: (String, Array<Any>) -> Unit
) {

	companion object {
		private const val TAG = "IxPulse"

		/** YANG: one unbroken pulse. */
		const val YANG_MS = 260L
		/** YIN: tick, hole, tick — all three this long. */
		const val YIN_PART_MS = 70L
		/** Between two lines. A boundary, not a pause. */
		const val GAP_MS = 180L

		const val AMP_YANG = 255
		const val AMP_YIN = 180

		const val LINES = 6

		/** Bounds on [burst], so a caller with a bug cannot buzz for a minute. */
		const val MIN_TICK_MS = 20L
		const val MAX_TICK_MS = 1200L
		const val MAX_BURST = 6

		/** The one reason string for a phone with no vibrator at all. */
		const val NO_VIBRATOR = "no_vibrator"
		/** Timing-only: the shape survives, the strength does not. */
		const val NO_AMPLITUDE = "no_amplitude_control"
	}

	private val handler = Handler(Looper.getMainLooper())
	private var doneRunnable: Runnable? = null

	/** Said ONCE per session, not once per hexagram — a fault repeated six times
	 * a minute is a fault nobody reads. */
	@Volatile private var degradedSaid = false

	private val vibrator: Vibrator? by lazy {
		try {
			if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
				val mgr = context.getSystemService(Context.VIBRATOR_MANAGER_SERVICE)
					as? VibratorManager
				mgr?.defaultVibrator
			} else {
				@Suppress("DEPRECATION")
				context.getSystemService(Context.VIBRATOR_SERVICE) as? Vibrator
			}
		} catch (t: Throwable) {
			Log.e(TAG, "no vibrator service", t)
			null
		}
	}

	/** Is there anything in this phone that can be felt? */
	fun available(): Boolean = vibrator?.hasVibrator() == true

	/** Can it be felt at two strengths, or only at two lengths? */
	fun hasAmplitude(): Boolean {
		val v = vibrator ?: return false
		return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
			try {
				v.hasAmplitudeControl()
			} catch (t: Throwable) {
				Log.w(TAG, "hasAmplitudeControl", t)
				false
			}
		} else {
			false
		}
	}

	/** The whole hexagram, bottom line first. `bits` bit 0 IS line 1. */
	fun hexagram(bits: Int) {
		val timings = ArrayList<Long>(LINES * 4)
		val amps = ArrayList<Int>(LINES * 4)
		for (i in 0 until LINES) {
			// BOTTOM TO TOP, which is how a hexagram is read and therefore how
			// it must be felt: bit 0 is line 1 and line 1 is first in time.
			appendLine(timings, amps, (bits shr i) and 1 == 1)
			if (i != LINES - 1) {
				timings.add(GAP_MS)
				amps.add(0)
			}
		}
		play(timings, amps)
	}

	/** ONE LINE ALONE — the unit FIND-warmth will reuse to say "warmer" in the
	 * creature's own alphabet rather than in a beep of its own. */
	fun line(line: Int, open: Boolean) {
		if (line < 1 || line > LINES) {
			emit("pulse_degraded", arrayOf("line_out_of_range_$line"))
			return
		}
		val timings = ArrayList<Long>(3)
		val amps = ArrayList<Int>(3)
		appendLine(timings, amps, open)
		play(timings, amps)
	}

	/**
	 * PHASE 14 — THE ONE PRIMITIVE THE EYES-FREE FIND LOOP NEEDS, and it is
	 * deliberately the only method added for it. FIND's grammar is four shapes
	 * — a short tick, a long buzz, a double-knock and a triple — and all four
	 * are "n pulses of this length at this strength", so they are ONE method
	 * rather than four, and the meaning of each stays in `find_pulse.gd` where
	 * a test can read it without an APK.
	 *
	 * The off-period between pulses is the same length as the pulse, which for
	 * a 70 ms double-knock is exactly the hole in a yin line — a broken line
	 * feels broken, and the same hole means the same thing here.
	 */
	fun burst(ms: Long, amplitude: Int, times: Int) {
		val n = times.coerceIn(1, MAX_BURST)
		val d = ms.coerceIn(MIN_TICK_MS, MAX_TICK_MS)
		val a = amplitude.coerceIn(1, AMP_YANG)
		val timings = ArrayList<Long>(n * 2)
		val amps = ArrayList<Int>(n * 2)
		for (i in 0 until n) {
			if (i != 0) {
				timings.add(d)
				amps.add(0)
			}
			timings.add(d)
			amps.add(a)
		}
		play(timings, amps)
	}

	fun stop() {
		cancelDone()
		try {
			vibrator?.cancel()
		} catch (t: Throwable) {
			Log.w(TAG, "cancel", t)
		}
	}

	// ------------------------------------------------------------------ inside

	private fun appendLine(timings: MutableList<Long>, amps: MutableList<Int>,
			open: Boolean) {
		if (open) {
			timings.add(YANG_MS)
			amps.add(AMP_YANG)
			return
		}
		// A BROKEN LINE FEELS BROKEN: tick, hole, tick.
		timings.add(YIN_PART_MS); amps.add(AMP_YIN)
		timings.add(YIN_PART_MS); amps.add(0)
		timings.add(YIN_PART_MS); amps.add(AMP_YIN)
	}

	private fun play(timings: List<Long>, amps: List<Int>) {
		val v = vibrator
		if (v == null || !v.hasVibrator()) {
			// NEVER SILENT, and here the word is literal: a phone that cannot
			// buzz says so rather than looking like a codec that ran.
			Log.w(TAG, "no vibrator on this phone")
			emit("pulse_degraded", arrayOf(NO_VIBRATOR))
			return
		}
		cancelDone()
		val ts = timings.toLongArray()
		val total = ts.sum()
		try {
			if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
				val effect = if (hasAmplitude()) {
					VibrationEffect.createWaveform(ts, amps.toIntArray(), -1)
				} else {
					degraded(NO_AMPLITUDE)
					// TIMING ONLY, AND THE MESSAGE SURVIVES IT. The yin/yang
					// difference was deliberately built into the SHAPE, so a
					// motor with one strength still says the same six things —
					// it just says them all at full volume. The leading 0 is
					// the initial off-period this overload always starts with.
					VibrationEffect.createWaveform(longArrayOf(0L, *ts), -1)
				}
				v.vibrate(effect)
			} else {
				degraded(NO_AMPLITUDE)
				@Suppress("DEPRECATION")
				v.vibrate(longArrayOf(0L, *ts), -1)
			}
		} catch (t: Throwable) {
			Log.e(TAG, "vibrate", t)
			emit("pulse_degraded", arrayOf("vibrate_failed_${t.javaClass.simpleName}"))
			return
		}
		// The OS gives no completion callback for a waveform, so the clock is
		// ours: one post, cancelled by [stop] and by the lifecycle.
		val r = Runnable {
			doneRunnable = null
			emit("pulse_done", arrayOf())
		}
		doneRunnable = r
		handler.postDelayed(r, total)
	}

	private fun degraded(why: String) {
		if (degradedSaid) return
		degradedSaid = true
		Log.w(TAG, "degraded: $why")
		emit("pulse_degraded", arrayOf(why))
	}

	private fun cancelDone() {
		doneRunnable?.let { handler.removeCallbacks(it) }
		doneRunnable = null
	}
}
