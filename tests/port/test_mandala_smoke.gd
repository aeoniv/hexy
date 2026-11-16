extends SceneTree
## (port batch 5) ix64-hexy tests/mandala_smoke.gd, paths only (shell/ -> scripts/integration/).
## Not carried: the sections that read the original creature.gd / hexy.gd (the six arcs are the
## six needs, an arc is as long as its need, the body still stands in the middle), and "it reads
## nothing and shares one snapshot" (it reads oracle_wiring.inside_snapshot, the original shell).
## MANDALA SMOKE — v9's ring around the character, and the laws it exists under.
##
##   > The mandala draws Hexy's BEHAVIOUR, and never the person's actions.
##
## WHAT THIS PINS, and every one of them is a line of the owner's v9 ruling:
##
##   1. SIX ARCS, ONE PER NEED, in the creature's own line order — asserted
##      equal to `creature.NEEDS` and to `inside_dashboard.NEEDS`, so a rename
##      in one file cannot leave an arc here for a need that no longer exists.
##      An arc's LENGTH is the need's level and its colour dims as it empties.
##   2. SIX DOTS, CLOCKWISE FROM THE BOTTOM, IN LINE ORDER: 1 moving · 2 screen
##      · 3 seen · 4 heard · 5 met · 6 time. Driven as arithmetic at two phone
##      sizes: line 1 is the lowest on the glass and each dot is one sixth of
##      the way round from the one before it.
##   3. THE TWELVE VALUES AND NO THIRTEENTH. Every dot names the
##      `inside_dashboard.CREATURE_READS` key it stands for, and the six needs
##      plus the six dots ARE that table — walked both ways, so a value the
##      character starts reading cannot appear on this ring without appearing in
##      the law first, and a mark cannot appear here that the character never
##      reads.
##   4. LIT · DIM · HOLLOW, out of a FAKE snapshot, and there is no fourth
##      answer. Lit is feeding the creature now, dim is the organ off or nobody
##      consented, hollow is no add-on on this phone at all.
##   5. IT INTERCEPTS NOTHING. `MOUSE_FILTER_IGNORE`, no `gui_input`, no
##      `_input`, no `_gui_input`, and no swipe, drag or pinch in the source.
##      A tap in the middle band is a CAST and belongs to the surface's Stage.
##   6. ONE WORD BESIDE ONE DOT. Counted, in the repo's own font, small.
##   7. IT READS NOTHING. No organ, no `Input`, no `FileAccess`, no clock. The
##      one snapshot is handed in, and it is the SAME one the dashboard is fed.
##
## Prints === ALL PASS === or fails.

const Mandala = preload("res://scripts/integration/mandala.gd")
const Inside = preload("res://scripts/integration/inside_dashboard.gd")
const Surface = preload("res://scripts/integration/oracle_surface.gd")
const Words = preload("res://scripts/integration/mandala_words.gd")

## Two real phones, and the middle band each of them gives the mandala — read
## off the surface's own layout rather than invented here, so a change to the
## glass that squeezes the band is caught by this suite too.
const FOLD := Vector2(904, 2316)
const A22 := Vector2(1080, 2400)
const SIZES := [FOLD, A22]

## The floor under this suite, so a refactor that quietly stops asserting is a
## red run rather than a fast green one.
const MIN_CHECKS := 190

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
	pass  # (port batch 5) not carried: _the_six_arcs_are_the_six_needs()
	_the_six_dots_read_clockwise_from_the_bottom()
	_the_twelve_values_and_no_thirteenth()
	_lit_dim_and_hollow()
	pass  # (port batch 5) not carried: _an_arc_is_as_long_as_its_need()
	_the_dots_stand_on_a_drawn_ring()
	_it_takes_no_touch()
	_one_word_beside_one_dot()
	pass  # (port batch 5) not carried: _it_reads_nothing_and_shares_one_snapshot()
	pass  # (port batch 5) not carried: _the_body_still_stands_in_the_middle()
	_every_mark_has_a_sentence()
	print("checks: ", _checks, " (floor ", MIN_CHECKS, ")")
	if _checks < MIN_CHECKS:
		_fails += 1
		printerr("FAIL only ", _checks, " checks ran; the floor is ", MIN_CHECKS)
	if _fails == 0:
		print("=== ALL PASS ===")
	quit(0 if _fails == 0 else 1)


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


