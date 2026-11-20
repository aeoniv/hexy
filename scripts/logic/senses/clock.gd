class_name Clock
extends RefCounted

## THE ONE CLOCK (B1, law "grid"; AC-SIXG2, AC-P5a, AC-P5h, AC-SIXG6).
##
## This file is the ONLY place in the app that reads system time
## (tests/test_one_clock.gd scans scripts/, ui/, addons/ and scenes/ and fails
## on any other call). Every part reads time from the clock in use, and the
## ring hands that clock to every part: Ring builds one Clock and installs it
## with [method use] before it builds anything else, then steps on it.
##
## ITS BASE IS NAMED: "engine_ticks" -- the engine's own monotonic ticks since
## the app started (Time.get_ticks_*). Every number this clock gives on its
## base is on that base and nothing else; a stamp from a plugin on another
## base (a boot clock, a camera's first frame, an audio window) is pinned to
## it once, by a gap measured once ([method pin]), and a stamp that cannot be
## true is refused aloud ([method to_base_ns]).
##
## INJECTABLE. [method fake] builds a clock whose ticks, wall time and local
## zone a test drives ([method advance_ms], [method set_wall_ms],
## [method set_zone_minutes]); [method use] installs it as the one clock.
##
## EVERY VALUE CARRIES ITS FRAME (law "gauge"): [method local_time] and
## [method local_day] answer dictionaries that name their frame
## ("local_time", "local_day"), the base, the zone and the source. The local
## day and hour come from the wall time PLUS the zone, here and nowhere else;
## no part computes a UTC date.
##
## THE UNITS STAY APART ON PURPOSE (kept from the M1b port): ns, us, ms and s
## are not interchangeable, so each reader says its unit in its name.
##
## The static helpers at the bottom (now_ms, now_ns, seconds, ns, ms, ...) are
## the older call sites' names; each reads [method the].

## Said aloud when a plugin stamp is refused: why, in words.
signal refused(why: String)

## The name of this clock's base.
const BASE := "engine_ticks"

## HOW FAR A PINNED STAMP MAY SIT IN THE PAST, in milliseconds, before it is not
## on this base at all (ported from ix64-hexy scripts/voice/chirp_sense.gd,
## BASE_SLACK_MS, git c3abd97): one window long in the past plus a stalled
## frame's slack, four orders of magnitude under the 151,974,710 ms the field's
## two bases were apart.
const BASE_SLACK_MS := 5000

## HOW FAR A PINNED STAMP MAY SIT IN THE FUTURE: none, beyond what the pin's
## own reads leave open. The plugin's clock and the engine's ticks cannot be
## read at the same instant: the pin measures how long its two reads took
## (the engine's ticks before the plugin read, and again at the pin) and that
## span is how far the measured gap may be short, so how far a true stamp may
## seem to lie ahead. READ_FLOOR_US is the floor under that measured span: the
## engine reads microseconds and plugins often stamp whole milliseconds, so a
## true stamp can read up to 1 ms ahead even when the reads took no time.
## Anything further ahead is not a moment that has happened: it is refused.
const READ_FLOOR_US := 1000

## The clock in use. Built on first read (the system clock) unless the ring or
## a test installed one with [method use].
static var _the: Clock = null

var _fake: bool = false
var _fake_ticks_us: int = 0
var _fake_wall_us: int = 0
var _fake_zone_min: int = 0

## base name -> {gap_ns, pinned_at_ns, since_boot, read_ns}
var _pins: Dictionary = {}
## Every stamp refused, in words, oldest first (kept to the last 32).
var _refusals: Array = []


# -- the one clock ------------------------------------------------------------

## The clock in use: the one the ring installed, else the system clock.
static func the() -> Clock:
	if _the == null:
		_the = Clock.new()
	return _the


## Install `clock` as the one clock (the ring at build, a test with a fake).
## null puts the system clock back.
static func use(clock: Clock) -> void:
	_the = clock


## A clock a test drives: ticks start at `ticks_ms` on the engine base, the
## wall reads `wall_ms` (unix ms, UTC) at that instant, the local zone is
## `zone_minutes` east of UTC. Both advance together under [method advance_ms].
static func fake(ticks_ms: int = 0, wall_ms: int = 1_790_000_000_000, zone_minutes: int = 0) -> Clock:
	var c := Clock.new()
	c._fake = true
	c._fake_ticks_us = ticks_ms * 1000
	c._fake_wall_us = wall_ms * 1000
	c._fake_zone_min = zone_minutes
	return c


func base() -> String:
	return BASE


func is_fake() -> bool:
	return _fake


## "fake_clock" or "system_clock": where this clock's numbers come from.
func source() -> String:
	return "fake_clock" if _fake else "system_clock"


