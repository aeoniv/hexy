extends Control
## THE MANDALA — Hexy's body state, drawn as two rings around the character.
##
## v9 step 1. The oracle glass reads downward: the last cast at the top, the
## character in the middle, the dashed future at the bottom. This file draws the
## middle — not the character (that is `hexy.gd`, a 3D tensegrity body that
## stays exactly where it is, only smaller) but the RINGS AROUND IT.
##
##   INNER RING — six arcs, one per need, in the creature's own line order.
##                An arc's LENGTH is how full that need is; its colour is the
##                repo's one body colour, dimmed toward grey as the need empties.
##   OUTER RING — six dots, clockwise from the bottom, in line order:
##                1 moving · 2 screen · 3 seen · 4 heard · 5 met · 6 time.
##                Lit means that value is feeding the creature right now; dim
##                means the organ is off or nobody consented; HOLLOW means the
##                add-on is not on this phone at all. One word beside each.
##
## ── IT DRAWS HEXY, NEVER THE PERSON (owner, v9) ─────────────────────────────
##
## Every mark on this ring is a fact about the CREATURE'S BEHAVIOUR: what it is
## being fed and how full it is. Nothing here is a record of what the person
## did — no tap count, no session length, no "you have not moved in an hour".
## The twelve values are exactly the twelve `inside_dashboard.CREATURE_READS`
## lists, which is the whole of what the character is allowed to read, and the
## suite walks that table against this file so a thirteenth cannot appear on the
## glass without appearing in the law first.
##
## ── ONE SNAPSHOT, AND IT IS SOMEBODY ELSE'S ─────────────────────────────────
##
## This file reads NOTHING. No organ, no `Input`, no clock, no `FileAccess`. It
## is handed the SAME dictionary `oracle_wiring.inside_snapshot()` hands the
## dashboard — one provider, one source of truth, so a dot on this ring and a
## row on that panel can never disagree about whether the ear is open. Refreshed
## four times a second (`REFRESH_MS`), by the wiring, from that one read.
##
## ── AND IT TAKES NO TOUCH ───────────────────────────────────────────────────
##
## `MOUSE_FILTER_IGNORE`, and the suite asserts it. A tap in the middle band is
## a CAST — it belongs to `oracle_surface`'s Stage, which lies over this node —
## and a ring that swallowed a finger would be a control nobody drew a button
## for. Tap is the only gesture on this glass and the mandala is not part of it.

## THE SIX NEEDS, in the creature's own line order, bottom line first. The SAME
## six words `creature.gd::NEEDS` counts its lines in and the same six
## `inside_dashboard.NEEDS` draws bars for; the suite asserts all three lists are
## equal, so a rename in one file cannot leave an arc here for a need that no
## longer exists.
##
## THE OWNER'S SIXTH WORD IS `company`, AND THE REPO'S IS `connection`. They are
## the same need — the one fed by `radar.met`, a meeting attested by a peer. The
## repo's word wins here because it is the word the character, the dashboard and
## the ledger already use, and a second name for one need is how two of them get
## drawn.
## (b186) the spine's labels through its global class: no preload here (the smoke test holds it)
const NEEDS: Array[String] = Spine.LINE_LABELS

## ── THE SIX DOTS, IN LINE ORDER, AND WHAT EACH ONE IS A DOT ABOUT ───────────
##
## `word` is drawn beside the dot and is ONE WORD — the suite counts the spaces.
## `organ` is which entry of the snapshot's `senses` answers for it, and `field`
## is the boolean in that entry that says "this is feeding the creature now".
## `source` is the `CREATURE_READS` key this dot stands for, written down so the
## suite can walk the law rather than trust a comment.
##
## LINE 1 AND LINE 2 SHARE AN ORGAN AND THAT IS NOT A MISTAKE. The creature is
## fed ONE ambient sample and it carries two facts —
## `ambient.sample(accelerometer, app_on_screen, now)` — so the two dots read
## two different booleans out of the one motion entry.
##
## LINE 2 HAS NO ADD-ON TO BE MISSING. Whether the app is on the glass is
## Godot's own answer and needs no plugin and no consent, so `needs_plugin` is
## false for it and that dot is never hollow. Every other dot goes hollow the
## moment its add-on is not on this phone.
const DOTS := [
	{"word": "moving", "organ": "motion", "field": "live",
		"source": "ambient.accelerometer", "needs_plugin": true},
	{"word": "screen", "organ": "motion", "field": "screen",
		"source": "ambient.app_on_screen", "needs_plugin": false},
	{"word": "seen", "organ": "vision", "field": "live",
		"source": "vision.found", "needs_plugin": true},
	{"word": "heard", "organ": "audio", "field": "live",
		"source": "audio.heard", "needs_plugin": true},
	{"word": "met", "organ": "radar", "field": "live",
		"source": "radar.met", "needs_plugin": true},
	{"word": "time", "organ": "clock", "field": "live",
		"source": "clock.now_ms", "needs_plugin": true},
]

