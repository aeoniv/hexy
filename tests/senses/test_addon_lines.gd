extends SceneTree
## OWN TEST (s7 actions, slice 1): the add-on -> line map and the gauge.
## The records: interface.json synthesis.user.lines (1 sight, 2 sound, 3 body,
## 4 place, 5 people, 6 prompt) and config.remap (the same order).
##   - Senses.ADDON_LINES is the record's order;
##   - feed_addons: a reading becomes put_signal with its named source; an
##     absent one empties the slot and keeps its reason (sample().why); six
##     readings make H, so d and the geodesic follow on their own;
##   - a slot that had a reading is emptied when its source goes absent (no
##     stale value kept);
##   - body: absent with no motion sensor read; with accel telemetry it is
##     1 - stillness() from the named source; it goes absent when the sensor
##     goes quiet past the freshness window;
##   - the frame (gauge): every sample carries place, time and body, each a
##     reading or null with its reason; place is null (no location source);
##   - LiveSenses: rows only from providers or the device, never invented;
##     absent sound before the mic is opened; the poll rate; a missing motion
##     channel is null in the row.

const SensesScript = preload("res://scripts/logic/senses/senses.gd")
const LiveScript = preload("res://scripts/logic/senses/live.gd")
const Q6Script = preload("res://scripts/logic/q6/q6.gd")
const LatticeScript = preload("res://scripts/logic/q6/lattice.gd")

var failed: bool = false


func _initialize() -> void:
	SensesScript.debounce_script = LatticeScript
	check(SensesScript.ADDON_LINES == PackedStringArray(["sight", "sound", "body", "place", "people", "prompt"]),
		"ADDON_LINES is the record's order (synthesis.user.lines / config.remap)")
	_feed()
	_body()
	_frame()
	_live()
	await _live_mic()
	quit(1 if failed else 0)


func _feed() -> void:
	var s = SensesScript.new()
	var t0: int = 2_000_000
	var r: Dictionary = s.feed_addons({
		"sight": {"absent": "no camera"}, "sound": {"value": 0.8, "source": "microphone"},
		"place": {"absent": "no location"}, "people": {"value": 0.0, "source": "lan_mesh"},
		"prompt": {"value": 0.0, "source": "prompt"}}, t0)
	check(r["sound"] == "ok" and r["people"] == "ok" and r["prompt"] == "ok", "named readings are fed")
	check(r["sight"] == "no camera" and r["place"] == "no location", "absent readings keep their reason")
	check(r["body"] == "no motion sensor read on this device", "body: no motion sensor read -> absent, never still")
	var a: Dictionary = s.sample(t0)
	check(a.lines == [null, 1, null, null, 0, 0], "lines: sound yang, people/prompt yin, the rest absent (%s)" % str(a.lines))
	check(a.signals[1].source == "microphone", "a fed line carries its named source")
	check(a.why[0] == "no camera" and a.why[1] == null and a.why[3] == "no location", "sample().why says why per line")
	check(a.human == null, "H absent while any line is absent")
	var q = Q6Script.new()
	check(q.judge(a.human, 5).d == null and q.judge(a.human, 5).geodesic == null, "d and the geodesic stay absent with H")

	var six: Dictionary = {}
	var vals: Array[float] = [0.9, 0.1, 0.6, 0.2, 1.0, 0.0]
	for i in range(6):
		six[SensesScript.ADDON_LINES[i]] = {"value": vals[i], "source": "src_%d" % (i + 1)}
	s.feed_addons(six, t0 + 10)
	var b: Dictionary = s.sample(t0 + 10)
	check(b.human == 0b010101, "six readings: H appears on its own (%s)" % str(b.human))
	var j: Dictionary = q.judge(b.human, 0b010100)
	check(j.d == 1 and j.geodesic == [1], "and d and the geodesic follow (d %s, path %s)" % [str(j.d), str(j.geodesic)])
	check(b.why.all(func(w): return w == null), "no line has a reason to be absent")

	s.feed_addons({"sound": {"absent": "mic closed"}}, t0 + 20)
	var c: Dictionary = s.sample(t0 + 20)
	check(c.signals[1] == null and c.why[1] == "mic closed", "a source that goes absent empties its slot (no stale value)")
	check(c.signals[0] == null and c.why[0] == "no add-on for this line", "a name left out reads 'no add-on for this line'")
	s.feed_addons({"sound": {"value": 1.5, "source": "microphone"}}, t0 + 30)
	check(s.sample(t0 + 30).signals[1] == null and String(s.sample(t0 + 30).why[1]).begins_with("refused"),
		"a reading put_signal refuses is absent with 'refused'")
	s.free()


