extends Node
## (port batch 4) 03 TEACH: FIND — THE PATH TO A THING (geodesics: the guidance is the
## shortest turn from the phone's heading to the object's bearing).
##
## Glue only: every piece it holds is ix64-hexy's, copied verbatim, and wired here the way
## ix64-hexy wires them (main.gd find_pulse / FIND_PULSE_SHAPES / CAMERA_FOV_DEG /
## _tick_find_pulse / _tick_find_lens / _on_find_pulse, sense_wiring's world.* and
## find_pulse.* connections, mode_shell_wiring's see screen + _on_chip_picked + previewed,
## bar_wiring's see.sync and preview.tick):
##
##   see       scripts/integration/see_screen.gd: the status line, its [ stop ], and the chip
##             grid (sixteen COCO things + [ more ]). The original raised it with the bar's
##             VISION door and opened the grid with VISION/ITEMS; here it is up while Teach is
##             the face in front, and the grid opens with it whenever nothing is being found.
##             A chip tap arms world_sense.find (the camera looks: ixbody's back-lens detector,
##             efficientdet_lite0).
##   picture   scripts/integration/picture_surface.gd: the back camera's preview JPEGs
##             (world.previewed), fitted to the centre of Teach's disc while a find is armed.
##   guidance  world.guided (left / right / up / down / closer / got it) said on the screen
##             line; find_pulse.gd turns the box's bearing into the felt pulse (rate = bearing,
##             shape = state) through pulse_sense.gd (ixvoice's motor) and says its hint;
##             world.located turns Hexy toward the thing (the original's guide mark rode the
##             same beat; on the port the guide is the creature), and "got it" is answered
##             with the hop.
##   lens      find_tenant.gd (the arrow in the room) is copied, and _tick_find_lens is here
##             as the original has it; with no lens session and no overlay stack in the port
##             (no ixlens AAR: ARCore is not in the build machine's offline Gradle cache)
##             `want` is false and the tenant stays down, as on every phone without ARCore.
##
## Leaving Teach disarms the find: the original's broker law 3 (a screen's holds are released
## when the screen is left) — the camera follows the face.
##
## Proof lines (logcat):
##   hexy proof: find_target target=<word> class=<coco> armed=<bool> note=<why>
##   hexy proof: find_rate dps=<hits/s> fps=<frames/s> frames=<n> hits=<n> angle=<deg|-> guide=<word>
##             (once a second while armed)
##   hexy proof: find_guide phrase=<words> angle=<deg|-> interval_ms=<ms> pulse=<kind>
##   hexy proof: find_found target=<word> after_s=<s> frames=<n> hits=<n>
##   hexy proof: find_stop target=<word> why=<disarmed|left teach>

const SeeScreenScript = preload("res://scripts/integration/see_screen.gd")
const PictureSurfaceScript = preload("res://scripts/integration/picture_surface.gd")
const FinderScript = preload("res://scripts/logic/brain/finder.gd")
const WorldSenseScript = preload("res://scripts/logic/brain/world_sense.gd")
const FindPulseScript = preload("res://scripts/logic/brain/find_pulse.gd")
const FindTenantScript = preload("res://scripts/logic/lens/find_tenant.gd")
const PulseSenseScript = preload("res://scripts/logic/voice/pulse_sense.gd")
const ProofScript = preload("res://scripts/logic/floor/proof.gd")
## (build 145) the fly's eye on the camera: lamina -> medulla (Reichardt EMDs, T4/T5) ->
## lobula (LPLC2 looming), ported verbatim from hexy scripts/brain/fly_optic_lobe.gd.
const FlyOpticLobeScript = preload("res://scripts/logic/brain/fly_optic_lobe.gd")
const TeachModel = preload("res://scripts/integration/model/teach.gd")
const EYE_W: int = 16
const EYE_H: int = 12

const TEACH_STATE: int = 3
## The original bar's CanvasLayer (layer 15): the see screen sat on m._bar_layer.
const SEE_LAYER: int = 15
## The picture's square: this fraction of Teach's disc, at its centre.
const GLASS_FRAC: float = 0.5
const PROOF_MS: int = 1000

