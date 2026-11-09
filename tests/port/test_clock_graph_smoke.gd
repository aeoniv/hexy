extends SceneTree
## (port batch 1) The ClockGraph sections of D:/GitHub/ix64-hexy/tests/chirp_sync_smoke.gd that
## touch no ChirpSync (8c arithmetic, 8f four in a line), lifted verbatim; the rest of that
## suite drives chirp_sync.gd, which the port does not carry.
const ClockGraphScript = preload("res://scripts/logic/mesh/clock_graph.gd")
const CR_IN_A := 23.0
const CR_IN_B := 30.0
const CR_IN_C := 36.0
const CR_OUT_A := 180.0
const CR_OUT_B := 190.0
const CR_OUT_C := 210.0
const CR_LOOP_A := CR_OUT_A + CR_IN_A   # 203, the Fold's
const CR_LOOP_B := CR_OUT_B + CR_IN_B   # 220
const CR_LOOP_C := CR_OUT_C + CR_IN_C   # 246, the A22's
## The true clock gaps, in ms: B reads 40 ahead of A, C reads 100 ahead of A.
const CR_D_AB := 40.0
const CR_D_AC := 100.0
## What a landed two-way round therefore measures on each leg.
const CR_EDGE_AB := CR_D_AB + (CR_IN_B - CR_IN_A)              # +47.0
const CR_EDGE_BC := (CR_D_AC - CR_D_AB) + (CR_IN_C - CR_IN_B)  # +66.0
## Their boot clocks, far enough apart that a base error could not hide.
const CR_BASE_A := 700_000_000_000
const CR_BASE_C := CR_BASE_A + 100_000_000
## The field's own round jitter, per edge.
const CR_JIT := 0.2


## A bare graph, no protocol attached, for the arithmetic checks.
func _graph_of_edges(rows: Array, at_ns: int) -> RefCounted:
	var g: RefCounted = ClockGraphScript.new()
	for r: Array in rows:
		g.learn(String(r[0]), String(r[1]), float(r[2]), float(r[3]), at_ns)
	return g

var _fails := 0
var _checks := 0

func _check(cond: bool, what: String) -> void:
	_checks += 1
	if cond:
		print("PASS ", what)
	else:
		_fails += 1
		printerr("FAIL ", what)



func _initialize() -> void:
	_road_arithmetic()
	_road_four_in_a_line()
	quit(1 if _fails > 0 else 0)


func _road_arithmetic() -> void:
	print("\n-- R3: offsets compose, jitters add in quadrature --")
	var at := 10_000_000_000
	var g := _graph_of_edges([["aye", "bee", CR_EDGE_AB, CR_JIT],
		["bee", "cee", CR_EDGE_BC, CR_JIT]], at)

	# â”€â”€ AN EDGE IS UNDIRECTED, AND IT IS FILED ONCE â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€
	_check(g.edge_count() == 2, "two edges, filed under two unordered keys")
	_check(ClockGraphScript.pair_key("bee", "aye")
			== ClockGraphScript.pair_key("aye", "bee"),
		"A-B AND B-A ARE ONE KEY - a phone cannot hold two clocks about one pair")
	_check(absf(float(g.edge("bee", "aye")["off_ms"]) + CR_EDGE_AB) < 1e-9,
		"AN EDGE LEARNED AS X->Y SERVES Y->X NEGATED: %+.1f read back as %+.1f"
			% [CR_EDGE_AB, float(g.edge("bee", "aye")["off_ms"])])
	g.learn("cee", "bee", -CR_EDGE_BC, CR_JIT, at)
	_check(g.edge_count() == 2,
		"...and re-learning it from the far end adds no second edge")

	# â”€â”€ THE COMPOSITION, AND THE QUADRATURE â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€
	var road: Dictionary = g.via_offset_ms("aye", "cee", at)
	_check(bool(road["ok"]) and int(road["hops"]) == 2,
		"A ROAD OF TWO HOPS where there was never a chirp: %s"
			% ", ".join(road["path"] as Array))
	_check(absf(float(road["offset_ms"]) - (CR_EDGE_AB + CR_EDGE_BC)) < 1e-9,
		"offset(A->C) = offset(A->B) + offset(B->C) = %.1f + %.1f = %.1f"
			% [CR_EDGE_AB, CR_EDGE_BC, float(road["offset_ms"])])
	_check(absf(float(road["offset_ms"])
			- (CR_D_AC + (CR_IN_C - CR_IN_A))) < 1e-9,
		"...which is exactly what a DIRECT two-way round between A and C would "
		+ "have measured, input lags and all - the terms telescope")
	_check(absf(float(road["jitter_ms"]) - 0.283) < 0.001,
		"JITTERS ADD IN QUADRATURE: sqrt(0.2^2 + 0.2^2) = %.3f, not 0.4"
			% float(road["jitter_ms"]))
	var back: Dictionary = g.via_offset_ms("cee", "aye", at)
	_check(absf(float(back["offset_ms"]) + float(road["offset_ms"])) < 1e-9,
		"...and the road read from the other end is its exact negation")

	# â”€â”€ A DIRECT EDGE ALWAYS BEATS A COMPOSED ONE, EVEN A NOISY DIRECT ONE â”€â”€
	var d := _graph_of_edges([["aye", "bee", 1.0, 0.05], ["bee", "cee", 1.0, 0.05],
		["aye", "cee", 9.0, 3.0]], at)
	var pick: Dictionary = d.via_offset_ms("aye", "cee", at)
	_check(int(pick["hops"]) == 1 and absf(float(pick["offset_ms"]) - 9.0) < 1e-9,
		"THE DIRECT EDGE WINS at jitter 3.0 over a two-hop road at 0.07 - a road "
		+ "this phone measured itself is a different KIND of thing, not a cheaper one")

	# â”€â”€ AND BETWEEN TWO COMPOSED ROADS, THE QUIETER ONE WINS â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€
	var two := _graph_of_edges([["aye", "bee", 10.0, 2.0], ["bee", "dee", 5.0, 2.0],
		["aye", "cee", 4.0, 0.1], ["cee", "dee", 11.0, 0.1]], at)
	var quiet: Dictionary = two.via_offset_ms("aye", "dee", at)
	_check(bool(quiet["ok"]) and String((quiet["path"] as Array)[1]) == "cee",
		"DIJKSTRA OVER JITTER-SQUARED picks the quiet road through cee, not bee")
	_check(absf(float(quiet["offset_ms"]) - 15.0) < 1e-9,
		("...and 4 + 11 = %.1f, which is also what 10 + 5 would have said - the two "
		+ "roads agree on the physics and differ only in how well they know it")
			% float(quiet["offset_ms"]))


