extends CanvasLayer
## THE V9 SURFACE — one glass, read downward, and a mandala around the creature.
##
## The owner's v9 ruling, and it is the whole inventory of this glass:
##
##   now      a hexagram at the top    — the figure the last cast threw
##   present  the character, centred, INSIDE A MANDALA (`scripts/shell/mandala.gd`)
##            — six arcs for the six needs, six dots for the six things that feed
##              them, and the 3D tensegrity body still standing in the middle of
##              them, only smaller
##   becomes  a hexagram at the bottom — THE SAME CAST WITH ITS MOVING LINES
##              TURNED OVER. It is not a prediction and nothing has to compute
##              it: `cast.transformed_from` derives it from the six throws, and
##              when nothing is moving it is the same figure again, drawn dim and
##              labelled `holds`.
##
## ── WHAT V9 TOOK OFF THIS GLASS ─────────────────────────────────────────────
##
## The round button, the ring of six petals, the `[ inside ]` centre and the
## `no add-on yet` card are GONE. They were the v8 way to reach the six organs
## and the dashboard, and step 2 replaced all of it with a FLOATING BAR —
## `scripts/shell/floating_bar.gd`, which is a separate CanvasLayer the wiring
## raises beside this one and NOT a child of this file. That separation is the
## point: this surface goes on being three figures and a mandala, with one thing
## on it a finger can touch, and the controls live on their own glass above it.
## The dashboard is not deleted either — it is the settings page the bar's `⚙`
## opens, through `oracle_wiring.open_inside()`.
##
## ── WHY THE ARITHMETIC IS STATIC AND THE NODES ARE NOT ──────────────────────
##
## Same bargain `visitor_stage.glass_rect` struck: every rect on this surface
## falls out of [layout], a pure function of a viewport size, a safe area and
## the bar's height. `tests/oracle_surface_smoke.gd` lays the whole thing out at
## 904x2316 and at 1080x2400, with and without a safe-area cutout, and asserts
## nothing overlaps — without a window, without a phone.
##
## ── EVERY CONTROL ON THIS GLASS IS ONE TAP (owner's ruling, 2026-08-23) ─────
##
## "no hidden, tapping or anything else, only explicit and visible controls"
## (`scripts/ui/control_bar.gd:1-12`). ONE TAP IS STILL THE WHOLE VOCABULARY —
## no hold that means something else, no swipe, no pinch — and what changed in
## v9 step 1 is only WHICH THING a tap lands on.
##
## THE STAGE IS THE WHOLE GLASS NOW, and [hit] is what a tap MEANS. It used to be
## the creature's band alone, and every tap anywhere in that band was a cast tap:
## a person reading the ring threw lines by looking at it, and no other mark on
## the glass could ever be touched, because the one target had already eaten the
## event. Now every point resolves by geometry to exactly one target — the
## creature's disc, a need arc, a driver dot, one of the two figures, the bar's
## own strip, or a miss — and only that target reacts. The mandala under the
## stage still takes no touch of its own (`MOUSE_FILTER_IGNORE`): it is a drawing
## and the map is what reads it.
##
## ── AND THE CHARACTER IS NOT A CONTROL, IT IS THE COIN (step 2) ─────────────
##
## Casting a hexagram on the creature is a coin toss rather than a button press:
## a toss has two faces and a way to say "and this one is turning", and there is
## no button on this surface to say them with. So the STAGE — and only the stage
## — reads three things, and all three are written down in
## `scripts/oracle/cast.gd` with their thresholds and their reasons:
##
##   a short tap        yin, a broken line
##   a press held down  yang, a solid line              (>= Cast.YANG_MS)
##   a second fast tap  the line just drawn is MOVING   (<= Cast.MOVING_MS)
##
## NOTHING IS HIDDEN BY THAT. Every line appears on the stage the instant it is
## made, every one is printed to the log as it lands, the six ghosts show what a
## cast still owes, and a cast nobody finishes is thrown away whole. The suite
## still greps this file for a swipe, a drag and a pinch, which are the gestures
## the ruling is actually about — a gesture with nothing on the glass to show
## for it.
##
## ── SAFE AREA, BECAUSE A HEXAGRAM UNDER A CUTOUT IS FIVE LINES ──────────────
##
## `DisplayServer.get_display_safe_area()` is in SCREEN pixels; the viewport is
## in viewport pixels, and on these two phones they are the same because the app
## is full-screen at native resolution. The intersection with the viewport rect
## is taken anyway ([safe_rect]) so a desktop window — where the safe area is
## the whole DESKTOP and much bigger than the window — cannot push the past
## figure off the top of a test run.

const Cast := preload("res://scripts/integration/oracle_cast.gd")
const MandalaScript := preload("res://scripts/integration/mandala.gd")
## THE SENTENCE BEHIND THE WORD (v9 step 3). The ring draws one word per mark;
## this table is what that word MEANS, what feeds it and what it does to Hexy,
## every string of it read off `creature.gd` and the organs that feed it. Pure
## and static — no node, no snapshot.
const WordsTable := preload("res://scripts/integration/mandala_words.gd")
const WordsScript := preload("res://scripts/logic/voice/reading_words.gd")

## ── THE LAYER ───────────────────────────────────────────────────────────────
## The map is written down once in `scripts/ui/overlay_stack.gd`: 15 the bar,
## 16 the radar dial, 18 the ask sheet, 20 the workshop. SEVENTEEN puts this
## surface over the dial (which is the prototype's own overlay) and UNDER the
## ask sheet and the workshop, both of which are modal and must stay on top.
const LAYER := 17

## The hexagram slots. Six lines, each LINE_H tall with LINE_GAP between, so
## the block is a knowable height before anything is drawn.
const LINE_H := 10.0
const LINE_GAP := 12.0
const HEX_W := 260.0
## The gap in a yin line, as a fraction of its width.
const YIN_GAP := 0.18
## Room under each figure for its ONE LINE — `now · 21 shi he · Biting Through`,
## and the same for `becomes`. The number and the name are what a person needs to
## look a figure up, and a slot nobody has filled says only its own word.
const CAPTION_H := 34.0
## Breathing room between the three bands.
const BAND_GAP := 28.0
## The margin the whole surface keeps inside the safe area.
const EDGE := 24.0

