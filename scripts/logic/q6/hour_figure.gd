class_name HourFigure
extends RefCounted
## THE HOUR'S FIGURE (step B16, D71) -- a pure function of LOCAL time.
##
## Frame: every argument is LOCAL wall-clock time (gauge: local time). This
## file never reads a clock: no system-time call, no sense, no network, no
## state. The caller hands the time in (the one clock, scripts/logic/senses/
## clock.gd, once step B1 gives it the local minute of the day). Whether phones
## in different time zones share one hour is OPEN in the plan (B16): this file
## does not decide it; it only answers for the local time it is given.
##
## The day is a ring of twelve double-hours (grid: shift by 2 h = one step).
## The first, k = 0, runs 23:00:00 to 00:59:59 local:
##   k = floor(((seconds since local midnight + 3600) mod 86400) / 7200)
##
## The figure is a closed walk of length 12 on Q6 (graph/geodesic: each step
## flips exactly one line), the classical order (SOVEREIGN_CALENDAR read across
## one day):
##   k = 0..5   the lowest k + 1 lines are yang      (King Wen 24 .. 1)
##   k = 6..11  the lowest k - 5 lines are yin, the rest yang (44 .. 2)
## Bit order is the port's (king_wen.gd, q6_lattice.gd): bit i = line i + 1
## counted from the BOTTOM, yang = 1. So k = 0 is 0b000001 (only the bottom
## line yang = King Wen 24), k = 5 is 63 (1), k = 11 is 0 (2).
## The figure is derived from this rule, not from a table; King Wen numbers
## and names come from KingWen, which owns the mirror to huohoutu_data's order.
## The correspondences are a skin (D73); the arithmetic is the rule tested.

const KingWen := preload("res://scripts/logic/q6/king_wen.gd")

const LINES: int = 6
const DOUBLE_HOURS: int = 12
const DAY_S: int = 86400
const DOUBLE_HOUR_S: int = 7200
## The Zi hour starts one hour before local midnight.
const ZI_SHIFT_S: int = 3600
## The frame every argument is in.
const FRAME: String = "local"


## The double-hour 0..11 of a local time given as seconds since local
## midnight. Any integer is taken modulo one day (86400 -> 00:00:00 again).
static func double_hour_of_seconds(local_seconds_of_day: int) -> int:
	return posmod(local_seconds_of_day + ZI_SHIFT_S, DAY_S) / DOUBLE_HOUR_S


## The double-hour 0..11 of a local minute of the day (0..1439, taken mod 1440).
static func double_hour_of_minute(local_minute_of_day: int) -> int:
	return double_hour_of_seconds(local_minute_of_day * 60)


## The six lines (bit i = line i + 1 from the bottom) of double-hour k
## (taken mod 12).
static func bits_of_double_hour(k: int) -> int:
	var j: int = posmod(k, DOUBLE_HOURS)
	if j < LINES:
		return (1 << (j + 1)) - 1                 # yang grows from the bottom
	return (63 << (j - LINES + 1)) & 63           # yin grows from the bottom


## The hour's figure of a local time given as seconds since local midnight.
static func figure_of_seconds(local_seconds_of_day: int) -> int:
	return bits_of_double_hour(double_hour_of_seconds(local_seconds_of_day))


## The hour's figure of a local minute of the day.
static func figure_of_minute(local_minute_of_day: int) -> int:
	return figure_of_seconds(local_minute_of_day * 60)


## Seconds since local midnight from a LOCAL datetime dictionary (the shape of
## Godot's datetime dict: "hour", "minute", "second"). -1 when the hour is
## absent or a provided field is invalid: no malformed time becomes a figure.
static func local_seconds_of(local_time: Dictionary) -> int:
	if not _whole_in_range(local_time.get("hour"), 0, 23) \
			or not _whole_in_range(local_time.get("minute", 0), 0, 59) \
			or not _whole_in_range(local_time.get("second", 0), 0, 59):
		return -1
	return int(local_time["hour"]) * 3600 \
		+ int(local_time.get("minute", 0)) * 60 \
		+ int(local_time.get("second", 0))


static func _whole_in_range(value: Variant, first: int, last: int) -> bool:
	if not (value is int or value is float):
		return false
	var n: float = float(value)
	return is_finite(n) and n >= float(first) and n <= float(last) and floor(n) == n


## The hour's figure of a LOCAL datetime dictionary; -1 when time is invalid.
static func figure_of(local_time: Dictionary) -> int:
	var s: int = local_seconds_of(local_time)
	if s < 0:
		return -1
	return figure_of_seconds(s)


## Everything a caller may show, for a local time in seconds since midnight.
## "frame" says the time was read as local time.
static func reading_of_seconds(local_seconds_of_day: int) -> Dictionary:
	var k: int = double_hour_of_seconds(local_seconds_of_day)
	var bits: int = bits_of_double_hour(k)
	return {
		"frame": FRAME,
		"double_hour": k,
		"bits": bits,
		"king_wen": KingWen.number(bits),
		"name": KingWen.name(bits),
		"starts_s": posmod(k * DOUBLE_HOUR_S - ZI_SHIFT_S, DAY_S),
	}


## The same reading from a LOCAL datetime dictionary; {"frame": "local",
## "absent": "invalid or missing local time"} when the time is invalid.
static func reading_of(local_time: Dictionary) -> Dictionary:
	var s: int = local_seconds_of(local_time)
	if s < 0:
		return {"frame": FRAME, "absent": "invalid or missing local time"}
	return reading_of_seconds(s)
