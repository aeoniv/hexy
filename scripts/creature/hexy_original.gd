extends Node2D
## Hexy v2 — a six-strut tensegrity ball drawn from code, no assets.
## It breathes, blinks, watches the pointer, and rolls toward a tap.
## The body IS the hexagram: strut i carries line i+1, extended for yang and
## drawn back for yin, so the creature's shape is its state. The six bars
## beside it (`_draw_hexagram`) stay as the readable copy of the same bits.
## v1 was a hexagon; this file swapped the _draw() body and nothing else, the
## seam notice()/glance()/show_hexagram() callers hold on to.

const Geo = preload("res://scripts/creature/ball_geometry.gd")
## The open shell is ~200 mm across, so 100 mm of shell is one body radius.
const MM_PER_RADIUS := 100.0
## How far a yang strut stands out past rest, mm.
const EXT_MM := 24.0
## The ball rolls by the distance it travels over its radius, like a ball on a desk.
## Screen basis: the camera looks down the hub normal (1,1,1).
const N := Vector3(0.57735, 0.57735, 0.57735)
const E1 := Vector3(0.70711, -0.70711, 0.0)     ## screen x
const E2 := Vector3(-0.40825, -0.40825, 0.8165)  ## screen up
##
## One script draws every Hexy on screen. A visitor from another device is the
## same character, smaller and in its owner's colour, with its name under it —
## so the drawing lives here once and the mesh only supplies radius, hue, and
## a label.

const BODY_RADIUS := 110.0
const BODY_COLOR := Color(0.36, 0.79, 0.65)
const EDGE_COLOR := Color(0.22, 0.55, 0.45)

## ── THE SIX LINES HAVE THEIR OWN COLOUR (field, 2026-09-07) ─────────────────
##
## They used to be drawn in `body_color`, which is the creature's IDENTITY hue
## — minted from a fabric id, so it is whatever the hash landed on. On the A22
## that was a bright green and the hexagram was legible; on the Fold it was
## #3a3f5a, a blue-grey a shade off the room's own background, and the six
## lines were invisible. The state readout's legibility was a coin flip on the
## id, and one of the two phones on this desk lost it.
##
## So the lines are read in ONE colour, and it is not the creature's. This is
## not a loss of information: the hexagram is a READOUT, the identity hue is
## already carried by the body, the rim and the label right beside it, and a
## readout you cannot read carries nothing at all. Chosen pale and slightly
## warm of the body green so it holds contrast against the dark room on both
## phones and never reads as a warning colour.
##
## `_lit()` still runs over it, so the lines keep dimming with vitality and
## breathing on the changing line exactly as before.
const HEX_COLOR := Color(0.78, 0.86, 0.82)
const EYE_COLOR := Color(0.97, 0.97, 0.95)
const PUPIL_COLOR := Color(0.13, 0.16, 0.18)
## The nose on the rim, in the character's own units (scaled with the body).
const NOSE_LEN := 20.0
const NOSE_HALF := 12.0

## Appearance knobs. Defaults are the original local Hexy, so a plain
## instantiate() still gives you exactly the character that shipped.
var body_radius := BODY_RADIUS
var body_color := BODY_COLOR
var edge_color := EDGE_COLOR
## Drawn under the body when non-empty. Visitors are named; you are not.
var label := ""
## A second, dimmer line under the name. The room uses it to say how far away a
## visitor is and how wide the uncertainty on their direction is -- "+-59 deg
## . 6 m" -- because a character placed in a direction has to say how much that
## direction can be trusted, exactly as the dial's captions do.
var sublabel := ""
## THERE IS A MIND OVER THERE (Phase 4). Set from a visitor's capability beacon,
## `cap`, when it advertises at least one model. Drawn as one small ring on the
## rim and nothing else: it is a fact about a peer, not a badge they earned, and
## the room is quiet monochrome on purpose. It says a mind exists — never which
## one, never how charged, never anything that would read as a score.
var has_mind := false
## Where on the rim the mind ring sits: up and to the right, clear of the nose
## (which is straight up) and of the label (which is straight down).
const MIND_ANGLE := -TAU / 8.0
const MIND_RADIUS := 9.0

## VITALITY (Phase 4, economy step b). How brightly this character burns, 0..1,
## read straight off the 機 balance: full at the grubstake or better, dimmer as
## it empties. scripts/net/ledger.gd owns the number; this file only knows how
## bright to be.
##
## THE CANON, and it is a constraint rather than a style note: the player is
## never shown a balance, never a count, never a warning, and NEVER a red state.
## Generous reads as radiant and freeloading reads as sluggish, and that is the
## whole of the vocabulary — a punishment colour would turn an invitation into
## a scold, which is the one thing the room is not allowed to be. The raw
## numbers live in the workshop, where the developer is.
##
## It dims toward DIM_FLOOR and never to black: a Hexy at nothing is tired, not
## dead, and a character the player cannot see is a bug that looks like a rule.
var vitality := 1.0:
	set(v):
		vitality = clampf(v, 0.0, 1.0)
		queue_redraw()
