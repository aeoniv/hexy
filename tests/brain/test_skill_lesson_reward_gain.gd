extends SceneTree

## N8 step 7, knob 3 -- the lesson-side hook. `teach()` reads the attached
## living brain's `dan_drive()` (when one is attached) and maps it through
## `FlyConnectome.reward_gain_for_dan` to the `reward_gain` it hands
## `mb.teach()`. No brain attached means `reward_gain == 1.0`, byte-for-byte
## the pre-knob-3 lesson. This proves only the plumbing (the value that
## reaches `mb.teach()`), not the mapping itself or the eta math, which
## `test_skill_memory_reward_gain.gd` already covers.

const SkillLessonScript := preload("res://scripts/logic/brain/learning/skill_lesson.gd")
const SkillWindowScript := preload("res://scripts/logic/brain/learning/skill_window.gd")
const FlyConnectomeScript := preload("res://scripts/logic/brain/fly_connectome.gd")
const Light := preload("res://scripts/logic/senses/learning/adapters/light_adapter.gd")
const Magnetic := preload("res://scripts/logic/senses/learning/adapters/magnetic_adapter.gd")
const Proximity := preload("res://scripts/logic/senses/learning/adapters/proximity_adapter.gd")
const Pressure := preload("res://scripts/logic/senses/learning/adapters/pressure_adapter.gd")

const DIR := "res://scratch/skill/lesson_windows_reward_gain"
const TOY_PACK := "res://tests/golden/ffbrain-toy-pack"

var _failures := 0
var _seq := 0


## Test-only stub standing in for `FlyConnectome`: only `dan_drive()` is ever
## read off a brain by the lesson, so that is all this stub needs.
class StubBrain:
	var dan := 0.0
	func dan_drive() -> float:
		return dan


func _initialize() -> void:
	_test_no_brain_defaults_to_gain_one()
	_test_attached_brain_supplies_mapped_gain()
	quit(0 if _failures == 0 else 1)


func _check(ok: bool, label: String) -> void:
	if ok:
		print("PASS: ", label)
	else:
		_failures += 1
		print("FAIL: ", label)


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
	var suffix := "reward-gain-%04d" % _seq
	return SkillWindowScript.build({
		"window_id": "window-" + suffix, "session_id": "session-" + suffix,
		"trial_id": "trial-" + suffix, "recording_group_id": "group-" + suffix,
		"channels": channels, "values": values, "rate_hz": 10.0,
		"provenance": "fixture", "unit_fixture": true, "tensor_dir": DIR})


func _new_lesson() -> SkillLessonScript:
	var lesson: SkillLessonScript = SkillLessonScript.new()
	lesson.configure("skill-test-reward-gain", "test reward gain")
	lesson.set_mb_pack_dir_for_test(TOY_PACK)
	lesson.set_consent(true)
	return lesson


## No brain attached: `_reward_gain()` must be exactly 1.0, so teach() behaves
## as it did before knob 3 existed.
func _test_no_brain_defaults_to_gain_one() -> void:
	var lesson := _new_lesson()
	_check(is_equal_approx(lesson._reward_gain(), 1.0),
		"reward_gain is 1.0 with no brain attached")
	var built := _window(0.1)
	var result := lesson.teach(built["window"], built["values"], "yes")
	_check(bool(result.get("ok", false)), "teach still succeeds with no brain attached")


## A stubbed brain's dan_drive() must reach `_reward_gain()` through
## `FlyConnectome.reward_gain_for_dan`, exactly the static mapping.
func _test_attached_brain_supplies_mapped_gain() -> void:
	var lesson := _new_lesson()
	var brain := StubBrain.new()
	brain.dan = 0.5
	lesson.attach_brain(brain)
	var expected := FlyConnectomeScript.reward_gain_for_dan(0.5)
	_check(is_equal_approx(lesson._reward_gain(), expected),
		"reward_gain matches reward_gain_for_dan(dan_drive()) with a brain attached")
	_check(not is_equal_approx(expected, 1.0),
		"sanity: the stubbed drive maps away from the no-brain default")
	var built := _window(0.2)
	var result := lesson.teach(built["window"], built["values"], "yes")
	_check(bool(result.get("ok", false)), "teach still succeeds with a brain attached")
	lesson.attach_brain(null)
	_check(is_equal_approx(lesson._reward_gain(), 1.0),
		"detaching the brain restores reward_gain 1.0")
