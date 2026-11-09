extends CanvasLayer
## (port batch 2) test support: ix64-hexy scripts/ui/overlay_stack.gd verbatim, for window_smoke only (the window tenant is not wired in the port).
## EVERYTHING THAT IS NOT THE CAMERA — one stack, above the picture, under the
## controls.
##
## THE LAW THIS FILE IS THE OTHER HALF OF (docs/SURFACE.md):
##
##   One screen. The camera is its background. EVERYTHING ELSE IS AN OVERLAY.
##   No feature mounts a fullscreen surface.
##
## WHAT IT REPLACES. Three surfaces, each hand-rolling its own mount, teardown,
## camera hold and refusal sentence: `LensView` at layer 6, `CalibRoom` at 12 and
## `BodyDeck` at 12. Two of those painted a full-rect opaque fill over the whole
## glass — which is why the body screen with the camera switched off was a black
## rectangle — and none of them could hide the control bar at 15, so a person
## could always press a button they could no longer see the effect of. About six
## hundred lines of main.gd were the same mount-and-put-back ritual written
## three times with different nouns.
##
## Now a feature adds a tenant and takes it away again, and everything else —
## the layer, the ordering, the input transparency, the freeing — is here.
##
## ── WHY A SUBVIEWPORT AND NOT THE MAIN WORLD ─────────────────────────────────
## (moved verbatim from `lens_view.gd`, whose reasoning this stack inherited
## along with its nodes.)
##
## Godot draws 3D first and every CanvasItem over it, so a camera image on a
## CanvasLayer would sit ON TOP of any arrow drawn in the main world — exactly
## backwards. The classic fixes (a BG_CANVAS environment, or a quad welded to the
## camera's near plane) both reach into the app's own World3D, which hexy's one
## screen owns for its own reasons.
##
## So this owns a SubViewport with its own world and a transparent background:
## the picture is a TextureRect underneath (`picture_surface.gd` now), the
## primitives are 3D inside the viewport above, and neither one has to know the
## other exists.
##
## ── AND WHY THE TWO LINE UP ──────────────────────────────────────────────────
##
## `IxLens` tells ARCore the display's geometry, so the bytes that arrive are
## ALREADY cropped and rotated to the glass, and `lens_projection` describes that
## same frustum. So the picture is stretched edge to edge — not
## `KEEP_ASPECT_COVERED`, which would crop a frame ARCore already cropped and
## slide everything drawn over it sideways — and the 3D camera's field of view is
## read off the projection matrix rather than guessed. When those two agree, a
## LABEL sits on the thing it names. When they do not, it sits near it, and near
## is the failure this whole feature is judged on.
##
## ── THE TWO RULES EVERY TENANT KEEPS ─────────────────────────────────────────
##
##   1. NO TENANT PAINTS A FULL-RECT OPAQUE BACKGROUND. The camera is the
##      background. A tenant that fills the glass is a fullscreen surface with
##      extra steps, and the law above forbids exactly that.
##   2. NO TENANT EATS A TOUCH IT DOES NOT USE. Everything added through [add]
##      is forced to MOUSE_FILTER_IGNORE unless it says otherwise by being a
##      Button — a Control defaults to STOP, and one full-rect tenant at STOP
##      makes the whole app unpressable.
##
## `tests/overlay_smoke.gd` asserts both against every tenant this app has.

## A tenant arrived or left. `who` is the tenant's name; `up` says which.
signal tenant_changed(who: String, up: bool)

## A person put the AR stage away. THE SESSION GOES WITH IT — the second half of
## the ruling `lens_view.gd` was built for, inherited here along with its nodes:
## a surface holding a camera open must be closable by something a person can
## see, and closing it must stop the session rather than merely hide it.
signal closed()

