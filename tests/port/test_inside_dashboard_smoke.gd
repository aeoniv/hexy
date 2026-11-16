extends SceneTree
## (port batch 6) ix64-hexy tests/inside_dashboard_smoke.gd, paths only (shell/inside_dashboard.gd ->
## scripts/integration/, oracle_wiring.gd -> scripts/integration/learn_inside.gd, its port;
## creature.gd NEEDS -> the Spine's six line labels; consents.gd -> the port's, whose KEYS add a
## fifth, place, which the dashboard never had: the four are checked against KEYS less PLACE).
## Not carried: the dashboard switch presses the four workshop seams by name (the port has no
## workshop; learn_inside presses the same set+remember), the creature_organ.gd source checks
## (the port's needs come from the ring tick), and the workshop / workshop_wiring / control_bar
## checks (no workshop, no classic bar in the port).
## INSIDE DASHBOARD SMOKE — v8 step 4, and the one law it exists to enforce.
##
##   > If a value is not on the dashboard, the character may not use it.
##
## WHAT THIS PINS, and every one of them is a gate the step writes down:
##
##   1. SIX NEEDS, SIX BARS, and they are the SAME six words `creature.gd`
##      counts its lines in — asserted equal to `Creature.NEEDS`, in order, so a
##      rename in one file cannot leave a bar here labelled with a need that no
##      longer exists.
##   2. SIX SENSES, ONE ROW PER ORGAN, IN LINE ORDER. 1 motion, 2 place,
##      3 vision, 4 audio, 5 radar, 6 clock — this list is the repo's ONE
##      statement of what the six organs are, and each row carries a plugin
##      yes/no and a reading in plain words.
##   3. FOUR CONSENTS, AND THEY ARE THE FOUR THAT ARE REALLY IN THE REPO.
##      Asserted equal to `consents.KEYS`. Each one is a Button, a tap flips it
##      on the glass AND reports the new answer, and there is no hold anywhere.
##   4. THE LAW, WALKED. Every value in `CREATURE_READS` — read off
##      `creature_organ.gd`, which is the only thing that feeds the creature —
##      resolves to a row key the panel really has.
##   5. BACK CLOSES IT. The `[ back ]` control, and Android's own back
##      (`NOTIFICATION_WM_GO_BACK_REQUEST`), and both emit `closed`.
##   6. ONE GESTURE, AND IT IS TAP. Asserted against the SOURCE of both files:
##      no swipe, no drag, no pinch, no long press, no double tap.
##   7. NOTHING IS SUMMARISED AND NOTHING IS HIDDEN. No row is drawn as a link
##      to a second panel, the workshop is not opened from this glass, and every
##      absent value draws a word rather than a blank.
##   8. THE PANEL READS NOTHING ITSELF. Its source touches no organ, no
##      `Input`, no `FileAccess` and no clock but the one that formats a date.
##
## Prints === ALL PASS === or fails.

const Inside = preload("res://scripts/integration/inside_dashboard.gd")
const Spine = preload("res://scripts/logic/floor/spine.gd")
const Consents = preload("res://scripts/logic/senses/consents.gd")
const Wiring = preload("res://scripts/integration/learn_inside.gd")

## The floor under this suite, so a refactor that quietly stops asserting is a
## red run rather than a fast green one.
const MIN_CHECKS := 150

var _checks := 0
var _fails := 0


func _check(cond: bool, what: String) -> void:
	_checks += 1
	if cond:
		print("PASS ", what)
	else:
		printerr("FAIL ", what)
		_fails += 1


func _initialize() -> void:
	_the_rows_are_the_six_needs()
	_the_rows_are_the_six_organs()
	_the_four_consents_are_switches()
	_every_value_the_creature_reads_has_a_row()
	_a_reading_lands_on_every_row()
	_back_closes_it()
	_tap_is_the_only_gesture()
	_nothing_is_hidden_behind_a_developer_link()
	_the_panel_reads_nothing_itself()
	_the_settings_page()
	print("checks: ", _checks, " (floor ", MIN_CHECKS, ")")
	if _checks < MIN_CHECKS:
		_fails += 1
		printerr("FAIL only ", _checks, " checks ran; the floor is ", MIN_CHECKS)
	if _fails == 0:
		print("=== ALL PASS ===")
	quit(0 if _fails == 0 else 1)


