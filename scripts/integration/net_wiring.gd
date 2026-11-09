extends Node
## THE ROOM'S SHARED AIR — Phase 20b (M5 of docs/plans/refactor.md). Five
## lanes that all measure the same thing and all reach the same fabric: the
## chirp clock, the track pool, the live wire, the transport reel and the
## multi-phone rig. Lifted out of `main.gd` WHOLE — not one line of behaviour,
## not one signal, not one printed word was changed on the way across.
##
## WHY THESE FIVE TOGETHER. They share one clock (`chirp_sense.now_nanos()`),
## one road out (`mesh.emit_event`) and one mouth (`_speak`), and every one of
## them was wired in `_ready` between `_setup_workshop` and `_setup_body`. The
## seam between them and everything else was already clean; this file only
## draws it.
##
## THE SHELL RULE, AND HOW IT DIFFERS FROM AN ORGAN. `creature_organ.gd` holds
## no reference to the room at all — it takes method calls and emits signals.
## This is NOT that, and it deliberately says so: a wiring module still lives
## on the shell's members (`m.mesh`, `m.chirp_sync`, `m.cam_session`), because
## they are read by the bar, the workshop panel and the router as well. What it
## owns is the WIRING — the connect() calls and the handlers — and nothing else.
## `m` is the shell, set once by `bind()`; there is no other way up.
const ChirpSyncScript = preload("res://scripts/logic/mesh/chirp_sync.gd")
const ChirpCalScript = preload("res://scripts/logic/mesh/chirp_cal.gd")
const RaveDeckScript = preload("res://scripts/integration/rave_deck.gd")
const TrackPoolScript = preload("res://scripts/logic/mesh/track_pool.gd")
const TrackStoreScript = preload("res://scripts/logic/mesh/track_store.gd")
const LiveStreamScript = preload("res://scripts/logic/mesh/live_stream.gd")
const SessionReelScript = preload("res://scripts/logic/mesh/session_reel.gd")
const CamSessionScript = preload("res://scripts/logic/mesh/cam_session.gd")
## (port batch 2) scripts/body/kp_live.gd is not carried: the port has no pose_changed seam
## (m.pose) to feed it; the live-labels block of setup_hexcam is left out (see there).
## (port batch 2) the port has no transcript panel (m.transcript stays null); only its
## WHO_FAULT constant is read, from the port shell.
const TranscriptScript = preload("res://scripts/integration/transcript_who.gd")

## THE SHELL. Set once by `bind`; the only way up out of this file.
var m: Node = null
## WHERE THE CLIPS GO. Empty means the LAN-PULL road, which is the default and
## the one a shoot in a basement takes: no account, no credentials, no cloud.
## A deployment that wants a push sets this to an opaque URL it pasted in; there
## is no key anywhere in this app to go with it.
var _cam_url := ""
## Fed to a live push while streaming, so the tone is continuous frame to frame.
var _live_tone_phase := 0.0


## The shell, once. Nothing is opened, built or connected here — the five
## `setup_*` calls below run in `_ready`, in exactly the order they always did.
func bind(shell: Node) -> void:
	m = shell


