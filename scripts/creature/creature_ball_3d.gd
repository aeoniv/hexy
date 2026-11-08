extends Node3D
## THE BRAIN: Vector Equilibrium (Cuboctahedron) tensegrity mode (Buckminster
## Fuller's Jitterbug Tensegrity). 12 tips (pointing at the 12 face centres of
## the Rhombic Dodecahedron), 6 struts (strut i = line i across the 6 square
## faces), 24 cords (8 equilateral triangles + 6 squares); 100% hollow void core:
##   strut length   +/- EXTENSION per line on/off (orig 458-465); absent: rest
##                  length, the strut hidden behind a short X (port honesty)
##   breath         ext + sin(t * f) * a, f and a from octopamine (orig 559-562);
##                  no octopamine: no breath
##   fold           sin(t * 1.5) * 0.02 + curl * 0.25, the strut turned about
##                  its centre's normal by fold * PI / 4 (Jitterbug transformation)
##   startle curl   ext * (1 - curl * 0.45) (orig 562)
##   touch          a damped spring (k 42, c 6.8) on the offset and a decaying
##                  jiggle (orig 69-71, 568-575, 823-830)
##   centring       the tips' centroid held at 0 (orig 587-594)
##   drift          Lissajous hover and pitch/roll precession by octopamine
##                  (orig 860-869), on the tips: the node's rotation keeps K4
##   colour         strut gold/blue by line, the moving line a yellow pulse,
##                  quickened while thinking (orig 651-690); cord cyan -> magenta by
##                  strain, moving-line glow (orig 692-733)
## One physics step costs 12 + 30 transform writes and 30 colour writes, and
## runs only while something moves (a known octopamine, a touch, a moving line).
const Members = preload("res://scripts/creature/members.gd")
const SCALE: float = 0.44
const EXTENSION: float = 0.15
## Orig 824-825: the touch spring.
const SPRING_K: float = 42.0
const SPRING_C: float = 6.8
## Vector Equilibrium (Cuboctahedron) Tensegrity:
## 6 Struts across the 6 square faces (Diagonal Jitterbug Chords, representing the 6 Hexagram Lines)
const STRUT_PAIRS: Array = [
	[4, 6],  # Line 0: +Z square diagonal (from (+A, 0, A) to (-A, 0, A))
	[5, 7],  # Line 1: -Z square diagonal (from (+A, 0, -A) to (-A, 0, -A))
	[0, 1],  # Line 2: +X square diagonal (from (+A, A, 0) to (+A, -A, 0))
	[2, 3],  # Line 3: -X square diagonal (from (-A, A, 0) to (-A, -A, 0))
	[8, 9],  # Line 4: +Y square diagonal (from (0, A, A) to (0, A, -A))
	[10, 11] # Line 5: -Y square diagonal (from (0, -A, A) to (0, -A, -A))
]
## 24 Tension Cords of the Vector Equilibrium (all equal length R = 1.0 at rest)
const CORDS: Array = [
	[0, 4], [0, 5], [0, 8], [0, 9],
	[1, 4], [1, 5], [1, 10], [1, 11],
	[2, 6], [2, 7], [2, 8], [2, 9],
	[3, 6], [3, 7], [3, 10], [3, 11],
	[4, 8], [4, 10], [5, 9], [5, 11],
	[6, 8], [6, 10], [7, 9], [7, 11]
]
## Orig colours (651-716).
const GOLD := Color(0.96, 0.74, 0.22)
const GOLD_GLOW := Color(0.85, 0.58, 0.12)
const BLUE := Color(0.2, 0.65, 0.95)
const BLUE_GLOW := Color(0.1, 0.45, 0.8)
const CORD := Color(0.2, 0.85, 1.0, 0.75)
const CORD_STRETCHED := Color(1.0, 0.25, 0.75, 0.95)
const CORD_MOVING := Color(1.0, 0.95, 0.35, 0.98)
const STEP_S: float = 1.0 / 30.0
var _due: float = 0.0
var tips: Array[MeshInstance3D] = []
var struts: Array[MeshInstance3D] = []
var absent_marks: Array[Node3D] = []
var cords: Array[MeshInstance3D] = []
var lines: Array = [null, null, null, null, null, null]
var heading: Variant = null
var yaw: float = 0.0
var corners: Array = []
## The drive (null: absent; the mechanic it feeds holds still).
var octopamine: Variant = null
var curl: float = 0.0
var moving_line: int = -1
var is_thinking: bool = false
## Physics state (orig 53-57).
var impulse_offset: Vector3 = Vector3.ZERO
var impulse_vel: Vector3 = Vector3.ZERO
var impulse_wobble: float = 0.0
var impulse_phase: float = 0.0
var anim_time: float = 0.0
## Liveliness (port, A22): 1 when the drive changes, falling to 0 over
## SETTLE_S; breath, fold, drift and the pulses scale by it, so constant drives
## settle the brain and its steps stop.
const SETTLE_S: float = 4.0
var liveliness: float = 0.0
var steps_done: int = 0
## The tips where the last step put them (ball units, before the node scale).
var points: Array[Vector3] = []