const BG := Color(0.05, 0.08, 0.09, 0.92)
const EDGE_COL := Color(0.30, 0.52, 0.48, 0.55)
const LINE_COL := Color(0.78, 0.86, 0.82)
const DIM := Color(0.58, 0.66, 0.64)
const LIT := Color(0.92, 0.97, 0.95)

## Where the switch is remembered. A SIBLING of `user://consents.json` rather
## than a fifth key inside it: the four consents are four booleans about what
## the creature may sense (`scripts/consents.gd` says so in its own header, and
## says they never go on the wire), and which surface a person prefers is not
## one of those. Two files, two meanings.
const PATH := "user://surface.cfg"
const SECTION := "surface"
const KEY := "oracle"

## WHAT A PHONE THAT HAS NEVER ANSWERED SHOWS. See [remembered].
const DEFAULT_ORACLE := true

static var _path := PATH


## Point the store somewhere else. The suite writes into `user://` under a
## headless run and must not stamp on a real phone's answer.
static func set_path(p: String) -> void:
	_path = p if p != "" else PATH


static func path() -> String:
	return _path


## THE SWITCH, AS THIS PHONE LAST LEFT IT. Default ORACLE (owner, v8 step 1):
## the oracle surface is the door you walk in through, so a fresh install shows
## past / mandala / future and nothing else.
##
## A PHONE THAT HAS ANSWERED IS STILL OBEYED. The default only decides what a
## file with no key in it means; a person who chose classic yesterday wrote
## `false` and comes back to classic, which is the whole reason this is a
## stored boolean and not a build flag.
static func remembered() -> bool:
	var cfg := ConfigFile.new()
	if cfg.load(_path) != OK:
		return DEFAULT_ORACLE
	return bool(cfg.get_value(SECTION, KEY, DEFAULT_ORACLE))


static func remember(on: bool) -> bool:
	var cfg := ConfigFile.new()
	cfg.load(_path)  # keep whatever else a later step puts in this file
	cfg.set_value(SECTION, KEY, on)
	return cfg.save(_path) == OK


## ── THE ADD-ONS, IN THE SAME FILE AND A SECTION OF THEIR OWN (v9 step 2) ────
##
## The settings page carries one switch per organ plugin this phone really has,
## and the answer has to survive a launch for the reason `consents.gd` gives at
## length: a switch a person turns OFF and finds ON again next morning is not a
## switch, it is a suggestion. It is NOT a fifth consent — a consent is
## permission to sense, and this is whether an add-on is used at all — so it
## lives beside the surface switch rather than in `user://consents.json`, in the
## file this header already promised a later step could write into.
##
## ON is the default, because an add-on a phone HAS is an add-on it uses until
## somebody says otherwise; only the stored NO changes anything.
const ADDONS := "addons"
const DEFAULT_ADDON := true


static func addon_on(organ: String) -> bool:
	var cfg := ConfigFile.new()
	if cfg.load(_path) != OK:
		return DEFAULT_ADDON
	return bool(cfg.get_value(ADDONS, organ, DEFAULT_ADDON))


static func remember_addon(organ: String, on: bool) -> bool:
	var cfg := ConfigFile.new()
	cfg.load(_path)
	cfg.set_value(ADDONS, organ, on)
	return cfg.save(_path) == OK


# ── the arithmetic, with no nodes in it ─────────────────────────────────────


## THE SAFE GLASS. The display's safe area, clipped to the viewport we actually
## draw in. A zero or absent safe area means "the whole viewport", which is what
## a desktop and the headless rig both report.
static func safe_rect(view: Vector2, safe: Rect2) -> Rect2:
	var whole := Rect2(Vector2.ZERO, view)
	if safe.size.x <= 0.0 or safe.size.y <= 0.0:
		return whole
	var r := whole.intersection(safe)
	return whole if r.size.x <= 0.0 or r.size.y <= 0.0 else r


## THE WHOLE SURFACE, as four rects. `bar_h` is whatever the classic bar still
## occupies under this surface — zero once the door band is down, which is the
## normal oracle state.
##
## Keys: `safe`, `now`, `creature`, `becomes` and `bar` — the strip the floating
## bar stands on, which nothing here draws and [hit_in] needs. The button and its
## centre went with the ring (v9); a control does not creep back as a sixth key.
static func layout(view: Vector2, safe: Rect2, bar_h: float) -> Dictionary:
	var s := safe_rect(view, safe)
	var hex_h := LINE_H * 6.0 + LINE_GAP * 5.0
	var block := hex_h + CAPTION_H
	var w := minf(HEX_W, s.size.x - EDGE * 2.0)
	var cx := s.position.x + s.size.x / 2.0

	var floor_y := s.end.y - EDGE - maxf(0.0, bar_h)
	var now := Rect2(Vector2(cx - w / 2.0, s.position.y + EDGE),
		Vector2(w, block))
	var becomes := Rect2(Vector2(cx - w / 2.0, floor_y - block), Vector2(w, block))
	var top := now.end.y + BAND_GAP
	var bottom := becomes.position.y - BAND_GAP
	var creature := Rect2(Vector2(s.position.x, top),
		Vector2(s.size.x, maxf(0.0, bottom - top)))
	# THE BAR'S OWN BAND, AS A RECT NOBODY DRAWS. The floating bar is a separate
	# layer and this file has never heard of it; what it needs is the STRIP that
	# bar occupies, so a tap that lands there resolves to the bar rather than to
	# the glass. `bar_h` is the number the wiring already hands in for the floor.
	var band := maxf(0.0, bar_h)
	var bar := Rect2(Vector2(s.position.x, s.end.y - band), Vector2(s.size.x, band))
	return {"safe": s, "now": now, "creature": creature, "becomes": becomes,
		"bar": bar}


## The six bits of a figure as an array of six bools, bottom line first.
static func bits_of(lines: Array) -> Array:
	var out: Array = []
	for i in 6:
		out.append(i < lines.size() and bool(lines[i]))
	return out


