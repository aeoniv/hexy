extends SceneTree
## OWN TEST (lane W-b): THE HOUR, THE DAY, TOMORROW, THE CAST, THE BIRTH AND
## THE DIALS' FIGURES reach the tick (scripts/integration/tick_time.gd), on a
## clock handed in: five days of hourly ticks on a fake clock, not a real day.
##   - hour: HourFigure of the clock's local time, always present;
##   - the history: one row an hour (a second tick in the hour adds none; a
##     tick with no levels records nothing);
##   - periods: the present period, each lived period's figure from the
##     history (the period's latest hour), null ahead; the day turns at 23:00;
##   - forecast: absent with too little history; then tomorrow's twelve
##     periods, at most ONE forecast computed per tick, each the figure the
##     history repeats, with its open count and its lean; forecast_score
##     absent until a forecast was scored, then lines right out of six;
##   - cast: refused with no figure, no motion noise or flat noise; made from
##     the motion rows' noise, kept, and back after a restart;
##   - birth: refused with no date, a place name, a month out of range; kept on
##     the phone, the known birth of B17's tests (1988-07-04 14:30 at UTC-3:
##     Sun 39.4, design Sun 21.6, profile 4/6), back after a restart;
##   - dial_figures: me (the birth), the world (the hour), Hexy (X) and the
##     three distances, a distance absent when one of its figures is;
##   - through the ring: the keys on its tick, birth_set and cast as acts.

const Ring = preload("res://scripts/integration/ring.gd")
const TickTimeScript = preload("res://scripts/integration/tick_time.gd")
const HourFigureScript = preload("res://scripts/logic/q6/hour_figure.gd")
const CastScript = preload("res://scripts/logic/q6/cast.gd")
const SafeWriteScript = preload("res://scripts/logic/journal/safe_write.gd")
const FlyConnectomeScript = preload("res://scripts/logic/brain/fly_connectome.gd")
const Isolate = preload("res://tests/integration/support/isolate.gd")
const RECEIPTS: String = "user://t_wt_receipts.json"
const HISTORY: String = "user://t_wt_lines.json"
const BIRTH: String = "user://t_wt_birth.json"
const RING_HISTORY: String = RECEIPTS + ".lines_history.json"
const RING_BIRTH: String = RECEIPTS + ".birth.json"

## Time-zone rules are available without arming a location sensor or granting it.
class RulesPlace extends RefCounted:
	var asked: Array = []
	func present() -> bool:
		return true
	func tz_offset_s(tz: String, y: int, mo: int, d: int, h: int, mi: int) -> int:
		asked = [tz, y, mo, d, h, mi]
		return 3600

## A local midnight (day 20500, UTC, zone 0).
const DAY0: int = 20_500
const HOUR_MS: int = 3_600_000

var failed: bool = false
var _iso: Array = []


## The live senses' rows, standing in for scripts/logic/senses/live.gd.
class FakeLive extends RefCounted:
	var rows: Array = []

	func rows_between(_from_ms: int, _to_ms: int) -> Array:
		return rows


func _initialize() -> void:
	FlyConnectomeScript.override_pack_dir = "res://packs/ffbrain-flywire-v2"
	_iso = Isolate.paths("wt")
	_iso.append_array([RECEIPTS, HISTORY, BIRTH, RING_HISTORY, RING_BIRTH])
	Isolate.clean(_iso)
	_iso = Isolate.paths("wt")
	_iso.append_array([RECEIPTS, HISTORY, BIRTH, RING_HISTORY, RING_BIRTH])
	_through_the_ring()
	TickTimeScript.history_path = HISTORY
	TickTimeScript.birth_path = BIRTH
	var clock: Clock = Clock.fake(0, DAY0 * 86_400_000 + 1_800_000, 0)  # 00:30
	_days(clock)
	_cast(clock)
	_birth(clock)
	TickTimeScript.history_path = "user://lines_history.json"
	TickTimeScript.birth_path = "user://birth.json"
	FlyConnectomeScript.override_pack_dir = ""
	Isolate.clean(_iso)
	quit(1 if failed else 0)


## Hexy's figure at a local hour: 24 different figures, the same every day.
static func _fig(hour: int) -> int:
	return (hour * 37 + 5) % 64


static func _levels(hour: int) -> Array:
	var out: Array = []
	for i in range(6):
		out.append(0.8 if ((_fig(hour) >> i) & 1) == 1 else 0.2)
	return out


