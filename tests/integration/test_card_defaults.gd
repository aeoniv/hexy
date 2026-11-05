extends SceneTree
## (gd6, build 761: the owner "everything has to be selected, with a standard (print what
## is doing) the card has to be clear and well divided and defined") EVERY LEARN CARD
## STARTS PICKED AND SAYS ITS SKILL:
##   rows      one order on every card: WHEN, THEN, then the sense's own rows, TRIES
##             (social: WHEN/WHERE, WHO, THEN); a card that cannot learn says why
##   default   THEN is picked on open for every sense (never ""); a tap changes it and a
##             second tap on the same chip keeps it (no unpicked state)
##   line      the whole skill in words from the picks now, live with each pick:
##             "When I cover the top, Hexy says hi."
##   save      three tries and no THEN tapped: the default saves (never "triggers nothing")
##   no change (practice.gd) a try whose numbers did not move is refused: no_change, its
##             dot empty, the card says "no change seen, try again"

const ScreenModel = preload("res://scripts/integration/screen_model.gd")
const Fakes = preload("res://tests/integration/support/screen_fakes.gd")
const Sense = preload("res://scripts/integration/model/sense.gd")
const Practice = preload("res://scripts/logic/brain/practice.gd")
const Trigger = preload("res://scripts/integration/model/trigger.gd")
const SenseCard = preload("res://ui/sense_card.gd")

var failed: bool = false


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true


