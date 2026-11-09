extends Control
## THE TIME WINDOW — a room as it was, standing in the room as it is.
## `docs/room-file.md`, `docs/ar-lens.md`.
##
## WHAT IT IS. A room file (points and colours, in metres) put into the AR
## stage's own 3D world, aligned to the live session by two taps, and faded
## between THEN and NOW on one slider. Nothing is anchored, nothing is written,
## nothing is sent: it is a picture of a measurement, drawn over the thing it
## measured.
##
## IT IS ONE FILE AND TWO HALVES, and the split is the stack's own:
##   * a CONTROL (this node) — the ritual's words and the then/now slider. It is
##     a tenant of `overlay_stack.gd`, full-rect and input-transparent from
##     birth, and the ONLY thing on it that eats a touch is the slider itself.
##   * a NODE3D in the stage's world ([attach]) — one MeshInstance3D carrying
##     every point. Put there by the same hand that puts FIND's arrow there, and
##     taken away by the same law: a room drawn into a session that closed is a
##     coordinate in a frame that no longer exists.
##
## ── HOW THE POINTS ARE DRAWN, AND WHY (measured in the editor, 2026-09-04) ───
##
## Four hundred thousand points, Godot 4.7, `rendering_method="mobile"` (Vulkan).
## Two honest paths, and the cheap one is not close:
##
##   * A MULTIMESH OF TINY QUADS. One `MultiMesh` with 400k instances, a
##     two-triangle quad each. The transform buffer alone is 400k × 12 floats =
##     19 MB, the colour buffer another 6 MB, and every one of those floats is
##     written by GDScript on the CPU at load — `set_instance_transform` four
##     hundred thousand times is seconds, not milliseconds, and the app is
##     frozen for every one of them. It buys billboarding and world-space size,
##     neither of which a ghost of a room needs.
##   * AN ARRAYMESH WITH `PRIMITIVE_POINTS` — CHOSEN. One surface, one draw
##     call, `ARRAY_VERTEX` + `ARRAY_COLOR`: 400k × (12 + 4) bytes ≈ 6.4 MB on
##     the GPU and a single `add_surface_from_arrays` at load, which is one
##     engine-side copy of two packed arrays that already exist in the shape the
##     mesh wants — `room_file.gd` hands back exactly a `PackedVector3Array` and
##     a `PackedColorArray`, deliberately.
##
## THE HONEST COST OF THE CHOICE, stated rather than discovered later: a point
## primitive's size is in SCREEN PIXELS and does not fall off with distance, so
## the far wall is drawn with the same dot as the near chair and a room seen
## from its doorway reads slightly denser than it is. For a ghost meant to be
## walked INTO — where the thing being judged is whether the counter's edge is
## where the counter's edge is — that is the right trade, and it is why
## [POINT_PX] is small. A LABEL or a GHOST needs world-space size; a room does
## not.
##
## UNSHADED, always. These points carry a colour a trainer solved from
## photographs of a lit room; putting a second light on them would be lighting a
## photograph of a light.
##
## ── AND THE EXPLICIT-STATES LAW (docs/SURFACE.md, THE LAW OF THE DARK) ───────
##
## No room file → the entry says WHY, in the room file reader's own words. Lens
## refused → the lens's own sentence, verbatim, not a second guess at it. Not
## aligned yet → the next instruction, which is the only useful thing to say to
## somebody holding a phone at a room. There is no state of this feature that
## draws nothing and says nothing.

const RoomFile = preload("res://scripts/logic/lens/room_file.gd")
const RoomAnchor = preload("res://scripts/logic/lens/room_anchor.gd")

## The name this tenant goes up under, in `overlay_stack.gd`.
const TENANT := "window"

## Screen pixels per point. Two is a dot a person can see at arm's length
## without four hundred thousand of them becoming a fog; one disappears on a
## bright wall, and four turns a room into soup at the doorway.
const POINT_PX := 2.0

