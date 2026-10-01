class_name LearningMotionCapture
extends Node

## Version-gated foreground adapter for real ordered Android motion trials.
## No desktop/mock sample source exists. ixmnn/6 lacks this surface, so the
## adapter stays explicitly unavailable until native registers ixmnn/8.

## HAND-INS (senses may load only itself; the frozen file preloaded both),
## set by scripts/integration/hand_ins.gd:
##   seam       Seam (voice). Read in _init (Seam.ixmnn(), as frozen), so wired
##              before construction, and at call time for version_of(). None:
##              no plugin (ixmnn_plugin_unavailable, the desktop answer) and an
##              injected plugin's version reads "" (capture_plugin_version_missing).
##   contracts  LearningContracts (brain), read at call time to validate a
##              request and to build/validate the evidence record. None: every
##              request is refused ("learning_contracts_absent") and a native
##              ready is dropped as a failure; no evidence is emitted.
static var seam: Script = null
static var contracts: Script = null
const REQUIRES_CAPTURE := "ixmnn/8"
const SCHEMA_ID := "motion.temporal.v1"
const CHANNELS := ["linear_accel_x", "linear_accel_y", "linear_accel_z",
	"gyro_x", "gyro_y", "gyro_z", "gravity_unit_x", "gravity_unit_y", "gravity_unit_z"]

## Optional request field "window_policy". Absent or "default" is the historical
## fixed-block capture. "motion_onset" asks native to keep its listeners
## registered and cut one window around a detected gesture instead; it is only
## legal for unlabeled live watching. Unknown values are rejected here so a
## caller can never silently get a policy the installed plugin does not run.
const WINDOW_POLICY_DEFAULT := "default"
const WINDOW_POLICY_MOTION_ONSET := "motion_onset"
const WINDOW_POLICIES := [WINDOW_POLICY_DEFAULT, WINDOW_POLICY_MOTION_ONSET]
const ONSET_SELECTION_POLICY := "motion-onset-v1+max-motion-energy-v1"
const WINDOW_SELECTION_POLICIES := ["max-motion-energy-v1", ONSET_SELECTION_POLICY]
## Native reports these while an onset trial is armed but not yet finished.
const ONSET_STATES := ["armed", "onset", "collecting"]
## Guards against native never delivering ready/error/state for an accepted
## trial (device drops mid-capture, etc.); without this _active_request stays
## populated forever and begin_trial() permanently returns "capture_busy".
const CAPTURE_TIMEOUT_MSEC := 15000

signal state_changed(snapshot: Dictionary)
## Lightweight liveness for the UI: {"state": "armed"|"onset"|"collecting", ...}.
signal window_state_changed(update: Dictionary)
signal evidence_ready(evidence: Dictionary)
signal capture_error(error: Dictionary)

var _plugin: Object = null
var _active_request: Dictionary = {}
var _state := "idle"
var _last_error: Dictionary = {}
var _trial_deadline_msec := 0
var _consent_resolver: Callable = func() -> bool: return Consents.resolve(Consents.BODY, false)


func _init(plugin_override: Object = null) -> void:
	_plugin = plugin_override if plugin_override != null 		else (seam.ixmnn() if seam != null else null)


func _ready() -> void:
	_connect_plugin_signals()
	_emit_state()
	set_process(true)


func _process(_delta: float) -> void:
	if _active_request.is_empty():
		return
	# Deadline first: a failed consent-revoke stop must not pin the trial forever.
	if _trial_deadline_msec > 0 and Time.get_ticks_msec() >= _trial_deadline_msec:
		_on_capture_timeout()
		return
	if not bool(_consent_resolver.call()):
		stop("consent_revoked")


