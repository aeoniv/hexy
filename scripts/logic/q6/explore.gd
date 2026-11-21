extends RefCounted
## EXPLORE: A TOSS BECOMES A WALK (step 5 of the game, owner GO 2026-11-21). Pure.
## The upper trigram is the direction on the Later Heaven bagua (compass degrees, clockwise
## from north); the moving lines are the distance: each moving line 100 m (none: 50 m).
## Arrival is counted on the phone alone: steps (the step detector) along the bearing (the
## magnetometer), no GPS and no network.

## Later Heaven bearing per trigram code (bit 0 = bottom line):
## 0 Kun SW, 1 Zhen E, 2 Kan N, 3 Dui W, 4 Gen NE, 5 Li S, 6 Xun SE, 7 Qian NW.
const BEARING: Array[int] = [225, 90, 0, 270, 45, 180, 135, 315]
const DIR: Array[String] = ["south-west", "east", "north", "west", "north-east", "south", "south-east", "north-west"]
const METRES_PER_LINE: int = 100
const METRES_STILL: int = 50
## An adult step, metres.
const STEP_M: float = 0.75
## Arrival: this share of the steps, with at least this share of them on course.
const ARRIVE_STEPS: float = 0.9
const ON_COURSE: float = 0.6
## On course: within this many degrees of the bearing.
const COURSE_DEG: float = 45.0


static func moving_count(moving: int) -> int:
	var n: int = 0
	for i in range(6):
		n += (moving >> i) & 1
	return n


## {deg, dir, metres, trigram} of a figure and its number of moving lines.
static func goal(bits: int, moving_lines: int) -> Dictionary:
	var up: int = (bits & 63) >> 3
	var m: int = moving_lines * METRES_PER_LINE if moving_lines > 0 else METRES_STILL
	return {"deg": BEARING[up], "dir": DIR[up], "metres": m, "trigram": up}


static func steps_for(metres: float) -> int:
	return int(ceilf(metres / STEP_M))


## Signed turn from heading to bearing, degrees in (-180, 180] (positive = turn right).
static func turn(heading_deg: float, bearing_deg: float) -> float:
	var d: float = fposmod(bearing_deg - heading_deg, 360.0)
	return d - 360.0 if d > 180.0 else d


static func on_course(heading_deg: float, bearing_deg: float) -> bool:
	return absf(turn(heading_deg, bearing_deg)) <= COURSE_DEG


static func arrived(need_steps: int, steps: int, on_course_frac: float) -> bool:
	return need_steps > 0 and float(steps) >= float(need_steps) * ARRIVE_STEPS and on_course_frac >= ON_COURSE


## One guidance line: "Turn right 40 deg. 120 m to go." / "Straight on. 80 m to go."
static func guide_line(heading: Variant, bearing_deg: float, metres_left: float) -> String:
	var left: String = "%d m to go." % int(maxf(0.0, roundf(metres_left)))
	if heading == null:
		return "Face %d deg. %s" % [int(bearing_deg), left]
	var t: float = turn(float(heading), bearing_deg)
	if absf(t) <= 20.0:
		return "Straight on. " + left
	return "Turn %s %d deg. %s" % ["right" if t > 0.0 else "left", int(absf(roundf(t))), left]
