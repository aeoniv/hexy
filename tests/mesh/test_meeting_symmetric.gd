extends SceneTree
## (cl2, build 533) The meeting is symmetric. The Fold heard the A22 later than the A22 heard the
## Fold, so only the A22 logged "hexy meeting" inside the capture. The PC tests never listened
## from two clocks: each side counted its own link_after_ms from its own first sight. Here B needs
## far longer than A, and the moment A has met B, B must have met A (its figure carries who it met).

const Air := preload("res://tests/mesh/support/air.gd")
const Keys := preload("res://tests/mesh/support/keys.gd")
const MeshScript := preload("res://scripts/logic/mesh/mesh.gd")

var failed: bool = false


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true


func _initialize() -> void:
	var clock: Clock = Clock.fake(1_000_000)
	Clock.use(clock)
	var air := Air.new()
	air.auto = false
	var m: Array = []
	for i in range(2):
		var f = MeshScript.new()
		f.link = air.link()
		f.key = Keys.key(i + 7)
		f.link_after_ms = 3000 if i == 0 else 600_000
		check(bool(f.start("hexy-%d" % i, "").ok), "phone %d starts" % i)
		m.append(f)
	var t: int = 50_000
	var made: Array = [[], []]
	var when: Array = [-1, -1]
	for step in range(30):
		for i in range(2):
			var got: Array = m[i].pump(t, [5, 6][i])
			made[i].append_array(got)
			if not got.is_empty() and when[i] < 0:
				when[i] = step
		air.flush()
		clock.advance_ms(1000)
		t += 1000
	check(when[0] >= 0 and when[0] <= 6, "A meets B after its own 3 s (step %d)" % when[0])
	check(when[1] >= 0, "B, whose own wait is ten minutes, meets A too (step %d)" % when[1])
	check(when[1] >= 0 and when[1] - when[0] <= 8, "and within a few beats of A (gap %d)" % (when[1] - when[0]))
	check(made[0].size() == 1 and made[1].size() == 1, "each meeting is made once (%d, %d)" % [made[0].size(), made[1].size()])
	check(m[1].is_linked(m[0].my_id()) and m[0].is_linked(m[1].my_id()), "both ends are linked")
	var third = MeshScript.new()
	third.link = air.link()
	third.key = Keys.key(11)
	third.link_after_ms = 600_000
	third.start("hexy-c", "")
	for step in range(20):
		for f in m + [third]:
			f.pump(t, 9)
		air.flush()
		clock.advance_ms(1000)
		t += 1000
	check(not third.is_linked(m[1].my_id()) and not m[1].is_linked(third.my_id()), "a meeting is a pair: B and the newcomer, each with a long wait, do not meet by A's word")
	for f in m + [third]:
		f.stop()
	quit(1 if failed else 0)
