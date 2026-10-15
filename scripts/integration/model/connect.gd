extends RefCounted
const Spine = preload("res://scripts/logic/floor/spine.gd")
const Comb = preload("res://scripts/integration/model/comb.gd")
## (cl2) The meeting holds while that Hexy stays near: its mark is on the radar only while
## the mesh heard it within its own beacon window (Presence.NEAR_MS, band here / near); no
## timer of its own (the 20 s MEETING_MS ended it by itself with the Fold beside the A22).
## A touch on it closes it until the Hexy leaves the window and comes back.
const MEETING_MS: int = 20000  # kept for the closed mark (-MEETING_MS); no longer a timer
## (cl2) The retired radar, carried whole: its geometry places the rings and the blips.
## (fx1) loaded where it is first used, not with this script: it is off the first frame's path
const OrigRadar_PATH: String = "res://scripts/integration/radar/fly_calcium_radar_original.gd"
## 05 CONNECT, the radar of the Hexys near: the view (the hop circles, the
## eight wedges, the marks, the links, the room, the shell of one touched
## Hexy), the taps and the person card. Static: every function takes the host
## model `m`. The one thing it keeps is the Hexy touched and the act waiting
## for its second touch, in a dictionary on the host (`m.set_meta(META)`), so
## the host file needs no new variable.
##
## What it reads from the tick (scripts/integration/actions.gd wire_tick):
##   peers      Array of {id, name, band, wedge int|null, hops 1..3, direct, linked, via, skills}
##              or null while the mesh is not on
##   radar      the brain's eight wedge levels (0..1) or null
##   heading    degrees clockwise from north, or null
##   nodes / links   the mesh's Hexys and the pairs that claim each other
##   gathering  {gathered, who, ...} or null
##   wallet     {balance, ...} or null          exchange   {peer, name, step, done, reason, ...} or null
##   together   (ws) null while the acts together are not built, else {phase, kind, by, count, go,
##              roster, offer, results, why} (scripts/integration/together.gd tick)
##   together_seams  {song: {ready, why}, shot: {ready, why}}   room_time  {ready, instant_ms} or null
## A value the tick does not hold stays null here and is drawn absent.

const WedgeTrigram = preload("res://scripts/logic/q6/wedge_trigram.gd")
const ActSession = preload("res://scripts/logic/mesh/act_session.gd")

const RADAR_WEDGES: int = 8
const RADAR_FRAME: String = "heading-up"
const LineGuardScript = preload("res://scripts/logic/voice/line_guard.gd")
const KingWenName = preload("res://scripts/logic/q6/king_wen.gd")
const NO_PEERS: String = "no Hexy near"
## The three hop circles of the drawing (svg units on a 200 unit disc): 19 + 19 h.
const RADAR_RINGS: Array[Dictionary] = [{"k": "hop1", "v": 38.0}, {"k": "hop2", "v": 57.0}, {"k": "hop3", "v": 76.0}]
const HOP_LIMIT: int = 3
## How lately a Hexy was heard: its mark's light. A Hexy that left is not in the list at all.
const LIGHT: Dictionary = {"here": 1.0, "near": 0.55, "away": 0.22}
## Two or more marks on one wedge and hop spread along the circle: `FAN_MAX` degrees apart, never more than `FAN_SPAN` in all.
const FAN_MAX: float = 16.0
const FAN_SPAN: float = 40.0
## The six acts of the drawing, in the order of the honeycomb cells around the centre.
const ACTS: PackedStringArray = ["learn", Spine.DOOR_KEYS[2], Spine.DOOR_KEYS[1], Spine.DOOR_KEYS[3], Spine.DOOR_KEYS[4], Spine.DOOR_KEYS[5]]
const META: String = "face_l3_05"
## The three acts together, in the shell's order; a running act's leave sits on its kind's cell and
## the starter's stop on the next one.
const TOGETHER: PackedStringArray = Spine.TOGETHER
const NOT_BUILT: String = "this together add-on is not built"
## The phases in which this phone is in an act (joined, not left, not over).
const IN_ACT: PackedStringArray = ["counting", "running", "no_clock"]

## The tap ids this face answers (the model sends each id to the one file that
## lists it). "ring" is not listed: with a "ring" key it is routed here (the
## hop circles are no handle any more); without one it is 03's (face_of_tap).
## "allow" (the permission hexagon) is the model's own shared id.
const TAPS: PackedStringArray = ["heading", "me", "peer", "peer_act", "peer_close", "meet_door"]
## The card kinds whose accept / dismiss this face answers.
const CARDS: PackedStringArray = ["person"]


