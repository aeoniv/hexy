extends SceneTree
## OWN TEST (gd6, ixmesh/9, build 770: ixmesh/8 set Nearby's unexported medium lists and Play
## services refused them on both phones, "Invalid advertising options for non-exempt client";
## the phones never linked). Owner 2026-11-05: Hexy runs offline, the phones are tested with
## Wi-Fi off. THE OPTIONS ARE THE PLAIN PUBLIC ONES OF THE ORIGINAL (ix64-hexy):
##   advertising and discovery  setStrategy(P2P_CLUSTER) only
##   a connection               Nearby's default options
##   nothing hidden             no reflection, no medium list, no keep rules for them
##   one log line               "mesh_media plain"

const MESH_KT := "res://android_plugin/ixmesh/src/main/kotlin/com/ix64/hexy/mesh/IxMesh.kt"
const GRADLE := "res://android_plugin/ixmesh/build.gradle.kts"
const MeshPeer = preload("res://scripts/logic/mesh/mesh_peer.gd")

var failed: bool = false


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true


func _initialize() -> void:
	var kt: String = _code(FileAccess.get_file_as_string(MESH_KT))
	check(kt.length() > 1000, "the ixmesh Kotlin is in the tree")
	check(kt.contains("private val strategy = Strategy.P2P_CLUSTER"), "the strategy is P2P_CLUSTER")
	check(kt.contains("private fun advertisingOptions(): AdvertisingOptions = AdvertisingOptions.Builder().setStrategy(strategy).build()"),
		"advertising: setStrategy only")
	check(kt.contains("private fun discoveryOptions(): DiscoveryOptions = DiscoveryOptions.Builder().setStrategy(strategy).build()"),
		"discovery: setStrategy only")
	check(kt.contains("private fun connectionOptions(): ConnectionOptions = ConnectionOptions.Builder().build()"),
		"a connection: Nearby's default options")
	check(kt.count("Options.Builder()") == 3, "no other options are built (%d)" % kt.count("Options.Builder()"))
	var extra: PackedStringArray = PackedStringArray()
	for w: String in ["setLowPower(", "setConnectionType(", "setDisruptiveUpgrade(", "getDeclaredField", "declaredFields",
			"isAccessible", "java.lang.reflect", "intArrayOf(", "\"zz"]:
		if kt.contains(w):
			extra.append(w)
	check(extra.is_empty(), "nothing else is asked of the options, nothing hidden is set %s" % str(extra))
	check(kt.count(".startAdvertising(") == 1 and kt.contains("client?.startAdvertising(myName, serviceId, connectionCallback, adv)")
		and kt.contains("val adv = advertisingOptions()"), "advertising takes advertisingOptions()")
	check(kt.count(".startDiscovery(") == 1 and kt.contains("client?.startDiscovery(serviceId, discoveryCallback, disc)")
		and kt.contains("val disc = discoveryOptions()"), "discovery takes discoveryOptions()")
	check(kt.count(".requestConnection(") == 1 and kt.contains("c.requestConnection(myName, endpointId, connectionCallback, options)")
		and kt.contains("val options = connectionOptions()"), "every connection request takes connectionOptions()")
	check(kt.count("mesh_media") == 1 and kt.contains("Log.i(TAG, \"mesh_media plain\")"), "one log line: mesh_media plain")
	check(not kt.contains("mesh_medium") and not kt.contains("WIFI_LAN") and not kt.contains("fallback="), "no medium claim in the logs")
	check(not FileAccess.file_exists("res://android_plugin/ixmesh/consumer-rules.pro")
		and not FileAccess.get_file_as_string(GRADLE).contains("consumer-rules"), "no keep rules for hidden fields")
	var version: String = FileAccess.get_file_as_string("res://addons/ixmesh/bin/VERSION").strip_edges()
	check(FileAccess.get_file_as_string(MESH_KT).contains("const val PLUGIN_VERSION = \"ixmesh/9\"") and version == "ixmesh/9"
		and MeshPeer.REQUIRES == "ixmesh/9", "ixmesh/9 in the Kotlin, the add-on stamp and MeshPeer (%s)" % version)
	quit(1 if failed else 0)


## Kotlin with comments taken out (// lines and /* */ blocks), CRLF read as LF.
static func _code(kt: String) -> String:
	var out: PackedStringArray = PackedStringArray()
	var in_block: bool = false
	for raw: String in kt.replace("\r\n", "\n").split("\n"):
		var line: String = raw
		if in_block:
			var end: int = line.find("*/")
			if end < 0:
				continue
			line = line.substr(end + 2)
			in_block = false
		var start: int = line.find("/*")
		if start >= 0:
			var end2: int = line.find("*/", start + 2)
			if end2 >= 0:
				line = line.substr(0, start) + line.substr(end2 + 2)
			else:
				line = line.substr(0, start)
				in_block = true
		var sl: int = line.find("//")
		if sl >= 0 and not line.substr(0, sl).contains("\""):
			line = line.substr(0, sl)
		out.append(line)
	return "\n".join(out)
