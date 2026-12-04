extends RefCounted
const Spine = preload("res://scripts/logic/floor/spine.gd")
## 02 LIVE

static var STATE: Dictionary = {"open_source": -1}

const TILES: Array[Dictionary] = [
	{"icon": "👁️", "title": "Sight", "angle": 210},
	{"icon": "🎙️", "title": "Sound", "angle": 150},
	{"icon": "🧍", "title": "Body", "angle": 90},
	{"icon": "📍", "title": "Place", "angle": 30},
	{"icon": "🌐", "title": "People", "angle": 330},
	{"icon": "⌨", "title": "Prompt", "angle": 270, "fixed": true},
]

const NO_SENSE_YET: String = "no sense granted yet: Allow all is on 01"
const NO_SENSE_READING: String = "no sense reading yet"
const TO_HEXY: String = "01 Hexy"
const TILE_FEEDS: Dictionary = {
	Spine.SENSE_SIGHT: ["camera", "no line yet", "only during a shared shot"],
	Spine.SENSE_SOUND: ["microphone", "no line yet", "only during a sound skill or a shared act"],
	Spine.SENSE_BODY: ["motion and compass", "the brain", "always on"],
	Spine.SENSE_PLACE: ["coarse place", "seeking", "only to tell a place never visited; no place leaves the phone"],
	Spine.SENSE_PEOPLE: ["the mesh", "company", "always on, by itself"],
	Spine.SENSE_PROMPT: ["the typed chat", "no line", "while the person types"],
}

const TAPS: PackedStringArray = ["tile", "bar", "install", "source", "close_source", "addon", "addon_file", "body_sense"]
const CARDS: PackedStringArray = []

static func view(m: Object) -> Dictionary:
	var sig: Array = m.human_signals()
	var grants: Dictionary = m._dict("grants")
	var perms: Dictionary = m._dict("permissions")
	var addons_tick: Array = m.tick.get("addons", [])
	var download_tick: Dictionary = m.tick.get("download", {})
	
	var tiles: Array[Dictionary] = []
	var not_granted: PackedStringArray = PackedStringArray()
	var any: bool = false

	for i in range(6):
		var t: Dictionary = TILES[i]
		var key: String = m.SENSE_KEYS[i]
		var fixed: bool = t.get("fixed", false)
		var v: Variant = m._signal_value(sig[i])
		var g: Variant = grants.get(key)
		var perm: String = String(perms.get(key, ""))
		var why: String = m._human_why(i)
		
		var source_addons = []
		for a in addons_tick:
			if a.get("source") == key:
				source_addons.append(a)
		
		var has_addon = not source_addons.is_empty()
		
		var level: float = clampf(float(v), 0.0, 1.0) if v != null else 0.0
		if fixed:
			level = maxf(m.typing, level)
			
		if v != null or (fixed and m.typing > 0.0):
			any = true
			
		if g == false:
			not_granted.append(key)
			
		var status: String = "live"
		var foot: String = ""
		if v != null:
			foot = "%.1f" % float(v)
		elif perm == "denied":
			status = "denied"
			foot = m.DENIED
		elif perm == "asked":
			status = "asked"
			foot = "asked"
		elif perm == "no reader":
			status = "none"
			foot = "no reader in this build" if g == null and key == "sight" else "no reader on this device"
		elif perm == "unknown":
			status = "unknown"
			foot = "unknown"
		else:
			status = "why"
			foot = _short_why(why, g)

		tiles.append({
			"title": t["title"], "icon": t["icon"], "need": null, "on": v != null or (fixed and m.typing > 0.0), "angle": t["angle"], "line": i + 1, "key": key,
			"fixed": fixed, "level": level, "value": v, "grant": g,
			"permission": perm, "has_addon": has_addon, "addons": source_addons,
			"status": status, "why": why, "hint": foot, "foot": foot
		})

	var line: String = ""
	var button: String = ""
	if not any:
		var never: bool = bool(m._dict("allow_all").get("due", false))
		line = NO_SENSE_YET if never else NO_SENSE_READING
		button = TO_HEXY if never else ""
		
	# (sh1) The creature, drawn only on this face: the brain's figure (tick X), its
	# moving line (the judgement's k; Pacing is not wired to the lines yet), the
	# growth phase (growth_gates: 1 = EGG shows the rhombic dodecahedron shell).
	var gr: Variant = m.tick.get("growth")
	var phase: Variant = (gr as Dictionary).get("phase") if gr is Dictionary else null
	var kk: Variant = m.tick.get("k")
	var brain: Dictionary = {"figure": m.tick["X"] if m.tick.get("X") is int else null,
		"moving": int(kk) - 1 if kk is int or kk is float else -1,
		"phase": int(phase) if phase is int or phase is float else null,
		"heading": m.tick.get("heading"), "curl": m.tick.get("curl"),
		"number": m.tick.get("number_X"), "name": m.tick.get("name_X")}
	return {
		"kind": "hexagon", "brain": brain,
		"tiles": tiles, 
		"absent": not any, 
		"line": line, 
		"button": button, 
		"jump": 1,
		"not_granted": not_granted,
		"denied": tiles.filter(func(row): return row.permission == "denied").map(func(row): return row.key),
		"why": NO_SENSE_READING if not any else "",
		"open_source": STATE["open_source"],
		"pan": Vector2.ZERO, # Pinned compatibility key; the face owns the only offset.
		"download": download_tick,
		"body": body_view(m),
	}