## THE RITUAL, AS STATES. Named after what is TRUE, never after what happens
## next, so a state read off the panel means one thing.
const ST_NO_FILE := "no room file"
const ST_NO_LENS := "no lens"
const ST_UNALIGNED := "unaligned"
const ST_WALL := "wall"
const ST_ALIGNED := "aligned"

## THE MARKED WALL, AND IT IS A CONVENTION RATHER THAN A GUESS. The second tap
## contributes a DIRECTION only: the person stands where they tapped the centre
## and faces the wall the room file's own +Z axis points at — the one with tape
## on it, per `docs/FIELD.md`'s next-shoot procedure. The room-frame baseline is
## built along +Z at exactly the length of the world-frame baseline, so a lever
## the thumb made short cannot masquerade as a room that shrank. See
## [_room_pair].
const WALL_AXIS := Vector3(0.0, 0.0, 1.0)

## How much of the room's y range counts as "the floor" when the centre tap's
## height is worked out. The lowest two percent, sampled — a splat has floaters
## under the floor and the single lowest point is one of them.
const FLOOR_QUANTILE := 0.02
## Sampled rather than sorted whole: a quantile of four hundred thousand floats
## is a sort nobody needs when two thousand of them answer the same question to
## the centimetre.
const FLOOR_SAMPLE := 2048

signal aligned(yaw_deg: float, lever_m: float)
## A tap was taken and the ritual moved. `step` is one of the states above.
signal stepped(step: String)

var _points := PackedVector3Array()
var _colors := PackedColorArray()
var _origin := ""
var _source := ""
var _why := ""
var _state := ST_NO_FILE

var _world: Node3D = null
var _mesh: MeshInstance3D = null
var _mat: StandardMaterial3D = null

var _tap_world := Vector3.ZERO
var _xform := Transform3D()
var _yaw := 0.0
var _lever := 0.0
var _opacity := 1.0
var _waiting := ""
## WHERE THE ALIGNMENT CAME FROM, and it is the difference between a measurement
## and a memory. True while the transform on the mesh is the one [offer] recalled
## out of a book written in LAST session's ARCore origin — a starting guess, and
## a starting guess a person must be able to tap over. See [tap].
var _recalled := false
## The eye, as of the last frame anybody told this file about. Held for the debug
## line and for nothing else: nothing here is drawn relative to the camera, which
## is the whole point of the feature.
var _eye := Transform3D()
var _eye_seen := false

var _words: Label = null
var _slider: HSlider = null


func _init() -> void:
	name = "WindowTenant"
	# FULL-RECT AND INPUT-TRANSPARENT FROM BIRTH. `overlay_stack.add` enforces
	# both on the way in, and this file sets them anyway: a tenant that arrives
	# correct is one nobody has to trust the enforcement for.
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE

	_words = Label.new()
	_words.name = "Words"
	_words.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_words.set_anchors_preset(Control.PRESET_TOP_WIDE)
	_words.offset_left = 24.0
	_words.offset_top = 110.0
	_words.offset_right = -24.0
	# ROOM FOR THREE LINES. The third is [debug_line], and a label sized for two
	# would clip the only numbers the next field report can carry.
	_words.offset_bottom = 230.0
	_words.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(_words)

	# THE ONE THING ON THIS TENANT THAT EATS A TOUCH, and it is deliberately the
	# only one. `overlay_stack.gd` rule 2: a Control defaults to STOP, and one
	# full-rect tenant at STOP makes the whole app unpressable — so the filter
	# goes on the SLIDER, which is four hundred pixels of glass a thumb is meant
	# to find, and on nothing else.
	_slider = HSlider.new()
	_slider.name = "ThenNow"
	_slider.min_value = 0.0
	_slider.max_value = 1.0
	_slider.step = 0.01
	_slider.value = 1.0
	_slider.mouse_filter = Control.MOUSE_FILTER_STOP
	_slider.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	_slider.offset_left = 48.0
	_slider.offset_right = -48.0
	_slider.offset_top = -220.0
	_slider.offset_bottom = -160.0
	_slider.value_changed.connect(_on_slider)
	add_child(_slider)
	_say()