## THE THREE STATES A DOT MAY BE IN, and there is no fourth. Strings rather than
## an enum so a test failure names the state it saw.
const LIT := "lit"
const DIM := "dim"
const HOLLOW := "hollow"

## HOW OFTEN THE RING IS REDRAWN. `inside_dashboard.REFRESH_MS`'s own number,
## restated here and pinned equal by the suite: the two surfaces read the one
## snapshot and must read it at the same rate, or a dot and a row would answer
## the same question a quarter of a second apart.
const REFRESH_MS := 250

## ── THE COLOURS, AND THEY ARE THE REPO'S OWN ────────────────────────────────
##
## `NEED_COL` is `hexy.HEX_COLOR` — the ink the character's own hexagram is
## drawn in, which is what makes the arcs read as part of the body rather than a
## chart laid over it. Restated rather than preloaded (`hexy.gd` is a 700-line
## Node2D and this file is a drawing), and pinned equal by the suite, the same
## bargain `inside_dashboard.gd` struck with the surface's palette.
const NEED_COL := Color(0.78, 0.86, 0.82)
## What an EMPTY need fades to. Grey and neutral, so a low need reads as faint
## rather than as a warning: the character is not in danger, it is hungry.
const EMPTY_COL := Color(0.42, 0.50, 0.48)
const LIT_COL := Color(0.92, 0.97, 0.95)
const DIM_COL := Color(0.58, 0.66, 0.64)
## A hollow dot is a RIM and no fill. Dimmer again than a dim one, because "this
## phone does not have that add-on" is a smaller claim than "it is switched off".
const HOLLOW_COL := Color(0.36, 0.44, 0.42)