## (main.gd, verbatim) THE LENS'S HORIZONTAL FIELD OF VIEW, in degrees. APPROXIMATE and
## deliberately a constant: the main back camera of both field phones is near 70 deg, the
## plugin does not report the real one, and the grammar only needs the bearing to be
## monotonic and roughly right.
const CAMERA_FOV_DEG := 70.0
## (main.gd, verbatim) What each grammar shape is, in the motor's own units:
## [ms, amplitude, times]. The MEANING lives in find_pulse.gd; this is only the waveform.
const FIND_PULSE_SHAPES := {
	FindPulseScript.KIND_TICK: [70, 200, 1],
	FindPulseScript.KIND_LONG: [260, 255, 1],
	FindPulseScript.KIND_KNOCK: [70, 180, 2],
	FindPulseScript.KIND_TRIPLE: [260, 255, 3],
}

## main.gd's members, by the names the original code below uses.
var world: Node = null
var see: Control = null
var preview: CanvasLayer = null
var find_pulse := FindPulseScript.new()
var _find_pulse_refused := false
var find_tenant := FindTenantScript.new()
## (not carried) the AR lens session and the overlay stack: see the header.
var lens: Node = null
var overlays: Node = null
## creature_organ.pulse in the original.
var pulse: RefCounted = null
var _find_since_ms: int = -1

## Callables the view hands in: the model, the screen, the creature stage (each may be null).
var model_of: Callable = Callable()
## (build 149) the ring (body sense switch), handed in by the view; may be invalid.
var ring_of: Callable = Callable()
var _body_paused: bool = false
var screen_of: Callable = Callable()
var stage_of: Callable = Callable()
## The screen's line (main.gd _speak / mind.speak_more): model.say on the port.
var say: Callable = Callable()

var _see_layer: CanvasLayer = null
var _was_shown: bool = false
var _proof_ms: int = -1
var _frames_at: int = 0
var _hits_at: int = 0
var _angle: Variant = null
var _guide: String = ""
var _found: bool = false
var optic := FlyOpticLobeScript.new()
## (build 148) the pipes Teach runs: exactly one, or the camera alone.
const DETECT_EVERY_MS: int = 333
var _pipes_ms: int = -1
var _cam_frames: int = 0
var _cam_frames_at: int = 0
var _active_was: String = "-"
var _cam_drawn: int = 0
var _cam_drawn_at: int = 0
var _eye_ms: int = -1
var _eye_frames: int = 0


## (gd6, test_clean_exit) find_tenant is a Node made here, never in the tree: free it with
## this node, or the app leaks it (and what it holds) at exit.
func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and find_tenant != null and is_instance_valid(find_tenant):
		find_tenant.drop()
		find_tenant.free()


func _ready() -> void:
	preview = PictureSurfaceScript.new()
	add_child(preview)
	_see_layer = CanvasLayer.new()
	_see_layer.name = "TeachFindLayer"
	_see_layer.layer = SEE_LAYER
	add_child(_see_layer)
	see = SeeScreenScript.new()
	see.visible = false
	_see_layer.add_child(see)
	# mode_shell_wiring: a chip tap arms a find; the stop on the status line disarms it.
	see.find_picked.connect(_on_chip_picked)
	see.stop_asked.connect(func():
		if world != null:
			world.disarm("stopped from the screen"))
	pulse = PulseSenseScript.new()
	# sense_wiring: the shapes reach the adapter; the hint takes the queueing door.
	find_pulse.pulsed.connect(_on_find_pulse)
	find_pulse.say_hint.connect(_speak_more)


## Follow net_shell.world (the LOOK lane's WorldSense, batch 2): connect the original's
## find signals once per seam.
func bind(p_world: Node) -> void:
	if p_world == world:
		return
	_unbind()
	world = p_world
	if world == null:
		return
	world.find_changed.connect(_on_find_changed)
	world.located.connect(_on_located)
	world.guided.connect(_on_guided)
	world.find_unknown.connect(_on_find_unknown)
	world.previewed.connect(_on_previewed)
	world.lens_changed.connect(_on_lens_changed)


