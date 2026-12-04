extends SceneTree
## OWN TEST (gd6 gesture_learn, part 2, toy pack): reward + the Learn flow + Live chips.
## OWN TEST (gd6, owner: "teach your own gesture"): the person's own gesture, learned and
## recognised by the fly-brain mushroom body (skills.gd / FlySkillMemory), no DTW.
##   features    the 18 channels are the same when the body is shifted or scaled in the picture
##   learn       three synthetic examples of a circle drawn by the right hand -> one skill
##   match       the same circle (shifted, scaled, a little noise) fires after the hold;
##               a different motion (the left arm pumping) does not
##   reward      a "no" lowers the score of that window, a "yes" raises it (PAM / PPL1)
##   flow        Learn -> Body -> "+ new" through the face's own hit path, three rounds,
##               the name chip and the action chip from the chat; saved in the map's json,
##               shown in the gesture list with on / off and target
const ProofScript = preload("res://scripts/logic/floor/proof.gd")
const FlyConnectomeScript = preload("res://scripts/logic/brain/fly_connectome.gd")
const Features = preload("res://scripts/logic/body/gesture_features.gd")
const GestureSkill = preload("res://scripts/integration/gesture_skill.gd")
const RemoteMap = preload("res://scripts/logic/body/remote_map.gd")
const Ring = preload("res://scripts/integration/ring.gd")
const LearnPath = preload("res://tests/support/learn_path.gd")
const ScreenModel = preload("res://scripts/integration/screen_model.gd")
const Isolate = preload("res://tests/integration/support/isolate.gd")
const Face = preload("res://ui/faces/face_learn.gd")
const TOY_PACK: String = "res://tests/golden/ffbrain-toy-pack"
const REAL_PACK: String = "res://packs/ffbrain-flywire-v2"
const MAP: String = "user://test_gl_remote.json"
const RECEIPTS: String = "user://test_gl_receipts.json"

var failed: bool = false
var _rng := RandomNumberGenerator.new()


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	failed = failed or not ok


func _initialize() -> void:
	_rng.seed = 7
	var iso: Array = Isolate.paths("gl")
	RemoteMap.path = MAP
	if FileAccess.file_exists(MAP):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(MAP))
	RemoteMap.reset_cache()
	FlyConnectomeScript.override_pack_dir = TOY_PACK
	print("pack: ", FlyConnectomeScript.override_pack_dir)
	FlyConnectomeScript.override_pack_dir = TOY_PACK
	_test_reward()
	RemoteMap.reset_cache()
	if FileAccess.file_exists(MAP):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(MAP))
	_test_flow()
	FlyConnectomeScript.override_pack_dir = ""
	if FileAccess.file_exists(MAP):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(MAP))
	RemoteMap.path = RemoteMap.DEFAULT_PATH
	RemoteMap.reset_cache()
	Isolate.clean(iso)
	quit(1 if failed else 0)


# ── synthetic bodies ───────────────────────────────────────────────────────────

## A body at `centre`, shoulder width `sw`; `kind` circle (right hand draws a circle above the
## shoulder) / pump (left arm up and down) / still; `ph` 0..1 the gesture's phase.
func _pose(kind: String, ph: float, centre: Vector2, sw: float, noise: float = 0.0) -> PackedFloat32Array:
	var pts: Dictionary = {}
	var ls := Vector2(0.5, 0.0)
	var rs := Vector2(-0.5, 0.0)
	pts[0] = Vector2(0.0, -0.7)
	pts[11] = ls
	pts[12] = rs
	pts[13] = ls + Vector2(0.15, 0.8)
	pts[15] = ls + Vector2(0.2, 1.6)
	pts[14] = rs + Vector2(-0.15, 0.8)
	pts[16] = rs + Vector2(-0.2, 1.6)
	match kind:
		"circle":
			pts[14] = rs + Vector2(-0.6, -0.3)
			pts[16] = rs + Vector2(-0.6, -1.0) + Vector2(cos(ph * TAU), sin(ph * TAU)) * 0.45
		"pump":
			var up: float = 0.5 - 0.5 * cos(ph * TAU * 2.0)
			pts[13] = ls + Vector2(0.6, 0.6 - 1.2 * up)
			pts[15] = ls + Vector2(0.9, 1.2 - 2.6 * up)
	var out := PackedFloat32Array()
	out.resize(33 * 4)
	for i in range(33):
		var p: Vector2 = pts.get(i, Vector2(0.0, 2.0))
		p += Vector2(_rng.randfn(0.0, noise), _rng.randfn(0.0, noise))
		var q: Vector2 = centre + p * sw
		out[i * 4] = q.x
		out[i * 4 + 1] = q.y
		out[i * 4 + 2] = 0.0
		out[i * 4 + 3] = 0.9 if pts.has(i) else 0.1
	return out