## ── THE HIT MAP — ONE TAP, ONE TARGET (owner, v9 step 1) ────────────────────
##
## THE DEFECT IT CLOSES. The Stage used to be the creature's whole band and the
## only thing on this glass that took a finger, so every tap that landed
## anywhere in that band — on an arc, on a driver dot, on empty glass beside the
## body — was a CAST TAP. A person reading the ring threw lines by looking at
## it. Worse, nothing else on the glass could ever be touched, because the one
## target had already eaten the event.
##
## SO EVERY TAP IS RESOLVED BY GEOMETRY, ONCE, TO EXACTLY ONE TARGET, and only
## that target reacts. Reading outward from the middle of the ring, and top to
## bottom on the glass:
##
##   [T_BAR]      the strip the floating bar stands on — its own controls
##                answer it, and this file does nothing but name it
##   [T_HEXY]     the creature's disc, radius = the INNER ring radius: one THROW
##   [T_NEED]     the inner ring band — one of six need arcs, by sector
##   [T_DRIVER]   the outer ring — one of six driver dots, by the same sector
##   [T_READING]  the top or the bottom hexagram slot
##   [T_MISS]     anywhere else: it closes an open card, and otherwise nothing
##
## `index` is the line number 1..6 for a need or a driver, 0 for the top slot
## and 1 for the bottom one, and -1 for a miss and for the bar.
##
## THE SECTORS ARE THE MANDALA'S OWN. Clockwise from the bottom in line order,
## 60° each, centred on `90° + 60°·(line - 1)` in screen degrees — the very
## angles `mandala.dots_of` and `mandala.arcs_of` place their marks at, so a dot
## a thumb aims at and the sector that answers cannot drift apart. A sector edge
## belongs to the HIGHER line, which is one rule rather than six overlaps.
##
## IT IS PURE ARITHMETIC over a layout, a ring and a point, so the whole map —
## every target and every boundary — is driven at both phone sizes with no
## window and no phone (`tests/oracle_surface_smoke.gd`).
const T_HEXY := "hexy"
const T_NEED := "need"
const T_DRIVER := "driver"
const T_READING := "reading"
const T_BAR := "bar"
const T_MISS := "glass"

## The two slots, by index.
const SLOT_NOW := 0
const SLOT_BECOMES := 1

## WHERE ONE RING STOPS AND THE NEXT BEGINS. The need band runs from the inner
## radius out to half way to the dots; the driver band is the rest of it, plus
## a thumb's worth of glass outside the dots themselves so a dot drawn at
## `DOT_R` can still be hit by a finger that is wider than it.
const DRIVER_PAD := 26.0
## ── AND THE ARC IS INSIDE ITS OWN BAND (field 2026-09-09) ───────────────────
##
## `mandala.arcs_of` draws every need arc AT `rings["inner"]` — and the need
## band used to BEGIN at that same radius, so the drawn arc lay exactly on the
## line between the creature's disc and the need. Half of an arc's own pixels,
## plus every pixel of finger either side of them, resolved to [T_HEXY]: on the
## A22 a tap on the lit arc threw a coin instead of opening the need's card.
##
## So the boundary moves IN by a thumb's worth of glass and the need band
## straddles the arc it is the target for. The creature keeps a disc far wider
## than its body (`mandala.CREATURE_RATIO` is 0.62 of this radius), so nothing
## is taken from the cast that a finger was ever aiming at.
const NEED_PAD := 26.0


## ONE TAP, ONE TARGET. `rects` is [layout]'s answer, `rings` is
## `mandala.rings_of` on the same creature band, `pos` is in viewport pixels.
##
## Returns `{target, index}` and never anything else; an empty layout is a glass
## nobody has fitted yet and every point on it is a miss.
static func hit_in(pos: Vector2, rects: Dictionary, rings: Dictionary) -> Dictionary:
	if rects.is_empty():
		return {"target": T_MISS, "index": -1}
	# THE BAR IS ASKED FIRST, because it is the band that stands OVER this glass
	# and a target under a control is not a target.
	var bar: Rect2 = rects.get("bar", Rect2())
	if bar.size.y > 0.0 and bar.has_point(pos):
		return {"target": T_BAR, "index": -1}
	if not rings.is_empty():
		var c: Vector2 = rings["centre"]
		var d := pos.distance_to(c)
		var inner := float(rings["inner"])
		var outer := float(rings["outer"])
		# The creature's disc stops short of the arcs — see [NEED_PAD]. It never
		# shrinks past the body itself, which is what `creature` measures.
		var body: float = float(rings.get("creature", inner))
		if d <= maxf(body, inner - NEED_PAD):
			return {"target": T_HEXY, "index": 0}
		var mid := (inner + outer) / 2.0
		if d <= mid:
			return {"target": T_NEED, "index": sector_of(c, pos)}
		if d <= outer + DRIVER_PAD:
			return {"target": T_DRIVER, "index": sector_of(c, pos)}
	for slot: Array in [["now", SLOT_NOW], ["becomes", SLOT_BECOMES]]:
		var r: Rect2 = rects.get(String(slot[0]), Rect2())
		if r.size.y > 0.0 and r.has_point(pos):
			return {"target": T_READING, "index": int(slot[1])}
	return {"target": T_MISS, "index": -1}


## WHICH OF THE SIX SECTORS A POINT FALLS IN, 1..6 in line order, clockwise from
## the bottom. Screen y points DOWN, so arithmetically forward IS clockwise and
## 90° is six o'clock — the same clock `mandala.dots_of` winds.
static func sector_of(centre: Vector2, pos: Vector2) -> int:
	var deg := rad_to_deg((pos - centre).angle())
	# Half a sector is taken off first so line 1's sector is CENTRED on the
	# bottom rather than starting there.
	return int(floor(fposmod(deg - 90.0 + 30.0, 360.0) / 60.0)) + 1


## THE SAME MAP, ON THE GLASS AS IT STANDS. One implementation: this is the
## static one asked about the rects this surface was last fitted to.
func hit(pos: Vector2) -> Dictionary:
	var rings: Dictionary = mandala.rings() if mandala != null else {}
	return hit_in(pos, _rect, rings)


