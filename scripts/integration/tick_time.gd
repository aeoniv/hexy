extends RefCounted
## (W-b) THE HOUR, THE DAY, TOMORROW, THE CAST AND THE BIRTH, on the one clock
## the ring hands in (scripts/logic/senses/clock.gd: the local day and the
## seconds since local midnight come from its wall and zone, nothing here reads
## time of its own). Built by the ring; tick() gives the tick its keys:
##
##   hour            HourFigure.reading_of_seconds (scripts/logic/q6/hour_figure.gd):
##                   {frame, double_hour, bits, king_wen, name, starts_s}
##   periods         {day, present, lived}: the day's twelve periods of two
##                   hours (period k holds the hours 2k-1 and 2k; period 0
##                   starts at 23:00 the day before, so the periods' day turns
##                   at 23:00, as HourFigure's does); present: the period now;
##                   lived: twelve entries, null for a period not yet lived,
##                   else {figure, lines}: Hexy's figure from the history, the
##                   period's latest recorded hour (line i open at 0.5 or more,
##                   OracleForecast.figure); a lived period with no row is
##                   {figure: null, lines: six nulls}
##   forecast        null until the history gives one; else {day, periods,
##                   pending}: tomorrow's twelve periods, each null (none) or
##                   {figure, open, lean, method, for}: the oracle's forecast
##                   (OracleForecast.forecast, its own DTW distance as built)
##                   for the period's later hour; open: lines expected open,
##                   0..6; lean: +1 rises, -1 falls, 0 level against the period
##                   before (period 0 against today's period 11 as lived), null
##                   when that one has no figure; pending: periods still to
##                   compute this round (ONE forecast per tick, so no frame
##                   stalls; a round starts at each new hour of the history)
##   forecast_today  the six-hour horizon on this date, or a plain reason;
##                   history is the recorded row count, score the settled fraction;
##                   distinct: how many different figures those rows hold, now: the
##                   figure the last row holds (one distinct figure is a flat history)
##   forecast_score  null until a forecast was scored; else {lines_right, of,
##                   n}: OracleForecast.running over the forecasts kept
##                   (lines right out of six, on average, over n)
##   cast            null until a cast; else the last cast's record
##                   (OracleForecast.cast): {made, from, figure, moving,
##                   method: "cast", coins}; kept in the history's file
##   birth           null until the act birth_set; else {figure, king_wen,
##                   line, design, profile, given}: the Sun at birth
##                   (BirthFigure personality.sun) and at the design moment
##                   (design: {figure, king_wen, line, unix, days_before}, null
##                   where the root-finder gave none); kept on the phone only
##                   (birth_path), never sent; place: {label, tz, offset_s}
##                   when the birth was given by a city (bc1), else absent
##   dial_figures    {me, world, hexy, dials, checks}: the three figures the
##                   dials compare (me: the birth figure, else null; world:
##                   the hour's figure; hexy: X) and DialDistances.read:
##                   dials.human (me, hexy), dials.world (world, me),
##                   dials.hexy (hexy, world), each {distance, lines, mask},
##                   distance and mask null when one of its two figures is;
##                   checks: DialDistances.checks
##
## THE HISTORY (LinesHistory, scripts/logic/journal/lines_history.gd): one row
## an hour, recorded at the first tick of each local hour with the six levels the
## ring hands in (since the rhythm plan: RhythmLines, the person's six real senses
## over the hour just lived, scripts/logic/rhythm/rhythm_lines.gd); a tick with no levels (no brain) records nothing and the hour
## stays a hole. Each record settles the forecasts made for that hour.
## Tomorrow's forecast of a period is kept once (the first one made for its
## hour), so it is scored once.

const HourFigureScript = preload("res://scripts/logic/q6/hour_figure.gd")
const LinesHistoryScript = preload("res://scripts/logic/journal/lines_history.gd")
const ForecastScript = preload("res://scripts/logic/q6/oracle_forecast.gd")
const BirthFigureScript = preload("res://scripts/logic/q6/birth_figure.gd")
const DialsScript = preload("res://scripts/logic/q6/dials.gd")
const SafeWriteScript = preload("res://scripts/logic/journal/safe_write.gd")
const BirthPlaceScript = preload("res://scripts/integration/birth_place.gd")

