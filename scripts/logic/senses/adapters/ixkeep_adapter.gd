class_name IxKeepAdapter
extends PluginAdapter

const SINGLETON := "IxMnn"
const REQUIRES := "ixmnn/10"

signal beat(count: int)

## (cu1) THE CATCH-UP DOORS, handed in by the shell
## (scripts/integration/hand_ins.gd): IxMnn.keep_drain (the beat rows the
## service kept while the engine's loop was stopped) and IxMesh.keep_inbox_drain
## (the payloads the mesh kept meanwhile). Each answers a JSON array (or, from a
## test's stand-in, the parsed Array) and clears what it held. Invalid: nothing
## was kept (desktop, headless), so nothing is replayed.
static var drain_source: Callable = Callable()
static var inbox_source: Callable = Callable()

var _override: Object = null
var _run := 0
## The run the last stop ended: its rows are the ones replayed.
var _ended := 0


func _init(override: Object = null) -> void:
	super._init(REQUIRES, "hexy_keep", "service", "absent")
	_override = override


func singleton_name() -> String:
	return SINGLETON


func present() -> bool:
	return _override != null or Engine.has_singleton(SINGLETON)


func fetch() -> Object:
	return _override if _override != null else Engine.get_singleton(SINGLETON)


func open() -> bool:
	var plugin: Object = attach()
	if plugin == null:
		return false
	if not plugin.keep_beat.is_connected(_on_beat):
		plugin.keep_beat.connect(_on_beat)
	return true


func close() -> void:
	_run = 0
	if node() != null and node().keep_beat.is_connected(_on_beat):
		node().keep_beat.disconnect(_on_beat)
	detach()


func start() -> bool:
	_run = int(node().keep_start()) if available() else 0
	return _run != 0


func stop() -> void:
	if _run != 0:
		_ended = _run
	_run = 0
	if available():
		node().keep_stop()


func running() -> Variant:
	return bool(node().keep_running()) if available() else null


func count() -> Variant:
	return int(node().keep_count()) if available() else null


func _on_beat(run: int, count: int) -> void:
	if _run != 0 and run == _run:
		beat.emit(count)


## (cu1) THE ROWS OF THE RUN THAT JUST ENDED, checked, oldest first: each
## {count, ms, sensors} with `ms` the row's instant on the one clock, read as
## `now_ms` (the clock's now, handed in) minus the row's `age_ms` (the service's
## boot clock now minus the beat's). A row of another run, out of order (its
## count not above the one before), or malformed is dropped. Cleared on read
## natively; [] with no door, no run ended, or an unreadable answer.
func drain(now_ms: int) -> Array:
	var out: Array = []
	var run: int = _ended if _run == 0 else _run
	var last_count: int = -1
	for raw: Variant in _read(drain_source):
		if not (raw is Dictionary):
			continue
		var r: Dictionary = raw
		if r.get("run") == null or r.get("count") == null or r.get("age_ms") == null:
			continue
		if run == 0 or int(r["run"]) != run or int(r["count"]) <= last_count:
			continue
		last_count = int(r["count"])
		var sensors: Variant = r.get("sensors")
		out.append({"count": last_count, "ms": now_ms - maxi(0, int(r["age_ms"])),
			"sensors": sensors if sensors is Dictionary else {}})
	return out


## (cu1) THE MESH'S KEPT PAYLOADS, oldest first by instant: each
## {endpoint, text, ms}, `ms` read as in [drain]. Malformed items dropped.
static func inbox(now_ms: int) -> Array:
	var out: Array = []
	for raw: Variant in _read(inbox_source):
		if raw is Dictionary and raw.get("endpoint") != null and raw.get("text") != null and raw.get("age_ms") != null:
			out.append({"endpoint": String(raw["endpoint"]), "text": String(raw["text"]),
				"ms": now_ms - maxi(0, int(raw["age_ms"]))})
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a["ms"]) < int(b["ms"]))
	return out


static func _read(source: Callable) -> Array:
	if not source.is_valid():
		return []
	var raw: Variant = source.call()
	var parsed: Variant = JSON.parse_string(raw) if raw is String else raw
	return parsed if parsed is Array else []