## ── THE GEOMETRY ────────────────────────────────────────────────────────────
##
## Everything falls out of [rings_of], a pure function of the middle band, so
## the whole ring can be laid out and asserted at two phone sizes with no
## window — the same bargain `oracle_surface.layout` struck.
##
## Reading outward from the middle: the character, then the arcs, then the dots,
## then room for the words.
const CREATURE_RATIO := 0.62   ## of the inner radius — the body sits INSIDE it
const INNER_RATIO := 0.66      ## of the outer radius
const LABEL_ROOM := 60.0       ## glass kept outside the dots for their words
const DOT_R := 9.0
const RIM_W := 2.0
const ARC_W := 7.0
## ── THE OUTER RING IS DRAWN, AND THE DOTS STAND ON IT (field 2026-09-12) ────
##
## The only circle on this glass used to be the need arcs' faint track, drawn at
## `inner` — so the six dots floated a third of a radius OUTSIDE the one ring a
## person could see, and the ring read as a stray hoop rather than as the thing
## the dots are threaded on. The dots have always been at `outer`; what was
## missing was the ring at `outer`. It is drawn now, faint and thin, and every
## dot is centred on it.
const RING_W := 1.0
const RING_COL := Color(0.42, 0.50, 0.48, 0.30)
## ── A LABEL SITS OUTSIDE ITS DOT, NEVER ON IT (field 2026-09-12) ────────────
##
## Every word used to be CENTRED on a point half a `LABEL_ROOM` out along the
## spoke, so `seen`, `met`, `screen` and `time` — the four dots nearest the
## horizontal — were drawn straight through the dot they name. A label is now
## anchored [LABEL_OFFSET] out along the spoke and laid AWAY from the centre:
## left-aligned on the right half, right-aligned on the left half, and stacked
## clear above or below at the top and the bottom. [LABEL_OFFSET] is four and a
## half dot radii, which leaves more than a dot's DIAMETER of glass between the
## rim and the nearest corner of the word at both phone sizes.
const LABEL_OFFSET := DOT_R * 4.5
## How far off the horizontal a spoke has to lean before its word is stacked
## rather than set beside the dot. The bottom and top dots are the only two.
const LABEL_SIDE_EPS := 0.3
## ── THE TRACK IS THE SECTOR, AND A NEARLY-EMPTY NEED DRAWS NOTHING ON IT ────
##
## Each need owns a 60° sector and keeps 8° of glass at each end, so six full
## arcs are six arcs and not one circle. The whole span is always drawn as a
## faint TRACK — six of them, always, so an empty ring is still six needs.
##
## The LEVEL arc lies on top of the track, and below [ARC_MIN_LEVEL] it is not
## drawn at all. It used to draw a `0.06`-of-a-sector TICK instead, which at
## `ARC_W` wide and two degrees long is not an arc: it is the butt cap of one,
## and the field shot shows six tiny SQUARES scattered round the character. The
## track carries "this need exists" now, which is what the tick was for, and the
## arcs on top carry only what is actually there.
const ARC_SWEEP := 44.0
const ARC_GAP := 60.0 - ARC_SWEEP
const ARC_MIN_LEVEL := 0.02
const TRACK_W := 2.0
const TRACK_COL := Color(0.42, 0.50, 0.48, 0.28)
const LABEL_SIZE := 15
## The smallest ring worth drawing. Under this the band is not a stage, it is a
## strip, and the mandala stays off rather than drawing six overlapping dots.
const MIN_OUTER := 60.0

var _snap := {}
var _band := Rect2()
var _font: Font = null


func _init() -> void:
	name = "Mandala"
	set_anchors_preset(Control.PRESET_FULL_RECT)
	# IT TAKES NO TOUCH. The Stage lies over it and a tap in this band is a cast.
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_font = ThemeDB.fallback_font


# ── the arithmetic, with no nodes in it ─────────────────────────────────────


## THE THREE RADII AND THE CENTRE, out of the middle band alone.
##
## Returns `{centre, outer, inner, creature}` — or an empty dictionary when the
## band is too small to carry a ring, which is the honest answer and not a
## squashed one.
static func rings_of(band: Rect2) -> Dictionary:
	if band.size.x <= 0.0 or band.size.y <= 0.0:
		return {}
	var lim := minf(band.size.x, band.size.y) / 2.0
	var outer := lim - LABEL_ROOM
	if outer < MIN_OUTER:
		return {}
	return {
		"centre": band.get_center(),
		"outer": outer,
		"inner": outer * INNER_RATIO,
		"creature": outer * INNER_RATIO * CREATURE_RATIO,
	}


## WHERE THE SIX DOTS ARE. Clockwise from the bottom in line order — and
## clockwise here is arithmetically forward, because screen y points DOWN: 90°
## is six o'clock, 150° is seven o'clock, and so on around the face. Line 1 sits
## at the bottom for the same reason a hexagram's first line does: it is the one
## nearest the ground.
##
## Returns six `{word, line, centre, radius, label_at}`.
static func dots_of(rings: Dictionary) -> Array:
	var out: Array = []
	if rings.is_empty():
		return out
	var c: Vector2 = rings["centre"]
	var r: float = rings["outer"]
	for i in DOTS.size():
		var a := deg_to_rad(90.0 + 60.0 * float(i))
		var dir := Vector2(cos(a), sin(a))
		var at := c + dir * r
		out.append({
			"word": String(DOTS[i]["word"]),
			"line": i + 1,
			"dir": dir,
			"centre": at,
			"radius": DOT_R,
			"label_at": at + dir * LABEL_OFFSET,
		})
	return out


