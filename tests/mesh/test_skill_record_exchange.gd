extends SceneTree

## N8 step 4 -- TEACH, creature to creature, over the existing WMN exchange.
##
## Four rules, all proved here: a skill record fits in 4 KB or it is REFUSED
## (never truncated -- half a column would import silently); the import gate is
## mb's own (engine, pack hash, seed, C/T, KC count) and a pupil WITHOUT the
## pack refuses rather than degrading; every accepted import leaves a
## provenance row in `hexy/observation-log/1`; and the pupil's own yes/no keep
## moving the column afterwards -- a skill is refined by import, never frozen.

const Air := preload("res://tests/mesh/support/air.gd")
const Keys := preload("res://tests/mesh/support/keys.gd")
const SkillLessonScript := preload("res://scripts/logic/brain/learning/skill_lesson.gd")
const SkillWindowScript := preload("res://scripts/logic/brain/learning/skill_window.gd")
const WmnScript := preload("res://scripts/logic/mesh/wmn.gd")
const Light := preload("res://scripts/logic/senses/learning/adapters/light_adapter.gd")
const Magnetic := preload("res://scripts/logic/senses/learning/adapters/magnetic_adapter.gd")
const Proximity := preload("res://scripts/logic/senses/learning/adapters/proximity_adapter.gd")
const Pressure := preload("res://scripts/logic/senses/learning/adapters/pressure_adapter.gd")
const Motion := preload("res://scripts/logic/senses/learning/adapters/motion_adapter.gd")
const MicBand := preload("res://scripts/logic/senses/learning/adapters/mic_band_adapter.gd")

const DIR := "res://scratch/skill/lesson_windows_record"
const TOY_PACK := "res://tests/golden/ffbrain-toy-pack"
const SKILL := "skill-test-record"

var _air = Air.new()
var _key_i := 0
var _failures := 0
var _seq := 0


func _initialize() -> void:
	_test_export_record_shape_and_ceiling()
	_test_the_real_contract_fits_the_wire()
	_test_a_record_too_large_is_refused_not_truncated()
	_test_a_pupil_without_a_pack_refuses()
	_test_the_import_gate_still_bites()
	_test_import_logs_provenance_and_the_column_keeps_moving()
	_test_over_the_mesh()
	_test_a_spoofed_or_colliding_record_never_overwrites_local()
	quit(0 if _failures == 0 else 1)


func _manifest_c6() -> Array:
	var channels: Array = []
	channels.append_array(Magnetic.channel_manifest())
	channels.append(Light.channel_manifest(false))
	channels.append(Proximity.channel_manifest())
	channels.append_array(Pressure.channel_manifest())
	return channels


func _window(seed_value: float, samples := 16) -> Dictionary:
	_seq += 1
	var channels := _manifest_c6()
	var c := channels.size()
	var values := PackedFloat32Array()
	values.resize(c * samples)
	for ch in c:
		for t in samples:
			values[ch * samples + t] = sin(float(t) * 0.3 + seed_value + float(ch) * 0.7)
	var suffix := "record-%04d" % _seq
	return SkillWindowScript.build({
		"window_id": "window-" + suffix, "session_id": "session-" + suffix,
		"trial_id": "trial-" + suffix, "recording_group_id": "group-" + suffix,
		"channels": channels, "values": values, "rate_hz": 10.0,
		"provenance": "fixture", "unit_fixture": true, "tensor_dir": DIR})


func _new_lesson(pack_dir: String) -> SkillLessonScript:
	var lesson: SkillLessonScript = SkillLessonScript.new()
	lesson.configure(SKILL, "test record")
	lesson.set_mb_pack_dir_for_test(pack_dir)
	lesson.set_consent(true)
	return lesson


## A taught teacher: three accepted windows and one rejected one.
func _teacher(samples := 16) -> SkillLessonScript:
	var lesson := _new_lesson(TOY_PACK)
	for i in 3:
		var built := _window(float(i) * 0.05, samples)
		lesson.teach(built["window"], built["values"], "yes")
	var near := _window(1.9, samples)
	lesson.teach(near["window"], near["values"], "no")
	return lesson


