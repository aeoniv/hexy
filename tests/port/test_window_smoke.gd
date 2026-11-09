extends SceneTree
## THE TIME WINDOW, PINNED — `scripts/lens/window_tenant.gd`, headless, with a
## room file built in this suite and no lens anywhere.
##
## THE THREE THINGS THIS IS ABOUT:
##   1. THE CHEAPEST HONEST PATH IS THE ONE TAKEN. One ArrayMesh surface of
##      PRIMITIVE_POINTS, unshaded, one draw call — asserted rather than
##      commented, because "we chose points" in a docstring and a MultiMesh in
##      the code is how a comment becomes a lie.
##   2. THE RITUAL HAS NO SILENT STATES. Every state answers `hud_line(0)` with
##      words, including the two that are refusals.
##   3. ONE TOUCH, AND ONLY ONE. `overlay_stack.gd` rule 2: the tenant is
##      input-transparent and the slider is not.
##
## Prints === ALL PASS === or fails.

const TimeWindow = preload("res://scripts/logic/lens/window_tenant.gd")
const RoomFile = preload("res://scripts/logic/lens/room_file.gd")
const RoomAnchor = preload("res://scripts/logic/lens/room_anchor.gd")
const Stack = preload("res://tests/port/support/overlay_stack.gd")

var _fails := 0
## EVERY CHECK IS COUNTED. Raise this floor when checks are added.
const MIN_CHECKS := 90
var _checks := 0


func _check(cond: bool, what: String) -> void:
	_checks += 1
	if cond:
		print("PASS ", what)
	else:
		_fails += 1
		printerr("FAIL ", what)


## A small room, in its own frame: a floor at y = 0 with a few floaters below it,
## and a wall out along +Z.
func _room() -> Dictionary:
	var pts := PackedVector3Array()
	var cols := PackedColorArray()
	for i in 200:
		pts.append(Vector3((i % 20) * 0.25, 0.0, float(i / 20) * 0.25))
		cols.append(Color8(120, 130, 140))
	# The floaters a splat always has under its floor. `floor_of` must not take
	# them for the floor.
	pts.append(Vector3(0.0, -3.0, 0.0))
	cols.append(Color8(1, 1, 1))
	return RoomFile.parse(RoomFile.compose(pts, cols, "metricframe",
		"take-0031"))


func _initialize() -> void:
	print("--- the time window: a room as it was, in the room as it is ---")
	_the_tenant()
	_the_world()
	_the_recall()
	_the_mesh()
	_the_ritual()
	_the_slider()
	_the_words()
	print("checks: ", _checks, " (floor ", MIN_CHECKS, ")")
	if _checks < MIN_CHECKS:
		_fails += 1
		printerr("FAIL only ", _checks, " checks ran; the floor is ", MIN_CHECKS)
	if _fails == 0:
		print("=== ALL PASS ===")
	else:
		printerr("=== %d FAILED ===" % _fails)
	quit(1 if _fails > 0 else 0)


func _the_tenant() -> void:
	print("\n-- a tenant of the stack, and it keeps the stack's two rules --")
	var w := TimeWindow.new()
	_check(w is Control, "the window IS a Control, so the stack can hold it")
	_check(w.mouse_filter == Control.MOUSE_FILTER_IGNORE,
		"input-transparent from birth - one full-rect tenant at STOP makes the "
		+ "whole app unpressable")
	_check(w.anchor_right == 1.0 and w.anchor_bottom == 1.0,
		"...and full-rect, because an overlay covers the room it draws on")
	var slider: HSlider = w.get_node("ThenNow")
	_check(slider != null
			and slider.mouse_filter == Control.MOUSE_FILTER_STOP,
		"THE SLIDER IS THE ONE THING THAT EATS A TOUCH, and it is the only one")
	var words: Label = w.get_node("Words")
	_check(words != null and words.mouse_filter == Control.MOUSE_FILTER_IGNORE,
		"...the words beside it do not")
	_check(w.state() == TimeWindow.ST_NO_FILE,
		"a window with no room file knows it: `%s`" % w.state())
	_check(w.hud_line(0).find("no room") != -1,
		"...and SAYS it, which is the law of the dark: `%s`" % w.hud_line(0))

	var s := Stack.new()
	_check(s.add(TimeWindow.TENANT, w),
		"it goes up as `%s` in the stack" % TimeWindow.TENANT)
	_check(s.has(TimeWindow.TENANT), "...and the stack has it")
	_check(s.drop(TimeWindow.TENANT), "...and takes it away again")
	s.free()