## WHERE ONE WORD GOES, as a rect, given how big that word is drawn.
##
## The anchor is [LABEL_OFFSET] out along the dot's own spoke; the word is laid
## AWAY from the centre from there, so the rect and the dot can never meet:
##
##   right half   left-aligned,  centred on the anchor's line
##   left half    right-aligned, centred on the anchor's line
##   top/bottom   centred, stacked wholly above or wholly below the anchor
##
## Pure arithmetic over a dot and a size, so the suite can drive every word at
## both phone sizes with no window and no font metrics of its own.
static func label_box(dot: Dictionary, size: Vector2) -> Rect2:
	var dir: Vector2 = dot.get("dir", Vector2.RIGHT)
	var anchor: Vector2 = dot["label_at"]
	var x := anchor.x - size.x / 2.0
	var y := anchor.y - size.y / 2.0
	if dir.x > LABEL_SIDE_EPS:
		x = anchor.x
	elif dir.x < -LABEL_SIDE_EPS:
		x = anchor.x - size.x
	elif dir.y < 0.0:
		y = anchor.y - size.y
	else:
		y = anchor.y
	return Rect2(Vector2(x, y), size)


## WHERE THE SIX ARCS ARE, and how far round each one is drawn. Same line order
## and same clock as the dots, so a need and the dot above it stand on one spoke.
##
## Returns six `{need, line, from, to, full_to, level, radius}` — angles in
## radians, `from` to `to` being what is drawn and `from` to `full_to` being what
## a full need would draw.
static func arcs_of(rings: Dictionary, snap: Dictionary) -> Array:
	var out: Array = []
	if rings.is_empty():
		return out
	var needs: Dictionary = snap.get("needs", {})
	for i in NEEDS.size():
		var need := String(NEEDS[i])
		var level := clampf(float(needs.get(need, 0.0)), 0.0, 1.0)
		var mid := 90.0 + 60.0 * float(i)
		var from := deg_to_rad(mid - ARC_SWEEP / 2.0)
		var span := deg_to_rad(ARC_SWEEP)
		out.append({
			"need": need,
			"line": i + 1,
			"level": level,
			"visible": level >= ARC_MIN_LEVEL,
			"from": from,
			"to": from + span * level,
			"full_to": from + span,
			"radius": float(rings["inner"]),
		})
	return out


## THE SIX TRACKS, AND THERE ARE ALWAYS SIX. One per need, the whole 60° sector
## less its gap, at the same radius the level arc is drawn on. They do not read
## the snapshot at all: a track is where a need's arc WOULD be, and a ring that
## lost a track when a need emptied would be a ring losing needs.
static func tracks_of(rings: Dictionary) -> Array:
	var out: Array = []
	if rings.is_empty():
		return out
	for i in NEEDS.size():
		var mid := 90.0 + 60.0 * float(i)
		var from := deg_to_rad(mid - ARC_SWEEP / 2.0)
		out.append({
			"need": String(NEEDS[i]),
			"line": i + 1,
			"from": from,
			"to": from + deg_to_rad(ARC_SWEEP),
			"radius": float(rings["inner"]),
		})
	return out


## HOW FULL A NEED LOOKS. Full is the body's own ink; empty is neutral grey; in
## between is the straight line from one to the other, so a need draining is a
## colour draining and not a step change somebody has to be watching for.
static func need_colour(level: float) -> Color:
	return EMPTY_COL.lerp(NEED_COL, clampf(level, 0.0, 1.0))


## WHAT A DOT IS DOING, as one of [LIT], [DIM] or [HOLLOW], from the snapshot
## alone. There is no fourth answer and no branch that guesses one:
##
##   HOLLOW  the add-on is not on this phone (or the snapshot has no entry for
##           that organ at all, which is the same sentence said by silence)
##   DIM     the add-on is here and this value is not feeding the creature —
##           the organ is off, or nobody consented, and the row that says WHICH
##           is one tap away in the dashboard
##   LIT     it is feeding the creature right now
static func dot_state(snap: Dictionary, index: int) -> String:
	if index < 0 or index >= DOTS.size():
		return HOLLOW
	var d: Dictionary = DOTS[index]
	var senses: Dictionary = snap.get("senses", {})
	if not senses.has(String(d["organ"])):
		return HOLLOW
	var entry: Dictionary = senses[String(d["organ"])]
	if bool(d["needs_plugin"]) and not bool(entry.get("plugin", false)):
		return HOLLOW
	return LIT if bool(entry.get(String(d["field"]), false)) else DIM


