extends SceneTree
## OWN TEST (face-f): THE FRAME'S MODEL (scripts/integration/model/frame.gd,
## through scripts/integration/screen_model.gd), headless, against the console's
## ring.test.ts, seats.test.ts and interface.test.ts (numbers in brackets).
##   seats      the eight parts by seat index; Heaven (senses) at place 0
##   links      twelve, in the kit's seat_links() order; each names its edge
##   turn       the running orientation: four pushes come back; a quarter and
##              its placing undo each other; pushes_to; the four pushes from 03 [25]
##   needs      levels clamped, absent kept absent; lowest by the app's rule;
##              all open: no lowest [9, 21]
##   hours      periods from the tick; else only the present one from the clock
##              frame; the period boundaries [6, 7, 8]
##   parts      present / dim / absent from what the tick holds; on-face lighting [F7, F11]
##   votes      only from tick.seats; the kit's marks [14, 19]
##   moved      a part's own change pulses once; a new feed flashes its line; no
##              pulse or flash on an idle tick or the first one [F12, H8, 30]
##   touch      a seat on 01 says both sides, "not sensed yet" when unfed [16];
##              elsewhere its part and why; a link its between
##   shows      the rings on 01..06, none on 07 and 08

const ScreenModel = preload("res://scripts/integration/screen_model.gd")
const Frame = preload("res://scripts/integration/model/frame.gd")
const Geo = preload("res://ui/frame_geometry.gd")
const Fakes = preload("res://tests/integration/support/screen_fakes.gd")

var failed: bool = false


func _initialize() -> void:
	_test_seats_links()
	_test_turn()
	_test_needs()
	_test_hours()
	_test_parts()
	_test_votes()
	_test_moved()
	_test_touch()
	_test_shows()
	quit(1 if failed else 0)


func _model(extra: Dictionary = {}, now: int = 1000) -> Object:
	var m = ScreenModel.new()
	var t: Dictionary = Fakes.nothing()
	t.merge(extra, true)
	m.update(t, now)
	return m


func _at(m: Object, n: int) -> void:
	m.turn_until_ms = 0
	m.go(n, 0)
	m.turn_until_ms = 0


func _test_seats_links() -> void:
	var ok: bool = true
	for seat in range(8):
		ok = ok and Frame.seat_of(Frame.bits_of(seat)) == seat and ScreenModel.NODES.has(Frame.bits_of(seat))
	check(ok, "seats: each seat index is one NODES key (bits bottom line first) and back")
	var names: Array = []
	for seat in Geo.SEAT_ORDER:
		names.append(String(ScreenModel.NODES[Frame.bits_of(seat)]["name"]))
	check(names == ["Senses", "Memory", "Journal", "Clock", "Q6", "Mesh", "Brain", "Language model"],
		"seats clockwise from the top: Senses (Heaven) first, Q6 (Earth) at the bottom (%s)" % str(names))
	var m = _model()
	var links: Array = m.frame_view()["links"]
	var order: Array = Geo.seat_links()
	var same: bool = links.size() == 12
	var named: bool = true
	for i in range(mini(12, links.size())):
		same = same and int(links[i]["a"]) == int(order[i]["a"]) and int(links[i]["b"]) == int(order[i]["b"])
		var d: Dictionary = Frame.edge_doc(m, int(links[i]["a"]), int(links[i]["b"]))
		var na: String = String(ScreenModel.NODES[Frame.bits_of(int(links[i]["a"]))]["name"])
		var nb: String = String(ScreenModel.NODES[Frame.bits_of(int(links[i]["b"]))]["name"])
		named = named and String(d["tap"]).contains(na) and String(d["tap"]).contains(nb)
	check(same, "links: twelve, in the kit's seat_links() order")
	check(named, "each link names its record edge (both parts in its between)")