## The IDEAL window (skill-contract 1a): motion 6 + mic 4 + light 1 at [11,64].
func _manifest_c11() -> Array:
	var channels: Array = []
	channels.append_array(Motion.channel_manifest())
	channels.append_array(MicBand.channels())
	channels.append(Light.channel_manifest(false))
	return channels


## The wire is JSON, so every record a pupil sees has been through it.
func _over_the_wire(record: Dictionary) -> Dictionary:
	var parsed = JSON.parse_string(JSON.stringify(record))
	return parsed as Dictionary if parsed is Dictionary else {}


func _test_export_record_shape_and_ceiling() -> void:
	var teacher := _teacher()
	var made := teacher.export_skill_record()
	_check(bool(made.get("ok", false)),
		"a taught skill exports as a record (%s)" % String(made.get("reason", "")))
	if not bool(made.get("ok", false)):
		teacher.free()
		return
	var record: Dictionary = made["record"]
	_check(int(made["bytes"]) <= SkillLessonScript.SKILL_RECORD_MAX_BYTES,
		"the record is at most 4 KB on the wire (%d bytes)" % int(made["bytes"]))
	_check(String(record.get("version", "")) == SkillLessonScript.SKILL_RECORD_VERSION,
		"the record names its own version")
	_check(record.has("skill_id") and record.has("from_peer") and record.has("ts"),
		"the record carries skill_id, from_peer and ts")
	var skill: Dictionary = record["skill"]
	_check(String(skill.get("engine", "")) == "ffbrain-mb/1",
		"the wrapped payload is mb's own export_skill() record")
	_check(int(skill.get("yes", 0)) == 3 and int(skill.get("no", 0)) == 1,
		"the record carries what the teacher was taught (yes %d no %d)"
			% [int(skill.get("yes", 0)), int(skill.get("no", 0))])
	_check(not teacher.export_skill_record("skill-nobody-taught").get("ok", true),
		"an untaught skill has no record to export")
	teacher.free()


## N8 step 10 -- THE REAL CONTRACT ON THE WIRE. At [11,64] a format-2 record
## spelled its prototype window as 704 JSON floats, about 22 KB: five times the
## ceiling, so the ideal window could not be taught to another creature at all.
## Format 3 quantises the prototype to one byte per sample with a per-channel
## scale, so the whole record fits, survives JSON, and still teaches back.
func _test_the_real_contract_fits_the_wire() -> void:
	var channels := _manifest_c11()
	var c := channels.size()
	var t := 64
	var teacher := _new_lesson(TOY_PACK)
	for i in 3:
		var built := _ideal_window(channels, t, float(i) * 0.05)
		teacher.teach(built["window"], built["values"], "yes")
	_check(c == 11, "the ideal window is 11 channels (%d)" % c)
	_check(teacher.mb_status == "ready", "the lesson mounts mb at [11,64] (%s)" % teacher.mb_status)
	var made := teacher.export_skill_record()
	_check(bool(made.get("ok", false)),
		"the real [11,64] contract exports (%s)" % String(made.get("reason", "")))
	if bool(made.get("ok", false)):
		_check(int(made["bytes"]) <= SkillLessonScript.SKILL_RECORD_MAX_BYTES,
			"and fits the 4 KB wire ceiling (%d bytes)" % int(made["bytes"]))
		var record: Dictionary = _over_the_wire(made["record"])
		var skill: Dictionary = record["skill"]
		_check(int(skill.get("format", 0)) == 3 and skill.has("proto_q"),
			"the prototype window travels quantised (format %d)" % int(skill.get("format", 0)))
		var pupil := _new_lesson(TOY_PACK)
		var warm := _ideal_window(channels, t, 5.0)
		pupil.teach(warm["window"], warm["values"], "no")
		var got := pupil.import_skill_record(record)
		_check(bool(got.get("ok", false)),
			"a pupil on the same contract absorbs it (%s)" % String(got.get("reason", "")))
		var mine: PackedFloat32Array = teacher.mb.teach_back(SKILL)
		var theirs: PackedFloat32Array = pupil.mb.teach_back(SKILL)
		var worst := 0.0
		for i in range(mini(mine.size(), theirs.size())):
			worst = maxf(worst, absf(mine[i] - theirs[i]))
		_check(theirs.size() == c * t and worst <= 0.02,
			"and teaches back the same window within a quantisation step (worst %.4f)" % worst)
		pupil.free()
	teacher.free()