static func _pop(f: int) -> int:
	var n: int = 0
	for i in range(6):
		n += (f >> i) & 1
	return n


func _days(clock: Clock) -> void:
	var tt = TickTimeScript.new(clock)
	var none: Array = [null, null, null, null, null, null]

	# -- absent: a fresh install at 00:30 ------------------------------------------------
	var out: Dictionary = tt.tick(none, null)
	check(out.hour is Dictionary and int(out.hour.double_hour) == 0 and int(out.hour.bits) == HourFigureScript.bits_of_double_hour(0)
		and out.hour.frame == "local", "hour: present from the clock alone (%s)" % str(out.hour))
	check(tt.history.mine().is_empty(), "a tick with no levels records nothing: the hour stays a hole")
	check(out.periods.present == 0 and out.periods.day == DAY0 and out.periods.lived.size() == 12
		and out.periods.lived[0].figure == null and out.periods.lived[0].lines == none,
		"periods: the present one lived with no row reads its six lines absent (%s)" % str(out.periods.lived[0]))
	var ahead_null: bool = true
	for k in range(1, 12):
		ahead_null = ahead_null and out.periods.lived[k] == null
	check(ahead_null, "periods not yet lived: absent")
	check(out.forecast == null and out.forecast_score == null and out.cast == null and out.birth == null,
		"forecast, forecast_score, cast, birth: absent")
	check(out.dial_figures.me == null and out.dial_figures.world == out.hour.bits and out.dial_figures.hexy == null
		and out.dial_figures.dials.human.distance == null and out.dial_figures.dials.world.distance == null
		and out.dial_figures.dials.hexy.distance == null and not bool(out.dial_figures.checks.applies),
		"dial_figures: the world only; every distance absent (%s)" % str(out.dial_figures))

	# -- five days of hourly ticks ----------------------------------------------------
	var most: int = 0
	var seen_forecast_at: int = -1
	var seen_score_at: int = -1
	for i in range(5 * 24):
		var hour: int = clock.local_seconds_of_day() / 3600
		var before: int = tt.computed
		out = tt.tick(_levels(hour), _fig(hour))
		most = maxi(most, tt.computed - before)
		# Today takes the first computation; the next tick can work on tomorrow.
		before = tt.computed
		out = tt.tick(_levels(hour), _fig(hour))
		most = maxi(most, tt.computed - before)
		if i == 0:
			check(tt.history.mine().size() == 1, "the first tick with levels: one row")
			clock.advance_ms(60_000)
			tt.tick(_levels(hour), _fig(hour))
			check(tt.history.mine().size() == 1, "a second tick in the same hour: still one row")
		if i == 2:
			check(out.forecast == null, "two hours of history: no forecast yet")
		if out.forecast != null and seen_forecast_at < 0:
			seen_forecast_at = i
		if out.forecast_score != null and seen_score_at < 0:
			seen_score_at = i
		if i == 3 * 24 + 13:
			_check_periods(out, DAY0 + 3, 7)
		if i == 2 * 24 + 23:
			check(out.periods.present == 0 and out.periods.day == DAY0 + 3 and out.periods.lived[0].figure == _fig(23),
				"at 23:30 the periods' day has turned: period 0 holds the 23rd hour (%s)" % str(out.periods.lived[0]))
		clock.advance_ms(HOUR_MS - (60_000 if i == 0 else 0))
	check(tt.history.mine().size() == 5 * 24, "five days: one row an hour (%d)" % tt.history.mine().size())
	check(most <= 1, "at most one forecast computed per tick (%d)" % most)
	check(seen_forecast_at > 2, "a forecast once the history is long enough (from tick %d)" % seen_forecast_at)
	check(seen_score_at > seen_forecast_at, "a score once a forecast's hour has come (from tick %d)" % seen_score_at)

	# -- a new day at 00:30: a full round of tomorrow's twelve, one a tick ---------------
	var pend: Array = []
	for j in range(13):
		out = tt.tick(_levels(0), _fig(0))
		pend.append(int(out.forecast.pending) if out.forecast != null else -1)
		clock.advance_ms(60_000)
	check(pend[0] == 12 and pend[1] == 11 and pend[12] == 0, "today first, then tomorrow counts down one period a tick (%s)" % str(pend))
	var fc: Dictionary = out.forecast
	check(fc.day == DAY0 + 6 and fc.periods.size() == 12, "tomorrow's twelve periods")
	var right: bool = true
	for k in range(12):
		var p: Variant = fc.periods[k]
		var want: int = _fig(2 * k)
		if p == null or int(p.figure) != want or int(p.open) != _pop(want) or int(p["for"]) != (DAY0 + 6) * 24 + 2 * k:
			right = false
			print("  period %d: %s, want %d" % [k, str(p), want])
			continue
		var lean: Variant = signi(_pop(want) - _pop(_fig(2 * k - 2))) if k > 0 else null
		if p.lean != lean:
			right = false
			print("  period %d lean %s, want %s" % [k, str(p.lean), str(lean)])
	check(right, "each period: the figure the days repeat at its later hour, its open lines, its lean against the one before")
	check(fc.periods[0].lean == null, "period 0 leans against today's period 11, not lived yet: absent")
	check(out.forecast_score != null and int(out.forecast_score.n) > 0 and float(out.forecast_score.lines_right) == 6.0
		and int(out.forecast_score.of) == 6, "forecast_score: every scored forecast had six lines right (%s)" % str(out.forecast_score))


