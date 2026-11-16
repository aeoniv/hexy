extends RefCounted
## THE MANDALA MUST INFORM — v9 step 3. Twelve rows, one per mark on the ring,
## and every string in them is read off code that really runs.
##
## THE RING DRAWS ONE WORD PER MARK and that is the whole of what fits on the
## glass. A word is a label, not an explanation: `moving` beside a dot says
## nothing about what moving DOES to Hexy, and a person who taps it deserves the
## sentence rather than a second label. So the glass keeps the word and this file
## keeps the sentence, in four fields:
##
##   `name`     the one word already drawn beside the mark
##   `what`     what the mark is, in six plain words or fewer
##   `fed_by`   which organ and which signal actually produces it
##   `changes`  what it does to the creature, in eight words or fewer
##
## ── EVERY ROW IS QUOTED FROM A FUNCTION, AND THE COMMENT NAMES IT ───────────
##
## Each row below carries the file, function and line it was read from. That is
## not decoration: two of the six needs are fed by NOTHING in this app, and the
## only way to say so honestly rather than inventing a sensor for them is to
## have gone and looked. `food` and `breath` have no feed anywhere in
## `creature_organ.gd` or `ambient_sense.gd` — the only thing that moves them is
## `character.gd`'s decay on the clock, and their rows say exactly that.
##
## ── IT READS NOTHING AND HOLDS NOTHING ──────────────────────────────────────
##
## Static functions over constants. No node, no snapshot, no clock. The `now`
## line is BUILT here from values handed in, so the card that shows it and the
## suite that pins it stand on the same arithmetic.

## The two kinds of mark on the ring: an inner arc is a need, an outer dot is a
## driver. Strings rather than an enum so a failure names what it saw.
const KIND_NEED := "need"
const KIND_DRIVER := "driver"

## ── THE LEGEND, AND IT IS FOR DRIVERS ONLY ──────────────────────────────────
##
## The three states `mandala.dot_state` answers with, spelled out. A need arc
## has no state — it has a level — so its card carries no legend.
const LEGEND := "lit = feeding now / dim = off or no consent / hollow = no add-on"

## The three labels down the left of every card, and the fourth for the live
## value. Kept here so the card and the suite cannot disagree about the words.
const L_WHAT := "what"
const L_FED := "fed by"
const L_CHANGES := "changes"
const L_NOW := "now"

## The way out of a card that is drawn rather than built out of Buttons.
const CLOSE := "[ close ]"

