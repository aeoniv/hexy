extends RefCounted
## 08 OUT, everything Hexy has as one map of hexagons: the centre (01), the ring
## of six views, the ring of twelve settings, a group opened as a honeycomb. Static:
## every function takes the host model `m` and reads or sets what it holds
## (out_open, dial_who, settings, override, came_from). The one thing it keeps
## beside them is the birth entry waiting for the chat's next text, in a meta of
## the host (META), so the host file needs no new variable.
##
## THE VIEW. `kind`, `align` and `dial_who` accompany `map`, the single
## description of the drawing: {open, from, teach, centre, views, slots, cells}.
##   open     "" (the ring of six and the ring of twelve) or the group opened
##   centre   {word, lit}: 01 (lit when the person came from it), or the opened
##            group's name
##   views    the six views, 02 to 07, {n, word, lit}; lit = the state came from
##   slots    the ring of twelve, {slot, group, word, teach}: eleven groups, the
##            twelfth slot stays empty
##   cells    the opened group's cells (at most 18, two shells), each {key, label,
##            word, status, level, count, kind, line, ...}; status on (solid), off
##            (outline), dim (cannot be changed now: the line says why), dashed
##            (the app holds no value for it: it does nothing)
##   teach    the teaching pulse's next name (pinch, swipe, seat, dial) or ""
## A value the tick does not hold is a dashed cell, never a default. A setting
## the drawing shows and the app has no row for (config.gd) is dashed and does
## nothing; one with a row is a stepped cell (its level) or a solid / outline cell.
##
## THE TAPS this face answers (TAPS): view {n} (go to state n, 1 to 7), group
## {group}, back (the centre of an opened group), cell {key} (the model finds the
## cell again by its key, so the face keeps no state), teach (the guide: the
## pulse starts again). Allow all stays the one requester: a permission cell that
## is unasked leads to the act allow_all, a refused one to Android's page.
## TEACHING (cut map O11, O12, number 25): four steps, pinch, swipe, seat, dial, one pulse at a time,
## each sentence said once. The names seen are kept in `m.settings["teaching"]` and, when the host has
## a ring, in a file beside the ring's receipts through the safe write (teaching_path), so they survive
## a restart. A step is "next" (the pulse) only if a handle draws it (DRAWN): 08 draws the pinch (the 01
## hexagon) and the swipe (Reflect); the seat and the dial are taught where their handle is, which is the
## frame's: next_teaching() is what it reads, learned() what its tap calls. The touches on 08 that use a
## thing call learned (the 01 hexagon is the pinch's move, a view hexagon the swipe's); a real pinch,
## a swipe, a seat tap and a dial tap call it through the screen model.

## The crash-safe JSON writer of the port (the birth and the wallet are kept with it).
const SafeWriteScript = preload("res://scripts/logic/journal/safe_write.gd")

## The host's meta that holds the birth entry waiting for the chat's next text.
const META: String = "face_l5_08"

## The six source cells, in their sensed-line order.
const SENSE_ITEMS: PackedStringArray = ["Sight · camera", "Sound · microphone", "Body · motion", "Place · location",
	"People nearby · radio", "Prompt · always on"]
## The ring of twelve (out.ts groupNames, then Permissions and Teach): slot i from
## the left, clockwise; the words are the drawing's (Connect is Mesh, Permissions
## Access, Teach Guide). The twelfth slot is empty.
const RING: Array[Dictionary] = [
	{"group": "Dials", "word": "Dials"}, {"group": "Senses", "word": "Senses"},
	{"group": "Add-ons · together", "word": "Add-ons"}, {"group": "Connect", "word": "Mesh"},
	{"group": "Voice and words", "word": "Voice"}, {"group": "Memory", "word": "Memory"},
	{"group": "Screen", "word": "Screen"}, {"group": "Leave", "word": "Leave"},
	{"group": "Brain", "word": "Brain"}, {"group": "Permissions", "word": "Access"},
	{"group": "Teach", "word": "Guide", "teach": true},
]
## The groups a cell of Dials opens (out.ts 'subgroup'); a close from one goes to Dials.
const SUBS: PackedStringArray = ["human", "hexy", "remap"]
## The five permission cells (out.ts permissions), each a sense of the app.
const PERMISSIONS: Array[Dictionary] = [
	{"name": "Camera", "sense": "sight"}, {"name": "Microphone", "sense": "sound"}, {"name": "Motion", "sense": "body"},
	{"name": "Location", "sense": "place"}, {"name": "Nearby", "sense": "people"},
]
## The record's three experiences done together, cell i the act Connect.TOGETHER[i]
## (rhythm, song, shot); dim "not built in this build" while the tick has no `together`.
const TOGETHER: PackedStringArray = ["Motion", "Speakers", "Camera"]
## 05's reading of the acts together (together, together_handles, together_reason): one road.
const Connect = preload("res://scripts/integration/model/connect.gd")
## The chemistry of each need (the record's Brain row), by line.
const CHEMISTRY: PackedStringArray = ["DA", "NPF", "OA", "5-HT", "ACh", "Fru"]
## A group opens in at most two shells of the honeycomb.
const MAX_CELLS: int = 18
## A stepped setting goes around in at most this many touches (21 places).
const STEPS_MAX: float = 20.0
## The counted cells (records, coins ...) show at most this many marks.
const COUNT_MAX: int = 16

## Teaching (out.ts TEACHING, learned): the four touches, the sentence each says once.
const TEACHING: PackedStringArray = ["pinch", "swipe", "seat", "dial"]
const TEACHING_LINES: Dictionary = {
	"pinch": "Pinch moves in and out.", "swipe": "Swipe sideways turns the cube; down from the top goes in, up from the bottom comes out.",
	"seat": "A seat reads the human and Hexy senses.", "dial": "A dial reads the distance between two figures.",
}
const TEACHING_KEY: String = "teaching"
## Every step has a drawn handle: the map, the frame or plate, and the dial band.
const DRAWN: PackedStringArray = ["pinch", "swipe", "seat", "dial"]
## The file that keeps the names seen, beside the ring's receipts (as the birth is): kind and version.
const TEACHING_KIND: String = "hexy.teaching"
const TEACHING_SUFFIX: String = ".teaching.json"
## The host's meta that says the file was read (once, when the ring is there).
const META_LOADED: String = "face_l5_08_teaching"
const TEACH_AGAIN: String = "Teaching started again."
const REFUSED: String = "%s: refused by the system; grant in Android Settings > Apps > Hexy > Permissions."

