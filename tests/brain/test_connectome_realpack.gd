extends SceneTree

## N7 -- THE REAL PACK, MEASURED (calibration probe).
##
## tests/test_connectome_ring.gd and tests/test_connectome_escape.gd hold the
## TOY pack to two numbers. This file asks the same questions of the FlyWire
## pack and PRINTS the answers instead of demanding them: the real pack is not
## calibrated yet, and a probe that fails is a probe nobody runs.
##
## What is asserted is only what must hold for the tier to be a tier at all:
## the pack loads, it steps, the read-outs are finite, activity is eight
## numbers. Everything else -- coherence, drift, turn gain, startle, saturation
## -- is REPORTED, one line each, for the calibration table.
##
## PORT (fix-pack, B1): the frozen file read D:/ix64-models/hexy/ffbrain-flywire-v1
## and printed PASS-SKIP without it. The rebuilt pack is in the repository now
## (packs/ffbrain-flywire-v2, rows 0..2077 v1 byte for byte), so the default is
## the pack inside the app and an absent pack is a FAIL, never a PASS.

const FlyConnectomeScript := preload("res://scripts/logic/brain/fly_connectome.gd")

## Override with:  PACK_DIR=... godot -s tests/test_connectome_realpack.gd
## or the --pack=<dir> command-line argument, which is how the calibration
## variants below are pointed at ffbrain-flywire-v1-cal<k>. Default: the pack
## inside the app.
const DEFAULT_PACK := "res://packs/ffbrain-flywire-v2"

const DT := 0.016
const SETTLE_SEC := 10.0
const TURN_SEC := 4.0
const YAW := 0.5
const YAW_LO := 0.25
const RAMP_SEC := 0.3
const RAMP_PEAK := 0.4
const PERF_FRAMES := 200

var passes: int = 0
var failures: int = 0
var fired: Array = []


func check(ok: bool, label: String) -> void:
	if ok:
		passes += 1
		print("PASS: ", label)
	else:
		failures += 1
		print("FAIL: ", label)


func report(label: String) -> void:
	print("REPORT: ", label)


func _pack_dir() -> String:
	for a in OS.get_cmdline_user_args():
		if String(a).begins_with("--pack="):
			return String(a).substr(7)
	for a in OS.get_cmdline_args():
		if String(a).begins_with("--pack="):
			return String(a).substr(7)
	var env: String = OS.get_environment("PACK_DIR")
	return env if env != "" else DEFAULT_PACK


