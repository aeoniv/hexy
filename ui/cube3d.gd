extends SubViewport
## (cl2, owner 2026-10-08 "where is the cubic swap? cube has 6 faces!!! up, down and
## sides!!!!") THE CUBE, A REAL ONE: a Node3D cube in its own 3D world whose six faces are
## the six faces' canvases (their SubViewports' textures), seen by an orthographic camera
## so the face at the front fills the disc exactly. The prototype's invisible cube
## (apps/hive playground design engine.ts: one orientation composed of quarter turns, the
## finger turns it, the face in front is the active one) built as geometry.
## Its six SIDES are named by the face each shows at first (the skin):
##   front  Connect 05 (the resting face, 01)   top     Live 02
##   right  Teach 03                            bottom  Reflect 07
##   back   Learn 04                            left    Share 06
## A swipe turns it a quarter about the screen's axis the finger went: left / right about
## the vertical (the right / left side comes in), down pulls the top side into view, up the
## bottom. The drag turns it with the finger (`hold`), a release completes the quarter in
## TURN_MS or springs back. Which side looks at the camera is read from the rotation.
## (cr1, phone build 626: quarters about one axis only ever visit four sides, so the
## six-face ring never reached Live or Reflect) THE SKIN: a side shows whatever face the
## view dresses it with (`dress`), so the side a turn brings in is the ring's next face; a
## landed quarter settles back upright (the front side in front) carrying the face it
## brought, unseen (at rest the view draws the face itself, not the cube).

const TURN_MS: float = 250.0
## The faces on the cube: state -> [its outward normal, its basis on the cube].
const FACES: Dictionary = {
	5: [Vector3(0, 0, 1)], 3: [Vector3(1, 0, 0)], 4: [Vector3(0, 0, -1)],
	6: [Vector3(-1, 0, 0)], 2: [Vector3(0, 1, 0)], 7: [Vector3(0, -1, 0)]}

var cube := Node3D.new()
var camera := Camera3D.new()
var quads: Dictionary = {}
## (cr1) The face each side shows now: side -> state (02..07).
var skin: Dictionary = {5: 5, 3: 3, 4: 4, 6: 6, 2: 2, 7: 7}
## The cube at rest (a composition of quarter turns) and the turn drawn on top of it.
var orient: Basis = Basis.IDENTITY
var turn_axis: Vector3 = Vector3.UP
var turn_angle: float = 0.0
## A turn finishing or springing back: {from, to, start, axis}.
var _anim: Dictionary = {}


static func face_basis(st: int) -> Basis:
	match st:
		3:
			return Basis(Vector3.UP, PI / 2.0)
		4:
			return Basis(Vector3.UP, PI)
		6:
			return Basis(Vector3.UP, -PI / 2.0)
		2:
			return Basis(Vector3.RIGHT, -PI / 2.0)
		7:
			return Basis(Vector3.RIGHT, PI / 2.0)
	return Basis.IDENTITY


## The quarter a swipe the finger made `dir` ("left" | "right" | "up" | "down") turns:
## [axis, angle]. Left brings the right face in, down brings the top.
static func quarter(dir: String) -> Array:
	match dir:
		"left":
			return [Vector3.UP, -PI / 2.0]
		"right":
			return [Vector3.UP, PI / 2.0]
		"down":
			return [Vector3.RIGHT, PI / 2.0]
		"up":
			return [Vector3.RIGHT, -PI / 2.0]
	return [Vector3.UP, 0.0]


## (cr1) The side a quarter `dir` brings to the front from rest: left the right side,
## right the left, down the top, up the bottom.
static func side_in(dir: String) -> int:
	return int({"left": 3, "right": 6, "down": 2, "up": 7}.get(dir, 5))


## The side looking at the camera for the cube's rotation `b`.
static func front_of(b: Basis) -> int:
	var best: int = 5
	var best_z: float = -2.0
	for st: int in FACES:
		var z: float = (b * (FACES[st][0] as Vector3)).z
		if z > best_z:
			best_z = z
			best = st
	return best


