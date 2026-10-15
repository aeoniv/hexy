extends SceneTree

## N11 step 2 — `IxLocAdapter` against a fake with exactly the `ixloc/4`
## surface. Pins: the version gate, `location_changed` -> `fix` -> the place
## sink with a sunrise hour, refused fixes, the NOAA sunrise on known days,
## and every recorded call on the allow-list. (B3) The grant is the coarse
## one, only checked: the adapter has no request of its own.

const AdapterScript := preload("res://scripts/logic/senses/adapters/ixloc_adapter.gd")

var _failures := 0


class FakeLoc extends RefCounted:
	signal location_changed(lat: float, lon: float, acc: float)
	signal heading_changed(deg: float)
	signal declination_changed(deg: float)
	signal heading_accuracy_changed(level: int)
	signal pose_changed(pose: String, tilt_deg: float)

	var version := "ixloc/4"
	var calls: Array = []
	var permission := true
	var running := false
	var high := false

	func plugin_version() -> String:
		calls.append("plugin_version")
		return version
	func available() -> bool:
		calls.append("available")
		return true
	func has_permission() -> bool:
		calls.append("has_permission")
		return permission
	func open_settings() -> bool:
		calls.append("open_settings")
		return true
	func start() -> void:
		calls.append("start")
		running = true
	func set_mode(h: bool) -> void:
		calls.append("set_mode")
		high = h
	func high_accuracy() -> bool:
		calls.append("high_accuracy")
		return high
	func stop() -> void:
		calls.append("stop")
		running = false


var _fake: FakeLoc = null
var _adapter: Object = null
var _sunk: Array = []
var _consent := true


func _init() -> void:
	_test_wrong_version_refused()
	_test_gates()
	_test_fix_reaches_sink()
	_test_refused_fixes()
	_test_sunrise()
	_test_heading_and_allow_list()
	print("DONE failures=%d" % _failures)
	quit(1 if _failures > 0 else 0)


func _check(ok: bool, what: String) -> void:
	if ok:
		print("PASS  ", what)
	else:
		_failures += 1
		print("FAIL  ", what)


func _fresh() -> void:
	_fake = FakeLoc.new()
	_adapter = AdapterScript.new(_fake)
	_adapter.tz_offset_h = 0.0
	_sunk = []
	_consent = true
	_adapter.bind_deps(func(_k: String) -> bool: return _consent,
		func(t_ns: int, lat: float, lon: float, sunrise_h: float) -> bool:
			_sunk.append([t_ns, lat, lon, sunrise_h])
			return true,
		func() -> int: return 7_000_000_000)


func _test_wrong_version_refused() -> void:
	_fresh()
	_fake.version = "ixloc/1"
	_check(_adapter.plugin() == null, "ixloc/1 (the FINE-asking build) under an ixloc/4 script -> null")
	_check(not _adapter.arm(), "stale never arms")
	_check(not _fake.calls.has("start"), "stale never calls start")


func _test_gates() -> void:
	_fresh()
	_consent = false
	_check(_adapter.why_unavailable() == "consent_missing", "consent gate")
	_consent = true
	_fake.permission = false
	_check(_adapter.why_unavailable() == "permission_denied", "permission gate")
	_fake.permission = true
	_check(not _adapter.has_method("request_permission") and AdapterScript.PERMISSION == "android.permission.ACCESS_COARSE_LOCATION",
		"(B3) coarse location, checked only: the adapter has no request of its own")
	_check(_adapter.arm(true), "arm(high) ok")
	_check(_fake.calls.has("set_mode") and _fake.high and _fake.running, "arm -> set_mode(true), start")