## THE SHARED CLOCK (Phase 18). Two objects and five wires: the seam owns the
## microphone and the speaker, the protocol owns the round, and this owns
## neither — it only carries signals between them, the fabric and the mouth.
## Nothing here opens anything at boot; the first microphone is opened by a
## thumb on the panel.
func setup_chirp() -> void:
	# NANOSECONDS, AND THE AUDIO HAL'S OWN BASE — not merely its unit. Phase 18f,
	# and the field bug it fixes had every number right: two phones measured
	# 152,434,355.8 ms apart at 0.3 ms jitter off ten real sweeps, and then the
	# rave cue landed 151,971,710 ms in the past and was refused as a broken clock.
	# The offsets were folded out of WINDOW stamps (System.nanoTime, since BOOT);
	# `Time.get_ticks_usec()` counts from ENGINE START, so the rave's `t_start` and
	# the receiver's `now` were on a second clock and each phone's uptime-at-launch
	# leaked into the schedule. `chirp_sense.now_nanos()` is the ONE base the whole
	# lane reads, and everything that schedules against a chirp-measured offset
	# reads it: this protocol, and the deck below.
	m.chirp_sync = ChirpSyncScript.new(null, func(): return m.chirp_sense.now_nanos())
	m.chirp_sync.fabric_id = m.mesh.fabric_id
	# R1 — THIS SPEAKER'S OWN LAG, remembered across launches. The protocol opens
	# no file (its header's promise), so the ConfigFile lives in chirp_cal.gd and
	# these are the two wires that carry the number in and back out again.
	m.chirp_cal = ChirpCalScript.new()
	m.chirp_sync.self_lag_ns = m.chirp_cal.load_lag()
	print("chirp: ", m.chirp_cal.last_note())
	m.chirp_sync.wants_cal_saved.connect(func(ns: int):
		m.chirp_cal.save_lag(ns)
		print("chirp: ", m.chirp_cal.last_note()))
	# PHASE 18c — THE CHIRP ASKS FOR THE MICROPHONE LIKE EVERYTHING ELSE. The
	# Fold 4 recorded 24000 samples at rms 0.0017 while its own recognizer was
	# armed: Android gave the chirp's AudioRecord silenced frames, exactly as it
	# promises to. `take_devices` goes through the broker AND parks the ear, and
	# it answers `{ok, why}` so a round that cannot have the microphone refuses
	# out loud instead of measuring the OS's zeros and blaming the room.
	m.chirp_sense.broker = m.broker
	m.chirp_sync.mic_take = func(): return m.chirp_sense.take_devices()
	m.chirp_sync.mic_free = func(): m.chirp_sense.free_devices()
	# PHASE 18e — THE MOUTH GOES FIRST AND THE CHIRP WAITS FOR IT. The field's
	# deaf round and its passing self test differed in exactly one thing: the
	# round talked. A sweep emitted while this phone's own text-to-speech holds
	# the output stream is ducked on the way out and echo-cancelled on the way
	# back in (both handsets reported `no_unprocessed_source`, so capture is
	# VOICE_RECOGNITION, which cancels self-playback by design), and ten windows
	# then measure a room that was being talked over. `ChirpSync` asks before
	# every chirp; the answer is the ear's own `speaking()`.
	m.chirp_sync.mouth_busy = func(): return m.ear.speaking()
	# AND THE MUSIC IS THE MOUTH'S TWIN - see `ChirpSync.deck_busy`. A rave cued
	# during a two-way exchange drowned the leg back: ten chirps, ten refusals at
	# quality ~1.1, and the pair's second point was never booked. An armed deck
	# counts as busy too - it is three seconds from music.
	m.chirp_sync.deck_busy = func(): return m.rave_deck.busy()
	m.chirp_sync.wants_chirp.connect(func(): m.chirp_sense.emit_chirp())
	m.chirp_sync.wants_window.connect(func(ms: int): m.chirp_sense.record_window(ms))
	m.chirp_sync.wants_send.connect(func(kind: String, body: Dictionary, ttl: int):
		m.mesh.emit_event(kind, body, ttl))
	# THE RAVE PLAYS A REAL TRACK, AT THE MESH'S OWN INSTANT — Phase 18d.
	# `ms` is already this phone's local delay: `ChirpSync.rave` picked an instant
	# on the emitter's clock and BOTH phones converted it with
	# `rave_local_start_ns(t_start, offset_ms(peer))` — the offset the chirps
	# measured. The deck only decides what sound to make at it, and a deck with no
	# track hands the cue straight back to the generated beat, which is what the
	# rave was before there was a file to play.
	m.rave_deck.name = "RaveDeck"
	# ...AND ON THE SAME CLOCK THE CUE WAS COMPUTED ON. The deck turns a delay
	# into an instant and then waits for it; a deck reading Godot's ticks while
	# the delay came off the audio base would re-open the very gap Phase 18f
	# closed. One base, everywhere a chirp time is touched.
	m.rave_deck.now_ns = func(): return m.chirp_sense.now_nanos()
	m.add_child(m.rave_deck)
	# R4 — THE DECK ASKS THE STORE, NEVER THE DISK. The lambda reads the member
	# `track_store` live, so it works whether `_setup_tracks` ran before this or
	# after — a rave is never asked for before `_ready` finishes either way.
	m.rave_deck.track_source = func(h: String) -> AudioStream: return m.track_store.stream_for(h)
	# R2-drift: the pitch arrives just before the cue it belongs to.
	m.chirp_sync.wants_rate.connect(func(scale: float): m.rave_deck.set_rate(scale))
	# R4 — `h` is the shared track's hash, or "" for the pre-R4 case; either
	# way an unplayable cue still falls back to the generated beat.
	m.chirp_sync.wants_pattern.connect(func(ms: int, h: String):
		if not m.rave_deck.schedule(ms, h):
			m.chirp_sense.play_pattern(ms)
		# R6 — the reel gets a record of the rave the instant it is scheduled, so
		# a pause pressed later has a downbeat to measure against.
		if m.session_reel != null:
			m.session_reel.adopt_start(h, m.chirp_sense.now_nanos() + ms * 1_000_000))
	m.rave_deck.noted.connect(func(line: String):
		if m.transcript != null:
			m.transcript.add(TranscriptScript.WHO_FAULT, line))
	# NEVER SILENT — AND NOT ALWAYS SPOKEN, which the field taught the hard way.
	# A round's own sentences (it started, it landed, it refused) go through the
	# same mouth every other answer does...
	m.chirp_sync.said.connect(func(line: String):
		m._speak(line)
		m._refresh_workshop())
	# ...and the per-chirp diagnostics go to the log and the transcript ONLY. Ten
	# quality ratios read aloud for one dead speaker is not honesty, it is noise.
	m.chirp_sync.noted.connect(func(line: String):
		print("chirp: ", line)
		if m.transcript != null:
			m.transcript.add(TranscriptScript.WHO_FAULT, line)
		m._refresh_workshop())
	m.chirp_sync.round_done.connect(func(_p, _o, _j, _g, _d, _r): m._refresh_workshop())
	m.chirp_sense.window_captured.connect(m.chirp_sync.on_window)
	m.chirp_sense.chirp_sent.connect(m.chirp_sync.on_chirp_sent)
	# A FAULT ON THE EMIT ROAD ENDS THE ROUND. A chirp that was announced but
	# never sounded makes every window after it a measurement of the room, and
	# the round would otherwise blame the room for the speaker. A degradation
	# (no HAL timestamp, no unprocessed source) is not a death and is only logged.
	m.chirp_sense.faulted.connect(func(why: String):
		print("chirp: fault ", why)
		if m.chirp_sync != null and ChirpSyncScript.is_emit_fault(why):
			m.chirp_sync.on_emit_failed(why))
	m.chirp_sense.pattern_played.connect(func(t: int, precise: bool):
		print("rave: started at ", t, " precise=", precise))
	print("chirp: backend=", m.chirp_sense.backend_name())


