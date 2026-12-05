extends SceneTree
## OWN TEST (s6 screen; moved out of test_screen.gd by wire-s, rewritten by face-l3):
## 06 SHARE, the sixth face (scripts/integration/model/share.gd), headless.
##   absent    with the ring holding nothing: the face draws only the six kind words,
##             no card (row kept), the frame text in the chat line
##   actions   the jump to 05 (the model's own id)
##   backend   an offer that came in raises Keep / Refuse and Keep -> share_keep
##   wallet    console tests 6, 7, 9, 10, 12, 14: the balance packed as coins (exact
##             above 19), the web of the newest entries, the six kinds' states, the
##             recipient nodes, a kind chosen then a node touched twice
##   transfers an event's state as the drawing's transfer; the exchange's steps
##   exchange  the handles of an exchange that waits for me or failed
## Ticks here are built with the shapes of reports/wire-a.md (real keys, not demonstration data).

const ScreenModel = preload("res://scripts/integration/screen_model.gd")
const ScreenScript = preload("res://ui/screen.gd")
const Fakes = preload("res://tests/integration/support/screen_fakes.gd")
const Share = preload("res://scripts/integration/model/share.gd")
const FaceScript = preload("res://ui/faces/face_share.gd")
const Sense = preload("res://scripts/integration/model/sense.gd")
const SIZE: Vector2 = Vector2(400, 890)

var failed: bool = false


## A backend that records every act and answers ok (or the reason it was told to refuse with).
class Rec:
	extends RefCounted
	var calls: Array = []
	var refuse: Dictionary = {}

	func act(id: String, args: Dictionary) -> Dictionary:
		calls.append([id, args])
		if refuse.has(id):
			return {"ok": false, "reason": String(refuse[id])}
		return {"ok": true, "reason": ""}


func _initialize() -> void:
	_test_absent()
	_test_actions()
	_test_backend()
	_test_coins_web()
	_test_kinds()
	_test_sending()
	_test_transfers()
	_test_exchange()
	_test_pay_new_only()
	_test_learn_autosave()
	_test_cover_touch()
	_test_cells_hit()
	quit(1 if failed else 0)


## (owner GO 2026-10-29: "catching stopped: light" 3 s in) covering the phone's top touches
## the screen outside the card: while a try is open that touch does not close the card.
func _test_cover_touch() -> void:
	var rec := Rec.new()
	var m = _model(_fixture({"learn": {"state": "recording", "auto": true, "explicit": true, "input": "light", "armed": true, "armed_s": 4.0, "tries": []}}), rec)
	_at(m, 4)
	m.set_meta("sense_card", {"face": 4, "input": "light"})
	m.set_meta("sense_catching", true)
	m.face_tap({"do": "sense_close", "outside": true}, 50)
	check(Sense.is_open(m) and not rec.calls.any(func(c: Array) -> bool: return String(c[0]) == "learn_record_discard"), "a touch outside the card while a try is open: the card stays, nothing discarded")
	m.face_tap({"do": "sense_close"}, 60)
	check(not Sense.is_open(m), "its close handle still closes it")


## (build 732) the pay picker lists only what this phone does not hold from that Hexy.
func _test_pay_new_only() -> void:
	var held: Array = [{"name": "Motion 1 2", "from_id": "p1", "from_name": "Motion 1"}, {"name": "wave", "from_id": "p1"}, {"name": "tilt", "from_id": ""}]
	var m = _model(_fixture({"peers": [_peer("p1", 0, 1, {"skills": ["Motion 1", "wave", "tilt"]})], "records": held}))
	m.face_tap({"do": "to", "id": "p1", "name": "hexy-p1", "linked": true}, 10)
	var v: Dictionary = m.face_view(6)
	check(v.pay_skills == ["tilt"] and not bool(v.pay_nothing_new), "the picker hides Motion 1 and wave (bought from p1), keeps tilt (own skill of that name) (%s)" % str(v.pay_skills))
	var m2 = _model(_fixture({"peers": [_peer("p1", 0, 1, {"skills": ["Motion 1", "wave"]})], "records": held}))
	m2.face_tap({"do": "to", "id": "p1", "name": "hexy-p1", "linked": true}, 10)
	var v2: Dictionary = m2.face_view(6)
	var pay: Array = (v2.activity_doors as Array).filter(func(d: Dictionary) -> bool: return String(d.name) == "pay")
	check(bool(v2.pay_nothing_new) and pay.size() == 1 and String(pay[0].why) == "nothing new to buy", "nothing new: the pay door is dim, saying why (%s)" % str(pay))


