extends SceneTree
## THE ONE CLOCK: injectable, named base, every value with its frame
## (B1; AC-SIXG2, AC-SIXG6).
##   - the clock names its base (engine_ticks); a fake clock's ticks, wall and
##     local zone are the test's, and they advance together;
##   - the local frames: local time and local day come from the wall PLUS the
##     zone (a day changes at local midnight, not at UTC midnight); on the
##     system clock they agree with the engine's own local time;
##   - Clock.use installs the one clock: the older static names (now_ms,
##     seconds, day_index ...) read it;
##   - the ring is handed the clock, installs it before it builds anything,
##     and every tick's frame carries its local time and local day off it.

const Ring = preload("res://scripts/integration/ring.gd")
const Isolate = preload("res://tests/integration/support/isolate.gd")
const RECEIPTS: String = "user://test_clock_frame_receipts.json"

## 2026-10-04 02:30:00 UTC, in unix ms.
const WALL_0230_UTC: int = 1_791_081_000_000

var failed: bool = false


func _initialize() -> void:
	_fake_clock()
	_local_frames()
	_system_clock()
	_installed()
	_ring()
	Clock.use(null)
	quit(1 if failed else 0)


func _fake_clock() -> void:
	var c: Clock = Clock.fake(5_000, WALL_0230_UTC, 0)
	check(c.base() == "engine_ticks" and Clock.BASE == "engine_ticks", "the clock names its base: engine_ticks")
	check(c.is_fake() and c.source() == "fake_clock", "a fake clock says it is one")
	check(c.ticks_ms() == 5_000 and c.ticks_us() == 5_000_000 and c.ticks_ns() == 5_000_000_000,
		"ticks in ms, us and ns are one instant on the base")
	check(c.wall_ms() == WALL_0230_UTC and c.wall_s() == WALL_0230_UTC / 1000, "the wall is the test's")
	check(c.advance_ms(1_500) and c.ticks_ms() == 6_500 and c.wall_ms() == WALL_0230_UTC + 1_500,
		"advance moves ticks and wall together")
	check(c.advance_us(250) and c.ticks_us() == 6_500_250 and c.wall_ms() == WALL_0230_UTC + 1_500,
		"sub-millisecond advances are kept, not rounded away")
	check(c.set_wall_ms(WALL_0230_UTC) and c.ticks_ms() == 6_500 and c.wall_ms() == WALL_0230_UTC,
		"setting the wall (the phone's date changed) leaves the base alone")
	check(not c.advance_ms(-1), "a clock does not run backwards")
	var sys: Clock = Clock.new()
	check(not sys.is_fake() and sys.source() == "system_clock" and not sys.advance_ms(10) and not sys.set_wall_ms(0),
		"the system clock cannot be moved by a caller")


func _local_frames() -> void:
	# 02:30 UTC is 23:30 the day before at UTC-3, 02:30 at UTC, 08:00 at UTC+5:30.
	var west: Clock = Clock.fake(0, WALL_0230_UTC, -180)
	var utc: Clock = Clock.fake(0, WALL_0230_UTC, 0)
	var east: Clock = Clock.fake(0, WALL_0230_UTC, 330)
	check(west.local_date() == "2026-10-03" and utc.local_date() == "2026-10-04" and east.local_date() == "2026-10-04",
		"the local day comes from the zone: 2026-10-03 at UTC-3, 2026-10-04 at UTC and UTC+5:30")
	check(west.local_day_index() == utc.local_day_index() - 1, "the local day index follows the local date")
	var t: Dictionary = west.local_time(1234)
	check(t.frame == "local_time" and t.base == "engine_ticks" and t.t_ms == 1234 and t.source == "fake_clock"
		and int(t.hour) == 23 and int(t.minute) == 30 and int(t.second) == 0 and int(t.zone_minutes) == -180,
		"the local-time frame names itself, its base and its zone (%s)" % str(t))
	check(is_equal_approx(float(east.local_hour_f()), 8.0), "local hour at UTC+5:30 is 08:00")
	var d: Dictionary = west.local_day()
	check(d.frame == "local_day" and d.date == "2026-10-03" and int(d.day) == west.local_day_index()
		and int(d.zone_minutes) == -180, "the local-day frame names itself, its date and its zone")
	# The day turns at LOCAL midnight: 30 minutes on at UTC-3 is the next day.
	west.advance_ms(30 * 60_000)
	check(west.local_date() == "2026-10-04" and west.local_time().hour == 0, "the day turns at local midnight")
	check(west.local_date_of(WALL_0230_UTC) == "2026-10-03", "a kept wall stamp's local date is read in the zone")
	var dd: Dictionary = east.local_date_dict()
	check(int(dd.year) == 2026 and int(dd.month) == 10 and int(dd.day) == 4, "the local date as a dict")


