package com.ix64.hexy.voice

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.os.Bundle
import android.speech.RecognitionListener
import android.speech.RecognizerIntent
import android.speech.SpeechRecognizer
import android.speech.tts.TextToSpeech
import android.speech.tts.UtteranceProgressListener
import android.util.Log
import androidx.core.content.ContextCompat
import org.godotengine.godot.Godot
import org.godotengine.godot.plugin.GodotPlugin
import org.godotengine.godot.plugin.SignalInfo
import org.godotengine.godot.plugin.UsedByGodot
import java.util.Locale

/**
 * THE VERSION THIS AAR ANSWERS TO. Bump the number with ANY change to the seam
 * this plugin presents to GDScript — a new @UsedByGodot method, a changed
 * signature, a new or renamed signal — and bump the matching `NEEDS` in every
 * GDScript seam that binds it (`scripts/seam.gd` lists them).
 *
 * WHY IT EXISTS. The AARs are gitignored build output staged by
 * `./gradlew exportAllAars`. A forgotten stage ships an OLD plugin under a NEW
 * script, and the failure is silent: the call lands on a method that is not
 * there, or worse, on one that still is and means something else. The handshake
 * turns that into one loud line at attach and a degrade to the mock.
 *
 * `./gradlew exportAllAars` copies this string into addons/ixvoice/bin/VERSION,
 * which IS tracked — so what was staged is readable in a diff.
 */
const val PLUGIN_VERSION = "ixvoice/4"

/**
 * VOICE, Phase 7 — the ear and the mouth, and nothing between them but words.
 *
 * Host for `scripts/voice/voice_sense.gd`, which is the only caller. ASR is
 * Android's own [SpeechRecognizer]; TTS is Android's own [TextToSpeech]. Zero
 * weights ship with this plugin: the OS already carries an offline English pack
 * on both target phones, and shipping a second recognizer would be a second
 * runtime to keep alive for a capability the platform gives away.
 *
 * WHAT CROSSES THIS BOUNDARY, EXHAUSTIVELY: `heard_partial(text)`,
 * `heard(text)`, `listen_ended(reason)`, `spoke_done()`, `voice_error(why)`,
 * and a JSON state string. STRINGS, all of them. There is no method here that
 * takes or returns a buffer, a sample, a file handle or an amplitude, so "raw
 * audio never leaves the device" is not a policy this file follows but the
 * entire public surface it has — the same four-floats discipline ixbody keeps
 * for a camera. Nothing here writes a file and nothing here holds a network
 * permission to leak one with.
 *
 * OFFLINE FIRST, AND ONLINE ONLY ONCE THE PACK HAS ALREADY FAILED. On
 * API >= 31 the on-device recognizer is used when
 * [SpeechRecognizer.isOnDeviceRecognitionAvailable] says there is one; below
 * that, EXTRA_PREFER_OFFLINE is set on the intent. If neither road is open the
 * ear DOES NOT OPEN and `voice_error("no_offline_asr")` is emitted instead.
 *
 * THE ONE EXCEPTION, AND IT IS A BREAK IN A RULED LAW. Until 2026-08-24 this
 * paragraph read "NO ONLINE FALLBACK, EVER", and the ROADMAP ruled it in by
 * name. The A22 field run broke it: the en-US Soda pack was absent, every
 * listen died with error 13, the retry kept EXTRA_PREFER_OFFLINE and Samsung
 * routed it back into the same missing pack, and MDD gates the download on
 * idle+charging — so the honest offline answer was "no voice for a day or
 * more". The retry road now drops the extra, which means ONE utterance, AFTER
 * an error 13, goes to the platform recognizer with the network allowed.
 *
 * It is narrow (never the first attempt), it is loud (`road=online` in logcat
 * and `road` on the state line, so the workshop can show it), and it is one
 * `if` in [beginListen] to revert. **A person was told this app would never do
 * this. The owner is the one who gets to rule it in or out.**
 *
 * CONSENT: this plugin has no consent state of its own, deliberately — same
 * reasoning as ixbody. It listens when told and stops when told, and the only
 * caller that tells it is gated on a toggle a person pressed and a thumb held.
 * RECORD_AUDIO is requested at the FIRST [start_listen] and never at load.
 *
 * (port pv1) NEVER ASKED HERE. The port's one requester is the shell's Allow
 * all (scripts/integration/actions.gd, tests/integration/
 * test_single_requester.gd), whose one OS request covers every declared
 * dangerous permission; this plugin only CHECKS the microphone's grant, as
 * IxMnn and IxLoc do. [start_listen] with no grant does not open the ear and
 * says so as `voice_error("mic permission denied")`, the word the original
 * spoke for a refused dialog. The answer to the shell's request still reaches
 * [onMainRequestPermissionsResult] below, unchanged.
 */
class IxVoice(godot: Godot) : GodotPlugin(godot) {

	private companion object {
		const val TAG = "IxVoice"
		/** Ruled in the ROADMAP: voice language is English. */
		const val LANG = "en-US"
		/** The honest word for "this phone cannot do it without a server". */
		const val NO_OFFLINE = "no_offline_asr"
		const val NO_TTS = "no_tts_voice"
		const val UTTERANCE = "ixvoice"

		/**
		 * PHASE 9.6. `ERROR_LANGUAGE_UNAVAILABLE` (13) and
		 * `ERROR_LANGUAGE_NOT_SUPPORTED` (12) were added in API 33; written as
		 * literals so this file still compiles and still recognises them on a
		 * lower compileSdk, which is exactly the phone that reports them.
		 *
		 * WHAT THE OPERATOR SAW ON THE A22: `isOnDeviceRecognitionAvailable`
		 * answered true, the on-device recognizer was created, and every single
		 * listen died in milliseconds with 13 — because the RECOGNIZER is
		 * installed and the en-US MODEL is not. The two are different things and
		 * the platform's only honest report of the difference is this error.
		 */
		const val ERROR_LANGUAGE_UNAVAILABLE = 13
		const val ERROR_LANGUAGE_NOT_SUPPORTED = 12

		/** The distinct fault the seam turns into one plain sentence. */
		const val PACK_MISSING = "asr_pack_missing"

		/** PHASE 18c. The ear stood down so the chirp clock could measure. One
		 * word, used as both the close reason and the refusal, so a log line
		 * and a spoken refusal name the same state. */
		const val PARKED = "ear_parked_for_chirp"

		/** Builds of the engine per session: the first, and ONE retry. */
		const val TTS_TRIES = 2

		/** How long a line said before the mouth woke is still worth saying.
		 * An engine binds in under a second when it binds at all, so this is
		 * generous; past it the answer belongs to a question the person has
		 * given up on. */
		const val SPEAK_HOLD_MS = 8000L
	}

