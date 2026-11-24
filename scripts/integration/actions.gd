extends RefCounted
const Spine = preload("res://scripts/logic/floor/spine.gd")
## (s7 actions) THE ACTIONS: what a person does, and the real backends behind
## it. Owned by the ring (scripts/integration/ring.gd), which builds it after the techs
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
##             sound learn and practice hold it until stopped or left
##   3 body    movement over the last second of 16 Hz motion rows
##             (LiveSenses.body_reading); with none, Senses' own filter
##   4 place   coarse place (D33) from the ixloc plugin (IxLocAdapter, armed
##             while granted): 1 while this stay is the first in its coarse
##             cell (a place never visited), 0 in a cell visited before;
##             absent with no plugin on this device, no grant or no fix
##   5 people  Hexys linked over the mesh (Nearby, no router), which starts
##             by itself; absent with why while it cannot run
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
## the microphone, coarse place, the camera, the mesh's and (sf5) the step
## sensor's physical activity in this build);
## Android shows its own dialog per permission group, back to back. The tap
## also saves every sense consent on (Consents) and records the permissions it asked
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
## the add-ons sensed (walk -> arousal, observed night -> calm;
## its header has the rules and what is NOT sensed). Each act is committed
## FIRST -- Journal.sign: one receipt, a stable completion_id, its parents,
## its act, source and wall time -- and only then queued once (Brain.feed) and
## marked applied. A duplicate completion feeds nothing. Nothing else ever
## feeds a line from here: not a tap, not a prompt, not a timer, not a typed
## act (the seam has no "feed" id at all).
##
## LEARN / TEACH (slice 4; the loops are brain's practice.gd, its header has
## the rules). The live rows reach a recording through LiveSenses.sampled;
## learn_record_save hands the brain's step columns to the journal (SkillStore,
## user://skills.json) and the draft is done only once the row is on disk;
## a launch restores every stored skill into the brain (same pack, or the
## skill reads unavailable with why). A teach completion -- every step passed,
## none skipped -- takes the one completion route (commit, then feed the
## reward cells) and is written to the practice log (sensor_confirmed).
##
## SETTINGS AND LEAVE (slice 5). setting_set writes one key of the config
## drawer (clamped by its schema; an unknown key is refused) and the drawer
## persists itself. leave (states[n=8].face "Leave: saves H and X as the next
## before"; AC-S12 "leave with H and X saved") writes user://leave.json: H and
## X as they are now -- a figure, or null with why (design review: an absent
## H is saved as absent, never synthesised) -- d, the wall clock, and the
## drawer. Cell levels restart at rest; old need snapshots are never read.
##
## MESH (slice 6, b6w; the facade's header in scripts/logic/mesh/mesh.gd has
## the protocol). NO TAP OPENS IT (D37): _follow_mesh starts it once, on the
## ring's first tick, when the permissions Nearby needs on this phone
## (mesh.needs(): the Nearby devices group from Android 12, precise location
## on Android 10 and 11) are on record -- granted, or asked by an Allow all
## tap -- and otherwise right after the Allow all tap (the plugin waits for
## the grant and starts by itself on its answer). A start that is refused (no
## plugin, the wrong version) reads absent with the facade's why and is not
## tried again until the next Allow all tap: never in a loop. mesh_view() is
## what the tick and the screen read: on, waiting (the dialogs are up),
## absent and why, and whether the reason is a permission (05's one handle is
## then the same Allow all request). Then: people (human line 5) reads 1
## while any Hexy is linked, else 0; a Hexy linked directly for
## mesh.link_after_s links by itself (AC-S06) and that link is the
## connection act the mesh add-on sensed -- see commit_links: a receipt per
## peer per day, capped, keyed by the peer's key id and naming mine, NOT
## attested and so NOT fed. share_send offers a saved
## skill to a linked Hexy for legacy screen callers. share_keep refuses the
## unpaid import: receiving uses the confirmed one-coin skill exchange.
## share_refuse applies nothing. An exchange mints no receipt.
##
## PACKS. download {pack} routes to Packs.download_requested, the only
## network entry point. `packs` reads each pack's real state on this device.
##
## PROMPT (slice 8; interface interactions "type + send": chat line
## 'Hexy · heard: {text}'; send disabled while empty). An acknowledgement
## only: the text is not stored, is never an act and feeds nothing (AC-ECO1:
## a typed act mints nothing). The one thing it moves is the prompt add-on's
## own reading -- human line 6 "prompt: typing or speaking" reads 1 for the
## freshness window after a send. The language model's answer in 01 needs a
## voice pack, which this build cannot run.

## (f5) A changed conversation wakes the screen without waiting for the ring tick.
signal chat_changed(lines: Array)

const MotionSeamScript = preload("res://scripts/logic/senses/motion_seam.gd")
const LiveScript = preload("res://scripts/logic/senses/live.gd")
const HeldActsScript = preload("res://scripts/logic/senses/held_acts.gd")
const PracticeScript = preload("res://scripts/logic/brain/practice.gd")
const SkillStoreScript = preload("res://scripts/logic/journal/skill_store.gd")
const SocialScript = preload("res://scripts/logic/journal/social_skill.gd")
const PracticeLogScript = preload("res://scripts/logic/journal/practice_log.gd")
const SensesScript = preload("res://scripts/logic/senses/senses.gd")
const SafeWriteScript = preload("res://scripts/logic/journal/safe_write.gd")
const FlyConnectomeScript = preload("res://scripts/logic/brain/fly_connectome.gd")
const IdentityScript = preload("res://scripts/logic/mesh/identity.gd")
const IxLocAdapterScript = preload("res://scripts/logic/senses/adapters/ixloc_adapter.gd")
const MatchWishScript = preload("res://scripts/logic/mesh/match_wish.gd")
const CornersScript = preload("res://scripts/logic/journal/corners.gd")
const HabitsScript = preload("res://scripts/logic/journal/habits.gd")
const ReplyRateScript = preload("res://scripts/logic/voice/reply_rate.gd")
const ProofScript = preload("res://scripts/logic/floor/proof.gd")
const NearSilentScript = preload("res://scripts/logic/senses/near_silent.gd")
## (gd6, build 759) the proximity that gives no event while the light says covered
var near_quiet = NearSilentScript.new()
const NEAR_SILENT_SAID: String = "near gives no events on this phone: cover is read from light"
const BodyLiveScript = preload("res://scripts/integration/body_live.gd")
## (port batch 3) ix64-hexy scripts/brain/ambient_sense.gd, verbatim: how the phone was carried.
const AmbientSenseScript = preload("res://scripts/logic/brain/ambient_sense.gd")
const ReadersScript = preload("res://scripts/logic/senses/readers.gd")
## (gd6) the together coin (two phones, the same skill) and the rules' daily coach
const TogetherSkillScript = preload("res://scripts/integration/together_skill.gd")
const CoachScript = preload("res://scripts/logic/journal/coach.gd")

## The ids of the seam, in the order the screen meets them.
const IDS: PackedStringArray = Spine.ACT_IDS

const MIC_PERMISSION: String = Spine.SENSES.sound.permission
const PLACE_PERMISSION: String = Spine.SENSES.place.permission
## The camera (sense sight): declared by the ixbody plugin, asked by this one
## request like the rest. The original asked it on its own when vision consent
## was switched on (IxBodyAdapter.request_permission, OS.request_permission);
## here nothing but Allow all asks (tests/integration/test_single_requester.gd).
const CAMERA_PERMISSION: String = Spine.SENSES.sight.permission
## (B3) THE PERMISSIONS THAT RAISE A DIALOG IN THIS BUILD, sense -> permission:
## exactly the dangerous permissions of the merged manifest (held to
## tests/android/test_android_manifest.gd's readers by test_allow_all.gd).
## (b6w) The mesh's (key "mesh_*", sense people), each asked only where
## Nearby needs it on this phone (mesh.needs()): the Nearby devices group from
## Android 12 (NEARBY_WIFI_DEVICES from 13; below 13 it is no runtime
## permission and its tile never reads denied), precise location on Android
## 10 and 11 only (declared with maxSdkVersion 30: for linking, no place is
## read from it). (pv1) The camera is the plugin ixbody's: sense sight, one row
## here, one tile (a refused camera reads "denied: open Settings"). Notifications
## join in B13.
const DECLARED: Dictionary = {Spine.SENSE_SOUND: MIC_PERMISSION, Spine.SENSE_PLACE: PLACE_PERMISSION,
	Spine.SENSE_SIGHT: CAMERA_PERMISSION,
	"notifications": "android.permission.POST_NOTIFICATIONS",
	"mesh_advertise": "android.permission.BLUETOOTH_ADVERTISE",
	"mesh_connect": "android.permission.BLUETOOTH_CONNECT",
	"mesh_scan": "android.permission.BLUETOOTH_SCAN",
	"mesh_wifi": "android.permission.NEARBY_WIFI_DEVICES",
	"mesh_fine": "android.permission.ACCESS_FINE_LOCATION",
	# (sf5) the phone's own step detector (ixmnn step_events); a runtime
	# permission from Android 10, asked there only (_needed)
	"steps": "android.permission.ACTIVITY_RECOGNITION"}
## The Allow all card's words (intent.md section 6): the senses whose readers
## ship in this build (in the order of the six lines: sight, body, place,
## people), then the microphone's rule.
const CARD_SENSES: PackedStringArray = ["camera", "motion", "compass", "coarse place", "Hexys near"]
const CARD_LINE2: String = "the microphone is used only during a sound skill or a shared act"
const CARD_ACCEPT: String = "Allow all"
const SIGHT_ABSENT: String = "no camera reader in this build (motion in view is not read)"
const PLACE_ABSENT: String = "no coarse place on this device: the ixloc plugin is not here"
## (b6w) The mesh's why on a device with no Nearby (the facade's own word).
const PEOPLE_ABSENT: String = "no Nearby on this device"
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
## (B13 slice 2) The Live trace was left off screen: the next on-screen read starts it afresh.
var _live_was_off: bool = false
## TEST SEAM (the SensorSource.set_provider pattern): add-on name -> Callable
## (now_ms) -> a reading {value, source} | {absent}. A set provider stands in
## for that add-on's live source; the product never sets one.
var providers: Dictionary = {}

## The OS, as callables (TEST SEAM: a test hands in its own; the product
## keeps these). os_granted() -> PackedStringArray; os_request() -> bool.
var is_android: bool = OS.has_feature("android")
var os_granted: Callable = Callable(OS, "get_granted_permissions")
var os_request: Callable = Callable(OS, "request_permissions")
## (gd6, build 750) one permission, by name (the loc card's precise place), from _allow_all only.
var os_request_one: Callable = Callable(OS, "request_permission")
## The permissions the tap asked for in this process (the record on disk is
## Consents.asked(); this keeps the tap's word when the store cannot write).
var _asked_here: PackedStringArray = PackedStringArray()
## (B3, D34) WHO HOLDS THE MICROPHONE: reason -> true. It opens only while it
## is granted AND something holds it: a sound skill (step B10) or a shared act
## (step B11). Sound learn and practice each own a hold.
var _mic_holds: Dictionary = {}
## (B3, D33) Coarse place: the ixloc plugin's adapter (null when it could not
## be built), the last fix on the ring's clock, the cells visited.
var place: Object = null
## TEST SEAM: a stand-in for the IxLoc singleton, set before the ring is built.
static var place_override: Object = null
## (lb1) Live's body sense: the front camera's posture and mood (body_live.gd).
var body: Object = null
## (port batch 3) AMBIENT EVIDENCE, as ix64-hexy's creature organ runs it (creature_organ.gd
## bind / _creature_tick): one sample a second off the accelerometer (no plugin, no
## permission) and whether the app is on screen; each closed ten-minute window's evidence
## goes through the one feed door, here the brain's (brain.feed -> character.stimulate),
## whose cells' levels are the Hexy dial. Proof: hexy proof: live_ambient ...
var ambient: RefCounted = AmbientSenseScript.new()
var _ambient_ms: int = -1
var _ambient_proof_ms: int = -1
const AMBIENT_EVERY_MS: int = 1000
const AMBIENT_PROOF_MS: int = 60_000
static var places_path: String = "user://places.json"
var _fix: Dictionary = {}
var _visited: Dictionary = {}
var _visited_loaded: bool = false
var _fed_stays: Dictionary = {}
var _place_feed_ids: Dictionary = {}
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
## Legacy path retained for callers migrating their test/profile paths; never read or written.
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
var corners: Array = []
var _corners_path: String = ""
var _previous_act_day: Variant = null
var habit_days: int = 3
var _line_was_open: Array = [false, false, false, false, false, false]
var _line_closed: Array = [false, false, false, false, false, false]
var reply_rate = ReplyRateScript.new()
## Set only by a real sensor oracle owner; this build holds none at startup.
var _reply_path: String = ""
## (t9) Teach: the once-a-day rule has been told on the screen (kept beside the receipts), and
## the last "teach_match" proof line (printed again only when the score or the hold moved).
var _teach_told: Variant = null
var _teach_match_said: String = ""
var _match_retry_ms: int = -1
var _habits_cache: Variant = null


func _init(p_ring: Object) -> void:
	_ring = weakref(p_ring)
	_corners_path = String(p_ring.receipts.path) + ".corners.json"
	_reply_path = String(p_ring.receipts.path) + ".reply_rate.json"
	var saved_corners: Dictionary = SafeWriteScript.read_json(_corners_path)
	if saved_corners.get("value") is Dictionary:
		var doc: Dictionary = saved_corners.value
		if doc.get("corners") is Array:
			corners = CornersScript.born(doc.corners, false)
		if (doc.get("habit_days") is int or doc.get("habit_days") is float) and int(doc.habit_days) >= 1 and int(doc.habit_days) <= 8:
			habit_days = int(doc.habit_days)
		if doc.get("auto_chat") is bool:
			auto_chat = bool(doc.auto_chat)
		if doc.get("previous_act_day") is int or doc.get("previous_act_day") is float:
			_previous_act_day = int(doc.previous_act_day)
		if doc.get("line_was_open") is Array and (doc.line_was_open as Array).size() == 6:
			_line_was_open = (doc.line_was_open as Array).duplicate()
		if doc.get("line_closed") is Array and (doc.line_closed as Array).size() == 6:
			_line_closed = (doc.line_closed as Array).duplicate()
	var saved_reply: Dictionary = SafeWriteScript.read_json(_reply_path)
	if saved_reply.get("value") is Dictionary:
		reply_rate.load_state(_whole_reply(saved_reply.value))
	history = p_ring.history
	live = LiveScript.new()
	live.name = "HexyLive"
	live.sampled.connect(practice.learn_row)
	_adopt(live)
	skill_store = SkillStoreScript.new(skills_path)
	skill_store.load_records()
	practice_log = PracticeLogScript.new(practice_path)
	merge_duplicates(true)
	for rec in skill_store.records:
		var r: Dictionary = practice.skills.restore((rec as Dictionary).get("columns", []) as Array, int((rec as Dictionary).get("channels", 0)))
		_skill_why[String((rec as Dictionary).id)] = "" if bool(r.ok) else String(r.reason)

	place = IxLocAdapterScript.new(place_override)
	place.bind_deps(func(_k: String) -> bool: return Consents.resolve(Consents.PLACE, true))
	place.fixed.connect(_on_fix)
	body = BodyLiveScript.new(p_ring.mesh)
	ambient.evidence.connect(_on_ambient)
	# (gd6) the together coin: each recognition told to the Hexys linked directly
	together_skill = TogetherSkillScript.new(p_ring.mesh)
	together_skill.credit = _together_coin
	together_skill.wall_ms = func() -> int: return int(wall_ms.call())
	refresh_habits()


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
	_stop_sound_skills()
	# (wire-a)
	_close_exchanges()
	# (wire-a end)
	_stop_chat()
	if place != null and bool(place.is_armed()):
		place.disarm()
	if body != null:
		body.close()
	if together_skill != null:
		together_skill.close()
	# (gd4) the readers' sources hold this object: let them go (no cycle left at exit)
	readers.sources = {}
	readers.present = {}
	if is_instance_valid(live):
		live.extra_provider = Callable()
		live.close_mic()
		if live.get_parent() != null:
			live.queue_free()  # its parent may be busy (the app quitting)
		else:
			live.free()
	live = null


## The ring that owns this, or null once it is gone.
func ring() -> Object:
	return _ring.get_ref() as Object if _ring != null else null

static func _whole_reply(value: Dictionary) -> Dictionary:
	var out: Dictionary = value.duplicate()
	for key: String in ["v", "pushed", "tapped"]:
		if not (out.get(key) is float or out.get(key) is int) or float(out[key]) != floorf(float(out[key])):
			return {}
		out[key] = int(out[key])
	return out

func card_offered(id: String = "") -> void:
	if reply_rate.offer_card(id):
		SafeWriteScript.write_json(_reply_path, reply_rate.state())

func card_answered(id: String = "") -> void:
	if reply_rate.answer_card(id):
		SafeWriteScript.write_json(_reply_path, reply_rate.state())

func _save_corners() -> void:
	SafeWriteScript.write_json(_corners_path, {"v": 1, "corners": corners,
		"previous_act_day": _previous_act_day, "line_was_open": _line_was_open, "line_closed": _line_closed,
		"habit_days": habit_days, "auto_chat": auto_chat})

func _corner(next: Array) -> void:
	if next != corners:
		corners = next
		_save_corners()

func habits_view() -> Variant:
	return _habits_cache

func refresh_habits() -> void:
	var r: Object = ring()
	if r == null:
		_habits_cache = null
		return
	var feeds: Variant = r.journal.feeds_since(0)
	if not (feeds is Array):
		_habits_cache = null
		return
	var rows: Array = []
	for receipt: Variant in feeds:
		if receipt is Dictionary and receipt.get("wallet_day") is Dictionary:
			var day: Variant = (receipt.wallet_day as Dictionary).get("day")
			if day is int or day is float:
				rows.append({"line": int(receipt.get("line", 0)), "day": int(day)})
	var measured: Dictionary = HabitsScript.measure(rows, Clock.the().local_day_index(), habit_days)
	_corner(CornersScript.habit_formed(corners, int(measured.count) > 0))
	_habits_cache = measured

func growth_evidence(tick: Dictionary) -> Dictionary:
	if bool(tick.get("mock", false)):
		return {"mock": true}
	var evidence: Dictionary = {}
	if tick.get("skills") is Array:
		var count: int = 0
		for row: Variant in tick.skills:
			if row is Dictionary and not bool(row.get("mock", false)) and int(row.get("steps", 0)) > 0:
				count += 1
		evidence["skills"] = count
	evidence["reply_rate"] = reply_rate.reply_rate()
	var r: Object = ring()
	if r != null and r.tick_time != null:
		evidence.merge(r.tick_time.history.growth_evidence())
	return evidence

func ensure_match() -> void:
	var r: Object = ring()
	if r == null or r.tick_time == null or r.match_wish != null:
		return
	# Only the phone's key, no wallet: whoever owns the ring may still set its own key before the first tick builds the wallet.
	if r.mesh.key == null:
		r.mesh.key = Ledger.load_or_mint_key()
	if r.mesh.key == null:
		return
	r.match_wish = MatchWishScript.new(r.mesh.key, Callable(), Callable(r.tick_time, "birth_figure"))
	r.match_wish.load_state(r.tick_time.match_state())
	r.mesh.wallet_heard.connect(_match_heard)
	r.mesh.linked.connect(_match_linked)
	r.mesh.pumped.connect(_match_pumped)

## Match proof lines also reach observers of the same real send/hear path.
signal match_proof(line: String)
var _match_missing_logged: Dictionary = {}

func _match_proof(act: String, peer: String, detail: String) -> void:
	# (gd6) one plain proof per step: sent / heard / result / wait
	print("hexy proof: connect_match %s peer=%s %s" % [act, peer.left(8), detail])
	match_proof.emit(ProofScript.say(act, peer, detail))

func _match_missing_proof(peer: String, missing: String) -> void:
	if String(_match_missing_logged.get(peer, "")) == missing:
		return
	_match_missing_logged[peer] = missing
	_match_proof("match_wait", peer, "birth_missing " + missing)

func _match_send(items: Array) -> Dictionary:
	var r: Object = ring()
	if r == null:
		return {"ok": false, "reason": "no mesh on this phone"}
	for item: Dictionary in items:
		if not r.mesh.send_wallet(String(item.to), item.msg):
			return {"ok": false, "reason": String(r.mesh.why())}
		if String(item.msg.get("m", "")) == Spine.RADIO.match_wish:
			_match_proof(Spine.RADIO.match_wish, String(item.to), "sent")
	return {"ok": true, "reason": ""}

func _match_tap(peer: String) -> Dictionary:
	var r: Object = ring()
	if r == null or r.match_wish == null:
		return {"ok": false, "reason": "no match on this phone"}
	if not _direct_linked(peer):
		return {"ok": false, "reason": "not linked directly"}
	var answer: Dictionary = r.match_wish.tap(peer, Clock.the().ticks_ms())
	print("hexy proof: connect_match tap peer=%s ok=%s why=%s" % [peer.left(8), str(answer.ok), String(answer.reason).replace(" ", "_")])
	if not bool(answer.ok):
		if String(answer.reason) == MatchWishScript.REASON_NO_FIGURE:
			_match_missing_proof(peer, "mine")
		return {"ok": false, "reason": String(answer.reason)}
	var sent: Dictionary = _match_send(answer.send)
	if not bool(sent.ok):
		r.match_wish.cancel(peer)
		return sent
	var wish_sent: bool = false
	for item: Dictionary in answer.send:
		wish_sent = wish_sent or String(item.msg.get("m", "")) == Spine.RADIO.match_wish
	return {"ok": true, "reason": "match wish sent" if wish_sent else "match challenge requested"}

func _match_heard(peer: String, msg: Dictionary) -> void:
	var r: Object = ring()
	if r == null or r.match_wish == null or not String(msg.get("m", "")).begins_with("match_") or not _direct_linked(peer):
		return
	var answer: Dictionary = r.match_wish.hear(peer, msg, Clock.the().ticks_ms())
	if bool(answer.ok) and String(msg.get("m", "")) == Spine.RADIO.match_wish:
		_match_proof(Spine.RADIO.match_wish, peer, "heard")
	if bool(answer.ok):
		var missing: String = String(match_view(Clock.the().ticks_ms()).get(peer, {}).get("missing", ""))
		if missing != "" and String(msg.get("m", "")) in [MatchWishScript.KIND_WISH, MatchWishScript.KIND_MISSING]:
			_match_missing_proof(peer, missing)
		elif missing == "":
			_match_missing_logged.erase(peer)
	_match_send(answer.send)
	if not (answer.kept as Dictionary).is_empty():
		_match_proof("match_result", peer, "sun=%d lines=%d" % [int(answer.kept.sun_figure_distance), int(answer.kept.sun_line_distance)])
		r.tick_time.save_match_state(r.match_wish.state())
		r.match_completed.emit(answer.kept)

func _match_linked(peer: String) -> void:
	var r: Object = ring()
	if r != null and r.match_wish != null:
		_match_send(r.match_wish.again(peer, Clock.the().ticks_ms()).send)

func _match_pumped(now_ms: int) -> void:
	var r: Object = ring()
	if r == null or r.match_wish == null:
		return
	r.match_wish.tick(now_ms)
	if _match_retry_ms < 0 or now_ms - _match_retry_ms >= 5000:
		_match_retry_ms = now_ms
		for peer: Dictionary in r.mesh.peers():
			if bool(peer.get("linked", false)) and bool(peer.get("direct", false)):
				var id: String = String(peer.id)
				var standing: Dictionary = r.match_wish.standing(id, now_ms)
				if bool(standing.mine) or bool(standing.theirs):
					_match_send(r.match_wish.again(id, now_ms).send)

# -- (ad2) an add-on from a file (the inbox) and from a Hexy near ---------------

func _addon_act(id: String, args: Dictionary) -> Dictionary:
	var r: Object = ring()
	if r == null or r.get("addon_host") == null or r.addon_host.share == null:
		return {"ok": false, "reason": "the ring is gone"}
	if id == "addon_install_file":
		return r.addon_host.share.install_file()
	if id == "addon_install_accept":
		return r.addon_host.share.accept(String(args.get("id", "")))
	return r.addon_host.share.request(String(args.get("hash", "")))

# -- (ws) acts together: the taps and what the holder asks of the host ----------

## (h2h) HEAD-TO-HEAD: the one tap of song / shot / clock goes to the ORIGINAL engine when
## user://engine.cfg selects it (song=original, shot=hexcam, clock=original): net_shell.tap.
## null = the native engine takes the tap (the default).
const EngineSwitchScript = preload("res://scripts/integration/engine_switch.gd")
static func original_tap(r: Object, kind: String, peer: String) -> Variant:
	var sw: RefCounted = EngineSwitchScript.the()
	var feature: String = ""
	if kind == Spine.DOOR_SONG and sw.song == "original":
		feature = "song"
	elif kind == Spine.DOOR_SHOT and sw.shot == "hexcam":
		feature = "shot"
	elif kind == "clock" and sw.clock == "original":
		feature = "clock"
	if feature == "":
		return null
	var sh: Object = r.mesh.get("net_shell") if r != null and r.get("mesh") != null else null
	if sh == null:
		return {"ok": false, "reason": "the mesh is off"}
	return sh.tap(feature, peer)


