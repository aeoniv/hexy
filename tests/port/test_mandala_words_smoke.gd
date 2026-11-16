extends SceneTree
## (port batch 5) ix64-hexy tests/mandala_words_smoke.gd, paths only. Not carried: "the order is
## the code's own" (it reads the original creature.gd NEEDS).
## MANDALA WORDS SMOKE — v9 step 3, and the law it exists under.
##
##   > The mandala must INFORM. One word on the glass, the sentence in the card,
##   > and every string of it read off code that really runs.
##
## WHAT THIS PINS:
##
##   1. TWELVE ROWS AND NO THIRTEENTH — six needs, then six drivers.
##   2. THE ORDER IS THE CODE'S OWN. The six need names ARE `creature.NEEDS`,
##      in that order; the six driver names ARE `mandala.DOTS`'s words, in that
##      order. A rename in either file leaves a red run here.
##   3. FOUR FIELDS, ALL FOUR PRESENT AND NONE OF THEM EMPTY, on every row.
##   4. THE WORD LIMITS THE RULING SET: `name` is one word, `what` is six or
##      fewer, `changes` is eight or fewer.
##   5. EVERY `fed_by` NAMES AN ORGAN out of the six the ring has — and the two
##      needs nothing feeds say so, in plain words, rather than inventing a
##      sensor: they name the CLOCK, which is the only thing that moves them.
##   6. NO PLACEHOLDERS. No `todo`, no `tbd`, no `???` anywhere in the table.
##   7. ASCII ONLY. Every string is drawn on the glass in the repo's fallback
##      font — see `tools/font_coverage.gd`.
##   8. THE LEGEND IS THE THREE DOT STATES, and it names all three.
##   9. THE `now` LINE IS BUILT FROM A SNAPSHOT: a need as a whole percent, a
##      driver as its state beside the organ's plain reading.
##
## Prints === ALL PASS === or fails.

const Words = preload("res://scripts/integration/mandala_words.gd")
const Mandala = preload("res://scripts/integration/mandala.gd")
const Inside = preload("res://scripts/integration/inside_dashboard.gd")

## The floor under this suite, so a refactor that quietly stops asserting is a
## red run rather than a fast green one.
const MIN_CHECKS := 120

## The six organs the ring has, and the only words a `fed_by` may name.
const ORGANS := ["motion", "place", "vision", "audio", "radar", "clock"]

var _checks := 0
var _fails := 0


func _check(cond: bool, what: String) -> void:
	_checks += 1
	if cond:
		print("PASS ", what)
	else:
		printerr("FAIL ", what)
		_fails += 1


func _init() -> void:
	print("=== MANDALA WORDS SMOKE ===")
	_twelve_rows()
	pass  # (port batch 5) not carried: _the_order_is_the_codes_own()
	_four_fields_and_the_word_limits()
	_every_fed_by_names_an_organ()
	_no_placeholders_and_ascii_only()
	_the_legend_and_the_labels()
	_the_now_line()
	_lookups()
	print("\nchecks: %d (floor %d)" % [_checks, MIN_CHECKS])
	if _checks < MIN_CHECKS:
		printerr("FAIL too few checks — this suite stopped asserting")
		_fails += 1
	if _fails == 0:
		print("=== ALL PASS ===")
	else:
		printerr("=== %d FAILED ===" % _fails)
	quit(1 if _fails > 0 else 0)


# -- 1. twelve rows ----------------------------------------------------------


func _twelve_rows() -> void:
	print("\n-- twelve rows, six and six --")
	_check(Words.ROWS.size() == 12, "twelve rows: %d" % Words.ROWS.size())
	_check(Words.need_names().size() == 6, "six of them are needs")
	_check(Words.driver_names().size() == 6, "six of them are drivers")
	# THE NEEDS COME FIRST AND THEY ARE NOT INTERLEAVED.
	for i in 12:
		var want: String = Words.KIND_NEED if i < 6 else Words.KIND_DRIVER
		_check(String((Words.ROWS[i] as Dictionary)["kind"]) == want,
			"row %d is a %s" % [i + 1, want])