## THE MIDDLE BAND OF A REAL GLASS, at one of the two phone sizes.
func _band(view: Vector2) -> Rect2:
	return Surface.layout(view, Rect2(), 0.0)["creature"] as Rect2


## A SNAPSHOT NOBODY READ OFF A PHONE. Same shape `oracle_wiring.inside_snapshot`
## hands out — six needs by name, six organs each with `plugin` and `live` — so
## the whole ring can be driven with no shell, no organ and no window.
func _fake(needs: Dictionary, senses: Dictionary) -> Dictionary:
	return {"needs": needs, "senses": senses}


func _all_needs(level: float) -> Dictionary:
	var out := {}
	for need: String in Mandala.NEEDS:
		out[need] = level
	return out


func _sense(plugin: bool, live: bool, extra := {}) -> Dictionary:
	var out := {"plugin": plugin, "live": live, "reading": "fake"}
	for k: String in extra:
		out[k] = extra[k]
	return out


# ── 1. six arcs, one per need ───────────────────────────────────────────────


# ── 2. six dots, clockwise from the bottom ──────────────────────────────────


func _the_six_dots_read_clockwise_from_the_bottom() -> void:
	print("\n-- 1 moving 2 screen 3 seen 4 heard 5 met 6 time --")
	var want := ["moving", "screen", "seen", "heard", "met", "time"]
	var got: Array = []
	for d: Dictionary in Mandala.DOTS:
		got.append(String(d["word"]))
	_check(got == want, "the six dots are %s in line order" % str(want))

	for v: Vector2 in SIZES:
		var tag := "%dx%d" % [int(v.x), int(v.y)]
		var rings := Mandala.rings_of(_band(v))
		var dots := Mandala.dots_of(rings)
		var c: Vector2 = rings["centre"]
		_check(dots.size() == 6, "%s: six dots and no more" % tag)
		# LINE 1 IS THE LOWEST ON THE GLASS, for the same reason a hexagram's
		# first line is: it is the one nearest the ground.
		var lowest := 0
		for i in dots.size():
			if (dots[i]["centre"] as Vector2).y > (dots[lowest]["centre"] as Vector2).y:
				lowest = i
		_check(lowest == 0, "%s: `moving`, line 1, sits at the bottom" % tag)
		for i in dots.size():
			var p: Dictionary = dots[i]
			_check(int(p["line"]) == i + 1, "%s: %s is line %d" % [tag, p["word"], i + 1])
			_check(is_equal_approx((p["centre"] as Vector2).distance_to(c),
					float(rings["outer"])),
				"%s: %s stands on the OUTER ring" % [tag, p["word"]])
			# CLOCKWISE, and clockwise is arithmetically forward because screen
			# y points down: each dot is 60° on from the one before it.
			var a: Vector2 = (p["centre"] as Vector2) - c
			var b: Vector2 = (dots[(i + 1) % 6]["centre"] as Vector2) - c
			_check(is_equal_approx(rad_to_deg(a.angle_to(b)), 60.0),
				"%s: %s comes clockwise before the next dot" % [tag, p["word"]])
		# NO TWO DOTS TOUCH, and every one of them is on the glass.
		for i in dots.size():
			for j in range(i + 1, dots.size()):
				_check((dots[i]["centre"] as Vector2).distance_to(
						dots[j]["centre"] as Vector2) > Mandala.DOT_R * 2.0,
					"%s: %s and %s do not touch" % [tag, dots[i]["word"], dots[j]["word"]])
		var band := _band(v)
		for p: Dictionary in dots:
			var at: Vector2 = p["centre"]
			_check(band.has_point(at), "%s: %s is inside the band" % [tag, p["word"]])
		# A DOT AND THE ARC UNDER IT STAND ON ONE SPOKE, so a need and the thing
		# that feeds it are read outward rather than hunted for.
		var arcs := Mandala.arcs_of(rings, _fake(_all_needs(1.0), {}))
		for i in 6:
			var mid := (float(arcs[i]["from"]) + float(arcs[i]["full_to"])) / 2.0
			var spoke := c + Vector2(cos(mid), sin(mid)) * float(rings["outer"])
			_check(spoke.distance_to(dots[i]["centre"] as Vector2) < 1.0,
				"%s: line %d's arc and dot are on one spoke" % [tag, i + 1])

	# AND A BAND TOO SMALL FOR A RING GETS NO RING, rather than six overlapping
	# dots in a strip.
	_check(Mandala.rings_of(Rect2(Vector2.ZERO, Vector2(400.0, 40.0))).is_empty(),
		"a band too short for a ring draws none")
	_check(Mandala.rings_of(Rect2()).is_empty(), "and an empty band draws none")
	_check(Mandala.dots_of({}).is_empty(), "...with no dots on it")
	_check(Mandala.arcs_of({}, {}).is_empty(), "...and no arcs either")


