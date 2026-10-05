class_name IxKeepAdapter
extends PluginAdapter

const SINGLETON := "IxMnn"
const REQUIRES := "ixmnn/9"

signal beat(count: int)

var _override: Object = null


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
	if node() != null and node().keep_beat.is_connected(_on_beat):
		node().keep_beat.disconnect(_on_beat)
	detach()


func start() -> bool:
	return bool(node().keep_start()) if available() else false


func stop() -> void:
	if available():
		node().keep_stop()


func running() -> Variant:
	return bool(node().keep_running()) if available() else null


func count() -> Variant:
	return int(node().keep_count()) if available() else null


func _on_beat(count: int) -> void:
	beat.emit(count)