func _body() -> void:
	var s = SensesScript.new()
	s.period_ms = 100
	var t0: int = 3_000_000
	s.tick(t0, {"local_hour": 12.0})
	check(s.body_reading(t0).has("absent"), "no accel key: body absent")
	s.tick(t0 + 200, {"accel": Vector3(0, 9.8, 0), "gravity": Vector3(0, 9.8, 0), "gyro": Vector3.ZERO})
	var b: Dictionary = s.body_reading(t0 + 200)
	check(b.has("value") and b.source == "accelerometer+gyroscope", "accel telemetry: body read from the named source")
	check(is_equal_approx(float(b.value), 1.0 - s.stillness()), "body = 1 - stillness() (%.3f)" % float(b.get("value", -1)))
	for i in range(1, 12):
		s.tick(t0 + 200 + i * 200, {"accel": Vector3(4, 13, 2), "gravity": Vector3(0, 9.8, 0), "gyro": Vector3(1.5, 0.5, 0)})
	var moving: Dictionary = s.body_reading(t0 + 2400)
	check(float(moving.value) >= SensesScript.LINE_THETA, "a shaken phone reads moving (yang): %.2f" % float(moving.value))
	var quiet_at: int = t0 + 2400 + s.signal_fresh_ms() + 1
	check(s.body_reading(quiet_at).absent == "the motion sensor went quiet", "no motion reading past the freshness window: absent")
	s.free()


func _frame() -> void:
	var s = SensesScript.new()
	var t0: int = 4_000_000
	var f: Dictionary = s.sample(t0).frame
	check(f.has("place") and f.has("time") and f.has("body"), "every sample carries a frame: place, time, body")
	check(f.place == null and String(f.why.place).contains("ixloc"), "place is absent with its reason")
	check(f.time.t_ms == t0 and f.time.source == "system_clock" and f.time.local_hour is float, "time is the clock's")
	check(f.body == null and f.why.body != null, "body absent with its reason when no motion sensor was read")
	s.period_ms = 100
	s.tick(t0, {"accel": Vector3(0, 9.8, 0), "gravity": Vector3(0, 9.8, 0)})
	var g: Dictionary = s.sample(t0).frame
	check(g.body is Dictionary and g.body.source == "accelerometer+gyroscope" and g.body.moving == false,
		"with a motion reading the frame's body is that reading (still)")
	s.free()


func _live() -> void:
	var live = LiveScript.new()
	live.has_motion_sensors = false
	var t0: int = 5_000_000
	check(live.sound_reading(t0).has("absent") and not live.mic_open(), "the mic is not open until open_mic(): sound absent")
	var row: Dictionary = live.poll(t0)
	check(row.motion == null and row.sound == null, "no motion sensor, no mic: the row has null channels, nothing invented")
	check(live.poll(t0 + 10).is_empty(), "a poll before 1/RATE_HZ is a no-op")
	var level: Array = [0.25]
	live.sound_provider = func() -> Variant: return level[0]
	live.motion_provider = func() -> Dictionary: return {"accel": Vector3(1, 9.8, 0), "gyro": Vector3(0, 0, 2)}
	check(live.sound_reading(t0).has("absent"), "a provider still waits for open_mic()")
	check(live.open_mic().ok == true and live.mic_open(), "open_mic() with a provider opens")
	var r2: Dictionary = live.poll(t0 + 100)
	var want: Array = [1.0, 9.8, 0.0, 0.0, 0.0, 2.0]
	var same: bool = r2.motion is Array and (r2.motion as Array).size() == 6
	for i in range(6):
		same = same and absf(float(r2.motion[i]) - float(want[i])) < 1e-5
	check(same and is_equal_approx(float(r2.sound), 0.25), "a due poll reads both channels")
	check(live.sound_reading(t0).source == "microphone", "the sound reading names the microphone")
	live.motion_provider = func() -> Dictionary: return {}
	check(live.poll(t0 + 200).motion == null, "a motion provider with nothing to say leaves the channel null")
	check(live.rows_between(t0 + 50, t0 + 250).size() == 2, "rows_between returns the rows in range")
	live.free()
	_live_body()


