extends SceneTree

const Backend := preload("res://scripts/logic/brain/learning/training_backend.gd")
const HandIns = preload("res://scripts/integration/hand_ins.gd")

class ImmediatePlugin:
	extends RefCounted
	signal learning_training_progress(value: String)
	signal learning_training_result(value: String)
	var training_request: Dictionary = {}
	var prediction_request: Dictionary = {}
	func plugin_version() -> String: return "ixmnn/8"
	func learning_capabilities() -> String:
		return JSON.stringify({"available": true, "provider": "ixmnn"})
	func learning_train(value: String) -> String:
		training_request = JSON.parse_string(value)
		learning_training_result.emit(JSON.stringify({"ok": true, "job_id": "job-1",
			"candidate_id": "candidate-1", "revision_id": "revision-1",
			"dataset_hash": "a".repeat(64)}))
		return JSON.stringify({"ok": true, "job_id": "job-1"})
	func learning_cancel(job_id: String) -> String:
		return JSON.stringify({"ok": true, "job_id": job_id})
	func learning_predict(value: String) -> String:
		prediction_request = JSON.parse_string(value)
		return JSON.stringify({"ok": true})

var _failures := 0


func _initialize() -> void:
	HandIns.wire()  # (port) the shell's hand-ins: see scripts/integration/hand_ins.gd
	call_deferred("_run")


func _run() -> void:
	var plugin := ImmediatePlugin.new()
	var backend := Backend.new(plugin)
	var delivered: Array = []
	backend.training_result.connect(func(value: Dictionary) -> void: delivered.append(value))
	var response := backend.learning_train({"candidate_id": "candidate-1",
		"evidence": {"e-1": {"tensor_ref": "user://learning/v1/tensors/e-1.f32"}}})
	_check(bool(response.get("ok", false)), "native start acknowledgement is returned")
	_check(delivered.is_empty(), "reentrant native completion is not emitted before job registration")
	_check(String(plugin.training_request["evidence"]["e-1"]["tensor_ref"]).is_absolute_path(),
		"training tensor path is globalized at the Kotlin boundary")
	await process_frame
	_check(delivered.size() == 1 and String(delivered[0].get("job_id", "")) == "job-1",
		"immediate completion is delivered on the next frame")
	backend.learning_predict({"artifact_path": "user://learning/v1/artifacts/a.mnn"})
	_check(String(plugin.prediction_request.get("artifact_path", "")).is_absolute_path(),
		"prediction artifact path is globalized at the Kotlin boundary")
	quit(0 if _failures == 0 else 1)


func _check(condition: bool, label: String) -> void:
	if condition:
		print("PASS ", label)
	else:
		_failures += 1
		printerr("FAIL ", label)
