package com.ix64.hexy.mnn

/**
 * The one gate for every way the plugin listens: the raw AudioCapture and
 * Android's SpeechRecognizer. Hexy listens only while it is on screen (D34).
 *
 * - [pause] marks Hexy off screen, then stops the capture and cancels the
 *   recogniser, so nothing listens after Hexy leaves the screen.
 * - [whileOnScreen] runs an opener (capture start, recogniser start) only while
 *   on screen. The check and the opener hold the same lock as [pause], so a
 *   start can never slip in after a pause: a start that began first finishes
 *   and is then closed by the pause; a start that comes later is refused.
 *
 * Pure Kotlin, no Android types, so its order is proven in a JVM unit test
 * (MicGateTest).
 */
internal class MicGate(
	private val stopCapture: () -> Unit,
	private val cancelRecognizer: () -> Unit,
) {
	private val lock = Any()

	@Volatile
	var onScreen: Boolean = true
		private set

	/** Hexy left the screen: close every listener. */
	fun pause() {
		synchronized(lock) {
			onScreen = false
			// Each closer runs even if the other throws.
			var first: Throwable? = null
			try { stopCapture() } catch (t: Throwable) { first = t }
			try { cancelRecognizer() } catch (t: Throwable) { if (first == null) first = t }
			if (first != null) throw first
		}
	}

	/** Hexy is back on screen: openers may run again. */
	fun resume() {
		synchronized(lock) { onScreen = true }
	}

	/** Runs [open] only while on screen; otherwise returns [refused] without calling it. */
	fun <T> whileOnScreen(refused: T, open: () -> T): T =
		synchronized(lock) { if (onScreen) open() else refused }
}
