extends Node2D
## "Locate the others" — the visitor scene turned inside out.
##
## The visit screen answers "who is here"; the radar answers "where are they".
## Same registry, same fixes, a different projection: north-up dial, local Hexy
## small at the middle, one labelled blip per peer the presence registry knows
## about right now.
##
## Everything is drawn, nothing is loaded — the same rule hexy.gd follows.
##
## THREE THINGS THE DIAL PROMISES
## 1. A blip's *angle* is a real bearing (Geo.bearing_deg) seen from where the
##    phone is pointing: every peer sits at (their bearing - your heading), so
##    the top of the screen is the way you are looking and turning the phone
##    sweeps the other people round the dial until the one you want is at the
##    top. THE PEERS ARE THE ONLY THING THAT MOVES. Your own character is a
##    plain upright hexagon in the middle and NOTHING on this dial draws your
##    own heading as an object — see the facing section below. There is no mode
##    switch in front of this any more: a heading the platform stands behind
##    always seats the peers, because a dial with the cone deleted AND the peers
##    pinned would have nothing on it that moves when the phone turns, which is
##    not a radar.
##    Rotation of any kind is conditional on the compass being believable:
##    Android reports the magnetometer's calibration state, and at
##    LOW/UNRELIABLE this dial stops rotating anything and suppresses the
##    guidance arrow rather than turning confidently from a sensor the platform
##    has disowned. And the bearing is referenced to TRUE north once a fix
##    exists to compute a declination from — the caption says which north it
##    means, always.
## 2. A blip's *radius* is log-scaled distance, and how much to believe the
##    bearing is drawn as a BAND ALONG THAT PEER'S OWN RING — never as a wedge
##    from the middle. Nothing on this dial originates at your character.
##    A blip's *radius* is log-scaled distance. Rings at 10 m / 100 m / 1 km,
##    because the interesting range spans three decades and a linear dial spends
##    all its pixels on the far half.
## 3. A peer whose fix (or ours) is too coarse to place by is NOT dropped. They
##    are parked on an inner "direction unknown" ring, at a radius chosen by the
##    proximity class the transport reported (touch / room / far). Indoors that
##    is the normal case, and a radar that showed nothing indoors would be a
##    radar nobody trusts.
## 4. A peer close enough that the bearing between the two fixes is inside their
##    own error is pinned to a "with you" ring in the middle: the distance is
##    kept, the direction is refused, and the guidance arrow is not drawn. Two
##    6 m fixes 6 m apart is the case — see the close-range rule in geo.gd.
##
## 5. YOUR OWN HEADING IS NOT DRAWN AT ALL. RULED FINAL (2026-08-18): your own
##    Hexy is STATIC — "what is the point to have both rotating?" — and so is
##    everything else that used to carry your heading. The cone, the nose on
##    your body, the rim marker and the big degrees are GONE, and so is the
##    "hexy faces NNN°" caption: every one of them swept across the screen
##    as you turned, which is precisely the motion this dial was told to stop.
##    The heading is still READ, and it still decides where the peers sit —
##    each peer at (their bearing − your heading) — but it is never itself an
##    object on the screen. What moves is the other people. Nothing else.
##
## PRIVACY LAW (docs/ROADMAP.md): this node reads Presence.visitors and Geo and
## writes nothing anywhere. A peer that stops shouting is pruned by presence's
## own 6 s timeout and their blip vanishes with them. No history, no trail, no
## file — you can only see who is standing in the session with you.

const HexyScript = preload("res://scripts/creature/hexy_original.gd")
const Geo = preload("res://scripts/logic/senses/geo_original.gd")

signal toggled(open: bool)

# ── proximity classes (Phase 3, ladder 1b) ───────────────────────────────────
# A distance class, not metres. See IxMesh.kt / mesh_peer.gd for where they are
# minted and how honest each one is.
const CLS_TOUCH := "touch"
const CLS_ROOM := "room"
const CLS_FAR := "far"
## What a connected peer that told us nothing gets. Nearby exposes no RSSI once
## a connection is up, so "we are meshed, therefore roughly one room apart" is
## the most we can honestly say — see IxMesh.onBandwidthChanged.
const DEFAULT_CLASS := CLS_ROOM

# ── dial geometry ────────────────────────────────────────────────────────────
## Rings, in metres. Three decades: arm's length to the far end of a park.
const RING_M: Array[float] = [10.0, 100.0, 1000.0]
const RING_LABELS: Array[String] = ["10 m", "100 m", "1 km"]
## log10 of the outermost ring — the divisor that turns metres into a fraction.
const RING_DECADES := 3.0
## Where 1 m sits: the hub, so a peer at touching distance is outside our body
## rather than under it.
const HUB_FRAC := 0.34
## The "near you — direction unknown" ring, inside the hub, one radius per class.
const UNKNOWN_FRAC := {"touch": 0.12, "room": 0.20, "far": 0.28}
## The innermost ring of all: "with you". A peer whose fix and ours agree they
## are close enough that the bearing between them is noise (Geo.close_range) sits
## here, with their distance still written under them and no direction claimed.
## Inside the touch ring, because it is a nearer statement than any class.
const WITH_YOU_FRAC := 0.11

## How big the local Hexy is drawn at the middle of the dial, as a fraction of
## the character's natural body radius. Named because two other things now have
## to keep out of its way: the "with you" orbit and the nose marker.
const LOCAL_SCALE := 0.22
## The local Hexy's radius in pixels. It does not scale with the dial — the
## character is the same size on a phone and on a desktop — so the clearances
## computed from it are pixel clearances, not fractions.
const LOCAL_BODY_R := HexyScript.BODY_RADIUS * LOCAL_SCALE
## Air between our body and anybody sitting on the "with you" orbit. The bug
## this closes: a peer standing next to you was drawn *through* your face.
const WITH_YOU_CLEARANCE := 24.0
# ── uncertainty is a BAND ON THE PEER'S OWN RING ─────────────────────────────
# RULED (2026-08-18): "why does the cone always point to the neighbour hexy? the
# cone is supposed to represent the own user field viewer."
#
# A peer's uncertainty used to be an annulus SECTOR — a filled wedge starting
# just outside our body and opening out toward them. Two things were wrong with
# it and only one of them was cosmetic. The cosmetic one: a shape that starts at
# your character and opens outward is the universal drawing of A FIELD OF VIEW,
# so the reader kept reading a peer's error as their own view cone and concluded
# the rotation was faked. The structural one: every wedge on the dial began at
# the SAME POINT, so two peers meant two overlapping fans over the middle and
# three meant mush. It did not scale, and nothing that converges on the user can.
#
# So the uncertainty is drawn where the uncertainty IS: a smear ALONG THE PEER'S
# OWN RING, centred on their bearing, spanning the same ± half-angle, at their
# own distance radius, fading out at both ends. It says "somewhere along here",
# which is exactly what a bearing spread means. It belongs to the peer because
# it is drawn around the peer; NOTHING on this dial originates at your character
# any more, and the middle stays empty.

## Half the radial thickness of a band, in pixels. Thick enough to read as a
## band rather than as a stray arc, thin enough that it is obviously narrower
## than the gap between two rings.
const BAND_HALF_W := 13.0
## The empty circle in the middle of the dial: your body plus the same air the
## "with you" orbit is given. NOTHING is drawn inside it — no band, no caption,
## no peer. It replaces the old wedge's inner radius, and it is now a keepout
## rather than a start line, because nothing starts at the middle any more.
const CENTRE_KEEPOUT := LOCAL_BODY_R + WITH_YOU_CLEARANCE
## Least distance between two peers' radii before their bands are pushed apart.
## Two band thicknesses plus air, so two staggered bands read as two arcs.
const BAND_MIN_GAP := BAND_HALF_W * 2.0 + 10.0

