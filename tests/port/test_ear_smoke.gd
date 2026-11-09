extends SceneTree
## THE EAR ARRAY, DRIVEN OVER A ROOM NOBODY CLAPPED IN.
##
## `scripts/net/ear_array.gd` opens no microphone, reads no clock and sends no
## datagram, so a whole three-phone array can be written here out of arithmetic
## and be exactly as real as three handsets on a table: three ears at known
## corners, one bang at a known spot, and PCM snippets synthesized by placing the
## chirp clock's own sweep at the sample each ear would really have heard it in.
##
## THE SWEEP IS THE BANG, and that is not a cheat. This file correlates two
## RECORDINGS against each other and never against a template it knows, so the
## waveform's identity is irrelevant to the road under test — what matters is
## that it is broadband, deterministic, and identical on all three ears. The
## chirp clock already generates exactly such a thing, from arithmetic, in both
## languages, checksummed. Reusing it means the bench has no waveform of its own
## to drift.
##
## What is asserted, in order:
##   1. THE FRAMING — 120 ms of PCM16, base64'd, against the roadmap's 32 kB/s,
##   2. ONE PAIR — two ears, correlated, and the range difference they imply,
##   3. THE PLACE — three ears recover a known source, and four do it better,
##   4. THE CLOCK — a known offset injected into the stamps moves the answer by
##      NOTHING once the P18a table knows about it, and moves it by METRES when
##      it does not, which is the whole reason P18a came first,
##   5. THE REFUSALS — no clock, one ear, ears in a row, ears on top of each
##      other, and a delay longer than the baseline: each in its own words,
##      asserted verbatim.
## Prints === ALL PASS === or fails.

const Ear = preload("res://scripts/logic/mesh/ear_array.gd")
const Clock = preload("res://scripts/logic/mesh/chirp_clock_original.gd")

## THE ROOM. Three ears at the corners of a 3 m right angle, and a bang at
## (4, 3) — off the array, at about 5 m, which is the geometry a phone on a
## table, a phone on a shelf and a phone in a hand actually make.
const P0 := Vector2(0.0, 0.0)
const P1 := Vector2(3.0, 0.0)
const P2 := Vector2(0.0, 3.0)
const P3 := Vector2(3.0, 3.0)
const SRC := Vector2(4.0, 3.0)

## WHERE THE BANG SITS INSIDE THE SNIPPET, in samples from its first frame. The
## template `pair_tdoa` cuts is the middle half — samples 1440..4320 of 5760 —
## and every ear's copy of the 2400-sample event must lie wholly inside it or the
## correlation would be matching a truncated thing. The nearest ear is 3.16 m
## away (443 samples of flight) and the furthest 5.00 m (700), so a lead of 1100
## puts the event between 1542 and 1800 and its tail at 4200. Inside, with
## margin, at both ends.
const LEAD := 1100
## A ROOM IS NEVER SILENT. Enough noise that the snippets are not three copies of
## one array, little enough that the peak is still a peak. Deterministic seed:
## a bench that passes on Tuesday and fails on Wednesday has measured the seed.
const NOISE := 0.02
const SEED := 424242

## THE TOLERANCE, AND WHERE IT COMES FROM. One sample at 48 kHz is
## 343 / 48000 = 7.15 MILLIMETRES of range difference — that is the finest thing
## this instrument can resolve, and the correlator returns whole samples. Placing
## the synthetic event rounds to the nearest sample too, so each ear's range
## carries up to half of that, 3.6 mm. Those millimetres are then amplified by
## the array's geometry: a 3 m array reading a source 5 m away has a dilution of
## a few, so a handful of millimetres of range becomes a few CENTIMETRES of
## position. 0.10 m is that, with room — it is fourteen sample-widths, and it is
## small enough that a sign error, a dropped offset or a mirrored root could not
## hide underneath it.
const TOL_M := 0.10
## The far-field bearing tolerance. A 3 m baseline reading a source 141 m away
## carries a curvature error of order B/R = 1.2 degrees; 2.0 covers that and the
## sample quantization and nothing else.
const TOL_DEG := 2.0

var _fails := 0
const MIN_CHECKS := 34
var _checks := 0


func _check(cond: bool, what: String) -> void:
	_checks += 1
	if cond:
		print("PASS ", what)
	else:
		_fails += 1
		printerr("FAIL ", what)


