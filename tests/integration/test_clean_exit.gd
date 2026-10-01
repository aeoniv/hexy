extends SceneTree
## OWN TEST (s5 ring): THE APP EXITS CLEAN. Runs the app scene
## (run/main_scene, scenes/hexy.tscn) in a child Godot process exactly as
##   godot --headless --path <project> --quit-after 120
## and fails when the engine reports, at exit, leaked ObjectDB instances
## ("ObjectDB instances were leaked at exit") or resources still in use
## ("resources still in use at exit"), or a script error, or the page never
## printed. Cause of the leak this guards (s5 ring): the ring built the real
## Senses (a Node) and never freed it; the ring now frees every Node it
## builds (Ring.close / release) and the view closes the ring on exit.
## Negative control: tests/integration/support/leaky_main.gd leaves one Node
## unfreed, and the same detector must flag it.

const LEAK_MARKS: PackedStringArray = ["leaked at exit", "still in use at exit"]

var failed: bool = false


func _initialize() -> void:
	var project: String = ProjectSettings.globalize_path("res://")
	var control: Dictionary = _run(["--headless", "--path", project, "-s",
		"res://tests/integration/support/leaky_main.gd"])
	check(not _leaks(control.text).is_empty(), "control: a run that leaves a Node unfreed is caught %s" % str(_leaks(control.text)))

	var app: Dictionary = _run(["--headless", "--path", project, "--quit-after", "120"])
	check(app.code == 0, "the app scene exits with code 0 (got %d)" % int(app.code))
	check(String(app.text).contains("01 | X: "), "the app printed page 01")
	var found: PackedStringArray = _leaks(app.text)
	check(found.is_empty(), "the app's run leaks nothing at exit %s" % str(found))
	check(not String(app.text).contains("SCRIPT ERROR") and not String(app.text).contains("Parse Error"),
		"and raised no script error")
	quit(1 if failed else 0)


func _run(args: PackedStringArray) -> Dictionary:
	var out: Array = []
	var code: int = OS.execute(OS.get_executable_path(), args, out, true)
	var text: String = ""
	for chunk in out:
		text += String(chunk)
	return {"code": code, "text": text}


func _leaks(text: String) -> PackedStringArray:
	var hits: PackedStringArray = PackedStringArray()
	for raw: String in text.split("\n"):
		for mark: String in LEAK_MARKS:
			if raw.contains(mark):
				hits.append(raw.strip_edges())
	return hits


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true