## (port) the creature's six needs are the Spine's six line labels, untyped for ==.
func _port_needs() -> Array:
	var out: Array = []
	out.assign(Spine.LINE_LABELS)
	return out


## (port) the port's consents.gd KEYS less PLACE (a fifth the dashboard never had).
func _port_consents() -> Array:
	var out: Array = []
	for k: String in Consents.KEYS:
		if k != Consents.PLACE:
			out.append(k)
	return out


## A source file with its comments stripped, so a header may SAY what the code
## must not contain. The same stripper `oracle_surface_smoke` uses.
func _code(src: String) -> String:
	var out := ""
	for raw: String in src.split("\n"):
		var line := raw
		var hash_at := line.find("#")
		if hash_at >= 0:
			line = line.substr(0, hash_at)
		out += line + "\n"
	return out


## A panel, built and open, with one reading on it. Freed by the caller.
func _panel() -> CanvasLayer:
	var p = Inside.new()
	root.add_child(p)
	p.open()
	return p


func _drop(p: CanvasLayer) -> void:
	root.remove_child(p)
	p.free()


## Every row key the panel has, as a set, so a lookup is one call.
func _keys() -> Array:
	return Inside.row_keys()


# ── 1. six needs, six bars ──────────────────────────────────────────────────


func _the_rows_are_the_six_needs() -> void:
	print("\n-- six needs, six bars, and they are the creature's own six --")
	_check(Inside.NEEDS == _port_needs(),
		"the dashboard's needs ARE creature.gd's needs, in order")
	_check(Inside.NEEDS.size() == 6, "...and there are six of them")
	for need: String in _port_needs():
		var key := "need." + need
		_check(_keys().has(key), "%s has a row" % need)
		var row := _row_named(key)
		_check(not row.is_empty(), "...which is in ROWS")
		_check(String(row.get("kind", "")) == Inside.KIND_BAR,
			"...and it is drawn as a horizontal bar")
		_check(String(row.get("name", "")) == need,
			"...labelled with the plain word, not a code")

	# THE BAR REALLY MOVES, and it really is a bar: a Control that draws a
	# filled rect, not a Label with hashes in it.
	var p := _panel()
	_check(p.get("_bars").size() == 6, "six bars were built")
	p.refresh({"needs": {"body": 0.75, "food": 0.0, "breath": 0.5,
		"rest": 0.25, "focus": 1.0, "connection": 0.1}})
	_check(is_equal_approx(p.get("_bars")["need.body"].value, 0.75),
		"a reading fills the body bar to 0.75")
	_check(is_equal_approx(p.get("_bars")["need.food"].value, 0.0),
		"...and an empty need is an empty bar")
	_check(is_equal_approx(p.get("_bars")["need.focus"].value, 1.0),
		"...and a full one is a full bar")
	_check(p.get("_rows")["need.body"].text == "0.75",
		"...and the number is beside it")
	# A NEED NOBODY HANDED IN SAYS SO. A blank row and an absent row look the
	# same from a metre away and only one of them is honest.
	p.refresh({"needs": {}})
	_check(p.get("_rows")["need.rest"].text == "unknown",
		"a need with no reading says unknown rather than nothing")
	_drop(p)


func _row_named(key: String) -> Dictionary:
	for r: Dictionary in Inside.ROWS:
		if String(r["key"]) == key:
			return r
	return {}


# ── 2. six senses, one row per organ, in line order ─────────────────────────


