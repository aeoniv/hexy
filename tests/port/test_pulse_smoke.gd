extends SceneTree
## THE SIX-PULSE HAPTIC CODEC, pinned headless — Phase 13, with no vibrator
## anywhere in the room, which is the only way most of this can be asserted.
##
## What is asserted, in order:
##   1. THE ENCODING IS THE MESSAGE. A yang line is ONE long pulse; a yin line
##      is TWO short ticks with a hole between them — asserted in the Kotlin
##      source, because that is where the waveform is actually built,
##   2. bottom-to-top: bit 0 is line 1 and line 1 is felt first,
##   3. the whole hexagram is about two and a half seconds,
##   4. NOTHING IS SILENT: no motor, no amplitude control and no plugin each
##      produce a signal AND a log line, never a shrug,
##   5. a pause CANCELS a running waveform — an app that buzzes after it is
##      closed reads as haunted,
##   6. THE SEAM REFUSES LOUDLY off Android: false, a fault, and a recorded
##      intent, never a quiet true,
##   7. no sixth AAR: the codec is inside ixvoice, and the VIBRATE permission is
##      declared in exactly one place.
## Prints === ALL PASS === or fails.

const PulseSenseScript = preload("res://scripts/logic/voice/pulse_sense.gd")

const KOTLIN := "res://android_plugin/ixvoice/src/main/kotlin/com/ix64/hexy/voice/Pulse.kt"
const IXVOICE := "res://android_plugin/ixvoice/src/main/kotlin/com/ix64/hexy/voice/IxVoice.kt"

var _fails := 0
## EVERY CHECK IS COUNTED. A compile error in a depended script makes a whole
## section skip silently, and a suite that prints ALL PASS because it ran nothing
## is worse than a red one. Raise this floor when checks are added.
const MIN_CHECKS := 79
var _checks := 0


func _check(cond: bool, what: String) -> void:
	_checks += 1
	if cond:
		print("PASS ", what)
	else:
		_fails += 1
		printerr("FAIL ", what)


func _initialize() -> void:
	_the_waveform()
	_yin_is_two_ticks()
	_the_duration()
	_never_silent()
	_the_pause()
	_the_seam_refuses()
	_one_plugin()
	print("checks: ", _checks, " (floor ", MIN_CHECKS, ")")
	if _checks < MIN_CHECKS:
		_fails += 1
		printerr("FAIL only ", _checks, " checks ran; the floor is ", MIN_CHECKS)
	if _fails == 0:
		print("=== ALL PASS ===")
	quit(0 if _fails == 0 else 1)


func _kt() -> String:
	return FileAccess.get_file_as_string(KOTLIN)


# ── 1. it is a waveform, built by hand ───────────────────────────────────────
func _the_waveform() -> void:
	var kt := _kt()
	_check(kt != "", "Pulse.kt exists and is readable")
	_check(kt.find("VibrationEffect.createWaveform") != -1,
		"THE CODEC IS A WAVEFORM — createWaveform, not a canned effect")
	_check(kt.find("VibratorManager") != -1,
		"...taken from VibratorManager on the phones that have one")
	_check(kt.find("Build.VERSION_CODES.S") != -1,
		"...guarded at API 31, where VibratorManager arrived")
	_check(kt.find("VIBRATOR_SERVICE") != -1,
		"...and the deprecated Vibrator is the road below it")
	_check(kt.find("hasVibrator()") != -1, "it asks whether there is a motor at all")
	_check(kt.find("hasAmplitudeControl()") != -1,
		"...and whether that motor has more than one strength")


# ── 2. A BROKEN LINE FEELS BROKEN ────────────────────────────────────────────
## The load-bearing one. Yang is one pulse and yin is two ticks with a hole
## between them, and the hole is the whole reason a pocket can read this.
func _yin_is_two_ticks() -> void:
	var kt := _kt()
	_check(kt.find("YANG_MS = 260L") != -1, "a yang line is ONE pulse of 260 ms")
	_check(kt.find("YIN_PART_MS = 70L") != -1, "a yin tick is 70 ms")
	_check(kt.find("GAP_MS = 180L") != -1, "and the lines are 180 ms apart")
	_check(kt.find("AMP_YANG = 255") != -1, "yang is at full amplitude")
	_check(kt.find("AMP_YIN = 180") != -1, "...and yin is softer, as a SECOND cue")

	# The encoding itself, off the one function that writes it.
	var i := kt.find("private fun appendLine(")
	_check(i != -1, "the encoding lives in one named function")
	var enc := kt.substr(i, 700)
	_check(enc.find("timings.add(YANG_MS)") != -1,
		"an open line appends exactly one pulse")
	_check(enc.count("timings.add(YIN_PART_MS)") == 3,
		"A CLOSED LINE APPENDS THREE PARTS — tick, hole, tick")
	_check(enc.count("amps.add(AMP_YIN)") == 2 and enc.find("amps.add(0)") != -1,
		"...two of them are felt and the MIDDLE ONE IS THE HOLE")
	_check(enc.find("A BROKEN LINE FEELS BROKEN") != -1,
		"...and the reason is written down where the code is")

	# Bottom to top, which is how a hexagram is read.
	var h := kt.substr(kt.find("fun hexagram("), 600)
	_check(h.find("(bits shr i) and 1") != -1, "bit i is line i+1")
	_check(h.find("for (i in 0 until LINES)") != -1,
		"BOTTOM TO TOP — bit 0 is line 1 and line 1 is felt first")
	_check(h.find("timings.add(GAP_MS)") != -1, "with a gap between the lines")
	_check(h.find("i != LINES - 1") != -1, "...and none trailing after the sixth")