# ── your own heading is not an object on this dial ───────────────────────────
# THE RULE (design, 2026-08-18, FINAL): YOUR OWN HEXY IS STATIC. THE OTHERS MOVE.
#
# Your character sits upright in the middle and never rotates — it is the fixed
# reference the rest of the picture is read against. The rings are fixed too,
# and the four cardinal letters merely follow north round the rim. What moves,
# and what the eye follows, is the OTHER PEOPLE: each peer sits at
# (their bearing - your heading), so turning the phone sweeps them round the
# dial until the one you want is at the top and you can walk at them. That is
# what this screen is for, and it is the only thing on it that turns.
#
# A previous round kept three drawings of your own heading — a wedge thrown from
# the centre, a nose on your body's rim, and a marker with big degrees running
# round the rim — on the grounds that they were "a mark on the world, not a
# rotation of your body". On a phone that is a distinction without a difference:
# all three swept as the phone turned, and the wedge was the largest moving
# thing on the screen. They are deleted, caption and all. A peer may still carry
# a small nose at their own heading: that is information about THEM.

## Close enough to "you are pointing at them" that a number would be noise. A
## person cannot hold a phone steadier than this while walking anyway.
const ON_TARGET_DEG := 12.0

const BLIP_R := 15.0
## How far a peer's facing nose sticks out past their dot.
const BLIP_NOSE := 13.0
## Tap radius. A 15 px dot with a 30 px reach is a 60 px touch target.
const BLIP_HIT_R := 30.0
## The compass button. Square and ≥ 48 px however small the dial gets.
const BUTTON_SIZE := 64.0
const BUTTON_MARGIN := 24.0

const DIAL_COLOR := Color(0.30, 0.52, 0.48, 0.55)
const RING_COLOR := Color(0.30, 0.52, 0.48, 0.32)
const TEXT_COLOR := Color(0.86, 0.93, 0.90)
const DIM_COLOR := Color(0.62, 0.70, 0.68)
const GUIDE_COLOR := Color(0.98, 0.78, 0.32)
const UNKNOWN_COLOR := Color(0.55, 0.60, 0.66, 0.40)

## Open or shut. Shut, this node draws only the compass button.
var open := false
## Where our body is; the owner keeps it fresh. Empty is the normal case.
var mine := {}
## Which way we are facing, degrees clockwise from north — true north when Geo
## has a declination, magnetic when it has not. 0 is both "we do not know" and
## "facing north", and they are drawn the same on purpose.
var heading := 0.0
## Draw the moving N tick and the heads-up caption only when a real sensor is
## feeding `heading`. Without one, a "N" that never moves is honest and a
## heads-up label would be a lie.
var heading_live := false
## Whether a heading has EVER arrived, live or since gone stale. Weaker than
## heading_live on purpose: it is what tells the caption whether a compass ever
## existed here at all. Nothing is drawn FROM it — your heading is not an object
## on this dial — but a caption claiming a mode with no sensor would be a lie.
var heading_seen := false
## Whether `heading` is referenced to true north. Only the caption reads it —
## the arithmetic is identical either way — but a dial that said "true" over a
## magnetic number would be worse than one that said nothing.
var heading_true := false
## The declination folded in, for the caption. Meaningless unless heading_true.
var declination := 0.0
## SENSOR_STATUS_ACCURACY_*, straight off the platform. See Geo.ACC_*.
var heading_accuracy := Geo.ACC_UNKNOWN
## How the phone is being held, and so which convention `heading` is measured
## in — Geo.POSE_FLAT or Geo.POSE_UPRIGHT. The arithmetic is the same either
## way; the caption says which, because a heading whose meaning changes in
## silence is the bug this dial was shipped with.
var pose := Geo.POSE_FLAT
## fabric id -> visitor info, borrowed (never copied, never kept) from Presence.
var visitors := {}
## fabric id -> distance class, from the transport. Missing = DEFAULT_CLASS.
var proximity := {}
## The peer we are being walked toward, or "".
var guide_id := ""

var _presence: Node = null
var _geo: Node = null
var _hexy: Node2D = null
## id -> screen position of its blip, rebuilt every draw; the tap hit-test reads
## exactly what the eye saw.
var _blips := {}
## Every caption box drawn this frame, in draw order. Rebuilt by _draw, read by
## the placer to keep the next string off the last one — and by the test.
var _labels: Array = []
## The boxes nothing may be written on: every committed caption, plus the
## non-text obstacles (our body, the guidance arrow) fenced off by _reserve.
var _keepout: Array = []


func _ready() -> void:
	z_index = 100
	set_process(true)


## Borrow the two live sources. Both optional: a test can set `visitors` and
## `mine` by hand and never build a scene tree at all.
func attach(presence: Node, geo: Node) -> void:
	_presence = presence
	_geo = geo
	if _presence != null:
		_presence.visitor_left.connect(_on_visitor_left)


func _on_visitor_left(id: String) -> void:
	# Guidance toward someone who walked out is guidance to nowhere. Drop it
	# rather than freeze the last number on screen.
	if guide_id == id:
		guide_id = ""
	proximity.erase(id)


## The transport says how near someone is. Any class we do not recognise is
## ignored rather than drawn wrong.
func note_proximity(id: String, cls: String) -> void:
	if cls == CLS_TOUCH or cls == CLS_ROOM or cls == CLS_FAR:
		proximity[id] = cls


func set_open(v: bool) -> void:
	if open == v:
		return
	open = v
	# THE BATTERY BARGAIN. A bearing is only worth a GNSS duty cycle while
	# somebody is looking at one, so the dial buys high accuracy when it opens
	# and gives it straight back when it shuts. Geo.set_mode is idempotent and
	# a no-op off Android, so this costs nothing on a desktop.
	if _geo != null and _geo.has_method("set_mode"):
		_geo.call("set_mode", open)
	if open:
		_hexy = HexyScript.new()
		# Small enough that the "with you" ring inside the hub is not drawn underneath
		# our own face. A peer standing next to you is the one blip that must not be
		# hidden by the marker for you.
		_hexy.body_radius = HexyScript.BODY_RADIUS * 0.22
		add_child(_hexy)
		_hexy.place(_center())
	else:
		guide_id = ""
		if _hexy != null and is_instance_valid(_hexy):
			_hexy.queue_free()
		_hexy = null
	queue_redraw()
	toggled.emit(open)


func toggle() -> void:
	set_open(not open)


func _process(_delta: float) -> void:
	if _presence != null:
		visitors = _presence.visitors
	if _geo != null:
		mine = _geo.current()
		if _geo.has_method("heading"):
			heading = _geo.call("heading")
			# has_live_heading(), not has_heading(). The first asks whether samples
			# are actually arriving; the second only whether a source exists, and a
			# source that has gone silent still answers true to it — which is how a
			# dial rotated the world by a seventeen-second-old number and looked
			# entirely healthy doing it. Guarded because an older Geo has no such
			# method, and there the two questions were the same question.
			heading_live = _geo.call("has_live_heading") \
				if _geo.has_method("has_live_heading") else _geo.call("has_heading")
			heading_seen = heading_live or (_geo.call("heading_stale") \
				if _geo.has_method("heading_stale") else false)
			heading_true = _geo.call("heading_is_true")
			declination = _geo.call("declination")
			heading_accuracy = _geo.call("heading_accuracy")
			if _geo.has_method("pose"):
				pose = _geo.call("pose")
	if _hexy != null and is_instance_valid(_hexy):
		_hexy.place(_center())
		# AND IT IS NEVER TURNED. See local_facing(): your own Hexy is the fixed
		# thing, and nothing else on this dial carries your heading either. The
		# peers are what move around you.
		if _hexy.has_facing():
			_hexy.unface()
	queue_redraw()