## The six states in line order, for a caller that wants the whole ring at once.
static func dot_states(snap: Dictionary) -> Array:
	var out: Array = []
	for i in DOTS.size():
		out.append(dot_state(snap, i))
	return out


# ── the surface ─────────────────────────────────────────────────────────────


## WHERE THE RING STANDS. The middle band, straight off `oracle_surface.rects()`.
func fit(band: Rect2) -> void:
	if _band == band:
		return
	_band = band
	queue_redraw()


## THE ONE SNAPSHOT, HANDED IN. Never fetched: see the header.
func show_snapshot(snap: Dictionary) -> void:
	_snap = snap
	queue_redraw()


func snapshot() -> Dictionary:
	return _snap


func band() -> Rect2:
	return _band


## The three radii for the band this node is standing on, or `{}` when the band
## is too small. The wiring reads `creature` off this to size the character.
func rings() -> Dictionary:
	return rings_of(_band)


func _draw() -> void:
	var r := rings_of(_band)
	if r.is_empty():
		return
	# THE SIX TRACKS FIRST, and always six — see [tracks_of].
	for t: Dictionary in tracks_of(r):
		_band_arc(r["centre"], float(t["radius"]), float(t["from"]),
			float(t["to"]), TRACK_COL, TRACK_W)
	# THEN THE LEVEL ON TOP OF IT, for the needs that have one to draw.
	for arc: Dictionary in arcs_of(r, _snap):
		if not bool(arc["visible"]):
			continue
		_band_arc(r["centre"], float(arc["radius"]), float(arc["from"]),
			float(arc["to"]), need_colour(float(arc["level"])), ARC_W)
	# THE OUTER RING, AND THE DOTS STAND ON IT.
	draw_arc(r["centre"], float(r["outer"]), 0.0, TAU, 96, RING_COL, RING_W, true)
	var dots := dots_of(r)
	for i in DOTS.size():
		var dot: Dictionary = dots[i]
		var at: Vector2 = dot["centre"]
		var state := dot_state(_snap, i)
		match state:
			LIT:
				draw_circle(at, DOT_R, LIT_COL)
			DIM:
				draw_circle(at, DOT_R, DIM_COL)
			_:
				draw_arc(at, DOT_R, 0.0, TAU, 20, HOLLOW_COL, RIM_W, true)
		_word(dot, state)


## ONE ARC WITH ROUND CAPS. `draw_arc` is a polyline and its ends are cut square,
## which at `ARC_W` wide is a corner on a circle; a disc of half the width at
## each end rounds them, so a short arc reads as an arc and not as a chip.
func _band_arc(c: Vector2, radius: float, from: float, to: float, col: Color,
		w: float) -> void:
	draw_arc(c, radius, from, to, 32, col, w, true)
	var cap := w / 2.0
	draw_circle(c + Vector2(cos(from), sin(from)) * radius, cap, col)
	draw_circle(c + Vector2(cos(to), sin(to)) * radius, cap, col)


## ONE WORD BESIDE ONE DOT, in the repo's own font, small, and laid OUTSIDE the
## dot along its own spoke — see [label_box]. The rect that function returns is
## the rect this draws in, so what the suite measures is what the glass carries.
func _word(dot: Dictionary, state: String) -> void:
	if _font == null:
		return
	var word := String(dot["word"])
	var size := _font.get_string_size(word, HORIZONTAL_ALIGNMENT_LEFT, -1,
		LABEL_SIZE)
	var box := label_box(dot, size)
	var col := LIT_COL if state == LIT else (
		DIM_COL if state == DIM else HOLLOW_COL)
	draw_string(_font, box.position + Vector2(0.0, _font.get_ascent(LABEL_SIZE)),
		word, HORIZONTAL_ALIGNMENT_LEFT, -1, LABEL_SIZE, col)


## THE RECT ONE WORD OCCUPIES ON THIS GLASS, for the suite and for nothing else.
func label_rect(dot: Dictionary) -> Rect2:
	if _font == null:
		return Rect2()
	return label_box(dot, _font.get_string_size(String(dot["word"]),
		HORIZONTAL_ALIGNMENT_LEFT, -1, LABEL_SIZE))
