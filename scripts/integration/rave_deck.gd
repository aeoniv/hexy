class_name RaveDeck
extends Node
## THE RAVE'S RECORD PLAYER — Phase 18d. One track, two phones, one downbeat.
##
## Phase 18b's rave was arithmetic all the way down: both phones GENERATED the
## same four-second beat from the same constants, so there was nothing to ship
## and nothing to go stale. That was the right first move — it proved the shared
## millisecond with a sound that could not possibly have been mistaken for a file
## playing twice. It is also a metronome, and the owner asked for music.
##
## SO THIS FILE IS THE OTHER HALF, AND IT CHANGES NOTHING ABOUT THE PROTOCOL.
## `ChirpSync.rave()` still picks an instant three seconds out on the EMITTER's
## clock, still sends it in the emitter's own numbers, and the hearer still
## converts it with `rave_local_start_ns(t_start, offset_ms(peer))` — the
## chirp-measured offset, the whole point of the chirp clock. What arrives here
## is the same `wants_pattern(delay_ms)` both phones already computed for
## themselves. All this file does is answer it with a real track instead of a
## generated beat, and hand the request straight back when it cannot.
##
## THE FALLBACK IS NOT A COURTESY, IT IS THE CONTRACT. [schedule] returns FALSE
## when there is no track — no file, a build that dropped the asset, a desktop
## with no audio — and main.gd then calls `chirp_sense.play_pattern(ms)`, which
## is exactly what the rave did before this file existed. A rave never becomes
## silence because a file went missing.
##
## HOW TWO PHONES START IN PHASE, and it is the one idea worth reading.
##
## A scheduled `play()` cannot be trusted to land on the millisecond: Godot
## starts a stream on the next mix, a frame can be long, and the two handsets
## are not the same handset. So the deck does NOT wait for its instant and then
## start at zero. It waits for its instant, notices HOW LATE IT ACTUALLY IS, and
## SEEKS THAT FAR INTO THE TRACK — [seek_seconds]. A phone that wakes 40 ms late
## starts 40 ms into the music, and the two speakers are in phase even though one
## of them missed its cue. Starting late at zero would put them 40 ms apart for
## the whole song, which at 120 bpm is an audible flam.
##
## PURE WHERE IT MATTERS. The arithmetic — is it due, how far in — is two static
## functions over integers, asserted headless in `tests/chirp_sync_smoke.gd` with
## no audio server in the room. The Node half is a player and a clock.

## The deck did something worth logging. NOT SPOKEN: `ChirpSync` already says one
## sentence per rave, and this is the road under it.
signal noted(line: String)
## The track really started, and this is how late the start was in milliseconds.
signal started(late_ms: int)

## THE TRACK. Committed to the repo (6.5 MB, an mp3 Godot imports natively as an
## AudioStreamMP3), not fetched: a rave that had to download itself is a rave
## that does not happen in a field with no signal, which is where this is used.
## (port batch 2) the port ships the song as raw mp3 bytes (.mp3.bin, not imported; boot weight).
const TRACK_PATH := "res://assets/audio/eight_steps_of_qi.mp3.bin"

## HOW LATE IS TOO LATE TO BOTHER. Past this the phones would be starting from
## different places in a song for no musical reason, and the honest answer is to
## refuse the cue and say so rather than to join a bar and a half in.
const MAX_LATE_MS := 1500

var _stream: AudioStream = null
## WHAT THE NEXT [tick] ACTUALLY PLAYS — set by [schedule], read and cleared by
## [tick]. Usually `_stream`, the baked-in track; a shared one when R4's source
## supplied it. Kept apart from `_stream` so a shared track never overwrites the
## baked-in fallback other schedules still want.
var _pending_stream: AudioStream = null
var _player: AudioStreamPlayer = null
## The instant, on OUR OWN monotonic clock, the first sample should leave.
var _start_ns := 0
var _armed := false
var _plays := 0
var _last_late_ms := 0
var _last_note := ""
## THE PITCH THE NEXT TRACK STARTS AT — R2-drift. 1.0 is "as recorded", and it is
## what a phone with no measured drift, and every cue SENDER, plays at.
##
## THE DECK DOES NOT COMPUTE THIS AND MUST NOT. `ChirpSync` owns the crystals'
## arithmetic and emits the number on `wants_rate` immediately before the
## `wants_pattern` it belongs to; this file's whole job is to remember it across
## the gap between the cue and the downbeat and to hand it to the player. The
## derivation of the number, and of its sign, is at `ChirpClock.pitch_for_ppm`.
##
## WHY THE PLAYER AND NOT A SEEK. Seeking corrects the START; a phone whose
## crystal is 30 ppm fast walks 1.8 ms per minute away from the room no matter
## where it started, and no single seek can fix a slope. `pitch_scale` changes the
## RATE the stream is resampled at, which is the only knob shaped like the fault.
## At the ±200 ppm this is clamped to, the shift is a fifth of a cent — three
## orders of magnitude below anything an ear can hear as a pitch change.
var _rate := 1.0