## ── THE TWELVE ROWS ─────────────────────────────────────────────────────────
##
## SIX NEEDS FIRST, in `creature.gd::NEEDS` order (body, food, breath, rest,
## focus, connection), then SIX DRIVERS in `mandala.gd::DOTS` order (moving,
## screen, seen, heard, met, time). The suite asserts both orders against those
## two files, so a rename in either leaves a red run rather than a card naming a
## mark that no longer exists.
const ROWS := [
	# ── 1 BODY ──────────────────────────────────────────────────────────────
	# fed_by: ambient_sense.gd::_close_window L147 emits LINE_BODY from the
	#   accelerometer's moving fraction; creature_organ.gd::found() L177 feeds
	#   LINE_BODY with FEED_FOUND when a find lands.
	# changes: character.gd HALF_LIVES L87 — LINE_BODY: 18.0 hours.
	{"kind": KIND_NEED, "name": "body",
		"what": "how much you have moved",
		"fed_by": "motion accelerometer window, vision found",
		"changes": "raises line 1; decays 18h half-life"},

	# ── 2 FOOD ──────────────────────────────────────────────────────────────
	# fed_by: NOTHING. No emit or feed call anywhere names LINE_FOOD — not
	#   ambient_sense.gd::_close_window, not creature_organ.gd::heard/found/met.
	#   Only decay moves it, off creature_organ.gd::_creature_now_ms L92.
	# changes: character.gd HALF_LIVES L88 — LINE_FOOD: 6.0 hours, the fastest.
	{"kind": KIND_NEED, "name": "food",
		"what": "hunger this app cannot see",
		"fed_by": "nothing yet; only the clock drains it",
		"changes": "falls alone; 6h half-life, the fastest"},

	# ── 3 BREATH ────────────────────────────────────────────────────────────
	# fed_by: NOTHING, the same as food — no LINE_BREATH emit or feed exists.
	# changes: character.gd HALF_LIVES L89 — LINE_BREATH: 12.0 hours.
	{"kind": KIND_NEED, "name": "breath",
		"what": "calm this app cannot see",
		"fed_by": "nothing yet; only the clock drains it",
		"changes": "falls alone; decays 12h half-life"},

	# ── 4 REST ──────────────────────────────────────────────────────────────
	# fed_by: ambient_sense.gd::_close_window L153 emits LINE_REST from
	#   `_night_still`, which L128 counts only when the phone is still, the app
	#   is off screen and `_is_night` L171 agrees on the local hour.
	# changes: character.gd HALF_LIVES L90 — LINE_REST: 20.0 hours.
	{"kind": KIND_NEED, "name": "rest",
		"what": "still and dark, at night",
		"fed_by": "motion stillness, clock says night",
		"changes": "raises line 4; decays 20h half-life"},

	# ── 5 FOCUS ─────────────────────────────────────────────────────────────
	# fed_by: creature_organ.gd::heard() L168 feeds LINE_FOCUS with FEED_VOICE;
	#   ambient_sense.gd::_close_window L161 emits LINE_FOCUS from the fraction
	#   of the window the app was NOT on screen — the anti-feed.
	# changes: character.gd HALF_LIVES L91 — LINE_FOCUS: 8.0 hours.
	{"kind": KIND_NEED, "name": "focus",
		"what": "attention, gathered away from here",
		"fed_by": "audio heard, motion off-screen window",
		"changes": "raises line 5; decays 8h half-life"},

	# ── 6 CONNECTION ────────────────────────────────────────────────────────
	# fed_by: creature_organ.gd::met() L190 feeds LINE_CONNECTION with FEED_MET
	#   and CharacterScript.ATTESTED; creature.gd::feed L125 refuses any other
	#   source, and ambient_sense.gd never emits this line at all (L37).
	# changes: FEED_MET L70 is 0.5; character.gd HALF_LIVES L92 is 96.0 hours.
	{"kind": KIND_NEED, "name": "connection",
		"what": "company, somebody really met",
		"fed_by": "radar met, attested by a peer",
		"changes": "raises line 6 by 0.5; 96h half-life"},

	# ── DOT 1 MOVING ────────────────────────────────────────────────────────
	# fed_by: oracle_wiring.gd::_moving_now L705 reads the accelerometer against
	#   ambient_sense.gd's own WALK_DEV_MS2; the same magnitude is argument one
	#   of ambient.sample, wired in creature_organ.gd::bind L150.
	# changes: ambient_sense.gd::_close_window L147 — MOTION_CAP 0.08 a window.
	{"kind": KIND_DRIVER, "name": "moving",
		"what": "the phone moved more than sway",
		"fed_by": "motion organ, the accelerometer",
		"changes": "feeds body, up to 0.08 a window"},

	# ── DOT 2 SCREEN ────────────────────────────────────────────────────────
	# fed_by: oracle_wiring.gd::_app_on_screen L714 reads creature_organ's
	#   `_app_visible` L104, which is argument two of ambient.sample.
	# changes: ambient_sense.gd::_close_window L161 — FOCUS_CAP 0.05, and it
	#   grows while the app is NOT looked at.
	{"kind": KIND_DRIVER, "name": "screen",
		"what": "this app is in front",
		"fed_by": "motion organ, the app visible flag",
		"changes": "time off screen feeds focus"},

	# ── DOT 3 SEEN ──────────────────────────────────────────────────────────
	# fed_by: creature_organ.gd::found() L177, called from `world`; the dot's
	#   own `live` is oracle_wiring.gd::_vision_live L720.
	# changes: FEED_FOUND L74 is 0.1 into LINE_BODY, once per search — the
	#   `_found_fed` latch at L173 keeps it to one.
	{"kind": KIND_DRIVER, "name": "seen",
		"what": "the lens found what you sought",
		"fed_by": "vision organ, a find that landed",
		"changes": "feeds body 0.1, once per search"},

	# ── DOT 4 HEARD ─────────────────────────────────────────────────────────
	# fed_by: creature_organ.gd::heard() L168, called from `ear.heard`.
	# changes: FEED_VOICE L72 is 0.15 into LINE_FOCUS.
	{"kind": KIND_DRIVER, "name": "heard",
		"what": "a sentence was said to hexy",
		"fed_by": "audio organ, the ear that heard it",
		"changes": "feeds focus 0.15 a sentence"},

	# ── DOT 5 MET ───────────────────────────────────────────────────────────
	# fed_by: creature_organ.gd::met() L190, called from the presence arrival.
	# changes: FEED_MET L70 is 0.5 into LINE_CONNECTION, attested only.
	{"kind": KIND_DRIVER, "name": "met",
		"what": "a peer really arrived near you",
		"fed_by": "radar organ, a peer arriving",
		"changes": "feeds connection 0.5, the biggest meal"},

	# ── DOT 6 TIME ──────────────────────────────────────────────────────────
	# fed_by: creature_organ.gd::_creature_now_ms L92 is the wall clock every
	#   feed and every tick is stamped with; oracle_wiring.gd::_clock_line is
	#   what the dot's own row prints.
	# changes: character.gd HALF_LIVES L86-92 — decay is a function of this and
	#   nothing else (inside_dashboard.gd CREATURE_READS L192).
	{"kind": KIND_DRIVER, "name": "time",
		"what": "the clock the room agrees on",
		"fed_by": "clock organ, the wall clock",
		"changes": "time passing drains all six needs"},
]


