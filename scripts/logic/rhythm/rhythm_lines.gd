extends RefCounted

## THE SIX LINES OF THE PERSON'S REAL RHYTHM (owner plan 2026-11-19: Hexy is a
## mirror of the user's rhythm). Pure: every reading is handed in per tick by
## the ring; this file reads no sensor, no clock, no file.
##
## The six lines, line 1 first, each a level 0..1 over one local hour (yang at
## OracleForecast.OPEN_AT, 0.5, or more):
##   1 body    moving / still      the step detector's cadence (senses.steps_reading):
##                                 the hour's fraction of ticks with a cadence, x4
##                                 (15 minutes of walking fills the line)
##   2 light   day out / indoors   the light sensor's lux (senses.machine_reading):
##                                 (log10(1 + mean lux) - 1) / 3; 316 lux is the middle,
##                                 10 000 lux (daylight) fills it
##   3 sound   lively / quiet      the live mic level 0..1 (actions.sense_now sound): the mean
##   4 place   away / home         the coarse place (actions.place_state "new"): fraction away
##   5 people  near / alone        the mesh peers (mesh.peers()): fraction of ticks with one
##   6 rest    slept well / tired  SenseSleep's score (night, dark, still, screen off):
##                                 the highest score of the latest night (22:00..06:00),
##                                 held through the day after it
## A line with no reading in the hour (null each tick) reads 0: nothing seen is
## never a yang; `missing` names it so the proof shows it.
##
## The hour CLOSES when a tick of a later hour arrives; levels() is the last
## closed hour (the rhythm just lived), else the running hour.

const ForecastScript := preload("res://scripts/logic/q6/oracle_forecast.gd")
const KingWenScript := preload("res://scripts/logic/q6/king_wen.gd")
const Spine = preload("res://scripts/logic/floor/spine.gd")

const KEYS: Array[String] = [Spine.SENSE_BODY, "light", Spine.SENSE_SOUND, Spine.SENSE_PLACE, Spine.SENSE_PEOPLE, "rest"]
const MOVE_GAIN: float = 4.0
const NIGHT_START: int = 22
const NIGHT_END: int = 6

var _t: int = -1
var _sum: Array = []
var _n: Array = []
var _closed: Array = []
var _closed_t: int = -1
var _night_key: int = -1
var _night_max: float = -1.0
var _rest: float = -1.0


func _init() -> void:
	_reset_hour()


func _reset_hour() -> void:
	_sum = [0.0, 0.0, 0.0, 0.0, 0.0, 0.0]
	_n = [0, 0, 0, 0, 0, 0]


## One tick's readings at a local day and hour. `r`: {moving: bool|null,
## lux: float|null, sound: float|null, away: bool|null, people: int|null,
## sleep: float|null}. Returns the hour just closed ({} none).
func feed(day: int, hour: int, r: Dictionary) -> Dictionary:
	var t: int = ForecastScript.hour_index(day, hour)
	var out: Dictionary = {}
	if _t >= 0 and t != _t:
		_closed = _levels_now()
		_closed_t = _t
		out = reading_of(_closed)
		out["t"] = _closed_t
		_reset_hour()
	_t = t
	_rest_feed(day, hour, r.get("sleep"))
	var v: Array = [null, null, null, null, null, null]
	if r.get("moving") != null:
		v[0] = 1.0 if bool(r["moving"]) else 0.0
	if _num(r.get("lux")):
		v[1] = clampf((log(1.0 + maxf(float(r["lux"]), 0.0)) / log(10.0) - 1.0) / 3.0, 0.0, 1.0)
	if _num(r.get("sound")):
		v[2] = clampf(float(r["sound"]), 0.0, 1.0)
	if r.get("away") != null:
		v[3] = 1.0 if bool(r["away"]) else 0.0
	if _num(r.get("people")):
		v[4] = 1.0 if int(r["people"]) > 0 else 0.0
	for i in range(5):
		if v[i] != null:
			_sum[i] += float(v[i])
			_n[i] += 1
	return out


## The rest line: the night is keyed by the day it started on (an hour before
## NIGHT_END belongs to the night of the day before).
func _rest_feed(day: int, hour: int, sleep: Variant) -> void:
	var night: bool = hour >= NIGHT_START or hour < NIGHT_END
	if not night:
		if _night_max >= 0.0:
			_rest = _night_max
			_night_max = -1.0
			_night_key = -1
		return
	var key: int = day if hour >= NIGHT_START else day - 1
	if key != _night_key:
		if _night_max >= 0.0:
			_rest = _night_max
		_night_key = key
		_night_max = -1.0
	if _num(sleep):
		_night_max = maxf(_night_max, clampf(float(sleep), 0.0, 1.0))


static func _num(v: Variant) -> bool:
	return (v is float or v is int) and is_finite(float(v))


func _levels_now() -> Array:
	var out: Array = []
	for i in range(5):
		var m: float = float(_sum[i]) / float(_n[i]) if int(_n[i]) > 0 else 0.0
		out.append(clampf(m * MOVE_GAIN, 0.0, 1.0) if i == 0 else m)
	var rest: float = _night_max if _night_max >= 0.0 else _rest
	out.append(maxf(rest, 0.0))
	return out


## Which lines had no reading at all in the running hour.
func missing() -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()
	for i in range(5):
		if int(_n[i]) == 0:
			out.append(KEYS[i])
	if _night_max < 0.0 and _rest < 0.0:
		out.append(KEYS[5])
	return out


## The six levels: the last closed hour, else the running one.
func levels() -> Array:
	return _closed.duplicate() if not _closed.is_empty() else _levels_now()


func has_closed() -> bool:
	return not _closed.is_empty()


## {levels, hex (bits), number (King Wen), name} of six levels.
static func reading_of(levels: Array) -> Dictionary:
	var bits: int = ForecastScript.figure(levels)
	return {"levels": levels.duplicate(), "hex": bits, "number": KingWenScript.number(bits),
		"name": KingWenScript.name(bits)}


## "hexy proof: rhythm lines=.. hex=.. name=.." text (without the prefix).
static func proof(reading: Dictionary) -> String:
	var parts: PackedStringArray = PackedStringArray()
	for v: Variant in reading.get("levels", []):
		parts.append("%.2f" % float(v))
	return "rhythm lines=%s hex=%d name=%s" % [",".join(parts), int(reading.get("number", 0)),
		String(reading.get("name", "")).replace(" ", "_")]
