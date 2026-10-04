extends RefCounted
## (s7 actions) THE ACTIONS: what a person does, and the real backends behind
## it. Owned by the ring (scripts/integration/ring.gd), which builds it last
## and routes its one seam here:
##   ring.act(id: String, args: Dictionary = {}) -> {ok: bool, reason: String, ...}
## An unknown or unbuilt id answers {ok: false, reason: "not built: <id>"}; a
## refused action says exactly why. Nothing here invents a value: every field
## it adds to the tick is read from a named source or is null/absent.
##
## THE SIX ADD-ONS (interface.json synthesis.user.lines; Senses.ADDON_LINES):
##   1 sight   ABSENT: no camera reader in this build (step B11)
##   2 sound   the microphone level (LiveSenses), only while it is granted
##             AND a sound skill or a shared act holds it (D34, hold_mic);
##             neither is built yet (steps B10, B11), so it reads closed
##   3 body    movement over the last second of 16 Hz motion rows
##             (LiveSenses.body_reading); with none, Senses' own filter
##   4 place   coarse place (D33) from the ixloc plugin (IxLocAdapter, armed
##             while granted): 1 while this stay is the first in its coarse
##             cell (a place never visited), 0 in a cell visited before;
##             absent with no plugin on this device, no grant or no fix
##   5 people  peers heard on the LAN mesh, once the person started it
##   6 prompt  the prompt field: 1 while a prompt was sent within the
##             freshness window, else 0 (the field is always on)
## So on this build H stays absent (sight has no source); d and the geodesic
## follow it. The tick says why, line by line (human_why).
##
## ALLOW ALL (build-order step B3; intent.md section 6; interface.json
## states[0].allowAll; contracts.json invariants.permissions). The one card
## on 01, one button. THE SINGLE REQUESTER: _allow_all is the only code in
## the app that asks the OS for a permission (tests/integration/
## test_single_requester.gd scans for any other); add-ons and adapters only
## check grants. One tap makes ONE OS request, OS.request_permissions(), which
## asks for every dangerous permission the merged manifest declares (DECLARED:
## the microphone and coarse place in this build); Android shows its own
## dialog per permission group, back to back. The tap also saves every sense
## consent on (Consents) and records the permissions it asked
## (Consents.remember_asked), so a relaunch resumes the senses with no tap and
## the card does not come back for them; a permission a later step declares
## is not in the record, and brings the card back once. The dialogs are a
## blink (Senses.open_dialog_round, waiting for each asked permission's
## answer): no hold breaks, nothing is torn down; a real screen-off during
## them is still screen off (Senses: the engine's frames stop). The grants are
## read on every tick (OS.get_granted_permissions()), so an answer given while
## the app was paused is seen on resume. From GDScript never asked, denied
## and blocked look alike, and the OS's history is not GDScript's to know
## (another build, adb or Settings may have asked or answered before): the
## asked record says only whether THIS app's Allow all tap is known. Not
## granted with no tap on record is "unknown" (the card on 01); not granted
## after the tap is "denied: open Settings" (02's tile, 08's row; a tap opens
## Android's page for the app through IxLoc.open_settings). On a desktop
## there is no permission system: the tap itself is the person's yes.
##
## MOTION AND COMPASS INTO THE BRAIN (D32). halteres(now) hands the brain
## every motion row of the live senses since the last beat, each with its
## compass bearing (the original's sample_imu: accel, the gyroscope's yaw
## rate, the tilt-compensated bearing), on every tick; the brain lives each
## over its own interval (Character.bus_tick). compass(now) is the bearing
## now, or absent; the brain's heading is a heading in the world only while a
## bearing reaches it (ring.gd: heading).
##
## SENSED ACT -> COMMIT -> FEED (slice 3; sequences.mmd Loop + Receipt;
## design review C05). After the sample, HeldActs (senses) reports the acts
## the body add-on sensed (walk -> need body, still in front -> need focus;
## its header has the rules and what is NOT sensed). Each act is committed
## FIRST -- Journal.sign: one receipt, a stable completion_id, its parents,
## the restoration it carries -- and only then fed once (Brain.feed) and
## marked applied. A duplicate completion feeds nothing. Nothing else ever
## feeds a need from here: not a tap, not a prompt, not a timer, not a typed
## act (the seam has no "feed" id at all).
##
## TEACH / LEARN (slice 4; the loops are brain's practice.gd, its header has
## the rules). The live rows reach a recording through LiveSenses.sampled;
## teach_save hands the brain's step columns to the journal (SkillStore,
## user://skills.json) and the draft is done only once the row is on disk;
## a launch restores every stored skill into the brain (same pack, or the
## skill reads unavailable with why). A learn completion -- every step passed,
## none skipped -- takes the one completion route (commit, then feed the
## skill's need) and is written to the practice log (sensor_confirmed).
##
## SETTINGS AND LEAVE (slice 5). setting_set writes one key of the config
## drawer (clamped by its schema; an unknown key is refused) and the drawer
## persists itself. leave (states[n=8].face "Leave: saves H and X as the next
## before"; AC-S12 "leave with H and X saved") writes user://leave.json: H and
## X as they are now -- a figure, or null with why (design review: an absent
## H is saved as absent, never synthesised) -- d, the wall clock, and the
## drawer. THE NEEDS persist only behind the drawer key needs.persist
## (default false = the frozen app: needs were never saved, every launch
## starts from Character's own fills -- the owner has not ruled): with it on,
## the six needs are snapshot to user://needs.json on leave AND whenever a
## receipt's restoration is applied (so a kill before Leave loses nothing);
## the next launch restores them, decays them for the wall-clock time away,
## re-bases the Character's clock on the ring's, and replays once any
## committed restoration the snapshot does not already hold.
##
## MESH (slice 6; the facade's header in scripts/logic/mesh/mesh.gd has the
## protocol). mesh_start is the ONLY way the LAN mesh opens (user_mesh_start:
## the offline rule). Then: people (human line 5) reads 1 while any Hexy is
## heard, else 0; a Hexy heard without a break for mesh.link_after_s links by
## itself (AC-S06) and that link is the connection act the mesh add-on sensed
## -- see commit_links: a receipt per peer per day, capped, NOT attested and
## so NOT fed (no signature scheme is ported). link_request only reports the link. share_send offers a saved
## skill to a linked Hexy; its state moves only on the recipient's evidence
## (ack -> delivered, Keep/Refuse -> kept/refused). share_keep imports an
## incoming skill into this brain (same pack, or refused with why) and the
## journal; share_refuse applies nothing. An exchange mints no receipt.
##
## PACKS (slice 7). download {pack} is NOT BUILT, honestly: neither the
## records nor the frozen app name a URL for the voice pack (qwen3-*-mnn) or
## the brain pack (ffbrain-flywire-v2, which since B1 ships inside the app and
## is installed on first launch, FlyConnectome.install_bundled_pack) -- ModelFetch.MODELS holds only the
## finder models -- and the native voice runtime (the ixmnn plugin) is not in
## this build, so a voice pack could not run. Nothing is fetched (the offline
## rule). `packs` reports each pack's real state on this device.
##
## PROMPT (slice 8; interface interactions "type + send": chat line
## 'Hexy · heard: {text}'; send disabled while empty). An acknowledgement
## only: the text is not stored, is never an act and feeds nothing (AC-ECO1:
## a typed act mints nothing). The one thing it moves is the prompt add-on's
## own reading -- human line 6 "prompt: typing or speaking" reads 1 for the
## freshness window after a send. The language model's answer in 01 needs a
## voice pack, which this build cannot run.

