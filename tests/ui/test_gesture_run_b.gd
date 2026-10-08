extends "res://tests/ui/support/gesture_run.gd"
## (cl1) A quarter of the seeded whole-screen gesture run: the 412, 840 phone, seed SEED + 1, 1000 strokes.


func _init() -> void:
	phones = [Vector2(412, 840)]
	seed_v = SEED + 1
	strokes = 1000