## The tap ids this face answers (the model sends each id to the one file that lists it).
const TAPS: PackedStringArray = ["view", "group", "back", "cell", "teach"]
## No card kinds of its own: the state's card (Keep / Reset) is the shell's "choice".
const CARDS: PackedStringArray = []


# --- pure readings -----------------------------------------------------------------------

## out.ts stepValue: the next step, back to the minimum past the maximum, to six decimals.
static func step_value(v: float, mn: float, mx: float, step: float) -> float:
	if v + step > mx + 1e-8:
		return mn
	return snappedf(v + step, 0.000001)


## out.ts fillLevel: where v lies between min and max, 0..1.
static func fill_level(v: float, mn: float, mx: float) -> float:
	if mx <= mn:
		return 0.0
	return clampf((v - mn) / (mx - mn), 0.0, 1.0)


## The step a touch makes on a row: its own, or a whole multiple of it so that the
## round is at most STEPS_MAX touches (a row of 30 to 7200 by 30 is not 240 touches).
static func eff_step(mn: float, mx: float, step: float) -> float:
	var s: float = maxf(step, 0.0001)
	var n: float = (mx - mn) / s
	if n <= STEPS_MAX + 1e-6:
		return s
	return ceilf(n / STEPS_MAX - 1e-6) * s


## The drawing's word for a label: its first word, at most eight characters.
static func word_of(label: String) -> String:
	var parts: PackedStringArray = label.split(" ", false)
	return "" if parts.is_empty() else parts[0].substr(0, 8)


## The name of a group opened (the centre's word).
static func centre_word(group: String) -> String:
	for g in RING:
		if String(g["group"]) == group:
			return String(g["word"])
	return group.capitalize()


# --- the view ----------------------------------------------------------------------------

## The settings map and its shared state readings.
static func view(m: Object) -> Dictionary:
	var d: Variant = m.tick.get("d")
	return {"kind": "settings", "align": "d " + ("—" if d == null else str(d)), "dial_who": m.dial_who,
		"map": map_view(m)}


## The group the map has open now: "" none. A dial tapped in 08 (screen_model.tap_dial)
## leaves out_open "Screen" with dial_who set: that is the Dials' thresholds of that dial.
static func open_group(m: Object) -> String:
	var g: String = String(m.out_open)
	if g == "Screen" and String(m.dial_who) != "":
		return "human" if String(m.dial_who) == "user" else "hexy"
	if SUBS.has(g) or g == "Corners":
		return g
	for r in RING:
		if not bool(r.get("teach", false)) and String(r["group"]) == g:
			return g
	return ""


## The map of hexagons (see the header).
static func map_view(m: Object) -> Dictionary:
	var group: String = open_group(m)
	var from: int = int(m.came_from)
	var out: Dictionary = {"open": group, "from": from, "teach": next_teaching(m), "centre": {}, "views": [], "slots": [], "cells": []}
	if group != "":
		out["centre"] = {"word": centre_word(group), "lit": true}
		out["cells"] = settings_for(m, group)
		return out
	out["centre"] = {"word": "Hexy", "lit": from == 1}
	var views: Array = []
	for i in range(6):
		views.append({"n": i + 2, "word": String(m.POS_NAME[i]), "lit": from == i + 2})
	out["views"] = views
	var slots: Array = []
	for i in range(RING.size()):
		slots.append({"slot": i, "group": String(RING[i]["group"]), "word": String(RING[i]["word"]), "teach": bool(RING[i].get("teach", false))})
	out["slots"] = slots
	return out


# --- teaching (cut map O11, O12) ----------------------------------------------------------

## Where the names seen are kept: beside the ring's receipts, as the birth is
## (`<receipts path>.teaching.json`); "" when there is no ring (a test without one, the
## first frames of the app): then they are kept in `m.settings` for the launch only.
static func teaching_path(m: Object) -> String:
	var r: Variant = m.ring
	if r == null or not is_instance_valid(r):
		return ""
	var rc: Variant = (r as Object).get("receipts")
	if rc == null:
		return ""
	var p: Variant = (rc as Object).get("path")
	return (String(p) + TEACHING_SUFFIX) if p is String and String(p) != "" else ""


## The file read into `m.settings` once, when the ring is there; a file that is missing or
## does not read leaves the names empty (the pulses show again: nothing is lost but a lesson).
static func _load_teaching(m: Object) -> void:
	var path: String = teaching_path(m)
	if path == "" or m.has_meta(META_LOADED):
		return
	m.set_meta(META_LOADED, true)
	if m.settings.has(TEACHING_KEY):
		return
	var got: Dictionary = SafeWriteScript.read_json(path)
	var doc: Variant = got.get("value")
	if not bool(got.get("ok", false)) or not (doc is Dictionary) or String((doc as Dictionary).get("kind", "")) != TEACHING_KIND or not ((doc as Dictionary).get("seen") is Array):
		return
	var names: Array = []
	for t in (doc as Dictionary)["seen"]:
		if t is String and TEACHING.has(String(t)) and not names.has(String(t)):
			names.append(String(t))
	m.settings[TEACHING_KEY] = names


## The names seen, written through the safe write (no ring: nothing written).
static func _save_teaching(m: Object) -> void:
	var path: String = teaching_path(m)
	if path != "":
		SafeWriteScript.write_json(path, {"kind": TEACHING_KIND, "v": 1, "seen": Array(seen_teaching(m))})


## The names seen so far, in the order they were learned.
static func seen_teaching(m: Object) -> PackedStringArray:
	_load_teaching(m)
	var out: PackedStringArray = PackedStringArray()
	var v: Variant = m.settings.get(TEACHING_KEY)
	if v is Array:
		for t in v:
			if t is String and TEACHING.has(String(t)) and not out.has(String(t)):
				out.append(String(t))
	return out


## The next name not seen whose handle is drawn (the pulse), "" when there is none.
static func next_teaching(m: Object) -> String:
	var seen: PackedStringArray = seen_teaching(m)
	for t in TEACHING:
		if not seen.has(t) and DRAWN.has(t):
			return t
	return ""


## A name used: its sentence the first time, "" after (and for a name not taught). It is
## kept for the next launch.
static func learned(m: Object, name: String) -> String:
	if not TEACHING.has(name):
		return ""
	var seen: PackedStringArray = seen_teaching(m)
	if seen.has(name):
		return ""
	seen.append(name)
	m.settings[TEACHING_KEY] = Array(seen)
	_save_teaching(m)
	return String(TEACHING_LINES[name])


