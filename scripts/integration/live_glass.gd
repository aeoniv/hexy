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
##   hexy proof: remote_skeleton frames=<n> joints=<visible>/33 fps=<f> rect=<w>x<h>
##             (once a second while bodies arrive, and on the first)
##   hexy proof: live_control look=<x>,<y> state=<watching|away> expr=<word>
##             (when the look moves by 0.1 or more, at most twice a second, and on a state change)
##   hexy proof: live_control cheer smile=<value>
##
## (gd6, owner: "the whole body is Hexy's remote control"; "this small circle is flaw")
## NO camera picture and no small ring: the skeleton alone, lines and joints, no text, large
## behind Hexy across Live's whole disc (a child of the cube under its creature layer). The
## body sense is switched on while Live is in front and off when it leaves (no tap). Gestures
## (scripts/logic/body/body_remote.gd, the fixed starter set) fire the phone's own actions:
##   hexy proof: remote_gesture name=<g> conf=<c> range=<near|far>
##   hexy proof: remote_action name=<a> ok=<bool> why=<reason|->
##   hexy proof: remote_skeleton frames=<n> joints=<visible>/33 rect=<w>x<h>
##   hexy proof: remote_sense on=<bool> ok=<bool> why=<reason|->

const OverlayScript = preload("res://scripts/integration/skeleton_overlay.gd")
const BodySenseScript = preload("res://scripts/logic/body/body_sense.gd")
const PoseSenseScript = preload("res://scripts/logic/body/pose_sense.gd")
const ProofScript = preload("res://scripts/logic/floor/proof.gd")
const RemoteScript = preload("res://scripts/logic/body/body_remote.gd")

const LIVE_STATE: int = 2
const NOSE: int = 0
const PROOF_MS: int = 1000
const LOOK_MS: int = 500
const LOOK_STEP: float = 0.1

var overlay: Control = null
## The BodyLive bound (ring.actions.body); re-bound when it changes.
var body_live: Object = null
## Callables the view hands in: the model, the screen, the creature stage (each may be null).
var model_of: Callable = Callable()
var screen_of: Callable = Callable()
var stage_of: Callable = Callable()
## (gd6) the ring (act, buzz) and the net shell (chirp, song, shot); each may be null.
var ring_of: Callable = Callable()
var shell_of: Callable = Callable()
var remote: RefCounted = RemoteScript.new()
## Live's body sense: switched on by this screen (so switched off by it when Live leaves).
var _lit: bool = false
var _was_live: bool = false

var _skeletons: int = 0
var _proof_ms: int = -1
var _look_ms: int = -1
var _said_look: Vector2 = Vector2.INF
var _nose: Variant = null


func _ready() -> void:
	overlay = OverlayScript.new()
	overlay.name = "RemoteSkeleton"
	# fitted to Live's disc below, not anchored full-rect; no words on it
	overlay.set_anchors_preset(Control.PRESET_TOP_LEFT)
	overlay.set("hud", false)
	overlay.visible = false


func _exit_tree() -> void:
	if overlay != null and is_instance_valid(overlay) and overlay.get_parent() == null:
		overlay.free()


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
	bs.state_changed.connect(_on_body_state)
	bs.expression_changed.connect(_on_body_expression)
	ps.pose_changed.connect(_on_pose)
	ps.hand_changed.connect(_on_hand)


func _unbind() -> void:
	if body_live == null:
		return
	var bs: Object = body_live.get("body_sense")
	var ps: Object = body_live.get("pose_sense")
	if is_instance_valid(bs):
		if bs.state_changed.is_connected(_on_body_state):
			bs.state_changed.disconnect(_on_body_state)
		if bs.expression_changed.is_connected(_on_body_expression):
			bs.expression_changed.disconnect(_on_body_expression)
	if is_instance_valid(ps) and ps.pose_changed.is_connected(_on_pose):
		ps.pose_changed.disconnect(_on_pose)
	if is_instance_valid(ps) and ps.hand_changed.is_connected(_on_hand):
		ps.hand_changed.disconnect(_on_hand)
	body_live = null


## Whether Live is the face in front.
func live_now() -> bool:
	var m: Object = model_of.call() if model_of.is_valid() else null
	return m != null and int(m.get("state")) == LIVE_STATE


## Whether the skeleton is up: Live in front and the body sense on.
func shown() -> bool:
	return body_live != null and bool(body_live.get("on")) and live_now()


## Live's whole disc in the cube's own coordinates, or an empty rect with no cube.
func glass_rect() -> Rect2:
	var cube: Control = _cube()
	if cube == null or not cube.has_method("face_square"):
		return Rect2()
	return cube.call("face_square", LIVE_STATE)


func _cube() -> Control:
	var s: Object = screen_of.call() if screen_of.is_valid() else null
	if s == null:
		return null
	var cube: Variant = s.get("cube")
	return cube as Control if cube is Control else null


## The overlay lives in the cube, just under the creature layer: behind Hexy.
func _mount() -> void:
	var cube: Control = _cube()
	if cube == null or overlay == null or overlay.get_parent() == cube:
		return
	if overlay.get_parent() != null:
		overlay.get_parent().remove_child(overlay)
	cube.add_child(overlay)
	var cl: Variant = cube.get("creature_layer")
	if cl is Node:
		cube.move_child(overlay, (cl as Node).get_index())


