class_name WatcherSoundSkillSession
extends Node

## Experimental one-demonstration sound association; no completion-task writes.
signal state_changed(snapshot: Dictionary)
signal visual_requested(event: Dictionary)

const PATH := "user://watcher/sound_visual_skill.json"
const SCHEMA := "watcher/features/band_energy/1"
const VISUALS := ["blue_halo", "green_square", "amber_pulse"]
const MAX_FRAMES := 48
const MIN_FRAMES := 4
const SILENCE_FLOOR := 0.08 # normalized log energy; engineering threshold, not calibrated SPL.
const MATCH_DISTANCE := 0.055

var _capture: Node
var _state := "idle"
var _status := "Record a short sound, choose a visual, then repeat it. Experimental."
var _error := ""
var _path := PATH
var _skill: Dictionary = {}
var _frames: Array = []
var _session := ""
var _last_ts := -1.0
var _visual := "blue_halo"
var _starting := false
var _armed := true
var _quiet_frames := 0
var _match_streak := 0
var _last_trigger := -100.0
var _event_counter := 0
var _pending_events: Dictionary = {}
var _rendered := 0
var _test_now: Variant = null

func _ready() -> void:
	_load()

func bind(capture: Node) -> void:
	if _capture != null:
		_capture.observation_ready.disconnect(_on_observation)
		_capture.state_changed.disconnect(_on_capture_state)
	_capture = capture
	_capture.observation_ready.connect(_on_observation)
	_capture.state_changed.connect(_on_capture_state)
	_load()

func set_storage_path_for_test(path: String) -> void:
	if _state == "idle" and path.begins_with("user://test_"):
		_path = path
		_load()

func snapshot() -> Dictionary:
	var busy := false
	if _capture != null:
		var cap: Dictionary = _capture.snapshot()
		busy = bool(cap.get("mic_stopping", false)) or String(cap.get("state", "idle")) not in ["idle", "interrupted"]
	return {"state": _state, "status": _status, "error": _error,
		"frames": _frames.size(), "training_sessions": 0 if _skill.is_empty() else 1,
		"visual_id": _visual, "has_skill": not _skill.is_empty(),
		"can_perform": not _skill.is_empty() and not busy,
		"capturing": _state != "idle", "capture_busy": busy, "draft": true,
		"rendered_events": _rendered}

func begin_recording() -> bool:
	return _begin("recording")

func begin_performing() -> bool:
	if _skill.is_empty(): return _fail("Record a sound first.")
	return _begin("performing")

func _begin(mode: String) -> bool:
	if _capture == null or bool(snapshot()["capture_busy"]): return _fail("Stop the current capture first.")
	if not _capture.set_source("mic"): return _fail("Microphone source is unavailable.")
	_starting = true
	var accepted: bool = _capture.begin_check_signal()
	_starting = false
	if not accepted: return _fail(String(_capture.snapshot().get("error", "Microphone unavailable.")))
	_session = String(_capture.session_id())
	if mode == "performing" and _session == String(_skill.get("session_id", "")):
		_capture.stop()
		return _fail("Performance needs an independent capture session.")
	_state = mode
	_frames.clear()
	_last_ts = -1.0
	_armed = true
	_quiet_frames = 0
	_match_streak = 0
	_error = ""
	_status = "Waiting for real microphone samples."
	_emit()
	return true

func finish_recording() -> bool:
	if _state != "recording": return false
	var captured := _frames.duplicate(true)
	var sid := _session
	stop()
	if captured.size() < MIN_FRAMES or not _audible(captured):
		return _fail("Need at least four fresh sound windows above the quiet threshold. Previous skill preserved.")
	var previous := _skill.duplicate(true)
	_skill = {"version": "watcher/sound_visual/1", "feature_schema": SCHEMA,
		"session_id": sid, "provenance": "live", "visual_id": _visual,
		"frames": captured, "experimental": true}
	if not _save():
		_skill = previous
		return _fail("Could not save sound skill. Previous skill preserved.")
	_status = "Sound saved. Choose a visual, then perform in a new session. Experimental matching."
	_emit()
	return true

func set_visual(id: String) -> bool:
	if id not in VISUALS or _state != "idle": return false
	var previous := _visual
	_visual = id
	if not _skill.is_empty():
		_skill["visual_id"] = id
		if not _save():
			_visual = previous
			_skill["visual_id"] = previous
			return _fail("Could not save visual choice.")
	_emit()
	return true

func preview_visual() -> void:
	_request_visual("preview")

func record_rendered(event_id: String) -> void:
	if _pending_events.has(event_id):
		_pending_events.erase(event_id)
		_rendered += 1
		_emit()

func delete_skill() -> bool:
	stop()
	if FileAccess.file_exists(_path) and DirAccess.remove_absolute(_path) != OK:
		return _fail("Could not delete saved skill.")
	_skill.clear()
	_status = "Skill deleted."
	_emit()
	return true

func stop(reason: String = "stopped") -> void:
	var owned := _state != "idle"
	_state = "idle"
	_frames.clear()
	_match_streak = 0
	if owned and _capture != null: _capture.stop(reason)
	_status = "Stopped. Incomplete recording discarded." if reason == "stopped" else reason
	_emit()

func _exit_tree() -> void:
	stop("panel closed")

func _on_capture_state(cap: Dictionary) -> void:
	if _starting: return
	if _state != "idle" and (String(cap.get("source", "")) != "mic" or String(cap.get("state", "")) != "checking"):
		_state = "idle"
		_frames.clear()
		_status = "Capture interrupted. Incomplete recording discarded."
		_error = String(cap.get("error", ""))
	_emit()

