extends SceneTree
## Real rings over the same signed test air as the mesh suites.
const Ring = preload("res://scripts/integration/ring.gd")
const Actions = preload("res://scripts/integration/actions.gd")
const Config = preload("res://scripts/integration/config.gd")
const Identity = preload("res://scripts/logic/mesh/identity.gd")
const Connectome = preload("res://scripts/logic/brain/fly_connectome.gd")
const CharacterScript = preload("res://scripts/logic/brain/character.gd")
const Air = preload("res://tests/mesh/support/air.gd")
const Keys = preload("res://tests/mesh/support/keys.gd")
const Scratch = preload("res://tests/support/scratch.gd")
const Adapter = preload("res://scripts/logic/senses/adapters/ixloc_adapter.gd")
const LocTest = preload("res://tests/senses/test_ixloc_adapter.gd")
var failures: int = 0
var dir: String
var key_dir: String
var air = Air.new()
var rings: Array = []
var clock = Clock.fake(90_000_000)
var facing_sensor: Variant = null

func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok: failures += 1

func _initialize() -> void:
	dir = Scratch.make("wire_a")
	key_dir = Keys.isolate("wire_a_keys")
	Config.save_path = dir.path_join("config.cfg")
	Consents.use_path(dir.path_join("consents.json"))
	Actions.places_path = dir.path_join("places.json")
	Connectome.override_pack_dir = "res://tests/golden/ffbrain-toy-pack"
	Connectome.bundled_install_root = dir.path_join("models")
	air.auto = false
	run_case()
	for r: Object in rings: r.close()
	Config.save_path = Config.SAVE_PATH
	Actions.skills_path = "user://skills.json"
	Actions.practice_path = "user://practice_log.json"
	Actions.places_path = "user://places.json"
	Connectome.override_pack_dir = ""
	Connectome.bundled_install_root = "user://models"
	Consents.use_path("")
	Keys.release(key_dir)
	Scratch.remove(dir)
	quit(1 if failures else 0)

## cells: a character (the creature's brain) on the ring, with the FlyWire pack, or with
## `pack` (the toy pack: the same character code on a small brain, for a test that does not
## read the fly's numbers and must stay inside the runner's time).
func new_ring(index: int, cells: bool = false, pack: String = "res://packs/ffbrain-flywire-v2") -> Object:
	Actions.skills_path = dir.path_join("skills%d.json" % index)
	Actions.practice_path = dir.path_join("practice%d.json" % index)
	Identity.config_path = dir.path_join("identity%d.cfg" % index)
	var r = Ring.new(dir.path_join("receipts%d.json" % index), clock)
	r.mesh.key = Keys.key(index)
	r.mesh.link = air.link()
	r.actions.is_android = false
	r.config.autosave = false
	r.config.set_value("mesh.link_after_s", 0)
	if cells:
		Connectome.override_pack_dir = pack
		r.brain.character = CharacterScript.new()
		Connectome.override_pack_dir = "res://tests/golden/ffbrain-toy-pack"
	rings.append(r)
	return r

func beat(count: int = 1) -> void:
	for i in count:
		clock.advance_ms(1000)
		if facing_sensor != null:
			facing_sensor.heading_accuracy_changed.emit(3)
			facing_sensor.heading_changed.emit(90.0)
		for r: Object in rings: r.tick(clock.ticks_ms())
		air.flush()

func deny(r: Object) -> void:
	r.actions.is_android = true
	r.mesh.link.need = PackedStringArray(["android.permission.BLUETOOTH_SCAN"])
	r.actions.os_granted = func() -> PackedStringArray: return PackedStringArray()

