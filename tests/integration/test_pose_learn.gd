extends SceneTree
## (b176, owner: "Learn body must learn custom body poses") A custom BODY POSE (the whole
## skeleton held, not the hand) learned through the same fly-brain FlySkillMemory path as
## the own gesture: three held rounds, a name, an action, saved with kind "pose".
const FlyConnectomeScript = preload("res://scripts/logic/brain/fly_connectome.gd")
const Features = preload("res://scripts/logic/body/gesture_features.gd")
const GestureSkill = preload("res://scripts/integration/gesture_skill.gd")
const RemoteMap = preload("res://scripts/logic/body/remote_map.gd")
const Isolate = preload("res://tests/integration/support/isolate.gd")
const TOY_PACK: String = "res://tests/golden/ffbrain-toy-pack"
const MAP: String = "user://test_pose_remote.json"

var failed: bool = false


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	failed = failed or not ok


## A standing body; "arms_up": both wrists above the head; "wobble" moves the arms by ph.
func _pose(kind: String, centre: Vector2, sc: float, ph: float = 0.0) -> PackedFloat32Array:
	var pts: Dictionary = {0: Vector2(0, -0.7), 11: Vector2(0.5, 0), 12: Vector2(-0.5, 0),
		13: Vector2(0.65, 0.8), 14: Vector2(-0.65, 0.8), 15: Vector2(0.7, 1.6), 16: Vector2(-0.7, 1.6),
		23: Vector2(0.3, 1.8), 24: Vector2(-0.3, 1.8), 25: Vector2(0.3, 2.8), 26: Vector2(-0.3, 2.8),
		27: Vector2(0.3, 3.8), 28: Vector2(-0.3, 3.8)}
	if kind == "arms_up":
		pts[13] = Vector2(0.6, -0.8)
		pts[14] = Vector2(-0.6, -0.8)
		pts[15] = Vector2(0.5, -1.6)
		pts[16] = Vector2(-0.5, -1.6)
	if kind == "wobble":
		pts[15] = Vector2(0.7 + sin(ph * TAU) * 1.2, 1.6 - cos(ph * TAU) * 1.5)
	var out := PackedFloat32Array()
	out.resize(33 * 4)
	for i in range(33):
		var q: Vector2 = centre + pts.get(i, Vector2.ZERO) * sc
		out[i * 4] = q.x
		out[i * 4 + 1] = q.y
		out[i * 4 + 3] = 0.9 if pts.has(i) else 0.1
	return out


func _initialize() -> void:
	var iso: Array = Isolate.paths("pose")
	RemoteMap.path = MAP
	if FileAccess.file_exists(MAP):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(MAP))
	RemoteMap.reset_cache()
	FlyConnectomeScript.override_pack_dir = TOY_PACK
	# features: shift and scale do not change a pose
	var a: PackedFloat32Array = Features.pose_still(_pose("arms_up", Vector2(0.5, 0.3), 0.1))
	var b: PackedFloat32Array = Features.pose_still(_pose("arms_up", Vector2(0.3, 0.2), 0.06))
	var same: bool = true
	for i in range(Features.STATIC_C):
		same = same and absf(a[i] - b[i]) < 1e-3
	check(same, "the pose channels are the same shifted and scaled")
	check(a[1] < 0.0 and a[8] != 0.0 and a[12] > 0.0, "wrists above the hips read up; knees and ankles are in the pose")
	var c: PackedFloat32Array = Features.pose_still(_pose("stand", Vector2(0.5, 0.3), 0.1))
	check(absf(a[1] - c[1]) > 1.0, "arms up and standing are different poses")
	# judge: a held pose passes, a moving body is told to hold
	var held: Array = []
	var moving: Array = []
	var prev := PackedFloat32Array()
	var prev2 := PackedFloat32Array()
	for k in range(GestureSkill.T):
		var r: PackedFloat32Array = Features.pose_row(_pose("arms_up", Vector2(0.5, 0.3), 0.1), prev, 1.0 / 16.0)
		held.append(r)
		prev = r
		var r2: PackedFloat32Array = Features.pose_row(_pose("wobble", Vector2(0.5, 0.3), 0.1, float(k) / 16.0), prev2, 1.0 / 16.0)
		moving.append(r2)
		prev2 = r2
	check(bool(GestureSkill.judge_pose(held).ok), "a held pose is an example")
	check(not bool(GestureSkill.judge_pose(moving).ok) and String(GestureSkill.judge_pose(moving).why) == "hold the pose still", "a moving body is asked to hold still")
	check(String(GestureSkill.judge(held).why) == "nothing moved", "the gesture rule alone refused a still pose (why poses need their own rounds)")
	# the rounds
	var gs: RefCounted = GestureSkill.new()
	var r0: Dictionary = gs.begin(0, "pose")
	check(bool(r0.ok) and gs.mode == "pose", "the pose rounds start on the fly-brain memory (%s)" % str(r0))
	var t: int = 0
	while gs.learning() and gs.phase != "name" and t < 60000:
		gs.feed_pose(_pose("arms_up", Vector2(0.5, 0.3), 0.1), t)
		gs.sample(t)
		gs.learn_tick(t)
		t += 31
	check(gs.phase == "name" and (gs.examples as Array).size() == GestureSkill.ROUNDS, "three held rounds caught, then the name (%s, %d, %s)" % [gs.phase, (gs.examples as Array).size(), gs.why])
	check(int(gs.pose_sign) >= 0 and (int(gs.pose_sign) >> 3) & 1 == 1, "(b176) the held pose has Havata's sign, shoulder line yang for arms up (%d)" % int(gs.pose_sign))
	var HS = load("res://scripts/logic/body/havata_sign.gd")
	var st: Dictionary = HS.lines(_pose("stand", Vector2(0.5, 0.3), 0.1))
	check(int(st.lines[3]) == 0 and int(st.lines[1]) == 1, "standing: shoulder yin, knee yang (straight) %s" % str(st.lines))
	gs.set_name("arms up")
	var sv: Dictionary = gs.save("sound")
	check(bool(sv.ok) and String((RemoteMap.customs()[String(sv.id)] as Dictionary).get("kind", "")) == "pose" and int((RemoteMap.customs()[String(sv.id)] as Dictionary).get("sign", -1)) == int(gs.pose_sign), "saved as a pose with its action (%s)" % str(sv))
	check(((RemoteMap.customs()[String(sv.id)] as Dictionary).get("columns", []) as Array).size() > 0, "its fly-brain columns are kept")
	RemoteMap.reset_cache()
	if FileAccess.file_exists(MAP):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(MAP))
	RemoteMap.path = RemoteMap.DEFAULT_PATH
	RemoteMap.reset_cache()
	FlyConnectomeScript.override_pack_dir = ""
	Isolate.clean(iso)
	quit(1 if failed else 0)