func _unbind() -> void:
	if world == null or not is_instance_valid(world):
		world = null
		return
	for pair: Array in [[world.find_changed, _on_find_changed], [world.located, _on_located],
			[world.guided, _on_guided], [world.find_unknown, _on_find_unknown],
			[world.previewed, _on_previewed], [world.lens_changed, _on_lens_changed]]:
		var sig: Signal = pair[0]
		if sig.is_connected(pair[1]):
			sig.disconnect(pair[1])
	world = null


## Teach is the face in front.
func shown() -> bool:
	var m: Object = model_of.call() if model_of.is_valid() else null
	return world != null and m != null and int(m.get("state")) == TEACH_STATE


## The centre square of Teach's disc in viewport px, or an empty rect when the cube is not up.
func glass_rect() -> Rect2:
	var s: Object = screen_of.call() if screen_of.is_valid() else null
	if s == null:
		return Rect2()
	var cube: Variant = s.get("cube")
	if not (cube is Control) or not (cube as Control).has_method("face_square"):
		return Rect2()
	var sq: Rect2 = (cube as Control).call("face_square", TEACH_STATE)
	var side: float = sq.size.x * GLASS_FRAC
	var at: Vector2 = (cube as Control).get_global_rect().position + sq.get_center()
	return Rect2(at - Vector2(side, side) / 2.0, Vector2(side, side))


func _process(_delta: float) -> void:
	if see == null:
		return
	var up: bool = shown()
	var now: int = Clock.now_ms()
	if up != _was_shown:
		_was_shown = up
		if up:
			# VISION's tray raised: the band on the glass, the grid open when nothing is armed.
			see.set_inventory(not world.find_armed())
		elif world != null and world.find_armed():
			world.disarm("left teach")
	# (gd6, owner-approved Teach redesign) the chip menu and the glass picture are retired:
	# all vision is the one hex grid on the face (ui/faces/face_teach.gd). The see screen stays
	# built (its find signals are the original's) but is never shown.
	see.visible = false
	var armed: bool = world != null and world.find_armed()
	# bar_wiring: the status line and its clock, counting up.
	var secs := 0
	if armed and _find_since_ms >= 0:
		secs = (now - _find_since_ms) / 1000
	see.sync(world.find_target() if armed else "", secs)
	# bar_wiring: the picture is ticked, wanted while a lane has the camera, fitted to the glass.
	var r: Rect2 = glass_rect() if up and armed else Rect2()
	if r.size.x > 0.0:
		preview.fit(r)
		preview.visible = false
	else:
		preview.visible = false
		if preview.source() != "":
			preview.clear()
	preview.want(up and armed)
	preview.tick(now)
	_pipes(up, now)
	# main.gd _process: one frame of the eyes-free loop.
	_tick_find_pulse(Clock.now_ms())
	if armed:
		_proof_rate(now)


