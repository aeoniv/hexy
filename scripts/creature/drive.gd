extends RefCounted
## THE CREATURE'S DRIVE: each input the original fed from its own brain and
## senses, read here from the port's tick instead (nothing of the original's
## brain or senses is carried). One map, one place; a value the tick does not
## hold is null and the mechanic it feeds holds still.
##
##   original input (file:line)                     port value (tick key)
##   hexagram_bits  (creature.gd 288-296)           lines: X bit i, only for a fed line
##   strut_fresh_mask (app.gd 1819)                 lines: null for a line not fed
##   moving_line    (creature.gd 296, first bit)    k - 1 (the changing line), -1 none
##   octopamine     (creature.gd 129)               levels[2], arousal (octopamine cells)
##   dopamine       (creature.gd 130)               levels[0], reward (dopamine cells)
##   dfb / gaba sleep (creature.gd 131)             levels[3], calm (serotonin cells)
##   curl           (creature.gd 132, giant fibre)  curl (the port's giant fibre)
##   heading_rad    (creature.gd 128)               heading (degrees, while a bearing reaches the brain)
##   accel          (hexy_character_3d.gd 1196)     gravity (the gated motion sample, m/s^2)
##   stillness dwell (hud3.gd 1301, 1492-1502)      steps.last: seconds since the last step over the
##                                                  original's span CIVIL_FIRE_THRESHOLD 2.5 s
##                                                  (hud3.gd 128); steps.last is ms on the one clock
##                                                  (senses.gd 612-615: Clock.the().ticks_ms(), the
##                                                  ring's clock), null past the 10 s window (steps.gd 126-131)
##   (mc1) lean_bearing (port only)                  together_chat.bearing: the angle 05's glance draws the
##                                                  Hexy near at (degrees clockwise from the top); the body
##                                                  leans toward it, BEARING_LEAN of a full tilt, added to
##                                                  the phone's tilt and the sum bounded to one g
##   is_thinking    (app.gd 1790-1794)              chat.answering
##   State (hexy_character_3d.gd 36: default IDLE; set only by the sheet's buttons,
##          hexy_character_sheet.gd 239-242, so the original has no thresholds):
##          ALERT  curl > 0.001, the original's own startle cut (creature_ball_3d.gd 512)
##          WALK   a step cadence present (the step detector's own gate)
##          SLEEP  the calm line on (>= 0.5, lines.gd OPEN), the arousal line off and
##                 no step cadence (the port's own lines; the original's 0.35 slept too often)
##          IDLE   otherwise (the original's default); SQUAT has no source and is not driven
##   walk_speed     (hexy_character_3d.gd 104)      2.4 x cadence / 288: one gait cycle is two steps
##                                                  (left at phi, right at phi + PI, orig 621-629), so the
##                                                  original's default 2.4 cycles a second is 288 steps a
##                                                  minute; at that cadence the port walks at exactly 2.4
##   breathing_rate (hexy_character_3d.gd 105)      lerp(1.2, 3.8, octopamine), the brain's breath
## (cl2, build 538: the A22's launch to first tick is dominated by parsing the main scene's script
## closure) the character's 3D chain is not loaded for four numbers: the pose enum of
## hexy_character_3d.gd State { IDLE, WALK, SQUAT, ALERT, SLEEP }, held equal by test_boot_weight.
const STATE_IDLE: int = 0
const STATE_WALK: int = 1
const STATE_ALERT: int = 3
const STATE_SLEEP: int = 4
## Orig hud3.gd 128 / pacing.gd 23: the stillness span, seconds.
const CIVIL_FIRE_S: float = 2.5
## Orig hexy_character_3d.gd 104 and its cadence (two steps a gait cycle).
const WALK_SPEED: float = 2.4
const WALK_CADENCE: float = 2.4 * 2.0 * 60.0
## Orig creature_ball_3d.gd 512 and 767.
const STARTLE_CUT: float = 0.001
## The port's own line threshold (lines.gd OPEN): SLEEP needs calm on, arousal off.
const LINE_OPEN: float = 0.5
## (mc1) The bearing lean: a fraction of the full tilt (the body's own lean
## reads gravity / 9.81, clamped to 1), and the bound of tilt plus bearing.
const BEARING_LEAN: float = 0.35
const G: float = 9.81