## (build 732) three tries in and the card closed: the skill is saved, not dropped.
func _test_learn_autosave() -> void:
	var rec := Rec.new()
	var m = _model(_fixture({"learn": {"state": "finished", "auto": true, "explicit": true, "input": "motion", "needed": 3,
		"tries": [{"n": 1, "ok": true}, {"n": 2, "ok": true}, {"n": 3, "ok": true}]}}), rec)
	m.set_meta("sense_card", {"face": 4, "input": "motion"})
	Sense.close(m, 20)
	var saves: Array = rec.calls.filter(func(c: Array) -> bool: return String(c[0]) == "learn_record_save")
	check(saves.size() == 1 and String(saves[0][1].get("name", "")) != "", "closing with the tries in saves the skill under its name (%s)" % str(rec.calls))
	var rec2 := Rec.new()
	var m2 = _model(_fixture({"learn": {"state": "recording", "auto": true, "explicit": true, "input": "motion", "needed": 3,
		"tries": [{"n": 1, "ok": true}, {"n": 2, "ok": false, "why": "too small"}]}}), rec2)
	m2.set_meta("sense_card", {"face": 4, "input": "motion"})
	m2.set_meta("sense_catching", true)
	Sense.close(m2, 30)
	check(rec2.calls.any(func(c: Array) -> bool: return String(c[0]) == "learn_record_discard") and _said(m2, 31).contains("Not saved: 1 of 3 tries caught"),
		"closing before the tries are in says why nothing was saved (%s)" % _said(m2, 31))


func _screen(m: Object, sz: Vector2) -> Control:
	var s: Control = ScreenScript.new()
	root.add_child(s)
	s.set_anchors_preset(Control.PRESET_TOP_LEFT)
	s.position = Vector2.ZERO
	s.size = sz
	s.call("bind", m)
	return s


## Put the model at state n with no turn running.
func _at(m: Object, n: int) -> void:
	m.turn_until_ms = 0
	m.go(n, 0)
	m.turn_until_ms = 0


func _feed(m: Object, fb: Object, t: int) -> void:
	var tk: Dictionary = Fakes.nothing()
	tk.merge(fb.call("tick_fields", 0.7), true)
	m.update(tk, t)


func _peer(id: String, wedge: Variant, hops: int, extra: Dictionary = {}) -> Dictionary:
	var p: Dictionary = {"id": id, "name": "hexy-" + id, "ring": "here", "band": "here", "bearing": null, "wedge": wedge, "hexagram": null, "d": null,
		"linked": hops == 1, "hops": hops, "direct": hops == 1, "via": "" if hops == 1 else "a", "skills": [], "near_s": 12.0}
	p.merge(extra, true)
	return p


func _tick(extra: Dictionary) -> Dictionary:
	var tk: Dictionary = Fakes.nothing()
	tk["mesh"] = {"state": "on", "why": null, "allow": false}
	tk.merge(extra, true)
	return tk


func _model(extra: Dictionary, rec: Object = null) -> Object:
	var m = ScreenModel.new()
	if rec != null:
		m.ring = rec
	m.update(_tick(extra), 0)
	_at(m, 6)
	return m


func _said(m: Object, t: int) -> String:
	return String(m.chat_line(t)["text"])


