class_name LearningStore
extends RefCounted

## App-private candidate and active-revision persistence. Active pointers are
## replaced only after candidate, evaluation and artifact checks have passed.

const Contracts := preload("res://scripts/logic/brain/learning/contracts.gd")
## (port) The frozen file also preloaded core/safe_write.gd and never used it:
## this store writes through its own tmp + rename (_write_json_atomic). The
## unused preload is cut; nothing else changed.
const DEFAULT_ROOT := "user://learning/v1"

var _root := DEFAULT_ROOT


func _init(root_path: String = DEFAULT_ROOT) -> void:
	_root = root_path.trim_suffix("/")


func root_path() -> String:
	return _root


func save_evidence(evidence: Dictionary) -> Dictionary:
	var error := Contracts.validate_evidence(evidence)
	if error != "":
		return _error(error)
	var skill_dir := _skill_dir(String(evidence["skill_id"]))
	if skill_dir.is_empty():
		return _error("invalid_skill_id")
	var index_path := skill_dir.path_join("examples/index.json")
	var loaded := _read_json(index_path)
	var records: Array = []
	if bool(loaded.get("ok", false)):
		var value: Variant = loaded.get("value", [])
		if typeof(value) != TYPE_ARRAY:
			return _error("invalid_evidence_index")
		records = (value as Array).duplicate(true)
	elif String(loaded.get("error", "")) != "not_found":
		return loaded
	var replaced := false
	for index in records.size():
		if String((records[index] as Dictionary).get("evidence_id", "")) == String(evidence["evidence_id"]):
			if Contracts.snapshot_hash(records[index]) != Contracts.snapshot_hash(evidence):
				return _error("evidence_id_collision")
			replaced = true
			break
	if not replaced:
		records.append(evidence.duplicate(true))
	if not _write_json_atomic(index_path, records):
		return _error("persistence_failure")
	return {"ok": true}


func load_evidence(skill_id: String) -> Dictionary:
	var skill_dir := _skill_dir(skill_id)
	if skill_dir.is_empty():
		return _error("invalid_skill_id")
	var loaded := _read_json(skill_dir.path_join("examples/index.json"))
	if not bool(loaded.get("ok", false)):
		if String(loaded.get("error", "")) == "not_found":
			return {"ok": true, "records": [], "rejects": 0}
		return loaded
	if typeof(loaded.get("value", null)) != TYPE_ARRAY:
		return _error("invalid_evidence_index")
	var records: Array = []
	var rejects := 0
	for value in loaded["value"] as Array:
		if typeof(value) != TYPE_DICTIONARY or Contracts.validate_evidence(value as Dictionary) != "":
			rejects += 1
			continue
		records.append((value as Dictionary).duplicate(true))
	return {"ok": true, "records": records, "rejects": rejects}


func save_snapshot(snapshot: Dictionary, evidence_by_id: Dictionary) -> Dictionary:
	var error := Contracts.validate_snapshot(snapshot, evidence_by_id)
	if error != "":
		return _error(error)
	var path := _skill_dir(String(snapshot["skill_id"])).path_join(
		"snapshots/%s.json" % String(snapshot["snapshot_id"]))
	return {"ok": true} if _write_json_atomic(path, snapshot) else _error("persistence_failure")


func load_snapshot(skill_id: String, snapshot_id: String) -> Dictionary:
	if not Contracts.safe_id(skill_id):
		return _error("invalid_skill_id")
	if not Contracts.safe_id(snapshot_id):
		return _error("invalid_snapshot_id")
	return _read_json(_skill_dir(skill_id).path_join("snapshots/%s.json" % snapshot_id))


func save_candidate(candidate: Dictionary) -> Dictionary:
	var error := Contracts.validate_candidate(candidate)
	if error != "":
		return _error(error)
	var path := _candidate_path(String(candidate["skill_id"]), String(candidate["candidate_id"]))
	if path.is_empty():
		return _error("invalid_candidate_path")
	return {"ok": true} if _write_json_atomic(path, candidate) else _error("persistence_failure")


