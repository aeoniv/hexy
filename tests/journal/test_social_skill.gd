extends SceneTree
## (gd6, owner GO 2026-10-29) the social skill's pure parts: the place circle (haversine),
## the hour on a 24 h circle, levels up and the fade down (an injected clock), never an
## ask when alone, THEN refuses solo acts, a stranger's match.
const Social = preload("res://scripts/logic/journal/social_skill.gd")

var failed: bool = false
const DAY: int = 86400000
const HERE: Dictionary = {"lat": 38.7223, "lon": -9.1393}


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true


func _initialize() -> void:
	_test_circle()
	_test_hours()
	_test_then_and_who()
	_test_levels_and_fade()
	_test_alone()
	_test_strangers()
	quit(1 if failed else 0)


func _peer_skill(then: String = "song", here: Dictionary = {}, minute: int = -1) -> Dictionary:
	return Social.make("Ana song", {"kind": "peer", "ids": ["p1"], "names": ["Ana"]}, then, here, minute, "", 0, 100)


func _test_circle() -> void:
	var s: Dictionary = _peer_skill("song", HERE)
	check(float(s.where.r_m) == 50.0, "WHERE saved now: a 50 m circle")
	# 0.0004 deg of latitude is ~44.5 m; 0.0005 ~55.6 m
	check(Social.in_where(s, {"lat": HERE.lat + 0.0004, "lon": HERE.lon}) and not Social.in_where(s, {"lat": HERE.lat + 0.0005, "lon": HERE.lon}),
		"haversine: 44 m inside, 56 m outside the 50 m circle")
	check(not Social.in_where(s, {}), "no fix: not inside a WHERE")
	check(Social.in_where(_peer_skill(), {}), "a skill without WHERE is anywhere")


func _test_hours() -> void:
	check(is_equal_approx(Social.hour_gap_min(23 * 60 + 50, 10), 20.0), "23:50 and 00:10 are 20 min apart")
	var mean: float = Social.hour_mean_min([23 * 60 + 50, 10])
	check(mean < 0.5 or mean > 1439.5, "the circular mean of 23:50 and 00:10 is 00:00 (%.2f)" % mean)
	var s: Dictionary = _peer_skill("song", {}, 23 * 60 + 55)
	check(Social.in_when(s, 5) and not Social.in_when(s, 30), "WHEN 23:55 +/-15: 00:05 in, 00:30 out")
	check(Social.hour_sigma_min([600, 600, 600]) < 0.01, "the same minute three times: no spread")


func _test_then_and_who() -> void:
	for solo in ["quiet", "cast", ""]:
		check(Social.make("x", {"kind": "any", "ids": []}, solo, {}, -1, "", 0, 0).get("why", "") == Social.NEEDS_SHARED, "THEN refuses %s: a shared act only" % (solo if solo != "" else "none"))
	for shared in Social.THEN:
		check(not Social.make("x", {"kind": "any", "ids": []}, shared, {}, -1, "", 0, 0).has("why"), "THEN takes %s" % shared)
	check(Social.make("x", {"kind": "group", "ids": ["p1"]}, "song", {}, -1, "", 0, 0).has("why"), "a group of one is refused")
	check(Social.make("x", {}, "song", {}, -1, "", 0, 0).has("why"), "no WHO: refused")


