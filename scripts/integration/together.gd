extends RefCounted
const Spine = preload("res://scripts/logic/floor/spine.gd")
const Proof = preload("res://scripts/logic/floor/proof.gd")
## ACTS TOGETHER, THE ONE HOLDER (step B11 slices 3 to 5; lane ws: the session
## and the rhythm). The phone's one ActSession (scripts/logic/mesh/act_session.gd,
## report sa1d section 6) and everything the shell does around it:
##   build     the session is made with the mesh's own key at the first tick that
##             has one; the allies are read from the phone's own file (SafeWrite
##             envelope: used only when ok and an Array) and written back when a
##             join changes them
##   send      every {to, msg} row an answer holds goes out in _send, the one
##             road: Clean.refusal(msg, to) first, then mesh.send_wallet
##   hear      a wallet message whose "m" begins "act_", from a Hexy linked to
##             this phone (anything else changes nothing)
##   again     on a new link and on the mesh's pump (once per AGAIN_MS)
##   tick      the session's beat on the room's clock; the rhythm's buzz while
##             buzzes(room_now) holds, one per beat (Beat.next_instant); at the
##             end, this phone's result and one journal entry
## The room's time is mesh.room_time() (Wmn: room_clock.status(local_now));
## instant_ms null = not ready, and the session refuses with its own reason.
## (ck1) THE CLOCK'S BOUND IS READ; (build 724) a bound past
## ActSession.MAX_CLOCK_ERR_MS no longer stops an act: it runs best effort. A rhythm buzzes, and a song is cued,
## only while the bound is within TIGHT_MS, or, when no better clock is coming,
## best effort with the real bound said once in `lines`.
## THE CHIRP (owner 2026-10-17, "Yes, chirp"). Once both joins of a two-phone
## rhythm or song are held, both phones plan the same pair round from them
## (air_round.gd plan: the later join's signed instant plus LEAD_MS), start it
## when the room reaches that instant (IxVoiceAdapter.chirp_pair_round: a quiet
## train of three sweeps each, both microphones listening), and hand the
## arrival stamps to the room clock (mesh.air_heard), which steps the pair to
## the air's offset. While the round runs the count is not said aloud (the
## microphones are listening) and the beat waits; the outcome is one line:
##   hexy proof: chirp_sync peer=<id8> offset_ms=<f> err_ms=<f> heard=<n>
##   hexy proof: chirp_sync failed [source=<road> ]why=<plain>    (the radio clock stays)
## (ck2) and, for every round the microphone answered, before either:
##   hexy proof: chirp_road <id8> source=<road> effects=<ns,aec,agc> volume=<v>/<max>
##               self_snr=<f> self_peak=<f> other_snr=<f>
## (ck3) and, when the native says it (ixvoice from ck3 on), ms into the window:
##   hexy proof: chirp_play <id8> w=<window> ask=<ms> play=<ms> emit=<ms> r1=<first read>
##               h=<head frames>/<frames> u=<underruns> static|stream s=<own best> o=<other best>
## source: the microphone road the round recorded on (Chirp.kt, ChirpSource:
## unprocessed, mic, camcorder, voice_recognition). The success line keeps its
## shape (the phone gates read it to its end); the road is its own line.
##
## THE PERIOD of a rhythm. No source holds one: no beat detection exists in
## the original or the first prototype (beat.gd header, B11 slice 3 "new"), so
## the tempo is the starter's own cadence: 60000 / steps_per_min of the motion
## telemetry (the reading locomotion.gd uses), handed in by the host. A cadence
## the phone does not hold, or one outside 30 to 120 a minute, refuses the
## start with the reason: no tempo is made up.
## THE STEPS. The port holds no step stamp (held_acts.gd step() gives sustained
## episodes, locomotion.gd a cadence): the host's step source answers [] and the
## judge counts nothing as hit. No step is made up.
##
## THE SONG (lane ws2, B11 slice 4). Share takes a music document through
## SongStore and plays that selected file from together_songs_dir();
## its sha256 and length through TrackPool and the player. The starter offers it
## to each joined phone (pool.offer, once per change of the joined set and on a
## new link) and says its own speaker lag (song_cue); a joined phone without it
## asks for it (the pool, on the starter's offer only), the pieces going through
## Clean.split(.., Clean.allowance("song", the joined)) on _send's check and on
## the hearing check; nothing travels without the allowance. The play: one deck
## per act (Deck: the due instant plus this phone's lag minus the starter's;
## late joins are refused), one player, playing only while
## session.plays(room_now). The lag is the phone's stored measurement
## (user://chirp_cal.cfg, the first prototype's chirp_cal.gd:20-31, 71-77) or
## absent; absent corrects nothing and is said once. Said lines (transfer
## failures, the lag, the result) are the key `together`'s `lines`.
##
## THE SHOT (lane ws3, B11 slice 5). The camera's one door is IxCapAdapter
## (made at first need, its gates plugin -> vision consent -> permission -> busy,
## its schedule on the room's clock through mesh.local_to_room); the seam is its
## availability(). This phone's own clock reading (ShotGate.own_quality of
## mesh.room_offsets(the others)) goes to start, hear and join: the session
## refuses with the gate's words. A joined phone arms at the act's first tick,
## books shutter_at(instant), ticks the door while session.records(room_now) and
## closes and disarms at the end, on leave, stop, a fault and close. The stamps:
## the first frame's room instant (shutter_opened; take_done pinned by
## room_of_local_ms) and the take's last (the first plus its duration, or the room
## instant the shutter was closed at). The result ShotGate.result_of(nearest(..))
## is reported; the journal's evidence is ShotGate.moment(instant, roster,
## results).
## THE CLIPS (lane ws4). At the end every phone that took a take copies it with
## export_take to moments_dir/<instant>/<own id>.<ext> and offers its bytes (read
## from the camera's path; over TrackPool.MAX_TRACK_BYTES refused with one line)
## to the other phones of the shot's roster (roster_at(instant)) through the
## song's piece road: the same messages (track_offer, track_want, track_chunk),
## the same _send road, under _allowance(), which names "shot" while the current
## act is a shot and "song" while it is a song, never both. The pieces go through
## a second pool, `clips` (ClipPool: TrackPool taking the camera's clip files,
## since TrackPool's own offer takes sound files only); its sha256 keys never
## meet the song's. A phone of the shot asks for every offered clip it lacks; a
## clip is written to moments_dir/<instant>/<taker>.<ext> only whole and with its
## sha256 matched. The moment's journal row waits until every other phone's clip
## is held or lost (or CLIP_WAIT_MS with none coming) and carries `takers`: the
## ids whose clips are held, never a byte or a path (a key named "clips" would be
## refused by the boundary check: "clip" is a media name). Arrival, a corrupt or an
## exhausted transfer: one said line each.
##
## The host (actions.gd; a test's stand-in) answers: together_journal(entry) ->
## {ok, ...}, together_happened() (journey corner 8), together_cadence() ->
## steps a minute or null, together_steps(from_ms, to_ms) -> room instants,
## together_songs_dir() -> where the phone's songs are (absent: no song door).

const ActSessionScript = preload("res://scripts/logic/mesh/act_session.gd")
const BeatScript = preload("res://scripts/logic/mesh/beat.gd")
const CleanScript = preload("res://scripts/logic/mesh/clean.gd")
const SafeWriteScript = preload("res://scripts/logic/journal/safe_write.gd")
const IxVoiceAdapterScript = preload("res://scripts/logic/senses/adapters/ixvoice_adapter.gd")
const TrackPoolScript = preload("res://scripts/logic/mesh/piece_pool.gd")
const DeckScript = preload("res://scripts/logic/mesh/deck.gd")
const SpeakerLagScript = preload("res://scripts/logic/mesh/speaker_lag.gd")
const SongStoreScript = preload("res://scripts/logic/journal/song_store.gd")
const SongPlayerScript = preload("res://scripts/integration/song_player.gd")
const ShotGateScript = preload("res://scripts/logic/mesh/shot_gate.gd")
const IxCapAdapterScript = preload("res://scripts/logic/senses/adapters/ixcap_adapter.gd")
const CamHaulScript = preload("res://scripts/logic/mesh/cam_haul.gd")
const AirRoundScript = preload("res://scripts/logic/mesh/air_round.gd")

## How often the pump repeats this phone's messages (the match's own retry).
const AGAIN_MS: int = 5000
## (ck1) Two phones whose room instants agree within this buzz and play
## together (the rhythm's own gate: a buzz 50 ms off is still one beat).
const TIGHT_MS: float = 50.0
## Why a pair round could not be started, by the adapter's gate.
const AIR_GATES: Dictionary = {
	IxVoiceAdapterScript.REASON_PLUGIN: "no microphone plugin on this phone",
	IxVoiceAdapterScript.REASON_CONSENT: "the voice consent is off",
	IxVoiceAdapterScript.REASON_PERMISSION: "the microphone permission is not granted",
}
## One beat's buzz, ms (acts.gd clamps to its own HAPTIC_MAX_MS).
const BUZZ_MS: int = 60
## Long enough to judge at least eight beats at the slowest allowed cadence.
## (ck1) 40 s, not 20: the pair's chirp takes the first ~16 s after the join
## (air_round.gd LEAD_MS + WINDOW_MS + the stamps' two radio trips), and the
## beats wait for it, so 20 s left a rhythm of a few synced beats.
## (ck4) The window is now 10 s (it covers a 2.5 s radio bound), so the chirp
## takes about the first 19 s; 40 s still leaves 21 s of beats (eight beats at
## the slowest cadence take 16 s).
const RHYTHM_LEN_MS: int = 40000
## (ck3) How long after a judged rhythm's end the other phone's signed report
## may take; past it the rhythm ends with "coin_none ... why=the other phone's
## report never came" and feeds nothing (the feed waits for every report).
const REPORT_WAIT_MS: int = 30000
const SEAM_NOT_BUILT: Dictionary = {"ready": false, "why": "not built"}
const NO_CADENCE: String = "no step cadence on this phone"
## (gd6) The longest a song act holds the room.
const SONG_MAX_MS: int = 60000
## (build 742) A song act holds the room this long past its track's length: the cue waits
## for the guest to hold the song, so the track starts after the act's instant; the starter's
## stop at the track's end (why=track_end) ends the act well before this ceiling.
const SONG_END_PAD_MS: int = 120000
var _song_said_play: String = ""
## The phone's stored speaker lag (chirp_cal.gd:20-22: file, section, key).
const LAG_FILE: String = "user://chirp_cal.cfg"
const SONG_KINDS: PackedStringArray = [Spine.RADIO.track_offer, Spine.RADIO.track_want, Spine.RADIO.track_chunk]
const SONG_WAIT_MS: int = 180000
const SONG_LEAD_MS: int = 2000
## (gd6, build 708: a 6.8 MB song failed over the mesh after 3 re-asks) a guest never waits
## on a big file: over FALLBACK_BYTES, or not held FALLBACK_MS after the offer, it plays
## Hexy's tune at the same start; the starter cues by CUE_WAIT_MS whoever is ready.
const FALLBACK_BYTES: int = 1048576
var fallback_ms: int = 20000
var cue_wait_ms: int = 3000
var _song_fallback: bool = false
var _cued: Array = []
var _stop_why: String = "hush"
## The cue's lead: the window a small file has to arrive in (tests widen it).
var song_lead_ms: int = SONG_LEAD_MS
## The starter's track length from its cue: a guest's deck follows the room's song even
## while its speaker plays Hexy's (shorter) tune.
var _cue_len: Variant = null
## (gd6, build 710: pause/resume heard every 1-2 s) one transport flip per TRANSPORT_GAP_MS
const TRANSPORT_GAP_MS: int = 3000
var _transport_at: int = -1000000000
const SONG_PROBE_MS: int = 1000
const SONG_PROBE_TIMEOUT_MS: int = 1500
const SONG_PROBE_SAMPLES: int = 10
const MAX_LINES: int = 8
## A shot's take runs from its instant this long (the act's len_ms): as long as the
## gate's lead before it (cam_session.gd line 151), so the frames run from the
## shutter to past the instant and nearest() can say the instant was covered.
## The shutter is booked this long BEFORE the instant so the take spans it: twice
## the 218 ms start spread the first prototype measured between two handsets
## (ix64-hexy docs/hexcam.md lines 662 to 670).
const SHUTTER_LEAD_MS: int = 500
## The take length: the lead plus the 2 s after the instant it still covers.
const SHOT_LEN_MS: int = SHUTTER_LEAD_MS + 2000
## The camera's take files (ixcap writes mp4).
const CLIP_EXTS: PackedStringArray = ["mp4", "jpg"]
## (owner 2026-11-14) ONE SHOT BUTTON: a tap is a photo, a press held is a video.
## A held shot (args {hold: true}) records from its instant until the release's stop,
## this long at most; a release before HOLD_MIN_MS past the instant stops it then.
const HOLD_MAX_MS: int = 120000
const HOLD_MIN_MS: int = 1000
## (gd6, batch122 phone test: shot_clock err_ms=1182/1674, the chirp never ran) a shot
## wants the chirp clock: a pair reading worse than SHOT_TIGHT_MS, older than
## SHOT_FRESH_MS, or none, and one chirp round runs BEFORE the act starts (the song's
## order: transfer, chirp, cue). The start waits SHOT_AIR_WAIT_MS at most for it.
const SHOT_TIGHT_MS: float = 20.0
const SHOT_FRESH_MS: int = 600000
const SHOT_AIR_WAIT_MS: int = 24000
## The one line a chirp lost to a muted phone says on the shot cell.
const SHOT_VOLUME_LINE: String = "shot · turn the volume up"
## IxCap records 1080p30 (IxCap.kt WIDTH/HEIGHT/FPS): the sidecar's numbers.
const CAP_FPS: int = 30
## (gd6, build 834: recorders started 1805 / 865 ms after the shared instant) a held
## video's recorder starts this long BEFORE the instant (the camera warm), and the clip
## is cut on the phone to begin at the instant and end at the shared stop.
const PREROLL_MS: int = 2000
const CAP_W: int = 1920
const CAP_H: int = 1080
const FRAME_EXTS: PackedStringArray = ["jpg"]
## How long after the end a moment waits for a clip no phone is sending.
const CLIP_WAIT_MS: int = TrackPoolScript.RETRY_MS * (TrackPoolScript.RETRY_LIMIT + 1)
## After the row: the moment stays held for serving and late arrivals until every
## other phone of the shot is done, or no clip message moved for this long.
const SERVE_WAIT_MS: int = TrackPoolScript.SERVE_IDLE_MS

var mesh: Object = null
var session = null
var allies_path: String = ""
var _host: WeakRef = null
## Buzz one beat: (ms) -> bool. The product's goes through HexyActs' haptic
## door; a test hands in a counter.
var buzz: Callable = Callable()
var _haptic: Node = null
## Say one line aloud: (line) -> bool. The product's goes through
## IxVoiceAdapter.say (false, nothing said, while no voice is there: the chat
## line, said by the screen model, stays); a test hands in a recorder.
var voice: Callable = Callable()
var _voice: RefCounted = null
## (ck1) The chirp's door: an IxVoiceAdapter (the product's is the voice
## door's own, made at first need; a test hands in one on a stand-in plugin).
var air_door: Object = null
## This phone's Clock now, in us (the product's is Clock's; a test with two
## phones in one process hands in each phone's own).
var local_us: Callable = Callable()
## The pair round of the current act: {round, plan, peer, state ("planned",
## "listening", "sent", "done", "failed"), pin, until_ms, why}.
var _air: Dictionary = {}
var _air_proofs: Dictionary = {}
var _why: Variant = null
var _again_ms: int = -1
var _beat_key: String = ""
var _next_beat: Variant = null
var _beat_held: bool = false
var _done: Dictionary = {}
var _rhythm_proofs: Dictionary = {}
var _rhythm_waiting: Dictionary = {}
var _rhythm_report_times: Dictionary = {}
var _song_proofs: Dictionary = {}
var _song_probe: Dictionary = {}
var _shot_proofs: Dictionary = {}
var _song_chunks: Dictionary = {}
var _song_picker: SongStoreScript = null
var _picked_name: String = ""
var _pick_peer: String = ""
## The song. player: the one player (a test's stand-in; the product's is made at
## first need). lag_ns: () -> the phone's speaker lag in ns, or null.
var player: Object = null
var lag_ns: Callable = Callable()
var pool: TrackPoolScript = _song_pool()
var deck: DeckScript = null
var _own: Dictionary = {}
var _own_sig: String = ""
var _held: Dictionary = {}
var _lines: Array = []
var _song_key: String = ""
var _offered_to: Array = []
var _starter_lag: Variant = null
var _lag_read: bool = false
var _lag: Variant = null
var _span: Dictionary = {}
var _local_ms: int = 0
var _armed: bool = false
var _song_ready: Dictionary = {}
var _song_at: Variant = null
var _song_failed: bool = false
var _song_since: int = 0
var _song_offer_tick: int = 0
var _song_transfer_ms: int = 0
var _song_sent_progress: float = 0.0
var _song_end_stop_sent: bool = false
## The shot. camera: the one door (a test's IxCapAdapter on a stand-in plugin;
## the product's made at first need). The rest lives only for one act.
var camera: Object = null
var _shot_key: String = ""
var _shot_closed_key: String = ""
var _shot_sid: String = ""
var _closing_shot: Dictionary = {}
var _stamps: Array = []
var _shot_instant: Variant = null
## The act whose camera was prepared on its offer; the room instant the shutter
## was booked at (-1 before).
var _shot_prep_key: String = ""
var _shot_booked: int = -1
## The clock's precision this phone took the shot with, whole ms (-1: unknown).
var _shot_err_ms: int = -1
## (owner 2026-11-14) the shot armed here: held (a video), its instant, started here.
var _shot_hold: bool = false
var _shot_at: int = -1
var _shot_starter: bool = false
## The shared stop instant of the running shot (its end_at), room ms; -1 unknown.
var _shot_stop_at: int = -1
## (gd6, phone test: each phone rebooked a late instant to its OWN next second, 1.5-4.4 s
## apart) the starter's rebook, heard: instant -> the book every phone of the shot adopts.
var _shot_peer_book: Dictionary = {}
## (gd6) the moment files already handed to the gallery (path -> true); the next scan.
var _gallery_done: Dictionary = {}
var _gallery_next_ms: int = 0
## The clips: where the moments are kept, the second pool, this act's own take
## ({path, sid, key}) and the moment being gathered ({key, at, roster, own,
## offered_to, from: {sha256: taker}, lost: {taker: true}, entry, ended_ms,
## written, own_hash, chunks, served: {peer: {index: true}}, seen_ms}).
var moments_dir: String = "user://moments"
var clips: ClipPool = ClipPool.new()
var _take: Dictionary = {}
var _moment: Dictionary = {}
var _last_moment: Dictionary = {}


## The song's pool taking the camera's clip files: offer and the hearing of an
## offer are TrackPool's own, with the clip's kind in place of a sound's.
class ClipPool:
	extends "res://scripts/logic/mesh/piece_pool.gd"

	func offer(name: String, bytes: PackedByteArray, joined: Array, now_ms: int) -> Dictionary:
		if bytes.is_empty() or bytes.size() > MAX_TRACK_BYTES:
			return _result(false, "invalid clip size")
		if not FRAME_EXTS.has(name.get_extension().to_lower()):
			return _result(false, "shot sends frames only")
		var h := hash_bytes(bytes)
		var recipients: Array = []
		var out := _result(true)
		for peer: Variant in joined:
			if peer is String and peer != "" and not recipients.has(peer):
				recipients.append(peer)
				out.send.append({"to": peer, "msg": make_offer(h, name, bytes.size())})
		_serving[h] = {"name": name, "bytes": bytes.duplicate(), "last_ms": now_ms, "offered": recipients}
		_held[h] = name
		out["hash"] = h
		return out

	func _on_offer(src: String, o: Dictionary, now: int) -> Dictionary:
		if not o.get("name") is String or not FRAME_EXTS.has(String(o.name).get_extension().to_lower()):
			return _result(false, "shot receives frames only")
		if not _whole(o.get("size")) or o["size"] <= 0 or o["size"] > MAX_TRACK_BYTES:
			return _result(false, "invalid clip size")
		if not _whole(o.get("chunks")) or int(o.chunks) != chunk_count_for(int(o["size"])):
			return _result(false, "invalid chunk count")
		var h: String = o.hash
		if ready(h) or _getting.has(h):
			return _result(true, "already held or receiving")
		var g := {"src": src, "name": o.name, "size": int(o["size"]), "count": int(o.chunks),
			"chunks": {}, "asked": [], "due_ms": 0, "retries": 0}
		_getting[h] = g
		var out := _result(true)
		out.send.append(_next(h, g, now))
		return out


## The camera's schedule reads the room clock through this: room = local + offset.
class RoomOffset:
	extends RefCounted
	var mesh: Object = null

	func _init(p_mesh: Object) -> void:
		mesh = p_mesh

	func offset_ms() -> int:
		var local: int = Clock.now_ms()
		var room: Variant = mesh.local_to_room(float(local)) if mesh != null else null
		return int(roundf(float(room))) - local if (room is int or room is float) else 0


func _init(p_mesh: Object, p_allies_path: String, host: Object = null) -> void:
	mesh = p_mesh
	allies_path = p_allies_path
	_host = weakref(host) if host != null else null
	buzz = _buzz_door
	voice = _voice_door
	lag_ns = _lag_door


func host() -> Object:
	return _host.get_ref() if _host != null else null


## The session, made once the mesh holds its key; false while it cannot be.
func holds_session() -> bool:
	if session != null:
		return true
	if mesh == null or mesh.key == null:
		return false
	session = ActSessionScript.new(mesh.key)
	# (2026-12-07, owner) the receiving phone always answers yes / no before its camera takes
	# the shared picture: an ally's shot is an offer too (social_ring.gd ask, share_ask)
	session.ask_shots = true
	var rd: Dictionary = SafeWriteScript.read_json(allies_path)
	if bool(rd.get("ok", false)) and rd.get("value") is Array:
		session.set_allies(rd["value"])
	mesh.wallet_heard.connect(_heard)
	mesh.linked.connect(_linked)
	mesh.pumped.connect(_pumped)
	return true


func close() -> void:
	if mesh != null:
		for pair: Array in [[mesh.wallet_heard, _heard], [mesh.linked, _linked], [mesh.pumped, _pumped]]:
			if (pair[0] as Signal).is_connected(pair[1]):
				(pair[0] as Signal).disconnect(pair[1])
	if _haptic != null and is_instance_valid(_haptic):
		_haptic.free()
	_haptic = null
	_song_stop()
	if _song_picker != null:
		_song_picker.close()
	_song_picker = null
	_shot_close(null)
	_moment_close()
	if player != null and player.has_method("close"):
		player.close()
	session = null


## The room's clock now: its instant in ms, null while it is not ready.
func room_now() -> Variant:
	if mesh == null:
		return null
	var st: Dictionary = _clock()
	if bool(st.get("ready", false)):
		return st.get("instant_ms")
	return null


## The last paired moment's real JPEGs, in the shot's roster order.
## (one tap per feature) The last shot's moment for the take swap (net_shell.haul_moment):
## {key, me, roster, own: path of this phone's take in the moment's folder}; {} while none.
func shot_moment() -> Dictionary:
	if _last_moment.is_empty() or session == null:
		return {}
	var dir: String = _moment_dir(int(_last_moment["at"]))
	var me: String = String(session.my_id())
	var own: String = ""
	for ext: String in CLIP_EXTS:
		if FileAccess.file_exists(dir.path_join(me + "." + ext)):
			own = dir.path_join(me + "." + ext)
			break
	return {"key": str(int(_last_moment["at"])), "me": me, "roster": (_last_moment["roster"] as Array).duplicate(), "own": own, "dir": dir}


func moment_frames() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if _last_moment.is_empty() or session == null:
		return out
	var dir: String = _moment_dir(int(_last_moment["at"]))
	for id: Variant in _last_moment["roster"]:
		var peer: String = String(id)
		var path: String = dir.path_join(peer + ".jpg")
		if FileAccess.file_exists(path):
			out.append({"id": peer, "path": ProjectSettings.globalize_path(path)})
	return out


func _clock() -> Dictionary:
	var st: Variant = mesh.room_time()
	if not st is Dictionary:
		return {"ready": false, "instant_ms": null}
	# (gd6, build 724) a clock past MAX_CLOCK_ERR_MS is used best effort, not read
	# as not ready: acts start on it and its bound is said with the result
	return st


# -- the two seams of the next slices ---------------------------------------------------

## The song's file and player. {ready: false, why: "not built"} while the host
## has no songs door; {ready: false, why} when the phone holds no usable file;
## {ready: true, track: sha256, name, length_ms} when one is held and a player
## exists (the stand-in's, or the engine's own).
func song_seam() -> Dictionary:
	var h: Object = host()
	if h == null or not h.has_method("together_songs_dir"):
		return SEAM_NOT_BUILT.duplicate()
	if player == null and not (Engine.get_main_loop() is SceneTree):
		return {"ready": false, "why": "no player on this phone"}
	var own: Dictionary = _scan(String(h.together_songs_dir()))
	if own.is_empty() and ensure_tune(String(h.together_songs_dir())):
		own = _scan(String(h.together_songs_dir()))
	if own.is_empty():
		return {"ready": false, "why": "no song on this phone"}
	if own.has("why"):
		return {"ready": false, "why": own["why"]}
	return {"ready": true, "track": own["hash"], "name": own["name"], "length_ms": own["length_ms"]}


