class_name FindPulse
extends RefCounted
## THE EYES-FREE FIND LOOP — a bearing, felt. Phase 14.
##
## FIND already knows where the thing is and already says so out loud. This is
## the same knowledge in the other channel: a blind person holding the phone up
## and turning slowly feels the pulses SPEED UP as the thing comes onto the axis
## and lock into a continuous buzz when it is dead ahead. No screen, no reticle,
## no guide character — those are the redundant skin for people who can see it.
##
## THE TWO CHANNELS, AND THE LAW BETWEEN THEM:
##
##   RATE ENCODES BEARING. Ticks 750 ms apart mean "far off axis"; the interval
##   shortens smoothly to 220 ms as you turn onto it. You feel ACCELERATION
##   while turning, like tuning an analog radio — that is the whole instrument,
##   and it is why the interval interpolates rather than stepping through three
##   named zones.
##
##   SHAPE ENCODES STATE. Ahead is a long continuous buzz. Lost is a
##   double-knock. Arrived is a triple. NO TWO MEANINGS SHARE A CHANNEL: a
##   faster tick can only ever mean "warmer", and a different shape can only
##   ever mean "something else is true now". A codec that said "lost" by slowing
##   down would be indistinguishable from a thing at the edge of the frame, and
##   the person would keep turning the wrong way.
##
## THE ONE-SKILL RULE. This class does not know where the angle comes from. It
## is fed a signed number of degrees off the camera axis today; ixloc's peer
## bearing is the same number tomorrow, and finding your friend in a crowd will
## be the same instrument in the same hand with nothing relearned. Keep it
## ignorant: no camera, no box, no frame width, no peer id.
##
## PURE, WITH AN INJECTED CLOCK. Every method takes `now_ms`; there is no
## `Time.*` call anywhere below, so the whole grammar is asserted headless in a
## millisecond by tests/find_pulse_smoke.gd.

## ONE THING TO FEEL. `kind` is one of the five [KIND_*] below; a thin adapter
## in main.gd turns it into a PulseSense call and nothing else does.
signal pulsed(kind: String)
## THE SPOKEN MIRROR, which the accessibility law requires: everything felt is
## also sayable. "left", "right" or "ahead", at [HINT_MS], at LOW priority — see
## main.gd's wiring comment for why it goes through the queueing door and not
## through the flushing one.
signal say_hint(text: String)

## SINGLE SHORT TICK — off axis. The unit of the rate channel.
const KIND_TICK := "tick"
## ONE LONG BUZZ — dead ahead, walk now. Re-armed, not held: a motor cannot be
## asked for "continuous" without a clock behind it.
const KIND_LONG := "long"
## DOUBLE-KNOCK — the thing is not in the frame. A shape, never a silence.
const KIND_KNOCK := "knock"
## TRIPLE LONG — arrived. The last thing felt in a search.
const KIND_TRIPLE := "triple"
## Stop the motor. Emitted once, at every end of a search.
const KIND_STOP := "stop"

## OFF AXIS. Beyond this the rate says nothing but "you are not near it": one
## tick every [FAR_MS], no interpolation, because a smooth ramp across ninety
## degrees is a ramp nobody can feel.
const FAR_DEG := 25.0
## AHEAD. Inside this the shape changes: the ticks stop and the buzz begins.
const AHEAD_DEG := 8.0
## The slow end of the rate channel, at [FAR_DEG] and beyond.
const FAR_MS := 750
## The fast end, at [AHEAD_DEG]. Faster than this stops reading as separate
## ticks at all, which is exactly why the long buzz takes over there.
const NEAR_MS := 220
## How often the AHEAD buzz is re-armed. Short enough that a motor which
## finished its 260 ms waveform is asked again before the gap is felt.
const AHEAD_MS := 400
## No detection for this long IS a lost track. Longer than one dropped frame
## (Finder.TRACK_HOLD_MS is 400) so a hand passing the lens is not a state
## change in the person's pocket.
const LOST_MS := 700
## How often the lost shape repeats. Slow on purpose: the message is "keep
## sweeping", and a knock every half second reads as an alarm.
const LOST_EVERY_MS := 2000
## THE VOICE MIRROR'S CADENCE. Slower than the guidance line FIND already
## speaks, because this one is redundant with something being felt.
const HINT_MS := 2500

const HINT_LEFT := "left"
const HINT_RIGHT := "right"
const HINT_AHEAD := "ahead"

## Running. False before `start` and after `stop` or an arrival.
var _active := false
## When the last pulse of any kind went out, and what it was.
var _last_ms := -1
var _last_kind := ""
## When a bearing was last known. Lost is measured from here.
var _seen_ms := -1
## When the mouth was last given a hint.
var _hint_ms := -1
## Everything emitted this session, in order, for a panel and a test.
var _log: Array[String] = []