## Ring history batches automatic forecast and row saves into one hourly write.
## Forecasts computed later in the hour remain in memory until the next write.
## Explicit casts and received mesh history still persist when acted on.
class HourlyHistory extends LinesHistoryScript:
	var _ticking: bool = false
	var _dirty: bool = false
	var _written_hour: int = -1

	func _init(path: String) -> void:
		super(path)
		var rows: Array = mine()
		if not rows.is_empty():
			var last: Array = rows.back()
			_written_hour = ForecastScript.hour_index(last[0], last[1])

	func save() -> bool:
		if _ticking:
			_dirty = true
			return true
		var ok: bool = super.save()
		if ok:
			_dirty = false
		return ok

	func begin_tick() -> void:
		_ticking = true

	func end_tick(hour: int) -> void:
		_ticking = false
		if _dirty and hour != _written_hour and save():
			_written_hour = hour


const PERIODS: int = 12
const LINES: int = 6
## The key tomorrow's period forecasts are kept and scored under.
const HORIZON: String = "tomorrow"
## How far back a cast reads the motion rows' noise, ms.
const NOISE_MS: int = 1000
const BIRTH_KIND: String = "hexy.birth"
## The only source a kept birth loads from: the person's own line in the chat.
const BIRTH_BY_CHAT: String = "chat"
## (b174, owner: Connect still showed 2000-03-21) the stamp's version: files kept before build 174
## (a seeded or gate-typed "chat" birth from 2026-11-17) carry v 1 and are dropped on load.
const BIRTH_STAMP_V: int = 2
const NOT_TYPED: String = "a birth is kept only from your answer in the chat"

## Where the history and the birth live (TEST SEAM: set before the ring is
## built for standalone tests; rings hand in their scoped history and birth path).
static var history_path: String = LinesHistoryScript.DEFAULT_PATH
static var birth_path: String = "user://birth.json"

var _birth_path: String
var clock: Clock = null
var history: RefCounted = null
## How many forecasts were computed so far (today or tomorrow, at most one a tick).
var computed: int = 0

## The hour index last recorded in this process (-1 none), and the history's
## latest hour index (-1 empty).
var _recorded_t: int = -1
var _latest_t: int = -1
var _cast: Dictionary = {}
## BirthFigure.of_local of the birth as given; {} none.
var _birth: Dictionary = {}
## (bc1) The city the birth was given by: {label, tz, offset_s}; {} when it was given by an offset.
var _birth_place: Dictionary = {}
var _match_state: Dictionary = {}
## Tomorrow's round: its day, the history's hour it was made from, the twelve
## forecasts (null: none), which are still to compute, and the history read
## once for the round.
var _fc_day: int = -1
var _fc_from: int = -1
var _fc: Array = []
var _fc_stale: Array = []
var _fc_mine: Array = []
var _fc_met: Dictionary = {}
## Hour indexes a period forecast was kept for.
var _fc_kept: Dictionary = {}
var _today_from: int = -1
var _today: Dictionary = {}
## How many different figures the history holds, and the figure it ends on, read once per hour with _today.
var _today_distinct: int = 0
var _today_now: Variant = null
var _score: Variant = null
var _score_dirty: bool = true


## `p_history`: a LinesHistory the shell already holds (one history per app),
## else this builds its own at history_path.
func _init(p_clock: Clock = null, p_history: RefCounted = null, p_birth_path: String = "") -> void:
	_birth_path = p_birth_path if p_birth_path != "" else birth_path
	clock = p_clock if p_clock != null else Clock.the()
	history = p_history if p_history != null else LinesHistoryScript.new(history_path)
	var mine: Array = history.mine()
	if not mine.is_empty():
		var last: Array = mine[mine.size() - 1]
		_latest_t = ForecastScript.hour_index(last[0], last[1])
	for f: Variant in history.forecasts():
		if f is Dictionary and String((f as Dictionary).get("horizon", "")) == HORIZON:
			_fc_kept[int((f as Dictionary).get("for", -1))] = true
	var casts: Array = history.casts()
	if not casts.is_empty() and casts[casts.size() - 1] is Dictionary:
		_cast = _cast_in(casts[casts.size() - 1])
	_load_birth()


