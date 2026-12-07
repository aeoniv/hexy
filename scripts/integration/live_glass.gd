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
## (gd6 torch + friend) one arm up toggles the back flash (IxBody.torch_set); the chip
## "remote: me / friend" (shown on Live while a peer is linked) sends sound/vibrate/torch/photo
## to the nearest linked phone over the direct link (scripts/logic/mesh/remote_cmd.gd):
##   hexy proof: remote_torch on=<bool> ok=<bool> why=<reason|->
##   hexy proof: remote_send action=<a> to=<id|-> ok=<bool> why=<reason|->
##   hexy proof: remote_recv action=<a> from=<id> ok=<bool> why=<reason|->
## (gd6 live cleanup) Hexy RIDES THE CHEST: the creature's on-screen centre (cube_view
## creature_offset) follows the chest point -- the shoulders' midpoint, CHEST_DOWN of the way
## toward the hips' midpoint (or of a shoulder width down with no hips) -- on the mirrored glass,
## smoothed (FOLLOW_RATE per second); with no fresh body it returns to the disc's centre. No dial
## is drawn on Live (face_live.gd); the birth gates sit above the disc (cube_view.birth_plan).
##   hexy proof: live_layout hexy_at=<x,y> chest=<x,y|none> dials_drawn=<bool> birth=<kw.line/kw.line|none>
##             (once a second while Live is in front)

const OverlayScript = preload("res://scripts/integration/skeleton_overlay.gd")
const BodySenseScript = preload("res://scripts/logic/body/body_sense.gd")
const PoseSenseScript = preload("res://scripts/logic/body/pose_sense.gd")
const ProofScript = preload("res://scripts/logic/floor/proof.gd")
const RemoteScript = preload("res://scripts/logic/body/body_remote.gd")
const RemoteCmdScript = preload("res://scripts/logic/mesh/remote_cmd.gd")
const TeachModelScript = preload("res://scripts/integration/model/teach.gd")
const GestureSkillScript = preload("res://scripts/integration/gesture_skill.gd")
const LEARN_STATE: int = 4

const LIVE_STATE: int = 2
const RemoteMapCustoms = preload("res://scripts/logic/body/remote_map.gd")
const NOSE: int = 0
const PROOF_MS: int = 1000
const LOOK_MS: int = 500
const LOOK_STEP: float = 0.1
const L_SHOULDER: int = 11
const R_SHOULDER: int = 12
const L_HIP: int = 23
const R_HIP: int = 24
## How far below the shoulders the chest sits: a quarter of the way to the hips.
const CHEST_DOWN: float = 0.25
## The follow's rate (1/s): about 90% of the way in a quarter second.
const FOLLOW_RATE: float = 9.0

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
## (gd6) where a gesture lands: "me" (this phone) or "friend" (the nearest linked phone).
var target: String = "me"
var cmd: RefCounted = RemoteCmdScript.new()
## The torch door: an object with torch_set(on) -> String ("" ok); null -> the body adapter.
var torch_of: Callable = Callable()
var torch_lit: bool = false
var chip: Button = null
var _heard_on: Object = null
## Live's body sense: switched on by this screen (so switched off by it when Live leaves).
var _lit: bool = false
var _was_live: bool = false

var _skeletons: int = 0
var _proof_ms: int = -1
var _look_ms: int = -1
var _said_look: Vector2 = Vector2.INF
var _nose: Variant = null
## (gd6) The chest in normalized image space (null: no body), when it came, and Hexy's centre
## now in the cube's px (Vector2.INF until the first step).
var _chest: Variant = null
var _chest_ms: int = -1
var _hexy_at: Vector2 = Vector2.INF
var _layout_ms: int = -1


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
	# (b205c) Connect's remote cells send through this one sender (one seq per phone)
	var md: Object = model_of.call() if model_of.is_valid() else null
	if md != null and not md.has_meta("remote_send"):
		md.set_meta("remote_send", send_remote)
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
## (b205a3) Live in front, camera off: ask again every SENSE_RETRY_MS (boot)
const SENSE_RETRY_MS: int = 1500
var _sense_ms: int = -1000000