# â”€â”€ 8d. three phones, and two grilles that move together â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€
## THE WHOLE POINT OF R3, ASSERTED WHERE IT CAN BE HEARD. C never chirped with A.
## It follows A's cue through B, and the check is not about either schedule â€” it
## is about WHEN SOUND LEAVES EACH HANDSET, in true time, on a rig where neither
## phone's clock is the reference.
func _road_four_in_a_line() -> void:
	print("\n-- R3: four phones in a line --")
	var at := 10_000_000_000
	var line := _graph_of_edges([["aye", "bee", 47.0, CR_JIT],
		["bee", "cee", 66.0, CR_JIT], ["cee", "dee", 12.0, CR_JIT]], at)
	var road: Dictionary = line.via_offset_ms("dee", "aye", at)
	var predicted := sqrt(3.0) * CR_JIT
	_check(predicted <= ClockGraphScript.JITTER_BUDGET_MS,
		("THE BUDGET MATH DECIDES, AND IT SAYS YES: three field-grade edges compose "
		+ "to sqrt(3)x%.1f = %.3f ms, inside the %.1f ms a room hears as one sound")
			% [CR_JIT, predicted, ClockGraphScript.JITTER_BUDGET_MS])
	_check(bool(road["ok"]) and int(road["hops"]) == 3,
		"...so the far end of the line composes: %s" % ", ".join(road["path"] as Array))
	_check(absf(float(road["jitter_ms"]) - predicted) < 1e-9,
		"...at exactly the predicted %.3f ms" % float(road["jitter_ms"]))
	_check(absf(float(road["offset_ms"]) + (47.0 + 66.0 + 12.0)) < 1e-9,
		"...and offset(D->A) is the whole chain negated: %+.1f ms"
			% float(road["offset_ms"]))
	# AND THE SAME LINE, ONE NOISY EDGE IN THE MIDDLE, IS REFUSED - so the verdict
	# above is the budget's and not the hop count's.
	var bad := _graph_of_edges([["aye", "bee", 47.0, CR_JIT],
		["bee", "cee", 66.0, 6.0], ["cee", "dee", 12.0, CR_JIT]], at)
	var bad_road: Dictionary = bad.via_offset_ms("dee", "aye", at)
	_check(not bool(bad_road["ok"]) and float(bad_road["jitter_ms"]) > 6.0,
		("ONE NOISY EDGE REFUSES THE WHOLE LINE at %.2f ms - the verdict is the "
		+ "budget's, never the hop count's") % float(bad_road["jitter_ms"]))
	# THE HOP COUNT IS NOT A LIMIT AT ALL, and that is worth stating: at the
	# field's own jitter the budget allows 625 hops, so a healthy mesh is never
	# blocked and a mesh built out of guesses always is.
	_check(int(round(pow(ClockGraphScript.JITTER_BUDGET_MS / CR_JIT, 2))) == 625,
		"at the field's 0.2 ms per edge the budget allows 625 hops - it never "
		+ "blocks a healthy mesh and always blocks a chain of guesses")


# â”€â”€ 8g. the argument lives at the definition â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€