const LiveScript = preload("res://scripts/logic/senses/live.gd")
const HeldActsScript = preload("res://scripts/logic/senses/held_acts.gd")
const PracticeScript = preload("res://scripts/logic/brain/practice.gd")
const SkillStoreScript = preload("res://scripts/logic/journal/skill_store.gd")
const PracticeLogScript = preload("res://scripts/logic/journal/practice_log.gd")
const SensesScript = preload("res://scripts/logic/senses/senses.gd")
const SafeWriteScript = preload("res://scripts/logic/journal/safe_write.gd")
const FlyConnectomeScript = preload("res://scripts/logic/brain/fly_connectome.gd")
const IdentityScript = preload("res://scripts/logic/mesh/identity.gd")
const IxLocAdapterScript = preload("res://scripts/logic/senses/adapters/ixloc_adapter.gd")

## The ids of the seam, in the order the screen meets them.
const IDS: PackedStringArray = [
	"allow_all", "teach_start", "teach_pause", "teach_resume", "teach_finish",
	"teach_save", "teach_discard", "learn_start", "learn_done", "learn_skip",
	"mesh_start", "link_request", "share_send", "share_keep", "share_refuse",
	"download", "setting_set", "prompt", "leave", "open_settings",
]

const MIC_PERMISSION: String = "android.permission.RECORD_AUDIO"
const PLACE_PERMISSION: String = "android.permission.ACCESS_COARSE_LOCATION"
## (B3) THE PERMISSIONS THAT RAISE A DIALOG IN THIS BUILD, sense -> permission:
## exactly the dangerous permissions of the merged manifest (held to
## tests/android/test_android_manifest.gd's readers by test_allow_all.gd).
## Nearby devices joins in step B6, the camera in B11, notifications in B13.
const DECLARED: Dictionary = {"sound": MIC_PERMISSION, "place": PLACE_PERMISSION}
## The Allow all card's words (intent.md section 6): the senses whose readers
## ship in this build, then the microphone's rule. "Hexys near" joins in step
## B6, the camera's words in B11.
const CARD_SENSES: PackedStringArray = ["motion", "compass", "coarse place"]
const CARD_LINE2: String = "the microphone is used only during a sound skill or a shared act"
const CARD_ACCEPT: String = "Allow all"
const SIGHT_ABSENT: String = "no camera reader in this build (motion in view is not read)"
const PLACE_ABSENT: String = "no coarse place on this device: the ixloc plugin is not here"
const PEOPLE_ABSENT: String = "the mesh is not started (Connect)"
## Not granted, and no Allow all tap of this app on record: whether Android
## asked before is unknown.
const UNKNOWN: String = "unknown: not granted, and no Allow all tap on record (Allow all is on 01)"
const DENIED: String = "denied: open Settings"
const ASKING: String = "asked the OS: Android's dialog is open"
const MIC_CLOSED: String = "closed: the microphone opens only during a sound skill or a shared act"
## A compass bearing older than this is no bearing (the field went quiet).
const COMPASS_FRESH_MS: int = 2000
## (B3, D33) A PLACE is a coarse cell of this many degrees on each axis (about
## 2 km; Android's approximate fix is about 2 km). NOT FROM THE RECORDS: the
## port's choice, owner to confirm. A fix older than PLACE_HOLD_MS is no
## place (Android throttles approximate fixes).
const PLACE_CELL_DEG: float = 0.02
const PLACE_HOLD_MS: int = 900_000

## The ring, held weakly: the ring holds this, and a strong pointer back
## would be a cycle no RefCounted ever frees.
var _ring: WeakRef = null
var live: Node = null
## When the last prompt was sent, on the ring's clock; -1 never.
var _prompt_ms: int = -1
## TEST SEAM (the SensorSource.set_provider pattern): add-on name -> Callable
## (now_ms) -> a reading {value, source} | {absent}. A set provider stands in
## for that add-on's live source; the product never sets one.
var providers: Dictionary = {}

## The OS, as callables (TEST SEAM: a test hands in its own; the product
## keeps these). os_granted() -> PackedStringArray; os_request() -> bool.
var is_android: bool = OS.has_feature("android")
var os_granted: Callable = Callable(OS, "get_granted_permissions")
var os_request: Callable = Callable(OS, "request_permissions")
## The permissions the tap asked for in this process (the record on disk is
## Consents.asked(); this keeps the tap's word when the store cannot write).
var _asked_here: PackedStringArray = PackedStringArray()
## (B3, D34) WHO HOLDS THE MICROPHONE: reason -> true. It opens only while it
## is granted AND something holds it: a sound skill (step B10) or a shared act
## (step B11). Nothing in this build holds it, so it stays closed.
var _mic_holds: Dictionary = {}
## (B3, D33) Coarse place: the ixloc plugin's adapter (null when it could not
## be built), the last fix on the ring's clock, the cells visited.
var place: Object = null
## TEST SEAM: a stand-in for the IxLoc singleton, set before the ring is built.
static var place_override: Object = null
static var places_path: String = "user://places.json"
var _fix: Dictionary = {}
var _visited: Dictionary = {}
var _visited_loaded: bool = false
var _stay_cell: String = ""
var _stay_new: bool = false
## Where the motion frames for the brain were read up to (ring clock); -1 none.
var _halteres_ms: int = -1
## The last compass bearing read, and when (ring clock).
var _compass_deg: float = -1.0
var _compass_ms: int = -1
## The acts the add-ons sense (senses), held on the ring's clock.
var held = HeldActsScript.new()
## The wall clock in unix ms (TEST SEAM: a test hands in its own, on the
## instance or, for what runs while the ring is built, as wall_override).
static var wall_override: Callable = Callable()
var wall_ms: Callable = wall_override if wall_override.is_valid() 	else func() -> int: return Clock.wall_now_ms()
## Where the skills and the practice log live (TEST SEAM: set before the ring
## is built; the product keeps the defaults).
static var skills_path: String = SkillStoreScript.DEFAULT_PATH
static var practice_path: String = PracticeLogScript.DEFAULT_PATH
static var leave_path: String = "user://leave.json"
## The needs snapshot (needs.persist on): written on Leave AND each time a
## receipt's restoration is applied, with the completion ids it already holds.
static var needs_path: String = "user://needs.json"
## completion ids fed in this process (a replay feeds none of them again).
var _fed_here: Dictionary = {}
## completion ids fed whose applied mark did not reach the disk.
var _unmarked: Array = []
var practice = PracticeScript.new()
var skill_store = null
var practice_log = null
## The ring's clock at the last tick (actions arrive between ticks).
var _now_ms: int = -1
## The last sample's frame, for the receipts of acts committed off the tick.
var _frame: Variant = null
## stored skill id -> why it is not in the brain ("" = it is).
var _skill_why: Dictionary = {}
## Needs no add-on in this build can sense the act for, and why.
const UNSENSED: Dictionary = {
	"food": "a meal is not sensed here: a typed check-in is not a sensed act and ixvoice is not in this build",
	"breath": "no breath detector over the microphone in this build",
	"rest": "no light sensor: the clock alone is a timer, not an act",
}