func _the_mesh() -> void:
	print("\n-- one surface, one draw call, four hundred thousand dots --")
	var w := TimeWindow.new()
	var world := Node3D.new()
	_check(w.take(_room()), "a v1 room file is taken: %s" % w.why())
	_check(w.point_count() == 201, "...with all of its points: %d"
		% w.point_count())
	_check(w.origin_tag() == "metricframe" and w.source_tag() == "take-0031",
		"...and its provenance, which is the only thing a room carries about "
		+ "where it came from")
	w.attach(world)
	_check(w.up(), "the room goes into the stage's world")
	var mesh: MeshInstance3D = world.get_child(0)
	_check(mesh != null and mesh.mesh != null, "...as one MeshInstance3D")
	var am: ArrayMesh = mesh.mesh
	_check(am.get_surface_count() == 1,
		"ONE SURFACE - a room is one draw call, not four hundred thousand")
	_check(am.surface_get_primitive_type(0) == Mesh.PRIMITIVE_POINTS,
		"...of PRIMITIVE_POINTS, which is the choice the class doc argues for")
	_check(world.get_child_count() == 1,
		"...and there is no MultiMesh beside it - 19 MB of transforms written "
		+ "by GDScript is the path NOT taken")
	var mat: StandardMaterial3D = mesh.material_override
	_check(mat != null and mat.shading_mode
			== BaseMaterial3D.SHADING_MODE_UNSHADED,
		"UNSHADED - these colours were solved from photographs of a lit room")
	_check(mat.vertex_color_use_as_albedo,
		"...and the colour comes off the vertex, where the room file put it")
	_check(mat.use_point_size and is_equal_approx(mat.point_size,
			TimeWindow.POINT_PX),
		"...at %.0f screen pixels a point" % TimeWindow.POINT_PX)
	_check(mat.transparency == BaseMaterial3D.TRANSPARENCY_ALPHA,
		"ALPHA rather than scissor, because then/now is a FADE")
	_check(mat.depth_draw_mode == BaseMaterial3D.DEPTH_DRAW_DISABLED,
		"...and no depth write: transparent points that occluded each other in "
		+ "draw order would be occluding in no order at all")
	_check(mesh.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF,
		"a ghost of a room casts no shadow on the room")
	_check(not mesh.visible,
		"AND IT IS NOT DRAWN YET - a room at the identity is a room standing "
		+ "wherever the phone was held, which looks like an alignment")

	# THE FLOOR IS A QUANTILE, NOT A MINIMUM.
	var y := TimeWindow.floor_of(w._points)
	_check(abs(y) < 0.01,
		"the floor reads %.3f - the floater at -3 m did not become the floor"
		% y)
	_check(abs(TimeWindow.floor_of(PackedVector3Array())) < 0.0001,
		"...and an empty room has a floor of zero rather than a crash")

	w.drop()
	_check(not w.up(), "the room comes out of the world again")
	_check(w.state() == TimeWindow.ST_UNALIGNED,
		"...and the alignment goes with it - it was a map into an ARCore origin "
		+ "that no longer exists")
	world.free()
	w.free()


