extends SceneTree
## (lb1) Live's body reading from fixed landmark sets in the plugin's own format
## (IxBody pose_seen: 33 x (x, y, z, visibility), world metres from the hip
## midpoint, y down; face_seen: conf, smile, surprise, blink). The landmark sets
## are COMPUTED from a head-and-shoulders geometry (shoulders 0.36 m apart, the
## ears 0.16 m over the shoulder line through a neck that pitches forward or
## rolls sideways), never typed in as numbers or taken from a fake model.
const BodyRead = preload("res://scripts/logic/senses/body_read.gd")
const CleanScript = preload("res://scripts/logic/mesh/clean.gd")
const SHOULDER_HALF: float = 0.18
const NECK: float = 0.16
const SEEN: float = 0.95
## A phone held at the face does not see the hips and legs.
const UNSEEN_VIS: float = 0.1
var failed: bool = false


func _initialize() -> void:
	_posture()
	_mood()
	_figure()
	_summary()
	quit(1 if failed else 0)


## The world pose of a person whose head pitches forward by `pitch` degrees
## (toward the phone) and rolls sideways by `roll`, with the shoulder line
## rolled by `shoulders` degrees; `hidden` landmark indices are not seen.
static func pose(pitch: float, roll: float, shoulders: float, hidden: Array = []) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(BodyRead.POSE_FLOATS)
	var mid := Vector2(0.0, -0.50)
	var sr_dir := Vector2.RIGHT.rotated(deg_to_rad(shoulders))
	var p: float = deg_to_rad(pitch)
	var r: float = deg_to_rad(roll)
	# The ear midpoint: the neck's length, rolled to the side and foreshortened by the pitch.
	var head := mid + Vector2(NECK * sin(r), -NECK * cos(r) * cos(p))
	var across := Vector2.RIGHT.rotated(r)
	var down := Vector2.DOWN.rotated(r)
	var pts: Dictionary = {
		BodyRead.SHOULDER_L: mid + sr_dir * SHOULDER_HALF, BodyRead.SHOULDER_R: mid - sr_dir * SHOULDER_HALF,
		BodyRead.EAR_L: head + across * 0.075, BodyRead.EAR_R: head - across * 0.075,
		BodyRead.EYE_L: head + across * 0.032, BodyRead.EYE_R: head - across * 0.032,
		BodyRead.NOSE: head + down * 0.035,
		BodyRead.MOUTH_L: head + across * 0.025 + down * 0.075, BodyRead.MOUTH_R: head - across * 0.025 + down * 0.075,
	}
	for i in range(BodyRead.POSE_POINTS):
		var at: Vector2 = pts.get(i, Vector2(0.0, 0.3))
		out[i * 4] = at.x
		out[i * 4 + 1] = at.y
		out[i * 4 + 2] = -NECK * sin(p) if pts.has(i) and i < BodyRead.SHOULDER_L else 0.0
		out[i * 4 + 3] = SEEN if pts.has(i) and not hidden.has(i) else UNSEEN_VIS
	return out


func _posture() -> void:
	var up: Dictionary = BodyRead.posture(pose(0.0, 0.0, 0.0))
	check(String(up.get("word", "")) == BodyRead.UPRIGHT and absf(float(up.head) - NECK / (2.0 * SHOULDER_HALF)) < 0.001
		and float(up.upright) > 0.9 and float(up.conf) > 0.9, "sitting up: upright, ears 0.44 shoulder widths high %s" % str(up))
	check(String(BodyRead.posture(pose(40.0, 0.0, 0.0)).get("word", "")) == BodyRead.UPRIGHT, "a head bowed 40 degrees still reads upright")
	var slump: Dictionary = BodyRead.posture(pose(60.0, 0.0, 0.0))
	check(String(slump.get("word", "")) == BodyRead.SLUMPED and float(slump.upright) < BodyRead.UPRIGHT_AT,
		"a head dropped 60 degrees toward the phone: slumped %s" % str(slump))
	check(String(BodyRead.posture(pose(50.0, 0.0, 0.0)).get("word", "")) == BodyRead.SLUMPED, "50 degrees forward is past the bound: slumped")
	check(String(BodyRead.posture(pose(0.0, 25.0, 0.0)).get("word", "")) == BodyRead.TILTED, "a head leaned 25 degrees to one side: tilted")
	check(String(BodyRead.posture(pose(0.0, 0.0, 15.0)).get("word", "")) == BodyRead.TILTED, "shoulders 15 degrees off level: tilted")
	check(String(BodyRead.posture(pose(0.0, 5.0, 5.0)).get("word", "")) == BodyRead.UPRIGHT, "a few degrees of lean is not a tilt")
	check(BodyRead.posture(pose(0.0, 0.0, 0.0, [BodyRead.SHOULDER_R])).is_empty(), "a hidden shoulder: the frame does not say")
	check(BodyRead.posture(pose(0.0, 0.0, 0.0, [BodyRead.EAR_L, BodyRead.EAR_R, BodyRead.NOSE])).is_empty(), "no head seen: the frame does not say")
	var nose: Dictionary = BodyRead.posture(pose(0.0, 0.0, 0.0, [BodyRead.EAR_L]))
	check(String(nose.get("word", "")) == BodyRead.UPRIGHT and absf(float(nose.head) - (NECK - 0.035) / (2.0 * SHOULDER_HALF)) < 0.001,
		"one ear hidden: the nose stands for the head")
	check(BodyRead.posture(PackedFloat32Array([0.0, 0.0, 0.0, 1.0])).is_empty(), "a short array is not a pose")
	var nan_pose: PackedFloat32Array = pose(0.0, 0.0, 0.0)
	nan_pose[BodyRead.SHOULDER_L * 4] = NAN
	check(BodyRead.posture(nan_pose).is_empty(), "a non-finite landmark is not seen")


