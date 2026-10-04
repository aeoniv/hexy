extends Node3D
## Thin holder. Breathing is opt-in evidence, not a fabricated need.
const Character = preload("res://scripts/creature/hexy_character_3d.gd")
var body: Node3D = Character.new()
var breath: Variant = null
var breath_phase: float = 0.0


func _init() -> void:
	body.name = "Body"
	add_child(body)


func _process(delta: float) -> void:
	if breath == null:
		scale = Vector3.ONE
		return
	var dwell: float = clampf(float(breath), 0.0, 1.0)
	breath_phase = fmod(breath_phase + delta * TAU * lerpf(0.55, 0.18, dwell), TAU)
	scale = Vector3.ONE * (1.0 + sin(breath_phase) * 0.022 * (0.4 + dwell))