func _the_ritual() -> void:
	print("\n-- two taps, in an order, with words at every step --")
	var w := TimeWindow.new()
	var world := Node3D.new()
	w.take(_room())
	w.attach(world)
	_check(w.state() == TimeWindow.ST_UNALIGNED,
		"a room with no alignment is `%s`" % w.state())
	_check(w.instruction() == RoomAnchor.WORDS[RoomAnchor.TAP_CENTRE],
		"...and the instruction is the anchor's own: `%s`" % w.instruction())

	# THE PERSON STANDS AT THE RING CENTRE, taps, walks toward the taped wall
	# and taps again. The room file's +Z is that wall by convention.
	var centre := Vector3(1.0, -1.4, -2.0)
	_check(w.tap(centre) == TimeWindow.ST_WALL, "the first tap moves to the wall")
	_check(w.instruction() == RoomAnchor.WORDS[RoomAnchor.TAP_WALL],
		"...and asks for it in words: `%s`" % w.instruction())
	_check(not w.aligned_now(), "...and is NOT aligned halfway through")

	# A second tap on top of the first: refused, and the ritual does not restart.
	var stuck := w.tap(centre + Vector3(0.05, 0.0, 0.0))
	_check(stuck == TimeWindow.ST_WALL,
		"TWO TAPS AT THE SAME PLACE DO NOT ALIGN A ROOM, and the ritual stays "
		+ "on the step the good tap already passed")
	_check(w.why().find("tap again") != -1,
		"...saying so in the anchor's own words: `%s`" % w.why())
	_check(w.hud_line(0).find("tap again") != -1,
		"...and the glass carries it: `%s`" % w.hud_line(0))

	# A real second tap, three metres along world -X. The room's +Z must end up
	# pointing that way.
	var wall := centre + Vector3(-3.0, 0.0, 0.0)
	_check(w.tap(wall) == TimeWindow.ST_ALIGNED, "the second tap aligns the room")
	_check(w.aligned_now() and w.why() == "",
		"...with nothing left to complain of")
	var mesh: MeshInstance3D = world.get_child(0)
	_check(mesh.visible, "...and NOW it is drawn")
	var xf: Transform3D = w.xform()
	_check(mesh.transform.origin.is_equal_approx(xf.origin),
		"...standing at the transform the taps produced: %v" % xf.origin)
	# The centre tap is the pivot: the room's origin-at-floor must land on it.
	var room_a := Vector3(0.0, TimeWindow.floor_of(w._points), 0.0)
	_check((xf * room_a).distance_to(centre) < 0.001,
		"THE CENTRE TAP IS THE PIVOT - the room's own centre lands exactly "
		+ "where a person aimed at it")
	# And +Z points at the wall they walked to.
	var facing := (xf * (room_a + Vector3(0.0, 0.0, 1.0)) - centre).normalized()
	_check(facing.distance_to(Vector3(-1.0, 0.0, 0.0)) < 0.001,
		"...and the room's +Z faces the wall the second tap named: %v" % facing)
	_check(abs(w.lever_m() - 3.0) < 0.001,
		"the lever is the three metres that were walked: %.3f m" % w.lever_m())
	_check(RoomAnchor.trust_line(w.lever_m(), w.yaw_deg()).find("lever") != -1,
		"...and it is printed beside the yaw, so a crooked room has a cause")

	w.realign()
	_check(w.state() == TimeWindow.ST_UNALIGNED and not mesh.visible,
		"THE RITUAL IS ALWAYS ON OFFER - realign puts the room away and asks "
		+ "again")

	# A recalled alignment is a STARTING GUESS, and it is offered the same way.
	var store := RoomAnchor.Store.new("user://window_smoke_anchors.json")
	var got := RoomAnchor.solve(room_a, centre, room_a + Vector3(0, 0, 3.0),
		wall)
	store.remember(w.origin_tag(), got)
	var back := RoomAnchor.Store.new("user://window_smoke_anchors.json")
	_check(w.offer(back.recall(w.origin_tag())),
		"a room aligned yesterday is offered its alignment back")
	_check(w.aligned_now() and mesh.visible,
		"...and the room stands again without a tap")
	_check(not w.offer({}),
		"...but nothing recalled is nothing offered, rather than an identity")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(
		"user://window_smoke_anchors.json"))

	# A TAP WITH NO ROOM DOES NOTHING.
	var empty := TimeWindow.new()
	_check(empty.tap(Vector3.ZERO) == TimeWindow.ST_NO_FILE,
		"a ritual with nothing to align does not advance to `aligned` over an "
		+ "empty room")
	empty.free()

	world.free()
	w.free()


func _the_slider() -> void:
	print("\n-- then, and now --")
	var w := TimeWindow.new()
	var world := Node3D.new()
	w.take(_room())
	w.attach(world)
	var slider: HSlider = w.get_node("ThenNow")
	_check(not slider.visible,
		"nothing to fade means no slider - a control that does nothing is one "
		+ "a person stops believing")
	w.tap(Vector3.ZERO)
	w.tap(Vector3(2.0, 0.0, 0.0))
	_check(w.aligned_now() and slider.visible,
		"...and it appears with the room it fades")
	_check(is_equal_approx(w.opacity(), 1.0),
		"it starts at THEN - the room as it was solved")
	var mat: StandardMaterial3D = (world.get_child(0) as MeshInstance3D).material_override
	_check(is_equal_approx(mat.albedo_color.a, 1.0), "...opaque, on the mesh")
	w.set_opacity(0.0)
	_check(is_equal_approx(mat.albedo_color.a, 0.0),
		"NOW is the camera alone - the room fades out entirely")
	_check(is_equal_approx(slider.value, 0.0),
		"...and the slider follows the value, both ways round")
	w.set_opacity(0.4)
	_check(is_equal_approx(mat.albedo_color.a, 0.4),
		"and everything between is both: %.2f" % mat.albedo_color.a)
	w.set_opacity(4.0)
	_check(is_equal_approx(w.opacity(), 1.0),
		"...clamped, so no caller can ask for a room twice as real")
	_check(w.hud_line(1).find("100% then") != -1,
		"the second line says how much of THEN is on the glass: `%s`"
		% w.hud_line(1))
	world.free()
	w.free()


