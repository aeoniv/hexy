extends SceneTree
## (port batch 5) ix64-hexy tests/oracle_surface_smoke.gd, paths only (oracle_wiring.gd ->
## scripts/integration/reflect_oracle.gd, its port). Not carried: the sections on the original
## shell (nothing else is on the glass: radar, hexy, workshop; the switch is remembered: the
## wiring and the control bar; inside is the dashboard: floating bar, workshop).
## ORACLE SURFACE SMOKE — v9's one glass, and the mandala on it.
##
## WHAT THIS PINS:
##
##   1. THE GLASS READS DOWNWARD. Past above, the character in the middle,
##      future below — laid out at 904x2316 and 1080x2400, with and without a
##      safe-area cutout, with the door band down and with a tray open under it.
##      Nothing overlaps and nothing leaves the safe area.
##   2. THE INVENTORY OF THE GLASS, COUNTED. Three children — Mandala, Skin,
##      Stage — and no fourth. THE RING IS GONE (owner, v9): no Button, no Ring
##      scrim, no Card, no petals, no `[ inside ]`, and no seam left behind that
##      could put one back. Step 2's floating bar replaces all of it.
##   3. ONE THING TAKES A TOUCH AND IT IS THE STAGE. A tap in the middle band
##      is a CAST; the mandala drawn around the character takes nothing.
##   4. TAP IS THE ONLY GESTURE (owner's ruling, 2026-08-23). Asserted against
##      the SOURCE of both files: no swipe, no drag, no pinch, no long press,
##      no double tap, no control that reads a duration.
##   5. THE SWITCH IS REMEMBERED, and the road back to the classic surface is
##      the workshop's own row, behind SETUP on the classic bar.
##   6. THE FUTURE IS EMPTY UNTIL SOMETHING KNOWS ONE, and the past is what a
##      thumb threw.
##   7. THE DASHBOARD IS KEPT, AND THE FLOATING BAR IS WHAT OPENS IT (step 2).
##      `open_inside` is the seam, and the bar's `⚙` is now its caller — while
##      the SURFACE itself still knows nothing about a dashboard, a bar or a
##      control of any kind. That separation is section 12.
##
## Prints === ALL PASS === or fails.

const Surface = preload("res://scripts/integration/oracle_surface.gd")
const Cast = preload("res://scripts/integration/oracle_cast.gd")
const Mandala = preload("res://scripts/integration/mandala.gd")
const Inside = preload("res://scripts/integration/inside_dashboard.gd")
const Words = preload("res://scripts/integration/mandala_words.gd")

## The two screens this build is aimed at, in their real pixels.
const FOLD := Vector2(904, 2316)
const A22 := Vector2(1080, 2400)
const SIZES := [FOLD, A22]

## A punch-hole phone's safe area: a status band off the top and a gesture bar
## off the bottom. Numbers in the shape Android reports, not measured off either
## phone — what is being tested is that the arithmetic USES them.
const CUTOUT_TOP := 96.0
const CUTOUT_BOTTOM := 48.0

## The floor under this suite, so a refactor that quietly stops asserting is a
## red run rather than a fast green one.
const MIN_CHECKS := 300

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
	_the_glass_reads_downward()
	_nothing_overlaps()
	_inside_the_safe_area()
	_the_stage_is_the_only_thing_that_answers()
	_tap_is_the_only_gesture()
	pass  # (port batch 5) not carried: _the_switch_is_remembered()
	pass  # (port batch 5) not carried: _nothing_else_is_on_the_glass()
	_the_bottom_slot_is_derived()
	pass  # (port batch 5) not carried: _inside_is_the_dashboard()
	_every_tap_resolves_to_one_target()
	_the_map_answers_a_real_finger()
	_the_card_informs()
	print("checks: ", _checks, " (floor ", MIN_CHECKS, ")")
	if _checks < MIN_CHECKS:
		_fails += 1
		printerr("FAIL only ", _checks, " checks ran; the floor is ", MIN_CHECKS)
	if _fails == 0:
		print("=== ALL PASS ===")
	quit(0 if _fails == 0 else 1)


## A source file with its comments stripped, so a header may SAY what the code
## must not contain. The same stripper section 5 uses.
func _code(src: String) -> String:
	var out := ""
	for raw: String in src.split("\n"):
		var line := raw
		var hash_at := line.find("#")
		if hash_at >= 0:
			line = line.substr(0, hash_at)
		out += line + "\n"
	return out


func _safe_of(view: Vector2) -> Rect2:
	return Rect2(Vector2(0.0, CUTOUT_TOP),
		Vector2(view.x, view.y - CUTOUT_TOP - CUTOUT_BOTTOM))


func _cases() -> Array:
	var out: Array = []
	for v: Vector2 in SIZES:
		# Four glasses per phone: no safe area and a cutout, each with the door
		# band down (the normal oracle state) and with a tray open under it.
		for safe: Rect2 in [Rect2(), _safe_of(v)]:
			for bar_h: float in [0.0, 420.0]:
				out.append({"view": v, "safe": safe, "bar": bar_h})
	return out


# ── 1. the glass reads downward ─────────────────────────────────────────────


