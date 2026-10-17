extends SceneTree

## N11 step 2 — `IxVoiceAdapter` against a fake with exactly the `ixvoice/3`
## surface. Pins: the version gate refuses a wrong version, `heard` reaches the
## words sink and the `words` signal, `say` becomes `speak`, `ping` becomes
## `pulse_tick`, chirp signals pass through, and EVERY recorded call is on the
## adapter's allow-list.
## (pv1) The port's additions, each a layer the port added: the grant is only
## checked (no request of its own), the pointer is the one the shell hands in
## (IxVoiceAdapter.native, scripts/integration/hand_ins.gd), and a word is
## stamped by the one clock.

const AdapterScript := preload("res://scripts/logic/senses/adapters/ixvoice_adapter.gd")
const HandIns := preload("res://scripts/integration/hand_ins.gd")
const Plugins := preload("res://tests/android/support/plugin_sources.gd")

var _failures := 0


class FakeVoice extends RefCounted:
	signal heard_partial(text: String)
	signal heard(text: String)
	signal listen_ended(why: String)
	signal spoke_done()
	signal voice_error(why: String)
	signal tts_changed(ready: bool)
	signal pulse_done()
	signal pulse_degraded(why: String)
	signal chirp_window(pcm: PackedByteArray, t0_ns: int, precise: bool)
	signal chirp_sent(t_ns: int, precise: bool)
	signal chirp_pattern(t_ns: int, precise: bool)
	signal chirp_fault(why: String)
	signal chirp_round_done(json: String)

	var version := "ixvoice/3"
	var calls: Array = []
	var permission := true
	var listening := false
	var spoken: Array = []
	var ticks: Array = []

	func plugin_version() -> String:
		calls.append("plugin_version")
		return version
	func available() -> bool:
		calls.append("available")
		return true
	func has_mic_permission() -> bool:
		calls.append("has_mic_permission")
		return permission
	func start_listen() -> void:
		calls.append("start_listen")
		listening = true
	func stop_listen() -> void:
		calls.append("stop_listen")
		listening = false
	func is_listening() -> bool:
		calls.append("is_listening")
		return listening
	func speak(text: String) -> void:
		calls.append("speak")
		spoken.append(text)
	func stop_speak() -> void:
		calls.append("stop_speak")
	func is_speaking() -> bool:
		calls.append("is_speaking")
		return false
	func pulse_tick(ms: int, amplitude: int, times: int) -> void:
		calls.append("pulse_tick")
		ticks.append([ms, amplitude, times])
	func chirp_record_window(ms: int) -> void:
		calls.append("chirp_record_window")
		ticks.append(["window", ms])
	func chirp_emit() -> void:
		calls.append("chirp_emit")
	func chirp_now_nanos() -> int:
		calls.append("chirp_now_nanos")
		return 42
	func chirp_round(window_ms: int, emit_at_ms: int, up: bool) -> void:
		calls.append("chirp_round")
		ticks.append(["round", window_ms, emit_at_ms, up])


var _fake: FakeVoice = null
var _adapter: Object = null
var _sunk: Array = []
var _consent := true


func _init() -> void:
	_test_wrong_version_refused()
	_test_absent()
	_test_gates()
	_test_words_reach_sink()
	_test_mouth_and_pulse()
	_test_chirp_passthrough()
	_test_disarm_and_allow_list()
	_test_port_layers()
	_test_the_declared_surface_is_the_kotlins()
	print("DONE failures=%d" % _failures)
	quit(1 if _failures > 0 else 0)


func _check(ok: bool, what: String) -> void:
	if ok:
		print("PASS  ", what)
	else:
		_failures += 1
		print("FAIL  ", what)


func _fresh() -> void:
	_fake = FakeVoice.new()
	_adapter = AdapterScript.new(_fake)
	_sunk = []
	_consent = true
	_adapter.bind_deps(func(_k: String) -> bool: return _consent,
		func(t_ns: int, text: String) -> bool:
			_sunk.append([t_ns, text])
			return true)


func _test_wrong_version_refused() -> void:
	_fresh()
	_fake.version = "ixvoice/1"
	_check(_adapter.plugin() == null, "ixvoice/1 under an ixvoice/3 script -> null")
	_check(_adapter.why_unavailable() == "plugin_unavailable", "stale reads as plugin_unavailable")
	_check(not _adapter.arm(), "stale never arms")
	_check(_fake.calls == ["plugin_version", "plugin_version", "plugin_version", "plugin_version"] or
		not _fake.calls.has("start_listen"), "stale never calls start_listen (%s)" % [_fake.calls])