func _the_words() -> void:
	print("\n-- and there is no state that draws nothing and says nothing --")
	var w := TimeWindow.new()
	_check(w.hud_line(0) != "",
		"NO ROOM FILE: `%s`" % w.hud_line(0))
	w.take({"ok": false, "why": "there is no room file at user://room.ply"})
	_check(w.hud_line(0).find("no room file at") != -1,
		"...IN THE READER'S OWN WORDS, verbatim: `%s`" % w.hud_line(0))
	w.refuse_lens("the rig is armed")
	_check(w.state() == TimeWindow.ST_NO_LENS
			and w.hud_line(0) == "the rig is armed",
		"THE LENS REFUSED, and the sentence is the lens's own rather than a "
		+ "second guess: `%s`" % w.hud_line(0))
	w.take(_room())
	_check(w.hud_line(0) == RoomAnchor.WORDS[RoomAnchor.TAP_CENTRE],
		"UNALIGNED: the next instruction, which is the only useful thing to "
		+ "say: `%s`" % w.hud_line(0))
	w.set_waiting("the rig took the camera")
	_check(w.hud_line(0) == "the rig took the camera",
		"...and a deck told why its source went away says THAT instead")
	_check(w.waiting() == "the rig took the camera",
		"...and can be asked what it is waiting for")
	w.set_waiting("")
	_check(w.hud_line(0) == RoomAnchor.WORDS[RoomAnchor.TAP_CENTRE],
		"...and hands its own sentence back when the camera comes home")
	var world := Node3D.new()
	w.attach(world)
	w.tap(Vector3.ZERO)
	w.tap(Vector3(0.0, 0.0, 2.0))
	_check(w.hud_line(0).find("as it was") != -1,
		"ALIGNED: `%s`" % w.hud_line(0))
	_check(w.line().find(TimeWindow.ST_ALIGNED) != -1,
		"and one line for the panel, in every state: `%s`" % w.line())
	for st: String in [TimeWindow.ST_NO_FILE, TimeWindow.ST_NO_LENS,
			TimeWindow.ST_UNALIGNED, TimeWindow.ST_WALL, TimeWindow.ST_ALIGNED]:
		_check(st != "" and st == st.to_lower(),
			"the state `%s` is named after what is TRUE, in words" % st)
	world.free()
	w.free()