## The real capture path (the engine's mic on a muted bus), fed frames by
## hand: a level is a reading only while frames keep coming, and a batch of
## exact zeros is the platform delivering silence, not a measured 0.
func _live_mic() -> void:
	var live = LiveScript.new()
	root.add_child(live)
	await process_frame
	var opened: Dictionary = live.open_mic()
	check(opened.ok, "open_mic opens the engine's capture (%s)" % opened.reason)
	var t: int = 7_000_000
	var loud: PackedVector2Array = PackedVector2Array()
	for i in range(256):
		loud.append(Vector2(0.1 * sin(i * 0.3), 0.1 * sin(i * 0.3)))
	live.ingest_frames(loud, t)
	var r: Dictionary = live.sound_reading(t + 100)
	check(r.has("value") and float(r.value) > 0.5, "fresh frames: a level (%s)" % str(r))
	r = live.sound_reading(t + 1500)
	check(r.has("absent") and String(r.absent).begins_with("no audio frames"),
		"frames stopped 1.5 s ago: absent, never the old level (%s)" % str(r))
	var zeros: PackedVector2Array = PackedVector2Array()
	zeros.resize(256)
	live.ingest_frames(zeros, t + 2000)
	r = live.sound_reading(t + 2000)
	check(r.has("absent") and String(r.absent).contains("zero frames"), "exact zero frames: absent, not a measured 0 (%s)" % str(r))
	var row: Dictionary = live.poll(t + 2000)
	check(row.sound == null, "and the row's sound channel is null")
	live.close_mic()
	root.remove_child(live)
	live.free()


## Line 3 from a second of 16 Hz rows: a walk reads moving, a phone at rest
## still, too few rows absent.
func _live_body() -> void:
	var live = LiveScript.new()
	var t: Array = [6_000_000]
	var walking: Array = [true]
	live.motion_provider = func() -> Dictionary:
		if not walking[0]:
			return {"accel": Vector3(0.02, 9.79, 0.03), "gyro": Vector3(0.01, 0.0, 0.01)}
		var ph: float = float(t[0] % 500) / 500.0 * TAU
		return {"accel": Vector3(1.5 * sin(ph), 9.8 + 2.5 * sin(2.0 * ph), 0.8 * cos(ph)), "gyro": Vector3(0.6 * cos(ph), 0.3, 0.2)}
	live.poll(t[0])
	check(live.body_reading(t[0]).has("absent"), "one row is not a second of motion: absent")
	for i in range(20):
		t[0] += 63
		live.poll(t[0])
	var w: Dictionary = live.body_reading(t[0])
	check(w.has("value") and float(w.value) >= SensesScript.LINE_THETA and w.source == "accelerometer+gyroscope",
		"a second of walking rows reads moving (%.2f)" % float(w.get("value", -1)))
	walking[0] = false
	for i in range(20):
		t[0] += 63
		live.poll(t[0])
	var r: Dictionary = live.body_reading(t[0])
	check(r.has("value") and float(r.value) < 0.1, "a second at rest reads still (%.3f)" % float(r.get("value", -1)))
	check(live.body_reading(t[0] + 5000).has("absent"), "no rows in the last second: absent")
	live.free()


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true