## ── THE BOTTOM SLOT IS DERIVED, AND THERE IS NO LATTICE SEAM LEFT ──────────
##
## This file used to draw the bottom figure as a DASHED, empty prediction that
## `scripts/oracle/q6_lattice.gd` would one day fill through a `set_future`
## seam. The owner's v9 ruling replaced that with the thing a coin cast really
## has: the SAME cast with its moving lines turned over. It is not a forecast, it
## needs nobody's votes, and it is derived by `cast.transformed_from` out of the
## six throws — so there is no arithmetic in this file that could invent a figure
## and no empty seam waiting to be filled with one.


# ── the surface ─────────────────────────────────────────────────────────────

var _skin: Control = null
## The creature's band, as a thumb target. See the note in `_init`.
var _stage: Control = null
## THE MANDALA — the drawing of what the creature knows, around the character.
## Public so the wiring can hand it a snapshot and read its radii; it is a
## drawing and holds no state of its own but the last snapshot it was given.
var mandala = null
## THE CAST IN PROGRESS, and the last one kept. Headless and testable on its own
## (`scripts/oracle/cast.gd`); this file gives it a rect to be tapped on and six
## rows of pixels to appear in.
var cast = Cast.new()
var _up := false
var _rect := {}
## THE LAST CAST THIS GLASS WAS SHOWN, and the two figures derived from it. A
## phone that has never thrown one shows six ghosts in both slots, labelled `now`
## and `becomes` — six flat lines would be a legible claim that somebody once
## cast Kūn, which is a lie about a divination.
var _record := {}
var _now := [false, false, false, false, false, false]
var _now_moving := [false, false, false, false, false, false]
var _becomes := [false, false, false, false, false, false]
var _known := false
## THE ONE CARD, AND THERE IS NEVER A SECOND. `{}` is no card at all; otherwise
## `{kind, title, note}` — the element's own name, and one line about it. It is
## DRAWN on the skin rather than built as a node, so the inventory of this glass
## is still three children and nothing on it is a Label or a Button.
var _card := {}
var _font: Font = null


func _init() -> void:
	name = "OracleSurface"
	layer = LAYER
	visible = false

	# ── THE MANDALA IS THE FIRST CHILD, AND UNDER EVERYTHING ────────────────
	#
	# Tree order is draw order, so the ring is painted first and the figures,
	# and the six big rows of a cast in progress, land ON TOP of it. A cast is
	# the thing a thumb is making and must never be behind a decoration.
	mandala = MandalaScript.new()
	add_child(mandala)

	_skin = Control.new()
	_skin.name = "Skin"
	_skin.set_anchors_preset(Control.PRESET_FULL_RECT)
	# THE SURFACE ITSELF EATS NOTHING — overlay_stack's rule 2, kept here by
	# hand because this is not one of its tenants.
	_skin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_skin.draw.connect(_paint)
	add_child(_skin)

	# ── THE STAGE TAKES THE WHOLE GLASS, AND THE MAP DECIDES WHAT IT MEANT ──
	#
	# It used to be the creature's band alone, which made every tap in that band
	# a cast and left every other mark on the glass untouchable. It is the WHOLE
	# surface now and it decides nothing by itself: [hit] resolves the point to
	# exactly one target and only that target reacts. A tap on the bar's own
	# strip is named and dropped here — the bar is a layer ABOVE this one and its
	# controls have already answered it.
	#
	# IT IS THE LAST CHILD ON PURPOSE. Child order is hit order in reverse, so
	# the stage is the first thing a finger reaches — and the mandala under it
	# is `MOUSE_FILTER_IGNORE` and could not have taken the touch anyway.
	_stage = Control.new()
	_stage.name = "Stage"
	_stage.mouse_filter = Control.MOUSE_FILTER_STOP
	_stage.gui_input.connect(_stage_input)
	add_child(_stage)

	_font = ThemeDB.fallback_font
	# The stage redraws when the cast moves, and on nothing else. No polling: a
	# figure being thrown changes six rows of pixels perhaps eight times in
	# twenty seconds.
	cast.cast_changed.connect(queue_redraw)


## UP OR DOWN. The switch calls this and nothing else does.
func show_surface(on: bool) -> void:
	if _up == on:
		return
	_up = on
	visible = on
	if _stage != null:
		_stage.visible = on
	if not on:
		# A CAST DOES NOT SURVIVE LEAVING THIS GLASS. Three lines thrown and then
		# the classic surface is three lines nobody can see and nobody can
		# finish; it is discarded, exactly as a cast left alone for twenty
		# seconds is.
		cast.cancel()
		# AND NO CARD IS LEFT OPEN BEHIND A SURFACE THAT WENT DOWN.
		_card = {}
		_down_at = ""
	queue_redraw()


func up() -> bool:
	return _up


## THE CAST THIS GLASS SHOWS, AND IT IS ONE SEAM RATHER THAN TWO (v9 step 2).
##
## `record` is a CastRecord straight off `scripts/oracle/cast.gd` — the six
## throws and nothing else are read out of it. BOTH figures are derived from
## those six values by that file's own helpers, so the top slot and the bottom
## slot can never disagree about what was thrown, and this file owns no
## arithmetic that could invent either of them.
##
## THE BOTTOM SLOT IS NOT A PREDICTION. It is the same cast with its moving lines
## turned over; with nothing moving it is the same figure again, dimmed, and the
## word under it is `holds`. Nothing here waits for a lattice and there is no
## seam left that one could fill.
##
## AN EMPTY DICTIONARY IS "NOBODY HAS CAST YET" and puts both slots back to
## ghosts.
func show_cast(record: Dictionary) -> void:
	_record = record.duplicate(true)
	_known = not record.is_empty()
	if not _known:
		_now = bits_of([])
		_now_moving = bits_of([])
		_becomes = bits_of([])
		queue_redraw()
		return
	var throws: Array = record.get("throws", [])
	_now = Cast.lines_from(throws)
	_now_moving = Cast.moving_from(throws)
	_becomes = Cast.transformed_from(throws)
	queue_redraw()


## Whether a cast has ever landed on this glass.
func cast_known() -> bool:
	return _known


## The record the two slots are drawn from, or `{}`.
func record() -> Dictionary:
	return _record.duplicate(true)


