extends SceneTree
## OWN TEST (s6 screen; moved out of test_screen.gd by wire-s, rewritten by face-l3):
## 05 CONNECT, the fifth face (scripts/integration/model/connect.gd), headless.
##   absent    with the ring holding nothing: the radar draws no word, no card
##             (row kept), the frame text in the chat line
##   actions   a hop circle is no handle; the closed centre says what the mesh holds
##   backend   (b6w) no tap opens the mesh: absent for a permission, the state,
##             why and the one handle, the same Allow all; granted, the peer
##             appears and the handle goes; a peer tap takes it as the other one
##             and its card asks the link
##   marks     console tests 1-3, 13, 15: hop radii, rotation by k wedges, fan
##             by source order, hops 1..3, the bands' light, no wedge = hollow
##   sectors   console test 4: the brain's levels, null where there is no source
##   bump      the heading's wedge, absent without a heading
##   links     both ends claim each other, my own id and unseen Hexys dropped
##   shell     the six acts, each lit only when the app can do it now
##   touches   console test 5: the second touch confirms, the first only asks
## Ticks here are built with the shapes of reports/wire-a.md (real keys, not demonstration data).

const ScreenModel = preload("res://scripts/integration/screen_model.gd")
const ScreenScript = preload("res://ui/screen.gd")
const Fakes = preload("res://tests/integration/support/screen_fakes.gd")
const Connect = preload("res://scripts/integration/model/connect.gd")
const FaceScript = preload("res://ui/faces/face_connect.gd")
const SIZE: Vector2 = Vector2(400, 890)
const NO_VOICE: String = "Hexy · no voice yet — download the pack"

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
	_test_marks()
	_test_sectors_bump_links()
	_test_shell_reasons()
	_test_match_touch()
	_test_touches()
	_test_card()
	_test_together()
	quit(1 if failed else 0)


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


