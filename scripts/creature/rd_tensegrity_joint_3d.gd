extends Node3D
## THE RHOMBIC JOINT: the original RdTensegrityJoint3D carried whole
## (D:/GitHub/hexy/scripts/creature/rd_tensegrity_joint_3d.gd), in its vertex
## (1-tip transmission) mode: 3 axial struts, 14 tips (6 poles, 8 hubs at 1/2),
## 24 pole-to-hub cords. Its mechanics:
##   articulation  strut_x_len, pitch, yaw, torsion move the distal pole and
##                 turn the mid frame by half (orig 255-303)
##   Poisson       the Y and Z struts shorten as X lengthens (orig 282-291);
##                 the hubs slide back along X (orig 298-302)
##   spring        a damped harmonic wobble on rotation and translation,
##                 k 180, c 14 (orig 114-120, 233-252), thrown by apply_impulse
##   colour        tips and struts per axis, hubs gold (orig 129-200); cords
##                 cyan -> magenta stretched, -> blue slack, alpha by tension
##                 (orig 367-401)
## The joint redraws only while dirty or wobbling (orig 250): at rest it costs
## nothing; a step computes 14 + 27 transforms and 24 colours, no node.
const Geometry = preload("res://scripts/creature/cell_geometry.gd")
const Members = preload("res://scripts/creature/members.gd")
const RD_STRUTS: Array = [[0, 1], [2, 3], [4, 5]]
const SPRING_K: float = 180.0
const DAMPING_C: float = 14.0
## In the cell's units (the node is scaled by the cell's half width): the poles
## sit at 0.30, the hubs at 0.15 (K1: exact halves).
const JOINT_SCALE: float = 0.30
const CORD_BASE := Color(0.2, 0.85, 1.0, 0.75)
## The members as data (port, A22): the body draws every joint's tips,
## struts and cords through a handful of MultiMeshes (hexy_character_3d.gd),
## so a joint holds no child node. Tip i: a translation; strut and cord: a
## unit cylinder stretched end to end (Members.span); one colour per cord.
var tips: Array[Transform3D] = []
var struts: Array[Transform3D] = []
var cords: Array[Transform3D] = []
var cord_colours: PackedColorArray = PackedColorArray()
## Bumped each redraw: the body re-uploads only joints that changed.
var version: int = 0
var current_tips: Array[Vector3] = []
var strut_x_len: float = 1.0:
	set(v):
		strut_x_len = clampf(v, 0.5, 2.2)
		_dirty = true
var strut_y_pitch: float = 0.0:
	set(v):
		strut_y_pitch = clampf(v, -PI * 0.35, PI * 0.35)
		_dirty = true
var strut_z_yaw: float = 0.0:
	set(v):
		strut_z_yaw = clampf(v, -PI * 0.35, PI * 0.35)
		_dirty = true
var torsion_roll: float = 0.0:
	set(v):
		torsion_roll = clampf(v, -PI * 0.45, PI * 0.45)
		_dirty = true
var cord_tension: float = 1.0:
	set(v):
		var c: float = clampf(v, 0.2, 2.0)
		# A change below a hundredth is not drawn (keeps the breathing pulse
		# from redrawing every joint every frame for nothing visible).
		if absf(c - cord_tension) >= 0.01:
			cord_tension = c
			_dirty = true
var wobble_rot: Vector3 = Vector3.ZERO
var wobble_vel: Vector3 = Vector3.ZERO
var wobble_trans: Vector3 = Vector3.ZERO
var wobble_tvel: Vector3 = Vector3.ZERO
var _dirty: bool = true


## Orig 129-200: poles cyan, hubs gold, struts per axis (X cyan, Y gold, Z
## teal); the body's MultiMesh materials carry these colours (TIP_POLE ...).
const TIP_POLE := Color(0.2, 0.88, 1.0)
const TIP_POLE_GLOW := Color(0.1, 0.5, 0.8) * 1.5
const TIP_HUB := Color(0.96, 0.76, 0.22)
const TIP_HUB_GLOW := Color(0.85, 0.58, 0.12) * 1.8
const STRUT_COLOURS: Array = [[Color(0.35, 0.85, 1.0), Color(0.15, 0.55, 0.9) * 1.8],
	[Color(0.96, 0.74, 0.22), Color(0.85, 0.55, 0.15) * 1.6], [Color(0.30, 0.88, 0.75), Color(0.18, 0.70, 0.60) * 1.6]]


func _init() -> void:
	current_tips.resize(14)
	tips.resize(14)
	struts.resize(3)
	cords.resize(24)
	cord_colours.resize(24)
	update_joint()