func _hand(open: float, centre: Vector2, palm: float) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(21 * 3)
	for i in range(21):
		var f: int = maxi(0, (i - 1) / 4)
		var j: int = (i - 1) % 4 + 1 if i > 0 else 0
		var ang: float = -PI / 2.0 + (float(f) - 2.0) * 0.3
		var reach: float = float(j) * 0.5 * (open if j >= 3 else 1.0)
		var p: Vector2 = Vector2(cos(ang), sin(ang)) * reach * palm if i > 0 else Vector2.ZERO
		if i == 9:
			p = Vector2(0.0, -palm)
		out[i * 3] = centre.x + p.x
		out[i * 3 + 1] = centre.y + p.y
	return out


func _same(a: PackedFloat32Array, b: PackedFloat32Array, tol: float) -> bool:
	for i in range(a.size()):
		if absf(a[i] - b[i]) > tol:
			return false
	return true


func _test_features() -> void:
	check(Features.C == 18 and Features.NAMES.size() == Features.C, "C = 18 channels, each named")
	var a: PackedFloat32Array = Features.still(_pose("circle", 0.3, Vector2(0.5, 0.4), 0.2), _hand(1.0, Vector2(0.3, 0.3), 0.06))
	var b: PackedFloat32Array = Features.still(_pose("circle", 0.3, Vector2(0.3, 0.55), 0.12), _hand(1.0, Vector2(0.7, 0.6), 0.03))
	check(_same(a, b, 1e-4), "still channels: the same body shifted and scaled reads the same")
	var c: PackedFloat32Array = Features.still(_pose("pump", 0.25, Vector2(0.5, 0.4), 0.2), PackedFloat32Array())
	check(not _same(a, c, 0.1), "a different pose reads differently")
	var r0: PackedFloat32Array = Features.row(_pose("circle", 0.0, Vector2(0.5, 0.4), 0.2), PackedFloat32Array(), PackedFloat32Array(), 0.0625)
	var r1: PackedFloat32Array = Features.row(_pose("circle", 0.1, Vector2(0.5, 0.4), 0.2), PackedFloat32Array(), r0, 0.0625)
	var s0: PackedFloat32Array = Features.row(_pose("circle", 0.0, Vector2(0.2, 0.6), 0.1), PackedFloat32Array(), PackedFloat32Array(), 0.0625)
	var s1: PackedFloat32Array = Features.row(_pose("circle", 0.1, Vector2(0.2, 0.6), 0.1), PackedFloat32Array(), s0, 0.0625)
	check(_same(r1, s1, 1e-3) and absf(r1[16]) + absf(r1[17]) > 0.5, "velocities: scale/shift invariant, nonzero while moving")


## 2 s of `kind` at 30 fps into gs from `t0`; learn ticks when learning, else watch ticks.
func _play(gs: RefCounted, kind: String, t0: int, ms: int, centre: Vector2, sw: float, noise: float, fires: Array) -> int:
	var t: int = t0
	while t < t0 + ms:
		var ph: float = fmod(float(t - t0) / 2000.0, 1.0)
		gs.feed_pose(_pose(kind, ph, centre, sw, noise), t)
		gs.sample(t)
		if gs.learning():
			gs.learn_tick(t)
		else:
			var f: Dictionary = gs.watch_tick(t)
			if not f.is_empty():
				fires.append(f)
		t += 33
	return t


