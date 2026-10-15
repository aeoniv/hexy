extends RefCounted
## (bd1, B17, D72, D97, bc1) THE BIRTH ASKED ONCE, in the chat: a small state
## machine the screen model drives. Hexy asks the date, then the hour, then the
## city, one at a time; each answer is the next text typed in the chat's own
## entry, read by scripts/logic/q6/birth_entry.gd. A wrong entry is asked
## again with one line; "later" puts the ask off (asked again only by a tap on
## a dial that holds the birth figure, or at the next first launch). This is the
## ONE road to the birth: 08 holds no Birth cell.
##
## THE CITY (bc1). A typed name is looked up in the phone's own offline index
## (birth_place.gd); Hexy answers with the best match as a question and the
## chat shows "yes" and "no" beside it. "no" brings the next match; a new name
## typed instead searches again. "yes" ends the ask with {date, hour, city, tz}:
## the act birth_set turns the zone into the offset of the birth's own day with
## the phone's time-zone rules, so nothing here guesses an offset. "here" asks
## for the city: today's phone offset cannot describe a historical birth. An
## offset typed as +HH:MM in the place's answer is taken as it is
## (the way out when a host has no time-zone rules). Nothing here calls an act:
## take() answers the args for birth_set and the model calls it once.

const Entry = preload("res://scripts/logic/q6/birth_entry.gd")
const BirthPlace = preload("res://scripts/integration/birth_place.gd")

const ASK_DATE: String = "When were you born? The date, as your phone writes it."
const ASK_HOUR: String = "At what hour? As HH:MM."
const ASK_PLACE: String = "In which city? Type its name."
const ASK_MATCH: String = "%s?"
const ASK_OTHER: String = "Not that one? Type the city again."
const AGAIN_DATE: String = "Not a birth date I can read. The date again?"
const AGAIN_HOUR: String = "Not an hour. As HH:MM, from 00:00 to 23:59?"
const AGAIN_PLACE: String = "Not a city. Type its name."
const NOT_FOUND: String = "I do not find that city. Another spelling, or its UTC offset as +HH:MM?"
const NO_MORE: String = "That was all I found. The city again?"
const NO_RULES_ASK: String = "This phone has no time-zone rules for %s. Its UTC offset at your birth, as +HH:MM?"
const LATER: String = "Later, then. Touch the dial when you want."
const LATER_LABEL: String = "later"
const YES_LABEL: String = "yes"
const NO_LABEL: String = "no"
## How many matches the "no" steps through.
const MATCHES: int = 5

const YES_WORDS: PackedStringArray = ["yes", "y", "yeah", "yep", "ok", "okay", "sim", "si", "sí", "oui", "ja", "correct", "right"]
const NO_WORDS: PackedStringArray = ["no", "n", "nope", "next", "nao", "não", "non", "nein"]

## "" idle, then "date", "hour", "place", "confirm" (a match waits for yes or no).
var step: String = ""
var _date: String = ""
var _hour: String = ""
var _found: Array[Dictionary] = []
var _at: int = 0
var places: RefCounted = BirthPlace.new()


func active() -> bool:
	return step != ""


## Starts at the date; the line Hexy says.
func start() -> String:
	step = "date"
	_date = ""
	_hour = ""
	_found = []
	_at = 0
	return ASK_DATE


func stop() -> void:
	step = ""


## One typed answer: {say: the line Hexy says next ("" none), args: the act
## birth_set's args when the three are held ({} else; {date, hour, tz, city} for a
## city, {date, hour, place: minutes} for an offset), skip: the person
## put it off, how: "city" | "offset" (how the place was had)}.
func take(text: String, locale: String, here_minutes: Variant, today: String = "") -> Dictionary:
	var out: Dictionary = {"say": "", "args": {}, "skip": false, "how": ""}
	if step == "":
		return out
	if Entry.is_later(text):
		step = ""
		out["say"] = LATER
		out["skip"] = true
		return out
	match step:
		"date":
			var d: String = Entry.date_of(text, locale, today)
			if d == "":
				out["say"] = AGAIN_DATE
			else:
				_date = d
				step = "hour"
				out["say"] = ASK_HOUR
		"hour":
			var h: String = Entry.hour_of(text)
			if h == "":
				out["say"] = AGAIN_HOUR
			else:
				_hour = h
				step = "place"
				out["say"] = ASK_PLACE
		"confirm":
			var word: String = text.strip_edges().to_lower().trim_suffix(".").trim_suffix("!")
			if YES_WORDS.has(word):
				var c: Dictionary = _found[_at]
				step = ""
				out["args"] = {"date": _date, "hour": _hour, "tz": String(c["tz"]), "city": String(c["label"])}
				out["how"] = "city"
			elif NO_WORDS.has(word):
				_at += 1
				if _at < _found.size():
					out["say"] = ASK_MATCH % String(_found[_at]["label"])
				else:
					step = "place"
					out["say"] = NO_MORE
			else:
				return _place(text, here_minutes, out)
		"place":
			return _place(text, here_minutes, out)
	return out


## The city being offered ("" when none waits).
func offered() -> String:
	return String(_found[_at]["label"]) if step == "confirm" and _at < _found.size() else ""


func _place(text: String, _here_minutes: Variant, out: Dictionary) -> Dictionary:
	step = "place"
	_found = []
	_at = 0
	var p: Dictionary = Entry.place_of(text)
	if p.has("here"):
		out["say"] = ASK_PLACE
		return out
	if p.has("offset"):
		return _done(int(p["offset"]), "offset", out)
	if p.is_empty():
		out["say"] = AGAIN_PLACE
		return out
	_found = places.search(String(p.get("name", text)), MATCHES)
	_at = 0
	if _found.is_empty():
		step = "place"
		out["say"] = NOT_FOUND
		return out
	step = "confirm"
	out["say"] = ASK_MATCH % String(_found[0]["label"])
	return out


## birth_set refused the whole: a host with no time-zone rules asks the city's
## offset instead (the date and hour stand); any other reason (a date out of the
## figure's range) asks again from the date with the act's own reason.
func refused(reason: String) -> String:
	if reason.begins_with(BirthPlace.NO_RULES):
		var city: String = String(_found[_at]["label"]) if _at < _found.size() and not _found.is_empty() else "that city"
		step = "place"
		_found = []
		return NO_RULES_ASK % city
	start()
	return "%s. %s" % [reason.trim_suffix("."), ASK_DATE]


func _done(minutes: int, how: String, out: Dictionary) -> Dictionary:
	step = ""
	out["args"] = {"date": _date, "hour": _hour, "place": minutes}
	out["how"] = how
	return out