func _initialize() -> void:
	var m = ScreenModel.new()
	var fb := Fakes.FakeBackend.new()
	m.ring = fb
	var tk: Dictionary = fb.tick_fields(0.7)
	m.update(tk, 0)
	m.turn_until_ms = 0
	m.go(4, 0)
	m.turn_until_ms = 0
	# every card the Learn comb opens
	for input: String in ["light", "motion", "mic", "tilt", "baro", "body", "peer", "loc", "clock", "camera", "words", "sight"]:
		Sense.open(m, input, 100)
		var v: Dictionary = Sense.view(m)
		var rows: Array = v.get("rows", [])
		var line: String = String(v.get("line", ""))
		if Sense.SOCIAL_INPUTS.has(input):
			check(rows.slice(rows.size() - 2) == ["who", "then"] and Trigger.ORDER.has(String(v.then)),
				"%s: rows %s, THEN picked (%s)" % [input, str(rows), String(v.get("then", ""))])
		elif Sense.learns(input):
			check(rows == ["when", "then", "tries"], "%s: rows when, then, tries %s" % [input, str(rows)])
			check(String(v.then) == String(Sense.DEFAULT_THEN[input]) and (v.actions as Array).filter(func(a): return bool(a.picked)).size() == 1,
				"%s: THEN starts picked (%s), one chip lit" % [input, String(v.then)])
		else:
			check(rows == ["why"], "%s: a card that cannot learn says why %s" % [input, str(rows)])
		check(line.begins_with("When ") or not Sense.learns(input) and not Sense.SOCIAL_INPUTS.has(input), "%s: the line '%s'" % [input, line])
		check(line != "" and line.ends_with("."), "%s: the line is a whole sentence" % input)
		Sense.close(m, 101)
	# the light card: the line, and live with a pick
	Sense.open(m, "light", 200)
	var v2: Dictionary = Sense.view(m)
	check(String(v2.line) == "When I cover the top, Hexy says hi.", "light: '%s'" % String(v2.line))
	Sense.pick_then(m, "song", 201)
	check(String(Sense.view(m).line) == "When I cover the top, Hexy plays a song.", "a pick changes the line at once: '%s'" % String(Sense.view(m).line))
	Sense.pick_then(m, "song", 202)
	check(String(Sense.view(m).then) == "song", "a second tap on the picked THEN keeps it (no unpicked state)")
	# three tries in and no THEN ever tapped: the default saves, never "triggers nothing"
	Sense.close(m, 300)
	Sense.open(m, "tilt", 301)
	check(Sense.then_of(m, "tilt") == Trigger.HI, "tilt: no tap, THEN is the default %s" % Sense.then_of(m, "tilt"))
	# the refused try (practice)
	check(not Practice.real_change("light", 1533.0, 1539.0), "light 1533 -> 1539 is no change")
	check(Practice.real_change("light", 1548.0, 66.0) and Practice.real_change("light", 1532.0, 1.0), "light 1548 -> 66 and 1532 -> 1 are covers")
	check(not Practice.real_change("light", 3.0, 1.0), "light 3 -> 1 lx (under 10 lx apart) is no change")
	check(not Practice.real_change("tilt", 5.0, 9.0) and Practice.real_change("tilt", 5.0, 60.0), "tilt needs 15 degrees")
	check(Practice.real_change("light", null, 5.0), "a missing number is not judged")
	# the card shows a refused try's why in words and leaves its dot empty
	tk.learn = {"state": "recording", "auto": true, "input": "light", "senses": ["light", "near"], "explicit": true, "needed": 3, "examples": [],
		"tries": [{"n": 1, "ok": false, "why": Practice.NO_CHANGE, "before": 1533.0, "after": 1539.0, "unit": "lx", "sense": "light", "input": "light"}]}
	Sense.close(m, 399)
	Sense.open(m, "light", 400)
	m.update(tk, 401)
	var v3: Dictionary = Sense.view(m)
	var tries: Array = v3.get("tries", [])
	check(not tries.is_empty() and String(tries[0].why) == "no change seen" and not (v3.dots as Array).has(true),
		"a no-change try: 'no change seen' on its row, its dot empty %s %s" % [str(tries), str(v3.get("dots"))])
	check(String((v3.rule as Dictionary).get("last_why", "")) == "no change seen, try again", "the card's line under the skill says it too")
	# (build 763, the owner's layout) three numbered steps in plain words; only the frame
	# and Do it now are boxed; no WHEN / THEN / TRIES labels, no skill names
	Sense.close(m, 510)
	Sense.open(m, "motion", 511)
	var vm: Dictionary = Sense.view(m)
	var card = SenseCard.new()
	root.add_child(card)
	card.size = Vector2(400, 890)
	card.show_card(vm, 1.0)
	var words: Array = card.items.filter(func(it): return it.type == "text").map(func(it): return String(it.text))
	var boxes: Array = card.items.filter(func(it): return it.type == "rect")
	check(vm.steps == ["1", "2", "3"] and words.has("When I") and words.has("move the phone") and words.has("Hexy") and words.has("says hi") and words.has("Show me 3 times"),
		"motion: 1 When I move the phone / 2 Hexy says hi / 3 Show me 3 times %s" % str(words))
	check(not words.any(func(w): return w in ["WHEN", "THEN", "TRIES"] or String(w).begins_with("TRIES") or String(w).begins_with("RULES") or String(w).begins_with("wave")),
		"no labels, no paging, no skill name %s" % str(words))
	check(boxes.size() == 2 and words.has("Do it now"), "only the card's frame and Do it now are boxed (%d boxes)" % boxes.size())
	check(words.has("When I move the phone, Hexy says hi.") and words.has("does nothing yet."),
		"the sentence, and one line per saved skill (the fake's wave: nothing yet) %s" % str(words))
	check(card._told == "motion steps=1,2,3 then=hi phase=ready" and card._line_told == "When I move the phone, Hexy says hi.",
		"'hexy drawn: card motion steps=1,2,3 then=hi ...' and its card_line (%s)" % card._told)
	card.queue_free()
	# (build 763) the title follows the cell tapped: near opens the light card titled NEAR
	Sense.close(m, 520)
	Sense.open(m, "near", 521)
	var vn: Dictionary = Sense.view(m)
	check(String(vn.title) == "NEAR" and String(vn.input) == "light" and String(vn.cell) == "near", "near tapped: titled NEAR, the light card's skill (%s / %s)" % [String(vn.title), String(vn.input)])
	Sense.close(m, 522)
	Sense.open(m, "light", 523)
	check(String(Sense.view(m).title) == "LIGHT", "light tapped: titled LIGHT")
	# (build 763) the names Hexy made are never shown with their number
	check(Sense.shown_name("light", "cover 4") == "cover" and Sense.shown_name("light", "cover") == "cover" and Sense.shown_name("light", "my cover") == "my cover"
		and Sense.shown_name("motion", "wave 2") == "wave", "auto names shown as their word: cover 4 -> cover; a typed name kept")
	# (build 763: n=1 before=64 after=265 ok=true, n=2 before=265 after=5 refused) the cover's direction
	check(Practice.real_change("light", 265.0, 5.0), "265 -> 5 lx: a cover, counts")
	check(not Practice.real_change("light", 64.0, 265.0), "64 -> 265 lx: an uncover, refused for cover")
	check(not Practice.real_change("light", 1533.0, 1539.0), "1533 -> 1539 lx: refused")
	quit(1 if failed else 0)