# --- pure readings -----------------------------------------------------------------------

static func hop_radius(h: int) -> float:
	return 19.0 + 19.0 * float(h)


## 1 here, .55 near, .22 away, 0 for anything else (a Hexy that is gone is not drawn).
static func band_light(band: Variant) -> float:
	return float(LIGHT.get(String(band), 0.0)) if band is String else 0.0


## The wedge (0..7) a Hexy sent, or -1 when it sent none (null, -1, out of range, not a whole number).
static func wedge_of(v: Variant) -> int:
	if v is int and int(v) >= 0 and int(v) < RADAR_WEDGES:
		return int(v)
	if v is float and is_finite(float(v)) and float(v) == floorf(float(v)) and float(v) >= 0.0 and float(v) < float(RADAR_WEDGES):
		return int(v)
	return -1


## The marks of the Hexys near, in source order: hops 1 to 3 and a band that is lit. {id, name, wedge
## (-1 = none sent: the mark is hollow), hops, direct, via, band, light, angle (degrees clockwise from
## the top: the wedge's centre plus its fan offset), hollow, skills}. Marks of one hop and one wedge
## (or of one hop with no wedge) fan out by source order, never by name; a Hexy with no wedge takes a
## place on the circle that claims no direction (the boundaries between wedges).
static func marks(peers: Variant) -> Array[Dictionary]:
	var shown: Array[Dictionary] = []
	if not (peers is Array):
		return shown
	for p in peers:
		if not (p is Dictionary):
			continue
		var pd: Dictionary = p
		var hops: Variant = pd.get("hops")
		var light: float = band_light(pd.get("band"))
		if not (hops is int) or int(hops) < 1 or int(hops) > HOP_LIMIT or light <= 0.0 or String(pd.get("id", "")) == "":
			continue
		var skills: Array = []
		if pd.get("skills") is Array:
			skills = (pd["skills"] as Array).duplicate()
		var wedge: int = wedge_of(pd.get("wedge"))
		shown.append({"id": String(pd["id"]), "name": String(pd.get("name", "")), "wedge": wedge, "hops": int(hops),
			"direct": pd.get("direct") == true, "linked": pd.get("linked") == true, "via": String(pd.get("via", "")),
			"band": String(pd.get("band")), "light": light, "angle": 0.0, "hollow": wedge < 0, "skills": skills,
			"bearing": pd.get("bearing") if (pd.get("bearing") is float or pd.get("bearing") is int) else null})
	var total: Dictionary = {}
	for mk in shown:
		var key: String = "%d:%d" % [mk["hops"], mk["wedge"]]
		total[key] = int(total.get(key, 0)) + 1
	var seen: Dictionary = {}
	for mk in shown:
		var key: String = "%d:%d" % [mk["hops"], mk["wedge"]]
		var n: int = int(total[key])
		var i: int = int(seen.get(key, 0))
		seen[key] = i + 1
		if int(mk["wedge"]) >= 0:
			mk["angle"] = fposmod(float(mk["wedge"]) * 45.0 + (float(i) - float(n - 1) / 2.0) * minf(FAN_MAX, FAN_SPAN / float(n)), 360.0)
		else:
			mk["angle"] = fposmod(22.5 + float(i) * 360.0 / float(n), 360.0)
	return shown


## The eight sector levels the brain gives (0..1), or null: no source, no fill. A level that is not a finite number is null.
static func sectors(v: Variant) -> Variant:
	if not (v is Array) or (v as Array).size() != RADAR_WEDGES:
		return null
	var out: Array = []
	for x in v:
		out.append(clampf(float(x), 0.0, 1.0) if (x is float or x is int) and is_finite(float(x)) else null)
	return out


## The lit wedges of a heading (room.ts bump, scaled so the heading's wedge reads 1): the eight values
## (0.5 + 0.5 cos(wedge - heading)) cubed. Null with no heading.
static func bump(heading: Variant) -> Variant:
	if not (heading is float or heading is int) or not is_finite(float(heading)):
		return null
	var h: float = fposmod(float(heading), 360.0)
	var raw: Array = []
	var peak: float = 0.0
	for k in range(RADAR_WEDGES):
		var v: float = pow(maxf(0.0, 0.5 + 0.5 * cos(deg_to_rad(45.0 * float(k) - h))), 3.0)
		raw.append(v)
		peak = maxf(peak, v)
	return raw.map(func(v: float) -> float: return v / peak)


## The wedge a heading falls in (the brain's own rounding), or -1 with none.
static func heading_wedge(heading: Variant) -> int:
	if not (heading is float or heading is int) or not is_finite(float(heading)):
		return -1
	return WedgeTrigram.wedge_of_heading(deg_to_rad(float(heading)))


