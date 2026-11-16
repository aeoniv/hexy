extends Node
## (port batch 3) 02 LIVE: THE BODY ON THE GLASS, AND THE BODY DRIVING HEXY.
##
## Glue only: every piece it holds is ix64-hexy's, copied verbatim, and wired here the way
## ix64-hexy wires them (main.gd _on_body_deck_asked / _on_body_deck_pose, mode_shell_wiring
## face_frame -> preview.show_jpeg, bar_wiring preview.tick / want / fit, sense_wiring
## _on_body_state / _on_body_expression):
##
##   picture   scripts/integration/picture_surface.gd: the front camera's face_frame JPEGs
##             (body_sense.face_frame, sent only while the body is held open and the picture
##             gate is on), mirrored, taken down 500 ms after the last frame.
##   skeleton  scripts/integration/skeleton_overlay.gd (body_deck.gd without its fill): the
##             33 landmarks in NORMALIZED image space (pose_sense.pose_changed's third array).
##   glass     the original fits both to "where the creature stands"; on the port's Live the
##             creature fills the disc, so they are fitted to the body ring (8 o'clock, the
##             face's body_centre(0), BODY_R of the disc): the camera and the skeleton where
##             the port drew its schematic of the same pose, Hexy left in view. Shown only
##             while Live is the face in front and the body sense is on.
##   Hexy      watching -> hexy.glance at the person, away -> glance home, smile -> cheer:
##             on the port's stage (scripts/creature/stage.gd glance / cheer). The glance's
##             point is the person's nose on the mirrored glass (the original glanced at the
##             top of the screen, where the front camera sits; here the camera's own reading
##             of where the person is, so moving the body turns Hexy).
##
## Proof lines (logcat):
##   hexy proof: live_skeleton frames=<n> joints=<visible>/33 fps=<f> picture=<frames>
##             (once a second while bodies arrive, and on the first)
##   hexy proof: live_control look=<x>,<y> state=<watching|away> expr=<word>
##             (when the look moves by 0.1 or more, at most twice a second, and on a state change)
##   hexy proof: live_control cheer smile=<value>

const PictureScript = preload("res://scripts/integration/picture_surface.gd")
const OverlayScript = preload("res://scripts/integration/skeleton_overlay.gd")
const BodySenseScript = preload("res://scripts/logic/body/body_sense.gd")
const PoseSenseScript = preload("res://scripts/logic/body/pose_sense.gd")
const ProofScript = preload("res://scripts/logic/floor/proof.gd")
const FaceLive = preload("res://ui/faces/face_live.gd")

const LIVE_STATE: int = 2
const NOSE: int = 0
const PROOF_MS: int = 1000
const LOOK_MS: int = 500
const LOOK_STEP: float = 0.1

var picture: CanvasLayer = null
var overlay: Control = null
## The BodyLive bound (ring.actions.body); re-bound when it changes.
var body_live: Object = null
## Callables the view hands in: the model, the screen, the creature stage (each may be null).
var model_of: Callable = Callable()
var screen_of: Callable = Callable()
var stage_of: Callable = Callable()

var _skeletons: int = 0
var _proof_ms: int = -1
var _look_ms: int = -1
var _said_look: Vector2 = Vector2.INF
var _nose: Variant = null


func _ready() -> void:
	picture = PictureScript.new()
	add_child(picture)
	overlay = OverlayScript.new()
	# the overlay is fitted to the glass rect below, not anchored full-rect
	overlay.set_anchors_preset(Control.PRESET_TOP_LEFT)
	overlay.visible = false
	picture.add_child(overlay)


## Follow ring.actions.body: connect its original seams' signals once per BodyLive.
func bind(p_body_live: Object) -> void:
	if p_body_live == body_live:
		return
	_unbind()
	body_live = p_body_live
	if body_live == null:
		return
	var bs: Object = body_live.get("body_sense")
	var ps: Object = body_live.get("pose_sense")
	if bs == null or ps == null:
		body_live = null
		return
	bs.face_frame.connect(_on_face_frame)
	bs.state_changed.connect(_on_body_state)
	bs.expression_changed.connect(_on_body_expression)
	ps.pose_changed.connect(_on_pose)


func _unbind() -> void:
	if body_live == null:
		return
	var bs: Object = body_live.get("body_sense")
	var ps: Object = body_live.get("pose_sense")
	if is_instance_valid(bs):
		if bs.face_frame.is_connected(_on_face_frame):
			bs.face_frame.disconnect(_on_face_frame)
		if bs.state_changed.is_connected(_on_body_state):
			bs.state_changed.disconnect(_on_body_state)
		if bs.expression_changed.is_connected(_on_body_expression):
			bs.expression_changed.disconnect(_on_body_expression)
	if is_instance_valid(ps) and ps.pose_changed.is_connected(_on_pose):
		ps.pose_changed.disconnect(_on_pose)
	body_live = null


## Whether the glass is up: Live in front and the body sense on.
func shown() -> bool:
	var m: Object = model_of.call() if model_of.is_valid() else null
	return body_live != null and bool(body_live.get("on")) and m != null and int(m.get("state")) == LIVE_STATE