func _proof(prefix: String) -> Array:
	return ProofScript.tail.filter(func(l): return String(l).begins_with("hexy proof: " + prefix))


func _test_reward() -> void:
	var gs: RefCounted = GestureSkill.new()
	gs.adaptive = false
	gs.score_ms = 400  # the phone scores at 8 Hz; the desktop GDScript engine is slow, so fewer here
	var t: int = 1_000_000
	check(bool(gs.begin(t).ok) and String(gs.phase) == "armed", "begin: armed")
	var none: Array = []
	# rounds: the circle, a little noise each time; the gesture loops so any 2 s window is one circle
	var guard: int = 0
	while gs.learning() and String(gs.phase) != "name" and guard < 20:
		t = _play(gs, "circle", t, 1000, Vector2(0.5, 0.4), 0.2, 0.01, none)
		guard += 1
	check(String(gs.phase) == "name" and (gs.examples as Array).size() == 3, "three examples caught -> the name step (phase=%s why=%s)" % [gs.phase, gs.why])
	check(_proof("gesture_learn name=- round=").size() >= 3, "gesture_learn round proofs")
	gs.set_name("circle")
	var sv: Dictionary = gs.save("torch")
	check(bool(sv.ok) and RemoteMap.is_custom(String(sv.id)), "saved in the map: %s" % str(sv.get("line", "")))
	var e: Dictionary = RemoteMap.load_map()[RemoteMap.CUSTOM][String(sv.id)]
	check(String(e.name) == "circle" and String(e.action) == "torch" and bool(e.on) and (e.columns as Array).size() == 1,
		"the json holds name, action, on and the brain column")
	# the fire the person answers: the last live window of that circle
	t = _play(gs, "circle", t, 2000, Vector2(0.35, 0.55), 0.13, 0.015, [])
	gs.last_fire = {"id": String(sv.id), "name": "circle", "action": "torch", "window": GestureSkill.window_of(gs.rows)}
	# reward: "no" on that window lowers its score, "yes" raises it
	var win: PackedFloat32Array = gs.last_fire.window
	var sid: String = GestureSkill.skill_of(String(sv.id))
	var before: float = float(gs.skills.match_step(sid, 0, win, GestureSkill.C).s)
	var rn: Dictionary = gs.reward(false)
	var after_no: float = float(gs.skills.match_step(sid, 0, win, GestureSkill.C).s)
	check(bool(rn.ok) and after_no < before, "reward no (PPL1): s %.3f -> %.3f" % [before, after_no])
	gs.last_fire = {"id": String(sv.id), "name": "circle", "action": "torch", "window": win}
	var ry: Dictionary = gs.reward(true)
	var after_yes: float = float(gs.skills.match_step(sid, 0, win, GestureSkill.C).s)
	check(bool(ry.ok) and after_yes > after_no, "reward yes (PAM): s %.3f -> %.3f" % [after_no, after_yes])
	check(_proof("gesture_reward name=circle r=-1").size() == 1 and _proof("gesture_reward name=circle r=+1").size() == 1, "gesture_reward proofs")
	# a fresh instance (a restart) restores the saved column from the json and still knows it
	RemoteMap.reset_cache()
	var gs2: RefCounted = GestureSkill.new()
	check(gs2.watched() == [String(sv.id)], "restart: the own gesture restored from the json")
	var s2: Dictionary = gs2.skills.match_step(sid, 0, win, GestureSkill.C)
	check(bool(s2.ok) and absf(float(s2.s) - after_yes) < 1e-3, "restart: the same score (%.3f)" % float(s2.get("s", -1.0)))


