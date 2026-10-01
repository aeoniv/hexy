class_name SkillMemoryPolicy
extends RefCounted

## P3: memory policy (§4) — decay, caps, LRU. Pure/stateless: callers pass in
## whatever bucket/ages/sizes they hold and get back an index to drop or a
## trimmed array; nothing here owns exemplar storage (that stays in
## `skill_lesson.gd`).
##
## Named to avoid the existing `scripts/brain/fly_skill_memory.gd` (a
## different, already-owned engine) and `tests/test_skill_memory*.gd`.

const DEFAULT_MAX_EXEMPLARS := 12
const DEFAULT_HALF_LIFE_DAYS := 30.0
const BACKGROUND_CAP_EXTRA := 20
const STORAGE_BUDGET_BYTES := 200 * 1024 * 1024
const OBSERVATION_RING := 500


## §4 forgetting: `s = exp(-age_days / half_life)`.
static func decay_score(age_days: float, half_life_days: float = DEFAULT_HALF_LIFE_DAYS) -> float:
	var half_life := half_life_days if half_life_days > 0.0 else DEFAULT_HALF_LIFE_DAYS
	return exp(-maxf(0.0, age_days) / half_life)


## Picks which exemplar to drop when the store is at/over `max_exemplars`:
## the one with the smallest `loo_distance * decay_score`, i.e. the most
## redundant (small LOO spread) AND the oldest wins first. Decay only prunes
## exemplars; it never moves a threshold (caller-enforced elsewhere).
## `loo_distances` and `ages_days` are parallel arrays, one entry per
## exemplar, same order as the caller's bucket.
static func prune_index(loo_distances: Array, ages_days: Array,
		half_life_days: float = DEFAULT_HALF_LIFE_DAYS) -> int:
	var drop_index := -1
	var drop_key := INF
	for i in loo_distances.size():
		var age := float(ages_days[i]) if i < ages_days.size() else 0.0
		var key := float(loo_distances[i]) * decay_score(age, half_life_days)
		if key < drop_key:
			drop_key = key
			drop_index = i
	return drop_index


static func should_prune(exemplar_count: int, max_exemplars: int = DEFAULT_MAX_EXEMPLARS) -> bool:
	return exemplar_count > max_exemplars


## §4 storage row: background capped at `max_exemplars + 20`, oldest first
## (LRU). `bucket` is ordered oldest -> newest, as `skill_lesson.gd` appends.
static func trim_background(bucket: Array, max_exemplars: int = DEFAULT_MAX_EXEMPLARS) -> Array:
	var cap := max_exemplars + BACKGROUND_CAP_EXTRA
	if bucket.size() <= cap:
		return bucket
	return bucket.slice(bucket.size() - cap)


static func trim_observation_log(observations: Array, ring: int = OBSERVATION_RING) -> Array:
	if observations.size() <= ring:
		return observations
	return observations.slice(observations.size() - ring)


## Per-app storage budget (§4): exemplars are never auto-evicted; only
## background `tensor_ref` bytes are LRU-evicted, oldest first, across all
## skills, until the total is back under `budget_bytes`.
##
## `background_entries`: Array of `{skill_id, window_id, bytes, added_days}`,
## any order. Returns the entries to evict (oldest `added_days` first) so the
## remaining total is <= budget_bytes.
static func storage_budget_evictions(background_entries: Array,
		budget_bytes: int = STORAGE_BUDGET_BYTES) -> Array:
	var total := 0
	for entry in background_entries:
		total += int((entry as Dictionary).get("bytes", 0))
	if total <= budget_bytes:
		return []
	var ordered: Array = background_entries.duplicate()
	ordered.sort_custom(func(a, b): return float(a.get("added_days", 0.0)) < float(b.get("added_days", 0.0)))
	var evictions: Array = []
	var remaining := total
	for entry in ordered:
		if remaining <= budget_bytes:
			break
		evictions.append(entry)
		remaining -= int((entry as Dictionary).get("bytes", 0))
	return evictions
