class_name SensorRig
extends Node

## N9 §2 — one rig over every `SensorSource`.
##
## The rig owns selection, the single grid, the fan-out of the frame loop and
## the composition of the selected parts into ONE `hexy/skill-window/1`. It
## holds no sensor state of its own: every reading lives in its source.
##
## One grid for everything (contract §1a): 32 Hz, T = 64. The slow / on_change
## sources are held onto that grid by their own adapters, never resampled here.

## HAND-INS (senses may load only itself; the frozen file preloaded all four).
## Set by scripts/integration/hand_ins.gd and read at call time, never in _init:
##   skill_window  SkillWindow (brain)  -- concat + build of the one window.
##                 None: window() refuses with reason "skill_window_absent".
##   oracle_rig    OracleRig (q6)       -- the cast appended as two channels.
##   oracle_feed   OracleFeed (q6)      -- where every cast lands.
##                 None: no cast is taken, the window carries only the sensed
##                 channels, oracle() / oracle_feed() answer null.
##   safe_write    SafeWrite (journal)  -- a set's taught skill kept on disk.
##                 None: a lesson is neither restored nor saved (in memory only).
static var skill_window: Script = null
static var oracle_rig: Script = null
static var oracle_feed_script: Script = null
static var safe_write: Script = null

## N12 §4 -- the two DERIVED channels the rig appends after the sensed ones.
## They are channels only: nothing reads them to grade. score()/teach()/reward
## stay exactly as they were.
const ORACLE_NOVELTY_ID := "oracle.novelty"
const ORACLE_SURPRISE_ID := "oracle.surprise"
const ORACLE_SENSOR_INPUT_ID := "oracle.cast"

## The rig emits every cast it takes. Broker is a resource lock, not a bus
## (see oracle_rig.gd), so whoever owns the bus forwards this.
signal oracle_cast(result: Dictionary)

const RATE_HZ := 32.0
const SAMPLES := 64

## The one composition order. A set's channel layout is a function of the set,
## never of the order the chips were tapped.
const ORDER := ["motion", "mic", "magnetic", "light", "tilt", "clock", "proximity",
	"pressure", "battery",
	## N10 step 3: the camera, last, so every set that existed before it did
	## keeps the channel layout it had.
	"vision"]

const REASON_OK := "ok"
const REASON_PLUGIN_BUSY := "plugin_busy"
const REASON_UNKNOWN_SOURCE := "unknown_source"
const REASON_BUSY := "recording"

## `func() -> SkillLesson`. Unset: `lesson()` returns null and `window()` still
## works.
var lesson_factory: Callable = Callable()

## Where a set's taught skill is kept between runs. A headless test points this
## at a temp dir so it leaves nothing behind.
var store_dir := "user://skills"

var _sources: Dictionary = {}
var _order: Array = []
var _selected: Array = []
var _lessons: Dictionary = {}
var _deps: Dictionary = {}
var _saved: Dictionary = {}
var _oracle: RefCounted = null
var _oracle_feed: RefCounted = null
var _consent := false
var _running := false
var _seq := 0


## (port) Built on first use from the q6 hand-ins, not in _init: the frozen
## rig built both in _init from its preloads.
func _ensure_oracle() -> bool:
	if _oracle != null:
		return true
	if oracle_rig == null or oracle_feed_script == null:
		return false
	_oracle = oracle_rig.new()
	_oracle_feed = oracle_feed_script.new()
	_oracle.cast.connect(_on_oracle_cast)
	return true


## The one OracleRig the rig steps once per composed window.
func oracle() -> RefCounted:
	_ensure_oracle()
	return _oracle


## The one OracleFeed every cast lands in; DOORS reads this same object.
func oracle_feed() -> RefCounted:
	_ensure_oracle()
	return _oracle_feed


func _on_oracle_cast(result: Dictionary) -> void:
	_oracle_feed.update(result)
	oracle_cast.emit(result)


