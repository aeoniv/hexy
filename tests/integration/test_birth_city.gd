extends SceneTree
## OWN TEST (lane bc1): THE BIRTH BY DATE AND CITY.
##
##   - the offline city index (packs/hexy-cities-v1): the credit stays in the file,
##     search folds accents, takes a prefix first, then a later
##     word, in population order ("york" before "new york"); the zone each city got
##     (Sao Paulo, Porto, Tokyo ...) and that the export preset ships the pack
##   - the offset of a zone at a birth: from the phone's rules (a stand-in provider
##     here), and an explicit refusal with none; never a guess
##   - birth_set by zone: the offset of the birth's own day, kept with city and zone
##     on this phone only, read back after a restart; refused without rules
##   - the ixloc adapter's tz_offset_s door (ixloc/4), and its answer on a plugin
##     that lacks it
##   - the ask in the chat, end to end: date, hour, a city typed, Hexy's best match
##     with yes / no chips, the next match on "no", birth_set called once with the
##     zone, the line said back; a host without rules asks the offset instead

const Model = preload("res://scripts/integration/screen_model.gd")
const BirthAsk = preload("res://scripts/integration/birth_ask.gd")
const BirthPlace = preload("res://scripts/integration/birth_place.gd")
const TickTime = preload("res://scripts/integration/tick_time.gd")
const SafeWriteScript = preload("res://scripts/logic/journal/safe_write.gd")
const IxLocAdapterScript = preload("res://scripts/logic/senses/adapters/ixloc_adapter.gd")
const Fakes = preload("res://tests/integration/support/screen_fakes.gd")
const BIRTH_FILE: String = "user://t_bc1_birth.json"
const HISTORY_FILE: String = "user://t_bc1_history.json"

var failed: bool = false


## The phone's time-zone rules, as a table: tz -> [winter seconds, summer seconds, first summer month, last summer month].
class Rules:
	extends RefCounted
	var calls: Array = []
	var table: Dictionary = {
		"Europe/Lisbon": [0, 3600, 4, 9],
		"America/Sao_Paulo": [-10800, -10800, 0, 0],
		"Asia/Tokyo": [32400, 32400, 0, 0],
	}

	func offset(tz: String, y: int, mo: int, d: int, h: int, mi: int) -> int:
		calls.append([tz, y, mo, d, h, mi])
		if not table.has(tz):
			return -2147483648
		var row: Array = table[tz]
		return int(row[1]) if mo >= int(row[2]) and mo <= int(row[3]) and int(row[2]) > 0 else int(row[0])


## A backend whose birth_set is the real tick_time's with the rules above (or none).
class Backend:
	extends RefCounted
	var calls: Array = []
	var tt: RefCounted
	var rules: Callable

	func _init(clock: Clock, p_rules: Callable) -> void:
		tt = TickTime.new(clock, null, BIRTH_FILE)
		rules = p_rules

	func act(id: String, args: Dictionary) -> Dictionary:
		calls.append([id, args])
		if id == "birth_set":
			return tt.birth_set(args, rules)
		return {"ok": true, "reason": "ok: " + id}

	func tick_keys() -> Dictionary:
		return tt.tick(null, 12)


func _initialize() -> void:
	_forget()
	_index()
	_search()
	_zones()
	_offsets()
	_tick_time()
	_adapter()
	_preset()
	_ask_machine()
	_ask_in_the_chat()
	_ask_without_rules()
	_forget()
	print("%s" % ("FAILED" if failed else "ALL PASSED"))
	quit(1 if failed else 0)


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true


func _forget() -> void:
	for f in [BIRTH_FILE, HISTORY_FILE]:
		for suffix in ["", ".bak", ".tmp"]:
			if FileAccess.file_exists(f + suffix):
				DirAccess.remove_absolute(ProjectSettings.globalize_path(f + suffix))


func _labels(rows: Array) -> Array:
	return rows.map(func(c): return String(c["label"]))


# -- the index --------------------------------------------------------------------------

