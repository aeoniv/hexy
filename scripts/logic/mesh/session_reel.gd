class_name SessionReel
extends RefCounted
## THE ROOM'S SHARED TRANSPORT BAR — R6, the last rung. Pause, resume, seek, and
## the handshake that lets a phone arriving in the second chorus land on the beat.
##
## Everything before this taught the mesh to START together. Phase 18b measured a
## shared millisecond out of the air (`scripts/net/chirp_sync.gd`); R4 moved the
## song itself (`scripts/net/track_pool.gd`); R5 pushed sound that has no file
## (`scripts/net/live_stream.gd`); the deck (`scripts/voice/rave_deck.gd`) starts
## a track late-and-seeked so two speakers are in phase. All of it is about ONE
## instant — the downbeat — and none of it survives the second instant, which is
## the one where somebody's thumb comes down on pause.
##
## SO THIS FILE OWNS THE SONG AFTER THE DOWNBEAT. It is a tiny authoritative
## record — which track, playing or paused, and WHERE — and a protocol for
## changing that record in a room where no phone is in charge.
##
## ── A COMMAND IS A TIMESTAMP, NOT A MESSAGE ─────────────────────────────────
##
## The naive pause is "tell everyone to stop". That is a pause that happens at
## radio speed: near phones stop, far phones stop a hop later, and a room of six
## handsets ravels into a flam on the way DOWN as surely as it would on the way
## up. The whole point of having spent Phase 18b's acoustic clock is that this
## build never has to do that.
##
## So a command carries [LEAD_MS] of deliberate lateness and an INSTANT — "at
## this moment on my clock, be paused at 84300 ms" — and every phone converts
## that instant onto its own clock with the same one-line subtraction R5's frames
## use ([local_ns], the sign of `ChirpSync.rave_local_start_ns`), arms it, and
## flips when it comes. Nobody obeys a message; everybody obeys a time. 500 ms is
## the budget: it is longer than any hop this mesh has measured, and it is short
## enough that a thumb does not feel it as a broken button.
##
## ── THE GENERATION COUNTER, AND WHY IT NEEDS A NAME TIED TO IT ──────────────
##
## Two thumbs, two phones, one second. Both read the room as generation 7, both
## mint generation 8, and both put it on the air. A counter alone leaves the room
## split — each phone believes its own 8 — so the ORDER IS (gen, src): higher
## generation wins, and on a tie the higher fabric id wins. That is a total order
## every phone computes identically from data it already has, with no election, no
## leader and no round trip. The loser is not corrected by anybody; it simply sees
## a command that beats its own and adopts it, because that is the same rule.
##
## A command that does NOT beat what we hold is dropped in silence. It is not a
## fault — it is the losing half of a race two people genuinely both started.
##
## ── THE LATE JOINER ─────────────────────────────────────────────────────────
##
## A phone that walks in mid-song broadcasts [KIND_ASK], one small datagram.
## Anybody holding state answers [KIND_STATE] with the whole record — track,
## generation, playing, and the position AS OF an instant on the answerer's clock.
## The joiner converts that instant, adds the time that has passed since, and
## knows where the room is to a fraction of a millisecond. It does NOT wait for
## [LEAD_MS]: a phone joining a song already in progress is not synchronising a
## flip with anyone, it is catching up, and the sooner the better.
##
## Several phones answer one ask. That is deliberate and it is free: the answers
## agree (they carry the same generation), the second one loses the (gen, src)
## comparison against the first and is dropped in silence, and a room where only
## one phone could answer would be a room where the ask is lost if that phone is.
##
## AND IT SAYS SO WHEN IT CANNOT PLAY. A joiner that lacks the track still adopts
## the state — the position is right, the generation is right — and emits
## [missing_track] so the seam can start a `TrackPool` pull. The honest sentence
## is spoken once, at the join, and not repeated every time the room moves.
##
## ── PURE, THE WAY EVERY PROTOCOL IN THIS DIRECTORY IS ───────────────────────
##
## No file, no OS, no audio, no clock but the injected one — the same law
## `chirp_sync.gd` and `live_stream.gd` keep, and `tests/session_reel_smoke.gd`
## greps this file to prove it. The deck is reached through [wants_jump] alone.