# ------------------------------------------------------------- registration
func register(source: Object) -> void:
	if source == null:
		return
	var key: String = source.id()
	if key.is_empty() or _sources.has(key):
		return
	source.bind(_deps)
	_sources[key] = source
	_order.append(key)


func sources() -> Array:
	var out: Array = []
	for key in _order:
		out.append(_sources[key])
	return out


func source(id: String) -> Object:
	return _sources.get(id, null)


func ids() -> Array:
	return _order.duplicate()


## Shared dependencies handed to every source: `sensor_capture` (may be null),
## `consent` Callable(String) -> bool, optional `record_permission`.
func bind(deps: Dictionary) -> void:
	_deps = deps.duplicate()
	for key in _order:
		(_sources[key]).bind(_deps)


# ---------------------------------------------------------------- selection
func select(new_ids: Array) -> Dictionary:
	if _running:
		return {"ok": false, "reason": REASON_BUSY}
	var wanted: Array = []
	var plugin_sources: Array = []
	for value in new_ids:
		var key := String(value)
		if not _sources.has(key):
			return {"ok": false, "reason": REASON_UNKNOWN_SOURCE, "source": key}
		if wanted.has(key):
			continue
		var candidate = _sources[key]
		var availability: Dictionary = candidate.availability()
		if not bool(availability.get("ok", false)):
			return {"ok": false, "reason": String(availability.get("reason", "")), "source": key}
		if candidate.needs_plugin_session():
			plugin_sources.append(key)
		wanted.append(key)
	if plugin_sources.size() > 1:
		# SensorCapture allows exactly ONE session; two is refused, never
		# silently time-sliced.
		return {"ok": false, "reason": REASON_PLUGIN_BUSY, "source": String(plugin_sources[1]),
			"holder": String(plugin_sources[0])}
	var previous := _selected
	_selected = _in_order(wanted)
	# ARM ON SELECTION. A feed that needs warming (the mic) opens here, not at
	# START, and a dropped chip closes its feed immediately.
	for key in previous:
		if not _selected.has(key):
			(_sources[key]).disarm()
	for key in _selected:
		if not previous.has(key):
			(_sources[key]).arm()
	return {"ok": true, "reason": REASON_OK}


func selected() -> Array:
	return _selected.duplicate()


func _in_order(keys: Array) -> Array:
	var out: Array = []
	for key in ORDER:
		if keys.has(key):
			out.append(key)
	for key in keys:
		if not out.has(key):
			out.append(key)
	return out


func grid() -> Dictionary:
	return {"rate_hz": RATE_HZ, "samples": SAMPLES}


# ---------------------------------------------------------------- lifecycle
func start(elapsed_s: float) -> void:
	for key in _selected:
		(_sources[key]).start(elapsed_s)
	_running = true


func stop() -> void:
	for key in _selected:
		(_sources[key]).stop()
	_running = false


func is_running() -> bool:
	return _running


func poll(elapsed_s: float) -> void:
	for key in _selected:
		(_sources[key]).poll(elapsed_s)


func trim(before_s: float) -> void:
	for key in _selected:
		(_sources[key]).trim(before_s)


## HOW MUCH IS MOVING RIGHT NOW, over the SELECTED sources only. The studio
## segments a gesture on this: an unselected source must never open or close a
## recording. 0.0 when nothing is selected.
## Continuous channels the selected set stacks (one glomerulus is enough for
## the fly; a small set just makes a small code).
func channel_total() -> int:
	var total := 0
	for key in _selected:
		total += int((_sources[key]).channel_count())
	return total


func activity() -> float:
	var top := 0.0
	for key in _selected:
		var source = _sources[key]
		top = maxf(top, float(source.activity() if source.has_method("activity") else source.level()))
	return clampf(top, 0.0, 1.0)


func meters() -> Dictionary:
	var out: Dictionary = {}
	for key in _order:
		out[key] = (_sources[key]).level()
	return out