## A cast read back from the file (JSON numbers are floats): its numbers whole again.
static func _cast_in(c: Dictionary) -> Dictionary:
	var out: Dictionary = c.duplicate(true)
	for k: String in ["made", "from", "figure", "moving"]:
		if out.get(k) is float:
			out[k] = int(out[k])
	var coins: Array[int] = []
	for v: Variant in out.get("coins", []):
		coins.append(int(v))
	out["coins"] = coins
	return out


## The tick's keys (see the header). `levels`: the brain's six levels now
## (state.levels); `x`: Hexy's figure now (judgement.X), null when absent.
func tick(levels: Variant, x: Variant) -> Dictionary:
	var sod: int = clock.local_seconds_of_day()
	var day: int = clock.local_day_index()
	if history is HourlyHistory:
		history.begin_tick()
	_record(levels, day, sod / 3600)
	var hour: Dictionary = HourFigureScript.reading_of_seconds(sod)
	var present: int = int(hour["double_hour"])
	var pday: int = day + 1 if sod + HourFigureScript.ZI_SHIFT_S >= HourFigureScript.DAY_S else day
	var periods: Dictionary = _periods(pday, present)
	var before: int = computed
	var today: Dictionary = _today_view(day, sod / 3600)
	_forecast_step(pday + 1, computed == before)
	if history is HourlyHistory:
		history.end_tick(ForecastScript.hour_index(day, sod / 3600))
	return {
		"hour": hour,
		"periods": periods,
		"forecast": _forecast_view(periods),
		"forecast_today": today,
		"forecast_score": _score_view(),
		"cast": _cast.duplicate(true) if not _cast.is_empty() else null,
		"birth": _birth_view(),
		"dial_figures": dial_figures(_birth_bits(), int(hour["bits"]), x),
	}


# -- the history ------------------------------------------------------------------

## One row an hour: the first tick of each local hour with levels records them.
func _record(levels: Variant, day: int, hour: int) -> void:
	var t: int = ForecastScript.hour_index(day, hour)
	if t < 0 or t == _recorded_t or LinesHistoryScript.row_of(levels, day, hour).is_empty():
		return
	if history.levels_at(day, hour).is_empty():
		history.record(levels, day, hour)
	_recorded_t = t
	_latest_t = maxi(_latest_t, t)
	_score_dirty = true


func _periods(pday: int, present: int) -> Dictionary:
	var lived: Array = []
	for k in range(PERIODS):
		if k > present:
			lived.append(null)
			continue
		var levels: Array = history.levels_at(pday, 2 * k)
		if levels.is_empty():
			levels = history.levels_at(pday - 1, 23) if k == 0 else history.levels_at(pday, 2 * k - 1)
		lived.append(_lived(levels))
	return {"day": pday, "present": present, "lived": lived}


static func _lived(levels: Array) -> Dictionary:
	if levels.is_empty():
		return {"figure": null, "lines": [null, null, null, null, null, null]}
	var f: int = ForecastScript.figure(levels)
	var lines: Array = []
	for i in range(LINES):
		lines.append(((f >> i) & 1) == 1)
	return {"figure": f, "lines": lines}


# -- tomorrow ----------------------------------------------------------------------

## One period's forecast this tick, the next still to compute in the round. A
## new day starts the round empty; a new hour of the history starts it again
## over the forecasts kept (each replaced as it is computed).
func _forecast_step(tomorrow: int, compute: bool = true) -> void:
	if tomorrow != _fc_day:
		_fc_day = tomorrow
		_fc = []
		_fc.resize(PERIODS)
		_fc_from = -1
	if _latest_t < 0:
		return
	if _latest_t != _fc_from:
		_fc_from = _latest_t
		_fc_stale = []
		_fc_stale.resize(PERIODS)
		_fc_stale.fill(true)
		_fc_mine = history.mine()
		_fc_met = history.met()
	if not compute:
		return
	var k: int = _fc_stale.find(true)
	if k < 0:
		return
	_fc_stale[k] = false
	var target: int = ForecastScript.hour_index(tomorrow, 2 * k)
	var ahead: int = target - _latest_t
	var f: Dictionary = {}
	if ahead >= 1:
		f = ForecastScript.forecast(_fc_mine, _fc_met, {"key": HORIZON, "ahead": ahead})
		computed += 1
	_fc[k] = f if not f.is_empty() else null
	if not f.is_empty() and not _fc_kept.has(target):
		_fc_kept[target] = true
		history.add_forecast(f)
		_score_dirty = true


