class_name CamPrefs
extends RefCounted
## AUTO RIG, KEPT — HexCam's one persisted setting and nothing else.
##
## `scripts/net/cam_session.gd` is the protocol and it is pure: an injected
## clock, injected oracles, no disk anywhere near it. So the one `ConfigFile`
## this feature needs lives here, alone, exactly the way `scripts/net/chirp_cal.gd`
## keeps the speaker lag out of `chirp_sync.gd`. A test points at it and main.gd
## wires it in two lines.
##
## ── WHY IT IS ITS OWN FILE AND NOT A FIFTH KEY IN consents.gd ───────────────
##
## `scripts/consents.gd` is four booleans about four sensors and it says so —
## "four switches, and only four", asserted in `tests/control_bar_smoke.gd`.
## That invariant is load-bearing: it is what makes the consent file a thing a
## person can reason about in one sentence. Auto-rig is a PREFERENCE about how
## this phone behaves in a room it has already consented to be in, and the
## camera consent that actually gates the lens is still ixbody's, still asked at
## the OS level, and still unaffected by this file. `chirp_cal.gd` is the
## precedent for a feature-local setting keeping its own file, and this follows
## it.
##
## ── DEFAULT ON, AND WHAT THAT DOES AND DOES NOT MEAN ────────────────────────
##
## Auto-rig means this phone answers somebody else's `cam_join` with its own,
## without a press. It does NOT mean the phone records without a press — that is
## still the ARM, still gated on the clock, still two seconds of countdown, and
## still spoken out loud on every handset in the rig. What auto-rig removes is
## the tedium of walking round four phones pressing [join rig] before a shoot.
##
## IT SHIPPED OFF AND IS NOW ON. The default was the cautious reading of a
## feature nobody had run yet: a phone that put itself in a stranger's rig
## unasked would be a phone filming for people who never asked it to. Three field
## rounds later the shape of the actual work is clear — the rig is somebody's own
## handsets on their own table, and the four presses were four chances to forget
## one and find out at the trim tool. The consent that gates the LENS is still
## ixbody's, still asked at the OS level, and nothing here touches it; what this
## flag decides is whether an advertisement goes out, and an advertisement is not
## a recording.
##
## A MISSING FILE IS THE DEFAULT, and so is a file that will not parse. That is a
## change of position and it is worth saying why: while the default was OFF, a
## corrupt file reading as ON would have turned a feature on that the person had
## never asked for, so the two cases were deliberately split. With the default
## ON, "unparseable" and "absent" carry exactly the same information — none — and
## treating them differently would mean one bad byte silently changing behaviour
## in a way nobody could see. AN EXPLICIT `false` IN THE FILE IS STILL OBEYED:
## turning it off is a decision, it is written down, and it survives a relaunch.

const PATH := "user://hexcam.cfg"
const SECTION := "hexcam"
const KEY := "auto_rig"

## THE DEFAULT, NAMED ONCE so the file, the loader and the suite cannot drift
## apart on what "no preference" means.
const DEFAULT_AUTO := true

var _path := PATH
var _auto := DEFAULT_AUTO
var _note := ""


func _init(path: String = PATH) -> void:
	_path = path


## READ THE FILE, OR SAY WHY NOT. Always returns the setting now held, so a
## caller can wire `deck.auto_join = prefs.load_auto()` in one line.
func load_auto() -> bool:
	_auto = DEFAULT_AUTO
	if not FileAccess.file_exists(_path):
		_note = "no rig preference yet - this phone joins a rig by itself"
		return DEFAULT_AUTO
	var cfg := ConfigFile.new()
	if cfg.load(_path) != OK:
		# A FILE THAT WILL NOT PARSE CARRIES NO INFORMATION, which is exactly
		# what an absent file carries, so it lands in exactly the same place.
		# See the header: while the default was OFF these two cases were split
		# on purpose, and with the default ON that split would only mean a bad
		# byte quietly changing behaviour nobody could see.
		_note = "%s would not parse - taking the default" % _path
		return DEFAULT_AUTO
	_auto = bool(cfg.get_value(SECTION, KEY, DEFAULT_AUTO))
	_note = "auto rig is %s" % ("ON" if _auto else "off")
	return _auto


## WRITE ONE.
func save_auto(on: bool) -> bool:
	var cfg := ConfigFile.new()
	# Load first so a future second key in this section is not erased by a
	# write of this one. Costs nothing and is the bug this shape prevents.
	cfg.load(_path)
	cfg.set_value(SECTION, KEY, on)
	if cfg.save(_path) != OK:
		_note = "could not write %s" % _path
		return false
	_auto = on
	_note = "auto rig is %s" % ("ON" if on else "off")
	return true


func auto() -> bool:
	return _auto


func note() -> String:
	return _note


func state() -> Dictionary:
	return {"auto": _auto, "path": _path, "note": _note}
