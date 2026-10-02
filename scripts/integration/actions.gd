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
##   1 sight   ABSENT: no camera reader in this port (Godot 4.7.1 has an
##             Android camera feed, but reading motion out of its frames is
##             not built)
##   2 sound   the microphone level (LiveSenses), once the person allowed it
##   3 body    movement, read by the sixteen's motion filter (Senses)
##   4 place   ABSENT: no location source (ixloc is a native plugin, not in
##             this build)
##   5 people  peers heard on the LAN mesh, once the person started it
##   6 prompt  the prompt field: 1 while a prompt was sent within the
##             freshness window, else 0 (the field is always on)
## So on this build H stays absent (sight and place have no source); d and
## the geodesic follow it. The tick says why, line by line (human_why).
##
## ALLOW ALL (slice 2; interface principles[0], states[n=2].component). One
## tap asks the OS, once, for what the senses that exist in this build need:
## only sound needs a runtime permission (RECORD_AUDIO, the one dangerous
## permission export_presets.cfg declares; OS.request_permissions() asks for
## exactly the manifest's). body needs none (the motion sensors), people none
## (INTERNET is granted at install), prompt none. The answer arrives later
## (the OS dialog); `grants` is re-read from OS.get_granted_permissions()
## every tick and never claims what the OS has not said. On a desktop there
## is no permission system: the tap itself is the person's yes. grants per
## sense: true / false, or null for a sense with no source in this build.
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

const LiveScript = preload("res://scripts/logic/senses/live.gd")
const HeldActsScript = preload("res://scripts/logic/senses/held_acts.gd")
const SensesScript = preload("res://scripts/logic/senses/senses.gd")

## The ids of the seam, in the order the screen meets them.
const IDS: PackedStringArray = [
	"allow_all", "teach_start", "teach_pause", "teach_resume", "teach_finish",
	"teach_save", "teach_discard", "learn_start", "learn_done", "learn_skip",
	"mesh_start", "link_request", "share_send", "share_keep", "share_refuse",
	"download", "setting_set", "prompt", "leave",
]

const MIC_PERMISSION: String = "android.permission.RECORD_AUDIO"
const SIGHT_ABSENT: String = "no camera reader in this build (motion in view is not read)"
const PLACE_ABSENT: String = "no location source: the ixloc plugin is not in this build"
const PEOPLE_ABSENT: String = "the mesh is not started (Connect)"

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
## Whether the person tapped Allow all in this session.
var _asked: bool = false
## The acts the add-ons sense (senses), held on the ring's clock.
var held = HeldActsScript.new()
## The wall clock in unix ms (TEST SEAM: a test hands in its own).
var wall_ms: Callable = func() -> int: return int(Time.get_unix_time_from_system() * 1000.0)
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
	_adopt(live)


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
		"place": {"absent": PLACE_ABSENT},
		"people": {"absent": PEOPLE_ABSENT},
	}
	if not _mic_granted():
		out["sound"] = {"absent": "microphone permission denied" if _asked else "the microphone is not allowed yet (Allow all)"}
	else:
		out["sound"] = live.sound_reading(now_ms) if is_instance_valid(live) else {"absent": "no live senses"}
	var r: Object = ring()
	var fresh: int = int(r.senses.signal_fresh_ms()) if r != null else SensesScript.SIGNAL_FRESH_MS
	var typed: bool = _prompt_ms >= 0 and now_ms - _prompt_ms <= fresh and now_ms >= _prompt_ms
	out["prompt"] = {"value": 1.0 if typed else 0.0, "source": "prompt"}
	for name in providers:
		var c: Callable = providers[name]
		if c.is_valid():
			out[String(name)] = c.call(now_ms)
	return out


## Called by the ring before the sample: follow the grants (open the mic
## once it is allowed, close it if the grant is gone) and poll the live
## senses on the ring's clock.
func before_sample(now_ms: int) -> void:
	if not is_instance_valid(live):
		return
	var mic: bool = _mic_granted()
	if mic and not live.mic_open():
		live.open_mic()
	elif not mic and live.mic_open():
		live.close_mic()
	live.poll(now_ms)