func _index() -> void:
	var p := BirthPlace.new()
	check(p.ready() and p.size() > 30000, "the pack is read: %d cities" % p.size())
	check(p.source().contains("GeoNames cities15000, CC BY 4.0"), "the credit stays in the data file (%s)" % p.source())
	check(BirthPlace.fold("São Paulo") == "sao paulo" and BirthPlace.fold("Zürich") == "zurich" and BirthPlace.fold("ŁÓDŹ") == "lodz"
		and BirthPlace.fold("Reykjavík") == "reykjavik", "fold takes the accents off and lowers the case")
	var tiny := BirthPlace.new({"countries": ["A"], "regions": ["R"], "zones": ["Z/One"], "_source": "x",
		"cities": [["Alpha Beta", "", 0, 0, 1.0, 2.0, 0]]})
	check(tiny.size() == 1 and tiny.search("beta")[0]["tz"] == "Z/One", "a handed-in document works the same (a later word)")
	check(BirthPlace.new({"cities": 3}).search("alpha").is_empty(), "a broken document gives no match, no error")


func _search() -> void:
	var p := BirthPlace.new()
	var porto: Array = p.search("porto", 5)
	check(not porto.is_empty() and String(porto[0]["label"]) == "Porto Alegre, Rio Grande do Sul, Brazil",
		"porto: prefixes keep population order, Porto Alegre first (%s)" % str(_labels(porto)))
	check(porto.size() == 5 and _labels(porto).has("Porto, Portugal"), "porto: the limit holds and Porto follows (%s)" % str(_labels(porto)))
	var sp: Array = p.search("sao paulo", 3)
	check(not sp.is_empty() and String(sp[0]["name"]) == "São Paulo" and String(sp[0]["country"]) == "Brazil" and String(sp[0]["tz"]) == "America/Sao_Paulo",
		"sao paulo without the accent finds São Paulo (%s)" % str(_labels(sp)))
	check(_labels(p.search("são paulo", 3)) == _labels(sp), "the accent typed finds the same")
	check(_labels(p.search("sa\u0303o paulo", 3)) == _labels(sp), "decomposed accents find the same city")
	check(BirthPlace.fold("Hồ Chí Minh") == "ho chi minh", "Vietnamese accents fold too")
	check(_labels(p.search("  SAO   Paulo ", 3)) == _labels(sp), "capitals and spaces do not matter")
	var york: Array = p.search("york", 12)
	var labels: Array = _labels(york)
	var first_new: int = labels.find(labels.filter(func(l): return String(l).begins_with("New York"))[0]) if labels.any(func(l): return String(l).begins_with("New York")) else 99
	check(labels.size() >= 2 and String(labels[0]).begins_with("York,") and labels.find("York, England, United Kingdom") >= 0
		and labels.find("York, England, United Kingdom") < first_new, "york: York before New York (%s)" % str(labels))
	check(p.search("a").is_empty() and p.search("").is_empty() and p.search("zzzzqqq").is_empty(), "under two letters, or no such city: nothing")
	check(_labels(p.search("porto portugal", 2)).has("Porto, Portugal"), "the country after the name narrows it")
	check(_labels(p.search("tokyo", 1)) == ["Tokyo, Japan"], "tokyo: one match under limit 1 (%s)" % str(_labels(p.search("tokyo", 1))))
	var lisbon: Array = p.search("lisbon", 1)
	check(lisbon.size() == 1 and absf(float(lisbon[0]["lat"]) - 38.72) < 0.2 and absf(float(lisbon[0]["lon"]) + 9.14) < 0.2, "a match carries its coordinates")


