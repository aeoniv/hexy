extends SceneTree

## P3 §4: per-app storage budget (<= 200MB of background tensor_ref bytes),
## LRU eviction of background first, across skills; exemplars are never
## touched by this policy (caller only ever passes background entries in).

const Policy := preload("res://scripts/logic/brain/learning/skill_memory_policy.gd")

var _failures := 0


func _initialize() -> void:
	_test_under_budget_evicts_nothing()
	_test_over_budget_evicts_oldest_first_until_under()
	_test_evictions_span_multiple_skills()
	quit(0 if _failures == 0 else 1)


func _entries(n: int, bytes_each: int, skill_id: String = "skill-a") -> Array:
	var out: Array = []
	for i in n:
		out.append({"skill_id": skill_id, "window_id": "%s-w%d" % [skill_id, i],
			"bytes": bytes_each, "added_days": float(i)})
	return out


func _test_under_budget_evicts_nothing() -> void:
	var entries := _entries(5, 1000)
	var evictions := Policy.storage_budget_evictions(entries, 1_000_000)
	_check(evictions.is_empty(), "well under the byte budget: no eviction")


func _test_over_budget_evicts_oldest_first_until_under() -> void:
	# 10 entries * 10 bytes = 100 bytes total, budget 55 -> must evict enough
	# of the oldest (lowest added_days) entries to get to <= 55.
	var entries := _entries(10, 10)
	var evictions: Array = Policy.storage_budget_evictions(entries, 55)
	var evicted_ids: Array = []
	for e in evictions:
		evicted_ids.append(String((e as Dictionary)["window_id"]))
	_check(evictions.size() == 5, "evicts exactly enough oldest entries to clear the budget")
	_check(evicted_ids.has("skill-a-w0") and evicted_ids.has("skill-a-w4")
		and not evicted_ids.has("skill-a-w5"),
		"eviction order is oldest (lowest added_days) first")


func _test_evictions_span_multiple_skills() -> void:
	var entries: Array = []
	entries.append_array(_entries(3, 10, "skill-a"))
	entries.append_array(_entries(3, 10, "skill-b"))
	# total 60 bytes, budget 20 -> must evict 4 of the 6, oldest overall
	# regardless of which skill they belong to (per-app budget, not per-skill).
	var evictions: Array = Policy.storage_budget_evictions(entries, 20)
	_check(evictions.size() == 4, "eviction crosses skill boundaries to satisfy the per-app budget")
	var skills_touched := {}
	for e in evictions:
		skills_touched[String((e as Dictionary)["skill_id"])] = true
	_check(skills_touched.has("skill-a") and skills_touched.has("skill-b"),
		"both skills' background entries are eligible for LRU eviction under one shared budget")


func _check(condition: bool, label: String) -> void:
	if condition:
		print("PASS ", label)
	else:
		_failures += 1
		printerr("FAIL ", label)