## A fake clock moves forward `ms` (ticks and wall together). A system clock
## cannot be moved: refused, false.
func advance_ms(ms: int) -> bool:
	return advance_us(ms * 1000)


func advance_us(us: int) -> bool:
	if not _fake or us < 0:
		return false
	_fake_ticks_us += us
	_fake_wall_us += us
	return true


## A fake clock's wall jumps (the phone's date was set); its ticks do not.
func set_wall_ms(wall_ms: int) -> bool:
	if not _fake:
		return false
	_fake_wall_us = wall_ms * 1000
	return true


func set_zone_minutes(minutes: int) -> bool:
	if not _fake:
		return false
	_fake_zone_min = minutes
	return true


# -- on the base: engine ticks -------------------------------------------------

func ticks_us() -> int:
	return _fake_ticks_us if _fake else Time.get_ticks_usec()


func ticks_ms() -> int:
	return ticks_us() / 1000


func ticks_ns() -> int:
	return ticks_us() * 1000


func ticks_s() -> float:
	return float(ticks_us()) / 1_000_000.0


# -- the wall: unix time, UTC, for a stamp that is kept ------------------------

func wall_ms() -> int:
	return _fake_wall_us / 1000 if _fake else int(Time.get_unix_time_from_system() * 1000.0)


func wall_s() -> int:
	return int(floor(float(wall_ms()) / 1000.0))


## Minutes east of UTC of the local zone (daylight saving included).
func zone_minutes() -> int:
	return _fake_zone_min if _fake else int(Time.get_time_zone_from_system().get("bias", 0))


# -- the local frames ----------------------------------------------------------

## The local wall time in milliseconds since the local epoch (wall + zone).
func local_ms() -> int:
	return wall_ms() + zone_minutes() * 60_000


## The local day: days since 1970-01-01 in the local zone. Habits, coins and
## the hourly history count days on this.
func local_day_index() -> int:
	return int(floor(float(local_ms()) / 86_400_000.0))


## Seconds since local midnight.
func local_seconds_of_day() -> int:
	return int(posmod(int(floor(float(local_ms()) / 1000.0)), 86_400))


## The local hour, [0, 24), with minutes and seconds.
func local_hour_f() -> float:
	return float(local_seconds_of_day()) / 3600.0


## The local date of a kept wall stamp (unix ms), "YYYY-MM-DD", in this
## clock's zone now.
func local_date_of(stamp_wall_ms: int) -> String:
	var local_s: int = int(floor(float(stamp_wall_ms + zone_minutes() * 60_000) / 1000.0))
	return Time.get_date_string_from_unix_time(local_s)


## A kept receipt's unix seconds as "YYYY-MM-DD HH:MM:SS" in UTC: a receipt names the
## instant it was signed, not a zone.
static func utc_stamp_of(unix_s: int) -> String:
	return Time.get_datetime_string_from_unix_time(unix_s, true)


func local_date() -> String:
	return local_date_of(wall_ms())


## The local date now as {year, month, day, weekday}.
func local_date_dict() -> Dictionary:
	return Time.get_date_dict_from_unix_time(int(floor(float(local_ms()) / 1000.0)))


## THE TIME FRAME: what a value's "when" is, on this clock.
##   {frame: "local_time", base, t_ms (on the base), hour, minute, second,
##    hour_f, zone_minutes, source}
## `t_ms` is the caller's tick stamp when given (>= 0), else now on the base.
func local_time(t_ms: int = -1) -> Dictionary:
	var sod: int = local_seconds_of_day()
	return {
		"frame": "local_time", "base": BASE,
		"t_ms": t_ms if t_ms >= 0 else ticks_ms(),
		"hour": sod / 3600, "minute": (sod / 60) % 60, "second": sod % 60,
		"hour_f": float(sod) / 3600.0,
		"zone_minutes": zone_minutes(), "source": source(),
	}


## THE DAY FRAME: {frame: "local_day", day (local days since epoch), date
## ("YYYY-MM-DD"), zone_minutes, source}.
func local_day() -> Dictionary:
	return {
		"frame": "local_day", "day": local_day_index(), "date": local_date(),
		"zone_minutes": zone_minutes(), "source": source(),
	}


# -- plugin stamps: pinned once, refused aloud ---------------------------------