func _together_act(id: String, args: Dictionary) -> Dictionary:
	var r: Object = ring()
	if r == null or r.get("together") == null:
		return {"ok": false, "reason": "the ring is gone"}
	match id:
		"act_start":
			var kind: String = String(args.get("kind", ""))
			var act_args: Dictionary = args.get("args", {}) if args.get("args") is Dictionary else {}
			if bool(act_args.get("solo", false)):
				return r.together.solo(kind, act_args)  # (gd5) no Hexy near: on this phone alone
			# (h2h) the same one tap drives the engine user://engine.cfg names
			var h2h: Variant = original_tap(r, kind, String(act_args.get("peer", "")))
			if h2h is Dictionary:
				return h2h
			if kind == Spine.DOOR_SONG:
				var peer: String = String(act_args.get("peer", ""))
				if bool(act_args.get("retry", false)):
					# (gd6, build 782) "<hexy> did not answer, tap to retry": the same file, the same Hexy
					return r.together.retry_song()
				if bool(act_args.get("pending", false)) and (peer == "" or r.get("mesh") == null or not r.mesh.is_linked(peer)):
					# (gd6, build 768) Share's song door with no Hexy linked: the picked song waits
					# for the next Hexy that links ("song ready, it plays when a Hexy links")
					return r.together.pick_song_pending()
				if peer == "" or r.get("mesh") == null or not r.mesh.is_linked(peer):
					# (gd6, build 706) no Hexy to share with: the song plays here now
					var alone_song: Dictionary = r.together.solo(kind, act_args)
					if bool(alone_song.get("ok", false)):
						ProofScript.raw("act_start kind=song clock=phone")
					return alone_song
				if bool(act_args.get("held", false)):
					# (b200, b199 A22: the chat's song chip played solo with the Fold linked) the
					# chip sends this phone's own song to the linked Hexy, no picker
					return r.together.start(kind, {"peer": peer})
				if bool(act_args.get("now", false)):
					# (gd6, build 740: a skill's yes tapped the song door, the phone's music picker
					# opened behind Learn and nothing was offered) a skill's song starts now, no picker
					return r.together.song_now(peer)
				return r.together.pick_song(String(act_args.get("peer", "")))
			var started: Dictionary = r.together.start(kind, act_args)
			# (gd6 fix, build 696) a rhythm always runs: the shared offer refused (no room
			# clock yet, no key, an act already open) -> it runs on this phone now
			if kind == Spine.DOOR_RHYTHM and not bool(started.get("ok", false)) and r.together.solo_kind() == "":
				var alone: Dictionary = r.together.solo(kind, act_args)
				if bool(alone.get("ok", false)):
					alone["reason"] = "%s · the shared offer: %s" % [String(alone.reason), String(started.get("reason", ""))]
					return alone
			return started
		"act_join":
			return r.together.join(String(args.get("by", "")))
		"act_leave":
			return r.together.leave()
		"song_pause":
			return r.together.song_transport(false)
		"song_resume":
			return r.together.song_transport(true)
	return r.together.stop()

## The act's journal entry, through the one completion route (a judged
## rhythm's feeds line 6; the others feed nothing).
## (ck4) WITH ITS FRAME. On r11c both phones judged the rhythm and said
## `coin_none ... why=no frame: every value carries its place, time and body`:
## journal.gd sign refuses a receipt without a `frame`, and together.gd's entry
## never had one (it cannot: Clean refuses a key named "frame" on the radio
## road, so the frame is this phone's own and is added here, where every other
## act's receipt gets its frame).
func together_journal(entry: Dictionary) -> Dictionary:
	var act: Dictionary = entry.duplicate(true)
	if not act.get("frame") is Dictionary:
		act["frame"] = _act_frame(_now_ms)
	return commit(act, _now_ms)


## (ck4) The frame a together act's receipt carries, from what this phone
## holds now: the senses' frame (time, local day, body or the reason it is
## absent) with the coarse place reading (new or visited and its accuracy; no
## coordinates), or null with the reason the place is absent beside it. The
## senses' own frame says place null "ixloc is not in this build"; the place is
## read where the coarse place lives (_place_reading).
func _act_frame(now_ms: int) -> Dictionary:
	var r: Object = ring()
	var f: Dictionary = {}
	if r != null and r.senses != null and r.senses.has_method("frame"):
		f = (r.senses.frame(now_ms) as Dictionary).duplicate(true)
	elif _frame is Dictionary:
		f = (_frame as Dictionary).duplicate(true)
	else:
		f = {"place": null, "time": {"t_ms": now_ms}, "body": null, "why": {"body": "no senses on this phone"}}
	var why: Dictionary = (f.get("why") as Dictionary).duplicate() if f.get("why") is Dictionary else {}
	var place: Dictionary = _place_reading(now_ms)
	if place.has("value"):
		f["place"] = {"new": float(place["value"]) >= 0.5, "acc_m": float(_fix.get("acc_m", 0.0)), "source": String(place["source"])}
		why["place"] = null
	else:
		f["place"] = null
		why["place"] = String(place["absent"])
	f["why"] = why
	return f

## Journey corner 8: a shared act happened on this phone.
func together_happened() -> void:
	_corner(CornersScript.shared_act(corners, true))

## The starter's own cadence, steps a minute, or null: the footsteps' reading
## (senses.steps_reading().cadence); the motion telemetry's steps_per_min stays
## the fallback only while the footsteps give none. (sf3) Then the HELD
## cadence: the last one read within senses.CADENCE_HOLD_MS (30 s, sf4), so a
## walk's rhythm does not flicker off for a pause of a few steps.
func together_cadence() -> Variant:
	var r: Object = ring()
	if r == null or r.senses == null:
		return null
	var reading: Dictionary = r.senses.steps_reading()
	var c: Variant = reading.get("cadence")
	if (c is int or c is float) and c > 0:
		return c
	var spm: Variant = r.senses.telemetry_from_input().get("steps_per_min")
	if spm is int or spm is float:
		return spm
	var held: Variant = r.senses.held_cadence(Clock.the().ticks_ms()) if r.senses.has_method("held_cadence") else null
	return held if (held is int or held is float) and held > 0 else null

## This phone's step instants between two room instants, in room instants. The
## footsteps stamp the one clock (Clock.now_ms); the room instants are converted
## with the room clock's own offset (mesh.room_to_local / local_to_room, what the
## countdown uses). No room clock ready: none.
func together_steps(from_ms: float, to_ms: float) -> Array:
	var r: Object = ring()
	if r == null or r.senses == null or r.mesh == null:
		return []
	var from_local: Variant = r.mesh.room_to_local(from_ms)
	var to_local: Variant = r.mesh.room_to_local(to_ms)
	if from_local == null or to_local == null:
		return []
	var out: Array = []
	for s: int in r.senses.step_instants_since(int(from_local)):
		if float(s) <= float(to_local):
			var at: Variant = r.mesh.local_to_room(float(s))
			if at != null:
				out.append(at)
	return out

## The phone's private songs folder, filled by the system document picker.
func together_songs_dir() -> String:
	return preload("res://scripts/logic/journal/song_store.gd").DIR

func match_view(now_ms: int) -> Variant:
	var r: Object = ring()
	if r == null or r.match_wish == null:
		return null
	var out: Dictionary = {}
	var peers: Variant = r.mesh.peers()
	if not (peers is Array):
		return out
	for peer: Dictionary in peers:
		if bool(peer.get("linked", false)) and bool(peer.get("direct", false)):
			var id: String = String(peer.id)
			var standing: Dictionary = r.match_wish.standing(id, now_ms)
			var result: Dictionary = r.match_wish.result_of(id)
			var missing: String = "mine" if r.tick_time.birth_figure() == null else ("theirs" if r.match_wish.birth_missing(id, now_ms) else "")
			if missing != "":
				result = {}
			out[id] = {"mine": bool(standing.mine), "theirs": bool(standing.theirs), "missing": missing,
				"result": null if result.is_empty() else result}
	return out


# -- the tick -------------------------------------------------------------------

## The six add-on readings for Senses.feed_addons. body is left to Senses.
func readings(now_ms: int) -> Dictionary:
	var out: Dictionary = {
		Spine.SENSE_SIGHT: {"absent": SIGHT_ABSENT},
		Spine.SENSE_PLACE: _place_reading(now_ms),
		Spine.SENSE_PEOPLE: {"absent": PEOPLE_ABSENT},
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
	if rr != null:
		var mv: Dictionary = mesh_view()
		if String(mv.state) == "on":
			out["people"] = {"value": 1.0 if int(rr.mesh.peer_count()) > 0 else 0.0, "source": "mesh"}
		else:
			out["people"] = {"absent": String(mv.why)}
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
	# (wire-a)
	_ensure_wallet()
	# (wire-a end)
	_now_ms = now_ms
	var r: Object = ring()
	if r != null and r.senses != null:
		r.senses.settle_dialog_round(now_ms)  # a round no dialog took the focus from ends
	_follow_place()
	_follow_mesh()
	if body != null:
		body.poll(now_ms, MotionSeamScript.off_screen)
	_ambient_sample(now_ms)
	if not is_instance_valid(live):
		return
	var mic: bool = _granted("sound") and mic_held()
	if mic and not live.mic_open():
		live.open_mic()
	elif not mic and live.mic_open():
		live.close_mic()
	# Off screen the tick is the service's 1 Hz beat and there is no Live face:
	# the trace is not fed (a 1 Hz row in a 16 Hz trace is no gesture); on
	# return it starts afresh from the reads since the return.
	if MotionSeamScript.off_screen:
		_live_was_off = true
	else:
		if _live_was_off:
			live.reset_trace()
			_live_was_off = false
		live.poll(now_ms)
	# (wire-b)
	_sound_step(now_ms)
	# (wire-b end)
	_wire_readers(now_ms)  # (gd4) every sense the phone has, onto the rows
	_auto_learn_step()
	_watch_step(now_ms)  # (gd3) the saved skills watched for, foreground only
	_coach_settle()  # (gd6) a rule's run ends when a day was missed


## (gd2) The auto capture's examples, one proof line each; the third closes the
## catching through the act (so a sound skill's microphone hold is released too).
func _auto_learn_step() -> void:
	# (gd5) the card's tries: "hexy proof: rule_try <sense> n=<k> before=<v> after=<v> unit=<u> ok=<bool> why=<..>"
	practice.try_stale(_now_ms)
	for tr: Dictionary in practice.take_tries():
		ProofScript.raw("rule_try %s n=%d before=%s after=%s unit=%s ok=%s why=%s" % [String(tr.get("input", "")) if String(tr.get("input", "")) != "" else String(tr.sense),
			int(tr.n), _num_s(tr.before), _num_s(tr.after), String(tr.unit), str(bool(tr.ok)).to_lower(), String(tr.why) if String(tr.why) != "" else "-"])
	for c: Dictionary in practice.take_caught():
		ProofScript.raw("learn_example %s n=%d len_ms=%d" % [String(c.get("input", "")) if String(c.get("input", "")) != "" else "-", int(c.n), int(c.len_ms)])
	var d: Dictionary = practice._draft
	if bool(d.get("auto", false)) and String(d.get("state", "")) == "recording" and String(d.get("gate", "")) == PracticeScript.GATE_FULL:
		act("learn_record_finish", {})


# -- (gd3) the watcher: a saved skill seen, and what it triggers -----------------
## owner: "it needs to trigger something". WHILE THE APP IS OPEN (on screen) and
## nothing else reads the motion as a skill -- no draft catching or open (Learn's NEW
## SKILL), no practice (Teach), no act together counting or running -- the saved
## skills Hexy can watch for (practice.gd gated: one step caught as gestures; a body
## skill, or a sound one while the microphone is open for something else: the watcher
## never opens it, D34) are scored on each gesture the cut closes (practice.watch).
## The fly's "recognized" is a recognition: the record's trigger counts it (`seen`)
## and keeps the score; "hexy proof: skill_seen <sense> <name> score=<s> confirmed=<k>".
## A skill bound to a trigger then goes to the screen (the tick's skill_seen): it asks
## "Wave? -> start rhythm" [yes] [no] until CONFIRM_NEEDED yes, then fires directly
## (scripts/integration/model/trigger.gd: the triggers' roads are the screen's chips).
## One recognition per WATCH_COOLDOWN_MS: a gesture never fires twice.
## (gd3 fix, check D1) A window closed by the cut's length cap (8 s of motion: a walk,
## a long handling) is never a recognition. A direct fire also needs the fly's score
## >= DIRECT_S (the practice pass line); under it, a confirmed skill is asked again.
## The trigger's state, on the record (skill_store, additive): {then, seen, yes, no, score}.
const WATCH_COOLDOWN_MS: int = 5000
## (gd5) The rows an explicit draft is primed with at its start (the room before the first try).
const PRIME_MS: int = 2500
const CONFIRM_NEEDED: int = 5
const DIRECT_S: float = PracticeScript.SkillsScript.PASS_S
const WATCH_ASKS_KEPT: int = 4
const SEEN_KEPT: int = 8
## The triggers a skill can be bound to (the screen's trigger.gd ORDER, by key).
const TRIGGER_HI: String = "hi"
## (gd4) "Hexy quiet" (quiet_set below): the build's own quiet, now built.
const TRIGGER_QUIET: String = "quiet"
const TRIGGERS: PackedStringArray = [Spine.DOOR_RHYTHM, Spine.DOOR_SHOT, Spine.DOOR_SONG, Spine.ACT_CAST, TRIGGER_HI, TRIGGER_QUIET]
var _seen: Array = []
var _seen_n: int = 0
var _watch_asks: Dictionary = {}
var _watch_quiet_until: int = -1
## Why the watcher is not watching now ("" = it watches), for the log and tests.
var watch_why: String = ""


## The record's trigger state, its fields filled (an old record has none: nothing bound).
static func trigger_of(rec: Dictionary) -> Dictionary:
	var t: Variant = rec.get("trigger")
	var d: Dictionary = (t as Dictionary) if t is Dictionary else {}
	var sc: Variant = d.get("score")
	return {"then": String(d.get("then", "")), "seen": int(d.get("seen", 0)), "yes": int(d.get("yes", 0)),
		"no": int(d.get("no", 0)), "score": float(sc) if (sc is float or sc is int) else null,
		# (gd5) the rule's switch: an old record is on
		"on": d.get("on", true) != false}


## Why the watcher is not watching now ("" = it watches).
func _watch_off() -> String:
	if MotionSeamScript.off_screen:
		return "off screen"
	if not is_instance_valid(live):
		return "no live senses"
	if not practice._draft.is_empty():
		return "a skill is being caught"
	if not practice.teach_at().is_empty():
		return "a skill is being practised"
	var r: Object = ring()
	if r != null and r.get("together") != null and r.together.session != null:
		# (gd3 fix, check D7) and an act offered to this phone, not yet joined
		if String(r.together.session.phase(r.together.room_now())) in ["offered", "counting", "running", "no_clock"]:
			return "an act together is running"
	return ""


## Why Hexy cannot watch for `rec` ("" = it can).
func watch_refusal(rec: Dictionary) -> String:
	if not PracticeScript.gated(rec):
		return "Hexy watches only for a skill caught on a sense card"
	if String(_skill_why.get(String(rec.get("id", "")), "")) != "":
		return String(_skill_why[String(rec.id)])
	if skill_exchange != null and not bool(skill_exchange.row_state(rec).available):
		return "payment is void"
	var senses: Array = rec.get("senses", []) as Array
	if senses.has("sound") and senses.has("body"):
		return "Hexy watches for movement or sound, not both"
	if senses.has("sound") and not (is_instance_valid(live) and live.mic_open()):
		return "the microphone opens only during a sound skill or a shared act"
	return ""


func _watch_targets() -> Array:
	var out: Array = []
	for value: Variant in skill_store.records:
		var rec: Dictionary = value
		if watch_refusal(rec) == "" and bool(trigger_of(rec).on):
			out.append({"id": String(rec.id), "name": String(rec.name), "channels": int(rec.get("channels", 0)),
				"senses": (rec.get("senses", []) as Array).duplicate(), "kind": String(rec.get("kind", PracticeScript.KIND_GESTURE)),
				"state": rec.get("state"), "score": trigger_of(rec).score})
	return out


## (gd6, phone tg2: no motion rule recognised, no line to tell why) THE WATCH SET, said
## each time it changes: "hexy proof: watch_set <name>:<sense>,..." (or "none why=<..>"),
## and each rule that is on but not watched: "hexy proof: watch_skip <name> why=<..>".
var _watch_said: String = "-"


func _watch_tell(targets: Array) -> void:
	var parts: PackedStringArray = []
	for tg: Dictionary in targets:
		parts.append("%s:%s" % [String(tg.name).replace(" ", "_"), "+".join(PackedStringArray(tg.senses))])
	var skips: PackedStringArray = []
	for value: Variant in skill_store.records:
		var rec: Dictionary = value
		var why: String = watch_refusal(rec)
		if bool(trigger_of(rec).on) and String(trigger_of(rec).then) != "" and why != "":
			skips.append("%s why=%s" % [String(rec.name).replace(" ", "_"), why])
	var said: String = (",".join(parts) if not parts.is_empty() else "none why=" + (watch_why if watch_why != "" else "no rule on")) + "|" + "|".join(skips)
	if said == _watch_said:
		return
	_watch_said = said
	ProofScript.raw("watch_set " + (",".join(parts) if not parts.is_empty() else "none why=" + (watch_why if watch_why != "" else "no rule on")))
	for sk in skips:
		ProofScript.raw("watch_skip " + sk)


func _watch_step(now_ms: int) -> void:
	watch_why = _watch_off()
	var targets: Array = _watch_targets() if watch_why == "" else []
	_watch_tell(targets)
	if targets.is_empty():
		practice.watch_reset()
		_unwatch_states(watch_why if watch_why != "" else "nothing watched")
		return
	for w: Dictionary in practice.watch(live.rows_between(now_ms - 4000, now_ms), targets):
		if PracticeScript.is_level(w.get("senses", []) as Array):
			# (gd4 debug, st1: the cover was never recognised) every level window the cut closed
			var bw: Dictionary = w.get("best", {})
			ProofScript.raw("watch_window %s %s %s fit=%d s=%s v=%s x=%s live=%s%s" % [String(w.get("key", "")),
				String(w.get("kind", "")), String(w.get("edge", "")), int(w.get("fit_n", 0)),
				("%.2f" % float(bw.s)) if not bw.is_empty() else "-", String(bw.get("fly", bw.get("verdict", "-"))), _short_vec(w.get("plateau", [])),
				_short_vec(w.get("live", [])) if bool(w.get("based", false)) else "none", " cap" if bool(w.get("capped", false)) else ""])
		if String(w.get("edge", "")) == "exit":
			_pending_states.erase(String(w.get("key", "")))  # (cq3) ended before its 2 s: nothing fires
			_state_exits(String(w.get("key", "")))
			continue
		var best: Dictionary = w.best
		var enter: bool = String(w.get("edge", "")) == "enter"
		if enter and not best.is_empty() and not bool(w.get("capped", false)):
			# (cq3) a state fires once it has held STATE_HOLD_MS from its onset (below)
			_pending_states[String(w.get("key", ""))] = {"best": best, "w": w, "t_on": int(w.get("t_on", now_ms))}
			continue
		# (gd4 fix D1) the cooldown is the gestures' (one wave seen once); a state has its
		# own edges (the gate fires one enter per hold), so an enter is never lost to it
		if bool(w.get("capped", false)) or best.is_empty() or String(best.verdict) != "recognized" or (not enter and now_ms < _watch_quiet_until):
			continue
		if not enter:
			_watch_quiet_until = now_ms + WATCH_COOLDOWN_MS
		else:
			# (gd4) a state skill recognised at its enter edge: it holds until the exit
			_held[String(best.id)] = {"key": String(w.get("key", "")), "name": String(best.name)}
			ProofScript.raw("state_enter %s%s" % [String(best.name), " via=resume" if bool(w.get("resumed", false)) else ""])
		_recognised(best, w)
	_motion_step(now_ms)
	_state_holds(now_ms)
	_watch_say(now_ms)


## (cq3) A STATE HELD STATE_HOLD_MS: a state skill whose every learnt channel sits in its
## band (practice.gd plateau_fits, the gate; the fly's score only logged) fires once its
## state has held 2 s from its onset, still held (no exit edge in between).
const STATE_HOLD_MS: int = 2000
var _pending_states: Dictionary = {}


## (gd6 fix, A22 21:16:27: a wave also asked "cover 2? -> go quiet", the hand and the
## turning phone changing the light) A STATE IS NOT ENTERED WHILE THE PHONE MOVES: a
## motion excursion (the body's activity at or over the gesture onset, practice.gd
## activity_of) holds every pending state back until MOTION_QUIET_MS after it ended; the
## 2 s hold counts from then. A state the movement made (the light back when it stops)
## leaves by its exit edge and is never asked. "hexy proof: state_wait <name> why=movement".
const MOTION_QUIET_MS: int = 1500
var _motion_level: float = 0.0
var _motion_last_t: int = -1
var _motion_active_ms: int = -1000000


func _motion_step(now_ms: int) -> void:
	if not is_instance_valid(live):
		return
	for r in live.rows_between(now_ms - 4000, now_ms):
		var t: int = int((r as Dictionary).get("t_ms", 0))
		if t <= _motion_last_t:
			continue
		_motion_last_t = t
		var a: Dictionary = PracticeScript.activity_of(r as Dictionary, ["body"], _motion_level, NAN)
		_motion_level = float(a.level)
		if _motion_level >= PracticeScript.ONSET_LEVEL:
			_motion_active_ms = t


func _state_holds(now_ms: int) -> void:
	for key in _pending_states.keys():
		var p: Dictionary = _pending_states[key]
		var from: int = maxi(int(p.t_on), _motion_active_ms + MOTION_QUIET_MS)
		if from > int(p.t_on) and not bool(p.get("waited", false)):
			p["waited"] = true
			ProofScript.raw("state_wait %s why=movement" % String((p.best as Dictionary).name))
		if now_ms - from < STATE_HOLD_MS:
			continue
		_pending_states.erase(key)
		var best: Dictionary = p.best
		var w: Dictionary = p.w
		_held[String(best.id)] = {"key": String(key), "name": String(best.name)}
		ProofScript.raw("state_enter %s%s held_ms=%d fly=%.2f" % [String(best.name), " via=resume" if bool(w.get("resumed", false)) else "",
			now_ms - int(p.t_on), float(best.get("s", 0.0))])
		_recognised(best, w)


## (gd4 debug) Every WATCH_SAY_MS while the watcher watches a held sense set: what its
## level gate reads. "hexy proof: watch <senses> lux=<lx> x=<channels> base=<channels>
## gate=<waiting|moving|holding> d=<departure> held=<bool> score=<last s>".
const WATCH_SAY_MS: int = 2000
var _watch_said_ms: int = -1


func _watch_say(now_ms: int) -> void:
	if _watch_said_ms >= 0 and now_ms - _watch_said_ms < WATCH_SAY_MS and now_ms >= _watch_said_ms:
		return
	_watch_said_ms = now_ms
	var gates: Dictionary = practice.watch_gates()
	for key: String in gates:
		var g: Dictionary = gates[key]
		var held: bool = false
		for id in _held:
			held = held or String((_held[id] as Dictionary).key) == key
		var lux: Variant = readers.raw("light") if key.contains("light") else null
		# (gd5, A22: near read 1 for a whole run with nothing over it) the proximity's raw cm
		var nr: Variant = readers.raw("near") if key.contains("near") else null
		var ncm: Variant = (nr as Dictionary).get("cm") if nr is Dictionary else null
		ProofScript.raw("watch %s lux=%s near_cm=%s x=%s base=%s gate=%s d=%.2f held=%s score=%s" % [key, ("%d" % roundi(float(lux))) if lux is float or lux is int else "-",
			("%.1f" % float(ncm)) if ncm is float or ncm is int else "-",
			_short_vec(g.x), _short_vec(g.base), String(g.gate), float(g.level), str(held).to_lower(), ("%.2f" % float(g.s)) if g.s != null else "-"])


static func _short_vec(v: Variant) -> String:
	if not (v is Array) or (v as Array).is_empty():
		return "-"
	return "[" + ",".join(PackedStringArray((v as Array).map(func(f): return "%.2f" % float(f)))) + "]"


## The cell a record shows on (its own input, else its sense's).
static func input_of(rec: Dictionary) -> String:
	if String(rec.get("input", "")) != "":
		return String(rec.input)
	var senses: Array = rec.get("senses", []) as Array
	for s in senses:
		if ReadersScript.CELL.has(String(s)):
			return String(ReadersScript.CELL[String(s)])
	return "mic" if senses.has("sound") and not senses.has("body") else "motion"


## One recognition: counted and kept on the record; a bound skill goes to the screen.
func _recognised(best: Dictionary, w: Dictionary) -> void:
	var rec: Dictionary = skill_store.by_id(String(best.id))
	if rec.is_empty():
		return
	var t: Dictionary = trigger_of(rec)
	t.seen = int(t.seen) + 1
	t.score = snappedf(float(best.s), 0.001)
	if not skill_store.update(String(rec.id), {"trigger": t}):
		print("hexy skills: %s seen, the count not written" % String(rec.name))
	_rows_dirty = true
	ProofScript.raw("skill_seen %s %s score=%.2f confirmed=%d" % [input_of(rec), String(rec.name), float(best.s), int(t.yes)])
	# (gd6 A) told to the Hexys near: the same skill there within 2 s is a coin for both
	if together_skill != null:
		together_skill.seen(String(rec.name), input_of(rec), String(rec.get("kind", PracticeScript.KIND_GESTURE)), _onset_age(w))
	_hand_seen[String(rec.name)] = _now_ms  # (gd6) a social skill's hand condition
	if String(t.then) == "":
		return
	_seen_n += 1
	var ask: String = "ask-%d" % _seen_n
	_watch_asks[ask] = {"id": String(rec.id), "window": w.window, "channels": int(w.channels)}
	while _watch_asks.size() > WATCH_ASKS_KEPT:
		_watch_asks.erase(_watch_asks.keys()[0])
	_seen.append({"n": _seen_n, "ask": ask, "id": String(rec.id), "name": String(rec.name), "input": input_of(rec),
		"then": String(t.then), "score": float(best.s), "confirmed": int(t.yes),
		# (cq3) a state fires directly by its band and its 2 s hold; a gesture by the fly's score
		"direct": int(t.yes) >= CONFIRM_NEEDED and (String(best.get("by", "")) == "band" or float(best.s) >= DIRECT_S), "edge": String(w.get("edge", "window"))})
	if _seen.size() > SEEN_KEPT:
		_seen = _seen.slice(_seen.size() - SEEN_KEPT)
	# (gd6 B) a direct fire: a recognition the person no longer has to confirm; the day counts
	if bool((_seen[-1] as Dictionary).direct) and bool(t.on):
		coach_day(String(rec.id), "direct")


## The tick's skill_seen: the last recognitions of bound skills, each {n, ask, id,
## name, input, then, score, confirmed, direct}; the screen acts on each n once.
func skill_seen() -> Array:
	return _seen.duplicate(true)


## skill_bind {name, then}: what the skill triggers ("" = nothing). A new trigger
## starts its confirmations again: the yes were given to the old one.
func _skill_bind(args: Dictionary) -> Dictionary:
	var name: String = String(args.get("name", ""))
	var rec: Dictionary = skill_store.by_name(name)
	if rec.is_empty():
		rec = skill_store.by_id(name)
	if rec.is_empty():
		return {"ok": false, "reason": "no skill named '%s'" % name}
	var then: String = String(args.get("then", ""))
	if then != "" and not TRIGGERS.has(then):
		return {"ok": false, "reason": "no such trigger '%s'" % then}
	var why: String = watch_refusal(rec)
	if then != "" and why != "":
		return {"ok": false, "reason": why}
	var t: Dictionary = trigger_of(rec)
	if String(t.then) != then:
		t.yes = 0
	t.then = then
	if not skill_store.update(String(rec.id), {"trigger": t}):
		return {"ok": false, "reason": "the trigger could not be written"}
	_rows_dirty = true
	ProofScript.raw("skill_bind %s %s action=%s" % [input_of(rec), String(rec.name), then if then != "" else "none"])
	merge_duplicates()
	return {"ok": true, "reason": ("%s → %s" % [String(rec.name), then]) if then != "" else "%s triggers nothing" % String(rec.name), "then": then}


## (gd5) A number for a proof line ("-" without one).
static func _num_s(v: Variant) -> String:
	if not (v is float or v is int):
		return "-"
	return ("%d" % roundi(float(v))) if absf(float(v)) >= 20.0 else ("%.1f" % float(v))


## (gd5) skill_toggle {name, on}: the rule on (watched) or off (not watched; its yes kept).
## On needs a THEN: a rule that does nothing is not watched. "hexy proof: rule_toggle <name> on=<bool>".
func _skill_toggle(args: Dictionary) -> Dictionary:
	var name: String = String(args.get("name", ""))
	var rec: Dictionary = skill_store.by_name(name)
	if rec.is_empty():
		return {"ok": false, "reason": "no skill named '%s'" % name}
	var on: bool = bool(args.get("on", true))
	var t: Dictionary = trigger_of(rec)
	if on and String(t.then) == "":
		return {"ok": false, "reason": "pick what %s does first" % String(rec.name)}
	t.on = on
	if not skill_store.update(String(rec.id), {"trigger": t}):
		return {"ok": false, "reason": "the rule could not be written"}
	if not on:
		_held.erase(String(rec.id))
		if bool(quiet.on) and String(quiet.by) == String(rec.id):
			_quiet_to(false, "off", "")
	_rows_dirty = true
	ProofScript.raw("rule_toggle %s on=%s" % [String(rec.name), str(on).to_lower()])
	return {"ok": true, "reason": "%s is %s" % [String(rec.name), "on" if on else "off"], "on": on}


## (gd5) skill_forget {name}: the skill and its rule gone from the store and the brain.
## "hexy proof: rule_forget <name>".
## (build 763: the owner had cover, cover 3 and cover 4, all cover -> hi) ONE SKILL PER
## SENSE, CONDITION AND THEN: records of the same input, the same kind (state or
## gesture) and the same THEN are one skill. The one kept is the best known (most
## yeses, then most seen, then the newest); the others' seen / yes / no are added to it
## and they are removed. Run on load and after every bind (a "teach again" saves the
## tries as a new record, which merges here). -> the number of records merged away.
## "hexy proof: skill_merge <kept> <- <gone> then=<x> seen=<n> yes=<n>".
func merge_duplicates(loading: bool = false) -> int:
	var groups: Dictionary = {}
	for rec in skill_store.records:
		var r: Dictionary = rec
		var t: Dictionary = trigger_of(r)
		if String(t.then) == "":
			continue
		var key: String = "%s|%s|%s" % [input_of(r), String(r.get("kind", "")), String(t.then)]
		if not groups.has(key):
			groups[key] = []
		(groups[key] as Array).append(r)
	var gone_n: int = 0
	for key in groups:
		var g: Array = groups[key]
		if g.size() < 2:
			continue
		g.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
			var ta: Dictionary = trigger_of(a)
			var tb: Dictionary = trigger_of(b)
			if int(ta.yes) != int(tb.yes):
				return int(ta.yes) > int(tb.yes)
			if int(ta.seen) != int(tb.seen):
				return int(ta.seen) > int(tb.seen)
			return int(a.get("at_ms", 0)) > int(b.get("at_ms", 0)))
		var keep: Dictionary = g[0]
		var kt: Dictionary = (keep.get("trigger", {}) as Dictionary).duplicate(true) if keep.get("trigger") is Dictionary else {}
		var on: bool = bool(trigger_of(keep).on)
		for i in range(1, g.size()):
			var o: Dictionary = g[i]
			var ot: Dictionary = trigger_of(o)
			for k in ["seen", "yes", "no"]:
				kt[k] = int(kt.get(k, 0)) + int(ot[k])
			on = on or bool(ot.on)
			var oid: String = String(o.id)
			if not skill_store.remove(oid):
				continue
			if not loading:
				practice.skills.forget(oid, int(o.get("steps", 0)), int(o.get("channels", 0)))
			_held.erase(oid)
			_skill_why.erase(oid)
			gone_n += 1
			ProofScript.raw("skill_merge %s <- %s then=%s seen=%d yes=%d" % [String(keep.name), String(o.name), String(kt.get("then", "")), int(kt.get("seen", 0)), int(kt.get("yes", 0))])
		kt["on"] = on
		skill_store.update(String(keep.id), {"trigger": kt})
	if gone_n > 0:
		_rows_dirty = true
	return gone_n


