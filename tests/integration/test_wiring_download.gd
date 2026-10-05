extends SceneTree
## OWN TEST (lane W-b): THE MODEL DOWNLOADS (scripts/integration/packs.gd).
##   - nothing downloads by itself: a ring built and ticked holds no fetch and
##     its tick's `download` reads idle;
##   - the act download {pack} is the only start: voice by the memory gate
##     (memory not known -> refused, no fetch built), finder by its own pack;
##     the brain pack and an unknown pack are refused;
##   - one ModelFetch for the app, built at the first tap and kept; one
##     download at a time (a tap while one runs is refused);
##   - the tick's `download`: pack, tier, state (done, verifying, failed), the
##     bytes got and in all, the reason of a failure (no_space with need and
##     free); the fetch's states as the tick names them.
## No test reaches the network: every tap goes through the fetch's own test
## seam (packs_override, dir_override, free_reader), on packs this test writes
## into its own scratch folder, already on disk or refused before a request.

const Ring = preload("res://scripts/integration/ring.gd")
const PacksScript = preload("res://scripts/integration/packs.gd")
const TickTimeScript = preload("res://scripts/integration/tick_time.gd")
const ModelFetchScript = preload("res://scripts/logic/voice/model_fetch.gd")
const ModelStoreScript = preload("res://scripts/logic/voice/model_store.gd")
const FlyConnectomeScript = preload("res://scripts/logic/brain/fly_connectome.gd")
const Isolate = preload("res://tests/integration/support/isolate.gd")
const Scratch = preload("res://tests/support/scratch.gd")
const RECEIPTS: String = "user://t_wd_receipts.json"
const HISTORY: String = "user://t_wd_lines.json"
const BIRTH: String = "user://t_wd_birth.json"
const GIB: int = 1024 * 1024 * 1024
const BYTES: String = "hexy pack bytes"

var failed: bool = false
var _iso: Array = []
var _dir: String = ""
var _ram: int = -1
var _packs: Dictionary = {}
var _free: int = -1


func _initialize() -> void:
	FlyConnectomeScript.override_pack_dir = "res://packs/ffbrain-flywire-v2"
	_iso = Isolate.paths("wd")
	_iso.append_array([RECEIPTS, HISTORY, BIRTH])
	TickTimeScript.history_path = HISTORY
	TickTimeScript.birth_path = BIRTH
	_dir = Scratch.make("wiring_download")
	check(_dir != "", "the test's packs go to its own scratch folder")
	PacksScript.ram_reader = func() -> int: return _ram
	PacksScript.setup = func(mf: Node) -> void:
		mf.dir_override = _dir
		mf.packs_override = _packs
		mf.free_reader = func(_d: String) -> int: return _free
	_states()
	_ring()
	PacksScript.ram_reader = Callable()
	PacksScript.setup = Callable()
	TickTimeScript.history_path = "user://lines_history.json"
	TickTimeScript.birth_path = "user://birth.json"
	FlyConnectomeScript.override_pack_dir = ""
	check(Scratch.remove(_dir), "the scratch folder is removed again")
	Isolate.clean(_iso)
	quit(1 if failed else 0)


## A pack of one file in this test's folder: written (with or without the
## fetcher's sidecar) or not at all.
func _pack(dir: String, name: String, on_disk: bool, sidecar: bool) -> Dictionary:
	var folder: String = _dir.path_join(dir)
	DirAccess.make_dir_recursive_absolute(folder)
	var path: String = folder.path_join(name)
	if on_disk:
		var f: FileAccess = FileAccess.open(path, FileAccess.WRITE)
		f.store_string(BYTES)
		f.close()
	if sidecar:
		var s: FileAccess = FileAccess.open(path + ModelFetchScript.SIDE, FileAccess.WRITE)
		s.store_string(BYTES.sha256_text() + "\n")
		s.close()
	return {"repo": "test", "base_url": "https://example.invalid/never/", "dir": dir,
		"files": [{"name": name, "bytes": BYTES.length(), "sha256": BYTES.sha256_text(), "proof": "test"}]}


## The fetch's states as the tick names them.
func _states() -> void:
	check(PacksScript.state_of({"state": "absent"}) == "idle", "absent: idle")
	check(PacksScript.state_of({"state": "filling", "stage": "fetch"}) == "downloading", "filling, fetch: downloading")
	check(PacksScript.state_of({"state": "filling", "stage": "check"}) == "verifying", "filling, check: verifying")
	check(PacksScript.state_of({"state": "full"}) == "done", "full: done")
	check(PacksScript.state_of({"state": "failed", "reason": "cut"}) == "failed", "failed: failed")