func _sense(live: bool) -> void:
	var now: int = Clock.now_ms()
	var body_up: bool = body_live != null and bool(body_live.get("on"))
	if live and _was_live and (body_up or now - _sense_ms < SENSE_RETRY_MS):
		return
	if not live and not _was_live:
		return
	var ring: Object = ring_of.call() if ring_of.is_valid() else null
	if ring == null or not ring.has_method("act"):
		return
	_was_live = live
	if live:
		if body_up:
			return
		_sense_ms = now
		var r: Dictionary = ring.call("act", "body_sense", {"on": true})
		_lit = bool(r.get("ok", false)) and bool(r.get("on", false))
		ProofScript.raw("remote_sense on=true ok=%s why=%s" % [str(_lit).to_lower(), String(r.get("reason", "")) if String(r.get("reason", "")) != "" else "-"])
	elif _lit:
		_lit = false
		var r2: Dictionary = ring.call("act", "body_sense", {"on": false})
		ProofScript.raw("remote_sense on=false ok=%s why=-" % str(bool(r2.get("ok", false))).to_lower())


func _process(delta: float) -> void:
	if overlay == null:
		return
	_sense(live_now() or _gesture_learning() or _board_wants())
	step(delta)
	_gesture_step()
	_practice_frame()
	var up: bool = shown()
	var r: Rect2 = glass_rect() if up else Rect2()
	if up and r.size.x > 0.0:
		_mount()
		overlay.position = r.position
		overlay.size = r.size
		_fit_disc(r)
		overlay.visible = true
		overlay.queue_redraw()
	else:
		overlay.visible = false
	_listen_remote()
	# (b205a3) no "remote: me" tag
	_chip(false, r)
	if up:
		var mm: Object = model_of.call() if model_of.is_valid() else null
		# (b205 A3) a shape held is found by doing: its first time lands it on the ring (and
		# switches it on, so this same hold fires it); while a stance practice runs, the stance wins
		var wins: bool = mm != null and mm.has_method("stance_wins") and bool(mm.call("stance_wins"))
		var held: String = remote.held(Clock.now_ms())
		if held != "" and mm != null and mm.has_method("command_found") and not (wins and RemoteMapCustoms.range_of(held) == "far"):
			mm.call("command_found", held)
		var fired: Dictionary = remote.tick(Clock.now_ms())
		if not fired.is_empty() and not (wins and String(fired.get("range", "")) == "far"):
			_fire(fired)


# ── what the original seams say ──────────────────────────────────────────────

## main.gd _on_body_deck_pose: the normalized body to the deck; same drop rule.
func _on_pose(_at_ns: int, _world: PackedFloat32Array, norm: PackedFloat32Array) -> void:
	if norm.size() != PoseSenseScript.POSE_FLOATS:
		return
	_nose = Vector2(norm[NOSE * 4], norm[NOSE * 4 + 1]) if norm[NOSE * 4 + 3] >= OverlayScript.VIS_FLOOR else null
	_chest = chest_norm(norm)
	_chest_ms = Clock.now_ms()
	if overlay != null:
		overlay.set_pose(norm)
	remote.feed_pose(norm, Clock.now_ms())
	var gsk: RefCounted = _gestures()
	if gsk != null:
		# (b210) every body its own instant: bodies delivered in one engine frame used to share a
		# stamp, and Teach's match (one frame per new stamp) dropped all but one of them
		var at: int = maxi(Clock.now_ms(), _pose_feed_ms + 1)
		_pose_feed_ms = at
		gsk.feed_pose(norm, at)
		# (b210) and Teach's match fed on the body's arrival, not on the next 15 Hz poll: Teach
		# ran at 2.6-3.9 fps while Live drew every body
		_practice_frame(true)
	_skeletons += 1
	var now: int = Clock.now_ms()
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
	var now: int = Clock.now_ms()
	if force or (_said_look == Vector2.INF) or (to.distance_to(_said_look) >= LOOK_STEP and (now - _look_ms) >= LOOK_MS):
		_said_look = to
		_look_ms = now
		var bs: Object = body_live.get("body_sense") if body_live != null else null
		ProofScript.raw("live_control look=%.2f,%.2f state=%s expr=%s" % [to.x, to.y,
			state if state != "" else (String(bs.state()) if bs != null else "-"),
			String(bs.expression()) if bs != null else "-"])


# ── the remote (gd6) ───────────────────────────────────────────────────────────

func _on_hand(_side: String, lms: PackedFloat32Array) -> void:
	remote.feed_hand(lms, Clock.now_ms())
	var gsk: RefCounted = _gestures()
	if gsk != null:
		gsk.feed_hand(lms, Clock.now_ms())