func _initialize() -> void:
	_the_framing()
	_one_pair()
	_the_place()
	_the_clock()
	_the_refusals()

	print("\nchecks: ", _checks, " (floor ", MIN_CHECKS, ")")
	if _checks < MIN_CHECKS:
		_fails += 1
		printerr("FAIL only ", _checks, " checks ran; the floor is ", MIN_CHECKS)
	if _fails == 0:
		print("=== ALL PASS ===")
	else:
		printerr("=== ", _fails, " FAILED ===")
	quit(1 if _fails > 0 else 0)


# ── the synthetic room ───────────────────────────────────────────────────────

## THE EVENT, as one ear at distance `d` metres would have recorded it: the
## sweep, placed at the sample its flight time lands on, in a bed of noise.
func _snippet(d: float, rng: RandomNumberGenerator) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(Ear.SNIPPET_SAMPLES)
	for i in Ear.SNIPPET_SAMPLES:
		out[i] = float(rng.randfn(0.0, NOISE))
	var event := Clock.build_reference()
	var at := LEAD + int(round(d / Clock.SPEED_OF_SOUND * float(Clock.RATE)))
	for i in event.size():
		if at + i < out.size():
			out[at + i] = float(out[at + i] + event[i])
	return out


## ARM AN ARRAY. `offsets` maps a peer ear to how far AHEAD its clock runs, in
## milliseconds — the P18a convention exactly. Each is folded into the estimator
## three times with a tenth of a millisecond of spread, so the table reports the
## offset as its median AND reports a real, non-zero jitter, which is the number
## the uncertainty is built out of.
func _array(ears: Dictionary, offsets: Dictionary) -> Ear:
	var a := Ear.new()
	a.self_ear = "e0"
	for id: String in ears:
		a.add_ear(id, ears[id])
	for id: String in offsets:
		var ms := float(offsets[id])
		for d: float in [-0.1, 0.0, 0.1]:
			a.clock().observe(id, ms + d)
	return a


## FEED THE ARRAY ONE EVENT, with every ear's snippet stamped on ITS OWN clock:
## the recordings all start at the same true instant, but ear k's stamp of that
## instant reads `offset_ms(k)` higher, exactly as two real handsets would.
func _feed(a: Ear, ears: Dictionary, offsets: Dictionary, src: Vector2,
		event: String = "bang") -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = SEED
	var base := 1_700_000_000_000_000_000
	for id: String in ears:
		var d: float = (src - (ears[id] as Vector2)).length()
		var t0 := base + int(round(float(offsets.get(id, 0.0)) * 1_000_000.0))
		a.offer_samples(event, id, t0, _snippet(d, rng))


func _three() -> Dictionary:
	return {"e0": P0, "e1": P1, "e2": P2}


# ── 1. the framing ───────────────────────────────────────────────────────────

func _the_framing() -> void:
	print("\n-- 120 ms of PCM16, base64'd, against a 32 kB/s budget --")
	_check(Ear.SNIPPET_SAMPLES == 5760,
		"120 ms at 48 kHz is 5760 samples")
	_check(Ear.SNIPPET_BYTES == 11520,
		"...and at 2 bytes a sample, 11520 raw bytes")
	_check(Ear.SNIPPET_B64_BYTES == 15360,
		"base64 costs exactly 4/3 of that: 15360 characters, computed with the "
		+ "ceiling and not with 1.33")
	_check(Ear.SNIPPET_B64_BYTES * Ear.EVENTS_PER_S <= Ear.WIRE_BUDGET_BYTES_PER_S,
		"TWO EVENTS A SECOND IS %d B/s, INSIDE THE ROADMAP'S %d"
		% [Ear.SNIPPET_B64_BYTES * Ear.EVENTS_PER_S, Ear.WIRE_BUDGET_BYTES_PER_S])

	# THE SUM ABOVE IS ARITHMETIC; THIS IS THE SCALE. A whole body, keys and
	# stamp and ear id included, weighed as the mesh would carry it.
	var pcm := Clock.to_pcm16(_snippet(5.0, RandomNumberGenerator.new()))
	_check(pcm.size() == Ear.SNIPPET_BYTES, "a real snippet is exactly that many bytes")
	var body := Ear.make_snippet("otto:e7", "e1", 1_700_000_000_000_000_000, pcm)
	var weight := Ear.wire_bytes(body)
	print("   one framed snippet weighs ", weight, " bytes")
	_check(weight <= Ear.EVENT_BUDGET_BYTES,
		"ONE FRAMED SNIPPET IS %d BYTES, inside the %d one event may spend"
		% [weight, Ear.EVENT_BUDGET_BYTES])

	var read := Ear.snippet_of(body)
	_check(not read.is_empty() and String(read["ear"]) == "e1",
		"and it reads back under its own kind")
	_check(Ear.snippet_pcm(read) == pcm,
		"with the samples byte for byte as they went in")
	_check(Ear.snippet_of({"earsnip": {"id": "x"}}).is_empty(),
		"a body missing its fields reads as absence, not as a half snippet")
	_check(Ear.event_of(Ear.make_event("otto:e7", 12345)).size() == 2,
		"and the event kind is the same grammar: make_ / _of / {} for junk")


