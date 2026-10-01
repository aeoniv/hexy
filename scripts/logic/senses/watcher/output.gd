class_name WatcherOutput
extends RefCounted

## Executes action requests: consent+arm recheck at execution, writes
## Receipts, fixture sink vs live HexyActs. Adapter: the live clock is never
## read here directly -- `now_mono` is always injected by the caller
## (watcher.gd), which reads `Clock.seconds()` at its own edge.
##
## Only `speaker` and `haptic` can execute; `screen`/`radio` are always a
## no-op `door_noop` and never call `acts`. Glass only looks; nothing here
## reaches scripts/glass or scripts/creature.

var _provenance: String
var _acts  # duck-typed HexyActs-shaped Object, or null for fixture-only tests
var _sink: Callable
var _session_id: String
var _broker  # duck-typed Broker-shaped Object, or null

var _armed: bool = false
var _action_counter: int = 0
var _pending: Dictionary = {}  # receipt id -> receipt (status "requested")

## Bounded default haptic duration in ms. Real HexyActs._buzz (scripts/core/
## acts.gd) clamps 0..HAPTIC_MAX_MS(250) and refuses a value that clamps to 0
## ("a haptic act with no duration") -- an act with `value == null` clamps to
## int(null) == 0 and is always refused. A watcher-requested buzz is a short,
## bounded tap: well under HexyActs.HAPTIC_MAX_MS, and never zero.
const HAPTIC_DEFAULT_MS: int = 120
const HAPTIC_MIN_MS: int = 1
const HAPTIC_MAX_MS: int = 250

## THE BUS SCHEMA, HANDED IN (port s3 senses). The frozen file called
## HexyMsg.act (scripts/core/msg.gd, mesh) to shape the one live Act it hands
## to HexyActs; senses may load nothing outside itself, so the shell hands the
## schema in: an Object answering `act(door, t_ns, value, meta) -> Dictionary`.
## With none, a live dispatch refuses ("refused:no_schema") -- it never sends
## an Act it could not shape. Fixture provenance never reaches that line.
static var msg_schema: Object = null


func _init(provenance: String, acts = null, sink: Callable = Callable(),
		session_id: String = "", broker = null) -> void:
	_provenance = provenance
	_acts = acts
	_sink = sink
	_session_id = session_id
	_broker = broker


func arm(on: bool) -> void:
	_armed = on


func is_armed() -> bool:
	return _armed


## Requests one action for one door. If `consent` and armed, resolves and
## dispatches immediately; otherwise the receipt is left `requested` and
## held pending until [method cancel_pending] or a later successful call.
func request(event_id: String, door: String, now_mono: float, consent: bool) -> Dictionary:
	_action_counter += 1
	var action_id: String = "%s-a%d" % [event_id, _action_counter]
	var id: String = "%s-r%d" % [event_id, _action_counter]
	var requested: Dictionary = WatcherReceipts.requested(id, event_id, action_id, door,
		_provenance, _session_id, now_mono)

	if not consent or not _armed:
		_pending[id] = requested
		return requested.duplicate(true)

	return _dispatch(requested, now_mono)


func _dispatch(requested: Dictionary, now_mono: float) -> Dictionary:
	var door: String = String(requested.get("door", ""))
	if door == "screen" or door == "radio":
		return WatcherReceipts.failed(requested, "door_noop")

	if _provenance != "live":
		# Fixture provenance: only a fixture sink can "accept" execution.
		# With no sink there is nothing to accept -- refuse rather than
		# silently succeed.
		if not _sink.is_valid():
			return WatcherReceipts.failed(requested, "refused:no_sink")
		var ok: bool = bool(_sink.call(requested))
		return WatcherReceipts.executed(requested, now_mono) if ok else \
			WatcherReceipts.failed(requested, "refused:fixture_sink")

	if _acts == null:
		# Live provenance with no HexyActs to dispatch through: fail, never
		# fall through to a fixture-shaped success.
		return WatcherReceipts.failed(requested, "refused:no_sink")

	if _broker != null and String(_broker.call("holder", door)) != "":
		return WatcherReceipts.failed(requested, "speaker_contention")

	if msg_schema == null:
		return WatcherReceipts.failed(requested, "refused:no_schema")
	var t_ns: int = int(now_mono * 1_000_000_000.0)
	var value: Variant = _act_value(door)
	var msg: Dictionary = msg_schema.call("act", door, t_ns, value, {"watcher_event": String(requested.get("event_id", ""))})
	var ok2: bool = bool(_acts.call("perform", msg))
	if ok2:
		return WatcherReceipts.executed(requested, now_mono)
	var last_refusal: String = String(_acts.get("last_refusal"))
	if last_refusal.findn("held") >= 0:
		return WatcherReceipts.failed(requested, "speaker_contention")
	return WatcherReceipts.failed(requested, "refused:%s" % last_refusal)


## The Act `value` for `door`, matching what HexyActs (scripts/core/acts.gd)
## actually accepts. `speaker` plays fine with `value == null` (falls back to
## HexyActs.SONG_HZ); `haptic` does not -- `_buzz` clamps a null/absent value
## to 0ms and refuses it ("a haptic act with no duration"), so a bounded,
## nonzero, validated duration is supplied here.
func _act_value(door: String) -> Variant:
	if door != "haptic":
		return null
	return clampi(HAPTIC_DEFAULT_MS, HAPTIC_MIN_MS, HAPTIC_MAX_MS)


## Cancels every receipt left `requested` (never dispatched): status becomes
## `cancelled`, reason `reason`. No receipt is manufactured for an action
## that was never requested.
func cancel_pending(reason: String, now_mono: float) -> Array:
	var out: Array = []
	for id in _pending.keys():
		out.append(WatcherReceipts.cancelled(_pending[id], reason))
	_pending.clear()
	return out
