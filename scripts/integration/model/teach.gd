extends RefCounted
const Comb = preload("res://scripts/integration/model/comb.gd")
const Sense = preload("res://scripts/integration/model/sense.gd")
## 03 Teach: held and nearby skills, selection, and automatic matcher steps.
## Session metadata lives on the host model, never in the drawing.

## The records' absent line (extras.ts FACES, interface.honesty.absent).
const NO_RECORDS: String = "nothing taught yet — show me something"

## The tap ids this face answers (the model sends each id to the one file that
## lists it). "ring" is not listed: with a "ring" key it is 05's ring tap and
## goes to connect.gd; without one it is the progress of 03 and the model sends
## it here (face_of_tap).
## The match a step must hold (PAM - PPL1 on the KC code) and for how long.
const MATCH_PASS: float = 0.7
const MATCH_HOLD_S: float = 2.0
## "teach_pick" is one dot of the practice log: that held skill becomes the one in hand.
const TAPS: PackedStringArray = ["skill", "teach_practice_done", "teach_practice_skip", "dot", "match", "teach_centre", "teach_empty", "teach_allow", "teach_pick"]
## Dots drawn at most (the practice log's row at the foot of the disc).
const MAX_DOTS: int = 11
## The card kinds whose accept / dismiss this face answers.
const CARDS: PackedStringArray = ["step"]


## The original view keys stay; cells and chosen describe the honeycomb.
static func view(m: Object) -> Dictionary:
	var skills: Array = m._list("skills")
	var cells: Array[Dictionary] = []
	for raw in skills:
		if not raw is Dictionary:
			continue
		var row: Dictionary = raw.duplicate(true)
		row["offer"] = false
		row["allow"] = false
		for sense in row.get("senses", []):
			var key: String = String(sense).to_lower()
			if key in ["sound", "sight"] and (m._dict("grants").get(key) != true or m._dict("permissions").get(key) == "denied"):
				row["available"] = false
				row["allow"] = true
				row["why"] = key + " is not allowed (Allow all)"
			elif key not in ["sound", "body"] or m._dict("permissions").get(key) == "no reader" or (key == "body" and m._dict("grants").get(key) != true):
				row["available"] = false
				row["why"] = key + " has no skill reader"
		row["mode"] = "solid" if row.get("available", true) else "dim"
		cells.append(row)
	for peer in m._list("peers"):
		if not peer is Dictionary:
			continue
		for name in peer.get("skills", []):
			cells.append({"name": String(name), "peer": String(peer.get("id", "")),
				"peer_name": String(peer.get("name", "")), "offer": true, "allow": false,
				"available": peer.get("linked") == true, "mode": "outline" if peer.get("linked") == true else "dim",
				"why": "not linked"})
	var teach: Dictionary = m._dict("teach")
	var chosen: Dictionary = {}
	var picked: String = String(m.get_meta("teach_pick", ""))
	for cell in cells:
		if cell_key(cell) == picked:
			chosen = cell
	if chosen.is_empty():
		for cell in cells:
			if not cell.offer and cell.mode == "solid":
				chosen = cell
				break
	if not teach.is_empty() and (picked == "" or picked == "|" + String(teach.get("skill", ""))):
		for cell in cells:
			if not cell.offer and cell.name == teach.get("skill"):
				chosen = cell
	var in_hand: bool = not chosen.get("offer", false) and chosen.get("name") == teach.get("skill") and chosen.get("available", false)
	var mt: Variant = teach.get("match") if in_hand else null
	var reading: Variant = null
	if mt != null and is_finite(float(mt)):
		reading = clampf(float(mt), 0.0, 1.0)
	var done: int = maxi(0, int(teach.get("step", 1)) - 1) if in_hand else 0
	var held: float = float(teach.get("held_s", 0.0))
	# (t9) The practice log: a dot per saved skill (how long since it was practised, how many Hexys
	# recognised it), the one in hand marked; and, while a step is practised, the recorded movement
	# next to the person's own.
	var dots: Array[Dictionary] = []
	for raw in m._list("teach_dots"):
		if raw is Dictionary and dots.size() < MAX_DOTS:
			var dot: Dictionary = (raw as Dictionary).duplicate()
			dot["chosen"] = in_hand_name(chosen) == String(dot.get("name", ""))
			dots.append(dot)
	var shown: Dictionary = m._dict("teach_view") if in_hand else {}
	var out: Dictionary = {"kind": "match", "absent": skills.is_empty() and teach.is_empty(),
		"line": NO_RECORDS, "button": "Learn", "jump": 4, "why": teach.get("why", m.GAPS["memory"]),
		"skills": skills, "cells": cells, "chosen": chosen, "practising": not teach.is_empty(),
		"name": chosen.get("name", ""), "steps": int(teach.get("steps", 0)), "step": int(teach.get("step", 0)),
		"done": done, "match": reading, "held_s": held, "lit_edges": lit_edge_count(done),
		"glow": reading != null and float(reading) >= 0.7 and held >= 2.0,
		"dots": dots, "demo": shown.get("demo", []), "live": shown.get("live", [])}
	# (sh1) The pattern honeycomb: the skill in hand at the centre, its door, the inputs.
	var sig: Variant = chosen.get("lines")
	out["comb"] = Comb.build(m, {"name": String(chosen.get("name", "")), "lines": sig if sig is Array and (sig as Array).size() == 6 else [],
		"match": reading, "count": mini(3, done), "reward": bool(out["glow"])}, Comb.door_of(chosen.get("senses", [])))
	Sense.dress(m, out["comb"])
	# (gd6, owner yes) 03 draws 04's comb: the senses only, each its number
	out["comb"]["learn"] = Sense.learn_comb(m)
	tick(m, m._now_ms)
	return out


