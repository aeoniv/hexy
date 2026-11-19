extends RefCounted
## THE RAVE WHEEL (gd6 Reflect redesign, owner-approved): the 64 gates in the Human Design
## mandala order (huohoutu_data.gd HEAD_SEQUENCE, gate 41 first at the Rave New Year's Sun),
## and where the Sun (~5.7 days a gate) and the Moon (~10 h a gate) stand on it now.
## Pure: the caller hands in unix seconds. The Sun is birth_figure.gd's Meeus ch. 25, the Moon
## moon.gd's Meeus ch. 47; the wheel is birth_figure.gd's own activation().

const BirthFigure := preload("res://scripts/logic/q6/birth_figure.gd")
const Moon := preload("res://scripts/logic/q6/moon.gd")
const Huohoutu := preload("res://scripts/logic/q6/huohoutu_data.gd")

const SLOTS: int = 64
const SLOT_DEG: float = 360.0 / 64.0


## The gate (King Wen number) at wheel slot `i` (0 = gate 41).
static func gate_at(i: int) -> int:
	return Huohoutu.HEAD_SEQUENCE[posmod(i, SLOTS)]


## The wheel slot of gate `g` (1..64), -1 when none.
static func slot_of(g: int) -> int:
	return Huohoutu.HEAD_SEQUENCE.find(g)


## The Sun's and the Moon's place on the wheel at `unix_s`:
## {sun: {longitude, wheel_index, king_wen, line, bits}, moon: {...}}.
static func at_unix(unix_s: float) -> Dictionary:
	var jd: float = BirthFigure.julian_day_of_unix(unix_s)
	var anchor: float = BirthFigure.anchor_longitude()
	return {"sun": BirthFigure.activation(BirthFigure.sun_longitude(jd), anchor),
		"moon": BirthFigure.activation(Moon.longitude(jd), anchor)}