# ── 2. one pair ──────────────────────────────────────────────────────────────

func _one_pair() -> void:
	print("\n-- two ears, correlated against each other --")
	var ears := _three()
	var a := _array(ears, {"e1": 0.0, "e2": 0.0})
	_feed(a, ears, {}, SRC)

	# e1 stands 3.16 m from the bang and e0 5.00 m, so e0 hears it 1.84 m LATER.
	var pair := a.pair_tdoa("bang", "e0", "e1")
	_check(bool(pair["ok"]), "the pair lands: " + String(pair["why"]))
	var want := (SRC - P0).length() - (SRC - P1).length()
	_check(absf(float(pair["range_m"]) - want) < 0.02,
		"THE RANGE DIFFERENCE IS %.3f m against a true %.3f m - inside two "
		% [float(pair["range_m"]), want] + "sample widths (14 mm)")
	_check(float(pair["dt_s"]) > 0.0,
		"and the sign says the FURTHER ear heard it LATER, which is the only "
		+ "way round sound works")
	_check(float(pair["sharpness"]) > Ear.PAIR_QUALITY_MIN,
		"the peak beats the room by %.1f" % float(pair["sharpness"]))
	_check(float(pair["sigma_s"]) > 0.0 and float(pair["sigma_s"]) < 0.001,
		"and it carries a sigma of %.0f us, built out of the measured clock "
		% (float(pair["sigma_s"]) * 1e6) + "jitter and the peak's own sharpness")

	# THE PAIR REVERSED IS THE PAIR NEGATED. Not a tautology: the two calls cut
	# their template out of DIFFERENT snippets and slide it over different
	# signals, so agreeing to a sample is a real statement about the correlator.
	var back := a.pair_tdoa("bang", "e1", "e0")
	_check(bool(back["ok"]) and absf(float(back["range_m"]) + float(pair["range_m"]))
		< 0.02, "and swapping the two ears negates the answer to inside 20 mm")


# ── 3. the place ─────────────────────────────────────────────────────────────

func _the_place() -> void:
	print("\n-- three ears place a bang nobody made --")
	var ears := _three()
	var a := _array(ears, {"e1": 0.0, "e2": 0.0})
	_feed(a, ears, {}, SRC)
	var got := a.solve("bang")
	_check(bool(got["ok"]), "the solve lands: " + String(got["why"]))
	_check(String(got["what"]) == "position", "and it is a POSITION, on three ears")
	var err: float = (got["pos"] as Vector2).distance_to(SRC)
	print("   three ears: ", got["pos"], "  error %.3f m" % err,
		"  sigma %.3f m" % float(got["sigma_m"]))
	_check(err < TOL_M,
		"THE SOURCE IS RECOVERED TO %.3f m, inside the %.2f m the sample rate "
		% [err, TOL_M] + "allows (343 m/s / 48 kHz = 7.15 mm a sample)")
	_check(float(got["sigma_m"]) > 0.0,
		"and it reports an HONEST +/- %.3f m, derived by nudging each range "
		% float(got["sigma_m"]) + "difference by its own measured sigma and "
		+ "re-solving - not a constant somebody liked")
	_check(err < 3.0 * float(got["sigma_m"]) + 0.02,
		"THE ERROR BAR IS NOT A DECORATION: the true error sits inside three "
		+ "sigma of it")

	# A FOURTH EAR TURNS THE QUADRATIC INTO A LEAST SQUARES, and takes the
	# three-ear mirror ambiguity away with it.
	var four := _three()
	four["e3"] = P3
	var b := _array(four, {"e1": 0.0, "e2": 0.0, "e3": 0.0})
	_feed(b, four, {}, SRC)
	var got4 := b.solve("bang")
	_check(bool(got4["ok"]), "four ears land too: " + String(got4["why"]))
	var err4: float = (got4["pos"] as Vector2).distance_to(SRC)
	print("   four ears:  ", got4["pos"], "  error %.3f m" % err4,
		"  sigma %.3f m" % float(got4["sigma_m"]))
	_check(err4 < TOL_M, "and place it to %.3f m through the least-squares road "
		% err4 + "rather than the quadratic one")

	# TWO EARS ARE A BEARING AND SAY SO — the refusal that is not a refusal. Run
	# as pure geometry from a source 141 m away, where the far-field assumption
	# the two-ear road is built on actually holds.
	var pair := Ear.new()
	pair.add_ear("b0", Vector2(0.0, 0.0))
	pair.add_ear("b1", Vector2(3.0, 0.0))
	var far := Vector2(100.0, 100.0)
	var arrivals := {
		"b0": (far - Vector2(0.0, 0.0)).length() / Clock.SPEED_OF_SOUND,
		"b1": (far - Vector2(3.0, 0.0)).length() / Clock.SPEED_OF_SOUND,
	}
	var bear := pair.solve_arrivals(arrivals, {"b0": 0.0002, "b1": 0.0002})
	_check(bool(bear["ok"]) and String(bear["what"]) == "bearing",
		"TWO EARS GIVE A BEARING AND NOT A POSITION, which is the honest half "
		+ "of the answer rather than a refusal")
	_check(absf(float(bear["bearing"]) - 45.0) < TOL_DEG,
		"the bearing is %.1f degrees against a true 45.0, inside the %.1f the "
		% [float(bear["bearing"]), TOL_DEG] + "far-field approximation costs")
	_check(absf(float(bear["mirror"]) + 45.0) < TOL_DEG,
		"AND THE MIRROR COMES BACK WITH IT: two ears cannot tell +45 from -45, "
		+ "and this file returns both rather than picking one")
	_check(float(bear["sigma_deg"]) > 0.0 and float(bear["sigma_deg"]) < 20.0,
		"with +/- %.1f degrees on it" % float(bear["sigma_deg"]))