func _zones() -> void:
	var p := BirthPlace.new()
	var want: Dictionary = {"sao paulo": "America/Sao_Paulo", "porto portugal": "Europe/Lisbon", "tokyo": "Asia/Tokyo", "lisbon": "Europe/Lisbon",
		"london": "Europe/London", "reykjavik": "Atlantic/Reykjavik", "kolkata": "Asia/Kolkata", "manaus": "America/Manaus",
		"honolulu": "Pacific/Honolulu", "phoenix": "America/Phoenix", "perth": "Australia/Perth", "buenos aires": "America/Argentina/Buenos_Aires"}
	for q: String in want:
		var got: Array = p.search(q, 1)
		check(not got.is_empty() and String(got[0]["tz"]) == String(want[q]), "%s -> %s (%s)" % [q, want[q], str(got[0]["tz"]) if not got.is_empty() else "none"])
	var us: Array = p.search("los angeles united states", 1)
	check(not us.is_empty() and String(us[0]["tz"]) == "America/Los_Angeles", "a United States city takes a United States zone (United States of America in the zone data)")
	var all_zoned: bool = true
	for q: String in ["chicago", "denver", "anchorage", "auckland", "moscow", "cairo", "nairobi", "lima"]:
		var g: Array = p.search(q, 1)
		all_zoned = all_zoned and not g.is_empty() and String(g[0]["tz"]).contains("/")
	check(all_zoned, "every city tried has an IANA zone")


# -- the offset ---------------------------------------------------------------------------

func _offsets() -> void:
	var rules := Rules.new()
	var cb := Callable(rules, "offset")
	var summer: Dictionary = BirthPlace.utc_offset_s("Europe/Lisbon", "1990-07-01", "14:30", cb)
	var winter: Dictionary = BirthPlace.utc_offset_s("Europe/Lisbon", "1990-01-15", "03:05", cb)
	check(bool(summer["ok"]) and int(summer["offset_s"]) == 3600 and int(summer["minutes"]) == 60, "Lisbon in July: +01:00 from the rules (%s)" % str(summer))
	check(bool(winter["ok"]) and int(winter["minutes"]) == 0, "Lisbon in January: +00:00, the same zone, another day (%s)" % str(winter))
	check(rules.calls[0] == ["Europe/Lisbon", 1990, 7, 1, 14, 30] and rules.calls[1] == ["Europe/Lisbon", 1990, 1, 15, 3, 5],
		"the rules are asked the zone and the civil moment of the birth (%s)" % str(rules.calls))
	var none: Dictionary = BirthPlace.utc_offset_s("Europe/Lisbon", "1990-07-01", "14:30")
	check(not bool(none["ok"]) and String(none["reason"]) == BirthPlace.NO_RULES, "no rules on this host: the explicit refusal (%s)" % str(none))
	var unknown: Dictionary = BirthPlace.utc_offset_s("Mars/Olympus", "1990-07-01", "14:30", cb)
	check(not bool(unknown["ok"]) and String(unknown["reason"]).begins_with(BirthPlace.NO_RULES), "a zone the rules do not know: refused, not guessed (%s)" % str(unknown))
	var broken: Dictionary = BirthPlace.utc_offset_s("Europe/Lisbon", "1990-07", "14:30", cb)
	check(not bool(broken["ok"]), "a date that is not one: refused")
	var wild: Dictionary = BirthPlace.utc_offset_s("Asia/Tokyo", "1990-07-01", "14:30", func(_a, _b, _c, _d, _e, _f): return 99 * 3600)
	check(not bool(wild["ok"]), "an offset no zone has: refused")
	var lmt: Dictionary = BirthPlace.utc_offset_s("Europe/Lisbon", "1900-01-01", "12:00", func(_a, _b, _c, _d, _e, _f): return -2205)
	check(bool(lmt["ok"]) and int(lmt["minutes"]) == -37, "an old local mean time with seconds is rounded to the minute (%s)" % str(lmt))
	check(int(lmt["offset_s"]) == -2205 and BirthPlace.offset_text(-2205) == "-00:36:45",
		"the exact seconds are retained and shown, independent of the legacy minute field")