const DIM_FLOOR := 0.45


## The same colour, banked. Value only — the hue is untouched, so a dim Hexy is
## its owner's colour in low light and never drifts toward a warning. Mood (see
## SCREEN SKIN below) folds in here too, so the WHOLE body dims and desaturates
## together with the six lines rather than the lines reading as a separate
## overlay pasted on an unrelated creature.
func _lit(c: Color) -> Color:
	var k := lerpf(DIM_FLOOR, 1.0, vitality) * _mood_glow()
	var col := Color(c.r * k, c.g * k, c.b * k, c.a)
	var sat := _mood_sat()
	if sat < 1.0:
		var gray := (col.r + col.g + col.b) / 3.0
		col = col.lerp(Color(gray, gray, gray, col.a), 1.0 - sat)
	return col


## ── SCREEN SKIN (Phase 14) ──────────────────────────────────────────────────
## THE HYBRID LAW (ROADMAP Phase 13): two skins, neither authoritative. The
## pocket skin is `scripts/voice/pulse_sense.gd` — six vibrations felt through
## denim. This is the other rendering of the exact same state: six lines drawn
## beside the creature, bottom-to-top, same encoding, same source of truth
## (`scripts/brain/character.gd`). Neither skin owns the state; both read it.
##
## `show_hexagram()` is the ONLY entry point that changes what is drawn here —
## main.gd (a parallel road, not this file) calls it once a tick with whatever
## `Character` reports. Nothing in this file computes a hexagram on its own.
##
## THE ENCODING, mirrored from `pulse_sense.gd`'s header so the two skins agree
## by construction: A BROKEN LINE LOOKS BROKEN.
##   YANG (open, bit=1)  one solid bar
##   YIN  (closed, bit=0) two short bars with a gap between them
## The shape carries the meaning, not the colour — the same reason the haptic
## codec survives with no amplitude control.
##
## NEVER A RED STATE. This is restated here, not just in character.gd, because
## a screen skin is exactly where "just make sluggish look sicker" would first
## be reached for. Mood only ever changes BRIGHTNESS and SATURATION (radiant =
## full colour, steady = normal, quiet = dimmed, sluggish = desaturated and
## slower to animate) and animation SPEED. No mood band ever shifts a hue
## toward red, draws a skull, a frown, or a slumped pose, and there is no fifth
## band. Grep this file for those two words as mood values and find nothing.

const HEX_MOOD_RADIANT := "radiant"
const HEX_MOOD_STEADY := "steady"
const HEX_MOOD_QUIET := "quiet"
const HEX_MOOD_SLUGGISH := "sluggish"

## The six-bit state, bit 0 = line 1 (bottom), matching `Character.lines()`
## and `PulseSense.pulse_hexagram()` bit-for-bit. 0 until the first
## `show_hexagram()` call, which is also when drawing the lines begins — a
## Hexy nobody ever told a hexagram to draws exactly as it always has.
var _hex_bits := 0
## 1..6, or 0 for none. The line drawn with the breathing pulse.
var _hex_changing := 0
var _hex_mood := HEX_MOOD_STEADY
var _hex_shown := false

## ── THE FIGURE AT THE SHOULDER, ON OR OFF (owner, v8 m13) ────────────────────
##
## The six lines beside the body are the readable copy of the state the skin
## already carries, and on the CLASSIC stage they are the only place a person
## can read it. The ORACLE surface draws two figures of its own — `past` at the
## top of the glass, `future` at the bottom — and the plan allows a hexagram in
## three places there and no more: the top slot, the bottom slot, and the stage
## during a cast. A fourth, parked permanently at the character's shoulder, is a
## fourth reading of the same six bits with no word under it saying which.
##
## So this is a switch, not a deletion: `oracle_wiring._quiet_the_classic_glass`
## turns it off with the surface and back on with the classic stage. It touches
## ONLY the drawing — `_hex_bits`, `_hex_changing` and `_hex_mood` are untouched
## (`show_hexagram` remains their one setter) and the mood still colours the
## body, because how the creature FEELS is not a figure.
var hex_beside := true


func set_hex_beside(on: bool) -> void:
	if hex_beside == on:
		return
	hex_beside = on
	queue_redraw()


## ── THE WORDS UNDER THE BODY, ON OR OFF (owner, v8 m13) ─────────────────────
##
## `creature_organ._show_creature` writes `sublabel` every time a reading lands:
## `43 · guài · Breakthrough`. On the CLASSIC stage that is the record, sitting
## under the character with the transcript band below it. On the ORACLE surface
## the same string is the one thing the ruling names outright — it reads as a
## TITLE over the character, and "no title" is the rule for that glass.
##
## A switch again, not a deletion, and again only over the DRAWING: `label` and
## `sublabel` keep whatever was written to them, so the classic stage gets the
## words back the moment the surface goes down and nothing has to recompute a
## reading to make that happen.
var label_beside := true


func set_label_beside(on: bool) -> void:
	if label_beside == on:
		return
	label_beside = on
	queue_redraw()

