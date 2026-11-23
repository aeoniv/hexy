extends SceneTree
## OWN TEST (gd6, ixmesh/8, build 768: the A22/Fold link dropped on WIFI_LAN and 50 s later there
## was still no link). AFTER A FORCED DISCONNECT THE TWO HEXYS LINK AGAIN AT ONCE:
##   mesh     a Hexy that was linked and left is linked again the moment it is heard directly
##            again (within Mesh.RELINK_KEEP_MS), on both phones, not after link_after_ms (10 s)
##            a second time; the link back is said once ("hexy proof: mesh_relink_ms=")
##   plugin   the Kotlin restarts advertising and discovery on every disconnect, asks the known
##            Hexy again when it is found, watches until it is back, and logs mesh_relink_ms=

const Air := preload("res://tests/mesh/support/air.gd")
const Keys := preload("res://tests/mesh/support/keys.gd")
const MeshScript := preload("res://scripts/logic/mesh/mesh.gd")
const MESH_KT := "res://android_plugin/ixmesh/src/main/kotlin/com/ix64/hexy/mesh/IxMesh.kt"

var failed: bool = false


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true


func _initialize() -> void:
	_test_mesh_relink()
	_test_plugin_relink()
	quit(1 if failed else 0)


func _pump_all(m: Array, air, clock: Clock, t: int) -> void:
	for f in m:
		f.pump(t, 9)
	air.flush()
	clock.advance_ms(1000)


func _test_mesh_relink() -> void:
	var clock: Clock = Clock.fake(2_000_000)
	Clock.use(clock)
	var air := Air.new()
	air.auto = false
	var links: Array = []
	var m: Array = []
	for i in range(2):
		var f = MeshScript.new()
		var l = air.link()
		links.append(l)
		f.link = l
		f.key = Keys.key(i + 2)
		f.link_after_ms = 10_000
		check(bool(f.start("hexy-r%d" % i, "").ok), "phone %d starts" % i)
		m.append(f)
	var t: int = 100_000
	for _s in range(16):
		_pump_all(m, air, clock, t)
		t += 1000
	var a_id: String = m[0].my_id()
	var b_id: String = m[1].my_id()
	check(m[0].is_linked(b_id) and m[1].is_linked(a_id), "the two Hexys are linked (after link_after_ms)")
	# The forced disconnect: the radio link drops on both phones.
	air.reach(links[0], links[1], false)
	# Gone longer than the fabric keeps a silent Hexy (STALE_PEER_MSEC, 10 s): build 768's Nearby
	# tried its own reconnect for 15 s before it said the endpoint was gone.
	for _s in range(15):
		_pump_all(m, air, clock, t)
		t += 1000
	check(not m[0].is_linked(b_id) and not m[1].is_linked(a_id), "the link dropped: neither is linked")
	# The radios find each other again (the plugin's restart): linked again at once on both.
	air.reach(links[0], links[1], true)
	var back: Array = [-1, -1]
	for s in range(12):
		_pump_all(m, air, clock, t)
		t += 1000
		if back[0] < 0 and m[0].is_linked(b_id):
			back[0] = s + 1
		if back[1] < 0 and m[1].is_linked(a_id):
			back[1] = s + 1
	check(back[0] > 0 and back[0] <= 3 and back[1] > 0 and back[1] <= 3,
		"both linked again within 3 s of the radio link, not 10 s (A %d s, B %d s)" % back)
	check(m[0]._left_ms.is_empty() and m[1]._left_ms.is_empty(), "the link back is counted once (nothing left waiting)")
	# A Hexy never linked before still waits link_after_ms: the relink is for a Hexy met already.
	var c = MeshScript.new()
	var lc = air.link()
	c.link = lc
	c.key = Keys.key(4)
	c.link_after_ms = 10_000
	c.start("hexy-r2", "")
	m.append(c)
	for _s in range(3):
		_pump_all(m, air, clock, t)
		t += 1000
	check(not c.is_linked(a_id) and not m[0].is_linked(c.my_id()), "a newcomer is not linked at once by the relink rule")
	for f in m:
		f.stop()


func _test_plugin_relink() -> void:
	var kt: String = FileAccess.get_file_as_string(MESH_KT)
	check(kt.length() > 0, "the ixmesh Kotlin is in the tree")
	var gone: int = kt.find("override fun onDisconnected(endpointId: String)")
	var body: String = kt.substr(gone, 900) if gone >= 0 else ""
	check(body.contains("lostAtMs[name] = now()") and body.contains("restartRadios(\"disconnect\")"),
		"every disconnect keeps the Hexy as a known peer and restarts the radios at once")
	var restart: int = kt.find("private fun restartRadios(why: String)")
	var rbody: String = kt.substr(restart, 1600) if restart >= 0 else ""
	check(rbody.contains("c.stopAdvertising()") and rbody.contains("c.stopDiscovery()") and rbody.contains("beginRadios(generation, restart = true)")
		and not rbody.contains("stopAllEndpoints"),
		"the restart puts advertising and discovery up again and leaves the other links alone")
	check(kt.contains("Log.i(TAG, \"mesh_relink_ms=${now() - lost} endpoint=$endpointId name=$name\")"),
		"the link back is logged: mesh_relink_ms=<ms> endpoint=<id> name=<name>")
	check(kt.contains("ask(endpointId, info.endpointName, if (lostAtMs.containsKey(info.endpointName)) \"known peer\" else \"found\")"),
		"a known Hexy found again is asked for at once (the lower name asks)")
	check(kt.contains("&& t - found >= ASK_ANYWAY_MS) ask(endpointId, name, \"known peer, not asked\")"),
		"and asked by this side too when the lower name has not asked within ASK_ANYWAY_MS")
	check(kt.contains("RELINK_RESTART_MS = 6_000L") and kt.contains("RELINK_TICK_MS = 1_000L"),
		"the watch looks every second and restarts the radios again after 6 s while the Hexy is missing")
	check(kt.contains("if (restart) {") and kt.contains("armRelinkWatch()"),
		"a restart Nearby refuses never tears down the links that are up: the watch tries again")
	check(kt.contains("if (advertisingUp && discoveryUp && lastState != \"on\") emitState(\"on\", \"\")"),
		"a relink restart does not say the mesh is on a second time")