## ── THE CANVAS LAYER MAP, WRITTEN DOWN ONCE ─────────────────────────────────
##
## Every CanvasLayer number this app uses, in draw order, with the file that
## sets it. It is written here because it was NOT written anywhere, and the
## cost of that was a silent collision: this stack and the stage voice were
## both on 8 (field, 2026-09-07), which means the ordering between the AR stage
## and the creature's spoken line was whatever order the two nodes happened to
## enter the tree in — different between a cold start and a resume, and no
## error either way.
##
##    0  the room — main.gd's own Node2D: the creature, the visitors, the radar
##       wedge. Anything that is a plain child of main draws here.
##    4  the picture .............. ui/picture_surface.gd   (the camera IS the
##                                  background; nothing may be under it)
##    7  the overlay stack ........ THIS FILE (the AR stage and its tenants)
##    8  the stage voice .......... shell/sense_wiring.gd   (spoken beats, the
##                                  reticle, the guide — over the camera image)
##   15  the bar and the transcript  shell/bar_wiring.gd
##   16  the radar dial ........... shell/visitor_stage.gd
##   18  the ask sheet ............ social/ask_sheet.gd     (ABOVE the
##                                  transcript and the dial: it is the one
##                                  overlay a keyboard pushes up, and behind
##                                  the transcript it typed where it could not
##                                  be read — see ask_sheet.gd's own note)
##   19  the inside dashboard .... shell/inside_dashboard.gd (v8 step 4 — the
##                                  panel `[ inside ]` opens: full-glass, modal,
##                                  ABOVE the ask sheet because it covers
##                                  everything and a sheet drawn over it would
##                                  be a control on top of a whole surface)
##   20  the workshop ............. ui/workshop.gd          (modal by
##                                  construction; nothing is above it)
##
## Two rules hold the map together, and a new layer has to satisfy both:
##   • NOTHING THAT TAKES A TAP IS COVERED BY A THING THAT CANNOT. The way out
##     of every overlay is a button on the bar, so the bar outranks all of them.
##   • NO TWO OWNERS SHARE A NUMBER. Ties are resolved by tree order, which is
##     not a decision anybody wrote down.
##
## ABOVE THE PICTURE (4), under the stage voice (8), the controls (15) and the
## ask sheet (18). SEVEN rather than eight because eight was taken, and BELOW
## rather than above because of what the two things are: this stack is scene
## geometry drawn over the room, and the stage voice is the caption on it —
## the spoken line, the reticle and the walking guide are how a person aims the
## phone, and they must never end up behind the very stage they are aiming it
## at. While the two shared a number, which of them won was tree order: the
## same app answered differently on a cold start and on a resume, with no error
## either way.
const LAYER := 7

## The frustum the pose is drawn in. Near is close enough that a GHOST at arm's
## length is not clipped; far is a room, not a landscape.
const NEAR := 0.05
const FAR := 100.0

## What the camera's vertical field of view falls back to if no projection has
## arrived. The Fold's back lens, approximately, and approximate is fine for the
## one frame before the real number lands.
const FOV_FALLBACK := 60.0

var _stage: SubViewportContainer = null
var _port: SubViewport = null
var _cam: Camera3D = null
var _world: Node3D = null
var _fov := FOV_FALLBACK
var _stage_up := false
var _shut: Button = null

## name -> Control. Insertion order is draw order, which is why it is a
## dictionary of nodes rather than a set of names.
var _tenants := {}

## The glass this stack is confined to; see [method fit].
var _glass := Rect2()


