extends Node3D

## The lóng on the stage: the glb, its parts shown per phase and lines, its clips
## crossfaded (AnimationPlayer blend, EASE_S), the face's shape keys driven each
## frame (Blink from the mascot's deterministic blink, Half resting, Wide
## surprise, Happy after a tap). Nothing allocated per frame.

const LungScript = preload("res://scripts/creature/lung.gd")
const SCENE: String = "res://assets/creature/hexy_lung.glb"
const EASE_S: float = 0.4

var model: Node3D = null
var anim: AnimationPlayer = null
var face: MeshInstance3D = null
var phase: int = 5
var bits: int = 63
var clip: String = ""
var _base_clip: String = "float_idle"
var _parts: Dictionary = {}
var _keys: Dictionary = {}
## (lung_wire) the eased wires (lung_wire.gd instance) laid on each frame, after the
## AnimationPlayer (process_priority): bones additively, model pose, speed, emission.
var wire = null
var friend_glow: float = 0.0
var gaze_x: float = 0.0
var height: float = 1.0
var skel: Skeleton3D = null
var _bone: Dictionary = {}
var _bone_base: Dictionary = {}
var _bone_set: Dictionary = {}
var _glow_mats: Array[StandardMaterial3D] = []
var _glow_base: Array[float] = []
var _glow_last: float = -1.0
const WIRE_BONES: Array[String] = ["head", "tail1", "tail2", "eye.L", "eye.R", "whisker.L1", "whisker.L2", "whisker.L3", "whisker.R1", "whisker.R2", "whisker.R3"]


func _init() -> void:
	name = "Lung"
	var ps: PackedScene = load(SCENE) as PackedScene
	if ps == null:
		return
	model = ps.instantiate() as Node3D
	add_child(model)
	for n: Node in model.find_children("*", "MeshInstance3D", true, false):
		_parts[String(n.name)] = n
	face = _parts.get("face")
	if face != null and face.mesh != null:
		for k in range(face.mesh.get_blend_shape_count()):
			_keys[String(face.mesh.get_blend_shape_name(k))] = k
	for a: Node in model.find_children("*", "AnimationPlayer", true, false):
		anim = a
		break
	if anim != null:
		anim.animation_finished.connect(_on_finished)
	for k: Node in model.find_children("*", "Skeleton3D", true, false):
		skel = k
		break
	if skel != null:
		for b: String in WIRE_BONES:
			var i: int = skel.find_bone(b)
			if i >= 0:
				_bone[b] = i
	var box: AABB = AABB()
	var first: bool = true
	for n: MeshInstance3D in _parts.values():
		var bb: AABB = n.get_aabb()
		box = bb if first else box.merge(bb)
		first = false
		if n.mesh == null:
			continue
		for si in range(n.mesh.get_surface_count()):
			var m: Material = n.get_active_material(si)
			if m is StandardMaterial3D and (m as StandardMaterial3D).emission_enabled and not _glow_mats.has(m):
				_glow_mats.append(m)
				_glow_base.append((m as StandardMaterial3D).emission_energy_multiplier)
	height = maxf(box.get_longest_axis_size(), 0.001)
	process_priority = 100
	apply()


## Shows the phase's parts, each segment in its line's form; every _yin hidden
## unless its line is yin.
func apply() -> void:
	var on: PackedStringArray = LungScript.visible_nodes(phase, bits)
	for n: String in _parts:
		(_parts[n] as Node3D).visible = on.has(n)


func set_phase(p: int) -> void:
	if clampi(p, 0, 5) != phase:
		phase = clampi(p, 0, 5)
		apply()


func set_bits(b: int) -> void:
	if b != bits:
		bits = b
		apply()


func shown() -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()
	for n: String in _parts:
		if (_parts[n] as Node3D).visible:
			out.append(n)
	out.sort()
	return out