func _test_flow() -> void:
	var t: int = 70_000_000
	var ring = Ring.new(RECEIPTS, Clock.fake(t))
	ring.config.autosave = false
	ring.tick(t)
	var m = ScreenModel.new()
	m.ring = ring
	m.update(ring.tick(t), t)
	m.turn_until_ms = 0
	m.go(4, t)
	m.turn_until_ms = 0
	m.update(ring.tick(t), t)
	var face: Control = Face.new()
	root.add_child(face)
	face.size = Vector2(400, 400)
	# (b205b, mock v7) the ring's "+" asks what to teach; "move" begins a new gesture's rounds
	m.ring_refresh()
	check(LearnPath.ring_ids(m) == ["+"], "Learn's ring: the + cell %s" % str(LearnPath.ring_ids(m)))
	m.face_tap({"do": "ring_cell", "id": "+"}, t)
	var asked: Array = (m.guide_view().chips as Array).map(func(c): return String(c.label))
	check(asked.has("move") and asked.has("pose"), "the + cell asks: move and pose among the answers %s" % str(asked))
	m.guide_pressed("move", t)
	var gs: RefCounted = GestureSkill.of(m)
	gs.adaptive = false
	check(String(gs.phase) == "armed" and String(m.guide_view().text).begins_with("Show your gesture now"), "+, move: Hexy says show your gesture now")
	var none: Array = []
	var guard: int = 0
	while String(gs.phase) != "name" and guard < 20:
		t = _play(gs, "circle", t, 1000, Vector2(0.5, 0.4), 0.2, 0.01, none)
		m._now_ms = t
		guard += 1
	check(String(gs.phase) == "name", "three rounds caught")
	var labels: Array = (m.guide_view().chips as Array).map(func(c): return String(c.label))
	check(labels.has("hello") and labels.has("back"), "name chips: %s" % str(labels))
	m.guide_pressed("hello", t)
	labels = (m.guide_view().chips as Array).map(func(c): return String(c.label))
	check(String(gs.phase) == "action" and labels.has("vibrate"), "action chips: %s" % str(labels))
	m.guide_pressed("vibrate", t)
	var cs: Dictionary = RemoteMap.customs()
	check(cs.size() == 1 and String(cs.values()[0].name) == "hello" and String(cs.values()[0].action) == "vibrate", "saved: hello -> vibrate")
	# (b205b) the gesture learned fills a cell on Learn's ring (before the +); its tap opens its settings
	m.face_tap({"do": "learn_remote", "set": "back"}, t)
	m.set_meta("learn_slot_open", "")
	m.ring_refresh()
	var own_id: String = String(cs.keys()[0])
	var rc: Array = m.ring_cells()
	check(rc.size() == 2 and String(rc[0].id) == own_id and String(rc[0].word) == "hello" and bool(rc[0].fill) and String(rc[1].id) == "+"
		and bool(cs[own_id].on) and String(cs[own_id].target) == "me", "the ring shows hello (on, this phone), then + %s" % str(rc))
	m.face_tap({"do": "ring_cell", "id": own_id}, t)
	labels = (m.guide_view().chips as Array).map(func(c): return String(c.label))
	check(labels.has("turn off") and labels.has("friend's phone") and labels.has("forget"), "own gesture chips like a built-in: %s" % str(labels))
	m.guide_pressed("turn off", t)
	check(not bool(RemoteMap.load_map()[RemoteMap.CUSTOM][own_id].on), "turn off saved")
	# Live: an answer chip after a fire feeds the reward
	m.set_meta("gesture_ask", {"name": "hello", "ms": t})
	gs.last_fire = {"id": own_id, "name": "hello", "action": "vibrate", "window": GestureSkill.window_of(gs.rows)}
	m.turn_until_ms = 0
	m.go(2, t)
	m.turn_until_ms = 0
	m._now_ms = t
	labels = (m.guide_view().chips as Array).map(func(c): return String(c.label))
	check(labels == ["yes", "no"], "Live: yes / no chips after a fire")
	m.guide_pressed("yes", t)
	check(_proof("gesture_reward name=hello r=+1").size() == 1, "Live yes -> reward +1")
	face.free()
	ring.close()
