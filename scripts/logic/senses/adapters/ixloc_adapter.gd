class_name IxLocAdapter
extends PluginAdapter

## N11 STEP 2 — THE ONE DOOR TO `IxLoc`: where the creature is, and its dawn.
##
## SIGNAL SINK. `ixloc/1` pushes `location_changed(lat, lon, acc)` from a
## duty-cycled FusedLocationProvider; `senses.poll_ixloc` used to ask a
## `last_fix()` the Kotlin never had. Every fix that crosses goes through
## [fix], which is public so a test (or a replayed bag) can feed it directly.
##
## THE REAL SURFACE, EXHAUSTIVELY (`android_plugin/ixloc/.../IxLoc.kt`,
## `PLUGIN_VERSION = "ixloc/4"`):
##
##   methods  plugin_version, available, has_permission, open_settings, start,
##            set_mode(high), high_accuracy, stop,
##            tz_offset_s(tz, y, mo, d, h, mi) (ixloc/4: the time-zone rules)
##   signals  location_changed(lat, lon, acc), heading_changed(deg),
##            declination_changed(deg), heading_accuracy_changed(level),
##            pose_changed(pose, tilt_deg)
##
## WHERE IT GOES: `hexy_place` is `Senses.sample_place(t_ns, lat, lon,
## sunrise_h)` (antenna/place, sunrise in meta for `HexyGauge.fit`). The
## sunrise hour is computed HERE with the NOAA low-accuracy equations — `Geo`
## (`scripts/core/geo.gd`) carries bearings, poses and declination but no
## solar helper, in this repo or the original; see [sunrise_h]. Headings are
## kept in [last_heading_deg] for `Geo.heading_of`-shaped readers and emitted as
## [heading]; nothing about a heading reaches the topic from here.
##
## GATES: plugin_unavailable -> consent_missing (`place`) -> permission_denied.
##
## (B3) COARSE PLACE ONLY, GRANT CHECKED, NEVER ASKED (D33). The permission is
## ACCESS_COARSE_LOCATION; has_permission() only CHECKS it (the plugin's own
## check). The one requester is the shell's Allow all
## (scripts/integration/actions.gd); this adapter has no request of its own
## (the original's request_permission is gone). The shell builds and arms it
## while coarse place is granted; a fix is used only to tell a place never
## visited, and never leaves the phone.

const SINGLETON := "IxLoc"
const REQUIRES := "ixloc/4"
const TAG := "hexy_senses.place"
const REAL := "fused-location"
const MOCK := "none"

const CONSENT_PLACE := "place"
const PERMISSION := "android.permission.ACCESS_COARSE_LOCATION"

const REASON_OK := "ok"
const REASON_PLUGIN := "plugin_unavailable"
const REASON_CONSENT := "consent_missing"
const REASON_PERMISSION := "permission_denied"

## A fix wider than this is a cell tower, not a place. Coarse fixes on the
## field phone (SM-A226B) came in at 2000 m and were kept; a 100 km fix is a
## country and is dropped.
const MAX_ACC_M := 50_000.0
## What `sample_place` was fed when no dawn could be computed (polar day/night).
const SUNRISE_FALLBACK_H := 6.0
## NOAA's zenith for sunrise: 90° plus refraction plus the solar radius.
const ZENITH_DEG := 90.833

const LOG_KEY := "hexy.place"

## tz_offset_s answers this when the phone cannot know (the plugin's Int.MIN_VALUE).
const TZ_ABSENT := -2147483648

const METHODS := {
	"plugin_version": 0,
	"available": 0,
	"has_permission": 0,
	"open_settings": 0,
	"start": 0,
	"set_mode": 1,
	"high_accuracy": 0,
	"stop": 0,
	"tz_offset_s": 6,
}

const SIGNALS := ["location_changed", "heading_changed", "declination_changed",
	"heading_accuracy_changed", "pose_changed"]

signal fixed(lat: float, lon: float, acc_m: float, sunrise_h: float, t_ns: int)
signal heading(deg: float)

var _override: Object = null
var _consent: Callable = Callable()
## `func(t_ns: int, lat: float, lon: float, sunrise_h: float) -> bool`.
var _place_sink: Callable = Callable()
## `func() -> int` nanoseconds; defaults to ticks. Injected so a test is exact.
var _now_ns: Callable = Callable()
## Time zone offset in hours applied to the sunrise; NAN means "the system's".
var tz_offset_h := NAN
var _armed := false
var _connected: Object = null

var last_fix: Dictionary = {}
var last_heading_deg := NAN
var last_declination_deg := 0.0
var last_heading_accuracy := -1
var _heading_at_ns: int = -1
var last_pose := ""
var sig_prints: Dictionary = {}


func _init(override: Object = null) -> void:
	super._init(REQUIRES, TAG, REAL, MOCK)
	_override = override