func _wallet(balance: int, entries: Array = [], hours: int = 0) -> Dictionary:
	return {"balance": balance, "entries": entries, "holds": {"skills": 1, "coins": balance, "history_hours": hours}}


## Entries chained to two parents each, as wallet_view gives them (oldest first, "" where a parent is absent).
func _chain(n: int, prefix: String = "e") -> Array:
	var out: Array = []
	for i in range(n):
		out.append({"id": "%s%d" % [prefix, i], "kind": "mint", "parents": ["%s%d" % [prefix, i - 1] if i > 0 else "", "%s%d" % [prefix, i - 2] if i > 1 else ""], "void": false})
	return out


func _fixture(extra: Dictionary = {}) -> Dictionary:
	var tk: Dictionary = {"peers": [_peer("p1", 0, 1, {"skills": ["x"]}), _peer("p2", 2, 2)], "records": [{"name": "wave"}], "events": [],
		"wallet": _wallet(3, [], 5), "exchange": null}
	tk.merge(extra, true)
	return tk


func _kind_states(m: Object) -> Dictionary:
	var out: Dictionary = {}
	for k in m.face_view(6)["kinds"]:
		out[String(k["kind"])] = k
	return out


func _test_absent() -> void:
	var m = ScreenModel.new()
	m.update(Fakes.nothing(), 1000)
	var s: Control = _screen(m, SIZE)
	_at(m, 6)
	s.call("refresh", 2000)
	var cube: Control = s.get("cube")
	var f: Control = cube.get("face")
	var words: Array = (f.get("items") as Array).filter(func(it): return it["type"] == "text").map(func(it): return String(it["text"]))
	words.sort()
	# (b205c, mock v7) the six acts are the shell's ring cells (each named, a tap selects, again
	# starts: one button); the disc holds the stage and the seats, no words while nobody is near
	var cells: Array = ((cube.call("ring_plan") as Dictionary).get("cells", []) as Array).map(func(c): return String(c.word))
	check(words.is_empty() and cells == ["rhythm", "song", "shot", "look", "live", "pay"],
		"absent 06 draws Share's six act cells on the ring and nothing else (%s | %s)" % [str(words), str(cells)])
	var v: Dictionary = m.face_view(6)
	var st: Dictionary = _kind_states(m)
	check(v["wallet"] == null and v["coins"] == null and (v["web"] as Array).is_empty() and (v["nodes"] as Array).is_empty() and (v["transfers"] as Array).is_empty()
		and v["skill_exchange"] == null and v["chosen"] == "" and v["absent"], "absent 06: no wallet, no coin, no web, no node, no transfer, no exchange")
	var all_dim: bool = true
	for k in st:
		all_dim = all_dim and st[k]["state"] == "dim"
	check(all_dim and st["skill"]["n"] == 0 and st["coin"]["n"] == null and st["history"]["n"] == null and st["figure"]["n"] == null, "absent 06: six dim kinds, none counted (skills 0, the rest not held)")
	var card: Dictionary = m.card_view()
	# (2ee5860) Hexy asks the birth in the chat on opening (state 1 or 5): that one line is not a card.
	var rest: Array = (s.get("model").call("stream_view") as Array).filter(func(d): return not str(d).contains("When were you born?"))
	check(not card["visible"] and rest.is_empty(), "absent 06: no model, no card -- the row stays reserved, but for the birth ask (%s)" % str(rest))
	var line: String = m.chat_line(2000)["text"]
	check(line == "Hexy · " + String(ScreenModel.STATES[5]["line"]), "absent 06: the chat line is the frame text (%s)" % line)
	check(ScreenModel.NO_SEND == Share.NO_SEND, "the model keeps the NO_SEND word its alias reads")
	s.free()


func _test_actions() -> void:
	var m = ScreenModel.new()
	m.update(Fakes.nothing(), 0)
	_at(m, 6)
	m.face_tap({"do": "jump", "n": 5}, 7000)
	check(m.state == 5, "06 Connect (data-jump) -> 05")