## At 13:30 of `day`: periods 0..7 lived (7 the present, its 13th hour), the rest ahead.
func _check_periods(out: Dictionary, day: int, present: int) -> void:
	check(out.periods.present == present and out.periods.day == day, "13:30: the present period is %d" % present)
	var ok: bool = true
	for k in range(12):
		var e: Variant = out.periods.lived[k]
		if k > present:
			ok = ok and e == null
		elif k == present:
			ok = ok and e != null and e.figure == _fig(13)
		else:
			ok = ok and e != null and e.figure == _fig(2 * k)
			for i in range(6):
				ok = ok and e != null and e.lines[i] == (((_fig(2 * k) >> i) & 1) == 1)
	check(ok, "each lived period: the figure and lines of its latest hour; the present one so far; the rest ahead")


func _cast(clock: Clock) -> void:
	var tt = TickTimeScript.new(clock)
	var live := FakeLive.new()
	check(not tt.cast_tapped(null, live, 0).ok, "cast with no figure now: refused")
	var r: Dictionary = tt.cast_tapped(5, live, 0)
	check(not r.ok and String(r.reason).contains("no motion noise"), "cast with no motion row: refused (%s)" % r.reason)
	live.rows = [{"t_ms": 0, "motion": [1.0, 1.0, 1.0, 1.0, 1.0, 1.0]}]
	r = tt.cast_tapped(5, live, 0)
	check(not r.ok and String(r.reason).contains("flat"), "flat noise: no cast (%s)" % r.reason)
	live.rows = [{"t_ms": 0, "motion": [0.113, 9.791, 0.237, 0.0131, 0.0217, 0.0343]}]
	r = tt.cast_tapped(5, live, 0)
	var c: Dictionary = r.get("cast", {})
	check(r.ok and r.kept and int(c.from) == 5 and c.method == "cast" and int(c.figure) == CastScript.transform(5, int(c.moving))
		and (c.coins as Array).size() == 18, "a cast from the motion noise, kept (%s)" % str(c))
	var out: Dictionary = tt.tick(_levels(0), _fig(0))
	check(out.cast == c, "the tick carries the last cast")
	var again = TickTimeScript.new(clock)
	var back: Variant = again.tick(_levels(0), _fig(0)).cast
	check(back is Dictionary and back.figure is int and int(back.figure) == int(c.figure) and int(back.moving) == int(c.moving)
		and int(back.made) == int(c.made), "after a restart the last cast is back, whole numbers again (%s)" % str(back))