## Closes every armed feed: the studio calls this when the card closes or the
## app goes to the background.
func disarm_all() -> void:
	for key in _selected:
		(_sources[key]).disarm()


## One row per registered source for the studio `details` toggle.
func diagnostics() -> Array:
	var out: Array = []
	for key in _order:
		var source = _sources[key]
		if source.has_method("diagnostic"):
			out.append(source.diagnostic())
	return out


func availability() -> Dictionary:
	var out: Dictionary = {}
	for key in _order:
		out[key] = (_sources[key]).availability()
	return out


# --------------------------------------------------------------- identity
func set_key() -> String:
	return "+".join(_selected)


func id_key() -> String:
	return set_key().replace("+", "-")


func skill_id() -> String:
	return "skill-" + id_key()


func skill_name() -> String:
	var labels: Array = []
	for key in _selected:
		labels.append((_sources[key]).label())
	return " + ".join(labels)


func tensor_dir() -> String:
	return "%s/%s/windows" % [store_dir, id_key()]


# ----------------------------------------------------------------- window
## `part()` for each selected source in the fixed order, stacked onto one
## grid. Returns `{ok, window, values}` or `{ok:false, reason, source}`
## naming the FIRST voided part — a mixed window is never padded or salvaged.
##
## TIME-SCALE INVARIANCE. With `span_s > 0` the grid rate is stretched so the
## same T = 64 covers exactly that many seconds (rate = 64 / span): a gesture
## done slowly and the same gesture done fast land on the SAME window shape.
## The lesson pins C and T, never rate_hz, so a varying rate is contractual.
func window(suffix: String, span_s: float = 0.0) -> Dictionary:
	if _selected.is_empty():
		return {"ok": false, "reason": "no_selection", "source": ""}
	var builder: Script = skill_window
	if builder == null:
		return {"ok": false, "reason": "skill_window_absent", "source": ""}
	var rate := RATE_HZ if span_s <= 0.0 else float(SAMPLES) / span_s
	var parts: Array = []
	for key in _selected:
		var part: Dictionary = (_sources[key]).part(rate, SAMPLES)
		var reason := _part_refusal(part)
		if reason != "":
			return {"ok": false, "reason": reason, "source": key}
		parts.append(part)
	var stacked: Dictionary = builder.concat(parts)
	if bool(stacked.get("ok", false)):
		stacked["channels"] = _stable_manifest(stacked["channels"] as Array)
		_append_oracle(stacked)
	if not bool(stacked.get("ok", false)):
		return {"ok": false, "reason": String((stacked.get("error", {}) as Dictionary)
			.get("code", "concat_failed")), "source": ""}
	_seq += 1
	var tag := "%s-%s-%04d" % [id_key(), _safe(suffix), _seq]
	var built: Dictionary = builder.build({
		"window_id": "window-" + tag,
		"session_id": "session-" + tag,
		"trial_id": "trial-" + tag,
		"recording_group_id": "group-" + tag,
		"channels": stacked["channels"],
		"values": stacked["values"],
		"rate_hz": float(stacked["rate_hz"]),
		"provenance": "live",
		"tensor_dir": tensor_dir(),
	})
	if not bool(built.get("ok", false)):
		return {"ok": false, "reason": String((built.get("error", {}) as Dictionary)
			.get("code", "build_failed")), "source": ""}
	return built