	override fun getPluginName() = "IxVoice"

	/**
	 * THE HANDSHAKE. Asked once by the GDScript seam at attach, compared with
	 * its own `NEEDS`, and a mismatch degrades that seam to its mock rather
	 * than letting a stale AAR answer new questions. See [PLUGIN_VERSION].
	 */
	@UsedByGodot
	fun plugin_version(): String = PLUGIN_VERSION

	/**
	 * String parameters use `String::class.java`, which IS the object type —
	 * the `javaObjectType` trap ixbody documents at length only bites on
	 * primitives (Double/Int/Boolean). Kept in the same shape all the same so
	 * the next signal added here is added correctly.
	 */
	override fun getPluginSignals(): Set<SignalInfo> = setOf(
		SignalInfo("heard_partial", String::class.java),
		SignalInfo("heard", String::class.java),
		SignalInfo("listen_ended", String::class.java),
		SignalInfo("spoke_done"),
		SignalInfo("voice_error", String::class.java),
		// THE MOUTH WOKE UP (or died trying). TextToSpeech's init is
		// ASYNCHRONOUS: every `state()` read taken before OnInitListener lands
		// says `tts_ready:false`, and the boot line the operator greps
		// (`tts=n`) was sampled in exactly that window and never taken again.
		// A poll cannot fix a fact that arrives as an event, so the event is
		// now carried across the boundary and the seam re-logs on it.
		SignalInfo("tts_changed", Boolean::class.javaObjectType),
		// PHASE 13 — THE SECOND MOUTH. See [Pulse] for why the haptic codec is
		// in this module and not in a sixth AAR.
		SignalInfo("pulse_done"),
		SignalInfo("pulse_degraded", String::class.java),
		// PHASE 18a — THE CHIRP CLOCK. One window of raw PCM with the monotonic
		// time of its FIRST FRAME on it, and the monotonic time a sweep left
		// the speaker. `precise` says whether the audio HAL gave a real
		// timestamp or whether this is a nanoTime guess; a caller that cannot
		// see that difference would report a millisecond it does not have.
		// Primitives across this boundary MUST be the boxed types (the
		// javaObjectType trap ixbody documents); ByteArray is already an
		// object, exactly as ixbody's `preview_frame` passes it.
		SignalInfo("chirp_window", ByteArray::class.java,
			Long::class.javaObjectType, Boolean::class.javaObjectType),
		SignalInfo("chirp_sent", Long::class.javaObjectType,
			Boolean::class.javaObjectType),
		// PHASE 18b — THE RAVE. The instant the pattern's first audible sample
		// actually left this speaker, as the playback head reports it, so a
		// phone can say how far off its schedule landed instead of claiming it
		// was on time.
		SignalInfo("chirp_pattern", Long::class.javaObjectType,
			Boolean::class.javaObjectType),
		SignalInfo("chirp_fault", String::class.java),
		// (ck1) THE PAIR ROUND. One JSON object per [chirp_round] call, on `chirp_round_done`: both
		// trains' arrival instants on the monotonic clock, or the plain reason
		// none could be given. See Chirp.round.
		SignalInfo("chirp_round_done", String::class.java))

	/** Built lazily: an activity is needed, and nothing here touches the motor
	 * until something asks for a pulse. */
	private var pulse: Pulse? = null

	private fun ensurePulse(): Pulse? {
		val act = activity ?: return null
		var p = pulse
		if (p == null) {
			p = Pulse(act) { name, args -> emitSignal(name, *args) }
			pulse = p
		}
		return p
	}

	/** Built lazily beside [pulse], and for the same reason: an activity is
	 * needed, and nothing here opens a microphone until something asks. */
	private var chirp: Chirp? = null

	private fun ensureChirp(): Chirp? {
		val act = activity ?: return null
		var c = chirp
		if (c == null) {
			c = Chirp(act) { name, args -> emitSignal(name, *args) }
			chirp = c
		}
		return c
	}

	private var recognizer: SpeechRecognizer? = null
	private var tts: TextToSpeech? = null
	@Volatile private var ttsReady = false
	/** How many engines have been built this session. Bounded by [TTS_TRIES]. */
	@Volatile private var ttsAttempts = 0
	/** Both builds are spent and the phone has no english voice. While this is
	 * up, `speak()` refuses LOUDLY (a `voice_error`) instead of buffering into
	 * a mouth that is never going to open. */
	@Volatile private var ttsDead = false
	/** ONE line said before the engine finished waking, and its stamp. A queue
	 * would speak a stale answer into a quiet room a minute later; a single
	 * slot with a freshness window says the sentence the person is still
	 * waiting for and drops the one they have stopped waiting for. */
	private var pendingSpeak = ""
	private var pendingSpeakMs = 0L
	@Volatile private var listening = false
	@Volatile private var speaking = false
	/** A start_listen() waiting on the permission dialog. */
	@Volatile private var pendingListen = false
	/** Whether the last final result already went out for this session. */
	private var gotFinal = false

