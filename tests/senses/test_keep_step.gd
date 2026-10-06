extends SceneTree
## (b13s2c) A PHONE ASLEEP FOR MINUTES, THEN ONE BEAT: the step handed to the
## brain (the physical consumer) is the beat's period at most; the character
## still takes the instant itself, so what counts time (fly_stage, the hour
## history, the stream's gate, the habit measures) moves the whole gap.

const CharacterScript = preload("res://scripts/logic/brain/character.gd")
var failed := false


class SpyBrain extends "res://scripts/logic/brain/fly_brain.gd":
	var steps: Array[float] = []

	func bus_tick(dt_sec: float) -> void:
		steps.append(dt_sec)
		super.bus_tick(dt_sec)


func _initialize() -> void:
	var c: RefCounted = CharacterScript.new()
	var spy := SpyBrain.new()
	c.fly_brain = spy
	c.bus_tick(1000)
	c.bus_tick(2000)
	check(spy.steps == [0.0, 1.0], "a beat a second later steps one second (%s)" % str(spy.steps))
	spy.steps.clear()
	c.bus_tick(2000 + 600_000)
	check(spy.steps.size() == 1 and is_equal_approx(spy.steps[0], 1.0),
		"a beat ten minutes later steps the creature one second (%s)" % str(spy.steps))
	check(c._last_tick_ms == 602_000, "the instant moved the whole ten minutes")
	spy.steps.clear()
	c.bus_tick(602_000 + 600_000, -1.0, [{"t_ms": 602_000 + 300_000}])
	var total: float = 0.0
	for d in spy.steps:
		total += d
	check(total <= 1.0001, "with halteres in the gap the steps still sum to at most one second (%.3f)" % total)
	quit(1 if failed else 0)


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true