func _init() -> void:
	name = "OverlayStack"
	layer = LAYER

	_stage = SubViewportContainer.new()
	_stage.name = "Stage"
	_stage.set_anchors_preset(Control.PRESET_FULL_RECT)
	_stage.stretch = true
	_stage.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_stage.visible = false
	add_child(_stage)

	_port = SubViewport.new()
	_port.name = "Port"
	# TRANSPARENT, or the room is behind a grey rectangle. This one line is the
	# whole reason the split works.
	_port.transparent_bg = true
	_port.handle_input_locally = false
	# OFF UNTIL RAISED. Nothing is drawn for a stage nobody asked for — and
	# hiding a CanvasLayer does NOT stop a SubViewport rendering, so the update
	# mode is switched with the surface, both ways.
	_port.render_target_update_mode = SubViewport.UPDATE_DISABLED
	_stage.add_child(_port)

	_world = Node3D.new()
	_world.name = "World"
	_port.add_child(_world)

	_cam = Camera3D.new()
	_cam.name = "Eye"
	# VERTICAL FOV, because that is what a GL projection matrix's [5] is, and
	# reading it as horizontal is a two-degree error nobody would ever find.
	_cam.keep_aspect = Camera3D.KEEP_HEIGHT
	_cam.fov = _fov
	_cam.near = NEAR
	_cam.far = FAR
	_cam.current = true
	_port.add_child(_cam)

	# THE WAY OUT, and it is a real button rather than a back gesture. It is the
	# one control this file owns, it is visible only while the stage is, and it
	# is the exception that proves rule 2: everything else here is
	# input-transparent, and this is the single thing a thumb is meant to find.
	_shut = Button.new()
	_shut.name = "Shut"
	_shut.text = "close lens"
	_shut.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_shut.offset_left = -180.0
	_shut.offset_top = 24.0
	_shut.offset_right = -24.0
	_shut.offset_bottom = 96.0
	_shut.visible = false
	_shut.pressed.connect(func(): closed.emit())
	add_child(_shut)


# ── the flat tenants ─────────────────────────────────────────────────────────


## PUT A CONTROL ON THE GLASS, by name. Returns whether it went up; a second
## tenant under the same name is refused rather than silently replacing the
## first, because a replaced tenant is a node nobody freed.
##
## The two rules are enforced here rather than trusted: every tenant is anchored
## full-rect and forced input-transparent. A tenant that needs a press puts a
## Button inside itself and sets that button's filter — the stack will not make
## a whole screen pressable on a tenant's behalf.
func add(who: String, node: Control) -> bool:
	if who == "" or node == null or _tenants.has(who):
		return false
	node.set_anchors_preset(Control.PRESET_FULL_RECT)
	node.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_tenants[who] = node
	add_child(node)
	# ...AND INTO THE GLASS, if somebody has said where the glass is. A tenant
	# that arrives after the first `fit` would otherwise be full-rect while
	# every other layer is stage-sized, which is the skeleton drawn over the
	# tray while the picture under it stops at the tray's lip.
	_fit_one(node)
	tenant_changed.emit(who, true)
	return true


## ── THE STAGE IS THE GLASS ABOVE THE TRAY (field, 2026-09-07) ──────────────
##
## Everything on this layer used to be anchored to the whole viewport, which
## meant `[ body ]` drew a skeleton over the transcript and the things tray as
## happily as over the room. The picture under it is confined to
## `visitor_stage.stage_rect()`; a pose drawn in a different rect from the
## image it is a pose OF is not an overlay, it is a second picture.
##
## SO THE SAME RECT GOVERNS BOTH, passed in every frame by whoever ticks the
## glass. Zero is ignored, for the same reason it is in `picture_surface.fit`:
## one frame between a rotation and a layout pass must not fold the stage away.
func fit(r: Rect2) -> void:
	if r.size.x <= 0.0 or r.size.y <= 0.0:
		return
	_glass = r
	_fit_one(_stage)
	for who: String in _tenants:
		_fit_one(_tenants[who])


## The rect this stack is confined to. Zero until somebody has said.
func glass() -> Rect2:
	return _glass


func _fit_one(node: Control) -> void:
	if node == null or _glass.size.x <= 0.0 or _glass.size.y <= 0.0:
		return
	node.set_anchors_preset(Control.PRESET_TOP_LEFT)
	node.position = _glass.position
	node.size = _glass.size


## TAKE ONE DOWN AND FREE IT. Idempotent — a feature may drop on close and again
## on teardown, and a drop of something that was never up is not an error.
func drop(who: String) -> bool:
	if not _tenants.has(who):
		return false
	var node: Control = _tenants[who]
	_tenants.erase(who)
	if is_instance_valid(node):
		remove_child(node)
		node.queue_free()
	tenant_changed.emit(who, false)
	return true


func has(who: String) -> bool:
	return _tenants.has(who)


