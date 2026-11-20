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