# ── (gd6 gesture_learn) the person's own gestures ─────────────────────────────

func _gestures() -> RefCounted:
	var m: Object = model_of.call() if model_of.is_valid() else null
	return GestureSkillScript.of(m) if m != null else null


## (b204) the board of the sign poses practising a stance (or a form running): the body sense on.
func _board_wants() -> bool:
	var m: Object = model_of.call() if model_of.is_valid() else null
	return m != null and (bool((load("res://scripts/integration/model/learn_board.gd") as GDScript).wants_body(m)) 		or bool(load("res://scripts/integration/model/practice_ring.gd").wants_body(m)))


## A new gesture's rounds run on Learn (the body sense is lit for them); leaving Learn stops them.
func _gesture_learning() -> bool:
	var m: Object = model_of.call() if model_of.is_valid() else null
	var gsk: RefCounted = _gestures()
	return m != null and gsk != null and gsk.learning() and int(m.get("state")) == LEARN_STATE


## (b205b2) Teach's stance at the camera's rate, not the model's 1 Hz tick: the match fed each new
## pose, the hold moved on; the face in front redrawn when its practice moved (<= 15 Hz).
var _practice_ms: int = 0
## (b210) the last body's feed stamp (strictly increasing; see _on_pose).
var _pose_feed_ms: int = -1


func _practice_frame(on_body: bool = false) -> void:
	var m: Object = model_of.call() if model_of.is_valid() else null
	if m == null or int(m.get("state")) != 3 or not bool(m.get_meta("teach7_live", false)):
		return
	var now: int = Clock.now_ms()
	if not on_body and now - _practice_ms < 66:
		return
	_practice_ms = now
	if bool(load("res://scripts/integration/model/practice_ring.gd").frame_step(m, now)):
		var cube: Control = _cube()
		if cube != null and cube.has_method("redraw_practice"):
			cube.call("redraw_practice")


## Each frame: rows sampled while learning or while Live watches own gestures (none saved:
## nothing runs); the rounds moved on; the watch scored at <= 8 Hz and a fire run.
func _gesture_step() -> void:
	var m: Object = model_of.call() if model_of.is_valid() else null
	var gsk: RefCounted = _gestures()
	if gsk == null:
		return
	var now: int = Clock.now_ms()
	if gsk.learning():
		if int(m.get("state")) != LEARN_STATE:
			gsk.cancel()
			return
		gsk.sample(now)
		gsk.learn_tick(now)
		return
	if not shown() or RemoteMapCustoms.customs().is_empty():
		return
	gsk.sample(now)
	var f: Dictionary = gsk.watch_tick(now)
	if not f.is_empty():
		fire_own(m, f, now)


## An own gesture seen: Hexy says it (yes / no chips on Live's line), hops, and the action runs.
func fire_own(m: Object, f: Dictionary, now: int) -> void:
	if m.has_method("command_found") and String(f.get("id", "")) != "":
		m.call("command_found", String(f.id))  # (b205 A3) an own move found lands on the ring
	var st: Object = stage_of.call() if stage_of.is_valid() else null
	if st != null and st.has_method("cheer"):
		st.call("cheer")
	m.call("say", "I saw your %s, %s." % [String(f.name), String(f.action)], now)
	m.set_meta("gesture_ask", {"name": String(f.name), "ms": now})
	var action: String = String(f.action)
	if (target == "friend" or String(f.get("target", "")) == "friend") and RemoteCmdScript.ALLOW.has(action):
		send_remote(action)
		return
	var r: Dictionary = run_action(action)
	ProofScript.raw("remote_action name=%s ok=%s why=%s" % [action, str(bool(r.get("ok", false))).to_lower(),
		String(r.get("reason", "")) if String(r.get("reason", "")) != "" else "-"])


## A gesture taken: said, answered by Hexy (cheer: the hop), and the phone's action run.
func _fire(f: Dictionary) -> void:
	ProofScript.raw("remote_gesture name=%s conf=%.2f range=%s" % [String(f["name"]), float(f["conf"]), String(f["range"])])
	var st: Object = stage_of.call() if stage_of.is_valid() else null
	if st != null and st.has_method("cheer"):
		st.call("cheer")
	var action: String = String(f["action"])
	if (target == "friend" or String(f.get("target", "")) == "friend") and RemoteCmdScript.ALLOW.has(action):
		send_remote(action)
		return
	var r: Dictionary = run_action(action)
	ProofScript.raw("remote_action name=%s ok=%s why=%s" % [String(f["action"]), str(bool(r.get("ok", false))).to_lower(),
		String(r.get("reason", "")) if String(r.get("reason", "")) != "" else "-"])