# ── compass honesty ──────────────────────────────────────────────────────────
# A magnetometer that has been near a laptop, a speaker or a car dashboard is
# not broken — it is uncalibrated, and Android says so through onAccuracyChanged.
# The only wrong response is to keep rotating the dial from it.
#
# So reliability gates the *rotation*, not the reading: at LOW or UNRELIABLE the
# dial goes back to being the north-up map it was before the compass existed,
# the guidance arrow is not drawn at all, and one short line says what to do
# about it. Recovery is automatic and needs no state — the level is read fresh
# every frame, so the dial comes back the instant the sensor does.

## The hint, when the compass cannot be believed. A figure-8 is the gesture
## Android's own calibration prompt asks for, so it is the one worth naming.
const UNRELIABLE_HINT := "compass unreliable — wave the phone in a figure-8"


## True when THE PICTURE MAY TURN: a real sensor is feeding us AND the platform
## has not told us to stop believing it.
##
## There used to be a `heads_up_mode` flag in front of this, off by default, and
## the default dial was a north-up map with a facing cone sweeping over it. With
## the cone deleted that default has NOTHING on it that moves when the phone
## turns — which is not a radar, it is a picture of one. So the flag is gone and
## the one remaining presentation is the honest one: the peers sit at
## (their bearing − your heading) and swing, the four cardinal letters swing with
## them so that N still points at north, and your own character stands still in
## the middle.
##
## Same predicate as compass_ok(), kept under its own name because "may the
## picture turn" and "may we point at somebody" are two different questions that
## happen to have the same answer.
func heads_up() -> bool:
	return compass_ok()


## THE ANGLE THE LOCAL CHARACTER IS DRAWN AT, AND IT IS ALWAYS ZERO.
##
## RULED (2026-08-18, final): YOUR OWN HEXY NEVER ROTATES. An earlier round of
## this had it spinning to the heading, and the answer was "what is the point of
## having both rotating?" — which is the right question. The local character is
## the FIXED REFERENCE the whole screen is read against: your body, upright, in
## the middle, not moving. Everything that means anything moves relative to it.
##
## The function is kept rather than deleted because it is the one place that
## decision is written down, and because a future reader will otherwise wire the
## heading into the character again on the reasonable-sounding grounds that it
## is available.
func local_facing() -> float:
	return 0.0


## The heading the drawing actually uses, and the ONLY way the heading reaches
## the screen at all: it is subtracted from every peer's bearing and from every
## cardinal's. Zero — a plain north-up map — whenever the compass is not to be
## believed, which is the one place that decision is made.
func effective_heading() -> float:
	return heading if heads_up() else 0.0


## True when a live compass exists AND the platform still stands behind it —
## the condition for pointing anywhere. The guidance arrow and the turn-by-turn
## line hang off this one, and so, now, does heads_up().
func compass_ok() -> bool:
	return heading_live and Geo.accuracy_trusted(heading_accuracy)


## True when a sensor is feeding us and the platform says not to trust it. This
## is the state the hint is drawn for; no sensor at all is silence, not a
## warning.
func compass_unreliable() -> bool:
	return heading_live and not Geo.accuracy_trusted(heading_accuracy)


# ── input ────────────────────────────────────────────────────────────────────

## ── THE ROSE COMES OFF THE ORACLE GLASS (owner, v8 m13) ─────────────────────
##
## "No other control exists on the glass." The oracle surface has ONE control,
## the round button at the bottom, and the compass button sitting in the
## top-right corner is a second one. It is not deleted — the classic stage is
## unchanged and gets it straight back — it is switched, by
## `oracle_wiring._quiet_the_classic_glass`, and nothing else may write it.
##
## THE PICTURE AND THE HIT-TEST GO TOGETHER. A rose that stopped being drawn but
## went on answering `button_hit` would be an INVISIBLE control, which is worse
## than the visible one the ruling is about; a rose drawn with no caller behind
## it is the "picture of a button" fault the plan already names. One flag, both
## ends, so neither can be forgotten.
var button_shown := true


func set_button_shown(on: bool) -> void:
	if button_shown == on:
		return
	button_shown = on
	queue_redraw()


## True when a tap landed on the compass button. Callers route it to toggle().
## Always false while the button is off the glass — see [set_button_shown].
func button_hit(at: Vector2) -> bool:
	return button_shown and button_rect().has_point(at)


func button_rect() -> Rect2:
	var size := _size()
	return Rect2(Vector2(size.x - BUTTON_SIZE - BUTTON_MARGIN, BUTTON_MARGIN),
		Vector2(BUTTON_SIZE, BUTTON_SIZE))


## A tap inside the open dial. Returns the peer now being guided to, or "".
## Guidance is a toggle: tapping while it runs cancels, whatever was under the
## finger — one gesture in, the same gesture out.
func tap(at: Vector2) -> String:
	if not open:
		return ""
	if guide_id != "":
		guide_id = ""
		return ""
	guide_id = blip_at(at)
	return guide_id


## The blip under a point, nearest wins. Reads the positions the last _draw()
## actually used, so what you see is what you can hit.
func blip_at(at: Vector2) -> String:
	var best := ""
	var best_d := BLIP_HIT_R
	for id in _blips:
		var d: float = (_blips[id] as Vector2).distance_to(at)
		if d <= best_d:
			best_d = d
			best = id
	return best


## Where each blip currently sits, for a test (and for the hit-test above).
func blip_positions() -> Dictionary:
	return _blips.duplicate()


# ── the mapping ──────────────────────────────────────────────────────────────
# Statics, so the dial's arithmetic can be checked without a viewport, a radio
# or a fix anywhere in sight — the same bargain geo.gd struck.


## Bearing (degrees clockwise from north) to a screen direction, north up.
## Screen y grows downward, so north is -y and east is +x.
##
## This is the *absolute* mapping and it never changes. Heads-up is applied by
## turning the bearing before it gets here (see `screen_bearing`), not by
## teaching this function about the compass — so the one function every test
## pins stays the one function with no state in it.
static func dial_dir(bearing: float) -> Vector2:
	var rad := deg_to_rad(bearing)
	return Vector2(sin(rad), -cos(rad))


## A true bearing, seen from a person facing `heading`. This is the whole of
## heads-up: subtract where you are looking from where the thing is, and what
## is in front of you is at the top of the screen.
##
## heading 0 returns the bearing untouched, which is why a desktop with no
## compass draws precisely the north-up dial it always drew.
static func screen_bearing(bearing: float, heading: float) -> float:
	return fposmod(bearing - heading, 360.0)


## The inner and outer radius of the band drawn for a peer sitting `dist_px`
## from the middle. The band straddles the peer's own ring, so the peer marker
## is always at its centre — that is what makes the band read as THEIRS.
##
## The inner edge is floored at the central keepout, so no band, however near
## its peer, can ever creep in over the local character. Every peer radius is
## floored above that anyway (see min_peer_radius); the floor here is the belt
## to that pair of braces, and the one line a test can point at.
static func band_inner(dist_px: float) -> float:
	return maxf(dist_px - BAND_HALF_W, CENTRE_KEEPOUT)


