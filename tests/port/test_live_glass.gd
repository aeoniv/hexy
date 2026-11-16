extends SceneTree
## (port batch 3) 02 LIVE: the original body seams wired into the port, end to end with an IxBody
## stand-in: the ring's handle opens the camera in ix64-hexy's own order (main.gd _borrow_the_eye),
## the pose's normalized landmarks reach the original skeleton overlay, the front camera's JPEG
## reaches the original picture surface, a face moves Hexy (glance) and a smile makes it hop
## (cheer), and the off switch gives everything back. Ambient evidence is wired through the
## brain's feed door (source pin, the way the originals pin their wiring).
const BodyLive = preload("res://scripts/integration/body_live.gd")
const LiveGlass = preload("res://scripts/integration/live_glass.gd")
const BodySense = preload("res://scripts/logic/body/body_sense.gd")
const PoseSense = preload("res://scripts/logic/body/pose_sense.gd")
const Picture = preload("res://scripts/integration/picture_surface.gd")
const ProofScript = preload("res://scripts/logic/floor/proof.gd")
const IxBodyAdapterScript = preload("res://scripts/logic/senses/adapters/ixbody_adapter.gd")
const StageScript = preload("res://scripts/creature/stage.gd")

var failed: bool = false


class FakeBody extends RefCounted:
	signal face_seen(conf: float, smile: float, surprise: float, blink: float)
	signal face_gone()
	signal face_frame(jpeg: PackedByteArray, w: int, h: int)
	signal preview_frame(jpeg: PackedByteArray)
	signal pose_seen(at_ns: int, world: PackedFloat32Array, norm: PackedFloat32Array)
	signal hand_seen(side: String, lms: PackedFloat32Array)
	signal body_fault(why: String)
	var calls: Array = []
	func plugin_version() -> String:
		return IxBodyAdapterScript.REQUIRES
	func available() -> bool:
		return true
	func has_camera_permission() -> bool:
		return true
	func start() -> void:
		calls.append("start")
	func stop() -> void:
		calls.append("stop")
	func is_running() -> bool:
		return true
	func pose_set(on: bool) -> bool:
		calls.append("pose_set")
		return on
	func gesture_every(_n: int) -> void:
		calls.append("gesture_every")
	func face_preview_set(_on: bool) -> void:
		calls.append("face_preview_set")
	func face_hold(_on: bool) -> void:
		calls.append("face_hold")
	func pose_stats() -> String:
		return "0/0/0/0"


class FakeModel extends RefCounted:
	var state: int = 2


class FakeStage extends RefCounted:
	var looks: Array = []
	var cheers: int = 0
	func glance(to: Vector2) -> void:
		looks.append(to)
	func cheer() -> void:
		cheers += 1


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true


func _initialize() -> void:
	_run.call_deferred()


## A standing body in normalized image space; the nose at (nx, 0.2).
func _norm(nx: float) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(PoseSense.POSE_FLOATS)
	for i in range(PoseSense.POSE_POINTS):
		out[i * 4] = 0.5
		out[i * 4 + 1] = 0.2 + float(i) * 0.02
		out[i * 4 + 2] = 0.0
		out[i * 4 + 3] = 1.0
	out[0] = nx
	out[1] = 0.2
	return out


func _said(prefix: String) -> bool:
	for l: Variant in ProofScript.tail:
		if String(l).begins_with(prefix):
			return true
	return false