func _init(p_ring: Object) -> void:
	_ring = weakref(p_ring)
	live = LiveScript.new()
	live.name = "HexyLive"
	live.sampled.connect(practice.teach_row)
	_adopt(live)
	skill_store = SkillStoreScript.new(skills_path)
	skill_store.load_records()
	practice_log = PracticeLogScript.new(practice_path)
	for rec in skill_store.records:
		var r: Dictionary = practice.skills.restore((rec as Dictionary).get("columns", []) as Array, int((rec as Dictionary).get("channels", 0)))
		_skill_why[String((rec as Dictionary).id)] = "" if bool(r.ok) else String(r.reason)
	_restore_needs()
	place = IxLocAdapterScript.new(place_override)
	place.bind_deps(func(_k: String) -> bool: return Consents.resolve(Consents.PLACE, true))
	place.fixed.connect(_on_fix)


## The live senses sample in _process and hold the mic player, so they need
## the tree. The ring is built from a scene's _ready (the root is busy), so
## the node is parented deferred; until then the ring's own tick polls it.
static func _adopt(node: Node) -> void:
	var loop: MainLoop = Engine.get_main_loop()
	if not (loop is SceneTree) or (loop as SceneTree).root == null:
		return
	var tree: SceneTree = loop as SceneTree
	var id: int = node.get_instance_id()
	var adopt: Callable = func() -> void:
		var n: Object = instance_from_id(id)
		if n is Node and is_instance_valid(n) and (n as Node).get_parent() == null and tree.root != null:
			tree.root.add_child(n as Node)
	adopt.call_deferred()


## Free what this built. Idempotent.
func close() -> void:
	if place != null and bool(place.is_armed()):
		place.disarm()
	if is_instance_valid(live):
		live.close_mic()
		if live.get_parent() != null:
			live.queue_free()  # its parent may be busy (the app quitting)
		else:
			live.free()
	live = null


## The ring that owns this, or null once it is gone.
func ring() -> Object:
	return _ring.get_ref() as Object if _ring != null else null


# -- the tick -------------------------------------------------------------------

## The six add-on readings for Senses.feed_addons. body is left to Senses.
func readings(now_ms: int) -> Dictionary:
	var out: Dictionary = {
		"sight": {"absent": SIGHT_ABSENT},
		"place": _place_reading(now_ms),
		"people": {"absent": PEOPLE_ABSENT},
	}
	if not _granted("sound"):
		out["sound"] = {"absent": _not_granted_why("sound")}
	elif not mic_held():
		out["sound"] = {"absent": MIC_CLOSED}
	else:
		out["sound"] = live.sound_reading(now_ms) if is_instance_valid(live) else {"absent": "no live senses"}
	if is_instance_valid(live):
		var body: Dictionary = live.body_reading(now_ms)
		if body.has("value"):
			out["body"] = body  # else Senses reads its own (absent with why on a desktop)
	var rr: Object = ring()
	if rr != null and bool(rr.mesh.started):
		out["people"] = {"value": 1.0 if int(rr.mesh.peer_count()) > 0 else 0.0, "source": "lan_mesh"}
	var r: Object = ring()
	var fresh: int = int(r.senses.signal_fresh_ms()) if r != null else SensesScript.SIGNAL_FRESH_MS
	var typed: bool = _prompt_ms >= 0 and now_ms - _prompt_ms <= fresh and now_ms >= _prompt_ms
	out["prompt"] = {"value": 1.0 if typed else 0.0, "source": "prompt"}
	for name in providers:
		var c: Callable = providers[name]
		if c.is_valid():
			out[String(name)] = c.call(now_ms)
	return out


## Called by the ring before the sample: settle the Allow all round, follow
## the grants (the mic open only while granted and held, D34; coarse place
## armed while granted, D33) and poll the live senses on the ring's clock.
func before_sample(now_ms: int) -> void:
	_now_ms = now_ms
	var r: Object = ring()
	if r != null and r.senses != null:
		r.senses.settle_dialog_round(now_ms)  # a round no dialog took the focus from ends
	_follow_place()
	if not is_instance_valid(live):
		return
	var mic: bool = _granted("sound") and mic_held()
	if mic and not live.mic_open():
		live.open_mic()
	elif not mic and live.mic_open():
		live.close_mic()
	live.poll(now_ms)


## (D34) Hold or release the microphone for `reason` (a sound skill, a shared
## act). It opens on the next tick while granted and held by anyone.
func hold_mic(reason: String, on: bool) -> void:
	if on:
		_mic_holds[reason] = true
	else:
		_mic_holds.erase(reason)


func mic_held() -> bool:
	return not _mic_holds.is_empty()


# -- motion and compass, into the brain (B3, D32) -----------------------------------

## Every motion row since the last beat, oldest first, as a halteres Sense for
## the brain (the original's sample_imu): {kind, organ, door, t_ms, t_ns,
## value {accel, gyro_yaw_rate, heading_deg?}}. The yaw rate is the
## gyroscope's y, as the original reads it. Rows with no motion (no sensor)
## give nothing: the brain keeps what it had, nothing is made up. The body
## consent gates it (default on).
func halteres(now_ms: int) -> Array:
	var out: Array = []
	var from: int = _halteres_ms + 1 if _halteres_ms >= 0 else now_ms - 1000
	_halteres_ms = now_ms
	if not is_instance_valid(live) or not Consents.resolve(Consents.BODY, true):
		return out
	for row in live.rows_between(from, now_ms):
		var m: Variant = (row as Dictionary).get("motion")
		if not (m is Array) or (m as Array).size() != 6:
			continue
		var t: int = int((row as Dictionary)["t_ms"])
		var value: Dictionary = {"accel": Vector3(float(m[0]), float(m[1]), float(m[2])), "gyro_yaw_rate": float(m[4])}
		var hd: Variant = (row as Dictionary).get("heading")
		if hd != null:
			value["heading_deg"] = float(hd)
			_compass_deg = float(hd)
			_compass_ms = t
		out.append({"kind": "sense", "organ": "halteres", "door": "imu", "t_ms": t, "t_ns": t * 1_000_000, "value": value})
	return out


