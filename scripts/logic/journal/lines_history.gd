extends RefCounted

## THE LINES' HOURLY HISTORY (B8; interface.json oracle.history; D44, D46).
## A store of its own, kept apart from the journal (journal.gd) and from the
## wallet: one file of its own, written through SafeWrite (tmp, verify,
## rename, .bak kept).
##
## A SAMPLE is one row [day, hour, l1, ..., l6]: the local day (days since
## epoch in the local zone) and the local hour, both handed in from the one
## clock's frame (Clock local_day()["day"], local_time()["hour"]), and the six
## levels, 0 to 1, line 1 first. One row an hour: a second sample in the same
## hour replaces the first (the hour's latest levels). An hour with no sample
## is a HOLE and stays one: no row is ever written here that was not handed in.
##
## MINE AND THEIRS APART: my own rows, and each met Hexy's rows under the id
## of the Hexy they came from. give() hands my history out as a plain value for
## the exchange over the mesh; take() keeps one received the same way (the
## mesh wiring is step B6's).
##
## THE ORACLE'S RECORD rides in the same file and never in the exchange: every
## forecast made (OracleForecast's records) and, apart, every cast. Each new
## sample of mine settles the forecasts made for its hour (scored once).
##
## Open (build-order B8): how much history, from how many Hexys, a phone keeps,
## and for how long. Nothing is dropped here yet.

const SafeWriteScript := preload("res://scripts/logic/journal/safe_write.gd")
const ForecastScript := preload("res://scripts/logic/q6/oracle_forecast.gd")

const DEFAULT_PATH := "user://lines_history.json"
## What a history handed over the mesh says it is.
const KIND := "hexy.lines_history"
const VERSION := 1

var path: String = DEFAULT_PATH
var _mine: Dictionary = {}        # t -> row
var _met: Dictionary = {}         # hexy id -> {t -> row}
var _forecasts: Array = []
var _casts: Array = []
var _growth: Variant = null


func _init(p: String = DEFAULT_PATH, load_now: bool = true) -> void:
	path = p
	if load_now:
		load_file()


## The row of a sample, or [] when it is not one: six finite levels in 0..1,
## a day of 0 or more, an hour in 0..23.
static func row_of(levels: Variant, day: int, hour: int) -> Array:
	if not (levels is Array or levels is PackedFloat32Array or levels is PackedFloat64Array):
		return []
	if levels.size() != ForecastScript.LINES or day < 0 or hour < 0 or hour >= ForecastScript.HOURS:
		return []
	var row: Array = [day, hour]
	for v: Variant in levels:
		if not (v is float or v is int):
			return []
		var f: float = float(v)
		if not is_finite(f) or f < 0.0 or f > 1.0:
			return []
		row.append(f)
	return row


## Records my sample for a local day and hour, settles the forecasts made for
## that hour and saves. False when it is not a sample (nothing kept) or when
## the file could not be written.
func record(levels: Variant, day: int, hour: int) -> bool:
	var row: Array = row_of(levels, day, hour)
	if row.is_empty():
		return false
	_growth = null
	_mine[ForecastScript.hour_index(day, hour)] = row
	ForecastScript.settle(_forecasts, mine(), met())
	return save()


## My rows, oldest first.
func mine() -> Array:
	return _sorted(_mine)


## {hexy id: rows, oldest first} of every Hexy met.
func met() -> Dictionary:
	var out: Dictionary = {}
	for id: Variant in _met:
		out[id] = _sorted(_met[id])
	return out


func met_ids() -> PackedStringArray:
	var ids: PackedStringArray = PackedStringArray()
	for id: Variant in _met:
		ids.append(String(id))
	ids.sort()
	return ids


## The six levels at a local day and hour, mine ("") or a met Hexy's; [] for
## a hole.
func levels_at(day: int, hour: int, hexy: String = "") -> Array:
	var h: Dictionary = _mine if hexy == "" else _met.get(hexy, {})
	var row: Variant = h.get(ForecastScript.hour_index(day, hour))
	return (row as Array).slice(2) if row is Array else []


## My history as a plain value for the exchange: {kind, v, hexy, rows}. The
## oracle's record is not in it.
func give(my_id: String) -> Dictionary:
	return {"kind": KIND, "v": VERSION, "hexy": my_id, "rows": mine()}


## Keeps a history received (a value give() made on another phone) under the
## Hexy it came from, merged with what was kept of it before (a received hour
## replaces that hour). Refused whole, nothing kept, when it is not one: no id,
## another kind, or a row that is not a sample. True when it is on disk.
func take(value: Dictionary) -> bool:
	var id: String = String(value.get("hexy", ""))
	if id == "" or String(value.get("kind", "")) != KIND or not (value.get("rows") is Array):
		return false
	var got: Dictionary = {}
	for r: Variant in value["rows"]:
		var row: Array = _row_in(r)
		if row.is_empty():
			return false
		got[ForecastScript.hour_index(int(row[0]), int(row[1]))] = row
	var kept: Dictionary = _met.get(id, {})
	kept.merge(got, true)
	_met[id] = kept
	return save()


