extends Node
## 07 REFLECT's controller (gd6 Reflect redesign, owner-approved; replaces the glued oracle
## glass of 3d4f7f8, which the owner rejected as a mess). One per model, made at startup
## whatever the mesh holds (of(m) makes it on first ask; hexy_view mounts the same one).
## It holds, and only it:
##   cast      oracle_cast.gd (verbatim): six taps on the face's middle cell build the
##             hexagram line by line, signed with cast_ledger.gd, kept in user://cast.cfg
##   previous  the cast before the last one (the past), kept beside it
##   tendency  oracle_tendency.gd: what this person's casts tend to follow (observed per cast)
##   wheel     rave_wheel.gd: the Sun's and the Moon's gate, and the hour figure's double-hour,
##             computed once a minute (nothing heavier runs in the background)
## The face draws only the snapshot(); every touch comes through model/reflect.gd tap().
## Proof lines:
##   hexy proof: reflect_wheel sun_gate=<n> moon_gate=<n> hour=<k>     (once a minute)
##   hexy proof: reflect_cast lines=<0..6> hex=<King Wen n, 0 while building>

const CastScript = preload("res://scripts/integration/oracle_cast.gd")
const CastLedgerScript = preload("res://scripts/integration/cast_ledger.gd")
const IdentityScript = preload("res://scripts/logic/mesh/identity.gd")
const RaveWheel = preload("res://scripts/logic/q6/rave_wheel.gd")
const HourFigure = preload("res://scripts/logic/q6/hour_figure.gd")
const TendencyScript = preload("res://scripts/logic/q6/oracle_tendency.gd")
const KingWen = preload("res://scripts/logic/q6/king_wen.gd")
const BirthFigure = preload("res://scripts/logic/q6/birth_figure.gd")

const META: String = "reflect_ctl"
const PREV_SECTION: String = "previous"
## The casts' own follow counts (never the hourly tendency file the growth gates read).
const TENDENCY_PATH: String = "user://oracle/cast_tendency.json"

## Callables the view hands in (kept for hexy_view).
var model_of: Callable = Callable()
var screen_of: Callable = Callable()
## Clock seams: unix seconds now, local seconds of the day now (tests wind them).
var unix_now: Callable = func() -> float: return float(Clock.wall_now_ms()) / 1000.0
var local_sod: Callable = func() -> int:
	return Clock.the().local_seconds_of_day()

var ledger: Node = null
var cast = null
var tendency = null
var previous: Dictionary = {}
var _caster: String = ""
var _minute: int = -1
var _wheel: Dictionary = {}


## The one controller of model `m` (made here the first time).
static func of(m: Object) -> Node:
	if m != null and m.has_meta(META) and is_instance_valid(m.get_meta(META)):
		return m.get_meta(META)
	var c: Node = (load("res://scripts/integration/reflect_oracle.gd") as GDScript).new()
	c.name = "ReflectOracle"
	if m != null:
		m.set_meta(META, c)
		c.model_of = func() -> Object: return m
	return c


func _init() -> void:
	ledger = CastLedgerScript.new()
	ledger.name = "CastLedger"
	add_child(ledger)
	cast = CastScript.new()
	cast.attach(ledger, null)
	tendency = TendencyScript.new(TENDENCY_PATH)
	tendency.load()
	cast.load_state()
	_load_previous()


func _prev_path() -> String:
	return String(cast.store_path).get_basename() + "_prev.cfg"


func _load_previous() -> void:
	var cf := ConfigFile.new()
	if cf.load(_prev_path()) == OK:
		var r: Variant = cf.get_value(PREV_SECTION, "record", {})
		previous = r if r is Dictionary and CastScript.is_record(r) else {}


## Re-read the kept cast and previous from the current store_path (tests point it elsewhere).
func reload() -> void:
	previous = {}
	cast.load_state()
	_load_previous()