func run_case() -> void:
	var a = new_ring(0, true)
	var b = new_ring(1, true)
	check(a.history == a.actions.history and a.history == a.tick_time.history
		and b.history == b.actions.history and b.history == b.tick_time.history
		and a.history != b.history and a.history.path != b.history.path,
		"each ring owns one distinct receipt-scoped history shared with time and actions")
	a.actions.live.motion_provider = func() -> Dictionary: return {"accel": Vector3(0, -9.8, 0), "gyro": Vector3.ZERO, "heading": 90.0}
	beat(4)
	var peer: Dictionary = b.tick(clock.ticks_ms()).peers[0]
	check(peer.id == a.mesh.my_id() and peer.hops == 1 and peer.direct and peer.linked, "tick carries a real direct Hexy")
	check(peer.name != "" and peer.band == "here" and peer.skills == [], "peer name, band and offered skills come from mesh")
	check(peer.wedge == null and peer.facing.is_empty(), "a brain heading alone advertises no measured facing")
	Consents.remember_asked(PackedStringArray(["android.permission.ACCESS_COARSE_LOCATION"]))
	facing_sensor = LocTest.FakeLoc.new()
	var adapter = Adapter.new(facing_sensor)
	adapter.bind_deps(func(_key: String) -> bool: return true, Callable(), func() -> int: return clock.ticks_ms() * 1000000)
	a.actions.place = adapter
	check(adapter.arm(), "the measured heading source is armed")
	beat(4)
	peer = b.tick(clock.ticks_ms()).peers[0]
	check(peer.wedge == 2 and peer.facing.get("deg") == 90.0 and peer.facing.get("accuracy_level") == 3,
		"the measured heading and its wedge reach the other ring")
	facing_sensor = null
	a.actions.live.motion_provider = func() -> Dictionary: return {}
	beat(4)
	check(a.last_tick.radar_facing.is_empty(), "a sensor silent beyond three seconds is absent locally")
	# Source expiry can fall between the mesh's two-second advertisements.
	beat(2)
	peer = b.tick(clock.ticks_ms()).peers[0]
	check(peer.wedge == null and peer.facing.is_empty(), "the next advert clears the stale wedge and facing on the other ring")
	check(a.last_tick.room_time is Dictionary and a.last_tick.gathering is Dictionary, "two linked rings carry the real room readings")
	check(a.last_tick.room_time == a.mesh.room_time(), "before an epoch, the tick carries only the facade's room reading")
	check(not a.last_tick.gathering.gathered, "two Hexys do not invent a gathering")
	var c = new_ring(2, true)
	beat(6)
	check(a.last_tick.gathering.gathered and a.last_tick.gathering.count == 3, "a held direct clique reaches the tick")
	a.tick(clock.ticks_ms())
	check(a.last_tick.room_time == a.mesh.room_time(), "room time preserves the facade reading unchanged")
	check(a.last_tick.gathering.clock_base == Clock.BASE and a.last_tick.gathering.clock_id == a.mesh.my_id(), "gathering retains local clock provenance")
	var starts: Array = gathering_rows(a, "start")
	check(starts.size() == 1 and starts[0].evidence.count == 3, "journal gets exactly one gathering start")
	check(a.brain.character.fed(5), "gathering feeds company")
	var coins: int = a.last_tick.wallet.balance
	beat(2)
	check(a.last_tick.wallet.balance == coins and gathering_rows(a, "start").size() == 1, "a held gathering never mints or journals each frame")
	check(not a.actions.commit({"kind": "sensed", "act": "gathering", "line": 6, "addon": "people", "source": "mesh", "evidence": {}, "completion_id": "fake"}, clock.ticks_ms()).ok, "a company feed needs the current mesh evidence")
	air.reach(a.mesh.link, c.mesh.link, false)
	air.reach(b.mesh.link, c.mesh.link, false)
	beat(7)
	check(not a.last_tick.gathering.gathered and gathering_rows(a, "end").size() == 1, "gathering end reaches journal once")
	air.reach(b.mesh.link, c.mesh.link, true)
	beat(4)
	var relayed: Dictionary = {}
	for row: Dictionary in a.last_tick.peers:
		if row.id == c.mesh.my_id(): relayed = row
	check(not relayed.is_empty() and relayed.hops == 2 and not relayed.direct and relayed.via == b.mesh.my_id(), "relayed Hexy retains its hop count and the actual intermediary")
	check(not a.act("skill_request", {"peer": c.mesh.my_id(), "name": "wave"}).ok, "a relayed Hexy cannot start a direct skill purchase")
	var d = new_ring(3)
	deny(d)
	var absent: Dictionary = d.tick(clock.ticks_ms())
	check(absent.peers == null and absent.room_time == null and absent.gathering == null, "no mesh permission means absent peers and room, not empty readings")
	check(absent.exchange == null, "no requested exchange is absent")

func gathering_rows(r: Object, kind: String) -> Array:
	var out: Array = []
	for row: Dictionary in r.receipts.records:
		if row.get("act") == "gathering " + kind: out.append(row)
	return out