## ONE SENTENCE PER USER-VISIBLE OPERATION. The room pauses, the room plays
## again, the room jumps, this phone joins a song in progress. Nothing else.
signal said(line: String)
## Everything that is working rather than news — losing halves of races, asks
## answered, refusals of a stamp from a clock we do not share.
signal noted(line: String)
## Put this on the fabric, at this ttl. The shape `ChirpSync`, `TrackPool` and
## `LiveStream` all use, so the seam wires it with the same one line.
signal wants_send(kind: String, body: Dictionary, ttl: int)
## BE HERE, LIKE THIS, NOW. `position_ms` is where in the track to sit and
## `playing` is whether to be sounding. This is the ONLY way this file reaches a
## speaker: `scripts/voice/rave_deck.gd` answers it with `jump`/`pause`/`resume`.
signal wants_jump(track_hash: String, position_ms: int, playing: bool)
## The room is on a song this phone does not hold. Emitted beside the jump, never
## instead of it — the state is still true, we simply cannot sound it yet.
signal missing_track(track_hash: String)
## The record changed, whoever changed it. For a panel; carries no obligation.
signal state_changed(gen: int, playing: bool, position_ms: int)

# ── the wire ─────────────────────────────────────────────────────────────────

## PAUSE / RESUME / SEEK, all three. One kind rather than three because they are
## one thing on the wire — a generation, an instant, a position and a boolean —
## and three kinds would be three chances for a relay rule to disagree with
## itself.
const KIND_CMD := "session_cmd"
## "I just walked in. Where is the room?"
const KIND_ASK := "session_ask"
## "Here." The whole record, small enough to fit anywhere.
const KIND_STATE := "session_state"

## ALL THREE RELAY ONE HOP, and none of them is on
## `EventEnvelope.PRIVATE_BODY_KEYS`. This is the ruling `cap`, `track_offer` and
## `live_start` got, and the argument is theirs.
##
## A command is not a fact about a body in a room: it carries a generation
## number, a track hash, a millisecond position and an instant. No coordinates,
## no heading, no text, no audio. And unlike `live_frame` — the one scheduled
## message on this list that is deliberately never relayed — a command does NOT
## expire on the way. A frame one hop late has missed the eight milliseconds it
## was for and is garbage; a PAUSE one hop late still names an instant [LEAD_MS]
## out, still arrives before it, and is the difference between a phone at the far
## end of a room pausing with everybody else and a phone that keeps playing alone.
## The relay is not a tolerated cost here, it is the reason the far phone works.
##
## The state answer is the same argument twice over: a joiner two hops from the
## only phone that heard its ask is exactly the joiner that needs the relay most.
## And the ask itself is an advertisement of the purest kind — "is anybody playing
## anything" — which loses nothing by being carried and gains a room its newcomer.
const TTL := 2

## The wall a datagram must stay under, restated rather than imported so this
## file reads alone. Every message here is an order of magnitude inside it; the
## suite asserts that against REAL JSON rather than believing it.
const MAX_WIRE_BYTES := 1472

## HOW FAR IN THE FUTURE A COMMAND IS STAMPED. See the header: longer than any
## hop this mesh has measured, shorter than a thumb notices.
const LEAD_MS := 500

## An instant this far past its own execute time is not a late command, it is a
## command from a phone whose clock we do not really share, and it is refused as
## that rather than flipping the room instantly. The same shape and the same
## argument as `LiveStream.FUTURE_SLACK_MS` and `ChirpSync.RAVE_SLACK_MS`.
const FUTURE_SLACK_MS := 5000

## Whose id goes on the commands we mint, and the tie-break half of the (gen, src)
## order. "" off a fabric, which is what a single-phone bench is.
var fabric_id := ""

## MONOTONIC NANOSECONDS, on the clock the chirp arrivals are stamped in — the
## convention written down once at `ChirpSync.rave_local_start_ns`. Injected;
## never reached for.
var _now_ns: Callable = Callable()

## HOW FAR AHEAD OF OUR CLOCK A PEER'S CLOCK RUNS, in milliseconds, given its
## fabric id. Injected — `ChirpSync.rave_offset_ms` on a phone. An invalid
## Callable means ZERO, "assume one clock", which is what a bench and a loopback
## are.
var offset_ms_for: Callable = Callable()

