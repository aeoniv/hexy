extends SceneTree
## (b180, owner: "the brain is priority") THE BRAIN'S QUEUE: with defer_brain on, a beat's
## motion rows are queued, not dropped: pumping them a little each frame ends in exactly the
## state the same beat reaches at once (the same steps, dt and order); a small budget keeps
## each pump short.

const CharacterScript = preload("res://scripts/logic/brain/character.gd")
const FlyConnectomeScript = preload("res://scripts/logic/brain/fly_connectome.gd")
const Scratch = preload("res://tests/support/scratch.gd")
var failed: bool = false


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true


func _initialize() -> void:
	var dir: String = Scratch.make("brain_pump")
	FlyConnectomeScript.bundled_install_root = dir.path_join("models")
	var a = CharacterScript.new()
	var b = CharacterScript.new()
	b.defer_brain = true
	var t: int = 10_000
	for beat in range(4):
		var rows: Array = []
		for i in range(15):
			var tm: int = t + 63 * (i + 1)
			var acc := Vector3(0.3 * sin(float(i)), 9.8, 0.2 * cos(float(i)))
			rows.append({"kind": "sense", "organ": "halteres", "door": "imu", "t_ms": tm, "t_ns": tm * 1_000_000,
				"value": {"accel": acc, "gyro_yaw_rate": 0.4 * sin(float(i + beat))}})
		t += 1000
		a.bus_tick(t, -1.0, rows)
		b.bus_tick(t, -1.0, rows.duplicate(true))
	check(a.brain_waiting() == 0 and b.brain_waiting() > 0, "deferred: the beat's work waits in the queue (%d items)" % b.brain_waiting())
	var pumps: int = 0
	while b.brain_waiting() > 0 and pumps < 10000:
		b.pump(0)
		pumps += 1
	check(b.brain_waiting() == 0 and pumps > 4, "pumped one item at a time over %d frames" % pumps)
	check(a.brain_steps() == b.brain_steps(), "every motion row lived: the same brain steps (%d = %d)" % [a.brain_steps(), b.brain_steps()])
	var sa: Dictionary = a.get_fly_state()
	var sb: Dictionary = b.get_fly_state()
	check(str(sa.get("heading_rad")) == str(sb.get("heading_rad")) and str(sa.get("cx_activity")) == str(sb.get("cx_activity")) and str(sa.get("startle")) == str(sb.get("startle")),
		"the same brain state at the end (heading %s, bump and startle equal)" % str(sa.get("heading_rad")))
	quit(1 if failed else 0)
