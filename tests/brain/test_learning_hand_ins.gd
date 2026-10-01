extends SceneTree
## OWN TEST (s2 learning): what each learning-cluster receiver does with
## NOTHING handed in, then that HandIns.wire() makes the same call work. The
## hand-ins are the ones scripts/integration/hand_ins.gd lists for the memory
## corner (LightAdapter, SensorRig, SkillLesson, LearningCoordinator,
## LearningTrainingBackend, LearningMotionCapture, SensorOracle,
## WatcherSessionAnchor, MicBandFeed). Each static is reset to null first, so
## the order of this file does not depend on a fresh process.

const HandIns = preload("res://scripts/integration/hand_ins.gd")
const LightAdapterScript = preload("res://scripts/logic/senses/learning/adapters/light_adapter.gd")
const SensorRigScript = preload("res://scripts/logic/senses/learning/sensor_rig.gd")
const SkillLessonScript = preload("res://scripts/logic/brain/learning/skill_lesson.gd")
const CoordinatorScript = preload("res://scripts/logic/brain/learning/coordinator.gd")
const BackendScript = preload("res://scripts/logic/brain/learning/training_backend.gd")
const MotionCaptureScript = preload("res://scripts/logic/senses/learning/motion_capture.gd")
const SensorOracleScript = preload("res://scripts/logic/senses/sensor_oracle.gd")
const AnchorScript = preload("res://scripts/logic/senses/watcher/session_anchor.gd")
const MicBandFeedScript = preload("res://scripts/logic/senses/learning/mic_band_feed.gd")
const MagneticAdapter = preload("res://scripts/logic/senses/learning/adapters/magnetic_adapter.gd")
const DIR := "user://test_learning_hand_ins"

var failed: bool = false


class StubSource extends "res://scripts/logic/senses/learning/sources/sensor_source.gd":
	func id() -> String: return "stub"
	func label() -> String: return "Stub"
	func glyph() -> String: return "*"
	func availability() -> Dictionary: return {"ok": true, "reason": "ok"}
	func level() -> float: return 0.4
	func activity() -> float: return level()

	func part(rate_hz: float, samples: int) -> Dictionary:
		var channels: Array = MagneticAdapter.channel_manifest()
		var tensor := PackedFloat32Array()
		tensor.resize(channels.size() * samples)
		for c in channels.size():
			for t in samples:
				tensor[c * samples + t] = sin(float(t) * 0.1 + float(c))
		return {"version": "hexy/skill-window/1", "channels": channels, "samples": samples,
			"rate_hz": rate_hz, "layout": "CT", "dtype": "float32", "tensor": tensor,
			"status": "ok", "status_reason": ""}


## A script plugin at ixmnn/8 with a hardware reading; never asked has_method.
class FakePlugin extends RefCounted:
	func plugin_version() -> String: return "ixmnn/8"
	func get_ambient_lux() -> float: return 500.0
	func get_proximity() -> float: return 1.0
	func get_battery_level() -> float: return 0.5
	func motion_training_capabilities() -> String: return "{}"


class EmptyEmbedder extends RefCounted:
	func embed(_text: String) -> PackedFloat32Array:
		return PackedFloat32Array()


func _initialize() -> void:
	_unwire()
	_light(false)
	_rig(false)
	_lesson_names()
	_coordinator(false)
	_backend_and_capture(false)
	_oracle_and_anchor(false)
	HandIns.wire()
	_light(true)
	_rig(true)
	_coordinator(true)
	_backend_and_capture(true)
	_oracle_and_anchor(true)
	_unwire()
	quit(1 if failed else 0)


func _unwire() -> void:
	LightAdapterScript.skill_window = null
	SensorRigScript.skill_window = null
	SensorRigScript.oracle_rig = null
	SensorRigScript.oracle_feed_script = null
	SensorRigScript.safe_write = null
	SkillLessonScript.msg_schema = null
	CoordinatorScript.consents = null
	BackendScript.seam = null
	MotionCaptureScript.seam = null
	MotionCaptureScript.contracts = null
	SensorOracleScript.seam = null
	SensorOracleScript.msg_schema = null
	AnchorScript.seam = null
	MicBandFeedScript.seam = null


