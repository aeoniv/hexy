extends SceneTree
const Body = preload("res://scripts/creature/hexy_character_3d.gd")
const View = preload("res://scripts/integration/hexy_view.gd")
const Gates = preload("res://scripts/logic/q6/growth_gates.gd")
var failed: bool = false


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	failed = failed or not ok


func _initialize() -> void:
	var body = Body.new()
	var counts: Array = [1,3,5,7,11]
	for phase in range(5):
		body.set_growth(phase)
		var shown: Array = []
		var present: int = 0
		for part: String in body.cells:
			if body.is_cell_grown(part): shown.append(part)
			if body.cells[part].visible: present += 1
		check(shown.size()==counts[phase], "phase %d lights %d real cells" % [phase,counts[phase]])
		# (vs1) The whole body is present from the first phase; the phase gates the light.
		check(present == 11, "vs1: phase %d draws all 11 cells (%d)" % [phase, present])
		var reached: Array = ["head"]
		for iteration in range(11):
			for pair in Body.LINKS:
				if pair[0] in shown and pair[1] in shown:
					if pair[0] in reached and not pair[1] in reached: reached.append(pair[1])
					if pair[1] in reached and not pair[0] in reached: reached.append(pair[0])
		var joint_count: int = 0
		for part: String in shown:
			if body.joints[part].visible: joint_count += 1
		var link_count: int = 0
		for li in range(body.links.size()):
			if body.link_lit(li): link_count += 1
		check(reached.size()==counts[phase] and joint_count==counts[phase] and link_count==counts[phase]-1, "phase %d connected, including inner joints and links" % phase)
	for row in [[0,9,1.0,9,0],[1,0,0.0,0,1],[1,6,1.0,9,1],[1,7,0.49,9,2],
		[1,7,0.5,0,3],[1,7,0.5,3,3],[1,7,0.5,4,4],[-1,9,1.0,9,0]]:
		var evidence: Dictionary = {"skills":row[0],"tendency_days":row[1],"reply_rate":row[2],"surprise_falling_weeks":row[3]}
		check(Body.growth_from_evidence(evidence)==row[4], "original gates %s -> %d" % [str(row.slice(0,4)),row[4]])
		evidence.mock=true
		check(Body.growth_from_evidence(evidence)==0, "mock evidence cannot grow")
	check(Body.growth_from_evidence({})==0 and Body.growth_from_evidence({"stage":12})==0, "absent evidence and journey stage alone stay EGG")
	check(Gates.evaluate({}).phase == 1 and Gates.evaluate({}).gates["skills"] == "absent", "absent growth evidence stays in the first phase")
	check(Gates.evaluate({"mock": true, "skills": 10, "tendency_days": 9, "reply_rate": 1.0, "surprise_falling_weeks": 9}).phase == 1,
		"a laboratory tick cannot grow the creature")
	check(View.creature_lines({"X":63,"needs":[1,1,1,1,1,1],"fed":[false,true,false,false,false,false]})==[null,true,null,null,null,null], "unfed seeded needs stay absent in integration")
	check(View.creature_lines({})==[null,null,null,null,null,null], "no six-line source means six absent struts")
	body.free()
	quit(1 if failed else 0)
