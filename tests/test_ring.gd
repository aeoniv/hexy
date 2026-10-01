extends SceneTree
## THE RING, ONE TICK: senses -> brain -> q6 -> voice -> mesh -> journal,
## through the real techs (scripts/integration/ring.gd). Absent stays absent:
## with no add-on signal H and d are null; with nothing handed in a facade
## infers nothing; a tick mints no receipt.

const Ring = preload("res://scripts/integration/ring.gd")
const Senses = preload("res://scripts/logic/senses/senses.gd")
const Brain = preload("res://scripts/logic/brain/brain.gd")
const Q6 = preload("res://scripts/logic/q6/q6.gd")
const Voice = preload("res://scripts/logic/voice/voice.gd")
const MeshLogic = preload("res://scripts/logic/mesh/mesh.gd")
const Journal = preload("res://scripts/logic/journal/journal.gd")
const View = preload("res://scripts/integration/hexy_view.gd")
const RECEIPTS: String = "user://test_ring_receipts.json"

var failed: bool = false

func _initialize() -> void:
	var now_ms: int = Time.get_ticks_msec()

	# The facades with nothing handed in infer nothing.
	var bare_senses = Senses.new()
	var sample: Dictionary = bare_senses.sample(now_ms)
	bare_senses.free()
	check(sample.clock.time_ms == now_ms and sample.clock.source == "system_clock", "one tick has a clock sense")
	check(sample.signals.size() == 6 and sample.signals.all(func(v): return v == null), "missing add-ons stay absent")
	var state: Dictionary = Brain.new().step(sample)
	check(state.time_ms == now_ms and state.X == null, "a brain with no Character invents no needs")
	check(state.k == null and state.moving == null, "and no moving line: k and moving are absent, not 0")
	var q6 = Q6.new()
	var no_x: Dictionary = q6.judge(null, state.X, state.k, state.moving)
	check(no_x.k == null and no_x.moving == null and no_x.becoming == null and no_x.geodesic == null,
		"no X: k, moving, becoming and geodesic are absent")
	var page: String = View.render({"X": null, "H": null, "d": null, "k": null, "needs": [null, null, null, null, null, null],
		"human_lines": [null, null, null, null, null, null], "line": Voice.NO_VOICE})
	check(page.contains("X: absent") and page.contains("k: absent") and not page.contains("none"),
		"page 01 draws an absent X's moving line as absent, never as none")
	check(q6.vertex(0) == {"lines": 0, "dimension": 6} and q6.vertex(64).is_empty(), "Q6 has bounded vertices")
	check(q6.judge(sample.human, state.X).d == null, "distance is absent without H and X")
	var spoken: Dictionary = Voice.new().speak({})
	check(not spoken.available and spoken.card == null and spoken.line == Voice.NO_VOICE, "no runtime: fixed no-voice line")
	var sharing: Dictionary = MeshLogic.new().share({})
	check(not sharing.available and not sharing.sent and sharing.peers == null, "mesh reports absent")

	# One tick of the real ring.
	if FileAccess.file_exists(RECEIPTS):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(RECEIPTS))
	var ring = Ring.new(RECEIPTS)
	var out: Dictionary = ring.tick(now_ms)
	check(out.time_ms == now_ms, "the ring ticks on the clock it is handed")
	check(out.X is int and int(out.X) >= 0 and int(out.X) <= 63, "X comes from the real needs (%s)" % str(out.X))
	check(out.H == null and out.d == null, "no add-on signal: H and d stay absent")
	check(out.line == Voice.NO_VOICE and out.card == null, "no model: the fixed no-voice line, no card")
	check(not out.mesh_available, "the mesh is not started by a tick")
	check(out.receipt.kind == "tick" and out.receipt.time_ms == now_ms and not out.receipt.minted,
		"a tick is recorded but mints no receipt")
	check(not FileAccess.file_exists(RECEIPTS), "and writes no receipts file")
	ring.close()
	quit(1 if failed else 0)

func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true