func learning_capabilities() -> Dictionary:
	if _plugin == null:
		return _unavailable("ixmnn_plugin_unavailable")
	if _version_of(_plugin) != REQUIRES_CAPTURE:
		return _unavailable("capture_plugin_version_missing")
	var decoded := _decode(_plugin.call("motion_training_capabilities"), "invalid_capture_capabilities")
	if not bool(decoded.get("available", false)):
		return decoded
	var selection: Variant = decoded.get("window_selection", null)
	if String(decoded.get("schema_id", "")) != SCHEMA_ID \
			or typeof(decoded.get("tensor", null)) != TYPE_DICTIONARY \
			or not _valid_tensor_contract(decoded["tensor"]) \
			or typeof(selection) != TYPE_DICTIONARY \
			or String((selection as Dictionary).get("policy_id", "")) != "max-motion-energy-v1" \
			or not bool((selection as Dictionary).get("label_independent", false)):
		return _unavailable("invalid_capture_contract")
	if not bool(_consent_resolver.call()):
		decoded["available"] = false
		decoded["reason_code"] = "body_consent_required"
	return decoded


func begin_trial(request: Dictionary) -> Dictionary:
	if not _active_request.is_empty():
		return _fail("capture_busy", "A motion trial is already active.")
	var capabilities := learning_capabilities()
	if not bool(capabilities.get("available", false)):
		return _fail(String(capabilities.get("reason_code", "capture_unavailable")),
			"Ordered motion capture is unavailable.")
	var error := _validate_request(request)
	if error != "":
		return _fail(error, "Motion trial request is invalid.")
	_active_request = request.duplicate(true)
	_state = "starting"
	var response := _decode(_plugin.call("motion_training_start", JSON.stringify(request)),
		"invalid_capture_start_response")
	if not bool(response.get("ok", false)):
		if String(_active_request.get("session_id", "")) == String(request["session_id"]):
			_active_request.clear()
			_state = "failed"
		return _backend_failure(response, "capture_start_failed")
	if String(response.get("session_id", "")) != String(request["session_id"]) \
			or String(response.get("trial_id", "")) != String(request["trial_id"]):
		_plugin.call("motion_training_stop", String(request["session_id"]), "start_identity_mismatch")
		_active_request.clear()
		_state = "failed"
		return _fail("capture_start_identity_mismatch", "Native capture acknowledged another trial.")
	if _active_request.is_empty():
		return _fail("capture_start_interrupted", "Native capture ended during start.")
	_state = "capturing" if _state == "starting" else _state
	_last_error.clear()
	_trial_deadline_msec = Time.get_ticks_msec() + CAPTURE_TIMEOUT_MSEC
	_emit_state()
	return {"ok": true, "session_id": request["session_id"], "trial_id": request["trial_id"]}


func stop(reason: String = "stopped") -> Dictionary:
	if _active_request.is_empty():
		return _fail("capture_idle", "No motion trial is active.")
	var session_id := String(_active_request["session_id"])
	var response := _decode(_plugin.call("motion_training_stop", session_id, reason),
		"invalid_capture_stop_response")
	if not bool(response.get("ok", false)):
		return _backend_failure(response, "capture_stop_failed")
	if reason != "complete":
		_active_request.clear()
		_state = "interrupted"
		_emit_state()
	return response


## Fired when an accepted trial never delivers a terminal native callback
## within CAPTURE_TIMEOUT_MSEC. Best-effort asks native to stop, then releases
## the local identity so a new trial can begin.
func _on_capture_timeout() -> void:
	var session_id := String(_active_request.get("session_id", ""))
	_trial_deadline_msec = 0
	if _plugin != null and session_id != "":
		_plugin.call("motion_training_stop", session_id, "capture_timeout")
	_active_request.clear()
	_state = "failed"
	_fail("capture_timeout", "Motion capture timed out waiting for native completion.")
	_emit_state()


func on_body_consent_changed(granted: bool) -> void:
	if not granted and not _active_request.is_empty():
		stop("consent_revoked")