## Whether anything in the cast is moving. False is what `holds` means: the
## bottom figure is the top one again.
func moves() -> bool:
	return _now_moving.has(true)


## LAY IT OUT AGAIN, against the glass as it is this frame. Cheap, and called
## once a frame by the wiring for the same reason the bar's `sync` is: a tray
## opening moves the floor, and a rotation moves everything.
func fit(view: Vector2, safe: Rect2, bar_h: float) -> void:
	if view.x <= 0.0 or view.y <= 0.0:
		return
	_rect = layout(view, safe, bar_h)
	if _stage != null:
		# THE WHOLE VIEWPORT, not the safe rect: a tap under a cutout is still a
		# tap and the map answers it honestly (with a miss, which closes a card).
		_stage.set_anchors_preset(Control.PRESET_TOP_LEFT)
		_stage.position = Vector2.ZERO
		_stage.size = view
	if mandala != null:
		mandala.fit(_rect["creature"] as Rect2)
	queue_redraw()


func rects() -> Dictionary:
	return _rect.duplicate(true)


## THE ONE SNAPSHOT, PASSED STRAIGHT THROUGH. The wiring reads it once
## (`oracle_wiring.inside_snapshot`) and the mandala draws it; this file neither
## reads nor interprets a field of it.
func show_snapshot(snap: Dictionary) -> void:
	if mandala != null:
		mandala.show_snapshot(snap)


func queue_redraw() -> void:
	if _skin != null:
		_skin.queue_redraw()


## ── ONE FINGER, ONE EVENT (field, A22) ─────────────────────────────────────
##
## Godot emulates a mouse from touch, so one finger delivers an
## `InputEventScreenTouch` AND an `InputEventMouseButton` in the same
## millisecond. This is not a gesture question and no timer answers it: when
## Godot is emulating, the touch is the truth and every mouse event is its echo
## (`Input.is_emulating_mouse_from_touch`), and the echo is dropped. A desktop
## with a real mouse and no touchscreen is untouched, which is what keeps the
## surface drivable without a phone.
##
## ── THE STAGE'S OWN TOUCH, WHICH HAS TWO HALVES ────────────────────────────
##
## A cast has to read the finger coming OFF as well as going on, because how
## long it was there is the whole of the yin/yang question — so this reads a
## phase, and exactly two of them. Whatever gets past the fence is absorbed by
## `cast.gd`'s own state machine: a second down with no up between them is the
## same finger and is ignored there. No timer, no window, nothing scheduled.
##
## Returns 1 for a finger arriving, 0 for one leaving, -1 for neither.
static func _touch_phase(event: InputEvent) -> int:
	if event is InputEventScreenTouch:
		return 1 if (event as InputEventScreenTouch).pressed else 0
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if Input.is_emulating_mouse_from_touch():
			return -1
		if mb.button_index != MOUSE_BUTTON_LEFT or mb.device == -1:
			return -1
		return 1 if mb.pressed else 0
	return -1


## Where the finger went down, and what the map said it landed on. A tap only
## counts when it goes down and comes up on the SAME target — the same rule a
## Button keeps, written here because this glass has no Button on it.
var _down_at := ""


func _stage_input(event: InputEvent) -> void:
	var phase := _touch_phase(event)
	if phase < 0:
		return
	_stage.accept_event()
	var at := _point_of(event)
	# ── AN OPEN CARD IS OVER THE RING, SO IT IS ASKED FIRST ─────────────────
	#
	# The same rule the bar keeps in [hit_in]: a target under a panel is not a
	# target. `[ close ]` takes the card down; the rest of the panel does
	# nothing at all, because a person reading a card should not lose it by
	# resting a thumb on the words. Outside the panel every tap resolves exactly
	# as it always did — and a miss still closes.
	var panel := card_rect()
	if panel.size.y > 0.0 and panel.has_point(at):
		var on_close := card_close_rect().has_point(at)
		if phase == 1:
			_down_at = "card.close" if on_close else "card"
			return
		var was_card := _down_at
		_down_at = ""
		if on_close and was_card == "card.close":
			print("glass: card closed")
			close_card()
		return
	var what: Dictionary = hit(at)
	var target := String(what["target"])
	var index := int(what["index"])
	if phase == 1:
		_down_at = target
		if target == T_HEXY:
			cast.press(Time.get_ticks_msec())
		return
	var was := _down_at
	_down_at = ""
	if target != was:
		# A FINGER THAT WANDERED OFF ITS TARGET DID NOTHING — and the half-press
		# it left on the cast's machine is taken back, so the next tap on the
		# creature is a whole tap and not the tail of this one.
		if was == T_HEXY:
			cast.abandon_press()
		return
	match target:
		T_HEXY:
			cast.release(Time.get_ticks_msec())
		T_NEED:
			_open_need_card(index)
		T_DRIVER:
			_open_driver_card(index)
		T_READING:
			_open_reading_card(index)
		T_BAR:
			pass  # the bar's own controls already answered it
		_:
			print("glass: miss")
			close_card()


## The point a touch landed on, in the same pixels [layout] is arithmetic in.
## The stage stands at the origin, so its local coordinates ARE those pixels.
static func _point_of(event: InputEvent) -> Vector2:
	if event is InputEventScreenTouch:
		return (event as InputEventScreenTouch).position
	if event is InputEventMouseButton:
		return (event as InputEventMouseButton).position
	return Vector2.ZERO


# ── the card, which is what a tap on an element opens ───────────────────────
#
# ONE CARD AT A TIME, drawn on the skin, holding NO state but the words on it.
# It is not a control: it has no button, and the way it closes is a tap on empty
# glass, which is the same miss that does nothing else.


## The card as it stands, or `{}` when there is none.
func card() -> Dictionary:
	return _card.duplicate(true)


## Take it down. True when there was one to take down.
func close_card() -> bool:
	if _card.is_empty():
		return false
	_card = {}
	queue_redraw()
	return true


