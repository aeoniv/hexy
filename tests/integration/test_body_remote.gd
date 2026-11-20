extends SceneTree
## OWN TEST (gd6): Live's body remote, the fixed starter set (scripts/logic/body/body_remote.gd).
## Synthetic landmarks for each of the six gestures: each fires once after the hold, never
## during the cooldown, never on a neutral pose; and the glass's actions reach their doors.

const Remote = preload("res://scripts/logic/body/body_remote.gd")
const LiveGlass = preload("res://scripts/integration/live_glass.gd")

var failed: bool = false


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true


## A standing body facing the camera (normalized, y down): arms hanging.
static func neutral() -> PackedFloat32Array:
	var n := PackedFloat32Array()
	n.resize(132)
	for i in range(33):
		n[i * 4] = 0.5
		n[i * 4 + 1] = 0.6
		n[i * 4 + 3] = 0.95
	_pt(n, 0, 0.5, 0.20)   # nose
	_pt(n, 11, 0.60, 0.32)  # left shoulder (image right)
	_pt(n, 12, 0.40, 0.32)
	_pt(n, 13, 0.63, 0.45)
	_pt(n, 14, 0.37, 0.45)
	_pt(n, 15, 0.64, 0.58)  # wrists by the hips
	_pt(n, 16, 0.36, 0.58)
	return n


static func _pt(n: PackedFloat32Array, i: int, x: float, y: float) -> void:
	n[i * 4] = x
	n[i * 4 + 1] = y


static func both_up() -> PackedFloat32Array:
	var n := neutral()
	_pt(n, 15, 0.66, 0.08)
	_pt(n, 16, 0.34, 0.08)
	return n


static func one_up() -> PackedFloat32Array:
	var n := neutral()
	_pt(n, 15, 0.66, 0.08)
	return n


static func crossed() -> PackedFloat32Array:
	var n := neutral()
	_pt(n, 15, 0.42, 0.42)  # left wrist on the right side of the chest
	_pt(n, 16, 0.58, 0.42)
	return n


## A hand, wrist at the bottom, fingers up (y down). ext: which of the 4 fingers are out.
static func hand(ext: Array, thumb: String) -> PackedFloat32Array:
	var h := PackedFloat32Array()
	h.resize(63)
	var put := func(i: int, x: float, y: float) -> void:
		h[i * 3] = x
		h[i * 3 + 1] = y
	put.call(0, 0.5, 0.8)
	var xs: Array = [0.44, 0.49, 0.54, 0.59]
	for f in range(4):
		var base: int = 5 + f * 4
		var x: float = xs[f]
		put.call(base, x, 0.6)        # mcp
		put.call(base + 1, x, 0.52)   # pip
		if ext[f]:
			put.call(base + 2, x, 0.46)
			put.call(base + 3, x, 0.40)  # tip far
		else:
			put.call(base + 2, x, 0.6)
			put.call(base + 3, x, 0.66)  # tip curled back toward the wrist
	match thumb:
		"out":
			put.call(1, 0.42, 0.74); put.call(2, 0.36, 0.68); put.call(3, 0.31, 0.63); put.call(4, 0.27, 0.58)
		"up":
			put.call(1, 0.42, 0.66); put.call(2, 0.40, 0.56); put.call(3, 0.40, 0.46); put.call(4, 0.40, 0.38)
		_:
			put.call(1, 0.45, 0.72); put.call(2, 0.46, 0.66); put.call(3, 0.47, 0.62); put.call(4, 0.48, 0.60)
	return h


