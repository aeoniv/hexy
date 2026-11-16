extends Node
## THE MOCK LENS — a room, with no camera in it.
##
## The desktop rig, forever, and not a stopgap. It has the exact signal surface
## `IxLens` will have, so `lens_sense.gd` binds it through the same
## `attach_backend` and drives it through the same four handlers; a test, the
## editor and a phone with no ARCore all walk the identical path. It says
## `supported()` — there is nothing to be uncertified about in arithmetic — and
## it never says it is a camera: `LensSense.backend_name()` reads "mock" while
## this is what is bound, and says so to everybody.
##
## IT WALKS A CIRCLE, deliberately not a plausible stroll. Somebody reading
## meaning off a mocked path is the failure this shape exists to prevent: it is a
## motion for exercising a wire, and it is obviously one.

## The six the plugin emits, spelled here so the two sides of the boundary
## can be compared by eye — a signal that exists on one side and not the other
## is the silent failure `attach_backend`'s missing-signal line exists to catch.
## Seven floats and six floats, not matrices — the JNI boundary carries boxed
## primitives and nothing else, so this is the shape the device sends and
## therefore the shape the mock must send. A mock with a friendlier signature
## would be a mock that proves nothing about the road it stands in for.
signal lens_pose(px: float, py: float, pz: float,
	qx: float, qy: float, qz: float, qw: float)
signal lens_plane(y: float, cx: float, cy: float, cz: float,
	ex: float, ez: float)
signal lens_tracking(ok: bool)
signal lens_error(why: String)
## The fifth: whether this phone has a lens at all, answered definitively. On a
## device this arrives LATE, because ARCore's availability check is asynchronous
## and shrugs before it commits. Here it is immediate and true — a mock that made
## a test wait on a timer would be a mock that made the suite flaky to prove
## something arithmetic already knows.
signal lens_supported(can: bool)
## The sixth: a picture of the room. RGBA8, tightly packed, top row first — the
## exact shape `IxLens.lens_frame` sends, at a size no phone would ever produce,
## because a mock that looked like a camera would invite somebody to read the
## room off it. The owner's ruling of 2026-09-03 — camera and screen together,
## always — is why this exists at all, and a mock that could not send one would
## be a mock that leaves law 6 untestable.
signal lens_frame(bytes: PackedByteArray, w: int, h: int)

## How wide the walk is and how long one lap takes.
const RADIUS_M := 1.5
const LAP_MS := 8000
## Where the mock puts the ground. Below the origin, because the origin is where
## a phone is held and the floor never is.
const FLOOR_Y := -1.4
const FLOOR_EXTENT := Vector2(5.0, 5.0)
## The glass the mock pretends taps land on, so `lens_hit` has a middle and a
## horizon. A number, not a viewport — a headless test has no window.
const SCREEN := Vector2(1080.0, 2400.0)
## The mocked picture's size. Tiny and obviously not a camera: eight by eighteen
## keeps the glass's proportion and nothing else.
const FRAME := Vector2i(8, 18)
## The vertical field of view the mocked projection describes, in degrees. A
## plausible phone lens, so a view built off it is built off something with the
## right shape.
const FOV_DEG := 60.0

var _running := false
var _t := 0


func supported() -> bool:
	# Answered twice, in both of the ways a device answers: the opening return
	# value AND the definitive signal. Immediately, so a headless run is
	# deterministic and never waits on a clock.
	lens_supported.emit(true)
	return true


func lens_start() -> bool:
	_running = true
	_t = 0
	# The floor is not offered at time zero: a real session needs seconds of
	# parallax before it resolves a plane, and a mock that hands one over
	# instantly would let a caller be written that assumes it is always there.
	lens_tracking.emit(true)
	return true


func lens_stop() -> void:
	_running = false


## Anchors are hexy's book, not the backend's, until a device session holds real
## ARCore handles. These two exist so the seam's calls have somewhere to land and
## so the shape of the eventual plugin method is written down.
func lens_anchor(_id: String, _x: float, _y: float, _z: float) -> void:
	pass


