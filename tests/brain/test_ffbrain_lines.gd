extends SceneTree

## B1 slice 1 -- THE REBUILT PACK AND ITS SIX LINES (intent.md section 12, D26
## to D31; AC-L-ffbrain, script half).
##
## The pack inside the app, res://packs/ffbrain-flywire-v2, built from the raw
## FlyWire tables by tools/flywire/build_pack.py. This file holds it to:
##   a. its own checksums (SHA256SUMS), its config hash and the CC-BY 4.0 credit;
##   b. the base block: rows 0..2077, cut out as an FFB1 file of their own, are
##      the declared B4 calibration of v1 (51 EPG rows), with unchanged membership;
##   c. every cell group the app reads today (the 8 heading wedges among them);
##   d. the six lines: each named in config.json with its rule and its cell ids,
##      the same ids tagged in the manifest, no cell in two lines, calm not
##      reading the clock cells;
##   e. STIMULUS AND READOUT: from rest, drive one line's cells and read the six
##      lines back -- the driven line reads its drive and is the highest of the
##      six; at rest every line reads 0;
##   f. THE GOLDEN: the reference step (the script twin) lands on the values
##      tools/flywire/line_probe.py computed with its own float32 twin, bit for
##      bit (tests/golden/ffbrain_v2_lines.json);
##   g. AC-SIXG4: the cells relabelled by a permutation give the same levels;
##   h. (fix-pack) every new cell is simulated with the transmitter of the
##      evidence that picked it (manifest nt, nt_from, nt_predicted; mod_class
##      in weights.csr agrees), the uncertain OA-AL2b2 cells are recorded and
##      left out, and the records say plainly that the four new lines are
##      read-outs today (B4 keeps them isolated), that reward pools PAM and PPL1,
##      and that "calm" is the owner's label;
##   i. PAM AGAINST PPL1: driving the punishment cluster (PPL1) alone raises the
##      reward line -- it reads pooled dopaminergic activity, not reward.

const RefScript := preload("res://scripts/logic/brain/fly_connectome_ref.gd")

const PACK := "res://packs/ffbrain-flywire-v2"
const GOLDEN := "res://tests/golden/ffbrain_v2_lines.json"
const V1_SHA256 := "37b0d5500a3ce03fdb6c4cacbb90edef13dc833323a6466bd9a97ad9c47934d4"
const WORDS: Array[String] = ["reward", "seeking", "arousal", "calm", "heading", "company"]
const CHEMICALS: Array[String] = ["dopamine", "NPF", "octopamine", "serotonin", "acetylcholine", "fruitless"]
## The groups fly_connectome.gd and fly_skill_memory.gd address today.
const KEPT_ROLES: Array[String] = [
	"sensory_pen_l", "sensory_pen_r",
	"sensory_epg_w0", "sensory_epg_w1", "sensory_epg_w2", "sensory_epg_w3",
	"sensory_epg_w4", "sensory_epg_w5", "sensory_epg_w6", "sensory_epg_w7",
	"readout_epg_w0", "readout_epg_w1", "readout_epg_w2", "readout_epg_w3",
	"readout_epg_w4", "readout_epg_w5", "readout_epg_w6", "readout_epg_w7",
	"sensory_fb0", "sensory_fb1", "sensory_fb2", "sensory_fb3",
	"sensory_fb4", "sensory_fb5", "sensory_fb6", "sensory_fb7",
	"sensory_lplc2", "sensory_gf", "readout_gf", "sensory_ppl1", "readout_ppl1",
	"sensory_pam", "readout_pam", "sensory_lnv", "readout_slnv", "readout_llnv",
	"sensory_kc_a", "sensory_kc_b", "readout_kc",
	"readout_mbon_approach", "readout_mbon_avoid",
]

var passes: int = 0
var failures: int = 0


func check(ok: bool, label: String) -> void:
	if ok:
		passes += 1
		print("PASS: ", label)
	else:
		failures += 1
		print("FAIL: ", label)