# ── 3. the twelve values, walked both ways ──────────────────────────────────


## THE LAW `inside_dashboard.CREATURE_READS` WRITES DOWN: every value the
## character reads to change its behaviour, and no other. The mandala draws all
## twelve of them and nothing else — six as arcs, six as dots — so this walks the
## table in BOTH directions.
func _the_twelve_values_and_no_thirteenth() -> void:
	print("\n-- twelve values, and the ring draws exactly those twelve --")
	var law: Dictionary = Inside.CREATURE_READS
	_check(law.size() == 12, "the law lists twelve values")
	var drawn: Array = []
	for need: String in Mandala.NEEDS:
		drawn.append("needs." + need)
	for d: Dictionary in Mandala.DOTS:
		drawn.append(String(d["source"]))
	_check(drawn.size() == 12, "...and the ring draws twelve marks")
	for key: String in drawn:
		_check(law.has(key), "%s is a value the character really reads" % key)
	for key: String in law:
		_check(drawn.has(key), "%s has a mark on the ring" % key)
	# THE TWO AMBIENT DOTS SHARE ONE ORGAN AND THAT IS THE ONE SAMPLE THE
	# CREATURE IS FED — `ambient.sample(accelerometer, app_on_screen, now)`.
	_check(String(Mandala.DOTS[0]["organ"]) == "motion"
			and String(Mandala.DOTS[1]["organ"]) == "motion",
		"lines 1 and 2 are the two halves of the one ambient sample")
	_check(String(Mandala.DOTS[0]["field"]) != String(Mandala.DOTS[1]["field"]),
		"...and they read two different booleans out of it")
	# EVERY ORGAN A DOT NAMES IS AN ORGAN THE SNAPSHOT REALLY HAS.
	for d: Dictionary in Mandala.DOTS:
		_check(Inside.ORGANS.has(String(d["organ"])),
			"%s reads the %s organ, which exists" % [d["word"], d["organ"]])
	# ── AND NOTHING THE PERSON DID IS ON THIS RING (owner, v9) ───────────────
	#
	# The mandala is the creature's body state. A tap count, a session length or
	# a "you have not moved in an hour" would be a record of the PERSON, and the
	# only defence against one arriving is that the source cannot name it.
	var code := _code(FileAccess.get_file_as_string(
		"res://scripts/integration/mandala.gd")).to_lower()
	for word: String in ["tap_count", "taps_today", "session", "streak",
			"usage", "screen_time", "history"]:
		_check(not code.contains(word),
			"the mandala carries no `%s` — it draws Hexy, not the person" % word)