func _skill_forget(args: Dictionary) -> Dictionary:
	var name: String = String(args.get("name", ""))
	var rec: Dictionary = skill_store.by_name(name)
	if rec.is_empty():
		return {"ok": false, "reason": "no skill named '%s'" % name}
	var id: String = String(rec.id)
	if not skill_store.remove(id):
		return {"ok": false, "reason": "%s could not be forgotten (the store was not written)" % String(rec.name)}
	practice.skills.forget(id, int(rec.get("steps", 0)), int(rec.get("channels", 0)))
	_held.erase(id)
	_skill_why.erase(id)
	if bool(quiet.on) and String(quiet.by) == id:
		_quiet_to(false, "forget", "")
	_rows_dirty = true
	ProofScript.raw("rule_forget %s" % String(rec.name))
	return {"ok": true, "reason": "%s is forgotten" % String(rec.name)}


## skill_answer {ask, yes}: the person's answer to "Wave? -> rhythm". The window Hexy
## saw is taught as one more example, yes (it was the skill) or no (it was not), by
## the fly's own teach (skills.teach_window), and its column kept on the record; a
## yes is one more confirmation.
## (gd3 fix, check D2) {ask, yes: false, undo: true}: the person's undo of a direct
## fire: taught as NO, and one confirmation taken back (under CONFIRM_NEEDED the skill
## asks again). (check D6) {ask, dropped: true}: the screen could not show the ask:
## the recognition is not counted and the cooldown is lifted. (check D3) The brain's
## column changes only together with the record: a write that fails puts the record's
## own column back into the brain and changes nothing.
func _skill_answer(args: Dictionary) -> Dictionary:
	var key: String = String(args.get("ask", ""))
	var a: Dictionary = _watch_asks.get(key, {})
	if a.is_empty():
		return {"ok": false, "reason": "that question is gone"}
	_watch_asks.erase(key)
	var rec: Dictionary = skill_store.by_id(String(a.id))
	if rec.is_empty():
		return {"ok": false, "reason": "that skill is gone"}
	var t: Dictionary = trigger_of(rec)
	if args.get("dropped") == true:
		t.seen = maxi(0, int(t.seen) - 1)
		_watch_quiet_until = -1
		skill_store.update(String(rec.id), {"trigger": t})
		_rows_dirty = true
		return {"ok": true, "reason": "not counted", "name": String(rec.name)}
	var yes: bool = args.get("yes") == true
	var undo: bool = args.get("undo") == true and not yes
	var label: String = "yes" if yes else "no"
	var taught: Dictionary = practice.skills.teach_window(String(rec.id), 0, a.window, int(a.channels), label)
	if yes:
		t.yes = int(t.yes) + 1
	else:
		t.no = int(t.no) + 1
		if undo:
			t.yes = maxi(0, int(t.yes) - 1)
	var fields: Dictionary = {"trigger": t}
	var columns: Array = (rec.get("columns", []) as Array).duplicate(true)
	var kept_columns: Array = columns.duplicate(true)
	if bool(taught.ok) and not columns.is_empty():
		var column: Dictionary = taught.column
		if (columns[0] as Dictionary).has("need"):
			column["need"] = (columns[0] as Dictionary).need
		columns[0] = column
		fields["columns"] = columns
	if not skill_store.update(String(rec.id), fields):
		if bool(taught.ok):
			practice.skills.restore(kept_columns, int(rec.get("channels", 0)))
		return {"ok": false, "reason": "%s: the answer could not be written, nothing kept" % String(rec.name)}
	_rows_dirty = true
	ProofScript.raw("skill_answer %s %s%s" % [String(rec.name), label, " undo" if undo else ""])
	if yes:
		coach_day(String(rec.id), "yes")  # (gd6 B) a yes: the rule was done today
	return {"ok": true, "reason": "%s: %s" % [String(rec.name), label], "name": String(rec.name),
		"then": String(t.then), "confirmed": int(t.yes), "taught": bool(taught.ok)}


## (gd2) The live senses' last row in their units, for a sense card's value:
## {accel_ms2: | |accel| - g | m/s2, gyro_rad_s, sound 0..1}, each null without a reading.
# -- (gd4) every sense the phone has: the readers ---------------------------------
## readers.gd reads each sense in its unit (the comb cells' cards) and writes the held
## senses (light, proximity, tilt, pressure, cadence, place, pose, peers) onto every
## live row, the rows Learn catches from and the watcher watches. Wired on the first
## sample (the live node and the ring exist by then); each reader's line is said once,
## the first time Hexy is on screen: "hexy proof: reader <sense> ok=<bool> unit=<u> why=<..>".
var readers = ReadersScript.new()
var _readers_wired: bool = false
var _readers_said: bool = false
var _fix_ll: Dictionary = {}
var _first_ll: Dictionary = {}
## Android sensor types (Sensor.TYPE_*) the readers look for in the phone's inventory.
const TYPE_LIGHT: int = 5
const TYPE_PRESSURE: int = 6
const TYPE_PROXIMITY: int = 8


func _mnn() -> Object:
	var r: Object = ring()
	if r == null or r.get("senses") == null:
		return null
	return r.senses.get("ixmnn")


## "" when the phone lists sensor `type`, else `why` (no ixmnn plugin: its own why).
func _has_type(type: int, why: String) -> String:
	var a: Object = _mnn()
	if a == null or a.node() == null:
		return "no ixmnn plugin on this device (the sensor inventory is its)"
	return "" if (a.sensor_types() as Array).has(type) else why


func _motion_here() -> bool:
	return is_instance_valid(live) and bool(live.has_motion_sensors)


func _wire_readers(_now: int) -> void:
	if not _readers_wired:
		_readers_wired = true
		readers.sources = {
			"motion": func() -> Variant: return sense_now(_now_ms).get("accel_ms2"),
			"mic": func() -> Variant: return _sound_pct(),
			"light": func() -> Variant: return _mnn().lux() if _mnn() != null else null,
			"near": func() -> Variant: return _near_now(),
			"tilt": func() -> Variant: return MotionSeamScript.gravity() if _motion_here() else null,
			"baro": func() -> Variant: return _mnn().pressure() if _mnn() != null else null,
			"steps": func() -> Variant: return _cadence_now(),
			"loc": func() -> Variant: return _loc_m(),
			"pose": func() -> Variant: return body.reading() if body != null else null,
			"peer": func() -> Variant: return _peers_near(),
			"clock": func() -> Variant: return Clock.the().local_hour_f(),
		}
		readers.present = {
			"motion": func() -> String: return "" if _motion_here() else "no motion sensors on this platform",
			"mic": func() -> String: return "" if bool(ProjectSettings.get_setting("audio/driver/enable_input", false)) else "audio input is disabled in the project",
			"light": func() -> String: return _has_type(TYPE_LIGHT, "no light sensor on this phone"),
			"near": func() -> String: return NEAR_SILENT_SAID if near_quiet.silent else _has_type(TYPE_PROXIMITY, "no proximity sensor on this phone"),
			"tilt": func() -> String: return "" if _motion_here() else "no motion sensors on this platform",
			"baro": func() -> String: return _has_type(TYPE_PRESSURE, "no barometer on this phone"),
			"steps": func() -> String: return "" if _motion_here() else "no step detector and no accelerometer",
			"loc": func() -> String: return "" if place_reader() else PLACE_ABSENT,
			"pose": func() -> String: return "" if body != null and body.adapter != null and bool(body.adapter.present()) else BodyLiveScript.NO_READER,
			"peer": func() -> String: return "" if ring() != null and bool(ring().mesh.has_link()) else PEOPLE_ABSENT,
			"clock": func() -> String: return "",
		}
	if is_instance_valid(live) and "extra_provider" in live and not (live.extra_provider as Callable).is_valid():
		live.extra_provider = readers.row
	if not _readers_said and not MotionSeamScript.off_screen:
		_readers_said = true
		for line: String in readers.proof_lines():
			ProofScript.raw(line)


## (gd6, build 759) The proximity now, fed with the light to the silent check: a sensor
## found silent reads nothing (never its stale cm), and says so once.
func _near_now() -> Variant:
	return near_from(_mnn())


func near_from(mnn: Object) -> Variant:
	var v: Variant = near_quiet.read(_now_ms, mnn)
	if near_quiet.said == "silent":
		ProofScript.raw("near_silent why=%s" % NearSilentScript.WHY)
	elif near_quiet.said == "heard":
		ProofScript.raw("near_silent off why=an event came")
	return v


func _sound_pct() -> Variant:
	var v: Variant = sense_now(_now_ms).get("sound")
	return float(v) * 100.0 if v != null else null


func _cadence_now() -> Variant:
	var r: Object = ring()
	if r == null or r.get("senses") == null:
		return null
	return (r.senses.steps_reading() as Dictionary).get("cadence")


## Metres from this run's first coarse fix (kept in memory only), null without a fix now.
func _loc_m() -> Variant:
	if _fix_ll.is_empty() or _place_reading(_now_ms).has("absent"):
		return null
	var d: float = Geo.distance_m(_first_ll, _fix_ll)
	return d if d >= 0.0 else null


## Hexys linked directly near now (the mesh's own peers), null while the mesh is not on.
func _peers_near() -> Variant:
	var r: Object = ring()
	if r == null or String(mesh_view().state) != "on":
		return null
	var n: int = 0
	var peers: Variant = r.mesh.peers()
	for p in (peers if peers is Array else []):
		if p is Dictionary and bool((p as Dictionary).get("linked", false)) and (p as Dictionary).get("direct", true) != false:
			n += 1
	return n


## The tick's readers: name -> {ok, live, unit, text, level, why, cell}.
func readers_view() -> Dictionary:
	return readers.view() if _readers_wired else {}


# -- (gd4) state skills: held while their state holds -------------------------------
## A state skill (practice.gd level gate, kind "state") is recognised at its ENTER
## edge (the fly's verdict on the change into the plateau, the plateau fitting the one
## it was learnt on): it fires once there, then HOLDS until the gate says its exit.
## "hexy proof: state_enter <name>" / "state_exit <name>". A quiet a state skill turned
## on ends with that state's exit ("quiet off via=exit").
var _held: Dictionary = {}


func held_states() -> Dictionary:
	return _held.duplicate(true)


func _state_exits(key: String) -> void:
	for id in _held.keys():
		var h: Dictionary = _held[id]
		if String(h.key) != key:
			continue
		_held.erase(id)
		_rows_dirty = true
		ProofScript.raw("state_exit %s" % String(h.name))
		if bool(quiet.on) and String(quiet.by) == String(id):
			_quiet_to(false, "exit", "")


## The watcher stopped (a draft, a practice, an act, off screen): the states it held
## are no longer watched, said once each ("state_exit <name> why=<why>"). (gd4 fix D3)
## A quiet one of them set ends with it ("quiet off via=unwatch"): back on screen the
## watcher reads the state afresh, and a state still held enters again (via=resume).
func _unwatch_states(why: String) -> void:
	_pending_states.clear()
	for id in _held.keys():
		ProofScript.raw("state_exit %s why=%s" % [String((_held[id] as Dictionary).name), why])
		_rows_dirty = true
		if bool(quiet.on) and String(quiet.by) == String(id):
			_quiet_to(false, "unwatch", "")
	_held.clear()


# -- (gd4) Hexy quiet ----------------------------------------------------------------
## owner: "cover the phone -> Hexy goes quiet". QUIET mutes what Hexy sounds (the
## Master bus: songs, the wing song, the count aloud), keeps Hexy's own chat lines (its
## thoughts and its asks, screen_model) and the watcher's asks (model/trigger.gd) back;
## a direct fire still runs, and what the person asks is still answered. It ends with
## the exit edge of the state skill that set it, a second trigger of a skill bound to
## quiet, or the [loud] chip on its line. act quiet_set {on, via, by}:
##   on true   via "yes" | "direct" (a trigger); by = the skill's id. A state skill's
##             quiet needs its state held now (a yes given after it ended is refused:
##             nothing would end that quiet).
##   on false  via "exit" | "loud" | "again".
## "hexy proof: quiet on|off via=<via>"; the tick's quiet {on, by, via, name}.
var quiet: Dictionary = {"on": false, "by": "", "via": "", "name": ""}
const MASTER_BUS: String = "Master"


func is_quiet() -> bool:
	return bool(quiet.on)


func quiet_view() -> Dictionary:
	return quiet.duplicate()


func _quiet_set(args: Dictionary) -> Dictionary:
	var on: bool = args.get("on") == true
	var via: String = String(args.get("via", "test" if on else "loud"))
	var by: String = String(args.get("by", ""))
	if on == bool(quiet.on):
		return {"ok": true, "reason": "Hexy is already %s" % ("quiet" if on else "loud"), "quiet": on}
	if on and by != "":
		var rec: Dictionary = skill_store.by_id(by)
		if rec.is_empty():
			rec = skill_store.by_name(by)
			by = String(rec.get("id", by))
		if String(rec.get("kind", "")) == PracticeScript.KIND_STATE and not _held.has(by):
			return {"ok": false, "reason": "%s has ended: Hexy stays loud" % String(rec.get("name", by))}
	_quiet_to(on, via, by)
	return {"ok": true, "reason": "Hexy is quiet" if on else "Hexy is loud again", "quiet": on}


func _quiet_to(on: bool, via: String, by: String) -> void:
	var rec: Dictionary = skill_store.by_id(by) if by != "" else {}
	quiet = {"on": on, "by": by if on else "", "via": via, "name": String(rec.get("name", "")) if on else ""}
	var bus: int = AudioServer.get_bus_index(MASTER_BUS)
	if bus >= 0:
		AudioServer.set_bus_mute(bus, on)
	ProofScript.raw("quiet %s via=%s" % ["on" if on else "off", via])


func sense_now(now_ms: int) -> Dictionary:
	var out: Dictionary = {"accel_ms2": null, "gyro_rad_s": null, "sound": null}
	if not is_instance_valid(live):
		return out
	var rows: Array = live.rows_between(now_ms - 500, now_ms)
	if rows.is_empty():
		return out
	var r: Dictionary = rows[-1]
	var m: Variant = r.get("motion")
	if m is Array and (m as Array).size() == 6:
		out["accel_ms2"] = absf(Vector3(float(m[0]), float(m[1]), float(m[2])).length() - PracticeScript.GRAVITY)
		out["gyro_rad_s"] = Vector3(float(m[3]), float(m[4]), float(m[5])).length()
	if r.get("sound") != null:
		out["sound"] = float(r["sound"])
	return out


## (D34) Hold or release the microphone for `reason` (a sound skill, a shared
## act). It opens on the next tick while granted and held by anyone.
func hold_mic(reason: String, on: bool) -> void:
	if on:
		_mic_holds[reason] = true
	else:
		_mic_holds.erase(reason)


func mic_held() -> bool:
	return not _mic_holds.is_empty()


# (wire-b)
## (W-b, D34) THE MICROPHONE DURING A SOUND SKILL. A learn whose wanted senses
## name sound (learn_record_start {senses: [..., "sound"]}) and the practice of a
## saved skill that carries sound (teach_practice_start) hold the microphone from their
## start to their stop -- learn_record_finish or learn_record_discard; the practice's last
## teach_practice_done or teach_practice_skip -- each under its own reason, and nothing else
## does (the card of Allow all: "the microphone is used only during a sound
## skill or a shared act"). The microphone opens on the next tick and its
## first level comes a moment later, and a row without sound would drop the
## sense from the skill (practice.gd learn_record_save) or refuse the practice, so a
## start waits for the sound to read: it is made on the first tick the sound
## reads, or given up after SOUND_WAIT_MS with the microphone's why. Not
## granted: nothing is held and the practice answers as it would. The tick's
## sound_skill (sound_skill_view) says where each kind stands.
const SOUND_WAIT_MS: int = 3000
const SOUND_HOLD: Dictionary = {"learn": "sound skill: learn", "teach": "sound skill: teach"}
## kind -> {state: "opening" | "on", at_ms, id, args}
var _sound: Dictionary = {}
## kind -> why its last start was refused (the practice's or the microphone's)
var _sound_why: Dictionary = {}
## True while the seam is re-entered for an act this block took.
var _wb_through: bool = false


## The acts lane W-b routes (download, cast, birth_set) and the starts and
## stops of a sound skill; null for any other act, which runs as before.
func _wire_b_act(id: String, args: Dictionary) -> Variant:
	var r: Object = ring()
	if r == null and [Spine.ACT_DOWNLOAD, Spine.ACT_CAST, Spine.ACT_BIRTH_SET].has(id):
		return {"ok": false, "reason": "the ring is gone"}
	match id:
		"download":
			return r.pack_fetch.download_requested(String(args.get("pack", "")))
		"cast":
			return r.tick_time.cast_tapped(r.last_tick.get("X"), live, _now_ms)
		"birth_set":
			return r.tick_time.birth_set(args, tz_rules())
		"learn_record_start":
			if args.get("senses") is Array and (args.get("senses") as Array).has("sound"):
				return _sound_start("learn", id, args)
		"teach_practice_start":
			var rec: Dictionary = skill_store.by_name(String(args.get("skill", "")))
			if rec.is_empty():
				rec = skill_store.by_id(String(args.get("skill", "")))
			if (rec.get("senses", []) as Array).has("sound"):
				return _sound_start("teach", id, args)
		"learn_record_finish", "learn_record_discard":
			if _sound.has("learn"):
				return _sound_stop("learn", id, args)
		"teach_practice_done", "teach_practice_skip":
			if _sound.has("teach"):
				return _sound_stop("teach", id, args)
	return null