func _initialize() -> void:
	print("\n--- TEST FFBRAIN LINES (the rebuilt pack inside the app) ---")
	var cfg: Dictionary = _json(PACK.path_join("config.json"))
	var man: Array = _json_array(PACK.path_join("manifest.json"))
	check(not cfg.is_empty() and not man.is_empty(), "the pack inside the app has config.json and manifest.json")
	if cfg.is_empty() or man.is_empty():
		_finish()
		return
	_test_files(cfg)
	var roles: Dictionary = _roles(man)
	_test_base(cfg, man, roles)
	_test_lines(cfg, man, roles)
	_test_transmitters_and_records(cfg, man, roles)
	_test_stimulus_and_golden(cfg, roles)
	_test_pam_against_ppl1(cfg, roles)
	_finish()


# -- a. files, checksums, credit ------------------------------------------------

func _test_files(cfg: Dictionary) -> void:
	var sums_text: String = FileAccess.get_file_as_string(PACK.path_join("SHA256SUMS"))
	var listed: int = 0
	var bad: Array[String] = []
	for line in sums_text.split("\n", false):
		var parts: PackedStringArray = line.split("  ", false)
		if parts.size() != 2:
			bad.append(line)
			continue
		listed += 1
		if FileAccess.get_sha256(PACK.path_join(parts[1])) != parts[0]:
			bad.append(parts[1])
	check(listed == 4 and bad.is_empty(), "SHA256SUMS lists the 4 files and every checksum holds (bad: %s)" % [bad])
	var csr_sha: String = FileAccess.get_sha256(PACK.path_join("weights.csr"))
	check(String(cfg.get("hash", "")) == "sha256:" + csr_sha, "config.json's hash is weights.csr's sha256")
	check(int(cfg.get("version", 0)) == 2 and String(cfg.get("name", "")) == "ffbrain-flywire-v2",
		"config names the pack ffbrain-flywire-v2, version 2")
	var credits: String = FileAccess.get_file_as_string(PACK.path_join("CREDITS.txt"))
	check(credits.contains("CC BY 4.0") and credits.contains("FlyWire") and credits.contains("Dorkenwald"),
		"CREDITS.txt carries the FlyWire CC-BY 4.0 credit and citations")
	check(String(cfg.get("licence", "")).begins_with("CC-BY-4.0"), "config.json names the licence")
	var prov: Dictionary = cfg.get("provenance", {})
	var inputs: Array = prov.get("inputs", [])
	var named: bool = inputs.size() == 2
	for inp in inputs:
		named = named and String((inp as Dictionary).get("sha256", "")).length() == 64
	check(String(prov.get("exporter", "")) == "tools/flywire/build_pack.py" and named,
		"provenance names the exporter and the two FlyWire tables with their sha256")


# -- b, c. the base block is v1, every group kept ----------------------------

func _test_base(cfg: Dictionary, man: Array, roles: Dictionary) -> void:
	var base: Dictionary = cfg.get("base", {})
	var n0: int = int(base.get("n", 0))
	check(n0 == 2078, "the base block is the v1 selection's 2078 cells (got %d)" % n0)
	var f := FileAccess.open(PACK.path_join("weights.csr"), FileAccess.READ)
	var buf: PackedByteArray = f.get_buffer(f.get_length())
	f.close()
	var n: int = buf.decode_s32(4)
	var nnz: int = buf.decode_s32(8)
	check(n == int(cfg.get("n", -1)) and n == man.size() and n > n0,
		"n=%d in weights.csr, config and manifest; more cells than v1's %d" % [n, n0])
	var o_indptr: int = 12
	var o_indices: int = o_indptr + 4 * (n + 1)
	var o_data: int = o_indices + 4 * nnz
	var o_tau: int = o_data + 4 * nnz
	var o_bias: int = o_tau + 4 * n
	var o_mod: int = o_bias + 4 * n
	var k0: int = buf.decode_s32(o_indptr + 4 * n0)
	var block: PackedByteArray = PackedByteArray()
	block.append_array("FFB1".to_ascii_buffer())
	var head: PackedByteArray = PackedByteArray()
	head.resize(8)
	head.encode_s32(0, n0)
	head.encode_s32(4, k0)
	block.append_array(head)
	block.append_array(buf.slice(o_indptr, o_indptr + 4 * (n0 + 1)))
	block.append_array(buf.slice(o_indices, o_indices + 4 * k0))
	block.append_array(buf.slice(o_data, o_data + 4 * k0))
	block.append_array(buf.slice(o_tau, o_tau + 4 * n0))
	block.append_array(buf.slice(o_bias, o_bias + 4 * n0))
	block.append_array(buf.slice(o_mod, o_mod + n0))
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(block)
	var sha: String = ctx.finish().hex_encode()
	check(sha != V1_SHA256 and sha == String(base.get("sha256", "")) and not bool(base.get("is_v1", true)),
		"rows 0..2077 have the declared calibrated heading hash (sha256 %s)" % sha.left(16))
	var reads_outside: int = 0
	for k in range(k0):
		if buf.decode_s32(o_indices + 4 * k) >= n0:
			reads_outside += 1
	check(reads_outside == 0, "no base row reads a line cell: the four new lines remain readouts")
	var empty: Array[String] = []
	for r in KEPT_ROLES:
		if (roles.get(r, PackedInt32Array()) as PackedInt32Array).is_empty():
			empty.append(r)
	check(empty.is_empty(), "every group the app reads today is kept (empty: %s)" % [empty])
	var wedge_sizes: Array[int] = []
	for w in range(8):
		wedge_sizes.append((roles.get("readout_epg_w%d" % w, PackedInt32Array()) as PackedInt32Array).size())
	check(wedge_sizes == [7, 7, 7, 6, 6, 6, 6, 6], "the 8 heading wedges hold 7,7,7,6,6,6,6,6 cells (got %s)" % [wedge_sizes])
	check((roles.get("readout_kc", PackedInt32Array()) as PackedInt32Array).size() == 498,
		"Teach and Learn keep their 498 Kenyon cells")


