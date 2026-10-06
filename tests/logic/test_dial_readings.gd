extends SceneTree
## THE DIAL READINGS (dl1, scripts/logic/dials/readings.gd), pure:
##   nothing   an empty tick holds none of the 18: all null, no default
##   full      every key filled: each arc its fraction (steps over the usual
##             day, cadence over 120, 1 - sound, sleep, 1 - body level, lux
##             over 1000; the hour's lit lines, peers over 6, battery,
##             charging, the room clock; arousal, reward, calm, the mean
##             level, growth over 5, company), clamped to 0..1
##   absence   a usual day of 0, a mesh off (peers null), a level null: absent
##   live      the reading that changed most in the last minute; nothing
##             moving: the lowest; samples older than a minute dropped
##   words     the chat line of a reading, and of an absent one

const R = preload("res://scripts/logic/dials/readings.gd")

var failed: bool = false


func _initialize() -> void:
	_nothing()
	_full()
	_absence()
	_live()
	_words()
	_rk1()
	quit(1 if failed else 0)


func _full_tick() -> Dictionary:
	return {"steps": {"today": 3000, "usual": 6000, "cadence": 60.0},
		"human_signals": [null, {"value": 0.25, "source": "sound", "at_ms": 0}, null, null, null, null],
		"sleep": 0.8, "frame": {"body": {"level": 0.1}}, "lux": 2500.0,
		"hour": {"bits": 7}, "peers": [{}, {}, {}], "battery_pct": 40, "charging": true, "room_time": {"ready": false},
		"levels": [0.2, 0.3, 0.6, 0.9, 0.4, 0.0], "growth": {"phase": 2}}


func _nothing() -> void:
	var f: Array = R.flat(R.of_tick({}))
	check(f.size() == 18 and f.all(func(v): return v == null), "nothing: the 18 readings are all absent")


func _full() -> void:
	var f: Array = R.flat(R.of_tick(_full_tick()))
	var want: Array = [0.5, 0.5, 0.75, 0.8, 0.9, 1.0,
		0.5, 1.0, 0.5, 0.4, 1.0, 0.0,
		0.6, 0.2, 0.9, null, 0.4, 0.0]
	var ok: bool = f.size() == 18
	for i in range(18):
		ok = ok and ((f[i] == null and want[i] == null) or (f[i] != null and want[i] != null and absf(float(f[i]) - float(want[i])) < 0.0001))
	check(ok, "full: each arc is its reading's fraction %s" % str(f))


func _absence() -> void:
	var t: Dictionary = _full_tick()
	t["steps"] = {"today": 3000, "usual": 0, "cadence": null}
	t["peers"] = null
	t["room_time"] = null
	t["levels"] = [null, 0.3, 0.6, 0.9, 0.4, 0.0]
	t.erase("charging")
	var f: Array = R.flat(R.of_tick(t))
	check(f[0] == null and f[1] == null and f[8] == null and f[10] == null and f[11] == null and f[13] == null,
		"absence: no usual day, no cadence, mesh off, no charging key, a null level: absent %s" % str(f))
	check(f[15] == null and R.flat(R.of_tick({"energy": 0.7}))[15] == 0.7, "absence: no energy key on the tick, the energy arc absent (no mean made up); an energy key is read")


func _live() -> void:
	var t: Dictionary = _full_tick()
	var h: Array = R.note([], R.flat(R.of_tick(t)), 0)
	check(R.live_arc(h, 2) == 5 and R.live_arc(h, 0) == 0, "live: nothing moving, the needle rests at the lowest reading")
	t["levels"] = [0.2, 0.3, 0.6, 0.3, 0.45, 0.0]
	h = R.note(h, R.flat(R.of_tick(t)), 30_000)
	check(R.live_arc(h, 2) == 2, "live: calm fell 0.6, the most in the minute: the needle on calm")
	t["levels"] = [0.2, 0.3, 0.6, 0.3, 0.45, 0.0]
	h = R.note(h, R.flat(R.of_tick(t)), 70_000)
	check(h.size() == 2 and R.live_arc(h, 2) == 5, "live: after a minute the change is old, the lowest again")
	check(R.live_arc(R.note([], R.flat(R.of_tick({})), 0), 1) == null, "live: an absent dial has no live arc")


func _words() -> void:
	var r: Array = R.of_tick(_full_tick())
	check(R.words(r, 0, 1) == "cadence 60 steps a minute" and R.words(r, 1, 2) == "3 Hexys near"
		and R.words(r, 2, 4) == "growth phase 2 of 5" and R.words(r, 2, 2) == "calm 90 percent",
		"words: a reading in words")
	check(R.words(R.of_tick({}), 0, 3) == "sleep: — (not on the phone)", "words: an absent reading says so")


## (rk1) A tick as the ring now sends it (steps today and usual, lux, battery,
## charging; sleep left out): those arcs light, sleep stays absent.
func _rk1() -> void:
	var t: Dictionary = {"steps": {"cadence": null, "last": null, "today": 1500, "usual": 6000.0},
		"lux": 250.0, "battery_pct": 50.0, "charging": false}
	var f: Array = R.flat(R.of_tick(t))
	check(absf(float(f[0]) - 0.25) < 0.0001 and absf(float(f[5]) - 0.25) < 0.0001 and absf(float(f[7]) - 0.25) < 0.0001
		and absf(float(f[9]) - 0.5) < 0.0001 and f[10] == 0.0 and f[3] == null,
		"rk1: steps today, light, battery and charging light their arcs; sleep absent %s" % str(f))
	t["steps"]["usual"] = null
	t["lux"] = null
	t["battery_pct"] = null
	t["charging"] = null
	f = R.flat(R.of_tick(t))
	check(f[0] == null and f[5] == null and f[7] == null and f[9] == null and f[10] == null,
		"rk1: under 3 days, no light sensor, off Android: those arcs absent")


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true
