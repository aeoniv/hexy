extends SceneTree
## OWN TEST (ws): the acts together wired, slice 1 -- the holder
## (scripts/integration/together.gd), the four acts (actions.gd act_start /
## act_join / act_leave / act_stop, here through a stand-in ring), the join drop
## and the said lines (screen_model.gd, model/connect.gd tick).
## Three phones, each a holder on a stand-in mesh that passes the others' wallet
## messages (the air), one room clock handed in to all three (the same instant
## on every phone), each with a ScreenModel fed its tick:
##   - a start with no room clock is refused with the session's reason;
##     song and shot with the seam's reason
##   - a start: the two others hold the offer; one joins by its drop, one folds it
##   - the countdown said once each, "go" at the same room instant on the joined
##     phones; the buzz asked only while the act runs; stop by the starter; the
##     results of both; one journal entry each, corner 8
##   - a second act: the ally joins by itself (no drop, one said line), the
##     other is offered again; leave on one, the starter goes on alone
##   - a message from a phone not in the room, a forged one and a replayed one
##     change nothing; the `together` key at each stage

const Together = preload("res://scripts/integration/together.gd")
const ActSession = preload("res://scripts/logic/mesh/act_session.gd")
const Beat = preload("res://scripts/logic/mesh/beat.gd")
const ScreenModel = preload("res://scripts/integration/screen_model.gd")
const Fakes = preload("res://tests/integration/support/screen_fakes.gd")
const Keys = preload("res://tests/mesh/support/keys.gd")
const ActionsScript = preload("res://scripts/integration/actions.gd")

var failed: bool = false


## The air: every wallet message queued, delivered on flush to the linked phone it names.
class Air:
	extends RefCounted
	var meshes: Dictionary = {}
	var queue: Array = []
	var log: Array = []

	func flush() -> void:
		while not queue.is_empty():
			var row: Dictionary = queue.pop_front()
			if meshes.has(row.to):
				meshes[row.to].wallet_heard.emit(row.from, row.msg)


## The stand-in mesh: the facade's names the holder reads, nothing else.
class Wire:
	extends RefCounted
	signal wallet_heard(id: String, msg: Dictionary)
	signal linked(id: String)
	signal pumped(now_ms: int)
	var key: CryptoKey = null
	var id: String = ""
	var air: Air = null
	var clock: Dictionary = {"ready": false, "instant_ms": null}
	var who: Array = []
	var links: Dictionary = {}

	func room_time() -> Dictionary:
		return clock.duplicate()

	func gathering() -> Dictionary:
		return {"gathered": who.size() > 1, "who": who.duplicate(), "count": who.size()}

	func is_linked(peer: String) -> bool:
		return links.has(peer)

	func send_wallet(to: String, msg: Dictionary) -> bool:
		if not links.has(to):
			return false
		air.queue.append({"from": id, "to": to, "msg": msg.duplicate(true)})
		air.log.append({"from": id, "to": to, "msg": msg.duplicate(true)})
		return true


## The host the holder asks: cadence, steps, journal, corner.
class Host:
	extends RefCounted
	var cadence: Variant = 100.0
	var steps: Array = []
	var entries: Array = []
	var corners: int = 0

	func together_cadence() -> Variant:
		return cadence

	func together_steps(_from_ms: float, _to_ms: float) -> Array:
		return steps.duplicate()

	func together_journal(entry: Dictionary) -> Dictionary:
		entries.append(entry.duplicate(true))
		return {"ok": true}

	func together_happened() -> void:
		corners += 1


## The ring the screen model talks to: the four acts, as actions.gd routes them.
class Ring:
	extends RefCounted
	var together = null

	func act(id: String, args: Dictionary) -> Dictionary:
		match id:
			"act_start": return together.start(String(args.get("kind", "")))
			"act_join": return together.join(String(args.get("by", "")))
			"act_leave": return together.leave()
			"act_stop": return together.stop()
		return {"ok": false, "reason": "not built: " + id}


var air: Air = Air.new()
var phones: Array = []   # {mesh, host, hold, model, said: Array, seen: Dictionary, buzz: Array}
var names: Array = ["a", "b", "c"]