## R4 — THE TRACK POOL. Six wires and the same bargain the chirp lane made: the
## protocol is pure and opens no file, the store is the only thing that touches
## `user://`, and nothing here reads a disk for a track until a thumb asks.
func setup_tracks() -> void:
	m.track_store = TrackStoreScript.new()
	m.track_pool = TrackPoolScript.new(func(): return Time.get_ticks_msec())
	m.track_pool.store = m.track_store
	m.track_pool.fabric_id = m.mesh.fabric_id
	# WHAT THIS PHONE ALREADY HAS, told once, so an offer that lands before any
	# button is pressed is refused for free instead of pulling a song twice.
	for h in m.track_store.held():
		m.track_pool.hold(h)
	# AND THE ONE THAT CAME WITH THE BUILD - the field's "I have no song to hand
	# around" on a phone carrying 6.5 MB of song. `user://tracks/` is empty until
	# somebody hands this phone a file, so a room of fresh phones could never start
	# a transfer. Registered as a POINTER, never copied - see TrackStore.bake.
	var baked: String = m.track_store.bake(RaveDeckScript.TRACK_PATH)
	if baked != "":
		# (port batch 2) the port ships the song as .mp3.bin; the pool offers it under its .mp3 name.
		m.track_pool.hold(baked, RaveDeckScript.TRACK_PATH.get_file().trim_suffix(".bin"))
		# THE SEED IS WHAT A FRESH PHONE MEANS BY "the song" until it is given one.
		m.track_pool.set_current(baked)
	# PRINTED EITHER WAY — the boot line a silent field log had no way to check.
	print("track: ", m.track_store.last_note())
	m.track_pool.wants_send.connect(func(kind: String, body: Dictionary, ttl: int):
		m.mesh.emit_event(kind, body, ttl))
	m.track_pool.said.connect(func(line: String):
		print("track: ", line)  # the verdict reaches the log as well as the mouth
		m._speak(line)
		m._refresh_workshop())
	m.track_pool.noted.connect(func(line: String):
		print("track: ", line)
		if m.transcript != null:
			m.transcript.add(TranscriptScript.WHO_FAULT, line))
	m.track_pool.arrived.connect(func(_h: String, _n: String, _b: int):
		m._refresh_workshop())