func _test_backend() -> void:
	var fb := Fakes.FakeBackend.new()
	# The mesh is on, as it is once Allow all was tapped on 05: the peer and its offer are on the tick.
	fb.mesh_on = true
	var m = ScreenModel.new()
	m.ring = fb
	_feed(m, fb, 0)
	_at(m, 6)
	_feed(m, fb, 5000)
	var v: Dictionary = m.face_view(6)
	check(int(v["records"]) == 1 and String(v["record"]) == "wave" and (v["incoming"] as Array).size() == 1 and v["mesh_on"],
		"06: the saved skill, the peer's offer and the mesh on come through (the keys other tests read)")
	var card: Dictionary = m.card_view()
	check(card["visible"] and card["kind"] == "keep", "06: an offer that came in raises Keep / Refuse")
	m.card_accept(5200)
	check(fb.calls[-1] == ["share_keep", {"event": "t-1"}], "06: Keep -> share_keep {event}")
	m.card_dismiss(5300)
	check(fb.calls[-1] == ["share_refuse", {"event": "t-1"}], "06: Refuse -> share_refuse {event}")
	m.face_tap({"do": "incoming", "event": {"id": "t-1", "item": "stretch", "peer_name": "hexy-b2"}}, 5400)
	check(not m.override.is_empty() and m.override["yes_act"] == "share_keep", "06: the hexagon of an offer that waits raises Keep / Refuse")
	m.face_tap({"do": "state", "event": {"item": "stretch", "dir": "out", "peer_name": "hexy-b2", "state": "failed", "why": "no ack"}}, 5500)
	check(_said(m, 5500) == "Hexy · stretch to a Hexy near: failed — no ack", "06: the hexagon of an exchange says its state and why (%s)" % _said(m, 5500))


func _test_coins_web() -> void:
	check(Share.coins(null) == null and Share.coins("3") == null, "no balance held: no coin reading")
	check(Share.coins(0) == {"count": 0, "cells": 0, "overflow": false}, "console 6: zero coins: no cell, no overflow")
	var ok: bool = true
	for n in [1, 7, 19]:
		var c: Dictionary = Share.coins(n)
		ok = ok and c["cells"] == n and c["count"] == n and not c["overflow"]
	check(ok, "console 6: 1, 7 and 19 coins are 1, 7 and 19 cells")
	check(Share.coins(20) == {"count": 20, "cells": 19, "overflow": true} and Share.coins(1000000) == {"count": 1000000, "cells": 19, "overflow": true},
		"console 6: above 19 the full 19 cells and the exact count")
	check(Share.coins(-4) == {"count": 0, "cells": 0, "overflow": false}, "a balance below zero reads as none")
	# The wallet of the tick: balance and entries; at most the newest 50; an unreadable wallet is null.
	var m = _model(_fixture({"wallet": _wallet(60, _chain(60), 2)}))
	var v: Dictionary = m.face_view(6)
	check((v["web"] as Array).size() == 50 and v["web"][0]["id"] == "e10" and v["web"][49]["id"] == "e59" and v["coins"]["overflow"] and v["coins"]["count"] == 60,
		"the web holds the newest 50 of the wallet's entries; the balance is exact")
	check(v["web"][11]["id"] == "e21" and v["web"][11]["parents"] == ["e20", "e19"] and v["web"][0]["parents"] == ["e9", "e8"], "an entry keeps its two parents")
	m.update(_tick(_fixture({"wallet": _wallet(2, [{"id": "a", "kind": "mint", "parents": ["", ""], "void": false}, {"id": "b", "kind": "pay", "parents": ["a", ""], "void": true},
		{"id": "", "kind": "mint", "parents": [], "void": false}, "x"])})), 10)
	var web: Array = m.face_view(6)["web"]
	check(web.size() == 2 and web[0]["kind"] == "mint" and not web[0]["void"] and web[1]["kind"] == "pay" and web[1]["void"] and web[1]["parents"] == ["a", ""],
		"console 10: a void payment stays in the web marked void; an entry with no id is dropped")
	for bad in [null, {"balance": "3", "entries": []}, {"balance": 3}, {"entries": []}, 5]:
		m.update(_tick(_fixture({"wallet": bad})), 20)
		check(m.face_view(6)["wallet"] == null and m.face_view(6)["coins"] == null and (m.face_view(6)["web"] as Array).is_empty(), "a wallet that cannot be read (%s) is absent, not zero" % str(bad))
	m.update(_tick(_fixture({"wallet": _wallet(0)})), 30)
	check(m.face_view(6)["coins"] == {"count": 0, "cells": 0, "overflow": false} and (m.face_view(6)["web"] as Array).is_empty(),
		"console 12: a fresh readable wallet is zero coins and no entry")
	check(Array(FaceScript.KINDS) == Array(Share.KINDS), "the model and the drawing agree on the six kinds (sh1: the web is the 64 board now)")


