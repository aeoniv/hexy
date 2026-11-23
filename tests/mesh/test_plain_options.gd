extends SceneTree
## OWN TEST (gd6, ixmesh/9, build 770: ixmesh/8 set Nearby's unexported medium lists and Play
## services refused them on both phones, "Invalid advertising options for non-exempt client";
## the phones never linked). Owner 2026-11-05: Hexy runs offline, the phones are tested with
## Wi-Fi off. THE OPTIONS ARE THE PLAIN PUBLIC ONES OF THE ORIGINAL (ix64-hexy):
##   (ixmesh/11) advertising, discovery and connections: P2P_CLUSTER, low power (BT/BLE, no upgrade: never WIFI_LAN)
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
	# (ixmesh/11, standing rule: direct links, never a shared router) low power everywhere: BT / BLE, no upgrade
	check(kt.contains("AdvertisingOptions.Builder().setStrategy(strategy).setLowPower(LOW_POWER).build()"), "advertising: low power")
	check(kt.contains("DiscoveryOptions.Builder().setStrategy(strategy).setLowPower(LOW_POWER).build()"), "discovery: low power")
	check(kt.contains("ConnectionOptions.Builder().setLowPower(LOW_POWER).build()"), "a connection: low power, no bandwidth upgrade")
	check(kt.contains("private val LOW_POWER = true"), "TRAP: low power is on, so WIFI_LAN is never allowed")
	check(kt.count("Options.Builder()") == 3, "no other options are built (%d)" % kt.count("Options.Builder()"))
	var extra: PackedStringArray = PackedStringArray()
	for w: String in ["setConnectionType(", "setDisruptiveUpgrade(", "getDeclaredField", "declaredFields",
			"isAccessible", "java.lang.reflect", "intArrayOf(", "\"zz", "Medium.WIFI_LAN"]:
		if kt.contains(w):
			extra.append(w)
	check(extra.is_empty(), "nothing hidden is set and no upgrade is asked %s" % str(extra))
	check(kt.count(".startAdvertising(") == 1 and kt.contains("val adv = advertisingOptions()"), "advertising takes advertisingOptions()")
	check(kt.count(".startDiscovery(") == 1 and kt.contains("val disc = discoveryOptions()"), "discovery takes discoveryOptions()")
	check(kt.count(".requestConnection(") == 1 and kt.contains("c.requestConnection(myName, endpointId, connectionCallback, options)")
		and kt.contains("val options = connectionOptions()"), "every connection request takes connectionOptions()")
	check(kt.contains("Log.i(TAG, \"mesh_medium endpoint=$endpointId medium=$MEDIUM\")") and kt.contains("wifi_lan=off"),
		"one mesh_medium line per connection")
	check(not FileAccess.file_exists("res://android_plugin/ixmesh/consumer-rules.pro")
		and not FileAccess.get_file_as_string(GRADLE).contains("consumer-rules"), "no keep rules for hidden fields")
	var version: String = FileAccess.get_file_as_string("res://addons/ixmesh/bin/VERSION").strip_edges()
	check(FileAccess.get_file_as_string(MESH_KT).contains("const val PLUGIN_VERSION = \"ixmesh/11\"") and version == "ixmesh/11"
		and MeshPeer.REQUIRES == "ixmesh/11", "ixmesh/11 in the Kotlin, the add-on stamp and MeshPeer (%s)" % version)
	# (ixmesh/11) a BLE link rides the radios: they never restart while a Hexy is linked
	var rr: int = kt.find("private fun restartRadios(")
	var body: String = kt.substr(rr, 900)
	check(rr >= 0 and body.contains("if (peers.isNotEmpty())") and body.find("if (peers.isNotEmpty())") < body.find("c.stopAdvertising()"),
		"the radios restart only while no Hexy is linked (the guard comes before stopAdvertising)")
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
