extends RefCounted
const Spine = preload("res://scripts/logic/floor/spine.gd")
## (cl2) The meeting holds while that Hexy stays near: its mark is on the radar only while
## the mesh heard it within its own beacon window (Presence.NEAR_MS, band here / near); no
## timer of its own (the 20 s MEETING_MS ended it by itself with the Fold beside the A22).
## A touch on it closes it until the Hexy leaves the window and comes back.
const MEETING_MS: int = 20000  # kept for the closed mark (-MEETING_MS); no longer a timer
## (port batch 1) The original radar (ix64-hexy scripts/social/radar.gd), carried whole: its
## plot_all places the rings and the blips (radar_geometry). (fx1) loaded where it is first
## used, not with this script: it is off the first frame's path.
const OrigRadar_PATH: String = "res://scripts/integration/radar/radar.gd"
## The dial radius the original's pixel floors are read against (its own tests' phone-ish R).
const RADAR_R_PX: float = 400.0
## 05 CONNECT, the radar of the Hexys near: the view (the hop circles, the
## eight wedges, the marks, the links, the room, the shell of one touched
## Hexy), the taps and the person card. Static: every function takes the host
## model `m`. It keeps the Hexy touched and the lines already said
## in a dictionary on the host (`m.set_meta(META)`), so
## the host file needs no new variable.
##
## What it reads from the tick (scripts/integration/actions.gd wire_tick):
##   peers      Array of {id, name, band, wedge int|null, hops 1..3, direct, linked, via, skills}
##              or null while the mesh is not on
##   radar      the brain's eight wedge levels (0..1) or null
##   heading    degrees clockwise from north, or null
##   radar_facing  IxLoc degrees and known accuracy for the facing needle, else {}
##   nodes / links   the mesh's Hexys and the pairs that claim each other
##   gathering  {gathered, who, ...} or null
##   wallet     {balance, ...} or null          exchange   {peer, name, step, done, reason, ...} or null
##   together   (ws) null while the acts together are not built, else {phase, kind, by, count, go,
##              roster, offer, results, why} (scripts/integration/together.gd tick)
##   together_seams  {song: {ready, why}, shot: {ready, why}}   room_time  {ready, instant_ms} or null
## A value the tick does not hold stays null here and is drawn absent.

const WedgeTrigram = preload("res://scripts/logic/q6/wedge_trigram.gd")
## (gd6 connect, owner 2026-11-17) the GRAPHS of Connect: the goal's real direction, the Q6
## compatibility rows (Sun, Earth, Moon at birth and design, the profile) and the pair's activity rule.
const GoalBearing = preload("res://scripts/integration/goal_bearing.gd")
const PairRelation = preload("res://scripts/logic/q6/relation.gd")
const Q6Graph = preload("res://scripts/logic/q6/graph.gd")
const ActSession = preload("res://scripts/logic/mesh/act_session.gd")
const MatchWish = preload("res://scripts/logic/mesh/match_wish.gd")
const BirthMatchRule = preload("res://scripts/logic/q6/match.gd")
const MATCH_ASKED: String = "Match asked."

const RADAR_WEDGES: int = 8
const RADAR_FRAME: String = "heading-up"
const LineGuardScript = preload("res://scripts/logic/voice/line_guard.gd")
const KingWenName = preload("res://scripts/logic/q6/king_wen.gd")
const Presence = preload("res://scripts/logic/mesh/presence.gd")
const NO_PEERS: String = "no Hexy near"
## The three hop circles of the drawing (svg units on a 200 unit disc): 19 + 19 h.
const RADAR_RINGS: Array[Dictionary] = [{"k": "hop1", "v": 38.0}, {"k": "hop2", "v": 57.0}, {"k": "hop3", "v": 76.0}]
const HOP_LIMIT: int = 3
## How lately a Hexy was heard: its mark's light. A Hexy that left is not in the list at all.
const LIGHT: Dictionary = {"here": 1.0, "near": 0.55, "away": 0.22}
## Two or more marks on one wedge and hop spread along the circle: `FAN_MAX` degrees apart, never more than `FAN_SPAN` in all.
const FAN_MAX: float = 16.0
const FAN_SPAN: float = 40.0
## The two acts of the drawing, in the order of the honeycomb cells around the centre.
const ACTS: PackedStringArray = [Spine.DOOR_CHAT, Spine.DOOR_MATCH, "together", "leave"]
## (owner, build 139: "better user choose") the question the "together" chip asks; its chips are
## the acts together (Spine.TOGETHER), the pair's suggested one first.
const TOGETHER_ASK: String = "Do what together with %s?"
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
const TAPS: PackedStringArray = ["heading", "me", "peer", "peer_act", "peer_close", "range_retry", "together_rule", "goal", "compat_row", "metric_ring", "gate", "moon"]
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
			"facing": pd.get("facing", {}), "last_seen_ms": pd.get("last_seen_ms"),
			"direct": pd.get("direct") == true, "linked": pd.get("linked") == true, "via": String(pd.get("via", "")),
			"band": String(pd.get("band")), "light": light, "angle": 0.0, "hollow": wedge < 0, "skills": skills,
			"bearing": pd.get("bearing") if (pd.get("bearing") is float or pd.get("bearing") is int) else null,
			"geo": pd.get("geo") if pd.get("geo") is Dictionary else null})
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


