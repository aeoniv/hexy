extends SceneTree
## OWN TEST (gd6, owner: more gestures + the user's map). Each added landmark rule
## (body_remote.gd): hand peace / point_up / ok / call_me / thumbs_down; arms t_pose /
## hands_on_head / arm_left / arm_right; motion wave. The map (remote_map.gd): default,
## save / load, a broken file, cleaning, an off gesture never fires, the target rides the fire.

const Remote = preload("res://scripts/logic/body/body_remote.gd")
const RemoteMap = preload("res://scripts/logic/body/remote_map.gd")
const Base = preload("res://tests/integration/test_body_remote.gd")
const PATH: String = "user://test_remote_gestures.json"

var failed: bool = false


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true


static func hand(ext: Array, thumb: String) -> PackedFloat32Array:
	var h: PackedFloat32Array = Base.hand(ext, thumb)
	var put := func(i: int, x: float, y: float) -> void:
		h[i * 3] = x
		h[i * 3 + 1] = y
	match thumb:
		"down":
			put.call(1, 0.42, 0.72); put.call(2, 0.40, 0.80); put.call(3, 0.40, 0.88); put.call(4, 0.40, 0.95)
		"pinch":
			# the thumb tip meets the index tip, wherever that is
			put.call(1, 0.42, 0.72); put.call(2, 0.40, 0.66); put.call(3, 0.42, 0.62); put.call(4, h[8 * 3] - 0.01, h[8 * 3 + 1] + 0.01)
	return h


static func pose(pts: Dictionary) -> PackedFloat32Array:
	var n: PackedFloat32Array = Base.neutral()
	for i: int in pts:
		n[i * 4] = (pts[i] as Vector2).x
		n[i * 4 + 1] = (pts[i] as Vector2).y
	return n


static func hname(h: PackedFloat32Array) -> String:
	return String(Remote.classify_hand(h).get("name", ""))


static func pname(n: PackedFloat32Array) -> String:
	return String(Remote.classify_pose(n).get("name", ""))