func load_candidate(skill_id: String, candidate_id: String) -> Dictionary:
	var path := _candidate_path(skill_id, candidate_id)
	if path.is_empty():
		return _error("invalid_candidate_path")
	var loaded := _read_json(path)
	if not bool(loaded.get("ok", false)):
		return loaded
	if typeof(loaded.get("value", null)) != TYPE_DICTIONARY:
		return _error("invalid_candidate")
	var error := Contracts.validate_candidate(loaded["value"])
	return _error(error) if error != "" else loaded


func reconcile_interrupted_candidates() -> Dictionary:
	if not DirAccess.dir_exists_absolute(_root):
		return {"ok": true, "interrupted": 0}
	var interrupted := 0
	var failures: Array[String] = []
	var root_dir := DirAccess.open(_root)
	if root_dir == null:
		return _error("read_failure")
	for skill_id in root_dir.get_directories():
		if not Contracts.safe_id(skill_id):
			continue
		var candidates_path := _root.path_join(skill_id).path_join("candidates")
		var candidates_dir := DirAccess.open(candidates_path)
		if candidates_dir == null:
			continue
		for candidate_id in candidates_dir.get_directories():
			var loaded := load_candidate(skill_id, candidate_id)
			if not bool(loaded.get("ok", false)):
				failures.append("%s/%s:%s" % [skill_id, candidate_id,
					String(loaded.get("error", "load_failure"))])
				continue
			var candidate: Dictionary = loaded["value"]
			if String(candidate.get("state", "")) != "training":
				continue
			candidate["state"] = "failed"
			candidate["error"] = {"code": "interrupted_restart",
				"message": "In-memory native job ownership ended before completion."}
			candidate["interrupted_at_usec"] = Time.get_ticks_usec()
			var saved := save_candidate(candidate)
			if bool(saved.get("ok", false)):
				interrupted += 1
			else:
				failures.append("%s/%s:%s" % [skill_id, candidate_id,
					String(saved.get("error", "save_failure"))])
	if not failures.is_empty():
		return {"ok": false, "error": "reconciliation_failure", "interrupted": interrupted,
			"failures": failures}
	return {"ok": true, "interrupted": interrupted, "failures": []}


func save_evaluation(skill_id: String, candidate_id: String, report: Dictionary) -> Dictionary:
	var candidate_path := _candidate_path(skill_id, candidate_id)
	if candidate_path.is_empty() or not Contracts.safe_id(String(report.get("evaluation_id", ""))):
		return _error("invalid_evaluation_path")
	var directory := candidate_path.get_base_dir()
	var path := directory.path_join("evaluations/%s.json" % String(report["evaluation_id"]))
	return {"ok": true} if _write_json_atomic(path, report) else _error("persistence_failure")


func load_evaluation(skill_id: String, candidate_id: String, evaluation_id: String) -> Dictionary:
	var candidate_path := _candidate_path(skill_id, candidate_id)
	if candidate_path.is_empty() or not Contracts.safe_id(evaluation_id):
		return _error("invalid_evaluation_path")
	return _read_json(candidate_path.get_base_dir().path_join("evaluations/%s.json" % evaluation_id))