## 12 Vertices of the Vector Equilibrium (Cuboctahedron) at radius R = 1.0
## All 12 vertices point directly at the 12 face centres of the Rhombic Dodecahedron.
static func rest_vertices() -> Array[Vector3]:
	const A: float = 0.7071067811865475 # 1.0 / sqrt(2.0)
	return [
		Vector3( A,  A, 0.0), # 0: (+X, +Y)
		Vector3( A, -A, 0.0), # 1: (+X, -Y)
		Vector3(-A,  A, 0.0), # 2: (-X, +Y)
		Vector3(-A, -A, 0.0), # 3: (-X, -Y)
		Vector3( A, 0.0,  A), # 4: (+X, +Z)
		Vector3( A, 0.0, -A), # 5: (+X, -Z)
		Vector3(-A, 0.0,  A), # 6: (-X, +Z)
		Vector3(-A, 0.0, -A), # 7: (-X, -Z)
		Vector3(0.0,  A,  A), # 8: (+Y, +Z)
		Vector3(0.0,  A, -A), # 9: (+Y, -Z)
		Vector3(0.0, -A,  A), # 10: (-Y, +Z)
		Vector3(0.0, -A, -A)  # 11: (-Y, -Z)
	]


func _init() -> void:
	var cyan: StandardMaterial3D = Members.material(Color("33e6ff"))
	for i in range(12):
		var tip: MeshInstance3D = Members.tip(self, "Tip%d" % i, Vector3.ZERO, 0.034, cyan)
		tip.material_override = cyan.duplicate()
		tips.append(tip)
	for i in range(6):
		var metal: StandardMaterial3D = Members.material(Color("595959"), true)
		metal.emission_enabled = true
		struts.append(Members.rod(self, "Strut%d" % i, 0.024, metal))
		var mark := Node3D.new()
		mark.name = "Absent%d" % i
		add_child(mark)
		for j in range(2):
			Members.rod(mark, "Slash%d" % j, 0.003, Members.material(Color("8b9eae")))
		absent_marks.append(mark)
	for i in range(24):
		var cord_mat: StandardMaterial3D = Members.material(CORD)
		cord_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		cords.append(Members.rod(self, "Cord%d" % i, 0.004, cord_mat))
	set_lines(lines.duplicate())
	advance(0.0)

func set_corners(lit: Array, tip_corner: Array[int]) -> void:
	corners = lit.duplicate()
	for i in range(mini(tips.size(), tip_corner.size())):
		var on: bool = corners.has(tip_corner[i])
		var mat: StandardMaterial3D = tips[i].material_override
		mat.emission_enabled = true
		mat.emission = Color("33e6ff")
		mat.emission_energy_multiplier = 2.0 if on else 0.35


## null means unknown: a small X at the member centre, with no measured span.
func set_lines(values: Array) -> void:
	for i in range(6):
		var v: Variant = values[i] if i < values.size() else null
		lines[i] = v if v is bool else null
	update_geometry()