static func band_outer(dist_px: float) -> float:
	return maxf(dist_px + BAND_HALF_W, CENTRE_KEEPOUT + BAND_HALF_W * 2.0)


## The nearest the middle any peer may be seated, so that the band drawn around
## them still clears the keepout on its inner side without being clipped.
static func min_peer_radius() -> float:
	return CENTRE_KEEPOUT + BAND_HALF_W


## Radius of the "with you" orbit, in pixels. A fraction of the dial, floored so
## a peer sitting on it can never be drawn underneath our own body: the local
## Hexy is a fixed pixel size, so on a small dial the fraction alone is not
## enough and a peer "right here" disappeared behind our face.
static func with_you_radius(r_max: float) -> float:
	return maxf(maxf(r_max * WITH_YOU_FRAC,
		LOCAL_BODY_R + BLIP_R + WITH_YOU_CLEARANCE), min_peer_radius())


## The radius a placeable peer is actually seated at: log-scaled distance,
## floored so that the band drawn around them never reaches the keepout. On a
## phone-sized dial the floor never bites — the hub alone is twice it — but a
## small dial used to seat a near peer close enough that their band would have
## been clipped by the middle, and a clipped band is a band that looks like it
## came from us.
static func peer_radius(distance_m: float, r_max: float) -> float:
	return maxf(log_radius(distance_m, r_max), min_peer_radius())


## The seat for one of `count` peers sharing a ring, evenly spaced from a base
## angle the group itself picks. Two people who are both simply "with you" have
## no directions to tell apart, so the dial does the next honest thing: it gives
## them different seats rather than stacking them into one unreadable blob.
static func seat_angle(base_id: String, index: int, count: int) -> float:
	if count <= 1:
		return unknown_angle(base_id)
	return fposmod(unknown_angle(base_id) + 360.0 * float(index) / float(count), 360.0)


## Offset from the dial centre for a peer at `bearing` and `radius` pixels.
static func dial_offset(bearing: float, radius: float) -> Vector2:
	return dial_dir(bearing) * radius


## Distance in metres to a dial radius in pixels. Log over three decades: 1 m
## sits on the hub, 1 km on the rim, and every ring is one third of the way
## further out. Monotonic non-decreasing in distance and clamped at both ends,
## so a peer 40 km away is drawn on the rim rather than off the screen.
static func log_radius(distance_m: float, r_max: float) -> float:
	var hub := r_max * HUB_FRAC
	if distance_m <= 1.0:
		return hub
	var t := clampf(log(distance_m) / log(10.0) / RING_DECADES, 0.0, 1.0)
	return lerpf(hub, r_max, t)


## Radius of the inner "direction unknown" ring for a distance class. Nearer
## classes park nearer the middle, so the dial still ranks people even when it
## cannot place them.
static func unknown_radius(cls: String, r_max: float) -> float:
	return r_max * float(UNKNOWN_FRAC.get(cls, UNKNOWN_FRAC[DEFAULT_CLASS]))


## A stable angle for an unplaceable peer, so two of them do not stack and
## neither one wanders between frames. Their direction is unknown, not random —
## the dial says so in words on the ring — but a seat has to be picked and this
## picks the same one every time.
static func unknown_angle(id: String) -> float:
	return float(hash(id) % 3600) / 10.0


## Everything the dial needs for one peer, from the two fixes and the class.
## Pure: hand it dictionaries, get a dictionary back.
##
## `placed` is the honest bit — true only when BOTH fixes are placeable
## (Geo.is_placeable, i.e. fine enough to say where in a room somebody stands).
## A 2000 m cached network fix is a real position that cannot place anyone, and
## believing one is what broke visiting on device; the radar refuses the same
## way and parks the peer on the unknown ring instead.
##
## `bearing` is the true-north bearing and never moves when you turn — it is a
## fact about the two bodies. `screen` is that bearing seen from where the phone
## is pointing, and it is the only one the drawing uses. Keeping both is what
## lets guidance say "bearing 47°" while the arrow points up.
##
## `close` is the third state, and it is neither of the other two. Two placeable
## fixes whose separation is inside their combined error (Geo.close_range) know
## *how far* apart the two people are and not *which way* — so the distance is
## kept, the bearing is refused, and the peer is pinned to the "with you" ring in
## the middle. See the close-range rule in geo.gd for why the arrow would be
## noise. Above the threshold nothing about this function changes at all.
##
## `seat_deg` overrides the hash-picked seat for the two ring cases, and is how
## plot_all spaces out several peers who all landed on the same ring. Negative
## means "pick your own", which is what a lone plot() call wants.
static func plot(mine_fix: Dictionary, info: Dictionary, cls: String,
		r_max: float, id: String = "", heading: float = 0.0,
		seat_deg: float = -1.0) -> Dictionary:
	var theirs: Variant = info.get("geo", null)
	var placed := Geo.is_placeable(mine_fix) and Geo.is_placeable(theirs)
	var close := placed and Geo.close_range(mine_fix, theirs)
	var out := {
		"name": String(info.get("name", "hexy")),
		"hue": float(info.get("hue", 0.45)),
		"cls": cls,
		"placed": placed,
		"close": close,
		"bearing": -1.0,
		"screen": -1.0,
		"distance": -1.0,
		# Which way THEY are facing, as a true bearing and as the screen angle to
		# draw it at. -1.0 for a peer who sent no heading, and every reader must
		# treat that as "upright, direction unknown" rather than as north.
		"head": Geo.heading_of(info.get("head", null)),
		"head_screen": -1.0,
		# Half-angle of the uncertainty band, degrees. -1.0 for a peer nobody can
		# place at all — there is no geometry to compute it from.
		"spread": -1.0,
		# True when the spread has eaten the whole circle and the peer is drawn as
		# a full band round the dial — "somewhere around you" — instead of as a
		# direction.
		"ring": false,
		# How far from the middle they are seated, in pixels. The band is drawn
		# around THIS, which is the whole of the new rule, so it is a field
		# rather than something every reader recomputes from the offset.
		"radius": 0.0,
	}
	if out["head"] >= 0.0:
		# A peer's facing lives in the same frame as everything else on the dial:
		# north-up by default, so it is drawn at their heading untouched; rotated
		# by ours in heads-up, exactly like their bearing is.
		out["head_screen"] = screen_bearing(float(out["head"]), heading)
	if placed:
		# ONE PATH FOR EVERY PLACEABLE PEER, near or far. The old code had two, and
		# the near one refused to say a direction at all — which is why a peer six
		# metres away sat in the middle of the dial and did not move when the phone
		# turned. They now sit at the real bearing like anybody else, and how much
		# that bearing can be believed is carried by the ANGULAR WIDTH of the band
		# smeared along their own ring rather than by whether they were drawn at
		# all.
		out["bearing"] = Geo.bearing_deg(mine_fix, theirs)
		out["screen"] = screen_bearing(out["bearing"], heading)
		out["distance"] = Geo.distance_m(mine_fix, theirs)
		out["spread"] = Geo.bearing_spread_deg(mine_fix, theirs)
		out["ring"] = Geo.bearing_is_ring(mine_fix, theirs)
		if bool(out["ring"]):
			# Fully degenerate: the two error circles overlap so far that every
			# bearing is as good as every other. A full ring band, not an arc of
			# one, and a seat on
			# it rather than a direction — the one case where refusing really is
			# the honest answer, and it is now rare instead of routine.
			var ring_id := id if id != "" else String(info.get("name", "hexy"))
			var ring_a := seat_deg if seat_deg >= 0.0 else unknown_angle(ring_id)
			out["radius"] = with_you_radius(r_max)
			out["offset"] = dial_offset(ring_a, float(out["radius"]))
		else:
			out["radius"] = peer_radius(float(out["distance"]), r_max)
			out["offset"] = dial_offset(out["screen"], float(out["radius"]))
	else:
		# An unplaceable peer's seat is NOT rotated. The seat is a place to sit,
		# not a direction — turning the phone must not make a peer whose
		# direction is explicitly unknown appear to swing about the dial.
		var seat := id if id != "" else String(info.get("name", "hexy"))
		var a := seat_deg if seat_deg >= 0.0 else unknown_angle(seat)
		out["radius"] = maxf(unknown_radius(cls, r_max), min_peer_radius())
		out["offset"] = dial_offset(a, float(out["radius"]))
	return out


