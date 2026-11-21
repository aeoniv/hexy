extends SceneTree
## (game step 5) A toss becomes a walk: Later Heaven bearing, moving lines x 100 m, steps + heading.
const E := preload("res://scripts/logic/q6/explore.gd")
var failures: int = 0
var checks: int = 0

func check(ok: bool, label: String) -> void:
	checks += 1
	print("PASS: " if ok else "FAIL: ", label)
	if not ok: failures += 1

func _initialize() -> void:
	# upper trigram (bits >> 3): Kun SW, Zhen E, Kan N, Dui W, Gen NE, Li S, Xun SE, Qian NW
	var want: Array[int] = [225, 90, 0, 270, 45, 180, 135, 315]
	var ok: bool = true
	for t in range(8):
		ok = ok and int(E.goal(t << 3, 1).deg) == want[t]
	check(ok, "Later Heaven bearings per upper trigram")
	check(E.goal(0b010000, 0).dir == "north" and int(E.goal(0b010000, 0).metres) == 50, "Kan above, nothing moving: north 50 m")
	check(int(E.goal(0, 3).metres) == 300 and E.moving_count(0b101010) == 3, "three moving lines: 300 m")
	check(E.steps_for(100.0) == 134, "100 m = 134 steps")
	check(is_equal_approx(E.turn(350.0, 10.0), 20.0) and is_equal_approx(E.turn(10.0, 350.0), -20.0) and is_equal_approx(E.turn(0.0, 180.0), 180.0), "the turn wraps round north")
	check(E.on_course(100.0, 135.0) and not E.on_course(80.0, 135.0), "on course within 45 deg")
	check(E.arrived(134, 125, 0.7) and not E.arrived(134, 100, 0.9) and not E.arrived(134, 134, 0.4), "arrival = 90% of the steps, 60% on course")
	check(E.guide_line(90.0, 135.0, 120.0) == "Turn right 45 deg. 120 m to go." and E.guide_line(130.0, 135.0, 80.0) == "Straight on. 80 m to go." and E.guide_line(null, 135.0, 50.0) == "Face 135 deg. 50 m to go.", "guidance lines")
	print("PASS %d/%d" % [checks - failures, checks])
	quit(1 if failures > 0 else 0)