## Live in front -> the body sense on; Live gone -> off again if this screen lit it.
func _sense(live: bool) -> void:
	if live == _was_live:
		return
	_was_live = live
	var ring: Object = ring_of.call() if ring_of.is_valid() else null
	if ring == null or not ring.has_method("act"):
		return
	if live:
		if body_live != null and bool(body_live.get("on")):
			return
		var r: Dictionary = ring.call("act", "body_sense", {"on": true})
		_lit = bool(r.get("ok", false)) and bool(r.get("on", false))
		ProofScript.raw("remote_sense on=true ok=%s why=%s" % [str(_lit).to_lower(), String(r.get("reason", "")) if String(r.get("reason", "")) != "" else "-"])
	elif _lit:
		_lit = false
		var r2: Dictionary = ring.call("act", "body_sense", {"on": false})
		ProofScript.raw("remote_sense on=false ok=%s why=-" % str(bool(r2.get("ok", false))).to_lower())


func _process(_delta: float) -> void:
	if overlay == null:
		return
	_sense(live_now())
	var up: bool = shown()
	var r: Rect2 = glass_rect() if up else Rect2()
	if up and r.size.x > 0.0:
		_mount()
		overlay.position = r.position
		overlay.size = r.size
		overlay.visible = true
		overlay.queue_redraw()
	else:
		overlay.visible = false
	if up:
		var fired: Dictionary = remote.tick(Time.get_ticks_msec())
		if not fired.is_empty():
			_fire(fired)


# ── what the original seams say ──────────────────────────────────────────────

## main.gd _on_body_deck_pose: the normalized body to the deck; same drop rule.
func _on_pose(_at_ns: int, _world: PackedFloat32Array, norm: PackedFloat32Array) -> void:
	if norm.size() != PoseSenseScript.POSE_FLOATS:
		return
	_nose = Vector2(norm[NOSE * 4], norm[NOSE * 4 + 1]) if norm[NOSE * 4 + 3] >= OverlayScript.VIS_FLOOR else null
	if overlay != null:
		overlay.set_pose(norm)
	remote.feed_pose(norm)
	_skeletons += 1
	var now: int = Time.get_ticks_msec()
	if _proof_ms < 0 or now - _proof_ms >= PROOF_MS:
		_proof_ms = now
		ProofScript.raw("live_skeleton frames=%d joints=%d/33 fps=%d picture=0" % [_skeletons,
			int(overlay.visible_joints()) if overlay != null else 0, int(round(float(overlay.fps()))) if overlay != null else 0])
		ProofScript.raw("remote_skeleton frames=%d joints=%d/33 fps=%d rect=%dx%d" % [_skeletons,
			int(overlay.visible_joints()) if overlay != null else 0, int(round(float(overlay.fps()))) if overlay != null else 0,
			int(overlay.size.x) if overlay != null else 0, int(overlay.size.y) if overlay != null else 0])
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


# ── the remote (gd6) ───────────────────────────────────────────────────────────

func _on_hand(_side: String, lms: PackedFloat32Array) -> void:
	remote.feed_hand(lms, Time.get_ticks_msec())


## A gesture taken: said, answered by Hexy (cheer: the hop), and the phone's action run.
func _fire(f: Dictionary) -> void:
	ProofScript.raw("remote_gesture name=%s conf=%.2f range=%s" % [String(f["name"]), float(f["conf"]), String(f["range"])])
	var st: Object = stage_of.call() if stage_of.is_valid() else null
	if st != null and st.has_method("cheer"):
		st.call("cheer")
	var r: Dictionary = run_action(String(f["action"]))
	ProofScript.raw("remote_action name=%s ok=%s why=%s" % [String(f["action"]), str(bool(r.get("ok", false))).to_lower(),
		String(r.get("reason", "")) if String(r.get("reason", "")) != "" else "-"])


## The phone's own actuators the port already has. No torch: the port has no torch door
## (no plugin call, no permission) and none is added here.
func run_action(action: String) -> Dictionary:
	var ring: Object = ring_of.call() if ring_of.is_valid() else null
	var shell: Object = shell_of.call() if shell_of.is_valid() else null
	match action:
		"vibrate":
			if ring == null or not ring.has_method("buzz"):
				return {"ok": false, "reason": "no ring"}
			return {"ok": bool(ring.call("buzz", 150)), "reason": ""}
		"sound":
			var cs: Variant = shell.get("chirp_sense") if shell != null else null
			if not (cs is Object) or not (cs as Object).has_method("emit_chirp"):
				return {"ok": false, "reason": "no speaker door"}
			var ok: bool = bool((cs as Object).call("emit_chirp"))
			return {"ok": ok, "reason": "" if ok else "no chirp plugin"}
		"song", "photo":
			if shell == null or not shell.has_method("tap"):
				return {"ok": false, "reason": "the mesh is off"}
			return shell.call("tap", "song" if action == "song" else "shot")
		"rest":
			if shell == null or not shell.has_method("running"):
				return {"ok": true, "reason": "nothing running"}
			var stopped: Array = []
			for feat: String in ["song", "shot"]:
				if bool(shell.call("running", feat)):
					shell.call("tap", feat)
					stopped.append(feat)
			return {"ok": true, "reason": ("stopped " + ",".join(stopped)) if not stopped.is_empty() else "nothing running"}
	return {"ok": false, "reason": "no such action"}
