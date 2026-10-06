extends RefCounted
## THE BIRTH AS TYPED (step B17, D72) -- pure part: one answer typed in the
## chat's entry read as a date, an hour, a place or a UTC offset, in the form
## the act birth_set takes ({date: "YYYY-MM-DD", hour: "HH:MM", place: minutes
## east of UTC}). Nothing here reads a clock, a file, a sense or the locale:
## the caller hands in the phone's locale (for the order of a typed date) and
## the zone of "here" (the one clock's zone_minutes). Same text in, same answer
## out, on every phone.
##
## A wrong entry answers {} (the asker asks again with one line); the word
## "later" (or "skip", "not now") is read by is_later() and skips the ask.

## Locales whose short dates are month first (the rest read day first, ISO
## year first always). Only the language and the region are compared.
const MONTH_FIRST: PackedStringArray = ["en_US", "en_PH", "en_CA", "es_US", "en_AS", "en_GU", "en_UM", "en_VI", "en_PR", "en_MP", "en_FM", "en_MH"]
const LATER: PackedStringArray = ["later", "skip", "not now", "depois", "mais tarde", "luego", "más tarde", "plus tard"]
## The oldest birth taken, in years before today.
const MAX_AGE_YEARS: int = 120
const HERE: PackedStringArray = ["here", "aqui", "aquí", "ici", "hier"]


## Whether the text puts the ask off.
static func is_later(text: String) -> bool:
	return LATER.has(text.strip_edges().to_lower().trim_suffix("."))


## Whether a locale writes month before day ("en_US", "en-US", "en_US.UTF-8").
static func month_first(locale: String) -> bool:
	var l: String = locale.replace("-", "_").split(".")[0].split("@")[0]
	return MONTH_FIRST.has(l)


## The date typed: "1990-04-21" (year first, any locale), or day and month in
## the locale's order with "/", ".", "-" or spaces between ("21/04/1990" day
## first, "04/21/1990" month first); a year of four digits. A day past 12 in the
## month's place is read the other way only when the other way is a date.
## "YYYY-MM-DD" with zeros, or "" when it is not a real date. With `today`
## ("YYYY-MM-DD", the caller's local date from the one clock) a date after
## today or more than MAX_AGE_YEARS before it is "" too (asked again).
static func date_of(text: String, locale: String = "", today: String = "") -> String:
	var got: String = _date_raw(text, locale)
	if got == "" or today.length() != 10:
		return got
	var oldest: String = "%04d%s" % [today.substr(0, 4).to_int() - MAX_AGE_YEARS, today.substr(4)]
	if got > today or got < oldest:
		return ""
	return got


static func _date_raw(text: String, locale: String) -> String:
	var t: String = text.strip_edges()
	var re: RegEx = RegEx.create_from_string("^(\\d{1,4})\\s*[/.\\-\\s]\\s*(\\d{1,2})\\s*[/.\\-\\s]\\s*(\\d{1,4})$")
	var m: RegExMatch = re.search(t)
	if m == null:
		return ""
	var a: String = m.get_string(1)
	var b: int = m.get_string(2).to_int()
	var c: String = m.get_string(3)
	if a.length() == 4 and c.length() <= 2:
		return _iso(a.to_int(), b, c.to_int())
	if c.length() != 4 or a.length() > 2:
		return ""
	var y: int = c.to_int()
	var first: int = a.to_int()
	var got: String = _iso(y, first, b) if month_first(locale) else _iso(y, b, first)
	if got == "":
		got = _iso(y, b, first) if month_first(locale) else _iso(y, first, b)
	return got


## "HH:MM" (also "HH.MM", "HHhMM", a bare hour "7"), 00:00 to 23:59; "" else.
static func hour_of(text: String) -> String:
	var t: String = text.strip_edges().to_lower()
	var re: RegEx = RegEx.create_from_string("^(\\d{1,2})(?:\\s*[:.h]\\s*(\\d{2}))?h?$")
	var m: RegExMatch = re.search(t)
	if m == null:
		return ""
	var h: int = m.get_string(1).to_int()
	var mi: int = m.get_string(2).to_int() if m.get_string(2) != "" else 0
	if h > 23 or mi > 59:
		return ""
	return "%02d:%02d" % [h, mi]


## Minutes east of UTC of "+HH:MM", "-3", "UTC-03:00", "GMT+5:30", "Z", "UTC";
## within -12:00 to +14:00; null when it is not an offset.
static func offset_of(text: String) -> Variant:
	var s: String = text.strip_edges().to_upper().replace(" ", "")
	if s == "Z" or s == "UTC" or s == "GMT" or s == "UTC+0" or s == "GMT+0":
		return 0
	var re: RegEx = RegEx.create_from_string("^(?:UTC|GMT)?([+\\-])(\\d{1,2})(?::?(\\d{2}))?$")
	var m: RegExMatch = re.search(s)
	if m == null:
		return null
	var mi: int = m.get_string(3).to_int() if m.get_string(3) != "" else 0
	if mi > 59:
		return null
	var v: int = m.get_string(2).to_int() * 60 + mi
	v = -v if m.get_string(1) == "-" else v
	if v < -12 * 60 or v > 14 * 60:
		return null
	return v


## The place typed: {"here": true} for "here", {"offset": minutes} for an
## offset typed in its place, {"name": text} for a place's name (letters, at
## least two), {} for nothing a place can be.
static func place_of(text: String) -> Dictionary:
	var t: String = text.strip_edges()
	if HERE.has(t.to_lower().trim_suffix(".")):
		return {"here": true}
	var off: Variant = offset_of(t)
	if off != null:
		return {"offset": int(off)}
	var re: RegEx = RegEx.create_from_string("^[\\p{L}][\\p{L}\\s.,'\\-]+$")
	if re.search(t) != null:
		return {"name": t}
	return {}


## "+HH:MM" of minutes east (the form the asker says back).
static func offset_text(minutes: int) -> String:
	return "%s%02d:%02d" % ["-" if minutes < 0 else "+", absi(minutes) / 60, absi(minutes) % 60]


static func _iso(y: int, mo: int, d: int) -> String:
	if y < 1 or mo < 1 or mo > 12 or d < 1 or d > _days_in(y, mo):
		return ""
	return "%04d-%02d-%02d" % [y, mo, d]


static func _days_in(y: int, mo: int) -> int:
	if mo == 2:
		return 29 if (y % 4 == 0 and y % 100 != 0) or y % 400 == 0 else 28
	return 30 if [4, 6, 9, 11].has(mo) else 31