## PIN a plugin's base to this clock's, once, by the gap measured now.
## `plugin_now_ns` is the plugin's own clock read at this instant (e.g. a
## boot clock, System.nanoTime / elapsedRealtimeNanos). `since_boot`: the
## plugin counts from the phone's boot, so it can never read less than the
## engine's ticks (the engine started after the boot) -- such a reading is not
## that clock and the pin is refused aloud.
## A base already pinned keeps its first gap: the gap of two monotonic clocks
## is a constant, and measuring it again could only add jitter.
## `read_started_ns` is this clock's [method ticks_ns] read just BEFORE the
## plugin's clock was read (-1: not measured). The span from it to the pin is
## the pin's read tolerance: how far the gap may be short, so how far ahead a
## true stamp may seem ([method read_tolerance_ns]).
## {ok, gap_ns, why}
func pin(plugin_base: String, plugin_now_ns: int, since_boot: bool = true, read_started_ns: int = -1) -> Dictionary:
	if _pins.has(plugin_base):
		return {"ok": true, "gap_ns": int(_pins[plugin_base]["gap_ns"]), "why": "pinned once already"}
	return _pin_now(plugin_base, plugin_now_ns, since_boot, read_started_ns)


## PIN BY READING: `read` returns the plugin's clock now, in ns. The engine's
## ticks are read just before and at the pin, so the read tolerance is
## measured, not assumed.
func pin_read(plugin_base: String, read: Callable, since_boot: bool = true) -> Dictionary:
	if _pins.has(plugin_base):
		return {"ok": true, "gap_ns": int(_pins[plugin_base]["gap_ns"]), "why": "pinned once already"}
	var before: int = ticks_ns()
	return _pin_now(plugin_base, int(read.call()), since_boot, before)


## RE-PIN, said aloud. The gap of two monotonic clocks is a constant only while
## both run: a phone's elapsed-realtime clock keeps counting through deep sleep
## and the engine's ticks do not, so after a sleep the kept gap is short by the
## sleep. A session that reads the plugin's clock afresh and finds it AHEAD of
## the kept gap by more than the read tolerance measures the gap again, and
## says why. {ok, gap_ns, why}
func repin(plugin_base: String, plugin_now_ns: int, since_boot: bool, read_started_ns: int, why: String) -> Dictionary:
	var old: Variant = gap_ns(plugin_base)
	_pins.erase(plugin_base)
	var got: Dictionary = _pin_now(plugin_base, plugin_now_ns, since_boot, read_started_ns)
	if bool(got.get("ok", false)):
		print("clock: '%s' pinned again (%s): the gap was %s ms, it is %d ms"
			% [plugin_base, why, "none" if old == null else str(int(old) / 1_000_000), int(got.gap_ns) / 1_000_000])
	return got


func _pin_now(plugin_base: String, plugin_now_ns: int, since_boot: bool, read_started_ns: int) -> Dictionary:
	var now_ns: int = ticks_ns()
	if since_boot and plugin_now_ns < now_ns:
		return _refuse("the clock '%s' reads %d ms, less than the engine's %d ms since start: it is not a boot clock, so it is not pinned"
			% [plugin_base, plugin_now_ns / 1_000_000, now_ns / 1_000_000])
	var gap: int = plugin_now_ns - now_ns
	var read_ns: int = maxi(0, now_ns - read_started_ns) if read_started_ns >= 0 else 0
	_pins[plugin_base] = {"gap_ns": gap, "pinned_at_ns": now_ns, "since_boot": since_boot, "read_ns": read_ns}
	print("clock: '%s' pinned to %s, %d ms apart (reads took %d us)" % [plugin_base, BASE, gap / 1_000_000, read_ns / 1000])
	return {"ok": true, "gap_ns": gap, "why": "pinned"}


func pinned(plugin_base: String) -> bool:
	return _pins.has(plugin_base)


## The gap measured when `plugin_base` was pinned, ns; null when it was not.
func gap_ns(plugin_base: String) -> Variant:
	return int(_pins[plugin_base]["gap_ns"]) if _pins.has(plugin_base) else null


## HOW FAR AHEAD a true stamp on `plugin_base` may seem, ns: the measured span
## of the pin's reads plus READ_FLOOR_US. null when the base was never pinned.
func read_tolerance_ns(plugin_base: String) -> Variant:
	if not _pins.has(plugin_base):
		return null
	return int(_pins[plugin_base].get("read_ns", 0)) + READ_FLOOR_US * 1000


## WHERE A PLUGIN READING SITS against the kept gap, without refusing anything:
## ns ahead of now on this base (> 0: ahead, the phone slept or another clock),
## null when never pinned. For a session that reads the plugin's clock afresh.
func ahead_ns(plugin_base: String, plugin_now_ns: int) -> Variant:
	if not _pins.has(plugin_base):
		return null
	return (plugin_now_ns - int(_pins[plugin_base]["gap_ns"])) - ticks_ns()