## How brightly the whole body (and the six lines) glow, folded into `_lit()`.
## 1.0 is "no change from vitality alone" — a Hexy that never received a mood
## looks exactly as it did before this file existed.
func _mood_glow() -> float:
	if not _hex_shown:
		return 1.0
	match _hex_mood:
		HEX_MOOD_RADIANT:
			return 1.15
		HEX_MOOD_QUIET:
			return 0.68
		HEX_MOOD_SLUGGISH:
			return 0.5
		_:
			return 1.0  # steady


## 1.0 is full saturation (untouched). Only sluggish desaturates — "poor is
## tired, never punished", the same law `vitality`'s dimming already holds.
func _mood_sat() -> float:
	if _hex_shown and _hex_mood == HEX_MOOD_SLUGGISH:
		return 0.4
	return 1.0


## Sluggish is also SLOWER to animate, not just dimmer — a creature having a
## rough week moves like it, and the changing-line pulse below reads that off
## this the same way `_draw()` already eases breathing with vitality.
func _mood_speed() -> float:
	if _hex_shown and _hex_mood == HEX_MOOD_SLUGGISH:
		return 0.55
	return 1.0


## How wide the changing line's breath swings right now, 0..1, on a slow
## ~2 s period (matching the idle breath's own timing style, `BREATH_S`
## above, but its own constant because the hexagram is a different signal
## and must be free to change independently). Pure, so a test can pin the
## curve with no frame drawn — same shape as `breath_amp()`.
const HEX_PULSE_S := 2.0
static func hex_pulse_alpha(t: float, speed: float) -> float:
	return 0.55 + 0.45 * sin(t * speed * TAU / HEX_PULSE_S)


## The public seam. `bits` bit 0 = line 1 (bottom); `changing_line` is 1..6 or
## 0 for none; `mood` is one of the four HEX_MOOD_* words above (any other
## string reads as steady, never a crash). Stores state and queues a redraw —
## this is the ONLY setter for the hexagram skin, so a smoke test can grep for
## every other `_hex_` write and find none outside this function.
func show_hexagram(bits: int, changing_line: int, mood: String) -> void:
	_hex_bits = bits & 0x3F
	_hex_changing = changing_line
	_hex_mood = mood
	_hex_shown = true
	_layout()
	queue_redraw()

## The rim, with the two feedback states written into the colour it already had:
## a decaying shimmer when memories synced, and a slow swell while a mind turn
## is in flight. Both brighten the OWNER'S OWN colour — nothing here introduces
## a hue, least of all a warning one, so a thinking Hexy is the same character
## a little more awake and never a different one.
func _rim() -> Color:
	var lift := _shimmer * 0.45
	if _thinking:
		lift = maxf(lift, 0.20 + 0.16 * (0.5 + 0.5 * sin(_t * TAU / THINK_S)))
	if _listening:
		lift = maxf(lift, 0.24 + 0.20 * (0.5 + 0.5 * sin(_t * TAU / LISTEN_S)))
	if _voicing:
		lift = maxf(lift, 0.28 + 0.22 * (0.5 + 0.5 * sin(_t * TAU / VOICE_S)))
	if lift <= 0.0:
		return _lit(edge_color)
	return _lit(edge_color).lerp(_lit(body_color), clampf(lift, 0.0, 1.0))


## ── facing ───────────────────────────────────────────────────────────────────
## THE RULE (design, 2026-08-18, replacing the previous one): THE HEXYS TURN.
## A character whose owner is pointing east is drawn turned east — body, eyes
## and mouth together, because the creature is turning and not merely wearing a
## marker. Its NAME does not turn: a label is written for a reader standing
## upright at the screen, and rotating it makes it unreadable at exactly the
## moment it matters.
##
## The angle is a compass bearing: degrees clockwise from north, 0 = the way
## the character has always faced, which is up the screen. Godot's screen y
## grows downward, so rotating the drawing by +deg turns it clockwise — the
## same direction a compass counts. No sign fix is needed anywhere.
##
## `face()` is the ONLY way a Hexy gains a direction. A peer whose heartbeat
## carries no heading never has it called, stays `_facing == false`, and is
## drawn upright: the old look, and an honest one. Nothing here invents a
## direction from a position, a hue or a hash.

## How fast the body chases the heading, as a fraction of the remaining turn
## per second. Headings land at about 1 Hz through a low-pass already, so this
## only has to cover the gap between samples: high enough that a quarter turn
## resolves in well under a second, low enough that the jitter left in the
## sensor does not read as a shiver.
const FACE_RATE := 7.0


## One step of the chase, on the SHORT way round the circle. Turning from 350°
## to 10° is twenty degrees clockwise through north, never three hundred and
## forty anticlockwise through south — which is exactly what interpolating the
## two numbers instead of the turn between them would do.
static func turn_toward(from: float, to: float, alpha: float) -> float:
	var delta := fposmod(to - from + 180.0, 360.0) - 180.0
	return fposmod(from + delta * clampf(alpha, 0.0, 1.0), 360.0)