func _test_kinds() -> void:
	var m = _model(_fixture())
	var st: Dictionary = _kind_states(m)
	check(st["skill"]["state"] == "solid" and st["skill"]["n"] == 1, "console 8: a skill held and a Hexy linked directly: solid")
	check(st["coin"]["state"] == "outline" and st["coin"]["n"] == 3 and st["history"]["state"] == "outline" and st["history"]["n"] == 5,
		"a coin and the hours held but with no way to go by hand now: outlined, counted")
	check(st["figure"]["state"] == "dim" and st["song"]["state"] == "dim" and st["shot"]["state"] == "dim" and st["figure"]["n"] == null,
		"console 8: nothing held (a figure, a song, a shot): dim, not counted")
	m.update(_tick(_fixture({"peers": [_peer("p2", 2, 2)]})), 10)
	check(_kind_states(m)["skill"]["state"] == "outline", "console 8: a skill held and no Hexy linked directly: outlined")
	m.update(_tick(_fixture({"peers": null})), 10)
	check(_kind_states(m)["skill"]["state"] == "outline" and (m.face_view(6)["nodes"] as Array).is_empty(), "the mesh absent: no node, a skill only outlined")
	m.update(_tick(_fixture({"records": []})), 10)
	check(_kind_states(m)["skill"]["state"] == "dim" and _kind_states(m)["skill"]["n"] == 0, "no saved skill: dim")
	m.update(_tick(_fixture({"wallet": null})), 10)
	check(_kind_states(m)["coin"]["n"] == null and _kind_states(m)["coin"]["state"] == "dim" and _kind_states(m)["history"]["n"] == null,
		"no readable wallet: the coin and the hours are not held, dim")
	m.update(_tick(_fixture({"wallet": _wallet(0, [], 0)})), 10)
	check(_kind_states(m)["coin"]["n"] == 0 and _kind_states(m)["coin"]["state"] == "dim" and _kind_states(m)["history"]["n"] == 0,
		"a readable wallet with nothing in it: counted zero, dim")
	m.update(_tick(_fixture()), 10)
	var nodes: Array = m.face_view(6)["nodes"]
	check(nodes.size() == 1 and nodes[0] == {"id": "p1", "name": "hexy-p1", "linked": true}, "one recipient node per Hexy linked directly: a Hexy heard through another is none")


