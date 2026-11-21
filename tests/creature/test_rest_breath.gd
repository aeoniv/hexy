extends SceneTree
## OWN TEST (bg1): THE BREATH AT REST (scripts/creature/creature.gd swell).
##   rest     a constant drive settles liveliness to 0; the body still breathes
##   size     at 01's hatchling (head, chest and pelvis cells, the vector equilibrium
##            brain inside the head) on the A22 (720 x 1600 px, 6.4 in), the
##            head's top moves at least 0.2 mm (the original dragon, bb95139) on screen over a breath, measured
##            through the stage's own camera
##   none     no dwell (no stillness evidence): no swell, as before

const Stage = preload("res://scripts/creature/stage.gd")
const Geo = preload("res://ui/frame_geometry.gd")

## The A22: 720 px across, 1600 down, 6.4 in diagonal.
const A22_W: float = 720.0
const A22_PX_PER_MM: float = 1754.5 / (6.4 * 25.4)
## The design phone's width (CSS px) and 01's creature disc radius there.
const DESIGN_W: float = 412.0
const CREATURE_R: float = 108.0

var failed: bool = false


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	failed = failed or not ok


func _initialize() -> void:
	call_deferred("run")


func _top(stage) -> Vector2:
	var body: Node3D = stage.creature.body
	var b: AABB = body.visible_bounds()
	var p: Vector3 = body.global_transform * Vector3(b.get_center().x, b.end.y, b.get_center().z)
	return stage.camera.unproject_position(p)


func run() -> void:
	# (6bdac10) home shows the lóng now; this file measures the RD humanoid's breath, which
	# stays built for lung_home false, so it asks for that home.
	Stage.lung_home = false
	var stage = Stage.new()
	root.add_child(stage)
	var u: float = A22_W / DESIGN_W
	var r: float = CREATURE_R * u
	var side: float = r * sqrt(2.0)
	stage.set_growth(1)
	stage.show_in(Vector2(2.0 * r, 2.0 * r), Rect2(Vector2(r - side / 2.0, r - side / 2.0), Vector2(side, side)), true)
	await process_frame
	var shown: int = 0
	for part in stage.creature.body.cells:
		if stage.creature.body.is_cell_grown(part):  # (vs1) lit; all 11 are drawn
			shown += 1
	check(shown == 3 and stage.creature.body.brain.tips.size() == 12,
		"01 at phase 1 (hatchling): three rhombic cells lit, the 12-tip vector equilibrium brain inside the head (%d cells)" % shown)
	# (hm1) Home shows the RD humanoid: its head breathes at rest (IDLE).
	var head: Node3D = stage.rd.node_head
	var rest: Vector2 = stage.camera.unproject_position(head.global_position)
	var most: float = 0.0
	for i in range(60 * 12):
		stage.rd._process(1.0 / 60.0)
		most = maxf(most, stage.camera.unproject_position(head.global_position).distance_to(rest))
	var mm: float = most / A22_PX_PER_MM
	# (bb95139) the owner's original dragon, verbatim: its idle breath is about 0.3 mm on the
	# A22, not the 1 mm of the retired humanoid; the head must still move at rest.
	check(stage.rd.current_state == 0 and mm >= 0.2,
		"hm1: at rest (IDLE) the dragon's head moves %.2f mm on the A22 over 12 s (>= 0.2 mm)" % mm)
	stage.creature.breath = null
	stage.creature._process(1.0 / 60.0)
	check(stage.creature.scale == Vector3.ONE, "no dwell: no swell")
	stage.queue_free()
	quit(1 if failed else 0)