## R5 — THE LIVE WIRE. Same bargain as the chirp lane and the track pool: the
## protocol is pure and opens nothing, `live_deck` is the one place the
## generator lives, and both wires reach the mesh through `mesh.emit_event`.
func setup_live() -> void:
	m.live_stream = LiveStreamScript.new(func(): return m.chirp_sense.now_nanos())
	m.live_stream.fabric_id = m.mesh.fabric_id
	# THE SAME CLOCK TABLE THE RAVE READS — `ChirpSync.rave_offset_ms`, given
	# the one base every chirp-timed thing in this build reads.
	m.live_stream.offset_ms_for = func(src: String) -> float:
		return m.chirp_sync.rave_offset_ms(src, m.chirp_sense.now_nanos()) if m.chirp_sync != null else 0.0
	m.live_stream.wants_send.connect(func(kind: String, body: Dictionary, ttl: int):
		m.mesh.emit_event(kind, body, ttl))
	m.live_stream.said.connect(func(line: String):
		print("live: ", line)
		m._speak(line)
		m._refresh_workshop())
	m.live_stream.noted.connect(func(line: String):
		print("live: ", line)
		if m.transcript != null:
			m.transcript.add(TranscriptScript.WHO_FAULT, line))
	m.live_deck.name = "LiveDeck"
	m.live_deck.now_ns = func(): return m.chirp_sense.now_nanos()
	m.add_child(m.live_deck)
	m.live_deck.attach(m.live_stream)
	m.live_deck.noted.connect(func(line: String): print("live: ", line))


## R6 — THE TRANSPORT BAR. Pure record, no speaker of its own; the deck is
## reached through [wants_jump] alone, exactly as the rave is through
## `wants_pattern`.
func setup_session() -> void:
	m.session_reel = SessionReelScript.new(func(): return m.chirp_sense.now_nanos())
	m.session_reel.fabric_id = m.mesh.fabric_id
	m.session_reel.offset_ms_for = func(src: String) -> float:
		return m.chirp_sync.rave_offset_ms(src, m.chirp_sense.now_nanos()) if m.chirp_sync != null else 0.0
	m.session_reel.have_track = func(h: String) -> bool:
		return m.track_store.has(h) if m.track_store != null else false
	m.session_reel.wants_send.connect(func(kind: String, body: Dictionary, ttl: int):
		m.mesh.emit_event(kind, body, ttl))
	m.session_reel.said.connect(func(line: String):
		print("session: ", line)
		m._speak(line)
		m._refresh_workshop())
	m.session_reel.noted.connect(func(line: String):
		print("session: ", line)
		if m.transcript != null:
			m.transcript.add(TranscriptScript.WHO_FAULT, line))
	# THE DECK ALREADY KNOWS HOW TO SIT AT A SAMPLE — R6's deck half landed in
	# 25acd5a. `jump` plays whatever this phone already has loaded; a track this
	# phone lacks is [missing_track]'s problem, not this call's.
	m.session_reel.wants_jump.connect(func(_track_hash: String, position_ms: int, playing: bool):
		m.rave_deck.jump(position_ms, playing))
	m.session_reel.missing_track.connect(func(h: String):
		print("session: missing ", h.substr(0, 8) if h.length() > 8 else h))