func _test_turn() -> void:
	var ok: bool = true
	for d in Frame.DIRS:
		var r: Array = Frame.I3
		for _i in range(4):
			r = Frame.mul(Frame.quarter_of(d), r)
		ok = ok and r == Frame.I3 and Frame.mul(Frame.quarter_of(d), Frame.place_incoming(d)) == Frame.I3
	check(ok, "turn: four quarter turns one way are the identity; a quarter after its placing is the identity [25]")
	check(Frame.pushes_to(Frame.I3, 3) == PackedStringArray(["left", "left"]) and Frame.pushes_to(Frame.I3, 0) == PackedStringArray(["down"])
		and Frame.pushes_to(Frame.I3, 1).is_empty(), "turn: pushes_to the back = left, left; to the top = down; to the front none [25]")
	# From 03 (the front): pushed left brings 06 (right), right 04 (left), down 02 (top), up 07 (bottom).
	var want: Dictionary = {"left": 4, "right": 2, "down": 0, "up": 5}
	var got: Dictionary = {}
	for d in want:
		got[d] = Frame.face_at(Frame.I3, Frame.SIDE[d])
	check(got == want, "turn: from 03 pushed left -> 06, right -> 04, down -> 02, up -> 07 (%s) [25]" % str(got))
	var r2: Array = Frame.mul(Frame.quarter_of("left"), Frame.I3)
	check(Frame.face_at(r2, [0, 0, 1]) == 4, "turn: after a push left the right face is in front")


func _test_needs() -> void:
	var m = _model({"levels": [-1.0, 0.2, 0.5, 1.0, 2.0, 0.8], "lowest_line": 1, "open": [false, false, true, true, true, true]})
	var lv: Array = (m.frame_view()["needs"] as Array).map(func(n): return n["level"])
	check(lv == [0.0, 0.2, 0.5, 1.0, 1.0, 0.8], "needs: levels clamped to 0..1 (%s) [9]" % str(lv))
	check(int(m.frame_view()["lowest"]) == 0, "needs: the app's lowest line (1) is index 0 [9]")
	var m2 = _model({"levels": [0.2, null, 0.5, null, 0.9, 0.1], "lowest_line": null})
	var n2: Array = m2.frame_view()["needs"]
	check(n2[1]["level"] == null and n2[3]["level"] == null and int(m2.frame_view()["lowest"]) == -1,
		"needs: an absent level stays absent (null, the track only); no lowest line read: -1")
	var m3 = _model({"levels": [0.9, 0.8, 0.7, 0.6, 0.6, 0.5], "lowest_line": 6, "open": [true, true, true, true, true, true]})
	check(int(m3.frame_view()["lowest"]) == -1, "needs: all six open, nothing to ask: no lowest [21]")
	var m4 = _model({"needs": [0.1, 0.2, 0.3, 0.4, 0.5, 0.6]})
	check(float((m4.frame_view()["needs"] as Array)[5]["level"]) == 0.6, "needs: without levels the tick's needs are read")


func _frame(hour: float) -> Dictionary:
	return {"frame": {"time": {"local_hour": hour}}}


func _test_hours() -> void:
	var cases: Array = [[22.0 + 59.0 / 60.0 + 59.0 / 3600.0, 11], [23.0, 0], [59.0 / 60.0 + 59.0 / 3600.0, 0], [1.0, 1], [12.0, 6], [13.0 + 25.0 / 60.0, 7]]
	var ok: bool = true
	for c in cases:
		var h: Array = _model(_frame(float(c[0])), 1000).frame_view()["hours"]
		ok = ok and h.find("present") == int(c[1]) and h.count("present") == 1
	check(ok, "hours: 22:59:59 -> 11, 23:00 -> 0, 00:59:59 -> 0, 01:00 -> 1, 12:00 -> 6, 13:25 -> 7, one present [6, 8]")
	var bare: Array = _model(_frame(13.5)).frame_view()["hours"]
	check(bare.count("") == 11 and bare.count("lived") == 0, "hours: without the tick's periods only the present period is drawn, no lived claimed")
	var lived: Array = []
	for k in range(12):
		lived.append(null if k > 7 else {"figure": null if k == 2 else 9, "lines": []})
	var h2: Array = _model({"periods": {"day": 1, "present": 7, "lived": lived}}).frame_view()["hours"]
	check(h2[0] == "lived" and h2[2] == "" and h2[6] == "lived" and h2[7] == "present" and h2[8] == "future" and h2[11] == "future",
		"hours: from tick.periods: lived with a figure lit, a lived period with no row the track, the present, the future (%s)" % str(h2))