## (build 148) STRICTLY ONE PIPE. Teach in front, nothing chosen: the camera alone (preview,
## no detection). Find / Person: the detector (<= 3 fps). Motion / Loom: the camera + the fly
## eye + the brain feed. Room: ARCore (its pin chip starts it). Leaving Teach stops all of it.
func _pipes(up: bool, now: int) -> void:
	var m: Object = model_of.call() if model_of.is_valid() else null
	_pause_others(up)
	if world == null:
		if up and (_pipes_ms < 0 or now - _pipes_ms >= 1000):
			_pipes_ms = now
			ProofScript.raw("teach_pipes active=%s camera=off detector=off eye=off ar=off body=%s cam_fps=0.0 world=none" % [
				String(m.get_meta("teach_active", "none")) if m != null else "none", "paused" if _body_paused else "off"])
		return
	var active: String = String(m.get_meta("teach_active", "")) if m != null and up else ""
	var want: Dictionary = TeachModel.pipes_for(active)
	if active != _active_was:
		_active_was = active
		if m != null:
			m.set_meta("teach_eye", {})
		optic.reset()
		_eye_frames = 0
	var armed: bool = world.find_armed()
	# (b176) Share's share keeps the camera open off Teach (its pictures go to the Hexys near)
	var sharing: bool = _peek_sharing()
	if not up:
		if armed:
			world.disarm("left teach")
		world.call("camera_only", sharing)
	elif bool(want.detector):
		var t: String = "person" if active == "person" else String(m.get_meta("teach_find_target", "person"))
		if not armed or String(world.find_target()) != t:
			world.call("camera_only", false)
			if armed:
				world.disarm("retarget")
			world.call("set_detect_every", DETECT_EVERY_MS)
			var ok: bool = bool(world.find(t))
			ProofScript.raw("find_target target=%s class=%s armed=%s note=%s" % [t, String(world.call("find_class")) if world.has_method("find_class") else t,
				str(ok), String(world.call("note")) if world.has_method("note") else ""])
	else:
		if armed:
			world.disarm("one pipe")
		# (build 149) the camera alone only while the centre's switch is on
		var cam_want: bool = m != null and bool(m.get_meta("teach_cam", false))
		if cam_want and not bool(world.call("camera_only_on")) and not world.looking():
			world.call("camera_only", true)
		elif not cam_want and not sharing and bool(world.call("camera_only_on")):
			world.call("camera_only", false)
	var ar_on: bool = false
	if m != null and m.has_meta("ar_room"):
		var r: Object = m.get_meta("ar_room")
		if not bool(want.ar) and bool(r.call("running")):
			r.call("stop")
		ar_on = bool(r.call("running"))
	if _pipes_ms < 0 or now - _pipes_ms >= 1000:
		var dt: float = maxf(0.001, float(now - _pipes_ms) / 1000.0) if _pipes_ms >= 0 else 1.0
		_pipes_ms = now
		if up or _was_up_proof:
			var fps: float = float(_cam_frames - _cam_frames_at) / dt
			var drawn_fps: float = float(_cam_drawn - _cam_drawn_at) / dt
			_cam_drawn_at = _cam_drawn
			ProofScript.raw("teach_pipes active=%s camera=%s detector=%s eye=%s ar=%s body=%s cam_fps=%.1f" % [active if active != "" else "none",
				"on" if bool(world.call("lens_open")) else "off", "on" if world.find_armed() else "off", "on" if bool(want.eye) else "off",
				"on" if ar_on else "off", "paused" if _body_paused else ("on" if _body_on() else "off"), fps])
			ProofScript.raw("teach_cam_fps in=%.1f drawn=%.1f" % [fps, drawn_fps])
		_was_up_proof = up
		_cam_frames_at = _cam_frames


var _was_up_proof: bool = false


## (build 149) the body sense (front camera pose, Live's) is paused while Teach's own camera runs.
## (b205b fix) Teach's practice (the gold stance over your white skeleton) needs the body sense:
## while practice_ring.wants_body holds, live_glass owns the switch and Teach leaves it on (the
## pause here and live_glass's retry fought: on, off, on every SENSE_RETRY_MS, never a skeleton).
## Leaving Teach gives nothing back: live_glass and live.gd release it as they do for Live.
const PRACTICE_RING_PATH: String = "res://scripts/integration/model/practice_ring.gd"


func _body_on() -> bool:
	var r: Object = ring_of.call() if ring_of.is_valid() else null
	if r == null or r.get("actions") == null:
		return false
	var b: Variant = r.actions.get("body")
	return b != null and is_instance_valid(b) and bool(b.get("on"))


func _pause_others(up: bool) -> void:
	var r: Object = ring_of.call() if ring_of.is_valid() else null
	if r == null or not r.has_method("act"):
		return
	var m: Object = model_of.call() if model_of.is_valid() else null
	var practice: bool = up and m != null and bool((load(PRACTICE_RING_PATH) as GDScript).wants_body(m))
	if up and not practice and _body_on():
		r.call("act", "body_sense", {"on": false})
		_body_paused = true
		ProofScript.raw("teach_pause body=off")
	elif _body_paused and (not up or practice):
		_body_paused = false
		ProofScript.raw("teach_pause body=released")