## HEXCAM — THE RIG. Pure FSM, no camera of its own; the lens is reached
## through `wants_record` alone, exactly as the rave is through `wants_pattern`.
func setup_hexcam() -> void:
	m.cam_session = CamSessionScript.new(func(): return m.chirp_sense.now_nanos())
	m.cam_session.fabric_id = m.mesh.fabric_id
	# THE SAME ROAD THE GATE WALKS, and that agreement is the point. The gate
	# passes a peer this phone reaches through a THIRD phone — `via_offset_ms`
	# composes those — while `rave_offset_ms` only ever knew about direct pairs
	# and answers NAN for the rest. A rig that armed on a two-hop road and then
	# converted its instant with nothing was a rig whose gate and whose
	# arithmetic disagreed about which peers exist. The direct pair is still
	# preferred: it carries the drift extrapolation, which a composed road does
	# not.
	m.cam_session.offset_ms_for = func(src: String) -> float:
		if m.chirp_sync == null:
			return 0.0
		var direct: float = m.chirp_sync.rave_offset_ms(src, m.chirp_sense.now_nanos())
		if is_finite(direct):
			return direct
		var road: Dictionary = m.chirp_sync.graph().via_offset_ms(
			m.mesh.fabric_id, src, m.chirp_sense.now_nanos())
		var v := float(road.get("offset_ms", NAN))
		return v if bool(road.get("ok", false)) and is_finite(v) else 0.0
	# THE GATE'S ORACLE. The clock graph already knows how to find a road to a
	# phone we never chirped at; a second search here would be a second place
	# the gate could be wrong.
	m.cam_session.quality_for = func(peer: String, now: int) -> Dictionary:
		if m.chirp_sync == null:
			return {"ok": false, "jitter_ms": INF}
		return m.chirp_sync.graph().via_offset_ms(m.mesh.fabric_id, peer, now)
	m.cam_session.drift_ppm_for = func(src: String) -> float:
		if m.chirp_sync == null:
			return 0.0
		var r: Dictionary = m.chirp_sync.rate_ppm(src)
		return float(r["ppm"]) if bool(r["ok"]) else 0.0
	m.cam_session.wants_send.connect(func(kind: String, body: Dictionary, ttl: int):
		m.mesh.emit_event(kind, body, ttl))
	m.cam_session.said.connect(func(line: String):
		print("cam: ", line)
		m._speak(line)
		m._refresh_workshop())
	m.cam_session.noted.connect(func(line: String):
		print("cam: ", line)
		if m.transcript != null:
			m.transcript.add(TranscriptScript.WHO_FAULT, line))
	m.cam_session.roster_changed.connect(func(_n: int): m._refresh_workshop())
	# AUTO RIG, read once at boot. The FSM holds the flag; this file holds the
	# file — the same split chirp_cal.gd and chirp_sync.gd have.
	m.cam_session.auto_join = m.cam_prefs.load_auto()
	# ── WHO ELSE IS IN THE ROOM (chirp24) ────────────────────────────────────
	# Owner, on chirp23: "auto rig: no, it requires join". Auto rig only ever
	# ANSWERED rig traffic, so two phones with the switch on sat waiting for each
	# other and a thumb had to break the tie. The FSM starts one itself now, and
	# this is the one fact it needs to do it: the ids presence has already met.
	# A list, read once a frame, off a registry something else was keeping —
	# nothing here watches, scans or asks anybody anything.
	m.cam_session.peers_present = func() -> Array:
		return m.presence.visitors.keys()
	print("cam: ", m.cam_prefs.note())
	m.cam_deck.name = "CamDeck"
	m.cam_deck.now_ns = func(): return m.chirp_sense.now_nanos()
	m.add_child(m.cam_deck)
	m.cam_deck.attach(m.cam_session)
	m.cam_deck.noted.connect(func(line: String): print("cam: ", line))
	# THE SEAM'S ONE SENTENCE — where the take ended up. See `CamDeck.said`: the
	# protocol performs this operation nowhere, because the protocol has never
	# heard of a gallery, so the phone says it here.
	m.cam_deck.said.connect(func(line: String):
		print("cam: ", line)
		m._speak(line)
		m._refresh_workshop())
	# A FAILED EXPORT IS SPOKEN, NOT ONLY LOGGED. A take the person cannot find
	# is the failure this whole road exists to prevent, and finding out about it
	# in logcat is not finding out about it.
	m.cam_deck.faulted.connect(func(line: String):
		print("cam: ", line)
		m._speak(line)
		if m.transcript != null:
			m.transcript.add(TranscriptScript.WHO_FAULT, line))

	# (port batch 2) THE LIVE LABELS block (KpLive fed by m.pose.pose_changed, armed on
	# wants_record, stopped on wants_stop_record) is not carried: the port has no pose seam.