# -- d. the six lines ---------------------------------------------------------

func _test_lines(cfg: Dictionary, man: Array, roles: Dictionary) -> void:
	var lines: Array = cfg.get("lines", [])
	check(lines.size() == 6, "config.json names six lines")
	if lines.size() != 6:
		return
	var seen: Dictionary = {}
	var overlap: int = 0
	for i in range(6):
		var ln: Dictionary = lines[i]
		var w: String = WORDS[i]
		check(String(ln.get("word", "")) == w and String(ln.get("chemical", "")) == CHEMICALS[i]
			and int(ln.get("line", 0)) == i + 1,
			"line %d is %s, read from %s cells" % [i + 1, w, CHEMICALS[i]])
		var ids: Array = ln.get("ids", [])
		var tagged: PackedInt32Array = roles.get("readout_line_" + w, PackedInt32Array())
		var same: bool = ids.size() == tagged.size() and ids.size() == int(ln.get("count", -1)) and ids.size() > 0
		for k in range(mini(ids.size(), tagged.size())):
			same = same and int(ids[k]) == tagged[k]
		var driven: PackedInt32Array = roles.get("sensory_line_" + w, PackedInt32Array())
		check(same and driven == tagged,
			"line %s: %d cells; config ids == manifest readout_line_%s == sensory_line_%s" % [w, ids.size(), w, w])
		var named: bool = not String(ln.get("rule", "")).is_empty() and not String(ln.get("evidence", "")).is_empty() \
			and not String(ln.get("weak", "")).is_empty() and (ln.get("root_ids", []) as Array).size() == ids.size()
		check(named, "line %s: its rule, evidence, weak points and root ids are written down" % w)
		for id in ids:
			if seen.has(int(id)):
				overlap += 1
			seen[int(id)] = w
			if String((man[int(id)] as Dictionary).get("line", "")) != w:
				overlap += 1000
	check(overlap == 0, "no cell is read by two lines, and each line cell names its line in the manifest")
	# calm reads serotonin cells, never the clock cells (intent.md section 4)
	var clock_in_calm: int = 0
	for id in (lines[3] as Dictionary).get("ids", []):
		var e: Dictionary = man[int(id)]
		if String(e.get("region", "")) == "clock" or (e.get("role", []) as Array).has("sensory_lnv"):
			clock_in_calm += 1
	check(clock_in_calm == 0, "calm reads none of the clock cells")
	check(_same_set(roles.get("readout_line_heading", PackedInt32Array()), _union(roles, "readout_epg_w", 8)),
		"heading is read from the heading ring: exactly the 8 wedges' cells")
	var dans: PackedInt32Array = PackedInt32Array()
	dans.append_array(roles.get("readout_pam", PackedInt32Array()))
	dans.append_array(roles.get("readout_ppl1", PackedInt32Array()))
	check(_same_set(roles.get("readout_line_reward", PackedInt32Array()), dans),
		"reward is read from the memory centre's dopamine cells: exactly PAM + PPL1")
	var new_ok: bool = true
	for i in [1, 2, 3, 5]:
		for id in (lines[i] as Dictionary).get("ids", []):
			new_ok = new_ok and int(id) >= 2078
	check(new_ok, "NPF, octopamine, serotonin and fruitless cells are new cells, appended after the base")