func _system_clock() -> void:
	var c: Clock = Clock.new()
	var mine: int = c.local_seconds_of_day()
	var eng: Dictionary = Time.get_time_dict_from_system()
	var theirs: int = int(eng.hour) * 3600 + int(eng.minute) * 60 + int(eng.second)
	var diff: int = absi(mine - theirs)
	check(diff <= 2 or diff >= 86_398, "on the system clock the local time is the engine's local time (%d s vs %d s)" % [mine, theirs])
	var date: Dictionary = Time.get_date_dict_from_system()
	var dd: Dictionary = c.local_date_dict()
	check(diff > 2 or (int(dd.year) == int(date.year) and int(dd.month) == int(date.month) and int(dd.day) == int(date.day)),
		"on the system clock the local date is the engine's local date")
	var a: int = c.ticks_us()
	var b: int = Time.get_ticks_usec()
	check(b >= a and b - a < 1_000_000, "on the system clock the base is the engine's ticks")


func _installed() -> void:
	var c: Clock = Clock.fake(42_000, WALL_0230_UTC, -180)
	Clock.use(c)
	check(Clock.the() == c, "Clock.use installs the one clock")
	check(Clock.now_ms() == 42_000 and Clock.now_us() == 42_000_000 and Clock.now_ns() == 42_000_000_000
		and is_equal_approx(Clock.seconds(), 42.0), "the static readers read the installed clock")
	check(Clock.wall_now_ms() == WALL_0230_UTC and Clock.wall_now_s() == WALL_0230_UTC / 1000, "the wall readers too")
	check(Clock.day_index(Callable()) == c.local_day_index() and Clock.day_seconds(Callable()) == 23 * 3600 + 30 * 60,
		"day_index and day_seconds are the LOCAL day (UTC-3: 23:30 on the 3rd)")
	check(Clock.ms_or_ticks(-1) == 42_000 and Clock.ms_or_ticks(7) == 7, "ms_or_ticks falls back to the installed clock")
	Clock.use(null)
	check(Clock.the() != c and not Clock.the().is_fake(), "Clock.use(null) puts the system clock back")


func _ring() -> void:
	var iso: Array = Isolate.paths("cf")
	var c: Clock = Clock.fake(90_000, WALL_0230_UTC, -180)
	var ring = Ring.new(RECEIPTS, c)
	ring.has_motion_sensors = false
	ring.actions.live.has_motion_sensors = false
	check(ring.clock == c and Clock.the() == c, "the ring is handed the clock and installs it")
	check(ring.clock_ms() == 90_000, "the app ticks on the ring's clock")
	c.advance_ms(1000)
	var out: Dictionary = ring.tick(ring.clock_ms())
	var f: Dictionary = out.frame
	check(int(f.time.t_ms) == 91_000 and f.time.frame == "local_time" and f.time.base == "engine_ticks"
		and f.time.source == "fake_clock" and int(f.time.zone_minutes) == -180
		and is_equal_approx(float(f.time.local_hour), 23.5),
		"the tick's time frame is the ring's clock: t_ms on the base, local hour 23.5 at UTC-3 (%s)" % str(f.time))
	check(f.has("day") and f.day.frame == "local_day" and f.day.date == "2026-10-03",
		"the tick's frame carries the local day (%s)" % str(f.get("day")))
	c.advance_ms(30 * 60_000)
	out = ring.tick(ring.clock_ms())
	check(out.frame.day.date == "2026-10-04", "and it turns at local midnight on the ring's clock")
	ring.close()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(RECEIPTS))
	Isolate.clean(iso)


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true