## WHAT THE RIG KNOWS, flattened for one panel section. The FSM's own state plus
## the per-peer clock roads the ARM button is gated on.
func cam_snapshot() -> Dictionary:
	if m.cam_session == null:
		return {}
	var out: Dictionary = m.cam_session.state()
	var rows: Array = []
	# EXPLICIT, NOT INFERRED. `chirp_sense` is an untyped var, so `:=` here has
	# nothing to infer FROM — and the export template's parser refuses that where
	# the headless tools parser waves it through. That difference cost a field
	# build: the app shell came up and main.gd was simply not there.
	var now: int = m.chirp_sense.now_nanos()
	for p: String in m.cam_session.peer_ids():
		var q: Dictionary = {"ok": false, "jitter_ms": INF, "offset_ms": NAN}
		if m.chirp_sync != null:
			q = m.chirp_sync.graph().via_offset_ms(m.mesh.fabric_id, p, now)
		rows.append({"id": p, "ok": bool(q.get("ok", false)),
			"offset_ms": float(q.get("offset_ms", NAN)),
			"jitter_ms": float(q.get("jitter_ms", INF))})
	out["rows"] = rows
	out["haul"] = (m.cam_deck.state() as Dictionary).get("haul", {})
	out["camera"] = m.cam_deck.available()
	out["auto"] = bool(m.cam_session.auto_join)
	return out


## R5 — WHAT GOES OUT WHILE THIS PHONE IS LIVE. No microphone tap is wired yet,
## so the source is a small generated tone — honest and small, the same shape
## the pre-R4 rave fell back to when it had no file. `push` chops it into
## frames itself; this only ever hands over whatever one process frame's worth
## of wall time is.
func push_live_audio(delta: float) -> void:
	var n := int(round(delta * float(LiveStreamScript.RATE_HZ)))
	if n <= 0 or m.live_stream == null:
		return
	var pcm := PackedByteArray()
	pcm.resize(n * 2)
	for i in n:
		pcm.encode_s16(i * 2, int(sin(_live_tone_phase) * 8000.0))
		_live_tone_phase += TAU * 440.0 / float(LiveStreamScript.RATE_HZ)
	m.live_stream.push(pcm)


## THE TOGGLE. `on` is the request, not a report — a second press while already
## streaming (or already stopped) is refused OUT LOUD by [LiveStream] itself.
func on_live_set(on: bool) -> void:
	if m.live_stream == null:
		m._refuse("", "I have no live wire to open")
		return
	if on:
		m.live_stream.start()
	else:
		m.live_stream.stop()
	m._refresh_workshop()