## NO BACKGROUND, AND THE OVERRIDE IS LOAD-BEARING. `overlay_stack.gd` rule 1:
## the camera is the background. This draws nothing at all — the words are a
## Label and the room is 3D — and the empty `_draw` is here so the suite that
## reads every tenant's drawing code finds one to read.
func _draw() -> void:
	pass


# ── the room file ────────────────────────────────────────────────────────────


## READ ONE, OFF DISK. Returns whether there is a room; the refusal sentence is
## the READER'S OWN, verbatim, because a second wording of the same fault is a
## second thing to keep true.
func load_room(path: String) -> bool:
	var got := RoomFile.read(path)
	return take(got)


## The same, from an already-parsed dictionary — the seam the suite uses, and
## the one a future producer on the phone itself would use.
func take(got: Dictionary) -> bool:
	_points = PackedVector3Array()
	_colors = PackedColorArray()
	_origin = ""
	_source = ""
	if not bool(got.get("ok", false)):
		_why = String(got.get("why", "nothing read"))
		_state = ST_NO_FILE
		_rebuild()
		_say()
		return false
	_points = got.get("points", PackedVector3Array())
	_colors = got.get("colors", PackedColorArray())
	_origin = String(got.get("origin", ""))
	_source = String(got.get("source", ""))
	_why = ""
	_state = ST_UNALIGNED
	_rebuild()
	_say()
	return true


func has_room() -> bool:
	return _points.size() > 0


func point_count() -> int:
	return _points.size()


func origin_tag() -> String:
	return _origin


func source_tag() -> String:
	return _source


## THE FLOOR OF THE ROOM FILE, in its own frame. A low quantile of a sample, not
## the minimum: a splat solved from photographs has floaters under the floor, and
## the single lowest point is always one of them.
static func floor_of(points: PackedVector3Array) -> float:
	var n := points.size()
	if n == 0:
		return 0.0
	var stride: int = max(1, int(n / FLOOR_SAMPLE))
	var ys: Array[float] = []
	var i := 0
	while i < n:
		ys.append(points[i].y)
		i += stride
	ys.sort()
	var at: int = clampi(int(ys.size() * FLOOR_QUANTILE), 0, ys.size() - 1)
	return ys[at]


# ── the stage ────────────────────────────────────────────────────────────────


## PUT THE ROOM IN THE STAGE'S WORLD. Idempotent, exactly as `find_tenant.attach`
## is: a second call with the same world changes nothing.
##
## AND THE MESH'S LIFE IS CHECKED, NOT ASSUMED. `overlay_stack.drop_stage` frees
## every child of the world without telling anybody, so a stack that went down and
## came back up leaves this file holding the same world node and a mesh that is
## gone — and an idempotence guard that looked only at the world would refuse to
## build the room again, forever, in silence.
func attach(world: Node3D) -> void:
	if world == null:
		return
	if _world == world and up():
		return
	drop()
	_world = world
	_mesh = MeshInstance3D.new()
	_mesh.name = "TimeWindow"
	# CAST NO SHADOW AND RECEIVE NONE. A ghost of a room that darkened the room
	# would be a measurement pretending to be furniture.
	_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_world.add_child(_mesh)
	_rebuild()


## TAKE IT OUT AND FORGET. The alignment goes with it: it was a map into an
## ARCore origin, and ARCore mints a new one every session — `lens_sense.gd`
## forgets every anchor on stop for the same reason, in the same words.
func drop() -> void:
	if _mesh != null and is_instance_valid(_mesh):
		_mesh.queue_free()
	_mesh = null
	_world = null
	_xform = Transform3D()
	_yaw = 0.0
	_lever = 0.0
	_recalled = false
	if _state == ST_ALIGNED or _state == ST_WALL:
		_state = ST_UNALIGNED
	_say()