func _test_parts() -> void:
	var m = _model({"time_ms": 5000})
	var st: Array = Frame.part_states(m)
	var states: Array = st.map(func(s): return String(s["state"]))
	check(states.count("present") == 1 and String(st[4]["state"]) == "present" and String(st[4]["part"]) == "clock",
		"parts: a bare tick holds only the clock (%s)" % str(states))
	check(String(st[7]["reason"]) == "no sense reading yet" and String(st[1]["reason"]) == "no Hexy near" and String(st[5]["reason"]) == "no brain pack",
		"parts: an absent part says why")
	var fb = Fakes.FakeBackend.new()
	var full: Dictionary = fb.tick_fields(0.7)
	full.merge({"X": 21, "H": 38, "tier": "real", "voice_available": true, "peers": [{"id": "p", "name": "b2", "ring": "near"}],
		"skills": [{"name": "wave"}], "receipts_count": 2, "time_ms": 5000}, true)
	var m2 = _model(full)
	var st2: Array = Frame.part_states(m2).map(func(s): return String(s["state"]))
	check(st2 == ["present", "present", "present", "present", "present", "present", "present", "present"], "parts: all eight present when the tick holds each source (%s)" % str(st2))
	var m3 = _model({"permissions": {"sight": "denied", "sound": "granted"}})
	check(String(Frame.part_states(m3)[7]["state"]) == "dim" and String(Frame.part_states(m3)[7]["reason"]).contains("sight"),
		"parts: a denied sense with no reading is dim, with its reason")
	_at(m2, 3)
	var seats: Array = m2.frame_view()["seats"]
	var lit: Array = []
	for s in range(8):
		if float(seats[s]["alpha"]) == 1.0:
			lit.append(String(ScreenModel.NODES[Frame.bits_of(s)]["name"]))
	lit.sort()
	check(lit == ["Journal", "Language model", "Memory", "Senses"] and not bool(m2.frame_view()["plain"]),
		"on 03 Teach its four parts are lit, the other four faint; not plain (%s) [F11]" % str(lit))
	var on: int = (m2.frame_view()["links"] as Array).filter(func(l): return bool(l["on"])).size()
	check(on == 4, "on 03 Teach its four links are on (%d) [F11]" % on)
	_at(m2, 1)
	var v1: Dictionary = m2.frame_view()
	check(bool(v1["plain"]) and (v1["seats"] as Array).all(func(s): return float(s["alpha"]) == 1.0)
		and (v1["links"] as Array).all(func(l): return not bool(l["on"])), "on 01 the seats are plain, all eight at 1, no link on [F7]")


func _test_votes() -> void:
	check(_model().frame_view()["votes"] == null, "votes: no tick.seats, no vote (nothing drawn)")
	var m = _model({"seats": {"human": {"seat": 3, "margin": 0.3, "present": true}, "hexy": {"seat": 7, "margin": 0.34, "present": true}}})
	var v: Dictionary = m.frame_view()["votes"]
	var marks: Dictionary = Geo.seat_marks(v["human"], v["hexy"])
	check(v.human == {"seat": 3, "margin": 0.3, "present": true} and not v.hexy.has("score"), "votes: gate and measured margin pass unchanged, no synthetic score")
	check(absf(float(marks["human"]) - 0.615) < 1e-6 and absf(float(marks["hexy"]) - 0.637) < 1e-6,
		"votes: (3, .3) / (7, .34) light at 0.615 / 0.637 [14]")
	var m2 = _model({"seats": {"human": {"seat": null, "margin": 0.0, "present": false}, "hexy": {"seat": 4, "margin": 1.0, "present": true}}})
	var v2: Dictionary = m2.frame_view()["votes"]
	check(v2["human"] == null and int(v2["hexy"]["seat"]) == 4, "votes: an absent side is null, the other stands (lay it flat: Hexy on 4, no human) [19]")