## The act as the seam runs it (re-entered past this block).
func _wb_act(id: String, args: Dictionary) -> Dictionary:
	_wb_through = true
	var out: Dictionary = act(id, args)
	_wb_through = false
	return out


func _sound_start(kind: String, id: String, args: Dictionary) -> Dictionary:
	if _sound.has(kind) and String((_sound[kind] as Dictionary)["state"]) == "opening":
		return {"ok": false, "reason": "the microphone is opening"}
	if not _granted("sound") or _sound.has(kind):
		return _wb_act(id, args)
	hold_mic(String(SOUND_HOLD[kind]), true)
	_sound_why.erase(kind)
	if live_senses().has("sound"):
		return _sound_begin(kind, id, args)
	_sound[kind] = {"state": "opening", "at_ms": _now_ms, "id": id, "args": args.duplicate(true)}
	return {"ok": true, "reason": "opening the microphone", "opening": true}


## The start itself, the sound reading: on, or refused and the hold released.
func _sound_begin(kind: String, id: String, args: Dictionary) -> Dictionary:
	var out: Dictionary = _wb_act(id, args)
	if bool(out.get("ok", false)):
		_sound[kind] = {"state": "on", "at_ms": _now_ms}
	else:
		_sound.erase(kind)
		_sound_why[kind] = String(out.get("reason", ""))
		hold_mic(String(SOUND_HOLD[kind]), false)
	return out


## A stop of a sound skill: the act runs, and the hold goes once the skill is
## no longer open (a stop during the wait gives the wait up).
func _sound_stop(kind: String, id: String, args: Dictionary) -> Dictionary:
	var opening: bool = String((_sound[kind] as Dictionary)["state"]) == "opening"
	var out: Dictionary = _wb_act(id, args)
	var t: Variant = practice.learn_state(_now_ms)
	var still: bool = (t != null and String((t as Dictionary)["state"]) != "finished") if kind == "learn" \
		else practice.teach_state(_now_ms) != null
	if opening or not still:
		_sound.erase(kind)
		hold_mic(String(SOUND_HOLD[kind]), false)
	return out


## Leaving or closing ends sound work, including a start awaiting its first level.
func _stop_sound_skills() -> void:
	if _sound.has("learn"):
		_sound_stop("learn", "learn_record_finish", {})
	if _sound.has("teach"):
		while practice.teach_state(_now_ms) != null:
			_sound_stop("teach", "teach_practice_skip", {})
		if _sound.has("teach"):
			_sound_stop("teach", "teach_practice_skip", {})
	if not mic_held() and is_instance_valid(live):
		live.close_mic()


## Each tick, after the live poll: a start waiting for the sound is made once
## it reads, or given up.
func _sound_step(now_ms: int) -> void:
	for kind: String in _sound.keys():
		var s: Dictionary = _sound[kind]
		if String(s["state"]) != "opening":
			continue
		if live_senses().has("sound"):
			_sound_begin(kind, String(s["id"]), s["args"] as Dictionary)
		elif now_ms - int(s["at_ms"]) > SOUND_WAIT_MS or not _granted("sound"):
			_sound.erase(kind)
			hold_mic(String(SOUND_HOLD[kind]), false)
			_sound_why[kind] = String(live.sound_reading(now_ms).get("absent", "the microphone gave no level"))


## The tick's sound_skill: {learn, teach}, each null (none), {state: "opening"
## | "on", why: null} or {state: "refused", why}.
func sound_skill_view() -> Dictionary:
	var out: Dictionary = {}
	for kind: String in SOUND_HOLD:
		if _sound.has(kind):
			out[kind] = {"state": String((_sound[kind] as Dictionary)["state"]), "why": null}
		elif _sound_why.has(kind):
			out[kind] = {"state": "refused", "why": _sound_why[kind]}
		else:
			out[kind] = null
	return out
# (wire-b end)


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
		out.append({"kind": Spine.RADIO.sense, "organ": "halteres", "door": "imu", "t_ms": t, "t_ns": t * 1_000_000, "value": value})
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


## (bc1) The phone's time-zone rules for the birth ask (ixloc/4 tz_offset_s), or no
## callable when this host has none (a PC): the birth by city is then refused, never guessed.
func tz_rules() -> Callable:
	return Callable(place, "tz_offset_s") if place_reader() else Callable()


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
	# (gd4) the loc reader: metres from this run's first fix, in memory only (no place is stored or sent)
	_fix_ll = {"lat": lat, "lon": lon}
	if _first_ll.is_empty():
		_first_ll = _fix_ll.duplicate()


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
	held.hold_s = {"walk": _cfg_int("acts.body_hold_s", 600), "night": 21600, "heading": 60}
	sample["local_hour"] = Clock.the().local_hour_f()
	var bearing: Dictionary = compass(now_ms)
	sample["compass"] = bearing.get("value")
	var focused: bool = bool(r.senses.screen_on())
	_frame = sample.get("frame")
	for pending: Dictionary in r.journal.pending():
		_apply(pending, now_ms)
	for cid in _unmarked.duplicate():
		if r.journal.mark_applied(cid, now_ms) or bool(r.journal.find(cid).get("applied", false)):
			_unmarked.erase(cid)
	var out: Array = []
	var place_reading: Dictionary = _place_reading(now_ms)
	if _stay_new and place_reading.has("value") and not _fed_stays.has(_stay_cell):
		if not _place_feed_ids.has(_stay_cell):
			_place_feed_ids[_stay_cell] = Crypto.new().generate_random_bytes(32).hex_encode()
		var act: Dictionary = {"kind": "sensed", "completion_id": "place:" + String(_place_feed_ids[_stay_cell]),
			"act": "new place", "line": 2, "need": "seeking", "addon": "place", "source": "coarse place", "frame": _frame}
		var result: Dictionary = commit(act, now_ms)
		if bool(result.get("ok", false)) or bool(result.get("duplicate", false)):
			_fed_stays[_stay_cell] = true
		out.append(result)
	for act in held.step(sample, now_ms, int(wall_ms.call()), focused):
		out.append(commit(act as Dictionary, now_ms))
	if is_instance_valid(live):
		if practice.teach_state(now_ms) != null:  # no scan, no score while nobody practises
			practice.teach_tick(live.rows_between(now_ms - 4000, now_ms), now_ms)
			_teach_match_proof(now_ms)
	return out


# -- learn / teach ----------------------------------------------------------------

## The senses the newest live row carries, if it is fresh.
func live_senses() -> Array:
	if not is_instance_valid(live) or live.row_count() == 0:
		return []
	var rows: Array = live.rows_between(_now_ms - PracticeScript.FRESH_MS, _now_ms)
	if rows.is_empty():
		return []
	return PracticeScript.row_senses(rows[rows.size() - 1] as Dictionary)


func _learn_record_save(name: String) -> Dictionary:
	# A name already taken is refused before the brain encodes anything: the
	# encode is the slow part (seconds on a phone without the native brain).
	if name.strip_edges() != "" and not skill_store.by_name(name).is_empty():
		return {"ok": false, "reason": "'%s' is already a skill" % name.strip_edges()}
	var id: String = "skill-%d-%d" % [int(wall_ms.call()), skill_store.records.size()]
	var r: Dictionary = practice.learn_record_save(name, id, int(wall_ms.call()))
	if not bool(r.ok):
		return r
	var rec: Dictionary = r.record
	var kept: Dictionary = skill_store.add(rec)
	if not bool(kept.ok):
		practice.learn_unsaved(rec)
		return {"ok": false, "reason": String(kept.reason)}
	practice.learn_saved()
	_corner(CornersScript.skill_recorded(corners, true))
	_skill_why[String(rec.id)] = ""
	var learned: Dictionary = commit({"kind": "sensed", "completion_id": "learned:" + String(rec.id),
		"addon": "+".join(PackedStringArray(rec.senses)), "source": "skill:" + String(rec.name),
		"line": 1, "need": "reward", "act": "learned:" + String(rec.name), "skill_id": String(rec.id),
		"frame": _frame if _frame is Dictionary else {"place": null, "time": {"t_ms": _now_ms}, "body": null}}, _now_ms)
	print("hexy proof: learn_save %s samples=%d" % [String(rec.name), int(r.get("draft_samples", 0))])
	if rec.has("examples"):
		ProofScript.raw("learn_saved %s %s examples=%d" % [String(rec.get("input", "-")), String(rec.name), int(rec.examples)])
	if skill_exchange != null:
		skill_exchange.advert_saved(String(rec.name))
	return {"ok": true, "reason": String(r.reason), "skill": _skill_row(rec), "feed": learned,
		"draft_samples": int(r.get("draft_samples", 0))}


func _teach_practice_start(name: String) -> Dictionary:
	var rec: Dictionary = skill_store.by_name(name)
	if rec.is_empty():
		rec = skill_store.by_id(name)
	if rec.is_empty():
		if skill_store.records.is_empty():
			return {"ok": false, "reason": "nothing taught yet — show me something"}
		return {"ok": false, "reason": "no skill named '%s'" % name}
	var started: Dictionary = practice.teach_practice_start(rec, live_senses(), _now_ms, int(wall_ms.call()))
	if bool(started.ok):
		_teach_match_said = ""
		ProofScript.raw("teach_start %s" % String(rec.name))
		var note: String = _teach_rule_note()
		if note != "":
			started["note"] = note
	return started


## (t9) THE COIN RULE, said once: practising feeds Hexy at most once a local day. The sentence is
## returned on the first practice ever started (kept beside the receipts, so a restart does not say it
## again); "" afterwards.
const TEACH_RULE: String = "practising feeds Hexy once a day"

func _teach_rule_note() -> String:
	var r: Object = ring()
	if r == null:
		return ""
	var path: String = String(r.receipts.path) + ".teach.json"
	if _teach_told == null:
		var got: Dictionary = SafeWriteScript.read_json(path)
		_teach_told = got.get("value") is Dictionary and bool((got.value as Dictionary).get("rule_told", false))
	if bool(_teach_told):
		return ""
	if not SafeWriteScript.write_json(path, {"rule_told": true}):
		return ""
	_teach_told = true
	return TEACH_RULE


## (t9) Whether a practice already fed Hexy today (the local day, from the signed receipts, so it holds
## across a restart). A receipt that cannot be read counts as fed: nothing is fed on a guess.
func _practice_fed_today() -> bool:
	var r: Object = ring()
	if r == null:
		return true
	var feeds: Variant = r.journal.feeds_since(int(wall_ms.call()) - 2 * 86_400_000)
	if not (feeds is Array):
		return true
	var today: int = Clock.the().local_day_index()
	for value: Variant in feeds:
		var receipt: Dictionary = value
		if receipt.has("feed") and String(receipt.get("act", "")).begins_with("recognised:") 				and receipt.get("wallet_day") is Dictionary and int((receipt.wallet_day as Dictionary).get("day", -1)) == today:
			return true
	return false


## (t9) "hexy proof: teach_match <skill> score=<0..1> held_ms=<n>", when either moved.
func _teach_match_proof(now_ms: int) -> void:
	var st: Variant = practice.teach_state(now_ms)
	if st == null or st.get("match") == null:
		return
	var line: String = "teach_match %s score=%.2f held_ms=%d" % [String(st.skill), float(st.match), roundi(float(st.held_s) * 1000.0)]
	if line != _teach_match_said:
		_teach_match_said = line
		ProofScript.raw(line)


## (t9) The practice log's dots, one per saved skill: how long since it was practised (-1 = never), and
## how many Hexys recognised it in practice (the teacher's receipts of the exchange).
func teach_dots() -> Array:
	var out: Array = []
	var wall: int = int(wall_ms.call())
	var logged: Array = practice_log.rows() if practice_log != null else []
	for value: Variant in skill_store.records:
		var rec: Dictionary = value
		var id: String = String(rec.get("id", ""))
		var last: int = practice_log.last_practice_ms(id, String(rec.get("name", ""))) if practice_log != null else -1
		# (gd2) the practices completed (the practice log's rows of this skill): the sense card's how-well bar
		var done: int = logged.filter(func(l): return l is Dictionary and (String((l as Dictionary).get("skill_id", "")) == id
			or String((l as Dictionary).get("skill_name", "")) == String(rec.get("name", "")))).size()
		out.append({"id": id, "name": String(rec.get("name", "")), "held": String(rec.get("from_id", "")) != "", "done": done,
			"days": PracticeLogScript.days_since(-1, last, wall),
			"taught": int(skill_relations.learners_of(id)) if skill_relations != null else 0,
			"available": bool(_skill_row(rec).available)})
	# The skills bought from a Hexy come first (the ones the person came to practise), then their own.
	out.sort_custom(func(x: Dictionary, y: Dictionary) -> bool: return bool(x.held) and not bool(y.held))
	return out


## (t9) THE MOVEMENT SHOWN: while a step is practised, the recorded step's prototype window as lanes
## (a reading of the stored skill) and the last two seconds of the person's own rows on the same lanes.
## null when nothing is practised; empty lanes when the record carries no prototype.
func teach_view(now_ms: int) -> Variant:
	var at: Dictionary = practice.teach_at()
	if at.is_empty():
		return null
	var rec: Dictionary = skill_store.by_id(String(at.id))
	var columns: Array = rec.get("columns", []) as Array
	var demo: Dictionary = {}
	if int(at.step) < columns.size():
		demo = PracticeScript.SkillsScript.demo_of(columns[int(at.step)] as Dictionary, int(at.channels))
	var lanes: Array = []
	if not demo.is_empty() and is_instance_valid(live):
		lanes = PracticeScript.lanes_of(live.rows_between(now_ms - 4000, now_ms), at.senses as Array, demo.mid as Array, demo.span as Array)
	return {"skill": String(rec.get("name", "")), "step": int(at.step) + 1, "demo": demo.get("lanes", []), "live": lanes}


## A teach step result; a completion takes the one route (commit, then feed).
func _learned(r: Dictionary) -> Dictionary:
	if not r.has("completion"):
		return r
	var c: Dictionary = r.completion
	var act: Dictionary = {"kind": "sensed", "completion_id": String(c.completion_id),
		"addon": "+".join(PackedStringArray(c.senses)), "source": "skill:%s" % String(c.name),
		"line": 1, "need": "reward", "act": "recognised:%s" % String(c.name),
		"frame": _frame if _frame is Dictionary else {"place": null, "time": {"t_ms": _now_ms}, "body": null},
		"evidence": {"match": float(c.match), "held_s": float(c.held_s), "steps": int(c.steps)},
		"skill_id": String(c.skill)}
	# (t9) Practising feeds the economy once a local day: a second recognition the same day is still
	# signed and still sent to the seller, and feeds nothing.
	var once: bool = _practice_fed_today()
	if once:
		act["feeds"] = false
	var committed: Dictionary = commit(act, _now_ms)
	if once and bool(committed.get("ok", false)):
		committed["reason"] = TEACH_RULE
	ProofScript.raw("teach_feed %s fed=%s reason=%s" % [String(c.name), str(bool(committed.get("fed", false))).to_lower(),
		TEACH_RULE if once else ("first today" if bool(committed.get("fed", false)) else String(committed.get("reason", "")))])
	_corner(CornersScript.skill_practised(corners, true))
	# (wire-a)
	# (t9) The seller hears the recognition whether or not it fed today.
	if skill_exchange != null:
		skill_exchange.recognised(String(c.skill))
	# (wire-a end)
	practice_log.append({"skill_id": String(c.skill), "skill_name": String(c.name), "sensor_confirmed": int(c.steps),
		"self_reported": false, "elapsed_ms": int(c.to_ms) - int(c.from_ms)})
	# (gd6 B) a practice scored at or above the pass line (the completion's own gate): the day counts
	coach_day(String(c.skill), "practise")
	var out: Dictionary = r.duplicate()
	out.erase("completion")
	out["completed"] = committed
	if bool(committed.get("fed", false)):
		out["reason"] = String(r.reason) + " · reward cells stimulated"
	else:
		out["reason"] = String(r.reason) + " · not credited: %s" % String(committed.get("reason", ""))
	return out


func _skill_row(rec: Dictionary) -> Dictionary:
	var why: String = String(_skill_why.get(String(rec.id), ""))
	# (wire-a)
	var paid: bool = skill_exchange == null or bool(skill_exchange.row_state(rec).available)
	var trig: Dictionary = trigger_of(rec)
	return {"id": String(rec.id), "name": String(rec.name), "need": null, "line": null,
		"steps": int(rec.steps), "senses": (rec.get("senses", []) as Array).duplicate(),
		"at_ms": int(rec.get("at_ms", 0)), "available": why == "" and paid,
		"why": why if why != "" else "payment is void" if not paid else null,
		# (gd2) the sense card's readings: who it came from, the examples it was learnt from, its input
		"from_id": String(rec.get("from_id", "")), "from_name": String(rec.get("from_name", "")), "origin_id": String(rec.get("origin_id", "")), "examples": int(rec.get("examples", 0)), "input": String(rec.get("input", "")),
		# (gd3) what it triggers, how often Hexy saw it, the yes so far, its last score, why Hexy cannot watch for it ("" = it can)
		"then": String(trig.then), "seen": int(trig.seen), "confirmed": int(trig.yes), "score": trig.score, "on": bool(trig.on),
		"watch": watch_refusal(rec),
		# (gd4) gesture or state, and whether its state holds now
		"kind": String(rec.get("kind", PracticeScript.KIND_GESTURE)), "held": _held.has(String(rec.id)),
		# (gd6 B) the daily coach: "day k/3" or "habit"
		"coach": _coach_row(rec)}
	# (wire-a end)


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
	var feeds: bool = bool(act.get("feeds", true))
	if feeds and not _valid_feed(act):
		return {"ok": false, "reason": _feed_refusal(act)}
	if feeds and (r.brain.character == null or r.brain.character.get_fullness(line - 1) == null):
		return {"ok": false, "reason": "no cells for this line"}
	var row: Dictionary = act.duplicate(true)
	row.erase("feeds")
	row["time_ms"] = int(wall_ms.call())
	if feeds:
		row["feed"] = {"line": line, "act": String(act.get("act", "")), "source": String(act.get("source", ""))}
	# (wire-a)
	if feeds:
		row["wallet_day"] = Clock.the().local_day()
	# (wire-a end)
	var cid: String = String(act.get("completion_id", ""))
	if cid.begins_with("teach:"):
		for old_id: String in PracticeScript.completion_aliases(cid):
			if old_id != cid and not r.journal.find(old_id).is_empty():
				return {"ok": false, "reason": "already committed: fed nothing", "completion_id": cid, "duplicate": true}
	var signed: Dictionary = r.journal.sign(row)
	if not bool(signed.get("ok", false)):
		return {"ok": false, "reason": signed.get("reason", ""), "completion_id": cid}
	if bool(signed.get("duplicate", false)):
		return {"ok": false, "reason": "already committed: fed nothing", "completion_id": cid, "duplicate": true}
	if String(act.get("kind", "")) == "sensed" and feeds and bool(act.get("attested", true)):
		_corner(CornersScript.act_completed(corners, true))
		var act_day: int = Clock.the().local_day_index()
		_corner(CornersScript.act_after_missed_day(corners, _previous_act_day, act_day))
		_previous_act_day = act_day
		_save_corners()
	if not feeds:
		return {"ok": true, "fed": false, "reason": "committed, nothing fed", "completion_id": cid}
	return _apply(signed, now_ms)

## (gd4, coin check) Why _valid_feed refused `act`, in words. The rhythm of the gd3
## trigger proof (tr2 / tr4) said "this act cannot confirm that line": the Fold joined
## 13 s after the beat began, so the roster AT THE START (session.roster_at(at)) held
## one phone, under Spine.ROOM_MIN_MEMBERS -- the rule (a coin for an act shared from
## its start), not the one-coin-a-day rule and not a counting fault; the words now say so.
func _feed_refusal(act: Dictionary) -> String:
	if int(act.get("line", 0)) == 6 and String(act.get("act", "")) == "together rhythm" and act.get("evidence") is Dictionary:
		var roster: Variant = (act.evidence as Dictionary).get("roster")
		if roster is Array and (roster as Array).size() < Spine.ROOM_MIN_MEMBERS:
			return "the rhythm began with %d phone: a phone that joins after the beat starts shares no coin" % (roster as Array).size()
	return "this act cannot confirm that line"


func _valid_feed(act: Dictionary) -> bool:
	if String(act.get("kind", "")) != "sensed" or String(act.get("source", "")).is_empty():
		return false
	var name: String = String(act.get("act", ""))
	match int(act.get("line", 0)):
		1:
			if name.begins_with("learned:"):
				var rec: Dictionary = skill_store.by_id(String(act.get("skill_id", "")))
				return not rec.is_empty() and int(rec.get("steps", 0)) > 0 and not (rec.get("senses", []) as Array).is_empty()
			return name.begins_with("recognised:") and float(act.get("evidence", {}).get("match", 0.0)) >= 0.7 and float(act.get("evidence", {}).get("held_s", 0.0)) >= 2.0
		2: return name == "new place" and String(act.get("addon", "")) == "place"
		3: return name == "walk" and String(act.get("addon", "")) == "body"
		4: return name == "night" and String(act.get("addon", "")) == "body"
		5: return name == "heading" and String(act.get("addon", "")) == "body"
		# (wire-a)
		6:
			if name == "together rhythm" and String(act.get("source", "")) == "mesh" and String(act.get("addon", "")) == "people":
				var evidence: Variant = act.get("evidence")
				if not (evidence is Dictionary):
					return false
				var proof: Dictionary = evidence as Dictionary
				var roster: Variant = proof.get("roster")
				var result: Variant = proof.get("result")
				return String(proof.get("act", "")) != "" and roster is Array and (roster as Array).size() >= Spine.ROOM_MIN_MEMBERS \
					and result is Dictionary and not (result as Dictionary).is_empty()
			if name == TOGETHER_ACT:
				return _together_feed_valid(act)
			return _company_feed_valid(act)
		# (wire-a end)
	return false # Social confirmations arrive in B6/B10/B11.


func _apply(receipt: Dictionary, now_ms: int) -> Dictionary:
	var r: Object = ring()
	var feed: Dictionary = receipt.get("feed", {})
	var cid: String = String(receipt.get("completion_id", ""))
	var fed: Dictionary = {"ok": true}
	if not _fed_here.has(cid):
		fed = r.brain.feed(int(feed.get("line", 0)), String(feed.get("act", "")), String(feed.get("source", "")), now_ms)
		if bool(fed.get("ok", false)):
			_fed_here[cid] = true
	# (wire-a)
	var coin: Dictionary = {"minted": false, "why": String(fed.get("reason", "the line was not fed")), "balance": 0}
	if bool(fed.get("ok", false)):
		coin = _mint_feed(receipt)
		refresh_habits()
	# (wire-a end)
	if bool(fed.get("ok", false)) and not r.journal.mark_applied(cid, now_ms) and not _unmarked.has(cid):
		_unmarked.append(cid)
	return {"ok": bool(fed.get("ok", false)), "reason": "committed and fed" if bool(fed.get("ok", false)) else fed.get("reason", ""), "completion_id": cid, "receipt": receipt.get("event_id"), "line": feed.get("line"), "need": receipt.get("need"), "act": feed.get("act"), "source": feed.get("source"), "time_ms": receipt.get("time_ms"), "fed": bool(fed.get("ok", false)), "coin": coin}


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

## (b6w) A start was made since the last Allow all tap (see the header: once,
## never in a loop).
var _mesh_tried: bool = false
## The permissions Nearby needs here, read from the link once (null: not yet).
var _mesh_needs_cache: Variant = null


## Called before every sample: start the mesh once its permissions are on
## record. Nothing here retries a refused start.
func _follow_mesh() -> void:
	var r: Object = ring()
	if r == null or bool(r.mesh.started) or _mesh_tried:
		return
	if _mesh_missing(true).is_empty():
		_start_mesh()


## THE ONE CALLER OF Mesh.start. The name it sends is "hexy-" and the first
## 8 of its key's id (the id every message proves); with no link the facade
## says absent at once and no key is made.
func _start_mesh() -> Dictionary:
	var r: Object = ring()
	if r == null:
		return {"ok": false, "reason": "the ring is gone"}
	_mesh_tried = true
	r.mesh.link_after_ms = _cfg_int("mesh.link_after_s", 10) * 1000
	var name: String = ""
	if bool(r.mesh.has_link()):
		var k: CryptoKey = r.mesh.key if r.mesh.key != null else Ledger.load_or_mint_key()
		if k != null:
			name = IdentityScript.short_name(Ledger.hexy_id(k))
	# (f1) Chat belongs to Connect: it listens from the start, wallet or no wallet.
	_listen_chat()
	# (wire-a)
	_wire_exchanges()
	# (wire-a end)
	return r.mesh.start(name)


