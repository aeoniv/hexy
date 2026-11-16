extends Node
## FIND, IN THE ROOM — the first door to borrow the lens. `docs/ar-lens.md`
## phase 4.
##
## WHAT THIS IS. When a hunt is live and the lens has the back camera, the thing
## being looked for gets an ARROW pointing at it and a LABEL standing on it, in
## the room, instead of only a bearing on the flat glass. It is the same
## sentence FIND already says, said somewhere a person can walk to.
##
## THE FLAT ARROW STAYS. `docs/SURFACE.md` rules that the guidance arrow is on
## the glass whether the radar dial is open or shut, and most phones have no
## ARCore at all. This does not replace it and cannot: on a phone with no lens,
## `lens.tracking()` is false forever and nothing here ever runs.
##
## ── THE HONEST PART, AND IT IS THE WHOLE DESIGN NOTE ─────────────────────────
##
## THE BEARING IS MEASURED. THE RANGE IS ASSUMED.
##
## EfficientDet gives a box in fractions of the frame. The horizontal centre of
## that box is a real angle off the phone's own heading — that is the number
## `_tick_find_pulse` has been turning into a haptic beat since Phase 14, and it
## is as true here as it is there. What the detector does NOT give is a
## distance: there is no depth in this pipeline, no plane hit under the thing (a
## bottle on a table is not on the floor ARCore found), and no world anchor for
## it anywhere.
##
## So the point this draws at is a RAY, not a position: the measured bearing, at
## [ASSUMED_M] metres, on the eye's own horizontal plane. That is enough for the
## one thing this feature is for — WHICH WAY TO TURN, including the off-screen
## case, which is the half the flat arrow does worst. It is NOT enough to say
## "the bottle is there" at a place on the floor, and this file deliberately
## does not: no GHOST, no ZONE, no anchor minted, nothing written into the
## lens's book of places. A mark placed at an invented distance would be a
## coordinate somebody could later believe.
##
## WHEN A REAL ANCHOR EXISTS — a plane hit under a detected thing, or a second
## phone's bearing crossed with this one — the point stops being a ray and this
## file changes in one function, [_at_bearing]. Nothing else here would move.
##
## ── AND IT OWNS NOTHING IT DID NOT MAKE ──────────────────────────────────────
##
## It is handed the stack's world and told the eye once per frame. It does not
## know what a hunt is, cannot start one, and cannot open a camera: the door
## above it decides whether there is anything to point at, and the lens decides
## whether there is a room to point in.

const ArrowScript = preload("res://scripts/logic/lens/primitives/arrow.gd")
const LabelScript = preload("res://scripts/logic/lens/primitives/label.gd")
const LensSense = preload("res://scripts/logic/lens/lens_sense.gd")

## How far down the measured bearing the mark is drawn, in metres. Two and a
## half is a room: far enough that the arrow reads as pointing INTO the space
## rather than at the phone's own nose, near enough that the label is still
## legible under `LabelScript`'s distance fade (its FAR_M is 8). It is a drawing
## distance and nothing else — see the design note above.
const ASSUMED_M := 2.5

## The name this tenant goes up under, in `overlay_stack.gd`.
const TENANT := "find"

var _arrow: Node3D = null
var _label: Node3D = null
var _world: Node3D = null
var _target := ""
var _bearing := 0.0
var _edge := ""
var _shown := 0


## Put the two primitives in the stack's world. Idempotent; a second call with
## the same world changes nothing.
func attach(world: Node3D) -> void:
	if world == null or _world == world:
		return
	drop()
	_world = world
	_arrow = ArrowScript.new()
	_arrow.name = "FindArrow"
	_world.add_child(_arrow)
	_label = LabelScript.new()
	_label.name = "FindLabel"
	_world.add_child(_label)


## Take them out again and FORGET. An arrow left standing in a session that
## closed is a direction to a thing nobody is looking for any more — the same
## sentence `overlay_stack.drop_stage` says about the whole world, said here
## because a hunt can end long before a session does.
func drop() -> void:
	if _arrow != null and is_instance_valid(_arrow):
		_arrow.queue_free()
	if _label != null and is_instance_valid(_label):
		_label.queue_free()
	_arrow = null
	_label = null
	_world = null
	_target = ""
	_edge = ""


func up() -> bool:
	return _arrow != null and _label != null


## THE POINT, FROM A MEASURED BEARING AND AN ASSUMED RANGE. Static and pure, so
## the suite pins the arithmetic with no lens, no camera and no scene — and so
## the one place this feature is dishonest about distance is one function a
## person can read.
##
## `bearing_deg` is degrees off the phone's own heading, positive to the right,
## which is the convention `LensSense.bearing_deg` writes down once for the
## whole feature. The point is placed on the eye's HORIZONTAL plane rather than
## along its forward axis: a phone tilted down at the floor should still put the
## mark out in the room, not into the ground a metre ahead.
static func at_bearing(eye: Transform3D, bearing_deg: float,
		metres: float = ASSUMED_M) -> Vector3:
	var fwd := LensSense.heading_of(eye)
	var flat := Vector3(fwd.x, 0.0, fwd.z)
	if flat.length() < 0.0001:
		# A phone pointed straight up or straight down has no heading to speak
		# of. Fall back to the world's -Z rather than to a normalised zero,
		# which is a NaN and then a mark at nowhere.
		flat = Vector3(0.0, 0.0, -1.0)
	flat = flat.normalized()
	var right := Vector3(-flat.z, 0.0, flat.x)
	var rad := deg_to_rad(bearing_deg)
	var dir := (flat * cos(rad) + right * sin(rad)).normalized()
	return eye.origin + dir * metres


## ONE FRAME OF POINTING. `bearing_deg` is the angle the detector's box centre
## makes with the phone's heading; `phrase` is the words FIND is already saying
## about it. Returns which rim of the glass the nudge is on — "none" when the
## thing is in view, "left"/"right"/"behind" when it is not — so a caller may
## put the same word somewhere else without recomputing it.
##
## Empty string when there is nothing up, which is not an error: a hunt with no
## lens under it is the ordinary case on most phones.
func aim(eye: Transform3D, bearing_deg: float, phrase: String) -> String:
	if not up():
		return ""
	_bearing = LensSense.wrap_deg(bearing_deg)
	_target = phrase
	var at := at_bearing(eye, _bearing)
	_edge = String(_arrow.call("aim", eye, at))
	_label.call("pin", phrase, at)
	_label.call("face", eye)
	_shown += 1
	return _edge


## Which rim the nudge was last on, for the panel.
func edge() -> String:
	return _edge


func bearing() -> float:
	return _bearing


func frames() -> int:
	return _shown


## One line for the instrument panel.
func line() -> String:
	if not up():
		return "find    no lens"
	if _target == "":
		return "find    up  ·  nothing to point at"
	return "find    %s  ·  %+.0f°  ·  %s  ·  %d frames" % [
		_target, _bearing, _edge, _shown]