func _on_observation(obs: Dictionary) -> void:
	if _state == "idle": return
	var ts := float(obs.get("ts_mono", -1.0))
	var received := float(obs.get("receive_ts_mono", -1.0))
	var now := _now()
	var value: Variant = obs.get("features", null)
	var valid := String(obs.get("source", "")) == "mic" and String(obs.get("session_id", "")) == _session
	valid = valid and String(obs.get("provenance", "")) == "live" and String(obs.get("feature_schema", "")) == SCHEMA
	valid = valid and not bool(obs.get("missing", true)) and float(obs.get("quality", 0.0)) >= 0.5 and int(obs.get("sample_count", 0)) > 0
	valid = valid and is_finite(ts) and is_finite(received) and ts > _last_ts and received >= ts and now - received >= -0.1 and now - received <= 1.0
	valid = valid and float(obs.get("last_sample_age_s", INF)) <= 1.0 and float(obs.get("last_sample_age_s", -1.0)) >= 0.0 and _valid_frame(value)
	if not valid:
		_frames.clear() # never bridge missing, replayed or stale segments.
		_match_streak = 0
		_status = "Waiting for fresh, valid microphone samples."
		_emit()
		return
	if _last_ts >= 0.0 and ts - _last_ts > 0.8:
		_frames.clear()
		_match_streak = 0
	_last_ts = ts
	_frames.append((value as Array).duplicate())
	if _state == "recording":
		_status = "Recording real sound: %d windows. Stop and save when finished." % _frames.size()
		if _frames.size() >= MAX_FRAMES: finish_recording()
	else:
		var template: Array = _skill["frames"]
		while _frames.size() > template.size(): _frames.pop_front()
		var quiet := _level(value) < SILENCE_FLOOR
		_quiet_frames = _quiet_frames + 1 if quiet else 0
		if _quiet_frames >= 3 and now - _last_trigger >= 2.0: _armed = true
		var match_now := _frames.size() == template.size() and _audible(_frames) and _distance(template, _frames) <= MATCH_DISTANCE
		_match_streak = _match_streak + 1 if match_now else 0
		_status = "Listening. Experimental match; silence rearms the visual."
		if _armed and _match_streak >= 2 and now - _last_trigger >= 2.0:
			_armed = false
			_last_trigger = now
			_status = "Experimental sound match — visual requested."
			_request_visual("recognition")
	_emit()

func _request_visual(kind: String) -> void:
	_event_counter += 1
	var id := "sound-%d-%d" % [Time.get_ticks_usec(), _event_counter]
	if _pending_events.size() >= 16: _pending_events.clear()
	_pending_events[id] = true
	visual_requested.emit({"event_id": id, "visual_id": _visual, "kind": kind,
		"session_id": _session if kind == "recognition" else "", "experimental": true})

func _valid_frame(value: Variant) -> bool:
	if typeof(value) != TYPE_ARRAY or value.size() != 4: return false
	for number in value:
		if typeof(number) not in [TYPE_FLOAT, TYPE_INT] or not is_finite(float(number)) or float(number) < 0.0 or float(number) > 1.0: return false
	return true

func _level(frame: Array) -> float:
	var peak := 0.0
	for number in frame: peak = maxf(peak, float(number))
	return peak

func _audible(frames: Array) -> bool:
	var count := 0
	for frame in frames:
		if _level(frame) >= SILENCE_FLOOR: count += 1
	return count >= 3

func _distance(a: Array, b: Array) -> float:
	# Bounded DTW: at most two windows of local timing variation, preserving order.
	var previous: Array = []
	previous.resize(b.size() + 1)
	previous.fill(INF)
	previous[0] = 0.0
	for i in range(a.size()):
		var current: Array = []
		current.resize(b.size() + 1)
		current.fill(INF)
		for j in range(maxi(0, i - 2), mini(b.size(), i + 3)):
			var cost := 0.0
			for band in range(4): cost += absf(float(a[i][band]) - float(b[j][band])) / 4.0
			current[j + 1] = cost + minf(float(previous[j]), minf(float(previous[j + 1]), float(current[j])))
		previous = current
	return float(previous[b.size()]) / float(maxi(a.size(), b.size()))

func _save() -> bool:
	if DirAccess.make_dir_recursive_absolute(_path.get_base_dir()) != OK: return false
	var tmp := _path + ".tmp"
	var file := FileAccess.open(tmp, FileAccess.WRITE)
	if file == null: return false
	file.store_string(JSON.stringify(_skill))
	file.flush()
	var error := file.get_error()
	file.close()
	if error != OK: return false
	return DirAccess.rename_absolute(tmp, _path) == OK

func _load() -> void:
	_skill.clear()
	if not FileAccess.file_exists(_path): return
	var file := FileAccess.open(_path, FileAccess.READ)
	if file == null or file.get_length() > 32768: return
	var parsed: Variant = JSON.parse_string(file.get_as_text())
	if typeof(parsed) != TYPE_DICTIONARY: return
	if parsed.get("version") != "watcher/sound_visual/1" or parsed.get("feature_schema") != SCHEMA or parsed.get("provenance") != "live": return
	if typeof(parsed.get("session_id")) != TYPE_STRING or parsed["session_id"].is_empty() or parsed["session_id"].length() > 256 or parsed.get("visual_id") not in VISUALS: return
	var frames: Variant = parsed.get("frames")
	if typeof(frames) != TYPE_ARRAY or frames.size() < MIN_FRAMES or frames.size() > MAX_FRAMES: return
	for frame in frames:
		if not _valid_frame(frame): return
	if not _audible(frames): return
	_skill = parsed
	_visual = String(parsed["visual_id"])

func _now() -> float:
	return float(_test_now) if _test_now != null else Time.get_ticks_usec() / 1000000.0

func _fail(message: String) -> bool:
	_error = message
	_emit()
	return false

func _emit() -> void:
	state_changed.emit(snapshot())
