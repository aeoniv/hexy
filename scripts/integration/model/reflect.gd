extends RefCounted
## 07 REFLECT, the I Ching: the view (the pair, the neighbours, the receipts),
## the taps of the seventh state. Moved whole out of the screen model
## (wire-s): no state of its own, every function takes the host model `m`.

const KingWenScript = preload("res://scripts/logic/q6/king_wen.gd")

## extras.ts SECTIONS (07).
const SECTIONS: PackedStringArray = ["pair", "becoming", "neighbours", "symmetries", "board", "time"]
## extras.ts TRI / TRI_NAME.
const TRI: Dictionary = {"111": "☰", "110": "☱", "101": "☲", "100": "☳", "011": "☴", "010": "☵", "001": "☶", "000": "☷"}
const TRI_NAME: Dictionary = {"111": "Qian", "110": "Dui", "101": "Li", "100": "Zhen", "011": "Xun", "010": "Kan", "001": "Gen", "000": "Kun"}

## The tap ids this face answers (the model sends each id to the one file that lists it).
const TAPS: PackedStringArray = ["goto", "scroll", "hline", "tri", "kw", "nbr", "receipt"]
## The card kinds whose accept / dismiss this face answers (none).
const CARDS: PackedStringArray = []


## 07 iching: the pair (human, hexy), the neighbours of hexy, and -- once the
## journal holds receipts -- the time section: the receipts, newest first.
static func view(m: Object) -> Dictionary:
	var x: Variant = m.tick.get("X")
	var h: Variant = m.tick.get("H")
	var moving: Variant = m.tick.get("moving")
	var neighbours: Array[Dictionary] = []
	for i in range(6):
		var nb: Dictionary = {"line": i + 1, "need": m.STRUTS[i]["need"]}
		if x != null:
			var b: int = int(x) ^ (1 << i)
			nb["bits"] = b
			nb["number"] = KingWenScript.number(b)
			nb["name"] = KingWenScript.name(b)
		neighbours.append(nb)
	var drawn: PackedStringArray = ["pair", "neighbours"]
	var history: Array = receipts_history(m)
	if not history.is_empty():
		drawn.append("time")
	return {"kind": "iching", "absent": x == null and h == null,
		"H": _figure(h, null), "X": _figure(x, moving), "neighbours": neighbours, "drawn": drawn,
		"section": clampi(m.section, 0, drawn.size() - 1), "unfed_note": m.unfed_note(), "history": history,
		"journal": "journal empty" if history.is_empty() else "%d receipts" % int(m.tick.get("receipts_count", history.size()))}


## The journal's receipts, newest first (read through the ring), at most 6.
static func receipts_history(m: Object) -> Array:
	var out: Array = []
	if m.ring == null or not is_instance_valid(m.ring):
		var rows: Variant = m.tick.get("receipts")
		return (rows as Array).slice(0, 6) if rows is Array else out
	var rc: Object = m.ring.get("receipts")
	if rc == null:
		return out
	var recs: Array = rc.get("records") if rc.get("records") is Array else []
	for i in range(recs.size() - 1, maxi(-1, recs.size() - 7), -1):
		var r: Dictionary = recs[i] if recs[i] is Dictionary else {}
		out.append({"act": String(r.get("act", "")), "need": String(r.get("need", "")), "applied": r.get("applied", false) == true,
			"day": String(r.get("day", ""))})
	return out


static func _figure(b: Variant, moving: Variant) -> Variant:
	if b == null:
		return null
	var v: int = int(b)
	return {"bits": v, "number": KingWenScript.number(v), "name": KingWenScript.name(v),
		"lower": _tri3(v & 7), "upper": _tri3((v >> 3) & 7),
		"moving": 0 if moving == null else int(moving)}


## A trigram (3 bits, line 1 lowest) as extras.ts TRI keys ("111" bottom→top).
static func _tri3(t: int) -> String:
	return "%d%d%d" % [t & 1, (t >> 1) & 1, (t >> 2) & 1]


## A figure's line i (0 = line 1) in words: "yang" or "yin", ", changing" when
## its moving mask says so. "" when the figure or its bits are absent: absent
## bits are no figure, never figure zero (every line yin).
static func hline_words(f: Variant, li: int) -> String:
	if not (f is Dictionary) or (f as Dictionary).get("bits") == null:
		return ""
	var fig: Dictionary = f
	var yang: bool = ((int(fig["bits"]) >> li) & 1) == 1
	var moving: Variant = fig.get("moving")
	var ch: bool = moving != null and ((int(moving) >> li) & 1) == 1
	return ("yang" if yang else "yin") + (", changing" if ch else "")


## 07 has no card of its own.
static func card(_m: Object) -> Dictionary:
	return {}


## One tap of this face's ids; `v` is the view of the current state.
static func tap(m: Object, a: Dictionary, v: Dictionary, now_ms: int) -> Dictionary:
	match String(a.get("do", "")):
		"goto":
			var sec: String = String(a["sec"])
			var drawn: PackedStringArray = v.get("drawn", PackedStringArray())
			var at2: int = drawn.find(sec)
			if at2 < 0:
				m.say("%s: — (journal empty)" % sec, now_ms)
			else:
				m.section = at2
		"scroll":
			var dr: PackedStringArray = v.get("drawn", PackedStringArray())
			var by: int = int(a["by"])
			# At the first / last section a swipe leaves the face (the
			# prototype's [data-scroll] would trap the person in 07).
			if (by < 0 and m.section <= 0) or (by > 0 and m.section >= dr.size() - 1):
				m.section = 0
				m.flip_time(-1.0 if by > 0 else 1.0, now_ms)
			else:
				m.section = clampi(m.section + by, 0, dr.size() - 1)
		"hline":
			var f: Variant = v[String(a["who"])]
			var li: int = int(a["i"])
			var words: String = hline_words(f, li)
			if words == "":
				m.say("line %d: — (%s)" % [li + 1, m._human_why(li) if String(a["who"]) == "H" and m._human_why(li) != "" else "no hexagram yet"], now_ms)
			else:
				m.say("line %d: %s" % [li + 1, words], now_ms)
		"tri":
			m.say("%s = lines %s" % [a["name"], a["lines"]], now_ms)
		"kw":
			var f2: Variant = v[String(a["who"])]
			m.say("— (no hexagram yet)" if f2 == null else "#%d %s" % [int(f2["number"]), f2["name"]], now_ms)
		"nbr":
			if not m.hexy_here():
				m.say("%s: — (no brain pack)" % a["need"], now_ms)
			else:
				m.raise_card(now_ms, "", false)
		"receipt":
			var rr: Dictionary = a.get("row", {})
			m.say("%s → %s%s" % [rr.get("act", ""), rr.get("need", ""), " (applied)" if rr.get("applied", false) else ""], now_ms)
	return {}