## Keeps a forecast made (OracleForecast.forecast's record).
func add_forecast(f: Dictionary) -> bool:
	if f.is_empty() or String(f.get("method", "")) == "cast":
		return false
	_growth = null
	_forecasts.append(f.duplicate(true))
	return save()


## Keeps a cast (OracleForecast.cast's record), apart from the forecasts.
func add_cast(c: Dictionary) -> bool:
	if String(c.get("method", "")) != "cast":
		return false
	_casts.append(c.duplicate(true))
	return save()


func forecasts() -> Array:
	return _forecasts.duplicate(true)


func casts() -> Array:
	return _casts.duplicate(true)


func save() -> bool:
	var met_rows: Dictionary = {}
	for id: Variant in _met:
		met_rows[id] = _sorted(_met[id])
	return SafeWriteScript.write_json(path, {"kind": KIND, "v": VERSION, "mine": mine(), "met": met_rows,
		"forecasts": _forecasts, "casts": _casts})


## Loads the file. False when there is none or it cannot be read (the store
## is then empty). A row in it that is not a sample is left out.
func load_file() -> bool:
	_growth = null
	_mine = {}
	_met = {}
	_forecasts = []
	_casts = []
	var got: Dictionary = SafeWriteScript.read_json(path)
	if not bool(got.get("ok", false)) or not (got.get("value") is Dictionary):
		return false
	var data: Dictionary = got["value"]
	if String(data.get("kind", "")) != KIND:
		return false
	_mine = _rows_in(data.get("mine", []))
	var met_data: Variant = data.get("met", {})
	if met_data is Dictionary:
		for id: Variant in met_data:
			if String(id) != "":
				_met[String(id)] = _rows_in(met_data[id])
	for f: Variant in data.get("forecasts", []):
		if f is Dictionary:
			_forecasts.append(f)
	for c: Variant in data.get("casts", []):
		if c is Dictionary:
			_casts.append(c)
	return true


static func _rows_in(rows: Variant) -> Dictionary:
	var out: Dictionary = {}
	if not (rows is Array):
		return out
	for r: Variant in rows:
		var row: Array = _row_in(r)
		if not row.is_empty():
			out[ForecastScript.hour_index(int(row[0]), int(row[1]))] = row
	return out


## A row read back (from the file or the mesh: JSON numbers are floats), or []
## when it is not a sample. The day and hour must be whole numbers.
static func _row_in(r: Variant) -> Array:
	if not (r is Array) or (r as Array).size() != 2 + ForecastScript.LINES:
		return []
	var a: Array = r
	for k in range(2):
		if not (a[k] is int or (a[k] is float and is_finite(float(a[k])) and float(a[k]) == floorf(float(a[k])))):
			return []
	return row_of(a.slice(2), int(a[0]), int(a[1]))


static func _sorted(h: Dictionary) -> Array:
	var ts: Array = h.keys()
	ts.sort()
	var out: Array = []
	for t: Variant in ts:
		out.append((h[t] as Array).duplicate())
	return out


## Growth reads distinct recorded days and consecutive completed score weeks.
## Missing weeks break the trend; casts never count as forecast evidence.
func growth_evidence() -> Dictionary:
	if _growth != null:
		return _growth.duplicate()
	_growth = _growth_evidence()
	return _growth.duplicate()


func _growth_evidence() -> Dictionary:
	var days: Dictionary = {}
	for row: Array in mine():
		days[int(row[0])] = true
	var out: Dictionary = {}
	if days.is_empty():
		return out
	out["tendency_days"] = days.size()
	var last_day: int = int(mine().back()[0])
	var weeks: Dictionary = {}
	for f: Dictionary in _forecasts:
		if f.get("method") == "cast" or not f.has("came") or not f.has("surprise"):
			continue
		var week: int = int(f["for"]) / (24 * 7)
		if week >= last_day / 7:
			continue
		var values: Array = weeks.get(week, [])
		values.append(float(f.surprise))
		weeks[week] = values
	if weeks.is_empty():
		return out
	var means: Dictionary = {}
	for week: int in weeks:
		var sum: float = 0.0
		for value: float in weeks[week]:
			sum += value
		means[week] = sum / weeks[week].size()
	var w: int = last_day / 7 - 1
	var falling: int = 0
	while means.has(w) and means.has(w - 1) and means[w] < means[w - 1]:
		falling += 1
		w -= 1
	out["surprise_falling_weeks"] = falling
	return out
