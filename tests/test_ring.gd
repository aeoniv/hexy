extends SceneTree
## THE RING, ONE TICK: senses -> brain -> q6 -> voice -> mesh -> journal,
## through the real techs (scripts/integration/ring.gd). Absent stays absent:
## with no brain pack no line is read, so X (and k, moving, becoming) is null;
## with the real pack the six lines are known and X is an int 0..63; with no
## add-on signal H and d are null; with nothing handed in a facade infers
## nothing; with no model the voice's line is the fixed no-voice line; a tick
## mints no receipt.

const Ring = preload("res://scripts/integration/ring.gd")
const Senses = preload("res://scripts/logic/senses/senses.gd")
const Brain = preload("res://scripts/logic/brain/brain.gd")
const Q6 = preload("res://scripts/logic/q6/q6.gd")
const Voice = preload("res://scripts/logic/voice/voice.gd")
const MeshLogic = preload("res://scripts/logic/mesh/mesh.gd")
const Journal = preload("res://scripts/logic/journal/journal.gd")
const View = preload("res://scripts/integration/hexy_view.gd")
const FlyConnectome = preload("res://scripts/logic/brain/fly_connectome.gd")
const RECEIPTS: String = "user://test_ring_receipts.json"
const RECEIPTS_LIVE: String = "user://test_ring_live_pack_receipts.json"
const REAL_PACK: String = "res://packs/ffbrain-flywire-v2"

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

	# One tick of the real ring, on a device where no brain pack is installed:
	# the six lines are read from the brain's own cells (b4), and a line nothing
	# has read is absent, never filled in; the figure X is absent until all six
	# lines are known (b4x). So the first tick has no X, and nothing that
	# follows from X.
	var none: Array = [null, null, null, null, null, null]
	if FileAccess.file_exists(RECEIPTS):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(RECEIPTS))
	var ring = Ring.new(RECEIPTS)
	var out: Dictionary = ring.tick(now_ms)
	check(out.time_ms == now_ms, "the ring ticks on the clock it is handed")
	var lean: PackedFloat64Array = ring.q6.pacing.habit_bias
	check(lean.size() == 6 and Array(lean).all(func(v: float) -> bool: return is_finite(v) and absf(v) <= 1.0), "(lg1) the beat hands the habits lean to Pacing: six finite numbers in [-1, 1]")
	check(out.X == null and out.figure == null and out.levels == none and out.needs == none and out.open == none,
		"first tick, no brain pack: no line is read, so X is absent (null, not 0) and so are the six levels (%s / %s)" % [str(out.X), str(out.levels)])
	check(out.k == null and out.moving == null and out.becoming == null and out.geodesic == null
		and out.name_X == null and out.number_X == null and out.d == null,
		"what follows from an absent X is absent: k, moving, becoming, geodesic, d, the King Wen name and number")
	check(out.H == null, "no add-on signal: H stays absent")
	# The voice: with no model on the device the line is the fixed no-voice line,
	# whatever X is (Voice.speak; tests/voice/test_no_voice.gd). The lowest line's
	# ask is the tick's own key `ask`, never the voice's `line`.
	check(out.line == Voice.NO_VOICE and out.card == null and not out.voice_available, "no model: the fixed no-voice line, no card")
	check(out.ask is Dictionary and out.ask.line == null and out.ask.text != out.line,
		"X absent, the ask says the six lines are absent (%s) and is not the voice's line" % str(out.ask.get("text")))
	check(not out.mesh_available, "the mesh is not started by a tick")
	check(out.receipt.kind == "tick" and out.receipt.time_ms == now_ms and not out.receipt.minted,
		"a tick is recorded but mints no receipt")
	check(not FileAccess.file_exists(RECEIPTS), "and writes no receipts file")
	ring.close()

	# The same ring with the real pack (the one the app ships, read from res://;
	# nothing invented): its cells give every line a level, so X is known -- an
	# int 0..63, the lines at or above 0.5 -- and the no-voice line is the same.
	FlyConnectome.override_pack_dir = REAL_PACK
	if FileAccess.file_exists(RECEIPTS_LIVE):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(RECEIPTS_LIVE))
	var live = Ring.new(RECEIPTS_LIVE)
	var live_out: Dictionary = {}
	for i in range(3):
		live_out = live.tick(now_ms + i * 1000)
	var levels: Array = live_out.levels
	var want: int = 0
	var six_known: bool = levels.size() == 6
	for i in range(levels.size()):
		six_known = six_known and levels[i] is float and float(levels[i]) >= 0.0 and float(levels[i]) <= 1.0
		if levels[i] != null and float(levels[i]) >= 0.5:
			want |= 1 << i
	check(six_known and live_out.X is int and int(live_out.X) >= 0 and int(live_out.X) <= 63 and int(live_out.X) == want,
		"six lines read from the real pack: X is an int 0..63, the lines at or above 0.5 (X %s, want %d, levels %s)" % [str(live_out.X), want, str(levels)])
	check(live_out.line == Voice.NO_VOICE and live_out.card == null and live_out.H == null and live_out.d == null,
		"and with X known the voice is still the fixed no-voice line, H and d still absent")
	live.close()
	FlyConnectome.override_pack_dir = ""
	if FileAccess.file_exists(RECEIPTS_LIVE):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(RECEIPTS_LIVE))
	quit(1 if failed else 0)

func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true