## The whole dial in one call: id -> plot(). What _draw() iterates and what the
## tests assert against.
## Two passes, and the second one is the whole reason this is not just a loop.
## Peers whose direction is refused (close range) or unknown (coarse fix) all
## land on ONE ring, and a hash picks their seat — which means two of them can
## be two degrees apart and draw as a single smear with two names printed
## through each other. So: group them by the ring they landed on, sort for
## determinism, and space the group evenly round its own ring.
static func plot_all(mine_fix: Dictionary, all: Dictionary, prox: Dictionary,
		r_max: float, heading: float = 0.0) -> Dictionary:
	var groups := {}   # ring key -> sorted ids sharing it
	for id in all:
		var cls := String(prox.get(id, DEFAULT_CLASS))
		var theirs: Variant = all[id].get("geo", null)
		var placed := Geo.is_placeable(mine_fix) and Geo.is_placeable(theirs)
		var key := ""
		if placed and Geo.bearing_is_ring(mine_fix, theirs):
			# Only the fully degenerate share a ring now. A merely-uncertain peer
			# has a real bearing and sits on it, so there is nothing to space out.
			key = "with-you"
		elif not placed:
			key = "unknown:" + cls
		if key == "":
			continue
		if not groups.has(key):
			groups[key] = []
		(groups[key] as Array).append(id)
	var seats := {}
	for key in groups:
		var ids: Array = groups[key]
		ids.sort()
		for i in ids.size():
			seats[ids[i]] = seat_angle(String(ids[0]), i, ids.size())
	var out := {}
	for id in all:
		out[id] = plot(mine_fix, all[id], String(prox.get(id, DEFAULT_CLASS)),
			r_max, id, heading, float(seats.get(id, -1.0)))
	stagger_bands(out)
	return out


## THE SECOND HALF OF MAKING BANDS SCALE. Seats alone are not enough: two peers
## can be at genuinely similar distances AND genuinely similar bearings, and
## then their two bands are two arcs at the same radius overlapping in angle —
## one smear again, with two names on it, which is the failure the wedges had.
##
## A band cannot be moved in angle without lying about the bearing, and it
## cannot be narrowed without lying about the spread. What it CAN be is moved a
## few pixels in RADIUS: distance is already log-scaled and drawn to a ring, and
## a peer nudged one band-width outward still reads at the same distance while
## reading unambiguously as a second arc. So that is the one degree of freedom
## this uses, and it uses the least of it that separates the pair.
##
## Ascending radius, greedy, deterministic: whoever is nearer keeps their seat
## and the next one out is pushed clear of them. Ring peers span every bearing,
## so they conflict with anything at their radius by definition.
static func stagger_bands(plots: Dictionary) -> void:
	var order := []
	var done := []
	for id in plots:
		var pp: Dictionary = plots[id]
		if not bool(pp.get("placed", false)):
			continue
		if bool(pp.get("ring", false)):
			# A full ring band belongs to the "around you" orbit and is named by
			# it. Moving one off its own ring would break the one thing that ring
			# says, so ring peers are ANCHORS: never moved, always obstacles.
			done.append(pp)
		else:
			order.append(id)
	order.sort_custom(func(a, b):
		var ra := float((plots[a] as Dictionary)["radius"])
		var rb := float((plots[b] as Dictionary)["radius"])
		return ra < rb if not is_equal_approx(ra, rb) else String(a) < String(b))
	for id in order:
		var p: Dictionary = plots[id]
		var rad := float(p["radius"])
		for q in done:
			var qr := float(q["radius"])
			if absf(rad - qr) >= BAND_MIN_GAP:
				continue
			if not bands_overlap(p, q):
				continue
			rad = qr + BAND_MIN_GAP
		if not is_equal_approx(rad, float(p["radius"])):
			var dir := (p["offset"] as Vector2).normalized()
			if dir == Vector2.ZERO:
				dir = Vector2(0, -1)
			p["radius"] = rad
			p["offset"] = dir * rad
		done.append(p)


## Do these two peers' bands cover any bearing in common? A ring peer covers
## every bearing there is, so it always does.
static func bands_overlap(a: Dictionary, b: Dictionary) -> bool:
	if bool(a.get("ring", false)) or bool(b.get("ring", false)):
		return true
	var ha := float(a.get("spread", -1.0))
	var hb := float(b.get("spread", -1.0))
	if ha < 0.0 or hb < 0.0:
		return false
	var gap := absf(angle_gap_deg(float(a["screen"]), float(b["screen"])))
	# A little air on top of the two half-angles: two bands whose ends merely
	# touch are still one continuous smear to the eye.
	return gap < ha + hb + 4.0


## The shortest way round from one screen angle to another, in degrees, always
## in [-180, 180].
static func angle_gap_deg(a: float, b: float) -> float:
	return fposmod(b - a + 180.0, 360.0) - 180.0


# ── label layout ─────────────────────────────────────────────────────────────
# On device the dial printed "with you" straight through "hexy-fab4  1 m ·
# right here" and the result was an unreadable smear of two true sentences. Text
# is the one thing on this dial that cannot be allowed to land where the
# arithmetic says: a blip drawn 3 px from another blip is still two blips, but a
# caption drawn 3 px from another caption is neither caption.
#
# So every string on the dial goes through one placer. It keeps the rectangles
# it has already committed to and nudges each new one vertically — down first,
# then up, in whole line-heights — until it is clear of all of them. Order is
# priority: whatever is drawn first keeps its place.

## Breathing room around a caption, so two lines that merely touch still read.
const LABEL_PAD := 3.0
## How many nudges before the placer gives up and draws it where it landed. A
## caption slightly overlapping is better than a caption a screen away from the
## thing it names.
const LABEL_TRIES := 12


## The box a string drawn at `at` covers. draw_string puts the baseline on
## `at.y`, so the box straddles it: mostly above, a little below.
static func label_rect(at: Vector2, width: float, size: int, centered: bool) -> Rect2:
	var x := at.x - (width / 2.0 if centered else 0.0)
	return Rect2(Vector2(x - LABEL_PAD, at.y - size * 0.82 - LABEL_PAD),
		Vector2(width + LABEL_PAD * 2.0, size * 1.12 + LABEL_PAD * 2.0))


## True when a box is clear of every box already committed.
static func rect_free(r: Rect2, taken: Array) -> bool:
	for t in taken:
		if r.intersects(t as Rect2):
			return false
	return true


