extends RefCounted

## intent.md section 7: each real event lights its corner once, for good.
## Kept data is an Array of corner numbers (1..12), suitable for JSON round trips.
## Each call returns a copy; the shell persists it. Booleans mean verified events,
## not availability of a button, a request to act, or elapsed time.
static func born(kept: Array, six_lines_read: bool) -> Array:
	return _light(kept, 1, six_lines_read)

static func asked(kept: Array, ask_after_allow_all: bool) -> Array:
	return _light(kept, 2, ask_after_allow_all)

static func act_completed(kept: Array, sensed_to_end: bool) -> Array:
	return _light(kept, 3, sensed_to_end)

static func skill_practised(kept: Array, learned: bool) -> Array:
	return _light(kept, 4, learned)

static func skill_recorded(kept: Array, taught: bool) -> Array:
	return _light(kept, 5, taught)

static func hexy_linked(kept: Array, linked: bool) -> Array:
	return _light(kept, 6, linked)

static func skill_paid(kept: Array, paid_one_coin: bool) -> Array:
	return _light(kept, 7, paid_one_coin)

static func shared_act(kept: Array, happened: bool) -> Array:
	return _light(kept, 8, happened)

static func habit_formed(kept: Array, holds: bool) -> Array:
	return _light(kept, 9, holds)

## Corner 10: "the first line reopened after it closed". The caller must have
## witnessed this SAME line open, then close; opening an unseen line is not return.
static func line_reopened(kept: Array, closed_after_open: bool, opened_now: bool) -> Array:
	return _light(kept, 10, closed_after_open and opened_now)

## Corner 11: "the first act after a missed day". Local civil-day indices of
## actual acts, not a timer: at least one complete intervening day without an act.
## Null previous day means no previous act, not a missed day before birth.
static func act_after_missed_day(kept: Array, previous_act_day: Variant, act_day: int) -> Array:
	return _light(kept, 11, previous_act_day != null and act_day - int(previous_act_day) >= 2)

## Corner 12: "the first 'aligned today': no mark between me today and Hexy".
## Both actual six-bit figures must exist; me today comes from journal.today_figure.
static func aligned_today(kept: Array, me_today: Variant, hexy: Variant) -> Array:
	var held: bool = me_today != null and hexy != null
	return _light(kept, 12, held and int(me_today) >= 0 and int(me_today) < 64
		and int(hexy) >= 0 and int(hexy) < 64 and int(me_today) == int(hexy))

static func _light(kept: Array, corner: int, happened: bool) -> Array:
	# JSON reads numbers as floats. Normalize the kept set before membership
	# checks, so restoring then seeing the same event cannot append a duplicate.
	var out: Array = []
	for value: Variant in kept:
		if not (value is int or value is float):
			continue
		if not is_finite(float(value)) or value != int(value):
			continue
		var number: int = int(value)
		if number >= 1 and number <= 12 and not out.has(number):
			out.append(number)
	if happened and not out.has(corner):
		out.append(corner)
	return out
