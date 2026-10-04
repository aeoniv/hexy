package com.ix64.hexy.mnn

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File
import java.util.Collections
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit

/**
 * The microphone lifecycle (D34): nothing listens after Hexy leaves the screen,
 * and nothing listens outside the session a sound skill or a shared act opened.
 * A fake capture and a fake recogniser stand for AudioCapture and
 * SpeechRecognizer; MicGate is the real class IxMnn routes both through.
 */
class MicGateTest {
	private class Mic {
		val log: MutableList<String> = Collections.synchronizedList(mutableListOf())
		@Volatile var capturing = false
		@Volatile var listening = false
		val gate = MicGate(
			stopCapture = { if (capturing) { capturing = false; log.add("capture.stop") } },
			cancelRecognizer = { if (listening) { listening = false; log.add("recognizer.cancel") } },
		)

		fun captureStart(): Boolean = gate.whileOnScreen(false) {
			capturing = true
			log.add("capture.start")
			true
		}

		fun recognizerStart(): Boolean = gate.whileOnScreen(false) {
			listening = true
			log.add("recognizer.start")
			true
		}

		/** As IxMnn's audio_capture_start: only for the open session. */
		fun captureFor(session: String): Boolean = gate.whileAuthorized(session, false) {
			capturing = true
			log.add("capture.start")
			true
		}

		/** As IxMnn's mic_start body: only for the open session. */
		fun recognizerFor(session: String): Boolean = gate.whileAuthorized(session, false) {
			listening = true
			log.add("recognizer.start")
			true
		}
	}

	// --- D34: only a session a sound skill or a shared act opened listens ---

	@Test
	fun withNoSessionNothingListens() {
		val mic = Mic()
		assertFalse("a capture started with no session open", mic.captureFor("skill-1"))
		assertFalse("a recogniser started with no session open", mic.recognizerFor("skill-1"))
		assertEquals("no_session", mic.gate.refusal("skill-1"))
		assertTrue(mic.log.isEmpty())
	}

	@Test
	fun onlyTheOpenSessionListens() {
		val mic = Mic()
		assertEquals("", mic.gate.open("skill-1", "sound_skill"))
		assertFalse("another session id opened the microphone", mic.captureFor("studio-mic-9"))
		assertFalse("another session id started the recogniser", mic.recognizerFor("studio-mic-9"))
		assertEquals("not_the_open_session", mic.gate.refusal("studio-mic-9"))
		assertTrue(mic.log.isEmpty())
		assertTrue(mic.captureFor("skill-1"))
		assertTrue(mic.recognizerFor("skill-1"))
		assertEquals(listOf("capture.start", "recognizer.start"), mic.log)
	}

	@Test
	fun onlyASoundSkillOrASharedActOpensTheSession() {
		val gate = Mic().gate
		assertEquals("unknown_holder", gate.open("s-1", "studio"))
		assertEquals("unknown_holder", gate.open("s-1", ""))
		assertEquals("bad_session_id", gate.open("", "sound_skill"))
		assertNull(gate.session)
		assertEquals("", gate.open("act-1", "shared_act"))
		assertEquals("the same holder may open its session twice", "", gate.open("act-1", "shared_act"))
		assertEquals("another_session_open", gate.open("skill-2", "sound_skill"))
		assertEquals("act-1", gate.session)
		assertEquals("shared_act", gate.holder)
	}

	@Test
	fun closingTheSessionClosesItsListenersAndRefusesLateStarts() {
		val mic = Mic()
		assertEquals("", mic.gate.open("skill-1", "sound_skill"))
		assertTrue(mic.captureFor("skill-1"))
		assertTrue(mic.recognizerFor("skill-1"))
		assertFalse("another id closed the session", mic.gate.close("other"))
		assertTrue(mic.capturing)
		assertTrue(mic.gate.close("skill-1"))
		assertFalse("the capture still runs after its session closed", mic.capturing)
		assertFalse("the recogniser still listens after its session closed", mic.listening)
		assertNull(mic.gate.session)
		assertFalse("a late start reopened the microphone", mic.captureFor("skill-1"))
		assertEquals("no_session", mic.gate.refusal("skill-1"))
	}

	@Test
	fun offScreenRefusesEvenTheOpenSession() {
		val mic = Mic()
		assertEquals("", mic.gate.open("skill-1", "sound_skill"))
		mic.gate.pause()
		assertFalse(mic.captureFor("skill-1"))
		assertEquals("off_screen", mic.gate.refusal("skill-1"))
		mic.gate.resume()
		assertTrue("the session outlives the pause; the screen gates it", mic.captureFor("skill-1"))
	}

	@Test
	fun pauseCancelsAnActiveRecognizer() {
		val mic = Mic()
		assertTrue(mic.recognizerStart())
		assertTrue(mic.listening)
		mic.gate.pause()
		assertFalse("the recogniser still listens after the pause", mic.listening)
		assertEquals(listOf("recognizer.start", "recognizer.cancel"), mic.log)
	}

	@Test
	fun pauseStopsCaptureAndCancelsRecognizerTogether() {
		val mic = Mic()
		assertTrue(mic.captureStart())
		assertTrue(mic.recognizerStart())
		mic.gate.pause()
		assertFalse(mic.capturing)
		assertFalse(mic.listening)
		assertFalse(mic.gate.onScreen)
	}

	@Test
	fun pauseClosesTheRecognizerEvenWhenStoppingCaptureThrows() {
		var cancelled = false
		val gate = MicGate(
			stopCapture = { throw IllegalStateException("stop failed") },
			cancelRecognizer = { cancelled = true },
		)
		var thrown: Throwable? = null
		try { gate.pause() } catch (t: Throwable) { thrown = t }
		assertTrue("the failure is not hidden", thrown is IllegalStateException)
		assertTrue("the recogniser is cancelled anyway", cancelled)
		assertFalse(gate.onScreen)
	}