func _the_rows_are_the_six_organs() -> void:
	print("\n-- six organs, one row each, in the ring's own line order --")
	# THE RING OF PETALS IS GONE (v9) AND THIS LIST IS NOW THE ONE THAT SAYS
	# WHAT THE SIX ORGANS ARE. The mandala's outer ring names the same organs by
	# the value each dot stands for, and `tests/mandala_smoke.gd` walks the two
	# against `CREATURE_READS` in both directions.
	var want := ["motion", "place", "vision", "audio", "radar", "clock"]
	_check(Inside.ORGANS == want,
		"...and that order is 1 motion 2 place 3 vision 4 audio 5 radar 6 clock")
	for i in Inside.ORGANS.size():
		var organ := String(Inside.ORGANS[i])
		var key := "sense." + organ
		_check(_keys().has(key), "%s has a row" % organ)
		var row := _row_named(key)
		_check(String(row.get("name", "")) == "%d %s" % [i + 1, organ],
			"...numbered %d, in line order" % (i + 1))

	# THE ROW SAYS BOTH THINGS: is the plugin there, and what is it saying.
	_check(Inside.sense_line({"plugin": true, "reading": "still · 1.00 g"})
		== "plugin yes · still · 1.00 g", "a live organ reads plugin yes and a reading")
	_check(Inside.sense_line({"plugin": false, "reading": "no fix"})
		== "plugin no · no fix", "...and a missing plugin says no, in plain words")
	_check(Inside.sense_line({}).contains("unknown"),
		"an organ nobody reported says unknown rather than nothing")
	_check(Inside.sense_line({"plugin": true}).contains("nothing"),
		"...and a plugin with no reading says so too")

	# EVERY ORGAN LANDS ON ITS OWN ROW and none of them lands on another's.
	var p := _panel()
	var senses := {}
	for organ: String in Inside.ORGANS:
		senses[organ] = {"plugin": true, "reading": "reading-" + organ}
	p.refresh({"senses": senses})
	for organ: String in Inside.ORGANS:
		_check(p.get("_rows")["sense." + organ].text.contains("reading-" + organ),
			"the %s row carries the %s reading" % [organ, organ])
	_drop(p)


# ── 3. four consents, and they are switches ─────────────────────────────────


func _the_four_consents_are_switches() -> void:
	print("\n-- four consents, four switches, and a tap is the whole gesture --")
	_check(Inside.CONSENTS.size() == 4, "there are four consents")
	var mine: Array = Inside.CONSENTS.duplicate()
	var theirs: Array = _port_consents().duplicate()
	mine.sort()
	theirs.sort()
	_check(mine == theirs,
		"...and they are exactly the four in consents.gd, no fifth and none invented")
	for key: String in _port_consents():
		_check(_keys().has("consent." + key), "%s has a row" % key)
		_check(String(_row_named("consent." + key).get("kind", "")) == Inside.KIND_SWITCH,
			"...drawn as a switch")

	var p := _panel()
	var said: Array = []
	p.consent_set.connect(func(k: String, on: bool): said.append([k, on]))
	p.refresh({"consents": {"voice": true, "vision": false, "body": false,
		"agent": true}})
	_check(p.get("_switches")["consent.voice"].text == "[x] voice",
		"a consent that is ON is drawn as on")
	_check(p.get("_switches")["consent.vision"].text == "[ ] vision",
		"...and one that is OFF is drawn as off")
	_check(p.consent_shown("agent"), "the panel knows which way each one points")

	# A TAP IS THE OTHER ANSWER, and the glass says so before anybody replies.
	p.get("_switches")["consent.vision"].emit_signal("pressed")
	_check(said.size() == 1, "a tap on a switch reports once")
	_check(said[0][0] == "vision" and said[0][1] == true,
		"...with the key and the OPPOSITE answer")
	_check(p.get("_switches")["consent.vision"].text == "[x] vision",
		"...and the switch flipped on the glass without waiting for anybody")
	p.get("_switches")["consent.vision"].emit_signal("pressed")
	_check(said.size() == 2 and said[1][1] == false,
		"a second tap turns it back off")
	_check(p.get("_switches")["consent.vision"].text == "[ ] vision",
		"...and the glass agrees")

	# NO HOLD. A consent is one tap and nothing on this glass measures how long
	# a finger stayed down.
	var src := _code(FileAccess.get_file_as_string(
		"res://scripts/integration/inside_dashboard.gd"))
	for word: String in ["button_down", "button_up", "hold", "long_press",
			"HOLD_MS", "YANG_MS"]:
		_check(not src.contains(word), "no %s anywhere in the panel" % word)
	_drop(p)
	# (port) not carried: the four workshop seams by name.


# ── 4. the law, walked ──────────────────────────────────────────────────────