## Where a caption actually goes. Returns the box; the caller draws at the
## offset between it and what it asked for.
static func place_rect(want: Rect2, taken: Array) -> Rect2:
	if rect_free(want, taken):
		return want
	var step := want.size.y
	for i in range(1, LABEL_TRIES + 1):
		for dir in [1.0, -1.0]:
			var r := Rect2(want.position + Vector2(0, dir * step * i), want.size)
			if rect_free(r, taken):
				return r
	return want


## Every caption box the last _draw() committed, in draw order. The test reads
## this and asserts no two of them intersect.
func label_rects() -> Array:
	return _labels.duplicate()


## Fence off a piece of the dial that is not text and must not be written on:
## our own body, the guidance arrow. The placer treats these exactly like a
## committed caption, which is the whole trick — the first version of this
## nudged a peer's name clear of another peer's name and straight onto our face,
## because a face is not a rectangle it had ever been told about.
func _reserve(r: Rect2) -> void:
	_keepout.append(r)


# ── drawing ──────────────────────────────────────────────────────────────────

func _size() -> Vector2:
	var vp := get_viewport()
	return vp.get_visible_rect().size if vp != null else Vector2(1080, 1920)


func _center() -> Vector2:
	return _size() / 2.0


func dial_radius() -> float:
	var size := _size()
	return minf(size.x, size.y) * 0.42


func _draw() -> void:
	_draw_button()
	if not open:
		return
	var c := _center()
	var r := dial_radius()
	_labels = []
	_keepout = []
	draw_circle(c, r, Color(0.06, 0.09, 0.11, 0.92))
	var plots := plot_all(mine, visitors, proximity, r, effective_heading())
	# THE FENCES GO UP BEFORE ANY WORD IS WRITTEN. Our own face and the guidance
	# arrow are the two things on this dial that are neither text nor movable,
	# and every caption placed after this point knows to stay off them.
	# The fence is CENTRE_KEEPOUT wide, not LOCAL_BODY_R: nothing at all is
	# drawn inside that circle any more — no band, no peer, no word — and a
	# caption nudged into it would be the only thing in the middle of the dial,
	# which is precisely the reading this screen has just spent a round deleting.
	_reserve(Rect2(c - Vector2.ONE * (CENTRE_KEEPOUT + 6.0),
		Vector2.ONE * (CENTRE_KEEPOUT + 6.0) * 2.0))
	var arrow := _arrow_points(c, r, plots)
	if not arrow.is_empty():
		_reserve(_bounds(arrow))
	# And every blip. A dot is not text either, and the dial printed "otto
	# 400 m" straight through otto — the caption had dodged the S tick and
	# landed on the very peer it was naming.
	for id in plots:
		var seat: Vector2 = c + (plots[id]["offset"] as Vector2)
		# Wide enough for the facing nose too, whichever way it happens to point:
		# a caption written through a peer's nose is the same bug as one written
		# through the peer.
		var keep := BLIP_R + 4.0 \
			+ (BLIP_NOSE if float(plots[id].get("head_screen", -1.0)) >= 0.0 else 0.0)
		_reserve(Rect2(seat - Vector2.ONE * keep, Vector2.ONE * keep * 2.0))
	# The uncertainty bands go down FIRST, under the rings and under every peer:
	# they are ground, not furniture. One per placeable peer, drawn at that
	# peer's own radius, and the reason a peer can be walked toward at all.
	for id in plots:
		_draw_band(c, r, plots[id])
	_draw_rings(c, r)
	_draw_north(c, r)
	_blips = {}
	var anyone_ring := false
	for id in plots:
		var p: Dictionary = plots[id]
		var at: Vector2 = c + (p["offset"] as Vector2)
		_blips[id] = at
		anyone_ring = anyone_ring or bool(p.get("ring", false))
		_draw_blip(c, at, p, id == guide_id)
	# The innermost ring is only named while somebody is sitting on it: an empty
	# dial with the words "with you" in the middle of it would be a lie.
	if anyone_ring:
		# Off to the ring's left edge, left-aligned and drawn LAST of the inner
		# text, so the peers who are actually sitting on the ring get their
		# captions placed first and this one moves out of their way.
		var wr := with_you_radius(r)
		_text(c + Vector2(-wr - 74.0, -wr * 0.55), "around you", GUIDE_COLOR, 18, false)
	if guide_id != "" and plots.has(guide_id):
		_draw_guidance(c, r, plots[guide_id], arrow)
	elif plots.is_empty():
		_text(c + Vector2(0, r * 0.62), "nobody else is here", DIM_COLOR, 26, true)


func _draw_rings(c: Vector2, r: float) -> void:
	for i in RING_M.size():
		var rr := log_radius(RING_M[i], r)
		draw_arc(c, rr, 0.0, TAU, 96, RING_COLOR, 2.0, true)
		# Inside the ring, not on it: the outermost label would otherwise sit on
		# top of the N tick, and a dial whose scale collides with its compass
		# points is a dial you have to squint at.
		_text(c + Vector2(8, -rr + 22), RING_LABELS[i], DIM_COLOR, 20, false)
	draw_arc(c, r, 0.0, TAU, 128, DIAL_COLOR, 3.0, true)
	# The unknown ring, drawn once at its widest so the words have a home.
	var ur := unknown_radius(CLS_FAR, r)
	draw_arc(c, ur, 0.0, TAU, 64, UNKNOWN_COLOR, 2.0, true)
	# The ring's name goes on its EDGE, left-aligned, not centred under it: a
	# caption centred on a ring is centred on the very seats the ring exists to
	# hold, and that is how "with you" came to be printed through a peer's name.
	_text(c + Vector2(ur * 0.72 + 12.0, ur * 0.72 + 20.0),
		"near you — direction unknown", UNKNOWN_COLOR, 18, false)
	# The "with you" ring, innermost of all. Drawn always, so the middle of the
	# dial has a named place for somebody to be rather than a blip that appears
	# to have fallen down a hole.
	draw_arc(c, with_you_radius(r), 0.0, TAU, 48, GUIDE_COLOR * Color(1, 1, 1, 0.45),
		2.0, true)


## The compass rose. Every cardinal is drawn at its screen bearing, so with the
## phone facing east the E tick is at the top and N has swung round to the left
## — the top of the screen is where you are looking, and north is wherever north
## happens to be from there. Four small letters on the rim; the peers are what
## the eye actually follows.
##
## With no compass the heading is 0, every tick lands where it always did, and
## the caption is not drawn at all.
func _draw_north(c: Vector2, r: float) -> void:
	# Lit whenever a compass we are allowed to believe is running — the same
	# condition that lets the picture turn at all.
	var ok := compass_ok()
	# THE CAPTION GOES DOWN FIRST, BEFORE THE CARDINALS. The placer nudges each
	# new string clear of the ones already committed, so whatever is written
	# last is the thing that jumps — and with the cardinals wandering round the
	# rim, a caption written after them moved every time one drifted near the
	# top. It is OUR line, it says nothing that changes when the phone turns, and
	# it must not move: so it claims its box first and the letters dodge it.
	var said := north_caption()
	if said != "":
		_text(c + Vector2(0, -r - 48.0), said,
			GUIDE_COLOR if (compass_unreliable() or not ok) else DIM_COLOR,
			18, true)
	var cardinals := {0.0: "N", 90.0: "E", 180.0: "S", 270.0: "W"}
	for b in cardinals:
		var sb := screen_bearing(b, effective_heading())
		var d := dial_dir(sb)
		var north := is_zero_approx(b)
		draw_line(c + d * (r - (26.0 if north else 18.0)), c + d * r,
			GUIDE_COLOR if (north and ok) else DIAL_COLOR,
			3.0 if north else 2.0, true)
		_text(c + d * (r + 22.0), String(cardinals[b]),
			TEXT_COLOR if (north and ok) else DIM_COLOR, 22, true)


