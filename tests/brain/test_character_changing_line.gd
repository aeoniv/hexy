extends SceneTree

var _fail := 0

func check(ok: bool, label: String) -> void:
	print(("PASS " if ok else "FAIL ") + label)
	if not ok:
		_fail += 1

func _make(vals: Array) -> Character:
	var c := Character.new()
	c.fly_brain = null
	var rates: PackedFloat32Array = PackedFloat32Array()
	var roles: Dictionary = {}
	for i in range(6):
		rates.append(float(vals[i]) * 8.0)
		roles["readout_line_" + Character.NEED_NAMES[i]] = PackedInt32Array([i])
	c._absent.observe(rates, roles, 0.0)
	return c

func _initialize() -> void:
	# Tie: line 2 (0.4375) and line 4 (0.5625) both 0.0625 from 0.5 -> calm wins by identity.
	var c := _make([0.0, 0.4375, 1.0, 0.5625, 1.0, 0.0])
	check(c.changing_line(1000) == 4, "equidistant tie -> stable identity calm")
	var before: Array = c.readout().levels.duplicate()
	c.tick(1000)
	c.tick(86_401_000)
	check(c.readout().levels == before, "a full simulated day without stepped cells has no timer or table drift")
	# Inside band.
	var b: float = Character.CHANGING_BAND
	c = _make([0.0, 0.0, 0.5 + b - 0.01, 1.0, 1.0, 0.0])
	check(c.changing_line(1000) == 3, "just inside band -> changing")
	# Outside band.
	c = _make([0.0, 0.0, 0.5 + b + 0.01, 1.0, 1.0, 0.0])
	check(c.changing_line(1000) == 0, "just outside band -> none")
	print("changing_line: %s" % ("OK" if _fail == 0 else "%d FAIL" % _fail))
	quit(1 if _fail > 0 else 0)