## DO WE HOLD THIS TRACK? Injected — `TrackStore.has_hash` on a phone. An invalid
## Callable means "do not ask", and a reel that cannot ask never claims a song is
## missing: silence is the honest answer to a question with no oracle.
var have_track: Callable = Callable()

# ── the record ───────────────────────────────────────────────────────────────

var _gen := 0
var _gen_src := ""
var _track := ""
var _playing := false
## The position, in milliseconds, AS OF [_at_ns] — which is on OUR clock, always,
## converted on arrival. A playing reel's position now is this plus the time since.
var _pos_ms := 0
var _at_ns := 0
var _have_state := false

## Commands adopted but not yet due: {gen, src, track, pos, playing, at_ns}.
## Armed rather than applied, which is the whole of "everybody flips together".
var _pending: Array[Dictionary] = []

var _commands := 0
var _joins := 0
var _asks_answered := 0
var _losses := 0
var _last_line := ""
var _last_note := ""


func _init(now_ns: Callable = Callable()) -> void:
	_now_ns = now_ns


func _now() -> int:
	return Clock.ns(_now_ns)


func _offset_ms(src: String) -> float:
	if not offset_ms_for.is_valid():
		return 0.0
	var v: Variant = offset_ms_for.call(src)
	return float(v) if (v is float or v is int) else 0.0


# ── the arithmetic, pure ─────────────────────────────────────────────────────

## THE TOTAL ORDER. Higher generation wins; on a tie the higher fabric id wins.
## Every phone computes this identically from data it already holds, which is why
## a race needs no election. Strictly greater — a command equal to what we have is
## the same command, arriving twice through a relay.
static func beats(gen_a: int, src_a: String, gen_b: int, src_b: String) -> bool:
	if gen_a != gen_b:
		return gen_a > gen_b
	return src_a > src_b


## THE SENDER'S INSTANT ON OUR CLOCK. One line, the same subtraction and the same
## sign as `LiveStream.local_play_ns` and `ChirpSync.rave_local_start_ns`. A sign
## error here is a room that pauses a second early, forever.
static func local_ns(t_ns: int, offset_ms_value: float) -> int:
	return t_ns - int(round(offset_ms_value * 1_000_000.0))


## WHERE A RECORD IS NOW. A paused reel is exactly where it was left; a playing
## one has walked forward by the wall time since its anchor. Never negative — a
## clock read before the anchor is a clock, not a rewind.
static func position_at(now_ns: int, at_ns: int, pos_ms: int, playing: bool) -> int:
	if not playing:
		return maxi(0, pos_ms)
	return maxi(0, pos_ms + (now_ns - at_ns) / 1_000_000)


## A position as a person would say it. Used in the spoken sentences and nowhere
## else, so the numbers on the wire stay milliseconds.
static func clock_text(position_ms: int) -> String:
	var total := maxi(0, position_ms) / 1000
	return "%d:%02d" % [total / 60, total % 60]


# ── the wire shapes, pure ────────────────────────────────────────────────────

static func make_cmd(gen: int, track: String, pos_ms: int, playing: bool,
		t_exec_ns: int) -> Dictionary:
	return {KIND_CMD: {"gen": gen, "track": track, "pos": pos_ms,
		"playing": playing, "t_exec": t_exec_ns}}


static func make_ask() -> Dictionary:
	return {KIND_ASK: {"v": 1}}


## The record, with its anchor on the ANSWERER'S clock. `pos` is where the song is
## at `t_at`, not where it was when the state was last changed — an answer that
## made the joiner do the answerer's arithmetic would be an answer that goes stale
## in flight.
static func make_state(gen: int, gen_src: String, track: String, pos_ms: int,
		playing: bool, t_at_ns: int) -> Dictionary:
	return {KIND_STATE: {"gen": gen, "gen_src": gen_src, "track": track,
		"pos": pos_ms, "playing": playing, "t_at": t_at_ns}}


## Junk reads as absence, the way it does on every wire in this directory.
static func _sub(body: Variant, key: String, fields: Array) -> Dictionary:
	if not (body is Dictionary):
		return {}
	var d: Variant = (body as Dictionary).get(key, null)
	if not (d is Dictionary):
		return {}
	for f: String in fields:
		if not (d as Dictionary).has(f):
			return {}
	return d as Dictionary