func _initialize() -> void:
	var dir: String = Keys.isolate("ws_together")
	for i in range(3):
		var mesh := Wire.new()
		mesh.key = Keys.key(i)
		mesh.air = air
		var host := Host.new()
		var hold = Together.new(mesh, dir.path_join("p%d.allies.json" % i), host)
		var ph: Dictionary = {"mesh": mesh, "host": host, "hold": hold, "said": [], "seen": {}, "buzz": [], "voiced": []}
		hold.voice = func(line: String) -> bool:
			ph.voiced.append([mesh.clock.get("instant_ms"), line])
			return true
		hold.buzz = func(ms: int) -> bool:
			ph.buzz.append([mesh.clock.get("instant_ms"), ms])
			return true
		check(hold.tick(0) is Dictionary, "[%s] the holder is built at the first tick with a key" % names[i])
		mesh.id = String(hold.session.my_id())
		hold.session.ask_shots = false  # (2026-12-07) the act mechanics; the shot ask: test_shot_ask_pair.gd
		air.meshes[mesh.id] = mesh
		var ring := Ring.new()
		ring.together = hold
		var m = ScreenModel.new()
		m.ring = ring
		ph["model"] = m
		ph["ring"] = ring
		phones.append(ph)
	for ph: Dictionary in phones:
		for other: Dictionary in phones:
			if other != ph:
				ph.mesh.links[other.mesh.id] = true
		ph.mesh.who = phones.map(func(p: Dictionary) -> String: return p.mesh.id)
	var nobody = Together.new(Wire.new(), dir.path_join("x.allies.json"), Host.new())
	check(nobody.tick(0) == null, "a holder with no key: the key `together` is null")
	_test_refusals()
	_test_first_act()
	_test_second_act()
	_test_outsiders()
	_test_rs1()
	for ph: Dictionary in phones:
		ph.hold.close()
	quit(1 if failed else 0)


func _id(i: int) -> String:
	return String(phones[i].mesh.id)


## One beat of all three phones at room instant `t` (null: the clock is not ready).
func _step(t: Variant) -> Array:
	var out: Array = []
	air.flush()
	for i in range(3):
		var ph: Dictionary = phones[i]
		ph.mesh.clock = {"ready": t != null, "instant_ms": t}
	for i in range(3):
		var ph: Dictionary = phones[i]
		var tg: Variant = ph.hold.tick(0)
		out.append(tg)
		var tk: Dictionary = Fakes.nothing()
		var peers: Array = []
		for j in range(3):
			if j != i:
				peers.append({"id": _id(j), "name": "hexy-" + names[j], "band": "here", "wedge": null, "hops": 1, "direct": true, "linked": true, "via": "", "skills": []})
		tk.merge({"mesh": {"state": "on", "why": null, "allow": false}, "together": tg, "together_seams": ph.hold.seams(),
			"room_time": ph.mesh.room_time(), "peers": peers, "nodes": [{"id": _id(i), "me": true}]}, true)
		ph.model.update(tk, int(t) if t != null else 0)
		for d: Dictionary in ph.model.stream_view(int(t) if t != null else 0):
			if String(d.id).begins_with("said:") and not ph.seen.has(String(d.id)):
				ph.seen[String(d.id)] = true
				ph.said.append(String(d.text))
	air.flush()
	return out


func _drop(i: int) -> Dictionary:
	for d: Dictionary in phones[i].model.stream_view(0):
		if String(d.get("kind", "")) == "together":
			return d
	return {}