func _ring() -> void:
	var ring = Ring.new(RECEIPTS, Clock.fake(80_000_000))
	ring.config.autosave = false
	var out: Dictionary = {}
	for i in range(5):
		out = ring.tick(80_000_000 + i * 1000)
	check(ring.pack_fetch.fetch == null, "five ticks: no fetch is built by itself")
	check(out.download == {"pack": null, "tier": null, "state": "idle", "got": null, "total": null, "reason": null,
		"need": null, "free": null}, "the tick's download before any tap: idle, nothing held (%s)" % str(out.download))

	_ram = -1
	var r: Dictionary = ring.act("download", {"pack": "voice"})
	check(not r.ok and String(r.reason).contains("memory is not known") and ring.pack_fetch.fetch == null,
		"voice with the memory not known: refused, no fetch built (%s)" % r.reason)
	r = ring.act("download", {"pack": "brain"})
	check(not r.ok and String(r.reason).contains("ships inside the app"), "brain: refused, it ships inside the app")
	check(not ring.act("download", {"pack": "skins"}).ok and ring.pack_fetch.fetch == null, "an unknown pack: refused, nothing built")

	# voice, the gate: 3.5 GiB picks the 0.6B (floor); the pack is on disk, checked by this fetcher
	_ram = int(3.5 * GIB)
	check(String(ModelStoreScript.pick_for_ram(_ram).get("tier", "")) == "floor", "the gate: 3.5 GiB picks the floor size")
	_packs = {"floor": _pack("voice-floor", "a.bin", true, true)}
	r = ring.act("download", {"pack": "voice"})
	var fetch: Node = ring.pack_fetch.fetch
	check(r.ok and fetch != null and (fetch.get_script() as Script).resource_path == "res://scripts/logic/voice/model_fetch.gd",
		"voice with a size picked: ok, one ModelFetch built (%s)" % r.reason)
	var d: Dictionary = r.download
	check(d.pack == "voice" and d.tier == "floor" and d.state == "done" and d.got == BYTES.length() and d.total == BYTES.length()
		and d.reason == null, "the download: voice, floor, done, every byte (%s)" % str(d))
	check(int(fetch.status().hashed) == 0, "a pack its fetcher already checked: nothing hashed, nothing asked")
	out = ring.tick(80_010_000)
	check(out.download == d, "the tick carries the same download")
	var id: int = fetch.get_instance_id()
	check(ring.act("download", {"pack": "voice"}).ok and ring.pack_fetch.fetch.get_instance_id() == id,
		"a second tap: the same one fetch")

	# a file on disk no fetcher checked: verifying, one download at a time
	_packs = {"finder": _pack("finder", "f.tflite", true, false)}
	r = ring.act("download", {"pack": "finder"})
	check(r.ok and r.download.pack == "finder" and r.download.tier == ModelStoreScript.TIER_FINDER and r.download.state == "verifying",
		"finder: its file is on disk unchecked, so it is verified (%s)" % str(r.download))
	r = ring.act("download", {"pack": "voice"})
	check(not r.ok and String(r.reason).contains("one download at a time") and r.download.pack == "finder",
		"a tap while one runs: refused, one download at a time (%s)" % r.reason)
	for i in range(20):
		if not bool(fetch.is_busy()):
			break
		fetch.step(0.016)
	out = ring.tick(80_011_000)
	check(out.download.state == "done" and out.download.got == BYTES.length()
		and FileAccess.file_exists(_dir.path_join("finder/f.tflite" + ModelFetchScript.SIDE)),
		"once checked: done, the sidecar written (%s)" % str(out.download))

	# no room: refused before any request, nothing written
	_free = 0
	_packs = {"floor": _pack("voice-empty", "b.bin", false, false)}
	r = ring.act("download", {"pack": "voice"})
	check(not r.ok and r.download.state == "failed" and r.download.reason == "no_space" and int(r.download.need) > 0
		and r.download.free == 0, "no room: failed no_space, with need and free (%s)" % str(r.download))
	check(not FileAccess.file_exists(_dir.path_join("voice-empty/b.bin" + ModelFetchScript.PART)),
		"and nothing was written")
	check(ring.tick(80_012_000).download.state == "failed", "the tick says failed")
	_free = -1

	ring.close()
	check(ring.pack_fetch.fetch == null, "the ring's close frees the fetch")


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true