## (f1) THE ONE PLACE the chat listener is connected: Mesh.chat_heard ->
## _together_chat_heard, once (guarded), where the mesh starts. It does not
## depend on the wallet or on a link (_wire_exchanges returns early on both),
## and _close_exchanges leaves it alone: chat is Connect's, not an exchange's.
func _listen_chat() -> void:
	var r: Object = ring()
	# The product Mesh always has chat_heard (mc1); a stand-in mesh may not.
	if r == null or not r.mesh.has_signal("chat_heard"):
		return
	if not r.mesh.chat_heard.is_connected(_together_chat_heard):
		r.mesh.chat_heard.connect(_together_chat_heard)


## (f1) Whether the chat listener is on the mesh now (the tests read it).
func chat_listening() -> bool:
	var r: Object = ring()
	return r != null and r.mesh.has_signal("chat_heard") and r.mesh.chat_heard.is_connected(_together_chat_heard)


## (f1) The chat listener leaves with the mesh (close, before Mesh.stop).
func _stop_chat() -> void:
	var r: Object = ring()
	if r != null and r.mesh.has_signal("chat_heard") and r.mesh.chat_heard.is_connected(_together_chat_heard):
		r.mesh.chat_heard.disconnect(_together_chat_heard)


## The permissions Nearby needs on this phone (the plugin's word).
func _mesh_needs() -> PackedStringArray:
	if _mesh_needs_cache == null:
		var r: Object = ring()
		if r == null:
			return PackedStringArray()
		_mesh_needs_cache = r.mesh.needs()
	return _mesh_needs_cache as PackedStringArray


## The mesh's permissions not granted; with unasked_only, only those with no
## Allow all tap on record either (what keeps the mesh from starting).
func _mesh_missing(unasked_only: bool) -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()
	var had: PackedStringArray = asked()
	for p in _mesh_needs():
		if _perm_granted(p) or (unasked_only and had.has(p)):
			continue
		out.append(p)
	return out


## (b6w) THE MESH'S STATE, as the tick and the screen read it:
## {state: "on" | "waiting" | "absent", why: null while on, allow: true when
## the reason is a permission not granted (05's one handle: Allow all)}.
func mesh_view() -> Dictionary:
	var r: Object = ring()
	if r == null:
		return {"state": "absent", "why": "the ring is gone", "allow": false}
	var st: String = String(r.mesh.state())
	if st == "on":
		return {"state": "on", "why": null, "allow": false}
	var missing: PackedStringArray = _mesh_missing(false)
	if not missing.is_empty():
		var why: String = DENIED
		for p in missing:
			if not asked().has(p):
				why = UNKNOWN
		if why == DENIED and _round_open():
			return {"state": "waiting", "why": ASKING, "allow": false}
		return {"state": "absent", "why": why, "allow": true}
	return {"state": "waiting" if st == "waiting" else "absent", "why": String(r.mesh.why()), "allow": false}


## Called by the ring after the brain stepped: one beat of the mesh; each new
## link is the connection act, committed (attested) then fed.
func after_step(state: Dictionary, now_ms: int) -> Array:
	# (wire-a)
	_wire_mesh_tick(state, now_ms)
	# (wire-a end)
	var r: Object = ring()
	if r == null or not bool(r.mesh.started):
		return []
	return commit_links(r.mesh.pump(now_ms, state.get("X")), now_ms)


## THE CONNECTION ACT, per link: a receipt keyed "link:<peer's key id>:<day>"
## (a restart the same day mints nothing again), naming mine (own_id,
## mesh.my_id()), at most mesh.link_receipts_per_day a day whatever ids are
## claimed. NOT ATTESTED: the receipt is minted with attested = false and
## feeds nothing -- the connection need stays the Character's rule (only an
## attested source).
func commit_links(links: Array, now_ms: int) -> Array:
	var r: Object = ring()
	var out: Array = []
	var day: String = Clock.the().local_date_of(int(wall_ms.call()))
	var cap: int = _cfg_int("mesh.link_receipts_per_day", 3)
	var mine: String = String(r.mesh.my_id())
	for link in links:
		_corner(CornersScript.hexy_linked(corners, true))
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
			"addon": "people", "source": "mesh", "line": 6, "need": "connection",
			"act": "another Hexy near: %s" % String(link.name), "attested": false, "feeds": false,
			"why_unfed": "linked; connection not restored: a link is not an attested act in this build",
			"peer_id": String(link.id), "own_id": mine,
			"frame": _frame if _frame is Dictionary else {"place": null, "time": {"t_ms": now_ms}, "body": null}}, now_ms))
	return out


func _share_send(name: String, peer: String) -> Dictionary:
	var r: Object = ring()
	if r == null:
		return {"ok": false, "reason": "the ring is gone"}
	var rec: Dictionary = skill_store.by_name(name)
	if rec.is_empty():
		return {"ok": false, "reason": "no record named '%s'" % name}
	var payload: Dictionary = {}
	for k in ["name", "senses", "channels", "samples", "steps", "step_seconds", "columns"]:
		payload[k] = rec.get(k)
	return r.mesh.send_offer(peer, String(rec.name), payload)


## Why a received skill record is not one this build can hold ("" = fine):
## the channel count must be one the live senses make (body 6, sound 1, both
## 7) and match its senses; 1..16 steps. A saved skill names no line.
## So no remote record makes this brain load a pack for an arbitrary
## contract.
static func _invalid_skill(rec: Dictionary) -> String:
	var senses: Array = rec.get("senses", []) as Array if rec.get("senses") is Array else []
	for x in senses:
		if not PracticeScript.ORDER.has(String(x)):
			return "unknown sense '%s'" % str(x)
	var channels: int = int(rec.get("channels", 0))
	if channels < 1 or channels != PracticeScript.channels_of(senses):
		return "channels %d do not match senses %s" % [channels, str(senses)]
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
	# (wire-a)
	return {"ok": false, "reason": "use skill_request to receive this skill for one coin"}
	# (wire-a end)


# -- the prompt ----------------------------------------------------------------------

func _prompt(text: String) -> Dictionary:
	var t: String = text.strip_edges()
	if t == "":
		return {"ok": false, "reason": "nothing to send: the prompt is empty"}
	_prompt_ms = _now_ms
	# (port batch 7) THE JUNCTION (ix64-hexy sense_wiring._on_look_asked L349-360): with the
	# loop on, a line for this phone goes to the mind with hands; a refusal (off, busy, no
	# mind wired = no model loaded) falls through to the path below unchanged.
	if agent_ask.is_valid() and not _voice_awaiting and bool(agent_ask.call(t)):
		return {"ok": true, "reason": "asked", "kept": null}
	# (ch1) The model live and free: Qwen is asked (front.gd composer_send).
	# Busy: refused as the original refuses, the line kept (the person's own
	# drop is already in the stream). No model: Hexy's hexagram speech.
	var r: Object = ring()
	if _voice_state != VOICE_LOADED or r == null or r.qwen == null:
		_voice_say(_voice_speech(), "answer")
		return {"ok": true, "reason": "hexagrams", "said": (_voice_said.back() as Dictionary).duplicate(), "kept": null}
	if bool(r.qwen.busy()) or _voice_awaiting:
		return {"ok": false, "reason": "answering", "kept": t}
	_voice_raw = ""
	_voice_done_seen = false
	r.qwen.set_moment(_voice_moment())
	var done: Signal = r.qwen.ask(t)
	if not bool(r.qwen.last_ask_accepted()):
		return {"ok": false, "reason": "answering", "kept": t}
	_voice_awaiting = true
	_voice_ask_ms = _now_ms
	_voice_asks += 1
	done.connect(_voice_typed_done.bind(_voice_asks), CONNECT_ONE_SHOT)
	return {"ok": true, "reason": "asked", "kept": null}


# -- packs ---------------------------------------------------------------------------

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
			voice = "absent: no voice pack on this device (%s)" % why
	# (ch1) What the ring did with the picked pack: loaded or its reason.
	if _voice_state == VOICE_LOADED:
		voice = "loaded"
	elif _voice_state != "" and _voice_why != null:
		voice = "%s: %s" % [_voice_state, String(_voice_why)]
	var dir: String = FlyConnectomeScript.resolve_pack_dir()
	var brain: String = "present" if dir != "" else "absent: no %s on this device" % FlyConnectomeScript.PACK_DIR_NAME
	return {"voice": voice, "brain": brain}


# -- the voice (ch1) -----------------------------------------------------------------
##
## THE CHAT ANSWERS AS HEXY (build-order B12a; intent.md D38, D39, D41).
## The size is the memory gate's pick (ModelStore.pick_for_ram on the measured
## memory, the same read packs.gd's download makes); no pick, nothing loads.
## The picked pack, full and verified on disk at the first tick or when the
## fetch says `fetched(tier, true)`, is loaded once (mnn.load_tier). The
## original never loads by hand: Mnn.try_generate loads the floor lazily at
## the first ask; the port loads the pick at the first tick (record B12a),
## so the first typed line does not wait on the load.
## Until it is loaded Hexy speaks in hexagrams and nothing is asked.
##
## TICK KEY `chat` (voice_tick):
##   {answering: bool, model: {state, tier, why}, said: [{n, kind, text}]}
## state: loaded | loading (st2: on the plugin's worker) | absent (no pack on disk) | filling (the fetch is on it) |
## failed (the load refused) | unpicked (memory unknown); tier: the pick or
## null; why: null when loaded. said: Hexy's lines, n rising, kind "answer"
## (to a typed line) or "thought" (Hexy's own, ThoughtDrive); the screen
## model shows each n once.

const VOICE_LOADED: String = "loaded"
## (st2) The pick is loading on the plugin's worker (the tick never waits on it).
const VOICE_LOADING: String = "loading"
const VOICE_SAID_MAX: int = 8
## TEST SEAMS (the product never sets them): the memory in bytes, a tier's
## disk state ({state}), and the load itself (tier -> bool).
static var voice_ram: Callable = Callable()
static var voice_disk: Callable = Callable()
static var voice_loader: Callable = Callable()
var _voice_state: String = ""
var _voice_tier: Variant = null
var _voice_why: Variant = null
var _voice_loads: int = 0
var _voice_awaiting: bool = false
var _voice_asks: int = 0
## The tick's clock when the typed ask began; the answering mark falls at the
## earliest of done, a cancel, a rejected ask, or VOICE_ANSWER_MAX_MS after it.
var _voice_ask_ms: int = 0
const VOICE_ANSWER_MAX_MS: int = 60000
var _voice_raw: String = ""
var _voice_n: int = 0
var _voice_said: Array = []
var _voice_drive: ThoughtDrive = null
var _voice_fetch: Object = null
## (st2) THE START-UP HOLD: while true the pick is not loaded (the app's first
## frame comes first); the app lets go of it after the frame is drawn.
var voice_held: bool = false


## Called by the ring right after the voice is bound: the raw reply is heard
## before Qwen reads it (so an empty or JSON reply is seen as the model gave
## it), Qwen's own answers on the store's beat become thoughts.
func voice_wire(qwen: Object, mnn: Object) -> void:
	mnn.token.connect(_voice_token)
	mnn.done.connect(_voice_done)
	qwen.answer_ready.connect(_voice_answer_ready)
	_voice_drive = ThoughtDrive.new()
	_voice_drive.register("thought", _voice_think)


## The raw reply: the stream as it comes, replaced by done's text when the
## runtime gives one (Qwen's own rule, _on_done).
func _voice_token(t: String) -> void:
	_voice_raw += t


func _voice_done(text: String) -> void:
	_voice_done_seen = true
	if text.strip_edges() != "":
		_voice_raw = text


## One tick of the voice: follow the pack, maybe think, and the tick key.
func voice_tick(now_ms: int) -> Dictionary:
	_voice_follow()
	if _voice_awaiting and now_ms - _voice_ask_ms >= VOICE_ANSWER_MAX_MS:
		# A model that never says done: the mark falls, the speech once, and
		# a late done of this ask is ignored (the ask number moves on).
		_voice_awaiting = false
		_voice_asks += 1
		var rr: Object = ring()
		if rr != null and rr.get("mnn") != null:
			rr.mnn.cancel()
		_voice_say(_voice_speech(), "answer")
	var r: Object = ring()
	if r != null and r.qwen != null:
		r.qwen.set_moment(_voice_moment())
	if _voice_drive != null and _voice_state == VOICE_LOADED and r != null and r.qwen != null:
		_voice_drive.step(now_ms, {"qwen_busy": bool(r.qwen.busy()) or _voice_awaiting,
			"typing": _prompt_ms >= 0 and now_ms - _prompt_ms < 1000})
	return {"answering": _voice_awaiting,
		"model": {"state": _voice_state, "tier": _voice_tier, "why": _voice_why},
		"said": _voice_said.duplicate(true)}


## How many loads were tried (for tests: once per pack).
func voice_loads() -> int:
	return _voice_loads


func _voice_follow() -> void:
	var r: Object = ring()
	if r == null:
		return
	if r.pack_fetch != null and is_instance_valid(r.pack_fetch.fetch) and r.pack_fetch.fetch != _voice_fetch:
		_voice_fetch = r.pack_fetch.fetch
		_voice_fetch.fetched.connect(_voice_fetched)
	if voice_held:
		return
	if _voice_state == VOICE_LOADING:
		_voice_settle()
		return
	if _voice_state == VOICE_LOADED or _voice_state == "failed":
		return
	var ram: int = int(voice_ram.call()) if voice_ram.is_valid() else ModelStore.measured_ram_bytes()
	var pick: Dictionary = ModelStore.pick_for_ram(ram)
	if pick.is_empty():
		_voice_set("unpicked", null, "the phone's memory is not known: no size is picked")
		return
	var tier: String = String(pick["tier"])
	var view: Dictionary = r.pack_fetch.view() if r.pack_fetch != null else {}
	if view.get("tier") is String and String(view["tier"]) == tier and String(view.get("state", "")) in ["downloading", "verifying"]:
		_voice_set("filling", tier, "the %s pack is coming in" % tier)
		return
	var disk: Dictionary = voice_disk.call(tier) if voice_disk.is_valid() else ModelFetch.tier_disk_state(tier)
	if String(disk.get("state", "")) != ModelFetch.STATE_FULL:
		_voice_set("absent", tier, "no verified %s pack on this phone" % tier)
		return
	_voice_load(tier)


## The fetch finished a pack: the pick, verified, is loaded now.
func _voice_fetched(tier: String, ok: bool, _reason: String) -> void:
	if not ok or _voice_state == VOICE_LOADED or voice_held:
		return
	var ram: int = int(voice_ram.call()) if voice_ram.is_valid() else ModelStore.measured_ram_bytes()
	var pick: Dictionary = ModelStore.pick_for_ram(ram)
	if pick.is_empty() or String(pick["tier"]) != tier:
		return
	_voice_load(tier)


func _voice_load(tier: String) -> void:
	var r: Object = ring()
	if r == null or r.mnn == null:
		return
	_voice_loads += 1
	var ok: bool = bool(voice_loader.call(tier)) if voice_loader.is_valid() else bool(r.mnn.load_tier(tier))
	if ok and not voice_loader.is_valid() and r.mnn.has_method("loading") and bool(r.mnn.loading()):
		# (st2) the load runs on the plugin's worker: "loading" until it is up
		_voice_set(VOICE_LOADING, tier, "the %s voice is loading" % tier)
		return
	if ok:
		_voice_set(VOICE_LOADED, tier, null)
		return
	var why: String = String(r.mnn.tier_refusal(tier)) if not voice_loader.is_valid() else ""
	if why == "" and not voice_loader.is_valid():
		why = String(r.mnn.why_unavailable())
	_voice_set("failed", tier, why if why != "" else "the runtime refused the %s pack" % tier)


## (st2) A load under way: loaded once the runtime is up, failed when its
## worker finished without it. Asked each tick; it never waits.
func _voice_settle() -> void:
	var r: Object = ring()
	if r == null or r.mnn == null or bool(r.mnn.loading()):
		return
	var tier: Variant = _voice_tier
	if bool(r.mnn.speaks()):
		_voice_set(VOICE_LOADED, tier, null)
	else:
		var why: String = String(r.mnn.why_unavailable())
		_voice_set("failed", tier, why if why != "" else "the runtime refused the %s pack" % str(tier))


func _voice_set(state: String, tier: Variant, why: Variant) -> void:
	if state != _voice_state or why != _voice_why:
		_packs = {}
	_voice_state = state
	_voice_tier = tier
	_voice_why = why


## The answer to a typed line (the ask's own done): "" is a refusal or a
## cancel, nothing is said; raw JSON or empty is replaced by the speech.
func _voice_typed_done(text: String, ask_n: int) -> void:
	if ask_n != _voice_asks or not _voice_awaiting:
		return
	_voice_awaiting = false
	if not _voice_done_seen:
		return  # refused or cancelled: the runtime never finished
	_voice_say(_voice_shown(text), "answer")


## Whether the runtime finished the current ask (a cancel never does).
var _voice_done_seen: bool = false


## (port batch 7) THE AGENT'S DOOR (scripts/integration/agent_chat.gd). `agent_ask`
## (text) -> bool is AgentLoop.ask behind the chat; invalid: no agent mounted.
var agent_ask: Callable = Callable()


## While the loop runs the chat shows Hexy answering and the thought beat holds off,
## exactly as for a typed Qwen ask.
func agent_answering(on: bool) -> void:
	_voice_awaiting = on
	if on:
		_voice_ask_ms = _now_ms
		_voice_asks += 1


## The loop's answer as a chat line by Hexy. It already passed the original's own scrub
## (AgentLoop law 6, plain_answer), so the port's line guard is not asked again.
func agent_answer(text: String) -> void:
	if text.strip_edges() == "":
		return
	_voice_n += 1
	_voice_said.append({"n": _voice_n, "kind": "answer", "text": text})
	if _voice_said.size() > VOICE_SAID_MAX:
		_voice_said = _voice_said.slice(_voice_said.size() - VOICE_SAID_MAX)


## A thought (Qwen on its own beat): shown only when it is a sentence.
func _voice_answer_ready(text: String) -> void:
	if _voice_awaiting or _voice_state != VOICE_LOADED or text.strip_edges() == Mnn.NO_VOICE:
		return
	var shown: String = _voice_shown(text)
	if shown != "" and not _voice_json(_voice_raw) and _voice_raw.strip_edges() != "":
		_voice_say(shown, "thought")


func _voice_think() -> bool:
	var r: Object = ring()
	if r == null or r.qwen == null or _voice_awaiting:
		return false
	_voice_raw = ""
	_voice_done_seen = false
	r.qwen.ask(Qwen.THOUGHT_QUESTION, true)
	return bool(r.qwen.last_ask_accepted())


## What reaches the screen: the clipped reply, or the speech when the model
## gave nothing or a JSON object / list (bare or fenced).
func _voice_shown(text: String) -> String:
	var r: Object = ring()
	if _voice_raw.strip_edges() == "" or _voice_json(_voice_raw) or _voice_json(text):
		return _voice_speech()
	var out: String = String(r.qwen.clip(text.strip_edges())) if r != null and r.qwen != null else text.strip_edges()
	return out if out.strip_edges() != "" else _voice_speech()


## THE RULE: an answer that, trimmed, holds a `{` or a `[` anywhere (a `}` or
## `]` after it, or only the end of the text, as a truncated one) or a code
## fence is JSON for this screen and is not shown; the speech takes its place.
static func _voice_json(text: String) -> bool:
	var t: String = text.strip_edges()
	return t.contains("{") or t.contains("[") or t.contains("```")


## HEXY'S SPEECH WITHOUT A MODEL (D30): the port's plain sentence for the
## lowest line (the tick's ask, lines.gd: "<line> is lowest: <its act>") and
## nothing else; with no ask, the reading's own quiet words. Never an error
## text. (bg1) It used to be the figure's title in three scripts ("2 · kūn ·
## O Receptivo") for every message: the figure's name belongs on 07.
func _voice_speech() -> String:
	var r: Object = ring()
	var lang: String = Qwen.language
	var last: Dictionary = r.last_tick if r != null and r.get("last_tick") is Dictionary else {}
	var ask: Variant = last.get("ask")
	if ask is Dictionary and (ask as Dictionary).get("line") != null and String((ask as Dictionary).get("text", "")).strip_edges() != "":
		return String((ask as Dictionary)["text"]).strip_edges()
	return String(ReadingWords.SAY_UNREADABLE[ReadingWords.lang(lang)])


## WHAT HEXY KNOWS WHEN IT ANSWERS, from the last tick only (Qwen.moment_line
## writes it): its six lines and figure X, the person's figure H, the six
## senses (a line's value or absent), the Hexys linked now, the phone's
## language. A value the tick does not hold is left out. No name: the port
## keeps none the person gave (mesh.start uses a minted short name).
func _voice_moment() -> Dictionary:
	var r: Object = ring()
	var t: Dictionary = r.last_tick if r != null and r.get("last_tick") is Dictionary else {}
	var m: Dictionary = {}
	if t.get("X") is int:
		m["lines"] = int(t["X"])
	for k in ["number_X", "name_X", "number_H", "name_H"]:
		if t.get(k) != null:
			m[k] = t[k]
	if t.get("human_lines") is Array and (t["human_lines"] as Array).size() == 6:
		m["senses"] = (t["human_lines"] as Array).duplicate()
	if t.get("links") is Array:
		var names: Array = []
		for l in t["links"]:
			if not (l is Dictionary):
				continue
			for key in ["name", "peer", "id"]:
				if String((l as Dictionary).get(key, "")) != "":
					names.append(String(l[key]))
					break
		m["linked"] = names
	if Qwen.language != "":
		m["language"] = Qwen.language
	return m


## (fx1, g546) Lines the guard held back (line_guard.gd): kept in memory, never printed or shown.
const LineGuardScript = preload("res://scripts/logic/voice/line_guard.gd")
var voice_silent: Array = []
const VOICE_SILENT_MAX: int = 20


func _voice_say(text: String, kind: String) -> void:
	if not LineGuardScript.well_formed(text):
		voice_silent.append({"kind": kind, "text": text})
		if voice_silent.size() > VOICE_SILENT_MAX:
			voice_silent = voice_silent.slice(voice_silent.size() - VOICE_SILENT_MAX)
		return
	_voice_n += 1
	_voice_said.append({"n": _voice_n, "kind": kind, "text": text})
	if _voice_said.size() > VOICE_SAID_MAX:
		_voice_said = _voice_said.slice(_voice_said.size() - VOICE_SAID_MAX)


# -- settings, leave, the needs -----------------------------------------------------

func _setting_set(key: String, value: Variant) -> Dictionary:
	if key == AUTO_CHAT_KEY:
		# (mc1) 08's per-act switch for the chat together, kept with the corners.
		if not value is bool:
			return {"ok": false, "reason": "%s is on or off" % AUTO_CHAT_KEY}
		auto_chat = bool(value)
		_save_corners()
		return {"ok": true, "reason": "%s = %s" % [key, str(auto_chat)], "key": key, "value": auto_chat}
	if key == "k":
		if not (value is int or value is float) or float(value) != floorf(float(value)) or int(value) < 1 or int(value) > 8:
			return {"ok": false, "reason": "habit days is 1 to 8"}
		habit_days = int(value)
		_save_corners()
		refresh_habits()
		return {"ok": true, "reason": "habit days kept"}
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


func _map_close() -> Dictionary:
	_stop_sound_skills()
	var r: Object = ring()
	if r == null:
		return {"ok": false, "reason": "the ring is gone"}
	var last: Dictionary = r.last_tick if r.get("last_tick") is Dictionary else {}
	var doc: Dictionary = {
		"at_ms": int(wall_ms.call()),
		"H": last.get("H"), "X": last.get("X"), "d": last.get("d"),
		"H_why": null if last.get("H") != null else "absent at leave: " + _absent_lines(last),
		"X_why": null if last.get("X") != null else "no character",
		"needs": null, "needs_why": "cell levels restart at rest",
	}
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


## (bg1) The OS's grants, read once per tick (the ring's clock `_now_ms`) and
## again only after a request: Android's getGrantedPermissions walks the whole
## manifest and logs a warning with a stack trace for each permission this OS
## does not know (FOREGROUND_SERVICE_CONNECTED_DEVICE below Android 14), so a
## read per check (a dozen per tick, more from the frames) flooded logcat.
var _grants_at: int = -2
var _grants_cache: PackedStringArray = PackedStringArray()


