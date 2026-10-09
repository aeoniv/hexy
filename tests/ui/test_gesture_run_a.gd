extends "res://tests/ui/support/gesture_run.gd"
## (cl2) An eighth of the seeded whole-screen gesture run: the 412, 840 phone, seed SEED + 0, 500 strokes
## (eight files of 500, the old 2 x 2000, each well inside the runner's 120 s).


func _init() -> void:
	phones = [Vector2(412, 840)]
	seed_v = SEED + 0
	strokes = 500