func _test_refusals() -> void:
	var tg: Array = _step(null)
	check(tg[0].phase == "idle" and tg[0].offer == null and tg[0].why == null, "idle: no act, no offer, no reason")
	var r: Dictionary = phones[0].hold.start("rhythm")
	check(not r.ok and r.reason == ActSession.REASON_CLOCK, "a start with no room clock is refused with the session's reason (%s)" % r.reason)
	check(_step(null)[0].why == ActSession.REASON_CLOCK, "the reason is the key's why")
	for kind: String in ["song", "shot"]:
		r = phones[0].ring.act("act_start", {"kind": kind})
		var want: String = "not built" if kind == "song" else "plugin_unavailable"
		check(not r.ok and r.reason == want, "%s refuses with its seam's reason (%s)" % [kind, r.reason])
	# (ws3) the shot's seam is the camera door's own why, never "not built": no IxCap here
	check(phones[0].hold.seams().shot == {"ready": false, "why": "plugin_unavailable"}, "no camera plugin: the shot's seam says the door's why")
	check(phones[0].hold.own_shot() == {"ok": false}, "no room clock: this phone's own reading holds nothing (ShotGate.own_quality)")
	phones[0].host.cadence = null
	_step(90000)
	# (gd6 fix, build 696) a rhythm never fails for want of a cadence: 1 s a beat
	check(phones[0].hold.rhythm_period() == Together.SOLO_PERIOD_MS, "no cadence: the rhythm beats once a second")
	phones[0].host.cadence = 20.0
	check(phones[0].hold.rhythm_period() == Together.SOLO_PERIOD_MS, "a cadence outside 30 to 240 a minute: once a second too")
	check(phones[0].hold.rhythm_period({"period_ms": 800}) == 800, "a given period (a repeated gesture's) is kept")
	phones[0].host.cadence = 100.0
	check(phones[0].hold.rhythm_period() == 600, "a cadence of 100 a minute: 600 ms")
	check(air.log.is_empty(), "nothing was sent by a refusal")
	# (ws2) the song's seam: a host with no songs door is "not built"; the key carries the said lines (none yet)
	check(phones[0].hold.seams().song == {"ready": false, "why": "not built"}, "no songs door: the seam is not built, as the screen reads it")
	check((_step(100000)[0].lines as Array).filter(func(l: Variant) -> bool: return not str(l).contains("shot · ")).is_empty(), "the key `together` carries no song lines while no song has run (a refused shot says why)")