## The pairs [a, b] of drawn marks that claim each other. An edge to my own id, or to a Hexy that is not
## drawn, or twice, is dropped.
static func mutual_links(links: Variant, shown: Array[Dictionary], me: String) -> Array:
	var ids: Dictionary = {}
	for mk in shown:
		ids[String(mk["id"])] = true
	var out: Array = []
	var seen: Dictionary = {}
	if not (links is Array):
		return out
	for e in links:
		if not (e is Array) or (e as Array).size() != 2:
			continue
		var a: String = String(e[0])
		var b: String = String(e[1])
		if a == b or a == me or b == me or not ids.has(a) or not ids.has(b):
			continue
		var pair: Array = [a, b]
		pair.sort()
		if seen.has("%s|%s" % pair):
			continue
		seen["%s|%s" % pair] = true
		out.append(pair)
	return out


## My own id: the node of the tick that says it is me ("" when the mesh holds none).
static func my_id(m: Object) -> String:
	for n in m._list("nodes"):
		if n is Dictionary and (n as Dictionary).get("me") == true:
			return String((n as Dictionary).get("id", ""))
	return ""


## The coins I hold (an int), or null when the wallet is not readable.
static func balance(m: Object) -> Variant:
	var w: Variant = m.tick.get("wallet")
	if w is Dictionary and (w as Dictionary).get("balance") is int:
		return int((w as Dictionary)["balance"])
	return null


## The exchange of the tick: {} before any request.
static func exchange(m: Object) -> Dictionary:
	var x: Variant = m.tick.get("exchange")
	return (x as Dictionary) if x is Dictionary else {}


static func peer_row(m: Object, id: String) -> Dictionary:
	for p in m._list("peers"):
		if p is Dictionary and String((p as Dictionary).get("id", "")) == id:
			return p
	return {}


## The first skill the Hexy holds that I do not (by name), "" when none.
static func wanted_skill(m: Object, p: Dictionary) -> String:
	var mine: Dictionary = {}
	for r in m._list("records"):
		if r is Dictionary:
			mine[String((r as Dictionary).get("name", ""))] = true
	if p.get("skills") is Array:
		for s in p["skills"]:
			if String(s) != "" and not mine.has(String(s)):
				return String(s)
	return ""


## The six acts a touched Hexy offers, each lit only when the app can do it now: {act, lit, reason, skill,
## confirming}. Learn is the one real act (one coin, a skill the Hexy holds and I do not, a Hexy linked
## directly); a request waits for its confirmation, which is the second touch. The reasons are the
## drawing's words where it has them.
static func acts_of(m: Object, p: Dictionary) -> Array[Dictionary]:
	var id: String = String(p.get("id", ""))
	var direct: bool = p.get("direct") == true
	var linked: bool = p.get("linked") == true
	var coin: Variant = balance(m)
	var has_coin: bool = coin is int and int(coin) > 0
	var ex: Dictionary = exchange(m)
	var running: bool = not ex.is_empty() and ex.get("done") != true
	var confirming: bool = running and String(ex.get("peer", "")) == id and String(ex.get("step", "")) == "confirm"
	var want: String = String(ex.get("name", "")) if confirming else wanted_skill(m, p)
	var out: Array[Dictionary] = []
	var handles: Dictionary = together_handles(m)
	for act in ACTS:
		var why: String = ""
		if handles.has(act):
			out.append({"act": act, "lit": true, "reason": "", "skill": "", "confirming": false, "handle": String(handles[act])})
			continue
		if not direct:
			why = "not linked directly"
		elif act == "learn":
			if confirming:
				why = ""
			elif not linked:
				why = "not linked yet"
			elif want == "":
				why = "nothing to learn"
			elif not has_coin:
				why = "no coin"
			elif running:
				why = "an exchange is running"
		elif act == "pay":
			why = "no coin" if not has_coin else "a coin pays only for a skill"
		elif act == "match":
			if not linked:
				why = "not linked yet"
			elif m.tick.get("birth") == null:
				why = "no birth figure of your own"
		else:
			why = together_reason(m, act, linked)
		out.append({"act": act, "lit": why == "", "reason": why, "skill": want if act == "learn" else "", "confirming": act == "learn" and confirming,
			"handle": "start" if TOGETHER.has(act) and why == "" else ""})
	return out


## The tick's acts together, {} while they are not built.
static func together(m: Object) -> Dictionary:
	var t: Variant = m.tick.get("together")
	return (t as Dictionary) if t is Dictionary else {}