## A SEARCH BEGAN. Every clock restarts, so the first tick lands immediately on
## the first bearing rather than up to 750 ms later.
func start(now_ms: int) -> void:
	_active = true
	_last_ms = -1
	_last_kind = ""
	_seen_ms = now_ms
	_hint_ms = -1


## A SEARCH ENDED — stopped, disarmed, faulted, arrived. Idempotent, and it
## always ends with the motor being told to stop: a buzz that outlives the
## search it belonged to is the "haunted phone" the pulse suite already forbids.
func stop(_now_ms: int = -1) -> void:
	if not _active:
		return
	_active = false
	_emit(KIND_STOP, _now_ms)


func active() -> bool:
	return _active


func last_kind() -> String:
	return _last_kind


func log_kinds() -> Array[String]:
	return _log.duplicate()


## THE WHOLE GRAMMAR, ONE FRAME AT A TIME.
##
## `angle_deg` is signed degrees off the axis — negative LEFT, positive RIGHT —
## or `null` when nothing is tracked this frame. `close` is the arrival flag the
## caller already computes ("got it"). Returns the kind emitted, or "".
func update(angle_deg: Variant, close: bool, now_ms: int) -> String:
	if not _active:
		return ""
	# ARRIVAL FIRST, and it is terminal. One triple, then the motor stops and
	# stays stopped: the spoken "got it - bottle, center" is what takes over,
	# and a buzz continuing under it would be the app talking over itself in
	# two channels at once.
	if close:
		_emit(KIND_TRIPLE, now_ms)
		_active = false
		_emit_stop_after_arrival(now_ms)
		return KIND_TRIPLE
	if angle_deg == null:
		return _lost(now_ms)
	_seen_ms = now_ms
	var a := float(angle_deg)
	_hint(a, now_ms)
	if absf(a) < AHEAD_DEG:
		# AHEAD — walk now. A different SHAPE, not a faster rate.
		if _due(now_ms, AHEAD_MS):
			return _emit(KIND_LONG, now_ms)
		return ""
	if _due(now_ms, interval_for(absf(a))):
		return _emit(KIND_TICK, now_ms)
	return ""


## THE RATE CHANNEL, as a pure function of one number so the ramp can be
## asserted without a motor or a clock. Monotonic: further away is always
## slower, and the two ends are exactly [FAR_MS] and [NEAR_MS].
static func interval_for(abs_deg: float) -> int:
	if abs_deg >= FAR_DEG:
		return FAR_MS
	if abs_deg <= AHEAD_DEG:
		return NEAR_MS
	var t := (abs_deg - AHEAD_DEG) / (FAR_DEG - AHEAD_DEG)
	return int(round(lerpf(float(NEAR_MS), float(FAR_MS), t)))


## The word for a bearing. Public and static because the test, the panel and
## the mouth must all read the same three words.
static func hint_for(angle_deg: float) -> String:
	if absf(angle_deg) < AHEAD_DEG:
		return HINT_AHEAD
	return HINT_RIGHT if angle_deg > 0.0 else HINT_LEFT


func _lost(now_ms: int) -> String:
	if now_ms - _seen_ms <= LOST_MS:
		# Still inside the hold. Nothing is emitted, and nothing is said: a
		# blink is not a state.
		return ""
	if _last_kind == KIND_KNOCK and not _due(now_ms, LOST_EVERY_MS):
		return ""
	if _last_kind != KIND_KNOCK and not _due(now_ms, 0):
		return ""
	return _emit(KIND_KNOCK, now_ms)


func _hint(angle_deg: float, now_ms: int) -> void:
	if _hint_ms >= 0 and now_ms - _hint_ms < HINT_MS:
		return
	_hint_ms = now_ms
	say_hint.emit(hint_for(angle_deg))


func _due(now_ms: int, gap_ms: int) -> bool:
	if _last_ms < 0:
		return true
	return now_ms - _last_ms >= gap_ms


func _emit(kind: String, now_ms: int) -> String:
	_last_kind = kind
	_last_ms = now_ms
	_log.append(kind)
	pulsed.emit(kind)
	return kind


## The stop that follows a triple. Kept separate so `_last_kind` still reads
## `triple` to anything that asks what the search ENDED with, while the motor
## is told the truth.
func _emit_stop_after_arrival(now_ms: int) -> void:
	_log.append(KIND_STOP)
	_last_ms = now_ms
	pulsed.emit(KIND_STOP)
