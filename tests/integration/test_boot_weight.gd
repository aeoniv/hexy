extends SceneTree
## (cl2, build 533) THE WEIGHT BEFORE THE FIRST FRAME. The A22 took 8.9 s to its first tick (target
## under 8 s); a PC parses a script about 18 times faster than that phone, so no PC test saw the
## cost: the main scene's preload closure dragged in the creature's 3D chain (stage, ball, RD body)
## and the RD build page (about 310 KB of script) that nothing draws before the first frame. Here the
## closure of res://scenes/hexy.tscn by preload() and extends is walked, and
##   - none of the late files (the stage and its 3D chain, the RD build page) is in it;
##   - its size stays under a budget (bytes of script, the phone's parse cost);
##   - the late files are still loadable (the boot and 08's page load them by path).

const LATE: PackedStringArray = [
	"res://scripts/creature/stage.gd", "res://scripts/creature/creature_ball_original.gd",
	"res://ui/faces/face_live.gd",
	"res://ui/faces/face_teach.gd", "res://ui/faces/face_learn.gd",
	"res://ui/faces/face_share.gd", "res://ui/faces/face_reflect.gd",
	"res://scripts/creature/hexy_character_3d.gd", "res://ui/rd_build_sheet.gd",
	"res://ui/rd_build/rd_build_character_3d.gd", "res://ui/rd_build/rd_build_joint_3d.gd",
	# (fx1) loaded on use: a meeting's radar geometry, a pack download, a link's exchanges, a history card, a card prompt
	"res://scripts/integration/radar/fly_calcium_radar_original.gd", "res://scripts/logic/voice/model_fetch.gd",
	"res://scripts/logic/mesh/wallet_exchange.gd", "res://scripts/logic/mesh/skill_exchange.gd",
	"res://scripts/logic/journal/skill_relations.gd", "res://scripts/logic/journal/peer_histories.gd",
	"res://scripts/logic/journal/history_card.gd", "res://scripts/logic/voice/card_prompt.gd",
	# (fx1, g544) the first frame draws the screen only: the ring, the model and what they wire load in the boot stages
	"res://scripts/integration/ring.gd", "res://scripts/integration/screen_model.gd", "res://scripts/integration/hand_ins.gd",
	"res://scripts/logic/brain/fly_connectome.gd", "res://scripts/logic/mesh/mesh_peer.gd", "res://scripts/logic/senses/adapters/ixkeep_adapter.gd",
	"res://scripts/logic/senses/motion_seam.gd", "res://scripts/logic/brain/character.gd", "res://scripts/integration/actions.gd",
	# (gd6) the sense card is made on the first card shown, never on the first frame
	"res://ui/sense_card.gd"]
## The screen now reads the one constants-only Spine (about 11 KB). Allow that
## vocabulary once; keep the existing exclusions for every late implementation.
## This is still a fixed ceiling, not an allowance that grows with Spine.
## (gd6) 380 KB: the gd6 Connect radar, cube view and live seams grew the first frame by about 40 KB of real drawing.
## (b186) the I-Ching game, the lóng and the brain thread joined the first frame: 410 kB.
const BUDGET: int = 410_000
var failed: bool = false


func _initialize() -> void:
	var seen: Dictionary = {}
	# The home screen builds the Connect face on its first frame.
	var todo: Array = ["res://scripts/integration/hexy_view.gd", "res://ui/faces/face_connect.gd"]
	var rx: RegEx = RegEx.create_from_string(r'(?:preload\(|extends )"(res://[^"]+\.gd)"')
	var bytes: int = 0
	while not todo.is_empty():
		var p: String = todo.pop_back()
		if seen.has(p):
			continue
		var f: FileAccess = FileAccess.open(p, FileAccess.READ)
		if f == null:
			continue
		var src: String = f.get_as_text()
		seen[p] = src.length()
		bytes += src.length()
		for m in rx.search_all(src):
			todo.append(m.get_string(1))
	print("closure of the first frame: %d scripts, %d bytes" % [seen.size(), bytes])
	for p in LATE:
		check(not seen.has(p), "not on the first-frame path: %s" % p)
		check(ResourceLoader.exists(p), "still there for the boot and 08: %s" % p)
	# drive.gd holds the pose numbers so it need not load the character: they equal its enum.
	var Drive: GDScript = load("res://scripts/creature/drive.gd")
	var Ch: GDScript = load("res://scripts/creature/hexy_character_3d.gd")
	var st: Dictionary = Ch.get_script_constant_map()["State"]
	check(Drive.STATE_IDLE == st["IDLE"] and Drive.STATE_WALK == st["WALK"] and Drive.STATE_ALERT == st["ALERT"] and Drive.STATE_SLEEP == st["SLEEP"], "drive.gd's pose numbers equal the character's State enum")
	# hexy_view holds two numbers by value so it need not preload the ring's closure: they equal their source.
	var Fly: GDScript = load("res://scripts/logic/brain/fly_connectome.gd")
	var View: GDScript = load("res://scripts/integration/hexy_view.gd")
	var Cha: GDScript = load("res://scripts/logic/brain/character.gd")
	var vc: Dictionary = View.get_script_constant_map()
	var dc: Dictionary = (vc["Driver"] as GDScript).get_script_constant_map()
	check(String(vc["PACK_DIR_NAME"]) == String(Fly.get_script_constant_map()["PACK_DIR_NAME"]), "hexy_view's PACK_DIR_NAME equals the connectome's")
	check(int(dc["SLICE_MS"]) == int(float(Cha.get_script_constant_map()["MAX_STEP_SEC"]) * 1000.0), "the driver's SLICE_MS equals the character's step cap")
	check(bytes <= BUDGET, "the first-frame closure stays within its budget (%d of %d bytes)" % [bytes, BUDGET])
	quit(1 if failed else 0)


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true
