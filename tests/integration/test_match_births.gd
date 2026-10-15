extends SceneTree
## The match's birth offer leaves other chips and an unfinished birth alone.
## The two proof births use the real city lookup, birth clock and match rule.
const Model = preload("res://scripts/integration/screen_model.gd")
const Connect = preload("res://scripts/integration/model/connect.gd")
const TickTime = preload("res://scripts/integration/tick_time.gd")
const MatchRule = preload("res://scripts/logic/q6/match.gd")
const Scratch = preload("res://tests/support/scratch.gd")
var failed: bool = false


class Backend extends RefCounted:
	var tt: RefCounted
	var calls: Array = []
	func _init(path: String) -> void:
		tt = TickTime.new(null, null, path)
	func act(id: String, args: Dictionary) -> Dictionary:
		calls.append([id, args])
		if id == "birth_set":
			return tt.birth_set(args, offset)
		if id == "match_tap" and tt.birth_figure() == null:
			return {"ok": false, "reason": Connect.MatchWish.REASON_NO_FIGURE}
		return {"ok": true, "reason": "match challenge requested"}
	## Historical offsets checked with Python zoneinfo (IANA), including DST.
	func offset(tz: String, y: int, mo: int, d: int, h: int, mi: int) -> int:
		if [tz, y, mo, d, h, mi] == ["America/Sao_Paulo", 1990, 1, 1, 12, 0]:
			return -7200
		if [tz, y, mo, d, h, mi] == ["Europe/Lisbon", 1985, 6, 15, 8, 30]:
			return 3600
		return -2147483648


func _chips(m: Object, now: int) -> Array:
	var out: Array = []
	for b in m.chat_view(now).bubbles:
		out.append_array(b.chips.map(func(c): return c.id))
	return out


func _initialize() -> void:
	var dir: String = Scratch.make("f4_match_births")
	if dir == "":
		quit(1)
		return
	var a = Backend.new(dir.path_join("a.json"))
	var b = Backend.new(dir.path_join("b.json"))
	var m = Model.new()
	m.ring = a
	var tk: Dictionary = {"birth": null, "X": 3, "cast_noise": true,
		"peers": [{"id": "peer", "name": "other", "direct": true, "linked": true}]}
	m.update(tk, 0)
	m.go(5, 0)
	m.turn_until_ms = 0
	m.face_tap({"do": "peer", "id": "peer"}, 1)
	m.face_tap({"do": "peer_act", "act": "match"}, 2)
	check(_chips(m, 2).has(Model.BIRTH_ASK_CHIP) and _chips(m, 2).has("act|cast"), "ignoring ask birth leaves the cast chip available")
	m.update(tk, 60002)
	check(not _chips(m, 60002).has(Model.BIRTH_ASK_CHIP) and _chips(m, 60002).has("act|cast"), "expired birth offer leaves other chips available")
	m.offer_match_birth(60003)
	m.face_tap({"do": "peer_close"}, 60004)
	check(not _chips(m, 60004).has(Model.BIRTH_ASK_CHIP), "closing the person card clears its birth offer")
	m.face_tap({"do": "peer", "id": "peer"}, 60005)
	m.face_tap({"do": "peer_act", "act": "match"}, 60006)
	m.chip_pressed(Model.BIRTH_ASK_CHIP, 60007)
	check(a.calls.any(func(c): return c[0] == "chat_leave"), "birth ask leaves peer chat before taking private answers")
	m.birth_answer("1990-01-01", 60008)
	tk["match"] = {"peer": {"mine": false, "theirs": true, "missing": "mine"}}
	m.update(tk, 60009)
	check(m.birth_ask.step == "hour" and not m._match_birth_offer, "incoming wish preserves the entered date without another offer")
	tk.match.peer.theirs = false
	m.update(tk, 120010)
	tk.match.peer.theirs = true
	m.update(tk, 120011)
	check(m.birth_ask.step == "hour", "renewed wish after a minute still preserves the birth entry")
	m.birth_answer("12:00", 120012)
	m.birth_answer("Sao Paulo", 120013)
	check(m.birth_ask.offered().contains("Paulo"), "real city lookup offers Sao Paulo")
	m.chip_pressed(Model.BIRTH_YES_CHIP, 120014)
	check(not m.birth_ask.active() and a.tt.birth_figure() is Dictionary, "date and hour survive the renewed wish and the birth is kept")
	check(a.calls[-1] == ["match_tap", {"peer": "peer"}] and m._match_birth_peer == "", "keeping birth resumes the requested match once")
	check(m.chat_line(120014).text.contains(Connect.MATCH_ASKED), "successful resumed match uses plain words")
	var n = Model.new()
	n.ring = b
	n.update({"birth": null}, 0)
	n.offer_match_birth(1)
	n.chip_pressed(Model.BIRTH_ASK_CHIP, 2)
	n.birth_answer("1985-06-15", 3)
	n.birth_answer("08:30", 4)
	n.birth_answer("Lisbon", 5)
	check(n.birth_ask.offered().contains("Lisbon"), "real city lookup offers Lisbon")
	n.chip_pressed(Model.BIRTH_YES_CHIP, 6)
	check(b.tt.birth_figure() is Dictionary, "Fold proof birth is kept through the same ask")
	check(not b.calls.any(func(c): return c[0] == "match_tap"), "a birth ask alone never substitutes for the person's match tap")
	var result: Dictionary = MatchRule.compare(a.tt.birth_figure(), b.tt.birth_figure())
	var reverse: Dictionary = MatchRule.compare(b.tt.birth_figure(), a.tt.birth_figure())
	check(result.sun_figure_distance == reverse.sun_figure_distance and result.sun_line_distance == reverse.sun_line_distance, "both orders compute the same proof numbers")
	print("MATCH PROOF EXPECTED: sun=%d lines=%d" % [result.sun_figure_distance, result.sun_line_distance])
	for file in ["match.json", "match_births.json"]:
		var spec: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://phone/proofs/" + file))
		for phone in ["a22", "fold4"]:
			check(int(spec.expected[phone].sun) == int(result.sun_figure_distance) and int(spec.expected[phone].lines) == int(result.sun_line_distance), "%s %s expected numbers come from the real birth figures" % [file, phone])
	Scratch.remove(dir)
	quit(1 if failed else 0)


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	failed = failed or not ok