## Share's song door: one chosen phone file per touch. Debug builds may take
## user://proof_song.<ext> so the phone harness can supply real audio.
func pick_song(peer: String) -> Dictionary:
	if not holds_session() or peer == "" or not mesh.is_linked(peer):
		return _refuse("choose a linked Hexy")
	if room_now() == null:
		return _refuse(ActSessionScript.REASON_CLOCK)
	if _song_picker != null:
		return _refuse("audio picker already open")
	_pick_peer = peer
	_pick_pending = false
	return _open_picker()


## The phone's picker (or, in a debug build, user://proof_song.<ext>); the pick lands in _song_picked.
func _open_picker() -> Dictionary:
	_song_step_fail = ""
	_song_picker = SongStoreScript.new(String(host().together_songs_dir()))
	_song_picker.track_arrived.connect(_song_picked)
	_song_picker.audio_pick_failed.connect(_song_pick_failed)
	if OS.is_debug_build():
		for ext: String in ["mp3", "ogg", "wav"]:
			var path: String = "user://proof_song." + ext
			if FileAccess.file_exists(path):
				var row: Dictionary = _song_picker.import_path(path, "proof_song." + ext)
				if row.is_empty():
					_tune_tried = true  # the harness's own file: its refusal stands (no tune)
					_song_pick_failed(_song_picker.last_error)
					_tune_tried = false
					return {"ok": true, "reason": ""}
				_song_picked(row)
				return {"ok": true, "reason": ""}
	if not _song_picker.pick_audio():
		if _song_picker == null:
			# (gd6, build 738) the picker's own failure signal already played the baked song:
			# a second start would lose to the first on every phone
			return {"ok": true, "reason": ""}
		# (gd6, build 704: no song played) no picker on this phone: Hexy's own tune
		return _play_tune(String(_why) if _why != null else "")
	return {"ok": true, "reason": ""}


## (gd6, build 740) THE SONG WITHOUT THE PICKER, for a skill's yes: the baked Eight Steps of
## Qi (as the door played it on build 720 with no song picked), offered to
## `peer` now on the same road as the door's (start -> song_offer -> song_baked ...). A
## picker the door left open is closed first: it cannot hold the skill back.
func song_now(peer: String) -> Dictionary:
	if not holds_session() or peer == "" or not mesh.is_linked(peer):
		return _refuse("choose a linked Hexy")
	if room_now() == null:
		return _refuse(ActSessionScript.REASON_CLOCK)
	if _song_picker != null:
		if _song_picker.has_method("close"):
			_song_picker.close()
		_song_picker = null
	var cur: Dictionary = session.current(room_now())
	if String(cur.get("kind", "")) == ActSessionScript.KIND_SONG and not bool(cur.get("cancelled", false)) and session.phase(room_now()) in ["counting", "running", "offered"]:
		# (build 742: the Fold's own song skill fired during the A22's song) a song already on:
		# this phone joins it (late, at its place), nothing starts and nothing is said
		if String(cur.get("state", "")) == "joined":
			Proof.raw("song_now joined already")
			return {"ok": true, "reason": ""}
		var joined: Dictionary = session.join_ally(String(cur.get("by", "")), room_now(), own_shot())
		Proof.raw("song_now join %s ok=%s" % [String(cur.get("by", "")).left(8), str(bool(joined.get("ok", false))).to_lower()])
		_send(joined)
		return {"ok": bool(joined.get("ok", false)), "reason": ""}
	Proof.raw("song_now peer=%s" % peer.left(8))
	# the baked song: every phone holds it by its hash, nothing to send, both play at once
	_pick_peer = peer
	_tune_tried = false
	return _play_tune("a skill's song")


func _song_picked(row: Dictionary) -> void:
	_picked_name = String(row.get("name", ""))
	_song_picker = null
	var peer: String = _pick_peer
	_pick_peer = ""
	_pick_pending = false
	# (gd6, build 774: the song waited although a Hexy was linked) a Hexy linked now takes the
	# normal song flow: the one picked for, else the first linked
	if peer == "" or mesh == null or not bool(mesh.is_linked(peer)):
		peer = _pending_peer()
	if peer == "":
		# (build 768) picked with no Hexy linked, or the link dropped while the picker was open
		_hold_song(_picked_name)
		return
	var answer: Dictionary = start(Spine.DOOR_SONG, {"peer": peer})
	if not bool(answer.get("ok", false)):
		if not bool(mesh.is_linked(peer)):
			_hold_song(_picked_name)
			return
		_song_pick_failed(String(answer.get("reason", "cannot start song")))
	else:
		pending_song = ""


# -- (gd6, build 768) A SONG PICKED WITH NO LINK WAITS ---------------------------------------
## The owner: "when a song is picked with no link, keep it pending and send it when the next
## Hexy links". Build 768: the A22/Fold link dropped while the picker was open; the picked song
## was refused ("the chosen Hexy is not in this room") and Share then said "no Hexy linked
## directly" and "no song held". Now the picked song is held here (`pending_song`, the file's
## name in the songs folder), one line is said (SONG_READY), and the first tick with a Hexy
## linked directly and the room's clock ready starts the song with it, on the same road as the
## door's (start -> song_offer -> the pieces). A new pick replaces it. Proof lines:
##   hexy proof: song_pending name=<file>
##   hexy proof: song_pending_sent peer=<id8> name=<file>
const SONG_READY: String = "song ready, it plays when a Hexy links"
var pending_song: String = ""
var _pick_pending: bool = false
var _pending_try_ms: int = -1000000000


func _hold_song(name: String) -> void:
	if name == "":
		return
	pending_song = name
	_pending_try_ms = -1000000000
	_say("song_ready:%s:%d" % [name, int(Clock.now_ms())], SONG_READY)
	Proof.raw("song_pending name=%s" % name)


## Share's song door with no Hexy linked: the phone's picker opens now, and the song picked waits
## for the next Hexy that links (SONG_READY).
func pick_song_pending() -> Dictionary:
	if host() == null or not host().has_method("together_songs_dir"):
		return _refuse(String(SEAM_NOT_BUILT["why"]))
	if _song_picker != null:
		return _refuse("audio picker already open")
	_pick_peer = ""
	_pick_pending = true
	return _open_picker()


## The first Hexy linked directly now that is in the room ("" when none).
func _pending_peer() -> String:
	if mesh == null or not mesh.has_method("gathering"):
		return ""
	var who: Variant = (mesh.gathering() as Dictionary).get("who", [])
	if not (who is Array):
		return ""
	var mine: String = session.my_id() if session != null else ""
	for id: Variant in who:
		if String(id) != mine and bool(mesh.is_linked(String(id))):
			return String(id)
	return ""


## Every tick: a waiting song goes to the first Hexy linked (tried at most once per AGAIN_MS).
func _pending_song_tick(now: Variant) -> void:
	if pending_song == "" or now == null or _song_picker != null:
		return
	var local: int = int(Clock.now_ms())
	if local - _pending_try_ms < AGAIN_MS:
		return
	var peer: String = _pending_peer()
	if peer == "":
		return
	_pending_try_ms = local
	var name: String = pending_song
	_picked_name = name
	var answer: Dictionary = start(Spine.DOOR_SONG, {"peer": peer})
	if bool(answer.get("ok", false)):
		pending_song = ""
		Proof.raw("song_pending_sent peer=%s name=%s" % [peer.left(8), name])
	else:
		Proof.raw("song_pending_wait peer=%s why=%s" % [peer.left(8), String(answer.get("reason", ""))])


func _song_pick_failed(reason: String) -> void:
	_song_picker = null
	if _pick_pending:
		# nothing picked with no link: nothing waits, the reason is kept
		_pick_pending = false
		_pick_peer = ""
		_why = reason
		return
	if _pick_peer != "" and not _tune_tried:
		_play_tune(reason)  # (gd6) nothing picked: the song still plays, Hexy's tune
		return
	_pick_peer = ""
	_why = reason


# -- (gd6, owner build 704: "song didn't work") THE SONG ALWAYS PLAYS -------------------------
## With no song file on this phone (or none picked) the song is HEXY'S TUNE: a short melody
## made here (an 8 kHz, 8-bit WAV: a few hexagram tones, 16 s, about 130 KB, quick to send),
## written once into the songs folder (TUNE_NAME). It is said on the screen before the offer:
## "no song on this phone: Hexy's tune". "hexy proof: song_tune <why>".
const TUNE_NAME: String = "hexy_tune.wav"
const TUNE_RATE: int = 8000
var _tune_tried: bool = false


## The tune's WAV bytes: eight phrases of four notes on a pentatonic scale.
static func tune_wav() -> PackedByteArray:
	var notes: Array = [0, 2, 4, 7, 9, 7, 4, 2, 0, 4, 7, 12, 9, 7, 4, 0]
	var data := PackedByteArray()
	var note_s: float = 0.5
	for rep in range(2):
		for n in notes:
			var f: float = 330.0 * pow(2.0, float(n) / 12.0)
			var count: int = int(note_s * TUNE_RATE)
			for i in range(count):
				var env: float = minf(1.0, float(i) / 200.0) * minf(1.0, float(count - i) / 800.0)
				var v: float = 0.45 * env * (sin(TAU * f * float(i) / TUNE_RATE) + 0.3 * sin(TAU * 2.0 * f * float(i) / TUNE_RATE))
				data.append(clampi(128 + int(v * 127.0), 0, 255))
	var out := PackedByteArray()
	out.append_array("RIFF".to_ascii_buffer())
	out.append_array(_le(36 + data.size(), 4))
	out.append_array("WAVEfmt ".to_ascii_buffer())
	out.append_array(_le(16, 4) + _le(1, 2) + _le(1, 2) + _le(TUNE_RATE, 4) + _le(TUNE_RATE, 4) + _le(1, 2) + _le(8, 2))
	out.append_array("data".to_ascii_buffer())
	out.append_array(_le(data.size(), 4))
	out.append_array(data)
	return out


static func _le(v: int, n: int) -> PackedByteArray:
	var b := PackedByteArray()
	for i in range(n):
		b.append((v >> (8 * i)) & 0xFF)
	return b


## Hexy's tune in `dir` (written when absent). True when it is there.
static func ensure_tune(dir: String) -> bool:
	var path: String = dir.path_join(TUNE_NAME)
	if FileAccess.file_exists(path):
		return true
	DirAccess.make_dir_recursive_absolute(dir)
	var f: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return false
	f.store_buffer(tune_wav())
	f.close()
	return FileAccess.file_exists(path)


## (gd6; ix64-hexy rave_deck.gd TRACK_PATH + net_wiring.gd setup_tracks "the seed is what a
## fresh phone means by the song") THE BAKED SONG: Eight Steps of Qi ships in every build, so
## every phone already holds it by its hash and the offer moves no bytes. It is the song a
## phone with none picked plays; Hexy's generated tune is only the last resort.
const BAKED_PATH: String = "res://assets/audio/eight_steps_of_qi.mp3.bin"
const BAKED_NAME: String = "eight_steps_of_qi.mp3"
var _baked_row: Dictionary = {}


## {hash, name, bytes} of the baked song ({} when the build has none); read once.
func baked() -> Dictionary:
	if _baked_row.is_empty():
		_baked_row = read_baked()
	return _baked_row


static func read_baked() -> Dictionary:
	if not FileAccess.file_exists(BAKED_PATH):
		return {}
	var bytes: PackedByteArray = FileAccess.get_file_as_bytes(BAKED_PATH)
	if bytes.is_empty():
		return {}
	return {"hash": TrackPoolScript.hash_bytes(bytes), "name": BAKED_NAME, "bytes": bytes}


## The act's track is the baked song: held here already (no transfer), as the old pool's hold().
func _hold_baked(track: String) -> void:
	var b: Dictionary = baked()
	if b.is_empty() or String(b["hash"]) != track or _held.get(track) is Dictionary:
		return
	var len: Variant = _player().length_ms(BAKED_NAME, b["bytes"])
	if len == null:
		return
	_held[track] = {"name": BAKED_NAME, "bytes": b["bytes"], "length_ms": len}
	pool.hold(track, BAKED_NAME)
	Proof.raw("song_baked held=%s" % track.substr(0, 8))


## The song to the peer picked when this phone has none: the baked song, written once into
## the songs folder (so the picker and the scan see it); Hexy's tune if that fails.
func _play_tune(why: String) -> Dictionary:
	var peer: String = _pick_peer
	_tune_tried = true
	var h: Object = host()
	var b: Dictionary = baked()
	if h != null and not b.is_empty():
		var dir: String = String(h.together_songs_dir())
		var path: String = dir.path_join(BAKED_NAME)
		DirAccess.make_dir_recursive_absolute(dir)
		if not FileAccess.file_exists(path):
			var f: FileAccess = FileAccess.open(path, FileAccess.WRITE)
			if f != null:
				f.store_buffer(b["bytes"])
				f.close()
		if FileAccess.file_exists(path):
			Proof.raw("song_tune why=%s name=%s" % [why if why != "" else "no song picked", BAKED_NAME])
			_pick_peer = peer
			_song_picked({"name": BAKED_NAME})
			_tune_tried = false
			return {"ok": true, "reason": "no song on this phone: Eight Steps of Qi"}
	if h == null or not ensure_tune(String(h.together_songs_dir())):
		_tune_tried = false
		_pick_peer = ""
		return _refuse("no song on this phone, and Hexy's tune could not be written")
	_say("tune:%d" % int(Clock.now_ms()), "no song on this phone: Hexy's tune")
	Proof.raw("song_tune why=%s" % (why if why != "" else "no song picked"))
	_pick_peer = peer
	_song_picked({"name": TUNE_NAME})
	_tune_tried = false
	return {"ok": true, "reason": "no song on this phone: Hexy's tune"}


func _player() -> Object:
	if player == null:
		player = SongPlayerScript.new()
	return player


## The phone's selected song, or the first file for an older caller of start();
## {} when none, {why} when it cannot be used. Read again only on file change.
func _scan(dir: String) -> Dictionary:
	var songs := SongStoreScript.new(dir)
	var tracks: Array[Dictionary] = songs.list_tracks()
	if tracks.is_empty():
		_own = {}
		_own_sig = ""
		return {}
	# (gd6) Hexy's tune is written into the same folder as the last resort: a song of the
	# phone's own comes first (the tune sorted ahead of "t.mp3" and took its place)
	var row: Dictionary = tracks[0]
	for candidate: Dictionary in tracks:
		if String(candidate["name"]) != TUNE_NAME:
			row = candidate
			break
	for candidate: Dictionary in tracks:
		if String(candidate["name"]) == _picked_name:
			row = candidate
			break
	var name: String = row["name"]
	var sig: String = "%s@%d:%d" % [row["path"], row["modified"], row["size_bytes"]]
	# (b197, b196 A22: "this phone cannot play 01-Title Screen (2).mp3", a file that decodes)
	# the cached scan named a hash whose bytes a received song or the tune had since
	# cleared from _held: solo then found nothing to play. The cache holds only with its bytes.
	# (b200, b199 Fold: the received song never played) re-scanning cleared _held and evicted the
	# pool every tick after a received song, taking the joiner's track away. The cache holds by the
	# file; only the own bytes come back, beside whatever else is held.
	if sig == _own_sig:
		var own_hash: String = String(_own.get("hash", ""))
		if own_hash != "" and not (_held.get(own_hash) is Dictionary):
			var again: PackedByteArray = songs.read_track(name)
			if not again.is_empty():
				_held[own_hash] = {"name": name, "bytes": again, "length_ms": _own["length_ms"]}
		return _own
	_own_sig = sig
	var bytes: PackedByteArray = songs.read_track(name)
	if bytes.is_empty():
		_own = {"why": songs.last_error}
		return _own
	var len: Variant = _player().length_ms(name, bytes)
	if len == null:
		print("hexy proof: song_scan cannot play name=%s bytes=%d head=%s" % [name, bytes.size(), bytes.slice(0, 4).hex_encode()])
		_own = {"why": "this phone cannot play " + name}
		return _own
	var hash: String = TrackPoolScript.hash_bytes(bytes)
	_own = {"hash": hash, "name": name, "length_ms": len}
	_held.clear()
	pool.evict_except(hash)
	_held[hash] = {"name": name, "bytes": bytes, "length_ms": len}
	return _own


## The shot's camera: ready when the door is present and the vision consent and
## the camera permission are held; else the door's own why (plugin_unavailable,
## consent_missing, permission_denied, plugin_busy).
func shot_seam() -> Dictionary:
	var av: Dictionary = _camera().availability()
	if bool(av.get("ok", false)):
		return {"ready": true}
	return {"ready": false, "why": String(av.get("reason", IxCapAdapterScript.REASON_PLUGIN))}


func _camera() -> Object:
	if camera == null:
		var cam = IxCapAdapterScript.new()
		cam.bind_deps(func(_k: String) -> bool: return Consents.resolve(Consents.VISION, false), RoomOffset.new(mesh))
		camera = cam
	return camera


## This phone's own reading of the room's clock (ShotGate.own_quality): ready,
## and the clock's reading of every other member of the gathering.
func own_shot() -> Dictionary:
	var ready: bool = room_now() != null
	if ready and String(_clock().get("clock", "room")) == "phone":
		# (gd6, build 706) on the phone clock there is no per-phone reading to ask:
		# the shot goes ahead on the wall's instant
		return {"ok": true, "jitter_ms": 0.0, "age_ms": 0.0}
	var who: Variant = (mesh.gathering() as Dictionary).get("who", []) if mesh != null else []
	var me: String = String(session.my_id()) if session != null else ""
	var others: Array = []
	for v: Variant in (who if who is Array else []):
		if String(v) != me and String(v) != "":
			others.append(String(v))
	var readings: Variant = mesh.room_offsets(others) if mesh != null and mesh.has_method("room_offsets") else []
	return ShotGateScript.own_quality(ready, readings if readings is Array else [])


## {song, shot}: each seam's answer, for the handles.
func seams() -> Dictionary:
	return {"song": song_seam(), "shot": shot_seam()}


# -- the one send road ------------------------------------------------------------------

## Every row an answer holds, after the boundary check. A row refused by the check
## is not sent and its reason is the holder's why.
func _send(answer: Dictionary, allow: Variant = null) -> void:
	for row: Variant in answer.get("send", []):
		if not (row is Dictionary):
			continue
		var to: String = String((row as Dictionary).get("to", ""))
		var msg: Variant = (row as Dictionary).get("msg")
		var bad: String = _refusal_of(msg, to, allow)
		if bad != "":
			_why = "not clean: " + bad
			continue
		if mesh.send_wallet(to, msg) and msg is Dictionary:
			var m: Dictionary = msg as Dictionary
			_shot_frame_chunk_sent(to, m)
			if String(m.get("m", "")) == Spine.RADIO.act_start and String(m.get("kind", "")) == Spine.DOOR_SONG:
				_song_proof("song_offer", to, String(m.get("act", "")) + ":sent", "sent")
			elif String(m.get("m", "")) == Spine.RADIO.act_start and String(m.get("kind", "")) == Spine.DOOR_SHOT:
				_shot_proof("shot_offer", to, String(m.get("act", "")) + ":sent", "sent")
			elif String(m.get("m", "")) == Spine.RADIO.act_join and String(session.current(room_now()).get("kind", "")) == Spine.DOOR_SONG:
				_song_proof("song_join", to, String(m.get("act", "")) + ":sent", "sent")
			elif String(m.get("m", "")) == Spine.RADIO.act_join and String(session.current(room_now()).get("kind", "")) == Spine.DOOR_SHOT:
				_shot_proof("shot_join", to, String(m.get("act", "")) + ":sent", "sent")
			elif String(m.get("m", "")) == Spine.RADIO.song_flip:
				var act_id: String = String(session.current(room_now()).get("act", ""))
				_song_proof("song_resume" if bool(m.get("playing", false)) else "song_pause", to,
					act_id + ":" + str(m.get("generation", 0)) + ":sent", "sent")
			elif String(m.get("m", "")) == Spine.RADIO.track_chunk:
				var chunk: Dictionary = m.get(Spine.RADIO.track_chunk, {})
				var hash: String = String(chunk.get("hash", ""))
				var act_id: String = String(session.current(room_now()).get("act", ""))
				var sent_key: String = act_id + ":" + to + ":" + hash
				var indices: Dictionary = _song_chunks.get(sent_key, {})
				indices[int(chunk.get("index", -1))] = true
				_song_chunks[sent_key] = indices
				var total: int = TrackPoolScript.chunk_count_for((_held[hash]["bytes"] as PackedByteArray).size(), pool.chunk_bytes) if _held.has(hash) else 0
				if total > 0:
					_song_sent_progress = float(indices.size()) / float(total)
				if total > 0 and indices.size() == total:
					_song_proof("song_track", to, act_id + ":" + hash + ":sent", "bytes=%d ms=%d sent" % [(_held[hash]["bytes"] as PackedByteArray).size(), maxi(0, int(Clock.the().ticks_ms()) - _song_offer_tick)])
					_song_chunks.erase(sent_key)
			if String(m.get("m", "")) == Spine.RADIO.act_start and String(m.get("kind", "")) == Spine.DOOR_RHYTHM:
				_rhythm_proof("rhythm_offer", to, String(m.get("act", "")) + ":sent", "sent")
			elif String(m.get("m", "")) == Spine.RADIO.act_join and String(session.current(room_now()).get("kind", "")) == Spine.DOOR_RHYTHM:
				_rhythm_proof("rhythm_join", to, String(m.get("act", "")) + ":sent", "sent")


func _rhythm_proof(kind: String, peer: String, key: String, detail: String) -> void:
	var once: String = kind + ":" + peer + ":" + key
	if _rhythm_proofs.has(once):
		return
	_rhythm_proofs[once] = true
	Proof.say(kind, peer, detail)


func _song_proof(kind: String, peer: String, key: String, detail: String) -> void:
	var once: String = kind + ":" + peer + ":" + key
	if _song_proofs.has(once):
		return
	_song_proofs[once] = true
	Proof.say(kind, peer, detail)


## This is the exact line printed for one play generation.
static func song_play_line(peer: String, at: int, generation: int, pos_ms: int, err: String) -> String:
	return Proof.line("song_play", peer, "at=%d gen=%d pos_ms=%d err_ms=%s" % [at, generation, pos_ms, err])


func _song_play_print(err: String) -> void:
	if _song_probe.is_empty():
		return
	var once: String = "song_play:" + String(_song_probe["peer"]) + ":" + String(_song_probe["key"])
	if not _song_proofs.has(once):
		_song_proofs[once] = true
		print(song_play_line(String(_song_probe["peer"]), int(_song_probe["at"]),
			int(_song_probe["gen"]), int(_song_probe["pos_ms"]), err))
		print("hexy proof: h2h song engine=native start_err_ms=%s" % err)
	_song_probe.clear()


## Gather the first ten output estimates during the first second of this play.
func _song_play_sample() -> void:
	if _song_probe.is_empty():
		return
	var elapsed_ms: float = float(Clock.the().ticks_us() - int(_song_probe["started_us"])) / 1000.0
	if elapsed_ms <= SONG_PROBE_MS and player != null and player.has_method("heard_position_ms"):
		var heard: Variant = player.heard_position_ms(int(_song_probe["started_us"]))
		var room: Variant = room_now()
		if heard != null and room != null and is_finite(float(heard)) and is_finite(float(room)):
			var expected: float = float(_song_probe["boundary_pos"]) + float(room) - float(_song_probe["at"])
			(_song_probe["samples"] as Array).append(float(heard) - expected)
	var samples: Array = _song_probe["samples"]
	if samples.size() >= SONG_PROBE_SAMPLES or (elapsed_ms >= SONG_PROBE_MS and not samples.is_empty()):
		samples.sort()
		var middle: int = samples.size() / 2
		var median: float = float(samples[middle]) if samples.size() % 2 == 1 else (float(samples[middle - 1]) + float(samples[middle])) / 2.0
		_song_play_print(str(int(roundf(median))))
	elif elapsed_ms >= SONG_PROBE_TIMEOUT_MS:
		_song_play_print("unknown")


func _shot_proof(kind: String, peer: String, key: String, detail: String) -> void:
	var once: String = kind + ":" + peer + ":" + key
	if _shot_proofs.has(once):
		return
	_shot_proofs[once] = true
	Proof.say(kind, peer, detail)


func _shot_frame_chunk_sent(peer: String, msg: Dictionary) -> void:
	if _moment.is_empty() or String(msg.get("m", "")) != Spine.RADIO.track_chunk:
		return
	var body: Variant = msg.get(Spine.RADIO.track_chunk)
	if not body is Dictionary:
		return
	var hash: String = String((body as Dictionary).get("hash", ""))
	if hash == "" or hash not in [String(_moment.get("own_hash", "")), String(_moment.get("frame_hash", ""))]:
		return
	var served: Dictionary = _moment["served"]
	var by_peer: Dictionary = served.get(peer, {})
	var by_hash: Dictionary = by_peer.get(hash, {})
	by_hash[int((body as Dictionary).get("index", -1))] = true
	by_peer[hash] = by_hash
	served[peer] = by_peer
	_moment["served"] = served
	if hash == String(_moment.get("frame_hash", "")) and by_hash.size() >= int(_moment.get("frame_chunks", 0)):
		var frame: Dictionary = _moment["frame"]
		_shot_proof("shot_frame", peer, String(_moment["key"]) + ":" + peer + ":sent",
			"bytes=%d sent" % (frame["bytes"] as PackedByteArray).size())


func _rhythm_peer(cur: Dictionary) -> String:
	for id: Variant in cur.get("members", []):
		if String(id) != session.my_id():
			return String(id)
	return String(cur.get("by", "")) if String(cur.get("by", "")) != session.my_id() else ""