## A slot is layout, not a bearing. Keep the first wedge/ring fan position for
## each identity, including after a rejoin. New arrivals only move themselves.
## A lost link leaves its last real reading to fade for the beacon window;
## it is no longer linked or touchable. No FIGURE timestamp means no mark.
static func radar_marks(m: Object) -> Array[Dictionary]:
	var slots: Dictionary = m.get_meta("radar_slots", {})
	var recent: Dictionary = m.get_meta("radar_recent", {})
	var raw: Variant = m.tick.get("peers")
	var live: Dictionary = {}
	var rows: Array = []
	if raw is Array:
		for p: Variant in raw:
			if not (p is Dictionary):
				continue
			var id: String = String(p.get("id", ""))
			live[id] = true
			if p.get("last_seen_ms") is int:
				recent[id] = p.duplicate(true)
	for id in recent.keys():
		var row: Dictionary = recent[id].duplicate(true)
		var age: int = m._now_ms - int(row.last_seen_ms)
		if age < 0 or age > Presence.NEAR_MS:
			recent.erase(id)
			continue
		row.band = Presence.band(age)
		if not live.has(id):
			row.band = Presence.BAND_NEAR
			row.linked = false
			row.facing = {}
		rows.append(row)
	# (gd6, build 756) A link up but not yet proven: a dim, hollow mark, no
	# name, no handle. Proven, the Hexy takes the place its link had.
	var found: Variant = m.tick.get("found")
	if found is Array:
		for f: Variant in found:
			if not (f is Dictionary):
				continue
			var lid: String = String(f.get("id", ""))
			var hexy: String = String(f.get("hexy", ""))
			if hexy != "":
				if slots.has(lid) and not slots.has(hexy):
					slots[hexy] = (slots[lid] as Dictionary).duplicate()
				continue
			if lid != "":
				rows.append({"id": lid, "name": "", "hops": 1, "wedge": -1, "band": Presence.BAND_NEAR,
					"last_seen_ms": m._now_ms, "direct": false, "linked": false, "pending": true})
	var shown: Array[Dictionary] = marks(rows)
	for mk in shown:
		var id: String = String(mk.id)
		if not slots.has(id):
			var angle: float = float(mk.angle)
			# Prefer the old fan, then find a free layout position on this ring.
			for attempt in range(360):
				var occupied: bool = false
				for held: Dictionary in slots.values():
					if int(held.hops) == int(mk.hops) and absf(wrapf(angle - float(held.angle), -180.0, 180.0)) < 8.0:
						occupied = true
						break
				if not occupied:
					break
				angle = fposmod(float(mk.angle) + float(attempt + 1) * 16.0, 360.0)
			slots[id] = {"slot": slots.size(), "angle": angle, "hops": int(mk.hops)}
		mk.angle = slots[id].angle
		mk["slot_hops"] = slots[id].hops
		mk["slot"] = slots[id].slot
		mk["age_ms"] = m._now_ms - int(mk.last_seen_ms)
		mk["level"] = "bright" if mk.band == Presence.BAND_HERE else "dim"
		mk["touchable"] = live.has(id)
	m.set_meta("radar_slots", slots)
	m.set_meta("radar_recent", recent)
	return shown


## The needle needs an actual IxLoc reading and a known Android accuracy.
static func facing_of(value: Variant) -> Dictionary:
	if not (value is Dictionary):
		return {}
	var deg: Variant = value.get("deg")
	var acc: Variant = value.get("accuracy_level")
	if not (deg is float or deg is int) or not is_finite(float(deg)):
		return {}
	if not (acc is int) or int(acc) < 1 or int(acc) > 3:
		return {}
	return {"deg": fposmod(float(deg), 360.0), "accuracy_level": acc, "accuracy_deg": null}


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


## (gd6 connect, owner 2026-11-17) THE RIM'S BUMP IS THE BRAIN'S COMPASS CELLS: the eight
## activities of the central complex (tick radar = cx_activity) scaled so the brightest reads 1.
## Null with no cells (no source, no bump). The cells follow the magnetometer heading in the brain
## (fly_brain.gd feed: heading_deg pulls the ring attractor).
static func cells_bump(cells: Variant) -> Variant:
	var sec: Variant = sectors(cells)
	if sec == null:
		return null
	var peak: float = 0.0
	for x: Variant in sec:
		if x != null:
			peak = maxf(peak, float(x))
	if peak <= 0.0:
		return null
	return (sec as Array).map(func(x: Variant) -> float: return float(x) / peak if x != null else 0.0)


## The cell the bump sits on (its brightest), or -1 with none.
static func bump_cell(b: Variant) -> int:
	if not (b is Array) or (b as Array).size() != RADAR_WEDGES:
		return -1
	var best: int = 0
	for k in range(RADAR_WEDGES):
		if float(b[k]) > float(b[best]):
			best = k
	return best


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


## The two acts a touched Hexy offers: {act, lit, reason}.
## Connect owns only chat and match; the link is automatic.
## (connect refactor) THE METRIC RADAR. Rings at 1 m, 3 m and 10 m (the only numbers drawn),
## the radius a log of the distance (METRIC_FIELD of the disc's radius at 10 m); a Hexy with no
## chirp distance yet sits on the dashed ring UNKNOWN_FRAC. Its angle is where its phone points
## against mine (its compass minus mine); with no compass on either phone it keeps its slot angle
## and its nose is hollow. {rings: [{m, frac}], unknown_frac, marks: {id: {frac, angle,
## distance_m, err_m, known, nose}}}.
const METRIC_RINGS_M: Array[float] = [1.0, 3.0, 10.0]
const METRIC_MAX_M: float = 10.0
const METRIC_FIELD: float = 0.70
const UNKNOWN_FRAC: float = 0.80


## (b190, owner: no neighbour ever showed; a friend at 0.2 m sat at 0.05 of the radius, under
## the creature, which covers ~0.35) 0..10 m map onto METRIC_IN..METRIC_OUT of the radius.
const METRIC_IN: float = 0.40
const METRIC_OUT: float = 0.76
## A range older than this is drawn faded (it is re-measured every 30 s while linked).
const RANGE_STALE_MS: int = 75000


static func metric_frac(d: float) -> float:
	var t: float = clampf(log(1.0 + maxf(0.0, d)) / log(1.0 + METRIC_MAX_M), 0.0, 1.0)
	return METRIC_IN + (METRIC_OUT - METRIC_IN) * t


static func compass_angle(peer_deg: Variant, my_deg: Variant) -> Variant:
	if not (peer_deg is float or peer_deg is int) or not (my_deg is float or my_deg is int):
		return null
	return fposmod(float(peer_deg) - float(my_deg), 360.0)


## The blip's label: "<x> m" after a landed round, "measuring..." while it runs, "too noisy,
## retry" after a failed one (a handle), "" before any.
static func range_label(known: bool, d: Variant, state: String) -> String:
	if known:
		return ("%.1f m" % float(d)) if float(d) < 10.0 else "%d m" % int(roundf(float(d)))
	# (gd6 connect) a number or nothing: a failed round is one "?", the handle that asks again
	if state == "failed":
		return "?"
	return ""