func _test_first_act() -> void:
	_step(100000)
	var r: Dictionary = phones[0].ring.act("act_start", {"kind": "rhythm"})
	check(r.ok, "a starts a rhythm with the room's members (%s)" % r.reason)
	var tg: Array = _step(100000)
	check(tg[0].phase == "counting" and tg[0].kind == "rhythm" and tg[0].by == _id(0) and tg[0].count == 5, "a counts down from 5")
	check(tg[1].phase == "offered" and tg[2].phase == "offered" and tg[1].offer is Dictionary and String(tg[1].offer.by) == _id(0),
		"b and c hold the offer")
	var db: Dictionary = _drop(1)
	var dc: Dictionary = _drop(2)
	check(not db.is_empty() and db.buttons == ["join"] and bool(db.fold) and not dc.is_empty(), "one drop each, one accept, a fold")
	phones[1].model.drop_pressed(db.id, "join", 100100)
	phones[2].model.drop_folded(dc.id, 100100)
	tg = _step(100200)
	check(tg[1].phase == "counting" and (tg[0].roster as Array).has(_id(1)) and not (tg[0].roster as Array).has(_id(2)),
		"b joined by its drop; the roster holds a and b")
	check(_drop(1).is_empty() and _drop(2).is_empty() and tg[2].phase == "offered", "the drops are gone; c folded it and stays offered")
	var allies: Dictionary = SafeWriteScript_read(phones[1].hold.allies_path)
	check(allies.ok and (allies.value as Array) == [_id(0)], "b keeps a as an ally in its own file")
	var go_at: Array = [null, null, null]
	var t: int = 100250
	var bad_phase: Array = []
	while t <= 112200:
		tg = _step(t)
		for i in range(3):
			if tg[i].go and go_at[i] == null:
				go_at[i] = t
			# the transition at its instant: counting before 105000, running from it; c stays offered
			var want: String = "offered" if i == 2 else ("counting" if t < 105000 else "running")
			if String(tg[i].phase) != want:
				bad_phase.append("%s@%d=%s" % [names[i], t, tg[i].phase])
		t += 250
	check(bad_phase.is_empty(), "counting up to the instant 105000, running from it, c offered throughout (%s)" % str(bad_phase))
	var at: int = 105000
	check(go_at[0] == at and go_at[1] == at and go_at[2] == null, "go at the same room instant on the joined phones, none on c (%s)" % str(go_at))
	for i in [0, 1]:
		var said: Array = phones[i].said
		var nums: Array = said.filter(func(s: String) -> bool: return s.ends_with(" in 5") or s.ends_with(" in 4") or s.ends_with(" in 3") or s.ends_with(" in 2") or s.ends_with(" in 1") or s == "go").map(func(s: String) -> String: return s.right(1) if s != "go" else s)
		check(nums == ["5", "4", "3", "2", "1", "go"], "[%s] the countdown said once each, then go (%s)" % [names[i], str(nums)])
	check(phones[2].said.filter(func(s: String) -> bool: return s.is_valid_int() or s == "go").is_empty(), "c says no countdown (no number, no go)")
	check(phones[2].voiced.is_empty(), "c says no countdown aloud")
	var spoken: Array = [[100000, "5"], [101000, "4"], [102000, "3"], [103000, "2"], [104000, "1"], [105000, "go"]]
	check(phones[0].voiced == spoken, "a says the count aloud at the room's instants (%s)" % str(phones[0].voiced))
	var spoken_b: Array = spoken.duplicate(true)
	spoken_b[0][0] = 100200
	check(phones[1].voiced == spoken_b, "b says the count aloud at the room's instants (%s)" % str(phones[1].voiced))
	var period: int = 600
	for i in [0, 1]:
		var buzz: Array = phones[i].buzz
		# one buzz per beat, on the first tick (a 250 grid) at or after the beat, none before 105000 or after the last tick 112000
		var want_buzz: Array = []
		for b: int in Beat.instants(period, at, at, 112000):
			# (gd6, build 746) a buzz is never more than LATE_BUZZ_MS off its beat: on this 250 ms
			# tick grid a beat whose tick comes later than that is skipped (the phone's frame
			# pulse buzzes it on time)
			var tick: int = int(ceilf(float(b) / 250.0)) * 250
			if tick - b <= Together.LATE_BUZZ_MS:
				want_buzz.append([tick, 60])
		check(buzz == want_buzz, "[%s] exactly one buzz per beat, only while the act runs (%d of %d)" % [names[i], buzz.size(), want_buzz.size()])
	check(phones[2].buzz.is_empty(), "c never buzzes")
	# b's steps fall on the beat; a's phone has none.
	phones[1].host.steps = Beat.instants(period, at, at, 112700)
	r = phones[0].ring.act("act_stop", {})
	check(r.ok, "the starter stops it for all")
	var n0: int = phones[0].buzz.size()
	for tt in [112400, 112800, 113000, 113250]:
		tg = _step(tt)
	check(tg[0].phase == "ended" and tg[1].phase == "ended", "ended on both")
	# the stop takes effect 500 ms on (STOP_LEAD_MS), at 112500: the beat at 112200 buzzes on the tick at 112400, the next (112800) never
	# (build 746) the beat at 112200 inside the stop's lead would be 200 ms late on the 112400 tick: skipped
	check(phones[0].buzz.size() == n0, "no buzz after the stop: the beat inside its lead comes too late on this tick, none after (%d, was %d)" % [phones[0].buzz.size(), n0])
	var res: Dictionary = tg[0].results
	check(res.size() == 2 and res.has(_id(0)) and res.has(_id(1)) and tg[1].results == res,
		"the results of both, the same on both phones (%s)" % str(res))
	check(res[_id(0)].on_beat == false and res[_id(1)].on_beat == true, "a judged off the beat with no steps; b on it")
	for i in [0, 1]:
		var e: Array = phones[i].host.entries
		check(e.size() == 1 and String(e[0].act) == "together rhythm" and e[0].feeds == true and not e[0].has("frame")
			and phones[i].host.corners == 1, "[%s] one journal entry of the act, corner 8" % names[i])
	check(phones[2].host.entries.is_empty(), "c, never joined, writes nothing")
	check(phones[0].said.any(func(s: String) -> bool: return s.contains("the first Hexy near on") and not s.contains("hexy-")), "the result is a said line (%s)" % str(phones[0].said.slice(-2)))


