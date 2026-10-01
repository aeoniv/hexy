extends SceneTree

## NEEDS SMOKE — scripts/core/needs.gd (N15 §1, §5).
##   1. still phone, every door closed, tier allows: only door_closed needs
##   2. a confirmed skill 3 days unscored: motion_fading first
##   3. needs_line truncates to 3, labels read as words
##   4. doors_line fixed order, "" when empty
## Prints === ALL PASS === or fails.

const Needs = preload("res://scripts/logic/brain/needs.gd")

var _fails: int = 0


func _init() -> void:
	_still_closed()
	_motion_fading()
	_needs_line()
	_doors_line()
	print("\n=== ALL PASS ===" if _fails == 0 else "\n=== %d FAIL ===" % _fails)
	quit(0 if _fails == 0 else 1)


func _check(ok: bool, what: String) -> void:
	print(("  ok   " if ok else "  FAIL ") + what)
	if not ok:
		_fails += 1


func _all_closed() -> Dictionary:
	var doors := {}
	var tier := {}
	for d in Needs.DOOR_ORDER:
		doors[d] = "closed"
		tier[d] = true
	return {
		"skills": [],
		"doors": doors,
		"tier_allows": tier,
		"dawn_cast_days_ago": -1.0,
		"regularity_mean": 0.0,
		"novelty_mean": 1.0,
		"flat_days": 0,
		"peer_now": false,
		"peer_days_ago": 1.0,
		"object_moved": false,
	}


func _still_closed() -> void:
	print("\n- still phone, every door closed, tier allows")
	var needs: Array = Needs.read(_all_closed())
	_check(needs.size() == Needs.DOOR_ORDER.size(), "one need per door (%d)" % needs.size())
	var only_doors := true
	var stages_ok := true
	for n in needs:
		if not String(n["need"]).begins_with("door_closed:") or n["card_type"] != "door":
			only_doors = false
		var door: String = n["door"]
		var want: String = "ORDINARY"
		if door == "ear":
			want = "MENTOR"
		elif door == "lens":
			want = "THRESHOLD"
		if n["stage"] != want:
			stages_ok = false
	_check(only_doors, "nothing but door cards")
	_check(stages_ok, "ear MENTOR, lens THRESHOLD, others ORDINARY")

	var ctx := _all_closed()
	ctx["tier_allows"] = {}
	_check(Needs.read(ctx).is_empty(), "tier forbids everything: silence")

	ctx = _all_closed()
	for d in Needs.DOOR_ORDER:
		ctx["doors"][d] = "absent"
	ctx["object_moved"] = true
	_check(Needs.read(ctx).is_empty(), "absent doors produce nothing, even with object_moved")

	ctx = _all_closed()
	ctx["dawn_cast_days_ago"] = -1.0
	_check(Needs.read(ctx).size() == Needs.DOOR_ORDER.size(),
		"place closed: no dawn_unknown")


func _motion_fading() -> void:
	print("\n- a confirmed skill 3 days unscored")
	var ctx := _all_closed()
	ctx["skills"] = [
		{"id": "wave", "name": "wave", "last_scored_days": 3.0, "confirmed": true},
		{"id": "nod", "name": "nod", "last_scored_days": 9.0, "confirmed": false},
	]
	var needs: Array = Needs.read(ctx)
	_check(needs.size() > 0 and needs[0]["need"] == "motion_fading", "motion_fading first")
	_check(needs[0]["door"] == "tarsi" and needs[0]["card_type"] == "line"
		and needs[0]["stage"] == "TRIALS", "tarsi / line / TRIALS")
	var sorted := true
	for i in range(1, needs.size()):
		if float(needs[i - 1]["level"]) < float(needs[i]["level"]):
			sorted = false
	_check(sorted, "sorted by level desc")

	ctx["skills"] = [{"id": "wave", "name": "wave", "last_scored_days": 1.0, "confirmed": true}]
	var quiet := true
	for n in Needs.read(ctx):
		if n["need"] == "motion_fading":
			quiet = false
	_check(quiet, "scored yesterday: not fading")

	ctx = _all_closed()
	ctx["doors"]["place"] = "open"
	ctx["doors"]["eye"] = "open"
	ctx["object_moved"] = true
	ctx["peer_days_ago"] = -1.0
	ctx["regularity_mean"] = 0.9
	ctx["novelty_mean"] = 0.05
	ctx["flat_days"] = 9
	var names := []
	for n in Needs.read(ctx):
		names.append(n["need"])
	_check("dawn_unknown" in names and "object_moved" in names and "flat_week" in names
		and "nobody_near" in names, "dawn_unknown, object_moved, flat_week, nobody_near all fire")
	_check(not ("door_closed:place" in names) and not ("door_closed:eye" in names),
		"open doors are not door cards")
	ctx["peer_now"] = true
	names = []
	for n in Needs.read(ctx):
		names.append(n["need"])
	_check("peer_near" in names and not ("nobody_near" in names), "peer now: peer_near, not nobody_near")


func _needs_line() -> void:
	print("\n- needs_line")
	var needs := [
		{"need": "motion_fading"}, {"need": "dawn_unknown"},
		{"need": "nobody_near"}, {"need": "door_closed:ear"},
	]
	_check(Needs.needs_line(needs) == "[needs: motion fading · dawn unknown · nobody near]",
		"truncates to 3, underscores become spaces")
	_check(Needs.needs_line(needs, 4) == "[needs: motion fading · dawn unknown · nobody near · ear closed]",
		"door_closed:ear reads 'ear closed'")
	_check(Needs.needs_line([]) == "", "empty gives empty string")


func _doors_line() -> void:
	print("\n- doors_line")
	_check(Needs.doors_line({"lens": "absent", "ear": "closed", "eye": "open"})
		== "[doors: eye+ ear-]", "fixed order eye, ear; absent lens is silence")
	_check(Needs.doors_line({"wire": "open", "tarsi": "closed", "mouth": "open"})
		== "[doors: mouth+ tarsi- wire+]", "mouth before tarsi before wire")
	_check(Needs.doors_line({}) == "", "empty gives empty string")