static func cmd_of(body: Variant) -> Dictionary:
	return _sub(body, KIND_CMD, ["gen", "track", "pos", "playing", "t_exec"])


static func ask_of(body: Variant) -> Dictionary:
	return _sub(body, KIND_ASK, ["v"])


static func state_of(body: Variant) -> Dictionary:
	return _sub(body, KIND_STATE, ["gen", "gen_src", "track", "pos", "playing", "t_at"])


# ── what a person's thumb does ───────────────────────────────────────────────

## THE ROOM IS PLAYING THIS, FROM HERE. Called once when a track actually starts —
## the seam calls it beside `ChirpSync.rave()` — so the reel has a record to
## pause. `at_ns` is the local instant position 0 is (or was) at.
##
## It does NOT go on the wire and it speaks nothing: the rave cue is already the
## sentence for a song starting, and a second one would be this codebase's one
## real sin.
func adopt_start(track_hash: String, at_ns: int) -> void:
	_track = track_hash
	_playing = true
	_pos_ms = 0
	_at_ns = at_ns
	_have_state = true
	state_changed.emit(_gen, _playing, position_ms())


## PAUSE THE ROOM, [LEAD_MS] from now. Refuses out loud when there is nothing to
## pause or it is already paused — a button that silently does nothing is a button
## a person presses again harder.
func pause() -> bool:
	if not _have_state:
		return _refuse("there is no song to pause")
	if not _playing:
		return _refuse("the song is already paused")
	# THE POSITION IS THE ONE AT THE FLIP, NOT THE ONE AT THE PRESS. A pause that
	# froze the sample the thumb touched would rewind the room by [LEAD_MS] every
	# single time — half a second of the song played twice, audibly, on a resume.
	var exec_ns := _now() + LEAD_MS * 1_000_000
	return _command(position_at(exec_ns, _at_ns, _pos_ms, true), false, exec_ns)


func resume() -> bool:
	if not _have_state:
		return _refuse("there is no song to play")
	if _playing:
		return _refuse("the song is already playing")
	return _command(_pos_ms, true)


## MOVE THE WHOLE ROOM TO `position_ms`. Keeps whatever the reel was doing —
## seeking a paused song leaves it paused, which is what a scrub bar does.
func seek(position_ms_value: int) -> bool:
	if not _have_state:
		return _refuse("there is no song to seek")
	return _command(maxi(0, position_ms_value), _playing)


## THE ONE ROAD ONTO THE WIRE. Mints the next generation, stamps it [LEAD_MS] out
## on OUR clock, arms it locally and puts it on the air — and does NOT apply it
## early. The phone that pressed the button waits exactly as long as the phone
## across the room, which is the only way both of them flip at once.
func _command(pos_ms: int, playing: bool, exec_ns: int = -1) -> bool:
	if exec_ns < 0:
		exec_ns = _now() + LEAD_MS * 1_000_000
	_arm(_gen + 1, fabric_id, _track, pos_ms, playing, exec_ns)
	wants_send.emit(KIND_CMD, make_cmd(_gen, _track, pos_ms, playing, exec_ns), TTL)
	return true


## ASK THE ROOM WHERE IT IS. One datagram, and the answer arrives as [KIND_STATE].
## Speaks nothing: a question is not news, and the JOIN is the sentence.
func ask() -> void:
	wants_send.emit(KIND_ASK, make_ask(), TTL)
	_note("asked the room what it is playing")


# ── one event off the fabric ─────────────────────────────────────────────────

## Same shape `TrackPool.on_event` and `LiveStream.on_event` have, so the seam
## matches on kind and hands it straight over. Returns a log line or "".
func on_event(src: String, kind: String, body: Dictionary) -> String:
	match kind:
		KIND_CMD:
			return _on_cmd(src, cmd_of(body))
		KIND_ASK:
			return _on_ask(src, ask_of(body))
		KIND_STATE:
			return _on_state(src, state_of(body))
	return ""