func tenant(who: String) -> Control:
	return _tenants.get(who, null)


## Every tenant currently up, in the order they were added. The panel prints it
## and `tests/overlay_smoke.gd` walks it.
func tenants() -> Array:
	return _tenants.keys()


## Nobody is watching anything any more. Used on a mode change, where the law is
## the broker's law 3: a surface that belonged to a screen nobody is on cannot
## survive the screen.
func drop_all() -> void:
	for who: String in _tenants.keys():
		drop(who)


# ── the 3D stage, which is one tenant with a different shape ─────────────────


## RAISE THE AR STAGE. Separate from [add] because it is not a Control that
## draws: it is a viewport with a world in it, and its cost is a render target
## rather than a `_draw`.
func raise_stage() -> void:
	if _stage_up:
		return
	_stage_up = true
	_stage.visible = true
	_shut.visible = true
	_port.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	tenant_changed.emit("stage", true)


## DROP IT AND EMPTY IT. Every primitive in the world is freed: an ARROW left
## standing in a session that closed is a direction to a thing nobody is looking
## for any more.
func drop_stage() -> void:
	if not _stage_up:
		return
	_stage_up = false
	_stage.visible = false
	_shut.visible = false
	_port.render_target_update_mode = SubViewport.UPDATE_DISABLED
	for child in _world.get_children():
		_world.remove_child(child)
		child.queue_free()
	tenant_changed.emit("stage", false)


func stage_up() -> bool:
	return _stage_up


## THE THREE NAMES `lens_sense` CALLS. It owns the stage — main.gd does not
## raise it, does not lower it and does not feed it — and it has called them
## `mount`, `dismiss` and `mounted` since the ruling that built the view these
## nodes came out of. Renaming them here would be renaming the seam's law.
func mount() -> void:
	raise_stage()


func dismiss() -> void:
	drop_stage()


func mounted() -> bool:
	return _stage_up


## Where the primitives go. A door hands this its ARROW or its GHOST; nothing in
## here knows what any of them mean.
func world() -> Node3D:
	return _world


func camera() -> Camera3D:
	return _cam


## Where the phone is, straight onto the eye. The lens's transform IS the
## camera's transform — ARCore and Godot agree on handedness, on up, on metres
## and on cameras looking down local -Z, which `lens_sense.xform_of` says once so
## nobody has to say it twice.
##
## Set on the LOCAL transform, deliberately. The eye's parent is [world], which
## stands at the session's origin and never moves, so local and global are the
## same matrix — and the local one is the only one that can be read on a stack
## that has not been added to a tree yet, which is how the smoke test asserts
## this without a window.
func set_pose(xform: Transform3D) -> void:
	_cam.transform = xform


## THE FRUSTUM, out of ARCore's own sixteen. Godot's Camera3D takes an angle
## rather than a matrix, so this reads the one number that matters — `m[5]`, the
## vertical scale, which is `1 / tan(fovY / 2)` — and hands over the angle.
## Returns whether the matrix was one; an empty array is a session that has not
## produced a frame yet, and the fallback stands until it has.
func set_projection(m: Array) -> bool:
	if m.size() < 16:
		return false
	var sy := float(m[5])
	if sy <= 0.0001:
		return false
	var got := rad_to_deg(2.0 * atan(1.0 / sy))
	# A field of view outside this is not a phone camera, it is a matrix read
	# wrong, and a camera set from one would put every label somewhere else.
	if got < 20.0 or got > 140.0:
		_fov = FOV_FALLBACK
		return false
	_fov = got
	_cam.fov = _fov
	return true


## The two planes to ask a backend for a projection between, so the seam does not
## keep a second copy of numbers this file owns.
func near_far() -> Vector2:
	return Vector2(NEAR, FAR)


func fov() -> float:
	return _fov


## One line for the instrument panel.
func line() -> String:
	var flat := ", ".join(PackedStringArray(_tenants.keys()))
	return "overlays %s%s" % [
		flat if flat != "" else "none",
		"  ·  stage %.0f° fov" % _fov if _stage_up else ""]
