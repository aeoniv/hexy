extends RefCounted
## HEAD-TO-HEAD SWITCH (owner 2026-11-10). Which engine the SAME one-tap cells drive, read
## once at boot from user://engine.cfg (no UI; the coordinator writes it with run-as):
##   [engine]
##   clock="native"   ; or "original"  (native chirp air round | chirp_sync + clock_graph)
##   song="native"    ; or "original"  (together.gd | rave_deck + track_pool)
##   shot="native"    ; or "hexcam"    (stills | cam_session/cam_deck synced video)
## A missing file, a missing key or an unknown value is the default: native.

const PATH := "user://engine.cfg"
const SECTION := "engine"
const CHOICES := {"clock": ["native", "original"], "song": ["native", "original"], "shot": ["native", "hexcam"]}

static var _the: RefCounted = null

var clock: String = "native"
var song: String = "native"
var shot: String = "native"


## The boot's switch, read once (and its proof line said once).
static func the() -> RefCounted:
	if _the == null:
		_the = load_from(PATH)
		print("hexy proof: engine clock=%s song=%s shot=%s" % [_the.clock, _the.song, _the.shot])
	return _the


## Tests: put a switch in place (null re-reads the file on the next the()).
static func use(sw: RefCounted) -> void:
	_the = sw


static func load_from(path: String) -> RefCounted:
	var sw: RefCounted = (load("res://scripts/integration/engine_switch.gd") as GDScript).new()
	var cfg := ConfigFile.new()
	if FileAccess.file_exists(path) and cfg.load(path) == OK:
		for k: String in CHOICES:
			var v: String = String(cfg.get_value(SECTION, k, "native")).strip_edges().to_lower()
			if (CHOICES[k] as Array).has(v):
				sw.set(k, v)
	return sw


static func make(p_clock: String, p_song: String, p_shot: String) -> RefCounted:
	var sw: RefCounted = (load("res://scripts/integration/engine_switch.gd") as GDScript).new()
	sw.clock = p_clock
	sw.song = p_song
	sw.shot = p_shot
	return sw
