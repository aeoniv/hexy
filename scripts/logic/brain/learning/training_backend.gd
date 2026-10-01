class_name LearningTrainingBackend
extends RefCounted

## Version-gated learning surface over the native IxMnn CNN trainer (Kotlin,
## async, JSON over the plugin boundary). JSON is parsed here so the coordinator
## remains independent of transport details. No mock optimizer or synthetic
## success path exists. The DTW engine seam was cut 2026-09-23 (N8 §9, N14).

## HAND-IN (brain may load only itself and q6; the frozen file preloaded
## scripts/seam.gd): the voice's Seam (scripts/logic/voice/seam.gd), set by
## scripts/integration/hand_ins.gd. Read in _init (Seam.ixmnn(), as frozen) --
## so it must be wired before construction, which the Ring does -- and at call
## time for version_of(). None: no plugin is found (the desktop answer:
## ixmnn_plugin_unavailable) and an injected plugin's version reads "" (so the
## version-gated predict/evaluate refuse).
static var seam: Script = null
const REQUIRES_ASYNC := "ixmnn/8"
const ENGINE_MNN := "mnn_temporal_cnn"
const ARTIFACT_ROOT := "user://learning/v1/artifacts"

signal training_progress(result: Dictionary)
signal training_result(result: Dictionary)

var _plugin: Object = null


func _init(plugin_override: Object = null) -> void:
	_plugin = plugin_override if plugin_override != null 		else (seam.ixmnn() if seam != null else null)
	_connect_async_signals()


func learning_capabilities() -> Dictionary:
	var caps: Dictionary
	if _plugin == null:
		caps = _unavailable("ixmnn_plugin_unavailable", "Version-qualified IxMnn plugin is unavailable.")
	else:
		caps = _decode(_plugin.call("learning_capabilities"), "invalid_capability_response")
	caps = caps.duplicate(true)
	var backends: Array = []
	if typeof(caps.get("backends", null)) == TYPE_ARRAY:
		backends = (caps["backends"] as Array).duplicate(true)
	var has_mnn := false
	for entry in backends:
		if typeof(entry) == TYPE_DICTIONARY and String((entry as Dictionary).get("id", "")) == ENGINE_MNN:
			has_mnn = true
	if not has_mnn:
		backends.append({"id": ENGINE_MNN, "available": bool(caps.get("available", false)),
			"requires_plugin": true})
	caps["backends"] = backends
	return caps


func learning_train(request: Dictionary) -> Dictionary:
	if _plugin == null:
		return {"ok": false, "error": {"code": "ixmnn_plugin_unavailable",
			"message": "Version-qualified IxMnn plugin is unavailable."}}
	var transport := request.duplicate(true)
	var evidence_value: Variant = transport.get("evidence", {})
	if typeof(evidence_value) == TYPE_DICTIONARY:
		var evidence: Dictionary = evidence_value
		for evidence_id in evidence.keys():
			var record_value: Variant = evidence[evidence_id]
			if typeof(record_value) != TYPE_DICTIONARY:
				continue
			var record: Dictionary = (record_value as Dictionary).duplicate(true)
			var tensor_ref := String(record.get("tensor_ref", ""))
			if not tensor_ref.is_empty():
				record["tensor_ref"] = ProjectSettings.globalize_path(tensor_ref)
			evidence[evidence_id] = record
		transport["evidence"] = evidence
	return _decode(_plugin.call("learning_train", JSON.stringify(transport)), "invalid_training_response")


func learning_cancel(job_id: String) -> Dictionary:
	if _plugin == null:
		return {"ok": false, "error": {"code": "ixmnn_plugin_unavailable",
			"message": "Version-qualified IxMnn plugin is unavailable."}}
	return _decode(_plugin.call("learning_cancel", job_id), "invalid_cancel_response")


func learning_predict(request: Dictionary) -> Dictionary:
	var artifact_path := String(request.get("artifact_path", ""))
	if artifact_path.is_empty():
		return {"ok": false, "error": {"code": "missing_artifact_path",
			"message": "Candidate prediction requires an artifact path."}}
	var globalized := ProjectSettings.globalize_path(artifact_path)
	if _plugin == null or _version_of(_plugin) != REQUIRES_ASYNC:
		return {"ok": false, "error": {"code": "learning_predict_unavailable",
			"message": "IxMnn /7 candidate prediction is unavailable."}}
	var transport := request.duplicate(true)
	transport["artifact_path"] = globalized
	return _decode(_plugin.call("learning_predict", JSON.stringify(transport)),
		"invalid_prediction_response")


func _connect_async_signals() -> void:
	if _plugin == null or _version_of(_plugin) != REQUIRES_ASYNC:
		return
	if _plugin.has_signal("learning_training_progress") \
			and not _plugin.is_connected("learning_training_progress", _on_native_progress):
		_plugin.connect("learning_training_progress", _on_native_progress)
	if _plugin.has_signal("learning_training_result") \
			and not _plugin.is_connected("learning_training_result", _on_native_result):
		_plugin.connect("learning_training_result", _on_native_result)


func _on_native_progress(value: String) -> void:
	var decoded := _decode(value, "invalid_training_progress")
	# Native completion can race the synchronous start acknowledgement. Deferral
	# guarantees the coordinator has registered the returned job id first.
	call_deferred("_emit_progress", decoded)


func _on_native_result(value: String) -> void:
	var decoded := _decode(value, "invalid_training_result")
	call_deferred("_emit_result", decoded)


func _emit_progress(value: Dictionary) -> void:
	training_progress.emit(value.duplicate(true))


func _emit_result(value: Dictionary) -> void:
	training_result.emit(value.duplicate(true))


func _decode(value: Variant, failure_code: String) -> Dictionary:
	if typeof(value) == TYPE_DICTIONARY:
		return (value as Dictionary).duplicate(true)
	if typeof(value) == TYPE_STRING:
		var parsed: Variant = JSON.parse_string(String(value))
		if typeof(parsed) == TYPE_DICTIONARY:
			return parsed as Dictionary
	return {"ok": false, "error": {"code": failure_code,
		"message": "IxMnn returned a malformed learning response."}}


func _unavailable(code: String, message: String) -> Dictionary:
	return {"schema_version": 1, "provider": "ixmnn", "available": false,
		"reason_code": code, "reason": message, "backends": [], "schemas": [],
		"operators": [], "artifact_contract": {"requires_update_count": true,
			"requires_hashes": ["artifact_sha256", "model_sha256", "feature_manifest_sha256"]}}


func _version_of(node: Object) -> String:
	return String(seam.version_of(node)) if seam != null and node != null else ""