func _test_sending() -> void:
	var rec := Rec.new()
	var m = _model(_fixture({"records": [{"name": "wave"}, {"name": "stretch"}]}), rec)
	m.face_tap({"do": "to", "id": "p1", "name": "hexy-p1", "linked": true}, 10)
	check(_said(m, 10) == "Hexy · hexy-p1 selected; choose an act" and m.face_view(6).selected_peer == "p1" and rec.calls.is_empty(),
		"a node touched before a kind selects the linked Hexy without starting an act")
	m.face_tap({"do": "pick", "kind": "figure"}, 20)
	check(_said(m, 20) == "Hexy · no figure held" and m.face_view(6)["chosen"] == "", "a kind not held says so and is not chosen")
	m.face_tap({"do": "pick", "kind": "coin"}, 30)
	check(_said(m, 30) == "Hexy · a coin pays only for a skill" and m.face_view(6)["chosen"] == "", "a coin has no way to go by itself: it says so")
	m.face_tap({"do": "pick", "kind": "history"}, 40)
	check(not _said(m, 40).contains("history goes") and m.face_view(6)["chosen"] == "", "(cl2) history is not picked by hand and the chat says nothing of it")
	m.face_tap({"do": "pick", "kind": "skill"}, 50)
	check(_said(m, 50) == "Hexy · choose a linked Hexy for wave" and m.face_view(6)["chosen"] == "skill", "console 9: a kind chosen: choose a linked Hexy (for the saved skill that is picked)")
	m.face_tap({"do": "pick", "kind": "skill"}, 60)
	check(_said(m, 60) == "Hexy · choose a linked Hexy for stretch" and m.picked == 1, "the skill touched again picks the next saved skill")
	m.face_tap({"do": "to", "id": "p2", "name": "hexy-p2"}, 70)
	check(_said(m, 70) == "Hexy · not linked directly" and rec.calls.is_empty(), "a Hexy heard through another cannot receive")
	m.face_tap({"do": "to", "id": "p1", "name": "hexy-p1", "linked": true}, 80)
	check(_said(m, 80) == "Hexy · send stretch to hexy-p1; touch their node again to confirm" and rec.calls.is_empty() and m.to_peer == "hexy-p1",
		"console 9: the first touch of a node says what goes where; nothing is sent")
	m.face_tap({"do": "to", "id": "p1", "name": "hexy-p1", "linked": true}, 90)
	check(rec.calls == [["share_send", {"record": "stretch", "peer": "p1"}]], "console 9: the second touch sends the skill (share_send {record, peer id})")
	m.face_tap({"do": "to", "id": "p1", "name": "hexy-p1", "linked": true}, 100)
	check(rec.calls.size() == 1 and _said(m, 100).contains("send stretch"), "after a send the next touch starts over: it asks again")
	m.face_tap({"do": "pick", "kind": "skill"}, 110)
	m.face_tap({"do": "to", "id": "p1"}, 120)
	check(rec.calls.size() == 1, "choosing a kind again resets the waiting node")
	# A Hexy heard directly but not linked yet.
	var m2 = _model(_fixture({"peers": [_peer("p1", 0, 1, {"linked": false})]}))
	m2.face_tap({"do": "pick", "kind": "skill"}, 10)
	m2.face_tap({"do": "to", "id": "p1"}, 20)
	check(_said(m2, 20) == "Hexy · not linked yet", "a Hexy heard directly but not linked yet: not linked yet")
	# No Hexy linked directly.
	var m3 = _model(_fixture({"peers": [_peer("p2", 2, 2)]}))
	m3.face_tap({"do": "pick", "kind": "skill"}, 10)
	check(_said(m3, 10) == "Hexy · no Hexy linked directly" and m3.face_view(6)["chosen"] == "", "console 9: no Hexy linked directly")
	# The backend's reason is said as it is.
	var rec4 := Rec.new()
	rec4.refuse["share_send"] = "not linked with hexy-p1 yet: a link needs 10 s near"
	var m4 = _model(_fixture(), rec4)
	m4.face_tap({"do": "pick", "kind": "skill"}, 10)
	m4.face_tap({"do": "to", "id": "p1"}, 20)
	m4.face_tap({"do": "to", "id": "p1"}, 30)
	check(_said(m4, 30) == "Hexy · not linked with hexy-p1 yet: a link needs 10 s near", "a send the backend refuses says its reason")
	var ids: Array = Array(Share.TAPS)
	var src: String = FileAccess.get_file_as_string("res://scripts/integration/model/share.gd")
	var missing: Array = ids.filter(func(i): return not src.contains("\"%s\":" % i))
	check(missing.is_empty(), "every tap id of 06 has its branch in its file %s" % str(missing))