## The compass bearing now (degrees clockwise from north) with its source, or
## absent with why: no field read, or none for COMPASS_FRESH_MS.
func compass(now_ms: int) -> Dictionary:
	if _compass_ms < 0:
		return {"absent": "no compass on this device: the magnetometer gave no field"}
	if now_ms - _compass_ms > COMPASS_FRESH_MS:
		return {"absent": "the compass went quiet %.1f s ago" % (float(now_ms - _compass_ms) / 1000.0)}
	return {"value": _compass_deg, "source": "magnetometer+gravity"}


# -- coarse place (B3, D33) -----------------------------------------------------------

## The plugin is on this device (an Android build with ixloc).
func place_reader() -> bool:
	return place != null and bool(place.present())


## Arm the adapter while coarse place is granted and switched on; disarm when
## the grant goes. Only checks: the adapter asks for nothing.
func _follow_place() -> void:
	if not place_reader():
		return
	var want: bool = _granted("place") and Consents.resolve(Consents.PLACE, true)
	if want and not bool(place.is_armed()):
		place.arm(false)
	elif not want and bool(place.is_armed()):
		place.disarm()


## One coarse fix: its cell, and whether this stay is the first in that cell.
## The cell is kept on the phone (places_path); no place leaves it.
func _on_fix(lat: float, lon: float, acc_m: float, _sunrise_h: float, _t_ns: int) -> void:
	var cell: String = "%d:%d" % [int(floor(lat / PLACE_CELL_DEG)), int(floor(lon / PLACE_CELL_DEG))]
	_load_visited()
	if cell != _stay_cell:
		_stay_cell = cell
		_stay_new = not _visited.has(cell)
		if _stay_new:
			_visited[cell] = true
			SafeWriteScript.write_json(places_path, {"cells": _visited.keys()})
	_fix = {"at_ms": _now_ms, "acc_m": acc_m}


func _load_visited() -> void:
	if _visited_loaded:
		return
	_visited_loaded = true
	var got: Dictionary = SafeWriteScript.read_json(places_path)
	if bool(got.get("ok", false)) and got.get("value") is Dictionary and (got["value"] as Dictionary).get("cells") is Array:
		for c in (got["value"] as Dictionary)["cells"]:
			_visited[String(c)] = true


## Line 4: 1 while this stay is the first in its coarse cell, else 0; absent
## with why.
func _place_reading(now_ms: int) -> Dictionary:
	if not place_reader():
		return {"absent": PLACE_ABSENT}
	if not _granted("place"):
		return {"absent": _not_granted_why("place")}
	if not Consents.resolve(Consents.PLACE, true):
		return {"absent": "coarse place is switched off"}
	if _fix.is_empty():
		return {"absent": "no coarse fix yet"}
	if now_ms - int(_fix["at_ms"]) > PLACE_HOLD_MS:
		return {"absent": "the last coarse fix is %d min old" % ((now_ms - int(_fix["at_ms"])) / 60000)}
	return {"value": 1.0 if _stay_new else 0.0, "source": "coarse place"}


## What the place tile reads (no coordinates): new / visited / none.
func place_state(now_ms: int) -> Variant:
	var r: Dictionary = _place_reading(now_ms)
	if not r.has("value"):
		return null
	return {"new": float(r["value"]) >= 0.5, "acc_m": float(_fix.get("acc_m", 0.0))}


## Called by the ring after the sample, before the brain steps: the acts the
## add-ons sensed on this sample, each committed then fed. Returns the
## commits (the tick's `sensed`).
func after_sample(sample: Dictionary, now_ms: int) -> Array:
	var r: Object = ring()
	if r == null:
		return []
	held.hold_s = {"walk": _cfg_int("acts.body_hold_s", 600), "still": _cfg_int("acts.focus_hold_s", 1200)}
	var focused: bool = bool(r.senses.screen_on())
	_frame = sample.get("frame")
	for cid in _unmarked.duplicate():
		if r.journal.mark_applied(cid, now_ms) or bool(r.journal.find(cid).get("applied", false)):
			_unmarked.erase(cid)
	var out: Array = []
	for act in held.step(sample, now_ms, int(wall_ms.call()), focused):
		out.append(commit(act as Dictionary, now_ms))
	if is_instance_valid(live):
		if practice.learn_state(now_ms) != null:  # no scan, no score while nobody practises
			practice.learn_tick(live.rows_between(now_ms - 4000, now_ms), now_ms)
	return out


# -- teach / learn ----------------------------------------------------------------

## The senses the newest live row carries, if it is fresh.
func live_senses() -> Array:
	if not is_instance_valid(live) or live.row_count() == 0:
		return []
	var rows: Array = live.rows_between(_now_ms - PracticeScript.FRESH_MS, _now_ms)
	if rows.is_empty():
		return []
	return PracticeScript.row_senses(rows[rows.size() - 1] as Dictionary)


func _teach_save(name: String) -> Dictionary:
	# A name already taken is refused before the brain encodes anything: the
	# encode is the slow part (seconds on a phone without the native brain).
	if name.strip_edges() != "" and not skill_store.by_name(name).is_empty():
		return {"ok": false, "reason": "'%s' is already a skill" % name.strip_edges()}
	var id: String = "skill-%d-%d" % [int(wall_ms.call()), skill_store.records.size()]
	var r: Dictionary = practice.teach_save(name, id, int(wall_ms.call()))
	if not bool(r.ok):
		return r
	var rec: Dictionary = r.record
	var kept: Dictionary = skill_store.add(rec)
	if not bool(kept.ok):
		practice.teach_unsaved(rec)
		return {"ok": false, "reason": String(kept.reason)}
	practice.teach_saved()
	_skill_why[String(rec.id)] = ""
	return {"ok": true, "reason": String(r.reason), "skill": _skill_row(rec)}


func _learn_start(name: String) -> Dictionary:
	var rec: Dictionary = skill_store.by_name(name)
	if rec.is_empty():
		rec = skill_store.by_id(name)
	if rec.is_empty():
		if skill_store.records.is_empty():
			return {"ok": false, "reason": "nothing taught yet — show me something"}
		return {"ok": false, "reason": "no skill named '%s'" % name}
	return practice.learn_start(rec, live_senses(), _now_ms, int(wall_ms.call()))


## A learn step result; a completion takes the one route (commit, then feed).
func _learned(r: Dictionary) -> Dictionary:
	if not r.has("completion"):
		return r
	var c: Dictionary = r.completion
	var act: Dictionary = {"kind": "sensed", "completion_id": String(c.completion_id),
		"addon": "+".join(PackedStringArray(c.senses)), "source": "skill:%s" % String(c.name),
		"line": int(c.line), "need": String(c.need), "act": "learn:%s" % String(c.name),
		"frame": _frame if _frame is Dictionary else {"place": null, "time": {"t_ms": _now_ms}, "body": null},
		"evidence": {"match": float(c.match), "held_s": float(c.held_s), "steps": int(c.steps)},
		"skill_id": String(c.skill)}
	var committed: Dictionary = {}
	var cooldown_h: int = _cfg_int("learn.skill_cooldown_h", 24)
	var last_at: int = _last_credit_ms(String(c.skill))
	var now_unix: int = Clock.wall_now_ms()
	if last_at >= 0 and now_unix - last_at < cooldown_h * 3_600_000:
		committed = {"ok": false, "fed": false,
			"reason": "%s already restored %s in the last %d h (learn.skill_cooldown_h)" % [String(c.name), String(c.need), cooldown_h]}
	else:
		committed = commit(act, _now_ms)
	practice_log.append({"skill_id": String(c.skill), "skill_name": String(c.name), "sensor_confirmed": int(c.steps),
		"self_reported": false, "elapsed_ms": int(c.to_ms) - int(c.from_ms)})
	var out: Dictionary = r.duplicate()
	out.erase("completion")
	out["completed"] = committed
	if bool(committed.get("fed", false)):
		out["reason"] = String(r.reason) + " · %s restored" % String(c.need)
	else:
		out["reason"] = String(r.reason) + " · not credited: %s" % String(committed.get("reason", ""))
	return out