## The six needs, in line order — the same six words `creature.gd::NEEDS` uses.
static func need_names() -> Array:
	return _names_of(KIND_NEED)


## The six drivers, in line order — the same six words `mandala.gd::DOTS` draws.
static func driver_names() -> Array:
	return _names_of(KIND_DRIVER)


static func _names_of(kind: String) -> Array:
	var out: Array = []
	for r: Dictionary in ROWS:
		if String(r["kind"]) == kind:
			out.append(String(r["name"]))
	return out


## ONE ROW, BY KIND AND LINE (1..6). `{}` when there is no such line, which is
## the honest answer and not the first row.
static func row_of(kind: String, line: int) -> Dictionary:
	var i := 0
	for r: Dictionary in ROWS:
		if String(r["kind"]) != kind:
			continue
		i += 1
		if i == line:
			return (r as Dictionary).duplicate(true)
	return {}


## THE SAME ROW, BY THE WORD ON THE GLASS. `{}` for a word nothing draws.
static func row_named(word: String) -> Dictionary:
	for r: Dictionary in ROWS:
		if String(r["name"]) == word:
			return (r as Dictionary).duplicate(true)
	return {}


## THE THREE LABELLED LINES OF A CARD, in order, from a row. Pure formatting —
## the words themselves are the constants above.
static func card_lines(row: Dictionary) -> Array:
	if row.is_empty():
		return []
	return [
		"%s: %s" % [L_WHAT, String(row.get("what", ""))],
		"%s: %s" % [L_FED, String(row.get("fed_by", ""))],
		"%s: %s" % [L_CHANGES, String(row.get("changes", ""))],
	]


## THE FOURTH LINE OF A NEED'S CARD — how full it is, as a whole percent.
## `unknown` when the snapshot never carried that need, which is a thing that
## really happens before the first tick.
static func need_now(needs: Dictionary, need: String) -> String:
	if not needs.has(need):
		return "%s: unknown" % L_NOW
	var v := clampf(float(needs[need]), 0.0, 1.0)
	return "%s: %d%%" % [L_NOW, int(round(v * 100.0))]


## THE FOURTH LINE OF A DRIVER'S CARD — the dot's state, and the same plain
## reading `inside_dashboard.sense_line` prints in that organ's own row, so the
## card and the panel cannot disagree.
##
## `state` is one of `mandala.LIT` / `DIM` / `HOLLOW`; `row` is the snapshot's
## `senses.<organ>` entry.
static func driver_now(state: String, row: Dictionary) -> String:
	var reading := String(row.get("reading", ""))
	if row.is_empty():
		reading = "unknown"
	elif reading == "":
		reading = "nothing"
	return "%s: %s - %s" % [L_NOW, state, reading]