## (gd6 connect, owner 2026-11-17) `bearings`: id -> {deg (true bearing from this phone, degrees
## from north), src (gps | ear)}, only when measured (goal_bearing.gd). A measured bearing places
## the blip (turned by my compass when I have one: the rose is heads-up); without one the blip keeps
## its layout slot, which claims no direction ("by": "slot"). The peer's own compass is only its
## nose (where its phone points against mine), never its place.
static func metric(shown: Array, ranges: Dictionary, my_deg: Variant, states: Dictionary = {}, bearings: Dictionary = {}, now_ms: int = -1) -> Dictionary:
	var rings: Array = []
	for r: float in METRIC_RINGS_M:
		rings.append({"m": r, "frac": metric_frac(r)})
	var marks_out: Dictionary = {}
	for mk: Dictionary in shown:
		var id: String = String(mk["id"])
		var r: Variant = ranges.get(id)
		var known: bool = r is Dictionary and ((r as Dictionary).get("m") is float or (r as Dictionary).get("m") is int)
		var f: Variant = mk.get("facing")
		var nose: Variant = compass_angle((f as Dictionary).get("deg") if f is Dictionary else null, my_deg)
		var b: Variant = bearings.get(id)
		var measured: bool = b is Dictionary and ((b as Dictionary).get("deg") is float or (b as Dictionary).get("deg") is int)
		var ang: float = float(mk.get("angle", 0.0))
		if measured and (my_deg is float or my_deg is int):
			# a bearing needs my compass to land on the heads-up rose; without it the slot holds
			ang = fposmod(float((b as Dictionary)["deg"]) - (float(my_deg) if (my_deg is float or my_deg is int) else 0.0), 360.0)
		marks_out[id] = {"frac": metric_frac(float((r as Dictionary)["m"])) if known else UNKNOWN_FRAC,
			"angle": ang, "bearing": float((b as Dictionary)["deg"]) if measured else null,
			"distance_m": float((r as Dictionary)["m"]) if known else null,
			"err_m": (r as Dictionary).get("err_m") if known else null, "known": known, "nose": nose != null,
			"nose_deg": nose,
			"label": range_label(known, (r as Dictionary).get("m") if known else null, String(states.get(id, ""))),
			"retry": not known and String(states.get(id, "")) == "failed",
			"by": String((b as Dictionary).get("src", "")) if measured else "slot",
			# (b190) no measured bearing: the dot is hollow and claims no direction
			"hollow": not measured,
			# (b190) a stale range fades
			"stale": known and now_ms >= 0 and (r as Dictionary).get("at_ms") != null and now_ms - int((r as Dictionary)["at_ms"]) > RANGE_STALE_MS}
	return {"rings": rings, "unknown_frac": UNKNOWN_FRAC, "marks": marks_out}


## (Fold, 63ce972: buzz "not_linked_yet" over a Wi-Fi Direct link up) THE ONE "LINKED DIRECTLY"
## TRUTH: the Hexy's row says direct and linked, or a link up now has proven it (the tick's found:
## {id: "link:<endpoint>", hexy: id}). A peer heard first by its endpoint, then by its hexy id, has
## its link before its row's flags catch up.
static func linked_direct(m: Object, id: String) -> bool:
	if id == "":
		return false
	var p: Dictionary = peer_row(m, id)
	if p.get("direct") == true and p.get("linked") == true:
		return true
	var found: Variant = m.tick.get("found") if m.get("tick") is Dictionary else null
	if found is Array:
		for f: Variant in found:
			if f is Dictionary and String((f as Dictionary).get("hexy", "")) == id:
				return true
	return false


static func acts_of(m: Object, p: Dictionary) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var ok: bool = (p.get("direct") == true and p.get("linked") == true) or linked_direct(m, String(p.get("id", "")))
	for act in ACTS:
		var why: String = ""
		if not ok and p.get("direct") != true:
			why = "not linked directly"
		elif not ok:
			why = "not linked yet"
		elif act == "leave" or act == "together":
			why = ""
		elif act == Spine.DOOR_MATCH and m.tick.get("birth") == null:
			why = "Your birth is missing."
		out.append({"act": act, "lit": why == "", "reason": why})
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
	# (gd6, build 724: shot and rhythm drawn dim beside a linked peer) the clock never
	# dims a door: a linked peer lights it, the act starts best effort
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
const BURIED_MS: int = 20000
## The buried ask waits until the chat is quiet (no new line for QUIET_MS): a countdown is never cut.
const QUIET_MS: int = 8000