## When this skill last earned a credited completion (receipt wall clock), or -1.
func _last_credit_ms(skill_id: String) -> int:
	var r: Object = ring()
	if r == null:
		return -1
	for i in range(r.receipts.records.size() - 1, -1, -1):
		var row: Dictionary = r.receipts.records[i]
		if String(row.get("skill_id", "")) == skill_id and String(row.get("act", "")).begins_with("learn:"):
			return int(row.get("at", -1))
	return -1


func _skill_row(rec: Dictionary) -> Dictionary:
	var why: String = String(_skill_why.get(String(rec.id), ""))
	return {"id": String(rec.id), "name": String(rec.name), "need": String(rec.need), "line": int(rec.line),
		"steps": int(rec.steps), "senses": (rec.get("senses", []) as Array).duplicate(),
		"at_ms": int(rec.get("at_ms", 0)), "available": why == "", "why": why if why != "" else null}


## The saved skills, for the tick (skills and records read the same store).
func skill_rows() -> Array:
	if _rows_cache_n != skill_store.records.size() or _rows_dirty:
		_rows_cache = []
		for rec in skill_store.records:
			_rows_cache.append(_skill_row(rec as Dictionary))
		_rows_cache_n = skill_store.records.size()
		_rows_dirty = false
	return _rows_cache.duplicate(true)


## skill_rows() rebuilt only when the store changed.
var _rows_cache: Array = []
var _rows_cache_n: int = -1
var _rows_dirty: bool = true


## THE ONE COMPLETION ROUTE: commit the sensed act, then feed it once.
## {ok, reason, completion_id, receipt?, fed?}.
func commit(act: Dictionary, now_ms: int) -> Dictionary:
	var r: Object = ring()
	if r == null:
		return {"ok": false, "reason": "the ring is gone"}
	var line: int = int(act.get("line", 0))
	var attested: bool = bool(act.get("attested", false))
	var feeds: bool = bool(act.get("feeds", true))
	if line == 6 and not attested and feeds:
		return {"ok": false, "reason": "the connection need is restored only by another Hexy (attested)",
			"completion_id": String(act.get("completion_id", ""))}
	var row: Dictionary = act.duplicate(true)
	row.erase("feeds")
	if feeds:
		row["restore"] = {"line": line, "strength": _cfg_float("acts.feed_strength", 0.25)}
	var signed: Dictionary = r.journal.sign(row)
	var cid: String = String(act.get("completion_id", ""))
	if not bool(signed.get("ok", false)):
		return {"ok": false, "reason": String(signed.get("reason", "")), "completion_id": cid}
	if bool(signed.get("duplicate", false)):
		return {"ok": false, "reason": "already committed: fed nothing", "completion_id": cid, "duplicate": true}
	if not feeds:
		return {"ok": true, "reason": String(act.get("why_unfed", "committed, nothing fed")), "completion_id": cid,
			"receipt": String(signed.get("event_id", "")), "line": line, "need": String(act.get("need", "")),
			"act": String(act.get("act", "")), "fed": false}
	return _apply(signed, now_ms)


## Apply a committed restoration once, then mark it applied.
func _apply(receipt: Dictionary, now_ms: int) -> Dictionary:
	var r: Object = ring()
	var restore: Dictionary = receipt.get("restore", {}) as Dictionary
	var cid: String = String(receipt.get("completion_id", ""))
	var source: String = "attested" if bool(receipt.get("attested", false)) else String(receipt.get("addon", ""))
	var fed: Dictionary = {"ok": true}
	if _fed_here.has(cid):
		fed = {"ok": true, "again": true}  # already fed in this process: only the mark is missing
	else:
		fed = r.brain.feed(int(restore.get("line", 0)), float(restore.get("strength", 0.0)), source, now_ms)
		if bool(fed.get("ok", false)):
			_fed_here[cid] = true
			_save_needs([cid])
	if bool(fed.get("ok", false)) and not r.journal.mark_applied(cid, now_ms) and not _unmarked.has(cid):
		if not bool(r.journal.find(cid).get("applied", false)):
			_unmarked.append(cid)  # the write failed: retried every tick, never fed again
	return {"ok": bool(fed.get("ok", false)), "reason": "committed and fed" if bool(fed.get("ok", false)) else String(fed.get("reason", "")),
		"completion_id": cid, "receipt": String(receipt.get("event_id", "")), "line": int(restore.get("line", 0)),
		"need": String(receipt.get("need", "")), "act": String(receipt.get("act", "")), "fed": bool(fed.get("ok", false))}


func _cfg_int(key: String, fallback: int) -> int:
	var r: Object = ring()
	if r == null or r.config == null:
		return fallback
	var v: Variant = r.config.call("get_value", key)
	return int(v) if v != null else fallback


func _cfg_float(key: String, fallback: float) -> float:
	var r: Object = ring()
	if r == null or r.config == null:
		return fallback
	var v: Variant = r.config.call("get_value", key)
	return float(v) if v != null else fallback


# -- the mesh ------------------------------------------------------------------------

## THE PERSON STARTED THE MESH (the only caller of Mesh.start).
func user_mesh_start() -> Dictionary:
	var r: Object = ring()
	if r == null:
		return {"ok": false, "reason": "the ring is gone"}
	r.mesh.link_after_ms = _cfg_int("mesh.link_after_s", 10) * 1000
	var id: String = IdentityScript.stable_fabric_id()
	return r.mesh.start(IdentityScript.short_name(id), id)


## Called by the ring after the brain stepped: one beat of the mesh; each new
## link is the connection act, committed (attested) then fed.
func after_step(state: Dictionary, now_ms: int) -> Array:
	var r: Object = ring()
	if r == null or not bool(r.mesh.started):
		return []
	return commit_links(r.mesh.pump(now_ms, state.get("X")), now_ms)