## The phone's own actuators: buzz, chirp, song, shot, and (ixbody/7) the torch.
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
		"torch":
			return toggle_torch()
		"cast", "find":
			return hexy_action(action)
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


## (gd6) Hexy's own acts from a gesture: cast = Reflect's cast (the ring's "cast" act, said
## like Reflect's chip); find = Teach's Find tool (the face turned to 03, the find pipe switched on).
func hexy_action(action: String) -> Dictionary:
	var m: Object = model_of.call() if model_of.is_valid() else null
	if m == null:
		return {"ok": false, "reason": "no model"}
	var now: int = Clock.now_ms()
	match action:
		"cast":
			var r: Dictionary = m.call("act", "cast")
			if r.get("ok") == true and r.get("cast") is Dictionary:
				m.tick["cast"] = (r.cast as Dictionary).duplicate(true)
				m.call("say", "Cast figure %d." % int(r.cast.get("figure", 0)), now)
			return {"ok": r.get("ok") == true, "reason": String(r.get("reason", ""))}
		"find":
			m.call("go", 3, now)
			TeachModelScript.switch_to(m, "find")
			m.call("say", "Find: pick a thing, I guide you to it.", now)
			return {"ok": true, "reason": ""}
	return {"ok": false, "reason": "no such action"}


func _torch_door() -> Object:
	if torch_of.is_valid():
		return torch_of.call()
	return body_live.get("adapter") if body_live != null else null


## The back flash flipped: {ok, reason, on}. Fails soft (no flash, camera in use).
func toggle_torch() -> Dictionary:
	var door: Object = _torch_door()
	var want: bool = not torch_lit
	var why: String = "no torch door" if door == null else String(door.call("torch_set", want))
	if why == "":
		torch_lit = want
	ProofScript.raw("remote_torch on=%s ok=%s why=%s" % [str(want).to_lower(), str(why == "").to_lower(), why if why != "" else "-"])
	return {"ok": why == "", "reason": why, "on": torch_lit}


# ── the remote across the mesh (gd6) ──────────────────────────────────────────

func _mesh() -> Object:
	var ring: Object = ring_of.call() if ring_of.is_valid() else null
	var m: Variant = ring.get("mesh") if ring != null else null
	return m as Object if m is Object else null


## The action sent to the nearest linked phone (or to `peer`, Connect's touched Hexy): {ok, reason, to}.
func send_remote(action: String, peer: String = "") -> Dictionary:
	var mesh: Object = _mesh()
	var to: String = peer if peer != "" else RemoteCmdScript.nearest_linked(mesh.call("peers") if mesh != null and mesh.has_method("peers") else null)
	var why: String = ""
	if to == "":
		why = "no linked peer"
	else:
		var made: Dictionary = cmd.make(action, _my_name(mesh), Clock.now_ms())
		why = String(made.get("why", ""))
		if why == "":
			why = String(mesh.call("send_remote", to, made["msg"])) if mesh.has_method("send_remote") else "no remote door"
	ProofScript.raw("remote_send action=%s to=%s ok=%s why=%s" % [action, to if to != "" else "-", str(why == "").to_lower(), why if why != "" else "-"])
	return {"ok": why == "", "reason": why, "to": to}


func _my_name(mesh: Object) -> String:
	var n: Variant = mesh.get("joined_name") if mesh != null else null
	if n is String and String(n) != "":
		return String(n)
	return String(mesh.call("my_id")).left(RemoteCmdScript.FROM_MAX) if mesh != null and mesh.has_method("my_id") else "a friend"


## Connect Mesh.remote_heard once per mesh (always on, Live or not: the friend's phone may
## sit on any face).
func _listen_remote() -> void:
	var mesh: Object = _mesh()
	if mesh == _heard_on or mesh == null or not mesh.has_signal("remote_heard"):
		return
	_heard_on = mesh
	mesh.connect("remote_heard", on_remote_heard)