## The guide: the four pulses start again (the file says so too).
static func restart_teaching(m: Object) -> void:
	_load_teaching(m)
	m.settings.erase(TEACHING_KEY)
	_save_teaching(m)


# --- the settings of a group, as cells -------------------------------------------------------

## A shown value: the config drawer's when it has the key, else what the
## backend accepted, else unknown (null).
static func setting(m: Object, key: String) -> Variant:
	if m.config != null and is_instance_valid(m.config) and not (m.config.call("row", key) as Dictionary).is_empty():
		return m.config.call("get_value", key)
	return m.settings.get(key)


## The drawer's row of a key, {} when there is none (or no drawer).
static func _row(m: Object, key: String) -> Dictionary:
	if m.config == null or not is_instance_valid(m.config):
		return {}
	return m.config.call("row", key)


## One cell: `extra` overrides any of the keys below.
static func _cell(key: String, label: String, status: String, line: String = "", extra: Dictionary = {}) -> Dictionary:
	var c: Dictionary = {"key": key, "label": label, "word": word_of(label), "status": status, "level": -1.0, "count": 0, "kind": "read", "line": line}
	c.merge(extra, true)
	return c


## A number the tick holds: a finite int or float, else null (absent). Never a default.
static func _num(v: Variant) -> Variant:
	if v is int or (v is float and is_finite(float(v))):
		return v
	return null


## A count the tick holds: a whole number, 0 or more, else null (absent).
static func _count(v: Variant) -> Variant:
	var n: Variant = _num(v)
	if n == null or float(n) < 0.0 or float(n) != floorf(float(n)):
		return null
	return int(n)


## A text the tick holds: not empty, else null (absent).
static func _text(v: Variant) -> Variant:
	return String(v) if v is String and String(v) != "" else null


## A setting of the drawing as a cell. With a held value: a bool is a solid / outline
## cell, a number with a row a stepped cell (its level), a string with choices a
## choice. Without one the app holds no value: dashed, no line, it does nothing.
static func _setting_cell(m: Object, key: String, label: String, word: String = "", choices: Array = []) -> Dictionary:
	var row: Dictionary = _row(m, key)
	var v: Variant = setting(m, key)
	var c: Dictionary = _cell(key, label, "dashed", "", {"setting": key})
	if word != "":
		c["word"] = word
	if v == null:
		return c
	var t: String = String(row.get("type", ""))
	if v is bool and (t == "bool" or row.is_empty()):
		c["kind"] = "toggle"
		c["status"] = "on" if bool(v) else "off"
		c["value"] = v
	elif _num(v) != null and t in ["int", "float"] and _num(row.get("min")) != null and _num(row.get("max")) != null and _num(row.get("step")) != null \
			and float(row["max"]) > float(row["min"]) and float(row["step"]) > 0.0:
		var mn: float = float(row["min"])
		var mx: float = float(row["max"])
		c["kind"] = "step"
		c["status"] = "off"
		c["value"] = v
		c["level"] = fill_level(float(v), mn, mx)
		c["min"] = mn
		c["max"] = mx
		c["step"] = eff_step(mn, mx, float(row["step"]))
		c["type"] = t
	elif v is String and (t == "enum" or not choices.is_empty()):
		var opts: Array = (row.get("options", []) as Array) if t == "enum" else choices
		if not opts.is_empty():
			c["kind"] = "choice"
			c["status"] = "on"
			c["value"] = v
			c["choices"] = opts
	return c


## (o8) Habit days, the run of days that makes a habit: a drawer row "habitDays" when one
## exists, else the actions' own value (settings.k, hexy_view copies actions.habit_days in)
## stepped 1 to 8 (the bounds actions._setting_set refuses outside), written by setting_set
## with key "k". Without settings.k the phone holds no value: no cell (absent, empty dictionary).
static func _habit_days_cell(m: Object) -> Dictionary:
	var c: Dictionary = _setting_cell(m, "habitDays", "habitDays")
	if not _row(m, "habitDays").is_empty():
		return c if String(c["status"]) != "dashed" else {}
	var v: Variant = _count(m.settings.get("k"))
	if v == null or int(v) < 1 or int(v) > 8:
		return {}
	c.merge({"setting": "k", "kind": "step", "status": "off", "value": int(v), "level": fill_level(float(v), 1.0, 8.0),
		"min": 1.0, "max": 8.0, "step": 1.0, "type": "int"}, true)
	return c


