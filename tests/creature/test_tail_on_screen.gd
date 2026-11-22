extends SceneTree
## (b185) The whole lóng on screen: with its target far past every edge in turn, after many
## frames all 7 parts (the tail included) stay inside the scene.
const Body := preload("res://scripts/creature/lung_body.gd")
var failures: int = 0
var checks: int = 0

func check(ok: bool, label: String) -> void:
	checks += 1
	print("PASS: " if ok else "FAIL: ", label)
	if not ok: failures += 1

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	var b = Body.new()
	root.add_child(b)
	b.set_scene(Vector2(4.12, 8.4))
	var half: Vector2 = b.scene_size * 0.5
	for t in [Vector2(10, 0), Vector2(-10, 0), Vector2(0, 20), Vector2(0, -20), Vector2(10, 20), Vector2(-10, -20)]:
		b.set_target(t)
		var worst: float = 0.0
		for i in range(1200):
			b.steer(1.0 / 60.0)
			b.place_body()
			for p in b.part_pos:
				worst = maxf(worst, maxf(absf(p.x) - half.x, absf(p.y) - half.y))
		check(worst <= 0.0, "target %s: all 7 parts on screen (worst past edge %.3f)" % [str(t), worst])
	b.queue_free()
	print("PASS %d/%d" % [checks - failures, checks])
	quit(1 if failures > 0 else 0)