## THE ROOM STANDS IN THE WORLD, AND THE CAMERA MOVES THROUGH IT — the whole
## feature, pinned. A field report said the ghost moved with the phone like a
## sticker on the glass, and there are exactly two shapes that bug can have in
## this file: the mesh parented under the eye, or the eye never told where the
## phone is. Both are asserted against here, on the real `overlay_stack.gd`.
func _the_world() -> void:
	print("
-- a thing standing in the room, not a sticker on the glass --")
	var s := Stack.new()
	var w := TimeWindow.new()
	s.add(TimeWindow.TENANT, w)
	w.take(_room())
	s.raise_stage()
	w.attach(s.world())
	var mesh: MeshInstance3D = w._mesh
	var eye: Camera3D = s.camera()
	_check(mesh.get_parent() == s.world(),
		"THE POINTS ARE A CHILD OF THE WORLD - the one place a thing that stays "
		+ "put can live")
	var under_eye := false
	var up: Node = mesh
	while up != null:
		if up == eye:
			under_eye = true
		up = up.get_parent()
	_check(not under_eye,
		"...and the EYE IS NOWHERE ABOVE IT - a mesh under the camera is a mesh in "
		+ "camera space, which is a sticker with extra steps")
	_check(eye.get_parent() != mesh and eye.get_parent() == s.world().get_parent(),
		"...the camera is a SIBLING of the world it looks at")

	# ALIGN, then walk the eye and watch the room not follow.
	w.tap(Vector3(0.0, 0.0, 0.0))
	w.tap(Vector3(0.0, 0.0, 2.0))
	_check(w.aligned_now(), "the room is aligned by two taps")
	var stood := mesh.transform
	var world_stood := s.world().transform
	s.set_pose(Transform3D(Basis(Vector3.UP, deg_to_rad(37.0)),
		Vector3(2.5, 1.4, -3.0)))
	_check(eye.transform.origin.is_equal_approx(Vector3(2.5, 1.4, -3.0)),
		"the eye goes where the phone went: %v" % eye.transform.origin)
	_check(mesh.transform.is_equal_approx(stood),
		"...AND THE ROOM DOES NOT GO WITH IT - the mesh is exactly where the taps "
		+ "put it")
	_check(s.world().transform.is_equal_approx(world_stood)
			and s.world().transform.is_equal_approx(Transform3D()),
		"...and the world it hangs in never moved either, so local IS global here")
	s.set_pose(Transform3D(Basis(Vector3.RIGHT, deg_to_rad(-20.0)),
		Vector3(-4.0, 1.6, 6.0)))
	_check(mesh.transform.is_equal_approx(stood),
		"...and a second pose, a tilt and a walk away, moves it no further")

	# THE DEBUG LINE, which is the only thing the next field report can carry.
	_check(w.debug_line().find("NOT FED") != -1,
		"A CAMERA NOBODY HAS FED SAYS SO, in the one line a person can read off "
		+ "the glass: `%s`" % w.debug_line())
	w.note_eye(eye.transform)
	var dbg := w.debug_line()
	_check(dbg.find("anchor") != -1 and dbg.find("eye") != -1
			and dbg.find("away") != -1,
		"...and once it has: `%s`" % dbg)
	_check(dbg.find("-4.00") != -1,
		"...carrying the eye's own numbers, so a ghost that does not move has a "
		+ "figure beside it that does not change")
	_check(w.hud_line(2) == dbg,
		"...as the third line of the tenant's own words")
	_check(w.get_node("Words").text.find(dbg) != -1,
		"...and it is actually on the glass, not merely available")

	# AND THE STAGE CAN GO DOWN AND COME BACK. `drop_stage` frees every child of
	# the world without telling this file, and an idempotence guard that watched
	# only the world node would refuse to build the room ever again.
	s.drop_stage()
	_check(not w.up(), "a stage taken down takes the room's mesh with it")
	s.raise_stage()
	w.attach(s.world())
	_check(w.up() and w._mesh != mesh,
		"...AND A STAGE RAISED AGAIN GETS A NEW ONE - the room comes back rather "
		+ "than staying gone in silence")
	s.free()


## A RECALLED ALIGNMENT IS YESTERDAY'S GUESS, AND A FINGER OVERRULES IT.
func _the_recall() -> void:
	print("
-- yesterday's guess, and the tap that overrules it --")
	var w := TimeWindow.new()
	var world := Node3D.new()
	w.take(_room())
	w.attach(world)
	var room_a := Vector3(0.0, TimeWindow.floor_of(w._points), 0.0)
	var got := RoomAnchor.solve(room_a, Vector3(9.0, 0.0, 9.0),
		room_a + Vector3(0.0, 0.0, 3.0), Vector3(12.0, 0.0, 9.0))
	_check(w.offer(got), "a room aligned in another session is offered back")
	_check(w.aligned_now() and w.recalled(),
		"...and it SAYS it is a memory rather than a measurement")
	_check(w.hud_line(0).find("yesterday") != -1,
		"...on the glass, where the person deciding whether to re-aim is looking: "
		+ "`%s`" % w.hud_line(0))
	var centre := Vector3(1.0, 0.0, -2.0)
	_check(w.tap(centre) == TimeWindow.ST_WALL,
		"A TAP OVER A RECALLED ALIGNMENT STARTS THE RITUAL - the first tap after a "
		+ "recall IS the centre tap")
	_check(not w.recalled(), "...and the memory stops claiming to be one")
	_check(w.tap(centre + Vector3(0.0, 0.0, 3.0)) == TimeWindow.ST_ALIGNED,
		"...and the second tap aligns the room where the person says it is")
	_check(not w.recalled() and w.hud_line(0).find("yesterday") == -1,
		"...with nothing left saying yesterday")
	_check((w.xform() * room_a).distance_to(centre) < 0.001,
		"THE ROOM MOVED TO THE NEW TAPS rather than defending the old transform")
	world.free()
	w.free()