## While this phone is in an act: {kind: "leave"} and, for the starter, {next kind: "stop"}; else {}.
static func together_handles(m: Object) -> Dictionary:
	var t: Dictionary = together(m)
	if t.is_empty() or not IN_ACT.has(String(t.get("phase", ""))) or not TOGETHER.has(String(t.get("kind", ""))):
		return {}
	var kind: String = String(t["kind"])
	var out: Dictionary = {kind: "leave"}
	if String(t.get("by", "")) != "" and String(t.get("by", "")) == my_id(m):
		out[TOGETHER[(TOGETHER.find(kind) + 1) % TOGETHER.size()]] = "stop"
	return out


## Why a start of `act` with a touched Hexy cannot be made now ("" when it can): not built, the seam of
## a song or a shot, not linked, the room's clock (the session's own reason).
static func together_reason(m: Object, act: String, linked: bool) -> String:
	if together(m).is_empty():
		return NOT_BUILT
	if act != ActSession.KIND_RHYTHM:
		var seam: Variant = m._dict("together_seams").get(act)
		if not (seam is Dictionary) or (seam as Dictionary).get("ready") != true:
			return String((seam as Dictionary).get("why", NOT_BUILT)) if seam is Dictionary else NOT_BUILT
	if not linked:
		return "not linked yet"
	var rt: Variant = m.tick.get("room_time")
	if not (rt is Dictionary) or (rt as Dictionary).get("ready") != true:
		return ActSession.REASON_CLOCK
	return ""


## The ids of the drawn Hexys in the current act's roster (a reading on their marks).
static func joined(m: Object, shown: Array[Dictionary]) -> Array:
	var roster: Variant = together(m).get("roster")
	var out: Array = []
	if roster is Array:
		for mk in shown:
			if (roster as Array).has(String(mk["id"])):
				out.append(String(mk["id"]))
	return out


