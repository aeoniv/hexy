extends SceneTree
## OWN TEST (s7 actions, slice 7; rewritten by lane W-b for the download's
## yes): download {pack} starts a model's download, only by this act
## (scripts/integration/packs.gd; the OFFLINE RULE in hand_ins.gd). The voice
## pack is the size the memory gate picks (ModelStore.PACKS: floor, mid, high);
## the finder's model is a pack of its own (ModelStore.TIER_FINDER); the brain
## pack ships inside the app and is not downloaded; an unknown pack is
## refused. Nothing is fetched here: the voice tap is made with the memory not
## known (no size picked) and once through the fetch's test seam with a pack
## too big for the room (refused before any request). The tick's packs still
## report each pack's real state on this device.

const Ring = preload("res://scripts/integration/ring.gd")
const ModelFetchScript = preload("res://scripts/logic/voice/model_fetch.gd")
const ModelStoreScript = preload("res://scripts/logic/voice/model_store.gd")
const FlyConnectomeScript = preload("res://scripts/logic/brain/fly_connectome.gd")
const PacksScript = preload("res://scripts/integration/packs.gd")
const TickTimeScript = preload("res://scripts/integration/tick_time.gd")
const RECEIPTS: String = "user://test_dp_receipts.json"

const Isolate = preload("res://tests/integration/support/isolate.gd")

var failed: bool = false
var _iso: Array = []


func _initialize() -> void:
	_iso = Isolate.paths("dp")
	_iso.append_array(["user://t_dp_lines.json", "user://t_dp_birth.json"])
	TickTimeScript.history_path = "user://t_dp_lines.json"
	TickTimeScript.birth_path = "user://t_dp_birth.json"
	var ring = Ring.new(RECEIPTS)
	var out: Dictionary = ring.tick(95_000_000)
	check(out.packs is Dictionary and out.packs.has("voice") and out.packs.has("brain"), "the tick carries packs {voice, brain}")
	check(String(out.packs.voice).begins_with("absent") and String(out.packs.voice).contains("plugin"),
		"voice: absent, the native voice plugin is not in this build (%s)" % out.packs.voice)
	check(String(out.packs.brain).begins_with("absent"), "brain: absent on this test profile (%s)" % out.packs.brain)
	check(out.download.state == "idle" and out.download.pack == null, "the tick's download: idle before any tap")

	PacksScript.ram_reader = func() -> int: return -1
	var v: Dictionary = ring.act("download", {"pack": "voice"})
	check(not v.ok and String(v.reason).contains("memory is not known"), "download voice, memory not known: no size picked (%s)" % v.reason)
	var b: Dictionary = ring.act("download", {"pack": "brain"})
	check(not b.ok and String(b.reason).contains("ships inside the app"), "download brain: it ships inside the app (%s)" % b.reason)
	check(not ring.act("download", {"pack": "skins"}).ok, "an unknown pack: refused")
	var found: Array = []
	_find(root, found)
	check(found.is_empty() and ring.pack_fetch.fetch == null, "nothing was fetched: no HTTPRequest, no ModelFetch")

	# A size picked, its pack too big for the room: refused before any request.
	PacksScript.ram_reader = func() -> int: return 8 * 1024 * 1024 * 1024
	PacksScript.setup = func(mf: Node) -> void:
		mf.set("dir_override", "user://t_dp_models")
		mf.set("free_reader", func(_d: String) -> int: return 0)
	v = ring.act("download", {"pack": "voice"})
	check(not v.ok and v.download.tier == "high" and v.download.state == "failed" and v.download.reason == "no_space"
		and int(v.download.need) >= int(ModelStoreScript.pack_bytes(ModelStoreScript.pack_for("high"))), "8 GiB picks the 1.7B; no room: no_space, nothing asked (%s)" % str(v.download))
	var f: Dictionary = ring.act("download", {"pack": "finder"})
	check(not f.ok and f.download.tier == ModelStoreScript.TIER_FINDER and f.download.reason == "no_space",
		"download finder: its own pack, the same fetch (%s)" % str(f.download))
	PacksScript.ram_reader = Callable()
	PacksScript.setup = Callable()

	for key in ModelFetchScript.MODELS:
		check(["floor", "mid", "high"].has(String(key)) and String(key) != ModelStoreScript.TIER_FINDER,
			"ModelFetch's voice packs are the sizes the gate picks (%s)" % key)
	FlyConnectomeScript.override_pack_dir = "res://tests/golden/ffbrain-toy-pack"
	check(ring.tick(95_001_000).packs.brain == "present", "a pack on disk reads present")
	FlyConnectomeScript.override_pack_dir = ""
	ring.close()
	for p in [RECEIPTS, RECEIPTS + ".bak"]:
		if FileAccess.file_exists(p):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(p))
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://t_dp_models"))
	TickTimeScript.history_path = "user://lines_history.json"
	TickTimeScript.birth_path = "user://birth.json"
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