# ── 4. the clock ─────────────────────────────────────────────────────────────

func _the_clock() -> void:
	print("\n-- a known clock offset, injected, and the answer that does not move --")
	var ears := _three()
	var clean := _array(ears, {"e1": 0.0, "e2": 0.0})
	_feed(clean, ears, {}, SRC)
	var base := clean.solve("bang")
	_check(bool(base["ok"]), "the level-clock answer stands")

	# THE INJECTION. e1's clock runs 7.5 ms ahead of ours and e2's 3.2 ms behind,
	# and both snippets are stamped on those clocks. The P18a table is told, so
	# `pair_tdoa` subtracts them.
	var offs := {"e1": 7.5, "e2": -3.2}
	var skewed := _array(ears, offs)
	_feed(skewed, ears, offs, SRC)
	var fixed := skewed.solve("bang")
	_check(bool(fixed["ok"]), "and so does the skewed one: " + String(fixed["why"]))
	var moved: float = (fixed["pos"] as Vector2).distance_to(base["pos"] as Vector2)
	print("   corrected answer moved ", "%.4f m" % moved)
	_check(moved < 0.01,
		"THE ANSWER IS UNMOVED - %.4f m - because the offsets came straight out "
		% moved + "of the P18a table and left the geometry alone")

	# AND THE PROOF THAT THE CORRECTION IS DOING WORK. Same stamps, same
	# snippets, but a table that believes the clocks are level. 7.5 ms is 2.57
	# metres of sound, and the answer must be wrong by metres — otherwise the
	# check above was passing for free.
	var blind := _array(ears, {"e1": 0.0, "e2": 0.0})
	_feed(blind, ears, offs, SRC)
	var wrong := blind.solve("bang")
	var drift := 0.0
	if bool(wrong["ok"]):
		drift = (wrong["pos"] as Vector2).distance_to(SRC)
	print("   uncorrected: ", ("refused - " + String(wrong["why"])) if not
		bool(wrong["ok"]) else str(wrong["pos"]) + "  error %.2f m" % drift)
	_check((not bool(wrong["ok"])) or drift > 1.0,
		"WITHOUT THE OFFSETS THE SAME SNIPPETS ARE METRES WRONG (or refuse "
		+ "outright) - 7.5 ms is 2.57 m of sound, and that is why P18a came "
		+ "before P18d")


# ── 5. the refusals ──────────────────────────────────────────────────────────

