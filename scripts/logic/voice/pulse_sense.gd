class_name PulseSense
extends RefCounted
## THE SIX-PULSE HAPTIC CODEC, seam half — Phase 13.
##
## A hexagram is six lines read bottom to top. This says all six through the
## phone's vibrator, in about two and a half seconds, so the creature's state
## can be FELT through a pocket with the screen dark and the phone never taken
## out. It is the P13 wear-test instrument: the question it exists to answer is
## whether a body can learn six pulses through denim.
##
## THE ENCODING, and the whole design insight in one line: A BROKEN LINE FEELS
## BROKEN.
##   YANG (open, bit=1)   one long pulse, ~260 ms, full strength
##   YIN  (closed, bit=0) two short ticks, ~70 ms, with a ~70 ms hole between
## The difference is a SHAPE, not a strength — which is why the codec survives
## intact on a phone with no amplitude control, and why a thigh can read it
## without being taught a code first.
##
## THE PLUGIN IS IxVoice, not a sixth AAR of its own. ixvoice already owns the
## mouth and the pulse is a second mouth; `android_plugin/.../Pulse.kt` carries
## the full argument. Off Android there is no motor, so this seam RECORDS
## intents and refuses LOUDLY: every road that cannot buzz emits `faulted` and
## returns false, exactly as voice_sense.gd does. Nothing here is ever silent.
##
## NO UI. P14 wires a button to it; this file knows nothing about a screen.

## A hexagram finished being felt. From the plugin's own clock.
signal pulsed_done
## The motor is there but poorer than the codec wants (no amplitude control), or
## there is no motor at all. Said ONCE per reason, never per pulse.
signal degraded(why: String)
## Something refused. The plugin's own words, or this seam's for a desktop.
signal faulted(why: String)

## THE HANDSHAKE IS NO LONGER SPELLED HERE. `scripts/seam.gd` is still what
## runs it; the adapter below is what calls it, with the NEEDS on the next line.
const SINGLETON := "IxVoice"
## THE SAME ONE DOOR voice_sense.gd opens. Refactor R5.
const VoiceAdapterScript = preload("res://scripts/logic/senses/adapters/voice_adapter.gd")
## THE AAR THIS SCRIPT WAS WRITTEN AGAINST. Compared with the plugin's own
## `plugin_version()` at attach; see `scripts/seam.gd` for why a mismatch is
## worth a loud line and a degrade rather than a shrug.
const NEEDS := "ixvoice/4"

## Six lines, and the bit for line 1 is bit 0 — the BOTTOM line, felt first.
const LINES := 6
const ALL_LINES := 0x3F

## The shape, mirrored from Pulse.kt so a test and a panel can read it without
## an APK. Changing one without the other is a lie, so both are asserted in
## tests/pulse_smoke.gd against the Kotlin source.
const YANG_MS := 260
const YIN_PART_MS := 70
const GAP_MS := 180

## The honest sentence for a phone with no vibrator in it.
const NO_MOTOR := "this phone has no vibrator"
## ...and for a desktop, where there is no plugin at all.
const NO_PLUGIN := "there is no vibrator off a phone"

var _android: Object = null
var _door := VoiceAdapterScript.new(NEEDS, "pulse", "android", "stub")
## THE STUB'S LOG, exactly like VoiceSense's: ["hexagram:63", "line:3:1",
## "stop"]. A test asserts against it and a desktop run can see the whole lane.
var _intents: Array[String] = []
var _pulses := 0
var _last_bits := -1
var _fault := ""
var _degraded := ""


func _init() -> void:
	attach()


## Finds the plugin, if there is one, and connects its two signals. Idempotent,
## and it touches no motor: nothing buzzes until somebody asks.
func attach() -> void:
	if _android != null:
		return
	# has_singleton, get_singleton and THE VERSION HANDSHAKE, all in the adapter.
	# Null back is no plugin or a stale one; the stub answers for both.
	_android = _door.attach("pulse: source=stub (no %s)" % SINGLETON)
	if _android == null:
		return
	# has_signal, never has_method — a JNISingleton answers false to has_method
	# for every @UsedByGodot method it owns. Same note as voice_sense.gd.
	for sig: String in ["pulse_done", "pulse_degraded"]:
		if _android.has_signal(sig):
			_android.connect(sig, Callable(self, "_on_" + sig))
		else:
			print("pulse: ixvoice has no ", sig, " — the lane stays on the stub")
	print("pulse: source=ixvoice")


