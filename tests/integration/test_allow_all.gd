extends SceneTree
## OWN TEST (s7 actions, slice 2): allow_all -- one tap asks the OS for what
## the senses in this build need, and `grants` reports what was actually
## granted, per sense, never "all".
##   - before the tap: the mic is closed and sound reads absent ("not allowed
##     yet"); grants.sound false; sight/place null (no source in this build);
##   - Android (the OS seams handed in): the tap makes ONE OS request; until
##     the OS answers, grants.sound stays false and allow_all names it pending;
##     a denial keeps sound absent ("permission denied"); a grant opens the
##     mic on the next tick and the sound line is the microphone's;
##   - a grant the OS already holds (an earlier session) opens the mic
##     without a tap (the person's earlier yes);
##   - a desktop has no permission system: the tap is the yes;
##   - export_presets.cfg declares RECORD_AUDIO and no other dangerous
##     permission (camera, location, ...).

const Ring = preload("res://scripts/integration/ring.gd")
const ActionsScript = preload("res://scripts/integration/actions.gd")
const RECEIPTS: String = "user://test_allow_all_receipts.json"

const Isolate = preload("res://tests/integration/support/isolate.gd")

var failed: bool = false
var _iso: Array = []


func _initialize() -> void:
	_iso = Isolate.paths("aa")
	_android()
	_already_granted()
	_desktop()
	_presets()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(RECEIPTS))
	Isolate.clean(_iso)
	quit(1 if failed else 0)


func _ring_with(granted: Array, requests: Array) -> Object:
	var ring = Ring.new(RECEIPTS)
	var a = ring.actions
	a.is_android = true
	a.os_granted = func() -> PackedStringArray: return PackedStringArray(granted)
	a.os_request = func() -> bool:
		requests.append(1)
		return false
	a.live.sound_provider = func() -> Variant: return 0.9
	return ring


func _android() -> void:
	var granted: Array = []
	var requests: Array = []
	var ring = _ring_with(granted, requests)
	var t0: int = 9_000_000
	var out: Dictionary = ring.tick(t0)
	check(out.grants.sound == false and not ring.actions.live.mic_open(), "before the tap: mic closed, grants.sound false")
	check(String(out.human_why[1]).contains("not allowed yet"), "sound absent: not allowed yet (%s)" % str(out.human_why[1]))
	check(out.grants.sight == null and out.grants.place == null, "sight and place: null, no source in this build")
	check(out.grants.people == true and out.grants.prompt == true, "people and prompt need no runtime permission")
	var r: Dictionary = ring.act("allow_all")
	check(r.ok == true and requests.size() == 1, "one tap, one OS request")
	check(r.pending == PackedStringArray(["sound"]) and r.grants.sound == false, "until the OS answers, sound is pending, not granted")
	out = ring.tick(t0 + 1000)
	check(out.grants.sound == false and String(out.human_why[1]).contains("denied"),
		"the OS said nothing yet / denied: sound stays absent (%s)" % str(out.human_why[1]))
	check(not ring.actions.live.mic_open(), "and the mic stays closed")
	granted.append(ActionsScript.MIC_PERMISSION)
	out = ring.tick(t0 + 2000)
	check(out.grants.sound == true and ring.actions.live.mic_open(), "the OS granted RECORD_AUDIO: the mic opens on the next tick")
	check(out.human_why[1] == null and out.human_signals[1].source == "microphone", "and the sound line is the microphone's")
	r = ring.act("allow_all")
	check(requests.size() == 1 and r.reason == "already granted", "a second tap asks the OS nothing more")
	granted.clear()
	out = ring.tick(t0 + 3000)
	check(out.grants.sound == false and not ring.actions.live.mic_open() and out.human_why[1] != null,
		"a grant taken back: the mic closes and sound reads absent")
	ring.close()


func _already_granted() -> void:
	var requests: Array = []
	var ring = _ring_with([ActionsScript.MIC_PERMISSION], requests)
	var out: Dictionary = ring.tick(10_000_000)
	check(out.grants.sound == true and ring.actions.live.mic_open() and requests.is_empty(),
		"a grant the OS already holds opens the mic without a tap or a request")
	ring.close()
	var short = _ring_with(["RECORD_AUDIO"], [])
	check(short.tick(10_100_000).grants.sound == false, "only the full android.permission.RECORD_AUDIO name counts")
	short.close()


func _desktop() -> void:
	var ring = Ring.new(RECEIPTS)
	ring.actions.is_android = false
	ring.actions.live.sound_provider = func() -> Variant: return 0.2
	var out: Dictionary = ring.tick(11_000_000)
	check(out.grants.sound == false and not ring.actions.live.mic_open(), "desktop, before the tap: the mic is not opened")
	var r: Dictionary = ring.act("allow_all")
	check(r.ok and r.asked.is_empty() and r.reason.contains("no permission system"), "desktop: the tap is the yes, no OS request")
	out = ring.tick(11_001_000)
	check(out.grants.sound == true and out.human_lines[1] == 0, "and the sound line reads the microphone (0.2: yin)")
	check(out.grants.body == null, "body: null on a platform with no motion sensor")
	ring.close()


func _presets() -> void:
	var text: String = FileAccess.get_file_as_string("res://export_presets.cfg")
	check(text.contains("permissions/record_audio=true"), "export_presets.cfg declares RECORD_AUDIO")
	var others: PackedStringArray = PackedStringArray()
	for line in text.split("\n"):
		if line.begins_with("permissions/") and line.ends_with("=true") and not line.begins_with("permissions/record_audio") \
				and not line.begins_with("permissions/internet"):
			others.append(line)
	check(others.is_empty(), "and no other permission beyond INTERNET (for the mesh) %s" % str(others))
	check(not text.contains("permissions/camera=true") and not text.contains("location=true"),
		"no camera, no location: those senses have no source in this build")


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true
