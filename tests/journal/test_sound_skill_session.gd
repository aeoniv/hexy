extends SceneTree

const Controller := preload("res://scripts/logic/journal/sound_skill_session.gd")
const PATH := "user://test_sound_visual_skill.json"
var failures := 0
var events: Array = []

class Capture extends Node:
	signal observation_ready(observation: Dictionary)
	signal state_changed(snapshot: Dictionary)
	var current := "idle"
	var sid := ""
	var count := 0
	func snapshot() -> Dictionary: return {"state": current, "source": "mic", "mic_stopping": false}
	func set_source(_source: String) -> bool: return current == "idle"
	func session_id() -> String: return sid
	func begin_check_signal() -> bool:
		count += 1
		sid = "fixture-%d" % count
		current = "checking"
		state_changed.emit(snapshot())
		return true
	func stop(_reason: String = "stopped") -> void:
		current = "idle"
		state_changed.emit(snapshot())

func check(ok: bool, label: String) -> void:
	print("PASS: " if ok else "FAIL: ", label)
	if not ok: failures += 1

func feed(controller: Node, capture: Node, t: float, frame: Array, patch: Dictionary = {}) -> void:
	controller._test_now = t
	var obs := {"source": "mic", "session_id": capture.sid, "provenance": "live",
		"feature_schema": "watcher/features/band_energy/1", "missing": false,
		"quality": 0.98, "sample_count": 24000, "last_sample_age_s": 0.0,
		"ts_mono": t, "receive_ts_mono": t, "features": frame}
	obs.merge(patch, true)
	capture.observation_ready.emit(obs)

func _initialize() -> void:
	DirAccess.remove_absolute(PATH)
	var capture := Capture.new()
	root.add_child(capture)
	var controller := Controller.new()
	controller.set_storage_path_for_test(PATH)
	root.add_child(controller)
	controller.bind(capture)
	controller.visual_requested.connect(func(event: Dictionary): events.append(event))
	check(not controller.begin_performing(), "cannot perform without template")
	check(controller.begin_recording(), "recording uses shared checking capture")
	for i in range(5): feed(controller, capture, 1.0 + i * 0.25, [0.4, 0.6, 0.3, 0.2])
	check(controller.finish_recording(), "valid bounded template saved")
	check(controller.set_visual("green_square"), "output association saved")
	check(controller.begin_performing(), "performance starts fresh session")
	for i in range(9): feed(controller, capture, 5.0 + i * 0.25, [0.4, 0.6, 0.3, 0.2])
	check(events.size() == 1 and events[0].kind == "recognition" and events[0].visual_id == "green_square", "match emits one chosen visual despite sustained sound")
	for i in range(12): feed(controller, capture, 8.0 + i * 0.25, [0.0, 0.0, 0.0, 0.0])
	check(events.size() == 1, "silence never triggers")
	for i in range(8): feed(controller, capture, 11.0 + i * 0.25, [0.4, 0.6, 0.3, 0.2])
	check(events.size() == 2, "quiet interval rearms")
	controller.stop()
	controller.begin_performing()
	for i in range(12): feed(controller, capture, 20.0 + i * 0.25, [0.8, 0.1, 0.9, 0.8])
	check(events.size() == 2, "different bands rejected")
	feed(controller, capture, 23.0, [0.4, 0.6, 0.3, 0.2], {"provenance": "synthetic"})
	check(controller.snapshot().frames == 0, "nonlive sample clears sequence")
	feed(controller, capture, 23.25, [0.4, 0.6, 0.3, 0.2])
	feed(controller, capture, 23.5, [0.4, 0.6, 0.3, 0.2], {"receive_ts_mono": 1.0})
	check(controller.snapshot().frames == 0, "stale sample clears sequence")
	feed(controller, capture, 24.0, [0.4, 0.6, 0.3, 0.2])
	feed(controller, capture, 27.0, [0.4, 0.6, 0.3, 0.2])
	check(controller.snapshot().frames == 1, "time gap cannot bridge fragments")
	capture.stop("foreground lost")
	check(controller.snapshot().state == "idle", "external stop synchronizes lifecycle")
	controller.preview_visual()
	check(events.back().kind == "preview", "manual preview distinguished")
	controller.begin_recording()
	for i in range(5): feed(controller, capture, 30.0 + i * 0.25, [0.0, 0.0, 0.0, 0.0])
	check(not controller.finish_recording() and controller.snapshot().has_skill, "silent replacement preserves original")
	var restored := Controller.new()
	restored.set_storage_path_for_test(PATH)
	check(restored.snapshot().has_skill and restored.snapshot().visual_id == "green_square", "validated persistence restores output")
	check(controller.delete_skill(), "delete explicit skill")
	restored.free()
	controller.free()
	capture.free()
	print("Sound skill software fixture failures: ", failures, ". Not physical recognition evidence.")
	quit(1 if failures else 0)