## Releases only the local identity after an accepted stop failed to deliver
## its terminal ready/error callback. It never creates evidence or asks native
## to stop a later session.
func abandon_trial(session_id: String, trial_id: String, reason: String) -> Dictionary:
	if _active_request.is_empty():
		return {"ok": true, "released": false}
	if String(_active_request.get("session_id", "")) != session_id \
			or String(_active_request.get("trial_id", "")) != trial_id:
		return {"ok": false, "error": {"code": "capture_identity_mismatch",
			"message": "The pending capture belongs to another trial."}}
	_active_request.clear()
	_state = "failed"
	_last_error = {"code": reason, "message": "Motion capture completion was not delivered."}
	_emit_state()
	return {"ok": true, "released": true}


func snapshot() -> Dictionary:
	return {"state": _state, "active": not _active_request.is_empty(),
		"session_id": String(_active_request.get("session_id", "")),
		"trial_id": String(_active_request.get("trial_id", "")),
		"window_policy": String(_active_request.get("window_policy", WINDOW_POLICY_DEFAULT)),
		"error": _last_error.duplicate(true), "capabilities": learning_capabilities()}


func set_consent_resolver_for_test(resolver: Callable) -> void:
	_consent_resolver = resolver


static func feature_manifest() -> Dictionary:
	return {"schema_id": SCHEMA_ID, "dtype": "float32_le", "layout": "CT1",
		"shape": [9, 100, 1], "sample_count": 100, "target_hz": 50,
		"channels": CHANNELS.duplicate(), "normalization_id": "per-channel-population-v1"}


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_PAUSED and not _active_request.is_empty():
		stop("application_paused")
	elif what == NOTIFICATION_PREDELETE and not _active_request.is_empty():
		stop("capture_owner_destroyed")


func _connect_plugin_signals() -> void:
	if _plugin == null or _version_of(_plugin) != REQUIRES_CAPTURE:
		return
	if _plugin.has_signal("motion_training_state") and not _plugin.is_connected("motion_training_state", _on_native_state):
		_plugin.connect("motion_training_state", _on_native_state)
	if _plugin.has_signal("motion_training_ready") and not _plugin.is_connected("motion_training_ready", _on_native_ready):
		_plugin.connect("motion_training_ready", _on_native_ready)
	if _plugin.has_signal("motion_training_error") and not _plugin.is_connected("motion_training_error", _on_native_error):
		_plugin.connect("motion_training_error", _on_native_error)


func _on_native_state(value: String) -> void:
	var metadata := _decode(value, "invalid_capture_state")
	if String(metadata.get("session_id", "")) != String(_active_request.get("session_id", "")) \
			or String(metadata.get("trial_id", "")) != String(_active_request.get("trial_id", "")):
		return
	var next := String(metadata.get("state", ""))
	if next in ONSET_STATES:
		# Liveness only: an armed trial stays active and terminal handling is
		# unchanged, so a quiet watch never looks stalled in the UI.
		_state = next
		window_state_changed.emit({"state": next,
			"session_id": String(metadata.get("session_id", "")),
			"trial_id": String(metadata.get("trial_id", "")),
			"window_policy": String(metadata.get("window_policy", WINDOW_POLICY_DEFAULT))})
		_emit_state()
		return
	if next in ["capturing", "stopped", "failed", "ready"]:
		_state = next
		if next in ["stopped", "failed"]:
			_active_request.clear()
		_emit_state()