## The body ring's square in viewport px, or an empty rect when Live's face is not up.
func glass_rect() -> Rect2:
	var s: Object = screen_of.call() if screen_of.is_valid() else null
	if s == null:
		return Rect2()
	var cube: Variant = s.get("cube")
	if not (cube is Control):
		return Rect2()
	var face: Variant = (cube as Control).get("face")
	if not (face is Control) or not (face as Control).has_method("body_centre"):
		return Rect2()
	var sq: Rect2 = (cube as Control).call("face_square", LIVE_STATE)
	var c: Vector2 = (face as Control).call("body_centre", 0)
	var rr: float = FaceLive.BODY_R * float((face as Control).call("side")) / 2.0
	var at: Vector2 = (cube as Control).get_global_rect().position + sq.position + c
	return Rect2(at - Vector2(rr, rr), Vector2(rr, rr) * 2.0)


func _process(_delta: float) -> void:
	if picture == null:
		return
	var up: bool = shown()
	var r: Rect2 = glass_rect() if up else Rect2()
	if up and r.size.x > 0.0:
		picture.fit(r)
		overlay.position = r.position
		overlay.size = r.size
		overlay.visible = true
		picture.visible = true
	else:
		overlay.visible = false
		picture.visible = false
		if picture.source() != "":
			picture.clear()
	picture.want(up)
	picture.tick(Time.get_ticks_msec())
	if overlay.visible:
		overlay.queue_redraw()


# ── what the original seams say ──────────────────────────────────────────────

## mode_shell_wiring: m.body.face_frame -> m.preview.show_jpeg(FACE, jpeg).
func _on_face_frame(jpeg: PackedByteArray, _w: int, _h: int) -> void:
	if shown():
		picture.show_jpeg(PictureScript.FACE, jpeg)


## main.gd _on_body_deck_pose: the normalized body to the deck; same drop rule.
func _on_pose(_at_ns: int, _world: PackedFloat32Array, norm: PackedFloat32Array) -> void:
	if norm.size() != PoseSenseScript.POSE_FLOATS:
		return
	_nose = Vector2(norm[NOSE * 4], norm[NOSE * 4 + 1]) if norm[NOSE * 4 + 3] >= OverlayScript.VIS_FLOOR else null
	if overlay != null:
		overlay.set_pose(norm)
	_skeletons += 1
	var now: int = Time.get_ticks_msec()
	if _proof_ms < 0 or now - _proof_ms >= PROOF_MS:
		_proof_ms = now
		ProofScript.raw("live_skeleton frames=%d joints=%d/33 fps=%d picture=%d" % [_skeletons,
			int(overlay.visible_joints()) if overlay != null else 0, int(round(float(overlay.fps()))) if overlay != null else 0,
			int(picture.frames_from(PictureScript.FACE)) if picture != null else 0])
	var bs: Object = body_live.get("body_sense") if body_live != null else null
	if bs != null and String(bs.state()) == BodySenseScript.STATE_WATCHING:
		_glance(false)


## sense_wiring _on_body_state: away -> glance home; watching -> glance at the person.
func _on_body_state(state: String, _conf: float) -> void:
	_glance(true, state)


## sense_wiring _on_body_expression: a smile is answered, once, with the hop a poke gets.
func _on_body_expression(expr: String, value: float) -> void:
	if expr != BodySenseScript.EXPR_SMILE:
		return
	var st: Object = stage_of.call() if stage_of.is_valid() else null
	if st != null and st.has_method("cheer"):
		st.call("cheer")
	ProofScript.raw("live_control cheer smile=%.2f" % value)


## The look: zero while nobody is watching; else toward the nose on the mirrored glass
## (x: 1 - nose.x, as the skeleton draws it), or the top of the glass with no nose.
func look_now() -> Vector2:
	var bs: Object = body_live.get("body_sense") if body_live != null else null
	if bs == null or String(bs.state()) != BodySenseScript.STATE_WATCHING:
		return Vector2.ZERO
	if _nose == null:
		return Vector2(0.0, -1.0)
	var n: Vector2 = _nose
	return Vector2(((1.0 - n.x) - 0.5) * 2.0, (n.y - 0.5) * 2.0).limit_length(1.0)


func _glance(force: bool, state: String = "") -> void:
	var st: Object = stage_of.call() if stage_of.is_valid() else null
	var to: Vector2 = look_now()
	if st != null and st.has_method("glance"):
		st.call("glance", to)
	var now: int = Time.get_ticks_msec()
	if force or (_said_look == Vector2.INF) or (to.distance_to(_said_look) >= LOOK_STEP and (now - _look_ms) >= LOOK_MS):
		_said_look = to
		_look_ms = now
		var bs: Object = body_live.get("body_sense") if body_live != null else null
		ProofScript.raw("live_control look=%.2f,%.2f state=%s expr=%s" % [to.x, to.y,
			state if state != "" else (String(bs.state()) if bs != null else "-"),
			String(bs.expression()) if bs != null else "-"])