## Called by the ring after the sample, before the brain steps: the acts the
## add-ons sensed on this sample, each committed then fed. Returns the
## commits (the tick's `sensed`).
func after_sample(sample: Dictionary, now_ms: int) -> Array:
	var r: Object = ring()
	if r == null:
		return []
	held.hold_s = {"walk": _cfg_int("acts.body_hold_s", 600), "still": _cfg_int("acts.focus_hold_s", 1200)}
	var focused: bool = bool(r.senses.screen_on())
	var out: Array = []
	for act in held.step(sample, now_ms, int(wall_ms.call()), focused):
		out.append(commit(act as Dictionary, now_ms))
	return out


## THE ONE COMPLETION ROUTE: commit the sensed act, then feed it once.
## {ok, reason, completion_id, receipt?, fed?}.
func commit(act: Dictionary, now_ms: int) -> Dictionary:
	var r: Object = ring()
	if r == null:
		return {"ok": false, "reason": "the ring is gone"}
	var line: int = int(act.get("line", 0))
	var attested: bool = bool(act.get("attested", false))
	if line == 6 and not attested:
		return {"ok": false, "reason": "the connection need is restored only by another Hexy (attested)",
			"completion_id": String(act.get("completion_id", ""))}
	var row: Dictionary = act.duplicate(true)
	var strength: float = _cfg_float("acts.feed_strength", 0.25)
	row["restore"] = {"line": line, "strength": strength}
	var signed: Dictionary = r.journal.sign(row)
	var cid: String = String(act.get("completion_id", ""))
	if not bool(signed.get("ok", false)):
		return {"ok": false, "reason": String(signed.get("reason", "")), "completion_id": cid}
	if bool(signed.get("duplicate", false)):
		return {"ok": false, "reason": "already committed: fed nothing", "completion_id": cid, "duplicate": true}
	return _apply(signed, now_ms)


## Apply a committed restoration once, then mark it applied.
func _apply(receipt: Dictionary, now_ms: int) -> Dictionary:
	var r: Object = ring()
	var restore: Dictionary = receipt.get("restore", {}) as Dictionary
	var cid: String = String(receipt.get("completion_id", ""))
	var source: String = "attested" if bool(receipt.get("attested", false)) else String(receipt.get("addon", ""))
	var fed: Dictionary = r.brain.feed(int(restore.get("line", 0)), float(restore.get("strength", 0.0)), source, now_ms)
	if bool(fed.get("ok", false)):
		r.journal.mark_applied(cid, now_ms)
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


# -- permissions -----------------------------------------------------------------

## The microphone grant: the OS's word on Android; elsewhere the person's tap.
func _mic_granted() -> bool:
	if is_android:
		var got: Variant = os_granted.call() if os_granted.is_valid() else PackedStringArray()
		var granted: PackedStringArray = PackedStringArray(got) if (got is PackedStringArray or got is Array) else PackedStringArray()
		return granted.has(MIC_PERMISSION) or granted.has("RECORD_AUDIO")
	return _asked


## What the OS (or, off Android, the person) actually granted, per sense.
func grants() -> Dictionary:
	var r: Object = ring()
	var motion: bool = bool(r.has_motion_sensors) if r != null else false
	return {
		"sight": null, "place": null,
		"sound": _mic_granted(),
		"body": true if motion else null,
		"people": true,
		"prompt": true,
	}


func _allow_all() -> Dictionary:
	_asked = true
	var before: bool = _mic_granted()
	var asked: PackedStringArray = PackedStringArray()
	if is_android and not before:
		asked.append("sound")
		if os_request.is_valid():
			os_request.call()
	var g: Dictionary = grants()
	var pending: PackedStringArray = PackedStringArray()
	if is_android and not bool(g["sound"]):
		pending.append("sound")
	var reason: String = "asked the OS for the microphone; the answer comes from its dialog" if not asked.is_empty() 		else ("already granted" if is_android else "no permission system on this platform: allowed by your tap")
	return {"ok": true, "reason": reason, "asked": asked, "pending": pending, "grants": g,
		"absent": ["sight", "place"]}


# -- the seam -------------------------------------------------------------------

func act(id: String, args: Dictionary = {}) -> Dictionary:
	if not IDS.has(id):
		return {"ok": false, "reason": "not built: %s" % id}
	match id:
		"allow_all":
			return _allow_all()
	return {"ok": false, "reason": "not built: %s" % id}