func _ev(id: String, dir: String, peer: String, state: String) -> Dictionary:
	return {"id": id, "dir": dir, "item": "wave", "peer": peer, "peer_name": "hexy-" + peer, "state": state, "why": null}


func _test_transfers() -> void:
	var m = _model(_fixture({"events": [_ev("a", "out", "p1", "pending")]}))
	var t: Array = m.face_view(6)["transfers"]
	check(t.size() == 1 and t[0]["to"] == "p1" and t[0]["state"] == "pending" and t[0]["t"] == 0.9 and not t[0]["hollow"] and t[0]["dir"] == "out",
		"console 9: pending leaves the centre and stops at 90 % of the way to its node")
	var want: Dictionary = {"delivered": ["arrived", 1.0], "kept": ["arrived", 1.0], "failed": ["lost", 0.5], "refused": ["refused", 0.5]}
	var ok: bool = true
	for st in want:
		m.update(_tick(_fixture({"events": [_ev("a", "out", "p1", st)]})), 10)
		var tt: Array = m.face_view(6)["transfers"]
		ok = ok and tt.size() == 1 and tt[0]["state"] == want[st][0] and tt[0]["t"] == want[st][1]
	check(ok, "console 10: delivered and kept are arrived (at the node), failed is lost and refused stops at half way: nothing arrives that was not acknowledged")
	m.update(_tick(_fixture({"events": [_ev("a", "out", "p1", "failed"), _ev("b", "out", "p1", "delivered")]})), 10)
	check(m.face_view(6)["transfers"].size() == 1 and m.face_view(6)["transfers"][0]["state"] == "arrived", "the newest event of a Hexy wins")
	m.update(_tick(_fixture({"events": [_ev("a", "in", "p1", "offered")]})), 10)
	t = m.face_view(6)["transfers"]
	check(t.size() == 1 and t[0]["state"] == "offered" and t[0]["hollow"] and t[0]["t"] == 0.75 and t[0]["dir"] == "in", "an offer that waits for me is a hollow hexagon near its node")
	m.update(_tick(_fixture({"events": [_ev("a", "in", "p1", "kept"), _ev("b", "in", "p1", "refused"), _ev("c", "out", "p1", "odd")]})), 10)
	check((m.face_view(6)["transfers"] as Array).is_empty(), "an offer kept or refused, a state the mesh never gives: nothing drawn")
	check(not (Share.transfer_state({"dir": "out", "state": ""}) is String) and Share.transfer_state({"dir": "in", "state": "offered"}) == "offered", "the states map one to one")


