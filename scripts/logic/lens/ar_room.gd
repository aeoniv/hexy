extends RefCounted
## AR ROOM — the one door to the IxAr plugin (android_plugin/ixar): ARCore on the
## back camera, planes, a centre hit-test that places an anchor, anchors kept per
## room in app storage. Never crashes: no plugin, no ARCore or an unsupported
## phone answers is_supported() == false with a reason, and every call no-ops.
##
## API
##   is_supported() -> bool        reason() -> String ("" when supported)
##   start(room_id) -> bool        stop()
##   place_anchor() -> String      id, or "" (reason() says why)
##   anchors() -> Array[Dictionary] {id, x, y, z, distance, tracking}
##   signal anchors_changed(list: Array)

signal anchors_changed(list: Array)

const SINGLETON := "IxAr"
const NEEDS := "ixar/1"

var _plugin: Object = null
var _reason := ""
var _anchors: Array = []
var _running := false
var _native := false


## [plugin] injects a mock (tests); null looks up the Android singleton.
func _init(plugin: Object = null) -> void:
	if plugin == null and Engine.has_singleton(SINGLETON):
		plugin = Engine.get_singleton(SINGLETON)
		_native = true
	if plugin == null:
		_reason = "no ar plugin on this platform"
		return
	# (build 150, Fold: "ar plugin version mismatch" with IxAr up and ARCore installed) a JNI
	# singleton answers has_method false: the native plugin is called directly (as
	# ixcap_adapter does), and any "ixar/<n>" is this plugin.
	var ver: String = str(plugin.call("version")) if _native or plugin.has_method("version") else ""
	if not ver.begins_with("ixar/") or int(ver.trim_prefix("ixar/")) < 1:
		_reason = "ar plugin version mismatch (needs %s, has %s)" % [NEEDS, ver if ver != "" else "none"]
		return
	print("hexy proof: ar_plugin version=%s" % ver)
	_plugin = plugin
	if _native or plugin.has_signal("anchors_changed"):
		plugin.connect("anchors_changed", _on_anchors_changed)


func is_supported() -> bool:
	if _plugin == null:
		return false
	_reason = str(_plugin.call("support_reason"))
	return _reason == ""


func reason() -> String:
	return _reason


func start(room_id: String) -> bool:
	if not is_supported():
		return false
	_reason = str(_plugin.call("start", room_id))
	_running = _reason == ""
	return _running


func stop() -> void:
	if _plugin != null and _running:
		_plugin.call("stop")
	_running = false


func place_anchor() -> String:
	if _plugin == null or not _running:
		if _reason == "":
			_reason = "ar not running"
		return ""
	return str(_plugin.call("place_anchor"))


## (teach room) ask Google Play to install ARCore: "" when installed, else what happened.
func request_install() -> String:
	if _plugin == null or (not _native and not _plugin.has_method("request_install")):
		return _reason if _reason != "" else "no ar plugin on this platform"
	return str(_plugin.call("request_install"))


func running() -> bool:
	return _running


func anchors() -> Array:
	if _plugin != null:
		_anchors = _parse(str(_plugin.call("anchors")))
	return _anchors.duplicate(true)


func _on_anchors_changed(json: String) -> void:
	_anchors = _parse(json)
	anchors_changed.emit(_anchors.duplicate(true))


static func _parse(json: String) -> Array:
	var v: Variant = JSON.parse_string(json)
	var out: Array = []
	if typeof(v) != TYPE_ARRAY:
		return out
	for e: Variant in v:
		if typeof(e) != TYPE_DICTIONARY:
			continue
		out.append({
			"id": str(e.get("id", "")),
			"x": float(e.get("x", 0.0)), "y": float(e.get("y", 0.0)), "z": float(e.get("z", 0.0)),
			"distance": float(e.get("distance", -1.0)),
			"tracking": str(e.get("tracking", "stopped")),
		})
	return out