func _on_cmd(src: String, c: Dictionary) -> String:
	if c.is_empty() or src == fabric_id:
		return ""
	var gen := int(c["gen"])
	# THE LOSING HALF OF A RACE, and it is not a fault. See the header: two thumbs
	# genuinely both pressed, one order wins, and the loser adopts it by the same
	# rule that made it lose.
	if not _outranks(gen, src):
		_losses += 1
		return _note_line("%s's generation %d does not beat the %d I hold"
			% [_short(src), gen, _gen])
	var exec_ns := local_ns(int(c["t_exec"]), _offset_ms(src))
	var now := _now()
	if exec_ns > now + (LEAD_MS + FUTURE_SLACK_MS) * 1_000_000:
		# NOT A LATE COMMAND, A BROKEN OFFSET. Arithmetic'ing it into the schedule
		# would freeze the room until the heat death of the phone.
		return _note_line("%s says to flip %.1f s from now - that is not a clock we share"
			% [_short(src), float(exec_ns - now) / 1e9])
	if exec_ns < now - FUTURE_SLACK_MS * 1_000_000:
		return _note_line("%s's command is %.1f s stale - it flipped a room I was not in"
			% [_short(src), float(now - exec_ns) / 1e9])
	_arm(gen, src, String(c["track"]), int(c["pos"]), bool(c["playing"]), exec_ns)
	# NO LANE PREFIX HERE. `main.gd` prints these through `print("session: ", …)`,
	# so a prefix baked in at this end came out of the field logs as
	# "session: session: …". The lane's name belongs to whoever is doing the
	# printing — a caller that routes this line somewhere else should not have to
	# strip a word out of it first. Same shape `CamSession.on_event` returns:
	# "armed by <src>", and the lane is added once, outside.
	return "commanded by %s, gen %d" % [src, gen]


## ANSWER, IF WE HAVE ANYTHING TO SAY. A phone with no record stays quiet rather
## than announcing an empty room — several phones answer one ask on purpose (see
## the header), and the ones that know nothing are not part of that redundancy.
func _on_ask(src: String, a: Dictionary) -> String:
	if a.is_empty() or src == fabric_id or not _have_state:
		return ""
	var now := _now()
	wants_send.emit(KIND_STATE, make_state(_gen, _gen_src, _track,
		position_at(now, _at_ns, _pos_ms, _playing), _playing, now), TTL)
	_asks_answered += 1
	return _note_line("%s just walked in - told them where the song is" % _short(src))


## THE JOIN. Unlike a command this is applied AT ONCE: a phone catching up is not
## synchronising a flip with anybody, and [LEAD_MS] of politeness would be half a
## second of the wrong music.
func _on_state(src: String, s: Dictionary) -> String:
	if s.is_empty() or src == fabric_id:
		return ""
	var gen := int(s["gen"])
	var gen_src := String(s["gen_src"])
	if not _outranks(gen, gen_src):
		_losses += 1
		return _note_line("%s answered with generation %d; I already hold %d"
			% [_short(src), gen, _gen])
	var now := _now()
	# The anchor rides on the ANSWERER's clock; the position it names is true at
	# that instant, and the walk from there to now is our own.
	var at_ns := local_ns(int(s["t_at"]), _offset_ms(src))
	if absi(at_ns - now) > FUTURE_SLACK_MS * 1_000_000:
		return _note_line("%s's answer is stamped %.1f s away - that is not a clock we share"
			% [_short(src), float(at_ns - now) / 1e9])
	_gen = gen
	_gen_src = gen_src
	_track = String(s["track"])
	_playing = bool(s["playing"])
	_pos_ms = int(s["pos"])
	_at_ns = at_ns
	_have_state = true
	_joins += 1
	var here := position_ms()
	wants_jump.emit(_track, here, _playing)
	state_changed.emit(_gen, _playing, here)
	var missing := _track != "" and have_track.is_valid() and not bool(have_track.call(_track))
	if missing:
		missing_track.emit(_track)
	if not _playing:
		_say("joined a room that is paused at %s" % clock_text(here))
	elif missing:
		_say("joining the song %d seconds in - but I do not have it yet" % (here / 1000))
	else:
		_say("joining the song %d seconds in" % (here / 1000))
	return "joined at %d ms" % here


func _outranks(gen: int, src: String) -> bool:
	if not _have_state and _gen == 0:
		return true
	return beats(gen, src, _gen, _gen_src)