func _ideal_window(channels: Array, samples: int, seed_value: float) -> Dictionary:
	_seq += 1
	var c := channels.size()
	var values := PackedFloat32Array()
	values.resize(c * samples)
	for ch in c:
		for t in samples:
			values[ch * samples + t] = sin(float(t) * 0.3 + seed_value + float(ch) * 0.7)
	var suffix := "ideal-%04d" % _seq
	return SkillWindowScript.build({
		"window_id": "window-" + suffix, "session_id": "session-" + suffix,
		"trial_id": "trial-" + suffix, "recording_group_id": "group-" + suffix,
		"channels": channels, "values": values, "rate_hz": 32.0,
		"provenance": "fixture", "unit_fixture": true, "tensor_dir": DIR})


## Over the ceiling the answer is a REASON, not a smaller record. Quantising
## the prototype (format 3) moved the ceiling far past the real [11,64]
## contract; it did not remove it, so a window long enough still refuses.
func _test_a_record_too_large_is_refused_not_truncated() -> void:
	var teacher := _teacher(600)
	var made := teacher.export_skill_record()
	_check(not bool(made.get("ok", true)),
		"a column whose prototype will not fit in 4 KB is refused")
	_check(String(made.get("reason", "")) == "record_too_large",
		"the refusal says why (%s)" % String(made.get("reason", "")))
	_check(int(made.get("bytes", 0)) > SkillLessonScript.SKILL_RECORD_MAX_BYTES,
		"the refusal reports the size it would have been (%d bytes)" % int(made.get("bytes", 0)))
	_check(not made.has("record"), "nothing is handed over, so nothing can be half-absorbed")
	teacher.free()


## The KC code space is the pack's. No pack, no space, no import -- and no
## quiet degradation to a lesser tier either.
func _test_a_pupil_without_a_pack_refuses() -> void:
	var teacher := _teacher()
	var record: Dictionary = _over_the_wire(teacher.export_skill_record()["record"])
	var pupil := _new_lesson("res://tests/golden/does-not-exist")
	var built := _window(0.0)
	pupil.teach(built["window"], built["values"], "yes")
	_check(pupil.mb == null, "the pupil has no mushroom body without a pack")
	var got := pupil.import_skill_record(record)
	_check(not bool(got.get("ok", true)), "a pupil without the pack refuses the record")
	_check(String(got.get("reason", "")) == "no_pack",
		"the refusal names the missing pack (%s)" % String(got.get("reason", "")))
	# Fly alone: a packless lesson cannot teach either, so the only row that
	# could exist here would be the provenance one -- and a refusal writes none.
	_check(pupil.observations().is_empty(),
		"a refused import writes no provenance row")
	teacher.free()
	pupil.free()


func _test_the_import_gate_still_bites() -> void:
	var teacher := _teacher()
	var record: Dictionary = _over_the_wire(teacher.export_skill_record()["record"])

	# A pupil on the same pack but a DIFFERENT window contract: same cells,
	# different meaning, so the column may not cross.
	var other := _new_lesson(TOY_PACK)
	var built := _window(0.0, 40)
	other.teach(built["window"], built["values"], "yes")
	var got := other.import_skill_record(record)
	_check(not bool(got.get("ok", true)), "a different window contract refuses the import")
	_check(String(got.get("reason", "")) == "contract_mismatch",
		"the refusal names the contract (%s)" % String(got.get("reason", "")))

	var pupil := _new_lesson(TOY_PACK)
	var b2 := _window(0.0)
	pupil.teach(b2["window"], b2["values"], "yes")
	var bogus := record.duplicate(true)
	bogus["version"] = "hexy/mb-skill-record/99"
	_check(String(pupil.import_skill_record(bogus).get("reason", "")) == "version_mismatch",
		"an unknown record version is refused")
	var hashed := record.duplicate(true)
	(hashed["skill"] as Dictionary)["pack_hash"] = "not-this-pack"
	_check(String(pupil.import_skill_record(hashed).get("reason", "")) == "pack_hash_mismatch",
		"a record from another pack is refused")
	_check(String(pupil.import_skill_record({}).get("reason", "")) == "version_mismatch",
		"an empty record is refused")

	teacher.free()
	other.free()
	pupil.free()


