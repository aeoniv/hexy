extends SceneTree
const Habits := preload("res://scripts/logic/journal/habits.gd")
var failures: int = 0

func check(ok: bool, label: String) -> void:
	print("PASS: " if ok else "FAIL: ", label)
	if not ok: failures += 1

func _initialize() -> void:
	# Local day indices: 2024-02-28, leap day, March 1. No wall-time arithmetic.
	var rows: Array = [{"line": 1, "day": 19781}, {"line": 1, "day": 19782}, {"line": 1, "day": 19783}]
	check(Habits.measure(rows, 19781).lines[1] == {"run": 1, "habit": false}, "first day is not a habit; future rows ignored")
	check(Habits.measure(rows, 19782).lines[1] == {"run": 2, "habit": false}, "second day is not a habit")
	check(Habits.measure(rows, 19783).lines[1] == {"run": 3, "habit": true}, "third day forms habit across leap-month end")
	check(Habits.measure(rows, 19784).lines[1].habit, "yesterday still counts today")
	check(Habits.measure(rows, 19785).lines[1] == {"run": 0, "habit": false}, "whole missed day breaks habit")
	rows.append({"line": 1, "day": 19785})
	check(Habits.measure(rows, 19785).lines[1].run == 1, "feed after gap starts a new run")
	var interleaved: Array = [{"line": 2, "day": 30}, {"line": 1, "day": 29}, {"line": 2, "day": 29}, {"line": 1, "day": 31}, {"line": 2, "day": 31}, {"line": 1, "day": 30}, {"line": 1, "day": 30}]
	var measured: Dictionary = Habits.measure(interleaved, 31)
	check(measured.count == 2 and measured.lines[1].run == 3 and measured.lines[2].run == 3, "interleaved lines and duplicates count independently")
	check(measured.lines.size() == 6 and measured.lines[6] == {"run": 0, "habit": false}, "all six lines returned")
	check(Habits.measure(interleaved, 31, 4).count == 0, "habit-days parameter changes threshold")
	check(Habits.measure([], 31).count == 0, "empty feed history lights no habit")
	check(interleaved.size() == 7, "measure does not mutate rows")
	quit(1 if failures else 0)
