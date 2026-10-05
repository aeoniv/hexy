extends SceneTree

const FaceScript = preload("res://ui/faces/face_live.gd")
var failed: bool = false

func _initialize() -> void:
	_test_face(412, 840)
	_test_face(360, 740)
	quit(1 if failed else 0)

func _mock_view(open_source: int = -1, has_addons: bool = false, is_downloading: bool = false) -> Dictionary:
	var tiles: Array = []
	for i in range(6):
		tiles.append({
			"title": "T" + str(i),
			"angle": 60 * i,
			"level": 0.5 if i == 0 else 0.0,
			"has_addon": has_addons,
			"addons": [{"id": "test_addon"}] if has_addons else []
		})
	return {
		"kind": "hexagon",
		"tiles": tiles,
		"absent": false,
		"line": "test line",
		"button": "test btn",
		"open_source": open_source,
		"pan": Vector2.ZERO,
		"download": {"state": "downloading", "got": 1, "total": 2} if is_downloading else {}
	}

func _test_face(w: float, h: float) -> void:
	var f: Control = FaceScript.new()
	root.add_child(f)
	f.size = Vector2(w, h)
	var u: float = minf(w / 400.0, h / 890.0)
	f.set("u", u)

	# Case 1: Fresh / no open source
	f.items.clear()
	f.hits.clear()
	f.call("build", _mock_view(-1, false, false))
	check(f.hits.size() >= 7, "drawn six sources + centre at %dx%d" % [w, h])
	
	# Case 2: Open source
	f.items.clear()
	f.hits.clear()
	f.call("build", _mock_view(0, true, false))
	var has_addon_hit := false
	var has_close_hit := false
	for hit in f.hits:
		if hit.get("action", {}).get("do") == "addon": has_addon_hit = true
		if hit.get("action", {}).get("do") == "close_source": has_close_hit = true
	check(has_addon_hit and has_close_hit, "drawn honeycomb cells at %dx%d" % [w, h])

	f.free()

func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true