## EVERY VALUE THE CREATURE READS HAS A ROW, and the list is explicit rather
## than inferred: `CREATURE_READS` is the promise, this walks it, and a value
## added to it with no row is a red run.
func _every_value_the_creature_reads_has_a_row() -> void:
	print("\n-- every value the creature reads to change its behaviour has a row --")
	var reads: Dictionary = Inside.CREATURE_READS
	_check(not reads.is_empty(), "the table exists")
	for value: String in reads:
		var key := String(reads[value])
		_check(_keys().has(key), "%s is shown by %s" % [value, key])

	# THE LIST ITSELF, ASSERTED BY NAME. Read off `creature_organ.gd`, which is
	# the ONLY thing in this app that feeds the creature. If a feed is added
	# there and not here, this list is the thing a reviewer diffs.
	var want := ["needs.body", "needs.food", "needs.breath", "needs.rest",
		"needs.focus", "needs.connection", "ambient.accelerometer",
		"ambient.app_on_screen", "vision.found", "audio.heard", "radar.met",
		"clock.now_ms"]
	var got: Array = reads.keys()
	got.sort()
	var expect: Array = want.duplicate()
	expect.sort()
	_check(got == expect, "the table is exactly the twelve values, by name")

	# AND THE SIX NEEDS ARE ALL OF THEM. A need the creature has and the table
	# does not is the law broken in silence.
	for need: String in _port_needs():
		_check(reads.has("needs." + need), "the %s need is in the table" % need)
	# (port) not carried: the creature_organ.gd source checks.


# ── 5. a reading lands on every row ─────────────────────────────────────────


func _a_reading_lands_on_every_row() -> void:
	print("\n-- the whole glass, from one dictionary --")
	# TWENTY-TWO VALUES, plus the six add-on switches step 2 put on this page —
	# one per organ, shown only for a plugin the phone really has.
	_check(Inside.ROWS.size() == 28, "there are twenty-eight rows")
	_check(_keys().size() == Inside.ROWS.size(), "every row has its own key")
	var seen := {}
	for key: String in _keys():
		_check(not seen.has(key), "%s appears once" % key)
		seen[key] = true

	for key: String in ["fact.clock", "fact.peers", "fact.model", "fact.caster",
			"fact.build", "fact.cast"]:
		_check(_keys().has(key), "%s has a row" % key)

	var p := _panel()
	p.refresh({
		"clock": {"offset_ms": 12.4, "synced": true},
		"mesh": {"count": 2, "names": ["hexy-a1b2", "hexy-c3d4"]},
		"model": {"name": "qwen2.5-0.5b", "loaded": true},
		"caster": "cafebabe0d15ea5e",
		"build": "v8.4",
		"cast": {"number": 43, "when": 1757000000, "signer": "0a1b2c3d"},
	})
	_check(p.get("_rows")["fact.clock"].text == "+12 ms · synced yes",
		"the clock row is milliseconds and whether anybody agreed them")
	_check(p.get("_rows")["fact.peers"].text.begins_with("2 · "),
		"the peers row is a count")
	_check(p.get("_rows")["fact.peers"].text.contains("hexy-a1b2"),
		"...and the names")
	_check(p.get("_rows")["fact.model"].text == "qwen2.5-0.5b · loaded yes",
		"the model row is a name AND whether it is really there")
	_check(p.get("_rows")["fact.caster"].text == "cafebabe",
		"the caster is the head of the id and never the whole of it")
	_check(p.get("_rows")["fact.build"].text == "v8.4", "the build id is printed as it stands")
	_check(p.get("_rows")["fact.cast"].text.begins_with("43 · "),
		"the last cast is its King Wen number")
	_check(p.get("_rows")["fact.cast"].text.ends_with("0a1b2c3d"),
		"...and who signed it")

	# EVERY ABSENT VALUE DRAWS A WORD. An empty dictionary must leave no blank
	# rows behind: a row that says nothing is a row a person reads as zero.
	p.refresh({})
	for key: String in _keys():
		if String(_row_named(key).get("kind", "")) == Inside.KIND_SWITCH:
			continue
		_check(p.get("_rows")[key].text.strip_edges() != "",
			"%s says something even with nothing handed in" % key)
	_check(p.get("_rows")["fact.cast"].text == "none yet",
		"a phone that has never cast says so")
	_check(p.get("_rows")["fact.caster"].text == "unknown",
		"...and an id nobody minted says unknown")
	_check(p.get("_rows")["fact.build"].text == "unknown",
		"...and an unset build id says unknown rather than being blank")
	_check(p.get("_rows")["fact.peers"].text == "0 · nobody",
		"...and an empty room says nobody")
	_drop(p)

	# THE ONE NUMBER THE FIELD WILL READ FIRST: an unsynced phone alone in a
	# room is 0 ms and NOT synced, which is two facts and not one.
	_check(Inside.clock_line({"offset_ms": 0.0, "synced": false})
		== "+0 ms · synced no", "a phone alone reads +0 ms · synced no")
	_check(Inside.clock_line({"offset_ms": -7.6, "synced": true})
		== "-8 ms · synced yes", "a negative offset keeps its sign")
	_check(Inside.model_line({"name": "", "loaded": false}).begins_with("unknown"),
		"a model with no name says unknown")
	_check(Inside.short_id("") == "unknown", "an empty id says unknown")

	# THE PROJECT REALLY CARRIES A BUILD ID for the row to print.
	_check(String(ProjectSettings.get_setting("application/config/version", "")) != "",
		"project.godot really carries a build id")