func _mood() -> void:
	check(BodyRead.mood(0.7, 0.1, 0.05) == BodyRead.SMILE, "mouth corners up: smile")
	check(BodyRead.mood(0.1, 0.6, 0.1) == BodyRead.SURPRISE, "brows up or jaw open: surprise")
	check(BodyRead.mood(0.6, 0.6, 0.1) == BodyRead.SURPRISE, "as strong as the smile: surprise first (the prototype's order)")
	check(BodyRead.mood(0.9, 0.9, 0.8) == BodyRead.EYES_SHUT, "eyes shut wins over the mouth")
	check(BodyRead.mood(0.2, 0.2, 0.1) == BodyRead.NEUTRAL, "a resting face (blendshapes idle near 0.1-0.2): neutral")
	check(BodyRead.mood(BodyRead.EXPR_MIN, 0.0, 0.0) == BodyRead.SMILE and BodyRead.mood(BodyRead.EXPR_MIN - 0.01, 0.0, 0.0) == BodyRead.NEUTRAL,
		"the smile bound is the prototype's 0.4")


func _figure() -> void:
	var fig: Dictionary = BodyRead.figure(pose(0.0, 0.0, 0.0))
	check(fig.get("shoulder_l") == [-0.5, 0.0] and fig.get("shoulder_r") == [0.5, 0.0],
		"the figure is in shoulder widths, mirrored: the person's left on the left %s" % str(fig.get("shoulder_l")))
	check(absf(float(fig.ear_l[1]) + NECK / (2.0 * SHOULDER_HALF)) < 0.002 and float(fig.ear_l[0]) < 0.0, "the ears sit over the shoulders")
	var lines: Array = BodyRead.lines(fig)
	check(lines.size() == BodyRead.BONES.size() + 1, "every bone seen is a line, and the neck (%d)" % lines.size())
	var part: Dictionary = BodyRead.figure(pose(0.0, 0.0, 0.0, [BodyRead.MOUTH_L]))
	check(not part.has("mouth_l") and BodyRead.lines(part).size() == BodyRead.BONES.size(), "an unseen point is not drawn, nor its line")
	check(BodyRead.figure(pose(0.0, 0.0, 0.0, [BodyRead.SHOULDER_L])).is_empty(), "no figure without both shoulders")
	for word in [BodyRead.UPRIGHT, BodyRead.SLUMPED, BodyRead.TILTED]:
		var schematic: Dictionary = BodyRead.figure_of_word(word)
		check(BodyRead.lines(schematic).size() == 5, "a heard %s draws shoulders, the ear-eye line (3) and a neck" % word)
	check(BodyRead.figure_of_word(BodyRead.UNSEEN).is_empty(), "an unseen posture draws no figure")
	var heard_up: Array = BodyRead.figure_of_word(BodyRead.UPRIGHT).ear_l
	var heard_slump: Array = BodyRead.figure_of_word(BodyRead.SLUMPED).ear_l
	check(float(heard_up[1]) < float(heard_slump[1]), "the schematic's head stands higher for upright than for slumped")


func _summary() -> void:
	var s: Dictionary = BodyRead.summary(BodyRead.UPRIGHT, BodyRead.SMILE, 0.876, 1_800_000_000_000)
	check(s.keys().size() == 4 and absf(float(s.conf) - 0.88) < 0.0001 and BodyRead.summary_ok(s), "the summary: two words, conf, the instant")
	check(CleanScript.refusal(s) == "", "the summary passes the boundary check")
	var with_pose: Dictionary = s.duplicate()
	with_pose["pose"] = pose(0.0, 0.0, 0.0)
	check(CleanScript.refusal(with_pose) != "", "a pose array next to the summary is refused at the boundary")
	check(not BodyRead.summary_ok({"posture": "proud", "mood": "smile", "conf": 0.5, "at_ms": 1}), "an unknown posture word is refused")
	check(not BodyRead.summary_ok({"posture": "upright", "mood": "smile", "conf": 2.0, "at_ms": 1}), "a confidence above 1 is refused")
	check(not BodyRead.summary_ok({"posture": "unseen", "mood": "unseen", "conf": 0.5, "at_ms": 1}), "a summary that saw nothing is refused")
	check(not BodyRead.summary_ok({"posture": "upright", "mood": "smile", "conf": 0.5}), "a summary with no instant is refused")


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true