func activate(candidate: Dictionary, report: Dictionary) -> Dictionary:
	var candidate_error := Contracts.validate_candidate(candidate)
	if candidate_error != "":
		return _error(candidate_error)
	if String(candidate.get("state", "")) != "evaluated" or not bool(report.get("accepted", false)):
		return _error("candidate_not_accepted")
	if String(report.get("version", "")) != Contracts.V_EVALUATION \
			or String(report.get("candidate_id", "")) != String(candidate["candidate_id"]) \
			or String(report.get("revision_id", "")) != String(candidate["revision_id"]):
		return _error("evaluation_candidate_mismatch")
	for key in ["artifact_hash", "feature_manifest_hash", "model_manifest_hash"]:
		if String(report.get(key, "")) != String(candidate.get(key, "")):
			return _error("evaluation_%s_mismatch" % key)
	var artifact_path := String(candidate.get("artifact_path", ""))
	if not FileAccess.file_exists(artifact_path):
		return _error("artifact_unavailable")
	var actual_hash := FileAccess.get_sha256(artifact_path)
	if actual_hash.is_empty() or actual_hash != String(candidate.get("artifact_hash", "")):
		return _error("artifact_hash_mismatch")
	var revision_dir := _skill_dir(String(candidate["skill_id"])).path_join(
		"revisions/%s" % String(candidate["revision_id"]))
	var owned_artifact := revision_dir.path_join("inference.mnn")
	if ProjectSettings.globalize_path(artifact_path) == ProjectSettings.globalize_path(owned_artifact):
		return _error("candidate_artifact_not_staged")
	if FileAccess.file_exists(owned_artifact):
		if FileAccess.get_sha256(owned_artifact) != actual_hash:
			return _error("immutable_revision_collision")
	elif not _copy_file_verified(artifact_path, owned_artifact, actual_hash):
		return _error("artifact_install_failure")
	var pointer := {
		"version": Contracts.V_ACTIVE,
		"skill_id": String(candidate["skill_id"]),
		"revision_id": String(candidate["revision_id"]),
		"candidate_id": String(candidate["candidate_id"]),
		"artifact_path": owned_artifact,
		"artifact_hash": String(candidate["artifact_hash"]),
		"feature_manifest_hash": String(candidate["feature_manifest_hash"]),
		"model_manifest_hash": String(candidate["model_manifest_hash"]),
		"evaluation_id": String(report["evaluation_id"]),
		"activated_at_usec": Time.get_ticks_usec(),
	}
	var pointer_error := Contracts.validate_active(pointer)
	if pointer_error != "":
		return _error(pointer_error)
	var skill_dir := _skill_dir(String(candidate["skill_id"]))
	var pair_error := _write_active_pointer(skill_dir, pointer)
	if pair_error != "":
		return _error(pair_error)
	return {"ok": true, "active": pointer.duplicate(true)}


func _copy_file_verified(source_path: String, destination_path: String, expected_hash: String) -> bool:
	if DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(destination_path.get_base_dir())) != OK:
		return false
	var source := FileAccess.open(source_path, FileAccess.READ)
	if source == null:
		return false
	var temporary := "%s.tmp" % destination_path
	var destination := FileAccess.open(temporary, FileAccess.WRITE)
	if destination == null:
		return false
	while source.get_position() < source.get_length():
		var remaining := source.get_length() - source.get_position()
		destination.store_buffer(source.get_buffer(mini(1_048_576, remaining)))
	destination.flush()
	destination.close()
	source.close()
	if FileAccess.get_sha256(temporary) != expected_hash:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(temporary))
		return false
	return DirAccess.rename_absolute(ProjectSettings.globalize_path(temporary),
		ProjectSettings.globalize_path(destination_path)) == OK


func load_active(skill_id: String) -> Dictionary:
	var skill_dir := _skill_dir(skill_id)
	if skill_dir.is_empty():
		return _error("invalid_skill_id")
	return _load_valid_active(skill_dir.path_join("active.json"))


func rollback(skill_id: String) -> Dictionary:
	var skill_dir := _skill_dir(skill_id)
	if skill_dir.is_empty():
		return _error("invalid_skill_id")
	var prior := _load_valid_active(skill_dir.path_join("previous_active.json"))
	if not bool(prior.get("ok", false)):
		return prior
	var active_path := skill_dir.path_join("active.json")
	var previous_path := skill_dir.path_join("previous_active.json")
	var current := _read_json(active_path)
	var have_current := bool(current.get("ok", false))
	if not _write_pointer_pair(active_path, previous_path, prior["value"], current.get("value"), have_current):
		return _error("active_pointer_failure")
	return {"ok": true, "active": (prior["value"] as Dictionary).duplicate(true)}