## The boundary check of one row. A song's message (the offer, the want, a piece)
## is judged through Clean.split with the song's allowance, naming the joined
## phones; every other message under no allowance.
func _refusal_of(msg: Variant, to: String, allow: Variant = null) -> String:
	if msg is Dictionary and SONG_KINDS.has(String((msg as Dictionary).get("m", ""))):
		var sp: Dictionary = CleanScript.split(msg, [to], allow if allow is Dictionary else _allowance())
		return String((sp["refused"] as Dictionary).get(to, ""))
	return CleanScript.refusal(msg, to)


## The one allowance, named by the current act's kind: "song" to its joined
## phones, "shot" to the phones of the shot (roster_at its instant); none else.
func _allowance() -> Dictionary:
	if session == null:
		return {}
	var now: Variant = room_now()
	var cur: Dictionary = session.current(now)
	match String(cur.get("kind", "")):
		ActSessionScript.KIND_SONG:
			return CleanScript.allowance("song", session.roster(now))
		ActSessionScript.KIND_SHOT:
			return CleanScript.allowance("shot", session.roster_at(cur["at"], now))
	return {}


## The clip road's allowance: "shot" to the moment's own roster (the ids of that
## shot, kept with the moment), whatever act is current; none without a moment.
func _clip_allowance() -> Dictionary:
	if _moment.is_empty():
		return {}
	return CleanScript.allowance("shot", _moment["roster"])


## The clip road: every row under the moment's own allowance.
func _clip_send(answer: Dictionary) -> void:
	_send(answer, _clip_allowance())


## Keep a refusal's reason (null on success) and give the answer back.
func _answer(answer: Dictionary) -> Dictionary:
	_send(answer)
	var ok: bool = bool(answer.get("ok", false))
	var reason: String = String(answer.get("reason", ""))
	_why = null if ok and reason == "" else (reason if reason != "" else null)
	var out: Dictionary = {"ok": ok, "reason": reason}
	if answer.has("act"):
		out["act"] = answer["act"]
	if answer.has("at"):
		out["at"] = answer["at"]
	return out


func _refuse(reason: String) -> Dictionary:
	_why = reason
	return {"ok": false, "reason": reason}


# -- hearing, repair -------------------------------------------------------------------

func _heard(peer: String, msg: Dictionary) -> void:
	var m: String = String(msg.get("m", ""))
	var songish: bool = m.begins_with("song_") or m.begins_with("track_") or (m.begins_with("act_") and (String(msg.get("kind", "")) == Spine.DOOR_SONG or String(session.current(room_now()).get("kind", "") if session != null else "") == Spine.DOOR_SONG))
	if session == null or not _peer_here(peer):
		if songish:
			_song_rx_log(peer, m, false, "no session" if session == null else "not a Hexy heard directly")
		return
	if m == MEET_KIND or m == MEET_AGAIN:
		_meet_heard(peer, msg)
		return
	if m == SHOT_REBOOK_KIND:
		_shot_rebook_heard(peer, msg)
		return
	if m == SHOT_ASK_KIND or m == SHOT_YES_KIND or m == SHOT_NO_KIND:
		_shot_ask_heard(peer, m, msg)
		return
	if m.begins_with("act_"):
		var answer: Dictionary = session.hear(peer, msg, room_now(), own_shot())
		_shot_yes_join(peer, msg, answer)
		if songish:
			_song_rx_log(peer, m, bool(answer.get("ok", false)), String(answer.get("reason", "")))
		_send(answer)
		if bool(answer.get("ok", false)) and m == Spine.RADIO.act_report:
			var reported: Dictionary = session.current(room_now())
			if String(reported.get("kind", "")) == Spine.DOOR_RHYTHM and String(reported.get("act", "")) == String(msg.get("act", "")):
				var report_key: String = ActSessionScript.key_of(String(reported["act"]), String(reported["by"]))
				if not _rhythm_report_times.has(report_key):
					_rhythm_report_times[report_key] = {}
				(_rhythm_report_times[report_key] as Dictionary)[peer] = int(msg.get("t", 0))
				_rhythm_sync(report_key)
		if bool(answer.get("ok", false)) and m == Spine.RADIO.act_start and String(msg.get("kind", "")) == Spine.DOOR_RHYTHM:
			_rhythm_proof("rhythm_offer", peer, String(msg.get("act", "")) + ":heard", "heard")
		elif bool(answer.get("ok", false)) and m == Spine.RADIO.act_start and String(msg.get("kind", "")) == Spine.DOOR_SONG:
			_song_proof("song_offer", peer, String(msg.get("act", "")) + ":heard", "heard")
		elif bool(answer.get("ok", false)) and m == Spine.RADIO.act_start and String(msg.get("kind", "")) == Spine.DOOR_SHOT:
			_shot_proof("shot_offer", peer, String(msg.get("act", "")) + ":heard", "heard")
		elif bool(answer.get("ok", false)) and m == Spine.RADIO.act_join:
			var cur: Dictionary = session.current(room_now())
			if String(cur.get("kind", "")) == Spine.DOOR_RHYTHM:
				_rhythm_proof("rhythm_join", peer, String(msg.get("act", "")) + ":heard", "heard")
			elif String(cur.get("kind", "")) == Spine.DOOR_SONG:
				_song_proof("song_join", peer, String(msg.get("act", "")) + ":heard", "heard")
			elif String(cur.get("kind", "")) == Spine.DOOR_SHOT:
				_shot_proof("shot_join", peer, String(msg.get("act", "")) + ":heard", "heard")
	elif m.begins_with("track_") and _is_clip_msg(peer, msg, m):
		_clip_heard(peer, msg, m)
	elif m.begins_with("track_") or m.begins_with("song_"):
		_song_heard(peer, msg, m)


func _linked(_peer: String) -> void:
	_offered_to = []
	if not _moment.is_empty():
		_moment["offered_to"] = []
	if session != null:
		_send(session.again(room_now()))


func _pumped(now_ms: int) -> void:
	if session == null or (_again_ms >= 0 and now_ms - _again_ms < AGAIN_MS):
		return
	_again_ms = now_ms
	_send(session.again(room_now()))


# -- the taps (actions.gd act_start / act_join / act_leave / act_stop) --------------------

## Start an act of `kind` with the room's members. A rhythm's period is the
## starter's own cadence; a song and a shot wait for their seams.
func start(kind: String, args: Dictionary = {}) -> Dictionary:
	if kind == ActSessionScript.KIND_SHOT and holds_session() and session.ask_shots and not bool(args.get("asked", false)):
		var w: Dictionary = _shot_wait_start(args)
		if not w.is_empty():
			return w
	var r: Dictionary = _start(kind, args)
	if kind == ActSessionScript.KIND_SHOT and not bool(r.get("ok", false)):
		# (gd6, build 708: a shot tap left no line at all) every refusal is said and logged
		var why: String = String(r.get("reason", "")) if String(r.get("reason", "")) != "" else "the shot did not start"
		# (build 722: the same fail line three times in the chat) logged here; said once,
		# by the tap's own reason line
		Proof.raw("shot_fail why=%s" % why)
	return r


## A start waiting for this phone's own stale act to end ({kind, args, after}).
var _pending_start: Dictionary = {}


## A held shot's release that waits for HOLD_MIN_MS of clip: the room instant it goes at.
var _pending_stop_at: int = -1


## True for a held shot (a video): its args hold {hold: true}.
static func hold_act(cur: Dictionary) -> bool:
	return not cur.is_empty() and String(cur.get("kind", "")) == ActSessionScript.KIND_SHOT \
		and cur.get("args") is Dictionary and bool((cur["args"] as Dictionary).get("hold", false))


## The room instant a release at `now` must wait for (0: stop now): a clip of at least
## HOLD_MIN_MS from the instant `at`.
static func hold_stop_after(at: int, now: float) -> int:
	return at + HOLD_MIN_MS if now < float(at + HOLD_MIN_MS) else 0


func _pending_stop_tick(now: Variant) -> void:
	if _pending_stop_at < 0 or now == null or float(now) < float(_pending_stop_at):
		return
	_pending_stop_at = -1
	if hold_act(session.current(now)):
		stop()


func _pending_start_tick(now: Variant) -> void:
	if _pending_start.is_empty() or now == null or float(now) <= float(int(_pending_start["after"])):
		return
	var p: Dictionary = _pending_start
	if p.has("air_until"):
		if (_air_waiting() or not _meet.is_empty()) and _local_ms < int(p["air_until"]):
			return
		var ok: bool = String(_air.get("state", "")) == "done"
		Proof.raw("shot_chirp_first done=%s why=%s" % [str(ok).to_lower(), "the clock is good" if ok else (String(_air.get("why", "")) if String(_air.get("why", "")) != "" else "no answer in time")])
		_shot_pre_done = true
	_pending_start = {}
	var pargs: Dictionary = (p["args"] as Dictionary).duplicate(true)
	var queued: bool = bool(pargs.get("queued_tap", false))
	pargs.erase("queued_tap")
	var r: Dictionary = start(String(p["kind"]), pargs)
	if queued:
		Proof.raw("shot_tap_fired ok=%s" % str(bool(r.get("ok", false))).to_lower())
	_shot_pre_done = false


## peer -> {at_ms (local), err_ms}: the last chirp_sync reading with that Hexy.
var _chirp_fresh: Dictionary = {}
## Set while the deferred start of a shot runs after its chirp round (no second round).
var _shot_pre_done: bool = false


## True when the chirp clock with `peer` is good enough for a shot: a reading within
## SHOT_TIGHT_MS, made in the last SHOT_FRESH_MS.
func shot_clock_fresh(peer: String) -> bool:
	var r: Variant = _chirp_fresh.get(peer)
	if not r is Dictionary:
		return false
	return float((r as Dictionary)["err_ms"]) <= SHOT_TIGHT_MS and _local_ms - int((r as Dictionary)["at_ms"]) <= SHOT_FRESH_MS


## (gd6, batch122) Before a shot on a stale clock: one chirp round with its peer first,
## the start deferred until it ends (done or failed; best effort either way). True when
## the start was deferred. A phone that cannot chirp, or a fresh clock, starts at once.
func _shot_pre_round(args: Dictionary) -> bool:
	if _shot_pre_done or mesh == null or session == null:
		return false
	var peer: String = String(args.get("peer", ""))
	if peer == "":
		var who: Variant = (mesh.gathering() as Dictionary).get("who", [])
		for v: Variant in (who if who is Array else []):
			if String(v) != String(session.my_id()):
				peer = String(v)
				break
	if peer == "" or shot_clock_fresh(peer):
		return false
	var r: Variant = _chirp_fresh.get(peer)
	var said: String = ("err_ms=%.1f age_s=%d" % [float(r["err_ms"]), (_local_ms - int(r["at_ms"])) / 1000]) if r is Dictionary else "err_ms=none"
	var gate: String = String(_air_door().why_unavailable())
	if gate != "":
		Proof.raw("shot_chirp_first skip peer=%s %s why=%s" % [peer.left(8), said, String(AIR_GATES.get(gate, gate))])
		return false
	var running: bool = not _pending_start.is_empty() and _pending_start.has("air_until")
	if not _air_waiting() and _meet.is_empty():
		_meet_send(peer, "shot clock stale")
	if running:
		# (gd6) a tap while the round runs: queued onto it, the round not restarted
		var qargs: Dictionary = args.duplicate(true)
		if not bool(qargs.get("hold", false)):
			qargs["queued_tap"] = true
			Proof.raw("shot_tap_queued why=tapped during the chirp round")
		_pending_start["args"] = qargs
		return true
	_pending_start = {"kind": ActSessionScript.KIND_SHOT, "args": args.duplicate(true), "after": 0,
		"air_until": _local_ms + SHOT_AIR_WAIT_MS}
	Proof.raw("shot_chirp_first peer=%s %s" % [peer.left(8), said])
	return true


func _start(kind: String, args: Dictionary = {}) -> Dictionary:
	if not holds_session():
		return _refuse("this phone holds no key")
	if kind == ActSessionScript.KIND_SONG:
		_song_step_fail = ""
	if kind == ActSessionScript.KIND_SONG or kind == ActSessionScript.KIND_SHOT:
		var seam: Dictionary = song_seam() if kind == ActSessionScript.KIND_SONG else shot_seam()
		if not bool(seam.get("ready", false)):
			return _refuse(String(seam.get("why", "not built")))
	var a: Dictionary = args.duplicate(true)
	var len_ms: int = -1
	if kind == ActSessionScript.KIND_SONG:
		var sg: Dictionary = song_seam()
		a = {"track": sg["track"]}
		# (gd6, build 704: a song held the room for an hour) a song ends at its track's end (the
		# deck's stop, the starter's act_stop) and holds the room SONG_MAX_MS at most (a pause
		# keeps it within that)
		# (gd6, build 742: Eight Steps of Qi stopped after ~60 s, "song_stop why=act_over") the
		# act lasts as long as its track (the deck's own end stops it first: why=track_end), or
		# until a stop or the other phone leaving; SONG_MAX_MS only when the length is unknown
		var track_ms: Variant = sg.get("length_ms")
		len_ms = mini(ActSessionScript.MAX_LEN_MS, int(ceilf(float(track_ms))) + SONG_END_PAD_MS) if (track_ms is int or track_ms is float) and float(track_ms) > 0.0 else SONG_MAX_MS
	if kind == ActSessionScript.KIND_RHYTHM:
		# (gd6 fix, Fold build 696: "no step cadence on this phone", the rule's rhythm did
		# nothing) a rhythm never fails for want of a cadence: the cadence only tunes it
		a = {"period_ms": rhythm_period(args)}
		len_ms = RHYTHM_LEN_MS
	if kind == ActSessionScript.KIND_SHOT and _shot_pre_round(args):
		return {"ok": true, "reason": ""}
	if kind == ActSessionScript.KIND_SHOT:
		var hold: bool = bool(args.get("hold", false))
		a = {"hold": true} if hold else {}
		len_ms = HOLD_MAX_MS if hold else SHOT_LEN_MS
	var who: Variant = (mesh.gathering() as Dictionary).get("who", [])
	var picked: String = String(args.get("peer", ""))
	if picked != "":
		if not (who is Array) or not (who as Array).has(picked):
			return _refuse("the chosen Hexy is not in this room")
		who = [session.my_id(), picked]
	var own: Dictionary = own_shot() if kind == ActSessionScript.KIND_SHOT else {}
	var answer: Dictionary = session.start(kind, _clock(), who if who is Array else [], a, own,
		ActSessionScript.MIN_LEAD_MS if kind == ActSessionScript.KIND_SONG else -1, len_ms)
	if not bool(answer.get("ok", false)) and String(answer.get("reason", "")) == ActSessionScript.REASON_BUSY:
		# (gd6, build 704: "an earlier act holds the room" blocked the shot after a song) the
		# act that holds it is named; this phone's own is ended (its starter's stop) and the
		# new one starts; another phone's says how long it still holds
		var cur: Dictionary = session.current(room_now())
		if not cur.is_empty() and String(cur.get("by", "")) == session.my_id():
			var ended: Dictionary = session.stop(room_now())
			_send(ended)
			Proof.raw("act_end %s why=a new %s" % [String(cur.get("kind", "")), kind])
			_say("ended:%s" % String(cur.get("act", "")), "%s ended: %s now" % [String(cur.get("kind", "")), kind])
			answer = session.start(kind, _clock(), who if who is Array else [], a, own,
				ActSessionScript.MIN_LEAD_MS if kind == ActSessionScript.KIND_SONG else -1, len_ms)
			if not bool(answer.get("ok", false)) and String(answer.get("reason", "")) == ActSessionScript.REASON_BUSY:
				# (gd6, build 728: the first shot tap said "an earlier act holds the room") the
				# stale act's stop names an instant STOP_LEAD_MS out, and a start made before it
				# would overlap it and be lost on every phone: the new act starts on the first
				# tick past that instant, by itself
				var stop_at: int = int(ended.get("at", int(cur.get("end_at", 0))))
				_pending_start = {"kind": kind, "args": args.duplicate(true), "after": stop_at}
				Proof.raw("act_start_deferred kind=%s after=%d" % [kind, int(_pending_start["after"])])
				return {"ok": true, "reason": ""}
		elif not cur.is_empty():
			var left: int = maxi(0, int(cur.get("end_at", 0)) - int(roundf(float(room_now() if room_now() != null else 0))))
			answer["reason"] = "the %s of the other Hexy holds the room for %d s more" % [String(cur.get("kind", "act")), left / 1000]
	if bool(answer.get("ok", false)):
		Proof.raw("act_start kind=%s clock=%s" % [kind, String(_clock().get("clock", "room"))])
	return _answer(answer)


## The one accept of an ally's offer: that Hexy becomes an ally (kept in the
## phone's file), and the act on offer is joined when it still can be.
func join(by: String) -> Dictionary:
	if not holds_session():
		return _refuse("this phone holds no key")
	if not _shot_asked.is_empty() and String(_shot_asked["by"]) == by:
		return _shot_answer(true)
	var cur: Dictionary = session.current(room_now())
	var late_song: bool = String(cur.get("kind", "")) == Spine.DOOR_SONG and String(cur.get("by", "")) == by
	if late_song and session.phase(room_now()) == "running":
		return _refuse("song already playing; join next song")
	var before: Array = session.allies()
	var answer: Dictionary = session.join_ally(by, room_now(), own_shot())
	if bool(answer.get("ok", false)) and session.allies() != before:
		SafeWriteScript.write_json(allies_path, session.allies())
	return _answer(answer)


func leave() -> Dictionary:
	if holds_session() and not _shot_asked.is_empty():
		return _shot_answer(false)
	return _answer(session.leave(room_now())) if holds_session() else _refuse("this phone holds no key")


func stop() -> Dictionary:
	if not holds_session():
		return _refuse("this phone holds no key")
	if not _shot_wait.is_empty():
		_shot_wait_end("shot_wait_cancelled", "shot · cancelled")
		return {"ok": true, "reason": ""}
	# (owner 2026-11-14) the release of a held shot: the stop goes to every phone of it at
	# one shared instant; released before the clip has HOLD_MIN_MS, the stop waits for it
	if not _pending_start.is_empty() and _pending_start.has("air_until") and bool((_pending_start["args"] as Dictionary).get("hold", false)):
		# (gd6, build 834: the tap was dropped) released while the clock's round still ran: a
		# tap, queued; the photo fires when the round ends (good or best effort)
		var targs: Dictionary = (_pending_start["args"] as Dictionary).duplicate(true)
		targs.erase("hold")
		targs["queued_tap"] = true
		_pending_start["args"] = targs
		Proof.raw("shot_tap_queued why=released during the chirp round")
		return {"ok": true, "reason": ""}
	var cur_h: Dictionary = session.current(room_now())
	if hold_act(cur_h) and room_now() != null:
		var stop_after: int = hold_stop_after(int(cur_h["at"]), float(room_now()))
		if stop_after > 0:
			_pending_stop_at = stop_after
			Proof.raw("shot_hold_release deferred_to=%d" % stop_after)
			return {"ok": true, "reason": ""}
	var out: Dictionary = session.stop(room_now())
	if hold_act(cur_h) and bool(out.get("ok", false)):
		Proof.raw("shot_hold_stop at=%d" % int(out.get("at", -1)))
	if not bool(out.get("ok", false)):
		# (share refactor) Stop before the count (offered, or not yet counting): leave it, said to the room
		var left: Dictionary = session.leave(room_now())
		if bool(left.get("ok", false)):
			return _answer(left)
	return _answer(out)


## The song's place in its track, 0..1; null while no deck plays it.
func _song_play_frac(now: Variant) -> Variant:
	if deck == null or now == null:
		return null
	var pos: Variant = deck.position(float(now))
	var length: float = float(deck._length)
	if not (pos is float or pos is int) or length <= 0.0:
		return null
	return clampf(float(pos) / length, 0.0, 1.0)


func song_transport(playing: bool) -> Dictionary:
	if not holds_session() or deck == null or room_now() == null:
		return _refuse("song not ready")
	var t: int = int(roundf(float(room_now())))
	Proof.raw("song_transport playing=%s since_ms=%d" % [str(playing).to_lower(), t - _transport_at])
	if t - _transport_at < TRANSPORT_GAP_MS:
		return {"ok": true, "reason": ""}
	_transport_at = t
	var now: Variant = room_now()
	var cur: Dictionary = session.current(now)
	if cur.is_empty() or String(cur.get("kind", "")) != Spine.DOOR_SONG or String(cur.get("by", "")) != session.my_id():
		return _refuse("only the song starter can change playback")
	var out: Dictionary = deck.request_resume(session.my_id(), float(now), session.roster(now)) if playing else deck.request_pause(session.my_id(), float(now), session.roster(now))
	return _answer(out)


## (gd6, build 714: the owner wants the SAME song on both phones) the song's pool slides a
## 32-piece window and keeps re-asking (20 x 2.5 s without one new piece) before it gives up.
static func _song_pool() -> TrackPoolScript:
	var p: TrackPoolScript = TrackPoolScript.new()
	# (gd6, build 780) build 776's pieces and window (15 KB, 16 in flight: 853,916 bytes in
	# 1.72 s on the two phones); build 780's 768 B x 8 carried 6 KB a round trip (10 then 6 KB/s).
	# Build 778 slowed because windows were re-asked while their pieces still came: now ix64-hexy's
	# rule (track_pool.gd _on_chunk: the next window only once the current one has emptied; tick:
	# re-ask only the pieces still missing), with the re-ask timer from the last piece received.
	p.window = 16
	p.retry_limit = 20
	p.slide = false
	p.timer_from_last = true
	p.chunk_bytes = 15360
	return p


## (h2h) A song's bytes are on the road (asked here or served from here): the other lanes keep
## off the mesh until they land (Mesh.hush, NetShell.tick).
func song_moving() -> bool:
	return pool != null and pool.moving(int(Clock.the().ticks_ms()))


## (build 780) The joiner's song_ready carries the room instant it held the song ("t"); it is
## the one fact both phones of the pair plan the song's chirp round from.
var _song_held_t: Dictionary = {}


func _ready_msg(act: Variant, track: Variant) -> Dictionary:
	var now: Variant = room_now()
	var msg: Dictionary = {"m": Spine.RADIO.song_ready, "act": act, "track": track, "decoded": true}
	if now != null:
		msg["t"] = int(roundf(float(now)))
		_song_held_t[session.my_id()] = int(msg["t"])
	return msg


## {me: T, peer: T}, T the instant the joiner held the song; null until it did.
func _song_held_facts(cur: Dictionary, peer: String) -> Variant:
	var joiner: String = peer if String(cur.get("by", "")) == session.my_id() else session.my_id()
	if not _song_held_t.has(joiner):
		return null
	var t: int = int(_song_held_t[joiner])
	return {session.my_id(): t, peer: t}


## Every phone of the song holds it (its song_ready came, this phone's own included).
func _song_all_hold(now: Variant) -> bool:
	for id: Variant in session.roster(now):
		if not _song_ready.has(String(id)):
			return false
	return true


func song_state() -> String:
	if session == null:
		return ""
	var now: Variant = room_now()
	var cur: Dictionary = session.current(now)
	if cur.is_empty() or String(cur.get("kind", "")) != Spine.DOOR_SONG or String(cur.get("state", "")) != "joined":
		return ""
	if _song_failed:
		return "failed"
	if _song_at == null or deck == null:
		# (gd6, build 714) the guest says how much of the song it holds; the starter waits
		var track: String = String((cur.get("args", {}) as Dictionary).get("track", ""))
		var got: float = pool.progress(track)
		if String(cur.get("by", "")) != session.my_id() and got >= 0.0:
			return "getting song %d%%" % int(floorf(got * 100.0))
		if String(cur.get("by", "")) == session.my_id() and not _song_all_hold(now):
			return "sending song %d%%" % int(floorf(_song_sent_progress * 100.0))
		return "countdown"
	var mode: String = String(deck.state(float(now))["mode"]) if now != null else ""
	return "countdown" if mode == "armed" else mode


## Called each foreground frame; the room instant cannot wait for the shell beat.
func pulse_song() -> String:
	if session == null:
		return ""
	_air_tick()
	var now: Variant = room_now()
	if now == null:
		return ""
	var cur: Dictionary = session.current(now)
	if String(cur.get("kind", "")) == Spine.DOOR_SONG:
		_song_tick(int(Clock.now_ms()), now, cur, {"phase": session.phase(now)})
	return song_state()


# -- (gd5) solo: rhythm and song on this phone alone ----------------------------------------
## owner on build 690: "rhythm doesn't work either" (no Hexy near: "rhythm: not linked yet").
## With no Hexy near a rule's rhythm runs SOLO: the same beat the shared rhythm buzzes
## (the period from this phone's step cadence, once a stride above 120 a minute, else
## SOLO_PERIOD_MS), the same BUZZ_MS haptic, for RHYTHM_LEN_MS, on the local clock;
## a song plays this phone's own song through the same player. A solo act is not a
## session: a Hexy that comes near later is offered acts as before.
## "hexy proof: rhythm_start members=1 via=solo period_ms=<p>" / "song_start members=1 via=solo".
const SOLO_PERIOD_MS: int = 1000
var _solo: Dictionary = {}