	/**
	 * PHASE 9.6, THE HONESTY FLAG. Set the moment the on-device recognizer
	 * answers with error 13, cleared the moment ANY listen comes back with
	 * words. While it is up, `state()` reports `offline_asr_available:false`
	 * however loudly the platform's own query says otherwise — the platform is
	 * describing an installed recognizer and this flag is describing what
	 * happened when we used it, and only one of those two is evidence.
	 */
	@Volatile private var packMissing = false
	/** Which recognizer is built right now, so a switch of road rebuilds it. */
	@Volatile private var onDeviceRecognizer = false
	/** One retry per utterance, and no more. See [retryStandard]. */
	@Volatile private var retried = false
	/** One busy-rebuild per utterance. ERROR_RECOGNIZER_BUSY means the service
	 * side is wedged on a session we no longer want; destroying and rebuilding
	 * the recognizer once is the documented way out, and doing it silently is
	 * what turns "works sometimes" back into "works". */
	@Volatile private var busyRetried = false
	/** The model download has been asked for; asking again every listen would
	 * be a notification storm for a download the OS is already running. */
	@Volatile private var downloadAsked = false
	/** PHASE 18c. The recognizer has been destroyed so another lane can have the
	 * microphone, and no listen may start until [ear_resume]. See [ear_park]. */
	@Volatile private var earParked = false

	// ------------------------------------------------------------- Godot API

	@UsedByGodot
	fun available(): Boolean = activity != null

	@UsedByGodot
	fun has_mic_permission(): Boolean {
		val act = activity ?: return false
		return ContextCompat.checkSelfPermission(act, Manifest.permission.RECORD_AUDIO) ==
			PackageManager.PERMISSION_GRANTED
	}