# -- e, f. stimulus, readout, golden -------------------------------------------

func _test_stimulus_and_golden(cfg: Dictionary, roles: Dictionary) -> void:
	var g: Dictionary = _json(GOLDEN)
	check(String(g.get("hash", "")) == String(cfg.get("hash", "")),
		"the golden was written from this pack (hash %s)" % String(g.get("hash", "")).left(23))
	var net: RefCounted = RefScript.new()
	check(net.load_from_pack(PACK), "the script twin loads the pack (%s)" % net.load_error)
	if not net.loaded or g.is_empty():
		return
	var n: int = int(net.n)
	var dt: float = float(g.get("dt_ms", 16.0))
	var drive: float = float(g.get("drive", 2.0))
	var on: int = int(g.get("frames_on", 10))
	var zero := PackedFloat32Array()
	zero.resize(n)
	zero.fill(0.0)

	var rest: Array[float] = _levels(net.step(zero, dt), roles)
	var all_zero: bool = true
	for x in rest:
		all_zero = all_zero and x == 0.0
	check(all_zero, "at rest every line reads 0 (%s)" % [rest])

	var worst: float = 0.0
	for i in range(6):
		var w: String = WORDS[i]
		net.reset()
		var inp: PackedFloat32Array = _drive(zero, roles, [w], drive)
		var rates := PackedFloat32Array()
		for _f in range(on):
			rates = net.step(inp, dt)
		var lv: Array[float] = _levels(rates, roles)
		var top: bool = true
		for j in range(6):
			if j != i and lv[j] >= lv[i]:
				top = false
		check(lv[i] >= (0.07 if w == "heading" else 0.9) * drive and top,
			"drive %s's cells, read %s back: %.4f, the highest of the six %s" % [w, w, lv[i], _fmt(lv)])
		worst = maxf(worst, _diff(lv, (g["driven"] as Array)[i]))
		for _f in range(on):
			rates = net.step(zero, dt)
		var after: Array[float] = _levels(rates, roles)
		worst = maxf(worst, _diff(after, (g["after"] as Array)[i]))
		if w != "heading":
			check(after[i] < 0.05 * drive, "%s falls back toward rest when the drive stops (%.4f)" % [w, after[i]])
		else:
			print("  (heading after the drive: %.4f -- EPG potentials relax with the calibrated 2000 ms time constant)" % after[i])
	check(worst <= 1e-9, "the six line readings equal the golden's (worst %.12f)" % worst)

	net.reset()
	var all_in: PackedFloat32Array = _drive(zero, roles, WORDS, drive)
	for _f in range(on):
		net.step(all_in, dt)
	var gv: Array = g.get("golden_v", [])
	var mismatches: int = 0
	if gv.size() != n:
		mismatches = n
	else:
		for j in range(n):
			if not _same_f32(net.v[j], float(gv[j])):
				mismatches += 1
	check(mismatches == 0,
		"all six lines driven %d frames: the script twin's %d potentials equal the golden bit for bit (%d differ)"
			% [on, n, mismatches])
	_test_relabel(net, roles, all_in, dt, on)


