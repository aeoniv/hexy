extends RefCounted
## (gd6 connect, owner 2026-11-17) THE GOAL: the REAL direction from this phone to a linked
## Hexy, degrees clockwise from true north, or none. Two sources, never a third:
##   gps  both phones hold a fix (mesh geo presence, P2P) and the two fixes are far enough
##        apart, against their own accuracies, for the bearing to be a direction
##        (Geo.bearing_trustworthy); the bearing is the great-circle one (Geo.bearing_deg)
##   ear  the meeting chirp heard by ears at known places (scripts/logic/mesh/ear_array.gd
##        solve_arrivals): a position from three ears or more, or a two-ear bearing only
##        when its mirror is inside its own error (endfire); one ear refuses
## With neither the answer is none and nothing pretends: no goal, no arrow.
## Pure: the tick is handed in, nothing is read from a clock, a sensor or a socket.

const GeoScript = preload("res://scripts/logic/senses/geo.gd")
## (boot weight) the ear array is loaded where it is first used: off the first frame's path.
const EAR_ARRAY_PATH: String = "res://scripts/logic/mesh/ear_array.gd"

const SRC_GPS: String = "gps"
const SRC_EAR: String = "ear"
const SRC_NONE: String = "none"


## The great-circle bearing from `mine` to `theirs` ({lat, lon, acc}), or null when either
## fix is missing or the two sit inside each other's accuracy (no direction left).
static func gps_bearing(mine: Variant, theirs: Variant) -> Variant:
	if not (mine is Dictionary and theirs is Dictionary):
		return null
	if not GeoScript.bearing_trustworthy(mine, theirs):
		return null
	var b: float = GeoScript.bearing_deg(mine, theirs)
	return fposmod(b, 360.0) if b >= 0.0 and is_finite(b) else null


## The bearing of a chirp's source from this phone's ear, or null. `ear`:
##   {self: my ear id, ears: {id: Vector2 metres (x east, y north)},
##    arrivals: {id: seconds on one common clock}, sigmas: {id: seconds}}
static func ear_bearing(ear: Variant) -> Variant:
	if not (ear is Dictionary):
		return null
	var e: Dictionary = ear
	var me: String = String(e.get("self", ""))
	if me == "" or not (e.get("ears") is Dictionary) or not (e.get("arrivals") is Dictionary):
		return null
	var ears: Dictionary = e["ears"]
	if not (ears.get(me) is Vector2):
		return null
	var arr = (load(EAR_ARRAY_PATH) as GDScript).new()
	for id: Variant in ears:
		if ears[id] is Vector2:
			arr.add_ear(String(id), ears[id])
	arr.self_ear = me
	var ans: Dictionary = arr.solve_arrivals(e["arrivals"], e.get("sigmas", {}) if e.get("sigmas") is Dictionary else {})
	if not bool(ans.get("ok", false)):
		return null
	match String(ans.get("what", "")):
		"position":
			if (ans["alt"] as Vector2) != Vector2.ZERO:
				return null  # three ears that cannot choose between two places
			var d: Vector2 = (ans["pos"] as Vector2) - (ears[me] as Vector2)
			if d.length() <= 0.0:
				return null
			return fposmod(rad_to_deg(atan2(d.x, d.y)), 360.0)
		"bearing":
			# two ears: the bearing and its mirror; only one direction when they agree
			var gap: float = absf(wrapf(float(ans["bearing"]) - float(ans["mirror"]), -180.0, 180.0))
			if gap > maxf(float(ans.get("sigma_deg", 0.0)), 1.0):
				return null
			return fposmod(90.0 - float(ans["bearing"]), 360.0)
	return null


## The direction to the Hexy `row` (a tick peer row): {deg, src} or {} when not measurable.
static func peer_bearing(tick: Dictionary, row: Dictionary) -> Dictionary:
	var g: Variant = gps_bearing(tick.get("geo"), row.get("geo"))
	if g != null:
		return {"deg": float(g), "src": SRC_GPS}
	var tg: Variant = tick.get("together")
	var ears: Variant = (tg as Dictionary).get("ears") if tg is Dictionary else null
	var e: Variant = ear_bearing((ears as Dictionary).get(String(row.get("id", ""))) if ears is Dictionary else null)
	if e != null:
		return {"deg": float(e), "src": SRC_EAR}
	return {}


## Metres to the Hexy `row`: the chirp's round when it landed, else the two GPS fixes, else null.
static func peer_metres(tick: Dictionary, row: Dictionary) -> Variant:
	var tg: Variant = tick.get("together")
	var ranges: Variant = (tg as Dictionary).get("ranges") if tg is Dictionary else null
	var r: Variant = (ranges as Dictionary).get(String(row.get("id", ""))) if ranges is Dictionary else null
	if r is Dictionary and ((r as Dictionary).get("m") is float or (r as Dictionary).get("m") is int):
		return float((r as Dictionary)["m"])
	var mine: Variant = tick.get("geo")
	var theirs: Variant = row.get("geo")
	if GeoScript.is_placeable(mine) and GeoScript.is_placeable(theirs):
		var d: float = GeoScript.distance_m(mine, theirs)
		return d if d >= 0.0 else null
	return null


## The linked friend: the nearest Hexy heard directly and linked (by metres when known, else the
## first by id). {} with none.
static func friend(tick: Dictionary) -> Dictionary:
	var peers: Variant = tick.get("peers")
	if not (peers is Array):
		return {}
	var best: Dictionary = {}
	var best_m: float = INF
	for p: Variant in peers:
		if not (p is Dictionary) or (p as Dictionary).get("direct") != true or (p as Dictionary).get("linked") != true:
			continue
		if String((p as Dictionary).get("id", "")) == "":
			continue
		var m: Variant = peer_metres(tick, p)
		var mf: float = float(m) if m != null else INF
		if best.is_empty() or mf < best_m:
			best = p
			best_m = mf
	return best


## The goal of this tick: {id, deg (or null), src, m (or null)}; id "" with no friend.
static func goal(tick: Dictionary) -> Dictionary:
	var f: Dictionary = friend(tick)
	if f.is_empty():
		return {"id": "", "deg": null, "src": SRC_NONE, "m": null}
	var b: Dictionary = peer_bearing(tick, f)
	return {"id": String(f["id"]), "deg": b.get("deg"), "src": String(b.get("src", SRC_NONE)), "m": peer_metres(tick, f)}
