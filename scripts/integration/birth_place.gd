extends RefCounted
## (bc1, D72) THE BIRTH PLACE BY CITY: a typed city name found in the phone's own
## offline index, and the UTC offset of its time zone at the birth.
##
## THE INDEX. packs/hexy-cities-v1/cities.json, made by tools/data/make_cities.py
## from GeoNames cities15000 (CC BY 4.0): 34 thousand cities in population order,
## each with a country, a region, rounded coordinates and an IANA time zone (the
## nearest entry of city-timezones in the same country). The coordinates feed the
## zone and nothing else; no row leaves the phone. Read once, on the first search.
##
## SEARCH (as apps/hexmana/src/cities.ts does it): the query and the names are
## folded (accents off, lower case); at least two letters; names that start
## with the query first, then a later word that starts
## with it, then anywhere (also a query of several words that all occur, in any
## order: "los angeles united states"); inside a tier the file's population order stands, so
## "york" offers York before New York; "porto" offers Porto Alegre before Porto.
##
## THE OFFSET. A zone name alone gives no offset: the daylight saving and the
## rule changes of the birth's year are the phone's own time-zone rules (the ixloc
## plugin, java.time). They arrive as a provider Callable(tz, y, mo, d, h, mi) ->
## seconds east of UTC (IxLocAdapter.TZ_ABSENT when it cannot know). With no provider
## (a PC) the answer is the explicit NO_RULES refusal. An offset is never guessed.

const PACK_PATH: String = "res://packs/hexy-cities-v1/cities.json"
const NO_RULES: String = "no time-zone rules on this host"
## What a provider answers when it cannot know (the plugin's Int.MIN_VALUE).
const TZ_ABSENT: int = -2147483648
const MIN_QUERY: int = 2
## No real zone is further from UTC than this (seconds); more is a broken answer.
const MAX_OFFSET_S: int = 18 * 3600

## The groups of letters folded to a plain one (the typed query and the region and
## country names; a city carries its own ascii name).
const FOLDS: Array = [
	["àáâãäåāăąǎǟǡǻȁȃȧḁạảấầẩẫậắằẳẵặ", "a"], ["çćĉċčḉ", "c"], ["ďđḋḍḏḑḓ", "d"], ["èéêëēĕėęěȅȇȩḕḗḙḛḝẹẻẽếềểễệ", "e"], ["ĝğġģǧǵḡ", "g"], ["ĥħȟḣḥḧḩḫẖ", "h"],
	["ìíîïĩīĭįıǐȉȋḭḯỉị", "i"], ["ĵǰ", "j"], ["ķǩḱḳḵ", "k"], ["ĺļľŀłḷḹḻḽ", "l"], ["ñńņňŉǹṅṇṉṋ", "n"], ["òóôõöøōŏőǒơǫǭȍȏȫȭȯȱṍṏṑṓọỏốồổỗộớờởỡợ", "o"],
	["ŕŗřȑȓṙṛṝṟ", "r"], ["śŝşšșṡṣṥṧṩ", "s"], ["ţťŧțṫṭṯṱẗ", "t"], ["ùúûüũūŭůűųǔưǖǘǚǜȕȗṳṵṷṹṻụủứừửữự", "u"], ["ŵẁẃẅẇẉẘ", "w"], ["ýÿŷȳẏẙỳỵỷỹ", "y"], ["źżžẑẓẕ", "z"],
	["ß", "ss"], ["æ", "ae"], ["œ", "oe"], ["þ", "th"], ["ð", "d"],
]

static var _fold_map: Dictionary = {}
## The index read from the pack, shared by every instance that was not handed a document.
static var _shared: Dictionary = {}

var _doc: Dictionary = {}
var _keys: PackedStringArray = PackedStringArray()
var _countries_f: PackedStringArray = PackedStringArray()
var _regions_f: PackedStringArray = PackedStringArray()
var _loaded: bool = false
var _injected: bool = false


## `doc` is a test's own small index (the pack's shape); empty reads the pack.
func _init(doc: Dictionary = {}) -> void:
	if not doc.is_empty():
		_doc = doc
		_injected = true


## Letters without accents, lower case; every other mark as it is.
static func fold(text: String) -> String:
	if _fold_map.is_empty():
		for g: Array in FOLDS:
			for ch: String in String(g[0]):
				_fold_map[ch] = String(g[1])
	var low: String = text.to_lower()
	var out: String = ""
	for i in range(low.length()):
		var ch: String = low[i]
		if low.unicode_at(i) >= 0x0300 and low.unicode_at(i) <= 0x036f:
			continue
		out += String(_fold_map[ch]) if _fold_map.has(ch) else ch
	return out


## The index is held (the pack was read, or a test's document is valid).
func ready() -> bool:
	return _load()


## How many cities the index holds (0 when it could not be read).
func size() -> int:
	return (_doc.get("cities") as Array).size() if _load() else 0


## The source line of the data, for the credit.
func source() -> String:
	return String(_doc.get("_source", "")) if _load() else ""