func _run() -> void:
	Consents.store = null
	var cam := FakeBody.new()
	var bl = BodyLive.new(null, cam)
	check(bl.body_sense is BodySense and bl.pose_sense is PoseSense, "BodyLive holds the original body and pose seams")

	# The glass, bound to this BodyLive, with Live in front and a stand-in creature.
	var model := FakeModel.new()
	var stage := FakeStage.new()
	var glass = LiveGlass.new()
	glass.model_of = func() -> Object: return model
	glass.screen_of = func() -> Object: return null
	glass.stage_of = func() -> Object: return stage
	root.add_child(glass)
	glass.bind(bl)

	# On: the original order (hold_open: start, face_hold; set_face_preview; pose.set_on).
	var turned: Dictionary = bl.switch(true, 1000, "")
	check(bool(turned.ok) and bool(bl.on), "the handle turns the body sense on")
	check(cam.calls == ["start", "face_hold", "face_preview_set", "pose_set"],
		"the camera opens in ix64-hexy's own order: %s" % str(cam.calls))
	check(bl.body_sense.held_open() and bl.body_sense.open_holders() == [BodyLive.HOLD],
		"the front lens is held open under the body screen's name")
	check(bl.pose_sense.on(), "the pose lane is on")
	check(glass.shown(), "Live in front and the sense on: the glass is up")

	# A face arrives: Hexy glances at the person; the nose left of centre on the camera is
	# right of centre on the mirrored glass.
	ProofScript.tail.clear()
	cam.face_seen.emit(0.9, 0.1, 0.1, 0.05)
	check(String(bl.body_sense.state()) == BodySense.STATE_WATCHING, "the original body seam reads watching")
	check(stage.looks.size() >= 1 and stage.looks[-1] == Vector2(0.0, -1.0),
		"watching with no body yet: Hexy glances at the top of the glass, as the original (%s)" % str(stage.looks))
	cam.pose_seen.emit(123, PoseSense.mock_pose(), _norm(0.3))
	check(glass.overlay.bodies_seen() == 1 and glass.overlay.visible_joints() == 33,
		"the normalized body reaches the original skeleton overlay")
	check(_said("hexy proof: live_skeleton frames=1 joints=33/33"), "the skeleton's proof line is said")
	var lk: Vector2 = stage.looks[-1]
	check(is_equal_approx(lk.x, 0.4) and is_equal_approx(lk.y, -0.6),
		"moving the body moves Hexy: the glance follows the nose on the mirrored glass (%s)" % str(lk))
	check(_said("hexy proof: live_control look="), "the control's proof line is said")
	cam.pose_seen.emit(124, PoseSense.mock_pose(), _norm(0.7))
	check(is_equal_approx((stage.looks[-1] as Vector2).x, -0.4), "the body moves the other way, Hexy turns the other way")

	# A smile: one hop.
	cam.face_seen.emit(0.9, 0.8, 0.1, 0.05)
	check(stage.cheers == 1 and _said("hexy proof: live_control cheer smile=0.80"), "a smile is answered with one hop (cheer)")
	cam.face_seen.emit(0.9, 0.85, 0.1, 0.05)
	check(stage.cheers == 1, "...once, on the transition, not per frame")

	# The front camera's JPEG reaches the original picture surface, mirrored.
	var img := Image.create(8, 6, false, Image.FORMAT_RGB8)
	img.fill(Color(0.2, 0.4, 0.6))
	cam.face_frame.emit(img.save_jpg_to_buffer(), 8, 6)
	check(glass.picture.frames_from(Picture.FACE) == 1 and glass.picture.mirrored(),
		"the front camera's picture is on the glass, mirrored")

	# The readings Live's ring draws come from the original seams.
	bl.poll(2000, false)
	var v: Dictionary = bl.view(2000)
	check(String(v.get("mood", "")) == "smile", "Live's mood word is body_sense's expression (%s)" % str(v.get("mood")))

	# The face leaves: Hexy glances home.
	cam.face_gone.emit()
	check(stage.looks[-1] == Vector2.ZERO, "away: Hexy glances home")

	# Off: the pose lane, the picture gate, the hold, then the camera; the glass comes down.
	cam.calls.clear()
	bl.switch(false, 3000, "")
	check(cam.calls == ["pose_set", "face_preview_set", "face_hold", "stop"],
		"off gives the eye back in the original's order: %s" % str(cam.calls))
	check(not bl.body_sense.held_open() and not bl.pose_sense.on() and not glass.shown(), "nothing is held and the glass is down")
	cam.face_frame.emit(img.save_jpg_to_buffer(), 8, 6)
	check(glass.picture.frames_from(Picture.FACE) == 1, "a frame after the switch is off is not drawn")

	# Another face: Live not in front, the glass stays down.
	bl.switch(true, 4000, "")
	model.state = 5
	check(not glass.shown(), "Live not in front: the glass is down")
	bl.switch(false, 5000, "")

	# The creature stage's own glance: the look turns the ball's heading by GLANCE_YAW.
	var st = StageScript.new()
	var base: float = float(st.ball.get("target_heading_yaw"))
	st.glance(Vector2(1.0, 0.0))
	check(is_equal_approx(float(st.ball.get("target_heading_yaw")), base + StageScript.GLANCE_YAW), "the stage turns the ball toward the look")
	st.glance(Vector2.ZERO)
	check(is_equal_approx(float(st.ball.get("target_heading_yaw")), base), "...and home again")
	# (as tests/creature/test_stage.gd: the stage is not freed by hand; freeing it outside the tree crashes the exit)

	# Ambient: the original sense, sampled on the ring's beat, its evidence through the feed door.
	var src: String = FileAccess.get_file_as_string("res://scripts/integration/actions.gd")
	check(src.contains("ambient.evidence.connect(_on_ambient)") and src.contains("ambient.sample(mag, not MotionSeamScript.off_screen, wall)")
		and src.contains("r.brain.feed(line, \"ambient\", source, _now_ms)"),
		"ambient: sampled once a second, its evidence fed to the brain (whose levels are the Hexy dial)")

	glass.queue_free()
	bl.close()
	quit(1 if failed else 0)
