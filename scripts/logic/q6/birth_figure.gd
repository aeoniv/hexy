class_name BirthFigure
extends RefCounted
## MY BIRTH FIGURE (step B17, D72) -- pure part: the Sun's place on the wheel
## of 64 at a birth instant, and at the design moment 88 degrees of solar arc
## before it.
##
## Frame: the instant is UTC (gauge: UTC). of_utc() takes unix seconds;
## of_local() takes a local date and time WITH ITS UTC OFFSET IN MINUTES given
## explicitly -- turning a place into an offset (a zone database) is not here
## (open in the plan, B17). This file never reads a clock, a file, the network
## or a sense: same instant in, same figure out, on every phone.
##
## The Sun's ecliptic longitude: Meeus, Astronomical Algorithms (2nd ed., 1998),
## chapter 25, the low-accuracy method: geometric mean longitude L0 (25.2), mean
## anomaly M (25.3), equation of the centre C, true longitude L0 + C, apparent
## longitude L0 + C - 0.00569 - 0.00478 sin(omega) (25.8). Meeus gives it as
## good to 0.01 deg; the Julian Day of the UTC instant stands in for the
## ephemeris day (delta T, under 0.001 deg of solar motion in 1950-2050, is
## left out). Measured against ix64-core's natal.py (pyswisseph, Moshier) at
## 200 000 instants 1950-2050: max error 0.0090 deg, rms 0.0031 deg -- under a
## hundredth of a line (0.9375 deg). tests/q6/test_birth_figure.gd checks it
## again on the phone against the golden table.
##
## The wheel (ix64-core apps/huohoutu/SPEC.md 13.1; natal.py
## position_to_activation, lines 216-253):
##   offset      = (longitude - anchor) mod 360
##   wheel_index = floor(offset / 5.625)            -> HuohoutuData.HEAD_SEQUENCE
##   line        = floor((offset mod 5.625) / 0.9375) + 1
## The anchor is derived, never written in (SPEC.md 13.2; natal.py lines 76-90):
## the Sun's longitude at the Rave New Year 2027-01-22 06:48 UTC, ~302.005 deg,
## the start of Gate 41 (HEAD_SEQUENCE[0]).
## The design moment (SPEC.md 13.3; natal.py design_jd, lines 447-494): the
## instant the Sun stood 88 deg of solar ARC before birth, found by bisection --
## never a fixed day count (91.08 days is wrong by up to 4.4 lines).
## The Earth is the Sun + 180 deg, exactly (SPEC.md 13.4; natal.py line 268).
##
## Bit order: "bits" is the port's convention (king_wen.gd: bit i = line i + 1
## from the BOTTOM, yang = 1), converted from HuohoutuData through KingWen.

const KingWen := preload("res://scripts/logic/q6/king_wen.gd")
const Moon := preload("res://scripts/logic/q6/moon.gd")
const Huohoutu := preload("res://scripts/logic/q6/huohoutu_data.gd")

## The frame every instant is in.
const FRAME: String = "utc"
const FORMULA: String = "Meeus 1998, Astronomical Algorithms ch. 25, low accuracy, apparent longitude"

const DEGREE_PER_HEXAGRAM: float = 360.0 / 64.0   # 5.625
const DEGREE_PER_LINE: float = DEGREE_PER_HEXAGRAM / 6.0   # 0.9375
const DESIGN_SOLAR_ARC_DEGREES: float = 88.0

## 2027-01-22 06:48 UTC (natal.py RAVE_NEW_YEAR_UTC), as unix seconds.
const RAVE_NEW_YEAR_UNIX: int = 1800600480
const JD_OF_UNIX_EPOCH: float = 2440587.5
const J2000: float = 2451545.0
const DAY_S: float = 86400.0

## natal.py's root-finder: tolerance in degrees and the iteration cap.
const ARC_TOLERANCE_DEG: float = 1e-9
const ARC_MAX_ITERATIONS: int = 200

## The UTC offsets of the world's zones: UTC-12:00 .. UTC+14:00, in minutes.
const MIN_UTC_OFFSET_MIN: int = -720
const MAX_UTC_OFFSET_MIN: int = 840

## What the phone does not compute, and why (returned with every figure).
const ABSENT_BODIES: Array[String] = [
	"Mercury", "Venus", "Mars", "Jupiter", "Saturn", "Uranus",
	"Neptune", "Pluto", "North Node", "South Node",
]
const ABSENT_BODIES_REASON: String = "not computed on the phone: ix64-core reads them from an ephemeris (swisseph); they join along the way (D73)"
const ABSENT_SUBDIVISIONS_REASON: String = "colour, tone and base are not given: a tone is 0.026 deg and a base 0.0052 deg, as fine as or finer than this formula's error (up to 0.009 deg)"