## N12 §4 -- APPEND THE CAST, NEVER MIX IT IN. The oracle reads the SENSED
## window (the channels the phone actually measured) and its two floats are
## then stacked after them as two continuous channels, constant across T: a
## window-level fact has no shape inside the window. Flagged `derived: true`
## so a reader can tell a measurement from a reading of measurements.
##
## This grows C by 2, so `feature_manifest_hash` changes -- a contract
## revision, noted in docs/plans/hexy-universal-skill-contract.md.
func _append_oracle(stacked: Dictionary) -> void:
	var channels: Array = stacked["channels"] as Array
	var values: PackedFloat32Array = stacked["values"]
	var samples := int(stacked.get("samples", 0))
	var sensed_c := channels.size()
	if samples <= 0 or sensed_c <= 0 or values.size() != sensed_c * samples:
		return
	if not _ensure_oracle():
		return
	var sensed := {"length": samples, "channels": sensed_c, "manifest": channels}
	var hour := int(Time.get_time_dict_from_system().get("hour", 0))
	var result: Dictionary = _oracle.step(sensed, values, hour, Time.get_ticks_msec())
	var novelty := float(result.get("novelty", 0.0))
	var surprise := float(result.get("surprise", 0.0))
	if not is_finite(novelty):
		novelty = 0.0
	if not is_finite(surprise):
		surprise = 0.0
	var grown := values.duplicate()
	grown.resize(values.size() + 2 * samples)
	for t in samples:
		grown[sensed_c * samples + t] = novelty
		grown[(sensed_c + 1) * samples + t] = surprise
	channels.append(_oracle_channel(ORACLE_NOVELTY_ID, "fraction"))
	channels.append(_oracle_channel(ORACLE_SURPRISE_ID, "nat"))
	stacked["channels"] = channels
	stacked["values"] = grown


func _oracle_channel(channel_id: String, unit: String) -> Dictionary:
	return {"channel_id": channel_id, "sensor_input_id": ORACLE_SENSOR_INPUT_ID,
		"family": "continuous", "axis": "", "unit": unit, "native_rate_hz": 0.0,
		"norm_hint": "none", "invariance": [], "age_channel": false, "derived": true}


## THE MANIFEST DESCRIBES THE SET, NOT THE CAPTURE.
##
## `SkillLesson` pins `feature_manifest_hash` on the first exemplar and
## refuses every later window whose hash differs -- and the hash is taken over
## the WHOLE channel manifest. Several adapters (motion, magnetic, pressure)
## write the rate they MEASURED in that recording into `native_rate_hz`, and a
## real phone never delivers two recordings at exactly the same median frame
## delta. That is why the second YES on the device answered
## `feature_manifest_hash_mismatch`.
##
## A measured rate is a fact about one capture, so it does not belong in the
## contract the exemplars share: the rig states it as `0.0` (not stated),
## exactly the adapters own default, and the live rate stays where a person
## can actually use it -- the studio details row.
const MEASURED_KEYS := ["native_rate_hz"]

func _stable_manifest(channels: Array) -> Array:
	var out: Array = []
	for value in channels:
		var entry: Dictionary = (value as Dictionary).duplicate(true)
		for key in MEASURED_KEYS:
			if entry.has(key):
				entry[key] = 0.0
		out.append(entry)
	return out


func _part_refusal(part: Dictionary) -> String:
	if part.has("window"):
		if bool(part.get("ok", false)):
			return ""
		return String(part.get("status_reason",
			String((part.get("error", {}) as Dictionary).get("code", "rejected"))))
	var status := String(part.get("status", ""))
	if status == "ok" or status == "valid":
		return ""
	var reason := String(part.get("status_reason", ""))
	return reason if reason != "" else "rejected"


static func _safe(value: String) -> String:
	var out := ""
	for character in value:
		var ch := String(character)
		if "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_-".contains(ch):
			out += ch
		else:
			out += "-"
	return out if not out.is_empty() else "x"


# ----------------------------------------------------------------- lessons
## One lesson per set_key, created lazily through `lesson_factory` and kept
## as a child of the rig. Switching selection never touches another set's
## lesson.
func lesson() -> Node:
	if _selected.is_empty():
		return null
	var key := set_key()
	if _lessons.has(key):
		return _lessons[key]
	if not lesson_factory.is_valid():
		return null
	var created: Variant = lesson_factory.call()
	if not (created is Node):
		return null
	var node: Node = created
	_lessons[key] = node
	add_child(node)
	if node.has_method("configure"):
		node.call("configure", skill_id(), skill_name())
	if node.has_method("set_consent"):
		node.call("set_consent", _consent)
	# TEACH SURVIVES RESET. What was taught for this set is read back before the
	# lesson is handed out, and every later change writes it again.
	_restore_lesson(key, node)
	if node.has_signal("state_changed"):
		node.connect("state_changed", func(_snapshot: Dictionary) -> void: _save_lesson(key))
	return node


