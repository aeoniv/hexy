extends RefCounted
## (bd1, B17, D72, D97) THE BIRTH ASKED ONCE, in the chat: a small state
## machine the screen model drives. Hexy asks the date, then the hour, then
## the place, one at a time; each answer is the next text typed in the chat's
## own entry, read by scripts/logic/q6/birth_entry.gd. A wrong entry is asked
## again with one line; "later" puts the ask off (asked again only by a tap on
## a dial that holds the birth figure, or at the next first launch).
##
## The place's offset at the birth: the phone holds no zone list and the
## port's coarse-place road (actions.gd, ixloc) gives a cell, never a zone. So
## "here" takes the engine's zone through the one clock (handed in as
## here_minutes: today's offset, daylight saving as it is now), and a named
## place asks its UTC offset as +HH:MM. Nothing here calls an act: take()
## answers the args for birth_set and the model calls it once.

const Entry = preload("res://scripts/logic/q6/birth_entry.gd")

const ASK_DATE: String = "When were you born? The date, as your phone writes it."
const ASK_HOUR: String = "At what hour? As HH:MM."
const ASK_PLACE: String = "Where? A city, or here."
const ASK_OFFSET: String = "I keep no list of places. The UTC offset of %s at your birth, as +HH:MM?"
const AGAIN_DATE: String = "Not a birth date I can read. The date again?"
const AGAIN_HOUR: String = "Not an hour. As HH:MM, from 00:00 to 23:59?"
const AGAIN_PLACE: String = "Not a place. A city, or here?"
const AGAIN_OFFSET: String = "Not an offset. As +HH:MM, for example -03:00?"
const LATER: String = "Later, then. Touch the dial when you want."
const LATER_LABEL: String = "later"

## "" idle, then "date", "hour", "place", "offset".
var step: String = ""
var _date: String = ""
var _hour: String = ""
var _place: String = ""


func active() -> bool:
	return step != ""


## Starts at the date; the line Hexy says.
func start() -> String:
	step = "date"
	_date = ""
	_hour = ""
	_place = ""
	return ASK_DATE


func stop() -> void:
	step = ""


## One typed answer: {say: the line Hexy says next ("" none), args: the act
## birth_set's {date, hour, place} when the three are held ({} else), skip:
## the person put it off, how: "here" | "offset" (how the offset was had)}.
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
		"place":
			var p: Dictionary = Entry.place_of(text)
			if p.has("here") and (here_minutes is int):
				return _done(int(here_minutes), "here", out)
			if p.has("offset"):
				return _done(int(p["offset"]), "offset", out)
			if p.is_empty():
				out["say"] = AGAIN_PLACE
			else:
				_place = String(p.get("name", "here"))
				step = "offset"
				out["say"] = ASK_OFFSET % _place
		"offset":
			var o: Variant = Entry.offset_of(text)
			if o == null:
				out["say"] = AGAIN_OFFSET
			else:
				return _done(int(o), "offset", out)
	return out


## birth_set refused the whole (a date out of the figure's range): ask again
## from the date with the act's own reason.
func refused(reason: String) -> String:
	start()
	return "%s. %s" % [reason.trim_suffix("."), ASK_DATE]


func _done(minutes: int, how: String, out: Dictionary) -> Dictionary:
	step = ""
	out["args"] = {"date": _date, "hour": _hour, "place": minutes}
	out["how"] = how
	return out