# ── 3. about two and a half seconds ──────────────────────────────────────────
func _the_duration() -> void:
	var all_yang := PulseSenseScript.duration_ms(0x3F)
	var all_yin := PulseSenseScript.duration_ms(0)
	_check(all_yang == 6 * 260 + 5 * 180, "six yang lines: %d ms" % all_yang)
	_check(all_yin == 6 * 210 + 5 * 180, "six yin lines: %d ms" % all_yin)
	_check(all_yin >= 2000 and all_yang <= 3000,
		"EVERY HEXAGRAM IS ABOUT TWO AND A HALF SECONDS — one gesture, not six events")
	_check(PulseSenseScript.duration_ms(1) < all_yang,
		"and a mostly-yin hexagram is shorter than a yang one")
	# The seam's numbers and the plugin's are the same numbers, or the seam lies.
	var kt := _kt()
	_check(kt.find("YANG_MS = %dL" % PulseSenseScript.YANG_MS) != -1,
		"the seam's YANG_MS matches the Kotlin's")
	_check(kt.find("YIN_PART_MS = %dL" % PulseSenseScript.YIN_PART_MS) != -1,
		"...and its YIN_PART_MS")
	_check(kt.find("GAP_MS = %dL" % PulseSenseScript.GAP_MS) != -1,
		"...and its GAP_MS")


# ── 4. never silent ──────────────────────────────────────────────────────────
func _never_silent() -> void:
	var kt := _kt()
	_check(kt.find("\"pulse_degraded\"") != -1,
		"a degraded motor EMITS A SIGNAL, it does not shrug")
	_check(kt.find("NO_AMPLITUDE = \"no_amplitude_control\"") != -1,
		"...with a word for a motor that has only one strength")
	_check(kt.find("NO_VIBRATOR = \"no_vibrator\"") != -1,
		"...and a word for a phone with no motor at all")
	var d := kt.substr(kt.find("private fun degraded("), 320)
	_check(d.find("if (degradedSaid) return") != -1,
		"...said ONCE per session, not once per hexagram")
	_check(d.find("Log.w(") != -1, "...and logged as well as signalled")
	var p := kt.substr(kt.find("private fun play("), 1800)
	_check(p.find("degraded(NO_AMPLITUDE)") != -1,
		"NO AMPLITUDE CONTROL DEGRADES TO A TIMING-ONLY WAVEFORM and says so")
	_check(p.find("longArrayOf(0L, *ts)") != -1,
		"...which is the timings alone, with the leading off-period the API wants")
	_check(kt.find("emit(\"pulse_degraded\", arrayOf(NO_VIBRATOR))") != -1,
		"...and a phone with no motor is told about, not silently ignored")
	_check(kt.find("emit(\"pulse_done\", arrayOf())") != -1,
		"and the end of a waveform is announced")
	_check(kt.find("handler.postDelayed(r, total)") != -1,
		"...on a handler, because the OS gives no completion callback")
	# And the plugin declares both signals, or nothing above ever arrives.
	var ix := FileAccess.get_file_as_string(IXVOICE)
	_check(ix.find("SignalInfo(\"pulse_done\")") != -1,
		"IxVoice DECLARES pulse_done — an undeclared signal never crosses")
	_check(ix.find("SignalInfo(\"pulse_degraded\", String::class.java)") != -1,
		"...and pulse_degraded, carrying the reason as a string")


# ── 5. a pause cancels the buzz ──────────────────────────────────────────────
## An app that keeps buzzing in a pocket after it has been closed reads as
## haunted. The waveform is cancelled and the `pulse_done` it had scheduled goes
## with it.
func _the_pause() -> void:
	var ix := FileAccess.get_file_as_string(IXVOICE)
	var pause := ix.substr(ix.find("override fun onMainPause()"), 900)
	_check(pause.find("pulse?.stop()") != -1,
		"ONMAINPAUSE CANCELS THE WAVEFORM — no buzzing after the app is gone")
	_check(pause.find("HAUNTED") != -1, "...and the reason is written beside it")
	var destroy := ix.substr(ix.find("override fun onMainDestroy()"), 400)
	_check(destroy.find("pulse?.stop()") != -1, "and so does onMainDestroy")
	var kt := _kt()
	var stop := kt.substr(kt.find("\tfun stop() {"), 300)
	_check(stop.find("cancelDone()") != -1,
		"a stop drops the scheduled pulse_done as well as the buzz")
	_check(stop.find("vibrator?.cancel()") != -1, "...and cancels the motor")
	_check(kt.find("handler.removeCallbacks(it)") != -1,
		"...by removing the callback, not by letting it fire into nothing")