# --- time ---------------------------------------------------------------------

## Julian Day (UT) of a UTC instant in unix seconds.
static func julian_day_of_unix(unix_s: float) -> float:
	return JD_OF_UNIX_EPOCH + unix_s / DAY_S


## Unix seconds of a Julian Day (UT).
static func unix_of_julian_day(jd: float) -> float:
	return (jd - JD_OF_UNIX_EPOCH) * DAY_S


static func is_leap_year(year: int) -> bool:
	return (year % 4 == 0 and year % 100 != 0) or year % 400 == 0


static func days_in_month(year: int, month: int) -> int:
	if month == 2:
		return 29 if is_leap_year(year) else 28
	if month == 4 or month == 6 or month == 9 or month == 11:
		return 30
	return 31


## Days since 1970-01-01 of a proleptic Gregorian date (H. Hinnant's
## days_from_civil). Year >= 1.
static func days_from_civil(year: int, month: int, day: int) -> int:
	var y: int = year - (1 if month <= 2 else 0)
	var era: int = y / 400
	var yoe: int = y - era * 400
	var mp: int = (month + 9) % 12
	var doy: int = (153 * mp + 2) / 5 + day - 1
	var doe: int = yoe * 365 + yoe / 4 - yoe / 100 + doy
	return era * 146097 + doe - 719468


## The field of a local birth that is out of range, or "" when all are valid.
## The offset is the local time's offset from UTC in minutes (east positive).
static func refused_field(year: int, month: int, day: int, hour: int, minute: int,
		utc_offset_minutes: int) -> String:
	if year < 1:
		return "year"
	if month < 1 or month > 12:
		return "month"
	if day < 1 or day > days_in_month(year, month):
		return "day"
	if hour < 0 or hour > 23:
		return "hour"
	if minute < 0 or minute > 59:
		return "minute"
	if utc_offset_minutes < MIN_UTC_OFFSET_MIN or utc_offset_minutes > MAX_UTC_OFFSET_MIN:
		return "utc_offset"
	return ""


## Unix seconds of a local date and time at an explicit UTC offset (minutes).
## The caller checks refused_field() first; this only does the arithmetic.
static func unix_of_local(year: int, month: int, day: int, hour: int, minute: int,
		utc_offset_minutes: int) -> int:
	return days_from_civil(year, month, day) * 86400 + hour * 3600 + minute * 60 \
		- utc_offset_minutes * 60


# --- the Sun --------------------------------------------------------------------

## The Sun's apparent geocentric ecliptic longitude, degrees 0..360, at a
## Julian Day (Meeus 1998 ch. 25, low accuracy; see the header).
static func sun_longitude(jd: float) -> float:
	var t: float = (jd - J2000) / 36525.0
	var l0: float = 280.46646 + 36000.76983 * t + 0.0003032 * t * t
	var m: float = deg_to_rad(357.52911 + 35999.05029 * t - 0.0001537 * t * t)
	var c: float = (1.914602 - 0.004817 * t - 0.000014 * t * t) * sin(m) \
		+ (0.019993 - 0.000101 * t) * sin(2.0 * m) \
		+ 0.000289 * sin(3.0 * m)
	var omega: float = deg_to_rad(125.04 - 1934.136 * t)
	return fposmod(l0 + c - 0.00569 - 0.00478 * sin(omega), 360.0)


## Degrees of solar longitude travelled from jd_earlier to jd_later (spans under
## a year; the Sun never retrogrades). natal.py solar_arc_between, lines 438-444.
static func solar_arc_between(jd_earlier: float, jd_later: float) -> float:
	return fposmod(sun_longitude(jd_later) - sun_longitude(jd_earlier), 360.0)


## The wheel's zero point: the Sun's longitude at the Rave New Year, the start
## of Gate 41. Derived on the phone with the same formula as every birth.
static func anchor_longitude() -> float:
	return sun_longitude(julian_day_of_unix(float(RAVE_NEW_YEAR_UNIX)))