## HOLD A COMMAND UNTIL ITS INSTANT. Arming rather than applying is the whole
## feature; [tick] is the only thing that changes the record.
func _arm(gen: int, src: String, track: String, pos_ms: int, playing: bool,
		exec_ns: int) -> void:
	# THE GENERATION IS ADOPTED AT THE ARM, NOT AT THE FLIP, and that is not a
	# detail: [LEAD_MS] is half a second during which a THIRD command can arrive,
	# and it must be ranked against the decision the room has actually made rather
	# than against the one it is still playing. A reel that ranked by its playback
	# generation would let a stale command beat the pause that is already in the
	# air. So (gen, src) is the record of what has been DECIDED; the position and
	# the playing flag are the record of what is SOUNDING, and they move apart for
	# exactly [LEAD_MS] every time.
	_gen = gen
	_gen_src = src
	# A newly arrived command outranks anything already armed — same order, same
	# rule — so the queue never holds two futures at once.
	_pending.clear()
	_pending.append({"gen": gen, "src": src, "track": track, "pos": pos_ms,
		"playing": playing, "at_ns": exec_ns})


## THE FLIP, CHECKED BY HAND. Called every frame by the seam and directly by the
## suite, exactly as `ChirpSync.tick` and `RaveDeck.tick` are: it takes the time
## rather than asking for it, so a test can run a whole session in a microsecond.
## Returns how many commands executed.
func tick(now_ns: int) -> int:
	var fired := 0
	while not _pending.is_empty():
		var c: Dictionary = _pending[0]
		if now_ns < int(c["at_ns"]):
			break
		_pending.remove_at(0)
		_apply(c, now_ns)
		fired += 1
	return fired


func _apply(c: Dictionary, now_ns: int) -> void:
	var was_playing := _playing
	_track = String(c["track"])
	_playing = bool(c["playing"])
	_pos_ms = int(c["pos"])
	# THE ANCHOR IS THE COMMAND'S OWN INSTANT, NOT `now`. A tick that ran two
	# milliseconds late must not smear those two milliseconds into the position, or
	# every pause in a long session would walk the room apart.
	_at_ns = int(c["at_ns"])
	_have_state = true
	_commands += 1
	var here := position_at(now_ns, _at_ns, _pos_ms, _playing)
	wants_jump.emit(_track, _pos_ms, _playing)
	state_changed.emit(_gen, _playing, here)
	if _track != "" and have_track.is_valid() and not bool(have_track.call(_track)):
		missing_track.emit(_track)
	# ONE SENTENCE PER USER-VISIBLE OPERATION, spoken at the FLIP rather than at
	# the press — the flip is the moment it is true, and it is the same moment on
	# every phone in the room including the one whose thumb it was.
	if _playing and not was_playing:
		_say("the room plays again from %s" % clock_text(_pos_ms))
	elif was_playing and not _playing:
		_say("the room pauses together at %s" % clock_text(_pos_ms))
	else:
		_say("the room jumps to %s" % clock_text(_pos_ms))


# ── what a panel and a test can ask ──────────────────────────────────────────

func position_ms() -> int:
	return position_at(_now(), _at_ns, _pos_ms, _playing)


func playing() -> bool:
	return _playing


func track_hash() -> String:
	return _track


func generation() -> int:
	return _gen


func generation_src() -> String:
	return _gen_src


func has_state() -> bool:
	return _have_state


func armed() -> bool:
	return not _pending.is_empty()


## Everything the workshop panel's SESSION row needs, in one call.
func state() -> Dictionary:
	return {"track": _track, "playing": _playing, "position_ms": position_ms(),
		"at": clock_text(position_ms()), "gen": _gen, "gen_src": _gen_src,
		"armed": not _pending.is_empty(), "commands": _commands,
		"joins": _joins, "answered": _asks_answered, "lost_races": _losses,
		"line": _last_line, "note": _last_note}


func last_line() -> String:
	return _last_line


func last_note() -> String:
	return _last_note


func _short(id: String) -> String:
	return id.substr(0, 8) if id.length() > 8 else id


func _say(line: String) -> String:
	_last_line = line
	said.emit(line)
	return line


func _note(line: String) -> void:
	_last_note = line
	noted.emit(line)


func _note_line(line: String) -> String:
	_note(line)
	return ""


## A refusal a PERSON should hear: the button they pressed did nothing.
func _refuse(line: String) -> bool:
	_say(line)
	return false
