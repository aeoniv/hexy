extends SceneTree
## OWN TEST (gd6, owner round 4 A): THE TOGETHER COIN. Two linked phones that each
## recognise the same skill within 2 s both earn one coin.
##   unit    two TogetherSkill holders over a fake wire (this test only): a recognition
##           on each phone 1.5 s apart -> "together_seen <name> peer=<id8> dt_ms=<n>" and
##           one credit on EACH phone ("together_coin <name> coin=<id> members=2"), the
##           chat words "together: wave · +1 coin"; 2.5 s apart: no match; the same pair
##           again within 60 s: no second coin (cooldown), after 60 s a coin again;
##           different skills (wave on motion vs cover on light): nothing; two names, the
##           same kind of change on the same sense: a match; the room clock is preferred
##           over the wall clocks when both events carry it; a phone not linked is not heard;
##           the message is clean (Clean.refusal "")
## The real two-ring road (journal, brain feed, wallet): tests/integration/test_together_coin.gd.
const TogetherSkill = preload("res://scripts/integration/together_skill.gd")
const CleanScript = preload("res://scripts/logic/mesh/clean.gd")
const ProofScript = preload("res://scripts/logic/floor/proof.gd")

var failed: bool = false


class FakeAir:
	extends RefCounted
	var by_id: Dictionary = {}
	var queue: Array = []
	func flush() -> void:
		while not queue.is_empty():
			var row: Dictionary = queue.pop_front()
			if by_id.has(row.to):
				by_id[row.to].wallet_heard.emit(row.from, row.msg)


class Wire:
	extends RefCounted
	signal wallet_heard(id: String, msg: Dictionary)
	var id: String = ""
	var air: FakeAir
	var linked: Array = []
	var room: Variant = null
	func peers() -> Variant:
		return linked.map(func(p): return {"id": p, "linked": true, "direct": true})
	func is_linked(peer: String) -> bool:
		return linked.has(peer)
	func room_time() -> Dictionary:
		return {"ready": room != null, "instant_ms": room}
	func send_wallet(to: String, msg: Dictionary) -> bool:
		if not linked.has(to):
			return false
		air.queue.append({"from": id, "to": to, "msg": msg.duplicate(true)})
		return true


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true


func _initialize() -> void:
	_run.call_deferred()


var _wall: int = 1_790_000_000_000


func _proof(prefix: String) -> Array:
	return ProofScript.tail.filter(func(l): return String(l).begins_with("hexy proof: " + prefix))


func _run() -> void:
	_unit()
	quit(1 if failed else 0)