func _process(_delta: float) -> void:
	cast.tick(Clock.now_ms())
	wheel()


## The wheel and the hour, recomputed only when the minute changes.
func wheel() -> Dictionary:
	var t: float = float(unix_now.call())
	var minute: int = int(floor(t / 60.0))
	if minute == _minute and not _wheel.is_empty():
		return _wheel
	_minute = minute
	var at: Dictionary = RaveWheel.at_unix(t)
	var anchor: float = BirthFigure.anchor_longitude()
	var hour: Dictionary = HourFigure.reading_of_seconds(int(local_sod.call()))
	_wheel = {"sun": _body(at.sun, anchor), "moon": _body(at.moon, anchor),
		"hour": int(hour.double_hour), "hour_figure": int(hour.bits)}
	print("hexy proof: reflect_wheel sun_gate=%d moon_gate=%d hour=%d" % [_wheel.sun.gate, _wheel.moon.gate, _wheel.hour])
	return _wheel


static func _body(a: Dictionary, anchor: float) -> Dictionary:
	return {"gate": int(a.king_wen), "line": int(a.line), "slot": int(a.wheel_index),
		"deg": fposmod(float(a.longitude) - anchor, 360.0)}


## (game) A finished cast from the one engine (scripts/integration/hexy_game.gd): its six
## values signed and kept as Reflect's cast (the past moves back), the tendency counted.
func take_cast(throws: Array) -> Dictionary:
	if throws.size() < 6:
		return {}
	cast.cancel()
	var vals: Array = throws.duplicate()
	cast.feed = func(i: int) -> int: return int(vals[i])
	var out: Dictionary = {}
	for i in range(6):
		out = line_tap(Clock.now_ms())
	cast.feed = Callable()
	return out


## ONE TAP ON THE MIDDLE CELL: one line of the cast. Returns the snapshot's cast part.
func line_tap(now_ms: int) -> Dictionary:
	if _caster == "":
		_caster = IdentityScript.stable_fabric_id()
	cast.caster_id = _caster
	var before: Dictionary = cast.last()
	cast.press(now_ms)
	cast.release(now_ms)
	var n: int = cast.drawn()
	var done: bool = n == 0 and cast.last() != before
	if done and not before.is_empty():
		previous = before
		var cf := ConfigFile.new()
		cf.set_value(PREV_SECTION, "record", previous)
		cf.save(_prev_path())
		tendency.add(KingWen.bits_of(CastScript.number_of(before)), KingWen.bits_of(CastScript.number_of(cast.last())))
		tendency.save()
	print("hexy proof: reflect_cast lines=%d hex=%d" % [6 if done else n, CastScript.number_of(cast.last()) if done else 0])
	return {"lines": 6 if done else n, "done": done}


## A kept cast as the face draws it: its lines, moving marks, the figure and its becoming.
static func record_view(r: Dictionary) -> Dictionary:
	if r.is_empty():
		return {}
	var n: int = CastScript.number_of(r)
	var b: int = CastScript.transformed_of(r)
	return {"number": n, "name": KingWen.name(KingWen.bits_of(n)), "lines": CastScript.lines_of(r),
		"moving": CastScript.moving_of(r), "becomes": b, "becomes_name": KingWen.name(KingWen.bits_of(b)),
		"becomes_lines": CastScript.transformed_lines_of(r)}


## What the face draws, all of it.
func snapshot() -> Dictionary:
	var last: Dictionary = record_view(cast.last())
	var follow: Variant = null
	if not last.is_empty():
		var f: int = tendency.follower(KingWen.bits_of(int(last.number)))
		if f >= 0:
			follow = KingWen.number(f)
	return {"wheel": wheel(), "drawn": cast.drawn(), "building": cast.lines().slice(0, cast.drawn()),
		"building_moving": cast.moving().slice(0, cast.drawn()),
		"now": last, "past": record_view(previous), "tendency": follow}
