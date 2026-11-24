package com.ix64.hexy.voice

import android.media.MediaRecorder

/**
 * WHICH MICROPHONE ROAD A PAIR ROUND RECORDS ON — lane ck2.
 *
 * PURE: numbers and names only (the AudioSource values are compile-time
 * constants), so the JVM unit test proves the order and the step without a
 * phone. [Chirp.roundBody] is the only caller on a device.
 *
 * WHY THIS ORDER. The sweep is 2 to 6 kHz, 50 ms, stationary in shape: the
 * kind of sound a speech noise suppressor is built to take away.
 *   UNPROCESSED        when the platform says it really has one (the only
 *                      road with no effects chain at all);
 *   MIC                the plain microphone: the HAL's default capture, and
 *                      the effects this app can see are switched off on it
 *                      ([Chirp.quietEffects]);
 *   CAMCORDER          tuned for a video's wide band of ambient sound;
 *   VOICE_RECOGNITION  last: speech-tuned. On the r7d pair (Samsung A22 and
 *                      Fold 4, no UNPROCESSED) it was the only road tried and
 *                      neither phone heard its own sweep (peak 0.014 at media
 *                      volume 15/15, 0.047 at 5/15).
 * VOICE_COMMUNICATION is never used: it carries the echo canceller, which
 * removes exactly the phone's own sound.
 *
 * THE STEP. A round that did not hear its OWN train moves the next round to
 * the next road (wrapping), so a phone whose first road crushes the sweep
 * tries another one on the next act instead of failing the same way forever.
 */
internal object ChirpSource {
	/** The roads, best first. */
	fun order(unprocessed: Boolean): IntArray =
		if (unprocessed) intArrayOf(MediaRecorder.AudioSource.UNPROCESSED, MediaRecorder.AudioSource.MIC,
			MediaRecorder.AudioSource.CAMCORDER, MediaRecorder.AudioSource.VOICE_RECOGNITION)
		else intArrayOf(MediaRecorder.AudioSource.MIC, MediaRecorder.AudioSource.CAMCORDER,
			MediaRecorder.AudioSource.VOICE_RECOGNITION)

	/** The roads to try this round: the order from `start` (wrapping). */
	fun from(order: IntArray, start: Int): IntArray {
		val n = order.size
		if (n == 0) return order
		val s = ((start % n) + n) % n
		return IntArray(n) { order[(s + it) % n] }
	}

	/** The next round's start after one on `used` (an index into `order`):
	 * one on when the own train was not heard, the same otherwise. */
	fun next(order: IntArray, used: Int, ownHeard: Boolean, otherHeard: Boolean = true, silent: Boolean = false): Int {
		val i = order.indexOf(used)
		if (i < 0) return 0
		// (b202, b197-b201 Fold: one silent window, "the microphone delivered nothing", moved it
		// to CAMCORDER; it heard its own train there (snr 33) and stayed, hearing the A22 at snr
		// ~2.5 every round. On MIC (b186, b196) it heard the A22 at 13 and 34.) A silent window
		// is the recorder's hiccup, not the road's: stay. A road that hears its own train but
		// not the other phone's goes back to the best road.
		if (silent) return i
		if (!ownHeard) return (i + 1) % order.size
		if (!otherHeard && i != 0) return 0
		return i
	}

	/** The name the proof line carries (chirp_sync ... source=<name>). */
	fun name(source: Int): String = when (source) {
		MediaRecorder.AudioSource.UNPROCESSED -> "unprocessed"
		MediaRecorder.AudioSource.MIC -> "mic"
		MediaRecorder.AudioSource.CAMCORDER -> "camcorder"
		MediaRecorder.AudioSource.VOICE_RECOGNITION -> "voice_recognition"
		else -> "source_$source"
	}

	/** The media volume under which a missing own sweep is said to be the
	 * volume's: half the stream's steps. */
	const val VOLUME_HALF = 0.5

	/** "" when the media volume is half or more (or unknown); else the words a
	 * failure carries: "the media volume is 5 of 15: turn it up to half or more". */
	fun volumeWhy(volume: Int, max: Int): String {
		if (max <= 0 || volume < 0) return ""
		if (volume.toDouble() >= VOLUME_HALF * max) return ""
		return "the media volume is $volume of $max: turn it up to half or more"
	}
}