## THE CONNECTION ACT, per link: a receipt keyed "link:<peer install id>:<day>"
## (a restart the same day mints nothing again), at most
## mesh.link_receipts_per_day a day whatever ids are claimed. NOT ATTESTED:
## the peer's id is its beacon's claim and no signature scheme is ported, so
## the receipt is minted with attested = false and feeds nothing -- the
## connection need stays the Character's rule (only an attested source).
func commit_links(links: Array, now_ms: int) -> Array:
	var r: Object = ring()
	var out: Array = []
	var day: String = Clock.the().local_date_of(int(wall_ms.call()))
	var cap: int = _cfg_int("mesh.link_receipts_per_day", 3)
	for link in links:
		var cid: String = "link:%s:%s" % [String(link.id), day]
		if not r.journal.find(cid).is_empty():
			out.append({"ok": false, "reason": "already committed today", "completion_id": cid, "duplicate": true})
			continue
		var today: int = 0
		for row in r.receipts.records:
			if String((row as Dictionary).get("completion_id", "")).begins_with("link:") 					and String((row as Dictionary).get("day", "")) == day:
				today += 1
		if today >= cap:
			out.append({"ok": false, "reason": "%d link receipts today: the cap" % cap, "completion_id": cid})
			continue
		out.append(commit({"kind": "sensed", "completion_id": cid, "day": day,
			"addon": "people", "source": "lan_mesh", "line": 6, "need": "connection",
			"act": "another Hexy near: %s" % String(link.name), "attested": false, "feeds": false,
			"why_unfed": "linked; connection not restored: the peer's id is claimed, not signed (no signature scheme ported)",
			"peer_id": String(link.id),
			"frame": _frame if _frame is Dictionary else {"place": null, "time": {"t_ms": now_ms}, "body": null}}, now_ms))
	return out


func _link_state(peer: String) -> Dictionary:
	var r: Object = ring()
	if r == null or not bool(r.mesh.started):
		return {"ok": false, "reason": "the mesh is not started (Connect)"}
	for p in r.mesh.peers():
		if String(p.id) == peer or String(p.name) == peer:
			if bool(p.linked):
				return {"ok": true, "reason": "linked with %s" % String(p.name), "linked": true}
			return {"ok": false, "reason": "not linked yet: %s near %.0f s of %d" % [String(p.name), float(p.near_s),
				int(r.mesh.link_after_ms) / 1000], "linked": false}
	return {"ok": false, "reason": "no Hexy '%s' near" % peer, "linked": false}


func _share_send(name: String, peer: String) -> Dictionary:
	var r: Object = ring()
	if r == null:
		return {"ok": false, "reason": "the ring is gone"}
	var rec: Dictionary = skill_store.by_name(name)
	if rec.is_empty():
		return {"ok": false, "reason": "no record named '%s'" % name}
	var payload: Dictionary = {}
	for k in ["name", "need", "line", "senses", "channels", "samples", "steps", "step_seconds", "columns"]:
		payload[k] = rec.get(k)
	return r.mesh.send_offer(peer, String(rec.name), payload)


## Why a received skill record is not one this build can hold ("" = fine):
## the channel count must be one the live senses make (body 6, sound 1, both
## 7) and match its senses; the line 1..6 must be its need's line; 1..16
## steps. So no remote record makes this brain load a pack for an arbitrary
## contract.
static func _invalid_skill(rec: Dictionary) -> String:
	var senses: Array = rec.get("senses", []) as Array if rec.get("senses") is Array else []
	for x in senses:
		if not (String(x) in ["body", "sound"]):
			return "unknown sense '%s'" % str(x)
	var channels: int = int(rec.get("channels", 0))
	if not (channels in [1, 6, 7]) or channels != PracticeScript.channels_of(senses):
		return "channels %d do not match senses %s" % [channels, str(senses)]
	var line: int = int(rec.get("line", 0))
	if line < 1 or line > 6 or PracticeScript.need_line(String(rec.get("need", ""))) != line:
		return "need '%s' is not line %d" % [String(rec.get("need", "")), line]
	var steps: int = int(rec.get("steps", 0))
	if steps < 1 or steps > 16:
		return "%d steps" % steps
	return ""


func _share_keep(tid: String) -> Dictionary:
	var r: Object = ring()
	if r == null:
		return {"ok": false, "reason": "the ring is gone"}
	var inc: Dictionary = r.mesh.incoming(tid)
	if inc.is_empty():
		return {"ok": false, "reason": "no such incoming item"}
	if String(inc.state) != "offered":
		return {"ok": false, "reason": "already %s" % String(inc.state)}
	var got: Dictionary = inc.get("record", {}) as Dictionary
	var name: String = String(got.get("name", inc.item))
	if not skill_store.by_name(name).is_empty():
		name = "%s from %s" % [name, String(inc.from_name)]
	var id: String = "skill-%d-in-%d" % [int(wall_ms.call()), skill_store.records.size()]
	var columns: Array = []
	for c in got.get("columns", []):
		var col: Dictionary = (c as Dictionary).duplicate(true)
		var k: int = columns.size()
		col["skill_id"] = "%s#%d" % [id, k]
		columns.append(col)
	var rec: Dictionary = {"id": id, "name": name, "need": String(got.get("need", "")), "line": int(got.get("line", 0)),
		"senses": got.get("senses", []), "channels": int(got.get("channels", 0)), "samples": int(got.get("samples", 0)),
		"steps": int(got.get("steps", 0)), "step_seconds": got.get("step_seconds", []), "at_ms": int(wall_ms.call()),
		"columns": columns, "from": String(inc.from_name)}
	var bad: String = _invalid_skill(rec)
	if bad != "" or columns.size() != int(rec.steps):
		return {"ok": false, "reason": "cannot keep it: %s" % (bad if bad != "" else "its steps and columns disagree")}
	var restored: Dictionary = practice.skills.restore(columns, int(rec.channels))
	if not bool(restored.ok):
		return {"ok": false, "reason": "this brain cannot hold it: %s" % String(restored.reason)}
	var kept: Dictionary = skill_store.add(rec)
	if not bool(kept.ok):
		practice.skills.forget(id, int(rec.steps), int(rec.channels))
		return {"ok": false, "reason": String(kept.reason)}
	_skill_why[id] = ""
	var answered: Dictionary = r.mesh.answer(tid, "kept")
	return {"ok": true, "reason": "kept %s from %s" % [name, String(inc.from_name)], "skill": _skill_row(rec),
		"answered": bool(answered.ok)}


# -- the prompt ----------------------------------------------------------------------

func _prompt(text: String) -> Dictionary:
	var t: String = text.strip_edges()
	if t == "":
		return {"ok": false, "reason": "nothing to send: the prompt is empty"}
	_prompt_ms = _now_ms
	return {"ok": true, "reason": "heard", "line": "Hexy · heard: %s" % t}


# -- packs ---------------------------------------------------------------------------

func _download(pack: String) -> Dictionary:
	match pack:
		"voice":
			return {"ok": false, "reason": "not built: download voice -- no URL for the voice pack in the records or the frozen app, and the native voice plugin (ixmnn) is not in this build"}
		"brain":
			return {"ok": false, "reason": "not built: download brain -- no URL for the brain pack (%s) in the records or the frozen app" % FlyConnectomeScript.PACK_DIR_NAME}
	return {"ok": false, "reason": "no such pack '%s' (voice, brain)" % pack}