## Orig 464-476, with a direction drawn from `n` instead of randf (one
## clock, no hidden randomness): the same throw for the same n.
func apply_impulse(strength: float = 1.0, n: int = 0) -> void:
	var a: float = float(n) * 2.399963
	wobble_vel += Vector3(cos(a) * 4.0, sin(a * 1.3) * 6.0, cos(a * 0.7) * 6.0) * strength
	wobble_tvel += Vector3(sin(a) * 0.15, cos(a * 1.7) * 0.35, sin(a * 0.9) * 0.35) * (JOINT_SCALE * strength)
	# Bounded (port): rings in a row add up to at most three strong throws.
	wobble_vel = wobble_vel.limit_length(24.0)
	wobble_tvel = wobble_tvel.limit_length(0.3 * JOINT_SCALE)
	_dirty = true


func wobbling() -> bool:
	return wobble_rot.length_squared() > 0.00001 or wobble_vel.length_squared() > 0.00001 \
		or wobble_trans.length_squared() > 0.00001 or wobble_tvel.length_squared() > 0.00001


## A step has work: a parameter changed or the spring still rings.
func busy() -> bool:
	return _dirty or wobbling()


## One spring step (orig 233-252), the step bounded so the explicit spring
## stays stable on a slow frame (k 180: dt * sqrt(k) must stay well under 2).
func step(delta: float) -> void:
	var dt: float = clampf(delta, 0.0, 0.05)
	var moving: bool = wobbling()
	if moving:
		wobble_vel += (-SPRING_K * wobble_rot - DAMPING_C * wobble_vel) * dt
		wobble_rot += wobble_vel * dt
		wobble_tvel += (-SPRING_K * wobble_trans - DAMPING_C * wobble_tvel) * dt
		wobble_trans += wobble_tvel * dt
		if not wobbling():
			wobble_rot = Vector3.ZERO
			wobble_vel = Vector3.ZERO
			wobble_trans = Vector3.ZERO
			wobble_tvel = Vector3.ZERO
	if _dirty or moving:
		update_joint()


## The 14 tips (orig 255-303, vertex mode), then the members.
func update_joint() -> void:
	_dirty = false
	var sc: float = JOINT_SCALE
	var euler := Vector3(torsion_roll, strut_z_yaw, strut_y_pitch) + wobble_rot
	var rot_basis := Basis.from_euler(euler)
	var half_basis := Basis.from_euler(euler * 0.5)
	var x_half: float = strut_x_len * sc
	var tip1 := Vector3(-x_half, 0.0, 0.0)
	var tip0: Vector3 = rot_basis * Vector3(x_half, 0.0, 0.0) + wobble_trans
	current_tips[0] = tip0
	current_tips[1] = tip1
	var mid: Vector3 = (tip0 + tip1) * 0.5
	var lateral: float = sc * maxf(1.0 - (strut_x_len - 1.0) * 0.22, 0.4)
	current_tips[2] = mid + half_basis * Vector3(0.0, lateral, 0.0)
	current_tips[3] = mid + half_basis * Vector3(0.0, -lateral, 0.0)
	current_tips[4] = mid + half_basis * Vector3(0.0, 0.0, lateral)
	current_tips[5] = mid + half_basis * Vector3(0.0, 0.0, -lateral)
	for c in range(8):
		var hub: Vector3 = Geometry.RD_VERTICES[6 + c]
		var slide := Vector3(-signf(hub.x) * (strut_x_len - 1.0) * 0.12 * sc, 0.0, 0.0)
		current_tips[6 + c] = mid + half_basis * (hub * sc) + slide
	for i in range(14):
		tips[i] = Transform3D(Basis.IDENTITY, current_tips[i])
	for s in range(3):
		struts[s] = Members.span(current_tips[RD_STRUTS[s][0]], current_tips[RD_STRUTS[s][1]])
	var rest_len: float = 0.866 * sc
	for i in range(24):
		var a: Vector3 = current_tips[Geometry.RD_CORDS[i][0]]
		var b: Vector3 = current_tips[Geometry.RD_CORDS[i][1]]
		cords[i] = Members.span(a, b)
		var strain: float = clampf((a.distance_to(b) - rest_len) / (0.35 * sc), -0.6, 1.2)
		var col: Color = CORD_BASE
		col.a = 0.75 * cord_tension
		if strain > 0.0:
			col = col.lerp(Color(1.0, 0.28, 0.72, 0.95), clampf(strain * 1.2, 0.0, 1.0))
		else:
			col = col.lerp(Color(0.2, 0.55, 0.95, 0.45), clampf(-strain * 1.2, 0.0, 0.7))
		col.a = clampf(col.a * cord_tension, 0.15, 1.0)
		cord_colours[i] = col
	version += 1