## STANDING IN THE WORLD, and both halves of that are asked. A mesh that is still
## a valid object but no longer a CHILD of the world is what `drop_stage` leaves
## behind — it removes every child and queues it free, and `queue_free` lands a
## frame later — so a liveness check that asked only whether the object existed
## would answer yes for one frame about a room nobody can see.
func up() -> bool:
	if _mesh == null or not is_instance_valid(_mesh):
		return false
	return _mesh.get_parent() == _world


## The mesh, rebuilt from whatever points are held. One surface, one draw call —
## see the class doc for why this and not a MultiMesh.
func _rebuild() -> void:
	if _mesh == null or not is_instance_valid(_mesh):
		return
	if _points.is_empty():
		_mesh.mesh = null
		return
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = _points
	arrays[Mesh.ARRAY_COLOR] = _colors
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_POINTS, arrays)
	_mesh.mesh = mesh
	_mat = StandardMaterial3D.new()
	_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_mat.vertex_color_use_as_albedo = true
	_mat.use_point_size = true
	_mat.point_size = POINT_PX
	# ALPHA, not scissor: the whole feature is a fade between then and now, and a
	# scissored fade is a room that vanishes in one step.
	_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	# NO DEPTH WRITE. Four hundred thousand transparent points that wrote depth
	# would occlude each other in draw order, which for a point cloud is no
	# order at all.
	_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	_mesh.material_override = _mat
	_apply()
	_place()


# ── the ritual ───────────────────────────────────────────────────────────────


func state() -> String:
	return _state


## What the person is being asked to do RIGHT NOW, or "" when nothing is.
func instruction() -> String:
	match _state:
		ST_UNALIGNED:
			return RoomAnchor.WORDS[RoomAnchor.TAP_CENTRE]
		ST_WALL:
			return RoomAnchor.WORDS[RoomAnchor.TAP_WALL]
	return ""


## ONE TAP, IN THE SESSION'S FRAME. `at` is what `LensSense.hit_test` answered —
## a point on a plane the lens trusts, or this is never called. Returns the state
## the ritual is in AFTER the tap, so a caller need not read it back.
##
## A tap with no room file, or with the room not on the stage, does nothing and
## says so: a ritual that advanced with nothing to align would end at "aligned"
## over an empty room.
func tap(at: Vector3) -> String:
	if not has_room():
		return _state
	# A RECALLED ALIGNMENT IS TAPPED OVER, NOT DEFENDED. What [offer] put on the
	# mesh is a coordinate in an ARCore origin that no longer exists; the words
	# beside it say so, and a finger landing on the ring centre means the person
	# has decided to say where the room is rather than let yesterday say it. The
	# first tap after a recall IS the centre tap.
	if _state == ST_ALIGNED and _recalled:
		_state = ST_UNALIGNED
	match _state:
		ST_UNALIGNED:
			_tap_world = at
			_state = ST_WALL
			_recalled = false
			stepped.emit(_state)
		ST_WALL:
			var pair := _room_pair(_tap_world, at)
			var got := RoomAnchor.solve(pair[0], _tap_world, pair[1], at)
			if not bool(got.ok):
				# THE REFUSAL IS THE ANCHOR'S OWN, and the ritual stays on this
				# step rather than restarting: the centre tap was fine, and
				# making somebody re-aim at it because their second tap was too
				# close is punishing the wrong tap.
				_why = String(got.why)
				_say()
				return _state
			_xform = got.xform
			_yaw = float(got.yaw_deg)
			_lever = float(got.lever_m)
			_why = ""
			_recalled = false
			_state = ST_ALIGNED
			_place()
			stepped.emit(_state)
			aligned.emit(_yaw, _lever)
	_say()
	return _state