## The inner arc uses the recorded six-hour horizon only while it is still
## later on this local day. A stale last row is not a forecast of today.
func _today_view(day: int, hour: int) -> Dictionary:
	var now_t: int = ForecastScript.hour_index(day, hour)
	var mine: Array = history.mine()
	var out: Dictionary = {"history": mine.size(), "reason": "Later today: no recorded history."}
	if mine.is_empty():
		return out
	out.reason = "Later today: not enough recorded history."
	if _latest_t != now_t:
		out.reason = "Later today: no reading for this hour."
		return out
	if hour + int(ForecastScript.HORIZONS[0].ahead) >= 24:
		out.reason = "Later today: the six-hour horizon falls tomorrow."
		return out
	if _today_from != now_t:
		_today_from = now_t
		computed += 1
		_today = ForecastScript.forecast(mine, history.met(), ForecastScript.HORIZONS[0])
		var seen: Dictionary = {}
		for row: Variant in mine:
			seen[ForecastScript.figure((row as Array).slice(2))] = true
		_today_distinct = seen.size()
		_today_now = ForecastScript.figure((mine[mine.size() - 1] as Array).slice(2))
		if not _today.is_empty():
			var kept: bool = history.forecasts().any(func(f): return f.get("horizon") == "today" and f.get("for") == _today.get("for"))
			if not kept:
				history.add_forecast(_today)
	out.merge(_today)
	if not _today.is_empty():
		out["distinct"] = _today_distinct
		out["now"] = _today_now
	var score: Dictionary = ForecastScript.running(history.forecasts(), "today")
	out["score"] = float(score.mean) / LINES if score.n > 0 else null
	return out


func _forecast_view(periods: Dictionary) -> Variant:
	var out: Array = []
	var any: bool = false
	for k in range(PERIODS):
		var f: Variant = _fc[k] if k < _fc.size() else null
		if f == null:
			out.append(null)
			continue
		any = true
		var fig: int = int((f as Dictionary)["figure"])
		var before: Variant = null
		if k > 0:
			before = (_fc[k - 1] as Dictionary)["figure"] if _fc[k - 1] != null else null
		else:
			var last: Variant = (periods["lived"] as Array)[PERIODS - 1]
			before = (last as Dictionary)["figure"] if last != null else null
		var open: int = _open(fig)
		out.append({"figure": fig, "open": open, "lean": signi(open - _open(int(before))) if before != null else null,
			"method": String((f as Dictionary).get("method", "")), "for": int((f as Dictionary)["for"])})
	if not any:
		return null
	return {"day": _fc_day, "periods": out, "pending": _fc_stale.count(true)}


static func _open(fig: int) -> int:
	return LINES - ForecastScript.lines_right(fig, 0)


func _score_view() -> Variant:
	if _score_dirty:
		_score_dirty = false
		var r: Dictionary = ForecastScript.running(history.forecasts(), HORIZON)
		_score = null if int(r["n"]) == 0 else {"lines_right": float(r["mean"]), "of": LINES, "n": int(r["n"])}
	return _score


# -- the cast -----------------------------------------------------------------------

## THE ACT cast: Hexy's figure now cast with the motion sensor's noise of the
## last second -- the live senses' rows (`live`, scripts/logic/senses/live.gd)
## up to `now_ms` on the ring's clock -- (Cast.noise_cast through
## OracleForecast.cast), kept.
func cast_tapped(present: Variant, live: Object, now_ms: int) -> Dictionary:
	if not (present is int):
		return {"ok": false, "reason": "no figure now: Hexy's lines are not read"}
	var rows: Array = live.rows_between(now_ms - NOISE_MS, now_ms) if is_instance_valid(live) else []
	var noise: PackedByteArray = noise_of(rows)
	if noise.is_empty():
		return {"ok": false, "reason": "no motion noise: the motion sensor gave no row in the last second"}
	var t: int = ForecastScript.hour_index(clock.local_day_index(), clock.local_seconds_of_day() / 3600)
	var rec: Dictionary = ForecastScript.cast(int(present), noise, t)
	if rec.is_empty():
		return {"ok": false, "reason": "the motion noise was flat: no cast"}
	var kept: bool = history.add_cast(rec)
	_cast = rec
	var digits: String = ""
	for i in range(LINES):
		digits += str((int(rec.figure) >> i) & 1)
	print("hexy proof: cast %d lines=%s" % [int(rec.figure), digits])
	return {"ok": true, "reason": "cast: %d becomes %d" % [int(rec["from"]), int(rec["figure"])], "cast": rec.duplicate(true),
		"kept": kept}