func _os_granted() -> PackedStringArray:
	if _grants_at == _now_ms:
		return _grants_cache
	var got: Variant = os_granted.call() if os_granted.is_valid() else PackedStringArray()
	_grants_cache = PackedStringArray(got) if (got is PackedStringArray or got is Array) else PackedStringArray()
	_grants_at = _now_ms
	return _grants_cache


## (bg1) The next check reads the OS again (a request made, an answer come, the
## app back in front).
func forget_grants() -> void:
	_grants_at = -2


func _on_answer(_permission: String, _granted_now: bool) -> void:
	forget_grants()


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
	return _perm_granted(String(DECLARED[sense]))


func _perm_granted(perm: String) -> bool:
	if is_android:
		return _os_granted().has(perm)
	return asked().has(perm)


## (b6w) Whether a declared permission is asked on this phone: the mesh's only
## where Nearby needs it here (mesh.needs()); the others always.
func _needed(key: String) -> bool:
	if String(key) == "steps":
		return not is_android or int(OS.get_version().get_slice(".", 0)) >= 10
	if not String(key).begins_with("mesh_"):
		return true
	return _mesh_needs().has(String(DECLARED[key]))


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
		Spine.SENSE_SIGHT: _granted("sight") if DECLARED.has("sight") else null,
		Spine.SENSE_PLACE: _granted("place") if place_reader() else null,
		Spine.SENSE_SOUND: _granted("sound"),
		Spine.SENSE_BODY: true if motion else null,
		Spine.SENSE_PEOPLE: {"granted": true, "built in": true, "no reader": null}.get(_people_permission(), false),
		Spine.SENSE_PROMPT: true,
	}


## Each sense's permission state, as 02's tiles and 08's rows name it:
## "granted", "denied" (this app's Allow all asked, not granted: denied or
## blocked), "asked" (the dialogs are still up), "unknown" (not granted, no
## Allow all tap on record: what Android did before is not known here),
## "no reader" (none in this build or on this device), "built in" (no
## permission: motion and compass, the prompt, the mesh where Nearby needs
## none). people stands for the mesh's group: "no reader" with no Nearby here.
func permissions() -> Dictionary:
	var r: Object = ring()
	var motion: bool = bool(r.has_motion_sensors) if r != null else false
	var out: Dictionary = {Spine.SENSE_SIGHT: "no reader", Spine.SENSE_BODY: "built in" if motion else "no reader",
		Spine.SENSE_PEOPLE: _people_permission(), Spine.SENSE_PROMPT: "built in"}
	for sense in DECLARED:
		if String(sense).begins_with("mesh_"):
			continue
		if sense == "place" and not place_reader():
			out[sense] = "no reader"
		elif _granted(sense):
			out[sense] = "granted"
		elif not asked().has(String(DECLARED[sense])):
			out[sense] = "unknown"
		else:
			out[sense] = "asked" if _round_open() else "denied"
	return out


## The mesh's group as one state (02's people tile, 08's row): "no reader"
## (no Nearby here), "built in" (Nearby needs no dialog here), else granted /
## unknown / asked / denied as for any sense.
func _people_permission() -> String:
	var r: Object = ring()
	if r == null or not bool(r.mesh.has_link()):
		return "no reader"
	if _mesh_needs().is_empty():
		return "built in"
	var missing: PackedStringArray = _mesh_missing(false)
	if missing.is_empty():
		return "granted"
	for p in missing:
		if not asked().has(p):
			return "unknown"
	return "asked" if _round_open() else "denied"


## The declared permissions not granted with no Allow all tap of this app on
## record: while any is, Allow all is due on 01. A phone that tapped Allow
## all before the mesh shipped finds the mesh's group here, and only it.
func not_on_record() -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()
	var had: PackedStringArray = asked()
	for sense in DECLARED:
		if not _needed(String(sense)):
			continue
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
## (lb1) act body_sense {on?}: Live's front-camera body sense on or off (the
## switch turns when `on` is left out). A camera not granted is refused in
## plain words; this act never asks Android (Allow all is the one requester).
func _body_sense(args: Dictionary) -> Dictionary:
	if body == null:
		return {"ok": false, "reason": "the ring is gone"}
	var want: bool = bool(args.get("on")) if args.get("on") is bool else not bool(body.on)
	var camera_why: String = ""
	if not _granted("sight"):
		var why: String = _not_granted_why("sight")
		camera_why = {UNKNOWN: "the camera is not allowed yet: Allow all is on 01", ASKING: "the camera waits for Android's dialog"}.get(why, "the camera is " + DENIED)
	return body.switch(want, _now_ms, camera_why)


## (port batch 3) creature_organ._creature_tick's one line, once a second on the ring's beat:
## ambient.sample(accelerometer magnitude, on screen, wall-clock ms).
func _ambient_sample(now_ms: int) -> void:
	if _ambient_ms >= 0 and now_ms - _ambient_ms < AMBIENT_EVERY_MS:
		return
	_ambient_ms = now_ms
	var a: Variant = MotionSeamScript.accelerometer()
	var mag: float = (a as Vector3).length() if a is Vector3 else 0.0
	var wall: int = Clock.wall_now_ms()
	ambient.sample(mag, not MotionSeamScript.off_screen, wall)
	if _ambient_proof_ms < 0 or now_ms - _ambient_proof_ms >= AMBIENT_PROOF_MS:
		_ambient_proof_ms = now_ms
		ProofScript.raw("live_ambient samples=%d moving=%d night_still=%d screen_off=%d accel=%.2f" % [
			int(ambient.get("_samples")), int(ambient.get("_moving")), int(ambient.get("_night_still")),
			int(ambient.get("_screen_off")), mag])


## (port batch 3) creature_organ.bind: ambient.evidence -> feed(line, strength, source).
func _on_ambient(line: int, strength: float, source: String) -> void:
	var r: Object = ring()
	var fed: Dictionary = r.brain.feed(line, "ambient", source, _now_ms) if r != null and r.get("brain") != null else {"ok": false, "reason": "no brain"}
	ProofScript.raw("live_ambient evidence line=%d strength=%.3f fed=%s %s" % [line, strength, str(bool(fed.get("ok", false))), String(fed.get("reason", ""))])


## Live's body reading for the tick (body_live.gd view).
func body_view(now_ms: int) -> Dictionary:
	return body.view(now_ms) if body != null else {"on": false, "why": "", "peer": {}}


## The body sense's telemetry for the sixteen ({} while it is off).
func body_telemetry() -> Dictionary:
	return body.telemetry() if body != null else {}


func _allow_all(only: PackedStringArray = PackedStringArray()) -> Dictionary:
	if not only.is_empty():
		# (gd6, build 750) one permission the person's own tap asks for (the loc card's precise
		# place): the same one requester, that permission alone
		for p: String in only:
			if os_request_one.is_valid():
				os_request_one.call(p)
		forget_grants()
		var loop0: MainLoop = Engine.get_main_loop()
		if loop0 != null and not loop0.on_request_permissions_result.is_connected(_on_answer):
			loop0.on_request_permissions_result.connect(_on_answer)
		return {"ok": true, "reason": ""}
	var r: Object = ring()
	var missing: PackedStringArray = PackedStringArray()
	for sense in DECLARED:
		if _needed(String(sense)) and not _granted(sense):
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
		forget_grants()
		var loop: MainLoop = Engine.get_main_loop()
		if loop != null and not loop.on_request_permissions_result.is_connected(_on_answer):
			loop.on_request_permissions_result.connect(_on_answer)
	var saved: bool = true
	for k in Consents.KEYS:
		saved = Consents.remember(String(k), true) and saved
	var perms: PackedStringArray = PackedStringArray()
	for sense in DECLARED:
		if _needed(String(sense)):
			perms.append(String(DECLARED[sense]))
	saved = Consents.remember_asked(perms) and saved
	for p in perms:
		if not _asked_here.has(p):
			_asked_here.append(p)
	_follow_place()
	# (b6w) The mesh starts right after the tap: the plugin waits for the
	# grant and starts by itself on Android's answer. A start refused before
	# is tried this once more.
	var r_mesh: Object = ring()
	if r_mesh != null and not bool(r_mesh.mesh.started):
		_start_mesh()
	var g: Dictionary = grants()
	var pending: PackedStringArray = PackedStringArray()
	for sense in [Spine.SENSE_SIGHT, Spine.SENSE_SOUND, Spine.SENSE_PLACE, Spine.SENSE_PEOPLE]:
		if is_android and g.get(sense) == false:
			pending.append(String(sense))
	var names: PackedStringArray = PackedStringArray()
	for sense in asked_now:
		var word: String = {Spine.SENSE_SOUND: "the microphone", Spine.SENSE_PLACE: "coarse place", Spine.SENSE_SIGHT: "the camera", "steps": "your steps"}.get(sense,
			"Hexys near" if String(sense).begins_with("mesh_") else sense)
		if not names.has(word):
			names.append(word)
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
	_wire_slow.clear()  # (b186) an act may change what the slow reads hold: read them fresh next tick
	if not IDS.has(id):
		return {"ok": false, "reason": "not built: %s" % id}
	_packs = {}  # an action may change what is on the device
	_rows_dirty = true
	# (wire-b)
	if not _wb_through:
		var wired: Variant = _wire_b_act(id, args)
		if wired != null:
			return wired
	# (wire-b end)
	# (ad2)
	if id in [Spine.ACT_ADDON_INSTALL_FILE, Spine.ACT_ADDON_REQUEST, Spine.ACT_ADDON_INSTALL_ACCEPT]:
		return _addon_act(id, args)
	# (ad2 end)
	match id:
		# (wire-a)
		"skill_request", "skill_confirm", "skill_refuse", "skill_retry":
			return _exchange_act(id, args)
		# (wire-a end)
		"allow_all":
			return _allow_all()
		"body_sense":
			return _body_sense(args)
		"skill_bind":
			return _skill_bind(args)
		"skill_answer":
			return _skill_answer(args)
		"quiet_set":
			return _quiet_set(args)
		"learn_try":
			return practice.learn_try(_now_ms)
		"skill_toggle":
			return _skill_toggle(args)
		"skill_forget":
			return _skill_forget(args)
		"social_save":
			return _social_save(args)
		"social_answer":
			return _social_answer(args)
		"place_precise":
			return _place_precise(bool(args.get("on", false)))
		"learn_record_start":
			var started: Dictionary = practice.learn_record_start(String(args.get("need", "")), live_senses(), args.get("senses", []) as Array, _now_ms,
				bool(args.get("auto", false)), String(args.get("input", "")), bool(args.get("explicit", false)))
			if bool(started.get("ok", false)):
				print("hexy proof: learn_record start 0")
				if bool(args.get("explicit", false)) and is_instance_valid(live):
					# (gd5) the room just before: the gate's baseline and the first try's "before"
					for row in live.rows_between(_now_ms - PRIME_MS, _now_ms):
						practice.learn_row(row)
			return started
		"learn_record_pause":
			var paused: Dictionary = practice.learn_record_pause(_now_ms)
			if bool(paused.get("ok", false)):
				print("hexy proof: learn_record pause %d" % int(practice._draft.get("elapsed_ms", 0)))
			return paused
		"learn_record_resume":
			var resumed: Dictionary = practice.learn_record_resume(_now_ms)
			if bool(resumed.get("ok", false)):
				print("hexy proof: learn_record resume %d" % int(practice._draft.get("elapsed_ms", 0)))
			return resumed
		"learn_record_finish":
			var stopped: Dictionary = practice.learn_record_finish(_now_ms)
			if bool(stopped.get("ok", false)):
				print("hexy proof: learn_record stop %d" % int(practice._draft.get("elapsed_ms", 0)))
			return stopped
		"learn_record_save":
			return _learn_record_save(String(args.get("name", "")))
		"learn_record_discard":
			return practice.learn_record_discard()
		"teach_practice_start":
			return _teach_practice_start(String(args.get("skill", "")))
		"teach_practice_done":
			return _learned(practice.teach_practice_done(_now_ms))
		"teach_practice_skip":
			return _learned(practice.teach_practice_skip(_now_ms))
		"setting_set":
			return _setting_set(String(args.get("key", "")), args.get("value"))
		"prompt":
			return _prompt(String(args.get("text", "")))
		"match_tap":
			return _match_tap(String(args.get("peer", "")))
		# (ws) acts together: one tap each, a thin call into the holder (together.gd).
		"act_start", "act_join", "act_leave", "act_stop", "song_pause", "song_resume":
			return _together_act(id, args)
		"range_retry":
			var rr: Object = ring()
			if rr == null or rr.get("together") == null:
				return {"ok": false, "reason": "the ring is gone"}
			var h2h_clock: Variant = original_tap(rr, "clock", String(args.get("peer", "")))
			if h2h_clock is Dictionary:
				return h2h_clock
			rr.together.retry_range(String(args.get("peer", "")))
			return {"ok": true, "reason": ""}
		"share_send":
			return _share_send(String(args.get("record", "")), String(args.get("peer", "")))
		"share_keep":
			return _share_keep(String(args.get("event", "")))
		"share_refuse":
			var r: Object = ring()
			return r.mesh.answer(String(args.get("event", "")), "refused") if r != null else {"ok": false, "reason": "the ring is gone"}
		"chat_leave":
			return _together_chat_end(true, LEAVE_SAID)
		"map_close":
			return _map_close()
		"together_chat":
			return _together_chat_act(args)
		"open_settings":
			return _open_settings()
	return {"ok": false, "reason": "not built: %s" % id}

## Availability controls the words, never which line is selected.
func line_senses(sample: Dictionary, now_ms: int) -> Dictionary:
	var signals: Array = sample.get("signals", [])
	var body: bool = signals.size() > 2 and signals[2] is Dictionary and signals[2].has("value") and not String(signals[2].get("source", "")).is_empty()
	var sound: bool = signals.size() > 1 and signals[1] is Dictionary and signals[1].has("value") and not String(signals[1].get("source", "")).is_empty()
	var place_ok: bool = _place_reading(now_ms).has("value")
	var heading_ok: bool = compass(now_ms).has("value")
	var skill_ok: bool = (body or sound) and bool(practice.skills.available().get("ok", false))
	return {Spine.LINE_REWARD: {"ok": skill_ok, "why": "no live motion or sound source with a skill matcher"},
		Spine.LINE_SEEKING: {"ok": place_ok, "why": String(_place_reading(now_ms).get("absent", "no coarse place"))},
		Spine.LINE_AROUSAL: {"ok": body, "why": "no motion reading"},
		Spine.LINE_CALM: {"ok": body, "why": "no motion reading; night needs Hexy open"},
		Spine.LINE_HEADING: {"ok": heading_ok, "why": String(compass(now_ms).get("absent", "no compass"))},
		Spine.LINE_COMPANY: {"ok": false, "why": "gatherings and teaching each other are not sensed in this build"}}
# (wire-a)


func _close_exchanges() -> void:
	var r: Object = ring()
	if r != null:
		# (f1) chat_heard is not here: chat is Connect's (_listen_chat / _stop_chat).
		var sigs: Array = [r.mesh.linked, r.mesh.wallet_heard, r.mesh.history_heard, r.mesh.pumped]
		for sig: Signal in sigs:
			for connection: Dictionary in sig.get_connections():
				var callback: Callable = connection.callable
				if callback.get_object() in [self, wallet_exchange, skill_exchange]:
					sig.disconnect(callback)
	if wallet != null:
		for sig: Signal in [wallet.entry_added, wallet.effect_changed]:
			for connection: Dictionary in sig.get_connections():
				var callback: Callable = connection.callable
				if callback.get_object() in [wallet_exchange, skill_exchange]:
					sig.disconnect(callback)
	if skill_exchange != null and skill_exchange.ended.is_connected(_exchange_ended):
		skill_exchange.ended.disconnect(_exchange_ended)
	if skill_exchange != null and skill_exchange.sold.is_connected(_exchange_sold):
		skill_exchange.sold.disconnect(_exchange_sold)
	wallet_exchange = null
	skill_exchange = null

## (fx1) loaded where it is first used, not with this script: it is off the first frame's path
const RelationsScript_PATH: String = "res://scripts/logic/journal/skill_relations.gd"
## (fx1) loaded where it is first used, not with this script: it is off the first frame's path
const RecordGateScript_PATH: String = "res://scripts/logic/journal/skill_record.gd"
const TangleScript = preload("res://scripts/logic/journal/tangle.gd")
const HistoryScript = preload("res://scripts/logic/journal/lines_history.gd")
## (fx1) loaded where it is first used, not with this script: it is off the first frame's path
const HistoryCardScript_PATH: String = "res://scripts/logic/journal/history_card.gd"
## (fx1) loaded where it is first used, not with this script: it is off the first frame's path
const PeerHistoriesScript_PATH: String = "res://scripts/logic/journal/peer_histories.gd"
## (fx1) loaded where it is first used, not with this script: it is off the first frame's path
const WalletExchangeScript_PATH: String = "res://scripts/logic/mesh/wallet_exchange.gd"
## (fx1) loaded where it is first used, not with this script: it is off the first frame's path
const SkillExchangeScript_PATH: String = "res://scripts/logic/mesh/skill_exchange.gd"
## (fx1) loaded where it is first used, not with this script: it is off the first frame's path
const WedgeScript_PATH: String = "res://scripts/logic/q6/wedge_trigram.gd"
const WALLET_ENTRIES: int = 50
var wallet = null
var history = null
## (hx1) Received history cards per Hexy (peer_histories.gd), and the hour
## index my card last went to each Hexy linked directly.
var peer_histories = null
var _card_sent: Dictionary = {}
var skill_relations = null
var wallet_exchange = null
var skill_exchange = null
var _wallet_built: bool = false
var _wallet_pending: Dictionary = {}
var _exchange: Dictionary = {}
var _exchange_retry_ms: int = -1
var _observed_skill_names: Dictionary = {}
var _company_seen: Dictionary = {}
var _gathering_pending: Array = []

## The receipt path also scopes these stores for isolated rings. One install key.
func _ensure_wallet() -> void:
	if _wallet_built:
		return
	_wallet_built = true
	var r: Object = ring()
	var key: CryptoKey = r.mesh.key if r.mesh.key != null else Ledger.load_or_mint_key()
	if key == null:
		return
	r.mesh.key = key
	wallet = TangleScript.new("", key, String(r.receipts.path) + ".wallet.json")
	wallet.load_web()
	# Recover a feed whose coin write was interrupted after the journal applied it.
	var feeds: Variant = r.journal.feeds_since(0)
	if feeds is Array:
		for receipt: Dictionary in feeds:
			if bool(receipt.get("applied", false)) and receipt.get("wallet_day") is Dictionary:
				_mint_feed(receipt)

## The coin of one applied feed: {minted, why, balance}. (ck3) Every road out
## answers with its reason, so the act that asked (together.gd, a rhythm) can
## say exactly one coin_mint or coin_none line; nothing is printed here.
func _mint_feed(receipt: Dictionary) -> Dictionary:
	_ensure_wallet()
	if wallet == null:
		return {"minted": false, "why": "no wallet on this phone (no key)", "balance": 0}
	if not receipt.get("wallet_day") is Dictionary:
		return {"minted": false, "why": "the feed carries no local day", "balance": wallet.balance(wallet.me)}
	var day: Dictionary = receipt.wallet_day
	var cid: String = String(receipt.get("completion_id", ""))
	# A repeat feed is ordinary; do not emit a refusal on every tick or replay.
	if wallet._minted(wallet.me, int(receipt.line), int(day.day)):
		_wallet_pending.erase(cid)
		return {"minted": false, "why": "already fed today (line %d)" % int(receipt.line), "balance": wallet.balance(wallet.me)}
	var got: Dictionary = wallet.mint(receipt, day)
	if bool(got.get("ok", false)):
		_wallet_pending.erase(cid)
		return {"minted": true, "why": "", "balance": wallet.balance(wallet.me), "id": String(got.get("id", ""))}
	_wallet_pending[cid] = receipt.duplicate(true)
	return {"minted": false, "why": String(got.get("reason", "the wallet refused the coin")), "balance": wallet.balance(wallet.me)}

func _wire_exchanges() -> void:
	_ensure_wallet()
	if wallet == null or wallet.fault() != "" or wallet_exchange != null or not ring().mesh.has_link():
		return
	var r: Object = ring()
	wallet_exchange = load(WalletExchangeScript_PATH).new(r.mesh, wallet)
	wallet_exchange.settled.connect(_wallet_settled)
	skill_relations = load(RelationsScript_PATH).new(String(r.receipts.path) + ".relations.json")
	skill_relations.load_records()
	skill_exchange = load(SkillExchangeScript_PATH).new(r.mesh, wallet, skill_store,
		_restore_exchange, _forget_exchange, skill_relations, _exchange_compatible)
	skill_exchange.ended.connect(_exchange_ended)
	skill_exchange.sold.connect(_exchange_sold)
	r.mesh.linked.connect(_history_linked)
	r.mesh.history_heard.connect(_history_heard)

func _exchange_compatible(rec: Dictionary) -> bool:
	var mb: Object = practice.skills._engine(int(rec.get("channels", 0)))
	return mb != null and load(RecordGateScript_PATH).check_brain(rec, mb.state()) == ""

func _restore_exchange(rec: Dictionary) -> Dictionary:
	var result: Dictionary = practice.skills.restore(rec.columns, int(rec.channels))
	_skill_why[String(rec.id)] = "" if bool(result.ok) else String(result.reason)
	_rows_dirty = true
	return result

func _forget_exchange(rec: Dictionary) -> void:
	practice.skills.forget(String(rec.id), int(rec.steps), int(rec.channels))
	_skill_why.erase(String(rec.id))
	_rows_dirty = true

func _history_linked(peer: String) -> void:
	if history == null:
		return
	var value: Dictionary = history.give(String(ring().mesh.my_id()))
	var rows: Array = value.rows
	# History grows across days; keep each signed message below the mesh ceiling.
	for offset in range(0, rows.size(), 64):
		var page: Dictionary = value.duplicate()
		page.rows = rows.slice(offset, offset + 64)
		ring().mesh.send_history(peer, [page])

func _history_heard(peer: String, items: Array) -> void:
	for item: Variant in items:
		# (hx1) A history card: checked against the signed sender and my hour;
		# a malformed one is dropped with one log line, never a chat line.
		if load(HistoryCardScript_PATH).is_card(item):
			var now_t: int = _hour_now()
			var why: String = load(HistoryCardScript_PATH).check(item, peer, now_t)
			if why != "" or now_t < 0:
				print("history card from %s dropped: %s" % [peer, why if why != "" else "no hour"])
			elif _peer_histories() != null:
				peer_histories.take(item, now_t)
		elif item is Dictionary and String(item.get("hexy", "")) == peer:
			history.take(item)

## (hx1) My UTC hour index on the ring's one clock (cards are stamped in UTC,
## so a phone in another zone is not refused); -1 with no clock.
func _hour_now() -> int:
	var r: Object = ring()
	if r == null or r.tick_time == null or r.tick_time.clock == null:
		return -1
	return int(r.tick_time.clock.wall_ms()) / 3_600_000

## (hx1) My local hour index: where my own rows sit in the history.
func _local_hour_now() -> int:
	var c: Object = ring().tick_time.clock
	return int(c.local_day_index()) * load(HistoryCardScript_PATH).HOURS + int(c.local_seconds_of_day()) / 3600

func _peer_histories() -> Object:
	if peer_histories == null and ring() != null and ring().receipts != null:
		peer_histories = load(PeerHistoriesScript_PATH).new(String(ring().receipts.path) + ".peer_histories.json")
	return peer_histories

## (hx1) Once per hour of link, after the wallet's entries (sent on linking by
## the wallet exchange): my history card to each Hexy linked directly. Sent
## only through the mesh, whose fabric signs every envelope.
func _history_cards(out: Dictionary) -> void:
	var r: Object = ring()
	if history == null or r == null or not bool(r.mesh.started) or r.mesh.key == null:
		return
	var now_t: int = _hour_now()
	var linked: Dictionary = {}
	var peers: Variant = r.mesh.peers()
	for peer: Dictionary in (peers if peers is Array else []):
		if bool(peer.linked) and bool(peer.direct):
			linked[String(peer.id)] = true
	# A Hexy unlinked keeps its sent hour until the hour turns: a relink in
	# the same hour sends nothing again.
	for id: Variant in _card_sent.keys():
		if not linked.has(id) and int(_card_sent[id]) != now_t:
			_card_sent.erase(id)
	var card: Dictionary = {}
	for id: String in linked:
		if int(_card_sent.get(id, -1)) == now_t:
			continue
		if card.is_empty():
			card = load(HistoryCardScript_PATH).make(String(r.mesh.my_id()), now_t, history, out.get("periods"), _local_hour_now())
			if card.is_empty():
				return
		if r.mesh.send_history(id, [card]):
			_card_sent[id] = now_t

## (hx1) The tick's `peer_histories`: {count, peers: [{hexy, t, figure}]};
## null with no store (no ring or no clock).
func peer_histories_view() -> Variant:
	var now_t: int = _hour_now()
	if now_t < 0 or _peer_histories() == null:
		return null
	var v: Dictionary = peer_histories.view(now_t)
	# One write a tick at most, and only when a card or a drop changed it.
	peer_histories.flush()
	return v

