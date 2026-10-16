extends SceneTree
## The live skill memory retains the physical floors and circular channel maps.
const Memory = preload("res://scripts/logic/brain/fly_skill_memory.gd")
var failed: bool = false

func _initialize() -> void:
	var manifest: Array = [
		{"norm_hint": "robust_zscore", "unit": "m_s2"},
		{"norm_hint": "robust_zscore", "unit": "rad_s"},
		{"invariance": ["circular_sincos"], "unit": "rad"},
		{"invariance": ["circular_sincos"], "unit": "day_fraction"},
		{"norm_hint": "robust_zscore", "unit": "furlongs"},
		{"norm_hint": "zscore", "unit": "m_s2"}, null]
	check(Memory.sd_floor_from_manifest(manifest) == {0: 0.6, 1: 0.2}, "physical floors only for known robust units")
	check(Memory.circular_map_from_manifest(manifest) == {2: 1.0, 3: TAU}, "radians and circular phases retain their scales")
	check(Memory.sd_floor_from_manifest([]).is_empty() and Memory.circular_map_from_manifest([]).is_empty(), "no manifest invents no maps")
	check(Memory.SD_FLOOR_BY_UNIT == {"m_s2": 0.6, "rad_s": 0.2, "uT": 0.5, "hPa": 0.05,
		"indicator": 0.05, "normalized": 0.05, "frame_fraction": 0.02}, "all physical noise floors survived the cut")
	quit(1 if failed else 0)

func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	failed = failed or not ok