## One Hexy as mesh.peers() gives it through wire_tick (reports/wire-a.md).
func _peer(id: String, wedge: Variant, hops: int, band: String = "here", extra: Dictionary = {}) -> Dictionary:
	var p: Dictionary = {"id": id, "name": "hexy-" + id, "ring": band, "band": band, "bearing": null, "wedge": wedge, "hexagram": null, "d": null,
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
	_at(m, 5)
	return m


func _said(m: Object, t: int) -> String:
	return String(m.chat_line(t)["text"])


func _test_absent() -> void:
	var m = ScreenModel.new()
	m.update(Fakes.nothing(), 1000)
	var s: Control = _screen(m, SIZE)
	_at(m, 5)
	s.call("refresh", 2000)
	var cube: Control = s.get("cube")
	var f: Control = cube.get("face")
	var words: Array = (f.get("items") as Array).filter(func(it): return it["type"] == "text")
	check(words.is_empty(), "absent 05 draws no word and no sentence (%d text items)" % words.size())
	var v: Dictionary = m.face_view(5)
	check(v["dashed"] and (v["marks"] as Array).is_empty() and v["sectors"] == null and v["bump"] == null and v["shell"] == null and v["room"] == null,
		"absent 05: the hop circles dashed, no mark, no fill, no bump, no shell, no room")
	var card: Dictionary = m.card_view()
	check(not card["visible"] and (s.get("model").call("stream_view") as Array).is_empty(),
		"absent 05: no model, no card -- the row stays reserved")
	var line: String = m.chat_line(2000)["text"]
	check(line == "Hexy · " + String(ScreenModel.STATES[4]["line"]), "absent 05: the chat line is the frame text (%s)" % line)
	check(ScreenModel.NO_PEERS == Connect.NO_PEERS, "the model keeps the NO_PEERS word its alias reads")
	s.free()


func _test_actions() -> void:
	var m = ScreenModel.new()
	m.update(Fakes.nothing(), 0)
	_at(m, 5)
	m.face_tap({"do": "ring", "ring": "room", "v": 0.56}, 9200)
	check(m.chat_line(9200)["text"] == "Hexy · " + String(ScreenModel.STATES[4]["line"]), "05 a hop circle is no handle: it says nothing")
	m.face_tap({"do": "me"}, 9300)
	check(not String(m.chat_line(9300)["text"]).contains("absent"), "(cl2) 05 centre tap with the mesh absent says nothing (silence over refusal) (%s)" % m.chat_line(9300)["text"])
	var m2 = _model({"peers": []})
	m2.face_tap({"do": "me"}, 100)
	check(_said(m2, 100) == "Hexy · nobody near", "05 centre tap with the mesh on and nobody near")
	m2.update(_tick({"peers": [_peer("a", 0, 1), _peer("b", 1, 1)]}), 200)
	m2.face_tap({"do": "me"}, 300)
	check(_said(m2, 300) == "Hexy · 2 near", "05 centre tap: how many are near")
	m2.update(_tick({"peers": [_peer("a", 0, 1)], "heading": 90.0}), 400)
	m2.face_tap({"do": "heading"}, 500)
	check(_said(m2, 500).contains("heading 90"), "05 the bump says the heading (%s)" % _said(m2, 500))


func _test_backend() -> void:
	var fb := Fakes.FakeBackend.new()
	var m = ScreenModel.new()
	m.ring = fb
	_feed(m, fb, 0)
	# 05 (b6w): no tap opens the mesh. Absent for a permission: its state as a
	# reading, why, and the one handle, the same Allow all; granted, the peer.
	_at(m, 5)
	_feed(m, fb, 4000)
	var v5: Dictionary = m.face_view(5)
	check(not v5["mesh_on"] and v5["mesh_state"] == "absent" and v5["mesh_why"] == "unknown: not granted, and no Allow all tap on record (Allow all is on 01)"
		and v5["allow"] and v5["button"] == "Allow all" and v5["dashed"],
		"05: the mesh absent for a permission: the state, why, and the one handle Allow all (%s)" % v5["mesh_why"])
	var n_before: int = fb.calls.size()
	m.face_tap({"do": "allow"}, 4000)
	_feed(m, fb, 4100)
	v5 = m.face_view(5)
	check(fb.calls.size() == n_before + 1 and fb.calls[-1][0] == "allow_all" and v5["mesh_on"] and (v5["peers"] as Array).size() == 1
		and v5["button"] == "" and not v5["dashed"], "05: the handle is the same Allow all request; granted, the peer appears and the handle goes")
	# The source: the model and every face file under model/, and the face's drawing.
	var src5: String = FileAccess.get_file_as_string("res://scripts/integration/screen_model.gd") + FileAccess.get_file_as_string("res://ui/faces/face_connect.gd")
	for f in DirAccess.get_files_at("res://scripts/integration/model"):
		if f.ends_with(".gd"):
			src5 += FileAccess.get_file_as_string("res://scripts/integration/model/" + f)
	check(not src5.contains("mesh_start"), "05 and 08: no act opens the mesh (mesh_start is gone)")
	# A peer tap takes it as the other one; its card (name, skills) asks the link.
	m.face_tap({"do": "peer", "name": "hexy-b2"}, 4200)
	var card: Dictionary = m.card_view()
	var said: String = String(m.chat_line(4200)["text"])
	var named: bool = String(card["text"]).ends_with("Hexy near") and not String(card["text"]).contains("b2") and not said.contains("b2") and not said.contains("hexy-")
	check(m.peer == "fab-b2" and card["visible"] and card["kind"] == "person" and named,
		"05: a peer tap takes it as the other one; (ix4) card and line name it 'a Hexy near' or by its order, no id or hash (%s | %s)" % [str(card.get("text")), said])
	var two: Dictionary = {"peers": [{"id": "x1", "name": "hexy-aa11"}, {"id": "x2", "name": "hexy-bb22"}]}
	var mo = _model(two)
	check(Connect.said_name({"name": "hexy-bb22"}, "x2", mo) == "the second Hexy near" and Connect.said_name({"name": "Ana"}, "x1", mo) == "Ana"
		and Connect.said_name({"name": "hexy-aa11"}, "x1", _model({"peers": [{"id": "x1", "name": "hexy-aa11"}]})) == "a Hexy near",
		"(ix4) two near are told apart by order; one is 'a Hexy near'; a given name stays")
	m.card_accept(4300)
	check(fb.calls[-1] == ["link_request", {"peer": "fab-b2"}], "05: the card's Ask for it asks the link of that Hexy")


func _test_marks() -> void:
	check([1, 2, 3].map(func(h): return Connect.hop_radius(h)) == [38.0, 57.0, 76.0], "console 1: three equal hop steps 38, 57, 76")
	var ms: Array[Dictionary] = Connect.marks([_peer("a", 0, 1), _peer("b", 3, 1), _peer("c", 6, 1)])
	check(ms.size() == 3 and is_equal_approx(ms[0]["angle"], 0.0) and is_equal_approx(ms[1]["angle"], 135.0) and is_equal_approx(ms[2]["angle"], 270.0),
		"three Hexys on wedges 0, 3, 6 sit at 0, 135, 270 degrees")
	var four: Array[Dictionary] = Connect.marks([_peer("a", 0, 1), _peer("b", 0, 1), _peer("c", 0, 1), _peer("d", 0, 1)])
	check(is_equal_approx(four[0]["angle"], 345.0) and is_equal_approx(four[1]["angle"], 355.0) and is_equal_approx(four[2]["angle"], 5.0) and is_equal_approx(four[3]["angle"], 15.0),
		"four on one wedge and hop fan 10 degrees apart in source order")
	var two: Array[Dictionary] = Connect.marks([_peer("z", 0, 1), _peer("y", 0, 1)])
	check(is_equal_approx(two[0]["angle"], 352.0) and is_equal_approx(two[1]["angle"], 8.0) and two[0]["id"] == "z",
		"two on one wedge fan 16 degrees apart by source order, not by name")
	# Rotation by k wedges (console 2): every mark turns k x 45 degrees, nothing else changes, names do not matter.
	var base: Array[Dictionary] = Connect.marks([_peer("a", 0, 1), _peer("b", 0, 1), _peer("c", 7, 3)])
	var rotated_ok: bool = true
	for k in range(8):
		var turned: Array = [_peer("a", 0 + k, 1, "here", {"name": "x"}), _peer("b", (0 + k) % 8, 1, "here", {"name": "y"}), _peer("c", (7 + k) % 8, 3, "here", {"name": "z"})]
		for p in turned:
			p["wedge"] = int(p["wedge"]) % 8
		var after: Array[Dictionary] = Connect.marks(turned)
		for i in range(3):
			var d: float = fposmod(float(after[i]["angle"]) - float(base[i]["angle"]) - 45.0 * float(k) + 180.0, 360.0) - 180.0
			rotated_ok = rotated_ok and absf(d) < 1e-6 and after[i]["hops"] == base[i]["hops"]
	check(rotated_ok, "console 2: turning every wedge by k turns every mark by k x 45 degrees, hops and order stay")
	# Which Hexys are drawn.
	var drawn: Array[Dictionary] = Connect.marks([_peer("a", 0, 1, "gone"), _peer("b", 0, 4), _peer("c", 0, 1, "unheard"), _peer("d", 0, 2, "near"), _peer("e", 1, 3, "away"),
		{"id": "f", "name": "f", "wedge": 0, "hops": 1, "direct": true}, _peer("g", 0, 0)])
	check(drawn.size() == 2 and drawn[0]["id"] == "d" and drawn[1]["id"] == "e",
		"console 3: a gone band, a band not given, hops out of 1..3 and a Hexy with no hops are not drawn")
	check([Connect.band_light("here"), Connect.band_light("near"), Connect.band_light("away"), Connect.band_light("gone"), Connect.band_light(null)] == [1.0, 0.55, 0.22, 0.0, 0.0],
		"here 1, near .55, away .22, gone 0")
	check(Connect.marks(null).is_empty() and Connect.marks([]).is_empty(), "no list, no mark")
	# A Hexy that sent no wedge is drawn hollow, on its hop circle, claiming no direction.
	var un: Array[Dictionary] = Connect.marks([_peer("a", null, 1), _peer("b", -1, 1), _peer("c", 9, 2), _peer("d", 2, 1)])
	check(un[0]["hollow"] and un[1]["hollow"] and un[2]["hollow"] and not un[3]["hollow"] and un[0]["wedge"] == -1,
		"no wedge sent (null, -1, out of range): the mark is hollow")
	check(is_equal_approx(un[0]["angle"], 22.5) and is_equal_approx(un[1]["angle"], 202.5) and is_equal_approx(un[3]["angle"], 90.0) and is_equal_approx(un[2]["angle"], 22.5),
		"hollow marks of one hop spread around its circle from 22.5 degrees; a hop of its own starts again")
	var relay: Array[Dictionary] = Connect.marks([_peer("a", 0, 1), _peer("b", 2, 2, "here", {"via": "a"})])
	check(relay[0]["direct"] and not relay[1]["direct"] and relay[1]["via"] == "a" and relay[1]["hops"] == 2, "a relayed Hexy keeps who it is heard through")
	# view: a null list is the mesh absent, an empty list is the mesh on with nobody near.
	var m = _model({"peers": null})
	check(m.face_view(5)["dashed"] and (m.face_view(5)["marks"] as Array).is_empty(), "peers null: the hop circles are dashed")
	m.update(_tick({"peers": []}), 10)
	check(not m.face_view(5)["dashed"] and (m.face_view(5)["marks"] as Array).is_empty(), "peers []: solid circles, nobody near")
	var v1: Dictionary = m.face_view(5)
	check(v1 == m.face_view(5), "the view is pure: asking twice gives the same")


func _test_sectors_bump_links() -> void:
	check(Connect.sectors(null) == null and Connect.sectors([1, 2]) == null, "console 4: no source or the wrong length: no fill")
	var s: Variant = Connect.sectors([0.5, 2, 0, -1, NAN, null, "x", 0.1])
	check(s is Array and s[0] == 0.5 and s[1] == 1.0 and s[2] == 0.0 and s[3] == 0.0 and s[4] == null and s[5] == null and s[6] == null and s[7] == 0.1,
		"the levels are clamped to 0..1; anything that is no finite number is null")
	check(Connect.bump(null) == null and Connect.bump("x") == null and Connect.bump(NAN) == null, "no heading, no bump")
	var b0: Array = Connect.bump(0.0)
	var b90: Array = Connect.bump(90.0)
	check(is_equal_approx(b0[0], 1.0) and b0.find(b0.max()) == 0 and b90.find(b90.max()) == 2, "the bump peaks (1) on the heading's wedge")
	var mid: Array = Connect.bump(22.5)
	check(is_equal_approx(mid[0], mid[1]) and is_equal_approx(mid[0], 1.0) and mid[2] < mid[0] and mid[7] < mid[0], "between two wedges both are lit alike and the rest less")
	var turned_ok: bool = true
	for k in range(8):
		turned_ok = turned_ok and is_equal_approx(Connect.bump(10.0)[k], Connect.bump(55.0)[(k + 1) % 8])
	check(turned_ok, "turning the heading by 45 degrees turns the bump by one wedge")
	check(Connect.heading_wedge(22.4) == 0 and Connect.heading_wedge(22.6) == 1 and Connect.heading_wedge(337.4) == 7 and Connect.heading_wedge(337.6) == 0
		and Connect.heading_wedge(null) == -1, "the heading's wedge rounds as the brain does (22.4 -> 0, 22.6 -> 1, 337.6 -> 0)")
	var shown: Array[Dictionary] = Connect.marks([_peer("a", 0, 1), _peer("b", 3, 1), _peer("c", 6, 1)])
	var ls: Array = Connect.mutual_links([["a", "b"], ["b", "a"], ["a", "me"], ["z", "a"], ["b", "c"], ["c"], "x"], shown, "me")
	check(ls == [["a", "b"], ["b", "c"]], "links: each pair once, an edge to my own id or to a Hexy not drawn is dropped (%s)" % str(ls))
	check(Connect.mutual_links(null, shown, "me").is_empty(), "no links: none")
	# The room: the gathering's members that are drawn.
	var m = _model({"peers": [_peer("p1", 0, 1), _peer("p2", 3, 1)], "nodes": [{"id": "me", "me": true}, {"id": "p1"}, {"id": "p2"}],
		"links": [["me", "p1"], ["me", "p2"], ["p1", "p2"]], "radar": [0.2, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 1.0], "heading": 45.0,
		"gathering": {"gathered": true, "who": ["me", "p1", "p2", "zz"], "count": 3, "since_ms": 5, "figure": 9, "clock_base": "engine_ticks", "clock_id": "me"}})
	var v: Dictionary = m.face_view(5)
	check(v["room"] == {"gathered": true, "who": ["p1", "p2"]} and v["links"] == [["p1", "p2"]] and v["sectors"][7] == 1.0 and v["heading_wedge"] == 1,
		"the view: the gathering lists the members that are drawn, the edges to me are dropped, the levels and the heading's wedge come through")
	m.update(_tick({"peers": [_peer("p1", 0, 1)], "gathering": {"gathered": false, "who": ["me"], "count": 1}}), 5)
	check(m.face_view(5)["room"] == {"gathered": false, "who": []}, "a gathering that is not held is not lit")


func _fixture(extra: Dictionary = {}) -> Dictionary:
	var tk: Dictionary = {"peers": [_peer("p1", 0, 1, "here", {"skills": ["wave", "stretch"]}), _peer("p2", 2, 2, "here", {"via": "p1", "skills": ["x"]})],
		"records": [{"name": "wave"}], "wallet": {"balance": 3, "entries": [], "holds": {"skills": 1, "coins": 3, "history_hours": 0}}, "exchange": null}
	tk.merge(extra, true)
	return tk


func _acts(m: Object, _id: String) -> Dictionary:
	var out: Dictionary = {}
	var v: Dictionary = m.face_view(5)
	if v["shell"] == null:
		return out
	for c in v["shell"]["acts"]:
		out[String(c["act"])] = c
	return out


func _test_shell_reasons() -> void:
	var m = _model(_fixture())
	check(m.face_view(5)["shell"] == null and m.face_view(5)["selected"] == "", "no shell until a Hexy is touched")
	m.face_tap({"do": "peer", "id": "p1", "name": "hexy-p1"}, 10)
	var a: Dictionary = _acts(m, "p1")
	check(String(m.face_view(5)["shell"]["name"]) == "hexy-p1" and (m.face_view(5)["shell"]["acts"] as Array).size() == 6
		and Array(a.keys()) == ["learn", "pay", "match", "rhythm", "song", "shot"], "the shell holds the six acts in the drawing's order")
	check(a["learn"]["lit"] and a["learn"]["skill"] == "stretch" and a["learn"]["reason"] == "",
		"learn is lit: linked directly, one coin, a skill the Hexy holds and I do not (it asks for 'stretch', not the 'wave' I hold)")
	check(not a["pay"]["lit"] and a["pay"]["reason"] == "a coin pays only for a skill", "pay is dim: a coin has no way to go by itself")
	check(a["match"]["reason"] == "no birth figure of your own" and a["rhythm"]["reason"] == "this together add-on is not built"
		and a["song"]["reason"] == a["rhythm"]["reason"] and a["shot"]["reason"] == a["rhythm"]["reason"], "match, rhythm, song and shot are dim with the drawing's reasons")
	m.update(_tick(_fixture({"birth": {"figure": 0}, "match": {"p1": {"mine": true, "theirs": false, "result": null}}})), 20)
	check(_acts(m, "p1")["match"]["lit"] and m.face_view(5)["shell"]["match"]["mine"],
		"a linked Hexy with my birth lights match and shows my standing wish")
	# What turns learn dim.
	m.update(_tick(_fixture({"wallet": {"balance": 0, "entries": [], "holds": {}}})), 20)
	check(_acts(m, "")["learn"]["reason"] == "no coin" and _acts(m, "")["pay"]["reason"] == "no coin", "no coin: learn and pay say so")
	m.update(_tick(_fixture({"wallet": null})), 20)
	check(_acts(m, "")["learn"]["reason"] == "no coin", "a wallet that cannot be read holds no coin I can show")
	m.update(_tick(_fixture({"records": [{"name": "wave"}, {"name": "stretch"}]})), 20)
	check(_acts(m, "")["learn"]["reason"] == "nothing to learn", "a Hexy that holds only what I hold: nothing to learn")
	m.update(_tick(_fixture({"peers": [_peer("p1", 0, 1, "here", {"skills": []})]})), 20)
	check(_acts(m, "")["learn"]["reason"] == "nothing to learn", "a Hexy that holds no skill: nothing to learn")
	m.update(_tick(_fixture({"peers": [_peer("p1", 0, 1, "here", {"skills": ["stretch"], "linked": false})]})), 20)
	check(_acts(m, "")["learn"]["reason"] == "not linked yet", "heard directly but not linked yet")
	m.update(_tick(_fixture({"exchange": {"peer": "p2", "name": "x", "step": "receive", "done": false, "reason": null, "tx": "t", "started_ms": 1}})), 20)
	check(_acts(m, "")["learn"]["reason"] == "an exchange is running", "another exchange is running")
	m.update(_tick(_fixture({"exchange": {"peer": "p1", "name": "stretch", "step": "done", "done": true, "reason": null, "tx": "t", "started_ms": 1}})), 20)
	check(_acts(m, "")["learn"]["lit"], "a finished exchange does not hold learn back")
	m.update(_tick(_fixture({"exchange": {"peer": "p1", "name": "stretch", "step": "confirm", "done": false, "reason": null, "tx": "", "started_ms": 1}})), 20)
	check(_acts(m, "")["learn"]["lit"] and _acts(m, "")["learn"]["confirming"], "a request waiting for me: learn is lit and its next touch confirms")
	# A Hexy heard through another: every act says so.
	m.face_tap({"do": "peer", "id": "p2", "name": "hexy-p2"}, 30)
	var r: Dictionary = _acts(m, "")
	var all_dim: bool = true
	for k in r:
		all_dim = all_dim and not r[k]["lit"] and r[k]["reason"] == "not linked directly"
	check(all_dim and r.size() == 6, "a Hexy heard through another: all six are dim, 'not linked directly'")
	# A Hexy that left is no longer touched.
	m.update(_tick(_fixture({"peers": [_peer("p1", 0, 1)]})), 40)
	check(m.face_view(5)["shell"] == null and m.face_view(5)["selected"] == "" and not m.card_view()["visible"], "the touched Hexy left the list: the shell and its card close")


func _test_match_touch() -> void:
	var rec := Rec.new()
	var m = _model(_fixture(), rec)
	m.face_tap({"do": "peer", "id": "p1"}, 10)
	m.face_tap({"do": "peer_act", "act": "match"}, 20)
	check(rec.calls == [["match_tap", {"peer": "p1"}]], "dim match still calls the act for its real refusal reason")
	m.update(_tick(_fixture({"birth": {"figure": 0}})), 30)
	m.face_tap({"do": "peer_act", "act": "match"}, 40)
	check(rec.calls.size() == 2 and rec.calls[1] == ["match_tap", {"peer": "p1"}],
		"lit match calls the same tap act")

func _test_touches() -> void:
	var rec := Rec.new()
	var m = _model(_fixture(), rec)
	m.face_tap({"do": "peer", "id": "p1", "name": "hexy-p1"}, 100)
	check(m.face_view(5)["selected"] == "p1" and _said(m, 100) == "Hexy · the first Hexy near" and rec.calls.is_empty(), "touching a Hexy opens its shell and says its name; no act")
	m.face_tap({"do": "peer_act", "act": "rhythm"}, 200)
	check(_said(m, 200) == "Hexy · this together add-on is not built" and rec.calls.is_empty(), "console 5: a dim cell explains and asks nothing")
	m.face_tap({"do": "peer_act", "act": "pay"}, 300)
	check(_said(m, 300) == "Hexy · a coin pays only for a skill" and rec.calls.is_empty(), "pay explains why it is dim")
	m.face_tap({"do": "peer_act", "act": "learn"}, 400)
	check(rec.calls == [["skill_request", {"peer": "p1", "name": "stretch"}]]
		and _said(m, 400) == "Hexy · learn stretch from the first Hexy near: costs one coin; touch learn again to confirm",
		"console 5: the first touch of learn asks for the one-coin confirmation and pays nothing (%s)" % _said(m, 400))
	m.face_tap({"do": "peer_act", "act": "learn"}, 500)
	check(rec.calls.size() == 2 and rec.calls[1] == ["skill_confirm", {}], "console 5: the second touch confirms")
	m.face_tap({"do": "peer_act", "act": "learn"}, 600)
	check(rec.calls.size() == 3 and rec.calls[2][0] == "skill_request", "a third touch starts over with a request, it does not confirm twice")
	# Closing with a request waiting refuses it.
	m.face_tap({"do": "peer_close"}, 700)
	check(rec.calls[-1] == ["skill_refuse", {}] and m.face_view(5)["selected"] == "" and m.face_view(5)["shell"] == null,
		"the centre closes the shell; a request that waited for its second touch is refused")
	m.face_tap({"do": "peer_close"}, 710)
	check(rec.calls.size() == 4, "closing with nothing waiting refuses nothing")
	# Another Hexy touched resets the waiting act.
	var rec2 := Rec.new()
	var m2 = _model(_fixture({"peers": [_peer("p1", 0, 1, "here", {"skills": ["stretch"]}), _peer("p3", 4, 1, "here", {"skills": ["lift"]})]}), rec2)
	m2.face_tap({"do": "peer", "id": "p1"}, 10)
	m2.face_tap({"do": "peer_act", "act": "learn"}, 20)
	m2.face_tap({"do": "peer", "id": "p3"}, 30)
	check(rec2.calls[-1] == ["skill_refuse", {}] and m2.face_view(5)["selected"] == "p3", "touching another Hexy resets the act that waited")
	m2.face_tap({"do": "peer_act", "act": "learn"}, 40)
	check(rec2.calls[-1] == ["skill_request", {"peer": "p3", "name": "lift"}], "and its first touch is a request again, to the new Hexy")
	# A refused request says why and waits for nothing.
	var rec3 := Rec.new()
	rec3.refuse["skill_request"] = "an exchange is already running"
	var m3 = _model(_fixture(), rec3)
	m3.face_tap({"do": "peer", "id": "p1"}, 10)
	m3.face_tap({"do": "peer_act", "act": "learn"}, 20)
	check(m3.logged.has("an exchange is already running"), "a refused request: the backend's reason goes to the log (ui1)")
	m3.face_tap({"do": "peer_act", "act": "learn"}, 30)
	check(rec3.calls.size() == 2 and rec3.calls[1][0] == "skill_request", "nothing waits after a refusal: the next touch asks again")
	# The request is already waiting on the tick (I came back): one touch confirms.
	var rec4 := Rec.new()
	var m4 = _model(_fixture({"exchange": {"peer": "p1", "name": "stretch", "step": "confirm", "done": false, "reason": null, "tx": "", "started_ms": 1}}), rec4)
	m4.face_tap({"do": "peer", "id": "p1"}, 10)
	m4.face_tap({"do": "peer_act", "act": "learn"}, 20)
	check(rec4.calls == [["skill_confirm", {}]], "a request waiting on the tick is confirmed by one touch of learn")
	# No backend: the reason is the seam's own.
	var m5 = _model(_fixture())
	m5.face_tap({"do": "peer", "id": "p1"}, 10)
	m5.face_tap({"do": "peer_act", "act": "learn"}, 20)
	check(m5.logged.has("not built: skill_request"), "with no backend 'not built' goes to the log (ui1)")
	m5.face_tap({"do": "peer", "id": "nobody"}, 30)
	m5.face_tap({"do": "peer_act", "act": "nonsense"}, 40)
	check(m5.face_view(5)["selected"] == "p1", "a Hexy the mesh does not hold, an act that is not one: nothing changes")


func _test_card() -> void:
	var rec := Rec.new()
	var m = _model(_fixture(), rec)
	check(m.card_view()["kind"] == "person" and not m.card_view()["visible"], "05: no Hexy touched, no card of its own")
	m.face_tap({"do": "peer", "id": "p1", "name": "hexy-p1"}, 10)
	var c: Dictionary = m.card_view()
	check(c["visible"] and c["kind"] == "person" and c["text"] == Connect.said_name({"name": "hexy-p1"}, "p1", m) + " · wave, stretch" and not String(c["text"]).contains("p1") and c["accept"] == "Ask for it", "the card of a touched Hexy: its name (ix4: by order, no id) and its skills")
	m.card_dismiss(20)
	check(not m.card_view()["visible"] and m.face_view(5)["selected"] == "p1", "dismissed, the card folds and the shell stays")
	m.face_tap({"do": "peer", "id": "p1"}, 30)
	check(m.card_view()["visible"], "touching the Hexy again brings its card back")
	m.card_accept(40)
	check(rec.calls[-1] == ["link_request", {"peer": "p1"}], "Ask for it asks the link of the touched Hexy")
	var ids: Array = Array(Connect.TAPS)
	var src: String = FileAccess.get_file_as_string("res://scripts/integration/model/connect.gd")
	var missing: Array = ids.filter(func(i): return not src.contains("\"%s\":" % i))
	check(missing.is_empty() and Connect.hop_radius(1) == FaceScript.hop_radius(1) and Connect.hop_radius(3) == FaceScript.hop_radius(3),
		"every tap id has its branch, and the model and the drawing agree on the hop radii %s" % str(missing))


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true


## (ws) The acts together on the shell: not built, the clock's reason, not linked, the seams; in an act
## leave and the starter's stop; the countdown and go said once each; the offer is one drop with join.
func _test_together() -> void:
	var rec := Rec.new()
	var seams: Dictionary = {"song": {"ready": false, "why": "not built"}, "shot": {"ready": false, "why": "not built"}}
	var tg: Dictionary = {"phase": "idle", "kind": null, "by": null, "count": null, "go": false, "roster": [], "offer": null, "results": {}, "why": null}
	var m = _model(_fixture({"together": tg, "together_seams": seams, "room_time": {"ready": false, "instant_ms": null}, "nodes": [{"id": "me", "me": true}]}), rec)
	m.face_tap({"do": "peer", "id": "p1"}, 10)
	check(_acts(m, "")["rhythm"]["reason"] == "the room's clock is not ready" and _acts(m, "")["song"]["reason"] == "not built",
		"rhythm dim with the session's clock reason; song with its seam's")
	m.update(_tick(_fixture({"together": tg, "together_seams": seams, "room_time": {"ready": true, "instant_ms": 1}, "nodes": [{"id": "me", "me": true}]})), 20)
	check(_acts(m, "")["rhythm"]["lit"], "linked and the room's clock ready: rhythm lit")
	m.face_tap({"do": "peer_act", "act": "rhythm"}, 30)
	check(rec.calls == [["act_start", {"kind": "rhythm"}]], "a tap starts a rhythm")
	var said: Array = []
	for k in [3, 3, 2, 1]:
		var t2: Dictionary = tg.duplicate()
		t2.merge({"phase": "counting", "kind": "rhythm", "by": "p1", "count": k, "roster": ["me", "p1"]}, true)
		m.update(_tick(_fixture({"together": t2, "together_seams": seams, "nodes": [{"id": "me", "me": true}]})), 40)
	var t3: Dictionary = tg.duplicate()
	t3.merge({"phase": "running", "kind": "rhythm", "by": "p1", "go": true, "roster": ["me", "p1"]}, true)
	m.update(_tick(_fixture({"together": t3, "together_seams": seams, "nodes": [{"id": "me", "me": true}]})), 50)
	for d in m.stream_view(50):
		if String(d.get("kind", "")) == "line":
			said.append(String(d.text))
	check(said.slice(-5) == ["rhythm · " + Connect.said_name({"name": "hexy-p1"}, "p1", m), "3", "2", "1", "go"], "the countdown said once each, then go (%s)" % str(said))
	check(_acts(m, "")["rhythm"]["handle"] == "leave" and _acts(m, "")["song"]["handle"] == "", "in an ally's act: leave, no stop")
	m.face_tap({"do": "peer_act", "act": "rhythm"}, 60)
	check(rec.calls[-1] == ["act_leave", {}], "leave is one tap")
	var t4: Dictionary = tg.duplicate()
	t4.merge({"phase": "offered", "kind": "rhythm", "by": "p1", "offer": {"by": "p1", "kind": "rhythm", "act": "ab", "at": 5}}, true)
	m.update(_tick(_fixture({"together": t4, "together_seams": seams, "nodes": [{"id": "me", "me": true}]})), 70)
	var drops: Array = m.stream_view(70).filter(func(d): return String(d.get("kind", "")) == "together")
	check(drops.size() == 1 and drops[0].buttons == ["join"], "an ally's offer is one drop with join")
	m.drop_pressed(drops[0].id, "join", 80)
	check(rec.calls[-1] == ["act_join", {"by": "p1"}] and m.stream_view(80).filter(func(d): return String(d.get("kind", "")) == "together").is_empty(),
		"join calls act_join; the drop is gone for this act")