# ── 4. lit, dim, hollow, and there is no fourth ─────────────────────────────


func _lit_dim_and_hollow() -> void:
	print("\n-- lit is feeding now, dim is off, hollow is no add-on --")
	# A PHONE WITH EVERYTHING ON AND EVERYTHING FEEDING.
	var all_live := {}
	for organ: String in Inside.ORGANS:
		all_live[organ] = _sense(true, true, {"screen": true})
	var lit := Mandala.dot_states(_fake(_all_needs(0.5), all_live))
	_check(lit == [Mandala.LIT, Mandala.LIT, Mandala.LIT, Mandala.LIT,
			Mandala.LIT, Mandala.LIT],
		"everything feeding lights all six dots")

	# THE SAME PHONE WITH EVERY ORGAN SWITCHED OFF. The add-ons are still here,
	# so nothing goes hollow — six dim dots, which is a different sentence.
	var all_off := {}
	for organ: String in Inside.ORGANS:
		all_off[organ] = _sense(true, false, {"screen": false})
	var dim := Mandala.dot_states(_fake(_all_needs(0.5), all_off))
	for i in 6:
		_check(dim[i] == Mandala.DIM,
			"%s dims when the organ is off or nobody consented" % Mandala.DOTS[i]["word"])

	# A PHONE WITH NO ADD-ONS AT ALL. Five hollow dots — and `screen` is NOT one
	# of them, because whether the app is on the glass is Godot's own answer and
	# needs no plugin.
	var none := {}
	for organ: String in Inside.ORGANS:
		none[organ] = _sense(false, false, {"screen": false})
	var hollow := Mandala.dot_states(_fake(_all_needs(0.5), none))
	for i in 6:
		var word := String(Mandala.DOTS[i]["word"])
		if word == "screen":
			_check(hollow[i] == Mandala.DIM,
				"`screen` is never hollow — it needs no add-on")
		else:
			_check(hollow[i] == Mandala.HOLLOW,
				"%s is hollow when its add-on is not on this phone" % word)
	# AND `screen` LIGHTS ON ITS OWN BOOLEAN, not on the motion organ's.
	var only_screen := none.duplicate(true)
	only_screen["motion"] = _sense(false, false, {"screen": true})
	var st := Mandala.dot_states(_fake({}, only_screen))
	_check(st[1] == Mandala.LIT, "the app being on the glass lights `screen`")
	_check(st[0] == Mandala.HOLLOW,
		"...while `moving` is still hollow with no accelerometer")

	# A SNAPSHOT WITH NOTHING IN IT SAYS SO RATHER THAN GUESSING.
	for s: String in Mandala.dot_states({}):
		_check(s == Mandala.HOLLOW, "an empty snapshot draws hollow, never lit")
	_check(Mandala.dot_state({}, -1) == Mandala.HOLLOW, "and an index off the end is hollow")
	_check(Mandala.dot_state({}, 6) == Mandala.HOLLOW, "...at either end")
	# THREE STATES AND NO FOURTH.
	var states := [Mandala.LIT, Mandala.DIM, Mandala.HOLLOW]
	_check(states.size() == 3 and Mandala.LIT != Mandala.DIM
			and Mandala.DIM != Mandala.HOLLOW,
		"there are three states and they are three different words")
	# A HOLLOW DOT IS A RIM AND NOT A FILL, and it is the dimmest of the three,
	# because "this phone has no such add-on" is a smaller claim than "it is off".
	var h: Color = Mandala.HOLLOW_COL
	var d: Color = Mandala.DIM_COL
	var l: Color = Mandala.LIT_COL
	_check(h.r < d.r and h.g < d.g and h.b < d.b, "hollow is dimmer than dim")
	_check(d.r < l.r and d.g < l.g and d.b < l.b, "...and dim is dimmer than lit")
	var code := _code(FileAccess.get_file_as_string("res://scripts/integration/mandala.gd"))
	_check(code.contains("draw_arc(at, DOT_R"), "a hollow dot is drawn as a rim")
	_check(code.contains("draw_circle(at, DOT_R, LIT_COL)"), "...and a lit one is filled")