func _init() -> void:
	name = "Cube3D"
	own_world_3d = true
	transparent_bg = true
	disable_3d = false
	gui_disable_input = true
	render_target_update_mode = SubViewport.UPDATE_DISABLED  # the view turns it on while the cube moves
	size = Vector2i(256, 256)
	add_child(cube)
	for st: int in FACES:
		var mi := MeshInstance3D.new()
		mi.name = "Face%02d" % st
		var q := QuadMesh.new()
		q.size = Vector2(1, 1)
		mi.mesh = q
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.cull_mode = BaseMaterial3D.CULL_BACK
		mi.material_override = mat
		mi.transform = Transform3D(face_basis(st), (FACES[st][0] as Vector3) * 0.5)
		cube.add_child(mi)
		quads[st] = mi
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = 1.0
	camera.position = Vector3(0, 0, 3)
	camera.current = true
	camera.near = 0.05
	camera.far = 10.0
	add_child(camera)
	_apply()


## (cr1) Side `side` shows face `st` with texture `tex`.
func dress(side: int, st: int, tex: Texture2D) -> void:
	if not quads.has(side):
		return
	skin[side] = st
	((quads[side] as MeshInstance3D).material_override as StandardMaterial3D).albedo_texture = tex


func _texture(side: int) -> Texture2D:
	return ((quads[side] as MeshInstance3D).material_override as StandardMaterial3D).albedo_texture


## The rotation drawn now.
func shown() -> Basis:
	return Basis(turn_axis, turn_angle) * orient


## The face in front (the skin of the side looking at the camera).
func front() -> int:
	return int(skin[front_of(orient)])


## (cr1) The face the cube is going to: the running quarter's end, else the one in front.
func target_face() -> int:
	return int(skin[front_of(shown_target())])


## The finger holds the turn `dir` at `frac` (0..1 of a quarter).
func hold(dir: String, frac: float) -> void:
	_anim = {}
	render_target_update_mode = SubViewport.UPDATE_ALWAYS
	var q: Array = quarter(dir)
	turn_axis = q[0]
	turn_angle = float(q[1]) * clampf(frac, 0.0, 1.0)
	_apply()


## Release: complete the quarter `dir` (true) or spring back, over TURN_MS x what is left.
func release(dir: String, complete: bool, now_ms: int) -> void:
	render_target_update_mode = SubViewport.UPDATE_ALWAYS
	var q: Array = quarter(dir)
	turn_axis = q[0]
	_anim = {"from": turn_angle, "to": float(q[1]) if complete else 0.0, "start": now_ms,
		"ms": maxf(60.0, TURN_MS * absf((float(q[1]) if complete else 0.0) - turn_angle) / (PI / 2.0))}


## Turn a whole quarter at once (no drag before it).
func turn(dir: String, now_ms: int) -> void:
	hold(dir, 0.0)
	release(dir, true, now_ms)


func busy() -> bool:
	return not _anim.is_empty()


## The animation at `now_ms`; true when a quarter just completed (the front face changed).
func step(now_ms: int) -> bool:
	if _anim.is_empty():
		return false
	var t: float = clampf(float(now_ms - int(_anim["start"])) / float(_anim["ms"]), 0.0, 1.0)
	var e: float = 1.0 - pow(1.0 - t, 3.0)
	turn_angle = lerpf(float(_anim["from"]), float(_anim["to"]), e)
	var done: bool = false
	if t >= 1.0:
		done = not is_zero_approx(float(_anim["to"]))
		if done:
			orient = (Basis(turn_axis, float(_anim["to"])) * orient).orthonormalized()
			# snap to the exact quarter-turn lattice
			for i in range(3):
				orient[i] = Vector3(roundf(orient[i].x), roundf(orient[i].y), roundf(orient[i].z))
			# (cr1) settle upright: the landed face moves to the front side, unseen.
			var side: int = front_of(orient)
			if side != 5:
				dress(5, int(skin[side]), _texture(side))
			orient = Basis.IDENTITY
		turn_angle = 0.0
		_anim = {}
	_apply()
	return done


## Where the cube is going: the running quarter's end, else where it stands.
func shown_target() -> Basis:
	if _anim.is_empty():
		return orient
	return Basis(turn_axis, float(_anim["to"])) * orient


## Face `st` at the front, upright, at once (a jump from a chip, a key, the gear).
func rest_on(st: int) -> void:
	orient = Basis.IDENTITY
	if int(skin[5]) != st:
		dress(5, st, null)
	turn_angle = 0.0
	_anim = {}
	_apply()


## Back to Connect at the front, upright (the wake).
func rest() -> void:
	orient = Basis.IDENTITY
	if int(skin[5]) != 5:
		dress(5, 5, null)
	turn_angle = 0.0
	_anim = {}
	_apply()


func _apply() -> void:
	cube.basis = shown()