## WHO THE CLOCK IS AIMED AT. The radar's guided peer if a thumb picked one,
## else the only other phone in presence — the desk case, which is the case
## this phase was ruled for. "" when nobody is there, and "" is refused aloud.
func clock_peer() -> String:
	if m._talk_target != "":
		return m._talk_target
	for fid: String in m.presence.visitors:
		return fid
	return ""


## TEN CHIRPS AGAINST THE AIMED PEER, and a spoken offset at the end of them.
func on_sync_clock_asked() -> void:
	m.chirp_sync.sync_round(clock_peer())
	m._refresh_workshop()


## THE RAVE. Both phones compute their own local start from the offset table and
## play the same generated pattern; the owner's ear is the instrument.
func on_rave_asked() -> void:
	# A BROADCAST, AND IT NAMES NOBODY. The rave is the mesh's speaker system:
	# one instant, said once to the whole room, and every phone holding a clock
	# with this one converts it and joins in phase. No peer is aimed at, so a
	# third and fourth handset cost nothing extra.
	#
	# R4 — AND THE CURRENT TRACK IS NAMED. The pool now keeps one: the newest
	# thing this phone holds, which on a fresh phone is the build's own baked
	# track and after a transfer is whatever arrived last. "" survives as the
	# honest answer for a pool holding nothing at all, and "" is still exactly
	# the pre-R4 rave — the generated beat.
	m.chirp_sync.rave(m.track_pool.current_hash() if m.track_pool != null else "")
	m._refresh_workshop()


## ONE CHIRP AT MYSELF. No peer, no mesh: the speaker sounds and this same
## phone's microphone records the window, and the answer is one spoken line that
## names the arrival, the correlation quality and the room's own loudness. It is
## the question a sync round cannot ask — which of the two handsets is deaf.
func on_chirp_test_asked() -> void:
	m.chirp_sync.self_test()
	m._refresh_workshop()


## FIVE CHIRPS AT MYSELF, TIMED. The chirp clock times when sound ARRIVES; the
## rave needs to control when sound LEAVES, and the gap between them is tens of
## milliseconds of AudioTrack and it differs on every handset. Each phone
## measures its own and starts its own schedule that much early.
func on_calibrate_asked() -> void:
	m.chirp_sync.calibrate()
	m._refresh_workshop()


## HAND THE SONG TO THE ROOM — R4. Whatever this phone would rave to: a track it
## was given earlier if it has one, else the baked-in file. Read once, offered
## once, and the room pulls what it is missing. The refusal is spoken, not
## swallowed: a share that could not read its own file says so.
func on_share_track_asked() -> void:
	if m.track_pool == null:
		m._refuse("", "I have no song to hand around")  # never silent, even unbuilt
		return
	# THE CURRENT TRACK, AND NOTHING IS GUESSED AT ANY MORE. The pool knows which
	# song this phone means — the newest it holds — and the store reads it whether
	# it is a file in `user://` or the pointer to the one in the build. The old
	# road took the first hash a directory listing happened to yield and then
	# reached for `res://` with a bare `FileAccess`, which returns nothing inside a
	# packed build; the store's `res_bytes` goes through the imported resource.
	var h := String(m.track_pool.current_hash())
	var bytes: PackedByteArray = m.track_store.load_bytes(h) if h != "" else PackedByteArray()
	var name := String(m.track_pool.current_name())
	if name == "":
		name = "%s.mp3" % h.substr(0, 8) if h != "" else ""
	print("track: share pressed - hash ", h.substr(0, 8) if h != "" else "none",
		" name ", name, " bytes ", bytes.size(), " (", m.track_store.last_note(), ")")
	# ONE DOOR, ONE VERDICT. `share` speaks whichever of the four sentences is
	# true — see TrackPool.share — so this branch cannot go quiet again.
	m.track_pool.share(name, bytes)
	m._refresh_workshop()