## (lb1 fix) Whether the body sense is on: this model's own tap turned it on,
## or the tick says so.
static func _body_on(m: Object) -> bool:
	var b: Variant = m.tick.get("body")
	return bool(m.get_meta("live_body_tapped", false)) or (b is Dictionary and bool((b as Dictionary).get("on", false)))


## (lb1 fix) The cube left Live (screen_model._set_state_from, and every tick on
## another face): the front camera is let go. It starts again only from the
## ring's tap on Live (the ring then reads dashed, off).
static func left(m: Object, _now_ms: int) -> void:
	if not _body_on(m):
		return
	m.set_meta("live_body_tapped", false)
	m.act(Spine.ACT_BODY_SENSE, {"on": false})


## (lb1) 02 LIVE = BODY (owner 2026-10-17): the tick's body reading
## (scripts/integration/body_live.gd view) as the face draws it: the switch,
## the two words and their points while it reads, why not, the near Hexy's.
## With no reading in the tick: off, nothing heard.
static func body_view(m: Object) -> Dictionary:
	var b: Variant = m.tick.get("body")
	var out: Dictionary = {"on": false, "why": "", "peer": {}}
	if b is Dictionary:
		out["on"] = bool((b as Dictionary).get("on", false))
		out["why"] = String((b as Dictionary).get("why", ""))
		out["peer"] = (b as Dictionary).get("peer", {}) if (b as Dictionary).get("peer") is Dictionary else {}
		for k: String in ["posture", "mood", "conf", "lines"]:
			if (b as Dictionary).has(k):
				out[k] = (b as Dictionary)[k]
	return out

static func tap(m: Object, a: Dictionary, v: Dictionary, now_ms: int) -> Dictionary:
	match String(a.get("do", "")):
		"tile":
			var t: Dictionary = (v["tiles"] as Array)[int(a["i"])]
			if bool(t["fixed"]):
				return {"focus_prompt": true}
			if String(t["status"]) == "denied":
				# Android's page for the app (a native door); the line names the state.
				m.act("open_settings")
			m.say(tile_line(m, int(a["i"])), now_ms)
		"bar":
			var t2: Dictionary = (v["tiles"] as Array)[int(a["i"])]
			var th: Variant = m.tick.get("human_theta")
			m.say("%s: — (%s)" % [String(t2["title"]).to_lower(), String(t2["why"]) if String(t2["why"]) != "" else "no reading"] if t2["value"] == null
				else "%s = %.1f vs θ %s" % [t2["title"], float(t2["value"]), str(th) if th != null else "—"], now_ms)
		"install":
			m.go(6, now_ms)
			m.say("no Hexy near to give an add-on", now_ms)
		"source":
			var i: int = int(a["i"])
			var t: Dictionary = (v["tiles"] as Array)[i]
			if String(t["permission"]) in ["denied", "asked", "unknown"]:
				m.allow_offered = true
				m.allow_folded = false
				return {}
			STATE["open_source"] = i
		"close_source":
			STATE["open_source"] = -1
		"body_sense":
			# (lb1) The one handle: the front-camera body sense on or off. A camera
			# never asked for offers Allow all (the one requester); a refusal says why.
			var perm: String = String(m._dict("permissions").get(Spine.SENSE_SIGHT, ""))
			var turned: Dictionary = m.act(Spine.ACT_BODY_SENSE, {"on": not _body_on(m)})
			m.set_meta("live_body_tapped", bool(turned.get("ok", false)) and bool(turned.get("on", false)))
			if not bool(turned.get("ok", false)):
				if perm == "unknown":
					m.allow_offered = true
					m.allow_folded = false
				m.say(String(turned.get("reason", "")) if String(turned.get("reason", "")) != "" else "the body sense did not start", now_ms)
		"addon_file":
			# (ad2) The phone's own add-on files (the inbox): checked, installed; the lines come from the share.
			m.act("addon_install_file")
		"addon":
			var name: String = String(a.get("name", ""))
			var source: int = int(STATE["open_source"])
			if source >= 0:
				for row: Dictionary in (v["tiles"][source]["addons"] as Array):
					if String(row.get("id", "")) == name and bool(row.get("offer", false)):
						# (ad2) An add-on a Hexy near offers: the tap asks for it; the lines come from the share.
						m.act("addon_request", {"hash": String(row.get("hash", ""))})
						break
					if String(row.get("id", "")) == name:
						var state: String = "on" if bool(row.get("on", false)) else "off"
						var why: String = "" if row.get("why") == null else String(row["why"])
						m.say("%s: %s%s" % [name, state, " · " + why if why != "" else ""], now_ms)
						break
	return {}

