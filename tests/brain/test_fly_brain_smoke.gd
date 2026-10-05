extends SceneTree
const Lines = preload("res://scripts/logic/brain/lines.gd")
var failed: bool = false
var permutations: int = 0
func check(ok: bool, label: String) -> void:
	print(("PASS " if ok else "FAIL ") + label)
	failed = failed or not ok
func _initialize() -> void:
	var roles: Dictionary = {}
	for i in range(6): roles["readout_line_" + Lines.TABLE[i].key] = PackedInt32Array([i])
	var rates: PackedFloat32Array = PackedFloat32Array([8, 4, 0, 2, 6, 0])
	var line: RefCounted = Lines.new()
	line.observe(rates, roles, 500)
	check(line.levels == [1.0, 0.5, 0.0, 0.25, 0.75, 0.0], "means divided by the measured rate ceiling")
	check(line.figure() == 19 and line.opened() == [true, true, false, false, true, false], "half is open; the six thresholds make the figure")
	check(line.lowest() == 3, "equal minima use stable identity arousal, not first or last seat")
	var ask: Dictionary = line.ask({"company": {"ok": true}}, {"time": 7})
	check(ask.key == "company" and ask.can_sense and ask.frame == {"time": 7}, "a confirmable act wins an equal-age tie")
	line.last_feed_times = {"arousal": 5, "company": 10}
	ask = line.ask({"company": {"ok": true}}, {"time": 7})
	check(ask.key == "arousal" and not ask.can_sense and ask.text.contains("cannot be sensed"), "older feed wins before sense availability")
	line.last_feed_times.clear()
	line.levels = [0.2, 0.3, 0.1, 0.4, 0.5, 0.6]
	check(line.ask({"company": {"ok": true}}).key == "arousal", "a strictly lowest unsensed line stays the ask")
	line.levels = [1.0, 0.5, 0.0, 0.25, 0.75, 0.0]
	var before: Array = line.levels.duplicate()
	for i in range(50): line.ask({}); line.figure(); line.tiles()
	check(line.levels == before, "reading, asking and drawing never move a cell level")
	line.observe(PackedFloat32Array([0, 0, 0, 0, 0, 0]), roles, 250)
	check(line.levels == [0.5, 0.25, 0.0, 0.125, 0.375, 0.0], "500 ms window weights elapsed cell time")
	line.observe(PackedFloat32Array([0, 0, 0, 0, 0, 0]), roles, 250)
	check(line.levels == [0.0, 0.0, 0.0, 0.0, 0.0, 0.0], "window expires only when cells step")
	line.observe(rates, {}, 500)
	check(line.figure() == null and line.lowest() == null and line.levels == [null, null, null, null, null, null], "missing cell populations are absent, never fabricated")
	var pairs: Dictionary = {}
	for i in range(6): pairs["readout_line_" + Lines.TABLE[i].key] = PackedInt32Array([2 * i, 2 * i + 1])
	var mean: RefCounted = Lines.new()
	mean.observe(PackedFloat32Array([8, 0, 8, 8, 2, 2, 0, 0, 6, 2, 0, 8]), pairs, 500)
	check(mean.levels == [0.5, 1.0, 0.25, 0.0, 0.5, 0.5] and mean.figure() == 51, "each population contributes its own mean, not a peak or an unrelated cell")
	_permute([], [0, 1, 2, 3, 4, 5], rates, roles)
	check(permutations == 720 and not failed, "all 720 permutations carry levels, figure, tiles and ask together")
	quit(1 if failed else 0)
func _permute(prefix: Array, rest: Array, rates: PackedFloat32Array, roles: Dictionary) -> void:
	if not rest.is_empty():
		for seat: int in rest:
			var tail: Array = rest.duplicate(); tail.erase(seat)
			_permute(prefix + [seat], tail, rates, roles)
		return
	var rows: Array = []
	for seat: int in prefix: rows.append(Lines.TABLE[seat])
	var p: RefCounted = Lines.new(rows)
	p.last_feed_times = {"reward": 100, "seeking": null, "arousal": 5, "calm": 1, "heading": 2, "company": 10}
	p.observe(rates, roles, 500)
	var bits: int = 0
	var tiles: Array = p.tiles()
	for i in range(6):
		var expected: float = rates[prefix[i]] / 8.0
		if expected >= 0.5: bits |= 1 << i
		if p.levels[i] != expected or tiles[i].level != expected or tiles[i].key != Lines.TABLE[prefix[i]].key or tiles[i].open != (expected >= 0.5): failed = true
	var ask: Dictionary = p.ask({"arousal": {"ok": false}, "company": {"ok": true}})
	if p.figure() != bits or ask.key != "arousal" or ask.line != prefix.find(2) + 1: failed = true
	permutations += 1