# ── 6. the seam refuses loudly, and off Android that is every road ───────────
func _the_seam_refuses() -> void:
	var p: RefCounted = PulseSenseScript.new()
	_check(not p.available(), "there is no IxVoice in a headless rig")
	_check(p.backend_name() == "stub", "so the backend says `stub` and never pretends")
	_check(not p.has_motor(), "and there is no motor to claim")
	_check(not p.has_amplitude(), "...nor an amplitude to claim")

	var faults := []
	var dones := []
	p.faulted.connect(func(w): faults.append(w))
	p.pulsed_done.connect(func(): dones.append(true))

	_check(not p.pulse_hexagram(0x2A),
		"A HEXAGRAM WITH NO PLUGIN RETURNS FALSE — never a quiet true")
	_check(faults == [PulseSenseScript.NO_PLUGIN], "...and says why, exactly once")
	_check(p.intents() == ["hexagram:42"],
		"...and the intent is RECORDED, so a desktop can see the lane work")
	_check(p.pulses() == 0, "...and nothing was counted as felt")
	_check(dones.is_empty(), "...and nothing ever claimed to have finished")

	faults.clear()
	_check(not p.pulse_line(3, true), "one line alone refuses the same way")
	_check(faults == [PulseSenseScript.NO_PLUGIN], "...loudly")
	_check(p.intents()[1] == "line:3:1", "...recording which line and which kind")
	_check(not p.pulse_line(0, true), "a line below the first is refused")
	_check(not p.pulse_line(7, false), "...and one above the sixth")
	_check(p.fault().find("not one of the six") != -1, "...in plain words")

	p.pulse_stop()
	_check(p.intents().has("stop"), "and a stop is recorded too")

	# The state line is honest about every one of those.
	var st: Dictionary = p.state()
	_check(String(st["backend"]) == "stub", "the state line says `stub`")
	_check(not st["motor"] and not st["amplitude"], "...and claims no hardware")

	# The degraded signal arrives from the plugin and is carried, not swallowed.
	var q: RefCounted = PulseSenseScript.new()
	var degs := []
	q.degraded.connect(func(w): degs.append(w))
	q._on_pulse_degraded("no_amplitude_control")
	_check(degs == ["no_amplitude_control"], "a degraded motor reaches the seam's caller")
	_check(q.degraded_reason() == "no_amplitude_control", "...and is remembered for a panel")
	var r: RefCounted = PulseSenseScript.new()
	var fin := []
	r.pulsed_done.connect(func(): fin.append(true))
	r._on_pulse_done()
	_check(fin == [true], "and so does the end of a hexagram")

	# Six bits, and only six.
	_check(PulseSenseScript.ALL_LINES == 0x3F, "six lines is six bits")
	var s: RefCounted = PulseSenseScript.new()
	s.pulse_hexagram(0xFF)
	_check(s.intents() == ["hexagram:63"], "a seventh bit is dropped, not felt")

	# NO UI. P14 wires a button; this file must not know what a screen is.
	var src := FileAccess.get_file_as_string("res://scripts/logic/voice/pulse_sense.gd")
	for ui in ["Control", "Button", "draw_", "Node2D"]:
		_check(src.find(ui) == -1, "the seam knows nothing about `%s`" % ui)


# ── 7. no sixth AAR, and one permission in one place ─────────────────────────
func _one_plugin() -> void:
	_check(FileAccess.file_exists(KOTLIN),
		"the codec is INSIDE ixvoice — no sixth AAR for a vibrator")
	_check(not DirAccess.dir_exists_absolute(
		ProjectSettings.globalize_path("res://android_plugin/ixpulse")),
		"...and there is no ixpulse module at all")
	var settings := FileAccess.get_file_as_string(
		"res://android_plugin/settings.gradle.kts")
	_check(settings.find("ixpulse") == -1, "...nor one declared in settings.gradle.kts")
	_check(_kt().find("NOT IN A SIXTH AAR") != -1,
		"...and the decision is justified where the code is")

	var exp := FileAccess.get_file_as_string("res://addons/ixvoice/export_plugin.gd")
	_check(exp.count("<uses-permission android:name=\"android.permission.VIBRATE\" />") == 1,
		"VIBRATE IS DECLARED EXACTLY ONCE, in the export plugin")
	var man := FileAccess.get_file_as_string(
		"res://android_plugin/ixvoice/src/main/AndroidManifest.xml")
	_check(man.find("VIBRATE") == -1,
		"...and NOT a second time in the module manifest, where the merger would "
		+ "merge its attributes too")
	var patch := FileAccess.get_file_as_string("res://tools/patch_android_manifest.ps1")
	_check(patch.find("VIBRATE") == -1,
		"...and the template patcher is left alone: permissions belong to plugins")
	pass  # (port batch 3) check not carried: the port declares RECORD_AUDIO in export_presets.cfg, not in the ixvoice export plugin (port pv1)