## THE SHARED TRACK'S SOURCE — R4. Injected, like the clock: this file never
## touches `user://` itself, `scripts/net/track_store.gd` does, and main.gd
## wires this to `track_store.stream_for`. Unset means "no store wired", which
## is what a test rig and the pre-R4 boot path both are.
##
## `schedule` calls it with the cue's track hash and expects an AudioStream
## back or null; null falls through to the baked-in track exactly as a missing
## `track_hash` does, so a phone that never received the file still raves.
var track_source: Callable

## Injected, like every other clock in this phase, so the deck is drivable by
## hand in a test. Monotonic nanoseconds. Invalid means "read Godot's".
var now_ns: Callable = Callable()


func _now() -> int:
	return Clock.ns_or_ticks(now_ns)


# ── the arithmetic, pure ─────────────────────────────────────────────────────

## HAS THE CUE PASSED? Inclusive, because a tick that lands exactly on the
## instant is the cue and not a millisecond short of it.
static func is_due(now: int, start_ns: int) -> bool:
	return now >= start_ns


## HOW FAR INTO THE TRACK TO START, in seconds. This is the whole phase-lock: a
## deck that woke late begins as far in as it was late, so two phones that woke
## at different times are still playing the same sample of the same song. Never
## negative — a deck asked before its cue starts at the beginning.
static func seek_seconds(now: int, start_ns: int) -> float:
	return maxf(0.0, float(now - start_ns) / 1_000_000_000.0)


## The same lateness in milliseconds, which is the unit a person is told it in.
static func late_ms(now: int, start_ns: int) -> int:
	return maxi(0, (now - start_ns) / 1_000_000)


# ── the deck ─────────────────────────────────────────────────────────────────

func _ready() -> void:
	set_process(true)
	load_track()


## FIND THE TRACK OR SAY SO. Idempotent, and it never throws: an absent file is a
## `false` and a line, which is what [schedule] turns into the fallback.
func load_track() -> bool:
	if _stream != null:
		return true
	# (port batch 2) the raw .mp3.bin is no imported resource: built from its bytes.
	var res: Resource = null
	if FileAccess.file_exists(TRACK_PATH) and not ResourceLoader.exists(TRACK_PATH):
		var mp3 := AudioStreamMP3.new()
		mp3.data = FileAccess.get_file_as_bytes(TRACK_PATH)
		res = mp3 if not mp3.data.is_empty() else null
	elif not ResourceLoader.exists(TRACK_PATH):
		_note("no track at %s - the rave falls back to the generated beat"
			% TRACK_PATH)
		return false
	else:
		res = ResourceLoader.load(TRACK_PATH)
	if res == null or not (res is AudioStream):
		_note("%s is not an audio stream - falling back to the beat" % TRACK_PATH)
		return false
	_stream = res as AudioStream
	_note("rave track loaded: %s" % TRACK_PATH)
	return true


func has_track() -> bool:
	return _stream != null


## How long the track runs, in milliseconds, or 0 with no track. Reported on the
## wire beside the start instant so the peer knows what it is joining.
func track_ms() -> int:
	return 0 if _stream == null else int(_stream.get_length() * 1000.0)


## ARM THE DECK for `delay_ms` from now on the local monotonic clock. `delay_ms`
## is ALREADY the local number — `ChirpSync` did the offset arithmetic, on both
## phones, from the chirp-measured clock. Returns FALSE with no track, and false
## here means main.gd plays the generated pattern instead.
##
## `track_hash` NAMES THE SONG — R4. A non-empty hash with a valid, working
## [track_source] plays the ROOM's shared track instead of the baked-in one; an
## empty hash, an unset source, or a source that hands back null are all the
## same fallback, and the fallback is the baked-in file, never silence.
func schedule(delay_ms: int, track_hash: String = "") -> bool:
	var stream: AudioStream = null
	if track_hash != "" and track_source.is_valid():
		var got: Variant = track_source.call(track_hash)
		if got is AudioStream:
			stream = got as AudioStream
	if stream == null:
		if not has_track() and not load_track():
			return false
		stream = _stream
	_pending_stream = stream
	_start_ns = _now() + maxi(0, delay_ms) * 1_000_000
	_armed = true
	_note("rave cued in %d ms" % maxi(0, delay_ms))
	return true


