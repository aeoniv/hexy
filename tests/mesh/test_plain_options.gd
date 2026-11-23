extends SceneTree
## OWN TEST (gd6, ixmesh/9, build 770: ixmesh/8 set Nearby's unexported medium lists and Play
## services refused them on both phones, "Invalid advertising options for non-exempt client";
## the phones never linked). Owner 2026-11-05: Hexy runs offline, the phones are tested with
## Wi-Fi off. THE OPTIONS ARE THE PLAIN PUBLIC ONES OF THE ORIGINAL (ix64-hexy):
##   (ixmesh/12) the phones' own Wi-Fi: DISRUPTIVE upgrade (hotspot / Direct), low power off; a link on the router (WIFI_LAN) is refused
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
	# (ixmesh/12, owner: a WMN on the phones' own Wi-Fi, no router, no internet)
	check(kt.contains("AdvertisingOptions.Builder().setStrategy(strategy).setLowPower(LOW_POWER).setConnectionType(ConnectionType.DISRUPTIVE).build()"), "advertising: disruptive upgrade allowed")
	check(kt.contains("DiscoveryOptions.Builder().setStrategy(strategy).setLowPower(LOW_POWER).build()"), "discovery: the strategy")
	check(kt.contains("ConnectionOptions.Builder().setLowPower(LOW_POWER).setConnectionType(ConnectionType.DISRUPTIVE).build()"), "a connection: disruptive (leaves the access point for hotspot / Direct)")
	check(kt.contains("private val LOW_POWER = false"), "low power off: the link may move to Wi-Fi")
	var g: int = kt.find("private fun guardMedium(")
	var gb: String = kt.substr(g, 1400)
	check(g >= 0 and gb.contains("REJECTED wifi_lan") and gb.contains("disconnectFromEndpoint(endpointId)") and gb.contains("apJoined()"),
		"TRAP: a fast link while the phone is on a router is WIFI_LAN: refused and cut")
	check(gb.contains("medium=WIFI_P2P") and gb.contains("medium=BLE"), "the phones' own Wi-Fi and BLE are allowed")
	check(kt.contains("guardMedium(endpointId, info.quality)"), "every bandwidth change passes the guard")
	check(kt.count("Options.Builder()") == 4, "no other options are built (%d)" % kt.count("Options.Builder()"))
	var extra: PackedStringArray = PackedStringArray()
	for w: String in ["setDisruptiveUpgrade(", "getDeclaredField", "declaredFields",
			"isAccessible", "java.lang.reflect", "intArrayOf(", "\"zz", "Medium.WIFI_LAN"]:
		if kt.contains(w):
			extra.append(w)
	check(extra.is_empty(), "nothing hidden is set and no upgrade is asked %s" % str(extra))
	check(kt.count(".startAdvertising(") == 1 and kt.contains("val adv = advertisingOptions()"), "advertising takes advertisingOptions()")
	check(kt.count(".startDiscovery(") == 1 and kt.contains("val disc = discoveryOptions()"), "discovery takes discoveryOptions()")
	check(kt.count(".requestConnection(") == 1 and kt.contains("c.requestConnection(myName, endpointId, connectionCallback, options)")
		and kt.contains("val options = if (bleOnly.contains(name)) bleOptions() else connectionOptions()"), "every connection request takes connectionOptions(), or BLE only after a router link was refused")
	check(kt.contains("Log.i(TAG, \"mesh_medium endpoint=$endpointId medium=BLE upgrade=disruptive\")"),
		"one mesh_medium line per connection")
	check(not FileAccess.file_exists("res://android_plugin/ixmesh/consumer-rules.pro")
		and not FileAccess.get_file_as_string(GRADLE).contains("consumer-rules"), "no keep rules for hidden fields")
	var version: String = FileAccess.get_file_as_string("res://addons/ixmesh/bin/VERSION").strip_edges()
	check(FileAccess.get_file_as_string(MESH_KT).contains("const val PLUGIN_VERSION = \"ixmesh/12\"") and version == "ixmesh/12"
		and MeshPeer.REQUIRES == "ixmesh/12", "ixmesh/12 in the Kotlin, the add-on stamp and MeshPeer (%s)" % version)
	# (ixmesh/12) a BLE link rides the radios: they never restart while a Hexy is linked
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