func _test_absent() -> void:
	var a: Object = AdapterScript.new(null)
	_check(a.why_unavailable() == "plugin_unavailable" or a.plugin() == null, "no singleton -> unavailable")
	_check(not a.say("hello"), "no plugin, no speech")
	_check(not a.ping(), "no plugin, no pulse")


func _test_gates() -> void:
	_fresh()
	_consent = false
	_check(_adapter.why_unavailable() == "consent_missing", "consent gate before permission")
	_consent = true
	_fake.permission = false
	_check(_adapter.why_unavailable() == "permission_denied", "permission gate")
	_check(not _adapter.arm(), "no permission, no arm")
	_fake.permission = true
	_check(_adapter.why_unavailable() == "", "all gates open")


func _test_words_reach_sink() -> void:
	_fresh()
	var got: Array = []
	_adapter.words.connect(func(t: String, at: int): got.append([t, at]))
	_check(_adapter.arm(), "arm ok")
	_check(_fake.listening and _fake.calls.has("start_listen"), "arm -> start_listen")
	_fake.heard_partial.emit("call it")
	_check(_sunk.is_empty(), "a partial never reaches the sink")
	_fake.heard.emit("  call it wave ")
	_check(_sunk.size() == 1 and _sunk[0][1] == "call it wave", "heard -> words sink, trimmed (%s)" % [_sunk])
	_check(got.size() == 1 and got[0][0] == "call it wave", "heard -> words signal")
	_check(_adapter.last_words == "call it wave", "last_words kept")
	_fake.heard.emit("   ")
	_check(_sunk.size() == 1, "an empty utterance is dropped")
	_consent = false
	_fake.heard.emit("secret")
	_check(_sunk.size() == 1, "consent off at arrival -> nothing lands")
	_consent = true


func _test_mouth_and_pulse() -> void:
	_fresh()
	var done := [0]
	_adapter.spoke_done.connect(func(): done[0] += 1)
	_check(_adapter.say("I am here"), "say -> true")
	_check(_fake.spoken == ["I am here"], "say -> speak(text)")
	_check(not _adapter.say("   "), "empty line is not spoken")
	_fake.spoke_done.emit()
	_check(done[0] == 1, "spoke_done passes through")
	_check(_adapter.ping(), "ping -> true")
	_check(_fake.ticks == [[40, 255, 1]], "ping -> pulse_tick(40, 255, 1) (%s)" % [_fake.ticks])
	_check(_adapter.ping(10, 999, 0) and _fake.ticks[1] == [10, 255, 1], "ping clamps")


func _test_chirp_passthrough() -> void:
	_fresh()
	var win: Array = []
	var sent: Array = []
	var faults: Array = []
	_adapter.chirp_window.connect(func(p, t, pr): win.append([p.size(), t, pr]))
	_adapter.chirp_sent.connect(func(t, pr): sent.append([t, pr]))
	_adapter.fault.connect(func(w): faults.append(w))
	_check(_adapter.chirp_record(800), "chirp_record -> true")
	_check(_fake.ticks == [["window", 800]], "chirp_record -> chirp_record_window(800)")
	_check(_adapter.chirp_emit(), "chirp_emit -> true")
	var pcm := PackedByteArray()
	pcm.resize(16)
	_fake.chirp_window.emit(pcm, 1_000_000, true)
	_fake.chirp_sent.emit(2_000_000, false)
	_fake.chirp_fault.emit("mic_busy")
	_check(win == [[16, 1_000_000, true]], "chirp_window passes through")
	_check(sent == [[2_000_000, false]], "chirp_sent passes through")
	_check(faults == ["mic_busy"] and _adapter.last_fault == "mic_busy", "chirp_fault -> fault")
	_check(_adapter.chirp_now_ns() == 42, "chirp_now_ns bare call")
	# (ck1) the pair round: the call through the one door, its JSON parsed.
	var rounds: Array = []
	_adapter.round_done.connect(func(a: Dictionary): rounds.append(a))
	_check(_adapter.chirp_pair_round(5900, 1400, true), "chirp_pair_round -> true")
	_check(_fake.ticks.back() == ["round", 5900, 1400, true], "chirp_pair_round -> chirp_round(5900, 1400, true)")
	_fake.chirp_round_done.emit('{"ok":true,"why":"","self_ns":[1,2,3],"other_ns":[4,5,6]}')
	_fake.chirp_round_done.emit("not json")
	_check(rounds.size() == 2 and bool(rounds[0].ok) and (rounds[0].self_ns as Array).size() == 3,
		"chirp_round_done -> round_done, parsed")
	_check(not bool(rounds[1].ok) and String(rounds[1].why).contains("did not parse"), "an answer that does not parse is a refusal")
	_fake.permission = false
	_check(not _adapter.chirp_pair_round(5900, 1400, true) and _fake.ticks.size() == 2,
		"no permission -> no pair round")


