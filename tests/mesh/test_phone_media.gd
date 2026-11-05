extends SceneTree
## OWN TEST (gd6, ixmesh/8, build 768: Nearby upgraded the A22/Fold link to WIFI_LAN, through the
## home router, and the link broke with it). WIFI_LAN CAN NEVER BE CHOSEN:
##   lists    the media Nearby is given are BLE and Bluetooth (to find and link) and Wi-Fi
##            hotspot and Wi-Fi Direct (to upgrade); WIFI_LAN, Wi-Fi Aware, NFC and WebRTC never
##   numbers  Nearby's own medium numbers (play-services-nearby 19.3.0)
##   roads    advertising, discovery and every connection request take their options only from
##            the three phone-only builders; no other options are built
##   check    options whose own toString() does not say "enableWifiLan: false" are never handed
##            to Nearby; the fallback is low power (BLE only, no upgrade)
##   log      the medium of a link is logged: "mesh_medium endpoint=X medium=..."
##   pinned   the field names are 19.3.0's: the library version and the keep rules say so

const MESH_KT := "res://android_plugin/ixmesh/src/main/kotlin/com/ix64/hexy/mesh/IxMesh.kt"
const GRADLE := "res://android_plugin/ixmesh/build.gradle.kts"
const RULES := "res://android_plugin/ixmesh/consumer-rules.pro"
const MeshPeer = preload("res://scripts/logic/mesh/mesh_peer.gd")

var failed: bool = false


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true