## The noise of motion rows: the lowest byte of each reading as a 32-bit float
## (its least significant mantissa bits, where a still sensor jitters), in row
## order. Empty with no motion row.
static func noise_of(rows: Array) -> PackedByteArray:
	var out: PackedByteArray = PackedByteArray()
	var word: PackedByteArray = PackedByteArray()
	word.resize(4)
	for r: Variant in rows:
		var m: Variant = (r as Dictionary).get("motion") if r is Dictionary else null
		if not (m is Array) or (m as Array).size() != 6:
			continue
		for v: Variant in m:
			word.encode_float(0, float(v))
			out.append(word[0])
	return out


# -- the birth ----------------------------------------------------------------------

## THE ACT birth_set {date: "YYYY-MM-DD", hour: "HH:MM", and the place by ONE of
## two ways: place: the UTC offset at the birth, "-03:00" / "UTC+5:30" / "Z", or
## minutes east as a number; or tz: an IANA zone ("Europe/Lisbon") with city: its
## label ("Porto, Portugal")}. (bc1) A zone gives the offset of the birth's own
## day, daylight saving included, from `tz_rules` (BirthPlace.utc_offset_s's
## provider: the phone's time-zone rules); with none the act is refused, it never
## guesses an offset. Date, hour, city, zone and offset are kept on the phone only.
func birth_set(args: Dictionary, tz_rules: Callable = Callable()) -> Dictionary:
	# (gd6, phone build 172: Connect showed 2000-03-21, a birth nobody typed) the act keeps a birth
	# only when it carries the person's chat answer (screen_model.birth_answer sets by=chat);
	# any other caller (a seam, a script, a seed) is refused and Hexy keeps asking.
	if String(args.get("by", "")) != BIRTH_BY_CHAT:
		return {"ok": false, "reason": NOT_TYPED}
	var date: Array = _date_of(args.get("date"))
	if date.is_empty():
		return {"ok": false, "reason": "a birth date is YYYY-MM-DD"}
	var hm: Array = _time_of(args.get("hour"))
	if hm.is_empty():
		return {"ok": false, "reason": "a birth hour is HH:MM"}
	var offset: Variant = null
	var place: Dictionary = {}
	var tz: String = String(args.get("tz", "")).strip_edges() if args.get("tz") is String else ""
	if tz != "":
		var got: Dictionary = BirthPlaceScript.utc_offset_s(tz, "%04d-%02d-%02d" % [int(date[0]), int(date[1]), int(date[2])],
			"%02d:%02d" % [int(hm[0]), int(hm[1])], tz_rules)
		if not bool(got["ok"]):
			return {"ok": false, "reason": String(got["reason"])}
		offset = int(got["minutes"])
		place = {"label": String(args.get("city", "")).strip_edges(), "tz": tz, "offset_s": int(got["offset_s"])}
	else:
		offset = offset_of(args.get("place"))
	if offset == null:
		return {"ok": false, "reason": "a birth place is a city, or its UTC offset at the birth (for example -03:00)"}
	var fig: Dictionary = BirthFigureScript.of_local(int(date[0]), int(date[1]), int(date[2]), int(hm[0]), int(hm[1]), int(offset))
	if fig.has("refused"):
		return {"ok": false, "reason": "the birth's %s is out of range" % String(fig["refused"])}
	fig = _exact_birth(fig, place)
	# (gd6, owner 2026-11-17 "app didn't ask user birth date") the act's one road is the person's
	# line in the chat (screen_model.birth_answer); its file is marked so. _load_birth drops a file
	# without the mark (an older build's, a seeded one): no birth unless the person typed it.
	var doc: Dictionary = {"kind": BIRTH_KIND, "v": BIRTH_STAMP_V, "given": fig["given"], "by": BIRTH_BY_CHAT}
	if not place.is_empty():
		doc["place"] = place
	if not _match_state.is_empty():
		doc["match"] = _match_state
	if not SafeWriteScript.write_json(_birth_path, doc):
		return {"ok": false, "reason": "the birth could not be kept on the phone: unsaved"}
	_birth = fig
	_birth_place = place
	return {"ok": true, "reason": "birth kept on this phone", "birth": _birth_view(), "offset_minutes": int(offset),
		"offset_s": int(place.get("offset_s", int(offset) * 60))}