## START THE RITUAL AGAIN. Offered always, and offered again after a recall: a
## stored alignment is a coordinate in an origin that no longer exists, so it is
## a starting guess and never a claim.
func realign() -> void:
	if not has_room():
		return
	_state = ST_UNALIGNED
	_why = ""
	_recalled = false
	_place()
	_say()


## Whether the alignment now on the mesh is yesterday's guess rather than today's
## measurement. The door reads this to know a tap is still worth taking.
func recalled() -> bool:
	return _recalled


## THE EYE, ONCE A FRAME, FOR THE DEBUG LINE AND NOTHING ELSE. The room is not
## drawn relative to this and never may be — it is a Node3D in the stage's world,
## the camera is a different node in the same world, and the whole feature is that
## sentence. This is here so the next field report carries NUMBERS: a person
## walking two metres and watching the "eye" figure not change knows the pose feed
## is dead without reading a line of code.
func note_eye(eye: Transform3D) -> void:
	_eye = eye
	_eye_seen = true
	_say()


## THE TWO ROOM-FRAME POINTS the taps correspond to. Static and pure so the
## convention is one function a person can read.
##
## The FIRST is the room file's own origin, at its floor — which for a room
## solved from a ring take IS the ring centre, because that is where the ring
## was laid out around. The SECOND is that point pushed along [WALL_AXIS] by
## exactly the length of the world-frame baseline, so the second tap contributes
## a DIRECTION and nothing else: a short lever shows up as yaw uncertainty
## (`RoomAnchor.trust_line` prints it) and never as a room that changed size.
func _room_pair(world_a: Vector3, world_b: Vector3) -> Array:
	var y := floor_of(_points)
	var a := Vector3(0.0, y, 0.0)
	var flat := Vector2(world_b.x - world_a.x, world_b.z - world_a.z)
	return [a, a + WALL_AXIS * flat.length()]


func aligned_now() -> bool:
	return _state == ST_ALIGNED


func xform() -> Transform3D:
	return _xform


func yaw_deg() -> float:
	return _yaw


func lever_m() -> float:
	return _lever


## An alignment recalled from `RoomAnchor.Store`, offered as a STARTING GUESS.
## The state it produces is `aligned`, and the words beside it say where it came
## from — a room that snapped into place with no explanation is a room a person
## has no reason to believe.
func offer(recalled: Dictionary) -> bool:
	if recalled.is_empty() or not has_room():
		return false
	_xform = recalled.get("xform", Transform3D())
	_yaw = float(recalled.get("yaw_deg", 0.0))
	_lever = float(recalled.get("lever_m", 0.0))
	_state = ST_ALIGNED
	_recalled = true
	_why = ""
	_place()
	_say()
	return true


func _place() -> void:
	if _mesh == null or not is_instance_valid(_mesh):
		return
	# UNALIGNED MEANS UNDRAWN. A room file put into the world at the identity is
	# a room standing wherever the phone happened to be held, which looks like
	# an alignment and is not one.
	_mesh.visible = _state == ST_ALIGNED
	_mesh.transform = _xform


# ── then and now ─────────────────────────────────────────────────────────────


func _on_slider(v: float) -> void:
	set_opacity(v)


## 1 is THEN — the room as it was solved. 0 is NOW — nothing drawn, the camera
## alone. Everything between is both.
func set_opacity(v: float) -> void:
	_opacity = clampf(v, 0.0, 1.0)
	if _slider != null and not is_equal_approx(_slider.value, _opacity):
		_slider.value = _opacity
	_apply()
	_say()


func opacity() -> float:
	return _opacity


func _apply() -> void:
	if _mat == null:
		return
	_mat.albedo_color = Color(1.0, 1.0, 1.0, _opacity)


# ── the words, and there is never a state without them ───────────────────────