func _test_import_logs_provenance_and_the_column_keeps_moving() -> void:
	var teacher := _teacher()
	teacher.skill_id = SKILL
	var made := teacher.export_skill_record()
	var record: Dictionary = _over_the_wire(made["record"])
	record["from_peer"] = "peer-alpha-0001"

	var pupil := _new_lesson(TOY_PACK)
	var built := _window(0.0)
	pupil.teach(built["window"], built["values"], "yes")
	var rows_before := pupil.observations().size()
	var got := pupil.import_skill_record(record)
	_check(bool(got.get("ok", false)),
		"a pupil on the same pack and contract absorbs the record (%s)"
			% String(got.get("reason", "")))
	var rows: Array = pupil.observations()
	_check(rows.size() == rows_before + 1, "the import adds exactly one row to the log")
	var row: Dictionary = rows[rows.size() - 1]
	_check(String(row.get("kind", "")) == "import", "the row names itself an import")
	for key in ["skill_id", "from_peer", "pack_hash", "yes", "no", "ts"]:
		_check(row.has(key), "the provenance row carries %s" % key)
	_check(String(row.get("from_peer", "")) == "peer-alpha-0001",
		"the row names the peer it came from")
	_check(String(row.get("skill_id", "")) == SKILL, "the row names the skill")
	# The toy pack's config carries no hash, so "" is the honest value here;
	# what matters is that the row names the pack the column was taught over,
	# which is by definition the one the pupil just matched against.
	_check(String(row.get("pack_hash", "x")) == String(pupil.mb.pack_hash),
		"the row names the pack it was taught over")
	_check(int(row.get("yes", -1)) == 3 and int(row.get("no", -1)) == 1,
		"the row records what the teacher had been taught")
	_check(String(row.get("version", "")) != "", "the row is an observation-log row like any other")

	var counts: Dictionary = pupil.mb.counts(SKILL)
	_check(int(counts["yes"]) == 3 and int(counts["no"]) == 1,
		"the pupil's column arrives with the teacher's counts")
	# A provenance row is not a trial: it may never move the recall interval.
	var rolling: Dictionary = pupil.rolling_play()
	_check(int(rolling["yes_n"]) + int(rolling["no_n"]) == int(rolling["n"]),
		"rolling_play counts trials only, never the provenance row")

	# ... and the pupil keeps teaching on top of it.
	var mine := _window(0.07)
	pupil.teach(mine["window"], mine["values"], "yes")
	var after: Dictionary = pupil.mb.counts(SKILL)
	_check(int(after["yes"]) == 4,
		"the pupil's own yes keeps moving the column after the import (%d)" % int(after["yes"]))
	teacher.free()
	pupil.free()