func _test_second_act() -> void:
	var t: int = 130000
	_step(t)
	var b_said: int = phones[1].said.size()
	var r: Dictionary = phones[0].hold.start("rhythm")
	check(r.ok, "a second rhythm (%s)" % r.reason)
	var tg: Array = _step(t)
	tg = _step(t + 100)
	check(tg[1].phase == "counting" and tg[1].offer == null and _drop(1).is_empty(), "b, a's ally, joined by itself: no drop")
	var joined_lines: Array = phones[1].said.slice(b_said).filter(func(s: String) -> bool: return s.begins_with("rhythm · "))
	check(joined_lines.size() == 1, "one said line for the act joined by itself (%s)" % str(phones[1].said.slice(b_said)))
	check(tg[2].phase == "offered" and not _drop(2).is_empty(), "c is offered the new act again")
	t += 100
	while t < 137000:
		tg = _step(t)
		t += 250
	var nb: int = phones[1].buzz.size()
	r = phones[1].ring.act("act_leave", {})
	check(r.ok, "b leaves")
	tg = _step(t)
	check(tg[1].phase == "left" and tg[0].phase == "running" and not (tg[0].roster as Array).has(_id(1)), "leave ends it for b only")
	var na: int = phones[0].buzz.size()
	while t < 140000:
		tg = _step(t)
		t += 250
	check(phones[1].buzz.size() == nb and phones[0].buzz.size() > na, "b buzzes no more; a goes on")
	phones[0].ring.act("act_stop", {})
	for k in range(4):
		tg = _step(t + 250 * k)
	check(tg[0].phase == "ended" and (tg[0].results as Dictionary).keys() == [_id(0)], "a's result alone")
	check(phones[0].host.entries.size() == 1 and phones[1].host.entries.size() == 1,
		"the second rhythm feeds neither phone without both signed reports")


func _test_outsiders() -> void:
	var t: int = 160000
	_step(t)
	var c: Dictionary = phones[2]
	var before: Array = c.hold.session.held_keys()
	# A phone not in the room (key 3), not linked: its start changes nothing.
	var stranger = ActSession.new(Keys.key(3))
	var s: Dictionary = stranger.start("rhythm", {"ready": true, "instant_ms": t}, [_id(2)], {"period_ms": 600})
	check(s.ok, "the stranger's own start is made")
	for row: Dictionary in s.send:
		c.mesh.wallet_heard.emit(stranger.my_id(), row.msg)
	check(c.hold.session.held_keys() == before and _step(t)[2].phase == "idle", "a message of an act from a phone not in the room changes nothing")
	# A real start from a, replayed and forged.
	phones[0].hold.start("rhythm")
	var start_msg: Dictionary = {}
	for row: Dictionary in air.log:
		if String(row.msg.get("m", "")) == "act_start" and row.to == _id(2):
			start_msg = row.msg
	_step(t)
	var held: Array = c.hold.session.held_keys()
	c.mesh.wallet_heard.emit(_id(0), start_msg)
	check(c.hold.session.held_keys() == held, "a replayed start changes nothing")
	var forged: Dictionary = start_msg.duplicate(true)
	forged["at"] = int(forged["at"]) + 1000
	c.mesh.wallet_heard.emit(_id(0), forged)
	check(c.hold.session.held_keys() == held and str(_step(t + 10)[2].offer.at) == str(start_msg.at), "a forged start changes nothing")
	c.mesh.wallet_heard.emit(_id(1), start_msg)
	check(c.hold.session.held_keys() == held, "a start carried by another phone than its signer changes nothing")


## (rs1) A senses stand-in: the footsteps' reading and instants, the telemetry road.
class FSenses:
	extends RefCounted
	var reading: Dictionary = {"cadence": null, "last": null}
	var instants: Array[int] = []
	var tele: Dictionary = {}

	func steps_reading() -> Dictionary:
		return reading.duplicate()

	func step_instants_since(since_ms: int) -> Array[int]:
		var out: Array[int] = ([] as Array[int])
		for i in instants:
			if i > since_ms:
				out.append(i)
		return out

	func telemetry_from_input() -> Dictionary:
		return tele


## A mesh stand-in whose room clock runs `off` ms ahead of the one clock.
class FMesh:
	extends RefCounted
	var off: float = 5000.0
	var ready: bool = true

	func room_to_local(t: float) -> Variant:
		return t - off if ready else null

	func local_to_room(t: float) -> Variant:
		return t + off if ready else null


class FRing:
	extends RefCounted
	var receipts = null
	var senses = null
	var mesh = null
	var history = null
	var journal = _Jr.new()
	var said_ok: Array = []

	func act(id: String, args: Dictionary) -> Dictionary:
		said_ok.append([id, args])
		return {"ok": true, "reason": ""}


