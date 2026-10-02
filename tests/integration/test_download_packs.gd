extends SceneTree
## OWN TEST (s7 actions, slice 7): download {pack} is NOT BUILT, honestly --
## no URL for the voice or the brain pack in the records or the frozen app
## (ModelFetch.MODELS holds only the finder models), and the native voice
## plugin is not in this build. The action says so, fetches nothing, and the
## tick's packs report each pack's real state on this device.

const Ring = preload("res://scripts/integration/ring.gd")
const ModelFetchScript = preload("res://scripts/logic/voice/model_fetch.gd")
const FlyConnectomeScript = preload("res://scripts/logic/brain/fly_connectome.gd")
const RECEIPTS: String = "user://test_dp_receipts.json"

const Isolate = preload("res://tests/integration/support/isolate.gd")

var failed: bool = false
var _iso: Array = []


func _initialize() -> void:
	_iso = Isolate.paths("dp")
	var ring = Ring.new(RECEIPTS)
	var out: Dictionary = ring.tick(95_000_000)
	check(out.packs is Dictionary and out.packs.has("voice") and out.packs.has("brain"), "the tick carries packs {voice, brain}")
	check(String(out.packs.voice).begins_with("absent") and String(out.packs.voice).contains("plugin"),
		"voice: absent, the native voice plugin is not in this build (%s)" % out.packs.voice)
	check(String(out.packs.brain).begins_with("absent"), "brain: absent on this test profile (%s)" % out.packs.brain)
	var v: Dictionary = ring.act("download", {"pack": "voice"})
	check(not v.ok and v.reason.begins_with("not built: download voice") and v.reason.contains("no URL")
		and v.reason.contains("plugin"), "download voice: not built, no URL, no plugin (%s)" % v.reason)
	var b: Dictionary = ring.act("download", {"pack": "brain"})
	check(not b.ok and b.reason.begins_with("not built: download brain") and b.reason.contains("no URL"), "download brain: not built, no URL")
	check(not ring.act("download", {"pack": "skins"}).ok, "an unknown pack: refused")
	var found: Array = []
	_find(root, found)
	check(found.is_empty(), "nothing was fetched: no HTTPRequest, no ModelFetch in the tree")
	for key in ModelFetchScript.MODELS:
		check(not String(key).contains("qwen") and not String(key).contains("ffbrain"),
			"ModelFetch knows no voice/brain pack (%s)" % key)
	FlyConnectomeScript.override_pack_dir = "res://tests/golden/ffbrain-toy-pack"
	check(ring.tick(95_001_000).packs.brain == "present", "a pack on disk reads present")
	FlyConnectomeScript.override_pack_dir = ""
	ring.close()
	for f in [RECEIPTS, RECEIPTS + ".bak"]:
		if FileAccess.file_exists(f):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(f))
	Isolate.clean(_iso)
	quit(1 if failed else 0)


func _find(n: Node, found: Array) -> void:
	if n is HTTPRequest or (n.get_script() != null and (n.get_script() as Script).resource_path == "res://scripts/logic/voice/model_fetch.gd"):
		found.append(str(n.get_path()))
	for c in n.get_children():
		_find(c, found)


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true