func _tick_time() -> void:
	_forget()
	var clock: Clock = Clock.fake(0, 1_790_000_000_000, -180)
	var rules := Rules.new()
	var tt = TickTime.new(clock, null, BIRTH_FILE)
	# (gd6, phone build 172: Connect showed 2000-03-21) no birth but the person's typed answer
	var seeded: Dictionary = tt.birth_set({"date": "2000-03-21", "hour": "12:00", "place": "+00:00"})
	check(not bool(seeded["ok"]) and String(seeded["reason"]) == TickTime.NOT_TYPED and not FileAccess.file_exists(BIRTH_FILE)
		and tt.tick(null, 12).get("birth") == null, "a birth_set not from the chat answer: refused, nothing kept, no birth shown (%s)" % str(seeded))
	# (b174: the A22 kept a v1 "chat" file with 2000-03-21 from 2026-11-17) an old stamp is dropped on load
	var old := FileAccess.open(BIRTH_FILE, FileAccess.WRITE)
	old.store_string(JSON.stringify({"kind": "hexy.birth", "v": 1, "by": "chat", "given": {"date": "2000-03-21", "time": "15:00", "utc_offset_minutes": 0}}))
	old.close()
	check(TickTime.new(clock, null, BIRTH_FILE).tick(null, 12).get("birth") == null, "an old v1 birth file (2000-03-21): dropped, no date shown")
	DirAccess.remove_absolute(BIRTH_FILE)
	var none: Dictionary = tt.birth_set({"by": "chat", "date": "1990-07-01", "hour": "14:30", "tz": "Europe/Lisbon", "city": "Porto, Portugal"})
	check(not bool(none["ok"]) and String(none["reason"]) == BirthPlace.NO_RULES and not FileAccess.file_exists(BIRTH_FILE),
		"birth_set by zone with no rules: refused, nothing kept (%s)" % str(none))
	var ok: Dictionary = tt.birth_set({"by": "chat", "date": "1990-07-01", "hour": "14:30", "tz": "Europe/Lisbon", "city": "Porto, Portugal"}, Callable(rules, "offset"))
	check(bool(ok["ok"]) and int(ok["offset_minutes"]) == 60 and (ok["birth"]["given"] as Dictionary) == {"date": "1990-07-01", "time": "14:30", "utc_offset_minutes": 60},
		"birth_set by zone: the offset of that day (+60) is what the figure is cast with (%s)" % str(ok.get("birth")))
	var place: Dictionary = (ok["birth"] as Dictionary).get("place", {})
	check(place == {"label": "Porto, Portugal", "tz": "Europe/Lisbon", "offset_s": 3600}, "city label, zone and offset are kept (%s)" % str(place))
	var kept: Dictionary = SafeWriteScript.read_json(BIRTH_FILE)
	check(bool(kept.ok) and (kept.value as Dictionary).get("place") is Dictionary and (kept.value as Dictionary).keys().size() == 5 and String((kept.value as Dictionary).get("by", "")) == "chat",
		"kept on this phone, in the birth file only (%s)" % str(kept.get("value")))
	var again = TickTime.new(clock, null, BIRTH_FILE)
	var back: Variant = again.tick(null, 12).get("birth")
	check(back is Dictionary and (back as Dictionary).get("place") == place and int((back as Dictionary)["figure"]) == int(ok["birth"]["figure"]),
		"after a restart the same figure and the same city come back")
	var by_offset: Dictionary = tt.birth_set({"by": "chat", "date": "1990-07-01", "hour": "14:30", "place": "+01:00"})
	check(bool(by_offset["ok"]) and not (by_offset["birth"] as Dictionary).has("place") and int((by_offset["birth"] as Dictionary)["figure"]) == int(ok["birth"]["figure"]),
		"the same birth by a typed offset: the same figure, and no city kept")
	var east: Dictionary = tt.birth_set({"by": "chat", "date": "1990-07-01", "hour": "14:30", "tz": "Asia/Tokyo", "city": "Tokyo, Japan"}, Callable(rules, "offset"))
	check(bool(east["ok"]) and int(east["offset_minutes"]) == 540, "Tokyo is +09:00")
	check(not bool(tt.birth_set({"by": "chat", "date": "1990-07-01", "hour": "14:30"})["ok"]), "no place at all: refused")
	var historical: Dictionary = tt.birth_set({"by": "chat", "date": "1900-01-01", "hour": "12:00", "tz": "Europe/Lisbon", "city": "Lisbon, Portugal"},
		func(_a, _b, _c, _d, _e, _f): return -2205)
	var exact_unix: int = TickTime.BirthFigureScript.unix_of_local(1900, 1, 1, 12, 0, 0) + 2205
	check(bool(historical["ok"]) and int(tt.birth_figure()["birth_unix"]) == exact_unix,
		"the figure uses exact historical seconds, not the rounded minutes")
	var reloaded = TickTime.new(clock, null, BIRTH_FILE)
	check(int(reloaded.birth_figure()["birth_unix"]) == exact_unix,
		"the exact historical instant survives a restart without a rules provider")
	check(tt.save_match_state({"distance": 2}) and SafeWriteScript.read_json(BIRTH_FILE).value.place.offset_s == -2205,
		"saving a match keeps the local city and exact offset")
	_forget()