## A friend's command: checked (allow-list, linked, seq, rate), run, and said by Hexy.
func on_remote_heard(id: String, msg: Dictionary) -> Dictionary:
	var mesh: Object = _mesh()
	var linked: bool = mesh != null and mesh.has_method("is_linked") and bool(mesh.call("is_linked", id))
	var action: String = String(msg.get("action", "-"))
	var why: String = cmd.accept(id, msg, linked, Clock.now_ms())
	var r: Dictionary = {}
	if why == "" and action == "chat":
		r = hi_from(id, String(msg.get("from", "a friend")))
	elif why == "":
		r = run_action(action)
		var m: Object = model_of.call() if model_of.is_valid() else null
		if m != null and m.has_method("say"):
			m.call("say", "%s's gesture: %s" % [String(msg.get("from", "a friend")), action], Clock.now_ms())
	ProofScript.raw("remote_recv action=%s from=%s ok=%s why=%s" % [action, id, str(why == "" and bool(r.get("ok", false))).to_lower(),
		why if why != "" else (String(r.get("reason", "")) if String(r.get("reason", "")) != "" else "-")])
	return {"ok": why == "", "reason": why, "ran": r}


## (2026-12-07, owner) A friend's "hi" from Connect's ring: the chat with that Hexy opened here
## (the chat together, as Connect's chat door opens it) and Hexy's line "hi from <name>".
func hi_from(id: String, from: String) -> Dictionary:
	var m: Object = model_of.call() if model_of.is_valid() else null
	if m == null:
		return {"ok": false, "reason": "no model"}
	var now: int = Clock.now_ms()
	var why: String = ""
	if m.has_method("act"):
		var opened: Variant = m.call("act", "together_chat", {"peer": id})
		if opened is Dictionary and not bool((opened as Dictionary).get("ok", false)):
			why = String((opened as Dictionary).get("reason", ""))
	if m.has_method("open_chat"):
		m.call("open_chat", now)
	if m.has_method("say"):
		m.call("say", "hi from %s" % from, now)
	# the hi is said either way; a chat that would not open is its reason on the proof line
	return {"ok": true, "reason": why}


## The "remote: me / friend" chip, on Live's disc while a peer is linked.
func _chip(up: bool, r: Rect2) -> void:
	var cube: Control = _cube()
	var mesh: Object = _mesh()
	var peer: bool = up and mesh != null and mesh.has_method("peers") and RemoteCmdScript.nearest_linked(mesh.call("peers")) != ""
	if not peer:
		if target != "me":
			target = "me"
		if chip != null:
			chip.visible = false
		return
	if chip == null:
		chip = Button.new()
		chip.name = "RemoteTarget"
		chip.focus_mode = Control.FOCUS_NONE
		chip.pressed.connect(func() -> void: target = "friend" if target == "me" else "me")
	if chip.get_parent() != cube:
		if chip.get_parent() != null:
			chip.get_parent().remove_child(chip)
		cube.add_child(chip)
	chip.text = "remote: " + target
	chip.position = r.position + Vector2(r.size.x - chip.size.x, 0.0)
	chip.visible = true


# ── Hexy on the chest (gd6 live cleanup) ───────────────────────────────────────

## The chest of a normalized body (33 x [x, y, z, vis]): the shoulders' midpoint, CHEST_DOWN of
## the way to the hips' midpoint (both hips seen), else CHEST_DOWN of a shoulder width down.
## null when either shoulder is unseen or the array is not a body.
static func chest_norm(norm: PackedFloat32Array) -> Variant:
	if norm.size() != PoseSenseScript.POSE_FLOATS:
		return null
	var seen := func(j: int) -> bool: return norm[j * 4 + 3] >= OverlayScript.VIS_FLOOR
	var at := func(j: int) -> Vector2: return Vector2(norm[j * 4], norm[j * 4 + 1])
	if not (seen.call(L_SHOULDER) and seen.call(R_SHOULDER)):
		return null
	var ms: Vector2 = (at.call(L_SHOULDER) + at.call(R_SHOULDER)) / 2.0
	if seen.call(L_HIP) and seen.call(R_HIP):
		var mh: Vector2 = (at.call(L_HIP) + at.call(R_HIP)) / 2.0
		return ms + (mh - ms) * CHEST_DOWN
	return ms + Vector2(0.0, (at.call(L_SHOULDER) as Vector2).distance_to(at.call(R_SHOULDER)) * CHEST_DOWN)