## A PLUGIN STAMP ON THIS CLOCK'S BASE. `stamp_ns` is on `plugin_base`'s clock;
## `window_ms` is how long the stamped thing may legitimately lie in the past
## (an audio window's length). {ok, t_ns (on engine_ticks), why}.
## Refused aloud: a base never pinned; a stamp that lands before the engine
## started; one ahead of now by more than the pin's measured read tolerance
## (a moment that has not happened); or one further back than window +
## BASE_SLACK_MS -- each is a stamp on another clock, not a moment on this one.
func to_base_ns(plugin_base: String, stamp_ns: int, window_ms: int = 0) -> Dictionary:
	if not _pins.has(plugin_base):
		return _refuse("a stamp on '%s' was refused: that clock was never pinned to %s" % [plugin_base, BASE])
	var t: int = stamp_ns - int(_pins[plugin_base]["gap_ns"])
	var now_ns: int = ticks_ns()
	var ahead_by_ns: int = t - now_ns
	var behind_ms: int = (now_ns - t) / 1_000_000
	if t < 0:
		return _refuse("a stamp on '%s' was refused: it lands %d ms before the engine started (another clock's stamp)"
			% [plugin_base, -t / 1_000_000])
	var tolerance_ns: int = int(read_tolerance_ns(plugin_base))
	if ahead_by_ns > tolerance_ns:
		return _refuse("a stamp on '%s' was refused: it lands %d us in the future, past the pin's read tolerance of %d us"
			% [plugin_base, ahead_by_ns / 1000, tolerance_ns / 1000])
	if behind_ms > window_ms + BASE_SLACK_MS:
		return _refuse("a stamp on '%s' was refused: it lands %d ms in the past, more than its window of %d ms"
			% [plugin_base, behind_ms, window_ms])
	return {"ok": true, "t_ns": t, "why": ""}


## Every stamp or pin refused so far, in words (the last 32).
func refusals() -> Array:
	return _refusals.duplicate()


func _refuse(why: String) -> Dictionary:
	_refusals.append(why)
	if _refusals.size() > 32:
		_refusals.pop_front()
	print("clock: refused -- %s" % why)
	refused.emit(why)
	return {"ok": false, "t_ns": null, "gap_ns": null, "why": why}


# -- the older call sites' names, on the clock in use ---------------------------

## NANOSECONDS FROM A WIRED SOURCE, or zero when nothing is wired. Zero reads
## as "no clock": an unwired seam clock must not look like a peer's stamp.
static func ns(src: Callable) -> int:
	return int(src.call()) if src.is_valid() else 0


## NANOSECONDS from a wired source, else the clock in use (engine base).
static func ns_or_ticks(src: Callable) -> int:
	if src.is_valid():
		return int(src.call())
	return the().ticks_ns()


## MILLISECONDS FROM A WIRED SOURCE, or zero when nothing is wired.
static func ms(src: Callable) -> int:
	return int(src.call()) if src.is_valid() else 0


## A caller-supplied millisecond stamp, or now on the clock in use when the
## caller passed a negative (-1 is the agreed "you decide").
static func ms_or_ticks(now_ms_value: int) -> int:
	return now_ms_value if now_ms_value >= 0 else the().ticks_ms()


## Now on the clock in use, in milliseconds on its base.
static func now_ms() -> int:
	return the().ticks_ms()


## Now on the clock in use, in microseconds on its base.
static func now_us() -> int:
	return the().ticks_us()


## Now on the clock in use, in nanoseconds on its base.
static func now_ns() -> int:
	return the().ticks_ns()


## Now on the clock in use, in seconds on its base.
static func seconds() -> float:
	return the().ticks_s()


## The wall, unix milliseconds (UTC), for a stamp that is kept.
static func wall_now_ms() -> int:
	return the().wall_ms()


## The wall, unix seconds (UTC), for a stamp that is kept.
static func wall_now_s() -> int:
	return the().wall_s()


## SECONDS SINCE LOCAL MIDNIGHT, or a wired source when there is one.
static func day_seconds(src: Callable) -> int:
	if src.is_valid():
		return int(src.call())
	return the().local_seconds_of_day()


## WHICH LOCAL DAY IT IS (days since epoch in the local zone), or a wired
## source when there is one. The day comes from the frame, never from UTC.
static func day_index(src: Callable) -> int:
	if src.is_valid():
		return int(src.call())
	return the().local_day_index()


## The local day (days since epoch in the local zone) on the clock in use --
## the hand-in q6 counts days with (OracleTendency.day_source).
static func local_day_now() -> int:
	return the().local_day_index()


## The local hour, [0, 24), with minutes and seconds, on the clock in use.
static func hour_now() -> float:
	return the().local_hour_f()
