extends SceneTree
## (B13 slice 2) THE MESH STAYS UNDER THE KEEP SERVICE: MeshPeer.keep_radios is
## the one new door (IxMesh.keep_radios), asked nothing with no plugin; the
## Kotlin pause teardown is never armed while the radios are kept, an armed one
## is cancelled, a release while away arms the usual grace; ixmesh/6 is the
## version on all three sides; the two plugins name none of each other's classes.

const MeshPeer = preload("res://scripts/logic/mesh/mesh_peer.gd")
const MESH_KT := "res://android_plugin/ixmesh/src/main/kotlin/com/ix64/hexy/mesh/IxMesh.kt"
const MNN_DIR := "res://android_plugin/ixmnn/src/main/kotlin/com/ix64/hexy/mnn"
var failed := false

class FakeMesh extends RefCounted:
	var calls: Array = []
	func keep_radios(on: bool) -> String:
		calls.append(on)
		return "advertising=1 discovery=1 peers=3"


func _initialize() -> void:
	var had: Object = MeshPeer.plugin
	MeshPeer.plugin = null
	check(MeshPeer.keep_radios(true) == null, "no plugin: absent, nothing asked")
	var fake := FakeMesh.new()
	MeshPeer.plugin = fake
	check(MeshPeer.keep_radios(true) == "advertising=1 discovery=1 peers=3" and MeshPeer.keep_radios(false) != null
		and fake.calls == [true, false], "the door passes on and off and answers the radios")
	MeshPeer.plugin = had
	var kt: String = FileAccess.get_file_as_string(MESH_KT)
	check(kt.contains("@UsedByGodot\n\tfun keep_radios(on: Boolean): String") or kt.contains("@UsedByGodot\r\n\tfun keep_radios(on: Boolean): String"),
		"IxMesh exports keep_radios(on: Boolean): String")
	check(kt.contains("if (!running || keepRadios) return\n") or kt.contains("if (!running || keepRadios) return\r\n"),
		"the pause arms no teardown while the radios are kept")
	check(kt.contains("if (!running || keepRadios) return@runOnUiThread"), "an armed teardown that fires while kept does nothing")
	check(kt.contains("pauseTask?.cancel(false)") and kt.contains("} else if (was && paused) {"),
		"keeping cancels an armed teardown; a release while away arms the grace")
	check(kt.contains("PAUSE_GRACE_MS = 60_000L"), "the grace is unchanged when the service does not run")
	var version: String = FileAccess.get_file_as_string("res://addons/ixmesh/bin/VERSION").strip_edges()
	check(kt.contains("const val PLUGIN_VERSION = \"ixmesh/12\"") and version == "ixmesh/12" and MeshPeer.REQUIRES == "ixmesh/12",
		"ixmesh/12 in the Kotlin, the add-on stamp and MeshPeer (%s)" % version)
	check(not kt.contains("com.ix64.hexy.mnn") and not kt.contains("HexyKeepService"), "the mesh plugin names no class of ixmnn")
	var d := DirAccess.open(MNN_DIR)
	var mnn_names_mesh: bool = false
	for f in d.get_files():
		var text: String = FileAccess.get_file_as_string(MNN_DIR.path_join(f))
		mnn_names_mesh = mnn_names_mesh or text.contains("com.ix64.hexy.mesh") or text.contains("IxMesh")
	check(not mnn_names_mesh, "the ixmnn plugin names no class of ixmesh")
	quit(1 if failed else 0)


func check(ok: bool, name: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + name)
	if not ok:
		failed = true