# -- the plugin door ----------------------------------------------------------------------

class FakeLoc extends RefCounted:
	signal location_changed(lat: float, lon: float, acc: float)
	signal heading_changed(deg: float)
	signal declination_changed(deg: float)
	signal heading_accuracy_changed(level: int)
	signal pose_changed(pose: String, tilt_deg: float)
	var version: String = "ixloc/4"
	func plugin_version() -> String:
		return version
	func tz_offset_s(tz: String, y: int, mo: int, d: int, h: int, mi: int) -> int:
		return 3600 if tz == "Europe/Lisbon" and y == 1990 and mo == 7 and d == 1 and h == 14 and mi == 30 else -2147483648


class OldLoc extends RefCounted:
	signal location_changed(lat: float, lon: float, acc: float)
	func plugin_version() -> String:
		return "ixloc/4"


func _adapter() -> void:
	var a = IxLocAdapterScript.new(FakeLoc.new())
	check(a.tz_offset_s("Europe/Lisbon", 1990, 7, 1, 14, 30) == 3600, "the adapter passes the zone and the civil moment to the plugin")
	check(a.tz_offset_s("Europe/Lisbon", 1990, 1, 1, 14, 30) == IxLocAdapterScript.TZ_ABSENT, "the plugin cannot know: the absent mark, not a number")
	var b = IxLocAdapterScript.new(OldLoc.new())
	check(b.tz_offset_s("Europe/Lisbon", 1990, 7, 1, 14, 30) == IxLocAdapterScript.TZ_ABSENT, "a plugin without the door answers absent")
	var c = IxLocAdapterScript.new(FakeLoc.new())
	c._override.version = "ixloc/2"
	check(c.tz_offset_s("Europe/Lisbon", 1990, 7, 1, 14, 30) == IxLocAdapterScript.TZ_ABSENT, "a stale ixloc/2 plugin is not asked")
	check(IxLocAdapterScript.TZ_ABSENT == BirthPlace.TZ_ABSENT, "the adapter and the module share the absent mark")


func _preset() -> void:
	var cfg := ConfigFile.new()
	check(cfg.load("res://export_presets.cfg") == OK, "export_presets.cfg reads")
	for sec: String in cfg.get_sections():
		if not sec.begins_with("preset.") or sec.ends_with(".options"):
			continue
		var include: String = String(cfg.get_value(sec, "include_filter", ""))
		var exclude: String = String(cfg.get_value(sec, "exclude_filter", ""))
		check("packs/hexy-cities-v1/cities.json".matchn("packs/hexy-cities-v1/*") and include.contains("packs/hexy-cities-v1/*"),
			"%s ships the city index (include_filter)" % sec)
		check(not exclude.contains("packs/"), "%s does not exclude packs" % sec)


# -- the ask ------------------------------------------------------------------------------

