extends SceneTree
const Ring = preload("res://scripts/integration/ring.gd")
const Actions = preload("res://scripts/integration/actions.gd")
const Config = preload("res://scripts/integration/config.gd")
const Identity = preload("res://scripts/logic/mesh/identity.gd")
const FC = preload("res://scripts/logic/brain/fly_connectome.gd")
const Held = preload("res://scripts/logic/senses/held_acts.gd")
const Scratch = preload("res://tests/support/scratch.gd")
var failed: bool = false
class Place extends RefCounted:
	var armed: bool = false
	## the real door keeps its last fix (actions.wire_tick reads it); the stand-in has none
	var last_fix: Variant = null
	func present() -> bool: return true
	func is_armed() -> bool: return armed
	func arm(_fine: bool) -> bool: armed = true; return true
	func disarm() -> void: armed = false
func check(ok: bool, label: String) -> void:
	print(("PASS " if ok else "FAIL ") + label)
	failed = failed or not ok
func _sample(moving: bool, compass: Variant = null, held: bool = false) -> Dictionary:
	var body: Variant = {"moving": moving, "level": 1.0 if moving else 0.0, "source": "accelerometer+gyroscope", "held": true} if held else null
	return {"signals": [null, null, {"value": 1.0 if moving else 0.0, "source": "accelerometer+gyroscope"}], "frame": {"place": null, "time": {"t_ms": 0}, "body": body}, "local_hour": 23.0, "compass": compass}
func _initialize() -> void:
	var walk: RefCounted = Held.new()
	var got: Array = []
	for second in range(601): got.append_array(walk.step(_sample(not (second >= 300 and second < 310)), second * 1000, second * 1000, true))
	check(got.size() == 1 and got[0].line == 3 and got[0].act == "walk" and got[0].held_s == 600.0, "ten minute walk with a short pause completes arousal once")
	var broken: RefCounted = Held.new()
	broken.step(_sample(true), 0, 0, true)
	broken.step(_sample(true), 6000, 6000, true)
	check(broken.holding(6000).walk == 0.0, "missing samples break a walk")
	var night: RefCounted = Held.new()
	var slept: Array = []
	for second in range(0, 21601, 5): slept.append_array(night.step(_sample(false), second * 1000, second * 1000, true))
	check(slept.size() == 1 and slept[0].line == 4 and slept[0].held_s == 21600.0, "six hours of continuously observed local night feeds calm")
	var dark: RefCounted = Held.new()
	var away: Array = []
	for second in range(0, 21601, 5): away.append_array(dark.step(_sample(false), second * 1000, second * 1000, false))
	check(away.is_empty(), "off-screen night is pending B13; no invented rest")
	var direction: RefCounted = Held.new()
	var heads: Array = []
	for second in range(61): heads.append_array(direction.step(_sample(false, 355.0 if second < 30 else 2.0, true), second * 1000, second * 1000, true))
	check(heads.size() == 1 and heads[0].line == 5, "one minute held in the hand across north confirms heading")
	var dir: String = Scratch.make("six_lines")
	check(not dir.is_empty(), "isolated scratch")
	Actions.skills_path = dir.path_join("skills.json"); Actions.practice_path = dir.path_join("practice.json")
	Actions.leave_path = dir.path_join("leave.json"); Actions.needs_path = dir.path_join("needs.json"); Actions.places_path = dir.path_join("places.json")
	Config.save_path = dir.path_join("config.cfg"); Identity.config_path = dir.path_join("identity.cfg")
	Consents.use_path(dir.path_join("consents.json")); FC.override_pack_dir = "res://packs/ffbrain-flywire-v2"
	# A simulated day must not lose cell intervals to host CPU contention.
	var ring: Object = Ring.new(dir.path_join("receipts.json"), Clock.fake(0, 100_000_000))
	var wall: Array = [100_000_000]
	ring.actions.wall_ms = func() -> int: return wall[0]
	var out: Dictionary = ring.tick(0)
	check(out.heading == null and out.levels == [0.0, 0.0, 0.0, 0.0, 0.0, 0.0] and out.figure == 0, "real pack rests at zero and heading is absent without a compass")
	check(out.lowest_line == 3 and out.ask.key == "arousal" and not out.ask.can_sense, "desktop asks the actual lowest and explains its missing sense")
	var act: Dictionary = got[0]
	var receipt: Dictionary = ring.actions.commit(act, 0)
	check(receipt.ok and receipt.fed and ring.receipts.records.size() == 1, "qualified walk is committed before its cell current is queued")
	var row: Dictionary = ring.receipts.records[0]
	check(row.act == "walk" and row.source == "accelerometer+gyroscope" and row.time_ms == wall[0] and row.feed.line == 3 and row.applied, "durable feed names its act, source and wall time")
	out = ring.tick(1000)
	check(out.levels[2] >= 0.5 and out.open[2] and (int(out.figure) & 4) == 4, "accepted walk opens arousal by stepping its actual cells")
	check(ring.actions.commit(act, 1000).duplicate and ring.receipts.records.size() == 1, "same completion never feeds twice")
	check(ring.journal.today_figure(wall[0]) == 4 and ring.journal.today_figure(wall[0] + 86_400_001) == 0, "Me today reads the last 24 hours of feeds")
	check(not ring.act("feed", {"line": 6}).ok and not ring.actions.commit({"kind": "typed", "line": 1}, 1000).ok, "typed input cannot feed a line")
	var missing: Dictionary = act.duplicate(true); missing.completion_id = "missing-source"; missing.erase("source")
	check(not ring.actions.commit(missing, 1000).ok, "a feed without a source is refused")
	var company: Dictionary = act.duplicate(true); company.completion_id = "social"; company.line = 6
	check(not ring.actions.commit(company, 1000).ok, "unattested company stays unconfirmed")
	ring.actions.place = Place.new()
	ring.actions.is_android = false
	ring.act("allow_all")
	ring.actions._on_fix(15.3, 20.3, 100.0, 6.0, 0)
	out = ring.tick(2000)
	check(out.levels[1] >= 0.5 and out.open[1], "a first coarse stay feeds seeking through its cells")
	check(not out.open[2], "the walk's arousal opening lasts about one 1 s beat on this cadence")
	var count: int = ring.receipts.records.size()
	ring.actions._on_fix(15.3, 20.3, 100.0, 6.0, 0)
	ring.tick(3000)
	check(ring.receipts.records.size() == count, "repeated fixes in the first stay do not feed twice")
	ring.actions._on_fix(15.4, 20.4, 100.0, 6.0, 0)
	ring.tick(4000)
	ring.actions._on_fix(15.3, 20.3, 100.0, 6.0, 0)
	ring.tick(5000)
	check(ring.receipts.records.size() == count + 1, "another new cell feeds once; returning to a visited cell does not")
	for saved: Dictionary in ring.receipts.records:
		if saved.act == "new place":
			check(String(saved.completion_id).trim_prefix("place:").length() == 64, "place completion uses a random token, not coarse coordinates")
	check(ring.actions.commit(slept[0], 5000).fed, "the sensed night takes the common durable feed route")
	out = ring.tick(6000)
	check(out.levels[3] >= 0.5 and out.open[3], "observed still night opens calm through its own cells")
	check(out.last_feeds[0].act == "night" and (int(out.me_today) & 14) == 14, "tick last feeds and Me today carry walk, place and night")
	ring.close(); ring = null
	check(Scratch.remove(dir), "scratch removed")
	quit(1 if failed else 0)