static func _learn_needs_body(m: Object) -> bool:
	if (int(m.state) == 3 or int(m.state) == 4) and bool(load("res://scripts/integration/model/practice_ring.gd").wants_body(m)):
		return true  # (b205b) Teach's stance, Learn's mirror
	if int(m.state) != 4:
		return false
	if bool((load("res://scripts/integration/model/learn_board.gd") as GDScript).wants_body(m)):
		return true
	var gs: Variant = m.get_meta("gesture_skill") if m.has_meta("gesture_skill") else null
	return gs != null and (gs as Object).has_method("learning") and bool((gs as Object).call("learning"))


## Bytes change every tick; words change only with the download's stage or failure.
static func tick(m: Object, now_ms: int) -> bool:
	# (lb1 fix) The camera reads only while Live is in front: on any other face it is let go.
	# (b204, owner: "body gestures are never learned, always not detected pose") Learn's rounds
	# (a new gesture or pose, a sign pose practised on the board, a form running) need the camera
	# too: this let it go one tick after Learn lit it (body_off by live.gd tick, Fold b204)
	if int(m.state) != 2 and _body_on(m) and not _learn_needs_body(m):
		left(m, now_ms)
	# (lb1) A body sense that stopped on its own (a denial, the camera lost) says why once.
	var bv: Variant = m.tick.get("body")
	var body_why: String = String((bv as Dictionary).get("why", "")) if bv is Dictionary else ""
	var was_on: bool = bool(m.get_meta("live_body_on", false))
	var now_on: bool = bv is Dictionary and bool((bv as Dictionary).get("on", false))
	m.set_meta("live_body_on", now_on)
	# (lb1 fix 2) The tap's own "on" bridges only to the next tick: from here the tick
	# is the truth, so a camera stopped without a tap (a pause, a denial, a loss)
	# reads off and the next tap starts it.
	m.set_meta("live_body_tapped", false)
	if was_on and not now_on and body_why != "":
		m.say(body_why, now_ms)
	var d: Dictionary = m._dict("download")
	var state: String = String(d.get("state", "idle"))
	var reason: String = str(d.get("reason", "")) if d.get("reason") != null else ""
	var key: Array = [d.get("pack"), state, reason if state == "failed" else ""]
	if m.get_meta("live_download", []) == key:
		return false
	m.set_meta("live_download", key)
	if state == "idle":
		return false
	var pack: String = str(d.get("pack")) if d.get("pack") != null else ""
	var words: String = "started" if state == "downloading" else state
	# (bg2) the download's state shows on its chip; its words go to the log road.
	m.log_line(("%s download: " % pack if pack != "" else "") + "%s%s" % [words, ": " + reason if state == "failed" and reason != "" else ""])
	return true

static func card(_m: Object) -> Dictionary:
	return {}


## A tile's tap line (AC-S03): '{source}: {last reading} · feeds {lines} ·
## {always on | only during ...}', or why it reads nothing.
static func tile_line(m: Object, i: int) -> String:
	var t: Dictionary = (view(m)["tiles"] as Array)[i]
	var key: String = String(t["key"])
	var f: Array = TILE_FEEDS.get(key, [key, "—", ""]).duplicate()
	var feeds: PackedStringArray = PackedStringArray()
	var rows: Array = m._list("line_tiles")
	if rows.is_empty(): rows = m.STRUTS
	for row: Dictionary in rows:
		if key in row.get("sources", []): feeds.append(String(row.key))
	f[1] = ", ".join(feeds) if not feeds.is_empty() else "no line"
	var reading: String = ""
	match String(t["status"]):
		"live":
			reading = _reading_words(key, float(t["value"]))
		"denied":
			return "%s: %s" % [String(t["title"]).to_lower(), m.DENIED]
		"unknown":
			return "%s: unknown · Allow all is on 01" % String(t["title"]).to_lower()
		"asked":
			return "%s: %s" % [String(t["title"]).to_lower(), String(t["why"])]
		"none":
			reading = String(t["foot"])
		_:
			reading = String(t["why"]) if String(t["why"]) != "" else "no reading"
	return "%s: %s · feeds %s · %s" % [f[0], reading, f[1], f[2]]


## A live reading in the tile's own words.
static func _reading_words(key: String, v: float) -> String:
	match key:
		"place":
			return "a place never visited" if v >= 0.5 else "a place visited before"
		"body":
			return "moving %.1f" % v if v >= 0.5 else "still %.1f" % v
	return "%.1f" % v


## The few words a tile shows for its reason.
static func _short_why(why: String, grant: Variant) -> String:
	if why == "":
		return "—"
	if grant == null:
		return "not in build"
	if why.begins_with("closed"):
		return "closed"
	if why.contains("no coarse fix"):
		return "no fix yet"
	if why.contains("Allow all") or why.contains("not allowed") or why.contains("denied"):
		return "allow"
	if why.contains("stale"):
		return "stale"
	return "no reading"
