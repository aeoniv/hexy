extends SceneTree

## N10 STEP 8 -- THE CREATURE RETELLS.
##
## A recognised window is not only a verdict, it is a MOMENT. It is filed under
## the window's own KC code -- the cells, not the words -- so what recalls it
## later is feeling something similar, not being told a name. `explain()` grows
## `last_seen` off the same store; the store is capped at 256 and drops the
## least recently used.
##
## What is claimed here:
##   1. Each recognised score adds exactly one episode carrying {name, ts, s}.
##      Unsure adds none.
##   2. A window that feels like a stored one recalls it; a window that does
##      not is further away in Hamming bits.
##   3. `mb.explain()` carries `last_seen` once the store is attached, and 0
##      before -- purely additive, and a pure read.
##   4. The cap holds at 256 and the LEAST RECENTLY USED entry is the one that
##      goes.
##   5. The code path is the KC bag's, converted whole: no embedding, no text.

const SkillLessonScript := preload("res://scripts/logic/brain/learning/skill_lesson.gd")
const SkillWindowScript := preload("res://scripts/logic/brain/learning/skill_window.gd")
const FlyRecallScript := preload("res://scripts/logic/brain/fly_recall.gd")
const FlyHashScript := preload("res://scripts/logic/brain/fly_hash.gd")
const Light := preload("res://scripts/logic/senses/learning/adapters/light_adapter.gd")
const Magnetic := preload("res://scripts/logic/senses/learning/adapters/magnetic_adapter.gd")
const Proximity := preload("res://scripts/logic/senses/learning/adapters/proximity_adapter.gd")
const Pressure := preload("res://scripts/logic/senses/learning/adapters/pressure_adapter.gd")

const DIR := "res://scratch/skill/lesson_windows_episodic"
const TOY_PACK := "res://tests/golden/ffbrain-toy-pack"

var _failures := 0
var _seq := 0


func _initialize() -> void:
	print("HEXY_TEST: N10 step 8 -- episodic recall")
	_test_each_recognized_is_one_episode()
	_test_feeling_similar_recalls_the_moment()
	_test_explain_grows_last_seen()
	_test_cap_and_lru()
	_test_code_conversion()
	print("=== N10 STEP 8: %s ===" % ("ALL PASS" if _failures == 0 else "%d FAILED" % _failures))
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
	var suffix := "episodic-%04d" % _seq
	return SkillWindowScript.build({
		"window_id": "window-" + suffix, "session_id": "session-" + suffix,
		"trial_id": "trial-" + suffix, "recording_group_id": "group-" + suffix,
		"channels": channels, "values": values, "rate_hz": 10.0,
		"provenance": "fixture", "unit_fixture": true, "tensor_dir": DIR})


func _taught_lesson(name := "shadow wave") -> SkillLessonScript:
	var lesson: SkillLessonScript = SkillLessonScript.new()
	lesson.configure("skill-test-episodic", name)
	lesson.set_mb_pack_dir_for_test(TOY_PACK)
	lesson.set_consent(true)
	return lesson


# --------------------------------------------------------- 1. one per moment

func _test_each_recognized_is_one_episode() -> void:
	print("\n- one recognised window, one episode")
	var lesson := _taught_lesson()
	var built := _window(0.0)
	for i in 4:
		lesson.teach(built["window"], built["values"], "yes")
	var before: int = lesson.episodes().size()
	var scored := lesson.score(built["values"])
	_check(String(scored.get("verdict", "")) == "recognized", "the fly recognises it")
	var eps: Array = lesson.episodes()
	_check(eps.size() == before + 1, "exactly one episode was filed")
	var e: Dictionary = eps[eps.size() - 1]
	var meta: Dictionary = e.get("meta", {}) as Dictionary
	_check(String(meta.get("name", "")) == "shadow wave", "the episode carries the NAME")
	_check(absf(float(meta.get("s", -1.0)) - float(scored["s"])) < 1e-6,
		"and the fly's own s")
	_check(int(e.get("t", 0)) > 0, "and WHEN it happened")
	var n: int = lesson.episodes().size()
	lesson.score(_window(3.1)["values"])
	_check(lesson.episodes().size() == n,
		"an unsure window files nothing: there was no moment to remember")
	lesson.free()


# --------------------------------------------------- 2. feeling recalls when

func _test_feeling_similar_recalls_the_moment() -> void:
	print("\n- feeling something similar recalls when it last happened")
	var lesson := _taught_lesson()
	var built := _window(0.0)
	for i in 4:
		lesson.teach(built["window"], built["values"], "yes")
	lesson.score(built["values"])
	var seen := lesson.last_seen(built["values"])
	_check(not seen.is_empty(), "the same feeling finds the episode")
	_check(String(seen.get("name", "")) == "shadow wave" and int(seen.get("ts", 0)) > 0,
		"and it answers with the name and the timestamp")
	_check(float(seen.get("similarity", 0.0)) > 0.9,
		"the same window is (near) the same cells")
	var stranger := lesson.last_seen(_window(3.1)["values"])
	_check(stranger.is_empty()
			or float(stranger.get("similarity", 1.0)) < float(seen.get("similarity", 0.0)),
		"a window that feels nothing like it is further away in cells")
	lesson.free()


