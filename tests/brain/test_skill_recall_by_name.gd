extends SceneTree

## N10 STEP 6 -- WORDS MEET THE FLY AT THE NAME.
##
## A human confirms a name. GTE embeds it (here: the synthetic seam, the way
## test_fly_memory drives FlyRecall with no model on disk), and the SKILL
## RECORD SUMMARY -- {skill_id, name, yes, no, pack_hash} -- is filed under the
## name's sparse code. That buys two things and nothing else: a peer who cannot
## import a column can still find out this creature knows a *wave*, and the
## creature can retell what it can do. Text NEVER scores a window.
##
## What is claimed here:
##   1. Confirming a name files one record; an invalid name files none.
##   2. `recall_skills(vec)` finds it by the name's vector, nearest first, and
##      a peer's own embedder of the same word lands on the same record.
##   3. The counts it reports are the COLUMN's current ones, not the snapshot.
##   4. `knows_line()` is "[knows: wave 6/1, ...]", at most 60 characters, and
##      empty until a name is confirmed; the Qwen prompt carries it after the
##      mb line and omits it while empty.
##   5. Nothing about this path can score a window: recall is not evidence.

const SkillLessonScript := preload("res://scripts/logic/brain/learning/skill_lesson.gd")
const SkillWindowScript := preload("res://scripts/logic/brain/learning/skill_window.gd")
const QwenScript := preload("res://scripts/logic/voice/qwen.gd")
const Light := preload("res://scripts/logic/senses/learning/adapters/light_adapter.gd")
const Magnetic := preload("res://scripts/logic/senses/learning/adapters/magnetic_adapter.gd")
const Proximity := preload("res://scripts/logic/senses/learning/adapters/proximity_adapter.gd")
const Pressure := preload("res://scripts/logic/senses/learning/adapters/pressure_adapter.gd")
## (port) The hash-vector generator the frozen SkillLesson carried; test support
## now, handed in through attach_embedder() (the lesson invents no vector).
const NameHash := preload("res://tests/brain/support/name_hash_embedder.gd")

const DIR := "res://scratch/skill/lesson_windows_names"
const TOY_PACK := "res://tests/golden/ffbrain-toy-pack"

var _failures := 0
var _seq := 0


func _initialize() -> void:
	print("HEXY_TEST: N10 step 6 -- the name bridge")
	_test_confirming_a_name_files_a_record()
	_test_recall_by_the_names_vector()
	_test_counts_follow_the_column()
	_test_knows_line()
	_test_text_never_scores_a_window()
	print("=== N10 STEP 6: %s ===" % ("ALL PASS" if _failures == 0 else "%d FAILED" % _failures))
	quit(0 if _failures == 0 else 1)


func _check(condition: bool, msg: String) -> void:
	if condition:
		print("  PASS: %s" % msg)
	else:
		_failures += 1
		printerr("  FAIL: %s" % msg)


func _manifest_c6() -> Array:
	var channels: Array = []
	channels.append_array(Magnetic.channel_manifest())
	channels.append(Light.channel_manifest(false))
	channels.append(Proximity.channel_manifest())
	channels.append_array(Pressure.channel_manifest())
	return channels


func _window(seed_value: float, samples := 40) -> Dictionary:
	_seq += 1
	var channels := _manifest_c6()
	var c := channels.size()
	var values := PackedFloat32Array()
	values.resize(c * samples)
	for ch in c:
		for t in samples:
			values[ch * samples + t] = sin(float(t) * 0.3 + seed_value + float(ch) * 0.7)
	var suffix := "name-%04d" % _seq
	return SkillWindowScript.build({
		"window_id": "window-" + suffix, "session_id": "session-" + suffix,
		"trial_id": "trial-" + suffix, "recording_group_id": "group-" + suffix,
		"channels": channels, "values": values, "rate_hz": 10.0,
		"provenance": "fixture", "unit_fixture": true, "tensor_dir": DIR})