func _on_native_ready(value: String) -> void:
	var metadata := _decode(value, "invalid_capture_metadata")
	if _active_request.is_empty():
		return
	if String(metadata.get("session_id", "")) != String(_active_request.get("session_id", "")) \
			or String(metadata.get("trial_id", "")) != String(_active_request.get("trial_id", "")):
		return
	var error := _validate_metadata(metadata)
	if error != "":
		_fail(error, "Native motion metadata failed validation.")
		_active_request.clear()
		_state = "failed"
		_emit_state()
		return
	var Contracts: Script = contracts
	if Contracts == null:
		_active_request.clear()
		_state = "failed"
		_fail("learning_contracts_absent", "No evidence contract is handed in.")
		_emit_state()
		return
	var request := _active_request.duplicate(true)
	var evidence := {
		"version": Contracts.V_EVIDENCE,
		"evidence_id": "evidence-" + Contracts.snapshot_hash({"trial_id": request["trial_id"],
			"tensor_sha256": metadata["tensor_sha256"]}).substr(0, 24),
		"trial_id": String(request["trial_id"]), "skill_id": String(request["skill_id"]),
		"recording_group_id": String(request["recording_group_id"]), "source": "motion",
		"schema_id": SCHEMA_ID, "feature_manifest_hash": String(request["feature_manifest_hash"]),
		"model_revision_id": String(request["model_revision_id"]), "label": String(request["label"]),
		"label_provenance": String(request["label_provenance"]),
		"provenance": String(request["provenance"]), "tensor_ref": String(metadata["tensor_path"]),
		"tensor_sha256": String(metadata["tensor_sha256"]),
		"capture_quality": (metadata["capture_quality"] as Dictionary).duplicate(true),
		"window_selection": (metadata["window_selection"] as Dictionary).duplicate(true),
		"started_at_usec": int(metadata["start_elapsed_ns"]) / 1000,
		"ended_at_usec": int(metadata["end_elapsed_ns"]) / 1000, "unit_fixture": false,
		"placement_id": String(metadata["placement_id"]),
		"calibration_id": String(metadata["calibration_id"]),
	}
	error = Contracts.validate_evidence(evidence)
	_active_request.clear()
	if error != "":
		_state = "failed"
		_fail(error, "Completed motion evidence failed validation.")
		_emit_state()
		return
	_state = "ready"
	_last_error.clear()
	evidence_ready.emit(evidence.duplicate(true))
	_emit_state()


func _on_native_error(value: String) -> void:
	var metadata := _decode(value, "invalid_capture_error")
	if _active_request.is_empty() \
			or String(metadata.get("session_id", "")) != String(_active_request.get("session_id", "")) \
			or String(metadata.get("trial_id", "")) != String(_active_request.get("trial_id", "")):
		return
	var code := String(metadata.get("code", "capture_error"))
	var message := String(metadata.get("message", "Native motion capture failed."))
	_last_error = {"code": code, "message": message}
	_state = "failed"
	_active_request.clear()
	capture_error.emit(_last_error.duplicate(true))
	_emit_state()


func _validate_request(request: Dictionary) -> String:
	var Contracts: Script = contracts
	if Contracts == null:
		return "learning_contracts_absent"
	for key in ["session_id", "trial_id", "skill_id", "recording_group_id", "label",
			"label_provenance", "provenance", "placement_id", "calibration_id",
			"feature_manifest_hash", "model_revision_id"]:
		if typeof(request.get(key, null)) != TYPE_STRING or String(request[key]).is_empty():
			return "missing_%s" % key
	for key in ["session_id", "trial_id", "skill_id", "recording_group_id", "label",
			"placement_id", "calibration_id", "model_revision_id"]:
		if not Contracts.safe_id(String(request[key])):
			return "invalid_%s" % key
	if String(request["label_provenance"]) not in Contracts.LABEL_PROVENANCE:
		return "invalid_label_provenance"
	if String(request["provenance"]) not in Contracts.EVIDENCE_PROVENANCE:
		return "invalid_provenance"
	if not Contracts.valid_sha256(String(request["feature_manifest_hash"])):
		return "invalid_feature_manifest_hash"
	if request.has("window_policy"):
		var policy := String(request.get("window_policy", ""))
		if policy not in WINDOW_POLICIES:
			return "invalid_window_policy"
		if policy == WINDOW_POLICY_MOTION_ONSET:
			# A gesture-triggered window is never human-labelled evidence.
			if String(request["label_provenance"]) != "unlabeled_perform" \
					or String(request["provenance"]) != "live":
				return "window_policy_requires_unlabeled_live"
			if not supports_window_policy(WINDOW_POLICY_MOTION_ONSET):
				return "window_policy_unsupported"
	return ""