# ------------------------------------------------------------ 3. last_seen

func _test_explain_grows_last_seen() -> void:
	print("\n- explain() grows last_seen, and only while a store is attached")
	var lesson := _taught_lesson()
	var built := _window(0.0)
	for i in 4:
		lesson.teach(built["window"], built["values"], "yes")
	var fresh: Dictionary = lesson.mb.explain("skill-test-episodic", built["values"])
	_check(fresh.has("last_seen"), "explain() always carries the key")
	_check(int(fresh["last_seen"]) == 0,
		"with nothing recognised yet it is 0, not an invented time")
	_check(fresh.has("code") and fresh.has("hit") and fresh.has("miss") and fresh.has("overlap"),
		"and every pre-N10 key is still there: the change is additive")
	lesson.score(built["values"])
	var after: Dictionary = lesson.mb.explain("skill-test-episodic", built["values"])
	_check(int(after["last_seen"]) > 0, "after a recognised window it names a time")
	var twice: Dictionary = lesson.mb.explain("skill-test-episodic", built["values"])
	_check(int(twice["last_seen"]) == int(after["last_seen"])
			and (twice["code"] as PackedInt32Array) == (after["code"] as PackedInt32Array),
		"calling it again changes nothing: it is a pure read")
	lesson.free()


# --------------------------------------------------------------- 4. cap, LRU

func _test_cap_and_lru() -> void:
	print("\n- 256 memories, least recently used first out")
	var store: FlyRecallScript = FlyRecallScript.new(FlyHashScript.new(8, 32, 4))
	store.max_entries = 256
	for i in 300:
		var code := PackedInt32Array()
		code.resize(1)
		code[0] = i
		store.remember_code(code, "m%d" % i, {"i": i})
	_check(store.size() == 256, "the store holds at its cap")
	var texts: Array = []
	for e in store.entries:
		texts.append(String((e as Dictionary).get("text", "")))
	_check(not texts.has("m0") and texts.has("m299"),
		"the oldest went and the newest stayed")

	var lru: FlyRecallScript = FlyRecallScript.new(FlyHashScript.new(8, 32, 4))
	lru.max_entries = 3
	for i in 3:
		var code := PackedInt32Array()
		code.resize(1)
		code[0] = 1 << i
		lru.remember_code(code, "m%d" % i, {})
	# Re-live the oldest, then overflow: the RE-LIVED one must survive.
	var probe := PackedInt32Array()
	probe.resize(1)
	probe[0] = 1
	lru.recall_code(probe, 1)
	var fresh := PackedInt32Array()
	fresh.resize(1)
	fresh[0] = 1 << 9
	lru.remember_code(fresh, "m9", {})
	var kept: Array = []
	for e in lru.entries:
		kept.append(String((e as Dictionary).get("text", "")))
	_check(kept.has("m0"), "a memory the creature keeps re-living is the last one it forgets")
	_check(not kept.has("m1"), "the one nobody touched is the one that went")
	_check(lru.size() == 3, "and the cap held")

	var uncapped: FlyRecallScript = FlyRecallScript.new(FlyHashScript.new(8, 32, 4))
	for i in 300:
		var code := PackedInt32Array()
		code.resize(1)
		code[0] = i
		uncapped.remember_code(code, "m%d" % i, {})
	_check(uncapped.size() == 300,
		"max_entries 0 is unlimited: the pre-N10 store is unchanged")


# ------------------------------------------------------------ 5. cells, not words

func _test_code_conversion() -> void:
	print("\n- the key is the KC bag, converted whole")
	var indices := PackedInt32Array([0, 5, 33, 64])
	var code := FlyRecallScript.code_from_indices(indices, 100)
	_check(code.size() == 4, "100 cells is 4 words of 32 bits")
	_check(FlyRecallScript.popcount(code) == 4, "four cells, four bits")
	_check((code[0] & 1) != 0 and (code[1] & 2) != 0 and (code[2] & 1) != 0,
		"cell 0 is word 0 bit 0, cell 33 is word 1 bit 1, cell 64 is word 2 bit 0")
	var out_of_range := FlyRecallScript.code_from_indices(PackedInt32Array([-1, 500]), 100)
	_check(FlyRecallScript.popcount(out_of_range) == 0,
		"a cell that does not exist in this space is dropped, never wrapped")
	var same := FlyRecallScript.code_from_indices(indices, 100)
	_check(FlyHashScript.hamming(code, same) == 0, "the same bag is the same code, always")