static func tick(m: Object, now_ms: int) -> bool:
	# (gd6 fix, owner: birth entry = "Hexy asks in the chat") on Connect with my birth missing,
	# Hexy asks once for date, time and city (screen_model birth_ask: q6/birth_entry.gd, the city path)
	if (int(m.state) == 5 or int(m.state) == 1) and not bool(m.get_meta("connect_birth_asked", false)):
		m.set_meta("connect_birth_asked", true)
		ask_birth(m, now_ms, "connect_open")
	# (gd6, phone 137) the chat shows only Hexy's newest line: another line ("I feel...") buried the
	# ask, so the person never saw it. While the birth is asked on Connect, a buried ask is said again
	# (at most every BURIED_MS), never over the touched Hexy's line with its chips.
	elif (int(m.state) == 5 or int(m.state) == 1) and m.birth_ask.active() and m.tick.get("birth") == null:
		var newest: String = ""
		for k in range((m._said as Array).size() - 1, -1, -1):
			var d: Dictionary = m._said[k]
			if String(d.get("kind", "")) != "me" and not bool(d.get("them", false)):
				newest = String(d.get("text", ""))
				break
		var asked: bool = newest.contains("born") or newest.contains("hour") or newest.contains("city") or newest.ends_with("?")
		var peer_line: bool = newest != "" and newest == String(m.get_meta("connect_peer_line", ""))
		if newest != String(m.get_meta("connect_newest_text", "")):
			m.set_meta("connect_newest_text", newest)
			m.set_meta("connect_newest_ms", now_ms)
		var quiet: bool = now_ms - int(m.get_meta("connect_newest_ms", now_ms)) >= QUIET_MS
		if not asked and not peer_line and quiet and now_ms - int(m.get_meta("connect_birth_reask_ms", -BURIED_MS)) >= BURIED_MS:
			m.set_meta("connect_birth_reask_ms", now_ms)
			ask_birth(m, now_ms, "buried")
	# (build 138) the other phone's side of Do together: the offer heard, the phase
	var tg: Dictionary = together(m)
	var off: Variant = tg.get("offer")
	_together_proof("seen phase=%s offer=%s" % [String(tg.get("phase", "none")),
		("%s:%s" % [String((off as Dictionary).get("act", "")), String((off as Dictionary).get("by", "")).left(8)]) if off is Dictionary else "none"])
	if m._match_birth_offer and now_ms >= m._match_birth_until_ms:
		m._match_birth_offer = false
		if not m.birth_ask.active():
			m._match_birth_peer = ""
	# A missing birth is reported by its own phone, never inferred from silence.
	var matches: Variant = m.tick.get("match")
	if matches is Dictionary:
		var seen: Dictionary = m.get_meta("match_missing_said", {})
		for id: String in matches:
			var row: Dictionary = matches[id]
			var missing: String = String(row.get("missing", ""))
			var active: bool = bool(row.get("mine", false)) or bool(row.get("theirs", false))
			var mark: String = missing if active else ""
			if mark != String(seen.get(id, "")) and mark != "":
				if mark == "mine":
					m.offer_match_birth(now_ms)
				else:
					m.say("%s's birth is missing. Hexy on their phone can ask for it." % said_name(peer_row(m, id), id, m), now_ms)
			seen[id] = mark
		m.set_meta("match_missing_said", seen)
	# (gd6, build 728) the seller says its coin once per payment
	var sold: Variant = m.tick.get("sold")
	if sold is Array:
		var said_sold: Dictionary = m.get_meta("sold_said", {})
		for row: Variant in sold:
			var pid: String = String((row as Dictionary).get("id", "")) if row is Dictionary else ""
			if pid != "" and not said_sold.has(pid):
				said_sold[pid] = true
				m.say("paid · 1 coin", now_ms)
		m.set_meta("sold_said", said_sold)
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
		# (gd6, build 714: "1793101267" in the chat) never a bare number: a short countdown only
		var n: int = int(t.get("count"))
		if n >= 1 and n <= 10:
			m.say("%s in %d" % [String(t.get("kind", "")), n], now_ms)
	if bool(t.get("go", false)):
		m.say("go", now_ms)
	# The act's own lines (transfer failure, no lag, result): each id once. (gd6, build 726:
	# every line said again ~10 s after a shot, when the act was forgotten and the key's
	# by/kind went null) the ids carry their own act's key, so the memory is the ids
	# themselves, never scoped by the act shown now; the newest 64 are kept.
	var lines: Variant = t.get("lines")
	if lines is Array:
		var said: PackedStringArray = String(st.get("said_lines", "")).split("
", false)
		var grew: bool = false
		for l: Variant in lines:
			var key: String = String((l as Dictionary).get("id", "")) if l is Dictionary else ""
			if key != "" and not said.has(key):
				said.append(key)
				grew = true
				m.say(String((l as Dictionary).get("text", "")), now_ms)
		if grew:
			while said.size() > 64:
				said.remove_at(0)
			_put(m, "said_lines", "
".join(said))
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
	var shown: Array[Dictionary] = radar_marks(m)
	var me: String = my_id(m)
	var facing: Dictionary = facing_of(m.tick.get("radar_facing"))
	var heading: Variant = facing.get("deg")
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
		"facing": facing, "now_ms": m._now_ms,
		"heading": heading, "peers": peers, "mesh_on": on, "mesh_state": st, "allow": allow,
		"mesh_why": String(mesh.get("why", "")) if mesh.get("why") != null else "",
		"line": NO_PEERS if peers.is_empty() else "", "button": String(m._dict("allow_all").get("accept", "Allow all")) if allow else "",
		"why": "no measured heading with known accuracy" if facing.is_empty() else "",
		"dashed": not (raw is Array), "sectors": sectors(m.tick.get("radar")), "bump": bump(heading), "heading_wedge": heading_wedge(heading),
		"marks": shown, "links": mutual_links(m.tick.get("links"), shown, me), "room": room, "selected": sel, "shell": shell}
	# (ws) the roster of the act together, only while the acts together are built.
	if not together(m).is_empty():
		out["joined"] = joined(m, shown)
	# (cl2) the original radar's geometry: its three rings (touch / room / far as fractions of
	# its field) and each blip at its bearing when one exists, else on its ring by hops.
	out["radar_geo"] = radar_geometry(shown, m.tick.get("geo") if m.tick.get("geo") is Dictionary else {}, float(heading) if heading != null else 0.0)
	# (connect refactor, owner 2026-11-09) the blips on a metric scale from the chirp distance,
	# at the other phone's compass against mine; the needle is the brain's heading.
	var rng: Variant = together(m).get("ranges")
	var rstate: Variant = together(m).get("range_state")
	# (one tap per feature, owner 2026-11-10) distance is the native chirp's (rings 1 / 3 / 10 m);
	# the original's geo bearing turns a blip only when both phones hold a GPS fix.
	# (gd6 connect, owner 2026-11-17) a blip turns to its REAL bearing only when one was measured
	# (GPS on both phones far enough apart, or the meeting chirp's ears: goal_bearing.gd)
	var bearings: Dictionary = {}
	for mk in shown:
		var pb: Dictionary = GoalBearing.peer_bearing(m.tick, peer_row(m, String(mk["id"])))
		if not pb.is_empty():
			bearings[String(mk["id"])] = pb
	out["metric"] = metric(shown, rng if rng is Dictionary else {}, heading, rstate if rstate is Dictionary else {}, bearings, int(Clock.now_ms()))
	var brain: Variant = m.tick.get("heading")
	out["brain_deg"] = fposmod(float(brain), 360.0) if (brain is float or brain is int) and is_finite(float(brain)) else null
	# the rim's bump IS the brain's compass cells (world-fixed), lit where they are active
	out["bump"] = cells_bump(m.tick.get("radar"))
	out["bump_cell"] = bump_cell(out["bump"])
	# the goal the ring fed the brain (ring.gd _brain_goal): the friend's measured direction, or none
	var gl: Variant = m.tick.get("goal")
	var goal_deg: Variant = (gl as Dictionary).get("deg") if gl is Dictionary else null
	out["goal"] = {"deg": float(goal_deg) if (goal_deg is float or goal_deg is int) else null,
		"src": String((gl as Dictionary).get("src", "none")) if gl is Dictionary and goal_deg != null else "none",
		"id": String((gl as Dictionary).get("id", "")) if gl is Dictionary else "",
		"steer": (gl as Dictionary).get("steer") if gl is Dictionary and goal_deg != null else null}
	out["cross"] = cross(m)
	out["moon"] = moon_pair(m)
	out["together_rule"] = together_rule(m)
	# (sh1) Each Hexy near carries its latest figure (hx1 peer histories): the
	# blip draws it as the vector equilibrium glyph; the shell's centre is the pair.
	var figs: Dictionary = peer_figures(m)
	for mk in shown:
		mk["figure"] = figs.get(String(mk["id"]))
		var match_row: Dictionary = m._dict("match").get(String(mk["id"]), {})
		mk["wish"] = bool(match_row.get("theirs", false))
	var mine: Variant = m.tick.get("X")
	if shell is Dictionary:
		(shell as Dictionary)["pair"] = {"me": mine if mine is int else null, "them": figs.get(sel)}
	# (sh1) Two Hexys meet, no tap: the first direct, linked Hexy not met yet gives
	# the meeting; the chat says it once. Acts live on the touched person card.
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
					out["meeting"] = {"id": id, "name": String(mk["name"]), "me": mine if mine is int else null,
						"them": figs.get(id)}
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


## (gd6 connect, owner 2026-11-17: "keep the radar free"; compatibility "requires sun and moon")
## THE COMPATIBILITY ROWS, drawn under the radar: Sun, Earth, Moon at birth, then at the design
## moment, then the profile; each the relation of my line and the friend's through match.gd's
## lines_compatibility (the profile's through profile_compatibility), as the two phones agreed it
## over the P2P match (match_wish.gd keeps the seven names, never the friend's figure). The friend
## is the goal's (the nearest linked Hexy), else the one Hexy a match was kept with.
## {"friend": id or "", "rows": [{"key", "rel" (a name or ""), "tone" (harmonic / neutral /
## challenging; "" = hollow)}] x 7}.
const COMPAT_KEYS: PackedStringArray = ["sun_birth", "earth_birth", "moon_birth", "sun_design", "earth_design", "moon_design", "profile"]
const COMPAT_SAID: Dictionary = {"sun_birth": "Sun at birth", "earth_birth": "Earth at birth", "moon_birth": "Moon at birth",
	"sun_design": "Sun at design", "earth_design": "Earth at design", "moon_design": "Moon at design", "profile": "Profile"}


static func compat_of(rel: Variant) -> Array:
	var out: Array = []
	var whole: bool = rel is Array and (rel as Array).size() == COMPAT_KEYS.size()
	for k in range(COMPAT_KEYS.size()):
		var name: String = String((rel as Array)[k]) if whole else ""
		out.append({"key": COMPAT_KEYS[k], "rel": name, "tone": BirthMatchRule.tone(name)})
	return out


## (gd6, owner 2026-11-17) THE CROSS OF INCARNATION: my four gates, personality Sun (top),
## personality Earth (bottom... see connect_rows.gd for the places), design Sun, design Earth, each
## {bits, king_wen, line}; {} without a birth.
static func cross(m: Object) -> Dictionary:
	var b: Variant = m.tick.get("birth")
	var c: Variant = (b as Dictionary).get("cross") if b is Dictionary else null
	if not (c is Dictionary):
		return {}
	var out: Dictionary = (c as Dictionary).duplicate()
	var gv: Variant = (b as Dictionary).get("given")
	out["date"] = String((gv as Dictionary).get("date", "")) if gv is Dictionary else ""
	return out


## (gd6, owner: compatibility uses the MOON ONLY) my Moon and the friend's (from the match),
## their relation through match.gd's lines table and its tone. {"mine", "theirs" ({bits, line} or
## null), "rel", "tone" ("" = hollow), "friend"}.
static func moon_pair(m: Object) -> Dictionary:
	var cp: Dictionary = compat(m)
	var mine: Variant = cross(m).get("moon")
	var theirs: Variant = null
	var row: Variant = m._dict("match").get(String(cp["friend"]))
	var res: Variant = (row as Dictionary).get("result") if row is Dictionary else null
	var tm: Variant = (res as Dictionary).get("their_moon") if res is Dictionary else null
	# (b187, b186: the Fold kept the A22's Moon from before its birth was set) the Moon the friend
	# says now in its mesh hello ("mo", resent every second) wins over a match's older copy
	for p: Variant in (m.tick.get("peers") if m.tick.get("peers") is Array else []):
		if p is Dictionary and String((p as Dictionary).get("id", "")) == String(cp["friend"]) and (p as Dictionary).get("moon") is Array 				and ((p as Dictionary)["moon"] as Array).size() == 2:
			tm = (p as Dictionary)["moon"]
	if tm is Array and (tm as Array).size() == 2:
		theirs = {"bits": KingWenName.bits_of(int(tm[0])), "king_wen": int(tm[0]), "line": int(tm[1])}
	# (gd6, owner 2026-11-17) the DESIGN Moons; their kind is one of the six line relations
	# (match.gd LINES_COMPATIBILITY: Companionship .. Karmic = 0 .. 5 lines apart)
	var rel: String = ""
	var kind: int = -1
	if mine is Dictionary and theirs is Dictionary:
		rel = BirthMatchRule.line_relation(int(mine["line"]), int(theirs["line"]))
		kind = absi(int(mine["line"]) - int(theirs["line"]))
	return {"mine": mine, "theirs": theirs, "rel": rel, "kind": kind, "tone": BirthMatchRule.tone(rel), "friend": String(cp["friend"])}


static func compat(m: Object) -> Dictionary:
	var fid: String = String(GoalBearing.friend(m.tick).get("id", ""))
	var matches: Dictionary = m._dict("match")
	if fid == "" or not matches.has(fid):
		for id: String in matches:
			if matches[id] is Dictionary and (matches[id] as Dictionary).get("result") is Dictionary:
				fid = id
				break
	var row: Variant = matches.get(fid)
	var res: Variant = (row as Dictionary).get("result") if row is Dictionary else null
	return {"friend": fid, "rows": compat_of((res as Dictionary).get("rows") if res is Dictionary else null)}


## (gd6 fix) Hexy asks for my birth in the chat when it is missing (true when it asked now).
## Root cause (phone, 07c8308): the first-run hello had already started birth_ask, so this
## returned silently and nothing was said. Now an open ask is said again; every branch prints.
static func ask_birth(m: Object, now_ms: int, why: String = "row") -> bool:
	if m.tick.get("birth") != null:
		print("hexy proof: connect_birth_ask why=saved")
		return false
	var again: bool = m.birth_ask.active()
	print("hexy proof: connect_birth_ask why=%s%s" % [why, ("_reask step=" + String(m.birth_ask.step)) if again else ""])
	m.say(("Still need your birth. " if again else "") + m.birth_ask.start() + " One line works: 1985-03-14 07:30 Lisbon.", now_ms)
	return true


## (gd6 connect, owner: "one click, no long press anywhere"; "Hexy says it in the chat") One mark
## explained: one short line in the chat, and the proof `connect_explain mark=<id> value=<v>`.
static func explain(m: Object, mark: String, value: String, said: String, now_ms: int) -> void:
	m.say(said, now_ms)
	print("hexy proof: connect_explain mark=%s value=%s" % [mark, value.replace(" ", "_")])


## (gd6 connect, owner 2026-11-17) DO TOGETHER: the pair's ONE activity rule (q6/relation.gd
## PairRelation.relate over the dyad's 12-bit pair: the lowest changing line of a XOR b) on the two
## Hexys' figures both phones hold (my X, the friend's advertised figure), so both phones read the
## same. {line 0..5, activity (its id), start: the one-tap act when the port has one ("rhythm" for
## the short rhythm, act_start), else "", peer}; {} with no friend, a figure missing or one figure.
## (owner, build 138: "Do together isn't working") every line's activity starts one act together
## the port has (Spine.TOGETHER), so the handle always starts something on both phones.
const ACTIVITY_START: Dictionary = {"teach_movement": Spine.DOOR_RHYTHM, "joint_observation": Spine.DOOR_SHOT, "short_rhythm": Spine.DOOR_RHYTHM,
	"gentle_cue": Spine.DOOR_RHYTHM, "call_response": Spine.DOOR_SONG, "skill_exchange": Spine.DOOR_SONG}


static func together_rule(m: Object) -> Dictionary:
	var fr: Dictionary = GoalBearing.friend(m.tick)
	var mine: Variant = m.tick.get("X")
	var theirs: Variant = fr.get("hexagram")
	var me: String = my_id(m)
	if fr.is_empty() or not (mine is int) or not (theirs is int) or me == "":
		_together_proof("rule none why=%s" % ("no_friend" if fr.is_empty() else ("no_my_figure" if not (mine is int) else ("no_their_figure" if not (theirs is int) else "no_id"))))
		return {}
	var snap: Dictionary = PairRelation.relate(me, int(mine), String(fr["id"]), int(theirs))
	var line: int = int(snap.get("line", -1))
	var act: String = String(snap.get("activity_id", ""))
	if line < 0 or act == "":
		# (phone 138: both Hexys at figure 0, the same figure has no changing line) the pair's
		# design Moons then pick the line: their kind 0..5 (match.gd's six line relations), else 0
		var kind: int = int(moon_pair(m).get("kind", -1))
		line = kind if kind >= 0 else 0
		act = String(PairRelation.LINE_ACTIVITIES[line]["id"])
		_together_proof("rule fallback why=%s line=%d" % [String(snap.get("status", "")), line])
	return {"line": line, "activity": act, "start": String(ACTIVITY_START.get(act, "")), "peer": String(fr["id"])}


static var _together_said: String = ""
static func _together_proof(what: String) -> void:
	if what != _together_said:
		_together_said = what
		print("hexy proof: connect_together_" + what)


## The acts together, the pair's suggestion first (together_rule's start, from the relation).
## (owner, build 140: "together has to show the 6 options") the six activities of the six lines
## (q6/relation.gd LINE_ACTIVITIES), the pair's suggestion first: [{id, label, start}].
static func together_choices(m: Object) -> Array:
	var first: String = String(together_rule(m).get("activity", ""))
	var out: Array = []
	for a: Dictionary in PairRelation.LINE_ACTIVITIES:
		var row: Dictionary = {"id": String(a["id"]), "label": String(a["id"]).replace("_", " "), "start": String(ACTIVITY_START.get(String(a["id"]), "rhythm"))}
		if row.id == first:
			out.push_front(row)
		else:
			out.append(row)
	return out


## Hexy asks in the chat what to do together; the chips (screen_model._together_chips) answer.
static func ask_together(m: Object, peer: String, now_ms: int) -> void:
	var line_said: String = TOGETHER_ASK % said_name(peer_row(m, peer), peer, m)
	m.set_meta("connect_together_line", line_said)
	m.set_meta("connect_together_peer", peer)
	m.say(line_said, now_ms)
	print("hexy proof: connect_together_ask peer=%s choices=%s" % [peer.left(8), ",".join(together_choices(m).map(func(r): return String(r.id)))])


## A choice tapped: the act together starts with that Hexy invited (the other phone joins with one tap).
static func start_together(m: Object, activity: String, now_ms: int) -> void:
	var peer: String = String(m.get_meta("connect_together_peer", ""))
	var kind: String = String(ACTIVITY_START.get(activity, activity))
	m.set_meta("connect_together_line", "")
	var reply: Dictionary = m.act(Spine.ACT_ACT_START, {"kind": kind, "args": {"peer": peer}})
	print("hexy proof: connect_together_start activity=%s kind=%s peer=%s ok=%s why=%s" % [activity, kind, peer.left(8), str(bool(reply.get("ok", false))), String(reply.get("reason", "")).replace(" ", "_")])
	m.say(("%s: invited." % activity.replace("_", " ")) if bool(reply.get("ok", false)) else String(reply.get("reason", "%s: not now" % kind)), now_ms)


## (gd6 connect) The proof lines of Connect (face_connect.gd prints them once a second).
static func proof_lines(v: Dictionary) -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()
	var fdeg: Variant = (v.get("facing", {}) as Dictionary).get("deg")
	var g: Dictionary = v.get("goal", {}) if v.get("goal") is Dictionary else {}
	var gd: Variant = g.get("deg")
	var st: Variant = g.get("steer")
	var cell: int = int(v.get("bump_cell", -1))
	out.append("connect_radar heading=%s bump=%s goal=%s goal_src=%s steer=%s" % [
		str(int(roundf(float(fdeg)))) if fdeg != null else "none",
		str(cell) if cell >= 0 else "none",
		str(int(roundf(float(gd)))) if gd != null else "none", String(g.get("src", "none")),
		("%.2f" % float(st)) if (st is float or st is int) else "none"])
	var peers: PackedStringArray = PackedStringArray()
	var met: Dictionary = (v.get("metric", {}) as Dictionary).get("marks", {}) if v.get("metric") is Dictionary else {}
	for mk: Variant in v.get("marks", []):
		var id: String = String((mk as Dictionary).get("id", ""))
		var row: Dictionary = met.get(id, {})
		var dm: Variant = row.get("distance_m")
		var br: Variant = row.get("bearing")
		peers.append("%s:%s:%s" % [id.left(8), ("%.1f" % float(dm)) if dm != null else "?", str(int(roundf(float(br)))) if br != null else "?"])
	out.append("connect_peers peers=%s" % (",".join(peers) if not peers.is_empty() else "none"))
	var mp: Dictionary = v.get("moon", {}) if v.get("moon") is Dictionary else {}
	var cr: Dictionary = v.get("cross", {}) if v.get("cross") is Dictionary else {}
	var tr: Dictionary = v.get("together_rule", {}) if v.get("together_rule") is Dictionary else {}
	var gates: PackedStringArray = PackedStringArray()
	for k: String in ["p_sun", "p_earth", "d_sun", "d_earth"]:
		var gv: Variant = cr.get(k)
		gates.append("%s:%s" % [k, ("%d.%d" % [int(gv["king_wen"]), int(gv["line"])]) if gv is Dictionary else "?"])
	var mm: Variant = mp.get("mine")
	var mt: Variant = mp.get("theirs")
	out.append("connect_compat cross=%s moon=%s/%s rel=%s tone=%s friend=%s together=%s" % [",".join(gates),
		("%d.%d" % [int(mm["king_wen"]), int(mm["line"])]) if mm is Dictionary else "?",
		("%d.%d" % [int(mt["king_wen"]), int(mt["line"])]) if mt is Dictionary else "?",
		String(mp.get("rel", "")) if String(mp.get("rel", "")) != "" else "?",
		String(mp.get("tone", "")) if String(mp.get("tone", "")) != "" else "?",
		String(mp.get("friend", "")).left(8) if String(mp.get("friend", "")) != "" else "none",
		String(tr.get("activity", "none")) if not tr.is_empty() else "none"])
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


## (port batch 1) The original radar's geometry for the marks, from ix64-hexy's own radar
## (scripts/integration/radar/radar.gd, carried whole from scripts/social/radar.gd): its
## Radar.plot_all seats every Hexy near exactly as the original dial did -- a peer whose fix and
## ours are placeable at its real bearing (heads-up: bearing - my heading) and log distance, else
## on its proximity class's "direction unknown" ring (touch / room / far), seats spread evenly.
## Returns {rings: the 10 m / 100 m / 1 km rings as fractions of the dial, field: the dial's share
## of the disc, marks: id -> {frac, angle (degrees clockwise from the top), by: "bearing" | "ring"}}.
## `mine_fix` and each mark's "geo" are the original's {lat, lon, acc}; absent, a Hexy sits on its ring.
static func radar_geometry(shown: Array[Dictionary], mine_fix: Dictionary = {}, heading: float = 0.0) -> Dictionary:
	var OrigRadar: GDScript = load(OrigRadar_PATH)
	var all: Dictionary = {}
	var prox: Dictionary = {}
	for mk in shown:
		var id: String = String(mk["id"])
		var f: Variant = mk.get("facing")
		all[id] = {"name": String(mk.get("name", "")), "geo": mk.get("geo"),
			"head": (f as Dictionary).get("deg") if f is Dictionary else null}
		prox[id] = OrigRadar.CLS_ROOM if int(mk.get("slot_hops", mk["hops"])) <= 1 else OrigRadar.CLS_FAR
	var plots: Dictionary = OrigRadar.plot_all(mine_fix, all, prox, RADAR_R_PX, heading)
	var rings: Array = []
	for d in OrigRadar.RING_M:
		rings.append(OrigRadar.log_radius(float(d), RADAR_R_PX) / RADAR_R_PX)
	var marks_out: Dictionary = {}
	for id in plots:
		var p: Dictionary = plots[id]
		var off: Vector2 = p.get("offset", Vector2.ZERO)
		marks_out[id] = {"frac": float(p["radius"]) / RADAR_R_PX,
			"angle": fposmod(rad_to_deg(atan2(off.x, -off.y)), 360.0),
			"by": "bearing" if bool(p["placed"]) and not bool(p["ring"]) else "ring"}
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


## The person card of a touched Hexy holds its name and advertised skills. {} with none touched,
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
	return {"visible": true, "kind": "person", "text": text, "accept": "", "dismiss": "×", "field": false, "why": m.GAPS["card"]}


## The person card only names the peer; its face holds the two handles.
static func accept(_m: Object, _c: Dictionary, _now_ms: int) -> bool:
	return false


## The card's Dismiss for kind "person": nothing to answer, it folds.
static func dismiss(_m: Object, _c: Dictionary, _now_ms: int) -> bool:
	return true


# --- taps --------------------------------------------------------------------------------

## Close the person card without starting or refusing an act on another face.
static func _close(m: Object, _now_ms: int) -> void:
	_put(m, "sel", "")
	m._match_birth_offer = false
	if not m.birth_ask.active():
		m._match_birth_peer = ""


## One tap of this face's ids; `v` is the view of the current state.
static func tap(m: Object, a: Dictionary, _v: Dictionary, now_ms: int) -> Dictionary:
	match String(a.get("do", "")):
		"ring":
			# A hop circle is a reading, not a handle: nothing to say.
			return {}
		"heading":
			var facing: Dictionary = facing_of(m.tick.get("radar_facing"))
			var hd: String = str(int(roundf(float(facing.deg)))) if facing.has("deg") else "none"
			explain(m, "heading_ring", hd, ("Heading ring: you face %s°." % hd) if facing.has("deg") else "Heading ring: no compass yet.", now_ms)
		"metric_ring":
			var rm: int = int(a.get("m", 0))
			var inside: int = 0
			var rg: Variant = together(m).get("ranges")
			if rg is Dictionary:
				for id: Variant in rg:
					var rr: Variant = (rg as Dictionary)[id]
					if rr is Dictionary and ((rr as Dictionary).get("m") is float or (rr as Dictionary).get("m") is int) and float(rr["m"]) <= float(rm):
						inside += 1
			explain(m, "ring_%dm" % rm, str(inside), "%d m ring: %d Hexy inside." % [rm, inside], now_ms)
		"goal":
			var gl: Variant = m.tick.get("goal")
			var gd: Variant = (gl as Dictionary).get("deg") if gl is Dictionary else null
			if gd is float or gd is int:
				var gm: Variant = (gl as Dictionary).get("m")
				explain(m, "goal", str(int(roundf(float(gd)))), "Goal: your friend at %d°%s, by %s." % [int(roundf(float(gd))),
					(", %.1f m" % float(gm)) if (gm is float or gm is int) else "", String((gl as Dictionary).get("src", "?"))], now_ms)
		"gate":
			var gk: String = String(a.get("k", ""))
			var gg: Variant = cross(m).get(gk)
			var gsaid: String = String({"p_sun": "Personality Sun", "p_earth": "Personality Earth", "d_sun": "Design Sun", "d_earth": "Design Earth"}.get(gk, gk))
			if gg is Dictionary:
				explain(m, "gate_" + gk, "%d.%d" % [int(gg["king_wen"]), int(gg["line"])], "%s: gate %d, line %d (%s)." % [gsaid, int(gg["king_wen"]), int(gg["line"]),
					KingWenName.name(int(gg["bits"])).replace("_", " ") if int(gg["bits"]) >= 0 else "?"], now_ms)
			else:
				ask_birth(m, now_ms, "gate")
		"moon":
			var mp: Dictionary = moon_pair(m)
			var which: String = String(a.get("k", "link"))
			var mo: Variant = mp.get(which) if which != "link" else null
			if which == "link":
				if String(mp["rel"]) == "":
					if not ask_birth(m, now_ms, "moon"):
						explain(m, "moon_link", "none", "Moons: tap match to compare.", now_ms)
				else:
					explain(m, "moon_link", String(mp["rel"]), "Design Moons: your line %d, friend's line %d: %s (%s)." % [int(mp["mine"]["line"]), int(mp["theirs"]["line"]), String(mp["rel"]), String(mp["tone"])], now_ms)
			elif mo is Dictionary:
				explain(m, "moon_" + which, "%d.%d" % [int(mo["king_wen"]), int(mo["line"])], "%s design Moon: gate %d, line %d." % ["Your" if which == "mine" else "Friend's", int(mo["king_wen"]), int(mo["line"])], now_ms)
			elif which == "mine":
				ask_birth(m, now_ms, "moon")
			else:
				explain(m, "moon_theirs", "none", "Friend's Moon: tap match to receive it.", now_ms)
		"compat_row":
			var k: int = int(a.get("k", -1))
			if k < 0 or k >= COMPAT_KEYS.size():
				return {}
			var crow: Dictionary = (compat(m)["rows"] as Array)[k]
			var csaid: String = String(COMPAT_SAID[COMPAT_KEYS[k]])
			if String(crow["rel"]) == "":
				if not ask_birth(m, now_ms):
					explain(m, "row_" + COMPAT_KEYS[k], "none", "%s: no match yet." % csaid, now_ms)
			else:
				explain(m, "row_" + COMPAT_KEYS[k], String(crow["rel"]), "%s: %s, %s." % [csaid, String(crow["rel"]), String(crow["tone"])], now_ms)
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
			var pr: Variant = together(m).get("ranges")
			var prm: Variant = ((pr as Dictionary).get(pid) as Dictionary).get("m") if pr is Dictionary and (pr as Dictionary).get(pid) is Dictionary else null
			var dist: String = ("%.1f m" % float(prm)) if (prm is float or prm is int) else "distance unknown"
			# (gd6, owner 2026-11-17) no act row under the radar: Hexy's line carries chat/match/leave chips
			var mrow: Variant = ((_v.get("metric", {}) as Dictionary).get("marks", {}) as Dictionary).get(pid) if _v.get("metric") is Dictionary else null
			if mrow is Dictionary and bool((mrow as Dictionary).get("retry", false)):
				print("hexy proof: connect_peer_tap retry_range peer=%s" % pid.left(8))
				m.act(Spine.ACT_RANGE_RETRY, {"peer": pid})
			var line_said: String = "%s, %s." % [said_name(p, pid, m), dist]
			m.set_meta("connect_peer_line", line_said)
			explain(m, "friend_dot", dist, line_said, now_ms)
			var lits: PackedStringArray = PackedStringArray()
			for c in acts_of(m, p):
				lits.append("%s:%s" % [String(c["act"]), "1" if bool(c["lit"]) else "0"])
			print("hexy proof: connect_peer_chips peer=%s acts=%s" % [pid.left(8), ",".join(lits)])
		"peer_close":
			_close(m, now_ms)
		"range_retry":
			m.act(Spine.ACT_RANGE_RETRY, {"peer": String(a.get("id", ""))})
		"together_rule":
			# (gd6 connect) the pair's activity: its one-tap start when the port has one, else a reading
			var tr: Dictionary = together_rule(m)
			print("hexy proof: connect_together_tap rule=%s start=%s" % [String(tr.get("activity", "none")), String(tr.get("start", ""))])
			if tr.is_empty():
				explain(m, "together", "none", "Do together: tap a Hexy near first.", now_ms)
				return {}
			var act_name: String = String(tr["activity"]).replace("_", " ")
			explain(m, "together", String(tr["activity"]), "Do together: %s, starting %s." % [act_name, String(tr["start"])], now_ms)
			var reply: Dictionary = m.act(Spine.ACT_ACT_START, {"kind": String(tr["start"]), "args": {"peer": String(tr["peer"])}})
			print("hexy proof: connect_together_start kind=%s ok=%s why=%s" % [String(tr["start"]), str(bool(reply.get("ok", false))), String(reply.get("reason", "")).replace(" ", "_")])
			if not bool(reply.get("ok", false)) and String(reply.get("reason", "")) != "":
				m.say(String(reply["reason"]), now_ms)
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
			if String(cell["act"]) == "together":
				ask_together(m, sel, now_ms)
				return {}
			if String(cell["act"]) == "leave":
				# (connect refactor) leave: the chat together ends on both phones, the card closes
				m.act(Spine.ACT_CHAT_LEAVE, {"peer": sel})
				_close(m, now_ms)
				return {}
			if String(cell["act"]) == Spine.DOOR_MATCH:
				var reply: Dictionary = m.act(Spine.ACT_MATCH_TAP, {"peer": sel})
				if String(reply.get("reason", "")) == MatchWish.REASON_NO_FIGURE:
					# (gd6) the offer; with an ask already open it is said again (screen_model)
					m._match_birth_peer = sel
					print("hexy proof: connect_birth_ask why=match_tap")
					m.offer_match_birth(now_ms)
				elif bool(reply.get("ok", false)):
					m.say(MATCH_ASKED, now_ms)
				elif String(reply.get("reason", "")) != "":
					m.say(String(reply.reason), now_ms)
			elif String(cell["reason"]) != "":
				m.say(String(cell["reason"]), now_ms)
			elif String(cell["act"]) == Spine.DOOR_CHAT:
				var reply: Dictionary = m.act(Spine.ACT_TOGETHER_CHAT, {"peer": sel})
				if bool(reply.get("ok", false)):
					m.open_chat(now_ms)
				else:
					m.say(String(reply.get("reason", "")), now_ms)
	return {}