func _test_levels_and_fade() -> void:
	var s: Dictionary = _peer_skill("song", HERE, 600)
	check(int(s.level) == 1, "L1 on save")
	var now: int = 1000
	var r: Dictionary = {}
	for i in range(3):
		r = Social.answer(s, true, HERE, 600, now, 100)
		s = r.skill
	check(int(s.level) == 2 and r.from == 1 and r.to == 2, "L2 at 3 yes (one day)")
	check(float(s.where.r_m) < 50.0 and float(s.where.r_m) >= 25.0, "yes at one spot: the circle shrinks toward 25 m (%.1f)" % float(s.where.r_m))
	check(float(s.when.win_min) < 15.0 and float(s.when.win_min) >= 10.0, "yes at one minute: the window tightens toward +/-10 (%.1f)" % float(s.when.win_min))
	var r_before: float = float(s.where.r_m)
	var no: Dictionary = Social.answer(s, false, HERE, 600, now, 100).skill
	check(float(no.where.r_m) > r_before and int(no.level) == 2, "a no widens the circle gently, the level stays")
	s = Social.answer(s, true, HERE, 600, now + DAY, 101).skill
	check(int(s.level) == 2, "yes on 2 days in a row: still L2")
	r = Social.answer(s, true, HERE, 600, now + 2 * DAY, 102)
	s = r.skill
	check(int(s.level) == 3 and r.to == 3, "yes on 3 days in a row: L3, a habit")
	var f: Dictionary = Social.fade(s, now + 2 * DAY + 6 * DAY)
	check(int(f.skill.level) == 3, "6 days without a yes: no fade")
	f = Social.fade(s, now + 2 * DAY + 7 * DAY)
	check(int(f.skill.level) == 2 and f.from == 3, "7 days without a yes: down one level")
	f = Social.fade(f.skill, now + 2 * DAY + 14 * DAY)
	check(int(f.skill.level) == 1, "14 days: down another")
	f = Social.fade(f.skill, now + 2 * DAY + 21 * DAY)
	check(int(f.skill.level) == 0, "21 days: level 0, forgotten")
	check(not Social.should_ask(f.skill, ["p1"], HERE, 600), "a forgotten skill is never asked")
	check(Social.edge_level(1) < Social.edge_level(2) and Social.edge_level(2) < Social.edge_level(3), "edges: dim, half, full")


func _test_alone() -> void:
	var s: Dictionary = _peer_skill()
	check(not Social.should_ask(s, [], {}, 600), "no Hexy near: no ask")
	check(not Social.should_ask(s, ["p2"], {}, 600), "another Hexy near, not its WHO: no ask")
	check(Social.should_ask(s, ["p1", "p2"], {}, 600), "its WHO near: ask")
	var g: Dictionary = Social.make("crew", {"kind": "group", "ids": ["p1", "p2"]}, "shot", {}, -1, "", 0, 0)
	check(not Social.should_ask(g, ["p1"], {}, 600) and Social.should_ask(g, ["p1", "p2", "p3"], {}, 600), "a group asks only when all of it is near")
	var any: Dictionary = Social.make("anyone", {"kind": "any", "ids": []}, "hi", {}, -1, "", 0, 0)
	check(not Social.should_ask(any, [], {}, 600) and Social.should_ask(any, ["p9"], {}, 600), "any Hexy: asks with one near, never alone")
	var hand: Dictionary = Social.make("wave", {"kind": "any", "ids": []}, "rhythm", {}, -1, "wave", 0, 0)
	check(not Social.should_ask(hand, ["p9"], {}, 600) and Social.should_ask(hand, ["p9"], {}, 600, ["wave"]), "a hand skill: asked only once it was seen")


func _test_strangers() -> void:
	var mine: Dictionary = Social.make("wave", {"kind": "peer", "ids": ["p1"]}, "rhythm", HERE, -1, "wave", 0, 0)
	var ad: String = Social.advert(mine)
	check(not ad.contains("p1"), "the advert never carries WHO (%s)" % ad)
	check(Social.matches(mine, Social.parse_advert("rhythm|wave|")), "same THEN and the same hand sense: a match")
	check(not Social.matches(mine, Social.parse_advert("song|wave|")), "another THEN, no place: no match")
	check(Social.matches(mine, Social.parse_advert("song||%.4f,%.4f" % [HERE.lat + 0.0003, HERE.lon])), "the same WHERE: a match")
	check(Social.parse_advert("quiet||").is_empty(), "a solo act is not an advert")