## (gd6 fix) THE RHYTHM'S PERIOD, never a refusal: the caller's own period_ms when it
## is a valid beat (a repeated gesture's period), else this phone's step cadence (sf5: a
## walk faster than one beat in MIN_PERIOD_MS beats once a stride, every second step,
## so beat.gd's luck bound holds), else SOLO_PERIOD_MS (1 s) when there is no cadence
## or it is outside the beat's range.
func rhythm_period(args: Dictionary = {}) -> int:
	var given: Variant = args.get("period_ms")
	if (given is int or given is float) and BeatScript.valid_period(int(given)):
		return int(given)
	var h: Object = host()
	var spm: Variant = h.together_cadence() if h != null and h.has_method("together_cadence") else null
	if (spm is int or spm is float) and is_finite(float(spm)) and float(spm) > 0.0:
		var period: int = int(roundf(60000.0 / float(spm)))
		if period < BeatScript.MIN_PERIOD_MS:
			period = int(roundf(120000.0 / float(spm)))
		if BeatScript.valid_period(period):
			return period
	return SOLO_PERIOD_MS


func solo(kind: String, args: Dictionary = {}) -> Dictionary:
	var now: int = int(Clock.now_ms())
	if kind == ActSessionScript.KIND_RHYTHM:
		var period: int = rhythm_period(args)
		_solo = {"kind": kind, "period": period, "next": now, "until": now + RHYTHM_LEN_MS}
		Proof.raw("rhythm_start members=1 via=solo period_ms=%d" % period)
		return {"ok": true, "reason": "rhythm on this phone: %d ms a beat" % period}
	if kind == ActSessionScript.KIND_SONG:
		var seam: Dictionary = song_seam()
		if not bool(seam.get("ready", false)):
			return _refuse(String(seam.get("why", "no song on this phone")))
		var held: Variant = _held.get(String(seam.track))
		if not (held is Dictionary) or not _player().load_track(String(held.name), held.bytes) or not _player().play_from(0.0):
			return _refuse("this phone cannot play " + String(seam.get("name", "its song")))
		_solo = {"kind": kind, "until": now + int(seam.get("length_ms", 0))}
		Proof.raw("song_start members=1 via=solo name=%s" % String(seam.name))
		return {"ok": true, "reason": "playing %s on this phone" % String(seam.name)}
	return _refuse("%s needs a Hexy near" % kind)


## The solo rhythm's beat, on the local clock: true when it buzzed now.
func _solo_beat(now: int) -> bool:
	if String(_solo.get("kind", "")) != ActSessionScript.KIND_RHYTHM:
		return false
	if now >= int(_solo.until):
		_solo = {}
		Proof.raw("rhythm_end members=1 via=solo")
		return false
	if now < int(_solo.next):
		return false
	_solo["next"] = now + int(_solo.period)
	return buzz.is_valid() and bool(buzz.call(BUZZ_MS))


## Whether this phone's solo song still plays (its track not yet over).
func solo_song_on(now_ms: int) -> bool:
	if String(_solo.get("kind", "")) != ActSessionScript.KIND_SONG:
		return false
	if now_ms >= int(_solo.get("until", 0)):
		_solo = {}
		return false
	return true


func solo_kind() -> String:
	return String(_solo.get("kind", ""))


# -- the tick ---------------------------------------------------------------------------

## Once per ring tick: the session's beat, the buzz, the end; -> the tick's key
## `together`: null while the holder is not built, else {phase, kind, by, count,
## go, roster, offer, results, why}, all from the session's own readers.
func tick(now_ms: int) -> Variant:
	_solo_beat(int(Clock.now_ms()))
	if not holds_session():
		return null
	_local_ms = now_ms
	_meet_poll(now_ms)
	_air_tick()
	var now: Variant = room_now()
	_shot_wait_tick()
	_pending_start_tick(now)
	_pending_stop_tick(now)
	_pending_song_tick(now)
	_song_no_answer_tick(now)
	var t: Dictionary = session.tick(now)
	var cur: Dictionary = session.current(now)
	if String(cur.get("kind", "")) == Spine.DOOR_RHYTHM and String(t.get("phase", "")) in ["counting", "running"]:
		var roster: Array = session.roster(now)
		if roster.size() >= Spine.ROOM_MIN_MEMBERS:
			_rhythm_proof("rhythm_start", _rhythm_peer(cur), String(cur["act"]), "at=%d members=%d" % [int(cur["at"]), roster.size()])
	if String(cur.get("kind", "")) == Spine.DOOR_SHOT and String(t.get("phase", "")) in ["counting", "running"]:
		var roster: Array = session.roster(now)
		if roster.size() == 2:
			_shot_proof("shot_start", _rhythm_peer(cur), String(cur["act"]), "at=%d members=%d" % [int(cur["at"]), roster.size()])
	var buzzed: bool = _beat(now, cur)
	_song_tick(now_ms, now, cur, t)
	_shot_tick(now, cur, t)
	# The count aloud, at the instant the session's beat names it: each whole
	# second once, then "go" once (the same beat the chat line is said on).
	# Not while the pair round's microphones listen: the count is drawn anyway.
	# (build 782) a song nobody joined counts nothing down: its card says "asking ..."
	var alone_song: bool = String(cur.get("kind", "")) == Spine.DOOR_SONG and session.roster(now).size() < 2
	if t.get("count") is int and not _air_listening() and not alone_song:
		voice.call(str(t["count"]))
	if bool(t.get("go", false)) and not _air_listening() and not alone_song:
		voice.call("go")
	if bool(t.get("ended", false)) and String(t.get("phase", "")) == "ended":
		_end(now, cur)
	if String(cur.get("kind", "")) == Spine.DOOR_RHYTHM and not cur.is_empty():
		_rhythm_sync(ActSessionScript.key_of(String(cur["act"]), String(cur["by"])))
	_rhythm_overdue(now)
	_clip_tick(now_ms)
	var offer: Variant = null
	if not cur.is_empty() and String(cur.get("state", "")) == "offered":
		offer = {"by": cur["by"], "kind": cur["kind"], "act": cur["act"], "at": cur["at"]}
	elif not _shot_asked.is_empty():
		# (2026-12-07, owner) a shot asked of this phone, not yet answered: the same offer
		offer = {"by": _shot_asked["by"], "kind": ActSessionScript.KIND_SHOT, "act": "ask:" + String(_shot_asked["id"]), "at": null}
	return {"phase": String(t["phase"]), "kind": cur.get("kind"), "by": cur.get("by"),
		"count": null if alone_song else session.countdown(now), "go": bool(t["go"]) and not alone_song, "buzz": buzzed, "roster": session.roster(now),
		"offer": offer, "results": session.results(now), "why": _why, "lines": _lines.duplicate(true),
		"song_state": song_state(), "song_step": song_step(), "song_progress": _song_progress(cur),
		# (share refactor) the act's own instants on the room clock and the song's place in its track
		"at": cur.get("at"), "end_at": cur.get("end_at"), "room_now": now,
		"song_play": _song_play_frac(now), "ranges": ranges.duplicate(true), "ears": ears.duplicate(true), "range_state": range_state.duplicate(), "song_sent": _song_sent_progress, "t0": cur.get("t"),
		"period_ms": (cur.get("args", {}) as Dictionary).get("period_ms") if cur.get("args") is Dictionary else null,
		"song_pending": pending_song if pending_song != "" else null,
		"shot_frames": moment_frames(),
		# (2026-12-07, owner) the starter's shot waiting for a yes: Share's line and its stop
		"shot_wait": {"id": _shot_wait["id"], "peer": String((_shot_wait["peers"] as Array)[0]), "name": _peer_name(String((_shot_wait["peers"] as Array)[0]))} if not _shot_wait.is_empty() else null}


func _song_progress(cur: Dictionary) -> float:
	if String(cur.get("kind", "")) != Spine.DOOR_SONG or _song_at != null:
		return 0.0
	var track: String = String((cur.get("args", {}) as Dictionary).get("track", ""))
	if String(cur.get("by", "")) == session.my_id():
		return _song_sent_progress
	var status: Dictionary = pool.status(track)
	if bool(status.get("ready", false)):
		return 1.0
	var total: int = int(status.get("total", 0))
	if total <= 0:
		return 0.0
	return clampf(float(status["received"]) / float(total), 0.0, 1.0)


## One short buzz per beat of the rhythm, only while buzzes(room_now) holds.
## (build 746) A buzz never fires later than this after its beat.
const LATE_BUZZ_MS: int = 100


func _beat(now: Variant, cur: Dictionary) -> bool:
	var actual: Variant = room_now()
	if now == null or actual == null or cur.is_empty() or not session.buzzes(actual):
		return false
	var key: String = ActSessionScript.key_of(String(cur["act"]), String(cur["by"]))
	var period: int = int((cur["args"] as Dictionary).get("period_ms", 0))
	if key != _beat_key:
		_beat_key = key
		# (gd6, build 746: the Fold joined late and buzzed 1985 ms off) a joiner past the act's
		# instant starts on the next beat of the shared grid
		_next_beat = int(cur["at"]) if float(actual) - float(int(cur["at"])) <= float(LATE_BUZZ_MS) else BeatScript.next_instant(period, int(cur["at"]), float(actual))
		_beat_held = false
	if not _together_timing(cur, key):
		_beat_held = true
		return false
	if _beat_held:
		# The beats that passed while the beat waited for the chirp (and the
		# clock stepped to the air) are gone: the next one is the next beat.
		_beat_held = false
		_next_beat = BeatScript.next_instant(period, int(cur["at"]), float(actual))
	if _next_beat != null and float(actual) - float(_next_beat) > float(LATE_BUZZ_MS):
		# a beat missed by more than LATE_BUZZ_MS (a slow tick): skipped, the next on the grid
		_next_beat = BeatScript.next_instant(period, int(cur["at"]), float(actual))
		if float(_next_beat) < float(actual):
			_next_beat = int(_next_beat) + period
		return false
	if _next_beat != null and float(actual) >= float(_next_beat):
		var did: bool = bool(buzz.call(BUZZ_MS))
		if did:
			_rhythm_proof("rhythm_buzz", _rhythm_peer(cur), key, "at=%d err_ms=%d" % [int(_next_beat), int(roundf(float(actual) - float(_next_beat)))])
		_next_beat = BeatScript.next_instant(period, int(cur["at"]), float(actual) + 1.0)
		return did
	return false


## The foreground frame checks the room instant between the shell's one-second
## ticks. It uses the same beat gate as tick, so a beat can buzz only once.
func pulse_rhythm() -> bool:
	if _solo_beat(int(Clock.now_ms())):
		return true
	if session == null:
		return false
	_air_tick()
	var now: Variant = room_now()
	if now == null:
		return false
	var cur: Dictionary = session.current(now)
	if String(cur.get("kind", "")) != Spine.DOOR_RHYTHM:
		return false
	return _beat(now, cur)


## (ck2) THE COUNTDOWN BETWEEN TICKS: the seconds left on this phone's own
## countdown now (ActSession.countdown), or null. The view reads it every
## frame, so a phone that joins late (r7d: the A22 joined 0.7 s before the
## instant, between two 1 s ticks) still draws the marks it has left.
func pulse_count() -> Variant:
	if session == null:
		return null
	var now: Variant = room_now()
	if now == null:
		return null
	return session.countdown(now)


## The end, once per act on a phone that took part to it: the rhythm's result
## sent, one journal entry (after the boundary check), journey corner 8.
func _end(now: Variant, cur: Dictionary) -> void:
	if cur.is_empty() or now == null:
		return
	var key: String = ActSessionScript.key_of(String(cur["act"]), String(cur["by"]))
	if _done.has(key):
		return
	_done[key] = true
	if String(cur["kind"]) == ActSessionScript.KIND_SONG and _song_failed:
		return
	var h: Object = host()
	var at: int = int(cur["at"])
	var to: float = minf(float(cur["end_at"]), float(now))
	var result: Dictionary = {}
	if String(cur["kind"]) == ActSessionScript.KIND_SONG:
		result = _song_result(String((cur["args"] as Dictionary).get("track", "")))
		var secs: int = int(roundf(float(result["played_ms"]) / 1000.0))
		if secs > 0 or _song_step_fail == "":
			_say(key + ":result", "song · %s" % ("%d s" % secs if secs > 0 else "not played: %s" % (String(_why) if _why != null and String(_why) != "" else _stop_why)))
	if String(cur["kind"]) == ActSessionScript.KIND_SHOT:
		var kept: Dictionary = ShotGateScript.nearest(with_frames(_stamps, at, hold_act(cur)) if key == _shot_key else [], at)
		var res: Dictionary = ShotGateScript.result_of(kept)
		if res.is_empty():
			_say(key + ":result", "shot · " + ShotGateScript.result_reason(kept))
		else:
			if key == _shot_key and not _stamps.is_empty():
				# (owner 2026-11-14) the frame kept (the photo nearest the instant), so the gap
				# between phones is how far apart their photos are, not their first frames
				res[ShotGateScript.FIRST_KEY] = maxi(0, int(roundf(float(kept.get("at_ms", _stamps[0])))))
			_send(session.report(res, now))
			# (build 726: "shot · 3271.0 ms · not covered" was a raw line in the chat) logged only
			Proof.raw("shot_result spread_ms=%.1f covered=%s" % [float(res["spread_us"]) / 1000.0, str(bool(res["covered"])).to_lower()])
		result = ShotGateScript.moment(at, session.roster_at(at, now), session.results(now))
		_moment_open(key, at, session.roster_at(at, now))
	if String(cur["kind"]) == ActSessionScript.KIND_RHYTHM:
		var steps: Variant = h.together_steps(float(at), to) if h != null else []
		result = BeatScript.judge(steps if steps is Array else [], int((cur["args"] as Dictionary).get("period_ms", 0)), at, float(at), to)
		if not result.is_empty():
			var answer: Dictionary = session.report(result, now)
			if bool(answer.get("ok", false)):
				if not _rhythm_report_times.has(key):
					_rhythm_report_times[key] = {}
				(_rhythm_report_times[key] as Dictionary)[session.my_id()] = int(roundf(float(now)))
				_send(answer)
	var entry: Dictionary = {"kind": "sensed", "act": "together " + String(cur["kind"]), "line": 6,
		"addon": "people", "source": "mesh", "feeds": String(cur["kind"]) == ActSessionScript.KIND_RHYTHM and not result.is_empty(),
		"evidence": {"act": String(cur["act"]), "by": String(cur["by"]), "at": at, "end_at": int(to),
			"roster": session.roster_at(at, now), "result": result},
		"completion_id": "together:" + key}
	if String(cur["kind"]) == ActSessionScript.KIND_SHOT and String(_moment.get("key", "")) == key:
		_moment["entry"] = entry
		return
	if String(cur["kind"]) == ActSessionScript.KIND_RHYTHM and not result.is_empty():
		_rhythm_waiting[key] = entry
		_rhythm_sync(key)
		return
	_journal(entry)


## The rhythm feed is committed only after each joined phone's signed report is held.
func _rhythm_sync(key: String) -> void:
	if not _rhythm_waiting.has(key) or session == null:
		return
	var entry: Dictionary = _rhythm_waiting[key]
	var now: Variant = room_now()
	if now == null:
		return
	var results: Dictionary = session.results(now)
	var roster: Array = (entry["evidence"] as Dictionary)["roster"]
	for id: Variant in roster:
		if not results.has(String(id)):
			return
	var times: Dictionary = _rhythm_report_times.get(key, {})
	var detail: String = "on_beat=%s judged=%d" % [str(bool((entry.evidence.result as Dictionary).get("on_beat", false))), int((entry.evidence.result as Dictionary).get("judged", 0))]
	if roster.size() == 2 and times.has(String(roster[0])) and times.has(String(roster[1])):
		detail += " report_skew_ms=%d" % absi(int(times[String(roster[0])]) - int(times[String(roster[1])]))
	Proof.say("rhythm_report", _rhythm_peer(session.current(now)), detail)
	_journal(entry)
	_rhythm_waiting.erase(key)
	_rhythm_report_times.erase(key)


## (ck3) A number of the native answer, -1 when absent or not a number.
static func _n(answer: Dictionary, key: String) -> float:
	var v: Variant = answer.get(key)
	return float(v) if (v is int or v is float) and is_finite(float(v)) else -1.0


## (ck3) A judged rhythm whose other reports never came: one coin_none, then forgotten.
func _rhythm_overdue(now: Variant) -> void:
	if now == null or _rhythm_waiting.is_empty():
		return
	for key: String in _rhythm_waiting.keys():
		var entry: Dictionary = _rhythm_waiting[key]
		if float(now) > float(int((entry["evidence"] as Dictionary).get("end_at", 0))) + float(REPORT_WAIT_MS):
			_coin_line(entry, {"minted": false, "why": "the other phone's report never came"})
			_rhythm_waiting.erase(key)
			_rhythm_report_times.erase(key)


## (ck3) THE COIN, SAID ONCE PER JUDGED RHYTHM on this phone: coin_mint with
## the balance, or coin_none with the reason (actions.gd _mint_feed, the
## brain's feed, the commit's own refusal, the boundary check, a report that
## never came).
func _coin_line(entry: Dictionary, coin: Dictionary) -> void:
	var key: String = String(entry.get("completion_id", ""))
	if _coin_said.has(key):
		return
	_coin_said[key] = true
	var peer: String = ""
	for id: Variant in (entry["evidence"] as Dictionary).get("roster", []):
		if String(id) != session.my_id():
			peer = String(id)
			break
	if bool(coin.get("minted", false)):
		Proof.say("coin_mint", peer, "act=rhythm balance=%d" % int(coin.get("balance", 0)))
	else:
		Proof.say("coin_none", peer, "act=rhythm why=" + String(coin.get("why", "no reason given")))


## (ck3) The rhythm completions whose coin line was said.
var _coin_said: Dictionary = {}


## One journal entry after the boundary check; journey corner 8.
func _journal(entry: Dictionary) -> void:
	var h: Object = host()
	var rhythm: bool = String(entry.get("act", "")) == "together " + ActSessionScript.KIND_RHYTHM and bool(entry.get("feeds", false))
	var bad: String = CleanScript.refusal(entry)
	if bad != "":
		_why = "not clean: " + bad
		if rhythm:
			_coin_line(entry, {"minted": false, "why": "not clean: " + bad})
		return
	var done: Dictionary = h.together_journal(entry) if h != null else {"ok": false, "reason": "no host"}
	if bool(done.get("ok", false)):
		h.together_happened()
	if rhythm:
		var coin: Variant = done.get("coin")
		_coin_line(entry, coin if coin is Dictionary else {"minted": false, "why": String(done.get("reason", "not committed"))})


func _voice_door(line: String) -> bool:
	if _voice == null:
		_voice = IxVoiceAdapterScript.new()
	return bool(_voice.say(line))


func _buzz_door(ms: int) -> bool:
	if _haptic == null:
		_haptic = HexyActs.new()
	return bool(_haptic.perform({"kind": HexyMsg.KIND_ACT, "door": "haptic", "value": ms}))


# -- the chirp: the pair round of a rhythm or a song (lane ck1) --------------------------

## May the act's timing run now? True when the room's two instants agree within
## TIGHT_MS; false while a pair round is still coming (said once as
## `<kind>_wait`); true, best effort, when none is coming (the real bound said
## once in `lines`, and `<kind>_clock` printed once either way).
func _together_timing(cur: Dictionary, key: String) -> bool:
	var kind: String = String(cur.get("kind", ""))
	var st: Dictionary = _clock()
	var err: Variant = st.get("error_bound_ms")
	# A clock that states no bound (a stand-in; RoomClock always states one
	# when ready) is read as before: nothing to honour, nothing to say.
	if not (err is int or err is float):
		return true
	var bound: float = float(err)
	var source: String = String(st.get("source", "radio"))
	if bound <= TIGHT_MS:
		_air_proof(kind + "_clock", _rhythm_peer(cur), key + ":clock", "source=%s err_ms=%.1f" % [source, bound])
		return true
	# (gd6, build 710: song_wait "the chirp clock is coming" forever, never played) an act
	# never waits on the chirp longer than air_wait_max_ms: then it goes best effort
	var t: int = int(Clock.now_ms())
	if not _air_wait_since.has(key):
		_air_wait_since[key] = t
	if _air_waiting() and t - int(_air_wait_since[key]) < air_wait_max_ms:
		_air_proof(kind + "_wait", _rhythm_peer(cur), key + ":wait", "err_ms=%.0f why=the chirp clock is coming" % bound)
		return false
	# (gd6, build 736: "agree within 3599 ms" with a 5-25 ms gap) the bound is the radio's
	# round trip over two (beacons wait up to 2 s each way); the two room clocks are measured
	# apart by gap_ms: that is the line, the bound stays in the proof
	var gap: Variant = st.get("gap_ms")
	var shown: float = float(gap) if (gap is int or gap is float) and is_finite(float(gap)) else bound
	_air_proof(kind + "_clock", _rhythm_peer(cur), key + ":clock", "source=%s err_ms=%.1f gap_ms=%s best_effort" % [source, bound, ("%.1f" % float(gap)) if (gap is int or gap is float) else "-"])
	# (build 746: "agree within 0 ms" on the Fold, "93 ms" on the A22) each phone measures its own
	# side: the number stays in the proof, the line says plainly it is not matched
	_say(key + ":best", "%s · best effort: the two clocks are not matched yet" % kind)
	return true


## Tests of the chirp-first path widen it.
var air_wait_max_ms: int = 1500
var _air_wait_since: Dictionary = {}


func _air_proof(kind: String, peer: String, once: String, detail: String) -> void:
	if _air_proofs.has(once):
		return
	_air_proofs[once] = true
	Proof.say(kind, peer, detail)


func _air_waiting() -> bool:
	return not _air.is_empty() and String(_air.get("state", "")) in ["planned", "listening", "sent"]


func _air_listening() -> bool:
	return not _air.is_empty() and String(_air.get("state", "")) == "listening"


func _local_us() -> int:
	return int(local_us.call()) if local_us.is_valid() else Clock.the().ticks_us()


func _air_door() -> Object:
	if air_door == null:
		if _voice == null:
			_voice = IxVoiceAdapterScript.new()
		air_door = _voice
	if air_door.has_signal("round_done") and not air_door.is_connected("round_done", _on_air_round):
		air_door.connect("round_done", _on_air_round)
	return air_door


## Once per tick and per foreground frame: plan the current act's pair round
## when both joins are held, start it at its instant, watch it to its end.
func _air_tick() -> void:
	if session == null:
		return
	var now: Variant = room_now()
	var local: int = _local_us() / 1000
	var cur: Dictionary = session.current(now)
	if now != null and not cur.is_empty() and String(cur.get("state", "")) == "joined" \
			and (String(cur.get("kind", "")) == ActSessionScript.KIND_RHYTHM
				or (String(cur.get("kind", "")) == ActSessionScript.KIND_SONG and _song_needs_air())):
		var roster: Array = session.roster(now)
		if roster.size() == 2 and roster.has(session.my_id()):
			var peer: String = _rhythm_peer(cur)
			# (gd6, build 780: the chirp ran under the transfer and failed on both phones) a song's
			# round is planned from the instant the joiner held the song (its song_ready "t", the
			# same number on both phones): transfer, then chirp, then cue; none before it
			var facts: Variant = session.joined_at(now)
			if String(cur.get("kind", "")) == ActSessionScript.KIND_SONG:
				facts = _song_held_facts(cur, peer)
			var p: Dictionary = {} if facts == null else AirRoundScript.plan(String(cur["act"]), facts, session.my_id(), peer)
			if not p.is_empty() and String(p["round"]) != String(_air.get("round", "")):
				_air = {"round": p["round"], "plan": p, "peer": peer, "state": "planned", "why": ""}
				# A phone that cannot listen says so now, not at the instant.
				var gate: String = String(_air_door().why_unavailable())
				if gate != "":
					_air_fail(String(AIR_GATES.get(gate, gate)))
	_meet_plan()
	if _air.is_empty():
		return
	match String(_air["state"]):
		"planned":
			if now != null and float(now) >= float(_air.plan.at):
				_air_start(float(now), local)
		"listening":
			if local > int(_air["until_ms"]):
				_air_fail("this phone's microphone gave no answer", true)
		"failed":
			if _air.has("retry") and now != null and float(now) >= float(_air.retry.at):
				_air["plan"] = _air["retry"]
				_air.erase("retry")
				_air["state"] = "planned"
				_air_start(float(now), local)
		"sent":
			var st: Dictionary = mesh.air_status(String(_air.peer)) if mesh.has_method("air_status") else {}
			var reading: Dictionary = st.get("reading", {})
			if bool(st.get("aligned", false)) and String(reading.get("round", "")) == String(_air.plan.round):
				_air["state"] = "done"
				_drift_point(String(_air.peer), float(reading.offset_ms))
				_chirp_fresh[String(_air.peer)] = {"at_ms": _local_ms, "err_ms": float(reading.error_bound_ms)}
				_range_point(String(_air.peer), reading)
				Proof.raw("chirp_sync peer=%s offset_ms=%.2f err_ms=%.2f heard=%d" % [Proof.peer8(String(_air.peer)),
					float(reading.offset_ms), float(reading.error_bound_ms), int(reading.samples)])
				print("hexy proof: h2h clock engine=native peer=%s err_ms=%.2f" % [Proof.peer8(String(_air.peer)), float(reading.error_bound_ms)])
			elif local > int(_air["until_ms"]):
				_air_fail("the other phone's chirp stamps never came back", true)