## (gd1) THE GUIDE, as 04's (learn.gd guide): one plain line that says what Hexy
## teaches and what the person does now, with the chips valid now; each chip runs
## its taps through face_tap. While the step card is open the card is this line
## and its Done / Skip are the chips.
## phase  empty · offer · allow · unavailable · ready · practising · holding
static func guide(m: Object) -> Dictionary:
	var v: Dictionary = view(m)
	var cells: Array = v.get("cells", [])
	var chosen: Dictionary = v.get("chosen", {})
	var practice: Dictionary = m._dict("teach")
	var out: Dictionary = {"face": "teach", "phase": "empty", "text": "", "chips": []}
	var learn: Array = [{"label": "learn", "taps": [{"do": "teach_empty"}]}]
	if not practice.is_empty():
		var name: String = String(practice.get("skill", ""))
		var k: int = int(practice.get("step", 1))
		var n: int = int(practice.get("steps", 1))
		var mt: Variant = v.get("match") if v.get("match") != null else practice.get("match")
		var held: float = float(practice.get("held_s", 0.0))
		out.chips = [{"label": "done", "taps": [{"do": "teach_practice_done"}]}, {"label": "skip", "taps": [{"do": "teach_practice_skip"}]}]
		if mt != null and is_finite(float(mt)) and float(mt) >= MATCH_PASS:
			out.phase = "holding"
			out.text = "Hold it · %s step %d of %d · match %.2f · held %.1f of %d s" % [name, k, n, float(mt), minf(held, MATCH_HOLD_S), int(MATCH_HOLD_S)]
		else:
			out.phase = "practising"
			var reading: String = (" · match %.2f, reach %.2f" % [float(mt), MATCH_PASS]) if mt != null and is_finite(float(mt)) else ""
			out.text = "Copy the movement Hexy shows · %s step %d of %d%s" % [name, k, n, reading]
		return out
	# (gd2) a sense card open: the line is the card's one sentence; its handles are on the card.
	var card: Dictionary = Sense.view(m)
	if not card.is_empty():
		var rows: Array = card.get("skills", [])
		out.phase = "card"
		if rows.is_empty():
			out.text = "%s has no skill yet · teach it one on Learn" % String(card.input).capitalize()
		else:
			out.text = "Tap practise to practise %s" % String(rows[int(card.pick)].name)
			# (gd6 B) Hexy coaches each rule into a habit: once a day, 3 days in a row
			var undone: Array = rows.filter(func(r): return String(r.get("coach", "")) != "" and String(r.get("coach", "")) != "habit" and not bool(r.get("coach_today", false)))
			if not undone.is_empty():
				out.text = "Do %s once today, 3 days in a row makes it a habit · %s" % [String(undone[0].name), String(undone[0].coach)]
		return out
	if cells.is_empty():
		out.text = "Nothing to practise yet. Learn a movement first, or take one from a Hexy near."
		out.chips = learn
		return out
	if chosen.is_empty() or bool(chosen.get("offer", false)):
		var offer: Dictionary = chosen
		if offer.is_empty():
			for row in cells:
				if bool(row.get("offer", false)) and bool(row.get("available", false)):
					offer = row
					break
		if offer.is_empty() or not bool(offer.get("available", false)):
			out.phase = "unavailable"
			out.text = "Nothing to practise now. Learn a movement first, or take one from a Hexy near."
			out.chips = learn
			return out
		out.phase = "offer"
		out.text = "%s offers %s · tap take to learn it from them" % [String(offer.get("peer_name", "a Hexy near")), String(offer.get("name", ""))]
		out.chips = [{"label": "take", "taps": [{"do": "teach_centre"}]}]
		return out
	var cname: String = String(chosen.get("name", ""))
	if bool(chosen.get("allow", false)):
		out.phase = "allow"
		out.text = "%s needs %s allowed · tap allow" % [cname, String(chosen.get("why", "a sense")).get_slice(" ", 0)]
		out.chips = [{"label": "allow", "taps": [{"do": "teach_allow"}]}]
		return out
	if not bool(chosen.get("available", true)):
		out.phase = "unavailable"
		out.text = "%s cannot be practised: %s · learn another movement" % [cname, String(chosen.get("why", ""))]
		out.chips = learn
		return out
	out.phase = "ready"
	# (gd6, build 736: "Practise wave: Hexy shows the movement, you copy it" said again on every
	# redraw on the Fold) a hint, not a reading: no line; the cell is the practise handle
	out.text = ""
	out.chips = [{"label": "practise", "taps": [{"do": "skill", "row": chosen}]}]
	return out