## Capability probe so callers can fall back to today's fixed blocks when the
## installed plugin predates the onset source.
func supports_window_policy(policy: String) -> bool:
	if policy == WINDOW_POLICY_DEFAULT:
		return true
	if policy not in WINDOW_POLICIES:
		return false
	var capabilities := learning_capabilities()
	if not bool(capabilities.get("available", false)):
		return false
	var advertised: Variant = capabilities.get("window_policies", null)
	return typeof(advertised) == TYPE_ARRAY and (advertised as Array).has(policy)


func _validate_metadata(metadata: Dictionary) -> String:
	if _active_request.is_empty(): return "no_active_trial"
	for key in ["session_id", "trial_id", "skill_id", "recording_group_id", "schema_id",
			"placement_id", "calibration_id", "tensor_path", "tensor_sha256"]:
		if typeof(metadata.get(key, null)) != TYPE_STRING or String(metadata[key]).is_empty():
			return "missing_metadata_%s" % key
	for key in ["session_id", "trial_id", "skill_id", "recording_group_id", "placement_id", "calibration_id"]:
		if String(metadata[key]) != String(_active_request[key]):
			return "metadata_identity_mismatch"
	if String(metadata["schema_id"]) != SCHEMA_ID or contracts == null 			or not contracts.valid_sha256(String(metadata["tensor_sha256"])):
		return "metadata_schema_mismatch"
	if String(metadata["tensor_path"]).contains("..") or bool(metadata.get("unit_fixture", true)):
		return "invalid_tensor_provenance"
	if int(metadata.get("tensor_bytes", 0)) != 3600:
		return "invalid_tensor_size"
	if typeof(metadata.get("tensor", null)) != TYPE_DICTIONARY:
		return "invalid_tensor_contract"
	var tensor: Dictionary = metadata["tensor"]
	if not _valid_tensor_contract(tensor):
		return "invalid_tensor_contract"
	if typeof(metadata.get("capture_quality", null)) != TYPE_DICTIONARY:
		return "invalid_capture_quality"
	if typeof(metadata.get("window_selection", null)) != TYPE_DICTIONARY \
			or not _valid_window_selection(metadata["window_selection"] as Dictionary):
		return "invalid_window_selection"
	var selection: Dictionary = metadata["window_selection"]
	# The emitted window must declare the policy the trial actually asked for.
	var requested := String(_active_request.get("window_policy", WINDOW_POLICY_DEFAULT))
	var expected := ONSET_SELECTION_POLICY if requested == WINDOW_POLICY_MOTION_ONSET \
		else "max-motion-energy-v1"
	if String(selection.get("policy_id", "")) != expected:
		return "window_policy_mismatch"
	if int(metadata.get("start_elapsed_ns", -1)) != int(selection["selected_start_elapsed_ns"]) \
			or int(metadata.get("end_elapsed_ns", -1)) != int(selection["selected_end_elapsed_ns"]):
		return "window_selection_time_mismatch"
	if not json_integer(metadata.get("start_elapsed_ns", null)) \
			or not json_integer(metadata.get("end_elapsed_ns", null)) \
			or int(metadata["end_elapsed_ns"]) <= int(metadata["start_elapsed_ns"]):
		return "invalid_capture_times"
	return ""


