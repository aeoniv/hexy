package com.ix64.hexy.voice

import android.content.Context
import android.media.AudioAttributes
import android.media.AudioFormat
import android.media.AudioManager
import android.media.AudioRecord
import android.media.AudioTimestamp
import android.media.AudioTrack
import android.media.MediaRecorder
import android.media.audiofx.AcousticEchoCanceler
import android.media.audiofx.AudioEffect
import android.media.audiofx.AutomaticGainControl
import android.media.audiofx.NoiseSuppressor
import android.os.Build
import android.util.Log
import kotlin.math.PI
import kotlin.math.cos
import kotlin.math.roundToInt
import kotlin.math.sin

/**
 * THE CHIRP CLOCK, capture half — Phase 18a. A shared clock, built out of air.
 *
 * WHY THIS LIVES IN ixvoice AND NOT IN A SIXTH AAR. Pulse.kt already made the
 * general argument (an AAR is a cost paid at every build and every release);
 * this file has a sharper one. ixvoice IS the ear and the mouth: it holds the
 * RECORD_AUDIO declaration, the microphone uses-feature, the audio lifecycle
 * and the one seam GDScript already talks to for anything acoustic. A chirp is
 * the ear and the mouth used with a stopwatch instead of a vocabulary — same
 * hardware, same permission, same pause discipline, same singleton. Splitting
 * it out would mean a second module holding a second copy of the microphone
 * permission, which is exactly the merge hazard the module manifest warns
 * about at length. It is the precision sibling of the ear, so it lives beside
 * it. RECORD_AUDIO is ALREADY declared, once, in
 * `export_presets.cfg` (port pv1; the original's was in
 * `addons/ixvoice/export_plugin.gd`) — this file adds no permission of its own.
 *
 * WHAT IT IS FOR. One phone emits a known 50 ms sweep; every phone in earshot,
 * the emitter included, records a window and timestamps its FIRST FRAME on the
 * same monotonic clock the emitter stamped its playback head with. Correlating
 * the recording against the known sweep gives each phone the arrival sample,
 * and arrival minus emission — folded pairwise across the mesh — is the clock
 * offset between two phones, good to about a millisecond. Every swarm workload
 * that needs "at the same moment" (synced speakers, mocap, TDOA, shutters)
 * stands on this number.
 *
 * THE REFERENCE IS GENERATED, NEVER SHIPPED. [reference] builds the sweep from
 * arithmetic, deterministically, so the emitter's waveform and the correlator's
 * template are the same object computed twice rather than a file that could
 * drift between a phone and a test. `scripts/net/chirp_clock.gd` builds the
 * identical array in GDScript and `tests/chirp_smoke.gd` pins the two together
 * against the constants documented in [Contract] below. THIS IS THE ONE PLACE
 * THE TWO LANGUAGES MUST AGREE, so it is the one place with a checksum.
 *
 * WHY UNPROCESSED. AGC, noise suppression and echo cancellation all rewrite the
 * waveform in ways that are excellent for speech and fatal for correlation:
 * they smear the envelope, move the energy in time, and can gate a 50 ms sweep
 * out of existence entirely. UNPROCESSED asks the platform for the raw
 * converter output. Not every phone has one — where the platform says no, the
 * fallback is VOICE_RECOGNITION (which conventionally carries the least
 * processing of the speech sources) and the degraded flag is told to the seam,
 * never swallowed.
 *
 * NOTHING HERE IS SILENT. Every road that cannot run says `chirp_fault` with
 * its own reason. A window that never arrives is a bug you can read.
 */