## THE ONE LINE OF PROSE ON THIS DIAL, AND IT DOES NOT MOVE.
##
## It used to name your own heading in the middle of it,
## and the middle of that ran like a stopwatch as the phone turned — one more
## drawing of your own heading, in the place it was easiest to leave in by
## accident. What survives is only what does NOT change when you turn: which
## north the bearings are referenced to, the declination folded in, and which way
## the phone is being held. Where YOU are pointing is said by the peers, by
## swinging; it is never said in words.
##
## Pulled out of _draw_north so a test can read it. A caption is the one thing on
## a drawn dial that can be asserted about directly, and the assertion worth
## making is that the string is byte-identical at every heading.
func north_caption() -> String:
	if compass_unreliable():
		# The picture has stopped turning, and the person holding it is entitled
		# to know why and what to do about it.
		return UNRELIABLE_HINT
	if compass_ok():
		var said := "magnetic north — no fix yet"
		if heading_true:
			said = "true north  ·  decl %+.1f°" % declination
		# The pose, quietly, at the end. Upright is the pose this dial is
		# normally read in, so it earns no fanfare — but the two poses measure
		# the heading through different axes, and when the bearings look odd the
		# first question worth answering is which one produced them.
		return said + "  ·  " + pose
	if heading_seen:
		# The samples stopped. The peers are still seated at the last heading
		# that arrived, and that is worth saying — without saying what it was.
		return "compass quiet — the peers show the last heading"
	# No sensor has ever spoken here. Silence is the honest caption.
	return ""


## HOW MUCH TO BELIEVE THE DIRECTION, drawn as a SMEAR ALONG THEIR OWN RING.
##
## Not a wedge from the middle — see the ruling at the top of the constants. The
## band is centred on the peer's bearing, drawn at the peer's own distance
## radius, and spans the same ± half-angle the wedge used to span
## (Geo.bearing_spread_deg). A narrow one is "they are right there"; a wide one
## smears most of the way round their ring; a fully degenerate one closes into a
## complete ring at their radius, which is the natural limit of the same picture
## and reads as "somewhere around you" without a single new shape.
##
## The ends fade out. A hard-edged slice invites the eye to read the edges as
## boundaries in the world; a band that dissolves says "somewhere along here",
## which is what a bearing spread actually means.
func _draw_band(c: Vector2, r: float, p: Dictionary) -> void:
	var spread := float(p.get("spread", -1.0))
	if spread < 0.0:
		return
	var rad := float(p.get("radius", 0.0))
	if rad <= 0.0:
		rad = (p["offset"] as Vector2).length()
	var inner := band_inner(rad)
	var outer := band_outer(rad)
	var hue := fposmod(float(p["hue"]), 1.0)
	var core := Color.from_hsv(hue, 0.45, 0.85, 0.30)
	if bool(p.get("ring", false)) or spread >= 180.0:
		# The whole circle, at their radius. No fade, because a ring has no ends
		# to fade — every bearing is equally theirs.
		draw_arc(c, rad, 0.0, TAU, 96, core, outer - inner, true)
		return
	var b := float(p["screen"])
	# One simple polygon: out along the far edge of the band and back along the
	# near edge, with per-vertex alpha so the two ends dissolve.
	var steps := 40
	var pts := PackedVector2Array()
	var cols := PackedColorArray()
	for i in steps + 1:
		var t := float(i) / float(steps)
		pts.append(c + dial_dir(b - spread + 2.0 * spread * t) * outer)
		cols.append(core * Color(1, 1, 1, _band_fade(t)))
	for i in steps + 1:
		var t := 1.0 - float(i) / float(steps)
		pts.append(c + dial_dir(b - spread + 2.0 * spread * t) * inner)
		cols.append(core * Color(1, 1, 1, _band_fade(t)))
	draw_polygon(pts, cols)
	# A brighter line down the middle of the band, fading with it. It is what
	# makes a wide, faint band still read as an arc at a definite distance
	# rather than as a wash of tint.
	var mid := (inner + outer) * 0.5
	for i in steps:
		var t0 := float(i) / float(steps)
		var t1 := float(i + 1) / float(steps)
		draw_line(c + dial_dir(b - spread + 2.0 * spread * t0) * mid,
			c + dial_dir(b - spread + 2.0 * spread * t1) * mid,
			core * Color(1, 1, 1, 1.8 * _band_fade((t0 + t1) * 0.5)), 2.0, true)


## The alpha profile along a band, 0 at either end and 1 across the middle
## third. `t` runs 0..1 from one end of the span to the other.
static func _band_fade(t: float) -> float:
	var e := minf(t, 1.0 - t) * 2.0        # 0 at the ends, 1 at the centre
	return clampf(e / 0.34, 0.0, 1.0)


func _draw_blip(c: Vector2, at: Vector2, p: Dictionary, guided: bool) -> void:
	var col := Color.from_hsv(fposmod(float(p["hue"]), 1.0), 0.52, 0.86)
	if not bool(p["placed"]):
		col = col.lerp(UNKNOWN_COLOR, 0.35)
	draw_circle(at, BLIP_R, col)
	# Their facing, as a nose on their dot. A blip is too small to be a
	# character, so the turn is carried by the one feature that survives at this
	# size. Drawn only when they actually told us — a peer on an older build, or
	# one whose relay stripped the field, gets a plain round dot and no claim.
	var hs := float(p.get("head_screen", -1.0))
	if hs >= 0.0:
		var hd := dial_dir(hs)
		draw_colored_polygon(PackedVector2Array([
			at + hd * (BLIP_R + BLIP_NOSE),
			at + hd * BLIP_R * 0.5 + hd.orthogonal() * BLIP_R * 0.55,
			at + hd * BLIP_R * 0.5 - hd.orthogonal() * BLIP_R * 0.55]), col)
	if guided:
		draw_arc(at, BLIP_R + 8.0, 0.0, TAU, 32, GUIDE_COLOR, 3.0, true)
	var caption := String(p["name"])
	if bool(p.get("ring", false)):
		# No direction survives here, and the caption says so in words rather
		# than letting a seat on a ring imply one.
		caption += "  %s · somewhere around you" % _metres(float(p["distance"]))
	elif bool(p["placed"]):
		# THE NUMBER THAT MAKES THE BAND HONEST. "6 m" alone invites the reader
		# to trust a direction that might be sixty degrees wide; "±59° · 6 m"
		# tells them how far to trust it, in the same glance.
		caption += "  ±%.0f° · %s" % [float(p["spread"]), _metres(float(p["distance"]))]
	else:
		caption += "  ~%s" % String(p["cls"])
	# Captions hang below a blip — except on the inner ring, where "below" is
	# whichever side our own Hexy is standing on. There the caption goes to the
	# far side of the blip from the centre instead. The first version of this
	# read `at.y < c.y` and put the caption below a blip sitting just *above*
	# the middle, which is the middle: on device the radar wrote a peer's name
	# straight across our own face, twice.
	if at.distance_to(c) <= dial_radius() * HUB_FRAC:
		# Inside the hub the caption goes RADIALLY OUTWARD — away from the
		# middle in both axes, not merely below. "Below" is not far enough here:
		# a blip 40 px above the centre is 40 px above our own face, and its
		# name, centred on it and 160 px wide, was written straight across it.
		var away := (at - c).normalized()
		if away == Vector2.ZERO:
			away = Vector2(0, 1)
		var w := _text_width(caption, 20)
		# PAST THE OUTER EDGE OF THE BAND, not merely past the dot. A caption
		# anchored at BLIP_R + 10 landed inside its own peer's fill — "hexy-fab4
		# ±71° · 4 m" printed on a translucent shape, which is how the phone
		# photographed it.
		var out_r := maxf(at.distance_to(c) + BLIP_R + 10.0,
			band_outer(at.distance_to(c)) + 12.0)
		var anchor := c + away * out_r \
			+ Vector2(signf(away.x) * w / 2.0, 0.0) \
			+ Vector2(0, 7.0 if away.y >= 0.0 else -2.0)
		# AND THEN BACK ONTO THE SCREEN. A near peer's caption is pushed
		# radially outward from a seat close to the middle, and the longest one
		# the dial writes — "hexy-fab4  1 m · somewhere around you" — ran off the
		# right-hand edge with its last three words gone. The placer only ever
		# nudges vertically, so nothing else was ever going to catch it.
		var half := _size().x / 2.0
		anchor.x = clampf(anchor.x, c.x - half + w / 2.0 + 8.0,
			c.x + half - w / 2.0 - 8.0)
		_text(anchor, caption, TEXT_COLOR, 20, true)
		return
	_text(at + Vector2(0, BLIP_R + 22.0), caption, TEXT_COLOR, 20, true)