func _test_disarm_and_allow_list() -> void:
	_fresh()
	_adapter.arm()
	_adapter.disarm()
	_check(_fake.calls.has("stop_listen") and not _fake.listening, "disarm -> stop_listen")
	_check(_fake.heard.get_connections().is_empty(), "disarm disconnects heard")
	_check(not _adapter.is_armed(), "disarmed")
	# The refusal path: a name outside the list never reaches the fake.
	var before := _fake.calls.size()
	_adapter._call("last_utterance", [], null)
	_adapter._call("speak", [], null)
	_check(_fake.calls.size() == before, "unknown method / wrong arity refused at the seam")
	var ok := true
	for c in _fake.calls:
		if not AdapterScript.METHODS.has(c):
			ok = false
	_check(ok, "every call on the allow-list (%d)" % _fake.calls.size())


## (pv1) What the port's layers changed, each able to fail.
func _test_port_layers() -> void:
	_check(not _adapter.has_method("request_permission") and AdapterScript.PERMISSION == "android.permission.RECORD_AUDIO",
		"(B3) the microphone's grant is only checked: the adapter has no request of its own")
	# Headless there is no IxVoice singleton: the shell hands in null, and an
	# adapter with no stand-in reads absent.
	_check(HandIns.ixvoice() == null and AdapterScript.native == null,
		"no IxVoice singleton here: the shell's hand-in is null")
	_check(AdapterScript.new(null).why_unavailable() == "plugin_unavailable",
		"with nothing handed in the adapter reads plugin_unavailable")
	# A pointer handed in (as the shell does on a phone) is the one the adapter
	# speaks to, through the same version handshake.
	var fake := FakeVoice.new()
	AdapterScript.native = fake
	var handed: Object = AdapterScript.new(null)
	var ok_handed: bool = handed.plugin() == fake and handed.say("handed in")
	AdapterScript.native = null
	_check(ok_handed and fake.spoken == ["handed in"], "a handed-in pointer reaches the plugin: say -> speak")
	fake = FakeVoice.new()
	fake.version = "ixvoice/1"
	AdapterScript.native = fake
	var stale: Object = AdapterScript.new(null)
	var refused: bool = stale.plugin() == null and not stale.say("x")
	AdapterScript.native = null
	_check(refused and fake.spoken.is_empty(), "a handed-in stale pointer is refused by the handshake")
	# The one clock stamps a word.
	_fresh()
	_adapter.arm()
	var before := Clock.now_ns()
	_fake.heard.emit("stamped")
	var after := Clock.now_ns()
	_check(_sunk.size() == 1 and int(_sunk[0][0]) >= before and int(_sunk[0][0]) <= after,
		"a word is stamped by the one clock (Clock.now_ns)")


## (pv1 fix 1) METHODS is read against IxVoice.kt itself, so a renamed or
## removed @UsedByGodot method fails here, not on a phone.
func _test_the_declared_surface_is_the_kotlins() -> void:
	var info: Dictionary = Plugins.describe("ixvoice")
	var real: Array = Array(info["methods"] as PackedStringArray)
	var declared: Array = AdapterScript.METHODS.keys()
	declared.sort()
	real.sort()
	_check(String(info["version"]) == AdapterScript.REQUIRES and real.size() >= 20,
		"the Kotlin in the tree is %s with %d @UsedByGodot methods" % [String(info["version"]), real.size()])
	_check(declared == real, "METHODS is exactly ixvoice/3's @UsedByGodot surface, read from the Kotlin (%s)" % str(declared))