func _air_start(now: float, local: int) -> void:
	var door: Object = _air_door()
	var gate: String = String(door.why_unavailable())
	if gate != "":
		_air_fail(String(AIR_GATES.get(gate, gate)))
		return
	# (ck4) the plan covers the room clock's bound up to SKEW_MS: a bound (plus
	# this start's lateness) past it is refused with both numbers
	var s: Dictionary = AirRoundScript.start_now(_air.plan, now, _clock().get("error_bound_ms"))
	if not bool(s["ok"]):
		_air_fail(String(s["why"]))
		return
	var before: int = _local_us()
	var native: int = int(door.chirp_now_ns())
	var after: int = _local_us()
	if native <= 0:
		_air_fail("the microphone clock did not answer")
		return
	_air["pin"] = AirRoundScript.pin(before, native, after)
	_air["state"] = "listening"
	_air["until_ms"] = local + int(s["window_ms"]) + AirRoundScript.ANSWER_MS
	if not bool(door.chirp_pair_round(int(s["window_ms"]), int(s["emit_ms"]), bool(_air.plan.up))):
		_air_fail(String(AIR_GATES.get(String(door.why_unavailable()), "the microphone would not open")))


## The native round's one answer: its stamps on this phone's Clock, to the
## room clock; or the plain reason it has none.
func _on_air_round(answer: Dictionary) -> void:
	if _air.is_empty() or String(_air.get("state", "")) != "listening":
		return
	_air["source"] = String(answer.get("source", "")) if answer.get("source") is String else ""
	if String(_air["source"]) != "":
		Proof.say("chirp_road", String(_air.peer), "source=%s effects=%s volume=%s self_snr=%.1f self_peak=%.3f other_snr=%.1f" % [
			String(_air["source"]), String(answer.get("effects", "unknown")),
			"%d/%d" % [int(answer.get("volume", -1)), int(answer.get("volume_max", -1))] if answer.get("volume") is float or answer.get("volume") is int else "unknown",
			float(answer.get("self_snr", 0.0)), float(answer.get("self_peak", 0.0)), float(answer.get("other_snr", 0.0))])
	if answer.has("window_ms"):
		# (ck3) where the own train was asked for and really left, how much the
		# head played, and where each shape's best match sat (ms into the window)
		Proof.say("chirp_play", String(_air.peer), "w=%d ask=%d play=%d emit=%d r1=%d h=%d/%d u=%d %s s=%d o=%d" % [
			int(_n(answer, "window_ms")), int(_n(answer, "ask_ms")), int(_n(answer, "play_ms")), int(_n(answer, "emit_ms")),
			int(_n(answer, "first_read_ms")), int(_n(answer, "head")), int(_n(answer, "frames")), int(_n(answer, "underruns")),
			String(answer.get("track", "none")), int(_n(answer, "self_at_ms")), int(_n(answer, "other_at_ms"))])
	_take_loop_lag(answer)
	var st: Dictionary = AirRoundScript.stamps(answer, int((_air.pin as Dictionary).gap_ns))
	if not bool(st["ok"]):
		_air_fail(String(st["why"]), true)
		return
	_ear_point(String(_air.peer), String(_air.plan.round), st.other_us)
	if not bool(mesh.air_heard(String(_air.peer), String(_air.plan.round), st.self_us, st.other_us, float((_air.pin as Dictionary).read_ms))):
		_air_fail("the other phone is no longer linked")
		return
	_air["state"] = "sent"
	_air["until_ms"] = _local_us() / 1000 + AirRoundScript.PEER_MS


# -- (gd6, build 776: "no synchronization") THE SONG'S CLOCK, PORTED FROM ix64-hexy ---------
## ix64-hexy (scripts/net/chirp_sync.gd rave(), on_event KIND_RAVE; scripts/voice/rave_deck.gd):
## the rave is cued on a clock the two phones MEASURED IN THE AIR (the chirp round), never on
## the radio's; a measurement and the music never overlap (the round first, "the rave can
## wait"); the follower converts the instant, adds the pair's speaker correction
## (Loop_sender - Loop_self, pair_shift_ms), seeks as far in as it is late (seek_seconds) and
## bends its pitch by the measured drift (pitch_scale, ChirpClock.pitch_for_ppm). Here the room
## clock is that clock once a pair round lands (room_clock.gd air_heard), so a song with no
## tight clock runs the round before its cue; the starter waits for it at most SONG_AIR_WAIT_MS,
## then cues best effort. The own loop (commanded -> heard, chirp_sync.gd _cal_window) comes
## from the round's own train and is kept in chirp_cal.cfg (chirp_cal.gd).
##   hexy proof: song_wait err_ms=<f> why=the chirp clock is coming
##   hexy proof: song_clock source=<air|radio> err_ms=<f>
##   hexy proof: speaker_lag ms=<f> from=pair_round
##   hexy proof: song_rate ppm=<f> rate=<f>   |   song_rate none why=<...>
const SONG_AIR_WAIT_MS: int = 30000
var _song_air_since: Dictionary = {}


## A song needs the pair round when the room clock states a bound wider than TIGHT_MS.
func _song_needs_air() -> bool:
	var err: Variant = _clock().get("error_bound_ms")
	return (err is int or err is float) and float(err) > TIGHT_MS


## The starter's cue waits while this act's pair round runs (at most SONG_AIR_WAIT_MS).
func _song_clock_wait(cur: Dictionary, local_ms: int) -> bool:
	var key: String = String(cur.get("act", ""))
	var st: Dictionary = _clock()
	var err: Variant = st.get("error_bound_ms")
	var bound: String = ("%.1f" % float(err)) if (err is int or err is float) else "-"
	if _air_waiting() and String((_air.get("plan", {}) as Dictionary).get("round", "")).begins_with(key.substr(0, 16)):
		if not _song_air_since.has(key):
			_song_air_since[key] = local_ms
		if local_ms - int(_song_air_since[key]) < SONG_AIR_WAIT_MS:
			_air_proof("song_wait", _rhythm_peer(cur), key + ":wait", "err_ms=%s why=the chirp clock is coming" % bound)
			return true
	_air_proof("song_clock", _rhythm_peer(cur), key + ":clock", "source=%s err_ms=%s" % [String(st.get("source", "radio")), bound])
	return false


## The own loop from a pair round's own train: commanded (ask) -> heard (self), in ms of the
## window, as chirp_sync.gd _cal_window's loopback_latency; kept when inside SpeakerLag's range.
func _take_loop_lag(answer: Dictionary) -> void:
	var ask: Variant = answer.get("ask_ms")
	var heard: Variant = answer.get("self_at_ms")
	var own: Variant = answer.get("self_ns")
	if not (ask is float or ask is int) or not (heard is float or heard is int) or float(ask) < 0.0:
		return
	if not (own is Array) or (own as Array).is_empty():
		return
	var lag_ns: int = int(roundf((float(heard) - float(ask)) * 1000000.0))
	if lag_ns <= 0 or not SpeakerLagScript.valid(lag_ns):
		Proof.raw("speaker_lag refused ms=%.1f why=outside 0..500 ms" % (float(lag_ns) / 1000000.0))
		return
	_lag = lag_ns
	_lag_read = true
	var cfg := ConfigFile.new()
	if FileAccess.file_exists(LAG_FILE):
		cfg.load(LAG_FILE)
	cfg.set_value("chirp", "self_lag_ns", lag_ns)
	cfg.save(LAG_FILE)
	Proof.raw("speaker_lag ms=%.1f from=pair_round" % (float(lag_ns) / 1000000.0))


## (chirp_clock.gd track_offset / rate_ppm) one point per landed round with a peer:
## {offset_ms (the peer's clock minus ours), at_ms}; the newest RATE_HISTORY.
const RATE_HISTORY: int = 8
const RATE_MIN_SPAN_S: float = 60.0
const RATE_MAX_PPM: float = 200.0
var _rate_points: Dictionary = {}


func _drift_point(peer: String, offset_ms: float) -> void:
	if not is_finite(offset_ms):
		return
	var h: Array = _rate_points.get(peer, [])
	h.append({"offset_ms": offset_ms, "at_ms": float(Clock.now_ms())})
	while h.size() > RATE_HISTORY:
		h.pop_front()
	_rate_points[peer] = h


## The peer's drift against this phone in ppm (positive: the peer's clock gains), by
## ordinary least squares over the points (chirp_clock.gd rate_ppm); null while there is
## no rate: fewer than two points, a span under RATE_MIN_SPAN_S, or past RATE_MAX_PPM.
func _drift_ppm(peer: String) -> Variant:
	var r: Dictionary = drift_of(_rate_points.get(peer, []))
	return r["ppm"] if bool(r["ok"]) else null


static func drift_of(h: Array) -> Dictionary:
	var n: int = h.size()
	if n < 2:
		return {"ok": false, "ppm": 0.0, "why": "only %d clock reading%s - a slope needs 2" % [n, "" if n == 1 else "s"]}
	var t0: float = float((h[0] as Dictionary)["at_ms"])
	var span_s: float = (float((h[n - 1] as Dictionary)["at_ms"]) - t0) / 1000.0
	if span_s < RATE_MIN_SPAN_S:
		return {"ok": false, "ppm": 0.0, "why": "only %.0f s between readings, %.0f needed" % [span_s, RATE_MIN_SPAN_S]}
	var sx: float = 0.0
	var sy: float = 0.0
	for p: Dictionary in h:
		sx += (float(p["at_ms"]) - t0) / 1000.0
		sy += float(p["offset_ms"])
	var mx: float = sx / n
	var my: float = sy / n
	var sxx: float = 0.0
	var sxy: float = 0.0
	for p: Dictionary in h:
		var dx: float = (float(p["at_ms"]) - t0) / 1000.0 - mx
		sxx += dx * dx
		sxy += dx * (float(p["offset_ms"]) - my)
	if sxx <= 0.0:
		return {"ok": false, "ppm": 0.0, "why": "the readings share one instant"}
	# ms per s is 1000 ppm
	var ppm: float = sxy / sxx * 1000.0
	if absf(ppm) > RATE_MAX_PPM:
		return {"ok": false, "ppm": ppm, "why": "%+.0f ppm is not a crystal" % ppm}
	return {"ok": true, "ppm": ppm, "why": ""}


func _song_rate_proof(by: String, starter: bool, ppm: Variant) -> void:
	if starter:
		Proof.raw("song_rate ppm=0.0 rate=1.000000 why=the starter is the reference")
	elif ppm == null:
		Proof.raw("song_rate none why=%s" % String(drift_of(_rate_points.get(by, [])).get("why", "")))
	else:
		Proof.raw("song_rate ppm=%.1f rate=%.6f" % [float(ppm), 1.0 + float(ppm) * 1e-6])


# -- (gd6, build 782: "didn't work and there's no visual feedback of what is going on") -------
## THE SONG'S STEP, IN PLAIN WORDS, ON BOTH PHONES, from the pick to the end: the card always
## says where the song is. Never a silent countdown, never only "not played".
##   choosing a song | asking hexy-65d8... | hexy-b998 offers a song | hexy-65d8 joined |
##   sending song 40% | getting song 40% | matching clocks... | song in 3 s | playing | paused |
##   <the failure, in plain words>   e.g. "hexy-65d8 did not answer, tap to retry"
## A song act whose start arrives with no other phone joined is ended there (nothing counts
## down alone): "<hexy> did not answer, tap to retry"; the tap starts it again with the same
## file and the same Hexy (retry_song).
var _song_step_fail: String = ""
var _retry_peer: String = ""


static func hexy_name(id: String) -> String:
	return "hexy-%s" % id.left(4) if id != "" else "the other Hexy"


func song_step() -> String:
	if _song_picker != null:
		return "choosing a song"
	if _song_step_fail != "":
		return _song_step_fail
	if session == null:
		return ""
	var now: Variant = room_now()
	var cur: Dictionary = session.current(now)
	if cur.is_empty() or String(cur.get("kind", "")) != Spine.DOOR_SONG or bool(cur.get("cancelled", false)):
		return SONG_READY if pending_song != "" else ""
	var phase: String = session.phase(now)
	if phase == "ended":
		return ""
	var peer: String = _rhythm_peer(cur)
	var name: String = hexy_name(peer)
	var starter: bool = String(cur.get("by", "")) == session.my_id()
	if String(cur.get("state", "")) == "offered":
		return "%s offers a song" % name
	var roster: Array = session.roster(now)
	if starter and roster.size() < 2:
		return "asking %s..." % name
	if _song_failed:
		return "song · " + _stop_why.trim_prefix("fail: ")
	if _song_at == null or deck == null:
		var track: String = String((cur.get("args", {}) as Dictionary).get("track", ""))
		if not starter and not _song_ready.has(session.my_id()):
			var got: float = pool.progress(track)
			return "getting song %d%%" % int(floorf(maxf(0.0, got) * 100.0)) if got >= 0.0 else "joined %s, waiting for the song" % name
		if starter and not _song_all_hold(now):
			return "sending song %d%%" % int(floorf(_song_sent_progress * 100.0))
		if _air_waiting():
			return "matching clocks..."
		if _song_at != null and now != null:
			return "song in %d s" % maxi(0, int(ceilf((float(_song_at) - float(now)) / 1000.0)))
		return "%s joined" % name if starter else "waiting for the start"
	var st: String = song_state()
	if st == "countdown" and now != null:
		return "song in %d s" % maxi(0, int(ceilf((float(_song_at) - float(now)) / 1000.0)))
	return st


## A join may cross a slow link after the act's start instant: it is waited for this long more.
const SONG_ANSWER_GRACE_MS: int = 5000


## The starter's act reached its start (and the grace) with nobody joined: ended, said, retryable.
func _song_no_answer_tick(now: Variant) -> void:
	if session == null or now == null:
		return
	var cur: Dictionary = session.current(now)
	if cur.is_empty() or String(cur.get("kind", "")) != Spine.DOOR_SONG or String(cur.get("by", "")) != session.my_id():
		return
	if bool(cur.get("cancelled", false)) or session.roster(now).size() >= 2 or float(now) < float(cur.get("at", 0)) + SONG_ANSWER_GRACE_MS:
		return
	var peer: String = _rhythm_peer(cur)
	_retry_peer = peer
	_song_step_fail = "%s did not answer, tap to retry" % hexy_name(peer)
	_why = _song_step_fail
	Proof.raw("song_fail why=no answer peer=%s" % peer.left(8))
	_send(session.stop(now))


## The retry tap: the same file, the same Hexy, the normal song flow.
func retry_song() -> Dictionary:
	var peer: String = _retry_peer
	_song_step_fail = ""
	_why = null
	if peer == "" or mesh == null or not bool(mesh.is_linked(peer)):
		peer = _pending_peer()
	if peer == "":
		_hold_song(_picked_name)
		return {"ok": true, "reason": SONG_READY}
	Proof.raw("song_retry peer=%s" % peer.left(8))
	return start(Spine.DOOR_SONG, {"peer": peer})


## (build 782: the Fold logged nothing at all) every song message heard, kept or dropped, and why.
func _song_rx_log(peer: String, m: String, ok: bool, why: String) -> void:
	if m == Spine.RADIO.track_chunk and ok:
		return
	Proof.raw("song_rx kind=%s from=%s %s" % [m, peer.left(8), "ok" if ok else "drop why=" + why])


## A phone this one hears directly (the wallet road proves it): linked, or direct and not yet
## past link_after_ms (build 782: the Fold dropped the A22's offer while its own link waited).
func _peer_here(peer: String) -> bool:
	if mesh == null:
		return false
	if bool(mesh.is_linked(peer)):
		return true
	return mesh.has_method("is_direct") and bool(mesh.is_direct(peer))


# -- (connect refactor, owner 2026-11-09) DISTANCE FROM THE CHIRP ----------------------------
## Each landed pair round (a song's, a rhythm's or the meeting's) gives the distance to that Hexy
## (chirp_clock.gd range_m: two-way time of flight x 343 m/s). Kept per peer with its time:
##   hexy proof: peer_range <id8> m=<x> err_m=<y>
## THE MEETING'S ROUND: when a Hexy first links directly, the smaller id sends {m: meet_chirp, t}
## (its room instant) and both phones plan the same pair round from that one fact (air_round.gd
## plan, LEAD_MS after t): about a second of chirps, once per Hexy per session.
var ranges: Dictionary = {}
## peer -> "measuring" | "failed" | "ok": what the blip's label says (connect refactor, build 114).
var range_state: Dictionary = {}
var _met_chirp: Dictionary = {}
var _meet: Dictionary = {}
## peer -> {tries, next_ms}: a failed meeting round is asked again, MEET_TRIES at most, MEET_GAP_MS apart.
var _meet_retry: Dictionary = {}
var _meet_round_peer: String = ""
const MEET_KIND: String = "meet_chirp"
## (gd6) the starter's rebook of a late shot: {m, at (the instant), book}.
const SHOT_REBOOK_KIND: String = "shot_rebook"
## (2026-12-07, owner: "the other phone always answers before its camera takes the picture")
## THE SHOT'S ASK, before any act: the starter's tap asks (shot_ask {id}); the shot is started
## (the act, its instant ARM_LEAD_MS from that moment) only on the first yes (shot_yes {id});
## all no (shot_no {id}) or no yes within SHOT_WAIT_MS: cancelled, no lone photo. The phone
## asked warms no camera until its yes; its yes joins the act that then comes from that Hexy.
const SHOT_ASK_KIND: String = "shot_ask"
const SHOT_YES_KIND: String = "shot_yes"
const SHOT_NO_KIND: String = "shot_no"
const SHOT_WAIT_MS: int = ActSessionScript.OFFER_MS
## Starter: {id, peers, args, since_ms, no: {peer: true}} while waiting for a yes; {} none.
var _shot_wait: Dictionary = {}
## Asked: {by, id, at_ms} while this phone's answer is open; {} none.
var _shot_asked: Dictionary = {}
## Asked and said yes: {by, id, until_ms}: the shot that comes from `by` is joined.
var _shot_yes: Dictionary = {}


## The tap: the shot asked of its Hexys; {} when there is nobody to ask (the start refuses).
func _shot_wait_start(args: Dictionary) -> Dictionary:
	var me: String = String(session.my_id())
	var peers: Array = []
	var picked: String = String(args.get("peer", ""))
	var who: Variant = (mesh.gathering() as Dictionary).get("who", [])
	if picked != "":
		if who is Array and (who as Array).has(picked):
			peers = [picked]
	elif who is Array:
		for v: Variant in who:
			if String(v) != me:
				peers.append(String(v))
	if peers.is_empty():
		return {}
	if not _shot_wait.is_empty():
		Proof.raw("shot_wait_again id=%s" % String(_shot_wait["id"]))
		return {"ok": true, "reason": ""}
	var id: String = "%08x" % (randi() & 0x7fffffff)
	_shot_wait = {"id": id, "peers": peers, "args": args.duplicate(true), "since_ms": _local_ms, "no": {}}
	var rows: Array = []
	for p: Variant in peers:
		rows.append({"to": String(p), "msg": {"m": SHOT_ASK_KIND, "id": id}})
	_send({"send": rows})
	Proof.raw("shot_wait id=%s peers=%d" % [id, peers.size()])
	_say("shot_wait:" + id, "shot · waiting for %s to say yes" % _peer_name(String(peers[0])))
	return {"ok": true, "reason": ""}


func _peer_name(id: String) -> String:
	var rows: Variant = mesh.peers() if mesh != null and mesh.has_method("peers") else null
	if rows is Array:
		for r: Variant in rows:
			if r is Dictionary and String((r as Dictionary).get("id", "")) == id and String((r as Dictionary).get("name", "")) != "":
				return String((r as Dictionary)["name"])
	return "the other Hexy"


## The ask, a yes or a no, heard.
func _shot_ask_heard(peer: String, m: String, msg: Dictionary) -> void:
	var id: String = String(msg.get("id", ""))
	if id == "":
		return
	if m == SHOT_ASK_KIND:
		_shot_asked = {"by": peer, "id": id, "at_ms": _local_ms}
		Proof.raw("shot_ask_heard id=%s by=%s" % [id, peer.left(8)])
		return
	if m == SHOT_NO_KIND and not _shot_asked.is_empty() and String(_shot_asked["by"]) == peer and String(_shot_asked["id"]) == id:
		# the asker took its ask back (its stop, the lapse): the yes / no goes
		_shot_asked = {}
		Proof.raw("shot_ask_withdrawn id=%s by=%s" % [id, peer.left(8)])
		return
	if _shot_wait.is_empty() or String(_shot_wait["id"]) != id or not (_shot_wait["peers"] as Array).has(peer):
		return
	if m == SHOT_NO_KIND:
		(_shot_wait["no"] as Dictionary)[peer] = true
		Proof.raw("shot_no_heard id=%s by=%s" % [id, peer.left(8)])
		if (_shot_wait["no"] as Dictionary).size() >= (_shot_wait["peers"] as Array).size():
			_shot_wait_end("shot_declined_all", "shot · %s said no" % _peer_name(peer))
		return
	# the first yes: the shot starts now, its instant the usual lead from this moment
	var args: Dictionary = (_shot_wait["args"] as Dictionary).duplicate(true)
	args["asked"] = true
	if String(args.get("peer", "")) == "":
		args["peer"] = peer
	Proof.raw("shot_yes_heard id=%s by=%s waited_ms=%d" % [id, peer.left(8), _local_ms - int(_shot_wait["since_ms"])])
	_shot_wait = {}
	start(ActSessionScript.KIND_SHOT, args)


## Waiting past SHOT_WAIT_MS: the ask lapses; an ask heard and never answered lapses too.
func _shot_wait_tick() -> void:
	if not _shot_wait.is_empty() and _local_ms - int(_shot_wait["since_ms"]) > SHOT_WAIT_MS:
		_shot_wait_end("shot_wait_lapsed", "shot · nobody said yes")
	if not _shot_asked.is_empty() and _local_ms - int(_shot_asked["at_ms"]) > SHOT_WAIT_MS:
		Proof.raw("shot_ask_lapsed id=%s" % String(_shot_asked["id"]))
		_shot_asked = {}
	if not _shot_yes.is_empty() and _local_ms > int(_shot_yes["until_ms"]):
		_shot_yes = {}


func _shot_wait_end(proof: String, line: String) -> void:
	var id: String = String(_shot_wait.get("id", ""))
	var rows: Array = []
	for p: Variant in _shot_wait.get("peers", []):
		if not (_shot_wait.get("no", {}) as Dictionary).has(p):
			rows.append({"to": String(p), "msg": {"m": SHOT_NO_KIND, "id": id}})
	_shot_wait = {}
	_send({"send": rows})
	Proof.raw("%s id=%s" % [proof, id])
	_say("%s:%s" % [proof, id], line)


## This phone's answer to the shot asked of it: yes / no to the Hexy that asked.
func _shot_answer(yes: bool) -> Dictionary:
	var by: String = String(_shot_asked["by"])
	var id: String = String(_shot_asked["id"])
	_shot_asked = {}
	_send({"send": [{"to": by, "msg": {"m": SHOT_YES_KIND if yes else SHOT_NO_KIND, "id": id}}]})
	Proof.raw("%s id=%s to=%s" % ["shot_yes_sent" if yes else "shot_decline_sent", id, by.left(8)])
	if yes:
		_shot_yes = {"by": by, "id": id, "until_ms": _local_ms + SHOT_WAIT_MS}
	return {"ok": true, "reason": ""}


## The shot from the Hexy this phone said yes to: joined as it is heard (the camera warms then).
func _shot_yes_join(peer: String, msg: Dictionary, answer: Dictionary) -> void:
	if _shot_yes.is_empty() or String(_shot_yes["by"]) != peer or String(msg.get("m", "")) != Spine.RADIO.act_start \
			or String(msg.get("kind", "")) != Spine.DOOR_SHOT or not bool(answer.get("ok", false)):
		return
	_shot_yes = {}
	var j: Dictionary = session.join_ally(peer, room_now(), own_shot())
	_send(j)
	Proof.raw("shot_yes_join by=%s joined=%s why=%s" % [peer.left(8), str(bool(j.get("joined", false))).to_lower(), String(j.get("reason", "")) if String(j.get("reason", "")) != "" else "-"])
const REBOOK_STEP_MS: int = 1000
const BIND_MARGIN_MS: int = 300
const MEET_AGAIN: String = "meet_again"
const MEET_TRIES: int = 3
const MEET_GAP_MS: int = 5000
## A link this old before its meeting round: an act started at once keeps the air.
const MEET_DELAY_MS: int = 4000
var _meet_seen: Dictionary = {}


## (gd6 connect, owner 2026-11-17) THE EAR OF THE MEETING CHIRP: where the other Hexy's chirp
## reached this phone's microphone in the meeting's round (its first stamp, on this phone's
## clock), kept as one ear of the ear array (scripts/logic/mesh/ear_array.gd) for that peer:
## {self, ears {id: Vector2 metres}, arrivals {id: s}, sigmas {id: s}}. Only this phone's own ear
## has a known place (the origin); an ear placed elsewhere adds its arrival and place here, and
## goal_bearing.gd turns two or more into a bearing. One ear alone is refused: no direction.
var ears: Dictionary = {}


func _ear_point(peer: String, round_id: String, other_us: Variant) -> void:
	if not round_id.begins_with("meet") or not (other_us is Array) or (other_us as Array).is_empty() or session == null:
		return
	var me: String = String(session.my_id())
	ears[peer] = {"self": me, "ears": {me: Vector2.ZERO}, "arrivals": {me: float((other_us as Array)[0]) / 1000000.0},
		"sigmas": {me: 0.0}}
	Proof.raw("ear_point peer=%s ears=1" % peer.left(8))


func _range_point(peer: String, reading: Dictionary) -> void:
	var m: Variant = reading.get("range_m")
	var e: Variant = reading.get("range_err_m")
	if not (m is float or m is int) or not is_finite(float(m)):
		return
	ranges[peer] = {"m": float(m), "err_m": float(e) if (e is float or e is int) else null, "at_ms": int(Clock.now_ms())}
	range_state[peer] = "ok"
	_meet_retry.erase(peer)
	if _meet_round_peer == peer:
		_meet_round_peer = ""
	Proof.raw("peer_range %s m=%.2f err_m=%s" % [peer.left(8), float(m), ("%.2f" % float(e)) if (e is float or e is int) else "-"])