func _initialize() -> void:
	# the default map only (never the user's saved one)
	Remote.RemoteMap.path = "user://test_body_remote_none.json"
	Remote.RemoteMap.reset_cache()
	# the classifiers
	check(Remote.classify_pose(neutral()).is_empty(), "neutral pose: no shape")
	check(String(Remote.classify_pose(both_up()).get("name", "")) == "both_up", "both arms up")
	check(String(Remote.classify_pose(one_up()).get("name", "")) == "one_up", "one arm up")
	check(String(Remote.classify_pose(crossed()).get("name", "")) == "crossed", "arms crossed")
	var dim := both_up()
	dim[15 * 4 + 3] = 0.2
	check(Remote.classify_pose(dim).is_empty(), "a wrist not seen: no shape")
	check(String(Remote.classify_hand(hand([1, 1, 1, 1], "out")).get("name", "")) == "open_palm", "open palm")
	check(String(Remote.classify_hand(hand([0, 0, 0, 0], "in")).get("name", "")) == "fist", "fist")
	check(String(Remote.classify_hand(hand([0, 0, 0, 0], "up")).get("name", "")) == "thumbs_up", "thumbs up")
	check(Remote.classify_hand(hand([1, 0, 0, 1], "in")).is_empty(), "a half hand: no shape")

	# the hold, the once, the cooldown: each of the six through the same clock
	var cases: Array = [["both_up", "photo", "far"], ["one_up", "torch", "far"], ["crossed", "rest", "far"],
		["open_palm", "sound", "near"], ["fist", "vibrate", "near"], ["thumbs_up", "song", "near"]]
	for c: Array in cases:
		var r = Remote.new()
		var fires: Array = []
		for t in range(0, 4000, 33):
			_feed(r, String(c[0]), t)
			var f: Dictionary = r.tick(t)
			if not f.is_empty():
				fires.append([t, f])
		check(fires.size() == 1 and int(fires[0][0]) >= Remote.HOLD_MS and int(fires[0][0]) < Remote.HOLD_MS + 50,
			"%s fires once, after the hold (%s)" % [c[0], str(fires.map(func(x): return x[0]))])
		if fires.size() == 1:
			var f0: Dictionary = fires[0][1]
			check(String(f0.action) == String(c[1]) and String(f0.range) == String(c[2]) and float(f0.conf) > 0.0,
				"%s -> %s (%s)" % [c[0], c[1], c[2]])
	# released and shown again inside the cooldown: no fire until the cooldown ends
	var r2 = Remote.new()
	var times: Array = []
	for t in range(0, 6000, 33):
		var phase: String = "both_up" if t < 800 or (t >= 1000 and t < 6000) else "neutral"
		_feed(r2, phase, t)
		if not r2.tick(t).is_empty():
			times.append(t)
	check(times.size() == 2 and int(times[1]) - int(times[0]) >= Remote.COOLDOWN_MS,
		"again after letting go: held through the cooldown, fired once it ends (%s)" % str(times))
	# a short flash is no command
	var r3 = Remote.new()
	var flashes: int = 0
	for t in range(0, 3000, 33):
		_feed(r3, "fist" if (t / 400) % 2 == 0 else "neutral", t)
		if not r3.tick(t).is_empty():
			flashes += 1
	check(flashes == 0, "a shape shown under the hold never fires")
	var r4 = Remote.new()
	var n_fires: int = 0
	for t in range(0, 5000, 33):
		r4.feed_pose(neutral())
		if not r4.tick(t).is_empty():
			n_fires += 1
	check(n_fires == 0, "a neutral body for 5 s fires nothing")

	# the glass's doors
	var g = LiveGlass.new()
	var ring := FakeRing.new()
	var shell := FakeShell.new()
	g.ring_of = func() -> Object: return ring
	g.shell_of = func() -> Object: return shell
	check(bool(g.run_action("vibrate").ok) and ring.buzzed == [150], "vibrate: the ring's haptic door")
	check(bool(g.run_action("sound").ok) and shell.chirp_sense.emits == 1, "sound: the speaker's chirp")
	g.run_action("photo")
	g.run_action("song")
	check(shell.taps == ["shot", "song"], "photo and song: the shell's own shot and song taps (%s)" % str(shell.taps))
	shell.live = {"song": true}
	var rest: Dictionary = g.run_action("rest")
	check(bool(rest.ok) and shell.taps[-1] == "song", "rest stops what runs (%s)" % str(rest))
	check(not bool(g.run_action("torch").ok), "no torch door in the port")
	g.free()
	var src: String = FileAccess.get_file_as_string("res://ui/faces/face_live.gd")
	check(not src.contains("{\"do\": \"body_sense\"}"), "no small 8 o'clock body ring handle on Live")
	quit(1 if failed else 0)


func _feed(r: RefCounted, shape: String, t: int) -> void:
	match shape:
		"both_up": r.feed_pose(both_up())
		"one_up": r.feed_pose(one_up())
		"crossed": r.feed_pose(crossed())
		"neutral": r.feed_pose(neutral()); r.feed_hand(hand([1, 0, 0, 1], "in"), t)
		"open_palm": r.feed_pose(neutral()); r.feed_hand(hand([1, 1, 1, 1], "out"), t)
		"fist": r.feed_pose(neutral()); r.feed_hand(hand([0, 0, 0, 0], "in"), t)
		"thumbs_up": r.feed_pose(neutral()); r.feed_hand(hand([0, 0, 0, 0], "up"), t)


class FakeRing extends RefCounted:
	var buzzed: Array = []
	func buzz(ms: int) -> bool:
		buzzed.append(ms)
		return true
	func act(_id: String, _a: Dictionary = {}) -> Dictionary:
		return {"ok": true, "on": true}


class FakeChirp extends RefCounted:
	var emits: int = 0
	func emit_chirp() -> bool:
		emits += 1
		return true


class FakeShell extends RefCounted:
	var chirp_sense: FakeChirp = FakeChirp.new()
	var taps: Array = []
	var live: Dictionary = {}
	func tap(f: String, _p: String = "") -> Dictionary:
		taps.append(f)
		return {"ok": true, "reason": ""}
	func running(f: String) -> bool:
		return bool(live.get(f, false))