# -- 2. the order is the code's own ------------------------------------------


func _four_fields_and_the_word_limits() -> void:
	print("\n-- four fields, none empty, and the limits the ruling set --")
	for row: Dictionary in Words.ROWS:
		var name := String(row.get("name", ""))
		for field: String in ["name", "what", "fed_by", "changes"]:
			_check(row.has(field) and String(row[field]).strip_edges() != "",
				"%s has a %s" % [name, field])
		_check(_words(name) == 1, "%s is ONE word" % name)
		var what := String(row.get("what", ""))
		_check(_words(what) <= 6,
			"%s: what is %d words (<= 6): %s" % [name, _words(what), what])
		var changes := String(row.get("changes", ""))
		_check(_words(changes) <= 8,
			"%s: changes is %d words (<= 8): %s" % [name, _words(changes), changes])


static func _words(s: String) -> int:
	var n := 0
	for part: String in s.split(" ", false):
		if part.strip_edges() != "":
			n += 1
	return n


# -- 5. every fed_by names an organ ------------------------------------------


func _every_fed_by_names_an_organ() -> void:
	print("\n-- every fed_by names one of the ring's six organs --")
	for row: Dictionary in Words.ROWS:
		var fed := String(row["fed_by"])
		var found := ""
		for organ: String in ORGANS:
			if fed.contains(organ):
				found = organ
				break
		_check(found != "", "%s is fed by a named organ (%s): %s"
			% [String(row["name"]), found, fed])
	# ── AND THE TWO NEEDS NOTHING FEEDS SAY SO ──────────────────────────────
	#
	# There is no LINE_FOOD or LINE_BREATH emit anywhere in `ambient_sense.gd`
	# and no feed for either in `creature_organ.gd`. The honest row says
	# "nothing yet" and names the clock, which is the only thing that moves
	# them — inventing a sensor for them would be the one lie this table could
	# tell.
	for need: String in ["food", "breath"]:
		var fed := String(Words.row_named(need).get("fed_by", ""))
		_check(fed.contains("nothing yet"),
			"%s says nothing feeds it yet: %s" % [need, fed])
		_check(fed.contains("clock"), "...and names the clock that drains it")
	# The four that ARE fed name the organ the code really feeds them from.
	for pair: Array in [["body", "motion"], ["rest", "motion"],
			["focus", "audio"], ["connection", "radar"]]:
		var fed := String(Words.row_named(String(pair[0])).get("fed_by", ""))
		_check(fed.contains(String(pair[1])),
			"%s is fed by the %s organ: %s" % [pair[0], pair[1], fed])
	# Each driver names its OWN organ, the one `mandala.DOTS` binds it to.
	for i in 6:
		var dot: Dictionary = Mandala.DOTS[i]
		var fed := String(Words.row_of(Words.KIND_DRIVER, i + 1).get("fed_by", ""))
		_check(fed.contains(String(dot["organ"])),
			"the %s dot names its own organ, %s" % [dot["word"], dot["organ"]])


# -- 6 and 7. no placeholders, ascii only ------------------------------------


func _no_placeholders_and_ascii_only() -> void:
	print("\n-- no placeholders, and nothing the fallback font cannot draw --")
	for row: Dictionary in Words.ROWS:
		for field: String in ["name", "what", "fed_by", "changes"]:
			var s := String(row[field])
			var low := s.to_lower()
			for bad: String in ["todo", "tbd", "fixme", "???", "xxx"]:
				_check(not low.contains(bad),
					"%s.%s has no %s" % [row["name"], field, bad])
			_check(_is_ascii(s), "%s.%s is ASCII: %s" % [row["name"], field, s])
	for s: String in [Words.LEGEND, Words.CLOSE, Words.L_WHAT, Words.L_FED,
			Words.L_CHANGES, Words.L_NOW]:
		_check(_is_ascii(s), "the label %s is ASCII" % s)