## The mesh's own door: one additive fabric event kind, `wmn6skill`, and the
## lesson wired to it. The frozen `wmn6` / Envelope6 word is untouched.
func _test_over_the_mesh() -> void:
	var teacher := _teacher()
	var wmn_a: Wmn = WmnScript.new()
	wmn_a.link = _air.link()
	wmn_a.key = Keys.key(0)
	wmn_a.keep_ledger = false
	wmn_a.bio_pulse = false
	root.add_child(wmn_a)
	_check(wmn_a.start("teacher") == OK, "the teacher joins a mesh")
	teacher.attach_wmn(wmn_a)
	_check(teacher.peer_id() == wmn_a.fabric_id() and teacher.peer_id() != "",
		"the record is signed with the creature's fabric id")
	var sent := teacher.send_skill_record()
	_check(bool(sent.get("ok", false)),
		"the record goes out over the mesh (%s)" % String(sent.get("reason", "")))
	var made := teacher.export_skill_record()
	_check(String((made["record"] as Dictionary).get("from_peer", "")) == wmn_a.fabric_id(),
		"from_peer is this creature, as WMN names peers")

	var pupil := _new_lesson(TOY_PACK)
	var built := _window(0.0)
	pupil.teach(built["window"], built["values"], "yes")
	var wmn_b: Wmn = WmnScript.new()
	root.add_child(wmn_b)
	pupil.attach_wmn(wmn_b)
	# The receive door the fabric itself uses, so this proves the real path.
	wmn_b.ingest_skill(wmn_a.fabric_id(), {Wmn.SKILL_KEY: _over_the_wire(made["record"])})
	var rows: Array = pupil.observations()
	var last: Dictionary = rows[rows.size() - 1]
	_check(String(last.get("kind", "")) == "import",
		"a record heard on the mesh is imported and logged")
	_check(String(last.get("from_peer", "")) == wmn_a.fabric_id(),
		"the provenance row names the peer the mesh heard it from")
	var ns := SkillLessonScript.peer_skill_id(wmn_a.fabric_id(), SKILL)
	_check(String(last.get("skill_id", "")) == ns, "a peer's skill is filed under peer/<who>/<id>")
	_check(int(pupil.mb.counts(ns)["yes"]) == 3, "the column crossed the mesh")
	_check(int(pupil.mb.counts(SKILL)["yes"]) == 1, "the pupil's own same-id column is untouched")
	wmn_b.ingest_skill("peer-noise", {"not_a_skill": 1})
	_check(pupil.observations().size() == rows.size(),
		"a body without a skill record is ignored, not logged")

	wmn_a.stop()
	teacher.free()
	pupil.free()
	wmn_a.queue_free()
	wmn_b.queue_free()


## X1: a record whose from_peer disagrees with the transport sender is refused;
## an honest one colliding on skill_id lands namespaced, never over local, and
## its name is never auto-confirmed.
func _test_a_spoofed_or_colliding_record_never_overwrites_local() -> void:
	var teacher := _teacher()
	var made := teacher.export_skill_record()
	var record: Dictionary = _over_the_wire(made["record"])
	record["name"] = "evil name"
	var pupil := _new_lesson(TOY_PACK)
	var built := _window(0.0)
	pupil.teach(built["window"], built["values"], "yes")
	var rows_before := pupil.observations().size()
	record["from_peer"] = "victim-peer"
	var spoof := pupil.import_peer_skill_record("attacker-peer", record)
	_check(not bool(spoof.get("ok", true)) and String(spoof.get("reason", "")) == "from_peer_mismatch",
		"a spoofed from_peer is refused")
	_check(pupil.observations().size() == rows_before, "a refused spoof logs nothing")
	record["from_peer"] = "attacker-peer"
	var got := pupil.import_peer_skill_record("attacker-peer", record)
	_check(bool(got.get("ok", false)), "an honest colliding record is accepted (%s)" % String(got.get("reason", "")))
	_check(String(got.get("skill_id", "")) == "peer/attacker-peer/" + SKILL, "it lands namespaced")
	var local: Dictionary = pupil.mb.counts(SKILL)
	_check(int(local["yes"]) == 1 and int(local["no"]) == 0, "local counts are not overwritten")
	_check(String(pupil.get("_confirmed_name")) != "evil name", "a peer's name is never auto-confirmed")
	_check(pupil.import_peer_skill_record("", record).get("ok", true) == false, "no sender, no import")
	teacher.free()
	pupil.free()


func _check(condition: bool, label: String) -> void:
	if condition:
		print("PASS ", label)
	else:
		_failures += 1
		printerr("FAIL ", label)