## Guidance: one big arrow and one big number, both recomputed every frame from
## the registry — so the number moves as the heartbeats land, with no state of
## its own to go stale.
## The guidance arrow's three corners, or nothing when this frame draws no
## arrow. Computed before the drawing starts so its footprint can be fenced off
## from the captions — the arrow is a third of the dial and words were landing
## inside it.
func _arrow_points(c: Vector2, r: float, plots: Dictionary) -> PackedVector2Array:
	if guide_id == "" or not plots.has(guide_id):
		return PackedVector2Array()
	var p: Dictionary = plots[guide_id]
	# A ring has no direction in it. Anything else does, however wide the band,
	# and the arrow is now drawn for all of them — it is the band out at the
	# peer's own radius that says how much to believe it.
	if not bool(p["placed"]) or bool(p.get("ring", false)):
		return PackedVector2Array()
	if compass_unreliable():
		return PackedVector2Array()
	var d := dial_dir(float(p["screen"]))
	var side := d.orthogonal() * 26.0
	return PackedVector2Array([c + d * (r * 0.52),
		c + d * (r * 0.20) + side, c + d * (r * 0.20) - side])


static func _bounds(pts: PackedVector2Array) -> Rect2:
	var out := Rect2(pts[0], Vector2.ZERO)
	for p in pts:
		out = out.expand(p)
	return out


func _draw_guidance(c: Vector2, r: float, p: Dictionary,
		arrow: PackedVector2Array) -> void:
	var name_ := String(p["name"])
	if not bool(p["placed"]):
		_text(c + Vector2(0, r * 0.72),
			"%s — %s, direction unknown" % [name_, String(p["cls"])],
			GUIDE_COLOR, 26, true)
		return
	if bool(p.get("ring", false)):
		# NO ARROW, and this is now the rare case rather than the desk case: the
		# two error circles overlap so far that every direction is equally
		# plausible. Distance survives, because it is a scalar.
		_text(c + Vector2(0, r * 0.72), "%s  %s · somewhere around you"
			% [name_, _metres(float(p["distance"]))], GUIDE_COLOR, 34, true)
		_text(c + Vector2(0, r * 0.72 + 34.0),
			"the two fixes overlap — a distance, but no direction to walk",
			DIM_COLOR, 20, true)
		return
	if compass_unreliable():
		# A confident arrow drawn from a compass the platform has disowned is the
		# one thing this screen must not do. The bearing is still a fact about the
		# two bodies, so it stays; the direction to turn does not.
		_text(c + Vector2(0, r * 0.72), "%s  %s"
			% [name_, _metres(float(p["distance"]))], GUIDE_COLOR, 34, true)
		_text(c + Vector2(0, r * 0.72 + 34.0),
			"bearing %.0f° · %s" % [float(p["bearing"]), UNRELIABLE_HINT],
			DIM_COLOR, 20, true)
		return
	# The arrow points at them *from where you are standing*, not from north:
	# turn on the spot and it swings to stay on them. `screen`, never `bearing`.
	if not arrow.is_empty():
		draw_colored_polygon(arrow, GUIDE_COLOR)
	_text(c + Vector2(0, r * 0.72), "%s  %s" % [name_, _metres(float(p["distance"]))],
		GUIDE_COLOR, 34, true)
	# The true bearing stays on screen — it is the fact about the two bodies and
	# it does not move when you turn. Under it, when a compass is feeding us,
	# the thing a person actually wants: which way to turn, and how far.
	# The uncertainty rides in the same line as the bearing, always. A bearing
	# printed bare is a bearing the reader will trust completely.
	var line := "bearing %.0f° ±%.0f°" % [float(p["bearing"]), float(p["spread"])]
	if compass_ok():
		var turn := Geo.heading_delta(heading, float(p["bearing"]))
		if absf(turn) < ON_TARGET_DEG:
			line += "  ·  straight ahead"
		else:
			line += "  ·  turn %s %.0f°" % ["right" if turn > 0.0 else "left", absf(turn)]
	_text(c + Vector2(0, r * 0.72 + 34.0), line, DIM_COLOR, 20, true)


## A compass rose, drawn, always there. Shut it is the way in; open it is the
## way out.
func _draw_button() -> void:
	if not button_shown:
		return
	var rect := button_rect()
	var c := rect.get_center()
	var r := BUTTON_SIZE * 0.42
	draw_circle(c, r, Color(0.10, 0.14, 0.16, 0.80))
	draw_arc(c, r, 0.0, TAU, 48, GUIDE_COLOR if open else DIAL_COLOR, 3.0, true)
	# The needle: north half lit, south half dim, so it reads as a compass and
	# not as a button with a triangle on it.
	var n := dial_dir(45.0) * r * 0.72
	var w := n.orthogonal() * 0.30
	draw_colored_polygon(PackedVector2Array([c + n, c + w, c - w]),
		GUIDE_COLOR if open else Color(0.55, 0.82, 0.76))
	draw_colored_polygon(PackedVector2Array([c - n, c + w, c - w]), DIM_COLOR)


func _metres(d: float) -> String:
	if d < 0.0:
		return "?"
	return "%.0f m" % d if d < 1000.0 else "%.1f km" % (d / 1000.0)


## One string, placed so it lands on nothing already drawn. Every caption on the
## dial goes through here — that is the only reason the guarantee holds.
func _text_width(s: String, size: int) -> float:
	return ThemeDB.fallback_font.get_string_size(
		s, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x


func _text(at: Vector2, s: String, col: Color, size: int, centered: bool) -> void:
	var font := ThemeDB.fallback_font
	var w := _text_width(s, size)
	var want := label_rect(at, w, size, centered)
	var got := place_rect(want, _keepout)
	_labels.append(got)
	_keepout.append(got)
	draw_string(font, Vector2(got.position.x + LABEL_PAD, at.y + (got.position.y - want.position.y)),
		s, HORIZONTAL_ALIGNMENT_LEFT, -1, size, col)
