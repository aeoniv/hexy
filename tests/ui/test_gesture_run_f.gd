extends "res://tests/ui/support/gesture_run.gd"
## (cl2) An eighth of the seeded whole-screen gesture run: the 360, 740 phone, seed SEED + 5, 500 strokes
## (eight files of 500, the old 2 x 2000, each well inside the runner's 120 s).


func _init() -> void:
	phones = [Vector2(360, 740)]
	seed_v = SEED + 5
	strokes = 500