## AC-SIXG4 for the brain's cells: relabel every cell by a fixed permutation
## (rows and the columns they read), drive the same six lines, and the line
## levels and every cell's potential come out the same. Only float32 rounding
## may move: a row sums its inputs in index order, and relabelling reorders it.
func _test_relabel(net: RefCounted, roles: Dictionary, all_in: PackedFloat32Array, dt: float, on: int) -> void:
	var n: int = int(net.n)
	var perm := PackedInt32Array()
	perm.resize(n)
	for i in range(n):
		perm[i] = i
	var rng := RandomNumberGenerator.new()
	rng.seed = 8
	for i in range(n - 1, 0, -1):
		var j: int = rng.randi_range(0, i)
		var t: int = perm[i]
		perm[i] = perm[j]
		perm[j] = t
	var inv := PackedInt32Array()
	inv.resize(n)
	for i in range(n):
		inv[perm[i]] = i
	var indptr := PackedInt32Array([0])
	var indices := PackedInt32Array()
	var data := PackedFloat32Array()
	var tau := PackedFloat32Array()
	var bias := PackedFloat32Array()
	var inp := PackedFloat32Array()
	for r in range(n):                       # new row r is old row inv[r]
		var old: int = inv[r]
		var pairs: Array = []
		for k in range(net.indptr[old], net.indptr[old + 1]):
			pairs.append([perm[net.indices[k]], net.data[k]])
		pairs.sort_custom(func(a, b): return a[0] < b[0])
		for p in pairs:
			indices.append(int(p[0]))
			data.append(float(p[1]))
		indptr.append(indices.size())
		tau.append(net.tau_ms[old])
		bias.append(net.bias[old])
		inp.append(all_in[old])
	var twin: RefCounted = RefScript.new()
	check(twin.load_from_dict({"n": n, "dt_ms": dt, "indptr": indptr, "indices": indices, "data": data,
		"tau_ms": tau, "bias": bias}), "the relabelled pack loads (%s)" % twin.load_error)
	if not twin.loaded:
		return
	for _f in range(on):
		twin.step(inp, dt)
	var worst_v: float = 0.0
	for j in range(n):
		worst_v = maxf(worst_v, absf(twin.v[perm[j]] - net.v[j]))
	var moved: Dictionary = {}
	for key in roles:
		if String(key).begins_with("readout_line_"):
			var ids := PackedInt32Array()
			for id in (roles[key] as PackedInt32Array):
				ids.append(perm[id])
			moved[key] = ids
	var a: Array[float] = _levels(net.rates(), roles)
	var b: Array[float] = _levels(twin.rates(), moved)
	check(worst_v <= 1e-4 and _diff(a, b) <= 1e-5,
		"relabelled cells: the same six line levels %s and potentials (worst cell %.9f, worst line %.9f)" % [_fmt(b), worst_v, _diff(a, b)])


# -- h. transmitters, uncertain candidates, the records -----------------------

## The transmitter each NEW line's cells may be simulated with: the evidence
## that picked them (hDeltaK: the FISH's acetylcholine; the amines; the PNs'
## known_nt). A contradicting prediction (top_nt) is kept as nt_predicted only.
const SIM_NT: Dictionary = {
	"seeking": ["acetylcholine"], "arousal": ["octopamine"], "calm": ["serotonin"],
	"company": ["acetylcholine", "gaba", "glutamate"],
}
const MOD_OF: Dictionary = {"dopamine": 1, "octopamine": 2, "serotonin": 3}