## (build 114: no meet_chirp on either phone) the meeting is asked from the tick for every Hexy
## heard directly, not only on the mesh's linked signal (it fired before the session existed).
## A test of the acts' own rounds may turn the meeting's round off.
var meet_enabled: bool = true
## (b190) a linked Hexy's chirp range is measured again this often.
const RANGE_REMEASURE_MS: int = 30000
var _remeasure_ms: Dictionary = {}


func _meet_poll(now_ms: int) -> void:
	if session == null or mesh == null or not meet_enabled:
		return
	# an act together (its own round) comes first: the meeting waits while one is current
	var busy: bool = not session.current(room_now()).is_empty()
	var who: Variant = (mesh.gathering() as Dictionary).get("who", []) if mesh.has_method("gathering") else []
	if who is Array:
		for id: Variant in who:
			var peer: String = String(id)
			if peer == session.my_id() or _met_chirp.has(peer) or not _direct(peer):
				continue
			if not _meet_seen.has(peer):
				_meet_seen[peer] = now_ms
			if not busy and now_ms - int(_meet_seen[peer]) >= MEET_DELAY_MS:
				_meet_linked(peer)
	if busy:
		return
	if not _meet_ask.is_empty() and meet_can_send(_air_waiting(), false) and _meet.is_empty():
		var ask_peer: String = String(_meet_ask.keys()[0])
		var ask_why: String = String(_meet_ask[ask_peer])
		_meet_ask.erase(ask_peer)
		if _direct(ask_peer):
			_meet_send(ask_peer, ask_why + ", own round done")
	# (b190, owner: the range was measured once a session) while linked, the smaller id asks a
	# new round once its reading is RANGE_REMEASURE_MS old
	if who is Array and not _air_waiting() and _meet.is_empty():
		for id: Variant in who:
			var peer: String = String(id)
			if peer == session.my_id() or not _direct(peer) or String(session.my_id()) > peer:
				continue
			var rg: Variant = ranges.get(peer)
			if rg is Dictionary and int(Clock.now_ms()) - int((rg as Dictionary).get("at_ms", 0)) >= RANGE_REMEASURE_MS 					and now_ms - int(_remeasure_ms.get(peer, -RANGE_REMEASURE_MS)) >= RANGE_REMEASURE_MS:
				_remeasure_ms[peer] = now_ms
				_meet_send(peer, "remeasure")
				break
	_unmeasured_poll(who, busy, now_ms)
	for peer: String in _meet_retry.keys():
		var r: Dictionary = _meet_retry[peer]
		if now_ms >= int(r["next_ms"]) and not _air_waiting() and _meet.is_empty():
			r["next_ms"] = now_ms + MEET_GAP_MS * 100
			if String(session.my_id()) < peer:
				_meet_send(peer, "retry %d" % int(r["tries"]))
			else:
				_send({"send": [{"to": peer, "msg": {"m": MEET_AGAIN}}]})
				Proof.raw("meet_chirp again peer=%s try=%d" % [peer.left(8), int(r["tries"])])


## (build 71f9eda, Fold: "distance unknown" all session with a Hexy linked directly) a meeting
## whose MEET_TRIES failed was given up for the session: the remeasure above needs a range first.
## A Hexy linked directly with no range is asked again every RANGE_REMEASURE_MS after the last
## try (the smaller id sends the instant, the other asks for one), and why it waits is said:
##   hexy proof: range_wait peer=<id8> why=<busy|no room clock|asked> state=<range_state>
var _range_wait_said: Dictionary = {}


func _unmeasured_poll(who: Variant, busy: bool, now_ms: int) -> void:
	if not (who is Array):
		return
	for id: Variant in who:
		var peer: String = String(id)
		if peer == session.my_id() or not _direct(peer) or ranges.has(peer) or not _met_chirp.has(peer):
			continue
		if not _remeasure_ms.has(peer):
			_remeasure_ms[peer] = now_ms
		var why: String = ""
		if busy:
			why = "busy"
		elif room_now() == null:
			why = "no room clock"
		elif _air_waiting() or not _meet.is_empty() or _meet_round_peer == peer:
			why = "air"
		elif _meet_retry.has(peer):
			why = "tries"
		elif now_ms - int(_remeasure_ms[peer]) >= RANGE_REMEASURE_MS:
			why = "asked"
			_remeasure_ms[peer] = now_ms
			if String(session.my_id()) < peer:
				_meet_send(peer, "unmeasured")
			else:
				range_state[peer] = "measuring"
				_send({"send": [{"to": peer, "msg": {"m": MEET_AGAIN}}]})
				Proof.raw("meet_chirp again peer=%s why=unmeasured" % peer.left(8))
		# air / tries have their own lines (meet_chirp, chirp_sync): said here only what else holds it
		if why in ["busy", "no room clock", "asked"] and String(_range_wait_said.get(peer, "")) != why:
			_range_wait_said[peer] = why
			Proof.raw("range_wait peer=%s why=%s state=%s" % [peer.left(8), why, String(range_state.get(peer, "none"))])


func _direct(peer: String) -> bool:
	if bool(mesh.is_linked(peer)):
		return true
	return mesh.has_method("is_direct") and bool(mesh.is_direct(peer))


## A Hexy linked directly for the first time this session: the smaller id asks for the round.
func _meet_linked(peer: String) -> void:
	if session == null or _met_chirp.has(peer):
		return
	_met_chirp[peer] = true
	if String(session.my_id()) > peer:
		Proof.raw("meet_chirp skip peer=%s why=the smaller id asks" % peer.left(8))
		range_state[peer] = "measuring"
		return
	_meet_send(peer, "linked")


## (b197, b196 duo: the two phones never recorded the same round) the smaller id sent a
## fresh instant while its own round (or that round's retries) still ran: the other phone
## planned it at once, this one could not, its plan went stale, it sent another instant the
## other phone was now too busy to take, and so on: each phone listened alone, hearing its
## own train at snr 26-42 and nothing else (2.5). The one round both planned landed (snr 6.2
## and 14, heard=4). So the instant goes out only when this phone can plan it at once.
static func meet_can_send(air_waiting: bool, act_busy: bool) -> bool:
	return not air_waiting and not act_busy


var _meet_ask: Dictionary = {}


func _meet_request(peer: String, why: String) -> void:
	if meet_can_send(_air_waiting(), not session.current(room_now()).is_empty()):
		_meet_ask.erase(peer)
		_meet_send(peer, why)
	else:
		_meet_ask[peer] = why
		Proof.raw("meet_chirp wait peer=%s why=%s (own round still running)" % [peer.left(8), why])


func _meet_send(peer: String, why: String) -> void:
	var now: Variant = room_now()
	if now == null:
		Proof.raw("meet_chirp skip peer=%s why=no room clock" % peer.left(8))
		_met_chirp.erase(peer)
		return
	var t: int = int(roundf(float(now)))
	_meet = {"peer": peer, "t": t}
	range_state[peer] = "measuring"
	_send({"send": [{"to": peer, "msg": {"m": MEET_KIND, "t": t}}]})
	Proof.raw("meet_chirp send peer=%s t=%d why=%s" % [peer.left(8), t, why])


func _meet_heard(peer: String, msg: Dictionary) -> void:
	if String(msg.get("m", "")) == MEET_AGAIN:
		Proof.raw("meet_chirp recv again peer=%s" % peer.left(8))
		if String(session.my_id()) < peer:
			_meet_request(peer, "asked again")
		return
	if not _whole_wire(msg.get("t")):
		Proof.raw("meet_chirp skip peer=%s why=no instant" % peer.left(8))
		return
	# (b194) the request's travel time on the room clock: its send instant against now
	var rn: Variant = room_now()
	Proof.raw("meet_chirp recv peer=%s t=%d travel_ms=%s" % [peer.left(8), int(msg["t"]), str(int(float(rn) - float(msg["t"]))) if rn != null else "?"])
	_met_chirp[peer] = true
	range_state[peer] = "measuring"
	_meet = {"peer": peer, "t": int(msg["t"])}


## (b192) True when a meeting's start (its instant + LEAD_MS) is already past now (room ms),
## less the slack a start may still take.
static func meet_stale(room_now_ms: float, t: int) -> bool:
	return room_now_ms >= 0.0 and room_now_ms > float(t + AirRoundScript.LEAD_MS + AirRoundScript.LATE_MS)


## The meeting's round, when no act's round is planned or running.
func _meet_plan() -> void:
	if _meet.is_empty() or session == null:
		return
	if _air_waiting() or not session.current(room_now()).is_empty():
		return
	var peer: String = String(_meet["peer"])
	var t: int = int(_meet["t"])
	var me: String = session.my_id()
	# (b192, b191 A22: "late 46152 ms", growing to 112 s) a meeting waited behind another round
	# and was planned from its old instant, its start long past: it is planned again from the
	# room time now (the smaller id sends a fresh instant, the other asks for one) instead of failing
	var rn: Variant = room_now()
	if meet_stale(float(rn) if rn != null else -1.0, t):
		_meet = {}
		if me < peer:
			_meet_request(peer, "replan (start past)")
		else:
			_send({"send": [{"to": peer, "msg": {"m": MEET_AGAIN}}]})
			Proof.raw("meet_chirp again peer=%s why=start past" % peer.left(8))
		return
	var pair: String = me + peer if me < peer else peer + me
	var p: Dictionary = AirRoundScript.plan("meet" + pair.left(11), {me: t, peer: t}, me, peer)
	_meet = {}
	if p.is_empty() or String(p["round"]) == String(_air.get("round", "")):
		Proof.raw("meet_chirp skip peer=%s why=no plan" % peer.left(8))
		return
	_air = {"round": p["round"], "plan": p, "peer": peer, "state": "planned", "why": ""}
	_meet_round_peer = peer
	Proof.raw("meet_chirp plan peer=%s round=%s at=%d emit_ms=%d" % [peer.left(8), String(p["round"]), int(p["at"]), int(p["emit_ms"])])
	var gate: String = String(_air_door().why_unavailable())
	if gate != "":
		_air_fail(String(AIR_GATES.get(gate, gate)))


## A meeting round that failed: the blip says so; asked again MEET_TRIES times, MEET_GAP_MS apart.
func _meet_failed() -> void:
	var peer: String = _meet_round_peer
	if peer == "" or not String(_air.get("round", "")).begins_with("meet"):
		return
	_meet_round_peer = ""
	range_state[peer] = "failed"
	var r: Dictionary = _meet_retry.get(peer, {"tries": 0, "next_ms": 0})
	r["tries"] = int(r["tries"]) + 1
	if int(r["tries"]) > MEET_TRIES:
		_meet_retry.erase(peer)
		_remeasure_ms[peer] = _local_ms  # asked again RANGE_REMEASURE_MS on (_unmeasured_poll)
		Proof.raw("meet_chirp skip peer=%s why=%d tries failed" % [peer.left(8), MEET_TRIES])
		return
	r["next_ms"] = _local_ms + MEET_GAP_MS
	_meet_retry[peer] = r


## The blip label's tap on "too noisy, retry": the meeting again at once.
func retry_range(peer: String) -> void:
	_meet_retry[peer] = {"tries": 0, "next_ms": 0}
	range_state[peer] = "measuring"


## (b176) RETRY, KEEPING ONLY CLEAN PEAKS. A round whose correlation was refused (or whose
## stamps never came back) is planned again on both phones at the same instant: the first
## plan's instant plus k RETRY_STEP_MS, past the slower phone's own failure; the round's id
## carries the try so the stamps of two tries never mix. At most AIR_RETRIES more tries;
## the radio room clock stays the main sync meanwhile.
const AIR_RETRIES: int = 2
const RETRY_STEP_MS: int = AirRoundScript.WINDOW_MS + AirRoundScript.ANSWER_MS + AirRoundScript.PEER_MS + 2000


static func retry_plan(p: Dictionary, k: int) -> Dictionary:
	var q: Dictionary = p.duplicate(true)
	q["at"] = float(p["at"]) + float(k * RETRY_STEP_MS)
	q["round"] = String(p["round"]) + "#%d" % k
	return q


const RANGE_VOLUME_LINE: String = "Turn the volume up to half so I can measure how far your friend is."
var _range_volume_said: bool = false


func _air_fail(why: String, retry: bool = false) -> void:
	_air["state"] = "failed"
	_air["why"] = why
	var road: String = String(_air.get("source", "")) if not _air.is_empty() else ""
	Proof.raw("chirp_sync failed " + ("source=%s " % road if road != "" else "") + "why=" + why)
	if why.contains("media volume") and (_pending_start.has("air_until") or _shot_instant != null):
		# (gd6, batch122: A22 "the media volume is 0 of 15") the owner's volume is not
		# touched: the shot cell says so in plain words and the shot goes best effort
		_say("shot:volume", SHOT_VOLUME_LINE)
		Proof.raw("shot_volume_line")
	# (b193, b192 phones: every range round failed on "the media volume is 2 of 15") said once a session
	if why.contains("media volume") and not _range_volume_said:
		_range_volume_said = true
		_say("range:volume", RANGE_VOLUME_LINE)
		Proof.raw("range_volume_line")
	_meet_failed()
	# (b176) a refused correlation (or lost stamps) is tried again, both phones on one schedule
	var tries: int = int(_air.get("tries", 0))
	if retry and _air.has("plan") and tries < AIR_RETRIES and not String(_air.get("round", "")).begins_with("meet"):
		var base: Dictionary = _air.get("plan0", _air.plan)
		_air["plan0"] = base
		_air["retry"] = retry_plan(base, tries + 1)
		_air["tries"] = tries + 1
		Proof.raw("chirp_sync retry %d at=%.0f" % [tries + 1, float(_air.retry.at)])


# -- the song: hearing, the offer, the play, the result (lane ws2) -----------------------

## Said lines: one per id, kept (the last MAX_LINES) in the key `together`.
func _say(id: String, text: String) -> void:
	for l: Variant in _lines:
		if String((l as Dictionary)["id"]) == id:
			return
	_lines.append({"id": id, "text": text})
	while _lines.size() > MAX_LINES:
		_lines.pop_front()


## This phone's speaker lag in ns, read once; null when it holds none.
func _own_lag() -> Variant:
	if not _lag_read:
		_lag_read = true
		var v: Variant = lag_ns.call() if lag_ns.is_valid() else null
		_lag = v if SpeakerLagScript.valid(v) else null
	return _lag


## The stored measurement: chirp_cal.gd's file, section "chirp", key
## self_lag_ns; a missing file, one that does not parse, a zero (the source's
## "none") or a lag no handset has is absent.
func _lag_door() -> Variant:
	var cfg := ConfigFile.new()
	if not FileAccess.file_exists(LAG_FILE) or cfg.load(LAG_FILE) != OK:
		return null
	var v: int = int(cfg.get_value("chirp", "self_lag_ns", 0))
	return v if v > 0 and SpeakerLagScript.valid(v) else null


## A song's message from a linked phone: only while this phone is joined to a
## song act and the sender is joined to it, after the same allowance check the
## send road makes; an offer only from the starter and only for the act's track.
func _song_heard(peer: String, msg: Dictionary, m: String) -> void:
	var now: Variant = room_now()
	var cur: Dictionary = session.current(now)
	if cur.is_empty() or String(cur["kind"]) != ActSessionScript.KIND_SONG or String(cur["state"]) != "joined":
		return
	var roster: Array = session.roster(now)
	if not roster.has(peer) or not roster.has(session.my_id()):
		return
	if CleanScript.refusal(msg, String(session.my_id()), _allowance()) != "":
		return
	_song_prepare(cur, _local_ms)
	var track: String = String((cur["args"] as Dictionary).get("track", ""))
	match m:
		Spine.RADIO.song_cue:
			var lag: Variant = msg.get("lag_ns")
			if peer == String(cur["by"]) and msg.get("track") == track and _whole_wire(msg.get("instant_ms")):
				var at: int = int(msg["instant_ms"])
				if _song_at == null:
					_cue_len = msg.get("length_ms") if _whole_wire(msg.get("length_ms")) or msg.get("length_ms") is float else null
					_starter_lag = lag if SpeakerLagScript.valid(lag) else null
					_song_at = at
					_song_proof("song_start", peer, String(cur["act"]), "at=%d members=%d" % [at, roster.size()])
		Spine.RADIO.song_ready:
			if msg.get("track") == track and msg.get("act") == cur["act"] and msg.get("decoded") == true:
				_song_ready[peer] = true
				if _whole_wire(msg.get("t")):
					_song_held_t[peer] = int(msg["t"])
		Spine.RADIO.song_fail:
			if msg.get("track") == track and msg.get("act") == cur["act"]:
				_song_fail(String(msg.get("reason", "transfer failed")), false)
		Spine.RADIO.song_flip:
			if deck != null and now != null:
				var flip: Dictionary = deck.on_event(peer, msg, float(now), roster)
				if bool(flip.get("ok", false)) and String(flip.get("action", "")) == "armed flip":
					_song_proof("song_resume" if bool(msg.get("playing", false)) else "song_pause", peer,
						String(cur.get("act", "")) + ":" + str(msg.get("generation", 0)) + ":heard", "heard")
		Spine.RADIO.track_offer, Spine.RADIO.track_want, Spine.RADIO.track_chunk:
			var body: Variant = msg.get(m)
			if m == Spine.RADIO.track_offer and (peer != String(cur["by"]) or not (body is Dictionary) or (body as Dictionary).get("hash") != track):
				return
			if _song_fallback:
				return
			if m == Spine.RADIO.track_offer:
				_song_since = _local_ms
				_song_offer_tick = int(Clock.the().ticks_ms())
			var out: Dictionary = pool.on_event(peer, msg, roster, _local_ms)
			_track_rx_proof(peer, m, body, track)
			if m == Spine.RADIO.track_offer and String(out.get("reason", "")) == "already held or receiving" and pool.ready(track):
				_hold_baked(track)
				var cached: Variant = _held.get(track)
				if not (cached is Dictionary) or TrackPoolScript.hash_bytes(cached["bytes"]) != track or not _player().load_track(String(cached["name"]), cached["bytes"]):
					_song_fail("cached song failed validation")
					return
				_song_ready[session.my_id()] = true
				_send({"send": [{"to": peer, "msg": _ready_msg(cur["act"], track)}]})
			_pool_out(out, m)


## (gd6, build 774: the Fold logged no file line at all) the joiner's receipt of the track, said
## plainly: the offer ("song_track_rx offer bytes=<size>"), then each tenth of the pieces and the
## last ("song_track_rx bytes=<received>/<size> pieces=<n>/<count>").
var _rx_said: Dictionary = {}


func _track_rx_proof(peer: String, m: String, body: Variant, track: String) -> void:
	if m == Spine.RADIO.track_offer and body is Dictionary:
		_rx_said[track] = {"size": int((body as Dictionary).get("size", 0)), "tenth": -1, "since": int(Clock.the().ticks_ms())}
		Proof.raw("song_track_rx offer bytes=%d from=%s" % [int((body as Dictionary).get("size", 0)), peer.left(8)])
		return
	if m != Spine.RADIO.track_chunk or not _rx_said.has(track):
		return
	var st: Dictionary = pool.status(track)
	var size: int = int((_rx_said[track] as Dictionary)["size"])
	var count: int = int(st.get("total", 0))
	var got: int = int(st.get("received", 0))
	if bool(st.get("ready", false)):
		count = TrackPoolScript.chunk_count_for(size, int(pool.chunk_bytes))
		got = count
	var tenth: int = (got * 10) / maxi(1, count) if count > 0 else 10
	if tenth == int((_rx_said[track] as Dictionary)["tenth"]):
		return
	(_rx_said[track] as Dictionary)["tenth"] = tenth
	var bytes: int = size if tenth >= 10 else mini(size, got * int(pool.chunk_bytes))
	var secs: float = maxf(0.001, float(int(Clock.the().ticks_ms()) - int((_rx_said[track] as Dictionary)["since"])) / 1000.0)
	Proof.raw("song_track_rx bytes=%d/%d pieces=%d/%d s=%.1f kbps=%.1f" % [bytes, size, got, count, secs, float(bytes) / 1024.0 / secs])


## What the pool answered: its rows sent, a finished track held, a bad piece said.
func _pool_out(out: Dictionary, m: String) -> void:
	_send(out)
	var done: Variant = out.get("completed")
	if done is Dictionary:
		var d: Dictionary = done
		var len: Variant = _player().length_ms(String(d["name"]), d["bytes"])
		if len == null:
			_song_fail("cannot play " + String(d["name"]))
			return
		if not _player().load_track(String(d["name"]), d["bytes"]):
			_song_fail("cannot decode " + String(d["name"]))
			return
		_song_transfer_ms = maxi(0, int(Clock.the().ticks_ms()) - _song_offer_tick)
		_held.clear()
		pool.evict_except(String(d["hash"]))
		_held[String(d["hash"])] = {"name": String(d["name"]), "bytes": d["bytes"], "length_ms": len}
		var current: Dictionary = session.current(room_now())
		_song_proof("song_track", String(current.get("by", "")), String(current.get("act", "")) + ":" + String(d["hash"]) + ":done",
			"bytes=%d ms=%d done" % [(d["bytes"] as PackedByteArray).size(), _song_transfer_ms])
		_song_ready[session.my_id()] = true
		_send({"send": [{"to": String(current["by"]), "msg": _ready_msg(current["act"], d["hash"])}]})
		_say(_song_key + ":got:" + String(d["hash"]), "song · got " + String(d["name"]))
	elif m == Spine.RADIO.track_chunk and not bool(out.get("ok", false)):
		# (gd6, build 716: "song · piece not requested" in the chat) a stray piece is the
		# pool's business, logged only; a bad file (sha256) is the one real failure
		var why: String = String(out.get("reason", "transfer failed"))
		Proof.raw("song_piece_refused why=%s" % why)
		if why.begins_with("sha256"):
			_song_fail(why)