func _test_fix_reaches_sink() -> void:
	_fresh()
	var got: Array = []
	_adapter.fixed.connect(func(lat, lon, acc, dawn, t): got.append([lat, lon, acc, dawn, t]))
	_adapter.arm()
	_fake.location_changed.emit(0.0, 0.0, 2000.0)
	_check(_sunk.size() == 1, "location_changed -> place sink")
	_check(_sunk[0][0] == 7_000_000_000 and is_equal_approx(_sunk[0][1], 0.0), "sink gets injected t_ns, lat, lon")
	_check(_sunk[0][3] > 5.0 and _sunk[0][3] < 7.0, "sunrise at the equator ~6h (%.2f)" % _sunk[0][3])
	_check(got.size() == 1 and is_equal_approx(got[0][2], 2000.0), "fixed signal carries acc")
	_check(_adapter.last_fix["acc"] == 2000.0, "last_fix kept")


func _test_refused_fixes() -> void:
	_fresh()
	_check(not _adapter.fix(NAN, 0.0, 10.0), "NaN refused")
	_check(not _adapter.fix(91.0, 0.0, 10.0), "lat > 90 refused")
	_check(not _adapter.fix(0.0, 0.0, 60_000.0), "60 km accuracy refused")
	_check(not _adapter.fix(0.0, 0.0, -1.0), "negative accuracy refused")
	_consent = false
	_check(not _adapter.fix(0.0, 0.0, 10.0), "consent off refused")
	_check(_sunk.is_empty(), "nothing reached the sink")


func _test_sunrise() -> void:
	# Equinox, equator, UTC: sunrise ~06:00 (NOAA gives ~05:58-06:05 by day).
	var eq := AdapterScript.sunrise_h(0.0, 0.0, 80, 0.0)
	_check(absf(eq - 6.05) < 0.25, "equinox equator ~6.0 (%.2f)" % eq)
	# Berlin midsummer (52.5N, 13.4E, UTC+2): sunrise ~04:45.
	var ber := AdapterScript.sunrise_h(52.5, 13.4, 172, 2.0)
	_check(absf(ber - 4.75) < 0.35, "Berlin midsummer ~4.75 (%.2f)" % ber)
	# Sao Paulo midwinter (23.5S, 46.6W, UTC-3): sunrise ~06:47.
	var sp := AdapterScript.sunrise_h(-23.5, -46.6, 172, -3.0)
	_check(absf(sp - 6.78) < 0.35, "Sao Paulo midwinter ~6.8 (%.2f)" % sp)
	# Polar night: Svalbard in December -> fallback.
	var sv := AdapterScript.sunrise_h(78.0, 15.0, 355, 1.0)
	_check(is_equal_approx(sv, AdapterScript.SUNRISE_FALLBACK_H), "polar night -> fallback 6.0")
	_check(AdapterScript.day_of_year(2026, 3, 21) == 80, "doy 2026-03-21 = 80")
	_check(AdapterScript.day_of_year(2024, 12, 31) == 366, "leap doy 2024-12-31 = 366")


func _test_heading_and_allow_list() -> void:
	_fresh()
	var hd: Array = []
	_adapter.heading.connect(func(d): hd.append(d))
	_adapter.arm()
	_fake.heading_changed.emit(93.0)
	_fake.declination_changed.emit(-1.5)
	_fake.heading_accuracy_changed.emit(3)
	_fake.pose_changed.emit("flat", 4.0)
	_check(hd == [93.0] and _adapter.last_heading_deg == 93.0, "heading passes through")
	_check(_adapter.last_declination_deg == -1.5 and _adapter.last_heading_accuracy == 3
		and _adapter.last_pose == "flat", "declination / accuracy / pose kept")
	_check(_sunk.is_empty(), "a heading never reaches the place sink")
	_adapter.disarm()
	_check(_fake.calls.has("stop") and _fake.location_changed.get_connections().is_empty(), "disarm -> stop, disconnects")
	var before := _fake.calls.size()
	_adapter._call("last_fix", [], null)
	_adapter._call("set_mode", [], null)
	_check(_fake.calls.size() == before, "unknown method / wrong arity refused at the seam")
	var ok := true
	for c in _fake.calls:
		if not AdapterScript.METHODS.has(c):
			ok = false
	_check(ok, "every call on the allow-list (%d)" % _fake.calls.size())