## Up to `limit` cities matching `query`: [{label: "City, Region, Country", name,
## country, lat, lon, tz}], best first; [] for a query under two letters or
## when the index is missing.
func search(query: String, limit: int = 8) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var q: String = fold(query.replace(",", " ").strip_edges())
	while q.contains("  "):
		q = q.replace("  ", " ")
	if q.length() < MIN_QUERY or limit < 1 or not _load():
		return out
	var tiers: Array = [[], [], []]
	var words: PackedStringArray = q.split(" ", false)
	var rows: Array = _doc["cities"]
	for i in range(_keys.size()):
		var k: String = _keys[i]
		var at: int = k.find(q)
		var tier: int = 2
		if at >= 0:
			tier = 0 if at == 0 else (1 if k[at - 1] == " " else 2)
		elif words.size() < 2 or not _has_all(k, words):
			continue
		var bucket: Array = tiers[tier]
		if bucket.size() < limit:
			bucket.append(i)
		if (tiers[0] as Array).size() >= limit:
			break
	for t: Array in tiers:
		for i: int in t:
			if out.size() >= limit:
				return out
			out.append(_city(rows[i] as Array))
	return out


## The UTC offset of zone `tz` at the civil moment `date` ("YYYY-MM-DD") and
## `hour` ("HH:MM"), asked of `provider` (see the header): {ok, offset_s, minutes,
## reason}. Minutes are a rounded legacy field; offset_s is exact.
static func utc_offset_s(tz: String, date: String, hour: String, provider: Callable = Callable()) -> Dictionary:
	if not provider.is_valid():
		return {"ok": false, "offset_s": 0, "minutes": 0, "reason": NO_RULES}
	var d: PackedStringArray = date.strip_edges().split("-")
	var h: PackedStringArray = hour.strip_edges().split(":")
	if tz.strip_edges() == "" or d.size() != 3 or h.size() != 2 or not d[0].is_valid_int() or not d[1].is_valid_int() \
			or not d[2].is_valid_int() or not h[0].is_valid_int() or not h[1].is_valid_int():
		return {"ok": false, "offset_s": 0, "minutes": 0, "reason": "a zone, a date YYYY-MM-DD and an hour HH:MM are needed"}
	var got: Variant = provider.call(tz.strip_edges(), d[0].to_int(), d[1].to_int(), d[2].to_int(), h[0].to_int(), h[1].to_int())
	if not (got is int) or int(got) == TZ_ABSENT or absi(int(got)) > MAX_OFFSET_S:
		return {"ok": false, "offset_s": 0, "minutes": 0, "reason": "%s: %s" % [NO_RULES, tz]}
	var s: int = int(got)
	return {"ok": true, "offset_s": s, "minutes": int(roundf(float(s) / 60.0)), "reason": ""}


static func _has_all(key: String, words: PackedStringArray) -> bool:
	for w: String in words:
		if not key.contains(w):
			return false
	return true


## The exact offset said back after saving, including historic seconds when held.
static func offset_text(seconds: int) -> String:
	var n: int = absi(seconds)
	var out: String = "%s%02d:%02d" % ["-" if seconds < 0 else "+", n / 3600, (n % 3600) / 60]
	return out + (":%02d" % (n % 60) if n % 60 != 0 else "")


# -- the index -----------------------------------------------------------------------

func _load() -> bool:
	if _loaded:
		return true
	if not _injected:
		if _shared.is_empty():
			_shared = _read(PACK_PATH)
		_doc = _shared
	if _doc.is_empty() or not (_doc.get("cities") is Array) or not (_doc.get("countries") is Array) \
			or not (_doc.get("regions") is Array) or not (_doc.get("zones") is Array):
		return false
	_countries_f.clear()
	_regions_f.clear()
	for c: Variant in (_doc["countries"] as Array):
		_countries_f.append(fold(String(c)))
	for r: Variant in (_doc["regions"] as Array):
		_regions_f.append(fold(String(r)))
	var rows: Array = _doc["cities"]
	_keys.resize(rows.size())
	for i in range(rows.size()):
		var row: Array = rows[i]
		var name: String = String(row[0])
		var ascii: String = String(row[1])
		var base: String = fold(name)
		var region: String = _regions_f[int(row[3])] if int(row[3]) >= 0 and int(row[3]) < _regions_f.size() else ""
		var key: String = base
		if region != "" and region != base:
			key += " " + region
		var country: int = int(row[2])
		if country >= 0 and country < _countries_f.size():
			key += " " + _countries_f[country]
		if ascii != "":
			key += " " + fold(ascii)
		_keys[i] = key
	_loaded = true
	return true


static func _read(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	return parsed as Dictionary if parsed is Dictionary else {}


func _city(row: Array) -> Dictionary:
	var name: String = String(row[0])
	var country: String = String((_doc["countries"] as Array)[int(row[2])]) if int(row[2]) >= 0 else ""
	var region: String = String((_doc["regions"] as Array)[int(row[3])]) if int(row[3]) >= 0 else ""
	var parts: PackedStringArray = PackedStringArray([name])
	if region != "" and region != name:
		parts.append(region)
	if country != "":
		parts.append(country)
	return {"label": ", ".join(parts), "name": name, "country": country, "lat": float(row[4]), "lon": float(row[5]),
		"tz": String((_doc["zones"] as Array)[int(row[6])])}