# ── main.gd, verbatim (paths and members only) ───────────────────────────────

## ONE FRAME OF THE EYES-FREE FIND LOOP (Phase 14).
##
## THE ONLY GEOMETRY IN THE LANE, and it is two lines: the tracked box's centre
## is a fraction of the frame, so `(cx - 0.5) * FOV` is the signed bearing off
## the camera axis in degrees — negative left, positive right. An empty box is
## `null`, which is what the grammar reads as "no bearing this frame" and turns
## into the lost shape after its own hold.
func _tick_find_pulse(now_ms: int) -> void:
	if not find_pulse.active():
		return
	var box: Dictionary = world.find_box()
	if box.is_empty():
		_angle = null
		find_pulse.update(null, false, now_ms)
		return
	var cx: float = FinderScript.box_center(box).x
	var angle := (cx - 0.5) * CAMERA_FOV_DEG
	_angle = angle
	# ARRIVED is the same "got it" the spoken line already uses — centred AND
	# near — so the thing you feel and the thing you hear cannot disagree.
	var close: bool = FinderScript.guidance(box) == FinderScript.GUIDE_GOT_IT
	find_pulse.update(angle, close, now_ms)
	if close:
		_on_found(now_ms)
	# AND THE SAME ANGLE, DRAWN IN THE ROOM.
	_tick_find_lens(angle)


## FIND, IN THE ROOM. Three things must all be true: a hunt is live, the lens is
## TRACKING, and the stage is up. Any of them false takes the primitives down.
func _tick_find_lens(bearing_deg: float) -> void:
	var want: bool = world.find_armed() and lens != null and lens.tracking() \
		and overlays != null and overlays.stage_up()
	if not want:
		if find_tenant.up():
			find_tenant.drop()
		return
	if not find_tenant.up():
		find_tenant.attach(overlays.world())
	var eye: Camera3D = overlays.camera()
	if eye == null:
		return
	find_tenant.aim(eye.transform, bearing_deg, world.find_target())


## THE THIN ADAPTER: a grammar shape becomes a waveform, and nothing else
## happens here. The pulse seam refuses loudly off a phone, which is why there
## is no availability check in this function — the refusal is already spoken.
func _on_find_pulse(kind: String) -> void:
	if kind == FindPulseScript.KIND_STOP:
		pulse.pulse_stop()
		return
	var shape: Array = FIND_PULSE_SHAPES.get(kind, [])
	if shape.is_empty():
		return
	# NEVER SILENT, NEVER A NAG — it refuses ONCE per search.
	if not pulse.has_motor():
		if _find_pulse_refused:
			return
		_find_pulse_refused = true
	pulse.pulse_tick(int(shape[0]), int(shape[1]), int(shape[2]))


## mode_shell_wiring _on_chip_picked.
func _on_chip_picked(klass: String) -> void:
	print("find: chip ", klass)
	var ok: bool = world != null and bool(world.find(klass))
	ProofScript.raw("find_target target=%s class=%s armed=%s note=%s" % [klass,
		String(world.find_class()) if world != null else "", str(ok), String(world.note()) if world != null else "no world"])
	if ok:
		return
	# The only refusals left are the camera switch and a camera another lane is
	# holding. Both are spoken.
	_refuse(String(world.note()) if world != null else "", WorldSenseScript.NOTE_OFF)


# ── sense_wiring's connections ───────────────────────────────────────────────

func _on_find_changed(armed: bool, t: String) -> void:
	# AND A HUNT THAT ENDS TAKES ITS ARROW WITH IT.
	if not armed:
		find_tenant.drop()
	# PHASE 14 — THE SAME SEARCH, FELT.
	_find_pulse_refused = false
	if armed:
		_find_since_ms = Clock.now_ms()
		_proof_ms = _find_since_ms
		_frames_at = 0
		_hits_at = 0
		_found = false
		_guide = ""
		_angle = null
		find_pulse.start(Clock.now_ms())
	else:
		find_pulse.stop(Clock.now_ms())
		_find_since_ms = -1
		_glance(Vector2.ZERO)
		ProofScript.raw("find_stop target=%s why=%s" % [t, "left teach" if not shown() else "disarmed"])
		# The tray stays VISION's: with nothing armed the grid is open again.
		if shown() and see != null:
			see.set_inventory(true)


