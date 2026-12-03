extends RefCounted
## THE GAME PATH (b205 A1): the hero's journey ported byte-for-byte from
## packages/game/src/data/game-path.json. 12 phases, each a 2-hour organ-clock window
## (phase 1 = Lung, 3-5 am), holding 64 steps in Rave-wheel order (gate 41 first).
## Pure: the shell hands in the data file's text (scripts/integration/journey_data.gd reads
## data/journey/game_path.json); q6 loads no file of its own. No UI.

const PHASES: int = 12
const FIRST_HOUR: int = 3
const WINDOW_H: int = 2

static var _phases: Array = []


## The data file's text parsed; false when it is not the game path.
static func load_text(text: String) -> bool:
	var d: Variant = JSON.parse_string(text)
	if d is Dictionary and (d as Dictionary).get("pathway") is Array:
		_phases = d["pathway"]
		return true
	return false


static func loaded() -> bool:
	return not _phases.is_empty()


## The 12 phases, as in the file (each with its own "steps"); [] before load_text.
static func phases() -> Array:
	return _phases


## The 64 steps flattened in path order; each gains "phase" (1..12) and "index" (0..63).
static func steps() -> Array:
	var out: Array = []
	for p in phases():
		for s in p.get("steps", []):
			var st: Dictionary = (s as Dictionary).duplicate()
			st["phase"] = int(p.get("phase", 0))
			st["index"] = out.size()
			out.append(st)
	return out


## The step of hexagram `hex` (King Wen 1..64), {} when none.
static func step_by_hex(hex: int) -> Dictionary:
	for s in steps():
		if int(s.get("hex", 0)) == hex:
			return s
	return {}


## The phase (1..12) of clock hour `h` (0..23): 3-5 am = 1 (Lung), 5-7 = 2, ... 1-3 am = 12.
static func phase_of_hour(h: int) -> int:
	return posmod(h - FIRST_HOUR, 24) / WINDOW_H + 1
