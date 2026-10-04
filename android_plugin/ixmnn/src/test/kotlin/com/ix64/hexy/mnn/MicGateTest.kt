package com.ix64.hexy.mnn

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File
import java.util.Collections
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit

/**
 * The microphone lifecycle (D34): nothing listens after Hexy leaves the screen.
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
		assertTrue("audio_capture_start opens outside the gate",
			start.contains("micGate.whileOnScreen(false)"))
		assertEquals("audio_capture_start calls audioCapture.start once, inside the gate",
			1, Regex("audioCapture\\.start\\(").findAll(start).count())
		assertTrue("audioCapture.start is called before the gate",
			start.indexOf("micGate.whileOnScreen") < start.indexOf("audioCapture.start("))
		assertTrue("mic_start's UI body does not ask the gate",
			section(src, "fun mic_start(").contains("micGate.whileOnScreen(Unit) { micStartNow(act) }"))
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