## ── idle life (Phase 4c) ─────────────────────────────────────────────────────
## The one thing on this stage allowed to move without a cause: the creature
## breathing. Everything else in the feedback layer answers an event.
##
## The whole vocabulary is sub-perceptual — a person watching for it can see it,
## a person not watching cannot. Nothing blinks in a colour, nothing bounces,
## nothing loops a highlight, because a companion that pulsed at you while you
## were reading would be an advertisement.
##
## Breathing runs 1.00 -> 1.03 over about four seconds, and its AMPLITUDE eases
## down with vitality on the same DIM_FLOOR the glow uses: a Hexy with nothing
## left breathes shallow as well as dim. Poor is tired, never punished.
const BREATH_S := 4.0
const BREATH_AMP := 0.03
## A few pixels of drift, drawn rather than moved — the position belongs to the
## room's placement arithmetic and this must not perturb it.
const DRIFT_PX := 3.0
## How often the creature looks somewhere by itself.
const GLANCE_MIN_S := 8.0
const GLANCE_MAX_S := 20.0
## Where to look when there is somebody to look at. main.gd sets it to a
## visitor's spot; Vector2.INF means nobody is here and the glance goes to a
## random point on the rim instead.
var look_hint := Vector2.INF
var _next_glance := 0.0
## One rim shimmer, decaying. Set by the stage voice when a tangle sync lands.
var _shimmer := 0.0
const SHIMMER_S := 0.9
## A slow rim pulse while a mind turn is in flight. This is the "it really is
## doing something" proof, and it is a brightness on an edge that already
## existed rather than a spinner drawn over the character.
var _thinking := false
const THINK_S := 1.8
## VOICE (Phase 7). Two more states written into the rim colour the same way:
## a faster swell while the ear is open, and a faster one still while the mouth
## is moving. Both brighten the OWNER'S OWN colour — no new hue, no warning, no
## second widget drawn over the character. A person holding the glass sees the
## creature lean in; a person listening to it sees the creature talking.
var _listening := false
const LISTEN_S := 0.9
var _voicing := false
const VOICE_S := 0.45

var _t := 0.0
var _blink := 0.0
var _next_blink := 2.0
var _look := Vector2.ZERO
var _target: Vector2
var _hop := 0.0
## Hops still queued after the current one, so a greeting can be a double-hop.
var _hops_left := 0
var _hop_to: Vector2
## Where the body is drawn pointing right now, and where it is heading.
var _face_deg := 0.0
var _face_to := 0.0
## Whether anybody ever told us a direction. False draws the character upright.
var _facing := false
## The ball's roll. A hop turns it one face over about the axis perpendicular
## to the hop's direction, the way a ball on a desk rolls.
var _attitude := Basis.IDENTITY
var _roll_axis := Vector3(0, 0, 1)
## THE BODY IN 3D. One SubViewport per Hexy, a fixed orthographic camera on the
## hub axis, and the shell as two MultiMeshes: six strut cylinders and
## twenty-four cord cylinders, plus one shaded core sphere the face sits on.
## Three draw calls into one small render target. Transforms are rebuilt only
## when the hexagram changes; per frame the shell node takes the attitude and
## thirty instance colours are written, nothing else moves in the 3D scene.
## Breathing and the hop squash are the size the texture is drawn at.
const VIEW_SPAN := 2.3   ## texture side, in body radii
const STRUT_R_MM := 3.5
const CORD_R_MM := 2.0
const CORE_R_MM := 52.0  ## the hub: the struts' pivots sit at U=45, inside it
var _view: SubViewport = null
var _shell: Node3D = null
var _struts: MultiMeshInstance3D = null
var _cords: MultiMeshInstance3D = null
var _core: MeshInstance3D = null
var _strain := PackedFloat32Array()
## Midpoint of every rod (6 struts, then 24 cords) in the shell's frame, for depth.
var _mids := PackedVector3Array()
## The pulse the shell was last laid out at, so a still line costs no relayout.
var _pulse_laid := 0.0


func _ready() -> void:
	_target = position
	_hop_to = position
	_t = randf() * 10.0  # visitors should not breathe in lockstep with us
	_next_glance = randf_range(GLANCE_MIN_S, GLANCE_MAX_S)
	_build_view()


## Tint the whole character from one hue, the way the mesh describes a peer.
func tint(hue: float) -> void:
	body_color = Color.from_hsv(fposmod(hue, 1.0), 0.52, 0.82)
	edge_color = Color.from_hsv(fposmod(hue, 1.0), 0.62, 0.55)
	queue_redraw()


## Stand here, no travel. Setting `position` alone is not enough: a child's
## _ready runs before its parent's, so the destination is already the scene
## origin by the time main centers us, and _process would walk us back there.
func place(at: Vector2) -> void:
	position = at
	_target = at
	_hop_to = at