func _the_glass_reads_downward() -> void:
	print("\n-- past above, present in the middle, future below --")
	for c: Dictionary in _cases():
		var v: Vector2 = c["view"]
		var r := Surface.layout(v, c["safe"], c["bar"])
		var past: Rect2 = r["now"]
		var mid: Rect2 = r["creature"]
		var fut: Rect2 = r["becomes"]
		var tag := "%dx%d%s%s" % [int(v.x), int(v.y),
			" cutout" if (c["safe"] as Rect2).size.y > 0.0 else "",
			" tray" if float(c["bar"]) > 0.0 else ""]
		_check(past.end.y <= mid.position.y, "%s: past is above the creature" % tag)
		_check(mid.end.y <= fut.position.y, "%s: the creature is above the future" % tag)
		# THE MIDDLE BAND IS REAL GLASS, not a sliver left over: the creature has
		# to stand somewhere, and a layout that squeezed it to nothing would pass
		# every ordering check above while showing no character at all.
		_check(mid.size.y > 400.0, "%s: the creature's band is a band" % tag)
		# THE TWO FIGURES ARE CENTRED ON THE GLASS, to the pixel, and the middle
		# band is the whole width of the safe area, because the mandala is drawn
		# round the character and needs both halves of it.
		var cx := (r["safe"] as Rect2).position.x + (r["safe"] as Rect2).size.x / 2.0
		_check(is_equal_approx(past.get_center().x, cx),
			"%s: the past figure is centred" % tag)
		_check(is_equal_approx(fut.get_center().x, cx),
			"%s: the future figure is centred" % tag)
		_check(is_equal_approx(mid.get_center().x, cx),
			"%s: and so is the creature's band" % tag)
		# AND THE FUTURE FIGURE STANDS ON THE FLOOR THE RING USED TO LEAVE ROOM
		# ABOVE. The button is gone (v9), so the bottom slot is the lowest thing
		# on the glass and the tray is the only thing that can raise it.
		_check(fut.end.y <= (r["safe"] as Rect2).end.y - float(c["bar"]),
			"%s: the future figure clears whatever tray is open" % tag)
		# THE MANDALA FITS IN THE BAND IT IS HANDED, at every one of these
		# glasses — a ring that could not be drawn would leave the creature bare.
		var rings := Mandala.rings_of(mid)
		_check(not rings.is_empty(), "%s: the band carries a mandala" % tag)


# ── 2. nothing overlaps ─────────────────────────────────────────────────────


func _nothing_overlaps() -> void:
	print("\n-- and no two of them share a pixel --")
	for c: Dictionary in _cases():
		var v: Vector2 = c["view"]
		var r := Surface.layout(v, c["safe"], c["bar"])
		var tag := "%dx%d%s%s" % [int(v.x), int(v.y),
			" cutout" if (c["safe"] as Rect2).size.y > 0.0 else "",
			" tray" if float(c["bar"]) > 0.0 else ""]
		var names := ["now", "creature", "becomes"]
		for i in names.size():
			for j in range(i + 1, names.size()):
				var a: Rect2 = r[names[i]]
				var b: Rect2 = r[names[j]]
				_check(not a.intersects(b),
					"%s: %s does not overlap %s" % [tag, names[i], names[j]])


# ── 3. the safe area ────────────────────────────────────────────────────────


func _inside_the_safe_area() -> void:
	print("\n-- everything drawn is inside the safe area --")
	for c: Dictionary in _cases():
		var v: Vector2 = c["view"]
		var r := Surface.layout(v, c["safe"], c["bar"])
		var s: Rect2 = r["safe"]
		var tag := "%dx%d%s" % [int(v.x), int(v.y),
			" cutout" if (c["safe"] as Rect2).size.y > 0.0 else ""]
		for who: String in ["now", "creature", "becomes"]:
			var a: Rect2 = r[who]
			_check(a.position.x >= s.position.x - 0.01
					and a.position.y >= s.position.y - 0.01
					and a.end.x <= s.end.x + 0.01 and a.end.y <= s.end.y + 0.01,
				"%s: %s is inside the safe area" % [tag, who])
	# AN ABSENT SAFE AREA IS THE WHOLE GLASS, and a safe area bigger than the
	# window (every desktop, and the headless rig) is clipped to it rather than
	# believed — otherwise a test run would lay the past figure off the top.
	_check(Surface.safe_rect(FOLD, Rect2()) == Rect2(Vector2.ZERO, FOLD),
		"no safe area means the whole glass")
	_check(Surface.safe_rect(FOLD, Rect2(Vector2(-500, -500), Vector2(4000, 4000)))
		== Rect2(Vector2.ZERO, FOLD), "a safe area bigger than the glass is clipped to it")


# ── 4. the stage is the only thing that answers ─────────────────────────────


