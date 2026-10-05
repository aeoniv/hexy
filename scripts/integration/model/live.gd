extends RefCounted
## 02 LIVE, the six add-ons: the view (the hexagon of tiles), the tap lines and
## the taps of the second state. Moved whole out of the screen model
## (wire-s): no state of its own, every function takes the host model `m`.

## interface.addons.items: the six tiles of 02, one per human line.
const TILES: Array[Dictionary] = [
	{"icon": "👁️", "title": "Sight", "angle": 210},
	{"icon": "🎙️", "title": "Sound", "angle": 150},
	{"icon": "🧍", "title": "Body", "angle": 90},
	{"icon": "📍", "title": "Place", "angle": 30},
	{"icon": "🌐", "title": "People nearby", "angle": 330},
	{"icon": "⌨", "title": "Prompt", "angle": 270, "fixed": true},
]

## (B3) The prototype's empty 02 when no sense was ever granted, and its jump
## to 01 where Allow all lives (interface.json core.jump).
const NO_SENSE_YET: String = "no sense granted yet: Allow all is on 01"
const NO_SENSE_READING: String = "no sense reading yet"
const TO_HEXY: String = "01 Hexy"
## The words of each sense's tile tap (AC-S03: '{source}: {last reading} ·
## feeds {lines} · {always on | only during ...}'), by add-on key.
const TILE_FEEDS: Dictionary = {
	"sight": ["camera", "no line yet", "only during a shared shot"],
	"sound": ["microphone", "no line yet", "only during a sound skill or a shared act"],
	"body": ["motion and compass", "the brain", "always on"],
	"place": ["coarse place", "seeking", "only to tell a place never visited; no place leaves the phone"],
	"people": ["the mesh", "company", "always on, by itself"],
	"prompt": ["the typed chat", "no line", "while the person types"],
}

## The tap ids this face answers (the model sends each id to the one file that lists it).
const TAPS: PackedStringArray = ["tile", "bar", "install"]
## The card kinds whose accept / dismiss this face answers (none).
const CARDS: PackedStringArray = []


## 02 hexagon (B3): the six tiles the prototype draws, each with its bar and
## its foot: a live reading (the bar and its value), "denied: open Settings"
## (asked, not granted: a tap opens Android's page), "no reader in this
## build", "unknown" (not granted, no Allow all tap on record: Allow all on
## 01; the OS's history is not known here), or the backend's few words
## ("closed": the microphone outside a sound skill or a shared act). No Allow
## all here: with no sense ever granted the centre says so and jumps to 01.
static func view(m: Object) -> Dictionary:
	var sig: Array = m.human_signals()
	var grants: Dictionary = m._dict("grants")
	var perms: Dictionary = m._dict("permissions")
	var tiles: Array[Dictionary] = []
	var not_granted: PackedStringArray = PackedStringArray()
	var denied: PackedStringArray = PackedStringArray()
	var any: bool = false
	for i in range(6):
		var t: Dictionary = TILES[i]
		var key: String = m.SENSE_KEYS[i]
		var fixed: bool = t.get("fixed", false)
		var v: Variant = m._signal_value(sig[i])
		var g: Variant = grants.get(key)
		var perm: String = String(perms.get(key, ""))
		var why: String = m._human_why(i)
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
		if g == false:
			not_granted.append(key)
		if status == "denied":
			denied.append(key)
		if v != null and not fixed:
			any = true  # the prompt always reads (0 while nobody types): not a sense
		var level: float = clampf(float(v), 0.0, 1.0) if v != null else 0.0
		if fixed:
			level = maxf(m.typing, level)
		tiles.append({"icon": t["icon"], "title": t["title"], "angle": t["angle"], "line": i + 1, "need": m.STRUTS[i]["need"],
			"key": key, "fixed": fixed, "on": v != null or (fixed and g == true), "level": level, "value": v, "grant": g,
			"permission": perm, "status": status, "why": why, "hint": foot, "foot": foot})
	var line: String = ""
	var button: String = ""
	if not any:
		var never: bool = bool(m._dict("allow_all").get("due", false))
		line = NO_SENSE_YET if never else NO_SENSE_READING
		button = TO_HEXY if never else ""
	return {"kind": "hexagon", "tiles": tiles, "absent": not any, "line": line, "button": button, "jump": 1,
		"not_granted": not_granted, "denied": denied, "why": "" if any else m.GAPS["addon_lines"]}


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


## 02 has no card of its own.
static func card(_m: Object) -> Dictionary:
	return {}


## One tap of this face's ids; `v` is the view of the current state.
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
	return {}