internal class Chirp(
	private val context: Context,
	/** Every result and every fault leaves through here. Never silent. */
	private val emit: (String, Array<Any>) -> Unit
) {

	/**
	 * THE REFERENCE CONTRACT, mirrored byte-for-byte in
	 * `scripts/net/chirp_clock.gd` and asserted in `tests/chirp_smoke.gd`.
	 *
	 *   rate      48000 Hz, mono
	 *   length    50 ms = 2400 samples
	 *   sweep     LINEAR, 18000 Hz -> 20000 Hz (b176: near-ultrasonic, above music) over the whole 50 ms
	 *   phase     phi(n) = 2*PI*(F0*t + 0.5*K*t*t),  t = n/RATE,
	 *             K = (F1 - F0)/DURATION_S
	 *   window    Hann, w(n) = 0.5*(1 - cos(2*PI*n/(N-1)))
	 *   sample    s(n) = w(n) * sin(phi(n)),  in -1..1
	 *
	 * Linear (not logarithmic) because a linear sweep's autocorrelation peak is
	 * symmetric and its sidelobes are predictable, which is what the quality
	 * ratio in chirp_clock.gd measures against. Hann because an abrupt start
	 * spreads energy across the whole band and rings the speaker; the window
	 * costs a little peak sharpness and buys a correlation that is not fighting
	 * a click. 2->6 kHz because it sits above most room rumble, below the
	 * rolloff of a phone speaker, and inside every phone microphone's honest
	 * band at 48 kHz.
	 *
	 * THE PARITY CHECKSUMS, mirrored in `scripts/net/chirp_clock.gd` and
	 * asserted in `tests/chirp_smoke.gd`:
	 *
	 *   sum of s(n)^2 over all 2400 samples   449.8125
	 *   s(600)                                 0.353784887
	 *   s(1200)                                EXACTLY 0
	 *   s(1201)                                -0.608715809
	 *   s(1800)                                0.352858901
	 *
	 * s(1200) is zero structurally, not by luck: by the midpoint the sweep has
	 * run exactly 462.5 cycles (18000*0.025 + 0.5*40000*0.025^2 = 450 + 12.5), a whole number of half cycles.
	 * It is the cheapest proof that the phase polynomial — the part easiest to
	 * get subtly wrong when it is written twice in two languages — matches. If
	 * these numbers ever disagree, the phone is transmitting one waveform and
	 * matching against another, and every offset it reports is fiction.
	 */
	companion object Contract {
		private const val TAG = "IxChirp"

		const val RATE = 48000
		const val F0 = 18000.0
		const val F1 = 20000.0
		const val DURATION_MS = 50
		/** 2400. The reference length, in samples. */
		const val REF_SAMPLES = RATE * DURATION_MS / 1000

		/** Bounds on [recordWindow], so a caller with a bug cannot hold the
		 * microphone open for a minute. */
		const val MIN_WINDOW_MS = 100
		const val MAX_WINDOW_MS = 3000

		/** How long to wait for AudioTrack's playback head to report a real
		 * timestamp before giving up and calling the emission imprecise. The
		 * head only starts reporting once frames have actually left. */
		const val TIMESTAMP_TRIES = 12
		const val TIMESTAMP_WAIT_MS = 5L

		const val NO_UNPROCESSED = "no_unprocessed_source"
		const val NO_TIMESTAMP = "no_audio_timestamp"

		/**
		 * THE THIRD FIELD LESSON, AND THE ONE THAT COST A WHOLE EVENING OF
		 * VERDICTS ABOUT ROOM NOISE. A Fold 4 ran ten complete chirps: the track
		 * constructed, the write took every sample, `chirp_sent` went out ten
		 * times with a timestamp on it, the protocol advanced through the whole
		 * round — and Android's own AudioPlayerStateMonitor logged ZERO playback
		 * events from this uid. Every window, the emitter's own included, came
		 * back as pure noise, and the round dutifully reported a number about the
		 * room. CONSTRUCTION IS NOT SOUND. A track can build, take its buffer,
		 * report a state, and still never move a single frame.
		 *
		 * So the emit road now ends with a MEASUREMENT rather than an assumption,
		 * in two stages that name themselves:
		 *   _playstate   play() returned and the track is still not PLAYING,
		 *   _head        it says PLAYING and the playback head never advanced.
		 * A head that did not move means nothing left the speaker, and a
		 * `chirp_sent` for a sweep nobody emitted is the exact lie that sent the
		 * last round looking at the room. It is a FAULT, prefixed so that
		 * `ChirpSync.is_emit_fault` reads it as fatal and ends the round at the
		 * first one, with one sentence about the speaker.
		 */
		const val PLAYED_NOTHING = "audiotrack_played_nothing"

		/** How long to give the playback head to leave zero before calling the
		 * emission silent. Polled, so a healthy track costs a millisecond and
		 * only a dead one waits out the whole budget. The sweep spends its own
		 * 50 ms here (it was already being slept away before teardown); the rave
		 * spends [HEAD_WAIT_RAVE_MS], which fits inside its silent lead-in and so
		 * delays no beat. */
		const val HEAD_WAIT_MS = DURATION_MS.toLong() + 20L
		const val HEAD_WAIT_RAVE_MS = 200L
		const val HEAD_POLL_MS = 5L

		/**
		 * THE SPEAKER'S FAULT, AND WHICH STAGE OF IT DIED — field lesson from a
		 * Galaxy Fold 4, where ten chirps in a row left no sound at all and the
		 * only word in the log was `audiotrack_uninitialised`, which named the
		 * symptom and not one thing to fix.
		 *
		 * WHAT WENT WRONG. A MODE_STATIC AudioTrack does not stream: the buffer
		 * IS the sound, and the platform expects the buffer to hold exactly the
		 * frames that will be written into it. The first build asked for
		 * `maxOf(dataBytes, getMinBufferSize(...))` — a size borrowed from the
		 * STREAMING path, where a minimum is the right question — so on any
		 * device whose mixer minimum is larger than a 50 ms sweep (4800 bytes)
		 * the track was created static with a buffer it would never fill. Some
		 * HALs tolerate that; this one refused the native track outright and
		 * handed back STATE_UNINITIALIZED, which is a constructor that failed
		 * without throwing — so nothing above it noticed except the silence.
		 *
		 * THE FIX IS THREE THINGS, and each is a stage that can be named:
		 *   _static_build   the exact-sized static track would not construct,
		 *   _static_write_  it constructed but would not take the whole buffer,
		 *   _stream_build   the MODE_STREAM fallback would not construct either,
		 *   _stream_write_  the fallback took nothing.
		 * A field log now says WHICH, so the next Samsung is one grep and not
		 * another evening.
		 *
		 * ONE FAULT, AFTER BOTH STAGES — the second field lesson, from the same
		 * Fold 4. The staged names above were first spoken as they happened, so a
		 * failed static build emitted `chirp_fault` IMMEDIATELY; GDScript's
		 * `ChirpSync.is_emit_fault` reads any `audiotrack_uninitialised*` as
		 * fatal and aborted the round — and then the MODE_STREAM fallback built,
		 * played the whole 50 ms sweep ("stop(893): called with 2400 frames
		 * delivered") and left the speaker with nobody listening for it. The
		 * phone said "my speaker won't chirp" while chirping.
		 *
		 * A STAGE THAT DID NOT KILL THE SOUND IS A DIAGNOSTIC, NOT A FAULT. The
		 * static stage now only reaches Log.w and is CARRIED FORWARD as a string;
		 * `chirp_fault` is emitted once, and only when the stream retry also
		 * dies, naming both stages
		 * (`audiotrack_uninitialised_static_build+stream_build`) so the grep that
		 * the staged names bought is not lost. A successful fallback proceeds
		 * exactly as a successful static build would — `chirp_sent` with its
		 * timestamp — with [STREAM_FALLBACK] on the non-fatal degradation
		 * channel, which `is_emit_fault` deliberately does not match.
		 */
		const val TRACK_DEAD = "audiotrack_uninitialised"

		/**
		 * SAID, NOT FATAL. The sweep left on the streaming road rather than the
		 * static one: the sound is real, the pre-play write may have been capped
		 * and finished under the head, so the timestamp is a touch less certain.
		 * Deliberately NOT prefixed `audiotrack_uninitialised` — see [TRACK_DEAD].
		 */
		const val STREAM_FALLBACK = "audiotrack_stream_fallback"

		/**
		 * THE REFERENCE, as floats in -1..1. Deterministic: same numbers on
		 * every phone, every run, and (to float tolerance) in GDScript. (ck1)
		 * Generated in one place, [ChirpMatch.sweep], the matched filter's own.
		 */
		fun reference(): FloatArray = ChirpMatch.sweep(true, false, REF_SAMPLES) // the 50 ms clock chirp, not the range train

		/** (ck1) The pair round's window, bounded so a caller with a bug
		 * cannot hold the microphone open for a minute. (ck4) 12 s, was 9: the
		 * plan now covers the room clock's whole 2.5 s bound in a 10 s window
		 * (air_round.gd WINDOW_MS, PLUGIN_WINDOW_MAX_MS). */
		const val ROUND_MIN_MS = 1000
		const val ROUND_MAX_MS = 12000
		/** A capture clock further than this from nanoTime is a bad stamp,
		 * not a crystal; the nominal rate is used and said as 0 ppm. */
		const val RATE_SANE_PPM = 2000.0

		// ---------------------------------------------------- PHASE 18b, THE RAVE

		/** The pattern's audible length. Mirrored in ChirpSync.PATTERN_MS. */
		const val PATTERN_MS = 4000
		/** Sixteen beats of 250 ms. */
		const val BEAT_MS = 250
		/** How much of each beat is tone; the rest is silence, and the silence
		 * is what makes the beat an EDGE a human ear can align two phones on.
		 * A continuous tone would be in phase or out of it and nobody could
		 * tell; a click twice a second is unmistakable. */
		const val BEAT_TONE_MS = 60
		/** Two pitches, alternating, so the pattern has a bar the ear can
		 * count rather than sixteen identical taps. */
		const val BEAT_LO_HZ = 660.0
		const val BEAT_HI_HZ = 990.0
		/** SILENT LEAD-IN, prepended to the pattern and paid for by starting
		 * the track this many milliseconds early. See [playPattern]. */
		const val PATTERN_LEAD_MS = 300

		/**
		 * THE RAVE PATTERN, generated — never a file. Same law as [reference]:
		 * both phones compute the identical samples from arithmetic, so there
		 * is nothing to move across the mesh and nothing that can go stale
		 * between a build and a phone. Sixteen 250 ms beats, each a 60 ms
		 * Hann-windowed tone alternating 660/990 Hz, then 190 ms of nothing.
		 *
		 * The Hann envelope is here for the same reason it is on the sweep: a
		 * square-edged tone burst clicks, and a click is the speaker's
		 * transient rather than the pattern's, which is precisely the thing
		 * two ears would then be comparing.
		 */
		fun pattern(): ShortArray {
			val n = RATE * PATTERN_MS / 1000
			val out = ShortArray(n)
			val beat = RATE * BEAT_MS / 1000
			val tone = RATE * BEAT_TONE_MS / 1000
			for (i in 0 until n) {
				val k = i % beat
				if (k >= tone) continue
				val hz = if ((i / beat) % 2 == 0) BEAT_LO_HZ else BEAT_HI_HZ
				val w = 0.5 * (1.0 - cos(2.0 * PI * k / (tone - 1).toDouble()))
				val s = w * sin(2.0 * PI * hz * k / RATE)
				out[i] = (s * 0.8 * 32767.0).roundToInt()
					.coerceIn(-32767, 32767).toShort()
			}
			return out
		}

		/** The same reference as PCM16, which is what the speaker eats. */
		fun referencePcm16(): ShortArray {
			val f = reference()
			val out = ShortArray(f.size)
			for (i in f.indices) {
				// 32767, not 32768: symmetric, and it cannot wrap on -1.0.
				out[i] = (f[i] * 32767.0f).roundToInt()
					.coerceIn(-32767, 32767).toShort()
			}
			return out
		}
	}

	@Volatile private var record: AudioRecord? = null
	@Volatile private var track: AudioTrack? = null
	@Volatile private var recorder: Thread? = null
	@Volatile private var cancelled = false

	/**
	 * ONE WINDOW OF SOUND, WITH THE FIRST FRAME'S TIME ON IT. Runs on its own
	 * thread — this blocks for `ms` — and answers exactly once, with either
	 * `chirp_window` or `chirp_fault`.
	 *
	 * THE TIMESTAMP IS THE POINT. A PCM buffer with no anchor on the monotonic
	 * clock is useless for sync, so the whole method is arranged around getting
	 * one: after the first read returns, [AudioRecord.getTimestamp] is asked
	 * for a (framePosition, nanoTime) pair on TIMEBASE_MONOTONIC and the time
	 * of frame 0 is back-computed from it. That pair comes from the audio HAL
	 * and accounts for the capture pipeline's own latency, which
	 * System.nanoTime at read-return does NOT — a read returns when the buffer
	 * was handed to us, tens of milliseconds after the air moved. Where the
	 * platform will not give a timestamp we still answer, with nanoTime and
	 * `precise=false`, because a degraded clock a caller can see is worth more
	 * than a refusal — the caller decides whether milliseconds still mean
	 * something.
	 */
	fun recordWindow(ms: Int) {
		val windowMs = ms.coerceIn(MIN_WINDOW_MS, MAX_WINDOW_MS)
		val t = Thread({ recordBody(windowMs) }, "ix-chirp-rec")
		// Check-and-set as one step: two callers must not both see null.
		val claimed = synchronized(this) {
			if (recorder != null) false else { cancelled = false; recorder = t; true }
		}
		if (!claimed) {
			fault("already_recording")
			return
		}
		t.start()
	}

	private fun recordBody(windowMs: Int) {
		var rec: AudioRecord? = null
		try {
			val wanted = REF_SAMPLES // never smaller than the thing we look for
			val minBuf = AudioRecord.getMinBufferSize(
				RATE, AudioFormat.CHANNEL_IN_MONO, AudioFormat.ENCODING_PCM_16BIT)
			if (minBuf <= 0) {
				fault("no_48k_mono_capture")
				return
			}
			val bufBytes = maxOf(minBuf * 2, wanted * 2)
			val source = chooseSource()
			rec = AudioRecord(source, RATE, AudioFormat.CHANNEL_IN_MONO,
				AudioFormat.ENCODING_PCM_16BIT, bufBytes)
			if (rec.state != AudioRecord.STATE_INITIALIZED) {
				fault("audiorecord_uninitialised")
				return
			}
			record = rec
			rec.startRecording()

			val totalFrames = RATE * windowMs / 1000
			val pcm = ByteArray(totalFrames * 2)
			var got = 0
			var t0 = 0L
			var precise = false
			var stamped = false
			while (got < pcm.size && !cancelled) {
				val n = rec.read(pcm, got, pcm.size - got)
				if (n <= 0) {
					fault("read_failed_$n")
					return
				}
				got += n
				if (!stamped) {
					stamped = true
					// FIRST READ BACK: the pipeline is running, so the HAL can
					// answer. framePosition is frames since startRecording, so
					// frame 0's time is nanoTime minus that many frames.
					val pair = recordTimestamp(rec)
					if (pair != null) {
						t0 = pair.first - framesToNanos(pair.second)
						precise = true
					} else {
						// DEGRADED, AND SAID SO. nanoTime here is late by the
						// capture latency and by however long this read
						// blocked; it is an anchor, not a good one.
						t0 = System.nanoTime() - framesToNanos(got / 2L)
						precise = false
						degraded(NO_TIMESTAMP)
					}
				}
			}
			if (cancelled) {
				fault("cancelled")
				return
			}
			emit("chirp_window", arrayOf(pcm, t0, precise))
		} catch (t: Throwable) {
			Log.e(TAG, "record", t)
			fault("record_failed_${t.javaClass.simpleName}")
		} finally {
			try {
				rec?.stop()
			} catch (_: Throwable) {
			}
			try {
				rec?.release()
			} catch (_: Throwable) {
			}
			record = null
			recorder = null
		}
	}

	/**
	 * THE SWEEP, OUT LOUD, WITH THE PLAYBACK HEAD'S TIME ON IT. Answers once
	 * with `chirp_sent` or `chirp_fault`. Also runs on its own thread: writing
	 * a static AudioTrack and then polling its timestamp is not work for the
	 * UI thread.
	 */
	fun emitChirp() {
		val t = Thread({ emitBody() }, "ix-chirp-emit")
		t.start()
	}

	private fun emitBody() {
		var tr: AudioTrack? = null
		try {
			val pcm = referencePcm16()
			// LOADED AND VERIFIED — static or, silently, streamed. Null only when
			// BOTH roads died, and then loadTrack has already faulted once with
			// both stages named. Nothing is emitted before this line returns.
			val loaded = loadTrack(pcm) ?: return
			tr = loaded.track
			track = tr
			// THE ROAD, IN ORDER, AND THE ORDER IS THE WHOLE POINT.
			//   static: build -> write the WHOLE buffer -> verify state -> play
			//   stream: build -> write the lead -> play -> write the remainder
			// The static half of that already happened inside loadTrack, which
			// will not hand back a static Loaded until the full write landed and
			// the state agreed. Nothing below writes a static track, and nothing
			// above played one.
			tr.play()
			if (!startedPlaying(tr)) return
			if (loaded.streamed && loaded.leftover < pcm.size) {
				// The platform capped the pre-play write; finish it while the
				// head moves. Blocking, and it cannot outrun 50 ms of sweep.
				tr.write(pcm, loaded.leftover, pcm.size - loaded.leftover)
			}

			// THE HEAD DOES NOT ANSWER UNTIL FRAMES HAVE MOVED. Poll briefly:
			// (framePosition, nanoTime) lets us back-compute when frame 0 of
			// the sweep actually left the speaker, which is the number the
			// other phones are measuring against. System.nanoTime around
			// play() would instead measure when we ASKED, which on a phone is
			// tens of milliseconds early and varies by device — precisely the
			// error this whole build exists to remove.
			var tEmit = 0L
			var precise = false
			val ts = AudioTimestamp()
			for (i in 0 until TIMESTAMP_TRIES) {
				if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N &&
					tr.getTimestamp(ts) && ts.framePosition > 0) {
					tEmit = ts.nanoTime - framesToNanos(ts.framePosition)
					precise = true
					break
				}
				Thread.sleep(TIMESTAMP_WAIT_MS)
			}
			if (!precise) {
				tEmit = System.nanoTime()
				degraded(NO_TIMESTAMP)
			}
			// THE HEAD, OR NO CLAIM AT ALL. This wait was already being spent —
			// it is the same 50 ms that let the sweep finish before teardown —
			// but it is spent BEFORE the sentence rather than after it, because
			// `chirp_sent` for a track whose head never moved is the lie that
			// costs the next round its diagnosis. See [PLAYED_NOTHING].
			if (!headMoved(tr, HEAD_WAIT_MS)) {
				fault("${PLAYED_NOTHING}_head")
				return
			}
			emit("chirp_sent", arrayOf(tEmit, precise))
		} catch (t: Throwable) {
			Log.e(TAG, "emit", t)
			fault("emit_failed_${t.javaClass.simpleName}")
		} finally {
			try {
				tr?.stop()
			} catch (_: Throwable) {
			}
			try {
				tr?.release()
			} catch (_: Throwable) {
			}
			track = null
		}
	}

	/**
	 * THE RAVE — Phase 18b. Play the generated pattern so that its FIRST
	 * AUDIBLE SAMPLE leaves this speaker `startDelayMs` from now, on the
	 * monotonic clock. Answers once on `chirp_pattern` with the instant the
	 * playback head says that sample actually left, or on `chirp_fault`.
	 *
	 * WHY THIS IS HERE AND NOT IN GDScript, which is the cheaper road and was
	 * the first one considered. Godot's AudioStreamPlayer.play() is issued from
	 * the main thread and takes effect on the next mix block, so the schedule
	 * quantizes to the FRAME period — 16.7 ms at 60 fps, and worse on any hitch
	 * — before any device latency is counted at all. That alone is bigger than
	 * the ~10 ms the rave is judged by. AudioServer.get_output_latency() is an
	 * ESTIMATE of the driver buffer, refreshed per frame, and there is no API
	 * to start a stream at a named instant. A thread that sleeps and then calls
	 * AudioTrack.play() lands inside a millisecond of its target, and the same
	 * playback-head timestamp [emitBody] already trusts for `t_emit` reports
	 * what the speaker actually did — which is the difference between a claim
	 * and a measurement.
	 *
	 * THE LEAD-IN, and the residual it does not remove. A static AudioTrack's
	 * cold start — buffer handoff, mixer wake, route setup — is tens of
	 * milliseconds and varies by device, so calling play() at the target
	 * instant would be late by an amount neither phone knows. Instead
	 * [PATTERN_LEAD_MS] of digital silence is prepended and play() is called
	 * that much EARLY: the cold start is spent inside the silence, and the
	 * first audible sample leaves one lead-in after frame 0 does. What is left
	 * is the jitter of that cold start, a few milliseconds, and it is not
	 * hidden — the achieved instant is emitted so the caller can say how far
	 * off it was. The owner's ear is the instrument; this is the number beside
	 * it.
	 */
	fun playPattern(startDelayMs: Int) {
		val t = Thread({ patternBody(startDelayMs) }, "ix-chirp-rave")
		t.start()
	}

	private fun patternBody(startDelayMs: Int) {
		var tr: AudioTrack? = null
		try {
			val target = System.nanoTime() + startDelayMs * 1_000_000L
			val lead = RATE * PATTERN_LEAD_MS / 1000
			val body = pattern()
			// Silence first, then the pattern. One buffer, written once.
			val pcm = ShortArray(lead + body.size)
			System.arraycopy(body, 0, pcm, lead, body.size)
			// SAME HARDENING AS THE SWEEP, and the same one-fault-after-both-stages
			// discipline: exact static buffer, one MODE_STREAM retry in the same
			// synchronous call, state verified after build and after write, and a
			// fault only if neither road reached the speaker. A rave that plays on
			// the fallback is a rave, and `chirp_pattern` says so.
			val loaded = loadTrack(pcm) ?: return
			tr = loaded.track
			track = tr
			// Sleep until one lead-in before the target, then start. Everything
			// above — generation, allocation, the write — happened before this
			// line, so the only thing between waking and play() is play().
			val startAt = target - PATTERN_LEAD_MS * 1_000_000L
			var wait = (startAt - System.nanoTime()) / 1_000_000L
			if (wait < 0L) {
				// The schedule was already in the past when it got here. Say so
				// rather than quietly playing a rave nobody is in step with.
				fault("rave_late_by_${-wait}ms")
				return
			}
			while (wait > 0L) {
				Thread.sleep(minOf(wait, 50L))
				if (cancelled) return
				wait = (startAt - System.nanoTime()) / 1_000_000L
			}
			// SAME ORDER AS THE SWEEP: the static buffer was written whole inside
			// loadTrack before this line; the streaming one got its lead there
			// and gets its remainder here, under a head that is already moving.
			tr.play()
			if (!startedPlaying(tr)) return
			if (loaded.streamed && loaded.leftover < pcm.size) {
				// The rest of the rave, written while the lead-in silence plays.
				tr.write(pcm, loaded.leftover, pcm.size - loaded.leftover)
			}
			// THE HEAD MUST MOVE, AND IT HAS 300 ms OF SILENCE TO DO IT IN. The
			// wait is spent inside the lead-in, so a healthy rave loses no beat
			// and a dead speaker is named instead of being announced as a rave.
			if (!headMoved(tr, HEAD_WAIT_RAVE_MS)) {
				fault("${PLAYED_NOTHING}_head")
				return
			}

			// What the head says actually happened. frame 0 plus the lead-in is
			// the instant the first BEAT left, which is the thing being judged.
			var tStart = 0L
			var precise = false
			val ts = AudioTimestamp()
			for (i in 0 until TIMESTAMP_TRIES) {
				if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N &&
					tr.getTimestamp(ts) && ts.framePosition > 0
				) {
					tStart = ts.nanoTime - framesToNanos(ts.framePosition) +
						framesToNanos(lead.toLong())
					precise = true
					break
				}
				Thread.sleep(TIMESTAMP_WAIT_MS)
			}
			if (!precise) {
				tStart = startAt + PATTERN_LEAD_MS * 1_000_000L
				degraded(NO_TIMESTAMP)
			}
			emit("chirp_pattern", arrayOf(tStart, precise))
			// Let the pattern finish before the track is torn down under it.
			var left = PATTERN_LEAD_MS.toLong() + PATTERN_MS.toLong()
			while (left > 0L && !cancelled) {
				Thread.sleep(minOf(left, 100L))
				left -= 100L
			}
		} catch (t: Throwable) {
			Log.e(TAG, "pattern", t)
			fault("pattern_failed_${t.javaClass.simpleName}")
		} finally {
			try {
				tr?.stop()
			} catch (_: Throwable) {
			}
			try {
				tr?.release()
			} catch (_: Throwable) {
			}
			track = null
		}
	}

	// ------------------------------------------------- LANE ck1, THE PAIR ROUND

	/**
	 * ONE PAIR ROUND: record one window, play this phone's train of
	 * [ChirpMatch.TRAIN] sweeps `emitAtMs` into it, and find in the same
	 * recording this phone's own train (rising when `up`) and the other
	 * phone's (the other shape). Answers exactly once, with
	 * one JSON object on `chirp_round_done`:
	 *
	 *   ok        both trains found, every stamp precise
	 *   why       "" when ok, the plain reason otherwise
	 *   self_ns   [3] monotonic ns each own sweep reached this microphone
	 *   other_ns  [3] monotonic ns each of the other phone's sweeps did
	 *   self_q / other_q, peak quality; rms, the window's level
	 *   precise   the capture stamps came from the audio HAL, not a guess
	 *   rate_ppm  the capture clock against nanoTime, from two HAL stamps
	 *   emit_ns   the playback head's own stamp of the train (-1 unknown)
	 *   source    "unprocessed" or "voice_recognition"
	 *
	 * WHY OWN ARRIVALS AND NOT THE PLAYBACK HEAD. Each phone hears its own
	 * train through its own microphone (the self-loopback), and the other
	 * phone hears the same train. Their difference holds the clock offset and
	 * the flight in air, and the speaker's output delay is gone from it: both
	 * microphones heard the same physical sound. The reverse train gives the
	 * same flight with the opposite sign, so the four arrivals cancel the
	 * flight too (scripts/logic/mesh/chirp_clock.gd, air_round). `emit_ns` is
	 * kept for the log only.
	 *
	 * WHY TWO HAL STAMPS. Frame times are the first stamp plus frames at the
	 * capture clock's MEASURED rate, read off the first and the last HAL
	 * stamp of the window. A nominal 48 kHz that is really 48 kHz plus 50 ppm
	 * would move an arrival 0.3 ms late over a 6 s window.
	 */
	fun round(windowMs: Int, emitAtMs: Int, up: Boolean, done: () -> Unit) {
		val windowFrames = RATE * windowMs.coerceIn(ROUND_MIN_MS, ROUND_MAX_MS) / 1000
		val t = Thread({
			try {
				roundBody(windowFrames, emitAtMs.coerceAtLeast(0), up)
			} finally {
				done()
			}
		}, "ix-chirp-round")
		val claimed = synchronized(this) {
			if (recorder != null) false else { cancelled = false; recorder = t; true }
		}
		if (!claimed) {
			emit("chirp_round_done", arrayOf(roundRefusal("the microphone is already recording")))
			done()
			return
		}
		t.start()
	}

	private fun roundRefusal(why: String): String =
		org.json.JSONObject().put("ok", false).put("why", why).toString()

	private fun roundBody(totalFrames: Int, emitAtMs: Int, up: Boolean) {
		var rec: AudioRecord? = null
		var player: Thread? = null
		val emitted = longArrayOf(-1L)
		val emitWhy = arrayOf("")
		val train = TrainLog()
		try {
			val minBuf = AudioRecord.getMinBufferSize(
				RATE, AudioFormat.CHANNEL_IN_MONO, AudioFormat.ENCODING_PCM_16BIT)
			if (minBuf <= 0) {
				emit("chirp_round_done", arrayOf(roundRefusal("this phone cannot record 48 kHz mono")))
				return
			}
			// (ck2) THE ROAD: the first of this round's roads that opens
			// (ChirpSource: why this order, and the step after a round that did
			// not hear its own train).
			val order = ChirpSource.order(unprocessedSupported())
			var source = -1
			for (s in ChirpSource.from(order, roundSourceAt)) {
				val r = try {
					AudioRecord(s, RATE, AudioFormat.CHANNEL_IN_MONO,
						AudioFormat.ENCODING_PCM_16BIT, maxOf(minBuf * 2, REF_SAMPLES * 2))
				} catch (t: Throwable) {
					Log.w(TAG, "round source ${ChirpSource.name(s)}", t); null
				}
				if (r != null && r.state == AudioRecord.STATE_INITIALIZED) {
					rec = r; source = s; break
				}
				try { r?.release() } catch (_: Throwable) {}
			}
			if (rec == null) {
				emit("chirp_round_done", arrayOf(roundRefusal("the microphone would not open (permission or busy)")))
				return
			}
			if (source != MediaRecorder.AudioSource.UNPROCESSED) degraded(NO_UNPROCESSED)
			effectsSaid = quietEffects(rec.audioSessionId, effects)
			Log.i(TAG, "round source=${ChirpSource.name(source)} effects=$effectsSaid")
			record = rec
			rec.startRecording()
			val pcm = ByteArray(totalFrames * 2)
			var got = 0
			var first: Pair<Long, Long>? = null
			var last: Pair<Long, Long>? = null
			var t0Guess = 0L
			val startNs = System.nanoTime()
			var firstReadNs = -1L
			// (ck3) A BLOCKING read of the whole window returned only when the
			// window was over (r8a: both phones' own train then played after their
			// windows, and self_snr sat at the noise ceiling, 4.2, at full volume).
			// The window is read in short chunks, so the train is scheduled from
			// the first chunk and plays inside it.
			val chunk = ChirpMatch.readChunkBytes(minBuf)
			while (got < pcm.size && !cancelled) {
				val n = rec.read(pcm, got, minOf(chunk, pcm.size - got))
				if (firstReadNs < 0L) firstReadNs = System.nanoTime()
				if (n <= 0) {
					emit("chirp_round_done", arrayOf(roundRefusal("the microphone stopped (read $n)")))
					return
				}
				got += n
				val stamp = recordTimestamp(rec)
				if (stamp != null) {
					if (first == null) first = stamp
					last = stamp
				}
				if (player == null) {
					// FRAME 0's TIME, then the train scheduled against it.
					t0Guess = if (stamp != null) stamp.first - framesToNanos(stamp.second)
						else System.nanoTime() - framesToNanos(got / 2L)
					val at = t0Guess + emitAtMs * 1_000_000L
					train.askNs = at
					player = Thread({ playTrainAt(at, up, emitted, emitWhy, train) }, "ix-chirp-train")
					player.start()
				}
			}
			if (cancelled) {
				emit("chirp_round_done", arrayOf(roundRefusal("cancelled")))
				return
			}
			try { rec.stop() } catch (_: Throwable) {}
			player?.join(3000)
			if (emitWhy[0] != "") {
				emit("chirp_round_done", arrayOf(roundRefusal(emitWhy[0])))
				return
			}
			// FRAME -> NANOSECOND, at the measured rate when two stamps agree.
			var precise = first != null && last != null
			var nsPerFrame = 1e9 / RATE
			var ppm = 0.0
			val f = first
			val l = last
			if (f != null && l != null && l.second - f.second > RATE / 2) {
				val measured = (l.first - f.first).toDouble() / (l.second - f.second).toDouble()
				ppm = (measured * RATE / 1e9 - 1.0) * 1e6
				if (kotlin.math.abs(ppm) <= RATE_SANE_PPM) nsPerFrame = measured else ppm = 0.0
			}
			val anchorNs = f?.first ?: t0Guess
			val anchorFrame = f?.second ?: 0L
			if (!precise) degraded(NO_TIMESTAMP)
			val x = ChirpMatch.fromPcm16(pcm, got / 2)
			val own = ChirpMatch.find(x, up)
			// (ck4) the other train away from the own one (r11c: the own train's
			// echo out-scored the Fold's real train): ChirpMatch.findOther
			val other = ChirpMatch.findOther(x, !up, own)
			fun ns(pos: Double): Long = anchorNs + Math.round((pos - anchorFrame) * nsPerFrame)
			// (ck3) THE EVIDENCE: where in the window the train was asked for and
			// where it really left (the head's stamp), how much of it the head
			// played, and where in the window each shape's best match sat.
			val frame0Ns = anchorNs - Math.round(anchorFrame * nsPerFrame)
			fun inWindowMs(tNs: Long): Double = if (tNs <= 0L) -1.0 else (tNs - frame0Ns) / 1e6
			val windowMs = got / 2 * 1000.0 / RATE
			val playedMs = inWindowMs(emitted[0])
			val outside = emitted[0] > 0L && !ChirpMatch.trainInWindow(playedMs, windowMs)
			val out = org.json.JSONObject()
			val selfNs = org.json.JSONArray()
			val otherNs = org.json.JSONArray()
			if (own.ok) for (p in own.positions) selfNs.put(ns(p))
			if (other.ok) for (p in other.positions) otherNs.put(ns(p))
			// (ck2) The media volume, read now: a quiet stream is named as the reason.
			val vol = mediaVolume()
			val volumeWhy = ChirpSource.volumeWhy(vol.first, vol.second)
			// The volume's words first: a proof line keeps 120 characters, and
			// the act a person can take must survive the cut. (ck4) Then the
			// decisive numbers, tagged own / other, then the plain words (r11c
			// cut "... (the other" before the number that said why). The head's
			// stamp (filled from ck4 on) judges a train outside its window only
			// when the own train was not heard: a heard train was inside.
			val why = when {
				!own.ok && outside -> ChirpMatch.fmt("own played at %.0f ms of a %.0f ms window: this phone's own chirp played outside its window", playedMs, windowMs)
				!own.ok -> (if (volumeWhy != "") "$volumeWhy; " else "") +
					"own " + own.why + "; this phone did not hear its own chirp"
				!other.ok -> "other " + other.why + "; the other phone's chirp was not heard"
				!precise -> "this microphone gives no audio timestamp"
				else -> ""
			}
			val nextAt = ChirpSource.next(order, source, own.ok, other.ok, own.rms < ChirpMatch.SILENCE_RMS)
			if (nextAt != order.indexOf(source)) {
				Log.i(TAG, "round on ${ChirpSource.name(source)} (own=${own.ok} other=${other.ok}): the next round starts on ${ChirpSource.name(order[nextAt])}")
			}
			roundSourceAt = nextAt
			out.put("ok", why == "").put("why", why)
				.put("self_ns", selfNs).put("other_ns", otherNs)
				.put("self_q", own.quality).put("other_q", other.quality)
				.put("self_snr", own.snr).put("other_snr", other.snr)
				.put("self_peak", own.peak).put("other_peak", other.peak)
				.put("rms", own.rms).put("precise", precise).put("rate_ppm", ppm)
				.put("emit_ns", emitted[0])
				.put("source", ChirpSource.name(source))
				.put("effects", effectsSaid)
				.put("volume", vol.first).put("volume_max", vol.second)
				.put("window_ms", windowMs).put("ask_ms", inWindowMs(train.askNs))
				.put("play_ms", inWindowMs(train.playNs)).put("emit_ms", playedMs)
				.put("first_read_ms", if (firstReadNs > 0L) (firstReadNs - startNs) / 1e6 else -1.0)
				.put("head", train.head).put("frames", train.frames).put("underruns", train.underruns)
				.put("track", train.mode).put("self_at_ms", own.at * 1000.0 / RATE).put("other_at_ms", other.at * 1000.0 / RATE)
			emit("chirp_round_done", arrayOf(out.toString()))
		} catch (t: Throwable) {
			Log.e(TAG, "round", t)
			emit("chirp_round_done", arrayOf(roundRefusal("the round failed (${t.javaClass.simpleName})")))
		} finally {
			try { rec?.stop() } catch (_: Throwable) {}
			releaseEffects(effects)
			try { rec?.release() } catch (_: Throwable) {}
			record = null
			recorder = null
		}
	}

	/** (ck3) What the train's thread saw: the instant asked, the instant play()
	 * ran, the road (static | stream), the frames the head played of how many,
	 * and the track's underruns (-1 unknown). */
	private class TrainLog {
		@Volatile var askNs = -1L
		@Volatile var playNs = -1L
		@Volatile var mode = "none"
		@Volatile var head = -1L
		@Volatile var frames = 0
		@Volatile var underruns = -1
	}

	/** (ck2) Where the next pair round's roads start (ChirpSource.next). */
	@Volatile private var roundSourceAt = 0
	/** (ck2) The effects this round switched off, held to release them. */
	private val effects = ArrayList<AudioEffect>()
	/** (ck2) What [quietEffects] said for this round ("ns=off,aec=absent,agc=off"). */
	@Volatile private var effectsSaid = ""

	/** Whether the platform says it really has an UNPROCESSED source. */
	private fun unprocessedSupported(): Boolean = try {
		val am = context.getSystemService(Context.AUDIO_SERVICE) as? AudioManager
		"true".equals(am?.getProperty(AudioManager.PROPERTY_SUPPORT_AUDIO_SOURCE_UNPROCESSED), ignoreCase = true)
	} catch (t: Throwable) {
		Log.w(TAG, "unprocessed query", t); false
	}

	/**
	 * (ck2) THE EFFECTS THIS APP CAN SEE, OFF on the record session: noise
	 * suppression, echo cancelling and gain control would each take the
	 * phone's own sweep for something to remove or level. Each is "absent"
	 * (the platform has none), "off" (created and disabled), "on" (it would not
	 * turn off) or "failed". A vendor's effects below the HAL are out of reach:
	 * that is what the road order is for.
	 */
	private fun quietEffects(session: Int, held: MutableList<AudioEffect>): String {
		fun one(tag: String, available: () -> Boolean, create: () -> AudioEffect?): String = try {
			if (!available()) "$tag=absent" else {
				val e = create()
				if (e == null) "$tag=failed" else {
					held.add(e)
					e.enabled = false
					if (e.enabled) "$tag=on" else "$tag=off"
				}
			}
		} catch (t: Throwable) {
			Log.w(TAG, "effect $tag", t); "$tag=failed"
		}
		return listOf(
			one("ns", { NoiseSuppressor.isAvailable() }, { NoiseSuppressor.create(session) }),
			one("aec", { AcousticEchoCanceler.isAvailable() }, { AcousticEchoCanceler.create(session) }),
			one("agc", { AutomaticGainControl.isAvailable() }, { AutomaticGainControl.create(session) })
		).joinToString(",")
	}

	private fun releaseEffects(held: MutableList<AudioEffect>) {
		for (e in held) try { e.release() } catch (_: Throwable) {}
		held.clear()
	}

	/** (ck2) The media stream's volume and its steps (STREAM_MUSIC, the stream
	 * USAGE_MEDIA plays on); (-1, -1) unknown. */
	private fun mediaVolume(): Pair<Int, Int> = try {
		val am = context.getSystemService(Context.AUDIO_SERVICE) as? AudioManager
		if (am == null) Pair(-1, -1)
		else Pair(am.getStreamVolume(AudioManager.STREAM_MUSIC), am.getStreamMaxVolume(AudioManager.STREAM_MUSIC))
	} catch (t: Throwable) {
		Log.w(TAG, "volume", t); Pair(-1, -1)
	}

	/** The train, out loud, at the monotonic instant `atNs`. Same speaker road
	 * and the same head check as [emitBody]: a train that did not leave the
	 * speaker is a reason, never a stamp. */
	private fun playTrainAt(atNs: Long, up: Boolean, emitted: LongArray, why: Array<String>, log: TrainLog) {
		var tr: AudioTrack? = null
		try {
			val pcm = ChirpMatch.trainPcm16(up)
			log.frames = pcm.size
			val loaded = loadTrack(pcm)
			if (loaded == null) {
				why[0] = "this phone's speaker would not play the chirp"
				return
			}
			tr = loaded.track
			var wait = (atNs - System.nanoTime()) / 1_000_000L
			while (wait > 0L && !cancelled) {
				Thread.sleep(minOf(wait, 20L))
				wait = (atNs - System.nanoTime()) / 1_000_000L
			}
			if (cancelled) return
			log.mode = if (loaded.streamed) "stream" else "static"
			log.playNs = System.nanoTime()
			tr.play()
			if (!startedPlaying(tr)) {
				why[0] = "this phone's speaker did not start"
				return
			}
			if (loaded.streamed && loaded.leftover < pcm.size) {
				tr.write(pcm, loaded.leftover, pcm.size - loaded.leftover)
			}
			if (!headMoved(tr, HEAD_WAIT_MS)) {
				why[0] = "this phone's speaker played nothing"
				return
			}
			// (ck4) THE HEAD'S STAMP, POLLED while the train plays. r11c read it
			// once, right after the head first moved, and both phones said
			// emit=-1: a track's timestamp is not ready until the HAL has
			// presented frames (getTimestamp false, or framePosition 0, for the
			// first tens of ms). The train's own 450 ms are being waited out
			// anyway, so the stamp is asked for every TIMESTAMP_WAIT_MS of them
			// until one comes; none in all that time stays -1.
			val ts = AudioTimestamp()
			val until = System.nanoTime() + (pcm.size * 1000L / RATE + 60L) * 1_000_000L
			while (System.nanoTime() < until && !cancelled) {
				if (emitted[0] < 0L && Build.VERSION.SDK_INT >= Build.VERSION_CODES.N &&
					tr.getTimestamp(ts) && ts.framePosition > 0) {
					emitted[0] = ts.nanoTime - framesToNanos(ts.framePosition)
				}
				Thread.sleep(if (emitted[0] < 0L) TIMESTAMP_WAIT_MS else maxOf(1L, minOf(20L, (until - System.nanoTime()) / 1_000_000L)))
			}
			log.head = tr.playbackHeadPosition.toLong() and 0xffffffffL
			if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) log.underruns = tr.underrunCount
		} catch (t: Throwable) {
			Log.e(TAG, "train", t)
			why[0] = "the chirp failed (${t.javaClass.simpleName})"
		} finally {
			try { tr?.stop() } catch (_: Throwable) {}
			releaseQuietly(tr)
		}
	}

	/** Everything down, now. The lifecycle's hand and the seam's. */
	fun stop() {
		cancelled = true
		try {
			record?.stop()
		} catch (_: Throwable) {
		}
		try {
			track?.pause()
			track?.flush()
		} catch (_: Throwable) {
		}
	}

	// ------------------------------------------------------------------ inside

	/**
	 * UNPROCESSED IF THE PLATFORM REALLY HAS ONE. The property is the only
	 * honest question: constructing an AudioRecord with UNPROCESSED on a phone
	 * without one silently hands back a processed stream, which is the worst of
	 * both worlds — a smeared correlation and no flag saying why.
	 */
	private fun chooseSource(): Int {
		try {
			val am = context.getSystemService(Context.AUDIO_SERVICE) as? AudioManager
			val supported = am?.getProperty(
				AudioManager.PROPERTY_SUPPORT_AUDIO_SOURCE_UNPROCESSED)
			if ("true".equals(supported, ignoreCase = true)) {
				return MediaRecorder.AudioSource.UNPROCESSED
			}
		} catch (t: Throwable) {
			Log.w(TAG, "unprocessed query", t)
		}
		// FALLBACK: VOICE_RECOGNITION. Conventionally the least-processed of
		// the speech sources — no AGC ramp, no echo canceller — where MIC and
		// VOICE_COMMUNICATION both carry the full effects chain that would
		// smear a 50 ms sweep. Said out loud, once, so a field log explains a
		// noisier peak instead of leaving it a mystery.
		degraded(NO_UNPROCESSED)
		return MediaRecorder.AudioSource.VOICE_RECOGNITION
	}

	/**
	 * ONE TRACK, LOADED AND READY TO play() — static if the device will have it,
	 * streamed if it will not, and null with a STAGED fault if neither works.
	 *
	 * `leftover` is the frame index the caller must keep writing from AFTER
	 * play(). It is 0 on the static road (the buffer is the sound) and is
	 * usually 0 on the streamed road too, because the fallback asks for a buffer
	 * big enough to hold the whole thing; it is not zero when the platform
	 * capped that ask, and then the caller finishes the write while the head is
	 * already moving, which is exactly what MODE_STREAM is for.
	 */
	private class Loaded(val track: AudioTrack, val streamed: Boolean, val leftover: Int)

	/**
	 * THE ONE ROAD TO THE SPEAKER, for both the sweep and the rave. See
	 * [TRACK_DEAD] for the two field failures this shape exists to survive:
	 * exact static buffer first, MODE_STREAM once as a fallback, the state
	 * verified after the build AND after the write — and EXACTLY ONE
	 * `chirp_fault`, emitted only if BOTH roads died, naming both stages.
	 *
	 * BOTH STAGES RUN INSIDE THIS ONE CALL, synchronously, before the caller
	 * emits anything at all. That ordering is the fix: there is no longer any
	 * window in which a fatal-looking fault can reach GDScript ahead of a
	 * success that was already on its way to the speaker.
	 */
	private fun loadTrack(pcm: ShortArray): Loaded? {
		val bytes = pcm.size * 2
		/** The static stage that died, carried — NOT spoken. Null if it lived. */
		var deadStatic: String? = null

		// STATIC, with the buffer EXACTLY the size of the data. Not a minimum:
		// a static buffer is the sound itself, and a mixer minimum is the wrong
		// question to ask about it. The whole sweep is written once before
		// play(), so the head's timestamp is not racing a streaming writer.
		//
		// THE GATE THAT KILLED THE STATIC ROAD ON EVERY DEVICE. A freshly built
		// MODE_STATIC track does NOT report STATE_INITIALIZED — it reports
		// STATE_NO_STATIC_DATA, which is the platform saying "constructed, and
		// still waiting for the buffer you promised". Asking for
		// STATE_INITIALIZED here therefore rejected every HEALTHY static track,
		// released it unwritten, and fell to MODE_STREAM on all hardware. The
		// only honest question before the write is whether the constructor
		// failed at all, which is STATE_UNINITIALIZED; STATE_INITIALIZED is the
		// question asked AFTER the write, and it is asked below.
		var tr = buildTrack(bytes, AudioTrack.MODE_STATIC)
		if (tr != null && tr.state != AudioTrack.STATE_UNINITIALIZED) {
			val wrote = try {
				tr.write(pcm, 0, pcm.size)
			} catch (t: Throwable) {
				Log.w(TAG, "static write", t); -1
			}
			// VERIFIED TWICE. A static track can construct and still fail on the
			// write, and some HALs only fall over once the buffer is handed down.
			if (wrote == pcm.size && tr.state == AudioTrack.STATE_INITIALIZED) {
				return Loaded(tr, false, 0)
			}
			// A DIAGNOSTIC, NOT A FAULT. Logged and carried; the fallback below
			// decides whether anyone ever hears about it.
			deadStatic = "static_write_$wrote"
			Log.w(TAG, "${TRACK_DEAD}_$deadStatic — trying MODE_STREAM")
			releaseQuietly(tr)
		} else {
			deadStatic = "static_build"
			Log.w(TAG, "${TRACK_DEAD}_$deadStatic — trying MODE_STREAM")
			releaseQuietly(tr)
		}

		// THE FALLBACK, TRIED ONCE AND NEVER TWICE. A retry loop on a device that
		// simply has no such track is ten seconds of nothing followed by the same
		// silence; one honest second attempt and then a named refusal is worth
		// more than a spinner.
		val min = AudioTrack.getMinBufferSize(
			RATE, AudioFormat.CHANNEL_OUT_MONO, AudioFormat.ENCODING_PCM_16BIT)
		val size = maxOf(bytes, if (min > 0) min else bytes)
		tr = buildTrack(size, AudioTrack.MODE_STREAM)
		if (tr == null || tr.state != AudioTrack.STATE_INITIALIZED) {
			fault(bothStages(deadStatic, "stream_build"))
			releaseQuietly(tr)
			return null
		}
		// A LEAD, WRITTEN BEFORE play(): a stopped stream track takes as much as
		// its buffer holds without blocking, so the head starts on real samples
		// rather than on an underrun the ear would hear as a click.
		val lead = try {
			tr.write(pcm, 0, pcm.size, AudioTrack.WRITE_NON_BLOCKING)
		} catch (t: Throwable) {
			Log.w(TAG, "stream write", t); -1
		}
		if (lead <= 0 || tr.state != AudioTrack.STATE_INITIALIZED) {
			fault(bothStages(deadStatic, "stream_write_$lead"))
			releaseQuietly(tr)
			return null
		}
		// THE SOUND IS REAL. Said on the degradation channel, once per session,
		// because the caller's timestamp is a shade less certain on this road —
		// never on the fault channel, which would abort a round that is working.
		degraded(STREAM_FALLBACK)
		return Loaded(tr, true, lead)
	}

	/**
	 * ONE FAULT STRING NAMING EVERY STAGE THAT DIED, in the order they died —
	 * `audiotrack_uninitialised_static_build+stream_build`. The static half is
	 * present only here and in a Log.w; it is never a fault on its own.
	 */
	private fun bothStages(deadStatic: String?, deadStream: String): String =
		if (deadStatic == null) "${TRACK_DEAD}_$deadStream"
		else "${TRACK_DEAD}_$deadStatic+$deadStream"

	/**
	 * DID play() ACTUALLY TAKE? Called immediately after it, on both roads. A
	 * track that construes, accepts its buffer and then refuses to leave
	 * PLAYSTATE_STOPPED is the failure mode that produced ten timestamped
	 * `chirp_sent` sentences and zero playback events in the platform's own
	 * monitor. Faults and answers false; the caller returns without a word of
	 * its own, because the word has already been said. See [PLAYED_NOTHING].
	 */
	private fun startedPlaying(tr: AudioTrack): Boolean {
		val st = tr.playState
		if (st == AudioTrack.PLAYSTATE_PLAYING) return true
		fault("${PLAYED_NOTHING}_playstate_$st")
		return false
	}

	/**
	 * DID ANY FRAME ACTUALLY LEAVE? The playback head is the only witness the
	 * platform offers that is not a promise: it counts frames the mixer has
	 * consumed, so a head still at zero after the sound should have finished
	 * means nothing was emitted, whatever the state and the write said.
	 *
	 * POLLED, NOT SLEPT. A healthy track moves its head within a millisecond or
	 * two and this returns at once; only a dead one pays the whole budget, and
	 * paying it is the point.
	 */
	private fun headMoved(tr: AudioTrack, waitMs: Long): Boolean {
		var left = waitMs
		while (left > 0L) {
			if (tr.playbackHeadPosition > 0) return true
			Thread.sleep(minOf(left, HEAD_POLL_MS))
			left -= HEAD_POLL_MS
		}
		return tr.playbackHeadPosition > 0
	}

	private fun releaseQuietly(tr: AudioTrack?) {
		try {
			tr?.release()
		} catch (_: Throwable) {
		}
	}

	private fun buildTrack(bytes: Int, mode: Int): AudioTrack? {
		val fmt = AudioFormat.Builder()
			.setEncoding(AudioFormat.ENCODING_PCM_16BIT)
			.setSampleRate(RATE)
			.setChannelMask(AudioFormat.CHANNEL_OUT_MONO)
			.build()
		val attrs = AudioAttributes.Builder()
			// USAGE_MEDIA, and the field decided it. USAGE_ASSISTANCE_SONIFICATION
			// is the semantically honest label — this is a signal, not content —
			// but it is a minor usage that some vendor routers hand to a
			// restricted output, and a sweep nobody can hear is not honest about
			// anything. CONTENT_TYPE_SONIFICATION still says what the sound IS.
			.setUsage(AudioAttributes.USAGE_MEDIA)
			.setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
			.build()
		return try {
			// Builder, never the deprecated stream-type constructor: some builds
			// answer that one with an uninitialised track and no exception.
			AudioTrack.Builder()
				.setAudioAttributes(attrs)
				.setAudioFormat(fmt)
				.setBufferSizeInBytes(bytes)
				.setTransferMode(mode)
				.build()
				// (b196) the track's own gain at its maximum; the stream volume stays the owner's
				.also { it.setVolume(AudioTrack.getMaxVolume()) }
		} catch (t: Throwable) {
			Log.e(TAG, "track mode=$mode bytes=$bytes", t)
			null
		}
	}

	/** (nanoTime, framePosition) on the monotonic clock, or null. */
	private fun recordTimestamp(rec: AudioRecord): Pair<Long, Long>? {
		if (Build.VERSION.SDK_INT < Build.VERSION_CODES.N) return null
		return try {
			val ts = AudioTimestamp()
			if (rec.getTimestamp(ts, AudioTimestamp.TIMEBASE_MONOTONIC) ==
				AudioRecord.SUCCESS) {
				Pair(ts.nanoTime, ts.framePosition)
			} else {
				null
			}
		} catch (t: Throwable) {
			Log.w(TAG, "getTimestamp", t)
			null
		}
	}

	private fun framesToNanos(frames: Long): Long =
		frames * 1_000_000_000L / RATE

	/** Said ONCE per reason per session — a degradation repeated every window
	 * is a degradation nobody reads. Same rule as Pulse's. */
	private val saidDegraded = HashSet<String>()

	private fun degraded(why: String) {
		synchronized(saidDegraded) {
			if (!saidDegraded.add(why)) return
		}
		Log.w(TAG, "degraded: $why")
		emit("chirp_fault", arrayOf(why))
	}

	private fun fault(why: String) {
		Log.w(TAG, "fault: $why")
		emit("chirp_fault", arrayOf(why))
	}
}