func _test_moved() -> void:
	var m = ScreenModel.new()
	var t: Dictionary = Fakes.nothing()
	t["time_ms"] = 1000
	t["last_feeds"] = [{"line": 1, "act": "learned", "source": "skill", "time_ms": 50}]
	m.update(t, 1000)
	var v: Dictionary = m.frame_view(1000)
	check((v["seats"] as Array).all(func(s): return float(s["pulse"]) < 0.0) and (v["needs"] as Array).all(func(n): return float(n["flash"]) == 0.0),
		"moved: the first tick pulses nothing and flashes no old feed")
	var t2: Dictionary = t.duplicate(true)
	t2["time_ms"] = 2000
	m.update(t2, 2000)
	check((m.frame_view(2000)["seats"] as Array).all(func(s): return float(s["pulse"]) < 0.0) and Frame.busy_until(m) < 2000,
		"moved: an idle tick (nothing new) pulses nothing, so nothing animates [30]")
	var t3: Dictionary = t2.duplicate(true)
	t3["peers"] = [{"id": "p", "name": "b2", "ring": "near"}]
	t3["last_feeds"] = [{"line": 1, "act": "learned", "source": "skill", "time_ms": 50}, {"line": 3, "act": "walk", "source": "body", "time_ms": 900}]
	t3["me_today"] = 5
	m.update(t3, 3000)
	var v3: Dictionary = m.frame_view(3000)
	check(float(v3["seats"][1]["pulse"]) == 0.0 and float(v3["seats"][5]["pulse"]) < 0.0, "moved: a Hexy arriving pulses the mesh seat once, no other")
	check(float(v3["needs"][2]["flash"]) == 1.0 and float(v3["needs"][0]["flash"]) == 0.0, "moved: a new feed of line 3 flashes line 3 only [H8]")
	check(bool(v3["needs"][0]["day"]) and bool(v3["needs"][2]["day"]) and not bool(v3["needs"][1]["day"]), "moved: lines fed today (me_today 5) carry their mark on the day [H9]")
	var v4: Dictionary = m.frame_view(3500)
	check(absf(float(v4["needs"][2]["flash"]) - 0.5) < 1e-6 and absf(float(v4["seats"][1]["pulse"]) - 500.0 / 900.0) < 1e-6,
		"moved: half a second on the flash is at 0.5, the pulse at 500 / 900")
	var v5: Dictionary = m.frame_view(4100)
	check(float(v5["needs"][2]["flash"]) == 0.0 and float(v5["seats"][1]["pulse"]) < 0.0 and Frame.busy_until(m) == 4000
		and m.busy_until() == maxi(4000, 1000 + ScreenModel.LINE_MS),
		"moved: both are over after their time; the frame is busy until then, no longer (the birth question's chat line, said at 1000, holds the model to its own 4 s)")


func _test_touch() -> void:
	var m = _model()
	_at(m, 1)
	m.tap_seat(3, 2000)
	check(m.logged.has("you · not sensed yet · Hexy · not sensed yet") and m.chat_line(2000)["text"] != "Hexy · you · not sensed yet · Hexy · not sensed yet", "(bg2) touch on 01: seat 3 logs both sides, not sensed yet without a ring, no bubble [16]")
	_at(m, 2)
	m.tap_seat(7, 2100)
	var line: String = m.chat_line(2100)["text"]
	check(line.begins_with("Hexy · " + String(ScreenModel.NODES["111"]["name"])) and line.ends_with("— no sense reading yet"),
		"touch on 02: the senses seat says its line and why it is absent (%s)" % line)
	_at(m, 3)
	var links: Array = m.frame_view()["links"]
	var i: int = -1
	for k in range(links.size()):
		if bool(links[k]["on"]):
			i = k
			break
	m.tap_link(i, 2200)
	var d: Dictionary = Frame.edge_doc(m, int(links[i]["a"]), int(links[i]["b"]))
	check(m.chat_line(2200)["text"] == "Hexy · " + String(d["tap"]) and bool(m.frame_view(2300)["links"][i]["shine"])
		and not bool(m.frame_view(3300)["links"][i]["shine"]), "touch on 03: a link on the face says its between and shines 1 s")
	_at(m, 1)
	var before: String = m.chat_line(2400)["text"]
	m.tap_link(i, 2400)
	check(m.chat_line(2400)["text"] == before, "touch on 01: a link answers nothing [F8]")


func _test_shows() -> void:
	var ok: bool = true
	for n in range(1, 9):
		var s: Dictionary = Frame.shows(n)
		var on: bool = n <= 6
		ok = ok and bool(s["needs"]) == on and bool(s["parts"]) == on and bool(s["hours"]) == on
	check(ok, "shows: the rings of 6, 8 and 12 on 01..06; off on 07 (its plate) and 08 (the panel)")
	var m = _model()
	_at(m, 7)
	check(not bool(m.frame_view()["show"]["parts"]), "the model hands the frame's show with its view")


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true