func _initialize() -> void:
	RemoteMap.path = PATH
	if FileAccess.file_exists(PATH):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(PATH))
	RemoteMap.reset_cache()

	# hand rules
	check(hname(hand([1, 1, 0, 0], "in")) == "peace", "peace: index + middle out")
	check(hname(hand([1, 0, 0, 0], "in")) == "point_up", "point up: index alone, up")
	check(hname(hand([0, 1, 1, 1], "pinch")) == "ok", "ok: thumb on the index tip, three out")
	check(hname(hand([1, 1, 1, 1], "pinch")) == "ok", "ok: a pinch with the index straight too")
	check(hname(hand([0, 0, 0, 1], "out")) == "call_me", "call me: thumb + pinky")
	check(hname(hand([0, 0, 0, 0], "down")) == "thumbs_down", "thumbs down")
	check(hname(hand([0, 0, 0, 0], "up")) == "thumbs_up" and hname(hand([0, 0, 0, 0], "in")) == "fist"
		and hname(hand([1, 1, 1, 1], "out")) == "open_palm", "the starter hands unchanged")
	check(hname(hand([1, 1, 0, 0], "out")) == "" and hname(hand([0, 0, 0, 1], "in")) == "", "near misses: no shape")

	# arm rules (11/13/15 = the person's left, image right)
	check(pname(pose({15: Vector2(0.85, 0.33), 16: Vector2(0.15, 0.33), 13: Vector2(0.72, 0.32), 14: Vector2(0.28, 0.32)})) == "t_pose", "T pose")
	check(pname(pose({15: Vector2(0.58, 0.18), 16: Vector2(0.42, 0.18), 13: Vector2(0.75, 0.22), 14: Vector2(0.25, 0.22)})) == "hands_on_head", "hands on head")
	check(pname(pose({15: Vector2(0.85, 0.33), 13: Vector2(0.72, 0.32)})) == "arm_left", "left arm pointing out")
	check(pname(pose({16: Vector2(0.15, 0.33), 14: Vector2(0.28, 0.32)})) == "arm_right", "right arm pointing out")
	check(pname(Base.both_up()) == "both_up" and pname(Base.one_up()) == "one_up" and pname(Base.crossed()) == "crossed"
		and pname(Base.neutral()) == "", "the starter arms unchanged")
	check(pname(pose({15: Vector2(0.85, 0.50)})) == "", "an arm out but low: no shape")

	# the map: default, save, load, broken, clean
	var d: Dictionary = RemoteMap.default_map()
	check(d.size() == 16 and bool(d.open_palm.on) and String(d.open_palm.action) == "sound" and String(d.crossed.action) == "rest"
		and not bool(d.peace.on) and not bool(d.wave.on), "default: the starter on, the added off (%d)" % d.size())
	check(RemoteMap.load_map().hash() == d.hash(), "no file: the default")
	var r: Dictionary = RemoteMap.change("peace", "action", "torch")
	check(bool(r.ok) and String(r.line) == "Peace: torch on this phone.", "change: Hexy's one line (%s)" % r.line)
	RemoteMap.reset_cache()
	var back: Dictionary = RemoteMap.load_map()
	check(bool(back.peace.on) and String(back.peace.action) == "torch", "saved and loaded back")
	r = RemoteMap.change("peace", "target", "friend")
	check(String(RemoteMap.current().peace.target) == "friend" and String(RemoteMap.current().peace.action) == "torch", "target friend keeps an allowed action")
	r = RemoteMap.change("peace", "action", "song")
	check(not bool(r.ok) and String(RemoteMap.current().peace.action) == "torch", "a friend's phone takes no song")
	RemoteMap.change("ok", "action", "cast")
	RemoteMap.change("ok", "target", "friend")
	check(String(RemoteMap.current().ok.action) == "sound", "cast is not a friend action: falls back to sound")
	r = RemoteMap.change("fist", "on", false)
	check(String(r.line) == "Fist is off." and not bool(RemoteMap.load_map().fist.on), "off said and saved")
	var f := FileAccess.open(PATH, FileAccess.WRITE)
	f.store_string("{\"peace\": {\"action\": \"launch\", \"on\": \"yes\", \"target\": \"moon\"}, \"wave\": 7")
	f.close()
	check(RemoteMap.load_map().hash() == d.hash(), "a broken file: the default")
	f = FileAccess.open(PATH, FileAccess.WRITE)
	f.store_string("{\"peace\": {\"action\": \"launch\", \"on\": \"yes\", \"target\": \"moon\"}}")
	f.close()
	var c: Dictionary = RemoteMap.load_map().peace
	check(String(c.action) == "photo" and not bool(c.on) and String(c.target) == "me", "a bad entry cleaned (%s)" % str(c))

	# the map drives the fire: an off gesture never fires, the target rides along
	var rm = Remote.new()
	var m: Dictionary = RemoteMap.default_map()
	m.open_palm.on = false
	m.peace = {"action": "photo", "on": true, "target": "friend"}
	rm.map = m
	var fires: Array = []
	for t in range(0, 3000, 33):
		rm.feed_pose(Base.neutral())
		rm.feed_hand(hand([1, 1, 1, 1], "out") if t < 1500 else hand([1, 1, 0, 0], "in"), t)
		var fx: Dictionary = rm.tick(t)
		if not fx.is_empty():
			fires.append(fx)
	check(fires.size() == 1 and String(fires[0].name) == "peace" and String(fires[0].action) == "photo" and String(fires[0].target) == "friend"
		and String(fires[0].range) == "near", "palm off: silent; peace -> photo on the friend's phone (%s)" % str(fires))

	# wave: a raised left wrist swinging past its elbow
	var rw = Remote.new()
	var wm: Dictionary = RemoteMap.default_map()
	wm.wave.on = true
	wm.one_up.on = false
	rw.map = wm
	var wf: Array = []
	for t in range(0, 2400, 33):
		var x: float = 0.70 if (t / 200) % 2 == 0 else 0.60
		rw.feed_pose(pose({15: Vector2(x, 0.15), 13: Vector2(0.65, 0.30)}), t)
		var fx2: Dictionary = rw.tick(t)
		if not fx2.is_empty():
			wf.append([t, fx2.name])
	check(wf.size() == 1 and String(wf[0][1]) == "wave", "wave: two swings inside 1.2 s, fired once (%s)" % str(wf))
	var rs = Remote.new()
	rs.map = wm
	var slow: int = 0
	for t in range(0, 4000, 33):
		var x2: float = 0.70 if (t / 900) % 2 == 0 else 0.60
		rs.feed_pose(pose({15: Vector2(x2, 0.15), 13: Vector2(0.65, 0.30)}), t)
		slow += 0 if rs.tick(t).is_empty() else 1
	check(slow == 0, "a slow sway (one swing per 0.9 s) is no wave")
	var rh = Remote.new()
	rh.map = wm
	var held: int = 0
	for t in range(0, 3000, 33):
		rh.feed_pose(pose({15: Vector2(0.70, 0.15), 13: Vector2(0.65, 0.30)}), t)
		held += 0 if rh.tick(t).is_empty() else 1
	check(held == 0, "a raised hand held still is no wave")

	DirAccess.remove_absolute(ProjectSettings.globalize_path(PATH))
	RemoteMap.path = RemoteMap.DEFAULT_PATH
	RemoteMap.reset_cache()
	quit(1 if failed else 0)