## The chest on the glass in the cube's px (mirrored, fitted to Live's square as the skeleton
## is drawn), or Vector2.INF with no fresh body or no cube.
func chest_point() -> Vector2:
	if _chest == null or _chest_ms < 0 or Clock.now_ms() - _chest_ms > OverlayScript.STALE_MS:
		return Vector2.INF
	var r: Rect2 = glass_rect()
	if r.size.x <= 0.0:
		return Vector2.INF
	var c: Vector2 = _chest
	_fit_disc(r)
	if float(overlay.get("disc_r")) > 0.0:
		return r.position + load(OverlayScript.DISC_FIT).fit_norm(c.x, c.y, overlay.get("disc_c"), float(overlay.get("disc_r")), true)
	return r.position + OverlayScript.at_norm(c.x, c.y, r.size, true)


func _fit_disc(r: Rect2) -> void:
	var cube: Control = _cube()
	if cube == null or overlay == null:
		return
	var inner: Variant = cube.get("inner")
	var c: Variant = cube.get("centre")
	if (inner is float or inner is int) and float(inner) > 0.0 and c is Vector2:
		overlay.set("disc_c", (c as Vector2) - r.position)
		overlay.set("disc_r", float(inner))


## The body left: the chest is forgotten (Hexy goes home).
func forget_pose() -> void:
	_chest = null
	_chest_ms = -1


## Hexy's centre now, in the cube's px (the disc's centre before the first step).
func hexy_at() -> Vector2:
	var cube: Control = _cube()
	var home: Vector2 = cube.get("centre") if cube != null else Vector2.ZERO
	return home if _hexy_at == Vector2.INF else _hexy_at


## One frame of the follow: toward the chest while Live is in front and a body is fresh, else
## toward the disc's centre; handed to the cube as creature_offset.
func step(delta: float) -> void:
	var cube: Control = _cube()
	if cube == null:
		return
	var home: Vector2 = cube.get("centre")
	if _hexy_at == Vector2.INF:
		_hexy_at = home
	var target: Vector2 = chest_point() if live_now() else Vector2.INF
	if target == Vector2.INF:
		target = home
	var before: Vector2 = _hexy_at
	_hexy_at = _hexy_at.lerp(target, 1.0 - exp(-FOLLOW_RATE * maxf(delta, 0.0)))
	if _hexy_at.distance_to(target) < 0.25:
		_hexy_at = target
	var off: Vector2 = _hexy_at - home
	if (cube.get("creature_offset") as Vector2) != off:
		cube.set("creature_offset", off)
		var cl: Variant = cube.get("creature_layer")
		if cl is CanvasItem and before != _hexy_at:
			(cl as CanvasItem).queue_redraw()
	if live_now():
		_proof_layout(false)


## hexy proof: live_layout ..., at most once a second (forced: now).
func _proof_layout(force: bool) -> void:
	var now: int = Clock.now_ms()
	if not force and _layout_ms >= 0 and now - _layout_ms < PROOF_MS:
		return
	_layout_ms = now
	var cube: Control = _cube()
	var at: Vector2 = hexy_at()
	var ch: Vector2 = chest_point()
	var drawn: bool = cube != null and cube.has_method("live_dials_drawn") and bool(cube.call("live_dials_drawn"))
	ProofScript.raw("live_layout hexy_at=%d,%d chest=%s dials_drawn=%s birth=%s" % [int(round(at.x)), int(round(at.y)),
		"none" if ch == Vector2.INF else "%d,%d" % [int(round(ch.x)), int(round(ch.y))], str(drawn).to_lower(), _birth_word()])


## The birth gates as King Wen numbers and lines: "41.3/30.5" ("41.3/-" with no design), "none".
func _birth_word() -> String:
	var m: Object = model_of.call() if model_of.is_valid() else null
	var tk: Variant = m.get("tick") if m != null else null
	var b: Variant = (tk as Dictionary).get("birth") if tk is Dictionary else null
	if not (b is Dictionary) or not ((b as Dictionary).get("king_wen") is int or (b as Dictionary).get("king_wen") is float):
		return "none"
	var d: Variant = (b as Dictionary).get("design")
	var ds: String = "%d.%d" % [int(d["king_wen"]), int(d.get("line", 0))] if d is Dictionary and d.get("king_wen") != null else "-"
	return "%d.%d/%s" % [int(b["king_wen"]), int((b as Dictionary).get("line", 0)), ds]
