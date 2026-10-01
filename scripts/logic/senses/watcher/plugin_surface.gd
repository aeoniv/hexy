class_name WatcherPluginSurface
extends RefCounted

## Callers supply the version-checked Seam.ixmnn() object. Android's
## JNISingleton does not expose @UsedByGodot methods through has_method.
## Keep reflection only for script objects used by desktop regression tests.
const METHODS := [
	"get_system_anchor_json", "get_ambient_lux_sample", "get_proximity_sample",
	"get_battery_level_sample", "get_ambient_lux", "get_proximity", "get_battery_level",
]

static func supports(node: Object, method: String) -> bool:
	if node == null or not METHODS.has(method):
		return false
	if Engine.has_singleton("IxMnn") and node == Engine.get_singleton("IxMnn"):
		return true
	return node.has_method(method)