func _unit() -> void:
	var air := FakeAir.new()
	var wa := Wire.new()
	var wb := Wire.new()
	wa.id = "aaaaaaaa11"
	wb.id = "bbbbbbbb22"
	wa.air = air
	wb.air = air
	wa.linked = [wb.id]
	wb.linked = [wa.id]
	air.by_id = {wa.id: wa, wb.id: wb}
	var a := TogetherSkill.new(wa)
	var b := TogetherSkill.new(wb)
	var credits: Dictionary = {"a": [], "b": []}
	a.credit = func(n: String, peer: String, ev: Dictionary) -> Dictionary:
		(credits.a as Array).append([n, peer, ev])
		return {"minted": true, "id": "coin-a-%d" % (credits.a as Array).size()}
	b.credit = func(n: String, peer: String, ev: Dictionary) -> Dictionary:
		(credits.b as Array).append([n, peer, ev])
		return {"minted": true, "id": "coin-b-%d" % (credits.b as Array).size()}
	a.wall_ms = func() -> int: return _wall
	b.wall_ms = func() -> int: return _wall

	# 1.5 s apart: a match, a coin on each phone
	ProofScript.tail.clear()
	var e: Dictionary = a.seen("wave", "motion", "gesture")
	var msg: Dictionary = e.duplicate()
	msg["m"] = TogetherSkill.M
	check(CleanScript.refusal(msg) == "" and TogetherSkill.shape_ok(msg), "the together_seen message is clean and well formed %s" % str(msg))
	_wall += 1500
	b.seen("wave", "motion", "gesture")
	air.flush()
	check((credits.a as Array).size() == 1 and (credits.b as Array).size() == 1, "1.5 s apart: both phones credited once (%d, %d)" % [(credits.a as Array).size(), (credits.b as Array).size()])
	var seen_l: Array = _proof("together_seen ")
	check(seen_l.size() == 2 and seen_l.has("hexy proof: together_seen wave peer=bbbbbbbb dt_ms=-1500") and seen_l.has("hexy proof: together_seen wave peer=aaaaaaaa dt_ms=1500"),
		"together_seen on both with dt_ms %s" % str(seen_l))
	check(_proof("together_coin ").size() == 2 and _proof("together_coin wave coin=coin-a-1 members=2").size() == 1, "together_coin <name> coin=<id> members=2 on each %s" % str(_proof("together_coin ")))
	check((a.notes() as Array).size() == 1 and String(a.notes()[0].text) == "together: wave · +1 coin" and String(b.notes()[0].text) == "together: wave · +1 coin",
		"the chat words on both: 'together: wave · +1 coin' %s" % str(a.notes()))
	var ev: Dictionary = (credits.a as Array)[0][2]
	check(int(ev.members) == 2 and int(ev.dt_ms) == -1500 and String((credits.a as Array)[0][1]) == wb.id, "the evidence: members 2, dt, the peer %s" % str(ev))

	# the same pair, the same skill, 5 s later (one shared gesture seen again): no second coin
	_wall += 5000
	ProofScript.tail.clear()
	a.seen("wave", "motion", "gesture")
	_wall += 500
	b.seen("wave", "motion", "gesture")
	air.flush()
	check((credits.a as Array).size() == 1 and (credits.b as Array).size() == 1, "within 10 s: the same moment, no second coin")
	check(_proof("together_none wave why=cooldown").size() == 2, "the cooldown said on both %s" % str(_proof("together_none")))

	# 3.5 s apart (after the cooldown): no match (the window is 3 s)
	_wall += 61000
	ProofScript.tail.clear()
	a.seen("wave", "motion", "gesture")
	_wall += 3500
	b.seen("wave", "motion", "gesture")
	air.flush()
	check(_proof("together_seen").is_empty() and (credits.a as Array).size() == 1, "3.5 s apart: no match %s" % str(_proof("together_")))

	# different skills: a wave on motion and a cover on light
	_wall += 10000
	ProofScript.tail.clear()
	a.seen("wave", "motion", "gesture")
	_wall += 300
	b.seen("cover", "light", "state")
	air.flush()
	check(_proof("together_").is_empty() and (credits.b as Array).size() == 1, "different skills: nothing")

	# two names, the same kind of change on the same sense: a match, a coin (after 60 s)
	_wall += 61000
	ProofScript.tail.clear()
	a.seen("cover", "light", "state")
	_wall += 800
	b.seen("dark", "light", "state")
	air.flush()
	check((credits.a as Array).size() == 2 and (credits.b as Array).size() == 2 and _proof("together_coin cover").size() == 1 and _proof("together_coin dark").size() == 1,
		"cover and dark, both a state on light: a coin on each %s" % str(_proof("together_")))
	check(TogetherSkill.same_skill({"name": "Wave", "input": "mic", "kind": "gesture"}, {"name": "wave", "input": "motion", "kind": "gesture"})
		and not TogetherSkill.same_skill({"name": "wave", "input": "motion", "kind": "gesture"}, {"name": "tap", "input": "motion", "kind": "state"}),
		"same skill: the same name (any case), or the same sense and kind")

	# the room clock wins when both carry it: wall 1 s apart, room 3 s apart -> no match
	_wall += 61000
	ProofScript.tail.clear()
	wa.room = 500000
	wb.room = 504000
	a.seen("wave", "motion", "gesture")
	_wall += 1000
	b.seen("wave", "motion", "gesture")
	air.flush()
	check(_proof("together_seen").is_empty(), "on the room clock 4 s apart (wall 1 s): no match")
	check(TogetherSkill.dt_of({"wall_ms": 0, "room_ms": 10}, {"wall_ms": 900, "room_ms": 0}) == 10 and TogetherSkill.dt_of({"wall_ms": 0}, {"wall_ms": 900, "room_ms": 0}) == -900,
		"dt on the room clock when both have it, else the wall")
	wa.room = null
	wb.room = null

	# (tg6) the ONSETS are matched, not the recognitions: recognised 3.5 s apart, begun 2.5 s apart
	_wall += 61000
	ProofScript.tail.clear()
	var before_a: int = (credits.a as Array).size()
	a.seen("wave", "motion", "gesture", 1000)
	_wall += 3500
	b.seen("wave", "motion", "gesture", 2000)
	air.flush()
	check((credits.a as Array).size() == before_a + 1 and _proof("together_seen wave peer=bbbbbbbb dt_ms=-2500").size() == 1,
		"recognised 3.5 s apart, begun 2.5 s apart: matched on the onsets %s" % str(_proof("together_")))

	# a Hexy not linked is not heard
	ProofScript.tail.clear()
	_wall += 61000
	b.seen("wave", "motion", "gesture")
	a.hear("cccccccc33", {"m": TogetherSkill.M, "id": "x-1", "name": "wave", "input": "motion", "kind": "gesture", "wall_ms": _wall})
	check(_proof("together_seen").is_empty() or not _proof("together_seen").any(func(l): return String(l).contains("cccccccc")), "a Hexy not linked is not heard")
	a.close()
	b.close()
