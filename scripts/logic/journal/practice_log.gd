extends RefCounted

## K3 -- self-reported practice, persisted. Each report is appended to one
## JSON array on disk via SafeWrite (atomic tmp+verify+rename, .bak kept),
## bounded to the last MAX_ROWS. Rows carry wall-clock `at_unix_ms` so "days
## since" survives a restart (monotonic ticks do not).

const SafeWriteScript := preload("res://scripts/logic/journal/safe_write.gd")
const DEFAULT_PATH := "user://practice_log.json"
const MAX_ROWS := 500

var path: String = DEFAULT_PATH
var _rows: Array = []


func _init(p: String = DEFAULT_PATH) -> void:
	path = p
	load_rows()


func load_rows() -> void:
	_rows = []
	var got: Dictionary = SafeWriteScript.read_json(path)
	if bool(got.get("ok", false)) and got.get("value") is Array:
		for r in got["value"]:
			if r is Dictionary:
				_rows.append(r)


## Appends one report; returns whether it is on disk.
func append(report: Dictionary, at_unix_ms: int = -1) -> bool:
	if at_unix_ms < 0:
		at_unix_ms = int(Time.get_unix_time_from_system() * 1000.0)
	# Three separate facts, never merged: what the sensor confirmed (count or
	# bool; null when there was no sensor), whether the person self-reported,
	# and how long the timer ran.
	var sensor: Variant = report.get("sensor_confirmed", null)
	if not (sensor is bool or sensor is int or sensor is float):
		sensor = null
	elif sensor is float:
		sensor = int(sensor)
	var row := {
		"skill_id": String(report.get("skill_id", "")),
		"skill_name": String(report.get("skill_name", "")),
		"sensor_confirmed": sensor,
		"self_reported": bool(report.get("self_reported",
			String(report.get("provenance", "")) == "self_reported")),
		"elapsed_ms": int(report.get("elapsed_ms", report.get("duration_ms", 0))),
		"at_unix_ms": at_unix_ms,
	}
	_rows.append(row)
	while _rows.size() > MAX_ROWS:
		_rows.pop_front()
	return SafeWriteScript.write_json(path, _rows)


func rows() -> Array:
	return _rows.duplicate(true)


## Wall-clock ms of the latest practice for `skill_id` (or its name), -1 if never.
func last_practice_ms(skill_id: String, skill_name: String = "") -> int:
	var best := -1
	for r in _rows:
		var d: Dictionary = r
		var hit := (skill_id != "" and String(d.get("skill_id", "")) == skill_id) \
			or (skill_name != "" and String(d.get("skill_name", "")) == skill_name)
		if hit:
			best = maxi(best, int(d.get("at_unix_ms", -1)))
	return best


## K5: days since max(last recognised, last practised), both wall-clock ms.
## Neither known -> -1.0 ("never"); a stale value is never shown as current.
static func days_since(recognized_ms: int, practiced_ms: int, now_unix_ms: int) -> float:
	var last := maxi(recognized_ms, practiced_ms)
	if last <= 0:
		return -1.0
	return maxf(0.0, float(now_unix_ms - last) / 86_400_000.0)