func bind_deps(consent: Callable, place_sink: Callable = Callable(),
		now_ns: Callable = Callable()) -> void:
	_consent = consent
	_place_sink = place_sink
	_now_ns = now_ns


func singleton_name() -> String:
	return SINGLETON


func present() -> bool:
	if _override != null:
		return true
	return Engine.has_singleton(SINGLETON)


func fetch() -> Object:
	if _override != null:
		return _override
	return Engine.get_singleton(SINGLETON)


func plugin() -> Object:
	if node() != null:
		return node()
	return attach()


func _call(method: String, args: Array = [], fallback: Variant = null) -> Variant:
	if not METHODS.has(method):
		push_error("ixloc: refused an unknown method '%s' — ixloc/4 has no such door" % method)
		return fallback
	if args.size() != int(METHODS[method]):
		push_error("ixloc: '%s' takes %d argument(s), got %d"
			% [method, int(METHODS[method]), args.size()])
		return fallback
	var got: Object = plugin()
	if got == null:
		return fallback
	if _override != null and not got.has_method(method):
		return fallback
	var out: Variant = got.callv(method, args)
	return fallback if out == null else out


func _plugin_version() -> String:
	return String(_call("plugin_version", [], ""))


func _sig_once(kind: String, detail: String = "") -> void:
	if sig_prints.has(kind):
		return
	sig_prints[kind] = 1
	print(LOG_KEY, " sig ", kind, "" if detail == "" else " " + detail)


# ── the time-zone rules (ixloc/4) ────────────────────────────────────────────

## The UTC offset in seconds east of a time zone (IANA name) at a civil moment,
## from the phone's own rules (daylight saving and old rule changes included),
## or TZ_ABSENT when this host has no rules, the name is unknown or the moment
## is not a date. Needs no permission and no consent: it reads nothing of the
## phone, it only asks the rules. Never a guess.
func tz_offset_s(tz: String, year: int, month: int, day: int, hour: int, minute: int) -> int:
	return int(_call("tz_offset_s", [tz, year, month, day, hour, minute], TZ_ABSENT))


# ── gates ────────────────────────────────────────────────────────────────────

func place_consent() -> bool:
	if _consent.is_valid():
		return bool(_consent.call(CONSENT_PLACE))
	return true


func has_permission() -> bool:
	return bool(_call("has_permission", [], false))


func why_unavailable() -> String:
	if plugin() == null:
		return REASON_PLUGIN
	if not place_consent():
		return REASON_CONSENT
	if not has_permission():
		return REASON_PERMISSION
	return ""


func availability() -> Dictionary:
	var why := why_unavailable()
	if why == "":
		return {"ok": true, "reason": REASON_OK}
	return {"ok": false, "reason": why}


# ── arming ───────────────────────────────────────────────────────────────────

## `high` asks for GPS-grade fixes; the default is the duty-cycled coarse mode
## the plugin was built around.
func arm(high: bool = false) -> bool:
	if _armed:
		return true
	var why := why_unavailable()
	if why != "":
		print(LOG_KEY, " arm ok=false version=", _plugin_version(), " (", why, ")")
		return false
	_connect_signals()
	_call("set_mode", [high])
	_call("start", [])
	_armed = true
	print(LOG_KEY, " arm ok=true version=", _plugin_version(), " calls=set_mode, start")
	return true


## (gd6, build 750) The loc card open: GPS-grade fixes; closed: the duty-cycled coarse mode.
func set_high(on: bool) -> void:
	_call("set_mode", [on])


func disarm() -> void:
	if not _armed:
		return
	_call("stop", [])
	_disconnect_signals()
	_armed = false
	last_heading_deg = NAN
	last_heading_accuracy = -1
	_heading_at_ns = -1
	print(LOG_KEY, " disarm ok=true calls=stop")


func is_armed() -> bool:
	return _armed


## The radar reads IxLoc directly, without the brain's compass smoothing.
## Accuracy is Android's category, not an angular error: never invent degrees.
## The plugin repeats a stationary heading each second; silence expires it.
func facing() -> Dictionary:
	if not _armed or not place_consent() or not is_finite(last_heading_deg):
		return {}
	if last_heading_accuracy < 1 or last_heading_accuracy > 3 or _heading_at_ns < 0:
		return {}
	var age_ns: int = _clock_ns() - _heading_at_ns
	if age_ns < 0 or age_ns > 3_000_000_000:
		return {}
	return {"deg": fposmod(last_heading_deg, 360.0), "accuracy_level": last_heading_accuracy, "accuracy_deg": null}


# ── the fix ──────────────────────────────────────────────────────────────────

