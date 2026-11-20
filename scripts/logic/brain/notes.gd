extends RefCounted
## NOTES — the daily-tasks memory, and the only thing in this app the model is
## allowed to WRITE. Phase 8.
##
## A note is a line a person asked to be kept ("remember: gym bag in the car")
## with an optional `when` string beside it. That string is a STRING and not an
## alarm: this phase has no scheduler, no background wake and no notification,
## and inventing one here would be the first thing in this app that speaks
## without being spoken to. A note with a `when` is surfaced the next time the
## person opens the app, and that is the whole of the promise.
##
## THREE LAWS, and the first two are structural rather than documented.
##
## 1. NOTES NEVER CROSS THE MESH. There is no wire kind here, no relay, no peer
##    path, and `notes` is on `EventEnvelope.PRIVATE_BODY_KEYS` besides — so a
##    future kind that put one in an envelope by mistake would have it stripped
##    at the first relay. Local, or not at all.
## 2. THE FILE IS THE WHOLE STORE. `user://notes.json`, plain JSON, capped, no
##    index, no embedding, no second copy. A person who deletes it has deleted
##    their notes, which is the only honest meaning that gesture can have.
## 3. ASCII, ONE LINE, BOUNDED. Same discipline as every other player-facing
##    string in this repo (the fallback font has no CJK coverage), and it is
##    applied on the way IN so nothing downstream has to remember to.

const PATH := "user://notes.json"
## Newest wins. Small on purpose: this is a person's short list, not a journal,
## and an unbounded file on a phone is a file nobody ever reads the end of.
const CAP := 64
const MAX_TEXT := 240
const MAX_WHEN := 60
## How many `recall` returns. Three is what fits in a spoken answer.
const RECALL_N := 3

## [{text, when, at}], oldest first.
var _notes: Array = []
var _loaded := false


## A line a person said, made safe to keep and to draw. WorldSense.clean_
## question's rule, applied here for the same reason: one line, no control
## characters, every printable character — accents included — kept.
static func clean(s: String, cap: int = MAX_TEXT) -> String:
	var t := s.replace("\n", " ").replace("\t", " ")
	var out := ""
	var font := ThemeDB.fallback_font
	for i in t.length():
		var c := t.unicode_at(i)
		# WHAT THE FONT CAN DRAW, which is not the same rule as ASCII. Dropping
		# everything above 126 used to strip the accents off a remembered
		# sentence, so a note taken in Portuguese came back misspelled a week
		# later — and a note is the one thing here meant to survive verbatim.
		if c < 32 or (c >= 127 and c <= 159):
			out += " "  # a control character parts words; it is not one
		elif c < 127 or font == null or font.has_char(c):
			out += t[i]
	while out.find("  ") != -1:
		out = out.replace("  ", " ")
	out = out.strip_edges()
	return out.substr(0, cap)


static func make_note(text: String, when: String, at: float) -> Dictionary:
	return {"text": text, "when": when, "at": at}


static func is_note(d: Variant) -> bool:
	if not (d is Dictionary):
		return false
	for k in ["text", "when", "at"]:
		if not (d as Dictionary).has(k):
			return false
	return String((d as Dictionary)["text"]).strip_edges() != ""


## Keeps a line. Returns the note, or {} if there was nothing in it once the
## ASCII filter had had its say.
func remember(text: String, when: String = "", at: float = -1.0) -> Dictionary:
	_ensure()
	var t := clean(text)
	if t.is_empty():
		return {}
	var n := make_note(t, clean(when, MAX_WHEN),
		at if at >= 0.0 else float(Clock.wall_now_ms()) / 1000.0)
	_notes.append(n)
	while _notes.size() > CAP:
		_notes.pop_front()
	save()
	return n.duplicate()


## Word-overlap over the kept lines, newest first, best first. Deliberately not
## an embedding: the embed lane is half a gigabyte of weights that may not be on
## this phone, and a short list of a person's own sentences is found by the
## words they used. Empty query returns the newest notes, which is what "what
## did I ask you to remember" means.
func recall(query: String, n: int = RECALL_N) -> Array:
	_ensure()
	var q := clean(query).to_lower()
	var words := []
	for w: String in q.split(" ", false):
		if w.length() > 2:
			words.append(w)
	var scored := []
	for i in range(_notes.size() - 1, -1, -1):
		var note: Dictionary = _notes[i]
		var hay := String(note["text"]).to_lower() + " " + String(note["when"]).to_lower()
		var score := 0
		for w: String in words:
			if hay.find(w) != -1:
				score += 1
		scored.append({"score": score, "i": i, "note": note})
	# Stable by construction: `scored` is already newest-first, and the sort
	# below only ever moves a higher score ahead of a lower one.
	scored.sort_custom(func(a, b): return int(a["score"]) > int(b["score"]))
	var out := []
	for row: Dictionary in scored:
		if out.size() >= maxi(1, n):
			break
		if not words.is_empty() and int(row["score"]) == 0:
			continue
		out.append((row["note"] as Dictionary).duplicate())
	return out


## Every note, oldest first.
func all() -> Array:
	_ensure()
	return _notes.duplicate(true)


func count() -> int:
	_ensure()
	return _notes.size()


## The notes that carry a `when`. Surfaced the next time the app is opened, by
## whoever opens it — there is nothing in this file that could surface them on
## its own, which is the point.
func due() -> Array:
	_ensure()
	var out := []
	for n: Dictionary in _notes:
		if String(n.get("when", "")).strip_edges() != "":
			out.append(n.duplicate())
	return out


func clear() -> void:
	_notes = []
	_loaded = true
	save()


## One line per note, for the model's tail and for the workshop. ASCII by
## construction — everything in the store went through `clean` on the way in.
static func line_of(n: Dictionary) -> String:
	var w := String(n.get("when", ""))
	if w.strip_edges() == "":
		return String(n.get("text", ""))
	return "%s (%s)" % [String(n.get("text", "")), w]


func save() -> void:
	var f := FileAccess.open(PATH, FileAccess.WRITE)
	if f == null:
		return
	f.store_string(JSON.stringify({"v": 1, "notes": _notes}))
	f.close()


func load_state() -> void:
	_loaded = true
	_notes = []
	if not FileAccess.file_exists(PATH):
		return
	var f := FileAccess.open(PATH, FileAccess.READ)
	if f == null:
		return
	var raw: Variant = JSON.parse_string(f.get_as_text())
	f.close()
	if not (raw is Dictionary):
		return
	var list: Variant = (raw as Dictionary).get("notes", [])
	if not (list is Array):
		return
	for d: Variant in (list as Array):
		if is_note(d):
			_notes.append({
				"text": clean(String((d as Dictionary)["text"])),
				"when": clean(String((d as Dictionary)["when"]), MAX_WHEN),
				"at": float((d as Dictionary)["at"]),
			})
	while _notes.size() > CAP:
		_notes.pop_front()


func _ensure() -> void:
	if not _loaded:
		load_state()