func _light(wired: bool) -> void:
	var samples: Array = []
	for i in 50:
		samples.append({"t": float(i) * 0.1, "lux": 100.0 + float(i)})
	var grid: Dictionary = LightAdapterScript.resample(samples, 0.5, 10.0, 40)
	check(bool(grid.get("ok", false)), "light resample needs no hand-in (wired=%s)" % wired)
	var built: Dictionary = LightAdapterScript.build_window({"window_id": "w-light",
		"session_id": "s", "trial_id": "t", "recording_group_id": "g", "samples": samples,
		"start_s": 0.5, "provenance": "fixture", "tensor_dir": DIR})
	if wired:
		check(bool(built.get("ok", false)), "wired: LightAdapter.build_window builds a skill window")
	else:
		check(not bool(built.get("ok", true))
			and String((built.get("error", {}) as Dictionary).get("code", "")) == "skill_window_absent",
			"no SkillWindow handed in: build_window refuses skill_window_absent")


func _rig(wired: bool) -> void:
	var rig = SensorRigScript.new()
	rig.store_dir = DIR
	rig.register(StubSource.new())
	rig.select(["stub"])
	var w: Dictionary = rig.window("x")
	if wired:
		check(bool(w.get("ok", false)), "wired: the rig composes a window")
		var channels: Array = (w.get("window", {}) as Dictionary).get("channels", [])
		check(not channels.is_empty() and String((channels[-1] as Dictionary).get("channel_id", "")) == "oracle.surprise",
			"wired: the cast rides as the last channel")
		check(rig.oracle() != null and rig.oracle_feed() != null, "wired: the rig has its oracle and feed")
	else:
		check(String(w.get("reason", "")) == "skill_window_absent",
			"no SkillWindow handed in: the rig refuses skill_window_absent")
		check(rig.oracle() == null and rig.oracle_feed() == null,
			"no OracleRig/OracleFeed handed in: no oracle, no feed")
	rig.free()


func _lesson_names() -> void:
	var lesson = SkillLessonScript.new()
	check(lesson._name_vector("wave").is_empty(), "no embedder: a name gets NO vector, none invented")
	lesson.attach_embedder(EmptyEmbedder.new())
	check(lesson._name_vector("wave").is_empty(), "an embedder answering empty is absent too")
	var got: Dictionary = lesson.confirm_skill_name("wave")
	check(bool(got.get("ok", false)), "a name is still confirmed with no embedding")
	var known: Array = lesson.known_skills()
	check(known.size() == 1 and String((known[0] as Dictionary).get("name", "")) == "wave",
		"and known: the human said it")
	var probe := PackedFloat32Array()
	probe.resize(SkillLessonScript.NAME_VECTOR_DIM)
	probe.fill(1.0)
	check(lesson.recall_skills(probe, 5).is_empty(), "but never recalled by a vector it does not have")
	lesson.free()


func _coordinator(wired: bool) -> void:
	var c = CoordinatorScript.new()
	var body: bool = bool(c._consent_resolver.call("body"))
	if wired:
		check(body == bool(load("res://scripts/logic/senses/consents.gd").resolve("body", false)),
			"wired: the coordinator asks Consents")
	else:
		check(not body, "no Consents handed in: every consent reads not granted")
	c.free()


func _backend_and_capture(wired: bool) -> void:
	var backend = BackendScript.new()
	check(not bool(backend.learning_capabilities().get("available", true)),
		"headless the trainer is unavailable (wired=%s)" % wired)
	var capture = MotionCaptureScript.new(FakePlugin.new())
	var caps: Dictionary = capture.learning_capabilities()
	if wired:
		check(String(caps.get("reason_code", "")) != "capture_plugin_version_missing",
			"wired: the capture reads the plugin's version through the seam")
		check(capture._validate_request({}) != "learning_contracts_absent",
			"wired: requests are checked against LearningContracts")
	else:
		check(String(caps.get("reason_code", "")) == "capture_plugin_version_missing",
			"no Seam handed in: an injected plugin's version reads empty")
		check(capture._validate_request({"session_id": "a"}) == "learning_contracts_absent",
			"no LearningContracts handed in: every request is refused")
	capture.free()


func _oracle_and_anchor(wired: bool) -> void:
	var oracle = SensorOracleScript.new()
	var before: float = oracle.current_lux
	oracle._sample_hardware_extensions()
	check(is_equal_approx(oracle.current_lux, before),
		"headless the oracle samples nothing (wired=%s)" % wired)
	oracle.free()
	check(not AnchorScript.capture(1.0).has_anchor(), "headless no anchor pair (wired=%s)" % wired)
	var feed = MicBandFeedScript.new()
	check(feed.why_unavailable() == "plugin_unavailable", "headless the mic feed has no plugin (wired=%s)" % wired)
	feed.free()


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true