## ONE FIX -> ONE PLACE SAMPLE. Public so a bag replay can drive it. Returns
## false when the fix was refused (not finite, too wide, gate shut).
func fix(lat: float, lon: float, acc_m: float) -> bool:
	if not (is_finite(lat) and is_finite(lon) and is_finite(acc_m)):
		return false
	if absf(lat) > 90.0 or absf(lon) > 180.0 or acc_m < 0.0 or acc_m > MAX_ACC_M:
		return false
	if not place_consent():
		return false
	var t_ns := _clock_ns()
	var dawn := sunrise_h(lat, lon, _day_of_year(), _tz_h())
	last_fix = {"lat": lat, "lon": lon, "acc": acc_m, "sunrise_h": dawn, "t_ns": t_ns}
	if _place_sink.is_valid():
		_place_sink.call(t_ns, lat, lon, dawn)
	fixed.emit(lat, lon, acc_m, dawn, t_ns)
	return true


func _clock_ns() -> int:
	if _now_ns.is_valid():
		return int(_now_ns.call())
	return Clock.now_ns()


func _tz_h() -> float:
	if is_finite(tz_offset_h):
		return tz_offset_h
	return float(Clock.the().zone_minutes()) / 60.0


static func _day_of_year() -> int:
	var d := Clock.the().local_date_dict()
	return day_of_year(int(d["year"]), int(d["month"]), int(d["day"]))


static func day_of_year(year: int, month: int, day: int) -> int:
	var days := [31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31]
	var leap := (year % 4 == 0 and year % 100 != 0) or year % 400 == 0
	if leap:
		days[1] = 29
	var n := day
	for m in range(month - 1):
		n += int(days[m])
	return n


## LOCAL SUNRISE, in hours 0..24, by the NOAA low-accuracy algorithm (fractional
## year -> equation of time + declination -> hour angle). Good to about two
## minutes, which is plenty for a gauge that fits a day. [SUNRISE_FALLBACK_H]
## when the sun never rises or never sets at that latitude that day.
static func sunrise_h(lat: float, lon: float, doy: int, tz_h: float) -> float:
	var g := TAU / 365.0 * (float(doy) - 1.0 + (6.0 - 12.0) / 24.0)
	var eqtime := 229.18 * (0.000075 + 0.001868 * cos(g) - 0.032077 * sin(g)
		- 0.014615 * cos(2.0 * g) - 0.040849 * sin(2.0 * g))
	var decl := (0.006918 - 0.399912 * cos(g) + 0.070257 * sin(g)
		- 0.006758 * cos(2.0 * g) + 0.000907 * sin(2.0 * g)
		- 0.002697 * cos(3.0 * g) + 0.00148 * sin(3.0 * g))
	var lat_r := deg_to_rad(lat)
	var cos_ha := (cos(deg_to_rad(ZENITH_DEG)) / (cos(lat_r) * cos(decl))
		- tan(lat_r) * tan(decl))
	if not is_finite(cos_ha) or cos_ha < -1.0 or cos_ha > 1.0:
		return SUNRISE_FALLBACK_H
	var ha_deg := rad_to_deg(acos(cos_ha))
	var sunrise_utc_min := 720.0 - 4.0 * (lon + ha_deg) - eqtime
	var local_h := (sunrise_utc_min + tz_h * 60.0) / 60.0
	return fposmod(local_h, 24.0)


# ── wiring ───────────────────────────────────────────────────────────────────

func _connect_signals() -> void:
	var got: Object = plugin()
	if got == null or got == _connected:
		return
	_disconnect_signals()
	for sig: String in SIGNALS:
		if not got.has_signal(sig):
			print("place: ixloc has no ", sig, " — the reading stays partial")
			continue
		var to := Callable(self, "_on_" + sig)
		if not got.is_connected(sig, to):
			got.connect(sig, to)
	_connected = got


func _disconnect_signals() -> void:
	if _connected == null:
		return
	if is_instance_valid(_connected):
		for sig: String in SIGNALS:
			if not _connected.has_signal(sig):
				continue
			var to := Callable(self, "_on_" + sig)
			if _connected.is_connected(sig, to):
				_connected.disconnect(sig, to)
	_connected = null


# ── handlers ─────────────────────────────────────────────────────────────────

func _on_location_changed(lat: float, lon: float, acc: float) -> void:
	_sig_once("location_changed")
	fix(lat, lon, acc)


func _on_heading_changed(deg: float) -> void:
	_sig_once("heading_changed")
	last_heading_deg = deg
	_heading_at_ns = _clock_ns()
	heading.emit(deg)


func _on_declination_changed(deg: float) -> void:
	_sig_once("declination_changed")
	last_declination_deg = deg


func _on_heading_accuracy_changed(level: int) -> void:
	_sig_once("heading_accuracy_changed")
	last_heading_accuracy = level


func _on_pose_changed(pose: String, _tilt_deg: float) -> void:
	_sig_once("pose_changed", pose)
	last_pose = pose