## `<store_dir>/<id_key>/skill.json` -- one record per SET, the same identity
## the windows and the skill_id already use.
func lesson_path(key: String) -> String:
	return "%s/%s/skill.json" % [store_dir, key.replace("+", "-")]


func _restore_lesson(key: String, node: Node) -> void:
	if not node.has_method("import_skill_record"):
		return
	var writer: Script = safe_write
	if writer == null:
		return
	var path := lesson_path(key)
	if not FileAccess.file_exists(path):
		return
	# SafeWrite falls back to skill.json.bak when the main file will not parse.
	var loaded: Dictionary = writer.read_json(path)
	var parsed: Variant = loaded.get("value", null)
	if not (parsed is Dictionary):
		var bak: Dictionary = writer._try_read("%s.bak" % path)
		parsed = bak.get("value", null)
	if not (parsed is Dictionary):
		print("hexy.%s lesson restored ok=false reason=%s" % [key, "unreadable"])
		return
	var result: Dictionary = node.call("import_skill_record", parsed as Dictionary)
	print("hexy.%s lesson restored ok=%s reason=%s" % [key,
		bool(result.get("ok", false)), String(result.get("reason", ""))])
	if bool(result.get("ok", false)):
		_saved[key] = true


func _save_lesson(key: String) -> void:
	var node: Node = _lessons.get(key, null)
	if node == null or not node.has_method("export_skill_record"):
		return
	var made: Dictionary = node.call("export_skill_record")
	# Nothing taught yet (or a record that refused to fit): there is no skill to
	# keep, so nothing is written.
	if not bool(made.get("ok", false)):
		return
	var writer: Script = safe_write
	if writer == null:
		return
	var path := lesson_path(key)
	# Atomic: tmp + verify + rename, previous good copy kept as skill.json.bak.
	if not writer.write_json(path, made["record"]):
		print("hexy.%s lesson saved bytes=%d" % [key, 0])
		return
	# First save only: after that it is every teach, and the log is not a diary.
	if not bool(_saved.get(key, false)):
		_saved[key] = true
		print("hexy.%s lesson saved bytes=%d" % [key, int(made.get("bytes", 0))])


func has_lesson(key: String) -> bool:
	return _lessons.has(key)


func lesson_keys() -> Array:
	return _lessons.keys()


## N15 §4 (additive, read-only): every lesson this rig has built, one per set.
func lessons() -> Array:
	return _lessons.values()


func set_consent(granted: bool) -> void:
	_consent = granted
	for key in _lessons:
		var node: Node = _lessons[key]
		if node != null and node.has_method("set_consent"):
			node.call("set_consent", granted)


func consent_granted() -> bool:
	return _consent


## Writes a `Consents` key through the writer the app bound
## (`deps["consent_writer"]`, normally `Consents.remember`). Without a writer
## nothing is claimed to be granted and this answers false, so the studio can
## say so instead of showing a switch that does nothing.
func grant(key: String, on: bool) -> bool:
	var writer: Variant = _deps.get("consent_writer", null)
	if not (writer is Callable) or not (writer as Callable).is_valid():
		return false
	return bool((writer as Callable).call(key, on))


## True when the bound resolver says this key is granted.
func consent_for(key: String) -> bool:
	var resolver: Variant = _deps.get("consent", null)
	if resolver is Callable and (resolver as Callable).is_valid():
		return bool((resolver as Callable).call(key))
	return false