## The lens refused, or the room went away. Handed the sentence verbatim, as
## every deck under `docs/SURFACE.md`'s LAW OF THE DARK is.
func set_waiting(why: String) -> void:
	_waiting = why
	_say()


func waiting() -> String:
	return _waiting


## THE LINE, and there is one in every state. Index 0 is what the deck says;
## higher indices are the detail, which is how `body_deck.gd` and
## `calib_overlay.gd` already shape this.
func hud_line(i: int = 0) -> String:
	if i == 0:
		if _waiting != "":
			return _waiting
		match _state:
			ST_NO_FILE:
				return "no room to show - %s" % (
					_why if _why != "" else "no room file has been read")
			ST_NO_LENS:
				return _why if _why != "" else "no lens here"
			ST_UNALIGNED, ST_WALL:
				var extra := "  (%s)" % _why if _why != "" else ""
				return "%s%s" % [instruction(), extra]
			ST_ALIGNED:
				var note := ""
				if _recalled:
					note = "  ·  yesterday's guess - tap to re-aim"
				return "the room as it was  ·  %s%s" % [RoomAnchor.trust_line(
					_lever, _yaw), note]
		return _state
	if i == 1:
		if not has_room():
			return ""
		return "%d points  ·  origin %s  ·  source %s  ·  %.0f%% then" % [
			_points.size(), _origin, _source, _opacity * 100.0]
	if i == 2:
		return debug_line()
	return ""


## THE ONE HONEST DEBUG LINE, and it is here because a field report that says
## "it moved with the phone" cannot be argued with and cannot be fixed. Shown
## only while the room is actually standing in the world, and every number in
## it is about something a person can walk around and check:
##
##   * ANCHOR — the yaw the two taps solved and where the room file's origin
##     was put, in the session's frame. Both are exactly what [_place] wrote
##     onto the mesh.
##   * EYE — where the phone is, in the same frame, straight off the stage's
##     camera. IF THIS DOES NOT CHANGE WHILE A PERSON WALKS, THE POSE FEED IS
##     DEAD and everything drawn is a sticker on the glass. That single
##     reading is what this line was added for.
##   * AWAY — how far the eye is from the room's origin, which is the number
##     that says whether the ghost is where the person is standing or a street
##     away.
func debug_line() -> String:
	if _state != ST_ALIGNED:
		return ""
	var o := _xform.origin
	var head := "anchor %+.1f° at (%.2f, %.2f, %.2f)  ·  %d pts" % [
		_yaw, o.x, o.y, o.z, _points.size()]
	if not _eye_seen:
		return "%s  ·  eye NOT FED - the camera has had no pose" % head
	var e := _eye.origin
	return "%s  ·  eye (%.2f, %.2f, %.2f)  ·  away %.2f m" % [
		head, e.x, e.y, e.z, e.distance_to(o)]


## THE LENS ITSELF REFUSED. Its own sentence, not a second guess at it — there
## is exactly one place that question is asked (`LensSense.contention`) and this
## repeats what it said.
func refuse_lens(why: String) -> void:
	_state = ST_NO_LENS
	_why = why
	_place()
	_say()


func why() -> String:
	return _why


func _say() -> void:
	if _words == null:
		return
	var rows: Array[String] = []
	# THREE LINES AT MOST, AND THE THIRD IS THE NUMBERS. An empty one is dropped
	# rather than printed blank: a state with nothing to add says nothing, and
	# the line above it still says everything the LAW OF THE DARK requires.
	for i in 3:
		var row := hud_line(i)
		if row != "":
			rows.append(row)
	_words.text = "\n".join(rows)
	if _slider != null:
		# THE SLIDER IS ONLY OFFERED WHEN THERE IS SOMETHING TO FADE. A control
		# that does nothing is a control a person presses twice and then stops
		# believing.
		_slider.visible = _state == ST_ALIGNED


## One line for the instrument panel.
func line() -> String:
	return "window  %s  ·  %s" % [_state, hud_line(0)]