## The name of the held skill a cell stands for ("" for a skill another Hexy offers).
static func in_hand_name(cell: Dictionary) -> String:
	return "" if cell.is_empty() or bool(cell.get("offer", false)) else String(cell.get("name", ""))


static func cell_key(row: Dictionary) -> String:
	return String(row.get("peer", "")) + "|" + String(row.get("name", ""))


static func skill_word(name: String) -> String:
	var words: PackedStringArray = name.replace("\t", " ").replace("\n", " ").split(" ", false)
	return "" if words.is_empty() else words[0].left(8)


static func edge_for_step(k: int) -> int:
	return (maxi(1, k) - 1) % 6


static func lit_edge_count(done: int) -> int:
	return 0 if done <= 0 else (done - 1) % 6 + 1


static func match_fill(value: float) -> int:
	return roundi(clampf(value, 0.0, 1.0) * 100.0) if is_finite(value) else 0


## Consume the matcher's held result once, even if the same tick is drawn again.
## The frame calls tick after update so practice continues off this face.
static func tick(m: Object, now: int) -> void:
	var l: Dictionary = m._dict("teach")
	var token: String = "%s|%s" % [l.get("skill", ""), l.get("step", 0)]
	var mt: Variant = l.get("match")
	if l.is_empty() or mt == null or not is_finite(float(mt)) or float(mt) < 0.7 or float(l.get("held_s", 0.0)) < 2.0:
		m.set_meta("teach_pass", "")
		return
	if String(m.get_meta("teach_pass", "")) == token:
		return
	m.set_meta("teach_pass", token)
	m._do_reason("teach_practice_done", {}, now)


## A live practice step owns its Done / Skip drop, independently of voice.
static func card(m: Object) -> Dictionary:
	var practice: Dictionary = m._dict("teach")
	if practice.is_empty() or m.folded.get(3, false):
		return {}
	return {"visible": true, "kind": "step", "text": "%s: step %d of %d" % [practice.get("skill", ""), practice.get("step", 0), practice.get("steps", 0)],
		"accept": "Done", "dismiss": "Skip", "field": false}