## The drive's brain values (orig set_fly_brain_state 59-64, set_thinking 76):
## octopamine 0..1 or null, curl 0..1, the moving line 0..5 or -1.
func set_drive(oa: Variant, startle_curl: float, moving: int, thinking: bool) -> void:
	octopamine = clampf(float(oa), 0.0, 1.0) if oa != null else null
	curl = clampf(startle_curl, 0.0, 1.0)
	moving_line = moving if moving >= 0 and moving < 6 else -1
	is_thinking = thinking


## Orig 69-71: a touch throws the body along `dir`.
func apply_touch_impulse(dir: Vector3, strength: float = 1.0) -> void:
	impulse_vel += dir.normalized() * (strength * 0.35)
	# Bounded (port): taps in a row cannot throw it further than three of the
	# original's strongest (1.3) at once.
	impulse_vel = impulse_vel.limit_length(1.4)
	impulse_wobble = minf(impulse_wobble + strength * 1.6, 3.2)


func wake() -> void:
	liveliness = 1.0


## Something moves: lively, a touch still ringing, or the heading turning.
func moving() -> bool:
	return liveliness > 0.0 or impulse_wobble > 0.0 or impulse_offset.length_squared() > 1e-10 \
		or impulse_vel.length_squared() > 1e-10


## One physics step (orig 820-873, the time on the step's own clock).
func step(delta: float) -> void:
	var dt: float = clampf(delta, 0.0, 0.05)
	steps_done += 1
	liveliness = maxf(0.0, liveliness - dt / SETTLE_S)
	var acc: Vector3 = -impulse_offset * SPRING_K - impulse_vel * SPRING_C
	impulse_vel += acc * dt
	impulse_offset += impulse_vel * dt
	impulse_wobble = maxf(0.0, impulse_wobble - dt * 3.2)
	impulse_phase = fmod(impulse_phase + dt * 22.0, TAU * 100.0)
	if impulse_wobble <= 0.0 and impulse_offset.length_squared() < 1e-10 and impulse_vel.length_squared() < 1e-10:
		impulse_offset = Vector3.ZERO
		impulse_vel = Vector3.ZERO
	anim_time = fmod(anim_time + dt, 3600.0)
	update_geometry()