## Turn to face a compass bearing, degrees clockwise from north. The body
## sweeps to it over the next few frames; call it as often as headings arrive.
func face(deg: float) -> void:
	_face_to = fposmod(deg, 360.0)
	if not _facing:
		# The first heading is not a turn — there was no previous direction to
		# sweep from, and sweeping from an invented 0 would make every Hexy spin
		# once on arrival for no reason anyone could name.
		_face_deg = _face_to
	_facing = true
	queue_redraw()


## Forget the direction: back upright, the way a peer who never sent one is
## drawn. The turn home is smoothed like any other, so it reads as the
## character relaxing rather than snapping.
func unface() -> void:
	_facing = false
	_face_to = 0.0
	queue_redraw()


## Where the body is actually drawn pointing, degrees clockwise from north.
## What the tests and the screenshots read.
func facing_deg() -> float:
	return _face_deg


## Whether a heading was ever handed to us. False means "drawn upright, and
## that is the truth about this peer", not "facing north".
func has_facing() -> bool:
	return _facing


func notice(at: Vector2) -> void:
	_target = at
	_hop = 1.0
	_hop_to = at
	_roll_axis = roll_axis(at - position)
	glance(at)


## The axis the ball turns about to roll along a screen direction: the hub
## normal crossed with that direction lifted into the shell's frame. Pure, so
## the test can pin that rolling right and rolling left are opposite turns.
static func roll_axis(dir: Vector2) -> Vector3:
	if dir.length_squared() < 1e-8:
		return Vector3(0, 0, 1)
	var d := dir.normalized()
	var world := (E1 * d.x - E2 * d.y).normalized()
	return N.cross(world).normalized()


func glance(at: Vector2) -> void:
	_look = (at - position).limit_length(200.0) / 200.0


## Happy double-hop in place: the answer to being poked, and the wave a
## visitor gives on its way out.
func cheer(at: Vector2 = Vector2.INF) -> void:
	var to := position if at == Vector2.INF else at
	notice(to)
	_hops_left = 1


## One shimmer of the rim, right now. Called by the stage voice on a tangle
## sync, on both hexagons at once, which is what makes the two rims read as one
## event rather than two coincidences.
func shimmer() -> void:
	_shimmer = 1.0
	queue_redraw()


## Pulse the rim slowly for as long as a mind turn is in flight.
func set_thinking(on: bool) -> void:
	_thinking = on
	queue_redraw()


func is_thinking() -> bool:
	return _thinking


## THE LISTENING PULSE. Set by the stage voice exactly while the ear is open,
## and it is the only thing on the room's screen that says so besides the mic
## glyph — no meter, no waveform, nothing derived from what is being said.
func set_listening(on: bool) -> void:
	_listening = on
	queue_redraw()


func is_listening() -> bool:
	return _listening


## THE SPEAKING BEAT. On for the length of one utterance.
func set_speaking(on: bool) -> void:
	_voicing = on
	queue_redraw()


func is_speaking() -> bool:
	return _voicing


## How wide the breath swings right now, 0..BREATH_AMP. Pure, so the vitality
## easing can be asserted without a frame being drawn anywhere.
static func breath_amp(v: float) -> float:
	return BREATH_AMP * lerpf(DIM_FLOOR, 1.0, clampf(v, 0.0, 1.0))


func _process(delta: float) -> void:
	_t += delta
	_shimmer = maxf(_shimmer - delta / SHIMMER_S, 0.0)
	# The idle glance. Randomized so it never lands on a beat, and aimed at the
	# visitor when the room has told us where one is standing — a creature that
	# looked past the person who just walked in would read as broken.
	_next_glance -= delta
	if _next_glance <= 0.0:
		_next_glance = randf_range(GLANCE_MIN_S, GLANCE_MAX_S)
		if look_hint != Vector2.INF:
			glance(look_hint)
		else:
			var a := randf() * TAU
			glance(position + Vector2(cos(a), sin(a)) * body_radius * 2.2)
	_next_blink -= delta
	if _next_blink <= 0.0:
		_blink = 0.18
		_next_blink = randf_range(1.8, 4.5)
	_blink = maxf(_blink - delta, 0.0)
	_hop = maxf(_hop - delta * 2.0, 0.0)
	if _hop <= 0.0 and _hops_left > 0:
		_hops_left -= 1
		_hop = 1.0
		_target = _hop_to
	var was := position
	position = position.lerp(_target, minf(delta * 4.0, 1.0))
	# THE ROLL: a ball on a desk turns by the distance it travels over its
	# radius, about the axis across its travel. No snap at the end of a hop,
	# and a long slide rolls further than a short one.
	var moved := position - was
	if moved.length() > 0.05:
		_roll_axis = roll_axis(moved)
		_attitude = (Basis(_roll_axis, moved.length() / body_radius) * _attitude).orthonormalized()
	_face_deg = turn_toward(_face_deg, _face_to, minf(delta * FACE_RATE, 1.0))
	queue_redraw()