## The card's Accept for kind "step": Done. True = the card folds.
static func accept(m: Object, c: Dictionary, now_ms: int) -> bool:
	match String(c["kind"]):
		"step":
			return m._do("teach_practice_done", {}, "", now_ms)
	return true


## The card's Dismiss for kind "step": Skip. True = the card folds.
static func dismiss(m: Object, c: Dictionary, now_ms: int) -> bool:
	match String(c["kind"]):
		"step":
			return m._do("teach_practice_skip", {}, "", now_ms)
	return true


## One tap of this face's ids; `v` is the view of the current state.
static func tap(m: Object, a: Dictionary, v: Dictionary, now_ms: int) -> Dictionary:
	match String(a.get("do", "")):
		"skill":
			var row: Dictionary = a.get("row", {})
			# Re-read availability; a stale hit must not bypass a revoked grant.
			for cell in v.get("cells", []):
				if cell_key(cell) == cell_key(row):
					row = cell
					break
			if row.get("available") == false:
				m.say("%s: %s" % [row.get("name", ""), str(row.get("why", ""))], now_ms)
			else:
				m.folded.erase(3)
				m.set_meta("teach_pick", cell_key(row))
				m.set_meta("teach_pass", "")
				if row.get("offer", false):
					m._do_reason("skill_request", {"peer": row.get("peer", ""), "name": row.get("name", "")}, now_ms)
				else:
					var started: Dictionary = m.act("teach_practice_start", {"skill": String(row.get("name", ""))})
					var said: String = String(started.get("reason", "")) if String(started.get("reason", "")) != "" else "not built: teach_practice_start"
					# (t9) The once-a-day rule, said plainly in the line of the first practice ever started.
					if bool(started.get("ok", false)) and String(started.get("note", "")) != "":
						said += " · " + String(started["note"])
					m.say(said, now_ms)
		"teach_centre":
			var chosen: Dictionary = v.get("chosen", {})
			if chosen.is_empty():
				# No skill held: take in the first skill a linked Hexy offers.
				for row in v.get("cells", []):
					if row.get("offer", false) and row.get("available", false):
						m.folded.erase(3)
						m.set_meta("teach_pick", cell_key(row))
						m._do_reason("skill_request", {"peer": row.get("peer", ""), "name": row.get("name", "")}, now_ms)
						return {}
			if chosen.get("offer", false):
				m._do_reason("skill_confirm", {}, now_ms)
			else:
				m.say(String(chosen.get("name", "learn a skill on 04")), now_ms)
		"teach_pick":
			var dots: Array = v.get("dots", [])
			var i: int = int(a.get("i", -1))
			if i < 0 or i >= dots.size():
				return {}
			var dot: Dictionary = dots[i]
			if not m._dict("teach").is_empty() and String(m._dict("teach").get("skill", "")) != String(dot.get("name", "")):
				m.say("practising %s: done or skip its steps first" % String(m._dict("teach").get("skill", "")), now_ms)
			elif dot.get("available") == false:
				m.say("%s: payment is void" % String(dot.get("name", "")), now_ms)
			else:
				m.folded.erase(3)
				m.set_meta("teach_pick", "|" + String(dot.get("name", "")))
				m.set_meta("teach_pass", "")
				print("hexy proof: teach_pick %s" % String(dot.get("name", "")))
		"teach_empty":
			m.go(4, now_ms)
		"teach_allow":
			m._do_reason("allow_all", {}, now_ms)
		"teach_practice_done":
			m._do_reason("teach_practice_done", {}, now_ms)
		"teach_practice_skip":
			m._do_reason("teach_practice_skip", {}, now_ms)
		"dot":
			var i: int = int(a["i"])
			var done: int = int(v.get("done", 0))
			m.say("step %d %s" % [i + 1, "done" if i < done else ("now" if i == done else "later")], now_ms)
		"match":
			var why: Variant = v.get("why")
			m.say("match = PAM − PPL1 on the KC code; pass ≥ 0.7 for 2 s" + (" — %s" % str(why) if why != null else ""), now_ms)
		"ring":
			m.say("%s: step %d of %d" % [v.get("name", ""), int(v.get("step", 0)), int(v.get("steps", 0))], now_ms)
	return {}