func _test_transmitters_and_records(cfg: Dictionary, man: Array, roles: Dictionary) -> void:
	var n0: int = int((cfg.get("base", {}) as Dictionary).get("n", 0))
	var f := FileAccess.open(PACK.path_join("weights.csr"), FileAccess.READ)
	var buf: PackedByteArray = f.get_buffer(f.get_length())
	f.close()
	var n: int = buf.decode_s32(4)
	var nnz: int = buf.decode_s32(8)
	var o_mod: int = 12 + 4 * (n + 1) + 8 * nnz + 8 * n
	var wrong: Array[String] = []
	var against: Dictionary = {}
	var hdk_ach: int = 0
	var el_oa: int = 0
	for i in range(n0, man.size()):
		var e: Dictionary = man[i]
		var w: String = String(e.get("line", ""))
		var nt: String = String(e.get("nt", ""))
		var ok: bool = SIM_NT.has(w) and (SIM_NT[w] as Array).has(nt) \
			and ["known_nt", "type name", "top_nt"].has(String(e.get("nt_from", ""))) \
			and e.has("nt_predicted") and int(buf[o_mod + i]) == int(MOD_OF.get(nt, 0))
		if not ok:
			wrong.append("%d %s %s" % [i, w, nt])
		if String(e.get("nt_predicted", "")) != nt:
			against[w] = int(against.get(w, 0)) + 1
		if String(e.get("type", "")) == "hDeltaK" and nt == "acetylcholine":
			hdk_ach += 1
		if String(e.get("type", "")) == "EL" and nt == "octopamine":
			el_oa += 1
	check(wrong.is_empty(), "every new cell is simulated with its line's evidence (manifest nt, nt_from, nt_predicted; mod_class agrees) (wrong: %s)" % [wrong.slice(0, 5)])
	check(hdk_ach == 31 and el_oa == 17,
		"the 31 hDeltaK (NPF) cells are simulated with the FISH's acetylcholine and the 17 EL cells as octopamine (%d, %d)" % [hdk_ach, el_oa])
	print("  (new cells whose simulated transmitter overrides the prediction top_nt: %s)" % [against])
	var lines: Array = cfg.get("lines", [])
	if lines.size() != 6:
		return
	var rids: Dictionary = {}
	for e in man:
		rids[String((e as Dictionary).get("root_id", ""))] = true
	var unc: Array = (lines[2] as Dictionary).get("uncertain_candidates", [])
	var unc_out: bool = unc.size() == 4
	for c in unc:
		unc_out = unc_out and String((c as Dictionary).get("type", "")) == "OA-AL2b2" \
			and not rids.has(String((c as Dictionary).get("root_id", "")))
	check(unc_out, "the 4 OA-AL2b2 cells are uncertain candidates: recorded with why, not in the pack, not read by arousal")
	var l2b: Dictionary = cfg.get("line_to_base", {})
	var reads: bool = true
	for i in [1, 2, 3, 5]:
		reads = reads and not bool((lines[i] as Dictionary).get("acts_on_base", true))
	check(l2b.get("on", true) == false and String(l2b.get("statement", "")).contains("READ-OUTS TODAY")
		and String(l2b.get("statement", "")).contains("B4") and reads and int(l2b.get("pairs", 0)) > 0,
		"config.json says it plainly: the four new lines are read-outs today (%d line->base pairs, %d synapses, left out), B4 keeps them isolated; the switch is off"
			% [int(l2b.get("pairs", 0)), int(l2b.get("synapses", 0))])
	check(String((lines[0] as Dictionary).get("weak", "")).contains("POOLED, NOT REWARD"),
		"the reward line's record says it pools PAM and PPL1, of opposite valence")
	check(String((lines[3] as Dictionary).get("weak", "")).contains("OWNER'S LABEL"),
		"the calm line's record says 'calm' is the owner's label, not a measured meaning")
	var env: Dictionary = (cfg.get("provenance", {}) as Dictionary).get("built_with", {})
	check(String(env.get("pinned_in", "")) == "tools/flywire/requirements.txt" and not env.has("UNPINNED")
		and FileAccess.file_exists("res://tools/flywire/requirements.txt"),
		"the pack was built in the pinned environment (tools/flywire/requirements.txt)")


# -- i. PAM against PPL1 ---------------------------------------------------------

func _test_pam_against_ppl1(_cfg: Dictionary, roles: Dictionary) -> void:
	var g: Dictionary = _json(GOLDEN)
	var gv: Dictionary = g.get("pam_vs_ppl1", {})
	var net: RefCounted = RefScript.new()
	if not net.load_from_pack(PACK) or gv.is_empty():
		check(false, "PAM against PPL1: the pack and the golden load")
		return
	var n: int = int(net.n)
	var dt: float = float(g.get("dt_ms", 16.0))
	var drive: float = float(g.get("drive", 2.0))
	var on: int = int(g.get("frames_on", 10))
	var got: Dictionary = {}
	for grp in ["pam", "ppl1"]:
		net.reset()
		var inp := PackedFloat32Array()
		inp.resize(n)
		inp.fill(0.0)
		for idx in (roles.get("sensory_" + grp, PackedInt32Array()) as PackedInt32Array):
			inp[idx] = inp[idx] + drive
		var rates := PackedFloat32Array()
		for _f in range(on):
			rates = net.step(inp, dt)
		got[grp] = {"reward": _mean(rates, roles.get("readout_line_reward", PackedInt32Array())),
			"pam": _mean(rates, roles.get("readout_pam", PackedInt32Array())),
			"ppl1": _mean(rates, roles.get("readout_ppl1", PackedInt32Array()))}
	var worst: float = 0.0
	for grp in ["pam", "ppl1"]:
		for k in ["reward", "pam", "ppl1"]:
			worst = maxf(worst, absf(float(got[grp][k]) - float((gv.get(grp, {}) as Dictionary).get(k, INF))))
	check(worst <= 1e-9, "PAM against PPL1: the script twin's readings equal the golden's (worst %.12f)" % worst)
	var p: Dictionary = got["pam"]
	var q: Dictionary = got["ppl1"]
	check(float(q["ppl1"]) >= 0.9 * drive and float(q["pam"]) == 0.0 and float(q["reward"]) > 0.0,
		"driving the punishment cells (PPL1) alone raises the reward line to %.4f: it reads pooled dopamine activity, not reward" % float(q["reward"]))
	check(float(p["pam"]) >= 0.9 * drive and float(p["ppl1"]) == 0.0 and float(p["reward"]) > float(q["reward"]),
		"driving PAM alone reads %.4f: the pool is weighted by cell count (PAM %d, PPL1 %d), not by valence"
			% [float(p["reward"]), (roles.get("readout_pam", PackedInt32Array()) as PackedInt32Array).size(),
				(roles.get("readout_ppl1", PackedInt32Array()) as PackedInt32Array).size()])