# ── 5. an arc is as long as its need ────────────────────────────────────────


## ── THE SIX TRACKS, AND THERE ARE ALWAYS SIX (field 2026-09-12) ─────────────
##
## THE DEFECT. A need at zero drew an arc `ARC_MIN` (0.06) of its sector long —
## two and a half degrees at `ARC_W` wide — and `draw_arc` cuts its ends square,
## so the A22 shot carries six TINY SQUARES scattered round the character where
## six arcs should be. The tick was there to say "this need still exists"; a
## faint full-sector TRACK says it better and cannot be mistaken for a level.
func _the_track_is_the_sector() -> void:
	print("
-- six tracks, always six, and no level arc below the floor --")
	for v: Vector2 in SIZES:
		var tag := "%dx%d" % [int(v.x), int(v.y)]
		var rings := Mandala.rings_of(_band(v))
		var tracks := Mandala.tracks_of(rings)
		_check(tracks.size() == 6, "%s: six tracks" % tag)
		var arcs := Mandala.arcs_of(rings, _fake(_all_needs(0.0), {}))
		for i in 6:
			var t: Dictionary = tracks[i]
			_check(String(t["need"]) == String(Mandala.NEEDS[i]),
				"%s: track %d is %s" % [tag, i + 1, Mandala.NEEDS[i]])
			_check(is_equal_approx(float(t["to"]) - float(t["from"]),
					deg_to_rad(Mandala.ARC_SWEEP)),
				"%s: %s's track is the whole sector less its gap" % [tag, t["need"]])
			_check(is_equal_approx(float(t["radius"]), float(rings["inner"])),
				"%s: ...at the radius the level arc is drawn on" % tag)
			_check(is_equal_approx(float(t["from"]), float(arcs[i]["from"])),
				"%s: ...and starts where the level arc starts" % tag)
		# AN EMPTY RING STILL HAS SIX TRACKS ON IT, and no level arc anywhere.
		var lit := 0
		for a: Dictionary in arcs:
			if bool(a["visible"]):
				lit += 1
		_check(lit == 0, "%s: an empty ring draws no level arc" % tag)
	# THE FLOOR, DRIVEN FROM BOTH SIDES.
	var r := Mandala.rings_of(_band(A22))
	var under := Mandala.arcs_of(r, _fake(_all_needs(Mandala.ARC_MIN_LEVEL / 2.0), {}))
	var over := Mandala.arcs_of(r, _fake(_all_needs(Mandala.ARC_MIN_LEVEL * 2.0), {}))
	_check(not bool(under[0]["visible"]), "a need under the floor draws nothing")
	_check(bool(over[0]["visible"]), "...and one over it draws its arc")
	_check(Mandala.ARC_MIN_LEVEL > 0.0 and Mandala.ARC_MIN_LEVEL <= 0.05,
		"the floor is small (%f)" % Mandala.ARC_MIN_LEVEL)
	# A TRACK IS THINNER AND DIMMER THAN A LEVEL, or it would read as one.
	_check(Mandala.TRACK_W < Mandala.ARC_W, "a track is thinner than a level arc")
	_check(Mandala.TRACK_COL.a < 0.5, "...and faint")
	_check(Mandala.tracks_of({}).is_empty(), "and no ring draws no tracks")
	# ROUND CAPS. `draw_arc` cuts its ends square; a disc of half the width at
	# each end is what makes a short arc an arc.
	var code := _code(FileAccess.get_file_as_string("res://scripts/integration/mandala.gd"))
	_check(code.contains("func _band_arc"), "one helper draws every band arc")
	_check(code.contains("var cap := w / 2.0"), "...and rounds both of its caps")


## ── THE OUTER RING IS THE RING THE DOTS STAND ON (field 2026-09-12) ─────────
##
## The only circle on the glass was the arcs' track at `inner`, so the dots
## floated a third of a radius outside the one ring a person could see.
func _the_dots_stand_on_a_drawn_ring() -> void:
	print("
-- the outer ring is drawn, and every dot is centred on it --")
	var code := _code(FileAccess.get_file_as_string("res://scripts/integration/mandala.gd"))
	_check(code.contains('draw_arc(r["centre"], float(r["outer"])'),
		"the outer ring is drawn at the OUTER radius")
	_check(Mandala.RING_COL.a < 0.5 and Mandala.RING_W <= 2.0,
		"...faint and thin, so it is a thread and not a hoop")
	for v: Vector2 in SIZES:
		var tag := "%dx%d" % [int(v.x), int(v.y)]
		var rings := Mandala.rings_of(_band(v))
		var c: Vector2 = rings["centre"]
		for d: Dictionary in Mandala.dots_of(rings):
			_check(is_equal_approx((d["centre"] as Vector2).distance_to(c),
					float(rings["outer"])),
				"%s: `%s` is centred ON the ring, not outside it" % [tag, d["word"]])


# ── 6. it intercepts nothing ────────────────────────────────────────────────


## A TAP IN THE MIDDLE BAND IS A CAST. It belongs to `oracle_surface`'s Stage,
## which lies over this node; a ring that swallowed a finger would be a control
## nobody drew a button for, and casting would stop working where the ring is.
func _it_takes_no_touch() -> void:
	print("\n-- the mandala is a drawing, and a drawing takes no finger --")
	var mm = Mandala.new()
	_check(mm.mouse_filter == Control.MOUSE_FILTER_IGNORE,
		"the mandala ignores the mouse")
	_check(mm.name == "Mandala", "and it is named Mandala on the tree")
	mm.free()
	var code := _code(FileAccess.get_file_as_string("res://scripts/integration/mandala.gd"))
	var low := code.to_lower()
	for word: String in ["gui_input", "func _input", "func _gui_input",
			"func _unhandled_input", "accept_event", "mouse_filter_stop"]:
		_check(not low.contains(word), "the mandala has no `%s`" % word)
	# THE GESTURES THE OWNER'S RULING IS ACTUALLY ABOUT: one with nothing on the
	# glass to show for it.
	for word: String in ["swipe", "drag", "inputeventscreendrag",
			"inputeventpangesture", "inputeventmagnifygesture", "long_press",
			"double_tap", "hold_ms"]:
		_check(not low.contains(word), "...and no `%s`" % word)

	# AND THE SURFACE PUTS IT UNDER THE STAGE, which is what makes a tap a cast.
	var s = Surface.new()
	s.show_surface(true)
	s.fit(A22, Rect2(), 0.0)
	var man := s.get_node_or_null("Mandala") as Control
	var stage := s.get_node_or_null("Stage") as Control
	_check(man != null, "the surface carries a Mandala")
	_check(stage != null, "...and a Stage")
	if man != null and stage != null:
		_check(man.mouse_filter == Control.MOUSE_FILTER_IGNORE,
			"...and the mandala on the glass takes no touch")
		_check(stage.mouse_filter == Control.MOUSE_FILTER_STOP,
			"...while the stage does")
		_check(man.get_index() < stage.get_index(),
			"...and the stage is the first thing a finger reaches")
	s.free()


# ── 7. one word beside one dot ──────────────────────────────────────────────


func _one_word_beside_one_dot() -> void:
	print("\n-- one word, and one word means one word --")
	for d: Dictionary in Mandala.DOTS:
		var word := String(d["word"])
		_check(word != "", "%s has a label" % d["source"])
		_check(not word.contains(" "), "`%s` is ONE word, with no space in it" % word)
		_check(word.strip_edges() == word, "...and no padding around it")
		_check(word == word.to_lower(), "...in the glass's own lower case")
	# THE WORDS ARE ALL DIFFERENT, so a dot cannot be read for its neighbour.
	var seen: Array = []
	for d: Dictionary in Mandala.DOTS:
		_check(not seen.has(String(d["word"])), "`%s` is used once" % d["word"])
		seen.append(String(d["word"]))
	# SMALL, AND IN THE REPO'S OWN FONT — the fallback font every other surface
	# draws with, never a font this file went and fetched.
	var code := _code(FileAccess.get_file_as_string("res://scripts/integration/mandala.gd"))
	_check(code.contains("ThemeDB.fallback_font"), "the words are in the repo's font")
	_check(not code.contains("load(") and not code.contains("FontFile"),
		"...and no font is loaded here")
	_check(Mandala.LABEL_SIZE <= 16, "the words are small (%d)" % Mandala.LABEL_SIZE)
	# THERE IS ROOM FOR THEM OUTSIDE THE DOTS, at both phone sizes, so a word
	# cannot land off the band it is drawn in.
	for v: Vector2 in SIZES:
		var band := _band(v)
		var rings := Mandala.rings_of(band)
		for p: Dictionary in Mandala.dots_of(rings):
			_check(band.has_point(p["label_at"] as Vector2),
				"%dx%d: `%s`'s word is on the glass" % [int(v.x), int(v.y), p["word"]])
	_no_word_lies_on_its_own_dot()


## ── A LABEL SITS OUTSIDE ITS DOT (field 2026-09-12) ─────────────────────────
##
## THE DEFECT. Every word was CENTRED on a point along its spoke, so `seen`,
## `met`, `screen` and `time` — the four dots nearest the horizontal — were
## drawn straight THROUGH the dot they name. The A22 shot shows all four struck
## out by their own mark.
##
## THE LAW, driven at both phone sizes with real font metrics: the word's rect
## and the dot's circle do not intersect, and there is at least a DOT DIAMETER
## of glass between the rim and the nearest corner of the word. The word is laid
## AWAY from the centre — left-aligned on the right half, right-aligned on the
## left half, stacked clear at the top and the bottom — so the gap cannot be
## eaten by a longer word.
func _no_word_lies_on_its_own_dot() -> void:
	print("
-- no word is drawn on top of the dot it names --")
	var font := ThemeDB.fallback_font
	for v: Vector2 in SIZES:
		var tag := "%dx%d" % [int(v.x), int(v.y)]
		var band := _band(v)
		var rings := Mandala.rings_of(band)
		var c: Vector2 = rings["centre"]
		var boxes: Array = []
		for p: Dictionary in Mandala.dots_of(rings):
			var word := String(p["word"])
			var size := font.get_string_size(word, HORIZONTAL_ALIGNMENT_LEFT, -1,
				Mandala.LABEL_SIZE)
			var box := Mandala.label_box(p, size)
			boxes.append(box)
			var at: Vector2 = p["centre"]
			# THE RECT AND THE CIRCLE DO NOT MEET. Nearest point of the rect to
			# the dot's centre, which is the whole of the test.
			var near := Vector2(clampf(at.x, box.position.x, box.end.x),
				clampf(at.y, box.position.y, box.end.y))
			var gap := near.distance_to(at) - Mandala.DOT_R
			_check(gap > 0.0, "%s: `%s` does not touch its dot" % [tag, word])
			_check(gap >= Mandala.DOT_R * 2.0,
				"%s: ...with a dot's diameter of glass to spare (%.1f)" % [tag, gap])
			# AND IT IS LAID AWAY FROM THE CENTRE, never back across the dot.
			var dir: Vector2 = p["dir"]
			var box_c := box.get_center()
			_check((box_c - at).dot(dir) > 0.0,
				"%s: `%s` is anchored outward from the middle" % [tag, word])
			_check(box_c.distance_to(c) > at.distance_to(c),
				"%s: ...and further out than the dot itself" % tag)
			_check(band.has_point(box.position) and band.has_point(box.end),
				"%s: ...and wholly on the glass" % tag)
		# NO WORD LANDS ON ANOTHER WORD EITHER.
		for i in boxes.size():
			for j in range(i + 1, boxes.size()):
				_check(not (boxes[i] as Rect2).intersects(boxes[j] as Rect2),
					"%s: word %d and word %d do not overlap" % [tag, i + 1, j + 1])
	# THE SIDE THE WORD IS LAID ON IS THE SIDE THE DOT IS ON, and the two flat
	# spokes are stacked rather than set beside.
	var r := Mandala.rings_of(_band(A22))
	var dots := Mandala.dots_of(r)
	var size := Vector2(60.0, 18.0)
	var bottom := Mandala.label_box(dots[0], size)   ## `moving`, six o'clock
	var top := Mandala.label_box(dots[3], size)      ## `heard`, twelve o'clock
	_check(bottom.position.y >= (dots[0]["centre"] as Vector2).y,
		"`moving` is stacked BELOW the bottom dot")
	_check(top.end.y <= (dots[3]["centre"] as Vector2).y,
		"`heard` is stacked ABOVE the top dot")
	_check(is_equal_approx(bottom.get_center().x, (dots[0]["label_at"] as Vector2).x),
		"...and both are centred on their spoke")
	var right := Mandala.label_box(dots[5], size)    ## `time`, right half
	var left := Mandala.label_box(dots[2], size)     ## `seen`, left half
	_check(is_equal_approx(right.position.x, (dots[5]["label_at"] as Vector2).x),
		"`time` is LEFT-aligned off the right half")
	_check(is_equal_approx(left.end.x, (dots[2]["label_at"] as Vector2).x),
		"`seen` is RIGHT-aligned off the left half")


# ── 8. it reads nothing, and shares the dashboard's one snapshot ────────────


# ── 9. the body is still the thing in the middle ────────────────────────────


func _every_mark_has_a_sentence() -> void:
	print("
-- twelve marks, twelve sentences, and the same twelve words --")
	_check(Words.ROWS.size() == Mandala.NEEDS.size() + Mandala.DOTS.size(),
		"one row per mark on the ring: %d" % Words.ROWS.size())
	_check(Words.need_names() == Mandala.NEEDS,
		"the need rows are the ring's own six arcs, in order")
	for i in Mandala.NEEDS.size():
		var row: Dictionary = Words.row_of(Words.KIND_NEED, i + 1)
		_check(not row.is_empty(), "the %s arc has a sentence" % Mandala.NEEDS[i])
		_check(Words.card_lines(row).size() == 3,
			"...three labelled lines of it")
	for i in Mandala.DOTS.size():
		var dot: Dictionary = Mandala.DOTS[i]
		var row: Dictionary = Words.row_of(Words.KIND_DRIVER, i + 1)
		_check(String(row.get("name", "")) == String(dot["word"]),
			"the %s dot has its own sentence" % dot["word"])
		_check(String(row.get("fed_by", "")).contains(String(dot["organ"])),
			"...whose `fed by` names the organ the dot reads: %s" % dot["organ"])
	# AND THE WORD ON THE GLASS IS STILL ONE WORD. The label did not grow into
	# the sentence — that is the whole point of having a card.
	for row: Dictionary in Words.ROWS:
		_check(not String(row["name"]).contains(" "),
			"%s is still one word on the glass" % row["name"])
	# THE LEGEND EXPLAINS THE THREE STATES THIS FILE DRAWS, and no fourth.
	for state: String in [Mandala.LIT, Mandala.DIM, Mandala.HOLLOW]:
		_check(Words.LEGEND.contains(state),
			"the driver legend says what %s means" % state)