func _load_birth() -> void:
	var got: Dictionary = SafeWriteScript.read_json(_birth_path)
	if not bool(got.get("ok", false)) or not (got.get("value") is Dictionary):
		return
	var doc: Dictionary = got["value"]
	if doc.get("match") is Dictionary:
		_match_state = (doc["match"] as Dictionary).duplicate(true)
	var given: Variant = doc.get("given")
	_birth_place = {}
	if String(doc.get("kind", "")) != BIRTH_KIND or not (given is Dictionary):
		return
	if String(doc.get("by", "")) != BIRTH_BY_CHAT or int(doc.get("v", 0)) != BIRTH_STAMP_V:
		print("hexy proof: connect_birth_dropped by=%s v=%s" % [String(doc.get("by", "none")), str(doc.get("v", 0))])
		return
	var date: Array = _date_of((given as Dictionary).get("date"))
	var hm: Array = _time_of((given as Dictionary).get("time"))
	var offset: Variant = offset_of((given as Dictionary).get("utc_offset_minutes"))
	if date.is_empty() or hm.is_empty() or offset == null:
		return
	var fig: Dictionary = BirthFigureScript.of_local(int(date[0]), int(date[1]), int(date[2]), int(hm[0]), int(hm[1]), int(offset))
	if not fig.has("refused"):
		_birth = fig
		var kept: Variant = doc.get("place")
		if kept is Dictionary and (kept as Dictionary).get("tz") is String and (kept as Dictionary).get("label") is String:
			var seconds: Variant = (kept as Dictionary).get("offset_s")
			if (seconds is int or seconds is float) and float(seconds) == float(int(seconds)) and absi(int(seconds)) <= BirthPlaceScript.MAX_OFFSET_S:
				_birth_place = {"label": String(kept["label"]), "tz": String(kept["tz"]), "offset_s": int(seconds)}
				_birth = _exact_birth(fig, _birth_place)


## Historic zone offsets can include seconds. Keep the old minute field for
## readers, but calculate both the birth and design from the exact instant.
static func _exact_birth(fig: Dictionary, place: Dictionary) -> Dictionary:
	if place.is_empty():
		return fig
	var given: Dictionary = fig["given"]
	var unix_s: int = int(fig["birth_unix"]) + int(given["utc_offset_minutes"]) * 60 - int(place["offset_s"])
	var exact: Dictionary = BirthFigureScript.of_utc(unix_s)
	exact["given"] = given
	return exact

## The match keeps only its two result numbers beside the local birth.
func match_state() -> Dictionary:
	return _match_state.duplicate(true)

func save_match_state(value: Dictionary) -> bool:
	var got: Dictionary = SafeWriteScript.read_json(_birth_path)
	if not bool(got.get("ok", false)) or not (got.get("value") is Dictionary):
		return false
	var doc: Dictionary = (got["value"] as Dictionary).duplicate(true)
	doc["match"] = value.duplicate(true)
	if not SafeWriteScript.write_json(_birth_path, doc):
		return false
	_match_state = value.duplicate(true)
	return true

## (B18) Only the match rule's own needs are taken from this whole figure.
func birth_figure() -> Variant:
	return null if _birth.is_empty() else _birth.duplicate(true)


func _birth_bits() -> Variant:
	if _birth.is_empty():
		return null
	return int(((_birth["personality"] as Dictionary)["sun"] as Dictionary)["bits"])