func _test_exchange() -> void:
	var steps: Dictionary = {"confirm": [0, 0.9], "receive": [1, 0.75], "staged": [2, 0.6], "restore": [3, 0.45]}
	var ok: bool = true
	var m = _model(_fixture())
	check(m.face_view(6)["skill_exchange"] == null and (m.face_view(6)["transfers"] as Array).is_empty(), "no request, no exchange")
	for s in steps:
		m.update(_tick(_fixture({"exchange": {"peer": "p1", "name": "x", "step": s, "done": false, "reason": null, "tx": "t", "started_ms": 1}})), 10)
		var x: Dictionary = m.face_view(6)["skill_exchange"]
		ok = ok and x["index"] == steps[s][0] and x["t"] == steps[s][1] and x["state"] == "pending" and not x["failed"] and x["confirm"] == (s == "confirm")
	check(ok, "the exchange's steps walk from the node toward the centre: confirm .9, receive .75, staged .6, restore .45 (pending)")
	m.update(_tick(_fixture({"exchange": {"peer": "p1", "name": "x", "step": "done", "done": true, "reason": null, "tx": "t", "started_ms": 1}})), 10)
	var d: Dictionary = m.face_view(6)["skill_exchange"]
	check(d["state"] == "arrived" and d["index"] == 4 and d["t"] == 0.3 and not d["confirm"] and not d["failed"], "done: arrived at the centre end, nothing waits")
	m.update(_tick(_fixture({"exchange": {"peer": "p1", "name": "x", "step": "failed", "done": true, "reason": "link lost", "tx": "t", "started_ms": 1}})), 10)
	var f: Dictionary = m.face_view(6)["skill_exchange"]
	check(f["state"] == "lost" and f["failed"] and f["index"] == -1 and f["t"] == 0.5 and f["reason"] == "link lost", "failed: lost, stops half way, the reason is kept")
	m.update(_tick(_fixture({"exchange": {"peer": "p1", "name": "x", "step": "restore", "done": true, "reason": "no room", "tx": "t", "started_ms": 1}})), 10)
	check(m.face_view(6)["skill_exchange"]["failed"], "a finished exchange that has a reason failed, whatever its last step")
	var tr: Array = m.face_view(6)["transfers"]
	check(tr.size() == 1 and tr[0]["dir"] == "xchg" and tr[0]["to"] == "p1" and tr[0]["state"] == "lost", "the exchange is the last transfer of the view")
	# The handles are the acts.
	var rec := Rec.new()
	var m2 = _model(_fixture({"exchange": {"peer": "p1", "name": "x", "step": "confirm", "done": false, "reason": null, "tx": "", "started_ms": 1}}), rec)
	m2.face_tap({"do": "exch_confirm"}, 10)
	m2.face_tap({"do": "exch_refuse"}, 20)
	m2.face_tap({"do": "exch_retry"}, 30)
	check(rec.calls == [["skill_confirm", {}], ["skill_refuse", {}], ["skill_retry", {}]], "confirm, refuse and retry are the acts skill_confirm, skill_refuse, skill_retry")
	check(not _said(m2, 30).contains("skill_retry") and m2.logged.has("done: skill_retry"),
		"a done act with no words never shows its action id to a person; it goes to the log (%s)" % _said(m2, 30))
	rec.refuse = {"skill_retry": "no running exchange"}
	m2.face_tap({"do": "exch_retry"}, 40)
	check(_said(m2, 40) == "Hexy · no running exchange", "a refused act still says the backend's own reason (%s)" % _said(m2, 40))


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true


## (gd6, build 787: the shot tap landed on pick_shot) no kind handle on Share; each act
## cell's centre hits that cell's own door, and tapping it says door_tap.
func _test_cells_hit() -> void:
	var m = _model({"X": 21, "wallet": _wallet(3, _chain(3))})
	var s: Control = _screen(m, SIZE)
	_at(m, 6)
	s.call("refresh", 2000)
	var f: Control = (s.get("cube") as Control).get("face")
	var hits: Array = f.get("hits")
	var picks: Array = hits.filter(func(h): return String((h["action"] as Dictionary).get("do", "")) == "pick")
	check(picks.is_empty(), "Share draws no pick_* handle (%d)" % picks.size())
	# (b205c, mock v7) each act cell is a ring cell: its centre hits that cell, the cell's id is its act
	var cube: Control = s.get("cube")
	var ring: Array = m.ring_cells()
	var seen: Array = []
	for rc: Dictionary in (cube.call("ring_plan") as Dictionary).get("cells", []):
		var k: int = int(cube.call("ring_cell_at", Vector2(rc.at)))
		check(k >= 0 and k < ring.size() and String(ring[k].id) == String(rc.id), "the %s cell's centre hits its own cell (%d)" % [String(rc.id), k])
		seen.append(String(rc.id))
	check(hits.filter(func(h): return String((h["action"] as Dictionary).get("do", "")) == "share_cell").is_empty(), "no act cell inside the disc")
	seen.sort()
	var want: Array = ["live", "look", "pay", "rhythm", "shot", "song"]
	check(seen == want, "six act cells, each with its hit (%s)" % str(seen))