## Every tick, whatever face is shown: the countdown's numbers, the go, an act joined by itself and
## the results are said lines in the stream, each once per act.
static func tick(m: Object, now_ms: int) -> bool:
	var said_addon: bool = addon_lines(m, now_ms)
	var t: Dictionary = together(m)
	var st: Dictionary = _state(m)
	if t.is_empty():
		return said_addon
	var phase: String = String(t.get("phase", ""))
	if not IN_ACT.has(phase) and phase != "offered":
		# Between acts: the next act's countdown and join are said afresh.
		_put(m, "said_count", "")
		_put(m, "said_join", "")
	var act_id: String = "%s:%s" % [str(t.get("by")), str(t.get("kind"))]
	if t.get("count") is int and str(t.get("count")) + act_id != String(st.get("said_count", "")):
		_put(m, "said_count", str(t.get("count")) + act_id)
		if String(st.get("said_join", "")) != act_id:
			_put(m, "said_join", act_id)
			m.say("%s · %s" % [String(t.get("kind", "")), _name_of(m, String(t.get("by", "")))], now_ms)
		m.say(str(t.get("count")), now_ms)
	if bool(t.get("go", false)):
		m.say("go", now_ms)
	# The act's own lines (transfer failure, no lag, result): each id once, kept while the key holds it (the key's own cap drops old ones).
	var lines: Variant = t.get("lines")
	if lines is Array:
		var said: PackedStringArray = PackedStringArray()
		for e: String in String(st.get("said_lines", "")).split("
", false):
			if e.begins_with(act_id + "|"):
				said.append(e)  # only this act's ids are kept: the memory never grows past one act
		if phase == "offered" or lines.is_empty():
			said = PackedStringArray()  # an offer or an emptied key: a new act, said afresh
		var kept: String = "
".join(said)
		if kept != String(st.get("said_lines", "")):
			_put(m, "said_lines", kept)
		for l: Variant in lines:
			var key: String = act_id + "|" + String((l as Dictionary).get("id", "")) if l is Dictionary else ""
			if key != "" and not said.has(key):
				said.append(key)
				_put(m, "said_lines", "
".join(said))
				m.say(String((l as Dictionary).get("text", "")), now_ms)
	var results: Variant = t.get("results")
	if phase == "ended" and results is Dictionary and not (results as Dictionary).is_empty() and String(st.get("said_result", "")) != act_id + str(results):
		_put(m, "said_result", act_id + str(results))
		var parts: PackedStringArray = PackedStringArray()
		var ids: Array = (results as Dictionary).keys()
		ids.sort()
		for id in ids:
			var r: Variant = results[id]
			if r is Dictionary and (r as Dictionary).has("on_beat"):
				parts.append("%s %s %d" % [_name_of(m, String(id)), "on" if (r as Dictionary).get("on_beat") == true else "off", int((r as Dictionary).get("judged", 0))])
		if not parts.is_empty():
			m.say(" · ".join(parts), now_ms)
	return false


static func _name_of(m: Object, id: String) -> String:
	if id == my_id(m):
		return "me"
	return said_name(peer_row(m, id), id, m)


## (bg1, ix4) A Hexy near as the screen says it. The mesh mints "hexy-65d8"
## (identity.gd NAME_PREFIX + the id's head): no raw id or hash fragment is
## shown. A name the person gave stays; else "a Hexy near", or, with two or
## more near, the port's order word in the tick's peers ("the first Hexy near").
const ORDER: PackedStringArray = ["first", "second", "third", "fourth", "fifth", "sixth"]


static func said_name(p: Dictionary, id: String, m: Object = null) -> String:
	var n: String = String(p.get("name", ""))
	if n != "" and not n.begins_with("hexy-"):
		return n
	var peers: Variant = m.tick.get("peers") if m != null else null
	if peers is Array and (peers as Array).size() > 1:
		var k: int = 0
		for row: Variant in peers:
			if row is Dictionary and String((row as Dictionary).get("id", "")) == id:
				return "the %s Hexy near" % ORDER[k] if k < ORDER.size() else "a Hexy near"
			k += 1
	return "a Hexy near"


# --- the view ----------------------------------------------------------------------------

## (ad2) The add-on share's lines (tick key `addon_share`: {lines: [{n, text}]}),
## each said once, whatever face is shown: an install, a refused manifest, a
## corrupt transfer, a retry exhaustion. A line numbered below the last said
## (a new ring) starts the count again.
static func addon_lines(m: Object, now_ms: int) -> bool:
	var share: Variant = m.tick.get("addon_share")
	if not (share is Dictionary) or not ((share as Dictionary).get("lines") is Array):
		return false
	var last: int = int(_state(m).get("said_addon", 0))
	var top: int = 0
	var said: bool = false
	for l: Variant in (share as Dictionary)["lines"]:
		if l is Dictionary and ((l as Dictionary).get("n") is int):
			top = maxi(top, int(l["n"]))
	if top < last:
		last = 0
	for l: Variant in (share as Dictionary)["lines"]:
		if l is Dictionary and ((l as Dictionary).get("n") is int) and int(l["n"]) > last:
			m.say(String((l as Dictionary).get("text", "")), now_ms)
			said = true
	if top != int(_state(m).get("said_addon", 0)):
		_put(m, "said_addon", top)
	return said


static func _state(m: Object) -> Dictionary:
	var d: Variant = m.get_meta(META, {})
	return (d as Dictionary) if d is Dictionary else {}


static func _put(m: Object, key: String, value: Variant) -> void:
	var d: Dictionary = _state(m)
	d[key] = value
	m.set_meta(META, d)


## The Hexy touched, "" when none (or when it is no longer held).
static func selected(m: Object) -> String:
	var id: String = String(_state(m).get("sel", ""))
	return id if id != "" and not peer_row(m, id).is_empty() else ""


## 05 radar. Keys the older drawing read stay (kind, absent, wedges, rings, heading, peers, mesh_on,
## mesh_state, allow, mesh_why, line, button, why); the new drawing adds: dashed (the mesh holds no
## list: the hop circles are dashed), sectors, bump, heading_wedge, marks, links, room, selected, shell.
static func view(m: Object) -> Dictionary:
	var mesh: Dictionary = m._dict("mesh")
	var st: String = String(mesh.get("state", "absent"))
	var on: bool = st == "on"
	var allow: bool = not on and mesh.get("allow") == true
	var raw: Variant = m.tick.get("peers")
	var peers: Array = raw if raw is Array else []
	var shown: Array[Dictionary] = marks(peers)
	var me: String = my_id(m)
	var heading: Variant = m.tick.get("heading")
	var room: Variant = null
	var g: Variant = m.tick.get("gathering")
	if g is Dictionary:
		var who: Array = []
		var drawn: Dictionary = {}
		for mk in shown:
			drawn[String(mk["id"])] = true
		if (g as Dictionary).get("who") is Array:
			for w in (g as Dictionary)["who"]:
				if drawn.has(String(w)):
					who.append(String(w))
		room = {"gathered": (g as Dictionary).get("gathered") == true, "who": who}
	var sel: String = selected(m)
	var shell: Variant = null
	if sel != "":
		var p: Dictionary = peer_row(m, sel)
		var all_match: Variant = m.tick.get("match")
		shell = {"id": sel, "name": String(p.get("name", "")), "acts": acts_of(m, p),
			"match": (all_match as Dictionary).get(sel) if all_match is Dictionary else null}
	var out: Dictionary = {"kind": "radar", "absent": peers.is_empty(), "wedges": RADAR_WEDGES, "rings": RADAR_RINGS,
		"heading": heading, "peers": peers, "mesh_on": on, "mesh_state": st, "allow": allow,
		"mesh_why": String(mesh.get("why", "")) if mesh.get("why") != null else "",
		"line": NO_PEERS if peers.is_empty() else "", "button": String(m._dict("allow_all").get("accept", "Allow all")) if allow else "",
		"why": m.GAPS["heading"],
		"dashed": not (raw is Array), "sectors": sectors(m.tick.get("radar")), "bump": bump(heading), "heading_wedge": heading_wedge(heading),
		"marks": shown, "links": mutual_links(m.tick.get("links"), shown, me), "room": room, "selected": sel, "shell": shell}
	# (ws) the roster of the act together, only while the acts together are built.
	if not together(m).is_empty():
		out["joined"] = joined(m, shown)
	# (cl2) the original radar's geometry: its three rings (touch / room / far as fractions of
	# its field) and each blip at its bearing when one exists, else on its ring by hops.
	out["radar_geo"] = radar_geometry(shown)
	# (sh1) Each Hexy near carries its latest figure (hx1 peer histories): the
	# blip draws it as the icosahedron glyph; the shell's centre is the pair.
	var figs: Dictionary = peer_figures(m)
	for mk in shown:
		mk["figure"] = figs.get(String(mk["id"]))
	var mine: Variant = m.tick.get("X")
	if shell is Dictionary:
		(shell as Dictionary)["pair"] = {"me": mine if mine is int else null, "them": figs.get(sel)}
	# (sh1) Two Hexys meet, no tap: the first direct, linked Hexy not met yet gives
	# the meeting -- the pair cast at the centre and the six doors suggested
	# around it (lit = a door open here); the chat says it once.
	# (cl2) The meeting stays while that Hexy is near (in the beacon window), closed by a touch.
	if sel == "":
		var met: Dictionary = m.get_meta("met", {})
		var here: Dictionary = {}
		for mk in shown:
			if String(mk.get("band", "")) in ["here", "near"]:
				here[String(mk["id"])] = true
		# A Hexy out of the beacon window leaves the meeting's memory: back in range, it meets again.
		for id in met.keys():
			if not here.has(String(id)):
				met.erase(id)
		m.set_meta("met", met)
		for mk in shown:
			if bool(mk["direct"]) and bool(mk["linked"]) and here.has(String(mk["id"])):
				var id: String = String(mk["id"])
				if not met.has(id):
					met[id] = m._now_ms
					m.set_meta("met", met)
				if int(met[id]) >= 0:
					var doors: Array = []
					for d in Comb.PORTS:
						doors.append(Comb.door_cell(m, d))
					out["meeting"] = {"id": id, "name": String(mk["name"]), "me": mine if mine is int else null,
						"them": figs.get(id), "doors": doors}
					break
	# (cl2, phone gate) one log line when a meeting starts and one when it ends.
	var now_id: String = String((out["meeting"] as Dictionary)["id"]) if out.get("meeting") is Dictionary else ""
	var was_id: String = String(m.get_meta("meeting_logged", ""))
	if now_id != was_id:
		if was_id != "":
			print("hexy meeting end")
		if now_id != "":
			print("hexy meeting: %s" % now_id)
			# (cl2) the pair cast goes in the chat, once, when the meeting starts.
			var mt: Dictionary = out["meeting"]
			var pair: String = meeting_words(String(mt["name"]), mt.get("me"), mt.get("them"))
			if LineGuardScript.well_formed(pair):
				m.say(pair, m._now_ms)
		m.set_meta("meeting_logged", now_id)
	return out


## (fx1, g547) The pair cast in words. The chat said "a Hexy near: 0 and 0": bare figure numbers where
## names belong. A name that is empty, a bare number or a minted "hexy-..." reads "a Hexy near"; a
## figure reads by its King Wen name ("Field"), and with a figure missing the line is the name alone.
static func meeting_words(peer: String, me: Variant, them: Variant) -> String:
	var who: String = peer.strip_edges()
	if who == "" or who.is_valid_int() or who.begins_with("hexy-"):
		who = "a Hexy near"
	if not (me is int and them is int) or int(me) < 0 or int(me) > 63 or int(them) < 0 or int(them) > 63:
		return who
	var a: String = String(KingWenName.name(int(me))).replace("_", " ")
	var b: String = String(KingWenName.name(int(them))).replace("_", " ")
	if a == "" or b == "":
		return who
	return "%s: you are %s, they are %s" % [who, a, b]


## (cl2) The original radar's geometry for the marks: {rings: [touch, room, far] fractions of
## the field, field: the field's share of the disc, marks: id -> {frac, angle (degrees clockwise
## from the top), by: "bearing" | "ring"}}. A bearing (degrees, the nav door's) places a blip
## by the original's peer_plots; without one it sits on its ring at the fan angle of marks().
static func radar_geometry(shown: Array[Dictionary]) -> Dictionary:
	var r: Control = load(OrigRadar_PATH).new()
	var cls: Dictionary = {}
	var brg: Dictionary = {}
	var seen: Dictionary = {}
	for mk in shown:
		var id: String = String(mk["id"])
		cls[id] = load(OrigRadar_PATH).CLS_ROOM if int(mk["hops"]) <= 1 else load(OrigRadar_PATH).CLS_FAR
		seen[id] = Clock.ms_or_ticks(-1)
		if mk.get("bearing") is float or mk.get("bearing") is int:
			brg[id] = deg_to_rad(float(mk["bearing"]) - 90.0)
	r.set_peer_proximity(cls)
	r.set_peer_bearings(brg)
	r.set_peer_seen(seen)
	var plots: Dictionary = r.peer_plots()
	var rings: Array = []
	for c in load(OrigRadar_PATH).RING_ORDER:
		rings.append(load(OrigRadar_PATH).ring_frac(c))
	var marks_out: Dictionary = {}
	for mk in shown:
		var id: String = String(mk["id"])
		var p: Dictionary = plots.get(id, {})
		if bool(p.get("bearing", false)):
			marks_out[id] = {"frac": float(p["frac"]), "angle": fposmod(rad_to_deg(float(p["screen"])) + 90.0, 360.0), "by": "bearing"}
		else:
			marks_out[id] = {"frac": load(OrigRadar_PATH).ring_frac(String(cls[id])), "angle": float(mk["angle"]), "by": "ring"}
	r.free()
	return {"rings": rings, "field": 0.9, "marks": marks_out}


## The latest figure each Hexy near sent (tick peer_histories, hx1), by id.
static func peer_figures(m: Object) -> Dictionary:
	var out: Dictionary = {}
	var ph: Variant = m.tick.get("peer_histories")
	if ph is Dictionary and (ph as Dictionary).get("peers") is Array:
		for row in ph["peers"]:
			if row is Dictionary and row.get("figure") is int:
				out[String(row.get("hexy", ""))] = int(row["figure"])
	return out


## The person card of a touched Hexy (its name, its skills): Ask for it asks the link. {} with none touched,
## or once the card was folded.
static func card(m: Object) -> Dictionary:
	var sel: String = selected(m)
	if sel == "" or m.folded.get(5, false):
		return {}
	var p: Dictionary = peer_row(m, sel)
	var skills: PackedStringArray = PackedStringArray()
	if p.get("skills") is Array:
		for s in p["skills"]:
			skills.append(String(s))
	var text: String = said_name(p, sel, m)
	if not skills.is_empty():
		text += " · " + ", ".join(skills)
	return {"visible": true, "kind": "person", "text": text, "accept": "Ask for it", "dismiss": "×", "field": false, "why": m.GAPS["card"]}


## The card's Accept for kind "person": ask the peer for the link. True = the card folds.
static func accept(m: Object, c: Dictionary, now_ms: int) -> bool:
	match String(c["kind"]):
		"person":
			return m._do("link_request", {"peer": m.peer}, "", now_ms)
	return true


## The card's Dismiss for kind "person": nothing to answer, it folds.
static func dismiss(_m: Object, _c: Dictionary, _now_ms: int) -> bool:
	return true


# --- taps --------------------------------------------------------------------------------

## True while a learn request waits for its second touch: the tick's exchange awaits my confirmation, or
## I just asked and the tick has not moved on.
static func _waiting(m: Object, sel: String) -> bool:
	var ex: Dictionary = exchange(m)
	var running: bool = not ex.is_empty() and ex.get("done") != true
	if running and String(ex.get("peer", "")) == sel and String(ex.get("step", "")) == "confirm":
		return true
	return String(_state(m).get("pending", "")) == "learn:" + sel and not running


## Close the shell: a request still waiting for its confirmation is refused (the second touch never came).
static func _close(m: Object, now_ms: int) -> void:
	var sel: String = String(_state(m).get("sel", ""))
	if sel != "" and _waiting(m, sel):
		m._do_reason("skill_refuse", {}, now_ms)
	_put(m, "sel", "")
	_put(m, "pending", "")


## One tap of this face's ids; `v` is the view of the current state.
static func tap(m: Object, a: Dictionary, _v: Dictionary, now_ms: int) -> Dictionary:
	match String(a.get("do", "")):
		"ring":
			# A hop circle is a reading, not a handle: nothing to say.
			return {}
		"heading":
			m.say("heading %s°" % str(m.tick.get("heading")), now_ms)
		"me":
			# The closed centre: nothing is touched; it says what the mesh holds.
			_close(m, now_ms)
			var mesh: Dictionary = m._dict("mesh")
			if String(mesh.get("state", "absent")) == "on":
				var n: int = m._list("peers").size()
				m.say("%d near" % n if n > 0 else "nobody near", now_ms)
			else:
				var why: String = String(mesh.get("why", "")) if mesh.get("why") != null else ""
				m.say("mesh %s%s" % [String(mesh.get("state", "absent")), (": " + why) if why != "" else ""], now_ms)
		"peer":
			var pid: String = String(a.get("id", ""))
			if pid == "":
				pid = m._peer_id(String(a.get("name", "")))
			# (sh1) a touch ends the meeting with that Hexy: the radar is back after the shell
			var met: Dictionary = m.get_meta("met", {})
			met[pid] = -MEETING_MS
			m.set_meta("met", met)
			var p: Dictionary = peer_row(m, pid)
			if p.is_empty():
				return {}
			if String(_state(m).get("sel", "")) != pid:
				_close(m, now_ms)
			_put(m, "sel", pid)
			_put(m, "pending", "")
			m.peer = pid
			m.folded.erase(5)
			m.say(said_name(p, pid, m), now_ms)
		"peer_close":
			_close(m, now_ms)
		"meet_door":
			# (cl2) a door of the meeting starts its act: chat opens the chat with that Hexy (the
			# chat together); a door with an add-on on opens that add-on's sheet (02's source);
			# a dim door says nothing.
			var door: String = String(a.get("door", ""))
			var pid2: String = String(a.get("id", ""))
			var cell2: Dictionary = Comb.door_cell(m, door) if Comb.PORTS.has(door) else {}
			if cell2.is_empty() or not bool(cell2.get("lit", false)):
				return {}
			if door == "chat":
				var r2: Dictionary = m.act("together_chat", {"peer": pid2})
				if bool(r2.get("ok", false)):
					m.open_chat(now_ms)
				return {}
			var src: String = String(Comb.PORT_SOURCE[door])
			var i2: int = (m.SENSE_KEYS as Array).find(src)
			if i2 < 0:
				return {}
			m.go(2, now_ms)
			m.turn_until_ms = 0
			m.face_tap({"do": "source", "i": i2}, now_ms)
		"peer_act":
			var sel: String = selected(m)
			if sel == "":
				return {}
			var p: Dictionary = peer_row(m, sel)
			var cell: Dictionary = {}
			for c in acts_of(m, p):
				if String(c["act"]) == String(a.get("act", "")):
					cell = c
			if cell.is_empty():
				return {}
			var name: String = said_name(p, sel, m)
			if String(cell.get("handle", "")) == "leave":
				m._do("act_leave", {}, "", now_ms)
			elif String(cell.get("handle", "")) == "stop":
				m._do("act_stop", {}, "", now_ms)
			elif String(cell.get("handle", "")) == "start":
				m._do("act_start", {"kind": String(cell["act"])}, "", now_ms)
			elif String(cell["act"]) == "match":
				m._do_reason("match_tap", {"peer": sel}, now_ms)
			elif String(cell["reason"]) != "":
				_put(m, "pending", "")
				m.say(String(cell["reason"]), now_ms)
			elif String(cell["act"]) != "learn":
				m.say("not built: " + String(cell["act"]), now_ms)
			elif _waiting(m, sel):
				_put(m, "pending", "")
				m._do_reason("skill_confirm", {}, now_ms)
			else:
				var r: Dictionary = m.act("skill_request", {"peer": sel, "name": String(cell["skill"])})
				if bool(r["ok"]):
					_put(m, "pending", "learn:" + sel)
					m.say("learn %s from %s: costs one coin; touch learn again to confirm" % [String(cell["skill"]), name], now_ms)
				else:
					_put(m, "pending", "")
					m.say(String(r["reason"]) if String(r["reason"]) != "" else "not built: skill_request", now_ms)
	return {}