## The facing reading is shared by the radar and the existing mesh advert.
func radar_facing() -> Dictionary:
	return place.facing() if place != null and place.has_method("facing") else {}


## (b186, A22 fps: the ring's 'wire' lap ~100 ms, 'after_step' ~80 ms) what changes slowly
## (the birth Moon, the add-on share, the lanes' view, today's figure) is read once a WIRE_SLOW_MS.
const WIRE_SLOW_MS: int = 1000
var _wire_slow_ms: int = -1000000
var _mesh_slow_ms: int = -1000000
var _wire_slow: Dictionary = {}


static func slow_due(last_ms: int, now_ms: int) -> bool:
	return now_ms - last_ms >= WIRE_SLOW_MS or now_ms < last_ms


func _wire_mesh_tick(_state: Dictionary, now_ms: int) -> void:
	var r: Object = ring()
	var facing: Dictionary = radar_facing()
	r.mesh.set_facing(facing)
	var mesh_slow: bool = slow_due(_mesh_slow_ms, now_ms)
	if mesh_slow:
		_mesh_slow_ms = now_ms
	# (gd6) my birth Moon rides the hello so the friend's Connect draws both Moons
	if mesh_slow and r.mesh.has_method("set_moon"):
		var bf: Variant = r.tick_time.birth_figure() if r.get("tick_time") != null else null
		var mo: Variant = ((bf as Dictionary).get("design", {}) as Dictionary).get("moon") if bf is Dictionary else null
		r.mesh.set_moon([int(mo["king_wen"]), int(mo["line"])] if mo is Dictionary else [])
	r.mesh.set_wedge(load(WedgeScript_PATH).wedge_of_heading(deg_to_rad(float(facing.deg))) if facing.has("deg") else -1)
	if skill_exchange != null and bool(r.mesh.started) and (now_ms - _exchange_retry_ms >= 5000 or _exchange_retry_ms < 0):
		_exchange_retry_ms = now_ms
		# A skill the brain cannot hold is not advertised: re-read which names are for sale (the brain loads late).
		skill_exchange.refresh_names()
		for peer: Dictionary in r.mesh.peers():
			if bool(peer.linked) and bool(peer.direct):
				wallet_exchange.retry(String(peer.id))
				skill_exchange.retry_peer(String(peer.id))
	if skill_exchange != null and mesh_slow:
		for peer: Dictionary in r.mesh.peers():
			var peer_id: String = String(peer.get("id", ""))
			var names: Array = peer.get("skills", []) if peer.get("skills") is Array else []
			var prior: Array = _observed_skill_names.get(peer_id, [])
			for name in names:
				if not prior.has(name):
					skill_exchange.observe_peer(peer_id, [name])
			_observed_skill_names[peer_id] = names.duplicate()

## Run after pump: room events and company refer to the same mesh reading.
func wire_tick(out: Dictionary, state: Dictionary, now_ms: int) -> void:
	out["radar_facing"] = radar_facing()
	# (gd4) every reader in its unit, and Hexy's quiet
	out["readers"] = readers_view()
	out["quiet"] = quiet_view()
	# (ad2) The add-on share hears this ring's mesh; its lines and offers are the key `addon_share`.
	var rr: Object = ring()
	var slow: bool = slow_due(_wire_slow_ms, now_ms)
	if slow:
		_wire_slow_ms = now_ms
	if rr != null and rr.get("addon_host") != null and rr.addon_host.share != null:
		if slow or not _wire_slow.has("addon_share"):
			rr.addon_host.share.bind(rr.mesh)
			_wire_slow["addon_share"] = rr.addon_host.share.view()
		out["addon_share"] = _wire_slow["addon_share"]
	if state.get("open") is Array and (state.open as Array).size() == 6:
		_corner(CornersScript.born(corners, true))
	if out.get("ask") is Dictionary and not (out.ask as Dictionary).is_empty() and not asked().is_empty():
		_corner(CornersScript.asked(corners, true))
	if state.get("open") is Array:
		for i in range(mini(6, (state.open as Array).size())):
			if not (state.open[i] is bool):
				continue
			var open_now: bool = state.open[i] == true
			var was_open: bool = bool(_line_was_open[i])
			if bool(_line_was_open[i]) and not open_now:
				_line_closed[i] = true
			if open_now and bool(_line_closed[i]):
				_corner(CornersScript.line_reopened(corners, true, true))
				_line_closed[i] = false
			_line_was_open[i] = open_now
			if was_open != open_now:
				_save_corners()
	if slow:
		_corner(CornersScript.aligned_today(corners, ring().journal.today_figure(Clock.wall_now_ms()), state.get("X")))
	_ensure_wallet()
	var r: Object = ring()
	var on: bool = String(mesh_view().state) == "on"
	out["peers"] = r.mesh.peers() if on else null
	out["found"] = r.mesh.found() if on and r.mesh.has_method("found") else null
	if out.peers is Array:
		for peer: Dictionary in out.peers:
			peer.linked = bool(peer.linked) and bool(peer.direct)
			if int(peer.wedge) < 0:
				peer.wedge = null
	# (port batch 2) this phone's fix (the place door's last fix, given only while the
	# location grant holds) goes to the mesh's geo lane, and the tick carries it for the
	# radar; without a fix both stay empty: nothing is sent and nothing is invented.
	var own_fix: Dictionary = {}
	if place != null and place.last_fix is Dictionary and not (place.last_fix as Dictionary).is_empty():
		var lf: Dictionary = place.last_fix
		own_fix = {"lat": float(lf["lat"]), "lon": float(lf["lon"]), "acc": float(lf.get("acc", 0.0))}
	if r.mesh.get("local_geo") != null:
		r.mesh.local_geo = own_fix
	out["geo"] = own_fix if not own_fix.is_empty() else null
	# (port batch 2) the original lanes, read for Share (net_shell.view()).
	if slow or not _wire_slow.has("net"):
		_wire_slow["net"] = r.mesh.net_shell.view() if on and r.mesh.get("net_shell") != null else null
	out["net"] = _wire_slow["net"] if on else null
	out["room_time"] = r.mesh.room_time() if on else null
	out["gathering"] = r.mesh.gathering() if on else null
	out["seats"] = r.senses.seats()
	out["near_silent"] = near_quiet.silent
	out["radar"] = state.get("radar")
	if on:
		_gathering_pending.append_array(r.mesh.take_gatherings())
		for event: Dictionary in _gathering_pending.duplicate():
			var row: Dictionary = {"kind": "sensed", "act": "gathering " + String(event.get("kind", "")),
				"line": 6, "addon": "people", "source": "mesh", "feeds": false,
				"frame": _frame, "evidence": event.duplicate(true), "completion_id": _gathering_id(event)}
			if bool(commit(row, now_ms).get("ok", false)) or not r.journal.find(String(row.completion_id)).is_empty():
				_gathering_pending.erase(event)
		var company: Dictionary = r.mesh.gathering_company()
		if bool(company.active):
			var cid: String = "company:" + _gathering_id(company)
			if not _company_seen.has(cid):
				var result: Dictionary = commit({"kind": "sensed", "act": "gathering", "line": 6,
					"addon": "people", "source": "mesh", "frame": _frame,
					"attested": false,
					"evidence": company, "completion_id": cid}, now_ms)
				if bool(result.get("ok", false)) or bool(result.get("duplicate", false)):
					_company_seen[cid] = true
					(out.sensed as Array).append(result)
					if bool(result.get("fed", false)):
						out.fed[5] = true
	for receipt: Dictionary in _wallet_pending.values():
		_mint_feed(receipt)
	out["wallet"] = wallet_view()
	out["exchange"] = exchange_view()
	out["sold"] = _sold.duplicate(true)
	_social_step(out, on)
	if on:
		_history_cards(out)

func _gathering_id(event: Dictionary) -> String:
	return "gathering:%s:%s:%s:%s" % [String(event.get("clock_id", "")),
		str(ring().mesh.wmn.fabric.epoch), str(event.get("since_ms")), String(event.get("kind", "company"))]

func _company_feed_valid(act: Dictionary) -> bool:
	var r: Object = ring()
	if r == null or String(act.get("act", "")) != "gathering" or String(act.get("source", "")) != "mesh" or String(act.get("addon", "")) != "people":
		return false
	var company: Dictionary = r.mesh.gathering_company()
	return bool(company.active) and act.get("evidence") == company

func wallet_view() -> Variant:
	if wallet == null or wallet.fault() != "":
		return null
	var entries: Array = []
	var ids: Array = wallet.order()
	for id: String in ids.slice(maxi(0, ids.size() - WALLET_ENTRIES)):
		var entry: Dictionary = wallet.get_entry(id)
		entries.append({"id": id, "kind": entry.kind, "parents": entry.p.duplicate(),
			"void": not bool(wallet.status(id).get("moves", false))})
	var balance: int = wallet.balance(wallet.me)
	return {"balance": balance, "entries": entries,
		"holds": {"skills": skill_store.records.size(), "coins": balance,
			"history_hours": history.mine().size() if history != null else 0}}

func _direct_linked(id: String) -> bool:
	var peers: Variant = ring().mesh.peers()
	if peers is Array:
		for peer: Dictionary in peers:
			if String(peer.id) == id:
				return bool(peer.direct) and bool(peer.linked)
	return false

func _exchange_act(id: String, args: Dictionary) -> Dictionary:
	if skill_exchange == null:
		return {"ok": false, "reason": "no exchange: mesh or wallet absent"}
	match id:
		"skill_request":
			if not _exchange.is_empty() and not bool(_exchange.done):
				return {"ok": false, "reason": "an exchange is already running"}
			var peer: String = String(args.get("peer", ""))
			var name: String = String(args.get("name", ""))
			if not _direct_linked(peer) or name.is_empty():
				return {"ok": false, "reason": "a named skill needs a linked Hexy"}
			_exchange = {"peer": peer, "name": name, "step": "confirm", "done": false, "reason": null, "tx": "", "started_ms": Clock.now_ms()}
			return {"ok": true, "reason": "confirm one coin for this skill"}
		"skill_confirm":
			if _exchange.get("step") != "confirm":
				return {"ok": false, "reason": "no skill awaiting confirmation"}
			if not _direct_linked(String(_exchange.peer)):
				_exchange_ended(String(_exchange.peer), String(_exchange.name), "not linked directly")
				return {"ok": false, "reason": "not linked directly"}
			_exchange.step = "receive"
			var result: Dictionary = skill_exchange.request(String(_exchange.peer), String(_exchange.name))
			if bool(result.ok):
				_exchange.tx = String(result.tx)
			else:
				_exchange_ended(String(_exchange.peer), String(_exchange.name), String(result.reason))
			return result
		"skill_refuse":
			if _exchange.get("step") != "confirm":
				return {"ok": false, "reason": "only an unconfirmed request can be refused"}
			_exchange_ended(String(_exchange.peer), String(_exchange.name), "refused")
			return {"ok": true, "reason": "refused"}
		"skill_retry":
			if _exchange.get("tx", "") == "":
				return {"ok": false, "reason": "no running exchange"}
			skill_exchange.retry(String(_exchange.tx))
			return {"ok": true, "reason": "retried"}
	return {"ok": false, "reason": "no such exchange act"}

func _exchange_ended(peer: String, name: String, outcome: String) -> void:
	if outcome == "paid and received":
		_social_from_bought(name)
		_corner(CornersScript.skill_paid(corners, true))
		ProofScript.say("pay_done", peer, "%s balance=%d" % [name, wallet.balance(wallet.me)])
	if _exchange.get("peer") == peer and _exchange.get("name") == name:
		_exchange.step = "done" if outcome == "paid and received" else "staged" if outcome == "staged, awaiting save" else "failed"
		_exchange.done = outcome != "staged, awaiting save"
		_exchange.reason = null if outcome == "paid and received" else outcome
	_rows_dirty = true

# -- (gd6, owner GO 2026-10-29) SOCIAL SKILLS: WHO + WHERE / WHEN + hand -> a shared act ------
## social_skill.gd holds the rules; here the file, the moment (who is near, the fix, the
## local minute and day) and the tick's keys: social (the rows), social_asks [{n, name,
## then, peers, names}] (asked once per WHO's arrival), social_matches [{n, peer, name,
## text}] (once per peer per day). Proof: skill_save, skill_ask, skill_yes / skill_no,
## skill_level, skill_fade, skill_forget, stranger_match.
const SOCIAL_HAND_MS: int = 10000
var social_path: String = ""
var _social: Array = []
var _social_loaded: bool = false
var _social_n: int = 0
var _social_asks: Array = []
var _social_asked: Dictionary = {}
var _social_matches: Array = []
var _social_matched: Dictionary = {}
var _hand_seen: Dictionary = {}
var _social_advert: Array = []


func _social_file() -> String:
	return social_path if social_path != "" else String(skill_store.path) + ".social.json"


func _social_load() -> void:
	if _social_loaded:
		return
	_social_loaded = true
	var got: Dictionary = SafeWriteScript.read_json(_social_file())
	if bool(got.get("ok", false)) and got.get("value") is Array:
		_social = (got.value as Array).filter(func(s: Variant) -> bool: return s is Dictionary)
		var before: int = _social.size()
		_social = social_dedup(_social)
		# (build 752) stamps made on the engine's ticks (before wall time): from now
		var wall: int = _social_now()
		for s: Dictionary in _social:
			for k: String in ["saved_ms", "last_yes_ms", "fade_ms"]:
				if int(s.get(k, 0)) < 1000000000000:
					s[k] = wall
		if OS.is_debug_build():
			for s: Dictionary in _social:
				print("hexy proof: skill_age %s days_since_yes=%d level=%d" % [String(s.get("name", "")),
					int((wall - int(s.get("last_yes_ms", wall))) / SocialScript.DAY_MS), int(s.get("level", 0))])
		if _social.size() != before:
			ProofScript.raw("skill_migrate dropped=%d" % (before - _social.size()))
			_social_write()


## (gd6, build 746: "any Hexy shot" saved beside "hexy-65d8 here shot") a skill with no
## WHERE and no WHEN that repeats another's WHO and THEN is the copy a place or time card
## wrote without its condition: dropped (the one with the condition stays; of two bare ones
## the first). Kept records of level 0 stay as they are.
static func social_dedup(rows: Array) -> Array:
	var out: Array = []
	var key_of: Callable = func(s: Dictionary) -> String:
		var w: Dictionary = s.get("who", {}) if s.get("who") is Dictionary else {}
		var ids: Array = (w.get("ids", []) as Array).duplicate() if w.get("ids") is Array else []
		ids.sort()
		return "%s|%s|%s" % [String(w.get("kind", "")), ",".join(ids), String(s.get("then", ""))]
	var bare: Callable = func(s: Dictionary) -> bool:
		return not (s.get("where") is Dictionary) and not (s.get("when") is Dictionary)
	for s: Dictionary in rows:
		if int(s.get("level", 0)) < 1 or not bool(bare.call(s)):
			out.append(s)
			continue
		var twin: bool = false
		for o: Dictionary in rows:
			if o != s and int(o.get("level", 0)) >= 1 and key_of.call(o) == key_of.call(s) and (not bool(bare.call(o)) or out.has(o)):
				twin = true
				break
		if not twin:
			out.append(s)
	return out


func _social_write() -> bool:
	return SafeWriteScript.write_json(_social_file(), _social)


## The Hexys linked directly near now: [{id, name, social}].
func _social_near() -> Array:
	var r: Object = ring()
	if r == null or String(mesh_view().state) != "on":
		return []
	var out: Array = []
	var peers: Variant = r.mesh.peers()
	for p in (peers if peers is Array else []):
		if p is Dictionary and bool((p as Dictionary).get("linked", false)) and (p as Dictionary).get("direct", true) != false:
			out.append(p)
	return out


## (gd6, build 750: coarse fixes 2 km apart for two phones side by side) a place circle is
## never smaller than the fix that made it: max(50 m, its accuracy).
func _place_r_m() -> float:
	var acc: Variant = _fix.get("acc_m")
	return maxf(SocialScript.WHERE_R_M, float(acc) if (acc is int or acc is float) and is_finite(float(acc)) else 0.0)


## (build 750) PRECISE PLACE, for the loc card only: opening it asks Android once for precise
## location (the owner answers the OS dialog) and holds the plugin in its high-accuracy mode
## while the card is open; closing it goes back to the coarse, duty-cycled mode.
## place_precise {on} -> {ok, precise (the grant), acc_m (the last fix's accuracy, or null)}.
const FINE_PERMISSION: String = "android.permission.ACCESS_FINE_LOCATION"
var _fine_asked: bool = false
func _place_precise(on: bool) -> Dictionary:
	var granted: bool = _perm_granted(FINE_PERMISSION) or not is_android
	if on and is_android and not granted and not _fine_asked:
		_fine_asked = true
		print("hexy proof: place_precise ask")
		_allow_all(PackedStringArray([FINE_PERMISSION]))  # the one requester asks it
	if place != null and place.has_method("set_high"):
		place.set_high(on)
	ProofScript.raw("place_precise on=%s granted=%s" % [str(on).to_lower(), str(granted).to_lower()])
	return {"ok": true, "reason": "", "precise": granted, "acc_m": _fix.get("acc_m")}


## (gd6, build 752) A social skill's times are wall ms: its 7-day fade outlives a restart
## (the engine's ticks start again at 0 on every launch).
func _social_now() -> int:
	return Clock.the().wall_ms()


## (build 752) A Hexy I already know: a WHO of one of my skills, an ally (an act joined), or
## in the roster of an act in my journal (the receipts). Only a Hexy new to me is a stranger.
func _known_peer(id: String) -> bool:
	for s: Dictionary in _social:
		var w: Variant = s.get("who")
		if w is Dictionary and (w as Dictionary).get("ids") is Array and ((w as Dictionary).ids as Array).has(id):
			return true
	var r: Object = ring()
	if r != null and r.get("together") != null and r.together.session != null and (r.together.session.allies() as Array).has(id):
		return true
	if r != null and r.get("receipts") != null:
		for row: Variant in r.receipts.records:
			if not (row is Dictionary):
				continue
			var ev: Variant = (row as Dictionary).get("evidence")
			if String((row as Dictionary).get("peer", "")) == id:
				return true
			if ev is Dictionary and (String((ev as Dictionary).get("by", "")) == id or ((ev as Dictionary).get("roster") is Array and ((ev as Dictionary).roster as Array).has(id))):
				return true
	return false


func _social_minute() -> int:
	return int(Clock.the().local_seconds_of_day() / 60)


func _social_day() -> int:
	return Clock.the().local_day_index()


func _social_by(name: String) -> int:
	for i in _social.size():
		if String((_social[i] as Dictionary).get("name", "")) == name and int((_social[i] as Dictionary).get("level", 0)) > 0:
			return i
	return -1


## social_save {name, who {kind, ids, names}, then, where (bool: here now), when (bool:
## this minute now), hand (""|a hand skill's name)}.
func _social_save(args: Dictionary) -> Dictionary:
	_social_load()
	var who: Dictionary = args.get("who", {}) if args.get("who") is Dictionary else {}
	var here: Dictionary = _fix_ll.duplicate() if bool(args.get("where", false)) else {}
	if bool(args.get("where", false)) and here.is_empty():
		ProofScript.raw("skill_save_fail why=no location yet")
		return {"ok": false, "reason": "no location yet"}
	var name: String = String(args.get("name", "")).strip_edges()
	var shown: Array = who.get("names", []) if who.get("names") is Array else []
	var place: String = (" here %.4f,%.4f" % [float(here.lat), float(here.lon)]) if not here.is_empty() else ""
	var hour: String = (" at %02d:%02d" % [_social_minute() / 60, _social_minute() % 60]) if bool(args.get("when", false)) else ""
	# (gd6, build 750: "at 12:43 hi" fired action=rhythm) the name is derived from WHO, the
	# place, the time and THEN, again whenever they change
	var derived: String = "%s%s%s %s" % [", ".join(shown) if not shown.is_empty() else "any Hexy", place, hour, String(args.get("then", ""))]
	if name == "":
		name = derived
	var now: int = _social_now()
	var held: int = _social_by(name)
	if held >= 0:
		# (gd6, build 738: "a skill named ... is already on" in the chat) a repeat save updates
		# the skill quietly: its THEN, WHERE, WHEN, hand; its level and its yes stay
		var s0: Dictionary = _social[held]
		var made: Dictionary = SocialScript.make(name, who, String(args.get("then", "")), here,
			_social_minute() if bool(args.get("when", false)) else -1, String(args.get("hand", "")), now, _social_day())
		if made.has("why"):
			return {"ok": false, "reason": String(made.why)}
		for k: String in ["who", "then", "hand", "where", "when"]:
			s0[k] = made[k]
		if s0.get("where") is Dictionary:
			s0.where.r_m = _place_r_m()
		if derived != name and _social_by(derived) < 0:
			_social_asked.erase(name)
			ProofScript.raw("skill_rename %s -> %s" % [name, derived])
			name = derived
			s0["name"] = name
		_social[held] = s0
		_social_write()
		_social_asked[name] = true  # the WHO near now is not an arrival
		ProofScript.raw("skill_update %s then=%s level=%d" % [name, String(s0.then), int(s0.level)])
		_social_publish()
		return {"ok": true, "reason": "", "name": name, "level": int(s0.level)}
	var s: Dictionary = SocialScript.make(name, who, String(args.get("then", "")), here,
		_social_minute() if bool(args.get("when", false)) else -1, String(args.get("hand", "")), now, _social_day())
	if s.has("why"):
		ProofScript.raw("skill_save_fail why=%s" % String(s.why))
		return {"ok": false, "reason": String(s.why)}
	if s.get("where") is Dictionary:
		s.where.r_m = _place_r_m()
	_social.append(s)
	if not _social_write():
		_social.pop_back()
		return {"ok": false, "reason": "this phone could not save the skill"}
	# (gd6, build 738: asked 3 s after the save, the Fold already near) a WHO near at save
	# time is no arrival: it asks once it has left and come back
	_social_asked[name] = true
	var ids: Array = (who.get("ids", []) as Array) if who.get("ids") is Array else []
	ProofScript.raw("skill_save who=%s:%s where=%s when=%s then=%s level=1" % [String(who.get("kind", "")),
		",".join(ids.map(func(i: Variant) -> String: return String(i).left(8))),
		("%.5f,%.5f r=%d" % [float(s.where.lat), float(s.where.lon), int(s.where.r_m)]) if s.where is Dictionary else "-",
		("%02d:%02d" % [int(s.when.min) / 60, int(s.when.min) % 60]) if s.when is Dictionary else "-", String(s.then)])
	_social_publish()
	# (F) a skill with a hand gesture is sold as that gesture's record, carrying its THEN;
	# the buyer's WHO is "a Hexy near" until it picks its own
	var hand_rec: Dictionary = skill_store.by_name(String(s.get("hand", ""))) if String(s.get("hand", "")) != "" else {}
	if not hand_rec.is_empty():
		skill_store.update(String(hand_rec.id), {"social_then": String(s.then)})
	return {"ok": true, "reason": "", "name": name, "level": 1}


## (F) A bought record that carries a social THEN becomes a social skill here, its WHO any
## Hexy near (the buyer re-picks it on the card), at level 1 whatever the seller's.
func _social_from_bought(name: String) -> void:
	var rec: Dictionary = {}
	for r: Variant in skill_store.records:
		if String((r as Dictionary).get("from_name", "")) == name or String((r as Dictionary).get("name", "")) == name:
			rec = r
	var then: String = String(rec.get("social_then", ""))
	if then == "" or SocialScript.then_why(then) != "":
		return
	_social_save({"name": String(rec.name), "who": {"kind": "any", "ids": [], "names": []}, "then": then, "hand": String(rec.name)})


## social_answer {name, yes}: the level and the bounds move (social_skill.gd answer).
func _social_answer(args: Dictionary) -> Dictionary:
	_social_load()
	var i: int = _social_by(String(args.get("name", "")))
	if i < 0:
		return {"ok": false, "reason": "no such skill"}
	var yes: bool = bool(args.get("yes", false))
	var r: Dictionary = SocialScript.answer(_social[i], yes, _fix_ll, _social_minute(), _social_now(), _social_day())
	_social[i] = r.skill
	_social_write()
	var s: Dictionary = r.skill
	ProofScript.raw("skill_%s %s level=%d r_m=%s win_min=%s" % ["yes" if yes else "no", String(s.name), int(s.level),
		("%.0f" % float(s.where.r_m)) if s.where is Dictionary else "-", ("%.0f" % float(s.when.win_min)) if s.when is Dictionary else "-"])
	if int(r.to) != int(r.from):
		ProofScript.raw("skill_level %s L%d→L%d" % [String(s.name), int(r.from), int(r.to)])
	return {"ok": true, "reason": "", "then": String(s.then), "level": int(s.level)}


