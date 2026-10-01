extends SceneTree

## P3 §4: SkillMemoryPolicy decay score, prune_index (redundancy + age), the
## exemplar cap, and the background cap (max_exemplars + 20).

const Policy := preload("res://scripts/logic/brain/learning/skill_memory_policy.gd")

var _failures := 0


func _initialize() -> void:
	_test_decay_score_shape()
	_test_prune_index_prefers_redundant_and_old()
	_test_should_prune_respects_cap()
	_test_background_trim_caps_at_max_plus_20()
	_test_observation_ring_caps_at_500()
	quit(0 if _failures == 0 else 1)


func _test_decay_score_shape() -> void:
	_check(is_equal_approx(Policy.decay_score(0.0, 30.0), 1.0), "zero age: decay score is 1.0")
	var at_half_life := Policy.decay_score(30.0, 30.0)
	_check(is_equal_approx(at_half_life, exp(-1.0)), "decay score matches exp(-age/half_life) at one half-life")
	_check(Policy.decay_score(60.0, 30.0) < Policy.decay_score(30.0, 30.0),
		"decay score strictly decreases with age")


func _test_prune_index_prefers_redundant_and_old() -> void:
	# Exemplar 1 is both the most redundant (smallest LOO) and the oldest:
	# it must be the one dropped.
	var loo := [0.5, 5.0, 5.0]
	var ages := [100.0, 1.0, 1.0]
	var drop := Policy.prune_index(loo, ages, 30.0)
	_check(drop == 0, "prune_index drops the smallest loo*decay entry (most redundant + oldest)")

	# Tie on LOO distance: the older one (lower decay score) must go.
	var loo2 := [5.0, 5.0]
	var ages2 := [200.0, 0.0]
	var drop2 := Policy.prune_index(loo2, ages2, 30.0)
	_check(drop2 == 0, "equal LOO distance: the older exemplar is dropped first")


func _test_should_prune_respects_cap() -> void:
	_check(not Policy.should_prune(12, 12), "at the cap: no prune needed")
	_check(Policy.should_prune(13, 12), "over the cap: prune needed")
	_check(not Policy.should_prune(3, 12), "well under the cap: no prune needed")


func _test_background_trim_caps_at_max_plus_20() -> void:
	var bucket: Array = []
	for i in 40:
		bucket.append({"window_id": "w-%d" % i})
	var trimmed := Policy.trim_background(bucket, 12)
	_check(trimmed.size() == 32, "background trims to max_exemplars(12) + 20 = 32")
	_check(String(trimmed[0]["window_id"]) == "w-8",
		"background trim keeps the newest entries (LRU eviction of the oldest)")
	_check(String(trimmed[trimmed.size() - 1]["window_id"]) == "w-39",
		"background trim keeps the most recently added entry")


func _test_observation_ring_caps_at_500() -> void:
	var observations: Array = []
	for i in 600:
		observations.append({"observation_id": "obs-%d" % i})
	var trimmed := Policy.trim_observation_log(observations, 500)
	_check(trimmed.size() == 500, "observation log ring buffer caps at 500 entries")
	_check(String(trimmed[0]["observation_id"]) == "obs-100",
		"observation log ring buffer drops the oldest entries first")


func _check(condition: bool, label: String) -> void:
	if condition:
		print("PASS ", label)
	else:
		_failures += 1
		printerr("FAIL ", label)