static func _is_ascii(s: String) -> bool:
	for i in s.length():
		var c := s.unicode_at(i)
		if c < 32 or c > 126:
			return false
	return true


# -- 8. the legend and the labels --------------------------------------------


func _the_legend_and_the_labels() -> void:
	print("\n-- the legend names all three dot states --")
	for state: String in [Mandala.LIT, Mandala.DIM, Mandala.HOLLOW]:
		_check(Words.LEGEND.contains(state),
			"the legend says what %s means" % state)
	_check(Words.LEGEND.contains("feeding now"), "...lit is feeding now")
	_check(Words.LEGEND.contains("no consent"), "...dim may be no consent")
	_check(Words.LEGEND.contains("no add-on"), "...hollow is no add-on")
	# THE THREE LABELS ARE THE CARD'S THREE LINES, in order.
	var lines: Array = Words.card_lines(Words.row_named("body"))
	_check(lines.size() == 3, "a card body is three labelled lines")
	_check(String(lines[0]).begins_with(Words.L_WHAT + ":"), "first is `what`")
	_check(String(lines[1]).begins_with(Words.L_FED + ":"), "then `fed by`")
	_check(String(lines[2]).begins_with(Words.L_CHANGES + ":"), "then `changes`")
	_check(String(lines[0]).contains("how much you have moved"),
		"...and the sentence is the row's own: %s" % lines[0])
	_check(Words.card_lines({}).is_empty(), "no row is no lines, not three blanks")


# -- 9. the now line, from a fake snapshot -----------------------------------


func _the_now_line() -> void:
	print("\n-- the now line, out of a snapshot and nothing else --")
	var needs := {"body": 0.72, "food": 0.0, "rest": 1.0}
	_check(Words.need_now(needs, "body") == "now: 72%",
		"a need is a whole percent: %s" % Words.need_now(needs, "body"))
	_check(Words.need_now(needs, "food") == "now: 0%", "an empty need is 0%")
	_check(Words.need_now(needs, "rest") == "now: 100%", "a full need is 100%")
	_check(Words.need_now(needs, "breath") == "now: unknown",
		"a need the snapshot never carried says unknown, not zero")
	# A DRIVER IS ITS STATE BESIDE THE ORGAN'S OWN PLAIN READING.
	var lit := Words.driver_now(Mandala.LIT, {"plugin": true, "reading": "2 peers"})
	_check(lit.begins_with("now: " + Mandala.LIT), "a driver says its state: %s" % lit)
	_check(lit.contains("2 peers"), "...beside the organ's plain reading")
	_check(Words.driver_now(Mandala.HOLLOW, {}).contains("unknown"),
		"an organ the snapshot has no entry for says unknown")
	_check(Words.driver_now(Mandala.DIM, {"plugin": true}).contains("nothing"),
		"an organ with no reading says nothing, not a blank")


# -- lookups -----------------------------------------------------------------


func _lookups() -> void:
	print("\n-- the lookups, and what they say when there is no such row --")
	_check(String(Words.row_named("met").get("kind", "")) == Words.KIND_DRIVER,
		"met is a driver")
	_check(String(Words.row_named("rest").get("kind", "")) == Words.KIND_NEED,
		"rest is a need")
	_check(Words.row_named("nonesuch").is_empty(), "a word nothing draws is {}")
	_check(Words.row_of(Words.KIND_NEED, 0).is_empty(), "line 0 is {}")
	_check(Words.row_of(Words.KIND_NEED, 7).is_empty(), "line 7 is {}")
	_check(Words.row_of("nonesuch", 1).is_empty(), "an unknown kind is {}")
	# THE ROW HANDED BACK IS A COPY: a caller that edits it cannot edit the law.
	var r: Dictionary = Words.row_named("body")
	r["what"] = "vandalised"
	_check(String(Words.row_named("body")["what"]) == "how much you have moved",
		"the table hands out copies, never itself")