## RAISE ONE, AND THERE IS NEVER A SECOND.
##
##   `title`   the one word already drawn beside the mark
##   `legend`  the three dot states spelled out, for a DRIVER only; "" otherwise
##   `lines`   the labelled sentences — `what`, `fed by`, `changes`
##   `note`    the `now` line: the live value out of the snapshot
##
## `note` is still one string under its old name, because it is still the one
## line a reading card has and the suite has always read it there.
func _raise_card(kind: String, title: String, note: String,
		lines: Array = [], legend: String = "") -> void:
	_card = {"kind": kind, "title": title, "note": note,
		"lines": lines.duplicate(), "legend": legend}
	queue_redraw()


## A NEED ARC WAS TAPPED. The word is on the glass already; the CARD is where
## the sentence lives — what the need is, which organ feeds it, what it does to
## Hexy — and then the live level as a whole percent off the same snapshot the
## arc itself was drawn from, so the two can never disagree.
func _open_need_card(line: int) -> void:
	var i := clampi(line - 1, 0, MandalaScript.NEEDS.size() - 1)
	var need := String(MandalaScript.NEEDS[i])
	var snap: Dictionary = mandala.snapshot() if mandala != null else {}
	var row: Dictionary = WordsTable.row_of(WordsTable.KIND_NEED, i + 1)
	print("mandala: %s" % need)
	_raise_card(T_NEED, need,
		WordsTable.need_now(snap.get("needs", {}), need),
		WordsTable.card_lines(row))


## A DRIVER DOT WAS TAPPED. The same three sentences, plus the LEGEND — a dot is
## lit, dim or hollow and those three words mean nothing on their own — and then
## the dot's own state beside the plain reading that organ's dashboard row
## carries, both out of the one snapshot.
func _open_driver_card(line: int) -> void:
	var i := clampi(line - 1, 0, MandalaScript.DOTS.size() - 1)
	var dot: Dictionary = MandalaScript.DOTS[i]
	var word := String(dot["word"])
	var snap: Dictionary = mandala.snapshot() if mandala != null else {}
	var senses: Dictionary = snap.get("senses", {})
	var sense_row: Dictionary = senses.get(String(dot["organ"]), {})
	var row: Dictionary = WordsTable.row_of(WordsTable.KIND_DRIVER, i + 1)
	print("mandala: %s" % word)
	_raise_card(T_DRIVER, word,
		WordsTable.driver_now(MandalaScript.dot_state(snap, i), sense_row),
		WordsTable.card_lines(row), WordsTable.LEGEND)


## A HEXAGRAM SLOT WAS TAPPED. The number, how the name is said, the English
## name, and which lines are moving — and nothing else: the canon loan in this
## repo is the NAMES, and `reading_words.gd` says so at length.
##
## A SLOT NOBODY HAS FILLED SAYS SO. A card claiming a hexagram for six ghosts
## would be a reading nobody cast.
func _open_reading_card(slot: int) -> void:
	var top := slot == SLOT_NOW
	var word := "now" if top else "becomes"
	print("reading: %s" % word)
	if not _known:
		_raise_card(T_READING, word, "nothing cast yet")
		return
	var bits: Array = _now if top else _becomes
	var n := Hexagram.number(Hexagram.bits_from(bits))
	var moving_at := PackedStringArray()
	for i in 6:
		if bool(_now_moving[i]):
			moving_at.append(str(i + 1))
	var moved := "moving: " + ", ".join(moving_at) if moving_at.size() > 0 \
		else "no moving lines"
	_raise_card(T_READING, "%d %s · %s" % [n, WordsScript.pinyin_of(n),
		WordsScript.name_of(n)], moved)


## ── THE CARD, DRAWN ─────────────────────────────────────────────────────────
##
## A panel across the middle band: the element's own name, then the sentence —
## `what`, `fed by`, `changes` — and last the `now` line, which is the only part
## of it that moves. A driver's card carries the LEGEND above those, because
## `lit`, `dim` and `hollow` are three words that mean nothing unexplained.
##
## TWO WAYS OUT AND THEY ARE THE SAME WAY. `[ close ]` at the bottom is drawn
## rather than built out of a Button — this whole surface has no Button on it —
## and a tap anywhere OUTSIDE the card is a miss, which already closed a card
## before this step. A tap inside the card and not on `[ close ]` does nothing:
## a person reading a card should not lose it by resting a thumb on the words.
const CARD_PAD := 18.0
const CARD_BG := Color(0.04, 0.07, 0.08, 0.96)
const CARD_TITLE := 22
const CARD_NOTE := 17
## Every drawn line after the title is one of these tall, and the title's own
## line is `CARD_TITLE + 12`. The panel is sized from the lines it really has,
## so a reading card (no sentence) is short and a driver card (legend, three
## sentences, a now line) is tall — a fixed height would either clip the tall
## one or leave the short one mostly empty.
const CARD_LINE_H := 24.0
const CARD_CLOSE_H := 34.0


## THE LINES OF THE CARD AS IT STANDS, in drawing order and top to bottom:
## legend (drivers only), the three sentences, the `now` line. The title is not
## in here — it is drawn larger and first — and neither is `[ close ]`.
func card_body() -> Array:
	var out: Array = []
	if _card.is_empty():
		return out
	var legend := String(_card.get("legend", ""))
	if legend != "":
		out.append(legend)
	for s: Variant in _card.get("lines", []):
		out.append(String(s))
	var note := String(_card.get("note", ""))
	if note != "":
		out.append(note)
	return out


## HOW TALL THE PANEL IS, from what is really on it.
func _card_height() -> float:
	return CARD_PAD * 2.0 + float(CARD_TITLE) + 12.0 \
		+ CARD_LINE_H * float(card_body().size()) + CARD_CLOSE_H


func _card_rect(band: Rect2) -> Rect2:
	var w := minf(CAST_W + 60.0, band.size.x - EDGE * 2.0)
	var h := _card_height()
	return Rect2(Vector2(band.position.x + (band.size.x - w) / 2.0,
		band.end.y - h - EDGE), Vector2(w, h))


## THE PANEL AS IT STANDS ON THE GLASS, or an empty rect when there is no card.
## Public because `_stage_input` asks it where the finger landed, and the suite
## asks it the same question.
func card_rect() -> Rect2:
	if _card.is_empty() or _rect.is_empty():
		return Rect2()
	return _card_rect(_rect["creature"])