## {voice, brain -> state}: "present" or "absent: why". Read, never fetched.
func packs() -> Dictionary:
	if not _packs.is_empty() and _now_ms >= 0 and _now_ms - _packs_ms < PACKS_EVERY_MS:
		return _packs.duplicate()
	_packs = _read_packs()
	_packs_ms = _now_ms
	return _packs.duplicate()


## packs() is re-read every PACKS_EVERY_MS of the ring's clock or after an action.
const PACKS_EVERY_MS: int = 5000
var _packs: Dictionary = {}
var _packs_ms: int = -1


func _read_packs() -> Dictionary:
	var r: Object = ring()
	var voice: String = "absent: no voice runtime"
	if r != null and r.mnn != null and is_instance_valid(r.mnn):
		var why: String = String(r.mnn.why_unavailable())
		if why == "":
			voice = "present"
		elif why == "plugin":
			voice = "absent: the native voice plugin (ixmnn) is not in this build"
		else:
			voice = "absent: no voice pack on this device (%s); no download in this build" % why
	var dir: String = FlyConnectomeScript.resolve_pack_dir()
	var brain: String = "present" if dir != "" else "absent: no %s on this device; no download in this build" % FlyConnectomeScript.PACK_DIR_NAME
	return {"voice": voice, "brain": brain}


# -- settings, leave, the needs -----------------------------------------------------

func _setting_set(key: String, value: Variant) -> Dictionary:
	var r: Object = ring()
	if r == null or r.config == null:
		return {"ok": false, "reason": "no config drawer"}
	if (r.config.call("row", key) as Dictionary).is_empty():
		return {"ok": false, "reason": "no such setting '%s'" % key}
	if value == null:
		return {"ok": false, "reason": "no value for '%s'" % key}
	r.config.call("set_value", key, value)
	var now: Variant = r.config.call("get_value", key)
	return {"ok": true, "reason": "%s = %s" % [key, str(now)], "key": key, "value": now}


func _persist_needs() -> bool:
	var r: Object = ring()
	if r == null or r.config == null:
		return false
	return bool(r.config.call("get_value", "needs.persist"))


func _leave() -> Dictionary:
	var r: Object = ring()
	if r == null:
		return {"ok": false, "reason": "the ring is gone"}
	var last: Dictionary = r.last_tick if r.get("last_tick") is Dictionary else {}
	_save_needs([])
	var doc: Dictionary = {
		"at_ms": int(wall_ms.call()),
		"H": last.get("H"), "X": last.get("X"), "d": last.get("d"),
		"H_why": null if last.get("H") != null else "absent at leave: " + _absent_lines(last),
		"X_why": null if last.get("X") != null else "no character",
		"needs": null, "needs_why": "needs are not persisted (needs.persist is off)",
	}
	var ch: Object = r.brain.character if r.brain != null else null
	if _persist_needs() and ch != null:
		doc["needs"] = ch.to_dict()
		doc["needs_why"] = null
	if r.config != null:
		r.config.call("save")
	var ok: bool = bool(SafeWriteScript.write_json(leave_path, doc))
	if not ok:
		return {"ok": false, "reason": "could not write what leaving saves: unsaved", "saved": doc}
	var parts: PackedStringArray = PackedStringArray()
	parts.append("H %s" % (str(doc.H) if doc.H != null else "absent"))
	parts.append("X %s" % (str(doc.X) if doc.X != null else "absent"))
	parts.append("needs" if doc.needs != null else "needs not kept")
	parts.append("settings")
	return {"ok": true, "reason": "saved: " + " · ".join(parts), "saved": doc}


static func _absent_lines(tick: Dictionary) -> String:
	var why: Array = tick.get("human_why", []) as Array
	var names: PackedStringArray = PackedStringArray()
	for i in range(why.size()):
		if why[i] != null:
			names.append(SensesScript.ADDON_LINES[i])
	return ", ".join(names) if not names.is_empty() else "no tick yet"


## On launch, with needs.persist on: the needs left last time, decayed for
## the wall-clock time away, then any committed restoration never applied.
func _restore_needs() -> void:
	var r: Object = ring()
	if r == null or not _persist_needs():
		return
	var ch: Object = r.brain.character if r.brain != null else null
	if ch == null:
		return
	var held: Array = []
	var got: Dictionary = SafeWriteScript.read_json(needs_path)
	if bool(got.get("ok", false)) and got.get("value") is Dictionary:
		var doc: Dictionary = got["value"]
		held = doc.get("applied", []) as Array if doc.get("applied") is Array else []
		if doc.get("needs") is Dictionary:
			var needs: Dictionary = (doc["needs"] as Dictionary).duplicate(true)
			needs["last_tick_ms"] = -1
			ch.from_dict(needs)
			var away: int = maxi(0, int(wall_ms.call()) - int(doc.get("at_ms", 0)))
			ch.tick(0)
			ch.tick(away)
			ch.rebase_clock()  # the ring's first tick sets the clock; decay continues from there
	_held_applied = held
	for row in r.journal.pending():
		var cid: String = String((row as Dictionary).get("completion_id", ""))
		if held.has(cid):
			r.journal.mark_applied(cid, 0)  # already in the restored needs: only the mark was lost
		else:
			_apply(row as Dictionary, 0)
	ch.rebase_clock()


## completion ids the restored snapshot already held.
var _held_applied: Array = []


## With needs.persist on: the six needs now, the wall clock, and the newest
## completion ids they include. One SafeWrite; a failure is not fatal (the
## receipt row still says applied or not).
func _save_needs(new_ids: Array) -> bool:
	var r: Object = ring()
	if r == null or not _persist_needs() or r.brain == null or r.brain.character == null:
		return false
	for cid in new_ids:
		if not _held_applied.has(cid):
			_held_applied.append(cid)
	while _held_applied.size() > 128:
		_held_applied.pop_front()
	return bool(SafeWriteScript.write_json(needs_path, {"at_ms": int(wall_ms.call()),
		"needs": r.brain.character.to_dict(), "applied": _held_applied}))


# -- permissions -----------------------------------------------------------------

## The permissions the OS holds granted now (read fresh: an answer given
## while the app was paused is seen on the next read).
func _os_granted() -> PackedStringArray:
	var got: Variant = os_granted.call() if os_granted.is_valid() else PackedStringArray()
	return PackedStringArray(got) if (got is PackedStringArray or got is Array) else PackedStringArray()


## The permissions Allow all has asked for: the record on disk and this
## process's taps.
func asked() -> PackedStringArray:
	var out: PackedStringArray = Consents.asked()
	for p in _asked_here:
		if not out.has(p):
			out.append(p)
	return out


## A declared sense's grant: the OS's word on Android; elsewhere (no
## permission system) the person's tap.
func _granted(sense: String) -> bool:
	if not DECLARED.has(sense):
		return false
	var perm: String = String(DECLARED[sense])
	if is_android:
		return _os_granted().has(perm)
	return asked().has(perm)


## The microphone grant (kept for its readers).
func _mic_granted() -> bool:
	return _granted("sound")