func lens_drop(_id: String) -> void:
	pass


## Where a tap lands, mocked: the floor, under a screen the mock pretends is
## [SCREEN]. Three floats or an empty array — the same two answers the plugin's
## `lens_hit` gives, because a mock with a friendlier failure would let a caller
## be written that never handles the miss.
##
## A tap below the horizon meets the ground; one above it meets the sky, and the
## sky is a miss. That is the only property of a real hit-test worth mocking:
## THAT IT CAN FAIL.
func lens_hit(sx: float, sy: float) -> Array:
	if not _running:
		return []
	if sy < SCREEN.y * 0.5:
		return []
	# A metre of room per screen half-width, out from the middle, laid on the
	# floor. Deterministic, obviously synthetic, and enough to place a mark with.
	var u := (sx - SCREEN.x * 0.5) / (SCREEN.x * 0.5)
	var v := (sy - SCREEN.y * 0.5) / (SCREEN.y * 0.5)
	return [u * RADIUS_M, FLOOR_Y, -RADIUS_M * (1.0 - v)]


## THE FRUSTUM, mocked: a standard OpenGL perspective matrix in column-major
## order, exactly as `Camera.getProjectionMatrix` hands one over. Sixteen floats
## or an empty array while nothing is running — the same two answers the plugin
## gives, so a caller cannot be written that assumes there is always one.
func lens_projection(near: float, far: float) -> Array:
	if not _running:
		return []
	var sy := 1.0 / tan(deg_to_rad(FOV_DEG) * 0.5)
	var aspect := float(FRAME.x) / float(FRAME.y)
	var m := []
	m.resize(16)
	m.fill(0.0)
	m[0] = sy / aspect
	m[5] = sy
	m[10] = (far + near) / (near - far)
	m[11] = -1.0
	m[14] = (2.0 * far * near) / (near - far)
	return m


## Advance the room by `dt_ms` and emit whatever a session would have emitted.
## Driven by the caller rather than by `_process`, so a headless test steps time
## itself and two runs of it see the same walk.
func step(dt_ms: int) -> void:
	if not _running:
		return
	var was := _t
	_t += maxi(0, dt_ms)
	var x := pose_at(_t)
	var q := x.basis.get_rotation_quaternion()
	lens_pose.emit(x.origin.x, x.origin.y, x.origin.z, q.x, q.y, q.z, q.w)
	# The plane resolves once, a second and a half in — the same beat a real
	# session takes to find a floor, so nothing downstream is written against an
	# instantaneous one.
	if was < 1500 and _t >= 1500:
		lens_plane.emit(FLOOR_Y, 0.0, FLOOR_Y, 0.0, FLOOR_EXTENT.x, FLOOR_EXTENT.y)
	# A PICTURE WITH EVERY POSE, which is the ruling's shape: camera and screen
	# together, always. A grey that walks with the lap, so two runs of the mock
	# are told apart by eye and neither one looks like a room.
	var b := PackedByteArray()
	b.resize(FRAME.x * FRAME.y * 4)
	b.fill(64 + (_t / 100) % 128)
	lens_frame.emit(b, FRAME.x, FRAME.y)


## Where the phone is at `ms` into the walk: a lap of a circle, facing the middle
## of it. Deterministic in `ms`, so a test that passes once passes twice.
static func pose_at(ms: int) -> Transform3D:
	var a := TAU * (float(ms % LAP_MS) / float(LAP_MS))
	var at := Vector3(sin(a) * RADIUS_M, 0.0, cos(a) * RADIUS_M)
	# Facing the origin: -Z points inward, so the yaw is the angle plus half a
	# turn. Same convention as every other basis in this feature.
	return Transform3D(Basis(Vector3.UP, a + PI), at)


func running() -> bool:
	return _running


## Break the session on purpose, so the fault road is a road a test can drive.
func fail(why: String) -> void:
	_running = false
	lens_error.emit(why)