## Each tick: the fade, the asks (a WHO arrived), the strangers' matches, the adverts.
func _social_step(out: Dictionary, on: bool) -> void:
	_social_load()
	var now: int = _social_now()
	var changed: bool = false
	for i in _social.size():
		var s0: Dictionary = _social[i]
		if int(s0.get("level", 0)) < 1:
			continue
		var f: Dictionary = SocialScript.fade(s0, now)
		if int(f.to) != int(f.from):
			_social[i] = f.skill
			changed = true
			ProofScript.raw("skill_fade %s L%d→L%d" % [String(s0.name), int(f.from), int(f.to)])
			if int(f.to) == 0:
				ProofScript.raw("skill_forget %s" % String(s0.name))
	if changed:
		_social_write()
	_social_publish()
	var near: Array = _social_near() if on else []
	var ids: Array = near.map(func(p: Dictionary) -> String: return String(p.id))
	var names: Dictionary = {}
	for p: Dictionary in near:
		names[String(p.id)] = String(p.get("name", String(p.id).left(8)))
	var hands: Array = []
	for h: String in _hand_seen:
		if _now_ms - int(_hand_seen[h]) <= SOCIAL_HAND_MS:
			hands.append(h)
	var spoken: Array = []  # the strangers said this tick: their arrival has its line
	# strangers: a near Hexy whose advert matches one of mine, once per peer per day; (build 752:
	# the stranger line and the skill ask on one arrival of a Hexy already known) only a Hexy
	# new to me (_known_peer) is a stranger
	var day: int = _social_day()
	for p: Dictionary in near:
		var key2: String = "%s|%d" % [String(p.id), day]
		if _social_matched.has(key2) or _known_peer(String(p.id)):
			continue
		var ads: Array = p.get("social", []) if p.get("social") is Array else []
		for ad: Variant in ads:
			var theirs: Dictionary = SocialScript.parse_advert(String(ad))
			var hit: Dictionary = {}
			for s: Dictionary in _social:
				if SocialScript.matches(s, theirs):
					hit = s
					break
			if not hit.is_empty():
				_social_matched[key2] = true
				_social_n += 1
				var who_name: String = String(names.get(String(p.id), String(p.id).left(8)))
				_social_matches.append({"n": _social_n, "peer": String(p.id), "name": String(hit.name),
					"text": "%s also %s, say hi?" % [who_name, SocialScript.does(String(theirs.then))]})
				while _social_matches.size() > 8:
					_social_matches.pop_front()
				ProofScript.raw("stranger_match %s %s" % [String(p.id).left(8), String(hit.name)])
				spoken.append(String(p.id))
				break
	# (gd6, build 746: one arrival asked song, shot, shot, rhythm at once) ONE ask per arrival:
	# of the skills whose WHO arrived and whose WHERE / WHEN / hand hold now, the best (highest
	# level, then the newest); the others of that arrival are not asked
	var due: Array = []
	for s: Dictionary in _social:
		var key: String = String(s.get("name", ""))
		var present: Array = SocialScript.who_near(s, ids)
		if present.is_empty():
			_social_asked.erase(key)  # gone: the next arrival asks again
			continue
		if _social_asked.has(key) or not SocialScript.should_ask(s, ids, _fix_ll, _social_minute(), hands):
			continue
		if present.all(func(id: Variant) -> bool: return spoken.has(String(id))):
			_social_asked[key] = true  # a stranger's line spoke for this arrival: one line
			continue
		due.append(s)
	if not due.is_empty():
		# (gd6, build 748: an L3 song with no condition always won over clock -> rhythm inside its
		# window) the skill whose own conditions hold now comes first: how many (where, when)
		# hold, then the level, then the newest; a skill with none counts 0 and comes last
		var met: Callable = func(s: Dictionary) -> int:
			return (1 if s.get("where") is Dictionary else 0) + (1 if s.get("when") is Dictionary else 0)
		due.sort_custom(func(x: Dictionary, y: Dictionary) -> bool:
			if int(met.call(x)) != int(met.call(y)):
				return int(met.call(x)) > int(met.call(y))
			if int(x.get("level", 0)) != int(y.get("level", 0)):
				return int(x.get("level", 0)) > int(y.get("level", 0))
			return int(x.get("saved_ms", 0)) > int(y.get("saved_ms", 0)))
		for s: Dictionary in due:
			_social_asked[String(s.get("name", ""))] = true
		var best: Dictionary = due[0]
		var present2: Array = SocialScript.who_near(best, ids)
		_social_n += 1
		var shown: Array = present2.map(func(id: Variant) -> String: return String(names.get(String(id), String(id).left(8))))
		_social_asks.append({"n": _social_n, "name": String(best.name), "then": String(best.then), "peers": present2, "names": shown})
		while _social_asks.size() > 8:
			_social_asks.pop_front()
		ProofScript.raw("skill_ask %s %s of=%d" % [", ".join(shown), String(best.then), due.size()])
	out["social"] = social_rows()
	out["social_asks"] = _social_asks.duplicate(true)
	out["social_matches"] = _social_matches.duplicate(true)


## The skills on the cells: {name, who, then, level, edge, cells, hand, r_m, win_min}; a
## forgotten one (level 0) stays in the file and is left out here.
func social_rows() -> Array:
	_social_load()
	var out: Array = []
	for s: Dictionary in _social:
		var lv: int = int(s.get("level", 0))
		if lv < 1:
			continue
		var cells: Array = ["peer"]
		if s.get("where") is Dictionary:
			cells.append("loc")
		if s.get("when") is Dictionary:
			cells.append("clock")
		out.append({"name": String(s.name), "who": (s.who as Dictionary).duplicate(true), "then": String(s.then), "level": lv,
			"edge": SocialScript.edge_level(lv), "cells": cells, "hand": String(s.get("hand", "")),
			"r_m": float(s.where.r_m) if s.get("where") is Dictionary else null,
			"win_min": float(s.when.win_min) if s.get("when") is Dictionary else null})
	return out


## What the social skills say of themselves to the Hexys near (never their WHO).
func _social_publish() -> void:
	var ads: Array = []
	for s: Dictionary in _social:
		if int(s.get("level", 0)) > 0:
			ads.append(SocialScript.advert(s))
	if ads == _social_advert:
		return
	_social_advert = ads
	var r: Object = ring()
	if r != null and r.get("mesh") != null and r.mesh.has_method("set_social"):
		r.mesh.set_social(ads)


## (gd6, build 728) the seller's coin, said once on its phone: the newest 8 sales.
var _sold: Array = []
func _exchange_sold(peer: String, name: String, payment: String) -> void:
	_sold.append({"id": payment, "peer": peer, "name": name})
	while _sold.size() > 8:
		_sold.pop_front()
	_rows_dirty = true


func _wallet_settled(peer: String) -> void:
	if skill_exchange != null:
		skill_exchange.wallet_settled(peer)

func exchange_view() -> Variant:
	if skill_exchange != null:
		skill_exchange._expire()
	if _exchange.is_empty() and skill_exchange != null and not skill_exchange._asks.is_empty():
		var txs: Array = skill_exchange._asks.keys()
		txs.sort()
		var tx: String = String(txs[0])
		var pending: Dictionary = skill_exchange._asks[tx]
		_exchange = {"peer": String(pending.peer), "name": String(pending.name), "tx": tx,
			"step": "staged", "done": false, "reason": null, "started_ms": int(pending.get("at", -1))}
	if _exchange.is_empty():
		return null
	var tx: String = String(_exchange.get("tx", ""))
	if skill_exchange != null and tx != "" and not bool(_exchange.done):
		if skill_exchange._asks.has(tx):
			var pending: Dictionary = skill_exchange._asks[tx]
			_exchange.step = "restore" if pending.get("payment", "") != "" else "staged" if pending.has("staged") else "receive"
		else:
			_exchange_ended(String(_exchange.peer), String(_exchange.name), "transfer expired")
	return _exchange.duplicate(true)
# (wire-a end)


# -- (mc1) THE MEETING AND THE CHAT TOGETHER (D106, D108, D109) -----------------
## When the tick first shows a Hexy near (a peer linked directly, on the tick
## now: the mesh keeps a row only while it hears it) and no act together runs,
## Hexy asks once "A Hexy near. Together?" with the chip together_chat; the
## creature leans toward that Hexy's bearing (together_chat.bearing, the angle
## 05's glance draws it at: Connect.marks). Asked once per Hexy per hour: a
## relink inside the hour does not ask again; no tap is "no". With 08's switch
## auto.chat on (the default), the chat opens on its own and the bubble says so. Two near: the
## nearer first (fewest hops, then the most recently heard: near_s descending).
## The chat together: each typed line goes to that one Hexy as a signed chat
## message (Mesh.send_chat: text only, 1..280 characters, one a second) and
## arrives on its left side under the name the person gave or "a Hexy near".
## Hexy's own model is not asked while it runs and its answers never travel.
## leave ends it on either side (an op message), and an unlink ends it.
const ConnectScript = preload("res://scripts/integration/model/connect.gd")
const AUTO_CHAT_KEY: String = "auto.chat"
const ASK_SAID: String = "A Hexy near. Together?"
const AUTO_SAID: String = "A Hexy near. We can talk."
const OPEN_SAID: String = "Our chat together is open."
const LEAVE_SAID: String = "You left the chat together."
const LEFT_SAID: String = "The other Hexy left the chat together."
const GONE_SAID: String = "The Hexy left. The chat together ended."
const ASK_AGAIN_MS: int = 3_600_000
const TC_LINES_MAX: int = 64
## 08's switch: the chat together opens on its own (on by default, the owner; off: on a tap).
var auto_chat: bool = true
var _tc_peer: String = ""       # the Hexy of the chat running ("" none)
var _tc_since_ms: int = -1
var _tc_ask_peer: String = ""   # the Hexy asked about, while the ask stands
var _tc_asked: Dictionary = {}  # peer -> the ring's ms it was last asked about
var _tc_lines: Array = []       # [{n, side: "them" | "me" | "hexy", text, who?}]
var _tc_n: int = 0
var _tc_near: Array = []        # the near rows of the last tick, nearest first
var _tc_now_ms: int = 0


## The Hexys near now, nearest first: linked directly on this tick.
static func _near_rows(tick: Dictionary) -> Array:
	var out: Array = []
	if tick.get("peers") is Array:
		for p: Variant in tick.peers:
			# (gd6, build 756) proven on a direct link is near: the 10 s of
			# mesh.link_after_s is the connection act's wait, not the meeting's.
			if p is Dictionary and bool((p as Dictionary).get("direct", false)):
				out.append(p)
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if int(a.get("hops", 1)) != int(b.get("hops", 1)):
			return int(a.get("hops", 1)) < int(b.get("hops", 1))
		return float(a.get("near_s", 0.0)) > float(b.get("near_s", 0.0)))
	return out


func _tc_row(id: String) -> Dictionary:
	for p: Dictionary in _tc_near:
		if String(p.get("id", "")) == id:
			return p
	return {}


## The name a person reads (ix4's road): the name the person gave, else "a Hexy near".
static func _tc_name(p: Dictionary) -> String:
	var n: String = String(p.get("name", ""))
	return n if n != "" and not n.begins_with("hexy-") else "a Hexy near"


func _tc_say(side: String, text: String, who: String = "") -> void:
	_tc_n += 1
	var line: Dictionary = {"n": _tc_n, "side": side, "text": text}
	if who != "":
		line["who"] = who
	_tc_lines.append(line)
	if _tc_lines.size() > TC_LINES_MAX:
		_tc_lines = _tc_lines.slice(_tc_lines.size() - TC_LINES_MAX)
	chat_changed.emit(_tc_lines.duplicate(true))


func _tc_act_together(tick: Dictionary) -> bool:
	var t: Variant = tick.get("together")
	return t is Dictionary and not (String((t as Dictionary).get("phase", "")) in ["", "ended", "idle"])


## The tick's key together_chat: null with no Hexy asked about, no chat and
## nothing said yet; else {peer (the name a person reads, null when gone),
## since_ms (null unless the chat runs), asking, bearing (degrees, the glance's
## angle; null when not drawn), lines}.
func together_chat_tick(tick: Dictionary, now_ms: int) -> Variant:
	_tc_now_ms = now_ms
	_tc_near = _near_rows(tick)
	if _tc_peer != "" and _tc_row(_tc_peer).is_empty():
		_together_chat_end(false, GONE_SAID)
	if _tc_ask_peer != "" and _tc_row(_tc_ask_peer).is_empty():
		_tc_ask_peer = ""  # the Hexy left: its chip dims
	if _tc_peer == "" and _tc_ask_peer == "" and not _tc_act_together(tick):
		for p: Dictionary in _tc_near:
			var id: String = String(p.get("id", ""))
			if _tc_asked.has(id) and now_ms - int(_tc_asked[id]) < ASK_AGAIN_MS:
				continue
			_tc_asked[id] = now_ms
			if auto_chat:
				_together_chat_open(id, AUTO_SAID, true)
			else:
				_tc_ask_peer = id
				_tc_say("hexy", ASK_SAID)
			break
	var who: String = _tc_peer if _tc_peer != "" else _tc_ask_peer
	if who == "" and _tc_lines.is_empty():
		return null
	var row: Dictionary = _tc_row(who)
	var bearing: Variant = null
	if not row.is_empty():
		for mk: Dictionary in ConnectScript.marks(_tc_near):
			if String(mk["id"]) == who:
				bearing = float(mk["angle"])
	return {"peer": _tc_name(row) if not row.is_empty() else null,
		"since_ms": _tc_since_ms if _tc_peer != "" else null,
		"asking": _tc_ask_peer != "", "bearing": bearing, "lines": _tc_lines.duplicate(true)}


func _together_chat_open(id: String, said: String, tell: bool) -> void:
	_tc_peer = id
	_tc_ask_peer = ""
	_tc_since_ms = _tc_now_ms
	_tc_asked[id] = _tc_now_ms
	_tc_say("hexy", said)
	if tell:
		_tc_send(id, {"op": "open"})


## The chip together_chat: with no text, open the chat with the Hexy asked
## about (or the nearest); with {text}, send one line in the chat running.
func _together_chat_act(args: Dictionary) -> Dictionary:
	var r: Object = ring()
	if r == null or not bool(r.mesh.started):
		return {"ok": false, "reason": "no Hexy near"}
	var text: String = String(args.get("text", "")).strip_edges()
	if text != "":
		if _tc_peer == "":
			return {"ok": false, "reason": "no chat together"}
		var why: String = _tc_send(_tc_peer, {"text": text})
		if why != "":
			return {"ok": false, "reason": why}
		_tc_say("me", text)
		return {"ok": true, "reason": ""}
	if _tc_peer != "":
		return {"ok": true, "reason": ""}
	var id: String = _tc_ask_peer
	# (cl2) the meeting's chat door names its Hexy.
	if String(args.get("peer", "")) != "" and not _tc_row(String(args["peer"])).is_empty():
		id = String(args["peer"])
	if id == "" and not _tc_near.is_empty():
		id = String((_tc_near[0] as Dictionary).get("id", ""))
	if id == "" or _tc_row(id).is_empty():
		return {"ok": false, "reason": "no Hexy near"}
	_together_chat_open(id, OPEN_SAID, true)
	return {"ok": true, "reason": ""}


## (ix6) One chat message through the mesh: "" sent, else why not. The
## product Mesh always has send_chat (mc1); a stand-in mesh without it sends nothing.
func _tc_send(to: String, msg: Dictionary) -> String:
	var r: Object = ring()
	if r == null or not r.mesh.has_method("send_chat"):
		return "no chat on this mesh"
	var why: String = String(r.mesh.send_chat(to, msg))
	# (f1) the proof line: the text sent, or why it was refused (an op names itself).
	var what: String = String(msg["text"]) if msg.has("text") else "op " + String(msg.get("op", ""))
	ProofScript.say("chat_send", to, what if why == "" else "refused " + why)
	return why


func _together_chat_end(tell: bool, said: String) -> Dictionary:
	if _tc_peer == "":
		return {"ok": false, "reason": "no chat together"}
	if tell and ring() != null:
		_tc_send(_tc_peer, {"op": "leave"})
	_tc_peer = ""
	_tc_since_ms = -1
	_tc_say("hexy", said)
	return {"ok": true, "reason": ""}


## A checked chat message (Mesh.chat_heard): a line from the Hexy of the chat
## running; "open" from a Hexy near opens it here too; "leave" ends it.
func _together_chat_heard(id: String, msg: Dictionary) -> void:
	if msg.has("op"):
		if String(msg.op) == "open" and _tc_peer == "" and not _tc_row(id).is_empty():
			# (mc1 fix) The other's tap opens it here only when this phone
			# opens on its own (auto.chat) or already asked about that Hexy,
			# and no act together runs; else Hexy asks with the together chip.
			var last: Dictionary = ring().last_tick if ring() != null and ring().get("last_tick") is Dictionary else {}
			if (auto_chat or _tc_ask_peer == id) and not _tc_act_together(last):
				_together_chat_open(id, OPEN_SAID, false)
			elif _tc_ask_peer != id:
				_tc_ask_peer = id
				_tc_asked[id] = _tc_now_ms
				_tc_say("hexy", ASK_SAID)
		elif String(msg.op) == "leave" and _tc_peer == id:
			_together_chat_end(false, LEFT_SAID)
		return
	if _tc_peer != id:
		print("chat line from a Hexy near outside a chat together dropped")
		ProofScript.say("chat_drop", id, "no chat open with this Hexy")
		return
	ProofScript.say("chat_heard", id, String(msg.text))
	_tc_say("them", String(msg.text), _tc_name(_tc_row(id)))


## Whether a chat together runs (the screen sends typed lines to it).
func together_chat_running() -> bool:
	return _tc_peer != ""


# -- (gd6 A) the together coin -------------------------------------------------------
## together_skill.gd matches this phone's recognitions with a linked Hexy's (the same
## skill, within 2 s); a match is one sensed act of line 6 (people) on the road a shared
## rhythm takes: commit (the journal) -> _apply (the brain's feed) -> _mint_feed (the
## wallet). The wallet's own law stands (tangle.gd mint, D50): one coin per line per local
## day, so a line-6 coin already earned today (a rhythm, a gathering, an earlier together
## skill) answers "already fed today (line 6)".
const TOGETHER_ACT: String = "together skill"
var together_skill = null


func _together_coin(name: String, peer: String, evidence: Dictionary) -> Dictionary:
	var mine: Dictionary = evidence.get("mine", {})
	var theirs: Dictionary = evidence.get("theirs", {})
	var act: Dictionary = {"kind": "sensed", "act": TOGETHER_ACT, "line": 6, "addon": "people", "source": "mesh",
		"evidence": {"name": name, "peer": peer, "members": 2, "dt_ms": int(evidence.get("dt_ms", 0)),
			"key": String(evidence.get("key", "")), "mine": String(mine.get("id", "")), "theirs": String(theirs.get("id", ""))},
		"frame": _act_frame(_now_ms),
		"completion_id": "together_skill:%s:%s:%s" % [ProofScript.peer8(peer), String(mine.get("id", "")), String(theirs.get("id", ""))]}
	# the journal and the brain's feed as any sensed act (line 6 feeds once a day); the
	# coin is the together coin (owner 2026-10-22): every moment together pays both phones
	# signed in the journal without a line coin; the brain's people line is fed directly
	act["feeds"] = false
	commit(act, _now_ms)
	var rg: Object = ring()
	if rg != null and rg.brain.character != null:
		rg.brain.feed(6, TOGETHER_ACT, "mesh", _now_ms)
	_ensure_wallet()
	if wallet == null:
		return {"minted": false, "why": "no wallet on this phone (no key)"}
	var moment: String = "%s %s" % [name.replace(" ", "_").substr(0, 24), String(act.completion_id).substr(14, 40)]
	var got: Dictionary = wallet.mint_together(peer, moment, Clock.the().local_day())
	if bool(got.get("ok", false)):
		return {"minted": true, "id": String(got.get("id", "")), "why": "", "balance": wallet.balance(wallet.me)}
	return {"minted": false, "why": String(got.get("reason", "the wallet refused the coin"))}


func _line_fed_today(line: int) -> bool:
	_ensure_wallet()
	return wallet != null and bool(wallet._minted(wallet.me, line, int(Clock.the().local_day().day)))


func _together_feed_valid(act: Dictionary) -> bool:
	if String(act.get("source", "")) != "mesh" or String(act.get("addon", "")) != "people" or not (act.get("evidence") is Dictionary):
		return false
	var ev: Dictionary = act.evidence
	var r: Object = ring()
	return int(ev.get("members", 0)) >= Spine.ROOM_MIN_MEMBERS and absi(int(ev.get("dt_ms", 99999))) <= TogetherSkillScript.WINDOW_MS \
		and String(ev.get("name", "")) != "" and r != null and bool(r.mesh.is_linked(String(ev.get("peer", ""))))


## (gd6, tg6) How long before now the recognised change began: a state's onset, else the
## gesture window's start after its pre-roll.
func _onset_age(w: Dictionary) -> int:
	if w.get("t_on") is int or w.get("t_on") is float:
		return maxi(0, _now_ms - int(w.t_on))
	if (w.get("to_t") is int or w.get("to_t") is float) and (w.get("len_ms") is int or w.get("len_ms") is float):
		return maxi(0, _now_ms - (int(w.to_t) - int(w.len_ms) + PracticeScript.PRE_ROLL_MS))
	return 0


## The tick's together_notes: [{n, text}] ("together: wave · +1 coin").
func together_notes() -> Array:
	return together_skill.notes() if together_skill != null else []


# -- (gd6 B) teach = coach the rules into habits -------------------------------------
## A rule's day counts when it was recognised at least once that local day: a yes to
## its ask, a direct fire, or a Teach practice at or above the pass line. CoachScript
## keeps the streak; it is stored on the record (field "coach", skill_store.update) and
## the local day is the one clock's (Clock.the().local_day(): the phone's date and zone,
## a test's fake). Proof: "teach_day <name> day=<k> date=<yyyy-mm-dd> via=<yes|direct|practise>",
## "teach_habit <name>", "teach_reset <name> best=<n>". Chat: "cover · day 2/3",
## "cover is a habit now", "cover · a day missed, best 2".
var _coach_notes: Array = []
var _coach_n: int = 0
var _coach_day_i: int = -1


func coach_day(id: String, via: String) -> void:
	var rec: Dictionary = skill_store.by_id(id)
	if rec.is_empty():
		return
	var day: Dictionary = Clock.the().local_day()
	var today: int = int(day.day)
	var c: Dictionary = CoachScript.of(rec)
	var got: Dictionary = CoachScript.count(c, today, String(day.date))
	if not bool(got.counted):
		return
	if not skill_store.update(id, {"coach": CoachScript.field(got.coach)}):
		print("hexy skills: %s's day not written" % String(rec.name))
		return
	_rows_dirty = true
	var name: String = String(rec.name)
	if bool(got.reset):
		ProofScript.raw("teach_reset %s best=%d" % [name, int(got.best)])
	ProofScript.raw("teach_day %s day=%d date=%s via=%s" % [name, int(got.run), String(day.date), via])
	if bool(got.habit_new):
		ProofScript.raw("teach_habit %s" % name)
		_coach_note("%s is a habit now" % name)
	elif not bool((got.coach as Dictionary).habit):
		_coach_note("%s · day %d/%d" % [name, int(got.run), CoachScript.HABIT_DAYS])


## Once a local day (and at the first tick): a run whose last day is before yesterday ends.
func _coach_settle() -> void:
	var today: int = Clock.the().local_day_index()
	if today == _coach_day_i:
		return
	_coach_day_i = today
	_rows_dirty = true
	for value: Variant in skill_store.records:
		var rec: Dictionary = value
		var c: Dictionary = CoachScript.of(rec)
		var s: Dictionary = CoachScript.settle(c, today)
		if not bool(s.reset):
			continue
		if skill_store.update(String(rec.id), {"coach": CoachScript.field(s.coach)}):
			_rows_dirty = true
			ProofScript.raw("teach_reset %s best=%d" % [String(rec.name), int(c.best)])
			_coach_note("%s · a day missed, best %d" % [String(rec.name), int(c.best)])


func _coach_note(text: String) -> void:
	_coach_n += 1
	_coach_notes.append({"n": _coach_n, "text": text})
	if _coach_notes.size() > 8:
		_coach_notes = _coach_notes.slice(_coach_notes.size() - 8)


## The tick's coach_notes: [{n, text}].
func coach_notes() -> Array:
	return _coach_notes.duplicate(true)


## A skill row's coach: {words "day k/3" | "habit", run, best, habit}.
func _coach_row(rec: Dictionary) -> Dictionary:
	var today: int = Clock.the().local_day_index()
	var s: Dictionary = CoachScript.settle(CoachScript.of(rec), today).coach
	return {"words": CoachScript.words(CoachScript.of(rec), today), "run": int(s.run), "best": int(s.best), "habit": bool(s.habit),
		"today": int(s.last_i) == today}