## WHERE `[ close ]` IS. A band across the bottom of the panel, full width, so
## the target is a thumb's worth of glass and not the width of two words.
func card_close_rect() -> Rect2:
	var r := card_rect()
	if r.size.y <= 0.0:
		return Rect2()
	return Rect2(Vector2(r.position.x, r.end.y - CARD_CLOSE_H),
		Vector2(r.size.x, CARD_CLOSE_H))


func _paint_card(band: Rect2) -> void:
	var r := _card_rect(band)
	_skin.draw_rect(r, CARD_BG)
	_skin.draw_rect(r, EDGE_COL, false, 2.0)
	var w := r.size.x - CARD_PAD * 2.0
	var y := r.position.y + CARD_PAD + float(CARD_TITLE)
	_skin.draw_string(_font, Vector2(r.position.x + CARD_PAD, y),
		String(_card.get("title", "")), HORIZONTAL_ALIGNMENT_LEFT,
		w, CARD_TITLE, LIT)
	y += 12.0
	for text: String in card_body():
		y += CARD_LINE_H
		_skin.draw_string(_font, Vector2(r.position.x + CARD_PAD, y), text,
			HORIZONTAL_ALIGNMENT_LEFT, w, CARD_NOTE, DIM)
	var close := card_close_rect()
	_skin.draw_string(_font,
		Vector2(close.position.x + CARD_PAD, close.end.y - 10.0),
		WordsTable.CLOSE, HORIZONTAL_ALIGNMENT_LEFT, w, CARD_NOTE, LIT)


## ONCE A FRAME, from the wiring, with the wiring's clock. The timeout that
## throws an abandoned cast away is two comparisons and they live in `cast.gd`.
func cast_tick(now_ms: int) -> void:
	cast.tick(now_ms)


# ── the drawing ─────────────────────────────────────────────────────────────


func _paint() -> void:
	if not _up or _rect.is_empty():
		return
	_figure(_rect["now"], _now, _label(SLOT_NOW), _known, false, _now_moving)
	# THE TRANSFORMED FIGURE IS MARKED ON THE SAME ROWS, DIMMER — the rows that
	# moved above are the rows that changed below, and `dim` quiets the marks.
	_figure(_rect["becomes"], _becomes, _label(SLOT_BECOMES), _known,
		not moves(), _now_moving, true)
	if cast.active():
		_cast_face(_rect["creature"])
	if not _card.is_empty():
		_paint_card(_rect["creature"])


## THE WORD UNDER A FIGURE, AND WHAT IT SAYS ABOUT IT.
##
##   before anything is cast   `now`                     `becomes`
##   a cast with moving lines  `now · 21 shi he · ...`   `becomes · 17 sui · ...`
##   a cast with none          `now · 21 shi he · ...`   `holds`
##
## The number and the name come from `reading_words.gd`, which is the whole canon
## loan in this repo: a NAME is a label on a number, and no judgment, image or
## line text is fetched here or anywhere else.
func _label(slot: int) -> String:
	var word := "now" if slot == SLOT_NOW else "becomes"
	if not _known:
		return word
	if slot == SLOT_BECOMES and not moves():
		return HOLDS
	var bits: Array = _now if slot == SLOT_NOW else _becomes
	var n := Hexagram.number(Hexagram.bits_from(bits))
	return "%s · %d %s · %s" % [word, n, WordsScript.pinyin_of(n),
		WordsScript.name_of(n)]


## WHAT THE BOTTOM SLOT SAYS WHEN NOTHING IS MOVING. One word, and it is the
## honest one: the cast walks nowhere, so the figure below is the figure above.
const HOLDS := "holds"


## How many dashes a line of an unknown figure is cut into, and how much of each
## step is glass. Six dashed rows read as "a figure, not yet" at a glance and
## can never be mistaken for a yang line or for a yin one.
const DASHES := 9
const DASH_INK := 0.55
## The unknown figure is dimmer than a cast one as well as broken.
const GHOST := Color(0.42, 0.50, 0.48, 0.70)


## One figure: six lines drawn bottom-first, so the block reads the way a
## hexagram is drawn — from the ground up. Its word goes under it and NOTHING
## else does; a number under a figure is a title.
##
## `known` false draws the slot NOBODY HAS CAST: six dim dashed rows, the same
## six positions, so the glass keeps its shape while the future is empty.
## ── THE MOVING LINES ARE MARKED, AND THEY WERE NOT (field 2026-09-12) ───────
##
## The A22 shot reads `now · 62 xiao guò` over `becomes · 46 shēng` — two
## different figures, so lines moved — and NOTHING on either block said which.
## A cast in progress has always marked them (`_cast_face`); the two slots, the
## only place the cast survives, did not, so the record of a throw lost the one
## fact that makes the second figure follow from the first.
##
## THE MARK IS THE CLASSIC NOTATION, drawn in the figure's own ink just outside
## the line's right end, where it can never cover a line or a gap:
##
##   a moving YANG line (a 9)   a FILLED disc
##   a moving YIN line  (a 6)   a HOLLOW ring
##
## The transformed figure carries the SAME marks, dimmed, on the SAME rows — so
## the eye pairs the line that moved with the line it became by reading across.
const MARK_R := 4.5
const MARK_GAP := 12.0
const MARK_W := 2.0
## What a mark on the transformed figure is multiplied by. It is the same mark,
## quieter: the line below did not move, it is what a moving line arrived at.
const MARK_ECHO := 0.45


## EVERY MARK ONE FIGURE CARRIES, as a list — `{line, at, radius, filled}`, one
## entry per moving line and NONE when nothing moves. Pure arithmetic over a
## rect and two six-long arrays, so the suite counts the marks this glass will
## draw without a window and without a frame.
static func marks_of(r: Rect2, bits: Array, moving: Array) -> Array:
	var out: Array = []
	if r.size.x <= 0.0:
		return out
	for i in 6:
		if i >= moving.size() or not bool(moving[i]):
			continue
		var y := r.position.y + (5 - i) * (LINE_H + LINE_GAP)
		out.append({
			"line": i + 1,
			"at": Vector2(r.end.x + MARK_GAP + MARK_R, y + LINE_H / 2.0),
			"radius": MARK_R,
			# A 9 is a moving yang line and a 6 a moving yin one.
			"filled": i < bits.size() and bool(bits[i]),
		})
	return out