func _load_valid_active(path: String) -> Dictionary:
	var loaded := _read_json(path)
	if not bool(loaded.get("ok", false)):
		return loaded
	if typeof(loaded.get("value", null)) != TYPE_DICTIONARY:
		return _error("invalid_active_pointer")
	var pointer: Dictionary = loaded["value"]
	var error := Contracts.validate_active(pointer)
	if error != "":
		return _error(error)
	var artifact_path := String(pointer["artifact_path"])
	if not FileAccess.file_exists(artifact_path):
		return _error("artifact_unavailable")
	if FileAccess.get_sha256(artifact_path) != String(pointer["artifact_hash"]):
		return _error("artifact_hash_mismatch")
	return {"ok": true, "value": pointer.duplicate(true)}


func _skill_dir(skill_id: String) -> String:
	return _root.path_join(skill_id) if Contracts.safe_id(skill_id) else ""


func _candidate_path(skill_id: String, candidate_id: String) -> String:
	if not Contracts.safe_id(skill_id) or not Contracts.safe_id(candidate_id):
		return ""
	return _root.path_join(skill_id).path_join("candidates/%s/manifest.json" % candidate_id)


## Writes the active/previous_active pointer pair as one step, so callers
## never leave the pair half-written from two independent calls. `previous`
## is skipped when `have_previous` is false (nothing to preserve yet).
func _write_pointer_pair(active_path: String, previous_path: String, new_active: Variant, new_previous: Variant, have_previous: bool) -> bool:
	if have_previous and not _write_json_atomic(previous_path, new_previous):
		return false
	return _write_json_atomic(active_path, new_active)


func _write_active_pointer(skill_dir: String, pointer: Dictionary) -> String:
	var active_path := skill_dir.path_join("active.json")
	var previous_path := skill_dir.path_join("previous_active.json")
	var current := _read_json(active_path)
	var have_current := bool(current.get("ok", false))
	if not _write_pointer_pair(active_path, previous_path, pointer, current.get("value"), have_current):
		return "active_pointer_failure"
	return ""


func _write_json_atomic(path: String, value: Variant) -> bool:
	var directory := path.get_base_dir()
	if DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(directory)) != OK:
		return false
	var temporary := "%s.tmp" % path
	var file := FileAccess.open(temporary, FileAccess.WRITE)
	if file == null:
		return false
	file.store_string(JSON.stringify(value, "  "))
	file.flush()
	file.close()
	var absolute_path := ProjectSettings.globalize_path(path)
	var absolute_temporary := ProjectSettings.globalize_path(temporary)
	var backup := "%s.replace" % absolute_path
	if FileAccess.file_exists(backup):
		DirAccess.remove_absolute(backup)
	if FileAccess.file_exists(absolute_path):
		if DirAccess.rename_absolute(absolute_path, backup) != OK:
			DirAccess.remove_absolute(absolute_temporary)
			return false
	if DirAccess.rename_absolute(absolute_temporary, absolute_path) != OK:
		if FileAccess.file_exists(backup):
			DirAccess.rename_absolute(backup, absolute_path)
		return false
	if FileAccess.file_exists(backup):
		DirAccess.remove_absolute(backup)
	return true


func _read_json(path: String) -> Dictionary:
	var absolute_path := ProjectSettings.globalize_path(path)
	var backup := "%s.replace" % absolute_path
	if not FileAccess.file_exists(absolute_path) and FileAccess.file_exists(backup):
		if DirAccess.rename_absolute(backup, absolute_path) != OK:
			return _error("interrupted_write_recovery_failed")
	if not FileAccess.file_exists(path):
		return _error("not_found")
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return _error("read_failure")
	var parsed: Variant = JSON.parse_string(file.get_as_text())
	if parsed == null:
		return _error("invalid_json")
	return {"ok": true, "value": parsed}


func _error(code: String) -> Dictionary:
	return {"ok": false, "error": code}