## THE RETICLE MOVES WITH THE THING (stage_voice.on_located): on the port the guide is Hexy.
func _on_located(_target: String, _phrase: String, cx: float, cy: float) -> void:
	_glance(Vector2((clampf(cx, 0.0, 1.0) - 0.5) * 2.0, (clampf(cy, 0.0, 1.0) - 0.5) * 2.0))


## THE GUIDANCE, SPOKEN. Already rate-limited to about one line a second by the seam.
func _on_guided(_target: String, phrase: String) -> void:
	_guide = phrase
	_speak(phrase)
	ProofScript.raw("find_guide phrase=%s angle=%s interval_ms=%d pulse=%s" % [phrase, _angle_word(),
		FindPulseScript.interval_for(absf(float(_angle))) if _angle != null else FindPulseScript.FAR_MS,
		find_pulse.last_kind() if find_pulse.last_kind() != "" else "-"])


## THE ONE HONEST SENTENCE for a word the detector does not have.
func _on_find_unknown(word: String, line: String) -> void:
	print("vision: find refused - \"", word, "\" is not one of the eighty")
	_speak(line)


func _peek_sharing() -> bool:
	var r: Object = ring_of.call() if ring_of.is_valid() else null
	var mesh: Variant = r.get("mesh") if r != null else null
	var sh: Variant = (mesh as Object).get("net_shell") if mesh is Object else null
	var pk: Variant = (sh as Object).get("peek") if sh is Object else null
	return pk is Object and bool((pk as Object).get("sending"))


func _on_previewed(jpeg: PackedByteArray) -> void:
	_cam_frames += 1
	# (build 150) straight to Teach's face: one texture updated in place, only the face redrawn
	if _was_shown:
		var sc: Object = screen_of.call() if screen_of.is_valid() else null
		var cube: Variant = sc.get("cube") if sc != null else null
		var fc: Variant = cube.get("face") if cube is Object else null
		if fc is Object and (fc as Object).has_method("camera_frame") and bool(fc.call("camera_frame", jpeg)):
			_cam_drawn += 1
			if (cube as Object).has_method("_redraw_face"):
				cube.call("_redraw_face")
	# (gd6 teach grid) the camera picture is the newest frame; only the active eye skill
	# spends it on the fly eye and the brain (build 148)
	var m: Object = model_of.call() if model_of.is_valid() else null
	if m != null:
		m.set_meta("teach_look_jpeg", jpeg)
		if bool(TeachModel.pipes_for(String(m.get_meta("teach_active", ""))).eye):
			var eye: Dictionary = eye_step(jpeg, Clock.now_ms())
			if not eye.is_empty():
				m.set_meta("teach_eye", eye)