## (mc1) The tick's lean bearing (degrees) or null: the Hexy asked about or chatted with.
## (connect refactor, owner 2026-11-09) else the closest Hexy near with a measured distance and a
## compass: toward where its phone points against mine (near_lean); nobody near: null.
static func lean_bearing(tick: Dictionary) -> Variant:
	var tc: Variant = tick.get("together_chat")
	if not tc is Dictionary:
		var near: Dictionary = near_lean(tick)
		return near.get("bearing") if not near.is_empty() else null
	var b: Variant = (tc as Dictionary).get("bearing")
	if not (b is float or b is int) or not is_finite(float(b)):
		return null
	if (tc as Dictionary).get("since_ms") == null and (tc as Dictionary).get("asking") != true:
		var near2: Dictionary = near_lean(tick)
		return near2.get("bearing") if not near2.is_empty() else null
	return float(b)


## The closest Hexy near with a chirp distance (together.ranges) and a compass on both phones:
## {id, bearing (its compass minus mine, degrees), m, scale (1 at 0.5 m or closer, 0.2 at 10 m)}.
static var _lean_said: String = ""
static func near_lean(tick: Dictionary) -> Dictionary:
	var tg: Variant = tick.get("together")
	var ranges: Variant = (tg as Dictionary).get("ranges") if tg is Dictionary else null
	var mine: Variant = (tick.get("radar_facing", {}) as Dictionary).get("deg") if tick.get("radar_facing") is Dictionary else null
	if not (ranges is Dictionary) or not (mine is float or mine is int) or not (tick.get("peers") is Array):
		return {}
	var best: Dictionary = {}
	for p: Variant in tick.get("peers"):
		if not (p is Dictionary) or (p as Dictionary).get("direct") != true:
			continue
		var id: String = String((p as Dictionary).get("id", ""))
		var r: Variant = (ranges as Dictionary).get(id)
		var f: Variant = (p as Dictionary).get("facing")
		var deg: Variant = (f as Dictionary).get("deg") if f is Dictionary else null
		if not (r is Dictionary) or not (deg is float or deg is int):
			continue
		var m: float = float((r as Dictionary).get("m", INF))
		if best.is_empty() or m < float(best["m"]):
			best = {"id": id, "bearing": fposmod(float(deg) - float(mine), 360.0), "m": m,
				"scale": clampf(0.5 / maxf(0.5, m), 0.2, 1.0)}
	if not best.is_empty():
		var said: String = "%d %s" % [int(roundf(float(best["bearing"]))), String(best["id"]).left(8)]
		if said != _lean_said:
			_lean_said = said
			print("hexy drawn: creature_lean %d to=%s" % [int(roundf(float(best["bearing"]))), String(best["id"]).left(8)])
	return best


## (mc1) The tilt and the bearing lean added, bounded: the gravity the body
## reads. Null only when neither is held. Across x (right) and z (toward the top).
static func _lean_scale(tick: Dictionary) -> float:
	var tc: Variant = tick.get("together_chat")
	if tc is Dictionary and ((tc as Dictionary).get("since_ms") != null or (tc as Dictionary).get("asking") == true):
		return 1.0
	var near: Dictionary = near_lean(tick)
	return float(near.get("scale", 1.0))


static func leaned(grav: Variant, bearing: Variant, scale: float = 1.0) -> Variant:
	if bearing == null:
		return grav if grav is Vector3 else null
	var g: Vector3 = grav if grav is Vector3 else Vector3.ZERO
	var r: float = deg_to_rad(float(bearing))
	var flat: Vector2 = Vector2(g.x, g.z) + Vector2(sin(r), -cos(r)) * BEARING_LEAN * G * scale
	flat = flat.limit_length(G)
	return Vector3(flat.x, g.y, flat.y)