# ── 6. back closes it ───────────────────────────────────────────────────────


func _back_closes_it() -> void:
	print("\n-- one way out, and Android's back is the other half of it --")
	var p := _panel()
	_check(p.is_open(), "the panel opens")
	_check(p.visible, "...and is on the glass")
	var shut: Array = []
	p.closed.connect(func(): shut.append(true))

	# ONE VISIBLE CONTROL AT THE BOTTOM CENTRE, and it is outside the scroll:
	# a way out a person has to scroll to find is not on the glass.
	var back := p.find_child("Back", true, false)
	_check(back != null, "there is a [ back ] control")
	_check(back is Button, "...and it is a real button, not a picture of one")
	_check(back.text == "[ back ]", "...labelled [ back ]")
	_check(back.visible, "...and visible")
	_check(back.size_flags_horizontal == Control.SIZE_SHRINK_CENTER,
		"...at the bottom centre")
	var scroll := p.find_child("Scroll", true, false)
	_check(scroll != null, "the rows scroll")
	_check(not scroll.is_ancestor_of(back), "...and the way out is NOT inside the scroll")

	back.emit_signal("pressed")
	_check(not p.is_open(), "the back control closes it")
	_check(not p.visible, "...and it leaves the glass")
	_check(shut.size() == 1, "...and says so, once")

	# ANDROID'S BACK. The same close, by the notification Godot 4 sends for the
	# system gesture — and it does NOTHING while the panel is already down, so
	# the ask sheet's own answer to back still stands.
	p.open()
	_check(p.is_open(), "it opens again")
	p.notification(Node.NOTIFICATION_WM_GO_BACK_REQUEST)
	_check(not p.is_open(), "Android's back closes it too")
	_check(shut.size() == 2, "...and that is the second close")
	p.notification(Node.NOTIFICATION_WM_GO_BACK_REQUEST)
	_check(shut.size() == 2, "back on a closed panel closes nothing and says nothing")

	# THE 250 ms CLOCK RUNS ONLY WHILE SOMEBODY IS LOOKING.
	_check(Inside.REFRESH_MS == 250, "the glass is redrawn every 250 ms")
	var t := p.find_child("Refresh", true, false)
	_check(t != null and t is Timer, "there is a refresh clock")
	_check(is_equal_approx(t.wait_time, 0.25), "...set to 250 ms")
	# THE CLOCK IS NOT ACTUALLY RUNNING HERE and cannot be: a `-s` run has no
	# scene tree standing under it, so no Timer in this suite is startable. What
	# is pinned is the SEAM — the panel follows itself into and out of the
	# clock, guarded, and catches up in `_ready` when a real tree arrives.
	_check(t.is_stopped(), "...stopped while there is no tree to run it in")
	var src := _code(FileAccess.get_file_as_string(
		"res://scripts/integration/inside_dashboard.gd"))
	_check(src.contains("func _sync_clock"), "the clock follows the panel")
	_check(src.contains("_timer.start()") and src.contains("_timer.stop()"),
		"...both ways")
	_check(src.contains("func _ready") and src.contains("_sync_clock()"),
		"...and catches up the moment the panel is really in a tree")
	var asked: Array = []
	p.refresh_asked.connect(func(): asked.append(true))
	p.open()
	_check(asked.size() == 1, "opening asks for a reading at once, so no frame is empty")
	t.emit_signal("timeout")
	_check(asked.size() == 2, "...and the clock asks for the next one")
	p.close()
	_drop(p)

	# AND THE SURFACE TAKES IT DOWN WITH THE GLASS IT BELONGS TO.
	var w := _code(FileAccess.get_file_as_string(
		"res://scripts/integration/learn_inside.gd"))
	_check(w.contains("close_inside()"), "swapping surfaces closes the dashboard")