func _ask_machine() -> void:
	var ask := BirthAsk.new()
	ask.start()
	ask.take("21/04/1990", "pt_BR", -180, "2026-10-14")
	ask.take("07:30", "pt_BR", -180, "2026-10-14")
	check(ask.step == "place", "date, then hour, then the city")
	check(ask.take("here", "pt_BR", -180)["args"].is_empty() and ask.step == "place",
		"here never guesses the historical offset from today's clock")
	var r: Dictionary = ask.take("porto", "pt_BR", -180)
	check(String(r["say"]) == "Porto Alegre, Rio Grande do Sul, Brazil?" and ask.step == "confirm" and ask.offered() == "Porto Alegre, Rio Grande do Sul, Brazil" and r["args"].is_empty(), "the best match is offered as a question (%s)" % str(r["say"]))
	r = ask.take("no", "pt_BR", -180)
	check(ask.step == "confirm" and String(r["say"]) != "Porto Alegre, Rio Grande do Sul, Brazil?" and String(r["say"]).ends_with("?") and r["args"].is_empty(), "no brings the next match (%s)" % str(r["say"]))
	r = ask.take("Sao Paulo", "pt_BR", -180)
	check(String(r["say"]).begins_with("São Paulo") and ask.step == "confirm", "a name typed instead searches again (%s)" % str(r["say"]))
	r = ask.take("yes", "pt_BR", -180)
	check(r["args"] == {"date": "1990-04-21", "hour": "07:30", "tz": "America/Sao_Paulo", "city": "São Paulo, Brazil"} and String(r["how"]) == "city" and not ask.active(),
		"yes ends the ask with the date, the hour, the zone and the city (%s)" % str(r["args"]))
	ask.start()
	ask.take("1990-04-21", "", null)
	ask.take("07:30", "", null)
	r = ask.take("qqqq zzzz", "", null)
	check(String(r["say"]) == BirthAsk.NOT_FOUND and ask.step == "place", "no such city: asked again, the offset as the other way")
	r = ask.take("-03:00", "", null)
	check(r["args"] == {"date": "1990-04-21", "hour": "07:30", "place": -180} and String(r["how"]) == "offset", "an offset typed in the place's answer is taken as it is")
	ask.start()
	ask.take("1990-04-21", "", null)
	ask.take("07:30", "", null)
	ask.take("tokyo", "", null)
	for i in range(BirthAsk.MATCHES + 2):
		r = ask.take("no", "", null)
		if ask.step != "confirm":
			break
	check(ask.step == "place" and String(r["say"]) == BirthAsk.NO_MORE, "when the matches are spent, the city is asked again (%s)" % str(r["say"]))
	check(ask.take("later", "", null)["skip"] == true and not ask.active(), "later still puts it off at any step")


func _model(rules: Callable) -> Array:
	_forget()
	TickTime.history_path = HISTORY_FILE
	var clock: Clock = Clock.fake(0, 1_790_000_000_000, 60)
	var b := Backend.new(clock, rules)
	var m = Model.new()
	m.ring = b
	m.settings["teaching"] = ["dial"]
	var tk: Dictionary = Fakes.nothing()
	tk.merge(b.tick_keys(), true)
	tk["receipts_count"] = 4
	m.update(tk, 1000)
	m.turn_until_ms = 0
	m.go(7, 1050)
	m.turn_until_ms = 0
	m.tap_dial(0, 1100)
	return [m, b, clock]


## (b205c, mock v7) Connect's radar line and Reflect's journey line are the guide under every
## answer once the ask is done: the last of Hexy's own lines is read above them.
func _last_hexy(m, now: int) -> String:
	var bs: Array = m.chat_view(now).bubbles.filter(func(x): return String(x.side) == "hexy" and String(x.text) != "" and not String(x.get("guide", "")).begins_with("connect line") and not String(x.get("guide", "")).begins_with("reflect line"))
	return String(bs.back().text) if not bs.is_empty() else ""


func _chips(m, now: int) -> Array:
	var out: Array = []
	for b in m.chat_view(now).bubbles:
		for c in b.chips:
			out.append(String(c.label))
	return out