## The six struts: on/off for a line some act has fed, else null (a seeded,
## unfed level is never shown as a known length).
static func lines(tick: Dictionary) -> Array:
	var out: Array = [null, null, null, null, null, null]
	var bits: Variant = tick.get("X")
	var fed: Array = tick.get("fed", [])
	var values: Array = tick.get("needs", [])
	if bool(tick.get("mock", false)) or bits == null:
		return out
	for i in range(6):
		if i < fed.size() and fed[i] == true and i < values.size() and values[i] != null:
			out[i] = ((int(bits) >> i) & 1) == 1
	return out


static func _level(tick: Dictionary, i: int) -> Variant:
	var levels: Variant = tick.get("levels")
	if not levels is Array or i >= (levels as Array).size():
		return null
	var v: Variant = levels[i]
	return clampf(float(v), 0.0, 1.0) if (v is float or v is int) else null


## The whole drive for one tick at `now_ms`.
static func of(tick: Dictionary, now_ms: int) -> Dictionary:
	var oa: Variant = _level(tick, 2)
	var da: Variant = _level(tick, 0)
	var calm: Variant = _level(tick, 3)
	var curl_v: Variant = tick.get("curl")
	var curl: float = clampf(float(curl_v), 0.0, 1.0) if (curl_v is float or curl_v is int) else 0.0
	var k: Variant = tick.get("k")
	var moving: int = int(k) - 1 if (k is int or k is float) and int(k) >= 1 and int(k) <= 6 else -1
	var heading: Variant = tick.get("heading")
	# (connect refactor) a Hexy near: the creature turns toward its blip; nobody near: its brain
	var near: Dictionary = near_lean(tick)
	if not near.is_empty():
		heading = float(near["bearing"])
	var grav: Variant = tick.get("gravity")
	var steps: Dictionary = tick.get("steps", {}) if tick.get("steps") is Dictionary else {}
	var cadence: Variant = steps.get("cadence")
	var last_step: Variant = steps.get("last")
	var dwell: Variant = null
	if (last_step is int or last_step is float) and now_ms >= int(last_step):
		dwell = clampf(float(now_ms - int(last_step)) / 1000.0 / CIVIL_FIRE_S, 0.0, 1.0)
	var chat: Dictionary = tick.get("chat", {}) if tick.get("chat") is Dictionary else {}
	var walking: bool = (cadence is float or cadence is int) and float(cadence) > 0.0
	return {
		"lines": lines(tick),
		"moving": moving,
		"octopamine": oa,
		"dopamine": da,
		"calm": calm,
		"curl": curl,
		"heading": deg_to_rad(float(heading)) if (heading is float or heading is int) else null,
		"gravity": leaned(grav, lean_bearing(tick), _lean_scale(tick)),
		"lean_bearing": lean_bearing(tick),
		"dwell": dwell,
		"thinking": bool(chat.get("answering", false)),
		"state": state_of(walking, curl, calm, oa),
		"walk_speed": WALK_SPEED * float(cadence) / WALK_CADENCE if walking else 0.0,
		"breathing_rate": lerpf(1.2, 3.8, float(oa)) if oa != null else null,
	}


## (vs1) The scrub input: the Hexy dial's finger on a figure of the creature's
## day (ui/dials_band.gd road, the journal's lived periods). Its six lines
## stand in for the tick's struts while it is held, every line known (the
## period was lived); the rest of the drive stays the tick's. null: the drive
## as it is.
static func scrubbed(d: Dictionary, bits: Variant) -> Dictionary:
	if not (bits is int or bits is float):
		return d
	var out: Dictionary = d.duplicate()
	var lines_now: Array = []
	for i in range(6):
		lines_now.append(((int(bits) >> i) & 1) == 1)
	out["lines"] = lines_now
	return out


## The gait (see the table above).
static func state_of(walking: bool, curl: float, calm: Variant, arousal: Variant = null) -> int:
	if curl > STARTLE_CUT:
		return STATE_ALERT
	if walking:
		return STATE_WALK
	if calm != null and arousal != null and float(calm) >= LINE_OPEN and float(arousal) < LINE_OPEN:
		return STATE_SLEEP
	return STATE_IDLE