# ── 7. one gesture, and it is tap ───────────────────────────────────────────


func _tap_is_the_only_gesture() -> void:
	print("\n-- tap, and nothing else, on either file --")
	var files := ["res://scripts/integration/inside_dashboard.gd"]
	for path: String in files:
		var src := _code(FileAccess.get_file_as_string(path))
		for word: String in ["InputEventScreenDrag", "InputEventPanGesture",
				"InputEventMagnifyGesture", "double_tap", "swipe", "drag",
				"pinch", "velocity", "relative"]:
			_check(not src.contains(word), "%s carries no %s" % [path.get_file(), word])
		# The controls are Buttons, and a Button is one press.
		_check(src.contains("Button.new()"), "%s uses real buttons" % path.get_file())
		_check(src.contains("pressed.connect"), "...joined by pressed, which is a tap")


# ── 8. nothing is summarised, nothing is hidden ─────────────────────────────


func _nothing_is_hidden_behind_a_developer_link() -> void:
	print("\n-- nothing summarised, and no developer link off this glass --")
	var src := _code(FileAccess.get_file_as_string(
		"res://scripts/integration/inside_dashboard.gd"))
	# THE PANEL DOES NOT KNOW THE WORKSHOP EXISTS.
	for word: String in ["workshop", "Workshop", "open_workshop"]:
		_check(not src.contains(word), "the dashboard says nothing about the %s" % word)

	# AND `[ inside ]` NEVER OPENS IT. This is the whole of the routing change.
	var w := _code(FileAccess.get_file_as_string(
		"res://scripts/integration/learn_inside.gd"))
	_check(not w.contains("_open_workshop"),
		"the oracle surface never opens the workshop")
	_check(w.contains("open_inside()"), "[ inside ] opens the dashboard instead")

	# (port) not carried: the workshop, workshop_wiring and control_bar checks.

	# EVERY ROW IS A VALUE, NOT A LINK. No row's kind is anything but the three.
	for r: Dictionary in Inside.ROWS:
		var kind := String(r["kind"])
		_check(kind == Inside.KIND_BAR or kind == Inside.KIND_TEXT
			or kind == Inside.KIND_SWITCH,
			"%s is a bar, a line or a switch — never a link" % r["key"])


# ── 9. the panel reads nothing itself ───────────────────────────────────────


func _the_panel_reads_nothing_itself() -> void:
	print("\n-- the panel is handed everything and reaches for nothing --")
	var src := _code(FileAccess.get_file_as_string(
		"res://scripts/integration/inside_dashboard.gd"))
	for word: String in ["FileAccess", "ConfigFile", "Input.", "OS.",
			"ProjectSettings", "get_node", "get_tree"]:
		_check(not src.contains(word), "the dashboard never touches %s" % word)
	# It knows no organ by name as an OBJECT — the words appear as row keys and
	# nothing else, so there is no `.consented()`, no `.state()`, no `.current()`.
	for word: String in [".consented()", ".state()", ".current()", ".available()",
			".visitors", "preload("]:
		_check(not src.contains(word), "...and never calls %s" % word)

	# THE WIRING IS WHERE THE READING LIVES, and it is the same seam the
	# workshop's own snapshot stands on.
	var w := _code(FileAccess.get_file_as_string(
		"res://scripts/integration/learn_inside.gd"))
	_check(w.contains("func inside_snapshot"), "the wiring builds the snapshot")
	_check(w.contains("inside.refresh("), "...and hands it over")
	_check(w.contains("func refresh_inside"), "...four times a second while it is open")

	# AND THE SNAPSHOT REALLY CARRIES EVERY GROUP THE GLASS DRAWS.
	for field: String in ["\"needs\"", "\"senses\"", "\"consents\"", "\"clock\"",
			"\"mesh\"", "\"model\"", "\"caster\"", "\"build\"", "\"cast\""]:
		_check(w.contains(field), "the snapshot carries %s" % field)

	# NO AMPLITUDE, ANYWHERE. `voice_sense.gd` forbids the word and this glass
	# does not get to reintroduce it by drawing a meter.
	for word: String in ["amplitude", "rms", "waveform", "spectrum", "decibel"]:
		_check(not src.contains(word) and not w.contains(word),
			"no %s reaches this glass" % word)