## SET THE PITCH FOR THE NEXT START, and for a track already running. Junk — a
## NAN, a zero, a negative, anything outside the ±200 ppm `ChirpClock` clamps
## to — is taken as 1.0: a deck asked to play at rate zero would be a rave that
## silently never happened, which is the one outcome this project does not allow.
func set_rate(scale: float) -> void:
	var clean := scale
	if is_nan(clean) or absf(clean - 1.0) > 0.001:
		clean = 1.0
	_rate = clean
	if _player != null:
		_player.pitch_scale = _rate


func rate() -> float:
	return _rate


func armed() -> bool:
	return _armed


## IS A TRACK ACTUALLY SOUNDING? A player that was never built has never played.
func playing() -> bool:
	return _player != null and _player.playing


## CUED OR SOUNDING — the one question the chirp lane asks, and the reason it
## asks it is `ChirpSync.deck_busy`: a sweep looked for underneath this file's
## own music is a sweep the correlator refuses, ten times in a row, which is
## exactly what the field logged. Both halves count: an armed deck is three
## seconds from music, and a round started inside those three seconds would be
## drowned before its second chirp.
func busy() -> bool:
	return _armed or playing()


func start_ns() -> int:
	return _start_ns


## THE CUE, CHECKED BY HAND. Called every frame by [_process] and directly by the
## suite, so the decision is provable without an audio server: it takes the time
## rather than asking for it, exactly as `ChirpSync.tick` does.
func tick(now: int) -> void:
	if not _armed or not is_due(now, _start_ns):
		return
	_armed = false
	var late := late_ms(now, _start_ns)
	_last_late_ms = late
	if late > MAX_LATE_MS:
		_note("the rave cue was %d ms late - too far in to join" % late)
		return
	_plays += 1
	# SEEK BY THE LATENESS. See the header: starting late at zero is how two
	# phones end up a fixed flam apart for a whole song.
	_play_from(seek_seconds(now, _start_ns))
	started.emit(late)


## ── THE TRANSPORT BAR — R6 ───────────────────────────────────────────────────
##
## `scripts/net/session_reel.gd` owns WHEN the room flips and WHERE it flips to;
## these three are the whole of what a deck owes it. They are deliberately dumb:
## no clock, no arithmetic, no opinion about the room. The reel has already
## decided, on every phone at once, and this is the hand on the tonearm.

## SIT AT `position_ms`, SOUNDING OR NOT. The one call the reel's `wants_jump`
## needs. A paused jump still moves the head, so a resume afterwards comes back
## in the right place rather than at the last play's position.
func jump(position_ms: int, playing_now: bool) -> void:
	_armed = false
	if _pending_stream == null and not has_track() and not load_track():
		_note("nowhere to jump to - there is no track on this phone")
		return
	_play_from(maxf(0.0, float(maxi(0, position_ms)) / 1000.0))
	if not playing_now:
		_player.stream_paused = true


## HOLD THE SAMPLE WHERE IT IS. `stream_paused` and not `stop()`: a stop discards
## the playback position, and the whole point of a shared pause is that resume
## puts six phones back on the same sample.
func pause() -> void:
	_armed = false
	if _player != null:
		_player.stream_paused = true


func resume() -> void:
	if _player != null:
		_player.stream_paused = false


func paused() -> bool:
	return _player != null and _player.stream_paused


## Stop the music now. A person pressed something else, or the mode went away.
func stop() -> void:
	_armed = false
	if _player != null:
		_player.stop()


func plays() -> int:
	return _plays


func last_late_ms() -> int:
	return _last_late_ms


func last_note() -> String:
	return _last_note


## Everything a panel would print.
func state() -> Dictionary:
	return {
		"track": TRACK_PATH if has_track() else "",
		"track_ms": track_ms(),
		"armed": _armed,
		"start_ns": _start_ns,
		"plays": _plays,
		"late_ms": _last_late_ms,
		"rate": _rate,
		"note": _last_note,
	}


func _process(_delta: float) -> void:
	tick(_now())


## The player is built on first use and kept: an AudioStreamPlayer added to the
## tree at boot is a node that exists for a button nobody may ever press.
func _play_from(seconds: float) -> void:
	if _player == null:
		_player = AudioStreamPlayer.new()
		_player.name = "RavePlayer"
		add_child(_player)
	_player.stream = _pending_stream if _pending_stream != null else _stream
	# THE RATE BEFORE THE PLAY, not after: a stream started at 1.0 and corrected a
	# frame later has already emitted the frames the correction was for.
	_player.pitch_scale = _rate
	_player.play(seconds)


func _note(line: String) -> void:
	_last_note = line
	print("rave: ", line)
	noted.emit(line)