## The cells of group `group` (at most MAX_CELLS), in the order the drawing lists them.
static func settings_for(m: Object, group: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	match group:
		"Dials":
			out.append(_cell("sub:human", "Human", "on", "Human thresholds", {"kind": "sub", "sub": "human"}))
			out.append(_cell("sub:hexy", "Hexy", "on", "Hexy thresholds", {"kind": "sub", "sub": "hexy"}))
			out.append(_cell("sub:remap", "Remap", "on", "Sense to line", {"kind": "sub", "sub": "remap"}))
			out.append(_setting_cell(m, "delta", "delta"))
			var hd: Dictionary = _habit_days_cell(m)
			if not hd.is_empty():
				out.append(hd)
			out.append(_setting_cell(m, "tickS", "tickS"))
			out.append(_birth_cell(m))
			out.append_array(_habit_cells(m))
		"human", "hexy":
			var who: String = "user" if group == "human" else "hexy"
			for i in range(6):
				out.append(_setting_cell(m, "%s θ%d" % [who, i + 1], "%s%d" % ["H" if group == "human" else "X", i + 1]))
		"remap":
			for i in range(6):
				out.append(_setting_cell(m, "remap %d" % (i + 1), "L%d" % (i + 1)))
		"Senses":
			for i in range(6):
				out.append(_sense_cell(m, i))
			out.append(_setting_cell(m, "acts.body_hold_s", "Walk"))
		"Add-ons · together":
			out.append_array(together_cells(m))
			var addons: Variant = m.tick.get("addons")
			if addons is Array:
				for a in addons:
					var ac: Dictionary = _addon_cell(a) if a is Dictionary else {}
					if not ac.is_empty():
						out.append(ac)
			else:
				out.append(_cell("addons", "", "dashed", "add-ons: the phone does not list them yet"))
		"Connect":
			# (ds1, D112) Discover is radar.visible: on, this Hexy's blips show on 01; off hides them
			# (the mesh has no flag to stop being heard, so it still answers).
			out.append(_setting_cell(m, "radar.visible", "Discover"))
			out.append(_mesh_cell(m))
			out.append(_setting_cell(m, "name", "Name"))
			out.append(_setting_cell(m, "radar frame", "Radar", "", ["heading-up", "north-up"]))
			out.append(_setting_cell(m, "mesh.link_after_s", "After"))
			out.append(_setting_cell(m, "mesh.link_receipts_per_day", "Daily"))
			out.append(_setting_cell(m, "mesh.q6_on_wire", "Q6"))
			var peers: Variant = m.tick.get("peers")
			if peers is Array:
				for p in peers:
					var pc: Dictionary = _peer_cell(p, m._dict("match").get(str(p.get("id", "")))) if p is Dictionary else {}
					if not pc.is_empty() and out.size() < MAX_CELLS:
						out.append(pc)
		"Voice and words":
			out.append(_setting_cell(m, "voice", "Voice"))
			out.append(_qwen_cell(m))
			out.append(_pack_cell(m, "voice", "Words"))
			out.append(_pack_cell(m, "finder", "Finder"))
			out.append(_reading_number("reply_rate", "Reply", m.tick.get("reply_rate"), "Reply rate", true))
		"Memory":
			out.append_array(_memory_cells(m))
			out.append(_cell("sub:corners", "Corners", "on", "Kept journey corners", {"kind": "sub", "sub": "Corners"}))
		"Corners":
			out.append_array(_corner_cells(m))
		"Screen":
			out.append(_setting_cell(m, "motion: core breathes, cube turns smoothly", "Motion"))
			out.append(_setting_cell(m, "reduce motion", "Reduce"))
		"Leave":
			out.append(_cell("act:back", "Back", "on", "", {"kind": "act", "item": {"do": "back"}}))
			out.append(_cell("act:close", "Close", "on", "", {"kind": "act", "item": {"do": "close"}}))
		"Brain":
			out.append_array(_brain_cells(m))
			out.append_array(_growth_cells(m))
		"Permissions":
			out.append_array(_permission_cells(m))
	if out.size() > MAX_CELLS:
		out.resize(MAX_CELLS)
	return out


## The three acts together (o8), read from the tick's `together` and `together_seams` as 05
## reads them and tapped through the same acts (act_start, act_join, act_leave, act_stop):
##   no `together` on the tick   dim, "not built in this build" (the console's cell)
##   this phone in an act        the act's kind: on, the roster's count as small hexagons, a touch
##                               leaves; the next kind's cell, for the starter, on and a touch stops
##   an ally's offer (offered)   the offer's kind: outline, joinable, a touch joins its starter
##   no Hexy linked, a seam not ready, the room's clock, another act running: dim with the reason
##   else                        on, a touch starts it
## `handle` is the one act a touch makes ("" for none); `line` the reason or the state the chat says.
static func together_cells(m: Object) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var t: Dictionary = Connect.together(m)
	var handles: Dictionary = Connect.together_handles(m)
	var phase: String = String(t.get("phase", ""))
	var offer: Variant = t.get("offer") if phase == "offered" else null
	var linked: bool = false
	var peers: Variant = m.tick.get("peers")
	if peers is Array:
		for p in peers:
			if p is Dictionary and (p as Dictionary).get("linked") == true:
				linked = true
	var roster: Variant = t.get("roster")
	var joined: int = (roster as Array).size() if roster is Array else 0
	for i in range(TOGETHER.size()):
		var name: String = TOGETHER[i]
		var act: String = Connect.TOGETHER[i]
		var key: String = "together:" + name
		if t.is_empty():
			out.append(_cell(key, name, "dim", "%s: not built in this build." % name))
			continue
		var c: Dictionary = _cell(key, name, "dim", "", {"kind": "together", "act": act, "handle": ""})
		if String(handles.get(act, "")) == "leave":
			c.merge({"status": "on", "handle": "leave", "count": mini(joined, COUNT_MAX), "line": "%s: %s, %d joined" % [act, phase, joined]}, true)
		elif String(handles.get(act, "")) == "stop":
			c.merge({"status": "on", "handle": "stop", "line": "%s: stop" % String(t.get("kind", ""))}, true)
		elif offer is Dictionary and String((offer as Dictionary).get("act", "")) == act and String((offer as Dictionary).get("by", "")) != "":
			c.merge({"status": "off", "handle": "join", "by": String(offer["by"]), "line": "%s · %s" % [act, Connect._name_of(m, String(offer["by"]))]}, true)
		elif Connect.IN_ACT.has(phase):
			c["line"] = "%s: %s" % [String(t.get("kind", "")), phase]
		else:
			var why: String = Connect.together_reason(m, act, linked)
			if why == "":
				c.merge({"status": "on", "handle": "start", "line": act}, true)
			else:
				c["line"] = "%s: %s" % [act, why]
		out.append(c)
	return out


## A sense (the six lines' sources): its permission is its status. Unasked leads to
## Allow all, refused to Android's page, no reader is absent.
static func _sense_cell(m: Object, i: int) -> Dictionary:
	var key: String = String(m.SENSE_KEYS[i])
	var perm: String = _permission_of(m, key)
	var c: Dictionary = _cell("sense:" + key, SENSE_ITEMS[i].split(" ")[0], _permission_status(perm), "", {"kind": "sense", "sense": i, "permission": perm})
	return c


## The state of a sense's permission (actions.permissions): "" when the tick holds none.
static func _permission_of(m: Object, key: String) -> String:
	var perms: Dictionary = m._dict("permissions")
	return String(perms[key]) if perms.has(key) and perms[key] != null else ""


## granted and built in are on, unknown and asked are off (unasked), denied is dim, no reader and not held are dashed.
static func _permission_status(perm: String) -> String:
	match perm:
		"granted", "built in":
			return "on"
		"unknown", "asked":
			return "off"
		"denied":
			return "dim"
	return "dashed"


static func _permission_cells(m: Object) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for p in PERMISSIONS:
		var perm: String = _permission_of(m, String(p["sense"]))
		out.append(_cell("permission:" + String(p["sense"]), String(p["name"]), _permission_status(perm), "",
			{"kind": "permission", "sense": String(p["sense"]), "permission": perm}))
	# The state of Allow all (the card on 01): due until every declared permission is on record.
	var due: Variant = m._dict("allow_all").get("due")
	var c: Dictionary = _cell("allow", "Allow all", "dashed", "", {"kind": "allow"})
	if due is bool:
		c["status"] = "off" if bool(due) else "on"
		c["line"] = "Allow all: " + ("not asked yet" if bool(due) else "asked")
	out.append(c)
	return out


## An installed add-on: on when it reads, outline when switched off, dashed when its loader refused
## it, it has no sensor, or the tick does not say whether it reads. No id, no cell.
static func _addon_cell(a: Dictionary) -> Dictionary:
	var id: Variant = _text(a.get("id"))
	if id == null:
		return {}
	var on: Variant = a.get("on")
	var missing: Variant = a.get("missing")
	var why: String = String(a["why"]) if a.get("why") is String else ""
	var status: String = "dashed"
	if on is bool:
		if bool(on):
			status = "on"
		elif missing is Array and (missing as Array).is_empty() and not why.contains("refused"):
			status = "off"
	var state: String = ("on" if bool(on) else "off") if on is bool else "not held"
	return _cell("addon:" + String(id), String(id).trim_prefix("hexy_"), status, "%s: %s%s" % [String(id), state, (" · " + why) if why != "" else ""])


## Mesh: on when it runs; unasked is a handle to Allow all; no state on the tick is dashed.
static func _mesh_cell(m: Object) -> Dictionary:
	var mesh: Dictionary = m._dict("mesh")
	var state: Variant = _text(mesh.get("state"))
	if state == null:
		return _cell("mesh", "Link", "dashed", "mesh: the phone does not know yet")
	var why: String = String(mesh["why"]) if mesh.get("why") is String else ""
	var line: String = "mesh: %s%s" % [String(state), (" · " + why) if why != "" else ""]
	return _cell("mesh", "Link", "on" if state == "on" else ("off" if state in ["waiting", "absent"] else "dashed"), line,
		{"kind": "mesh", "allow": mesh.get("allow") == true and state in ["waiting", "absent", "on"]})


## A Hexy near: on when linked, outline when only heard, dashed when the tick does not say
## whether it is linked or how many hops away it is. No id, no cell; no name, its id is its label.
static func _peer_cell(p: Dictionary, match_row: Variant = null) -> Dictionary:
	var id: Variant = _text(p.get("id"))
	if id == null:
		return {}
	var label: String = String(_text(p.get("name"))) if _text(p.get("name")) != null else String(id)
	var hops: Variant = _count(p.get("hops"))
	if hops != null and int(hops) < 1:
		hops = null
	var linked: Variant = p.get("linked")
	if not (linked is bool) or hops == null:
		return _cell("peer:" + String(id), label, "dashed", "%s: %s" % [label, "hops not held" if hops == null else "link not held"])
	var cell: Dictionary = _cell("peer:" + String(id), label, "on" if bool(linked) else "off", "%s: %s, %d hop%s" % [label, "linked" if bool(linked) else "near", int(hops), "" if int(hops) == 1 else "s"])
	var result: Variant = match_row.get("result") if match_row is Dictionary else null
	if linked == true and result is Dictionary:
		var figure: Variant = _count(result.get("sun_figure_distance"))
		var ln: Variant = _count(result.get("sun_line_distance"))
		if figure != null and ln != null and figure <= 6 and ln <= 5:
			cell["counts"] = [figure, ln]
			cell["line"] += "; Sun figure distance: %d; Sun line distance: %d" % [figure, ln]
	return cell


## Qwen, the voice: loaded or not (the tick's voice_available); not held is dashed.
static func _qwen_cell(m: Object) -> Dictionary:
	# (ch1) The ring's own load state wins when the tick carries it: on only
	# when loaded, else off with the state and its reason.
	var chat: Variant = m.tick.get("chat")
	if chat is Dictionary and (chat as Dictionary).get("model") is Dictionary:
		var md: Dictionary = (chat as Dictionary)["model"]
		var st: String = String(md.get("state", ""))
		if st == "loaded":
			return _cell("qwen", "Qwen", "on", "Qwen: loaded %s" % str(md.get("tier")))
		if st != "":
			return _cell("qwen", "Qwen", "off", "Qwen: %s — %s" % [st, str(md.get("why")) if md.get("why") != null else "—"])
	if not (m.tick.get("voice_available") is bool):
		return _cell("qwen", "Qwen", "dashed", "Qwen: the phone does not know yet")
	var ok: bool = bool(m.tick["voice_available"])
	var why: Variant = m.tick.get("voice_why")
	return _cell("qwen", "Qwen", "on" if ok else "off", "Qwen: " + ("loaded" if ok else "unavailable" + ((" — " + String(why)) if why != null and String(why) != "" else "")))


## A model pack (the word pack, the finder): present is solid; absent is a handle that
## starts the download (the act download); while it downloads its level is bytes got of
## total (none while either is not held); failed is dim and a touch tries again. The pack's
## state is the tick's packs.
static func _pack_cell(m: Object, pack: String, label: String) -> Dictionary:
	var packs: Dictionary = m._dict("packs")
	var held: String = String(packs[pack]) if packs.get(pack) is String else ""
	var d: Dictionary = m._dict("download")
	var mine: bool = d.get("pack") is String and String(d["pack"]) == pack
	var state: String = String(d["state"]) if mine and d.get("state") is String else ""
	# start: a touch starts the download (the act download says its own answer).
	var c: Dictionary = _cell("pack:" + pack, label, "off", "", {"kind": "pack", "pack": pack, "start": false})
	if held == "present":
		c["status"] = "on"
		c["line"] = "%s pack: present" % pack
		return c
	if mine and state in ["downloading", "verifying"]:
		var got: Variant = _count(d.get("got"))
		var total: Variant = _count(d.get("total"))
		if got != null and total != null and int(total) > 0:
			c["level"] = clampf(float(got) / float(total), 0.0, 1.0)
		c["line"] = "%s: %s%s" % [pack, state, (" %d%%" % int(round(float(c["level"]) * 100.0))) if float(c["level"]) >= 0.0 else ""]
		return c
	if mine and state == "failed":
		c["status"] = "dim"
		c["start"] = true
		return c
	if held == "" and not mine:
		c["status"] = "dashed"
		return c
	c["start"] = true
	return c


## Memory: the records, the receipts, export and clear, then what the wallet holds. Each
## count is the tick's; a count the tick does not hold is a dashed cell, not a zero.
static func _memory_cells(m: Object) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var recs: Variant = m.tick.get("records")
	if recs is Array:
		var n: int = (recs as Array).size()
		out.append(_cell("records", "Records", "on" if n > 0 else "off", "Records: %d" % n, {"count": mini(n, COUNT_MAX)}))
	else:
		out.append(_cell("records", "Records", "dashed", "Records: not held yet"))
	var rc: Variant = _count(m.tick.get("receipts_count"))
	if rc != null:
		out.append(_cell("receipts", "Receipts", "on" if int(rc) > 0 else "off", "Receipts: %d" % int(rc), {"count": mini(int(rc), COUNT_MAX)}))
	else:
		out.append(_cell("receipts", "Receipts", "dashed", "Receipts: not counted yet"))
	# Export and clear need the records: dashed while they are not held, dim while there are none.
	var act_status: String = "dashed" if not (recs is Array) else ("on" if not (recs as Array).is_empty() else "dim")
	out.append(_cell("act:export", "Export", act_status, "", {"kind": "act", "item": {"do": "export"}}))
	out.append(_cell("act:clear", "Clear", act_status, "", {"kind": "act", "item": {"do": "clear"}}))
	var w: Variant = m.tick.get("wallet")
	var wd: Dictionary = w if w is Dictionary else {}
	var holds: Dictionary = wd["holds"] if wd.get("holds") is Dictionary else {}
	var counted: Array = [["coins", "Coins", _count(wd.get("balance")), "Coins: %d"], ["skills", "Skills", _count(holds.get("skills")), "Skills held: %d"],
		["hours", "Hours", _count(holds.get("history_hours")), "Hours of history: %d"]]
	for k in counted:
		if k[2] == null:
			out.append(_cell(String(k[0]), String(k[1]), "dashed", "%s: not held" % String(k[1])))
		else:
			out.append(_cell(String(k[0]), String(k[1]), "on" if int(k[2]) > 0 else "off", String(k[3]) % int(k[2]), {"count": mini(int(k[2]), COUNT_MAX)}))
	return out


## Brain: the tier, the pack on the device, then the six needs with their levels.
static func _brain_cells(m: Object) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var tier: Variant = _text(m.tick.get("tier"))
	if tier == null:
		out.append(_cell("tier", "Tier", "dashed", "tier: no brain yet"))
	else:
		out.append(_cell("tier", "Tier", "on" if String(tier) == "real" else "off", "tier: " + String(tier)))
	var packs: Dictionary = m._dict("packs")
	var pb: Variant = _text(packs.get("brain"))
	if pb == null:
		out.append(_cell("pack:brain", "Pack", "dashed", ""))
	else:
		out.append(_cell("pack:brain", "Pack", "on" if String(pb) == "present" else "off", "brain pack: " + String(pb), {"kind": "pack", "pack": "brain", "start": String(pb) != "present"}))
	var lv: Array = m._list("levels")
	if lv.size() != 6:
		lv = m._list("needs")
	for i in range(6):
		var v: Variant = _num(lv[i]) if lv.size() == 6 else null
		var need: String = String(m.STRUTS[i]["need"])
		if v != null:
			out.append(_cell("need:%d" % i, CHEMISTRY[i], "off", "%s: %.2f" % [need, float(v)], {"level": clampf(float(v), 0.0, 1.0)}))
		else:
			out.append(_cell("need:%d" % i, CHEMISTRY[i], "dashed", "%s: absent" % need))
	return out


## A figure and its line as the tick gives them {king_wen 1..64, line 1..6}: [king_wen, line], or
## null when either is not held.
static func _figure_of(d: Variant) -> Variant:
	if not (d is Dictionary):
		return null
	var kw: Variant = _count((d as Dictionary).get("king_wen"))
	var ln: Variant = _count((d as Dictionary).get("line"))
	if kw == null or ln == null or int(kw) < 1 or int(kw) > 64 or int(ln) < 1 or int(ln) > 6:
		return null
	return [int(kw), int(ln)]


## The birth moment (the tick's birth): held when it gives its figure and line (solid, it says
## them, and the design's when that is held too); else dashed, and a touch asks for it in the
## chat (the entry is taken by entry()).
static func _birth_cell(m: Object) -> Dictionary:
	var b: Variant = m.tick.get("birth")
	var fig: Variant = _figure_of(b)
	if fig != null:
		var line: String = "Birth: figure %d, line %d" % [int(fig[0]), int(fig[1])]
		var dfig: Variant = _figure_of((b as Dictionary).get("design"))
		if dfig != null:
			line += " · design figure %d, line %d" % [int(dfig[0]), int(dfig[1])]
		return _cell("birth", "Birth", "on", line, {"kind": "birth", "held": true})
	return _cell("birth", "Birth", "dashed", "Type the birth date, time and UTC offset in the chat.", {"kind": "birth", "held": false})


# --- the birth entry, asked in the chat -----------------------------------------------------

## The date, the time and the UTC offset in a text ("YYYY-MM-DD HH:MM -03:00"), as the
## act birth_set takes them {date, hour, place}; {} when one of the three is missing.
static func parse_birth(text: String) -> Dictionary:
	var re_date: RegEx = RegEx.new()
	re_date.compile("^\\d{4}-\\d{1,2}-\\d{1,2}$")
	var re_time: RegEx = RegEx.new()
	re_time.compile("^\\d{1,2}:\\d{2}$")
	var date: String = ""
	var hour: String = ""
	var rest: PackedStringArray = PackedStringArray()
	for tok in text.replace(",", " ").split(" ", false):
		if date == "" and re_date.search(tok) != null:
			date = tok
		elif hour == "" and re_time.search(tok) != null:
			hour = tok
		else:
			rest.append(tok)
	if date == "" or hour == "" or rest.is_empty():
		return {}
	return {"date": date, "hour": hour, "place": "".join(rest)}


## The chat's next text, taken as the birth entry when a touch on Birth asked for it:
## true when it was taken (a text that is not one says what is missing and waits).
static func entry(m: Object, text: String, now_ms: int) -> bool:
	if not m.has_meta(META):
		return false
	var pend: Variant = m.get_meta(META)
	if not (pend is Dictionary) or not bool((pend as Dictionary).get("birth", false)):
		return false
	var args: Dictionary = parse_birth(text)
	if args.is_empty():
		m.say("Birth: the date as YYYY-MM-DD, the time as HH:MM and the UTC offset", now_ms)
		return true
	if bool(m._do_reason("birth_set", args, now_ms)["ok"]):
		m.remove_meta(META)
		m.card_field = ""
	return true


# --- the taps ---------------------------------------------------------------------------------

## A touch on the map. `v` is the view the face drew from.
static func tap(m: Object, a: Dictionary, _v: Dictionary, now_ms: int) -> Dictionary:
	m._tapped()
	match String(a.get("do", "")):
		"view":
			var n: int = int(a.get("n", 0))
			if n >= 1 and n <= 7 and m.go(n, now_ms):
				# The 01 hexagon is the pinch's move, a view hexagon the swipe's.
				var line: String = learned(m, "pinch" if n == 1 else "swipe")
				if line != "":
					m.say(line, now_ms)
		"group":
			var g: String = String(a.get("group", ""))
			for r in RING:
				if not bool(r.get("teach", false)) and String(r["group"]) == g:
					m.out_open = g
					m.dial_who = ""
					_forget_entry(m)
					m.say(g, now_ms)
		"back":
			close_group(m)
		"cell":
			_cell_tap(m, String(a.get("key", "")), now_ms)
		"teach":
			restart_teaching(m)
			m.say(TEACH_AGAIN, now_ms)
	return {}


## The centre of an opened group: a sub-group (or the thresholds a dial opened) closes to
## Dials, a group closes to the map.
static func close_group(m: Object) -> void:
	var was: String = open_group(m)
	_forget_entry(m)
	m.dial_who = ""
	m.out_open = "Memory" if was == "Corners" else ("Dials" if SUBS.has(was) else "")


static func _forget_entry(m: Object) -> void:
	if m.has_meta(META):
		m.remove_meta(META)


## The cell `key` of the group open now, found again from the model's own readings.
static func cell_of(m: Object, key: String) -> Dictionary:
	var group: String = open_group(m)
	if group == "":
		return {}
	for c in settings_for(m, group):
		if String(c["key"]) == key:
			return c
	return {}


static func _cell_tap(m: Object, key: String, now_ms: int) -> void:
	var c: Dictionary = cell_of(m, key)
	if c.is_empty():
		return
	var status: String = String(c["status"])
	match String(c["kind"]):
		"sub":
			m.out_open = String(c["sub"])
			m.dial_who = ""
			m.say(String(c["line"]), now_ms)
		"step":
			var cfg: String = String(c["setting"])
			var nv: float = step_value(float(c["value"]), float(c["min"]), float(c["max"]), float(c["step"]))
			var arg: Variant = int(round(nv)) if String(c["type"]) == "int" else nv
			if set_setting(m, cfg, arg, now_ms):
				m.say("%s: %s" % [String(c["label"]), _shown(setting(m, cfg))], now_ms)
		"toggle":
			var cfg2: String = String(c["setting"])
			if set_setting(m, cfg2, not bool(c["value"]), now_ms):
				m.say("%s: %s" % [String(c["label"]), "on" if setting(m, cfg2) == true else "off"], now_ms)
		"choice":
			var cfg3: String = String(c["setting"])
			var opts: Array = c["choices"]
			var next: Variant = opts[(opts.find(c["value"]) + 1) % opts.size()]
			if set_setting(m, cfg3, next, now_ms):
				m.say("%s: %s" % [String(c["label"]), _shown(setting(m, cfg3))], now_ms)
		"act":
			if status != "dashed":
				out_act(m, c["item"] as Dictionary, now_ms)
		"together":
			match String(c["handle"]):
				"start":
					m._do("act_start", {"kind": String(c["act"])}, "", now_ms)
				"join":
					m._do("act_join", {"by": String(c["by"])}, "", now_ms)
				"leave":
					m._do("act_leave", {}, "", now_ms)
				"stop":
					m._do("act_stop", {}, "", now_ms)
				_:
					m.say(String(c["line"]), now_ms)
		"sense":
			_sense_tap(m, c, now_ms)
		"permission":
			_permission_tap(m, c, now_ms)
		"allow":
			if status == "off":
				m._do_reason("allow_all", {}, now_ms)
			elif String(c["line"]) != "":
				m.say(String(c["line"]), now_ms)
		"mesh":
			if bool(c.get("allow", false)):
				m._do_reason("allow_all", {}, now_ms)
			elif String(c["line"]) != "":
				m.say(String(c["line"]), now_ms)
		"pack":
			if bool(c["start"]):
				out_act(m, {"do": "download", "pack": String(c["pack"])}, now_ms)
			elif String(c["line"]) != "":
				m.say(String(c["line"]), now_ms)
		"birth":
			if not bool(c["held"]):
				m.override = {}
				m.set_meta(META, {"birth": true, "id": _request_id(m)})
			m.card_field = ""
			m.say(String(c["line"]), now_ms)
		_:
			# A reading: its line (a dashed one says why only when it has a why).
			if String(c["line"]) != "":
				m.say(String(c["line"]), now_ms)


## A sense: unasked leads to Allow all (the one requester), refused to Android's page,
## the rest say the tile's own line (02's tap line).
static func _sense_tap(m: Object, c: Dictionary, now_ms: int) -> void:
	var key: String = String(m.SENSE_KEYS[int(c["sense"])])
	match String(c["permission"]):
		"":
			return  # the tick holds no permission for it: dashed, it does nothing
		"unknown":
			m._do_reason("allow_all", {}, now_ms)
		"denied":
			out_act(m, {"do": "open_settings", "sense": key}, now_ms)
		_:
			m.say(m.tile_line(int(c["sense"])), now_ms)


## A permission cell (out.ts kind 'permission'): refused says where to grant it and opens
## Android's page for the app; unasked asks nothing itself but leads to Allow all.
static func _permission_tap(m: Object, c: Dictionary, now_ms: int) -> void:
	var name: String = String(c["label"])
	match String(c["permission"]):
		"":
			return  # the tick holds no permission for it: dashed, it does nothing
		"unknown":
			m._do_reason("allow_all", {}, now_ms)
		"denied":
			m.act("open_settings")
			m.say(REFUSED % name, now_ms)
		"asked":
			m.say("%s: Android's dialog is open" % name, now_ms)
		"granted", "built in":
			m.say("%s: %s" % [name, String(c["permission"])], now_ms)
		_:
			m.say("%s: no reader on this phone" % name, now_ms)


## A value as the chat says it: whole numbers without a point, the rest to four places.
static func _shown(v: Variant) -> String:
	if v == null:
		return "—"
	if v is float:
		return str(snappedf(float(v), 0.0001))
	return str(v)


## Counts and ratios retain zero; an absent value has no numeric reading.
static func _reading_number(key: String, label: String, value: Variant, measure: String, ratio: bool = false) -> Dictionary:
	var n: Variant = _num(value) if ratio else _count(value)
	if n == null or (ratio and (float(n) < 0.0 or float(n) > 1.0)):
		return _cell(key, label, "dashed", measure + ": not held")
	return _cell(key, label, "on", "%s: %s" % [measure, _shown(n)], {"number": n})


## The gate states and their evidence have distinct tick keys. Never infer a value from a pass.
static func _growth_cells(m: Object) -> Array[Dictionary]:
	var growth: Dictionary = m._dict("growth")
	var out: Array[Dictionary] = []
	var phase: Variant = _count(growth.get("phase"))
	out.append(_reading_number("growth:phase", "Phase", phase if phase != null and phase >= 1 and phase <= 5 else null, "Growth phase"))
	out.append(_reading_number("growth:cells", "Cells", growth.get("cells"), "Creature cells"))
	var gates: Dictionary = growth.get("gates", {}) if growth.get("gates") is Dictionary else {}
	var skills: Variant = null
	if m.tick.get("skills") is Array and not bool(m.tick.get("mock", false)):
		skills = 0
		for row: Variant in m.tick.skills:
			if row is Dictionary and not bool(row.get("mock", false)) and _count(row.get("steps")) != null and int(row.steps) > 0:
				skills += 1
	for row: Array in [["skills", "Skills", "Saved skills", skills], ["tendency_days", "Days", "Observed tendency days", m.tick.get("tendency_days")],
		["reply_rate", "Reply", "Accepted cards per offered card", m.tick.get("reply_rate")],
		["surprise_falling_weeks", "Weeks", "Consecutive falling surprise weeks", m.tick.get("surprise_falling_weeks")]]:
		var status: String = {"passed": "on", "not passed": "off"}.get(gates.get(row[0]), "dashed")
		var value: Variant = _num(row[3])
		out.append(_cell("growth:" + row[0], row[1], status, "%s: %s; %s" % [row[2], _shown(value) if value != null else "not held", str(gates.get(row[0], "absent"))]))
	return out


static func _habit_cells(m: Object) -> Array[Dictionary]:
	var habits: Dictionary = m._dict("habits")
	var lines: Dictionary = habits.get("lines", {}) if habits.get("lines") is Dictionary else {}
	var out: Array[Dictionary] = []
	for i in range(1, 7):
		var row: Variant = lines.get(i, lines.get(str(i)))
		var held: Variant = row.get("habit") if row is Dictionary else null
		var status: String = ("on" if held else "off") if held is bool else "dashed"
		out.append(_cell("habit:%d" % i, "L%d" % i, status, "Line %d habit: %s" % [i, ("standing" if held else "not standing") if held is bool else "not held"]))
	out.append(_reading_number("habits:count", "Habits", habits.get("count"), "Standing habits"))
	return out


## Journey order, using one identifying word of each name in journey.gd.
static func _corner_cells(m: Object) -> Array[Dictionary]:
	var words: Array[String] = ["Ordinary", "Call", "Refusal", "Mentor", "Threshold", "Trials", "Ordeal", "Reward", "Road", "Return", "Approach", "Resurrection"]
	var kept: Variant = m.tick.get("corners")
	var out: Array[Dictionary] = []
	for i in range(12):
		var status: String = ("on" if kept.has(i + 1) else "off") if kept is Array else "dashed"
		out.append(_cell("corner:%d" % (i + 1), words[i], status, "%s: %s" % [words[i], "kept" if status == "on" else ("not kept" if status == "off" else "not held")]))
	return out


## The birth prompt is a field-bearing drop; its identity survives edits and refusals.
static func card(m: Object) -> Dictionary:
	if m.has_meta(META) and m.get_meta(META).get("birth", false):
		return {"visible": true, "kind": "name", "subject": ["birth", m.get_meta(META).get("id")],
			"text": "Birth: YYYY-MM-DD HH:MM UTC offset", "accept": "Save", "dismiss": "Cancel", "field": true}
	return {}


static func _request_id(m: Object) -> int:
	var id: int = int(m.get_meta("out_request_id", 0)) + 1
	m.set_meta("out_request_id", id)
	return id


# --- the calls that stay (the screen model's delegates) -----------------------------------------

## A fold tapped: open it (others close) or close it.
static func tap_fold(m: Object, g: String) -> void:
	m._tapped()
	m.out_open = "" if m.out_open == g else g


## The Dials sub-fold inside Screen.
static func tap_subfold(m: Object, now_ms: int) -> void:
	m._tapped()
	if m.dial_who == "":
		m.say("tap the human or hexy dial for its thresholds", now_ms)
	else:
		m.dial_who = ""


## A settings control changed: through setting_set; shown only if accepted.
static func set_setting(m: Object, key: String, value: Variant, now_ms: int) -> bool:
	m._tapped()
	var r: Dictionary = m._do_reason("setting_set", {"key": key, "value": value}, now_ms)
	if bool(r["ok"]):
		m.settings[key] = value
	return bool(r["ok"])


## 08 buttons (extras .config-act / data-do).
static func out_act(m: Object, item: Dictionary, now_ms: int) -> void:
	m._tapped()
	match String(item.get("do", "")):
		"download":
			m._do("download", {"pack": String(item.get("pack", ""))}, "downloading the %s pack" % String(item.get("pack", "")), now_ms)
		"allow":
			m._do_reason("allow_all", {}, now_ms)
		"open_settings":
			m.act("open_settings")
			m.say("%s: %s" % [String(item.get("sense", "")), m.DENIED] if String(item.get("sense", "")) != "" else m.DENIED, now_ms)
		"export", "clear":
			var what: String = String(item["do"])
			if m._list("records").is_empty():
				m.say("nothing to %s — no records" % what, now_ms)
			else:
				_forget_entry(m)
				m.override = {"text": "%s all records?" % what.capitalize(), "accept": "Yes", "dismiss": "No",
					"yes_act": what, "no_line": "%s cancelled" % what, "subject": _request_id(m)}
		"back":
			var r: Dictionary = m.act("leave")
			var prev: int = m.came_from
			m.exit_config(now_ms)
			if prev >= 1 and prev != 8:
				m.go(prev, now_ms)
			m.say(String(r["reason"]), now_ms)
		"close":
			var r2: Dictionary = m.act("leave")
			m.exit_config(now_ms)
			m.say(String(r2["reason"]), now_ms)


## The ✕ of the old settings panel (the map has none; kept for the callers that close 08).
static func close_config(m: Object, now_ms: int) -> void:
	m._tapped()
	m.exit_config(now_ms)