## The tips, struts and cords at `anim_time` (orig _compute_base_vertices
## VECTOR EQUILIBRIUM branch 438-465 and _update_geometry 556-733).
func update_geometry() -> void:
	var t: float = anim_time
	var oa: float = float(octopamine) if octopamine != null else 0.0
	var breath: float = 0.0
	var fold: float = curl * 0.25
	if octopamine != null:
		breath = sin(t * lerpf(1.2, 3.8, oa)) * lerpf(0.02, 0.05, oa) * liveliness
		fold += sin(t * 1.5) * 0.02 * liveliness
	var ext: float = (EXTENSION + breath) * (1.0 - curl * 0.45)
	var raw: Array[Vector3] = rest_vertices()
	var pts: Array[Vector3] = []
	pts.resize(12)
	for i in range(6):
		var a: int = STRUT_PAIRS[i][0]
		var b: int = STRUT_PAIRS[i][1]
		var centre: Vector3 = (raw[a] + raw[b]) * 0.5
		var dir: Vector3 = (raw[b] - raw[a]).normalized()
		var base_len: float = raw[a].distance_to(raw[b])
		var delta_len: float = 0.0 if lines[i] == null else (ext if lines[i] else -ext)
		var half: float = (base_len + delta_len) * SCALE * 0.5
		var axis: Vector3 = centre.normalized() if centre.length_squared() > 0.001 else Vector3.UP
		var turned: Vector3 = dir.rotated(axis, fold * PI * 0.25) if fold != 0.0 else dir
		pts[a] = centre * SCALE - turned * half
		pts[b] = centre * SCALE + turned * half
	if impulse_wobble > 0.001:
		var wave: float = sin(impulse_phase) * impulse_wobble * 0.04
		for i in range(12):
			pts[i] += Vector3(sin(impulse_phase + i * 0.7) * wave * 0.3,
				cos(impulse_phase + i * 0.9) * wave * 0.3, sin(impulse_phase + i * 1.1) * wave * 0.4)
	var centroid := Vector3.ZERO
	for p in pts:
		centroid += p
	centroid /= 12.0
	# The drift and the precession move the whole body (orig 860-871); held on
	# the tips so the node keeps only its heading (K4).
	var drift := Basis.IDENTITY
	var hover := Vector3.ZERO
	if octopamine != null:
		var s: float = lerpf(0.6, 1.4, oa)
		hover = Vector3(cos(t * 0.37 * s) * 0.014, sin(t * 0.52 * s) * 0.024 + cos(t * 0.81 * s) * 0.010,
			sin(t * 0.44 * s) * 0.014) * liveliness
		drift = Basis.from_euler(Vector3(cos(t * 0.45 * s) * 0.028, 0.0, sin(t * 0.38 * s) * 0.032) * liveliness)
	for i in range(12):
		pts[i] = drift * (pts[i] - centroid) + hover + impulse_offset
	points = pts
	for i in range(12):
		tips[i].position = pts[i]
	var rest_mid: Array[Vector3] = rest_vertices()
	var pulse_moving: float = (sin(t * 8.0) * 0.5 + 0.5) * liveliness
	var pulse_think: float = (sin(t * 5.0) * 0.5 + 0.5) * liveliness
	for i in range(6):
		var a: int = STRUT_PAIRS[i][0]
		var b: int = STRUT_PAIRS[i][1]
		Members.endpoints(struts[i], pts[a], pts[b])
		var mat: StandardMaterial3D = struts[i].material_override
		var is_moving: bool = i == moving_line
		var pulse: float = pulse_moving if is_moving else 0.0
		if is_thinking:
			pulse = maxf(pulse, pulse_think)
		if lines[i] == null:
			mat.albedo_color = Color("595959")
			mat.emission = Color.BLACK
		elif is_moving:
			mat.albedo_color = Color(1.0, 0.95, 0.25).lerp(Color.WHITE, pulse * 0.7)
			mat.emission = Color(1.0, 0.85, 0.15) * (2.2 + pulse * 3.0)
		elif lines[i]:
			mat.albedo_color = GOLD
			mat.emission = GOLD_GLOW * lerpf(1.2, 1.8, oa)
		else:
			mat.albedo_color = BLUE
			mat.emission = BLUE_GLOW
		struts[i].set_meta("absent", lines[i] == null)
		struts[i].visible = lines[i] != null
		absent_marks[i].visible = lines[i] == null
		absent_marks[i].position = (rest_mid[a] + rest_mid[b]) * 0.5 * SCALE + hover + impulse_offset
		var slash: float = 0.016
		Members.endpoints(absent_marks[i].get_child(0), Vector3(-slash,-slash,0), Vector3(slash,slash,0))
		Members.endpoints(absent_marks[i].get_child(1), Vector3(-slash,slash,0), Vector3(slash,-slash,0))
	var flutter: float = (sin(t * 16.0) * 0.5 + 0.5) * liveliness
	for i in range(24):
		var a: int = CORDS[i][0]
		var b: int = CORDS[i][1]
		Members.endpoints(cords[i], pts[a], pts[b])
		var strain: float = clampf((pts[a].distance_to(pts[b]) - SCALE) / (0.25 * SCALE), -1.0, 1.0)
		var col: Color = CORD.lerp(CORD_STRETCHED, clampf(strain, 0.0, 1.0))
		if moving_line >= 0:
			var m: Array = STRUT_PAIRS[moving_line]
			if a == m[0] or a == m[1] or b == m[0] or b == m[1]:
				col = col.lerp(CORD_MOVING, 0.65 + flutter * 0.35)
		(cords[i].material_override as StandardMaterial3D).albedo_color = col


## K4: no per-frame spin or pitch accumulation; only a supplied heading.
func advance(delta: float) -> void:
	if heading != null:
		yaw = lerp_angle(yaw, float(heading), 1.0 - exp(-6.0 * maxf(0.0, delta)))
	rotation = Vector3(-0.25, yaw, 0.0)


## At most 30 steps a second, whatever the frame rate (the A22's budget).
func _process(delta: float) -> void:
	_due += delta
	if _due < STEP_S:
		return
	if heading != null and absf(angle_difference(yaw, float(heading))) > 1e-4:
		advance(_due)
	if moving():
		step(_due)
	_due = 0.0
