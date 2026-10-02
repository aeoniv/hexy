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

const LiveScript = preload("res://scripts/logic/senses/live.gd")
const SensesScript = preload("res://scripts/logic/senses/senses.gd")

## The ids of the seam, in the order the screen meets them.
const IDS: PackedStringArray = [
	"allow_all", "teach_start", "teach_pause", "teach_resume", "teach_finish",
	"teach_save", "teach_discard", "learn_start", "learn_done", "learn_skip",
	"mesh_start", "link_request", "share_send", "share_keep", "share_refuse",
	"download", "setting_set", "prompt", "leave",
]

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


## Called by the ring before the sample: poll the live senses on the ring's clock.
func before_sample(now_ms: int) -> void:
	if is_instance_valid(live):
		live.poll(now_ms)


# -- the seam -------------------------------------------------------------------

func act(id: String, args: Dictionary = {}) -> Dictionary:
	if not IDS.has(id):
		return {"ok": false, "reason": "not built: %s" % id}
	return {"ok": false, "reason": "not built: %s" % id}