func _test_rs1() -> void:
	var fr := FRing.new()
	fr.receipts = _Rec.new(Keys.isolate("rs1_receipts").path_join("r.json"))
	fr.senses = FSenses.new()
	fr.mesh = FMesh.new()
	var ac = ActionsScript.new(fr)
	check(ac.together_cadence() == null, "rs1: no footsteps, no telemetry: the cadence is absent")
	fr.senses.tele = {"steps_per_min": 88.0}
	check(ac.together_cadence() == 88.0, "rs1: the telemetry road stays the fallback")
	fr.senses.reading = {"cadence": 0, "last": 1}
	fr.senses.tele = {}
	check(ac.together_cadence() == null, "rs1b: a cadence of 0 is absent (null)")
	fr.senses.tele = {"steps_per_min": 88.0}
	fr.senses.reading = {"cadence": 102, "last": 1}
	check(ac.together_cadence() == 102, "rs1: the footsteps' cadence first")
	fr.senses.instants = [1000, 4000, 5000, 9000] as Array[int]
	var got: Array = ac.together_steps(8000.0, 13000.0)
	check(got == [9000.0, 10000.0], "rs1: steps between two room instants, answered in room instants (%s)" % str(got))
	fr.mesh.ready = false
	check(ac.together_steps(8000.0, 13000.0).is_empty(), "rs1: no room clock, no steps")
	# the song's lines are said once each
	var m = ScreenModel.new()
	var tk: Dictionary = Fakes.nothing()
	tk.merge({"together": {"phase": "ended", "kind": "song", "by": "zz", "count": null, "go": false, "roster": [], "offer": null,
		"results": {}, "why": null, "lines": [{"id": "l1", "text": "first line"}, {"id": "l2", "text": "second line"}]}}, true)
	var texts: Callable = func() -> Array:
		var out: Array = []
		for d: Dictionary in m.stream_view(10):
			out.append(String(d.get("text", "")))
		return out
	for t in [10, 20, 30]:
		m.update(tk, t)
	var n1: int = (texts.call() as Array).count("first line")
	check(n1 == 1 and (texts.call() as Array).count("second line") == 1, "rs1: each line of the key said once over three ticks (%d)" % n1)
	tk["together"]["lines"].append({"id": "l3", "text": "third line"})
	m.update(tk, 40)
	check((texts.call() as Array).count("third line") == 1 and (texts.call() as Array).count("first line") == 1, "rs1: a new line is said, the old not again")
	# (build 726: every line said twice ~10 s after a shot) the ids carry their own act's
	# key, so an offer or a forgotten act never makes an old line new again
	var tk3: Dictionary = tk.duplicate(true)
	tk3["together"]["phase"] = "offered"
	m.update(tk3, 50)
	tk3["together"]["phase"] = "ended"
	m.update(tk3, 60)
	tk3["together"]["kind"] = null
	tk3["together"]["by"] = null
	m.update(tk3, 70)
	check((texts.call() as Array).count("first line") == 1, "rs1b: the same line id is said once, through an offer and a forgotten act")
	# a join from 08's cell folds the chat's offer drop
	var m2 = ScreenModel.new()
	var r2 := FRing.new()
	m2.ring = r2
	var tk2: Dictionary = Fakes.nothing()
	tk2.merge({"together": {"phase": "offered", "kind": "song", "by": "zz", "count": null, "go": false, "roster": [],
		"offer": {"act": "song", "by": "zz"}, "results": {}, "why": null, "lines": []}}, true)
	m2.update(tk2, 5)
	check(not m2._together_offer().is_empty(), "rs1: the offer stands before the join")
	m2._do("act_join", {"by": "zz"}, "", 6)
	check(m2._together_offer().is_empty() and r2.said_ok.size() == 1, "rs1: a join from 08's cell folds the offer drop")
	# the join from the chat folds through the same one road
	var m3 = ScreenModel.new()
	var r3 := FRing.new()
	m3.ring = r3
	m3.update(tk2, 5)
	m3.drop_pressed("together:song", "join", 6)
	check(m3._together_offer().is_empty() and r3.said_ok.size() == 1, "rs1b: a join from the chat folds the offer, one act call")


class _Jr:
	extends RefCounted

	func feeds_since(_t: int) -> Array:
		return []


class _Rec:
	extends RefCounted
	var path: String = ""

	func _init(p: String) -> void:
		path = p


static func SafeWriteScript_read(path: String) -> Dictionary:
	return preload("res://scripts/logic/journal/safe_write.gd").read_json(path)


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true
