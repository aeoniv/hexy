extends SceneTree
## b205 A1: the game path loads, 12 phases, 64 steps in the Rave-wheel order Reflect uses,
## and the organ clock maps hours to phases.

const Journey := preload("res://scripts/logic/q6/journey.gd")
const RaveWheel := preload("res://scripts/logic/q6/rave_wheel.gd")
const JourneyData := preload("res://scripts/integration/journey_data.gd")

var fails: int = 0

func check(ok: bool, what: String) -> void:
	if ok:
		print("PASS ", what)
	else:
		fails += 1
		print("FAIL ", what)

func _init() -> void:
	check(Journey.phases().is_empty() and not Journey.load_text("{}"), "empty before load, junk refused")
	check(JourneyData.read_once(), "the data file loads")
	check(Journey.phases().size() == 12, "12 phases")
	var st: Array = Journey.steps()
	check(st.size() == 64, "64 steps")
	var same: bool = st.size() == 64
	for i in range(mini(64, st.size())):
		if int(st[i]["hex"]) != RaveWheel.gate_at(i):
			same = false
	check(same, "step order == Rave wheel")
	check(int(Journey.step_by_hex(41).get("index", -1)) == 0, "41 is step 0")
	check(int(Journey.step_by_hex(52).get("phase", 0)) >= 1, "52 has a phase")
	check(Journey.step_by_hex(99).is_empty(), "no step 99")
	check(Journey.phase_of_hour(3) == 1 and Journey.phase_of_hour(4) == 1, "3-5 am Lung = 1")
	check(Journey.phase_of_hour(5) == 2, "5 am = 2")
	check(Journey.phase_of_hour(1) == 12 and Journey.phase_of_hour(2) == 12, "1-3 am = 12")
	check(Journey.phase_of_hour(0) == 11 and Journey.phase_of_hour(23) == 11, "23-1 = 11")
	print("hexy proof: journey phases=%d steps=%d" % [Journey.phases().size(), st.size()])
	quit(1 if fails > 0 else 0)
