extends SceneTree

const ArRoom = preload("res://scripts/logic/lens/ar_room.gd")
const MockAr = preload("res://tests/logic/lens/mock_ar.gd")

var _fails := 0

func _ok(c: bool, label: String) -> void:
	if c: print("PASS: ", label)
	else:
		_fails += 1
		print("FAIL: ", label)

func _initialize() -> void:
	# No plugin (desktop/headless): false + reason, no crash.
	var none := ArRoom.new()
	_ok(not none.is_supported(), "no plugin -> unsupported")
	_ok(none.reason() != "", "no plugin -> reason given")
	_ok(none.place_anchor() == "", "no plugin -> place no-ops")
	_ok(none.anchors().is_empty(), "no plugin -> no anchors")
	_ok(not none.start("kitchen"), "no plugin -> start false")

	# ARCore not installed.
	var m1 := MockAr.new()
	m1.why = "arcore not installed"
	var r1 := ArRoom.new(m1)
	_ok(not r1.is_supported() and r1.reason() == "arcore not installed", "not installed -> reason")
	_ok(not r1.start("kitchen"), "not installed -> start false")

	# Version mismatch degrades.
	var m2 := MockAr.new()
	m2.ver = "ixar/0"
	var r2 := ArRoom.new(m2)
	_ok(not r2.is_supported() and r2.reason().contains("version"), "version mismatch -> unsupported")

	# Supported path.
	var m := MockAr.new()
	var r := ArRoom.new(m)
	var got: Array = []
	r.anchors_changed.connect(func(l: Array) -> void: got.assign(l))
	_ok(r.is_supported(), "supported")
	_ok(r.place_anchor() == "" and r.reason() == "ar not running", "place before start refused")
	_ok(r.start("kitchen"), "start ok")
	_ok(m.calls.has("start:kitchen"), "room id passed")
	var id := r.place_anchor()
	_ok(id == "a0", "place returns id")
	_ok(got.size() == 1 and got[0]["id"] == "a0", "anchors_changed relayed")
	var a: Array = r.anchors()
	_ok(a.size() == 1, "anchors() lists one")
	_ok(is_equal_approx(a[0]["z"], -1.0) and is_equal_approx(a[0]["distance"], 1.1), "pose and distance")
	_ok(a[0]["tracking"] == "tracking", "tracking state")
	_ok(ArRoom._parse("[1, {\"id\": 2}]").size() == 1 and ArRoom._parse("{}").is_empty(), "malformed json -> filtered")
	r.stop()
	_ok(m.calls.has("stop"), "stop forwarded")

	for o: Object in [m, m1, m2]: o.free()
	quit(0 if _fails == 0 else 1)