## Once per ring tick: the pool's retries, the offer, the deck and the player.
func _song_tick(local_ms: int, now: Variant, cur: Dictionary, t: Dictionary) -> void:
	var moved: Dictionary = pool.tick(local_ms, session.roster(now))
	_send(moved)
	for f: Variant in moved.get("failed", []):
		var fd: Dictionary = f
		if not _song_fallback and session != null:
			var fcur: Dictionary = session.current(now)
			if not fcur.is_empty() and String(fcur.get("by", "")) != session.my_id():
				_song_prepare(fcur, local_ms)
				_say(_song_key + ":tune", "song · could not get the song (%s): Hexy's tune instead" % String(fd["reason"]))
				_song_use_tune(fcur, String((fcur["args"] as Dictionary).get("track", "")), "transfer: " + String(fd["reason"]))
			else:
				_song_fail(String(fd["reason"]))
	var phase: String = String(t["phase"])
	var mine: bool = not cur.is_empty() and now != null and (phase == "counting" or phase == "running")
	mine = mine and String(cur["kind"]) == ActSessionScript.KIND_SONG and String(cur["state"]) == "joined"
	if not mine:
		# (b200, b199 A22: "song_start members=1 via=solo" then "song_stop why=act_over" 0.4 s
		# later) a solo song is no act: the deck's "no act running" stop is not for it
		if solo_song_on(int(Clock.now_ms())):
			return
		# (build 742) why the song stopped: a stop tapped, the other phone gone, or the act over
		if not cur.is_empty() and String(cur.get("kind", "")) == ActSessionScript.KIND_SONG and now != null \
				and int(cur.get("end_at", 0)) < int(cur.get("at", 0)) + int(cur.get("len_ms", SONG_MAX_MS)) and phase == "ended":
			_song_stop("stopped")
		else:
			_song_stop()
		return
	# (build 742) the other phone left: the song ends on both (the starter's stop)
	if phase == "running" and not _song_peer_here(cur):
		if _peer_gone_ms < 0:
			_peer_gone_ms = local_ms
	else:
		_peer_gone_ms = -1
	if phase == "running" and _peer_gone_ms >= 0 and local_ms - _peer_gone_ms >= PEER_GONE_MS:
		if String(cur.get("by", "")) == session.my_id():
			_send(session.stop(now))
		_song_stop("peer_left")
		return
	_song_prepare(cur, local_ms)
	if _song_failed:
		_stop_why = "failed"
		_song_hush()
		return
	if local_ms - _song_since > SONG_WAIT_MS and _song_at == null and not _song_fallback:
		if String(cur["by"]) != session.my_id():
			_say(_song_key + ":tune", "song · the song did not arrive in time: Hexy's tune instead")
			_song_use_tune(cur, String((cur["args"] as Dictionary).get("track", "")), "transfer timed out")
		else:
			_song_fail("transfer timed out")
			return
	var track: String = String((cur["args"] as Dictionary).get("track", ""))
	_hold_baked(track)
	var held: Variant = _held.get(track)
	var starter_me: bool = String(cur["by"]) == String(session.my_id())
	if not (held is Dictionary) and not starter_me and local_ms - _song_since > fallback_ms and pool.progress(track) < 0.0 and not pool.ready(track):
		_song_use_tune(cur, track, "wait_ms=%d" % (local_ms - _song_since))
		held = _held.get(track)
	if not (held is Dictionary):
		return
	if starter_me:
		if not _song_ready.has(session.my_id()):
			if not _player().load_track(String(held["name"]), held["bytes"]):
				_song_fail("cannot decode selected song")
				return
			_song_ready[session.my_id()] = true
		# (gd6, build 710; the earlier app's rave, ix64-hexy chirp_sync.gd rave(): ONE pushed
		# instant, every phone plays what it holds at it) the starter cues at once, no ready
		# handshake; the file is offered (small files only) and a guest without it at the cue
		# plays Hexy's tune; a phone that joins later gets the same cue
		# (gd6, build 716) the starter plays at once; a guest joins at the song's position
		# as soon as it holds the file (deck.join_song)
		# (gd6, build 778: "A22 is playing alone": the cue passed while the Fold was at 33/107)
		# the cue waits until every joined phone holds the song (its song_ready: the file
		# decoded, or Hexy's tune when its transfer truly failed); both stay silent until then
		if _song_at == null and session.roster(now).size() >= 2 and _song_all_hold(now) and not _song_clock_wait(cur, local_ms):
			_song_at = int(float(now)) + song_lead_ms
			_song_proof("song_start", _rhythm_peer(cur), String(cur["act"]), "at=%d members=%d" % [int(_song_at), session.roster(now).size()])
		_song_offer(session.roster(now), cur, held, local_ms)
		if _song_at != null:
			var rows: Array = []
			for peer: Variant in session.roster(now):
				if String(peer) != session.my_id() and not _cued.has(String(peer)):
					_cued.append(String(peer))
					rows.append({"to": String(peer), "msg": {"m": Spine.RADIO.song_cue, "track": track,
						"length_ms": held["length_ms"], "instant_ms": _song_at, "lag_ns": _own_lag()}})
			if not rows.is_empty():
				_send({"send": rows})
	if _song_at == null:
		return
	if not _armed:
		_song_arm(cur, track, held, float(now))
	if deck == null:
		return
	_song_play_sample()
	deck.tick(float(now))
	var st: Dictionary = deck.state(float(now))
	if String(st["mode"]) == "stopped":
		_stop_why = "track_end"
		_song_hush(minf(float(now), deck.end_at()))
		_end(now, cur)
		if String(cur["by"]) == session.my_id() and not _song_end_stop_sent:
			_song_end_stop_sent = true
			_send(session.stop(now))
	if String(st["mode"]) == "playing":
		var pl: Object = _player()
		if not pl.playing():
			if _span.has("from"):
				# (gd6, build 714) another sound stopped the player mid-song: said, and it plays on
				Proof.raw("song_stop why=interrupted pos_ms=%d (resumed)" % int(float(st["position_ms"])))
			pl.set_pitch(float(st["rate"]))
			var from_ms: float = float(st["position_ms"])
			if _song_fallback:
				# Hexy's tune repeats under the room's song: the same instant, its own sound
				from_ms = fmod(from_ms, maxf(1.0, float((held as Dictionary)["length_ms"])))
			var played: bool = pl.play_from(from_ms)
			# (gd6, build 704: "no song") what played, said plainly: "song_play_file name=<..> ok=<bool>"
			# (gd6, build 774: "ok=false" was the only line, the player's first frame being added
			# to the tree) said again once it plays: ok=false (waiting a frame), then ok=true
			if _song_said_play != _song_key + ":" + str(deck.generation()) + ":" + str(played):
				_song_said_play = _song_key + ":" + str(deck.generation()) + ":" + str(played)
				var said: String = String((held as Dictionary).get("name", ""))
				Proof.raw("song_play_file name=%s ok=%s" % [said if said != "" else "-", str(played).to_lower()])
			if played:
				# (b203, b202 A22: "song · not played: hush" after a song both phones played) a
				# resume must keep the span already played: it was overwritten, the result read 0 s
				_span = span_resume(_span, float(now))
				_song_probe = {"peer": _rhythm_peer(cur), "key": _song_key + ":" + str(deck.generation()),
					"at": int(roundf(deck.boundary_at())), "gen": deck.generation(),
					"pos_ms": int(roundf(float(st["position_ms"]))), "boundary_pos": deck.boundary_position(),
					"started_us": Clock.the().ticks_us(), "samples": []}
	else:
		_stop_why = "deck_" + String(st["mode"])
		_song_hush(float(now))


func _song_prepare(cur: Dictionary, local_ms: int) -> void:
	var key: String = ActSessionScript.key_of(String(cur["act"]), String(cur["by"]))
	if key == _song_key:
		return
	_hold_baked(String((cur.get("args", {}) as Dictionary).get("track", "")))
	_song_stop()
	_song_key = key
	_song_held_t.clear()
	_span = {"played_ms": 0.0}
	_offered_to = []
	_starter_lag = null
	_song_ready = {}
	_song_probe.clear()
	_song_chunks.clear()
	_song_at = null
	_song_failed = false
	_song_fallback = false
	_cued = []
	_cue_len = null
	_song_since = local_ms
	_song_offer_tick = 0
	_song_transfer_ms = 0
	_song_sent_progress = 0.0
	_song_end_stop_sent = false
	pool.evict_except(String((cur["args"] as Dictionary).get("track", "")))
	deck = null
	if _own_lag() == null:
		_say(key + ":lag", "song · no speaker lag measured")


## The guest's stand-in: Hexy's tune held under the act's track, ready at once, the
## starter told so; the shared cue then plays it at the same instant.
func _song_use_tune(cur: Dictionary, track: String, why: String) -> void:
	if _song_fallback:
		return
	var bytes: PackedByteArray = tune_wav()
	var len: Variant = _player().length_ms(TUNE_NAME, bytes)
	if len == null or not _player().load_track(TUNE_NAME, bytes):
		_song_fail("cannot play " + TUNE_NAME)
		return
	_song_fallback = true
	_held[track] = {"name": TUNE_NAME, "bytes": bytes, "length_ms": len}
	_song_ready[session.my_id()] = true
	Proof.raw("song_fallback name=%s why=%s" % [TUNE_NAME, why])
	_send({"send": [{"to": String(cur["by"]), "msg": _ready_msg(cur["act"], track)}]})


func _song_fail(reason: String, send_peer: bool = true) -> void:
	if _song_failed:
		return
	_song_failed = true
	_stop_why = "fail: " + reason
	_song_hush()
	_say(_song_key + ":failed", "song · " + reason)
	var cur: Dictionary = session.current(room_now())
	if send_peer and not cur.is_empty():
		var rows: Array = []
		for peer: Variant in session.roster(room_now()):
			if String(peer) != session.my_id():
				rows.append({"to": String(peer), "msg": {"m": Spine.RADIO.song_fail, "act": cur["act"],
					"track": (cur["args"] as Dictionary).get("track", ""), "reason": reason}})
		_send({"send": rows})
	if not cur.is_empty() and String(cur.get("by", "")) == session.my_id() and not _song_end_stop_sent:
		_song_end_stop_sent = true
		_send(session.stop(room_now()))


## The starter: the offer to each joined phone and its lag, again when the joined
## set changes or a phone links.
func _song_offer(roster: Array, cur: Dictionary, held: Dictionary, local_ms: int) -> void:
	var others: Array = roster.filter(func(id: Variant) -> bool: return String(id) != String(session.my_id()))
	others.sort()
	if others.is_empty() or others == _offered_to:
		return
	_offered_to = others
	_song_since = local_ms
	_song_offer_tick = int(Clock.the().ticks_ms())
	var r: Dictionary = pool.offer(String(held["name"]), held["bytes"], others, local_ms)
	if not bool(r.get("ok", false)):
		_song_fail(String(r.get("reason", "transfer failed")))
		return
	_send(r)


## The deck arms a joined phone for the shared cue. A phone that joins after
## playback begins is refused by _song_offer above.
func _song_arm(cur: Dictionary, track: String, held: Dictionary, now: float) -> void:
	_armed = true
	deck = DeckScript.new(String(session.my_id()), _own_lag())
	var at: float = float(_song_at)
	var len: float = float(held["length_ms"])
	if _song_fallback and _cue_len != null:
		len = float(_cue_len)
	var starter: bool = String(cur["by"]) == String(session.my_id())
	var r: Dictionary
	var ppm: Variant = null if starter else _drift_ppm(String(cur["by"]))
	if not starter and now > at - 100.0:
		# the file came after the start: join at the song's place now, on the room clock
		# (rave_deck.gd seek_seconds: as far in as it is late), the pair's speaker
		# correction applied (chirp_sync.gd pair_shift_ms: Loop_sender - Loop_self)
		r = deck.join_song(track, len, at, now, ppm, _starter_lag)
		Proof.raw("song_join_late at=%d pos_ms=%d" % [int(at), int(float(deck.position(now)))])
	else:
		r = deck.accept_cue(track, len, at, now, _own_lag() if starter else _starter_lag, ppm, starter)
	_song_rate_proof(String(cur["by"]), starter, ppm)
	if not bool(r["ok"]):
		deck = null
		_song_fail("song start missed")


## (build 742) A link that blinks is not a leave: gone this long, the song stops.
const PEER_GONE_MS: int = 8000
var _peer_gone_ms: int = -1


## (build 742) Whether another phone of the song is still linked.
func _song_peer_here(cur: Dictionary) -> bool:
	for id: Variant in session.roster(room_now()):
		if String(id) != String(session.my_id()) and bool(mesh.is_linked(String(id))):
			return true
	return false


## Silence the player (a pause, the end, a leave); the span stays for the result.
func _song_hush(at: Variant = null) -> void:
	# (build 742) the stop is said whenever a span was playing, the player's own state aside
	var was: bool = _span.has("from") or (player != null and player.playing())
	if not _song_probe.is_empty():
		var samples: Array = _song_probe["samples"]
		if samples.is_empty():
			_song_play_print("unknown")
		else:
			samples.sort()
			var middle: int = samples.size() / 2
			var median: float = float(samples[middle]) if samples.size() % 2 == 1 else (float(samples[middle - 1]) + float(samples[middle])) / 2.0
			_song_play_print(str(int(roundf(median))))
	if _span.has("from"):
		var to: float = float(at) if at != null else float(room_now()) if room_now() != null else float(_span["from"])
		_span["played_ms"] = float(_span.get("played_ms", 0.0)) + maxf(0.0, to - float(_span["from"]))
		_span.erase("from")
	if was:
		Proof.raw("song_stop why=%s" % _stop_why)
	if player != null and player.playing():
		player.stop()
	_stop_why = "hush"


## (b203) A played span restarted at `now`: the time since its last start is kept in played_ms.
static func span_resume(span: Dictionary, now: float) -> Dictionary:
	var out: Dictionary = span.duplicate()
	if out.has("from"):
		out["played_ms"] = float(out.get("played_ms", 0.0)) + maxf(0.0, now - float(out["from"]))
	out["from"] = now
	return out


func _song_stop(why: String = "act_over") -> void:
	_stop_why = why
	_song_hush()
	_song_key = ""
	_armed = false


## The deck's played span on the room clock and the lag used.
func _song_result(track: String) -> Dictionary:
	var played: float = float(_span.get("played_ms", 0.0))
	if _span.has("from") and room_now() != null:
		played += maxf(0.0, float(room_now()) - float(_span["from"]))
	var lag: Variant = _own_lag()
	return {"track": track, "played_ms": int(roundf(played)),
		"lag_ms": null if lag == null else float(lag) / 1000000.0}


static func _whole_wire(value: Variant) -> bool:
	return (value is int or value is float) and is_finite(float(value)) and absf(float(value)) <= 9000000000000000.0 and float(value) == floor(float(value))


# -- the shot: arm, the shutter, the stamps, the close (lane ws3) -----------------------

## Once per ring tick: the camera of a phone a shot is offered to, or that is in
## it. (gd6, build 720: the A22 armed only at shot_start, the camera bound ~2 s
## later, the instant was gone and the shutter "could not be booked") the camera
## is PREPARED as soon as the shot is offered or started here (cam_deck.gd: the
## arm is where the camera binds, the lead is spent binding), and the shutter is
## booked once it is ready; an instant already gone is re-booked at the next whole
## second of the room's clock. Closed and disarmed in every other case.
func _shot_tick(now: Variant, cur: Dictionary, t: Dictionary) -> void:
	var phase: String = String(t["phase"])
	var shot: bool = not cur.is_empty() and now != null and String(cur["kind"]) == ActSessionScript.KIND_SHOT
	var mine: bool = shot and String(cur["state"]) == "joined" and (phase == "counting" or phase == "running")
	if shot and not mine and String(cur["state"]) == "offered" and not bool(cur.get("cancelled", false)) and float(now) < float(int(cur["at"])) \
			and not session.ask_shots:
		# (2026-12-07, owner) with ask_shots the camera is never warmed before this phone's yes
		_shot_prepare(ActSessionScript.key_of(String(cur["act"]), String(cur["by"])))
		return
	if not mine:
		_shot_close(now)
		_shot_unprepare()
		return
	var key: String = ActSessionScript.key_of(String(cur["act"]), String(cur["by"]))
	if key != _shot_key:
		_shot_close(now)
		_shot_closed_key = ""
		_shot_key = key
		_shot_prep_key = ""
		_stamps = []
		_take = {}
		_shot_sid = ""
		_shot_booked = -1
		_shot_instant = int(cur["at"])
		_shot_at = int(cur["at"])
		_shot_hold = hold_act(cur)
		_shot_starter = String(cur["by"]) == String(session.my_id())
		_shot_connect()
		_shot_err_ms = shot_err_ms(own_shot())
		var bound: Variant = _clock().get("error_bound_ms")
		if (bound is int or bound is float) and is_finite(float(bound)):
			_shot_err_ms = maxi(_shot_err_ms, int(roundf(float(bound))))
		Proof.raw("shot_clock err_ms=%s best_effort" % (str(_shot_err_ms) if _shot_err_ms >= 0 else "unknown"))
		Proof.raw("shot_arm at=%d lead_ms=%d starter=%s" % [int(cur["at"]), int(cur["at"]) - int(roundf(float(now))), str(String(cur["by"]) == String(session.my_id())).to_lower()])
	elif _shot_closed_key == key:
		return
	_shot_stop_at = int(cur.get("end_at", -1))
	if _shot_instant == null:
		return
	var cam: Object = _camera()
	if _shot_sid == "":
		if not cam.arm():
			var why: String = String(cam.last_fault)
			if why != IxCapAdapterScript.REASON_PREPARING:
				_shot_fault(why)
			return
		# (owner 2026-11-14) a tap's photo: the shutter opens as soon as the camera is warm
		# (frames run from before the instant, the photo is the one nearest it); a held
		# video: at the shared instant itself
		var book: int = preroll_instant(int(_shot_instant), float(now)) if _shot_hold else warm_instant(int(_shot_instant), float(now))
		if float(now) >= float(int(_shot_instant)):
			# (gd6) one book for the whole shot: the starter's, when heard and still ahead;
			# else the same step rule every phone runs (shutter_instant), and the starter says it
			var heard: Variant = _shot_peer_book.get(int(_shot_instant))
			var src: String = "own"
			if not _shot_starter and heard is int and float(int(heard)) > float(now):
				book = int(heard)
				src = "starter"
			elif _shot_starter:
				src = "starter"
				_shot_rebook_say(int(_shot_instant), book, now)
			Proof.raw("shot_rebook at=%d book=%d shared=true from=%s why=the instant passed while the camera bound" % [int(_shot_instant), book, src])
		_shot_sid = String(cam.shutter_at(book))
		if _shot_sid == "":
			var fault_why: String = String(cam.last_fault) if String(cam.last_fault) != "" else "the shutter could not be booked"
			Proof.raw("shot_book_fail book=%d now=%d why=%s" % [book, int(roundf(float(now))), fault_why])
			_shot_fault(fault_why)
			return
		_shot_booked = book
		Proof.raw("shot_book sid=%s book=%d at=%d" % [_shot_sid, book, int(_shot_instant)])
	cam.tick()


## The room instant the shutter is booked at: SHUTTER_LEAD_MS before the shot's
## instant, or, when that has already passed (the camera bound late), the first
## whole REBOOK_STEP_MS step counted FROM THE INSTANT that lies more than
## BIND_MARGIN_MS ahead of now (gd6): the same arithmetic on the same shared
## instant, so two phones a few hundred ms apart land on the same step (and the
## starter's rebook, shot_rebook, settles the rest).
static func shutter_instant(instant: int, now: float, lead_ms: int = SHUTTER_LEAD_MS) -> int:
	var book: int = instant - lead_ms
	if float(book) > now:
		return book
	return rebook_step(instant, now)


## (gd6) instant + k * REBOOK_STEP_MS, the smallest k >= 0 strictly after now + BIND_MARGIN_MS.
static func rebook_step(instant: int, now: float) -> int:
	var k: int = maxi(0, int(floorf((now + float(BIND_MARGIN_MS) - float(instant)) / float(REBOOK_STEP_MS))) + 1)
	return instant + k * REBOOK_STEP_MS


## (gd6) The starter's rebook, said to every other phone of the shot.
func _shot_rebook_say(instant: int, book: int, now: Variant) -> void:
	var rows: Array = []
	for id: Variant in session.roster_at(instant, now):
		if String(id) != String(session.my_id()):
			rows.append({"to": String(id), "msg": {"m": SHOT_REBOOK_KIND, "at": instant, "book": book}})
	_send({"send": rows})


## (gd6) The starter's rebook, heard: kept for the booking, and a shutter already booked
## elsewhere (not yet open) moved onto it.
func _shot_rebook_heard(peer: String, msg: Dictionary) -> void:
	var at: Variant = msg.get("at")
	var book: Variant = msg.get("book")
	if not (at is int or at is float) or not (book is int or book is float):
		return
	var now: Variant = room_now()
	var cur: Dictionary = session.current(now)
	if cur.is_empty() or String(cur.get("by", "")) != peer or int(cur.get("at", -1)) != int(at):
		return
	_shot_peer_book[int(at)] = int(book)
	Proof.raw("shot_rebook_heard at=%d book=%d" % [int(at), int(book)])
	if _shot_instant == null or int(_shot_instant) != int(at) or _shot_sid == "" or _shot_booked == int(book) or camera == null:
		return
	if bool(camera.is_rolling()) or now == null or float(int(book)) <= float(now):
		return
	var sid: String = String(camera.rebook(int(book)))
	if sid != "":
		_shot_sid = sid
		_shot_booked = int(book)
		Proof.raw("shot_rebook at=%d book=%d shared=true from=starter why=adopted the starter's book" % [int(at), int(book)])


## (owner 2026-11-14) A photo's shutter: the warm camera records from now (100 ms out
## on the room's clock, so the booking is never in the past); an instant already gone
## books the next whole second (shutter_instant).
static func warm_instant(instant: int, now: float) -> int:
	if now >= float(instant):
		return shutter_instant(instant, now)
	return int(ceilf(now)) + 100


## (gd6) A held video's shutter: PREROLL_MS before the instant, or as soon as the warm
## camera can (100 ms out) when that is gone but the instant is not; an instant already
## gone books the shared step (shutter_instant).
static func preroll_instant(instant: int, now: float) -> int:
	if now >= float(instant):
		return shutter_instant(instant, now, 0)
	return maxi(instant - PREROLL_MS, int(ceilf(now)) + 100)


## (gd6) THE CUT of a held clip (first frame at `first_ms` on the room clock, `duration_ms`
## long): ms into it of the shared start (the instant, or the shared rebook when later) and
## the shared stop (`stop_at`; the clip's end when unknown). -> {start_off_ms, stop_off_ms,
## start_ms (the shared start, room ms), covered (the clip began by it)}.
static func trim_plan(first_ms: int, duration_ms: int, at: int, booked: int, stop_at: int) -> Dictionary:
	var start: int = maxi(at, booked)
	var dur: int = maxi(0, duration_ms)
	var a: int = clampi(start - first_ms, 0, dur)
	var b: int = dur if stop_at < 0 else clampi(stop_at - first_ms, a, dur)
	if b <= a:
		b = dur
	return {"start_off_ms": a, "stop_off_ms": b, "start_ms": start, "covered": first_ms <= start}


## (gd6, shot sync) THE ACHIEVED START of a cut clip: the plan (trim_plan) against the cut's
## kept first frame (cut_start_ms into the source, from IxCap.trim_take, -1 when no cut).
## start_err_ms is signed (+ = the clip starts after the shared start), on the room clock;
## trim = "frame" when within one frame period (the frame-accurate cut), "keyframe" when
## further (the remux fallback), "none" when uncut; ok = |err| <= SHOT_SYNC_TOL_MS.
static func sync_report(plan: Dictionary, cut_start_ms: int, fps: int) -> Dictionary:
	var want: int = int(plan.get("start_off_ms", 0))
	if cut_start_ms < 0:
		return {"start_err_ms": -want, "trim": "none", "ok": false}
	var err: int = cut_start_ms - want
	var frame_ms: int = int(ceilf(1000.0 / float(maxi(1, fps))))
	var mode: String = "frame" if err >= 0 and err <= frame_ms else "keyframe"
	return {"start_err_ms": err, "trim": mode, "ok": bool(plan.get("covered", false)) and absi(err) <= SHOT_SYNC_TOL_MS}


## (gd6) The two clips of one shot must start within this of the shared instant.
const SHOT_SYNC_TOL_MS: int = 100


## THE PHOTO: of the frames a take recorded (the first at `first_ms` on the room's
## clock, `fps` a second, for `duration_ms`), the one nearest the instant `at`.
## -> {into_ms (ms into the take, the frame's own), frame_ms (its room instant),
##     spread_ms (|frame - instant|), covered (the instant inside the take), index}.
static func photo_pick(first_ms: int, duration_ms: int, fps: int, at: int) -> Dictionary:
	var step: float = 1000.0 / float(maxi(1, fps))
	var n: int = maxi(1, int(floorf(float(maxi(0, duration_ms)) / step)) + 1)
	var k: int = clampi(int(roundf(float(at - first_ms) / step)), 0, n - 1)
	var into: int = int(roundf(float(k) * step))
	var frame: int = first_ms + into
	return {"into_ms": into, "frame_ms": frame, "spread_ms": absi(frame - at), "index": k,
		"covered": at >= first_ms and at <= first_ms + maxi(0, duration_ms)}


## A photo's stamps with its frames between: the first and last stamp of a take (the
## shutter's open and close, room ms) plus the recorded frame nearest `at` (photo_pick at
## CAP_FPS); a video's or a lone stamp as it is.
static func with_frames(stamps: Array, at: int, hold: bool) -> Array:
	if hold or stamps.size() < 2:
		return stamps
	var first: int = int(roundf(float(stamps[0])))
	var last: int = int(roundf(float(stamps[stamps.size() - 1])))
	var pick: Dictionary = photo_pick(first, maxi(0, last - first), CAP_FPS, at)
	return [float(first), float(int(pick["frame_ms"])), float(last)]


## THE SIDECAR of one clip, in the first prototype's v3 shape (cam_haul.gd sidecar(),
## read by tools/hexcam_take.py and hexcam_trim.py): every phone of one moment names the
## same take (take_<instant>) and the same anchor (the instant, ns on the room's clock),
## so the tools trim each clip by its own first frame. start_ms / stop_ms / phone / kind
## are the plain room-clock words beside it (the tools ignore keys they do not read).
static func clip_sidecar(me: String, at: int, first_ms: int, duration_ms: int, bytes: int, offset_ms: float, hold: bool, initiator: bool) -> Dictionary:
	var d: Dictionary = CamHaulScript.sidecar(me, 0, CAP_FPS, first_ms * 1000000, offset_ms, 0.0,
		CAP_W, CAP_H, IxCapAdapterScript.LENS_MAIN, "take_%d" % at, duration_ms, bytes,
		at * 1000000, {}, {}, {}, {}, "rig", initiator)
	d["start_ms"] = first_ms
	d["stop_ms"] = first_ms + maxi(0, duration_ms)
	d["phone"] = me
	d["kind"] = "video" if hold else "photo"
	return d


## Bind the camera for a shot on offer (or just started), once per act: the
## seconds before the instant are spent binding, not after it.
func _shot_prepare(key: String) -> void:
	if _shot_instant != null or not bool(shot_seam().get("ready", false)):
		return
	var cam: Object = _camera()
	if _shot_prep_key != key:
		_shot_prep_key = key
		Proof.raw("shot_prepare act=%s" % key.left(8))
	if not cam.is_armed():
		cam.arm()


## The precision of a clock reading (own_shot()), whole ms, best effort: -1 when
## the reading holds no number.
static func shot_err_ms(own: Dictionary) -> int:
	var j: Variant = own.get("jitter_ms", null)
	if not bool(own.get("ok", false)) or not (j is int or j is float) or not is_finite(float(j)):
		return -1
	return int(roundf(float(j)))


## A shot that was offered here and never joined: the bound camera let go.
func _shot_unprepare() -> void:
	if _shot_prep_key == "" or _shot_instant != null:
		return
	_shot_prep_key = ""
	if camera != null and not bool(camera.is_rolling()):
		camera.disarm()


## The shutter shut and the camera released: nothing left streaming. The room
## instant it shut at is the take's last stamp when the camera stated none.
func _shot_close(now: Variant) -> void:
	if camera == null or _shot_instant == null:
		return
	var rolling: bool = bool(camera.is_rolling())
	_shot_closed_key = _shot_key
	if rolling:
		_closing_shot = {"sid": _shot_sid, "key": _shot_key, "book": _shot_booked}
		camera.close_shutter()
	else:
		camera.disarm()
		_shot_disconnect()
	if rolling and (now is int or now is float) and _stamps.size() == 1:
		_stamps.append(float(now))
	_shot_instant = null
	_shot_sid = ""