func _lesson(id := "skill-test-wave", name := "test wave") -> SkillLessonScript:
	var lesson: SkillLessonScript = SkillLessonScript.new()
	lesson.configure(id, name)
	lesson.set_mb_pack_dir_for_test(TOY_PACK)
	lesson.set_consent(true)
	lesson.attach_embedder(NameHash.new())  # (port) test-support embedder
	return lesson


# ------------------------------------------------------------ 1. one record

func _test_confirming_a_name_files_a_record() -> void:
	print("\n- a confirmed name files one record summary")
	var lesson := _lesson()
	var built := _window(0.0)
	for i in 3:
		lesson.teach(built["window"], built["values"], "yes")
	lesson.teach(_window(3.1)["window"], _window(3.1)["values"], "no")
	_check(lesson.known_skills().is_empty(), "nothing is claimed before a human says a word")
	var bad := lesson.confirm_skill_name("wave!!")
	_check(not bool(bad.get("ok", true)), "an invalid name is refused")
	_check(lesson.known_skills().is_empty(), "and files nothing")
	var ok := lesson.confirm_skill_name("wave")
	_check(bool(ok.get("ok", false)), "a valid name is confirmed")
	var known: Array = lesson.known_skills()
	_check(known.size() == 1, "exactly one record")
	var row: Dictionary = known[0]
	_check(String(row["name"]) == "wave" and String(row["skill_id"]) == "skill-test-wave",
		"under the name and the id")
	var recalled: Array = lesson.recall_skills(NameHash.synthetic_name_vector("wave"), 3)
	_check(recalled.size() >= 1 and (recalled[0] as Dictionary).has("pack_hash")
			and String(recalled[0]["pack_hash"]) == String(lesson.mb.pack_hash),
		"and the summary carries the pack it belongs to -- a name found across packs")
	_check(int(recalled[0]["yes"]) == 3 and int(recalled[0]["no"]) == 1,
		"with the yes/no counts a peer would ask to be taught by")
	lesson.confirm_skill_name("slow wave")
	_check(lesson.known_skills().size() == 1,
		"renaming REPLACES the row: one column never claims two names")
	_check(String((lesson.known_skills()[0] as Dictionary)["name"]) == "slow wave",
		"and the row carries the new name")
	lesson.free()


# ------------------------------------------------------- 2. found by the word

func _test_recall_by_the_names_vector() -> void:
	print("\n- a peer's word finds the record")
	var lesson := _lesson()
	var built := _window(0.0)
	for i in 3:
		lesson.teach(built["window"], built["values"], "yes")
	lesson.confirm_skill_name("wave")
	lesson.configure("skill-test-tap", "test tap")
	lesson.confirm_skill_name("tap")

	var rows: Array = lesson.recall_skills(NameHash.synthetic_name_vector("wave"), 2)
	_check(rows.size() == 2, "both names are in the store")
	_check(String(rows[0]["name"]) == "wave", "the queried word comes back FIRST")
	_check(float(rows[0]["similarity"]) > float(rows[1]["similarity"]),
		"and nearer in cells than the other one")
	var tap_rows: Array = lesson.recall_skills(NameHash.synthetic_name_vector("tap"), 1)
	_check(String(tap_rows[0]["name"]) == "tap", "and the other word finds the other record")

	# A "peer": a different creature embedding the same word with the same
	# public seam lands on the same code. That is the whole bridge.
	var peer := _lesson("skill-peer", "peer gesture")
	_check(peer.recall_skills(NameHash.synthetic_name_vector("wave"), 1).is_empty(),
		"a creature nobody named anything for recalls nothing")
	var embedder := SeamEmbedder.new()
	lesson.attach_embedder(embedder)
	lesson.configure("skill-test-hold", "test hold")
	lesson.confirm_skill_name("hold")
	_check(embedder.asked.has("hold"),
		"with an embedder attached, the NAME is what gets embedded -- never a window")
	var hold_rows: Array = lesson.recall_skills(embedder.embed("hold"), 1)
	_check(String(hold_rows[0]["name"]) == "hold",
		"and the same embedder finds it again")
	lesson.free()
	peer.free()