	/**
	 * Is there a recognizer on this phone that works with the radio off?
	 *
	 * Below API 31 there is no way to ask, so the answer is "maybe" and the
	 * honest thing is to try with EXTRA_PREFER_OFFLINE and report the error the
	 * OS gives back. Above it, the question has a real answer and it is the
	 * gate on the whole feature.
	 */
	@UsedByGodot
	fun offline_asr_available(): Boolean {
		val act = activity ?: return false
		if (!SpeechRecognizer.isRecognitionAvailable(act)) return false
		if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
			return SpeechRecognizer.isOnDeviceRecognitionAvailable(act)
		}
		return true
	}

	/**
	 * The whole plugin as one line of JSON. A Dictionary would cross the JNI
	 * bridge too, but a JSON string has one shape on every Godot version and is
	 * parsed by the seam in a line — and the seam is the only reader.
	 */
	@UsedByGodot
	fun state(): String {
		// WARM THE MOUTH HERE. The seam refuses to call speak() until this
		// line says tts_ready, and speak() was the only place the engine was
		// built — so nothing ever spoke. Building a TextToSpeech needs no
		// permission and says nothing; asking the state is the right moment.
		if (tts == null) activity?.runOnUiThread { buildTts() }
		// PHASE 9.6: `offline_asr` is what we KNOW, not what we were told. After
		// an error 13 it reads false until a listen actually comes back with
		// words. `asr_fallback` is the second half of that honesty: the pack is
		// missing AND there is still a recognizer on this phone that answers
		// with EXTRA_PREFER_OFFLINE set, so the seam may open an ear rather than
		// refusing the person outright for a download it already triggered.
		// `road` is on this line so the WORKSHOP can say which one answered.
		// An online fallback that a person could not see would be the worst
		// version of this change; the panel is where it becomes visible.
		return ("{\"offline_asr_available\":%s,\"asr_fallback\":%s,\"road\":\"%s\"," +
			"\"tts_ready\":%s,\"listening\":%s,\"speaking\":%s,\"lang\":\"%s\"}")
			.format(offline_asr_available() && !packMissing, asr_fallback(),
				roadName(), ttsReady, listening, speaking, LANG)
	}

	/**
	 * Is there a road left when the on-device pack is missing? The STANDARD
	 * recognizer — and, since the A22 field run of 2026-08-24, WITHOUT
	 * EXTRA_PREFER_OFFLINE, because with the extra on, Samsung routed the retry
	 * back into the very Soda pack that was missing and it died with 13 again.
	 *
	 * SO THIS IS AN ONLINE FALLBACK, and it is the only one in the file. It is
	 * reached only after an error 13 has already killed the utterance once, it
	 * says `road=online` in logcat and on the state line every time it is used,
	 * and it is one `if` in [beginListen] to revert. See the class header.
	 */
	@UsedByGodot
	fun asr_fallback(): Boolean {
		val act = activity ?: return false
		return packMissing && SpeechRecognizer.isRecognitionAvailable(act)
	}

	/**
	 * OPENS THE EAR. Returns nothing: whether it opened is said by the signals,
	 * because on the permission road the answer arrives minutes later.
	 *
	 * The permission is requested here rather than at load for exactly the
	 * reason ixbody requests the camera here: asking for a microphone before a
	 * person has asked to speak is the behaviour the consent toggle exists to
	 * prevent. (port pv1: only checked here; the shell's Allow all asks.)
	 */
	@UsedByGodot
	fun start_listen() {
		val act = activity ?: return
		// THE EAR IS PARKED because the chirp clock has the microphone. Opening
		// a recognizer here would take the capture back mid-window and give the
		// measurement the OS's silence — the exact fault Phase 18c fixes. It is
		// refused, and loudly: the seam speaks this like any other voice error.
		if (earParked) {
			Log.w(TAG, "listen refused — ear parked for the chirp clock")
			emitSignal("voice_error", PARKED)
			return
		}
		// A NEW HOLD SUPERSEDES A CLOSING EAR (owner, 2026-08-26: "works
		// sometimes"). After a release, `listening` stays true until the
		// recognizer delivers its result — a window of a second or more on
		// Samsung — and a press landing inside it used to be swallowed here
		// while the seam above believed the ear had opened. The press is the
		// newer intent: the stale session is cancelled and a fresh one starts.
		if (listening) {
			act.runOnUiThread {
				try {
					recognizer?.cancel()
				} catch (t: Throwable) {
					Log.w(TAG, "cancel before re-listen", t)
				}
				listening = false
				beginListen()
			}
			return
		}
		if (!has_mic_permission()) {
			// (port pv1) No request here: the shell's Allow all is the one
			// requester. The ear stays shut and says why.
			Log.i(TAG, "RECORD_AUDIO not granted; the ear stays shut")
			emitSignal("voice_error", "mic permission denied")
			return
		}
		if (!offline_asr_available() && !asr_fallback()) {
			// THE LAW. No on-device recognizer means no recognition at all —
			// never a quiet hop onto the network.
			Log.w(TAG, "no on-device recognizer — refusing to listen")
			emitSignal("voice_error", NO_OFFLINE)
			return
		}
		retried = false
		busyRetried = false
		act.runOnUiThread { beginListen() }
	}

	/** Closes the ear. The final result, if the OS has one, still arrives. */
	@UsedByGodot
	fun stop_listen() {
		pendingListen = false
		if (!listening) return
		activity?.runOnUiThread {
			try {
				// stopListening, not cancel: the person finished a sentence and
				// the words they already said are theirs to get back. cancel()
				// is for the consent withdrawal road, and that road goes
				// through the seam turning VOICE off, which calls this and then
				// throws the answer away on its own side.
				recognizer?.stopListening()
			} catch (t: Throwable) {
				Log.w(TAG, "stopListening", t)
			}
		}
	}

	/**
	 * PARK THE EAR — Phase 18c, and the field measured the reason.
	 *
	 * The Fold 4's chirp self test recorded 24000 samples at an rms of 0.0017:
	 * an AudioRecord that opened, returned frames on time, and delivered
	 * near-silence, while the speaker's own playback head confirmed the sweep
	 * left. Android 10+ gives a speech-recognition service priority on capture
	 * and hands every other client SILENCED frames — zeros, with no error on
	 * them. Hexy's own recognizer was the service holding it.
	 *
	 * DESTROYED, NOT STOPPED, and that is the whole point of this method
	 * existing beside [stop_listen]. `stopListening()` ends an utterance;
	 * Samsung's implementation keeps the bound service and its audio session
	 * alive across it, which is exactly the state that produced 0.0017. The
	 * recognizer object is cancelled, destroyed and dropped, and
	 * [ensureRecognizer] builds a fresh one when the ear next opens.
	 *
	 * ASYNCHRONOUS AND HONEST ABOUT IT. The teardown must happen on the UI
	 * thread; [ear_parked] answers a volatile flag set there when it is really
	 * done, and the caller (chirp_sense.gd) polls it for a bounded 300 ms and
	 * REFUSES ALOUD on timeout rather than opening a window into a live session.
	 */
	@UsedByGodot
	fun ear_park() {
		val act = activity ?: run { earParked = true; return }
		earParked = false
		pendingListen = false
		act.runOnUiThread {
			try {
				recognizer?.cancel()
			} catch (t: Throwable) {
				Log.w(TAG, "cancel on park", t)
			}
			try {
				recognizer?.destroy()
			} catch (t: Throwable) {
				Log.w(TAG, "destroy on park", t)
			}
			recognizer = null
			listening = false
			earParked = true
			Log.i(TAG, "ear parked — recognizer destroyed, capture released")
			// NEVER SILENT. An ear that was open closed for a reason, and the
			// seam above puts that reason on the glass like every other one.
			emitSignal("listen_ended", PARKED)
		}
	}

	/** Is the recognizer really gone? The bounded wait's one question. */
	@UsedByGodot
	fun ear_parked(): Boolean = earParked

	/** The chirp is finished; the ear may arm again. */
	@UsedByGodot
	fun ear_resume() {
		earParked = false
		Log.i(TAG, "ear resumed")
	}

	/** Says one line, in English, out loud. */
	@UsedByGodot
	fun speak(text: String) {
		val act = activity ?: return
		if (text.isBlank()) return
		act.runOnUiThread {
			if (!buildTts()) return@runOnUiThread
			if (!ttsReady) {
				// THE ENGINE IS STILL WARMING, AND THE LINE IS NOT DROPPED.
				// It used to be: the first thing this app ever says lands in
				// the same second as the first `state()` read that BUILDS the
				// engine, so the very first answer of a session was thrown away
				// for being early. It is held in one slot instead and said the
				// moment init lands — unless both builds are already spent, in
				// which case there is no mouth to hold it for and the refusal
				// goes up at once so the seam can put it on the transcript.
				if (ttsDead) {
					emitSignal("voice_error", NO_TTS)
				} else {
					pendingSpeak = text
					pendingSpeakMs = android.os.SystemClock.uptimeMillis()
					emitSignal("voice_error", "tts_not_ready")
				}
				return@runOnUiThread
			}
			say(text)
		}
	}

	/** The loudspeaker itself. Called with the engine known ready, on the UI
	 * thread, from [speak] and from the flush in [setTtsReady]. */
	private fun say(text: String) {
		speaking = true
		val r = tts?.speak(text, TextToSpeech.QUEUE_FLUSH, null, UTTERANCE)
		if (r != TextToSpeech.SUCCESS) {
			speaking = false
			emitSignal("voice_error", NO_TTS)
		}
	}

	/** A tap on Hexy lands here. Stops mid-word, which is the point. */
	@UsedByGodot
	fun stop_speak() {
		if (!speaking) return
		activity?.runOnUiThread {
			tts?.stop()
			if (speaking) {
				speaking = false
				emitSignal("spoke_done")
			}
		}
	}

	@UsedByGodot
	fun is_listening(): Boolean = listening

	@UsedByGodot
	fun is_speaking(): Boolean = speaking

	override fun onMainRequestPermissionsResult(
		requestCode: Int, permissions: Array<out String>?, grantResults: IntArray?
	) {
		if (permissions == null || grantResults == null) return
		for (i in permissions.indices) {
			if (permissions[i] != Manifest.permission.RECORD_AUDIO) continue
			if (grantResults.getOrNull(i) == PackageManager.PERMISSION_GRANTED) {
				// The thumb that asked for this is long gone: a dialog takes
				// seconds and a hold takes half of one. So the grant does NOT
				// open the ear — it only reports that the next hold will work.
				// An ear that opened itself after a dialog would be a mic
				// nobody was holding, which is the one thing this lane may
				// never do.
				pendingListen = false
				emitSignal("listen_ended", "permission_granted")
			} else {
				pendingListen = false
				emitSignal("voice_error", "mic permission denied")
			}
		}
	}

	// ------------------------------------------------------------- the pulse
	// PHASE 13, THE SIX-PULSE HAPTIC CODEC. Six vibrations, bottom line first,
	// a broken line felt as two ticks with a hole in it. The whole encoding and
	// the reasoning for its home live in Pulse.kt.

	/** Is there a motor in this phone at all? */
	@UsedByGodot
	fun pulse_available(): Boolean = ensurePulse()?.available() ?: false

	/** Two strengths, or only two lengths? The seam shows it on the panel. */
	@UsedByGodot
	fun pulse_has_amplitude(): Boolean = ensurePulse()?.hasAmplitude() ?: false

	/**
	 * THE WHOLE HEXAGRAM. `lines` is a 6-bit int, bit 0 = line 1 = the BOTTOM
	 * line and the first one felt.
	 */
	@UsedByGodot
	fun pulse_hexagram(lines: Int) {
		val act = activity ?: return
		act.runOnUiThread { ensurePulse()?.hexagram(lines) }
	}

	/** One line alone, 1..6 from the bottom. FIND-warmth reuses this. */
	@UsedByGodot
	fun pulse_line(line: Int, open: Boolean) {
		val act = activity ?: return
		act.runOnUiThread { ensurePulse()?.line(line, open) }
	}

	/**
	 * PHASE 14 — `times` pulses of `ms` at `amplitude`, with a hole of `ms`
	 * between them. The one primitive the eyes-free FIND grammar is built from;
	 * what each burst MEANS lives in scripts/brain/find_pulse.gd.
	 */
	@UsedByGodot
	fun pulse_tick(ms: Int, amplitude: Int, times: Int) {
		val act = activity ?: return
		act.runOnUiThread { ensurePulse()?.burst(ms.toLong(), amplitude, times) }
	}

	/** Cancels whatever is being felt, and the `pulse_done` that was coming. */
	@UsedByGodot
	fun pulse_stop() {
		val act = activity ?: return
		act.runOnUiThread { pulse?.stop() }
	}

	// PHASE 18a, THE CHIRP CLOCK. A known sweep, out loud and back in, with the
	// monotonic clock on both ends. The DSP that turns those two numbers into a
	// clock offset lives in scripts/net/chirp_clock.gd, where a test can read
	// it without an APK; this side is only the instrument. See Chirp.kt for why
	// it is in this module and for the reference-waveform contract.

	/**
	 * ONE WINDOW OF RAW PCM16 at 48 kHz mono, answered on `chirp_window` with
	 * the monotonic nanosecond time of its FIRST FRAME. `ms` is clamped to
	 * 100..3000. Runs on its own thread inside [Chirp]; the runOnUiThread hop
	 * is only to reach the activity safely, exactly as the pulse roads do.
	 */
	@UsedByGodot
	fun chirp_record_window(ms: Int) {
		val act = activity ?: return
		act.runOnUiThread { ensureChirp()?.recordWindow(ms) }
	}

	/**
	 * THE SWEEP, OUT LOUD. 2->6 kHz over 50 ms, Hann-windowed, generated from
	 * arithmetic so every phone emits the same waveform the correlator looks
	 * for. Answers on `chirp_sent` with the playback head's own timestamp.
	 */
	@UsedByGodot
	fun chirp_emit() {
		val act = activity ?: return
		act.runOnUiThread { ensureChirp()?.emitChirp() }
	}

	/**
	 * THE RAVE — Phase 18b. Play the generated 4 s beat pattern so its first
	 * audible sample leaves this speaker `start_delay_ms` from now, on the
	 * monotonic clock the chirps calibrated. Answers on `chirp_pattern` with
	 * the instant the playback head says it really left. See Chirp.playPattern
	 * for why the schedule is kept here rather than in a Godot AudioStreamPlayer.
	 */
	@UsedByGodot
	fun chirp_play_pattern(start_delay_ms: Int) {
		val act = activity ?: return
		act.runOnUiThread { ensureChirp()?.playPattern(start_delay_ms) }
	}

	/**
	 * THE CLOCK EVERY CHIRP TIME IS ON, READ DIRECTLY — Phase 18f, and it is the
	 * fix for a field bug that was precise in every digit and wrong in every one.
	 *
	 * Every instant this module reports — a window's first frame, `t_emit`, the
	 * rave's achieved start — comes from `System.nanoTime()`, which on Android is
	 * CLOCK_MONOTONIC and counts from BOOT. Godot's `Time.get_ticks_usec()` is
	 * the same CLOCK_MONOTONIC minus the instant the ENGINE started, so the two
	 * differ by however long the phone had been up when the app launched: 42
	 * hours on one field handset and 7.7 minutes on the other.
	 *
	 * The chirp clock measured a pairwise offset of 152,434,355.8 ms — a real
	 * acoustic number, jitter 0.3 ms, off ten real sweeps — out of two nanoTime
	 * arrivals and
	 * then scheduled a rave with two ticks-based instants, so each phone's own
	 * app-start delta leaked into the schedule and the cue landed a day and a
	 * half away. The offsets were right, the sound was right, and the party was
	 * on the wrong clock. This method is how GDScript reaches the base the
	 * measurements are actually in; `scripts/voice/chirp_sense.gd` reads it ONCE
	 * and keeps the constant difference.
	 */
	@UsedByGodot
	fun chirp_now_nanos(): Long = System.nanoTime()

	/**
	 * (ck1) ONE PAIR ROUND: record `window_ms`, play this phone's quiet train
	 * of three sweeps `emit_at_ms` into the window (rising when `up`, the
	 * smaller Hexy id; falling otherwise), find both trains in the recording,
	 * and answer once on `chirp_round_done`. The ear is parked first, exactly as
	 * [ear_park] does it (a live recognizer hands every other capture zeros),
	 * and let go again when the round has answered.
	 */
	@UsedByGodot
	fun chirp_round(window_ms: Int, emit_at_ms: Int, up: Boolean) {
		val act = activity ?: run {
			emitSignal("chirp_round_done", "{\"ok\":false,\"why\":\"no activity\"}")
			return
		}
		act.runOnUiThread {
			pendingListen = false
			try {
				recognizer?.cancel()
			} catch (t: Throwable) {
				Log.w(TAG, "cancel on round", t)
			}
			try {
				recognizer?.destroy()
			} catch (t: Throwable) {
				Log.w(TAG, "destroy on round", t)
			}
			if (recognizer != null || listening) emitSignal("listen_ended", PARKED)
			recognizer = null
			listening = false
			earParked = true
			val c = ensureChirp()
			if (c == null) {
				earParked = false
				emitSignal("chirp_round_done", "{\"ok\":false,\"why\":\"no activity\"}")
				return@runOnUiThread
			}
			c.round(window_ms, emit_at_ms, up) {
				earParked = false
				Log.i(TAG, "ear resumed after the pair round")
			}
		}
	}

	/** Microphone and speaker down, now. */
	@UsedByGodot
	fun chirp_stop() {
		val act = activity ?: return
		act.runOnUiThread { chirp?.stop() }
	}

	override fun onMainPause() {
		if (listening) stop_listen()
		if (speaking) stop_speak()
		// A POCKET THAT KEEPS BUZZING AFTER THE APP IS GONE READS AS HAUNTED.
		// The argument for letting a waveform finish is that two seconds is
		// short and the person asked for it; the argument against, which wins,
		// is that a buzz with no window behind it belongs to nothing the person
		// can see, stop, or explain. It is cancelled, and the `pulse_done` that
		// was scheduled for it is cancelled with it.
		pulse?.stop()
		// A MICROPHONE THAT KEEPS RECORDING AFTER THE APP IS GONE IS WORSE THAN
		// HAUNTED — it is a listening device. The window in flight is dropped
		// and the speaker with it.
		chirp?.stop()
	}

	override fun onMainDestroy() {
		pulse?.stop()
		chirp?.stop()
		activity?.runOnUiThread {
			try {
				recognizer?.destroy()
			} catch (_: Throwable) {
			}
			recognizer = null
			tts?.shutdown()
			tts = null
		}
	}

	// ------------------------------------------------------------------- ASR

	/**
	 * Build (or rebuild) the recognizer for the road we are on. ON-DEVICE while
	 * the platform says there is a local model and nothing has proved otherwise;
	 * STANDARD once [packMissing] is up, which is the Phase 9.6 fallback and is
	 * still pinned to a local answer by EXTRA_PREFER_OFFLINE on the intent.
	 *
	 * The recognizer is CACHED between listens, so the kind it was built as has
	 * to be remembered: a recognizer built on-device and reused after error 13
	 * would fail with 13 forever.
	 */
	private fun ensureRecognizer(act: android.content.Context) {
		val wantOnDevice = !packMissing &&
			Build.VERSION.SDK_INT >= Build.VERSION_CODES.S &&
			SpeechRecognizer.isOnDeviceRecognitionAvailable(act)
		if (recognizer != null && onDeviceRecognizer == wantOnDevice) return
		try {
			recognizer?.destroy()
		} catch (_: Throwable) {
		}
		recognizer = if (wantOnDevice && Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
			SpeechRecognizer.createOnDeviceSpeechRecognizer(act)
		} else {
			SpeechRecognizer.createSpeechRecognizer(act)
		}
		onDeviceRecognizer = wantOnDevice
		recognizer?.setRecognitionListener(listener)
		Log.i(TAG, "recognizer: ${if (wantOnDevice) "on-device" else "standard"}")
	}

	/**
	 * THE PACK IS NOT THERE. Ask the OS to fetch it (API 33+, and once per app
	 * run — the download is the OS's job from here and asking twice only makes
	 * two notifications), then retry THIS utterance on the standard recognizer
	 * so the person gets an answer today rather than after a reboot.
	 */
	private fun onPackMissing() {
		val act = activity ?: return
		packMissing = true
		if (!downloadAsked && Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
			downloadAsked = true
			try {
				val dl = Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH).apply {
					putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL,
						RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
					putExtra(RecognizerIntent.EXTRA_LANGUAGE, LANG)
				}
				// The on-device recognizer is the only object that owns a model
				// to download, so the download is asked of a fresh one rather
				// than of whatever road we are about to retry on.
				val od = SpeechRecognizer.createOnDeviceSpeechRecognizer(act)
				try {
					od.triggerModelDownload(dl)
					Log.i(TAG, "asked the OS for the $LANG model")
				} finally {
					// AND THEN IT IS DESTROYED, in a `finally` so the throwing
					// road cleans up too. A SpeechRecognizer is a bound service
					// connection, not a value: one built and dropped leaks the
					// binding for the life of the process and logs
					// "ServiceConnection leaked" out of the Activity that owns
					// it. This one exists for exactly one call — the download is
					// the OS's job from the moment it is asked, and nothing here
					// ever listens to this object — so it is let go on the next
					// line rather than kept for a retry that runs on the
					// standard recognizer anyway.
					try {
						od.destroy()
					} catch (t: Throwable) {
						Log.w(TAG, "download recognizer destroy", t)
					}
				}
			} catch (t: Throwable) {
				Log.w(TAG, "triggerModelDownload", t)
			}
		}
		if (retried || !asr_fallback()) {
			// BOTH ROADS ARE SHUT. Now, and only now, the person is told —
			// telling them on the way INTO a retry that is about to work would
			// be an apology for something that did not happen.
			emitSignal("voice_error", PACK_MISSING)
			return
		}
		retried = true
		Log.i(TAG, "retrying on the standard recognizer")
		beginListen()
	}

	/**
	 * ARE WE ON THE RETRY ROAD? True only after an error 13 has already killed
	 * this utterance once and we are going round again on the standard
	 * recognizer. It is the ONE condition under which prefer-offline is
	 * dropped, so it is written as its own function rather than inlined: the
	 * whole of the exception to law 4 is this expression.
	 */
	private fun onlineRoad(): Boolean = retried && packMissing

	/** `online` or `offline`, for logcat and for the state line. */
	private fun roadName(): String = if (onlineRoad()) "online" else "offline"

	@UsedByGodot
	fun road(): String = roadName()

	private fun beginListen() {
		val act = activity ?: return
		try {
			ensureRecognizer(act)
			val intent = Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH).apply {
				putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL,
					RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
				putExtra(RecognizerIntent.EXTRA_LANGUAGE, LANG)
				putExtra(RecognizerIntent.EXTRA_LANGUAGE_PREFERENCE, LANG)
				putExtra(RecognizerIntent.EXTRA_ONLY_RETURN_LANGUAGE_PREFERENCE, true)
				putExtra(RecognizerIntent.EXTRA_PARTIAL_RESULTS, true)
				putExtra(RecognizerIntent.EXTRA_MAX_RESULTS, 1)
				// THE FIRST ROAD IS ALWAYS OFFLINE. Belt to the on-device
				// recognizer's braces; on API < 31 this is the ONLY thing
				// standing between a held thumb and a network request, which is
				// why the gate above refuses outright when the OS will not say
				// it has a local pack.
				//
				// THE RETRY ROAD DROPS IT, AND THAT IS AN ONLINE FALLBACK.
				// Field result from the A22 (2026-08-24): the retry kept
				// prefer-offline and Samsung routed it straight back into the
				// same missing Soda pack, so it died with error 13 a second
				// time; and MDD gates the pack download on idle+charging, so
				// "try again in a minute" was really "try again tomorrow".
				// Dropping the extra HERE, on the second road only, is what
				// makes a held thumb answer today.
				//
				// THIS IS A DELIBERATE BREAK IN LAW 4 ("NO ONLINE FALLBACK,
				// EVER") AND IT IS THE ONLY ONE. It is narrow (the retry after
				// an error 13, never the first attempt), it is loud (`road=`
				// in logcat and `road` on the state line), and it is one line
				// to revert. The ROADMAP ruled law 4 in by name, so the owner
				// is the one who gets to rule this in or out - see the note
				// there. Until then a phone with no english pack sends that
				// one utterance to Google's recognizer, which is exactly the
				// promise this app told people it would never make.
				if (!onlineRoad()) {
					putExtra(RecognizerIntent.EXTRA_PREFER_OFFLINE, true)
				}
			}
			gotFinal = false
			listening = true
			recognizer?.startListening(intent)
			Log.i(TAG, "ear open (road=${roadName()})")
		} catch (t: Throwable) {
			listening = false
			Log.e(TAG, "startListening", t)
			emitSignal("voice_error", "asr unavailable: ${t.javaClass.simpleName}")
		}
	}

	private val listener = object : RecognitionListener {
		override fun onReadyForSpeech(params: Bundle?) {}
		override fun onBeginningOfSpeech() {}

		/**
		 * DELIBERATELY EMPTY. The RMS of the microphone is a stream off the
		 * live mic, and a live stream of anything measured from audio is
		 * exactly what this boundary exists not to have — a rim that pulsed
		 * with the person's volume would be pretty and would be a signal
		 * carrying their speech envelope into the app layer.
		 */
		override fun onRmsChanged(rmsdB: Float) {}

		/** Also deliberately empty, and for a stronger reason: this callback
		 * hands over the raw audio buffer. It is never read. */
		override fun onBufferReceived(buffer: ByteArray?) {}

		override fun onEndOfSpeech() {}

		override fun onError(error: Int) {
			listening = false
			// PHASE 9.6, AND IT IS THE FIRST BRANCH because it is the one that
			// was killing every utterance on the A22. The language pack is
			// missing: fetch it, and retry this same utterance on the standard
			// recognizer rather than handing the person a dead ear.
			if (error == ERROR_LANGUAGE_UNAVAILABLE ||
					error == ERROR_LANGUAGE_NOT_SUPPORTED) {
				Log.w(TAG, "ear closed: language pack missing (error $error)")
				onPackMissing()
				return
			}
			// A BUSY RECOGNIZER IS REBUILT, ONCE. The service is wedged on a
			// session nobody wants any more; destroy, rebuild, and retry this
			// same utterance rather than handing the person a dead press.
			if (error == SpeechRecognizer.ERROR_RECOGNIZER_BUSY && !busyRetried) {
				busyRetried = true
				Log.w(TAG, "recognizer busy — rebuilding and retrying")
				activity?.runOnUiThread {
					try {
						recognizer?.destroy()
					} catch (t: Throwable) {
						Log.w(TAG, "destroy on busy", t)
					}
					recognizer = null
					beginListen()
				}
				return
			}
			val why = when (error) {
				SpeechRecognizer.ERROR_NO_MATCH -> "no_match"
				SpeechRecognizer.ERROR_SPEECH_TIMEOUT -> "no_speech"
				SpeechRecognizer.ERROR_AUDIO -> "audio_error"
				SpeechRecognizer.ERROR_CLIENT -> "client_error"
				SpeechRecognizer.ERROR_INSUFFICIENT_PERMISSIONS -> "no_permission"
				SpeechRecognizer.ERROR_RECOGNIZER_BUSY -> "busy"
				SpeechRecognizer.ERROR_NETWORK,
				SpeechRecognizer.ERROR_NETWORK_TIMEOUT,
				SpeechRecognizer.ERROR_SERVER,
				SpeechRecognizer.ERROR_SERVER_DISCONNECTED -> NO_OFFLINE
				else -> "error_$error"
			}
			// A network error from a recognizer we asked to stay local is not a
			// transient to retry — it is the phone telling us there is no
			// offline pack. It is reported as such and nothing is tried again.
			Log.i(TAG, "ear closed: $why")
			emitSignal("listen_ended", why)
		}

		override fun onPartialResults(partial: Bundle?) {
			val text = first(partial) ?: return
			if (text.isBlank()) return
			emitSignal("heard_partial", text)
		}

		override fun onResults(results: Bundle?) {
			listening = false
			val text = first(results)
			if (text.isNullOrBlank()) {
				emitSignal("listen_ended", "no_match")
				return
			}
			gotFinal = true
			// A LISTEN SUCCEEDED, so whatever we concluded about the pack from
			// an earlier error 13 is out of date: the download landed, or the
			// standard road works. The honesty flag comes down here and only
			// here.
			// WHICH ROAD ANSWERED, said plainly, because after this phase there
			// are two of them and only one keeps the offline promise. `road=`
			// is what the operator greps for on the phone.
			Log.i(TAG, "heard: road=${roadName()} recognizer=" +
				(if (onDeviceRecognizer) "on-device" else "standard"))
			if (packMissing) {
				packMissing = false
				Log.i(TAG, "pack flag cleared - a listen finally worked")
			}
			emitSignal("heard", text)
			emitSignal("listen_ended", "ok")
		}

		override fun onEvent(eventType: Int, params: Bundle?) {}

		private fun first(b: Bundle?): String? =
			b?.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION)?.firstOrNull()
	}

	// ------------------------------------------------------------------- TTS

	/**
	 * THE READINESS IS AN EVENT, NOT A POLL. Every writer of [ttsReady] goes
	 * through here, so there is no road on which the flag changes and nobody is
	 * told; the seam re-logs its boot line on the signal and a line held by a
	 * mouth that was still waking is said on the same edge.
	 */
	private fun setTtsReady(ready: Boolean) {
		val changed = ttsReady != ready
		ttsReady = ready
		if (changed) {
			Log.i(TAG, "tts ready=$ready (build $ttsAttempts)")
			emitSignal("tts_changed", ready)
		}
		if (!ready) return
		val held = pendingSpeak
		val at = pendingSpeakMs
		pendingSpeak = ""
		if (held.isBlank()) return
		if (android.os.SystemClock.uptimeMillis() - at > SPEAK_HOLD_MS) {
			Log.i(TAG, "held line was stale — not saying it")
			return
		}
		activity?.runOnUiThread { say(held) }
	}

	/**
	 * THE MOUTH WOULD NOT OPEN. One retry with a fresh engine, and if that one
	 * fails too the fault goes up as [NO_TTS] — which the seam turns into a
	 * transcript line, because a broken loudspeaker cannot apologise for itself
	 * and a turn that says nothing anywhere is the one thing ruled out.
	 */
	private fun ttsFailed(why: String) {
		Log.w(TAG, "tts build $ttsAttempts failed: $why")
		setTtsReady(false)
		if (ttsAttempts < TTS_TRIES) {
			activity?.runOnUiThread {
				try {
					tts?.shutdown()
				} catch (t: Throwable) {
					Log.w(TAG, "shutdown before retry", t)
				}
				tts = null
				buildTts()
			}
			return
		}
		ttsDead = true
		emitSignal("voice_error", NO_TTS)
	}

	private fun buildTts(): Boolean {
		val act = activity ?: return false
		if (tts != null) return true
		if (ttsAttempts >= TTS_TRIES) return false
		ttsAttempts += 1
		tts = TextToSpeech(act) { status ->
			if (status != TextToSpeech.SUCCESS) {
				ttsFailed("init=$status")
				return@TextToSpeech
			}
			var r = tts?.setLanguage(Locale.US) ?: TextToSpeech.LANG_NOT_SUPPORTED
			if (r == TextToSpeech.LANG_MISSING_DATA ||
					r == TextToSpeech.LANG_NOT_SUPPORTED) {
				// THE DEFAULT LOCALE IS THE SECOND ROAD. A phone whose engine
				// carries no en-US voice may still carry en-GB, or the owner's
				// own language — a Hexy with an accent is a Hexy that speaks,
				// and silence is the only outcome ruled out.
				Log.w(TAG, "no $LANG voice ($r) — trying the engine's default")
				r = tts?.setLanguage(Locale.getDefault())
					?: TextToSpeech.LANG_NOT_SUPPORTED
			}
			val ok = r != TextToSpeech.LANG_MISSING_DATA &&
				r != TextToSpeech.LANG_NOT_SUPPORTED
			if (ok) {
				setTtsReady(true)
			} else {
				ttsFailed("lang=$r")
			}
		}
		tts?.setOnUtteranceProgressListener(object : UtteranceProgressListener() {
			override fun onStart(utteranceId: String?) {
				speaking = true
			}

			override fun onDone(utteranceId: String?) {
				speaking = false
				emitSignal("spoke_done")
			}

			@Deprecated("required by the base class")
			override fun onError(utteranceId: String?) {
				speaking = false
				emitSignal("voice_error", NO_TTS)
				emitSignal("spoke_done")
			}

			/**
			 * THE THIRD WAY AN UTTERANCE ENDS, AND IT WAS THE MISSING ONE.
			 *
			 * FIELD LOG, A22, 09-07: `tts ready=true (build 1)` — the engine
			 * was awake the whole time — and still `the mouth never reported
			 * done after 11740 ms`, every twelve seconds, 543 times in eight
			 * minutes. [say] asks TextToSpeech with QUEUE_FLUSH, and an
			 * utterance that is FLUSHED by the next one does not get [onDone]
			 * and does not get [onError]: Android calls `onStop` for it, and
			 * this listener did not override `onStop`. So every interrupted
			 * line fell off the end of the world silently, `speaking` stayed
			 * true forever, and the seam's watchdog was the only thing that
			 * ever closed the mouth.
			 *
			 * An utterance that stopped is an utterance that is over. It is
			 * reported like any other ending, so the mouth closes on the
			 * engine's own word rather than on a twelve-second timer — which
			 * is also what releases the chirp lane's hold and what lets the
			 * FSM leave `speaking`.
			 */
			override fun onStop(utteranceId: String?, interrupted: Boolean) {
				speaking = false
				emitSignal("spoke_done")
			}
		})
		return true
	}
}
