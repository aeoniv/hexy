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
##   stillness dwell (hud3.gd 1301)                 steps.last: a minute since the last step = 1
##   is_thinking    (app.gd 1790-1794)              chat.answering
##   State WALK..SLEEP (sheet buttons 239-242)      steps.cadence, curl, calm, arousal, vitality
##   walk_speed     (hexy_character_3d.gd 104)      steps.cadence / 120 (strides a second)
##   breathing_rate (hexy_character_3d.gd 105)      lerp(1.2, 3.8, octopamine), the brain's breath
const Character = preload("res://scripts/creature/hexy_character_3d.gd")
const DWELL_MS: float = 60000.0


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
	var grav: Variant = tick.get("gravity")
	var steps: Dictionary = tick.get("steps", {}) if tick.get("steps") is Dictionary else {}
	var cadence: Variant = steps.get("cadence")
	var last_step: Variant = steps.get("last")
	var dwell: Variant = null
	if (last_step is int or last_step is float) and now_ms >= int(last_step):
		dwell = clampf(float(now_ms - int(last_step)) / DWELL_MS, 0.0, 1.0)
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
		"gravity": grav if grav is Vector3 else null,
		"dwell": dwell,
		"thinking": bool(chat.get("answering", false)),
		"state": state_of(walking, curl, oa, calm, tick.get("levels")),
		"walk_speed": float(cadence) / 120.0 if walking else 0.0,
		"breathing_rate": lerpf(1.2, 3.8, float(oa)) if oa != null else null,
	}


## The gait: a startle stands it up (ALERT), steps walk it, calm over a low
## arousal sleeps it, a body whose six levels average under a quarter (the
## brain's "sluggish" mood) crouches; else IDLE.
static func state_of(walking: bool, curl: float, oa: Variant, calm: Variant, levels: Variant) -> int:
	if curl > 0.05:
		return Character.State.ALERT
	if walking:
		return Character.State.WALK
	if calm != null and oa != null and float(calm) >= 0.5 and float(oa) < 0.5:
		return Character.State.SLEEP
	if levels is Array and (levels as Array).size() == 6:
		var total: float = 0.0
		for v: Variant in levels:
			if not (v is float or v is int):
				return Character.State.IDLE
			total += float(v)
		if total / 6.0 < 0.25:
			return Character.State.SQUAT
	return Character.State.IDLE