## The instant arc_degrees of solar arc BEFORE jd_birth (natal.py design_jd,
## lines 447-494: the same bracket, bisection and tolerance). NAN where natal.py
## raises: the arc not in (0, 360), the bracket failing, no convergence.
static func design_julian_day(jd_birth: float,
		arc_degrees: float = DESIGN_SOLAR_ARC_DEGREES) -> float:
	if not (arc_degrees > 0.0 and arc_degrees < 360.0):
		return NAN
	var lo: float = maxf(jd_birth - arc_degrees / 0.95 - 2.0, jd_birth - 363.0)
	var hi: float = minf(jd_birth - arc_degrees / 1.03 + 2.0, jd_birth - 1e-9)
	var f_lo: float = solar_arc_between(lo, jd_birth) - arc_degrees
	var f_hi: float = solar_arc_between(hi, jd_birth) - arc_degrees
	if f_lo < 0.0 or f_hi > 0.0:
		return NAN
	for _i in range(ARC_MAX_ITERATIONS):
		var mid: float = (lo + hi) / 2.0
		var f_mid: float = solar_arc_between(mid, jd_birth) - arc_degrees
		if absf(f_mid) <= ARC_TOLERANCE_DEG:
			return mid
		if f_mid > 0.0:
			lo = mid
		else:
			hi = mid
	return NAN


# --- the wheel ------------------------------------------------------------------

## A longitude resolved onto the wheel of 64 (natal.py position_to_activation,
## gate and line only): the King Wen number, the line 1..6, the slot 0..63 and
## the figure's bits in the port's order.
static func activation(longitude: float, anchor: float) -> Dictionary:
	var lon: float = fposmod(longitude, 360.0)
	var offset: float = fposmod(lon - anchor, 360.0)
	var wheel_index: int = posmod(int(floor(offset / DEGREE_PER_HEXAGRAM)), 64)
	var within_hex: float = fposmod(offset, DEGREE_PER_HEXAGRAM)
	# A hair under a boundary can round to one past the last line: clamp (natal.py line 239).
	var line: int = mini(int(floor(within_hex / DEGREE_PER_LINE)) + 1, 6)
	var king_wen: int = Huohoutu.HEAD_SEQUENCE[wheel_index]
	return {
		"longitude": lon,
		"wheel_index": wheel_index,
		"king_wen": king_wen,
		"line": line,
		"bits": KingWen.bits_of(king_wen),
	}


# --- the birth figure -----------------------------------------------------------

## The birth figure of a UTC instant (unix seconds): the Sun and the Earth at
## birth (HD's "personality") and at the design moment, and the profile
## "birth Sun line / design Sun line".
static func of_utc(unix_s: int) -> Dictionary:
	var jd: float = julian_day_of_unix(float(unix_s))
	var anchor: float = anchor_longitude()
	var sun: float = sun_longitude(jd)
	var design_jd: float = design_julian_day(jd)
	var design_sun: float = sun_longitude(design_jd)
	var p_sun: Dictionary = activation(sun, anchor)
	var d_sun: Dictionary = activation(design_sun, anchor)
	return {
		"frame": FRAME,
		"birth_unix": unix_s,
		"birth_jd": jd,
		"anchor": anchor,
		"formula": FORMULA,
		"personality": {
			"sun": p_sun,
			"earth": activation(sun + 180.0, anchor),
			# (gd6 connect) the Moon at birth (q6/moon.gd, Meeus ch. 47)
			"moon": activation(Moon.longitude(jd), anchor),
		},
		"design": {
			"solar_arc": DESIGN_SOLAR_ARC_DEGREES,
			"jd": design_jd,
			"unix": unix_of_julian_day(design_jd),
			"days_before_birth": jd - design_jd,
			"sun": d_sun,
			"earth": activation(design_sun + 180.0, anchor),
			"moon": activation(Moon.longitude(design_jd), anchor),
		},
		"profile": "%d/%d" % [int(p_sun["line"]), int(d_sun["line"])],
		"absent": {
			"bodies": ABSENT_BODIES.duplicate(),
			"bodies_reason": ABSENT_BODIES_REASON,
			"color_tone_base": ABSENT_SUBDIVISIONS_REASON,
		},
	}


## The birth figure of a local date and time at an explicit UTC offset in
## minutes (east positive: Sao Paulo in 1988 winter is -180). A field out of
## range is refused and named: {"refused": "<field>", ...}; nothing is guessed.
static func of_local(year: int, month: int, day: int, hour: int, minute: int,
		utc_offset_minutes: int) -> Dictionary:
	var field: String = refused_field(year, month, day, hour, minute, utc_offset_minutes)
	if field != "":
		return {"frame": FRAME, "refused": field, "reason": "%s out of range" % field}
	var out: Dictionary = of_utc(unix_of_local(year, month, day, hour, minute, utc_offset_minutes))
	out["given"] = {
		"date": "%04d-%02d-%02d" % [year, month, day],
		"time": "%02d:%02d" % [hour, minute],
		"utc_offset_minutes": utc_offset_minutes,
	}
	return out