func _draw() -> void:
	# 1.00 -> 1.03 and back over BREATH_S, never below 1.0: the creature swells
	# on the in-breath rather than shrinking on the out, so a still frame is
	# always the character at its own size or a little more.
	var breathe := 1.0 + breath_amp(vitality) * (0.5 + 0.5 * sin(_t * TAU / BREATH_S))
	var squash := 1.0 + 0.18 * sin(_hop * PI)
	var r := body_radius * breathe
	var s := r / BODY_RADIUS  # feature scale, so a small Hexy keeps its face
	# A few pixels of wander, on two periods that do not divide into each other
	# so the path never repeats visibly. Drawn, not moved — `position` is the
	# room's to place.
	var drift := Vector2(sin(_t * 0.37), cos(_t * 0.29)) * DRIFT_PX * s
	# THE TURN. One transform over the whole creature — hexagon, eyes, pupils and
	# mouth in one piece — rather than six rotated point lists. The label is drawn
	# after this is undone, so the name stays level however far the body has spun.
	var turn := deg_to_rad(_face_deg)
	draw_set_transform(drift, turn if _facing else 0.0, Vector2.ONE)
	# The pupils track a point in the ROOM, so they are counter-rotated back out
	# of the body's frame: a Hexy turned east and glancing at something to the
	# north looks north, not east-of-east.
	var look := _look.rotated(-turn) if _facing else _look
	_draw_view(r, squash)
	var eye_open := 1.0 if _blink <= 0.0 else 0.12
	for side in [-1.0, 1.0]:
		var eye := Vector2(side * r * 0.40, -r * 0.12) + look * 8.0 * s
		_draw_ellipse(eye, 18.0 * s, 26.0 * s * eye_open, EYE_COLOR)
		if eye_open > 0.5:
			draw_circle(eye + look * 8.0 * s, 7.5 * s, PUPIL_COLOR)
	var mouth_y := r * 0.34
	var smile := (10.0 + 6.0 * _hop) * s
	draw_arc(Vector2(0, mouth_y - smile), 34.0 * s, TAU * 0.08, TAU * 0.42, 24,
		PUPIL_COLOR, 5.0 * s, true)
	# The nose: a small wedge on the rim at the front of the body, so a still
	# frame of a turned Hexy says which way it is turned without the viewer
	# having to read the eyes. Only when there is a direction to show.
	if _facing:
		var base := r * 0.98
		var fwd := Vector2(0, -1)  # the character's own front, before the transform
		draw_colored_polygon(PackedVector2Array([
			fwd * (base + NOSE_LEN * s),
			fwd * base + fwd.orthogonal() * NOSE_HALF * s,
			fwd * base - fwd.orthogonal() * NOSE_HALF * s]), _lit(edge_color))
	# Transform off. Everything below this line is written for a reader, not for
	# the creature, and readers do not tilt their heads. The drift stays: the
	# label belongs to the body it names and travels the three pixels with it.
	draw_set_transform(drift, 0.0, Vector2.ONE)
	# Outside the body's transform on purpose: the ring marks the PEER, not a
	# direction, so it must not swing round the rim as its owner turns. A mark
	# that moved would read as something the character is pointing at.
	if has_mind:
		_draw_mind(r)
	if label_beside and (label != "" or sublabel != ""):
		_draw_label(r)
	if _hex_shown and hex_beside:
		_draw_hexagram(r)


## THE 3D SCENE, built once. The camera sits on the hub normal looking at the
## origin with screen-up along E2, so the shell's frame matches the 2D face's.
## One sun from up-right, a little ambient so yin struts are never black.
func _build_view() -> void:
	_view = SubViewport.new()
	_view.transparent_bg = true
	_view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_view.size = Vector2i(8, 8)
	add_child(_view)
	var cam := Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.size = MM_PER_RADIUS * VIEW_SPAN
	cam.near = 10.0
	cam.far = 800.0
	_view.add_child(cam)
	cam.look_at_from_position(N * 400.0, Vector3.ZERO, E2)
	var sun := DirectionalLight3D.new()
	sun.light_energy = 0.8
	_view.add_child(sun)
	sun.look_at_from_position((N * 2.0 + E2 * 1.2 + E1 * 0.6) * 100.0, Vector3.ZERO, E2)
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color.WHITE
	e.ambient_light_energy = 0.35
	env.environment = e
	_view.add_child(env)
	_shell = Node3D.new()
	_view.add_child(_shell)
	_struts = _rods(6, STRUT_R_MM)
	_cords = _rods(24, CORD_R_MM)
	_shell.add_child(_struts)
	_shell.add_child(_cords)
	_core = MeshInstance3D.new()
	var sph := SphereMesh.new()
	sph.radius = CORE_R_MM
	sph.height = CORE_R_MM * 2.0
	sph.radial_segments = 24
	sph.rings = 12
	_core.mesh = sph
	var cm := StandardMaterial3D.new()
	cm.roughness = 0.6
	_core.material_override = cm
	_view.add_child(_core)
	_layout()


## A MultiMesh of unit cylinders, one per rod, coloured per instance.
static func _rods(n: int, radius: float) -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	var cyl := CylinderMesh.new()
	cyl.top_radius = radius
	cyl.bottom_radius = radius
	cyl.height = 1.0
	cyl.radial_segments = 8
	cyl.rings = 1
	mm.mesh = cyl
	mm.instance_count = n
	var mi := MultiMeshInstance3D.new()
	mi.multimesh = mm
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.roughness = 0.55
	mi.material_override = m
	return mi