func available() -> bool:
	return _android != null


func backend_name() -> String:
	return "android" if available() else "stub"


## Is there a motor, really? False on a desktop and on a phone without one.
func has_motor() -> bool:
	if _android == null:
		return false
	return bool(_android.call("pulse_available"))


func has_amplitude() -> bool:
	if _android == null:
		return false
	return bool(_android.call("pulse_has_amplitude"))


## SIX PULSES, BOTTOM LINE FIRST. `lines_bits` is a 6-bit int; bit 0 is line 1.
## Returns whether the motor was actually asked. False is never quiet: the
## reason goes out on `faulted` first.
func pulse_hexagram(lines_bits: int) -> bool:
	var bits := lines_bits & ALL_LINES
	if bits != lines_bits:
		# Not a refusal — the extra bits are dropped and said out loud, because
		# a caller that sent seven lines has a bug it needs to hear about.
		print("pulse: bits above the sixth line dropped (", lines_bits, ")")
	if _android == null:
		return _refuse(NO_PLUGIN, "hexagram:%d" % bits)
	if not has_motor():
		return _refuse(NO_MOTOR, "hexagram:%d" % bits)
	_pulses += 1
	_last_bits = bits
	_android.call("pulse_hexagram", bits)
	return true


## ONE LINE ALONE, 1..6 from the bottom. The unit FIND-warmth will reuse, so it
## exists now and is tested now rather than being invented under a deadline.
func pulse_line(line: int, open: bool) -> bool:
	if line < 1 or line > LINES:
		return _refuse("line %d is not one of the six" % line, "")
	var intent := "line:%d:%d" % [line, 1 if open else 0]
	if _android == null:
		return _refuse(NO_PLUGIN, intent)
	if not has_motor():
		return _refuse(NO_MOTOR, intent)
	_pulses += 1
	_android.call("pulse_line", line, open)
	return true


## PHASE 14 — `times` pulses of `ms` at `amplitude`, a hole of `ms` between
## them. The one primitive the eyes-free FIND grammar is built from; what a
## given burst MEANS is find_pulse.gd's business and never this file's. Refuses
## as loudly as every other road here.
func pulse_tick(ms: int, amplitude: int = 200, times: int = 1) -> bool:
	var intent := "tick:%d:%d:%d" % [ms, amplitude, times]
	if _android == null:
		return _refuse(NO_PLUGIN, intent)
	if not has_motor():
		return _refuse(NO_MOTOR, intent)
	_pulses += 1
	_android.call("pulse_tick", ms, amplitude, times)
	return true


## Stops whatever is being felt. Always allowed, always quiet about it.
func pulse_stop() -> void:
	if _android == null:
		_intents.append("stop")
		return
	_android.call("pulse_stop")


## How long a given hexagram takes to say, in milliseconds. Pure arithmetic, so
## a caller can sequence something after it without a signal — and so the test
## can pin "about two and a half seconds" to a number.
static func duration_ms(lines_bits: int) -> int:
	var total := GAP_MS * (LINES - 1)
	for i in LINES:
		total += YANG_MS if ((lines_bits >> i) & 1) == 1 else YIN_PART_MS * 3
	return total


## Everything a panel would print, in one read-only dictionary.
func state() -> Dictionary:
	return {
		"backend": backend_name(),
		"motor": has_motor(),
		"amplitude": has_amplitude(),
		"pulses": _pulses,
		"last_bits": _last_bits,
		"fault": _fault,
		"degraded": _degraded,
	}


func pulses() -> int:
	return _pulses


func last_bits() -> int:
	return _last_bits


func fault() -> String:
	return _fault


func degraded_reason() -> String:
	return _degraded


## Every intent the stub recorded, in order. Empty on a phone.
func intents() -> Array[String]:
	return _intents.duplicate()


## THE LOUD REFUSAL. Records what was asked (so a desktop run can see the lane
## work with no hardware), remembers the reason, says it, and returns false.
func _refuse(why: String, intent: String) -> bool:
	if intent != "":
		_intents.append(intent)
	_fault = why
	return Refusal.refuse_logged("pulse: ", faulted, why)


func _on_pulse_done() -> void:
	pulsed_done.emit()


func _on_pulse_degraded(why: String) -> void:
	_degraded = why
	print("pulse: degraded ", why)
	degraded.emit(why)