## (build 145) One camera frame into the fly's optic lobe: a 16 x 12 luminance grid, the
## lobe's step, and its readings {vx, vy, looming, startle, frames}.
func eye_step(jpeg: PackedByteArray, now_ms: int) -> Dictionary:
	var img := Image.new()
	if img.load_jpg_from_buffer(jpeg) != OK:
		return {}
	img.resize(EYE_W, EYE_H, Image.INTERPOLATE_BILINEAR)
	var cells := PackedFloat32Array()
	for y in range(EYE_H):
		for x in range(EYE_W):
			cells.append(img.get_pixel(x, y).get_luminance())
	var dt: float = float(now_ms - _eye_ms) / 1000.0 if _eye_ms >= 0 else 0.1
	_eye_ms = now_ms
	optic.step(clampf(dt, 0.01, 2.0), {"v": cells, "w": EYE_W})
	_eye_frames += 1
	# (build 147, owner: "feed the brain") the same frame into the creature's fly brain: a
	# compound_eye sense with the 16 x 12 grid as meta.thumbnail (fly_brain.gd route_sense)
	var fed: bool = false
	var steer: float = 0.0
	var m: Object = model_of.call() if model_of.is_valid() else null
	var fb: Object = TeachModel.fly_brain(m) if m != null else null
	if fb != null and fb.has_method("route_sense"):
		var mean: float = 0.0
		for v: float in cells:
			mean += v
		mean /= float(maxi(1, cells.size()))
		fb.call("route_sense", {"kind": "sense", "organ": "compound_eye", "value": mean,
			"meta": {"thumbnail": Array(cells), "thumb_w": EYE_W, "source": "camera"}})
		fed = true
		var st_b: Dictionary = fb.call("state") if fb.has_method("state") else {}
		steer = float(st_b.get("optic_drift_rad", 0.0))
	# Hexy turns with the world's slide (and flinches on the escape, below)
	var stg: Object = stage_of.call() if stage_of.is_valid() else null
	if stg != null and stg.has_method("glance") and optic.startle_drive <= 0.0:
		stg.call("glance", Vector2(clampf(optic.vx * 3.0, -1.0, 1.0), clampf(optic.vy * 3.0, -1.0, 1.0)))
	if _eye_frames % 15 == 1:
		ProofScript.raw("teach_brain fed=%s steer=%.3f frames=%d" % [str(fed), steer, _eye_frames])
	var out: Dictionary = {"vx": optic.vx, "vy": optic.vy, "looming": optic.looming, "startle": optic.startle_drive,
		"frames": _eye_frames}
	if _eye_frames % 15 == 1 or optic.startle_drive > 0.0:
		ProofScript.raw("teach_eye vx=%.2f vy=%.2f loom=%.2f startle=%.2f frames=%d" % [optic.vx, optic.vy, optic.looming, optic.startle_drive, _eye_frames])
	if optic.startle_drive > 0.0:
		var st: Object = stage_of.call() if stage_of.is_valid() else null
		if st != null and st.has_method("glance"):
			st.call("glance", Vector2(0.0, -1.0))
	return out


## THE PREVIEW FOLLOWS THE CAMERA AND NOTHING ELSE.
func _on_lens_changed(open: bool) -> void:
	world.set_preview(open)
	if not open:
		preview.release(PictureSurfaceScript.BACK)


# ── the port's ends ──────────────────────────────────────────────────────────

func _speak(text: String) -> void:
	if say.is_valid():
		say.call(text)


## mind.speak_more: the hint, after whatever is being said (the port's line shows the newest).
func _speak_more(text: String) -> void:
	_speak(text)


func _refuse(why: String, fallback: String = "") -> void:
	_speak(why if why != "" else fallback)


func _glance(to: Vector2) -> void:
	var st: Object = stage_of.call() if stage_of.is_valid() else null
	if st != null and st.has_method("glance"):
		st.call("glance", to)


func _on_found(now_ms: int) -> void:
	if _found:
		return
	_found = true
	var st: Object = stage_of.call() if stage_of.is_valid() else null
	if st != null and st.has_method("cheer"):
		st.call("cheer")
	ProofScript.raw("find_found target=%s after_s=%.1f frames=%d hits=%d" % [String(world.find_target()),
		float(now_ms - _find_since_ms) / 1000.0 if _find_since_ms >= 0 else 0.0,
		int(world.find_frames()), int(world.find_hits())])


func _proof_rate(now_ms: int) -> void:
	if _proof_ms >= 0 and now_ms - _proof_ms < PROOF_MS:
		return
	var dt: float = maxf(0.001, float(now_ms - _proof_ms) / 1000.0) if _proof_ms >= 0 else 1.0
	_proof_ms = now_ms
	var f: int = int(world.find_frames())
	var h: int = int(world.find_hits())
	ProofScript.raw("find_rate dps=%.1f fps=%.1f frames=%d hits=%d angle=%s guide=%s" % [
		float(h - _hits_at) / dt, float(f - _frames_at) / dt, f, h, _angle_word(), _guide if _guide != "" else "-"])
	_frames_at = f
	_hits_at = h


func _angle_word() -> String:
	return "%+.1f" % float(_angle) if _angle != null else "-"