func _the_refusals() -> void:
	print("\n-- five ways to have no answer, each in its own words --")

	# NO CLOCK. e2 has never been chirped at, so its snippet has a stamp on a
	# clock nobody measured.
	var ears := _three()
	var a := Ear.new()
	a.self_ear = "e0"
	for id: String in ears:
		a.add_ear(id, ears[id])
	a.clock().observe("e1", 0.0)
	_feed(a, ears, {}, SRC)
	var no_clock := a.solve("bang")
	print("   ", no_clock["why"])
	_check(not bool(no_clock["ok"]), "an unchirped ear stops the solve")
	_check(String(no_clock["why"]) == "I have no clock with ear e2, so its "
		+ "snippet has no time I can trust.",
		"AND IT SAYS WHICH EAR AND WHY, verbatim")

	# ONE EAR.
	var lone := Ear.new()
	lone.add_ear("only", Vector2.ZERO)
	var one := lone.solve_arrivals({"only": 0.0}, {"only": 0.0001})
	print("   ", one["why"])
	_check(not bool(one["ok"]) and String(one["why"])
		== "one ear cannot tell direction at all - I need a second ear.",
		"ONE EAR IS REFUSED IN ITS OWN WORDS")

	# EARS IN A ROW. Three of them, perfectly collinear: they can time the bang
	# and still not know which side of the shelf it stood on.
	var row := Ear.new()
	row.add_ear("r0", Vector2(0.0, 0.0))
	row.add_ear("r1", Vector2(1.5, 0.0))
	row.add_ear("r2", Vector2(3.0, 0.0))
	var rowed := row.solve_arrivals({"r0": 0.0, "r1": 0.001, "r2": 0.002},
		{"r0": 0.0001, "r1": 0.0001, "r2": 0.0001})
	print("   ", rowed["why"])
	_check(not bool(rowed["ok"]), "a row of ears cannot hold a position")
	_check(String(rowed["why"]) == "the ears sit within 0.00 m of one straight "
		+ "line, so a position would be a guess mirrored across it - move an "
		+ "ear at least 0.30 m off the line.",
		"AND THE COLLINEAR REFUSAL IS VERBATIM, with the measured thickness and "
		+ "the repair in it")

	# EARS ON TOP OF EACH OTHER. Checked BEFORE the line, because two phones
	# 10 cm apart are one phone whatever shape the third makes with them.
	var heap := Ear.new()
	heap.add_ear("h0", Vector2(0.0, 0.0))
	heap.add_ear("h1", Vector2(0.1, 0.0))
	heap.add_ear("h2", Vector2(0.0, 3.0))
	var heaped := heap.solve_arrivals({"h0": 0.0, "h1": 0.0001, "h2": 0.002},
		{"h0": 0.0001, "h1": 0.0001, "h2": 0.0001})
	print("   ", heaped["why"])
	_check(not bool(heaped["ok"]), "two coincident ears stop the solve")
	_check(String(heaped["why"]) == "ears h0 and h1 are 0.10 m apart, closer "
		+ "than 0.30 m - their two snippets are one snippet.",
		"AND IT NAMES BOTH EARS AND THE DISTANCE, verbatim")

	# A DELAY LONGER THAN THE BASELINE. Not a bad room, an impossible one: no
	# sound in this universe can arrive 5 m apart at two ears 3 m apart.
	var wide := Ear.new()
	wide.add_ear("w0", Vector2(0.0, 0.0))
	wide.add_ear("w1", Vector2(3.0, 0.0))
	var impossible := wide.solve_arrivals(
		{"w0": 5.0 / Clock.SPEED_OF_SOUND, "w1": 0.0},
		{"w0": 0.0001, "w1": 0.0001})
	print("   ", impossible["why"])
	_check(not bool(impossible["ok"]) and String(impossible["why"])
		== "ears w0 and w1 heard that 5.00 m apart but they stand only 3.00 m "
		+ "apart - that is not one sound in this room.",
		"AN IMPOSSIBLE DELAY IS REFUSED AS IMPOSSIBLE, verbatim")

	# AND EVERY REFUSAL IS SPOKEN. The law of this project: never silent.
	# A BOX, NOT A LOCAL: GDScript lambdas capture by VALUE, so a plain `heard`
	# assigned inside the closure would be a copy nobody ever reads back.
	var heard: Array[String] = []
	a.said.connect(func(line: String) -> void: heard.append(line))
	a.solve("bang")
	_check(heard.size() == 1, "AND THE REFUSAL LEAVES THROUGH `said` - it is spoken, "
		+ "never swallowed")
	_check(a.last_line() == String(no_clock["why"]),
		"with the same sentence the caller was handed")