func _shot_connect() -> void:
	var cam: Object = _camera()
	for pair: Array in [[cam.shutter_opened, _on_shutter], [cam.take_done, _on_take], [cam.frame_exported, _on_frame_exported], [cam.fault, _on_cam_fault]]:
		if not (pair[0] as Signal).is_connected(pair[1]):
			(pair[0] as Signal).connect(pair[1])


func _shot_disconnect() -> void:
	if camera == null:
		return
	for pair: Array in [[camera.shutter_opened, _on_shutter], [camera.take_done, _on_take], [camera.frame_exported, _on_frame_exported], [camera.fault, _on_cam_fault]]:
		if (pair[0] as Signal).is_connected(pair[1]):
			(pair[0] as Signal).disconnect(pair[1])


## The first frame's room instant, as the door pinned it.
func _on_shutter(_sid: String, _t_first_ns: int, room_ms: int) -> void:
	if _shot_instant != null and _stamps.is_empty():
		_stamps.append(float(room_ms))


## The finished take: its first frame pinned to the room clock, and its last
## (first plus duration). The file stays where the camera wrote it.
func _on_take(path: String, _bytes: int, duration_ms: int, t_first_ns: int) -> void:
	if camera == null:
		return
	var sid: String = _shot_sid
	var key: String = _shot_key
	var book: int = _shot_booked
	if _shot_instant == null:
		sid = String(_closing_shot.get("sid", ""))
		key = String(_closing_shot.get("key", ""))
		book = int(_closing_shot.get("book", -1))
	if key == "":
		_shot_release_after_take()
		return
	_take = {"path": path, "sid": sid, "key": key, "t_first_ns": t_first_ns, "book": book}
	Proof.raw("shot_take bytes=%d ms=%d" % [_bytes, duration_ms])
	var first: float = float(camera.room_of_cap_ns(t_first_ns))
	_stamps = [first, first + float(maxi(0, duration_ms))]
	# (owner 2026-11-14) the frames between (30 a second): the one nearest the instant is
	# a stamp too, so the result's spread is the photo's, not the take's first frame's
	if not _shot_hold and _shot_at >= 0:
		var pick: Dictionary = photo_pick(int(roundf(first)), duration_ms, CAP_FPS, _shot_at)
		_stamps = [first, float(int(pick["frame_ms"])), first + float(maxi(0, duration_ms))]
	_take["first_ms"] = int(roundf(first))
	_take["duration_ms"] = duration_ms
	_take["bytes"] = _bytes
	_take["hold"] = _shot_hold
	_take["at"] = _shot_at
	_take["starter"] = _shot_starter
	_take["stop_at"] = _shot_stop_at
	if _shot_hold:
		Proof.raw("shot_video start=%d stop=%d ms=%d spread_ms=%d" % [int(first), int(first) + duration_ms, duration_ms, int(first) - _shot_at])
	if String(_moment.get("key", "")) == key:
		_moment_add_own_take()


func _on_cam_fault(why: String) -> void:
	_shot_fault(why)


## The async native export has selected a recorded presentation timestamp.
func _on_frame_exported(sid: String, path: String, presentation_ms: int, ok: bool) -> void:
	if sid != String(_take.get("sid", "")):
		return
	var key: String = String(_take.get("key", ""))
	if ok and String(_moment.get("key", "")) == key:
		var frame: PackedByteArray = FileAccess.get_file_as_bytes(path) if FileAccess.file_exists(path) else PackedByteArray()
		if not frame.is_empty() and frame.size() <= 48 * 1024:
			_moment["frame"] = {"name": String(session.my_id()) + ".jpg", "bytes": frame}
			if presentation_ms >= 0:
				var frame_room: int = int(camera.room_of_cap_ns(int(_take.get("t_first_ns", 0)))) + presentation_ms
				var error_ms: int = frame_room - int(_moment["at"])
				_shot_proof("shot_take", _shot_peer(), key, "at=%d err_ms=%d bytes=%d" % [frame_room, error_ms, frame.size()])
				print("hexy proof: h2h shot engine=native spread_ms=%d" % error_ms)
			else:
				_shot_proof("shot_take", _shot_peer(), key, "at=%d err_ms=unknown bytes=%d" % [int(_moment["at"]), frame.size()])
			_shot_kept_say()
		else:
			_say(key + ":frame-size", "shot · camera frame unavailable")
	else:
		_say(key + ":frame-missing", "shot · camera frame unavailable")
	_shot_release_after_take()


## (gd6, build 720) the kept photo said with how many phones took part: the
## photos held of the moment (moment_frames(), drawn on Share) of its roster.
## (build 726: "1 photo · 1 phones" on one phone, "1 photo · 2 phones" on the other,
## "±0 ms" for cameras 390 ms apart) said ONCE: when every phone's photo is held, or
## when the moment is written with what came. The ± is how far apart the cameras'
## first frames were (each phone's report carries its first_ms); with fewer than two
## known, the clock's own bound.
func _shot_kept_say(final: bool = false) -> void:
	if _moment.is_empty():
		return
	var held: int = moment_frames().size()
	var took: int = (_moment["roster"] as Array).size()
	if held < took and not final:
		return
	var gap: int = shot_gap_ms(session.results(room_now()), _moment["roster"])
	var err: int = gap if gap >= 0 else _shot_err_ms
	Proof.raw("shot_kept photos=%d phones=%d gap_ms=%d err_ms=%d" % [held, took, gap, _shot_err_ms])
	var pm: String = " · ±%d ms" % err if err >= 0 else ""
	_say(String(_moment["key"]) + ":kept", "shot · %d photo%s · %d phone%s%s" % [held, "" if held == 1 else "s", took, "" if took == 1 else "s", pm])


## How far apart the first frames of the phones of `roster` were, ms, from their
## results' first_ms; -1 with fewer than two.
static func shot_gap_ms(results: Dictionary, roster: Array) -> int:
	var firsts: Array = []
	for id: Variant in roster:
		var r: Variant = results.get(id, null)
		if r is Dictionary and ((r as Dictionary).get(ShotGateScript.FIRST_KEY) is int or (r as Dictionary).get(ShotGateScript.FIRST_KEY) is float):
			firsts.append(int((r as Dictionary)[ShotGateScript.FIRST_KEY]))
	if firsts.size() < 2:
		return -1
	return int(firsts.max()) - int(firsts.min())


func _shot_peer() -> String:
	for id: Variant in _moment.get("roster", []):
		if String(id) != String(session.my_id()):
			return String(id)
	return ""


func _shot_release_after_take() -> void:
	if camera != null:
		camera.release_after_take()
		_shot_disconnect()


## (gd6) THE GALLERY: every photo and clip of the last moment (this phone's own and the
## ones the take swap brought in), handed once each to IxCap.export_take (MediaStore,
## Movies/Hexy and Pictures/Hexy); the answer is logged as shot_export. Scanned once a second.
func shot_export_tick() -> void:
	if _last_moment.is_empty() or _local_ms < _gallery_next_ms:
		return
	_gallery_next_ms = _local_ms + 1000
	var dir: String = _moment_dir(int(_last_moment["at"]))
	var d := DirAccess.open(dir)
	if d == null:
		return
	for f: String in d.get_files():
		var ext: String = f.get_extension().to_lower()
		if ext != "mp4" and ext != "jpg":
			continue
		var p: String = dir.path_join(f)
		if _gallery_done.has(p) or FileAccess.get_size(p) <= 0:
			continue
		_gallery_done[p] = true
		var cam: Object = _camera()
		if not cam.export_done.is_connected(_on_export_done):
			cam.export_done.connect(_on_export_done)
		if not bool(cam.present()):
			Proof.raw("shot_export ok=false path=%s why=no gallery off a phone" % p)
			continue
		Proof.raw("shot_export_ask path=%s" % p)
		cam.export_take(str(int(_last_moment["at"])), ProjectSettings.globalize_path(p))


func _on_export_done(ok: bool, where: String) -> void:
	Proof.raw("shot_export ok=%s path=%s" % [str(ok).to_lower(), where])


## A camera fault: said once, the camera closed (the act goes on without a take).
func _shot_fault(why: String) -> void:
	Proof.raw("shot_fail why=%s" % why)
	_say((_shot_key if _shot_key != "" else "shot") + ":fault:" + why, "shot · " + why)
	_shot_close(room_now())


# -- the clips of one moment, kept together (lane ws4) ---------------------------------

## The moment's folder: moments_dir/<instant>.
func _moment_dir(at: int) -> String:
	return moments_dir.path_join(str(at))


## The end of a shot this phone took part in: the moment to gather (a previous
## one is written as it stands), the own take copied into it and its bytes kept
## for the offer.
func _moment_open(key: String, at: int, roster: Array) -> void:
	_moment_close()
	_moment = {"key": key, "at": at, "roster": roster.duplicate(), "own": {}, "frame": {}, "offered_to": [], "frame_offered_to": [],
		"from": {}, "lost": {}, "entry": {}, "ended_ms": _local_ms, "written": false,
		"own_hash": "", "chunks": 0, "served": {}, "seen_ms": _local_ms}
	_last_moment = {"at": at, "roster": roster.duplicate()}
	DirAccess.make_dir_recursive_absolute(_moment_dir(at))
	_moment_add_own_take()


## Copy this phone's take and make the small real frame for the mesh.
func _moment_add_own_take() -> void:
	if _moment.is_empty() or String(_take.get("key", "")) != String(_moment.get("key", "")) or camera == null:
		return
	var key: String = String(_moment["key"])
	var at: int = int(_moment["at"])
	var path: String = String(_take["path"])
	var ext: String = path.get_extension().to_lower()
	var me: String = String(session.my_id())
	if not CLIP_EXTS.has(ext):
		_shot_release_after_take()
		return
	# (owner 2026-11-14) the clip travels on the CamHaul road (cam_road, pieces), not the
	# mesh offer: copied whole into the moment's folder whatever its size, with its sidecar
	var local_path: String = _moment_dir(at).path_join(me + "." + ext)
	# (gd6, build 834) a held clip is CUT on the phone to the shared start and stop (the
	# recorder ran from PREROLL_MS before): the moment and the gallery get the cut copy
	if bool(_take.get("hold", false)) and _take.has("first_ms") and not FileAccess.file_exists(local_path) and not _take.has("trim"):
		var plan: Dictionary = trim_plan(int(_take["first_ms"]), int(_take["duration_ms"]), at, int(_take.get("book", -1)), int(_take.get("stop_at", -1)))
		_take["trim"] = plan
		if not camera.trimmed.is_connected(_on_trimmed):
			camera.trimmed.connect(_on_trimmed)
		_take["cutting"] = bool(camera.trim_take(String(_take["sid"]), ProjectSettings.globalize_path(path),
			int(plan["start_off_ms"]), int(plan["stop_off_ms"]), ProjectSettings.globalize_path(local_path)))
		if not bool(_take["cutting"]):
			Proof.raw("shot_trim start_off_ms=%d stop_off_ms=%d err_ms=unknown why=no cut on this phone, the sidecar holds the trim" % [int(plan["start_off_ms"]), int(plan["stop_off_ms"])])
	if not bool(_take.get("cutting", false)):
		if FileAccess.file_exists(path) and not FileAccess.file_exists(local_path):
			DirAccess.copy_absolute(path, local_path)
		if FileAccess.file_exists(local_path) and _take.has("first_ms"):
			_write_own_sidecar(me, at, int(_take["first_ms"]), int(_take["duration_ms"]), int(_take["bytes"]), _take.get("trim", {}))
	if not (_moment["frame"] as Dictionary).is_empty() or bool(_moment.get("frame_pending", false)):
		return
	var frame_path: String = _moment_dir(at).path_join(me + ".jpg")
	_moment["frame_pending"] = true
	# (owner 2026-11-14) the photo: of the take's frames (the camera warm before the
	# instant), the one nearest the shared instant, from the first frame's own stamp
	var into_ms: int = 0
	if _take.has("first_ms"):
		var pick: Dictionary = photo_pick(int(_take["first_ms"]), int(_take["duration_ms"]), CAP_FPS, at)
		into_ms = int(pick["into_ms"])
		Proof.raw("shot_photo spread_ms=%d covered=%s" % [int(pick["spread_ms"]), str(bool(pick["covered"])).to_lower()])
	else:
		var book: int = int(_take.get("book", -1))
		into_ms = SHUTTER_LEAD_MS if book < 0 else maxi(0, at - book)
	if not camera.export_frame(String(_take["sid"]), into_ms, ProjectSettings.globalize_path(frame_path)):
		_moment["frame_pending"] = false
		_say(key + ":frame-missing", "shot · camera frame unavailable")
		_shot_release_after_take()
		return


## The own clip's sidecar; `trim` (trim_plan) adds trim_start_ms / trim_stop_ms: the
## shared start and stop as ms into this clip (the residual, for a clip already cut).
func _write_own_sidecar(me: String, at: int, first_ms: int, duration_ms: int, bytes: int, trim: Dictionary) -> void:
	var side: Dictionary = clip_sidecar(me, at, first_ms, duration_ms, bytes, float(camera.clock_offset_ms()),
		bool(_take.get("hold", false)), bool(_take.get("starter", false)))
	if not trim.is_empty():
		side["trim_start_ms"] = int(trim["start_off_ms"])
		side["trim_stop_ms"] = int(trim["stop_off_ms"])
		side["shared_start_ms"] = int(trim["start_ms"])
	if _take.has("sync"):
		side["start_err_ms"] = int((_take["sync"] as Dictionary)["start_err_ms"])
		side["trim_mode"] = String((_take["sync"] as Dictionary)["trim"])
	SafeWriteScript.write_json(_moment_dir(at).path_join(me + ".json"), side)


## The cut copy came back (IxCap.trim_take): its sidecar written from the kept first
## sample, the cut's error against the shared start logged; a failed cut keeps the whole
## clip with the trim in its sidecar.
func _on_trimmed(sid: String, out: String, cut_start_ms: int, cut_stop_ms: int, ok: bool) -> void:
	if sid != String(_take.get("sid", "")) or not _take.has("trim") or not bool(_take.get("cutting", false)):
		return
	_take["cutting"] = false
	var plan: Dictionary = _take["trim"]
	var at: int = int(_take.get("at", -1))
	var me: String = String(session.my_id())
	var first: int = int(_take["first_ms"])
	if ok and cut_start_ms >= 0:
		var err: int = absi(cut_start_ms - int(plan["start_off_ms"]))
		Proof.raw("shot_trim start_off_ms=%d stop_off_ms=%d err_ms=%d cut_start_ms=%d cut_stop_ms=%d" % [int(plan["start_off_ms"]), int(plan["stop_off_ms"]), err, cut_start_ms, cut_stop_ms])
		var rep: Dictionary = sync_report(plan, cut_start_ms, CAP_FPS)
		Proof.raw("shot_sync take=take_%d start_err_ms=%d trim=%s ok=%s" % [at, int(rep["start_err_ms"]), String(rep["trim"]), str(bool(rep["ok"])).to_lower()])
		_take["sync"] = rep
		var dur: int = maxi(0, cut_stop_ms - cut_start_ms)
		# the cut copy's own first frame; its residual to the shared start stays in the sidecar
		var rest: Dictionary = {"start_off_ms": maxi(0, int(plan["start_off_ms"]) - cut_start_ms),
			"stop_off_ms": clampi(int(plan["stop_off_ms"]) - cut_start_ms, 0, dur), "start_ms": int(plan["start_ms"])}
		_write_own_sidecar(me, at, first + cut_start_ms, dur, FileAccess.get_size(out) if FileAccess.file_exists(out) else 0, rest)
		return
	Proof.raw("shot_trim start_off_ms=%d stop_off_ms=%d err_ms=unknown why=the cut failed, the whole clip kept" % [int(plan["start_off_ms"]), int(plan["stop_off_ms"])])
	_take["sync"] = sync_report(plan, -1, CAP_FPS)
	Proof.raw("shot_sync take=take_%d start_err_ms=%d trim=none ok=false" % [at, -int(plan["start_off_ms"])])
	var local_path: String = _moment_dir(at).path_join(me + "." + String(_take["path"]).get_extension().to_lower())
	if FileAccess.file_exists(String(_take["path"])) and not FileAccess.file_exists(local_path):
		DirAccess.copy_absolute(String(_take["path"]), local_path)
	_write_own_sidecar(me, at, first, int(_take["duration_ms"]), int(_take["bytes"]), plan)


## Once per tick while a moment gathers: the pool's re-asks, the own clip offered
## to the others of the shot (again when they change or a phone links), and the
## row written once every other clip is held or lost, or none came in time.
func _clip_tick(local_ms: int) -> void:
	if _moment.is_empty() or session == null:
		return
	_moment_roster_sync()
	var roster: Array = _moment["roster"]
	var moved: Dictionary = clips.tick(local_ms, roster)
	_clip_send(moved)
	if not (moved.get("send", []) as Array).is_empty():
		_moment["seen_ms"] = local_ms
	for fl: Variant in moved.get("failed", []):
		var taker: String = String((_moment["from"] as Dictionary).get(String((fl as Dictionary)["hash"]), ""))
		if taker != "":
			_moment["lost"][taker] = true
			_say(String(_moment["key"]) + ":clip-lost:" + taker, "shot · " + String((fl as Dictionary)["reason"]))
	var me: String = String(session.my_id())
	var others: Array = roster.filter(func(id: Variant) -> bool: return String(id) != me)
	others.sort()
	# (h2h) ONE TAKE ROAD: the other phones' takes come by the original CamHaul (net_shell
	# haul_moment) straight into this moment's folder; the native still offer is gone. A still
	# that landed there is said once, as the native road said it.
	var held: Array = _clips_held()
	for id: Variant in held:
		var jpg: String = _moment_dir(int(_moment["at"])).path_join(String(id) + ".jpg")
		if String(id) != me and FileAccess.file_exists(jpg):
			var once: String = "shot_frame:" + String(id) + ":" + String(_moment["key"]) + ":" + String(id) + ":done"
			if not _shot_proofs.has(once):
				_shot_proof("shot_frame", String(id), String(_moment["key"]) + ":" + String(id) + ":done",
					"bytes=%d done" % FileAccess.get_file_as_bytes(jpg).size())
				_shot_kept_say()
	var open: int = 0
	var receiving: bool = false
	for id: Variant in others:
		# (h2h) a phone of the shot is in once its still is here (CamHaul brings the clip and the still)
		var still_in: bool = FileAccess.file_exists(_moment_dir(int(_moment["at"])).path_join(String(id) + ".jpg"))
		if not still_in and not (_moment["lost"] as Dictionary).has(String(id)):
			open += 1
	for h: Variant in (_moment["from"] as Dictionary):
		receiving = receiving or bool(clips.status(String(h))["receiving"])
	if not bool(_moment["written"]):
		if open == 0 or (not receiving and local_ms - int(_moment["ended_ms"]) >= CLIP_WAIT_MS):
			_moment_write()
		return
	# The row is written: the moment stays held while a phone of the shot still
	# fetches this clip (has not wanted every piece, linked, in the roster) or a
	# clip is still to come, until no clip message moved for SERVE_WAIT_MS.
	var serving: int = 0
	if String(_moment["own_hash"]) != "" or String(_moment.get("frame_hash", "")) != "":
		for id: Variant in _moment["offered_to"]:
			var by_hash: Dictionary = (_moment["served"] as Dictionary).get(String(id), {})
			var video_left: bool = String(_moment["own_hash"]) != "" and (by_hash.get(String(_moment["own_hash"]), {}) as Dictionary).size() < int(_moment["chunks"])
			var frame_left: bool = String(_moment.get("frame_hash", "")) != "" and (by_hash.get(String(_moment["frame_hash"]), {}) as Dictionary).size() < int(_moment.get("frame_chunks", 0))
			if (video_left or frame_left) and roster.has(id) and bool(mesh.is_linked(String(id))):
				serving += 1
	if (serving == 0 and open == 0) or local_ms - int(_moment["seen_ms"]) >= SERVE_WAIT_MS:
		_moment = {}


## A piece-road message belongs to the moment's clips: about a clip of the
## moment (an offer of a clip file, or a want or piece of a sha256 the moment
## knows), from any phone: one from outside the moment's roster is dropped on the
## clip road, never heard on the song's.
func _is_clip_msg(_peer: String, msg: Dictionary, m: String) -> bool:
	if _moment.is_empty():
		return false
	var body: Variant = msg.get(m)
	if not (body is Dictionary):
		return false
	if m == Spine.RADIO.track_offer:
		return FRAME_EXTS.has(String((body as Dictionary).get("name", "")).get_extension().to_lower())
	var h: String = String((body as Dictionary).get("hash", ""))
	return h != "" and (h == String(_moment.get("frame_hash", ""))
		or (_moment["from"] as Dictionary).has(h))


## (gd6, build 726: the Fold said "1 photo · 1 phones", the A22's join not yet heard
## at the end) the moment's roster grows when a join made before the instant arrives
## late, while the act is still held: the photos of every phone of the shot are kept.
func _moment_roster_sync() -> void:
	var now: Variant = room_now()
	var cur: Dictionary = session.current(now)
	if cur.is_empty() or ActSessionScript.key_of(String(cur["act"]), String(cur["by"])) != String(_moment["key"]):
		return
	var roster: Array = _moment["roster"]
	var grew: bool = false
	for id: Variant in session.roster_at(int(_moment["at"]), now):
		if not roster.has(id):
			roster.append(id)
			grew = true
	if grew:
		roster.sort()
		_moment["roster"] = roster
		_moment["frame_offered_to"] = []
		_last_moment["roster"] = roster.duplicate()
		Proof.raw("shot_roster phones=%d late_join" % roster.size())


## The ids of the shot whose clips this phone holds in the moment's folder.
func _clips_held() -> Array:
	var out: Array = []
	if _moment.is_empty():
		return out
	for f: String in DirAccess.get_files_at(_moment_dir(int(_moment["at"]))):
		var id: String = f.get_basename()
		if CLIP_EXTS.has(f.get_extension().to_lower()) and (_moment["roster"] as Array).has(id) and not out.has(id):
			out.append(id)
	out.sort()
	return out


## The moment written: its row (when the shot ended here) with the ids whose
## clips are held.
func _moment_close() -> void:
	if _moment.is_empty():
		return
	_moment_write()
	_moment = {}


## The moment's row, once: written with the ids whose clips are held; the moment
## itself stays held for serving.
func _moment_write() -> void:
	if bool(_moment["written"]):
		return
	_moment["written"] = true
	_shot_kept_say(true)
	var entry: Dictionary = _moment["entry"]
	var held: Array = _clips_held()
	if not entry.is_empty():
		entry["evidence"]["takers"] = held
		_journal(entry)


## A clip's message from a phone of the shot, after the allowance check: an offer
## names its taker (the sender), the pool asks for what is lacking.
func _clip_heard(peer: String, msg: Dictionary, m: String) -> void:
	if _moment.is_empty():
		return
	_moment_roster_sync()
	var roster: Array = _moment["roster"]
	if not roster.has(peer) or not roster.has(session.my_id()):
		return
	var clean_why: String = CleanScript.refusal(msg, String(session.my_id()), _clip_allowance())
	if clean_why != "":
		return
	var body: Variant = msg.get(m)
	_moment["seen_ms"] = _local_ms
	if m == Spine.RADIO.track_want and body is Dictionary:
		var hash: String = String((body as Dictionary).get("hash", ""))
		if hash in [String(_moment.get("own_hash", "")), String(_moment.get("frame_hash", ""))]:
			var served: Dictionary = _moment["served"]
			var by_peer: Dictionary = served.get(peer, {})
			var by_hash: Dictionary = by_peer.get(hash, {})
			for index: Variant in (body as Dictionary).get("chunks", []):
				if index is int or index is float:
					by_hash[int(index)] = true
			by_peer[hash] = by_hash
			served[peer] = by_peer
			_moment["served"] = served
	if m == Spine.RADIO.track_offer and body is Dictionary and (body as Dictionary).get("hash") is String:
		if not (_moment["from"] as Dictionary).has((body as Dictionary)["hash"]):
			_moment["from"][(body as Dictionary)["hash"]] = peer
	var answer: Dictionary = clips.on_event(peer, msg, roster, _local_ms)
	_clip_out(answer, m, peer)


## What the clip pool answered: rows sent, a whole clip written, a bad one said.
func _clip_out(out: Dictionary, m: String, peer: String) -> void:
	_clip_send(out)
	var key: String = String(_moment["key"])
	var done: Variant = out.get("completed")
	if done is Dictionary:
		var d: Dictionary = done
		var taker: String = String((_moment["from"] as Dictionary).get(String(d["hash"]), ""))
		var ext: String = String(d["name"]).get_extension().to_lower()
		var bytes: PackedByteArray = d["bytes"]
		if taker != peer or not taker.is_valid_filename() or not CLIP_EXTS.has(ext) or TrackPoolScript.hash_bytes(bytes) != String(d["hash"]):
			return
		var f: FileAccess = FileAccess.open(_moment_dir(int(_moment["at"])).path_join(taker + "." + ext), FileAccess.WRITE)
		if f == null:
			return
		f.store_buffer(bytes)
		f.close()
		if ext == "jpg":
			_shot_proof("shot_frame", taker, key + ":" + taker + ":done", "bytes=%d done" % bytes.size())
			_shot_kept_say()
		else:
			_say(key + ":clip:" + taker, "shot · clip " + taker.left(8))
	elif m == Spine.RADIO.track_chunk and not bool(out.get("ok", false)):
		var reason: String = String(out.get("reason", ""))
		if reason.begins_with("sha256"):
			_moment["lost"][peer] = true
		_say(key + ":clip-bad:" + peer, "shot · " + reason)
