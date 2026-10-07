extends SceneTree
## (lg1) FlyConductance restored: the retired matrix, read over the line cells.

const FC = preload("res://scripts/logic/brain/fly_conductance.gd")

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
	var rest: Array = [0.5, 0.5, 0.5, 0.5, 0.5, 0.5]
	check(FC.step_coupling(rest, 10.0) == rest, "at the set point the coupling holds still")
	# Arousal high: calm is inhibited (-0.50), seeking depleted (-0.25), reward raised (+0.25).
	var up: Array = FC.step_coupling([0.5, 0.5, 1.0, 0.5, 0.5, 0.5], 10.0)
	check(is_equal_approx(float(up[3]), 0.5 - 0.50 * 0.5 * 0.2), "arousal inhibits calm by W[3][2]")
	check(float(up[1]) < 0.5 and float(up[0]) > 0.5, "arousal depletes seeking, raises reward")
	check(FC.step_coupling(rest, 3600.0) == FC.step_coupling(rest, 60.0), "dt capped at 60 s")
	var gap: Array = FC.step_coupling([0.9, null, 0.5, 0.5, 0.5, 0.5], 10.0)
	check(gap[1] == null, "an absent line stays absent")
	check(is_nan(FC.to_q6_bias([null, 1, 0, 0.5, 0.75, 0.25])[0]), "absent bias is NAN")
	check(FC.to_q6_bias([null, 1, 0, 0.5, 0.75, 0.25])[4] == 0.5, "bias is 2(level - 0.5)")
	var c := _make([0.0, 0.25, 1.0, 0.5, 0.75, 0.0])
	var b0: PackedFloat64Array = c.to_q6_bias(false)
	check(b0[2] == 1.0 and b0[0] == -1.0, "character bias reads the cells through FlyConductance")
	var ahead: Array = c.coupled_levels(10.0)
	check(ahead == FC.step_coupling(c.readout().levels, 10.0), "coupled_levels is one coupling step over the cells")
	check(c.readout().levels[3] == 0.5, "the coupling never writes a cell level (B4)")
	var b1: PackedFloat64Array = c.to_q6_bias(false, 10.0)
	check(b1[3] < b0[3], "one step ahead, high arousal pulls calm toward yin")
	var none := Character.new()
	none.fly_brain = null
	check(none.coupled_levels(1.0) == [null, null, null, null, null, null], "no cells: no coupling")
	print("fly_conductance: %s" % ("OK" if _fail == 0 else "%d FAIL" % _fail))
	quit(1 if _fail > 0 else 0)