## The transform that lays a unit cylinder from a to b, `thick` times its
## radius. A rod pointing straight down would have no shortest arc from up,
## so that one case is a half turn about x.
static func _rod(a: Vector3, b: Vector3, thick: float = 1.0) -> Transform3D:
	var d := b - a
	var len := d.length()
	var dir := d / len
	var basis: Basis
	if dir.dot(Vector3.UP) < -0.9999:
		basis = Basis(Vector3.RIGHT, PI)
	else:
		basis = Basis(Quaternion(Vector3.UP, dir))
	basis = basis * Basis.from_scale(Vector3(thick, len, thick))
	return Transform3D(basis, (a + b) * 0.5)


## THE POSTURE. Six struts placed from the hexagram bits, yang out and thick,
## yin in and thinner; twenty-four cords strung between the tips. Called from
## show_hexagram and once at build, never per frame. Before the first
## show_hexagram() the shell is all open, the rest posture: whole.
## `pulse` (0..1) is how far the CHANGING strut has travelled toward the line it
## is becoming: at 1 its two tips sit where the flipped hexagram would put them,
## so the moving line is a strut that actually moves, in and out on the beat.
func _layout(pulse: float = 0.0) -> void:
	if _view == null:
		return
	var bits := _hex_bits if _hex_shown else 0b111111
	var tips := Geo.tips(bits, EXT_MM, 0.0)
	if _hex_shown and _hex_changing >= 1 and _hex_changing <= 6 and pulse > 0.0:
		var i := _hex_changing - 1
		var flipped := Geo.tips(bits ^ (1 << i), EXT_MM, 0.0)
		tips[2 * i] = tips[2 * i].lerp(flipped[2 * i], pulse)
		tips[2 * i + 1] = tips[2 * i + 1].lerp(flipped[2 * i + 1], pulse)
	_mids.resize(30)
	for i in 6:
		var open := ((bits >> i) & 1) == 1
		_struts.multimesh.set_instance_transform(i,
			_rod(tips[2 * i], tips[2 * i + 1], 1.0 if open else 0.65))
		_mids[i] = (tips[2 * i] + tips[2 * i + 1]) * 0.5
	var cords: Array = Geo.cords()
	for k in cords.size():
		_cords.multimesh.set_instance_transform(k, _rod(tips[cords[k][0]], tips[cords[k][1]]))
		_mids[6 + k] = (tips[cords[k][0]] + tips[cords[k][1]]) * 0.5
	_strain = Geo.strains(tips)
	_pulse_laid = pulse


## Where the strut faces the glass: +1 nearest the camera, -1 furthest, for a
## rod whose midpoint is `mid` in the shell's own frame under the current roll.
func _depth(mid: Vector3) -> float:
	return clampf((_attitude * mid).dot(N) / Geo.U, -1.0, 1.0)


## THE COLOURS, per frame: the same _lit()/_rim() every other part of the
## creature reads, so mood, vitality, and the feedback states dim and lift the
## shell together with the bars. The changing strut breathes on its bar's
## pulse, alpha only. Taut cords bright, slack cords faint.
func _recolor() -> void:
	var body := _lit(body_color)
	var rim := _rim()
	var speed := _mood_speed()
	# THE MOVING LINE MOVES. The changing strut slides between the two hexagrams
	# on its bar's pulse; the shell is re-laid only while that pulse is running.
	var pulse := 0.0
	if _hex_shown and _hex_changing >= 1:
		# The breath only ever reaches 0.10 at its low point, so a raw 1-alpha
		# slide moved the strut a tenth of its travel and read as a twitch.
		# Normalised, the changing strut goes all the way out and all the way
		# back; snapped, it costs one relayout per step instead of one a frame.
		pulse = clampf((1.0 - hex_pulse_alpha(_t, speed)) / 0.90, 0.0, 1.0)
		pulse = snappedf(pulse, 0.05)
	if absf(pulse - _pulse_laid) > 0.01:
		_layout(pulse)
	for i in 6:
		var open := ((_hex_bits >> i) & 1) == 1 if _hex_shown else true
		var c := body if open else Color(body, 0.5)
		if i + 1 == _hex_changing:
			c.a *= 0.7 + 0.3 * hex_pulse_alpha(_t, speed)
		_struts.multimesh.set_instance_color(i, _shade(c, _depth(_mids[i])))
	for k in _strain.size():
		var c := Color(rim, 1.0 if _strain[k] > 0.002 else 0.62)
		_cords.multimesh.set_instance_color(k, _shade(c, _depth(_mids[6 + k])))
	_core.material_override.albedo_color = body


## Depth on the glass: a rod at the back is dimmer and a shade more clear than
## the same rod at the front, so the ball reads as a ball on a flat screen.
static func _shade(c: Color, depth: float) -> Color:
	var k := 0.60 + 0.40 * (depth * 0.5 + 0.5)
	return Color(c.r * k, c.g * k, c.b * k, c.a * (0.75 + 0.25 * (depth * 0.5 + 0.5)))