func _valid_window_selection(selection: Dictionary) -> bool:
	if String(selection.get("policy_id", "")) not in WINDOW_SELECTION_POLICIES \
			or not json_integer(selection.get("candidate_count", null)) \
			or int(selection.get("candidate_count", 0)) <= 0:
		return false
	for key in ["observation_start_elapsed_ns", "observation_end_elapsed_ns",
			"selected_start_elapsed_ns", "selected_end_elapsed_ns"]:
		if not json_integer(selection.get(key, null)): return false
	var observation_start := int(selection["observation_start_elapsed_ns"])
	var observation_end := int(selection["observation_end_elapsed_ns"])
	var selected_start := int(selection["selected_start_elapsed_ns"])
	var selected_end := int(selection["selected_end_elapsed_ns"])
	if observation_start < 0 or observation_end <= observation_start \
			or selected_start < observation_start or selected_end > observation_end \
			or selected_end - selected_start != 1_980_000_000:
		return false
	if typeof(selection.get("activity", null)) != TYPE_DICTIONARY: return false
	var activity: Dictionary = selection["activity"]
	for key in ["score", "linear_accel_std_norm", "gyro_std_norm", "gravity_path_radians"]:
		var value: Variant = activity.get(key, null)
		if typeof(value) not in [TYPE_INT, TYPE_FLOAT] or not is_finite(float(value)) or float(value) < 0.0:
			return false
	return true


func _valid_tensor_contract(tensor: Dictionary) -> bool:
	var shape_value: Variant = tensor.get("shape", null)
	var channels_value: Variant = tensor.get("channels", null)
	if typeof(shape_value) != TYPE_ARRAY or (shape_value as Array).size() != 3 \
			or typeof(channels_value) != TYPE_ARRAY or (channels_value as Array).size() != CHANNELS.size():
		return false
	var shape: Array = shape_value
	for index in 3:
		if not json_integer(shape[index]) or int(shape[index]) != [9, 100, 1][index]:
			return false
	var channels: Array = channels_value
	for index in CHANNELS.size():
		if typeof(channels[index]) != TYPE_STRING or String(channels[index]) != String(CHANNELS[index]):
			return false
	return String(tensor.get("dtype", "")) == "float32_le" \
		and String(tensor.get("layout", "")) == "CT1" \
		and json_integer(tensor.get("sample_count", null)) and int(tensor["sample_count"]) == 100 \
		and json_integer(tensor.get("target_hz", null)) and int(tensor["target_hz"]) == 50


static func json_integer(value: Variant) -> bool:
	if typeof(value) == TYPE_INT: return true
	if typeof(value) != TYPE_FLOAT: return false
	var number := float(value)
	return is_finite(number) and floor(number) == number \
		and absf(number) <= 9007199254740992.0


func _decode(value: Variant, code: String) -> Dictionary:
	if typeof(value) == TYPE_DICTIONARY: return (value as Dictionary).duplicate(true)
	if typeof(value) == TYPE_STRING:
		var parsed: Variant = JSON.parse_string(String(value))
		if typeof(parsed) == TYPE_DICTIONARY: return parsed as Dictionary
	return {"available": false, "reason_code": code, "ok": false,
		"error": {"code": code, "message": "Malformed native motion response."}}


func _backend_failure(response: Dictionary, fallback: String) -> Dictionary:
	var error: Variant = response.get("error", {})
	var code := String((error as Dictionary).get("code", fallback)) if typeof(error) == TYPE_DICTIONARY else fallback
	return _fail(code, "Native motion capture rejected the operation.")


func _unavailable(code: String) -> Dictionary:
	return {"schema_version": 1, "provider": "ixmnn", "available": false,
		"reason_code": code, "schema_id": SCHEMA_ID,
		"window_policies": [WINDOW_POLICY_DEFAULT],
		"tensor": {"dtype": "float32_le", "shape": [9, 100, 1], "layout": "CT1",
			"sample_count": 100, "target_hz": 50, "channels": CHANNELS.duplicate()}}


func _fail(code: String, message: String) -> Dictionary:
	_last_error = {"code": code, "message": message}
	var result := {"ok": false, "error": _last_error.duplicate(true)}
	capture_error.emit(_last_error.duplicate(true))
	return result


func _emit_state() -> void:
	state_changed.emit(snapshot())


func _version_of(node: Object) -> String:
	return String(seam.version_of(node)) if seam != null and node != null else ""