func _mean(rates: PackedFloat32Array, ids: PackedInt32Array) -> float:
	var s: float = 0.0
	for idx in ids:
		s += rates[idx]
	return s / float(ids.size()) if ids.size() > 0 else 0.0


func _drive(zero: PackedFloat32Array, roles: Dictionary, words: Array, amount: float) -> PackedFloat32Array:
	var inp: PackedFloat32Array = zero.duplicate()
	for w in words:
		for idx in (roles.get("sensory_line_" + String(w), PackedInt32Array()) as PackedInt32Array):
			inp[idx] = inp[idx] + amount
	return inp


## A line's level: the mean rate of its readout cells, summed in id order the
## way fly_connectome.gd's _mean_of does.
func _levels(rates: PackedFloat32Array, roles: Dictionary) -> Array[float]:
	var out: Array[float] = []
	for w in WORDS:
		var ids: PackedInt32Array = roles.get("readout_line_" + w, PackedInt32Array())
		var s: float = 0.0
		for idx in ids:
			s += rates[idx]
		out.append(s / float(ids.size()) if ids.size() > 0 else 0.0)
	return out


func _diff(a: Array[float], b: Array) -> float:
	if b.size() != a.size():
		return INF
	var worst: float = 0.0
	for i in range(a.size()):
		worst = maxf(worst, absf(a[i] - float(b[i])))
	return worst


func _fmt(a: Array[float]) -> String:
	var parts: PackedStringArray = PackedStringArray()
	for x in a:
		parts.append("%.3f" % x)
	return "[" + ", ".join(parts) + "]"


func _union(roles: Dictionary, prefix: String, count: int) -> PackedInt32Array:
	var out := PackedInt32Array()
	for k in range(count):
		out.append_array(roles.get(prefix + str(k), PackedInt32Array()))
	return out


func _same_set(a: PackedInt32Array, b: PackedInt32Array) -> bool:
	var x: PackedInt32Array = a.duplicate()
	var y: PackedInt32Array = b.duplicate()
	x.sort()
	y.sort()
	return x == y and x.size() > 0


func _roles(man: Array) -> Dictionary:
	var out: Dictionary = {}
	for entry in man:
		var e: Dictionary = entry
		for tag in (e.get("role", []) as Array):
			var key: String = String(tag)
			if not out.has(key):
				out[key] = PackedInt32Array()
			var arr: PackedInt32Array = out[key]
			arr.append(int(e.get("id", -1)))
			out[key] = arr
	return out


static func _same_f32(a: float, b: float) -> bool:
	var pair: PackedFloat32Array = PackedFloat32Array([a, b])
	return pair[0] == pair[1]


func _json(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	return parsed if typeof(parsed) == TYPE_DICTIONARY else {}


func _json_array(path: String) -> Array:
	if not FileAccess.file_exists(path):
		return []
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	return parsed if typeof(parsed) == TYPE_ARRAY else []


func _finish() -> void:
	print("\nPassed: %d, Failed: %d" % [passes, failures])
	print("=== %s ===" % ("ALL PASS" if failures == 0 else "FAILURES"))
	quit(0 if failures == 0 else 1)