## THE BODY ON THE GLASS: the render target, drawn at the breathing size and
## the hop's squash, inside the same turn transform the face uses. The target
## is resized only when the body radius it was made for changes.
func _draw_view(r: float, squash: float) -> void:
	if _view == null:
		return
	_shell.basis = _attitude
	var side := int(ceil(body_radius * VIEW_SPAN))
	if _view.size.x != side:
		_view.size = Vector2i(side, side)
	_recolor()
	var half := r * VIEW_SPAN * 0.5
	draw_texture_rect(_view.get_texture(),
		Rect2(Vector2(-half, -half * squash), Vector2(half * 2.0, half * 2.0 * squash)), false)


## One thin ring, in the character's own edge colour, drawn just outside the
## rim. Not filled, not white, not animated: a visitor with a mind should be a
## shade different from one without, not the loudest thing on a quiet screen.
func _draw_mind(r: float) -> void:
	var s := r / BODY_RADIUS
	var at := Vector2(cos(MIND_ANGLE), sin(MIND_ANGLE)) * (r * 0.92)
	draw_arc(at, MIND_RADIUS * s, 0.0, TAU, 20, _lit(edge_color), 2.5 * s, true)


## THE SIX LINES, bottom-to-top, stacked beside the body, drawn OUTSIDE the
## body's turn transform — same reason the mind ring and the label are: a
## hexagram that swung round the rim as the creature turned would read as
## something the character is pointing at, not a fact about its own state.
## Width and spacing are `s`-scaled, so the skin holds together at any size a
## visitor or a small Hexy is drawn at.
func _draw_hexagram(r: float) -> void:
	var s := r / BODY_RADIUS
	var bar_w := r * 0.62
	# Floored, not merely scaled: at a phone's body_radius the six lines have to
	# stay six lines. A bar thinner than four pixels and a gap narrower than
	# seven close up into one grey block, which reads as no state at all.
	var bar_h := maxf(4.0, 8.0 * s)
	var line_gap := maxf(7.0, 14.0 * s)  # vertical space between the six lines
	var seg_gap := maxf(6.0, bar_w * 0.22)  # the gap that makes a yin line LOOK broken
	var x := r * 1.32  # clear of the rim, clear of the mind ring's angle
	var total_h := (bar_h * 6.0) + (line_gap * 5.0)
	var y0 := total_h / 2.0 - bar_h / 2.0  # line 1 (bottom) starts low
	var speed := _mood_speed()
	for i in 6:
		var line_no := i + 1  # 1..6, bottom-to-top
		var open := ((_hex_bits >> i) & 1) == 1
		var y := y0 - float(i) * (bar_h + line_gap)
		var col := _lit(HEX_COLOR)
		if line_no == _hex_changing:
			# THE CHANGING LINE BREATHES. Slow, ~2 s, alpha only — never a
			# colour shift, so it never edges toward a warning hue.
			col.a *= hex_pulse_alpha(_t, speed)
		if open:
			# YANG: one solid bar.
			_draw_hbar(Vector2(x, y), bar_w, bar_h, col)
		else:
			# YIN: two short bars with a gap between them — a broken line
			# LOOKS broken, the same grammar `pulse_sense.gd` feels through
			# denim.
			var half := (bar_w - seg_gap) / 2.0
			_draw_hbar(Vector2(x, y), half, bar_h, col)
			_draw_hbar(Vector2(x + half + seg_gap, y), half, bar_h, col)


## One bar, left edge at `at`, drawn in the room's frame (not the creature's
## own — see `_draw_hexagram`'s note on why this is outside the turn).
func _draw_hbar(at: Vector2, w: float, h: float, color: Color) -> void:
	draw_rect(Rect2(at.x, at.y - h / 2.0, w, h), color)


func _draw_label(r: float) -> void:
	var font := ThemeDB.fallback_font
	var size := int(maxf(14.0, r * 0.26))
	if label != "":
		var w := font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
		draw_string(font, Vector2(-w / 2.0, r + size * 1.3), label,
			HORIZONTAL_ALIGNMENT_LEFT, -1, size, EYE_COLOR)
	if sublabel != "":
		var s2 := int(maxf(12.0, size * 0.8))
		var w2 := font.get_string_size(sublabel, HORIZONTAL_ALIGNMENT_LEFT, -1, s2).x
		draw_string(font, Vector2(-w2 / 2.0, r + size * 1.3 + s2 * 1.25), sublabel,
			HORIZONTAL_ALIGNMENT_LEFT, -1, s2, Color(0.62, 0.70, 0.68))


func _draw_ellipse(center: Vector2, rx: float, ry: float, color: Color) -> void:
	var pts := PackedVector2Array()
	for i in 24:
		var a := TAU * i / 24.0
		pts.append(center + Vector2(cos(a) * rx, sin(a) * ry))
	draw_colored_polygon(pts, color)
