class_name Presence
extends RefCounted

## The heartbeat, and the three words a room is described in.
##
## Every HEARTBEAT_MS the local figure goes out again even if nothing changed.
## That repetition is the whole mechanism: there is no "peer left" message on a
## mesh, so absence is the only thing that can be observed, and absence is only
## observable against an expected rhythm.
##
## How lately, never metres (D2). A number in metres off a radio is a guess
## dressed as a measurement, and (B6) no signal strength either: Nearby gives
## none, and a band is earned only by a message actually heard.
##   here  heard within HERE_MS   -- in the room with you
##   near  heard within NEAR_MS   -- still around, gone quiet
##   away  everything else        -- linked, but silent; the node dims
## These are the node's light on the ring, plain values the ring draws with no
## caption; they are not the radar's circles, which count hops (D82).

const HEARTBEAT_MS := 2000
const HERE_MS := 5000
const NEAR_MS := 15_000
const BAND_HERE := "here"
const BAND_NEAR := "near"
const BAND_AWAY := "away"
const BANDS: PackedStringArray = [BAND_HERE, BAND_NEAR, BAND_AWAY]

var _last_beat_ms := -HEARTBEAT_MS


## True once per HEARTBEAT_MS. Call it every frame; it holds its own clock so
## no caller has to.
func due(now_ms: int) -> bool:
	if now_ms - _last_beat_ms < HEARTBEAT_MS:
		return false
	_last_beat_ms = now_ms
	return true


func force_due() -> void:
	_last_beat_ms = -HEARTBEAT_MS


func last_beat_ms() -> int:
	return _last_beat_ms


## The band of a Hexy last heard `age_ms` ago (now minus when, on one clock).
## A negative age is a stamp from another clock: away, never a guess.
static func band(age_ms: int) -> String:
	if age_ms < 0 or age_ms > NEAR_MS:
		return BAND_AWAY
	if age_ms <= HERE_MS:
		return BAND_HERE
	return BAND_NEAR


## who -> band, over a Room.
static func bands(room: Room, now_ms: int) -> Dictionary:
	var out := {}
	for who in room.names():
		out[who] = band(room.age_of(who, now_ms))
	return out