func _initialize() -> void:
	print("\n--- TEST CONNECTOME REALPACK (calibration probe) ---")
	var pack: String = _pack_dir()
	print("pack: ", pack)
	if not FileAccess.file_exists(pack.path_join("weights.csr")):
		check(false, "the real pack is at %s" % pack)
		_finish()
		return

	FlyConnectomeScript.override_pack_dir = pack
	check(FlyConnectomeScript.why_unavailable() == "",
		"the real pack resolves (%s)" % FlyConnectomeScript.resolve_pack_dir())

	var fc: RefCounted = FlyConnectomeScript.new()
	check(fc.available(), "the connectome loads (%s)" % fc.why)
	if not fc.available():
		_finish()
		return

	# -- 1. shape and cost ---------------------------------------------------
	var nnz: int = int(fc.net.nnz) if fc.net != null else -1
	report("n=%d nnz=%d  roles tagged=%d" % [fc.n, nnz, fc.roles.size()])
	for key in ["readout_epg_w0", "readout_gf", "readout_slnv", "readout_llnv",
			"readout_kc", "readout_pam", "readout_ppl1",
			"readout_mbon_approach", "readout_mbon_avoid"]:
		var sz: int = (fc.roles.get(key, PackedInt32Array()) as PackedInt32Array).size()
		if sz == 0:
			report("role %s is EMPTY -> that read-out falls back to the sketch" % key)
	var ring_sizes: Array = []
	for w in range(8):
		ring_sizes.append((fc.roles.get("readout_epg_w%d" % w, PackedInt32Array())
			as PackedInt32Array).size())
	report("EPG wedge sizes: %s" % str(ring_sizes))
	# the per-wedge P-EN tags (build_pack.py wedge_assign): a later adapter shifts
	# the bump by azimuth through these instead of by hemisphere.
	var pen_l: Array = []
	var pen_r: Array = []
	for w in range(8):
		pen_l.append((fc.roles.get("sensory_pen_l_w%d" % w, PackedInt32Array())
			as PackedInt32Array).size())
		pen_r.append((fc.roles.get("sensory_pen_r_w%d" % w, PackedInt32Array())
			as PackedInt32Array).size())
	report("P-EN per-wedge sizes: L %s  R %s" % [str(pen_l), str(pen_r)])

	var us: Array = []
	for i in range(PERF_FRAMES):
		var t0: int = Time.get_ticks_usec()
		fc.feed({}, DT)
		us.append(Time.get_ticks_usec() - t0)
	us.sort()
	var p50: int = int(us[int(PERF_FRAMES * 0.50)])
	var p95: int = int(us[int(PERF_FRAMES * 0.95)])
	report("feed() wall time over %d frames: p50 %d us, p95 %d us (min %d, max %d)"
		% [PERF_FRAMES, p50, p95, int(us[0]), int(us[PERF_FRAMES - 1])])
	check(p95 > 0, "feed() steps and the clock moves")

	# -- 2. the ring ---------------------------------------------------------
	var fcr: RefCounted = FlyConnectomeScript.new()
	var frames: int = int(SETTLE_SEC / DT)
	for i in range(frames):
		fcr.feed({}, DT)
	var settled: float = float(fcr.state()["heading_rad"])
	var coh: float = float(fcr.state()["coherence"])
	report("ring settle: after %.0f s of zero input coherence=%.4f heading=%.4f rad"
		% [SETTLE_SEC, coh, settled])

	var drift: float = 0.0
	for i in range(frames):
		fcr.feed({}, DT)
		drift = maxf(drift, absf(_wrap(float(fcr.state()["heading_rad"]) - settled)))
	var coh2: float = float(fcr.state()["coherence"])
	report("ring hold: drift over %.0f more s = %.4f rad, coherence %.4f (toy wants >0.6, <0.35)"
		% [SETTLE_SEC, drift, coh2])
	check(is_finite(coh2) and is_finite(drift), "the ring read-outs are finite")


	# the raw wedge means AT REST, before any yaw: this is the bump the pack
	# holds on its own, and it is what the calibration knobs move.
	var rest_raw: Array = []
	var rest_shown: Array = []
	for w in range(8):
		var mw: float = fcr._mean_of(fcr._role("readout_epg_w%d" % w))
		rest_raw.append(mw)
		rest_shown.append("%.2f" % mw)
	report("raw EPG wedge means AT REST = [%s]  (V_CLAMP is 8.0)"
		% ", ".join(PackedStringArray(rest_shown)))

	# -- turn gain: two rates, same duration. A bump that INTEGRATES a rate
	# gives d_heading proportional to the rate (0.25 : 0.5 should read ~1:2);
	# a bump that SNAPS to a lattice site reads the same number for both.
	var turned_lo: float = 0.0
	var prev_lo: float = float(fcr.state()["heading_rad"])
	for i in range(int(TURN_SEC / DT)):
		fcr.feed({"gyro_yaw_rate": YAW_LO}, DT)
		var now_lo: float = float(fcr.state()["heading_rad"])
		turned_lo += _wrap(now_lo - prev_lo)
		prev_lo = now_lo
	report("ring turn LOW: +%.2f rad/s x %.0f s -> d_heading %.4f rad (want %.2f)"
		% [YAW_LO, TURN_SEC, turned_lo, YAW_LO * TURN_SEC])
	# unwind, so the high-rate leg starts from the same place
	for i in range(int(TURN_SEC / DT)):
		fcr.feed({"gyro_yaw_rate": -YAW_LO}, DT)
	for i in range(int(2.0 / DT)):
		fcr.feed({}, DT)

	var turned: float = 0.0
	var prev: float = float(fcr.state()["heading_rad"])
	for i in range(int(TURN_SEC / DT)):
		fcr.feed({"gyro_yaw_rate": YAW}, DT)
		var now: float = float(fcr.state()["heading_rad"])
		turned += _wrap(now - prev)
		prev = now
	report("ring turn: +%.1f rad/s x %.0f s -> d_heading %.4f rad (want %.1f +- 0.3), coherence %.4f"
		% [YAW, TURN_SEC, turned, YAW * TURN_SEC, float(fcr.state()["coherence"])])

	var back: float = 0.0
	prev = float(fcr.state()["heading_rad"])
	for i in range(int(TURN_SEC / DT)):
		fcr.feed({"gyro_yaw_rate": -YAW}, DT)
		var now2: float = float(fcr.state()["heading_rad"])
		back += _wrap(now2 - prev)
		prev = now2
	report("ring turn back: -%.1f rad/s x %.0f s -> d_heading %.4f rad" % [YAW, TURN_SEC, back])

	# -- 4. activity: saturated, dead, or alive ------------------------------
	var act: PackedFloat32Array = fcr.activity()
	check(act.size() == 8, "activity is eight numbers")
	var lo: float = 1e30
	var hi: float = -1e30
	var zeros: int = 0
	var ones: int = 0
	var shown: Array = []
	for w in range(8):
		lo = minf(lo, act[w])
		hi = maxf(hi, act[w])
		if act[w] <= 1e-6:
			zeros += 1
		if absf(act[w] - 1.0) < 1e-4:
			ones += 1
		shown.append("%.4f" % act[w])
	report("activity[8] = [%s]" % ", ".join(PackedStringArray(shown)))
	report("activity range %.4f .. %.4f  (at-zero %d/8, at-peak %d/8)" % [lo, hi, zeros, ones])
	var verdict: String = "alive"
	if zeros == 8:
		verdict = "DEAD (every wedge silent)"
	elif ones == 8:
		verdict = "SATURATED (every wedge at the clamp -- no bump, no heading)"
	elif hi - lo < 0.05:
		verdict = "FLAT (range %.4f -- a bump this shallow is noise)" % (hi - lo)
	report("ring verdict: %s" % verdict)

	# the raw wedge means, before normalisation, say which of the two it is
	var raw: Array = []
	for w in range(8):
		raw.append("%.4f" % fcr._mean_of(fcr._role("readout_epg_w%d" % w)))
	report("raw EPG wedge means = [%s]  (V_CLAMP is 8.0)" % ", ".join(PackedStringArray(raw)))

	# -- 3. the escape -------------------------------------------------------
	var fce: RefCounted = FlyConnectomeScript.new()
	fired = []
	fce.startled.connect(func(i: float, why: String): fired.append([i, why]))
	for i in range(125):
		fce.feed({"looming": 0.0}, DT)
	var flat_fires: int = fired.size()
	report("escape flat: 2 s of zero looming fired %d times, startle read-out %.4f"
		% [flat_fires, float(fce.state()["startle"])])
	report("escape flat: raw GF mean rate %.4f (GF_THRESH %.1f)"
		% [fce._mean_of(fce._role("readout_gf")), FlyConnectomeScript.GF_THRESH])

	var fce2: RefCounted = FlyConnectomeScript.new()
	fired = []
	fce2.startled.connect(func(i: float, why: String): fired.append([i, why]))
	var rf: int = int(RAMP_SEC / DT)
	var fire_frame: int = -1
	for i in range(rf):
		var loom: float = RAMP_PEAK * (float(i + 1) / float(rf))
		var before: int = fired.size()
		fce2.feed({"looming": loom}, DT)
		if fire_frame < 0 and fired.size() > before:
			fire_frame = i
	report("escape ramp: 0 -> %.1f over %d ms fired %d times (first at frame %d of %d), GF mean %.4f"
		% [RAMP_PEAK, int(RAMP_SEC * 1000.0), fired.size(), fire_frame, rf,
			fce2._mean_of(fce2._role("readout_gf"))])
	var startle_verdict: String = "startles"
	if fired.is_empty():
		startle_verdict = "NEVER startles (GF never crosses %.1f)" % FlyConnectomeScript.GF_THRESH
	elif flat_fires > 0:
		startle_verdict = "startles, BUT a flat frame startles too -- the line is below rest"
	report("escape verdict: %s" % startle_verdict)

	# -- 5. the clock --------------------------------------------------------
	var fcc: RefCounted = FlyConnectomeScript.new()
	for i in range(125):
		fcc.feed({"senses": _lit_senses(), "solar_hour": 12.0}, DT)
	var slnv: float = fcc._mean_of(fcc._role("readout_slnv"))
	var llnv: float = fcc._mean_of(fcc._role("readout_llnv"))
	report("clock: s-LNv mean %.6f, l-LNv mean %.6f, pdf %.4f (PDF_SCALE %.1f)"
		% [slnv, llnv, float(fcc.state()["pdf"]), FlyConnectomeScript.PDF_SCALE])
	check(is_finite(slnv) and is_finite(llnv), "the clock read-outs are finite")
	if slnv <= 0.0 and llnv <= 0.0:
		report("clock verdict: SILENT -- pdf falls back to the sketch clock")
	else:
		report("clock verdict: non-zero")

	# -- a one-line summary row for the calibration table --------------------
	var rest_cols: Array = []
	for w in range(8):
		rest_cols.append("%.2f" % float(rest_raw[w]))
	print("
TABLE	%s	coh=%.4f	drift=%.4f	dturn25=%.4f	dturn50=%.4f	ratio=%.2f	startle=%s	act=%.3f..%.3f	p95us=%d	wedges=[%s]"
		% [pack.get_file(), coh2, drift, turned_lo, turned,
			(turned / turned_lo if absf(turned_lo) > 1e-6 else 0.0),
			("yes" if not fired.is_empty() else "no"), lo, hi, p95,
			", ".join(PackedStringArray(rest_cols))])

	FlyConnectomeScript.override_pack_dir = ""
	_finish()


func _lit_senses() -> Array:
	var s: Array = []
	for i in range(FlyConnectomeScript.SENSE_COUNT):
		s.append(0.0)
	s[FlyConnectomeScript.SLOT_OCELLI] = 0.8
	s[FlyConnectomeScript.SLOT_PHEROMONE] = 0.4
	return s


static func _wrap(a: float) -> float:
	return fposmod(a + PI, TAU) - PI


func _finish() -> void:
	print("\nPassed: %d, Failed: %d" % [passes, failures])
	print("=== %s ===" % ("ALL PASS" if failures == 0 else "FAILURES"))
	quit(0 if failures == 0 else 1)