## The state's looping clip (a one-shot playing finishes first).
func play_state(state: String) -> void:
	_base_clip = LungScript.clip_for(state, bits)
	if state == "friend":
		play_once("friend_turn")
		return
	if not LungScript.ONE_SHOT.has(clip):
		_play(_base_clip)


func play_once(c: String) -> void:
	_play(c)


func _play(c: String) -> void:
	if anim == null or not anim.has_animation(c) or c == clip:
		return
	clip = c
	var a: Animation = anim.get_animation(c)
	a.loop_mode = Animation.LOOP_NONE if LungScript.ONE_SHOT.has(c) else Animation.LOOP_LINEAR
	anim.play(c, EASE_S)


func _on_finished(c: StringName) -> void:
	if LungScript.ONE_SHOT.has(String(c)):
		clip = ""
		_play(_base_clip)


## The face each frame: lid 0..1 (1 open), half (resting), wide (surprise), happy.
func face_keys(lid: float, half: float, wide: float, happy: float) -> void:
	if face == null:
		return
	if _keys.has("Blink"):
		face.set_blend_shape_value(int(_keys["Blink"]), 1.0 - clampf(lid, 0.0, 1.0))
	if _keys.has("Half"):
		face.set_blend_shape_value(int(_keys["Half"]), clampf(half, 0.0, 1.0))
	if _keys.has("Wide"):
		face.set_blend_shape_value(int(_keys["Wide"]), clampf(wide, 0.0, 1.0))
	if _keys.has("Happy"):
		face.set_blend_shape_value(int(_keys["Happy"]), clampf(happy, 0.0, 1.0))


## Each frame, after the clip: the wires on the model (no allocation).
func _process(_delta: float) -> void:
	if wire == null or model == null:
		return
	var w = wire
	if anim != null:
		anim.speed_scale = w.speed
	var s: float = w.stretch
	model.scale = Vector3(1.0 - 0.04 * s, 1.0 - 0.04 * s, 1.0 + 0.12 * s)
	model.position = Vector3(0.0, w.float_y * height, w.nudge * 0.06 * height - w.dip * 0.03 * height)
	model.rotation = Vector3(w.lean_x, w.sway + w.chase_yaw, 0.0)
	var g: Vector2 = w.gaze_now()
	_bone_add("head", Vector3(w.head, g.x * 0.25, 0.0))
	_bone_add("eye.L", Vector3(g.y * 0.3, g.x * 0.4, 0.0))
	_bone_add("eye.R", Vector3(g.y * 0.3, g.x * 0.4, 0.0))
	_bone_add("tail1", Vector3(w.tail, 0.0, 0.0))
	_bone_add("tail2", Vector3(w.tail * 0.6, 0.0, 0.0))
	for b: String in ["whisker.L1", "whisker.L2", "whisker.L3"]:
		_bone_add(b, Vector3(0.0, w.whisker, 0.0))
	for b: String in ["whisker.R1", "whisker.R2", "whisker.R3"]:
		_bone_add(b, Vector3(0.0, -w.whisker, 0.0))
	var e: float = snappedf(0.5 + w.glow_now() + 0.4 * friend_glow, 0.02)
	if e != _glow_last:
		_glow_last = e
		for i in range(_glow_mats.size()):
			_glow_mats[i].emission_energy_multiplier = _glow_base[i] * e


## A rotation laid over the bone's clip pose; a bone the clip does not rewrite keeps
## its own base (never accumulates).
func _bone_add(b: String, euler: Vector3) -> void:
	if skel == null or not _bone.has(b):
		return
	var i: int = int(_bone[b])
	var cur: Quaternion = skel.get_bone_pose_rotation(i)
	if not (_bone_set.has(b) and cur.is_equal_approx(_bone_set[b])):
		_bone_base[b] = cur
	var q: Quaternion = (_bone_base[b] as Quaternion) * Quaternion.from_euler(euler)
	_bone_set[b] = q
	skel.set_bone_pose_rotation(i, q)