# ── 10. the settings page (v9 step 2) ───────────────────────────────────────


## THE DASHBOARD IS WHAT THE BAR'S `⚙` OPENS NOW, and step 2 added exactly two
## things to it: one switch per organ plugin this phone really has, and the one
## road back to the classic surface. Nothing else on this glass changed — every
## other row is still a value the creature reads.
func _the_settings_page() -> void:
	print("
-- add-on switches, and the road back --")
	for organ: String in Inside.ORGANS:
		var key: String = Inside.key_of_addon(organ)
		_check(_keys().has(key), "%s has an add-on switch" % organ)
		_check(_row_named(key).get("kind", "") == Inside.KIND_SWITCH,
			"...and it is a switch, like a consent")
	var group_heads: Array = []
	for g: Dictionary in Inside.GROUPS:
		group_heads.append(String(g["head"]))
	_check(group_heads.has("add-ons"), "they stand under their own word: %s"
		% str(group_heads))

	# ── A SWITCH ONLY FOR A PLUGIN THIS PHONE HAS ───────────────────────────
	var p := _panel()
	p.refresh({
		"senses": {
			"motion": {"plugin": true, "reading": "still"},
			"place": {"plugin": false, "reading": "no fix"},
			"vision": {"plugin": true, "reading": "lens closed"},
			"audio": {"plugin": false, "reading": "ear closed"},
			"radar": {"plugin": true, "reading": "0 peers"},
			"clock": {"plugin": true, "reading": "+0 ms"},
		},
		"addons": {"motion": true, "vision": false, "radar": true, "clock": true},
	})
	_check(p.addon_row_shown("motion"), "a plugin this phone has gets a switch")
	_check(not p.addon_row_shown("place"),
		"...and one it does not have gets no control it could not use")
	_check(not p.addon_row_shown("audio"), "...for every absent plugin")
	_check(p.addon_shown("motion"), "an add-on left on reads on")
	_check(not p.addon_shown("vision"), "...and one switched off reads off")

	# A TAP FLIPS IT ON THE GLASS AND SAYS SO, exactly as a consent tap does.
	var heard: Array = []
	p.addon_set.connect(func(k: String, on: bool): heard.append([k, on]))
	var b: Button = p.get("_switches")[Inside.key_of_addon("vision")]
	_check(b != null, "the vision add-on is a real Button")
	b.emit_signal("pressed")
	_check(heard == [["vision", true]], "a tap says which add-on and which way")
	_check(p.addon_shown("vision"), "...and the switch flips before any round trip")

	# ── THE ROAD BACK, AND IT IS OUTSIDE THE SCROLL ─────────────────────────
	var asked: Array = []
	p.classic_asked.connect(func(): asked.append(1))
	var road: Button = p.get_node("Glass").find_child("Classic", true, false) as Button
	_check(road != null, "`[ classic surface ]` is on the page")
	_check(road.text == Inside.CLASSIC_LABEL,
		"...and says where the press takes you: %s" % road.text)
	road.emit_signal("pressed")
	_check(asked.size() == 1, "...and pressing it asks for the classic surface")
	var back: Button = p.get_node("Glass").find_child("Back", true, false) as Button
	_check(back != null and back.text == "[ back ]", "`[ back ]` is still beside it")
	_check(back.get_parent() == road.get_parent(),
		"...both outside the scroll, so neither has to be scrolled to")
	back.emit_signal("pressed")
	_check(not p.is_open(), "and `[ back ]` still closes the page")
	_drop(p)
