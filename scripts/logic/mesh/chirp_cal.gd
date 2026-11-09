class_name ChirpCal
extends RefCounted
## THE SPEAKER'S OWN LAG, KEPT — R1, the persistence half and nothing else.
##
## `scripts/net/chirp_clock.gd` measures L_self and carries the whole argument
## for what it is and why each phone subtracts its own; `scripts/net/chirp_sync.gd`
## runs the five chirps and applies the number. NEITHER OF THEM TOUCHES A FILE:
## the protocol is pure logic with an injected clock and it stays that way, so
## the one line of `ConfigFile` this feature needs lives here, alone, where a
## test can point at it and main.gd can wire it in two lines.
##
## IT IS A PROPERTY OF THIS HANDSET, NOT OF THIS MESH. The number never crosses
## the wire — no event kind carries it, and none ever should. A phone that told
## its peers its own pipeline latency would be inviting them to correct for it
## twice. `user://chirp_cal.cfg`, one section, one key.
##
## A MISSING FILE IS ZERO AND ZERO IS NOT A FAILURE. An uncalibrated phone raves
## exactly as it did before this file existed — the correction is a subtraction
## of nothing — and the only difference is a diagnostic saying so. Refusing to
## rave without a calibration would break a working feature to improve it.

const PATH := "user://chirp_cal.cfg"
const SECTION := "chirp"
const KEY := "self_lag_ns"

## A LAG NO HANDSET HAS. Half a second of pipeline is not a slow phone, it is a
## measurement that found a reflection, a second sweep, or a clock base that does
## not match — and a stored one would move every rave on this phone by it
## forever. Out-of-range values are refused ON READ as well as on write, because
## the file outlives the code that wrote it.
const MAX_LAG_NS := 500_000_000

var _path := PATH
var _lag_ns := 0
var _note := ""


func _init(path: String = PATH) -> void:
	_path = path


## The stored lag in nanoseconds, or 0 when there is none. Never NAN and never
## negative: the rave subtracts this, and "I do not know" is honestly zero here.
func lag_ns() -> int:
	return _lag_ns


func lag_ms() -> float:
	return float(_lag_ns) / 1_000_000.0


func calibrated() -> bool:
	return _lag_ns != 0


func last_note() -> String:
	return _note


## READ THE FILE, OR SAY WHY NOT. Always returns the lag now held, so a caller
## can wire `sync.self_lag_ns = cal.load_lag()` in one line.
func load_lag() -> int:
	_lag_ns = 0
	if not FileAccess.file_exists(_path):
		_note = "no speaker calibration yet - the rave plays uncorrected"
		return 0
	var cfg := ConfigFile.new()
	if cfg.load(_path) != OK:
		_note = "%s would not parse - the rave plays uncorrected" % _path
		return 0
	var v := int(cfg.get_value(SECTION, KEY, 0))
	if not is_sane(v):
		_note = "a stored lag of %d ns is not a phone - ignored" % v
		return 0
	_lag_ns = v
	_note = "speaker lag %.0f ms, from %s" % [lag_ms(), _path]
	return _lag_ns


## WRITE ONE. Refuses an insane number rather than persisting it, and says so.
func save_lag(ns: int) -> bool:
	if not is_sane(ns):
		_note = "refusing to store a speaker lag of %d ns" % ns
		return false
	var cfg := ConfigFile.new()
	cfg.set_value(SECTION, KEY, ns)
	if cfg.save(_path) != OK:
		_note = "could not write %s" % _path
		return false
	_lag_ns = ns
	_note = "speaker lag %.0f ms stored" % lag_ms()
	return true


## PURE, so the suite can ask it with no filesystem in the room.
static func is_sane(ns: int) -> bool:
	return ns >= 0 and ns <= MAX_LAG_NS


func state() -> Dictionary:
	return {"path": _path, "lag_ns": _lag_ns, "lag_ms": lag_ms(),
		"calibrated": calibrated(), "note": _note}
