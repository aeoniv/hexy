package com.ix64.hexy.mnn

/**
 * The one gate for every way the plugin listens: the raw AudioCapture and
 * Android's SpeechRecognizer. Hexy listens only while it is on screen, and only
 * for a session a sound skill or a shared act opened (D34).
 *
 * - [pause] marks Hexy off screen, then stops the capture and cancels the
 *   recogniser, so nothing listens after Hexy leaves the screen.
 * - [open] opens THE listening session for one holder in [HOLDERS]; [close]
 *   ends it and closes whatever listened on it. One session at a time.
 * - [whileAuthorized] runs an opener (capture start, recogniser start) only
 *   while on screen AND for the open session's id; any other id is refused
 *   ([refusal] says why, so the caller can say it aloud). The check and the
 *   opener hold the same lock as [pause] and [close], so a start can never
 *   slip in after either: a start that began first finishes and is then
 *   closed; a start that comes later is refused.
 *
 * Pure Kotlin, no Android types, so its order is proven in a JVM unit test
 * (MicGateTest).
 */
internal class MicGate(
	private val stopCapture: () -> Unit,
	private val cancelRecognizer: () -> Unit,
) {
	companion object {
		/** The holders that may open the microphone (D34). */
		val HOLDERS = setOf("sound_skill", "shared_act")
		private val SAFE_ID = Regex("^[A-Za-z0-9._:-]{1,160}$")
	}

	private val lock = Any()

	@Volatile
	var onScreen: Boolean = true
		private set

	/** The open session's id, or null: nothing may listen. */
	@Volatile
	var session: String? = null
		private set

	/** Who opened [session]: one of [HOLDERS], or null. */
	@Volatile
	var holder: String? = null
		private set

	/** Hexy left the screen: close every listener. */
	fun pause() {
		synchronized(lock) {
			onScreen = false
			closeListeners()
		}
	}

	/** Hexy is back on screen: openers may run again. */
	fun resume() {
		synchronized(lock) { onScreen = true }
	}

	/**
	 * A sound skill or a shared act opens the listening session. "" when it is
	 * open (or was already, for the same id and holder); else why not:
	 * "unknown_holder", "bad_session_id" or "another_session_open".
	 */
	fun open(sessionId: String, by: String): String = synchronized(lock) {
		when {
			by !in HOLDERS -> "unknown_holder"
			!SAFE_ID.matches(sessionId) -> "bad_session_id"
			session == sessionId && holder == by -> ""
			session != null -> "another_session_open"
			else -> {
				session = sessionId
				holder = by
				""
			}
		}
	}

	/** The holder is done: the session ends and its listeners close. False for another id. */
	fun close(sessionId: String): Boolean = synchronized(lock) {
		if (session == null || session != sessionId) return@synchronized false
		session = null
		holder = null
		closeListeners()
		true
	}

	/** Runs [open] only while on screen; otherwise returns [refused] without calling it. */
	fun <T> whileOnScreen(refused: T, open: () -> T): T =
		synchronized(lock) { if (onScreen) open() else refused }

	/**
	 * Runs [open] only while on screen and for the open session's id; otherwise
	 * returns [refused] without calling it.
	 */
	fun <T> whileAuthorized(sessionId: String, refused: T, open: () -> T): T =
		synchronized(lock) { if (refusalLocked(sessionId).isEmpty()) open() else refused }

	/** Why [whileAuthorized] would refuse `sessionId` now: "" when it would not. */
	fun refusal(sessionId: String): String = synchronized(lock) { refusalLocked(sessionId) }

	private fun refusalLocked(sessionId: String): String = when {
		!onScreen -> "off_screen"
		session == null -> "no_session"
		session != sessionId -> "not_the_open_session"
		else -> ""
	}

	/** Under the lock. Each closer runs even if the other throws. */
	private fun closeListeners() {
		var first: Throwable? = null
		try { stopCapture() } catch (t: Throwable) { first = t }
		try { cancelRecognizer() } catch (t: Throwable) { if (first == null) first = t }
		if (first != null) throw first
	}
}