func _figure(r: Rect2, bits: Array, word: String, known: bool,
		dim: bool = false, moving: Array = [], echo: bool = false) -> void:
	var x := r.position.x
	var w := r.size.x
	var ink := HELD_COL if dim else LINE_COL
	for i in 6:
		# Bottom line first: line 1 is the LOWEST row of pixels.
		var y := r.position.y + (5 - i) * (LINE_H + LINE_GAP)
		if not known:
			_dashed(Vector2(x, y), w)
		elif bool(bits[i]):
			_skin.draw_rect(Rect2(Vector2(x, y), Vector2(w, LINE_H)), ink)
		else:
			var half := w * (1.0 - YIN_GAP) / 2.0
			_skin.draw_rect(Rect2(Vector2(x, y), Vector2(half, LINE_H)), ink)
			_skin.draw_rect(Rect2(Vector2(r.end.x - half, y), Vector2(half, LINE_H)),
				ink)
	if known:
		var mark_ink := Color(ink, ink.a * MARK_ECHO) if echo else ink
		for m: Dictionary in marks_of(r, bits, moving):
			if bool(m["filled"]):
				_skin.draw_circle(m["at"] as Vector2, float(m["radius"]), mark_ink)
			else:
				_skin.draw_arc(m["at"] as Vector2, float(m["radius"]), 0.0, TAU, 20,
					mark_ink, MARK_W, true)
	_skin.draw_string(_font, Vector2(x - CAPTION_ROOM / 2.0, r.end.y - 8.0), word,
		HORIZONTAL_ALIGNMENT_CENTER, w + CAPTION_ROOM, CAPTION_SIZE, DIM)


## One dashed row, left edge at `at`.
func _dashed(at: Vector2, w: float) -> void:
	var step := w / float(DASHES)
	for i in DASHES:
		_skin.draw_rect(Rect2(Vector2(at.x + float(i) * step, at.y),
			Vector2(step * DASH_INK, LINE_H)), GHOST)


## ── THE THIRD PLACE A FIGURE MAY BE (step 2) ────────────────────────────────
##
## Three places on this surface may carry a hexagram and no more — the top slot,
## the bottom slot, and THE STAGE DURING A CAST. This is that third place, and
## it exists only while `cast.active()` is true.
##
## The six rows stand over the character, centred in its band, at the same width
## and the same spacing as the two slots — so a line being thrown is drawn in the
## same alphabet as a line that was. What is not yet thrown is a ghost, exactly
## the dashes the future slot uses, so the figure says at a glance how much of it
## the thumb still owes.
##
## The cast block is DRAWN LARGER than a slot's, because it is the thing being
## made and the two slots are the record of things that were.
const CAST_LINE_H := 16.0
const CAST_LINE_GAP := 20.0
const CAST_W := 320.0
## The mark on a moving line: a small disc in the middle of the row. Not a
## letter and not a colour — a moving line is a fact about the line and is drawn
## on the line, in the same ink, at every size.
const MOVING_DOT := 7.0
## The digit beside a thrown line, and the air between it and the line.
const DIGIT_SIZE := 20
const DIGIT_GAP := 14.0
## How far outside a slot its own line of words may run, and how big it is. A
## label is longer than a hexagram is wide and the glass on either side of the
## figure is empty.
const CAPTION_ROOM := 200.0
const CAPTION_SIZE := 17
## WHAT A FIGURE THAT HOLDS IS DRAWN IN. The same six lines again, dimmed, so
## `holds` reads as an echo of the figure above rather than as a second cast.
const HELD_COL := Color(0.55, 0.62, 0.60)


func _cast_face(band: Rect2) -> void:
	var throws: Array = cast.throws()
	var bits: Array = cast.lines()
	var marks: Array = cast.moving()
	var n: int = cast.drawn()
	var w := minf(CAST_W, band.size.x - EDGE * 2.0)
	var h := CAST_LINE_H * 6.0 + CAST_LINE_GAP * 5.0
	var x := band.position.x + (band.size.x - w) / 2.0
	var top := band.position.y + (band.size.y - h) / 2.0
	for i in 6:
		# Bottom line first, the way a figure is thrown and the way it is read.
		var y := top + float(5 - i) * (CAST_LINE_H + CAST_LINE_GAP)
		if i >= n:
			_cast_ghost(Vector2(x, y), w)
			continue
		if bool(bits[i]):
			_skin.draw_rect(Rect2(Vector2(x, y), Vector2(w, CAST_LINE_H)), LIT)
		else:
			var half := w * (1.0 - YIN_GAP) / 2.0
			_skin.draw_rect(Rect2(Vector2(x, y), Vector2(half, CAST_LINE_H)), LIT)
			_skin.draw_rect(Rect2(Vector2(x + w - half, y), Vector2(half, CAST_LINE_H)),
				LIT)
		if bool(marks[i]):
			_skin.draw_circle(Vector2(x + w / 2.0, y + CAST_LINE_H / 2.0),
				MOVING_DOT, BG)
			_skin.draw_arc(Vector2(x + w / 2.0, y + CAST_LINE_H / 2.0), MOVING_DOT,
				0.0, TAU, 24, LIT, 2.0, true)
		# THE DIGIT, BESIDE THE LINE IT IS. A person throwing coins reads the
		# numbers; a line with no number beside it hides which of the two ways it
		# came to be broken.
		_skin.draw_string(_font, Vector2(x + w + DIGIT_GAP,
			y + CAST_LINE_H), str(int(throws[i])), HORIZONTAL_ALIGNMENT_LEFT,
			-1, DIGIT_SIZE, LIT if bool(marks[i]) else DIM)


## A line this cast has not reached yet, at cast scale.
func _cast_ghost(at: Vector2, w: float) -> void:
	var step := w / float(DASHES)
	for i in DASHES:
		_skin.draw_rect(Rect2(Vector2(at.x + float(i) * step, at.y),
			Vector2(step * DASH_INK, CAST_LINE_H)), GHOST)


## One line for the instrument panel and for logcat.
func line() -> String:
	return "oracle %s" % ["up" if _up else "down"]