func _initialize() -> void:
	var kt: String = _code(FileAccess.get_file_as_string(MESH_KT))
	check(kt.length() > 1000, "the ixmesh Kotlin is in the tree")
	# The medium numbers, as ConnectionOptions' own switch reads them in 19.3.0.
	var nums: Dictionary = {"BLUETOOTH": 2, "WIFI_HOTSPOT": 3, "BLE": 4, "WIFI_LAN": 5, "WIFI_AWARE": 6, "NFC": 7, "WIFI_DIRECT": 8, "WEB_RTC": 9}
	var bad: PackedStringArray = PackedStringArray()
	for n: String in nums:
		if not kt.contains("const val %s = %d" % [n, int(nums[n])]):
			bad.append(n)
	check(bad.is_empty(), "Nearby's medium numbers %s" % str(bad))
	var link: PackedStringArray = _list(kt, "val LINK = intArrayOf(")
	var upgrade: PackedStringArray = _list(kt, "val UPGRADE = intArrayOf(")
	var never: PackedStringArray = _list(kt, "val NEVER = intArrayOf(")
	check(link == PackedStringArray(["BLE", "BLUETOOTH"]), "to find and link: BLE and Bluetooth only %s" % str(link))
	check(upgrade == PackedStringArray(["WIFI_HOTSPOT", "WIFI_DIRECT"]), "to upgrade: Wi-Fi hotspot and Wi-Fi Direct only %s" % str(upgrade))
	check(not link.has("WIFI_LAN") and not upgrade.has("WIFI_LAN") and never.has("WIFI_LAN")
		and never.has("WIFI_AWARE") and never.has("NFC") and never.has("WEB_RTC"),
		"WIFI_LAN (and Aware, NFC, WebRTC) is in no list Nearby is given %s" % str(never))
	# The roads: every Nearby call takes the phone-only options.
	check(_count(kt, ".startAdvertising(") == 1 and kt.contains("val adv = advertisingOptions()")
		and kt.contains("client?.startAdvertising(myName, serviceId, connectionCallback, adv)"),
		"advertising takes advertisingOptions() only")
	check(_count(kt, ".startDiscovery(") == 1 and kt.contains("val disc = discoveryOptions()")
		and kt.contains("client?.startDiscovery(serviceId, discoveryCallback, disc)"),
		"discovery takes discoveryOptions() only")
	check(_count(kt, ".requestConnection(") == 1 and kt.contains("val options = connectionOptions() ?: return")
		and kt.contains("c.requestConnection(myName, endpointId, connectionCallback, options)"),
		"every connection request takes connectionOptions() only")
	check(_count(kt, "AdvertisingOptions.Builder()") == 2 and _count(kt, "DiscoveryOptions.Builder()") == 2
		and _count(kt, "ConnectionOptions.Builder()") == 2,
		"no other options are built (each builder: its phone-only lists and its low power fallback)")
	check(kt.contains("mapOf(\"zzx\" to Media.LINK, \"zzy\" to Media.UPGRADE), \"zzi\"")
		and kt.contains("mapOf(\"zzo\" to Media.LINK), \"zzg\"")
		and kt.contains("mapOf(\"zzp\" to Media.LINK, \"zzo\" to Media.UPGRADE), \"zzd\""),
		"the 19.3.0 medium lists: advertising + upgrade, discovery, connection + upgrade")
	check(_count(kt, ".setConnectionType(ConnectionType.DISRUPTIVE).setDisruptiveUpgrade(true)") == 2,
		"advertising and connections allow the disruptive upgrade (the phone-to-phone Wi-Fi radio)")
	# The check.
	check(kt.contains("if (!text.contains(\"enableWifiLan: false\")) return false"),
		"the check: options must say enableWifiLan: false")
	check(kt.contains("if (routerFree(options)) {") and kt.contains("if (routerFree(fallback) || text.contains(\"lowPower: true\")) {")
		and kt.contains("Log.e(TAG, \"mesh_media $what: no options without WIFI_LAN; Nearby is not asked\")\n\t\treturn null"),
		"options that fail the check are never handed to Nearby: low power (BLE only), or nothing")
	check(kt.contains("IllegalStateException(\"no options without WIFI_LAN\")"),
		"with no phone-only options the start is refused, said aloud")
	# The log.
	check(kt.contains("Log.i(TAG, \"mesh_medium endpoint=$endpointId medium=$medium quality=$quality allowed=${Media.ALLOWED}\")"),
		"the medium of a link is logged under the IxMesh tag: mesh_medium endpoint=X medium=...")
	check(kt.contains("\"HIGH\", \"MEDIUM\" -> \"WIFI_HOTSPOT_OR_WIFI_DIRECT\"") and kt.contains("else -> \"BLUETOOTH_OR_BLE\""),
		"no medium is ever logged as WIFI_LAN")
	# Pinned.
	var gradle: String = FileAccess.get_file_as_string(GRADLE)
	check(gradle.contains("com.google.android.gms:play-services-nearby:19.3.0"), "play-services-nearby is 19.3.0, the version the field names are read from")
	check(gradle.contains("consumerProguardFiles(\"consumer-rules.pro\")"), "the keep rules ride with the plugin")
	var rules: String = FileAccess.get_file_as_string(RULES)
	check(rules.contains("AdvertisingOptions { <fields>;") and rules.contains("DiscoveryOptions { <fields>;")
		and rules.contains("ConnectionOptions { <fields>;"), "a minified app keeps the option fields")
	var version: String = FileAccess.get_file_as_string("res://addons/ixmesh/bin/VERSION").strip_edges()
	check(FileAccess.get_file_as_string(MESH_KT).contains("const val PLUGIN_VERSION = \"ixmesh/8\"") and version == "ixmesh/8"
		and MeshPeer.REQUIRES == "ixmesh/8", "ixmesh/8 in the Kotlin, the add-on stamp and MeshPeer (%s)" % version)
	check(not kt.contains("BLUETOOTH_ONLY") and not kt.contains("setLowPower(BLUETOOTH_ONLY)"), "the old switch is gone")
	quit(1 if failed else 0)


## The names in `head`...`)` of the Kotlin.
static func _list(kt: String, head: String) -> PackedStringArray:
	var at: int = kt.find(head)
	if at < 0:
		return PackedStringArray()
	var start: int = at + head.length()
	var inner: String = kt.substr(start, kt.find(")", start) - start)
	var out: PackedStringArray = PackedStringArray()
	for part: String in inner.split(","):
		if part.strip_edges() != "":
			out.append(part.strip_edges())
	return out


static func _count(text: String, what: String) -> int:
	return text.count(what)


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