func _birth_view() -> Variant:
	if _birth.is_empty():
		return null
	var sun: Dictionary = (_birth["personality"] as Dictionary)["sun"]
	var d: Dictionary = _birth["design"]
	var has_design: bool = not is_nan(float(d["jd"]))
	var design: Variant = null
	if has_design:
		var ds: Dictionary = d["sun"]
		design = {"figure": int(ds["bits"]), "king_wen": int(ds["king_wen"]), "line": int(ds["line"]),
			"unix": int(round(float(d["unix"]))), "days_before": float(d["days_before_birth"])}
	var view: Dictionary = {"figure": int(sun["bits"]), "king_wen": int(sun["king_wen"]), "line": int(sun["line"]),
		"design": design, "profile": String(_birth["profile"]) if has_design else null,
		"given": (_birth["given"] as Dictionary).duplicate()}
	if not _birth_place.is_empty():
		view["place"] = _birth_place.duplicate()
	# (gd6, owner 2026-11-17) the cross of incarnation and the Moon, each {bits, king_wen, line}
	var cross: Dictionary = {}
	for k: Array in [["p_sun", "personality", "sun"], ["p_earth", "personality", "earth"], ["d_sun", "design", "sun"],
			["d_earth", "design", "earth"], ["moon", "design", "moon"], ["p_moon", "personality", "moon"]]:
		var side: Variant = _birth.get(k[1])
		var a: Variant = (side as Dictionary).get(k[2]) if side is Dictionary else null
		if a is Dictionary and (a as Dictionary).has("king_wen"):
			cross[k[0]] = {"bits": int(a["bits"]) if (a as Dictionary).has("bits") else -1, "king_wen": int(a["king_wen"]), "line": int(a["line"])}
	view["cross"] = cross
	return view


## [year, month, day] of "YYYY-MM-DD", [] when it is not one (the ranges are
## BirthFigure's to refuse).
static func _date_of(v: Variant) -> Array:
	if not (v is String):
		return []
	var parts: PackedStringArray = String(v).strip_edges().split("-")
	if parts.size() != 3:
		return []
	for p in parts:
		if not p.is_valid_int() or p.begins_with("+"):
			return []
	return [parts[0].to_int(), parts[1].to_int(), parts[2].to_int()]


## [hour, minute] of "HH:MM" (or a whole hour), [] when it is not one.
static func _time_of(v: Variant) -> Array:
	if v is int:
		return [int(v), 0]
	if not (v is String):
		return []
	var parts: PackedStringArray = String(v).strip_edges().split(":")
	if parts.size() != 2 or not parts[0].is_valid_int() or not parts[1].is_valid_int():
		return []
	return [parts[0].to_int(), parts[1].to_int()]


## Minutes east of UTC of "+HH:MM", "-HH", "UTC-3", "GMT+05:30", "Z" or "UTC"; a
## number is taken as minutes. null when it is not an offset (a place name).
static func offset_of(v: Variant) -> Variant:
	if v is int:
		return int(v)
	if v is float and is_finite(float(v)) and float(v) == floorf(float(v)):
		return int(v)
	if not (v is String):
		return null
	var s: String = String(v).strip_edges().to_upper()
	if s == "Z" or s == "UTC" or s == "GMT":
		return 0
	var re: RegEx = RegEx.create_from_string("^(?:UTC|GMT)?\\s*([+-])(\\d{1,2})(?::?(\\d{2}))?$")
	var m: RegExMatch = re.search(s)
	if m == null:
		return null
	var minutes: int = m.get_string(2).to_int() * 60 + (m.get_string(3).to_int() if m.get_string(3) != "" else 0)
	return -minutes if m.get_string(1) == "-" else minutes


# -- the dials ----------------------------------------------------------------------

## The three figures and their three distances (see the header).
static func dial_figures(me: Variant, world: Variant, hexy: Variant) -> Dictionary:
	var read: Dictionary = DialsScript.read(me, hexy, world)
	var dials: Dictionary = {}
	for name: String in DialsScript.DIALS:
		var p: Dictionary = read[name]
		var on: bool = bool(p["present"])
		dials[name] = {"distance": int(p["count"]) if on else null, "lines": (p["lines"] as Array).duplicate(),
			"mask": int(p["mask"]) if on else null}
	return {"me": me if DialsScript.is_figure(me) else null, "world": world if DialsScript.is_figure(world) else null,
		"hexy": hexy if DialsScript.is_figure(hexy) else null, "dials": dials, "checks": DialsScript.checks(read)}
