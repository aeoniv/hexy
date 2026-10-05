extends RefCounted
## 02 LIVE

static var STATE: Dictionary = {"open_source": -1, "pan": Vector2.ZERO}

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
	"sight": ["camera", "no line yet", "only during a shared shot"],
	"sound": ["microphone", "no line yet", "only during a sound skill or a shared act"],
	"body": ["motion and compass", "the brain", "always on"],
	"place": ["coarse place", "seeking", "only to tell a place never visited; no place leaves the phone"],
	"people": ["the mesh", "company", "always on, by itself"],
	"prompt": ["the typed chat", "no line", "while the person types"],
}

const TAPS: PackedStringArray = ["tile", "bar", "install", "source", "close_source", "addon", "jump", "pan"]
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
			"title": t["title"], "angle": t["angle"], "line": i + 1, "key": key,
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
		
	return {
		"kind": "hexagon", 
		"tiles": tiles, 
		"absent": not any, 
		"line": line, 
		"button": button, 
		"jump": 1,
		"not_granted": not_granted, 
		"open_source": STATE["open_source"],
		"pan": STATE["pan"],
		"download": download_tick
	}

static func tap(m: Object, a: Dictionary, v: Dictionary, now_ms: int) -> Dictionary:
	match String(a.get("do", "")):
		"source":
			var i: int = int(a["i"])
			var t: Dictionary = (v["tiles"] as Array)[i]
			if String(t["permission"]) in ["denied", "asked", "unknown"]:
				return m.face_tap({"do": "allow"}, now_ms)
			STATE["open_source"] = i
			STATE["pan"] = Vector2.ZERO
		"close_source":
			STATE["open_source"] = -1
			STATE["pan"] = Vector2.ZERO
		"addon":
			var name: String = String(a.get("name", ""))
			var source: int = int(STATE["open_source"])
			if source >= 0:
				for row: Dictionary in (v["tiles"][source]["addons"] as Array):
					if String(row.get("id", "")) == name:
						var state: String = "on" if bool(row.get("on", false)) else "off"
						var why: String = "" if row.get("why") == null else String(row["why"])
						m.say("%s: %s%s" % [name, state, " · " + why if why != "" else ""], now_ms)
						break
		"jump":
			m.go(int(a["n"]), now_ms)
		"pan":
			STATE["pan"] += Vector2(float(a["dx"]), float(a["dy"]))
	return {}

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