func _ask_in_the_chat() -> void:
	var rules := Rules.new()
	var made: Array = _model(Callable(rules, "offset"))
	var m = made[0]
	var b = made[1]
	check(m.birth_ask.active() and _last_hexy(m, 1100).begins_with(BirthAsk.ASK_DATE), "a tap on the human dial, birth absent: Hexy asks the date (the one-line example after it)")
	m.send("1990-07-01", 1200)
	check(_last_hexy(m, 1200) == BirthAsk.ASK_HOUR, "then the hour")
	m.send("14:30", 1300)
	check(_last_hexy(m, 1300) == BirthAsk.ASK_PLACE, "then the city, not an offset")
	m.send("porto", 1400)
	check(_last_hexy(m, 1400) == "Porto Alegre, Rio Grande do Sul, Brazil?" and _chips(m, 1400).has("yes") and _chips(m, 1400).has("no") and _chips(m, 1400).has("later"),
		"the best match as a question with a yes chip and a no chip (%s)" % str(_chips(m, 1400)))
	check(b.calls.filter(func(c): return c[0] == "birth_set").is_empty(), "nothing is kept before the yes")
	m.chip_pressed("birth|no", 1500)
	var second: String = _last_hexy(m, 1500)
	check(second != "Porto Alegre, Rio Grande do Sul, Brazil?" and second.ends_with("?") and m.birth_ask.active(), "the no chip brings the next match (%s)" % second)
	m.send("porto portugal", 1600)
	check(_last_hexy(m, 1600) == "Porto, Portugal?", "a country narrows the city search")
	m.chip_pressed("birth|yes", 1700)
	var sets: Array = b.calls.filter(func(c): return c[0] == "birth_set")
	check(sets.size() == 1 and sets[0][1] == {"by": "chat", "date": "1990-07-01", "hour": "14:30", "tz": "Europe/Lisbon", "city": "Porto, Portugal"},
		"yes: birth_set once with the zone and the city (%s)" % str(sets))
	check(_last_hexy(m, 1700) == "Kept on this phone: 1990-07-01, 14:30, Porto, Portugal, UTC+01:00." and not m.birth_ask.active(),
		"the line said back has the city and the offset of that day (%s)" % _last_hexy(m, 1700))
	var tk: Dictionary = b.tick_keys()
	check(tk["birth"] is Dictionary and (tk["birth"] as Dictionary).get("place") is Dictionary and tk["dial_figures"]["me"] != null,
		"the figure and the city reach the tick")
	var typed: Array = m.chat_view(1700).bubbles.filter(func(x): return String(x.side) == "me").map(func(x): return String(x.text))
	check(typed.has("porto") and typed.has("14:30"), "each answer is the person's bubble (%s)" % str(typed))
	# A typed "yes" works as the chip does.
	made = _model(Callable(rules, "offset"))
	m = made[0]
	m.send("1990-04-21", 1200)
	m.send("7:30", 1300)
	m.send("tokyo", 1400)
	m.send("yes", 1500)
	check(_last_hexy(m, 1500).begins_with("Kept on this phone: 1990-04-21, 07:30, Tokyo, Japan, UTC+09:00"), "a typed yes keeps it (%s)" % _last_hexy(m, 1500))


func _ask_without_rules() -> void:
	var made: Array = _model(Callable())
	var m = made[0]
	var b = made[1]
	m.send("1990-07-01", 1200)
	m.send("14:30", 1300)
	m.send("porto portugal", 1400)
	m.chip_pressed("birth|yes", 1500)
	check(_last_hexy(m, 1500) == BirthAsk.NO_RULES_ASK % "Porto, Portugal" and m.birth_ask.step == "place",
		"a host with no time-zone rules says so and asks the offset, the date and hour stand (%s)" % _last_hexy(m, 1500))
	m.send("+01:00", 1600)
	var sets: Array = b.calls.filter(func(c): return c[0] == "birth_set")
	check(sets.size() == 2 and sets[1][1] == {"by": "chat", "date": "1990-07-01", "hour": "14:30", "place": 60} and _last_hexy(m, 1600).begins_with("Kept on this phone: 1990-07-01, 14:30, UTC+01:00"),
		"the offset typed keeps the same birth (%s)" % _last_hexy(m, 1600))
	_forget()
