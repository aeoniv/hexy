extends SceneTree
## OWN TEST (b205a3, the Fold camera test with the owner): the standard shapes fire at the phone's
## 5-9 fps pose (fist knuckles-on, a half-read point, arms up with the wrists out of frame, a wave
## at 6 fps, one blank frame inside a hold); each one found lands a gold (new) cell; the skeleton
## fits and clips to the disc; one chat line.

const Remote = preload("res://scripts/logic/body/body_remote.gd")
const RemoteMap = preload("res://scripts/logic/body/remote_map.gd")
const Commands = preload("res://scripts/logic/body/commands.gd")
const Base = preload("res://tests/integration/test_body_remote.gd")
const Overlay = preload("res://scripts/integration/skeleton_overlay.gd")
const Scratch = preload("res://tests/support/scratch.gd")

var failed: bool = false


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true


## A hand seen knuckles-on: fingers come at the camera and curl, so they fold in depth only.
static func fist_on() -> PackedFloat32Array:
	var h: PackedFloat32Array = Base.hand([0, 0, 0, 0], "in")
	for f in range(4):
		var base: int = 5 + f * 4
		var x: float = h[base * 3]
		for k in [[base + 1, 0.60, -0.12], [base + 2, 0.59, -0.08], [base + 3, 0.58, -0.04]]:
			h[int(k[0]) * 3] = x
			h[int(k[0]) * 3 + 1] = float(k[1])
			h[int(k[0]) * 3 + 2] = float(k[2])
	return h


## Index out, middle half-read (between), ring and pinky folded.
static func point_half() -> PackedFloat32Array:
	var h: PackedFloat32Array = Base.hand([1, 0, 0, 0], "in")
	h[12 * 3 + 1] = 0.47  # middle tip a little past its pip: neither out nor folded
	h[11 * 3 + 1] = 0.50
	return h


static func name_of(d: Dictionary) -> String:
	return String(d.get("name", ""))


func _initialize() -> void:
	check(name_of(Remote.classify_hand(fist_on())) == "fist", "fist knuckles-on (folded in depth) is a fist")
	check(name_of(Remote.classify_hand(point_half())) == "point_up", "a point with one finger half-read is a point")
	check(name_of(Remote.classify_hand(Base.hand([0, 0, 0, 0], "up"))) == "thumbs_up", "thumbs up")
	# arms up, close to the phone: wrists out of the frame, elbows above the shoulders
	var up: PackedFloat32Array = Base.neutral()
	for j in [15, 16]:
		up[j * 4 + 3] = 0.1
	Base._pt(up, 13, 0.66, 0.18)
	Base._pt(up, 14, 0.34, 0.18)
	check(name_of(Remote.classify_pose(up)) == "both_up", "both arms up with the wrists out of frame")
	check(name_of(Remote.classify_pose(Base.neutral())) == "", "a neutral body is no shape")

	var dir: String = Scratch.make("live_a3")
	var keep_c: String = Commands.path
	var keep_r: String = RemoteMap.path
	Commands.path = dir.path_join("commands.json")
	RemoteMap.path = dir.path_join("remote.json")
	Commands.reset_cache()
	RemoteMap.reset_cache()
	# each shape at 6 fps (one reading a 166 ms), one blank frame inside the hold: fires, found gold
	var shapes: Dictionary = {"fist": fist_on(), "point_up": point_half(), "thumbs_up": Base.hand([0, 0, 0, 0], "up")}
	for id: String in shapes:
		var r = Remote.new()
		var found: String = ""
		var fired: String = ""
		for k in range(12):
			var t: int = 10000 + k * 166
			r.feed_pose(Base.neutral(), t)
			if k != 3:
				r.feed_hand(shapes[id], t)
			else:
				r.feed_hand(Base.hand([1, 0, 0, 1], "in"), t)  # one frame read as no shape
			var h: String = r.held(t)
			if h != "" and Commands.discover(h, t):
				found = h
			var f: Dictionary = r.tick(t)
			if not f.is_empty():
				fired = String(f.name)
		check(found == id and Commands.is_new(id, 12000), "%s held at 6 fps lands a gold cell (%s)" % [id, found])
		check(fired == id, "%s fires at 6 fps through a blank frame (%s)" % [id, fired])
	# a wave at 6 fps: swings every 300 ms; off until found, found by doing, then it fires
	var rw = Remote.new()
	var wfound: bool = false
	var wfired: bool = false
	for k in range(30):
		var t2: int = 20000 + k * 166
		var x: float = 0.72 if (t2 / 300) % 2 == 0 else 0.58
		var n: PackedFloat32Array = Base.neutral()
		Base._pt(n, 15, x, 0.15)
		Base._pt(n, 13, 0.65, 0.30)
		rw.feed_pose(n, t2)
		if Commands.discover(rw.held(t2), t2):
			wfound = true
		if not rw.tick(t2).is_empty():
			wfired = true
	check(wfound and Commands.is_new("wave", 25000), "a wave at 6 fps is found (gold)")
	check(wfired, "a wave at 6 fps fires once found")
	Commands.path = keep_c
	RemoteMap.path = keep_r
	Commands.reset_cache()
	RemoteMap.reset_cache()
	Scratch.remove(dir)

	# the skeleton fits the disc, aspect kept, clipped
	var c := Vector2(200, 300)
	var rad: float = 150.0
	var corner_ok: bool = true
	for p in [Vector2(0, 0), Vector2(1, 0), Vector2(0, 1), Vector2(1, 1)]:
		corner_ok = corner_ok and Overlay.fit_norm(p.x, p.y, c, rad, true).distance_to(c) <= rad + 0.01
	check(corner_ok, "the camera frame's corners sit inside the disc")
	var w: float = Overlay.fit_norm(0.0, 0.5, c, rad, false).distance_to(Overlay.fit_norm(1.0, 0.5, c, rad, false))
	var hgt: float = Overlay.fit_norm(0.5, 0.0, c, rad, false).distance_to(Overlay.fit_norm(0.5, 1.0, c, rad, false))
	check(absf(w / hgt - Overlay.FRAME_ASPECT) < 0.001, "uniform scale: the frame keeps its aspect (%.3f)" % (w / hgt))
	var leg: Array = Overlay.clip_seg(Overlay.fit_norm(0.5, 0.9, c, rad, true), Overlay.fit_norm(0.5, 1.6, c, rad, true), c, rad)
	check(leg.size() == 2 and (leg[1] as Vector2).distance_to(c) <= rad + 0.01, "a leg below the frame stops at the disc's edge")
	check(Overlay.clip_seg(c + Vector2(0, rad + 10), c + Vector2(0, rad + 90), c, rad).is_empty(), "a bone wholly outside is not drawn")
	var chat_src: String = FileAccess.get_file_as_string("res://ui/chat/chat_room.gd")
	check(chat_src.contains("const SAID_SHOWN: int = 1"), "the chat floats one line, the newest")
	var glass_src: String = FileAccess.get_file_as_string("res://scripts/integration/live_glass.gd")
	check(glass_src.contains("_chip(false, r)"), "no \"remote: me\" tag beside the ring")
	quit(1 if failed else 0)