## ── THE RING IS GONE (owner, v9) ────────────────────────────────────────────
##
## The round button, the six petals, the `[ inside ]` centre and the `no add-on
## yet` card were v8's way to reach the six organs. Step 2 replaces every one of
## them with a floating bar, so what stands here now is the whole inventory of
## the glass and the one thing on it a finger can touch.
func _the_stage_is_the_only_thing_that_answers() -> void:
	print("
-- one band takes a finger, and touching it throws a line --")
	var s = Surface.new()
	s.show_surface(true)
	s.fit(A22, _safe_of(A22), 0.0)

	# THE LAYOUT HAS NO BUTTON LEFT IN IT. Four keys and no fifth: a `button`
	# or a `button_centre` is how a control creeps back onto a glass the ruling
	# says has none.
	var r := s.rects()
	_check(r.size() == 5, "the layout is five rects and no more: %s" % str(r.keys()))
	for gone: String in ["button", "button_centre", "caption", "ring"]:
		_check(not r.has(gone), "...and there is no `%s` key" % gone)

	# THE INVENTORY OF THE GLASS, COUNTED. Three children and no fourth: the
	# mandala (under everything, and a drawing), the input-transparent skin the
	# figures are painted on, and the STAGE — the creature's own band as a thumb
	# target, which is not a control either: it has no face, no label and no rim.
	var kids: Array = []
	for kid in s.get_children():
		kids.append(String(kid.name))
	_check(kids.size() == 3, "three children on the glass and no fourth: %s" % str(kids))
	for want: String in ["Mandala", "Skin", "Stage"]:
		_check(kids.has(want), "...one of them is %s" % want)
	for gone: String in ["Button", "Ring", "Card"]:
		_check(not kids.has(gone), "...and there is no %s any more" % gone)
	for kid in s.get_children():
		_check(not (kid is Button), "no Button is on the oracle glass: %s" % kid.name)
		_check(not (kid is Label), "no Label is on the oracle glass: %s" % kid.name)

	# EXACTLY ONE OF THEM TAKES A TOUCH, and it is the stage. A second name here
	# is the thing the ruling forbids.
	var takers: Array = []
	for kid in s.get_children():
		if kid is Control and (kid as Control).visible 				and (kid as Control).mouse_filter == Control.MOUSE_FILTER_STOP:
			takers.append(String(kid.name))
	_check(takers == ["Stage"], "one band answers a thumb: %s" % str(takers))

	# THE STAGE IS THE WHOLE GLASS NOW (v9 step 1), and what a tap MEANT is
	# decided by the hit map rather than by which rect ate the event. A stage
	# that was the creature's band alone made every tap in that band a cast —
	# the owner's bug — and left every other mark on the glass untouchable.
	var stage := s.get_node_or_null("Stage") as Control
	var band: Rect2 = (r["creature"] as Rect2)
	_check(stage != null and stage.position == Vector2.ZERO and stage.size == A22,
		"the stage takes the whole glass, and the map says what a tap meant")
	_check(s.mandala != null and s.mandala.band() == band,
		"...and the mandala is drawn in that same band")
	_check(s.get_node("Mandala").get_index() < s.get_node("Stage").get_index(),
		"...under the stage, so the finger reaches the cast first")

	# TOUCHING THE CREATURE THROWS A LINE, driven as the events a phone really
	# delivers — and the centre of the band is the creature's own disc.
	var down := InputEventScreenTouch.new()
	down.pressed = true
	down.position = band.get_center()
	stage.gui_input.emit(down)
	var up := InputEventScreenTouch.new()
	up.pressed = false
	up.position = down.position
	stage.gui_input.emit(up)
	_check(s.cast.drawn() == 1, "a tap on the stage throws one line")
	_check(s.cast.active(), "...and the cast is under way")
	# NOTHING ANSWERS WHILE THE SURFACE IS DOWN.
	s.show_surface(false)
	_check(not stage.visible, "the stage leaves the glass with the surface")
	_check(not s.cast.active(), "...and the half-thrown cast goes with it")
	s.free()

	# AND NO SEAM IS LEFT BEHIND THAT COULD PUT THE RING BACK.
	var src := FileAccess.get_file_as_string("res://scripts/integration/oracle_surface.gd")
	var code := _code(src)
	for gone: String in ["PETALS", "ring_of", "open_ring", "close_ring",
			"petal_pressed", "ring_toggled", "show_card", "hide_card",
			"INSIDE_LABEL", "BUTTON_R", "func tap("]:
		_check(not code.contains(gone), "the surface has no `%s` left" % gone)
	var w := _code(FileAccess.get_file_as_string("res://scripts/integration/reflect_oracle.gd"))
	for gone: String in ["_on_petal", "DOORS", "NO_ADDON", "surface_asked",
			"petal_pressed"]:
		_check(not w.contains(gone), "the wiring has no `%s` left" % gone)


# ── 5. tap is the only gesture ──────────────────────────────────────────────


## THE OWNER'S RULING AS A PROPERTY OF THE FILES (2026-08-23, quoted at the top
## of `scripts/ui/control_bar.gd`): "no hidden, tapping or anything else, only
## explicit and visible controls". A hidden gesture cannot be written without
## one of these words, so their absence is the check — the same shape as the
## bar's own suite pinning the deleted corner runs dead.
## A GESTURE WITH NOTHING ON THE GLASS TO SHOW FOR IT. Banned everywhere on this
## surface, including in the cast: a swipe leaves no mark, a drag has no moment
## it can be said to have happened, and a pinch cannot be undone by looking.
const HIDDEN := ["swipe", "drag", "InputEventScreenDrag", "InputEventPanGesture",
	"InputEventMagnifyGesture"]

## AND WHAT A CONTROL MAY NOT DO. A button or a petal that means one thing
## tapped and another held is a control that lies about what it is, so the two
## files that own the round button and the ring may not read a duration or a
## second press at all.
const BANNED := ["long_press", "longpress", "long press", "double_tap",
	"double click", "doubleclick", "is_double_click", "hold_ms", "press_ms",
	"button_down", "button_up"]

const OURS := ["res://scripts/integration/oracle_surface.gd",
	"res://scripts/integration/reflect_oracle.gd"]

## THE COIN TOSS, and it is the ONE thing on this glass that is not a control.
## Exempt from BANNED and never from HIDDEN — and checked positively below.
const CAST_SRC := "res://scripts/integration/oracle_cast.gd"


func _tap_is_the_only_gesture() -> void:
	print("\n-- no swipe, no drag, no pinch; and no control that holds --")
	for p: String in (OURS + [CAST_SRC]):
		var src := FileAccess.get_file_as_string(p)
		_check(src != "", "%s is readable" % p)
		# COMMENTS ARE STRIPPED FIRST, because this file's own header has to be
		# able to SAY what it does not do.
		var code := ""
		for raw: String in src.split("\n"):
			var line := raw
			var hash_at := line.find("#")
			if hash_at >= 0:
				line = line.substr(0, hash_at)
			code += line + "\n"
		var low := code.to_lower()
		for word: String in HIDDEN:
			_check(not low.contains(word.to_lower()),
				"%s carries no `%s`" % [p.get_file(), word])
		if p == CAST_SRC:
			continue
		for word: String in BANNED:
			_check(not low.contains(word.to_lower()),
				"%s carries no `%s`" % [p.get_file(), word])
		# ...AND WHAT IT DOES READ: a touch going down, and nothing else.
		if p.ends_with("oracle_surface.gd"):
			_check(code.contains("InputEventScreenTouch"),
				"the surface reads a touch")
			_check(not code.contains("Timer"), "...and starts no clock on a press")
			# ONE FINGER, ONE EVENT (field, A22): Godot emulates a mouse from
			# touch, so one tap arrived twice and the ring opened and shut in
			# the same millisecond. The emulated event is marked `device == -1`,
			# and that mark is the whole fix - no timer, no gesture.
			_check(code.contains("Input.is_emulating_mouse_from_touch()")
					and code.contains("mb.device == -1"),
				"...and ignores the mouse Godot emulates from that same touch")
	# ── AND THE COIN TOSS READS NO DURATION AT ALL (v9 step 2) ───────────────
	#
	# A short tap used to mean yin, a held press yang and a second fast tap
	# "moving": three answers a thumb had to learn, two of them timed, and a
	# person who tapped a shade slowly cast a different figure than the one they
	# meant. Three coins answer all three questions at once, so the only clock
	# left in `cast.gd` is the one that throws an ABANDONED cast away.
	var cast_code := _code(FileAccess.get_file_as_string(CAST_SRC))
	for gone: String in ["YANG_MS", "MOVING_MS", "_marking", "_line_ms"]:
		_check(not cast_code.contains(gone),
			"a cast reads no duration: `%s` is gone" % gone)
	_check(Cast.TIMEOUT_MS > 0, "...and the one clock left throws away a cast nobody finished")
	_check(Cast.VALUES == [6, 7, 8, 9], "a throw is one of the four coin values")
	_check(Cast.COINS == 3, "...and three coins are what make them")
	_check(Cast.SOURCE_TAPS == "taps",
		"a record says a thumb made it, so a later caster is told apart by a field")


# ── 6. the switch ───────────────────────────────────────────────────────────


# ── 7. nothing else is on the glass ─────────────────────────────────────────


# ── 12. the dashboard is KEPT, and the bar is what opens it (v9 step 2) ────


# ── 8. the bottom slot is DERIVED from the cast above it ────────────────────


## THE FAKE IS GONE, AND SO IS THE EMPTY SEAM (owner, v8 m13, then v9 step 2).
##
## The bottom slot used to be six dashed lines labelled `future`, waiting for
## `q6_lattice.gd` to hand it a prediction through `set_future`. The owner's v9
## ruling replaced it with the thing a coin cast really has: THE SAME CAST WITH
## ITS MOVING LINES TURNED OVER, derived from the six throws by `cast.gd` and by
## nothing on this glass. With nothing moving it is the figure above it again,
## dimmed, and the word under it is `holds`.
func _the_bottom_slot_is_derived() -> void:
	print("\n-- the bottom slot is this cast turned over, not a prediction --")
	var src := FileAccess.get_file_as_string("res://scripts/integration/oracle_surface.gd")
	var code := _code(src)
	_check(not code.contains("set_future"), "there is no lattice seam left here")
	_check(not code.contains("future_known") and not code.contains("_future"),
		"...and nothing on this glass is called a future any more")
	_check(not code.contains("placeholder"),
		"and nothing on the glass has to be labelled a placeholder")
	# THE TWO SLOTS ARE DRAWN FROM ONE RECORD, and the derivation is `cast.gd`'s.
	_check(code.contains("Cast.lines_from(throws)")
			and code.contains("Cast.transformed_from(throws)"),
		"both figures are derived from the six throws by one file")
	_check(not code.contains("Hexagram.flip"),
		"...and this file turns no line over itself")

	var s = Surface.new()
	_check(not s.cast_known(), "a fresh surface knows no cast")
	_check(s.record().is_empty(), "...and holds no record")
	_check(s.get("_now") == [false, false, false, false, false, false]
			and s.get("_becomes") == [false, false, false, false, false, false],
		"...and both slots are ghosts")

	# A CAST WITH TWO MOVING LINES: 7 8 9 7 6 8 bottom-first is 55, and it walks
	# to 17 — the top figure with its two old lines turned over.
	s.show_cast(Cast.make_record("who", 1, null, [7, 8, 9, 7, 6, 8]))
	_check(s.cast_known(), "...until a cast lands on it")
	_check(s.get("_now") == [true, false, true, true, false, false],
		"the top slot is the six lines the throws make")
	_check(s.get("_becomes") == [true, false, false, true, true, false],
		"...and the bottom is the same lines with the moving ones turned over")
	_check(s.moves(), "...and this cast moves")
	_check(s.get("_now_moving") == [false, false, true, false, true, false],
		"...on the two old lines and no others")

	# A CAST WITH NOTHING MOVING HOLDS: the same figure again, and one word.
	s.show_cast(Cast.make_record("who", 1, null, [7, 8, 7, 8, 7, 8]))
	_check(not s.moves(), "a cast with no old lines moves nowhere")
	_check(s.get("_becomes") == s.get("_now"),
		"...so the bottom figure is the top one again")

	# AND AN EMPTY RECORD PUTS BOTH SLOTS BACK TO GHOSTS.
	s.show_cast({})
	_check(not s.cast_known(), "an empty record is a phone that has never cast")
	_check(not s.has_method("set_future"), "and no seam is left to predict with")
	_check(not s.has_method("set_past"), "...nor to feed the top slot on its own")
	s.free()

	# THE WORDS UNDER THE TWO FIGURES.
	_check(code.contains('var word := "now" if slot == SLOT_NOW else "becomes"'),
		"the two slots are worded `now` and `becomes`")
	_check(Surface.HOLDS == "holds", "...and a cast that moves nowhere says `holds`")
	_check(code.contains("WordsScript.pinyin_of") and code.contains("WordsScript.name_of"),
		"...with the figure's number, how it is said, and its name")

	_check(Surface.DASHES >= 3 and Surface.DASH_INK < 1.0,
		"an unknown line is drawn dashed, not solid")
	# ...AND DIM, AND NEUTRAL. Six dashes in the figures' own ink would read as a
	# cast figure with gaps in it; six dashes in a colour would read as a mood.
	var g: Color = Surface.GHOST
	var l: Color = Surface.LINE_COL
	_check(g.r < l.r and g.g < l.g and g.b < l.b, "and dimmer than a cast line")
	_check(g.a < 1.0, "...and not fully opaque")
	_check(maxf(maxf(g.r, g.g), g.b) - minf(minf(g.r, g.g), g.b) < 0.12,
		"...and neutral, so it carries no mood")
	# AND A FIGURE THAT HOLDS IS DIMMER THAN ONE THAT WAS CAST.
	var h: Color = Surface.HELD_COL
	_check(h.r < l.r and h.g < l.g and h.b < l.b,
		"a figure that holds is drawn dimmer than the cast above it")
	_the_moving_lines_are_marked()


# -- 12b. the moving lines carry a mark ---------------------------------------


## ── THE DEFECT THE FIELD FOUND (A22, 2026-09-12) ────────────────────────────
##
## The shot reads `now · 62 xiao guò` over `becomes · 46 shēng` — two different
## figures, so lines moved — and NOT ONE LINE on either block carried a mark. A
## cast in progress has always marked them (`_cast_face`); the two slots, which
## are the only place the cast survives, did not, so the record of a throw lost
## the one fact that makes the second figure follow from the first.
##
## THE LAW: one mark per moving line, on the row that moved, and NONE when
## nothing moves. Driven over [Surface.marks_of], which is the same list the
## glass draws from.
func _the_moving_lines_are_marked() -> void:
	print("
-- one mark per moving line, and none when nothing moves --")
	for c: Dictionary in _cases():
		var r := Surface.layout(c["view"] as Vector2, c["safe"] as Rect2,
			float(c["bar"]))
		var tag := "%dx%d" % [int((c["view"] as Vector2).x), int((c["view"] as Vector2).y)]
		# 7 8 9 7 6 8 bottom-first: two old lines, line 3 (a 9) and line 5 (a 6).
		var throws := [7, 8, 9, 7, 6, 8]
		var bits: Array = Cast.lines_from(throws)
		var moving: Array = Cast.moving_from(throws)
		for slot: String in ["now", "becomes"]:
			var box: Rect2 = r[slot]
			var marks := Surface.marks_of(box, bits, moving)
			_check(marks.size() == 2,
				"%s %s: two moving lines, two marks" % [tag, slot])
			var lines: Array = []
			for m: Dictionary in marks:
				lines.append(int(m["line"]))
				var at: Vector2 = m["at"]
				# THE MARK IS BESIDE THE LINE, never on it — outside the block's
				# right edge, so it can cover neither a line nor a yin gap.
				_check(at.x > box.end.x, "%s %s: the mark clears the figure" % [tag, slot])
				_check(at.x - box.end.x >= Surface.MARK_R,
					"%s %s: ...with air between them" % [tag, slot])
				# ...AND ON THE ROW THAT MOVED. Line 1 is the LOWEST row.
				var row := box.position.y + (6 - int(m["line"])) * (
					Surface.LINE_H + Surface.LINE_GAP)
				_check(is_equal_approx(at.y, row + Surface.LINE_H / 2.0),
					"%s %s: ...on the row line %d is drawn on" % [tag, slot, m["line"]])
				# AND IT IS INSIDE THE SAFE GLASS.
				var safe: Rect2 = r["safe"]
				_check(at.x + Surface.MARK_R <= safe.end.x,
					"%s %s: ...and inside the safe area" % [tag, slot])
			_check(lines == [3, 5], "%s %s: the marks are on lines 3 and 5" % [tag, slot])
		# A 9 IS FILLED AND A 6 IS HOLLOW — the classic notation, read off the
		# figure's own bits rather than off the throw.
		var now_marks := Surface.marks_of(r["now"] as Rect2, bits, moving)
		_check(bool(now_marks[0]["filled"]), "%s: the moving YANG line is a filled disc" % tag)
		_check(not bool(now_marks[1]["filled"]), "%s: ...and the moving YIN line a ring" % tag)

	# NOTHING MOVING, NOTHING MARKED.
	var rr := Surface.layout(A22, Rect2(), 0.0)
	var still := [7, 8, 7, 8, 7, 8]
	_check(Surface.marks_of(rr["now"] as Rect2, Cast.lines_from(still),
			Cast.moving_from(still)).is_empty(),
		"a cast that moves nowhere carries no mark at all")
	_check(Surface.marks_of(rr["now"] as Rect2, Surface.bits_of([]), []).is_empty(),
		"...and a slot nobody has cast carries none either")
	_check(Surface.marks_of(Rect2(), Cast.lines_from([9, 9, 9, 9, 9, 9]),
			Cast.moving_from([9, 9, 9, 9, 9, 9])).is_empty(),
		"...and an unfitted glass draws none")
	# SIX MOVING LINES ARE SIX MARKS.
	var all_moving := [9, 9, 6, 6, 9, 6]
	_check(Surface.marks_of(rr["now"] as Rect2, Cast.lines_from(all_moving),
			Cast.moving_from(all_moving)).size() == 6,
		"a cast where everything moves carries six marks")

	# AND THE GLASS DRAWS THAT LIST, both slots, the second one quieter.
	var code := _code(FileAccess.get_file_as_string("res://scripts/integration/oracle_surface.gd"))
	_check(code.contains("for m: Dictionary in marks_of(r, bits, moving)"),
		"the figure draws exactly the list `marks_of` returns")
	_check(code.contains("_now_moving)") and code.contains("_now_moving, true)"),
		"both slots are handed the moving lines, and the second one echoes")
	_check(Surface.MARK_ECHO > 0.0 and Surface.MARK_ECHO < 1.0,
		"the transformed figure's marks are dimmer, so the eye pairs the rows")


# -- 13. every tap resolves to exactly one target ----------------------------


## THE OWNER'S BUG (v9 step 1): a tap ANYWHERE was a cast tap, because the stage
## was the one thing on the glass that took a finger and it was the creature's
## whole band. So a person reading the ring threw lines by looking at it, and
## nothing else on the glass could ever be touched.
##
## The fix is arithmetic, and this is it driven at both phone sizes, with and
## without a cutout, with the bar's strip up and down: every point on the glass
## resolves to EXACTLY ONE of six targets, and the boundaries between them —
## ring edges, sector edges, the safe area — are driven from both sides.
func _every_tap_resolves_to_one_target() -> void:
	print("\n-- one tap, one target, and the geometry says which --")
	for c: Dictionary in _cases():
		var v: Vector2 = c["view"]
		var r := Surface.layout(v, c["safe"], c["bar"])
		var band: Rect2 = r["creature"]
		var rings := Mandala.rings_of(band)
		var tag := "%dx%d%s%s" % [int(v.x), int(v.y),
			" cutout" if (c["safe"] as Rect2).size.y > 0.0 else "",
			" tray" if float(c["bar"]) > 0.0 else ""]
		var centre: Vector2 = rings["centre"]
		var inner: float = rings["inner"]
		var outer: float = rings["outer"]
		var mid := (inner + outer) / 2.0

		# THE CREATURE'S DISC IS THE THROW, AND IT STOPS SHORT OF THE ARCS.
		# Field 2026-09-09: it used to reach the inner ring, which is the radius
		# `mandala.arcs_of` DRAWS the arcs at — so a tap on a lit arc threw a
		# coin instead of opening the need's card. The disc now ends a thumb
		# inside them, and the arc a person can see is inside the band that
		# opens its card, on both sides of the line.
		var body_r: float = rings["creature"]
		var body_edge := maxf(body_r, inner - Surface.NEED_PAD)
		_check(_is(Surface.hit_in(centre, r, rings), Surface.T_HEXY, 0),
			"%s: the middle of the ring is the creature" % tag)
		_check(_is(Surface.hit_in(centre + Vector2(0.0, body_edge - 1.0), r, rings),
			Surface.T_HEXY, 0), "%s: ...out to one pixel inside its own edge" % tag)
		_check(_is(Surface.hit_in(centre + Vector2(0.0, body_edge + 1.0), r, rings),
			Surface.T_NEED, 1), "%s: ...and one pixel further out is a need" % tag)
		# AND THE ARC ITSELF IS A NEED, which is the whole of the fix: the mark
		# on the glass and the target under it are the same ring.
		_check(_is(Surface.hit_in(centre + Vector2(0.0, inner), r, rings),
			Surface.T_NEED, 1), "%s: the arc's own radius is its need" % tag)

		# THE TWO RINGS, AND THE GLASS OUTSIDE THEM.
		_check(String(Surface.hit_in(centre + Vector2(0.0, mid - 1.0), r,
			rings)["target"]) == Surface.T_NEED,
			"%s: the inner band is the need arcs" % tag)
		_check(String(Surface.hit_in(centre + Vector2(0.0, mid + 1.0), r,
			rings)["target"]) == Surface.T_DRIVER,
			"%s: and the outer band is the driver dots" % tag)
		_check(String(Surface.hit_in(centre + Vector2(0.0, outer), r,
			rings)["target"]) == Surface.T_DRIVER,
			"%s: the dots themselves answer" % tag)
		var beyond := centre + Vector2(0.0, outer + Surface.DRIVER_PAD + 2.0)
		if band.has_point(beyond):
			_check(_is(Surface.hit_in(beyond, r, rings), Surface.T_MISS, -1),
				"%s: and the glass outside the ring is a miss" % tag)

		# THE SIX SECTORS, CLOCKWISE FROM THE BOTTOM IN LINE ORDER — the same
		# clock the mandala winds, so a dot and the sector that answers it can
		# never drift apart.
		var dots: Array = Mandala.dots_of(rings)
		for i in 6:
			var dot: Dictionary = dots[i]
			_check(_is(Surface.hit_in(dot["centre"], r, rings), Surface.T_DRIVER,
				i + 1), "%s: the %s dot answers as line %d"
				% [tag, String(dot["word"]), i + 1])
			var a := deg_to_rad(90.0 + 60.0 * float(i))
			var arc_at := centre + Vector2(cos(a), sin(a)) * ((inner + mid) / 2.0)
			_check(_is(Surface.hit_in(arc_at, r, rings), Surface.T_NEED, i + 1),
				"%s: the %s arc answers as line %d"
				% [tag, String(Mandala.NEEDS[i]), i + 1])
			# A SECTOR EDGE BELONGS TO THE HIGHER LINE — one rule rather than
			# six overlaps, and it is driven from both sides of the seam.
			var edge := deg_to_rad(90.0 + 60.0 * float(i) + 30.0)
			var dir := Vector2(cos(edge), sin(edge))
			var over := centre + dir.rotated(0.004) * outer
			var under := centre + dir.rotated(-0.004) * outer
			var higher := (i + 2) if i < 5 else 1
			_check(int(Surface.hit_in(over, r, rings)["index"]) == higher,
				"%s: past the edge of line %d is line %d" % [tag, i + 1, higher])
			_check(int(Surface.hit_in(under, r, rings)["index"]) == i + 1,
				"%s: and short of it is still line %d" % [tag, i + 1])

		# THE TWO SLOTS, AND THE STRIP THE BAR STANDS ON.
		_check(_is(Surface.hit_in((r["now"] as Rect2).get_center(), r, rings),
			Surface.T_READING, Surface.SLOT_NOW),
			"%s: the top figure is the reading above" % tag)
		_check(_is(Surface.hit_in((r["becomes"] as Rect2).get_center(), r, rings),
			Surface.T_READING, Surface.SLOT_BECOMES),
			"%s: the bottom figure is the reading below" % tag)
		var bar: Rect2 = r["bar"]
		if float(c["bar"]) > 0.0:
			_check(_is(Surface.hit_in(bar.get_center(), r, rings), Surface.T_BAR, -1),
				"%s: the bar's own strip is the bar's" % tag)
			_check(not bar.intersects(r["becomes"] as Rect2),
				"%s: ...and it never overlaps the figure above it" % tag)
		else:
			_check(bar.size.y <= 0.0, "%s: no bar, no strip" % tag)

		# AND EVERYWHERE ELSE IS A MISS.
		_check(_is(Surface.hit_in(Vector2(2.0, 2.0), r, rings), Surface.T_MISS, -1),
			"%s: the corner of the glass is a miss" % tag)
		_check(_is(Surface.hit_in(Vector2(v.x - 2.0,
			(r["now"] as Rect2).get_center().y), r, rings), Surface.T_MISS, -1),
			"%s: ...and so is the glass beside the top figure" % tag)
		# THE SAFE AREA: a point under a cutout is off the surface, and is a
		# miss rather than the nearest thing to it.
		if (c["safe"] as Rect2).size.y > 0.0:
			_check(_is(Surface.hit_in(Vector2(v.x / 2.0, 4.0), r, rings),
				Surface.T_MISS, -1), "%s: a tap under the cutout is a miss" % tag)

	# A GLASS NOBODY HAS LAID OUT ANSWERS HONESTLY, and never with a target.
	_check(_is(Surface.hit_in(Vector2(10.0, 10.0), {}, {}), Surface.T_MISS, -1),
		"an unfitted glass is all miss")
	# THE SECTOR ARITHMETIC ON ITS OWN, at the four points of the compass.
	var o := Vector2(100.0, 100.0)
	_check(Surface.sector_of(o, o + Vector2(0.0, 50.0)) == 1, "six o'clock is line 1")
	_check(Surface.sector_of(o, o + Vector2(-50.0, 0.0)) == 3, "nine o'clock is line 3")
	_check(Surface.sector_of(o, o + Vector2(0.0, -50.0)) == 4, "twelve o'clock is line 4")
	_check(Surface.sector_of(o, o + Vector2(50.0, 0.0)) == 6, "three o'clock is line 6")
	# THE SIX TARGETS ARE SIX WORDS, and no two of them are the same word.
	var seen: Dictionary = {}
	for word: String in [Surface.T_HEXY, Surface.T_NEED, Surface.T_DRIVER,
			Surface.T_READING, Surface.T_BAR, Surface.T_MISS]:
		seen[word] = true
	_check(seen.size() == 6, "six targets, six words")


func _is(got: Dictionary, target: String, index: int) -> bool:
	return String(got.get("target", "")) == target \
		and int(got.get("index", -99)) == index


# -- 14. and only that target reacts -----------------------------------------


## THE OTHER HALF OF THE RULING: the map naming a target is worth nothing if two
## of them still answer. Driven as the events a phone really delivers, on the
## real node, with the cast machine watching.
func _the_map_answers_a_real_finger() -> void:
	print("\n-- and only the thing under the finger reacts --")
	var s = Surface.new()
	s.show_surface(true)
	s.fit(A22, _safe_of(A22), 0.0)
	var stage := s.get_node("Stage") as Control
	var r := s.rects()
	var rings: Dictionary = s.mandala.rings()
	var centre: Vector2 = rings["centre"]
	var inner: float = rings["inner"]
	var outer: float = rings["outer"]

	# A TAP ON A NEED ARC OPENS THAT NEED'S CARD, AND THROWS NOTHING.
	_tap_at(stage, centre + Vector2(0.0, (inner + (inner + outer) / 2.0) / 2.0))
	_check(s.cast.drawn() == 0, "a tap on the ring throws no line")
	var card: Dictionary = s.card()
	_check(String(card.get("kind", "")) == Surface.T_NEED,
		"...it opens the need's own card")
	_check(String(card.get("title", "")) == "body",
		"...named for the need that was touched: %s" % str(card.get("title", "")))
	_check(String(card.get("note", "")) != "", "...with one line about it")

	# A TAP ON A DRIVER DOT OPENS THAT DRIVER'S CARD.
	var dots: Array = Mandala.dots_of(rings)
	_tap_at(stage, (dots[2] as Dictionary)["centre"])
	_check(String(s.card().get("kind", "")) == Surface.T_DRIVER,
		"a tap on a dot opens the driver's card")
	_check(String(s.card().get("title", "")) == "seen",
		"...named for the dot that was touched")
	_check(s.cast.drawn() == 0, "...and still throws nothing")

	# A TAP ON A HEXAGRAM OPENS A READING CARD — and says so honestly while
	# nobody has cast anything.
	_tap_at(stage, (r["now"] as Rect2).get_center())
	_check(String(s.card().get("kind", "")) == Surface.T_READING,
		"a tap on the top figure opens a reading")
	_check(String(s.card().get("title", "")) == "now",
		"...which says the slot's own word while the slot is empty")
	# 7 8 9 7 6 8 is 55, and its moving lines are 3 and 5.
	s.show_cast(Cast.make_record("who", 1, null, [7, 8, 9, 7, 6, 8]))
	_tap_at(stage, (r["now"] as Rect2).get_center())
	var reading: Dictionary = s.card()
	_check(String(reading.get("title", "")).begins_with("55 "),
		"...and the figure's number once one is cast: %s"
		% str(reading.get("title", "")))
	_check(String(reading.get("title", "")).contains("fēng"),
		"...how the name is said")
	_check(String(reading.get("title", "")).contains("Abundance"),
		"...and what it is called")
	_check(String(reading.get("note", "")) == "moving: 3, 5",
		"...with the moving lines listed: %s" % str(reading.get("note", "")))

	# EMPTY GLASS CLOSES THE CARD AND DOES NOTHING ELSE.
	_tap_at(stage, Vector2(4.0, A22.y / 2.0))
	_check(s.card().is_empty(), "a tap on empty glass closes the card")
	_check(s.cast.drawn() == 0, "...and throws nothing")

	# AND THE CREATURE IS STILL THE THROW.
	_tap_at(stage, centre)
	_check(s.cast.drawn() == 1, "a tap on the creature throws one line")
	_check(s.card().is_empty(), "...and opens no card")

	# A FINGER THAT WANDERS OFF ITS TARGET DID NOTHING AT ALL.
	var before: int = s.cast.drawn()
	var down := InputEventScreenTouch.new()
	down.pressed = true
	down.position = centre
	stage.gui_input.emit(down)
	var up := InputEventScreenTouch.new()
	up.pressed = false
	up.position = Vector2(4.0, 4.0)
	stage.gui_input.emit(up)
	_check(s.cast.drawn() == before, "a finger that wandered off throws nothing")
	# ...AND IT LEFT NO HALF-PRESS BEHIND. The next whole tap on the creature is
	# read as a whole gesture rather than as the tail of the one that wandered.
	_tap_at(stage, centre)
	_check(s.cast.drawn() == before + 1,
		"...and the next whole tap is a whole throw")
	s.free()


# -- 15. and the card INFORMS (v9 step 3) ------------------------------------


## THE RULING: the word on the glass is a label, the CARD is where the sentence
## lives. Driven on the real node with a FAKE snapshot, so the `now` line is a
## known number rather than whatever a headless machine's sensors answer.
func _the_card_informs() -> void:
	print("\n-- the card is where the sentence lives --")
	var s = Surface.new()
	s.show_surface(true)
	s.fit(A22, _safe_of(A22), 0.0)
	var stage := s.get_node("Stage") as Control
	var rings: Dictionary = s.mandala.rings()
	var centre: Vector2 = rings["centre"]
	var inner: float = rings["inner"]
	var outer: float = rings["outer"]

	# ── THE ONE SNAPSHOT, AND IT IS INVENTED HERE ───────────────────────────
	# `body` is 72% full; `radar` has an add-on and is quiet (DIM); `vision` has
	# no add-on at all (HOLLOW). Three different answers so no branch is missed.
	s.show_snapshot({
		"needs": {"body": 0.72, "food": 0.0, "breath": 0.4, "rest": 0.5,
			"focus": 0.9, "connection": 0.1},
		"senses": {
			"motion": {"plugin": true, "reading": "still", "live": false,
				"screen": true},
			"vision": {"plugin": false, "reading": "off", "live": false},
			"audio": {"plugin": true, "reading": "listening", "live": true},
			"radar": {"plugin": true, "reading": "0 peers", "live": false},
			"clock": {"plugin": true, "reading": "0 ms", "live": false},
		},
	})

	# A NEED CARD: the three sentences, then the live level as a percent.
	_tap_at(stage, centre + Vector2(0.0, (inner + (inner + outer) / 2.0) / 2.0))
	var card: Dictionary = s.card()
	_check(String(card.get("title", "")) == "body", "the need card is named `body`")
	var lines: Array = card.get("lines", [])
	_check(lines.size() == 3, "...and carries three labelled lines")
	_check(String(lines[0]).begins_with("what:"), "...`what` first")
	_check(String(lines[1]).begins_with("fed by:"), "...then `fed by`")
	_check(String(lines[2]).begins_with("changes:"), "...then `changes`")
	_check(String(lines[1]).contains("motion"),
		"...and `fed by` names the organ the code really feeds it from: %s"
		% str(lines[1]))
	_check(String(card.get("note", "")) == "now: 72%",
		"...and the `now` line is the snapshot's own level: %s"
		% str(card.get("note", "")))
	_check(String(card.get("legend", "")) == "",
		"a NEED card carries no legend — an arc has a level, not a state")
	_check(s.card_body().size() == 4,
		"four lines under the title: three sentences and `now`")

	# A DRIVER CARD: the legend, the three sentences, then state and reading.
	var dots: Array = Mandala.dots_of(rings)
	_tap_at(stage, (dots[4] as Dictionary)["centre"])
	card = s.card()
	_check(String(card.get("title", "")) == "met", "the driver card is named `met`")
	_check(String(card.get("legend", "")) == Words.LEGEND,
		"...and a DRIVER card carries the legend")
	_check(String(card.get("note", "")) == "now: dim - 0 peers",
		"...its state and the organ's own reading: %s" % str(card.get("note", "")))
	_check(String((card.get("lines", []) as Array)[1]).contains("radar"),
		"...and `fed by` names the radar organ")
	_check(s.card_body().size() == 5,
		"five lines under a driver's title: legend, three sentences, `now`")
	_check(String(s.card_body()[0]) == Words.LEGEND, "the legend is the top line")

	# A DOT WITH NO ADD-ON SAYS HOLLOW, out of the same snapshot.
	_tap_at(stage, (dots[2] as Dictionary)["centre"])
	_check(String(s.card().get("note", "")).contains(Mandala.HOLLOW),
		"a dot with no add-on on this phone reads hollow: %s"
		% str(s.card().get("note", "")))

	# ── `[ close ]` IS A REAL TARGET, AND THE REST OF THE CARD IS NOT ───────
	var close: Rect2 = s.card_close_rect()
	_check(close.size.y > 0.0, "an open card has a `[ close ]` band")
	_check(s.card_rect().has_point(close.get_center()),
		"...and it is inside the card")
	# A thumb resting on the WORDS does not lose the card.
	_tap_at(stage, s.card_rect().position + Vector2(8.0, 8.0))
	_check(not s.card().is_empty(),
		"a tap on the card's words keeps the card up")
	_check(s.cast.drawn() == 0, "...and throws nothing through it")
	_tap_at(stage, close.get_center())
	_check(s.card().is_empty(), "`[ close ]` takes the card down")
	_check(s.cast.drawn() == 0, "...and still throws nothing")

	# AND THE PANEL IS NOT A TARGET WHEN THERE IS NO CARD.
	_check(s.card_rect().size.y == 0.0, "no card is no panel and no close band")
	_check(s.card_close_rect().size.y == 0.0, "...and nothing to press on it")
	s.free()


## One tap, down and up in the same place, as a phone delivers it.
func _tap_at(stage: Control, at: Vector2) -> void:
	var down := InputEventScreenTouch.new()
	down.pressed = true
	down.position = at
	stage.gui_input.emit(down)
	var up := InputEventScreenTouch.new()
	up.pressed = false
	up.position = at
	stage.gui_input.emit(up)