	@Test
	fun captureStartAfterPauseIsRefused() {
		val mic = Mic()
		mic.gate.pause()
		assertFalse("a late audio_capture_start reopened the microphone", mic.captureStart())
		assertFalse(mic.capturing)
		assertTrue(mic.log.isEmpty())
	}

	@Test
	fun recognizerStartPostedBeforePauseButRunAfterIsRefused() {
		// mic_start posts its body to the UI thread; onMainPause runs on the same
		// thread first. The body asks the gate and does not start listening.
		val mic = Mic()
		val posted = mutableListOf<() -> Unit>()
		posted.add { mic.recognizerStart() }
		mic.gate.pause()
		posted.forEach { it() }
		assertFalse(mic.listening)
		assertTrue(mic.log.isEmpty())
	}

	@Test
	fun resumeOpensTheGateAgain() {
		val mic = Mic()
		mic.gate.pause()
		assertFalse(mic.captureStart())
		mic.gate.resume()
		assertTrue(mic.captureStart())
		assertTrue(mic.recognizerStart())
		assertEquals(listOf("capture.start", "recognizer.start"), mic.log)
	}

	@Test
	fun aStartInFlightWhenPauseArrivesIsClosedByThePause() {
		// The start (Godot thread) is inside the gate when the pause (UI thread)
		// comes: the pause waits for it, then closes what it opened.
		val log: MutableList<String> = Collections.synchronizedList(mutableListOf())
		val inside = CountDownLatch(1)
		val release = CountDownLatch(1)
		val capturing = java.util.concurrent.atomic.AtomicBoolean(false)
		val gate = MicGate(
			stopCapture = { if (capturing.getAndSet(false)) log.add("capture.stop") },
			cancelRecognizer = {},
		)
		val starter = Thread {
			gate.whileOnScreen(false) {
				inside.countDown()
				release.await(5, TimeUnit.SECONDS)
				capturing.set(true)
				log.add("capture.start")
				true
			}
		}
		starter.start()
		assertTrue(inside.await(5, TimeUnit.SECONDS))
		val pauser = Thread { gate.pause(); log.add("paused") }
		pauser.start()
		Thread.sleep(100)
		assertTrue("the pause ran while a start held the gate", log.isEmpty())
		release.countDown()
		starter.join(5000)
		pauser.join(5000)
		assertEquals(listOf("capture.start", "capture.stop", "paused"), log.toList())
		assertFalse(capturing.get())
	}

	@Test
	fun ixMnnRoutesEveryListenerThroughTheGate() {
		// The plugin itself is an Android GodotPlugin and cannot be built in a
		// JVM test; its source is read so the wiring the tests above prove
		// cannot be bypassed.
		val src = File("src/main/kotlin/com/ix64/hexy/mnn/IxMnn.kt").readText()
		val pause = section(src, "override fun onMainPause()")
		assertTrue("onMainPause does not pause the gate", pause.contains("micGate.pause()"))
		assertTrue("the gate does not cancel the recogniser",
			src.contains("cancelRecognizer = { micCancelNow() }"))
		assertTrue("micCancelNow does not cancel the recogniser",
			section(src, "private fun micCancelNow()").contains("recognizer?.cancel()"))
		assertTrue("the gate does not stop the capture",
			src.contains("stopCapture = { if (audioCaptureDelegate.isInitialized()) audioCapture.stop() }"))
		val start = section(src, "fun audio_capture_start(")
		assertTrue("audio_capture_start opens outside the session's gate",
			start.contains("micGate.whileAuthorized(sessionId, false)"))
		assertEquals("audio_capture_start calls audioCapture.start once, inside the gate",
			1, Regex("audioCapture\\.start\\(").findAll(start).count())
		assertTrue("audioCapture.start is called before the gate",
			start.indexOf("micGate.whileAuthorized") < start.indexOf("audioCapture.start("))
		assertTrue("audio_capture_start refuses another session quietly",
			start.contains("refuseAloud(\"audio_error\", \"audio_capture_start\", sessionId, why)"))
		val micStart = section(src, "fun mic_start(")
		assertTrue("mic_start's UI body does not ask the session's gate",
			micStart.contains("micGate.whileAuthorized(session, Unit) { micStartNow(act) }"))
		assertTrue("mic_start with no session is not refused aloud",
			micStart.contains("if (session == null)") && micStart.contains("refuseAloud(\"mic_error\""))
		assertFalse("an opener in IxMnn bypasses the session", src.contains("micGate.whileOnScreen("))
		assertTrue("mic_session_open does not open through the gate",
			section(src, "fun mic_session_open(").contains("micGate.open(sessionId, holder)"))
		assertTrue("mic_session_close does not close through the gate",
			section(src, "fun mic_session_close(").contains("micGate.close(sessionId)"))
		assertEquals("startListening is called somewhere other than micStartNow",
			1, Regex("\\.startListening\\(").findAll(src).count())
		assertTrue(section(src, "private fun micStartNow(").contains(".startListening("))
		assertTrue("onMainResume does not reopen the gate",
			section(src, "override fun onMainResume()").contains("micGate.resume()"))
		assertFalse("a second foreground flag bypasses the gate", src.contains("mainForeground"))
	}

	/** The text of one function: from its header to the next top-level member. */
	private fun section(src: String, header: String): String {
		val at = src.indexOf(header)
		assertTrue("no '$header' in IxMnn.kt", at >= 0)
		val next = Regex("\\n\\t(@UsedByGodot|override fun|fun |private fun|/\\*\\*)").find(src, at + header.length)
		return src.substring(at, next?.range?.first ?: src.length)
	}
}