# ------------------------------------------------------- 3. counts stay live

func _test_counts_follow_the_column() -> void:
	print("\n- the counts are the column's, now, not the snapshot's")
	var lesson := _lesson()
	var built := _window(0.0)
	for i in 3:
		lesson.teach(built["window"], built["values"], "yes")
	lesson.confirm_skill_name("wave")
	var at_naming: Dictionary = lesson.known_skills()[0]
	_check(int(at_naming["yes"]) == 3, "three YES at naming time")
	for i in 3:
		lesson.teach(built["window"], built["values"], "yes")
	lesson.teach(_window(4.4)["window"], _window(4.4)["values"], "no")
	var now: Dictionary = lesson.known_skills()[0]
	_check(int(now["yes"]) == 6 and int(now["no"]) == 1,
		"a skill refined after it was named reports what it is NOW")
	lesson.free()


# --------------------------------------------------------- 4. the knows line

func _test_knows_line() -> void:
	print("\n- one more line for the prompt, sixty characters at most")
	var lesson := _lesson()
	_check(lesson.knows_line() == "",
		"empty while nothing is named: the creature claims nothing")
	var built := _window(0.0)
	for i in 6:
		lesson.teach(built["window"], built["values"], "yes")
	lesson.teach(_window(4.4)["window"], _window(4.4)["values"], "no")
	lesson.confirm_skill_name("wave")
	var line := lesson.knows_line()
	_check(line == "[knows: wave 6/1]", "one skill: '%s'" % line)
	lesson.configure("skill-test-tap", "test tap")
	for i in 3:
		lesson.teach(built["window"], built["values"], "yes")
	lesson.confirm_skill_name("tap")
	line = lesson.knows_line()
	_check(line.begins_with("[knows: wave 6/1, tap "), "two skills: '%s'" % line)
	_check(line.length() <= 60, "and it is at most 60 characters")

	for i in 12:
		lesson.configure("skill-test-%d" % i, "filler %d" % i)
		lesson.confirm_skill_name("gesture %d" % i)
	_check(lesson.knows_line().length() <= 60,
		"twelve more names later it is STILL at most 60: it truncates by whole skills")
	_check(lesson.knows_line().ends_with("]"), "and it is never a half record")

	var qwen: QwenScript = QwenScript.new()
	var with_line := qwen.ground({}, {}, "m", "h", {}, "state", "[mb ...]", "[knows: wave 6/1]")
	var mb_at := with_line.find("[mb ...]")
	var knows_at := with_line.find("[knows: wave 6/1]")
	_check(mb_at >= 0 and knows_at > mb_at,
		"the prompt carries it straight AFTER the mb line")
	var without := qwen.ground({}, {}, "m", "h", {}, "state", "[mb ...]", "")
	_check(without.find("knows") < 0, "and omits it entirely while it is empty")
	qwen.free()
	lesson.free()


# ---------------------------------------------- 5. a word is never evidence

func _test_text_never_scores_a_window() -> void:
	print("\n- a name buys a recall key and nothing else")
	var lesson := _lesson()
	var built := _window(0.0)
	lesson.teach(built["window"], built["values"], "yes")
	var before := lesson.score(built["values"])
	lesson.confirm_skill_name("wave")
	var after := lesson.score(built["values"])
	_check(absf(float(before["s"]) - float(after["s"])) < 1e-6
			and String(before["verdict"]) == String(after["verdict"])
			and int(before["matched"]) == int(after["matched"]),
		"naming the skill moved no weight and changed no verdict")
	_check(lesson.recall_skills(NameHash.synthetic_name_vector("wave"), 1).size() == 1,
		"the word bought exactly one thing: a way to find the record")
	lesson.free()


## The GTE seam, stood in for. Deterministic, 768-wide, and it records what it
## was asked to embed so the test can prove only NAMES ever reach it.
class SeamEmbedder extends RefCounted:
	var asked: Array = []

	func embed(text: String) -> PackedFloat32Array:
		asked.append(text)
		return NameHash.synthetic_name_vector(text)