func _birth(clock: Clock) -> void:
	var tt = TickTimeScript.new(clock)
	check(not tt.birth_set({}).ok, "birth with no date: refused")
	var r: Dictionary = tt.birth_set({"by": "chat", "date": "1988-07-04", "hour": "14:30", "place": "Sao Paulo"})
	check(not r.ok and String(r.reason).contains("UTC offset"), "a place name: refused, no list of places (%s)" % r.reason)
	r = tt.birth_set({"by": "chat", "date": "1988-13-04", "hour": "14:30", "place": "-03:00"})
	check(not r.ok and String(r.reason).contains("month"), "a month out of range: refused (%s)" % r.reason)
	check(tt.tick(_levels(0), _fig(0)).birth == null and not FileAccess.file_exists(BIRTH), "nothing kept by a refusal")
	r = tt.birth_set({"by": "chat", "date": "1988-07-04", "hour": "14:30", "place": "-03:00"})
	var b: Dictionary = r.get("birth", {})
	check(r.ok and int(b.king_wen) == 39 and int(b.line) == 4 and b.design != null and int(b.design.king_wen) == 21
		and int(b.design.line) == 6 and b.profile == "4/6", "the known birth: Sun 39.4, design Sun 21.6, profile 4/6 (%s)" % str(b))
	check(b.given == {"date": "1988-07-04", "time": "14:30", "utc_offset_minutes": -180}, "what was given, as given")
	check(int(b.design.unix) < 584_040_600 and float(b.design.days_before) > 85.0 and float(b.design.days_before) < 95.0,
		"the design moment: some 88 degrees of the Sun before birth (%s)" % str(b.design))
	var kept: Dictionary = SafeWriteScript.read_json(BIRTH)
	check(bool(kept.ok) and (kept.value as Dictionary).keys().size() == 4 and String(kept.value.get("by", "")) == "chat" and kept.value.given.date == "1988-07-04",
		"kept on the phone: only what was given (%s)" % str(kept.get("value")))
	var out: Dictionary = tt.tick(_levels(0), 63)
	var me: int = int(b.figure)
	var hour: int = int(out.hour.bits)
	var df: Dictionary = out.dial_figures
	check(df.me == me and df.world == hour and df.hexy == 63, "dial_figures: me the birth, the world the hour, Hexy X")
	check(df.dials.human.distance == _pop(me ^ 63) and df.dials.world.distance == _pop(hour ^ me)
		and df.dials.hexy.distance == _pop(63 ^ hour) and bool(df.checks.applies) and not bool(df.checks.failed),
		"three distances: (me, Hexy), (world, me), (Hexy, world); the checks hold (%s)" % str(df.dials))
	df = tt.tick(_levels(0), null).dial_figures
	check(df.dials.human.distance == null and df.dials.hexy.distance == null and df.dials.world.distance == _pop(hour ^ me),
		"Hexy absent: its two distances absent, the world's present")
	var again = TickTimeScript.new(clock)
	check(again.tick(_levels(0), null).birth == b, "after a restart the birth is back from the phone")
	check(TickTimeScript.offset_of("UTC+5:30") == 330 and TickTimeScript.offset_of("-0300") == -180
		and TickTimeScript.offset_of("Z") == 0 and TickTimeScript.offset_of(-180) == -180
		and TickTimeScript.offset_of("Lisbon") == null, "offsets: +5:30, -0300, Z, minutes; a name is none")


func _through_the_ring() -> void:
	var ring = Ring.new(RECEIPTS, Clock.fake(90_000_000, DAY0 * 86_400_000 + 10 * HOUR_MS, 0))
	ring.config.autosave = false
	var out: Dictionary = ring.tick(90_000_000)
	for key in ["hour", "periods", "forecast", "forecast_score", "cast", "birth", "dial_figures", "addons", "download", "sound_skill"]:
		check(out.has(key), "the ring's tick carries %s" % key)
	check(int(out.hour.double_hour) == 5 and out.periods.present == 5, "10:00 on the ring's clock: period 5")
	var r: Dictionary = ring.act("birth_set", {"by": "chat", "date": "1988-07-04", "hour": "14:30", "place": "-03:00"})
	check(r.ok and ring.tick(90_001_000).birth != null, "birth_set through the seam: kept, on the tick")
	var original_place: Object = ring.actions.place
	var rules := RulesPlace.new()
	ring.actions.place = rules
	var city: Dictionary = ring.act("birth_set", {"by": "chat", "date": "1990-07-01", "hour": "14:30", "tz": "Europe/Lisbon", "city": "Porto, Portugal"})
	ring.actions.place = original_place
	check(bool(city.ok) and int(city.offset_s) == 3600 and rules.asked == ["Europe/Lisbon", 1990, 7, 1, 14, 30],
		"city birth through the action seam asks the rules for that date and hour")
	r = ring.act("cast")
	check(not r.ok, "cast through the seam on a desktop: no motion noise, refused (%s)" % r.reason)
	ring.close()


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true