## Why a declared sense reads nothing while not granted: unknown (no Allow all
## tap on record: the card on 01), asked with the dialogs still up (never a
## denial the person has not given), or asked and not granted (denied or
## blocked: open Settings).
func _not_granted_why(sense: String) -> String:
	if not asked().has(String(DECLARED.get(sense, ""))):
		return UNKNOWN
	return ASKING if _round_open() else DENIED


## The Allow all round's dialogs are up (Senses.open_dialog_round).
func _round_open() -> bool:
	var r: Object = ring()
	return r != null and r.senses != null and bool(r.senses.dialog_round_open())


## What the OS (or, off Android, the person) actually granted, per sense:
## true / false, or null for a sense with no reader here.
func grants() -> Dictionary:
	var r: Object = ring()
	var motion: bool = bool(r.has_motion_sensors) if r != null else false
	return {
		"sight": null,
		"place": _granted("place") if place_reader() else null,
		"sound": _granted("sound"),
		"body": true if motion else null,
		"people": true,
		"prompt": true,
	}


## Each sense's permission state, as 02's tiles and 08's rows name it:
## "granted", "denied" (this app's Allow all asked, not granted: denied or
## blocked), "asked" (the dialogs are still up), "unknown" (not granted, no
## Allow all tap on record: what Android did before is not known here),
## "no reader" (none in this build or on this device), "built in" (no
## permission: motion and compass, the prompt, the mesh until step B6).
func permissions() -> Dictionary:
	var r: Object = ring()
	var motion: bool = bool(r.has_motion_sensors) if r != null else false
	var out: Dictionary = {"sight": "no reader", "body": "built in" if motion else "no reader",
		"people": "built in", "prompt": "built in"}
	for sense in DECLARED:
		if sense == "place" and not place_reader():
			out[sense] = "no reader"
		elif _granted(sense):
			out[sense] = "granted"
		elif not asked().has(String(DECLARED[sense])):
			out[sense] = "unknown"
		else:
			out[sense] = "asked" if _round_open() else "denied"
	return out


## The declared permissions not granted with no Allow all tap of this app on
## record: while any is, Allow all is due on 01.
func not_on_record() -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()
	var had: PackedStringArray = asked()
	for sense in DECLARED:
		var perm: String = String(DECLARED[sense])
		if not had.has(perm) and not _granted(sense):
			out.append(perm)
	return out


## 01's one card: due while a permission is not granted and no Allow all tap
## is on record for it; its words name the senses whose readers ship in this
## build (intent.md section 6).
func allow_all_card() -> Dictionary:
	var unasked: PackedStringArray = not_on_record()
	return {"due": not unasked.is_empty(), "text": "Let Hexy sense: " + ", ".join(CARD_SENSES),
		"line2": CARD_LINE2, "accept": CARD_ACCEPT, "not_on_record": unasked}


## THE ONE REQUESTER (see the header). One OS request for every declared
## permission not granted yet; every sense consent saved on; the asked record
## written; the dialogs' round opened (a blink, not leaving).
func _allow_all() -> Dictionary:
	var r: Object = ring()
	var missing: PackedStringArray = PackedStringArray()
	for sense in DECLARED:
		if not _granted(sense):
			missing.append(String(sense))
	var asked_now: PackedStringArray = PackedStringArray()
	if is_android and not missing.is_empty():
		asked_now = missing
		if r != null and r.senses != null:
			var waiting: PackedStringArray = PackedStringArray()
			for sense in missing:
				waiting.append(String(DECLARED[sense]))
			r.senses.open_dialog_round(_now_ms, waiting)  # until each has its answer
		if os_request.is_valid():
			os_request.call()
	var saved: bool = true
	for k in Consents.KEYS:
		saved = Consents.remember(String(k), true) and saved
	var perms: PackedStringArray = PackedStringArray(DECLARED.values())
	saved = Consents.remember_asked(perms) and saved
	for p in perms:
		if not _asked_here.has(p):
			_asked_here.append(p)
	_follow_place()
	var g: Dictionary = grants()
	var pending: PackedStringArray = PackedStringArray()
	for sense in DECLARED:
		if is_android and g.get(sense) == false:
			pending.append(String(sense))
	var names: PackedStringArray = PackedStringArray()
	for sense in asked_now:
		names.append({"sound": "the microphone", "place": "coarse place"}.get(sense, sense))
	var reason: String = ("asked the OS for %s; Android answers in its own dialogs" % " and ".join(names)) if not asked_now.is_empty() \
		else ("already granted" if is_android else "no permission system on this platform: allowed by your tap")
	return {"ok": true, "reason": reason, "asked": asked_now, "pending": pending, "grants": g,
		"consents_saved": saved, "absent": ["sight"]}


## 02 / 08: a denied tile's tap. Android's page for this app (IxLoc's native
## door); asks nothing.
func _open_settings() -> Dictionary:
	var plugin: Object = place.plugin() if place_reader() else null
	if plugin == null:
		return {"ok": false, "reason": DENIED + " -- no native door to Android's settings on this device"}
	var opened: Variant = plugin.call("open_settings")
	return {"ok": opened == true, "reason": DENIED + (" -- Android's page for Hexy is open" if opened == true else " -- Android did not open it")}


# -- the seam -------------------------------------------------------------------

func act(id: String, args: Dictionary = {}) -> Dictionary:
	if not IDS.has(id):
		return {"ok": false, "reason": "not built: %s" % id}
	_packs = {}  # an action may change what is on the device
	_rows_dirty = true
	match id:
		"allow_all":
			return _allow_all()
		"teach_start":
			return practice.teach_start(String(args.get("need", "")), live_senses(), args.get("senses", []) as Array, _now_ms)
		"teach_pause":
			return practice.teach_pause(_now_ms)
		"teach_resume":
			return practice.teach_resume(_now_ms)
		"teach_finish":
			return practice.teach_finish(_now_ms)
		"teach_save":
			return _teach_save(String(args.get("name", "")))
		"teach_discard":
			return practice.teach_discard()
		"learn_start":
			return _learn_start(String(args.get("skill", "")))
		"learn_done":
			return _learned(practice.learn_done(_now_ms))
		"learn_skip":
			return _learned(practice.learn_skip(_now_ms))
		"setting_set":
			return _setting_set(String(args.get("key", "")), args.get("value"))
		"download":
			return _download(String(args.get("pack", "")))
		"prompt":
			return _prompt(String(args.get("text", "")))
		"mesh_start":
			return user_mesh_start()
		"link_request":
			return _link_state(String(args.get("peer", "")))
		"share_send":
			return _share_send(String(args.get("record", "")), String(args.get("peer", "")))
		"share_keep":
			return _share_keep(String(args.get("event", "")))
		"share_refuse":
			var r: Object = ring()
			return r.mesh.answer(String(args.get("event", "")), "refused") if r != null else {"ok": false, "reason": "the ring is gone"}
		"leave":
			return _leave()
		"open_settings":
			return _open_settings()
	return {"ok": false, "reason": "not built: %s" % id}
