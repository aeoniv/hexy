extends SceneTree
## OWN TEST (bd1, B17, D72): the birth as typed in the chat, read by the pure
## scripts/logic/q6/birth_entry.gd: the date in the locale's order (year first
## always), the hour as HH:MM, the place as a name, "here" or an offset, the
## offset as +HH:MM, and "later". A wrong entry reads as nothing ({} / "" /
## null), never a default. The file loads nothing and reads no clock.

const Entry = preload("res://scripts/logic/q6/birth_entry.gd")
const SRC: String = "res://scripts/logic/q6/birth_entry.gd"

var failures: int = 0


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failures += 1


func _init() -> void:
	# The date.
	check(Entry.date_of("1990-04-21") == "1990-04-21" and Entry.date_of("1990-4-1", "en_US") == "1990-04-01", "year first: any locale")
	check(Entry.date_of("21/04/1990", "pt_BR") == "1990-04-21" and Entry.date_of("21.04.1990", "de_DE") == "1990-04-21", "day first in pt_BR and de_DE")
	check(Entry.date_of("04/21/1990", "en_US") == "1990-04-21" and Entry.date_of("04-21-1990", "en-US") == "1990-04-21", "month first in en_US")
	check(Entry.date_of("03/04/1990", "en_US") == "1990-03-04" and Entry.date_of("03/04/1990", "fr_FR") == "1990-04-03", "an ambiguous date follows the locale")
	check(Entry.date_of("21/04/1990", "en_US") == "1990-04-21", "a day past 12 in the month's place is read the other way")
	check(Entry.date_of("1990-02-29") == "" and Entry.date_of("2000-02-29") == "2000-02-29" and Entry.date_of("1990-13-01") == ""
		and Entry.date_of("31/04/1990", "pt_BR") == "", "not a real day: nothing")
	check(Entry.date_of("") == "" and Entry.date_of("yesterday") == "" and Entry.date_of("21/04/90", "pt_BR") == "" and Entry.date_of("12:30") == "",
		"not a date: nothing (a two-digit year is not guessed)")
	# Bounded by today (the caller's local date): no future, no more than 120 years back.
	check(Entry.date_of("2026-10-06", "", "2026-10-06") == "2026-10-06" and Entry.date_of("2026-10-07", "", "2026-10-06") == ""
		and Entry.date_of("01/01/2030", "pt_BR", "2026-10-06") == "", "a date after today: nothing")
	check(Entry.date_of("1850-05-01", "", "2026-10-06") == "" and Entry.date_of("1906-10-05", "", "2026-10-06") == ""
		and Entry.date_of("1906-10-06", "", "2026-10-06") == "1906-10-06", "more than 120 years back: nothing (1850)")
	# The hour.
	check(Entry.hour_of("07:05") == "07:05" and Entry.hour_of("7:05") == "07:05" and Entry.hour_of("23.59") == "23:59"
		and Entry.hour_of("14h30") == "14:30" and Entry.hour_of("7") == "07:00", "HH:MM and its common forms")
	check(Entry.hour_of("24:00") == "" and Entry.hour_of("12:60") == "" and Entry.hour_of("noon") == "" and Entry.hour_of("") == "", "not an hour: nothing")
	# The offset.
	check(Entry.offset_of("-03:00") == -180 and Entry.offset_of("+05:30") == 330 and Entry.offset_of("UTC-3") == -180
		and Entry.offset_of("GMT+5:30") == 330 and Entry.offset_of("Z") == 0 and Entry.offset_of("+0545") == 345, "offsets in minutes east")
	check(Entry.offset_of("+15:00") == null and Entry.offset_of("-13") == null and Entry.offset_of("Lisbon") == null and Entry.offset_of("+3:75") == null,
		"out of -12:00..+14:00 or not one: null")
	check(Entry.offset_text(-180) == "-03:00" and Entry.offset_text(330) == "+05:30" and Entry.offset_text(0) == "+00:00", "said back as +HH:MM")
	# The place.
	check(Entry.place_of("here") == {"here": true} and Entry.place_of(" Here. ") == {"here": true} and Entry.place_of("aqui") == {"here": true}, "here")
	check(Entry.place_of("São Paulo") == {"name": "São Paulo"} and Entry.place_of("New York, NY") == {"name": "New York, NY"}, "a city's name")
	check(Entry.place_of("-03:00") == {"offset": -180}, "an offset typed in the place's turn")
	check(Entry.place_of("") == {} and Entry.place_of("42") == {} and Entry.place_of("x") == {}, "nothing a place can be: {}")
	# Later.
	check(Entry.is_later("later") and Entry.is_later(" Later. ") and Entry.is_later("skip") and not Entry.is_later("Lisbon"), "later skips")
	check(Entry.month_first("en_US.UTF-8") and not Entry.month_first("en_GB") and not Entry.month_first(""), "the locale's order")
	# Pure: loads nothing, reads no clock.
	var src: String = FileAccess.get_file_as_string(SRC)
	check(src != "" and not src.contains("load(") and not src.contains("Clock") and not src.contains("OS.") and not src.contains("Time."),
		"pure: no load, no clock, no OS")
	quit(1 if failures > 0 else 0)
