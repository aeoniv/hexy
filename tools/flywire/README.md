# FlyWire → the Hexy brain pack (`ffbrain-flywire-v2`)

Offline pipeline, run on the build computer only, never on the phone: the raw FlyWire v783
tables → a signed CSR pack that `scripts/logic/brain/fly_connectome.gd` (and its script twin
`fly_connectome_ref.gd`, and the native `ffbrain_step`) loads. Step B1, slice 1 (intent.md
section 12, D26 to D31). The pack ships inside the app at `packs/ffbrain-flywire-v2/`.

- `build_pack.py`: one command, one pack. Same inputs, same bytes **in the pinned environment**.
- `verify_pack.py`: re-reads a pack; checks the CSR, the hash, SHA256SUMS, the credit, every role,
  the six lines, every new cell's transmitter against its line's evidence, that the uncertain
  candidates are not in the pack, that rows 0..2077 equal v1 after the declared B4 EPG calibration (`--v1`), and that a
  rebuild gives the same SHA256SUMS (`--rebuild`).
- `line_probe.py`: the six lines' stimulus and readout, and the PAM-against-PPL1 stimulus, stepped
  by an independent float32 twin of `fly_connectome_ref.gd`; `--golden` writes
  `tests/golden/ffbrain_v2_lines.json`, which `tests/brain/test_ffbrain_lines.gd` holds the script
  twin to, bit for bit.
- `test_build_pack.py`: the exporter's own checks (the B4 switch off gives today's bytes; the
  transmitter rule; the pinned environment). PASS / FAIL / SKIP lines; it needs the tables.
- `requirements.txt`: **the build environment, exact versions** (Python 3.11.9, numpy 2.4.6,
  pandas 2.3.3, pyarrow 25.0.1, scipy 1.17.1 and pandas' own dependencies).
- Inputs: `D:/ix64-models/flywire/` (read only).

## Reproducible bytes

The same inputs give the same bytes **only in the environment of `requirements.txt`**: numpy,
pandas and scipy decide the wedge map and the float32 weights, and `config.json`
(`provenance.built_with`) records the versions. The build reads `requirements.txt`, compares every
pinned version with the running one and **stops on any difference**, so two builds never differ
silently. `--unpinned` builds anyway and writes `UNPINNED` with both versions into `config.json`,
which changes the bytes on purpose; such a pack is not the shipped one.

## Commands

```sh
pip install -r tools/flywire/requirements.txt                   # with Python 3.11.9
python tools/flywire/build_pack.py --dry-run                     # counts only, writes nothing
python tools/flywire/build_pack.py --out D:/ix64-work/hexy-build/pack/ffbrain-flywire-v2
python tools/flywire/verify_pack.py D:/ix64-work/hexy-build/pack/ffbrain-flywire-v2 \
    --v1 D:/ix64-models/hexy/ffbrain-flywire-v1 --rebuild
# then copy the five files into packs/ffbrain-flywire-v2/ and refresh the golden:
python tools/flywire/line_probe.py packs/ffbrain-flywire-v2 --golden tests/golden/ffbrain_v2_lines.json
python tools/flywire/test_build_pack.py                          # switch off == the pack in packs/
```

Any edit to `build_pack.py` changes `config.json` (it records the exporter's own sha256), so the
pack in `packs/` is rebuilt and copied after it; `test_ffbrain_lines.gd` checks SHA256SUMS.

## The pack's files

| file | what |
| --- | --- |
| `weights.csr` | FFB1, little-endian (layout below, unchanged from v1). Rows 0..2077: the base; rows 2078..2299: the line cells |
| `manifest.json` | one entry per row, in row order: `{id, root_id, type, region, side, nt, role[], line?}`; `id` is the row index; a new cell adds `nt_from` (`known_nt`, `type name` or `top_nt`: where `nt`, the transmitter it is simulated with, comes from) and `nt_predicted` (the classifier's `top_nt`, kept even where the evidence contradicts it) |
| `config.json` | n, nnz, wscale, dt_ms, hash, wedge map, calibration, `base`, `line_block`, `line_to_base` (the B4 switch and what it leaves out), `transmitters` (the rule), `lines` (rule, evidence, weak points, counts incl. `nt_simulated` / `nt_from` / `nt_against_prediction`, `uncertain_candidates`, `acts_on_base`, ids, root ids), `provenance` (exporter sha256, input files' sizes and sha256, the pinned environment), licence |
| `CREDITS.txt` | the FlyWire CC-BY 4.0 credit and the citations |
| `SHA256SUMS` | sha256 of the four files above |

All text is written with LF line ends, fixed key order and no time stamp; `.gitattributes` marks
`packs/**` `-text` so git never rewrites the bytes.

## How v2 is made

1. **Base reconstructed from v1, then explicitly calibrated.** The v1 selection below (central complex, mushroom body, escape, clock:
   2078 cells), its edges (Connectivity >= 5), signs (presynaptic `top_nt`), normalisation
   (`wscale` 0.0093909444), the 8-wedge azimuth map and the ring calibration v1 shipped with
   (`--er-mult 2.5 --epg-recur-mult 2.5 --d7-mult 4.0`, row s10 below), now applied inside the build.
   Every build checks that rows 0..2077, written as an FFB1 file of their own, have v1's sha256
   `37b0d550...` before calibration and stops if not. B4 then multiplies the 3916 incoming EPG
   weights by 0.03 and changes those 51 cells' tau from 20 to 2000 ms. The shipped base is
   **not byte-identical to v1**; all cell identities, tags, edges, signs and other rows remain.
   The compass current is `2 * (1 + cos(wedge - bearing))`: its pedestal equals the cosine
   amplitude, the minimum for a nonnegative current. A confirmed hold adds the same +6
   one-beat current as every act. This fixes the bare-compass opening; the weakened P-EN
   gyro path remains an unresolved gate (reports/b4f-ring.md outside the repository).
2. **Lines.** Each of the six lines is read from its own cells, chosen by a written rule over what
   the tables say (table below). Cells the base lacks are appended as rows 2078.. in annotation order.
3. **A new cell is simulated with the transmitter of the evidence that picked it** (`sim_transmitter`),
   never with a prediction that contradicts it and never with one its `known_nt` negates: the
   octopamine and serotonin cells as those modulators (their synapses are not in the CSR, the base's
   own rule for modulators), the 31 hDeltaK (NPF) cells as the acetylcholine the same FISH names
   (the NPF peptide itself is not simulated: the pack has no peptide channel), the fly-odour PNs by
   their `known_nt` (40 acetylcholine, 4 gaba). Against the prediction `top_nt`: seeking 29 of 31,
   arousal 27 of 64, calm 69 of 83, company 0. The manifest keeps the prediction as `nt_predicted`
   and names the source of `nt` in `nt_from`. The base keeps v1's rule (`top_nt`), unchanged.
4. **The line cells listen.** Every edge into a line cell from any pack cell is kept (same sign rule;
   modulators dropped; the block scaled so its mean |row sum| is 1, the base's own rule), tau 20 ms,
   bias 0.
5. **THE FOUR NEW LINES ARE READ-OUTS TODAY.** The new cells' synapses onto the 2078 original cells
   are left out: **971 connection pairs carrying 13,766 synapses** (973 / 13,783 before the four
   uncertain OA-AL2b2 cells left the pack). With the transmitters above, 204 of those pairs (3,508
   synapses) are fast: fly-odour PNs → Kenyon cells 140, hDeltaK → FB 59, PNs → MBON/PAM 5; the
   other 767 are octopamine/serotonin (EL → ER 291 among them) and would be dropped as modulators
   anyway. So seeking, arousal, calm and company **cannot act on the original brain** (ring, escape,
   clock, Teach, Learn): driving them moves only line cells. **B4 keeps this switch off.** The line readouts are integrated, but these outgoing
   synapses and the mushroom-body transmitter defect remain excluded.
   `LINE_TO_BASE` in `build_pack.py` (`--line-to-base`) is the one switch that writes those synapses
   into the base rows (uncalibrated, base no longer v1); it is **off**, and
   `test_build_pack.py` checks that off gives today's bytes. `config.json` says the same in
   `line_to_base` and `lines[].acts_on_base`.
6. **Tags.** Every line cell carries `sensory_line_<word>` (where a stimulus is injected) and
   `readout_line_<word>` (where its level is read: the mean rate of those cells) and `"line": "<word>"`.

## The six lines (D31, bottom to top)

| # | word | chemical | cells | rule (config.json `lines[].rule`) | the tables' evidence, and where it is weak |
| --- | --- | --- | --- | --- | --- |
| 1 | reward | dopamine | 323 (base) | every PAM and PPL1 cell (cell_class DAN) | strong cell type, 322/323 also `top_nt` dopamine; **but pooled, not reward**: PAM (mostly appetitive) and PPL1 (mostly aversive) carry opposite valence, and the level averages both, so punishment activity raises it too (PAM-against-PPL1 below); it reads pooled dopaminergic activity |
| 2 | seeking | NPF | 31 new | `known_nt` names NPF (not sNPF) | **weak**: the only NPF rows in the table are the 31 hDeltaK cells (Wolff et al. 2024 EASI-FISH, a label of the type, co-expressed with ACh and two allatostatins); the hunger/foraging NPF cells carry no NPF mark; `top_nt` says serotonin for 28/31 and glutamate for 1, which the same FISH contradicts: simulated as acetylcholine |
| 3 | arousal | octopamine | 64 new | `known_nt` names octopamine first, or type `OA-*` with no other transmitter in `known_nt` | medium: `top_nt` octopamine alone is not used (89 of its 216 cells are R1-6 photoreceptors, `known_nt` histamine); EL (17) by `known_nt` (gaba-negative) though `top_nt` says gaba; OA-ASM predicted dopamine; **OA-AL2b2 (4) is an uncertain candidate** (`known_nt` tyramine, an MCFO match marked unsure; its OA identity is questioned): recorded under `uncertain_candidates`, not in the pack, not read |
| 4 | calm | serotonin | 83 new | `known_nt` names serotonin first, or type `5-HT*` / `CSD` | medium: transmitter identity only; **"calm" is the owner's label, not a measured meaning** (serotonergic activation can also promote aggression; effects depend on the downstream pathway); `top_nt` says dopamine for many; v1's 18 "serotonin" cells are `top_nt` guesses on clock, FB and PEN cells and are not calm's (the clock cells are another group) |
| 5 | heading | acetylcholine | 51 (base) | the EPG heading ring, all 8 wedges | strong type; the wedges are inferred from wiring |
| 6 | company | fruitless | 44 new | `fru_dsx` fru/coexpress, ALPN, glomerulus DA1, DL3, VA1v or VA1d | **weak link**: the fru mark is the table's; that these four glomeruli carry fly odours (Or67d and Or65a: cVA; Or47b; Or88a) is from the literature, not the tables; 3254 cells carry a fru mark and the line takes 44 |

Four Delta7 / FB1H cells a rule also names are base cells; they keep their base role and are listed
under `lines[].excluded_base`. Not every line cell has an input inside the pack (`counts.with_input`:
reward 189/323, seeking 29/31, arousal 49/64, calm 30/83, heading 51/51, company 30/44); the others
answer only to a stimulus injected into them.

### Historical B1 stimulus and readout (before B4 ring calibration)

These are the B1 measurements, not the current golden. Run `line_probe.py` for the current
pack; `tests/golden/ffbrain_v2_lines.json` is its exact checked result.

From rest, +2.0 (one sense at `INJECT_GAIN`) on one line's cells for 10 frames of 16 ms, the six
levels read back:

```
driven    reward  seeking  arousal     calm  heading  company
reward    2.0000   0.0000   0.0000   0.0000   0.0000   0.0000
seeking   0.0000   2.0190   0.0000   0.1430   0.0000   0.0000
arousal   0.0000   0.0000   2.0000   0.0000   0.0000   0.0000
calm      0.0000   0.0000   0.0000   2.0000   0.0000   0.0000
heading   0.0000   0.6960   1.8439   0.5661   4.0713   0.0000
company   0.0000   0.0000   0.0076   0.0083   0.0000   2.1189
```

Each driven line reads its own drive and is the highest of the six; cross-talk is the real wiring
between pack cells (the EPG ring drives EL, hDeltaK and serotonin cells; hDeltaK, now simulated
with its acetylcholine, excites serotonin cells; octopamine and serotonin cells, being modulators,
excite nobody). None of it reaches the original brain (point 5). Every line but heading falls back
to 0 within 10 frames of rest; heading holds (3.11): the calibrated ring keeps its bump, as v1 did.
Against the first build (where the new cells took `top_nt`): arousal 2.2083 → 2.0000 and calm
1.9284 → 2.0000 because EL and the serotonin cells no longer excite or inhibit each other through
a predicted gaba/acetylcholine; seeking → calm 0.0004 → 0.1430 because hDeltaK's synapses are now
excitatory instead of dropped as "serotonin".

### PAM against PPL1 (`line_probe.py`, `test_ffbrain_lines.gd`)

From rest, +2.0 on one dopamine cluster only, 10 frames:

```
driven   reward line   PAM mean   PPL1 mean
PAM           1.9009     2.0000      0.0000
PPL1          0.0991     0.0000      2.0000
```

Driving the punishment cells alone raises the "reward" line (by their share, 16 of 323 cells): the
line reads pooled dopaminergic activity weighted by cell count, not reward strength or valence.
Valence is PAM minus PPL1, which FlySkillMemory computes on its own; the line does not.

### Known defect inherited from v1 (not changed: it would change the base)

`top_nt` predicts **dopamine for all 498 Kenyon cells** (their `known_nt` is acetylcholine). By
the sign rule their outputs are dropped as modulatory, so no Kenyon cell → MBON edge is in the
pack and the 824 "dopamine" cells v1 counts include them. Fixing it (a `known_nt` override for
the sign) changes the base, Teach and Learn; it is left for a step that recalibrates them.

---

# History: the base (v1), as it was built and calibrated

Everything below describes how `ffbrain-flywire-v1` was built (2026-09-15/16); v2's base is that
build, reconstructed from the raw tables by `build_pack.py` before the B4 EPG calibration.

## Real input columns (as read from disk)

`flywire_v783_connectivity_shiu2024.parquet` — 15,091,983 rows, int64 throughout:
`Presynaptic_ID`, `Postsynaptic_ID`, `Presynaptic_Index`, `Postsynaptic_Index`,
`Connectivity`, `Excitatory`, `Excitatory x Connectivity` (+ `__index_level_0__`).

`flywire_annotations_v783_Supplemental_file1_neuron_annotations.tsv` — 139,248 rows, 31 columns:
`supervoxel_id, root_id, pos_x, pos_y, pos_z, soma_x, soma_y, soma_z, nucleus_id, flow,
super_class, cell_class, cell_sub_class, supertype, cell_type, hemibrain_type,
ito_lee_hemilineage, hartenstein_hemilineage, top_nt, top_nt_conf, known_nt, known_nt_source,
side, nerve, vfb_id, fbbt_id, status, dimorphism, matching_notes, fru_dsx, synonyms`.
`side` values are `left | right | center | na` (mapped to `L | R | C`).
`top_nt` values: acetylcholine 86,193 · glutamate 24,875 · gaba 19,171 · dopamine 5,909 ·
serotonin 2,282 · octopamine 216 · missing 602.

`flywire_v783_per_neuron_neuropil_count_pre.feather`: `pre_pt_root_id` (int64), `neuropil`
(string, e.g. `ME_L`, `EB`, `FB`), `count` (int64). *Inspected but not used by the current
build* — selection is by cell type, not neuropil. Kept as a documented input for a later
region-based refinement.

## Selection

Patterns are matched with `str.match` (anchored at start) against **both** `cell_type` and
`hemibrain_type`. Raw match → kept (after sampling):

| group | pattern | matched | kept | region |
|---|---|---|---|---|
| EPG | `EPG` | 51 | 51 | cx |
| PEN | `PEN` | 42 | 42 | cx |
| PEG | `PEG$` | 20 | 20 | cx |
| Delta7 | `Delta7` | 42 | 42 | cx |
| ER ring | `ER\d` | 278 | 278 | cx |
| FB tangential | `FB\d` | 600 | 219 | cx |
| MBON | `MBON` | 96 | 96 | mb |
| PAM | `PAM\d` | 307 | 307 | mb |
| PPL1 | `PPL1\d` | 16 | 16 | mb |
| KC | `KC` | 5177 | 498 | mb |
| GF | `Giant Fiber` / `^GF$` | 2 | 2 | escape |
| LPLC2 | `LPLC2$` | 210 | 210 | escape |
| LC4 | `LC4$` | 104 | 104 | escape |
| LC6 | `LC6$` | 125 | 125 | escape |
| DNp01–DNp11 | `DNp(0[1-9]\|1[01])$` | 24 | 24 | escape |
| clock | `s-LNv\|l-LNv\|LNd\|DN1a\|DN1p\|DN3` | 46 | 46 | clock |

**n = 2078** (cx 652, mb 917, escape 463, clock 46) — inside the 1800–2200 window.

### Exact type names that matched
- CX: `EPG`, `EPGt`; `PEN_a(PEN1)`, `PEN_b(PEN2)`; `PEG`; `Delta7`;
  `ER1, ER2, ER3a_a,ER3a_d, ER3a_b,ER3a_c, ER3d, ER3m, ER3p_a, ER3p_b, ER3w, ER4d, ER4m, ER5, ER6`;
  FB tangential `FB1A … FB9*` (136 distinct labels, many comma-joined multi-type labels).
- MB: `MBON01…MBON35` (incl. `MBON15-like`, `MBON17-like`, `MBON25,MBON34`), `PAM01…PAM15`,
  `PPL101…PPL108`, KC subtypes `KCab*, KCa'b'-*, KCapbp-*, KCg-*`.
- Escape: `Giant Fiber` (hemibrain_type) = `DNp01` (cell_type), `LPLC2`, `LC4`, `LC6`, `DNp01…DNp11`.
- Clock: `s-LNv`, `s-LNv_a`, `s-LNv_b`, `l-LNv`, `LNd`, `LNd_a`, `LNd_b`, `LNd_c`,
  `DN1a`, `DN1pA`, `DN1pB`. **No `DN3` exists in v783 annotations** — that subset is simply empty;
  no tag depends on it.

### Deviations from the original spec (and why)
- **hΔ/vΔ dropped.** `[hv]Delta*` matches 580 neurons — not "small", and including them would
  blow past the 2200 ceiling. Easy to re-add by raising the budget.
- **FB tangential sampled to 219, not all 600** (`FB_CAP = 240`, stratified by layer digit,
  `RandomState(8)`), because the non-KC union alone was 2541 neurons.
- **KCs sampled to 498, not 1200** (`KC_CAP = 500`, stratified over `KCab / KCapbp (incl. KCa'b') /
  KCg`, same seed), for the same budget reason. 498 still comfortably covers the
  `sensory_kc_a` (64) + `sensory_kc_b` (192) role slices.
- `R7` / `R8` photoreceptors are deliberately excluded from the ring-neuron pattern.

## Edges and signs

All connections **among selected neurons** with `Connectivity >= 5`: **19,197 edges**.

Sign comes from the presynaptic neuron's `top_nt`: acetylcholine `+1`, gaba `-1`, glutamate `-1`;
dopamine/octopamine/serotonin → sign `0`, edge dropped from A, and the presynaptic neuron gets
`mod_class` 1/2/3. Every selected presynaptic neuron had a `top_nt`, so the `Excitatory`-column
fallback fired **0 times** (it is still implemented, for a presynaptic neuron with no `top_nt`).
3,347 edges were dropped as modulatory, leaving **nnz = 15,850**.

`w = sign × Connectivity × WSCALE` with `WSCALE = 0.0093909444`, chosen so the mean absolute
row sum (total incoming weight per postsynaptic neuron, averaged over all n rows including
rows with no inputs) is exactly 1.0.

## Output format

`weights.csr` (153,830 bytes), little-endian:
`"FFB1"` · `int32 n` · `int32 nnz` · `int32 indptr[n+1]` · `int32 indices[nnz]` ·
`float32 data[nnz]` · `float32 tau_ms[n]` (all 20.0) · `float32 bias[n]` (all 0.0) ·
`uint8 mod_class[n]`.

**Row = POSTsynaptic neuron j**, entries = its presynaptic inputs, so one step is
`i[j] = Σ_k data[k] · r[indices[k]]` over `k in [indptr[j], indptr[j+1])`.
Within a row, `indices` are sorted ascending. Parsed by `fly_connectome_ref.gd` and by the
native `ffbrain_load`.

`config.json` (322 bytes): version, n, nnz, wscale, dt_ms 16, `sha256` of `weights.csr`, source,
seed 8, and (since the wedge map landed) the fitted `wedge_map` group order, cluster sizes and
offset profile.

`manifest.json` (337,130 bytes): array in CSR row order of
`{id, root_id, type, region (cx|mb|escape|clock), side (L|R|C), nt, role[]}`. **`id` is the CSR
row index**, not the FlyWire id — see *Calibration* below for why that distinction matters — and
the original 19-digit FlyWire id is kept separately under `root_id`.

`verify_pack.py` re-reads a built pack and checks the header, the CSR invariants, the hash, that
`id` is `0..n-1` in row order, and that **every** EPG wedge is non-empty.

## Role tags

All required tags are non-empty (see `verify_pack.py` output):

```
sensory_pen_l 21   sensory_pen_r 21
sensory_epg_w0..w7  7,7,7,6,6,6,6,6   (readout_epg_w* identical neurons)
sensory_fb0..fb7   31,48,24,20,24,24,24,24
sensory_lplc2 314  sensory_gf 2 / readout_gf 2
sensory_ppl1 16 / readout_ppl1 16    sensory_pam 307 / readout_pam 307
sensory_lnv 18   readout_slnv 10   readout_llnv 8
sensory_kc_a 64  sensory_kc_b 192  readout_kc 498
readout_mbon_approach 25  readout_mbon_avoid 52   modulator 842
```

Since the wedge map (below) landed, P-EN also carries per-wedge tags:
`sensory_pen_l_w0..w7` (2,3,2,2,4,2,4,2) and `sensory_pen_r_w0..w7` (2,2,4,2,4,2,2,3), 2-4
neurons each, alongside the existing hemisphere-level `sensory_pen_l` / `sensory_pen_r`.

`fly_connectome.gd` addresses the net only through these tags; anything it cannot find falls back
to the composed sketch brain.

### Caveats worth knowing before trusting the dynamics

- **EPG wedge binning is derived from wiring, not from labels.** See *The wedge map* below. The
  v783 annotations carry **no protocerebral-bridge glomerulus**, so the eight wedges are inferred
  from the columnar connectivity, superseding the earlier `(side, type, root_id)` sort (which gave
  a left→right ordering that roughly tracked azimuth but was not the anatomical wedge map). The
  new map is still an inference, not an annotation: individual neurons may sit one wedge off.
- **FB layer bins** use the first digit of the `FB<d>` label mod 8, so layers 1–8 map to bins
  1–7,0 and layer 9 folds onto bin 1 (hence fb1 = 48).
- **MBON polarity** follows the Aso et al. 2014 convention as approximated by transmitter:
  glutamatergic MBONs → `readout_mbon_approach`, cholinergic MBONs → `readout_mbon_avoid`.
  This is a convention, not a measurement; GABAergic MBONs get neither tag.
- `sensory_lplc2` intentionally covers LPLC2 **and** LC4 (both loom-sensitive GF inputs).
- `modulator` (842) is dominated by the 307 PAM + PPL1 dopaminergic cells plus dopaminergic
  neurons that also fell into other groups; mod_class histogram is `{0: 1236, 1 (DA): 824, 3 (5-HT): 18}`.

## The wedge map (EB azimuth)

**The glomerulus is not in the data.** Binning EPG/PEN/PEG by protocerebral-bridge glomerulus
assumes `hemibrain_type` strings like `EPG(PB08)_L2`, `PEN_a(PB06)_L4`, `Delta7(PB15)_L4R5`.
The v783 supplemental annotation table does **not** carry them. The actual distinct strings for
the selected central-complex columnar cells are:

| group | distinct `cell_type` / `hemibrain_type` (count by side) |
| --- | --- |
| EPG (51) | `EPG` L24 R23, `EPGt` L2 R2 |
| PEN (42) | `PEN_a(PEN1)` L10 R10, `PEN_b(PEN2)` L11 R11 |
| PEG (20) | `PEG` L9 R11 |
| Delta7 (42) | `Delta7` L21 R21 |

`cell_sub_class`, `synonyms` and `matching_notes` are empty for all 155 of these rows,
`supertype` is a numeric id, and `grep -c "PB0"` over the whole 31 MB tsv returns **0**.
`pos_*` equals `soma_*` (the cell-body rind), which does not encode a wedge. There is no
glomerulus-resolved file anywhere in `D:/ix64-models/flywire` either: the neuropil-count feather
resolves to `PB` as one neuropil, not to its 18 glomeruli.

**So the azimuth is derived from the wiring** (`wedge_assign()` in `build_pack.py`):

1. Symmetrised synapse counts among the columnar cells (EPG, PEN, PEG, Delta7).
2. Each EPG's partner vector over (PEN, PEG, Delta7), L2-normalised -> cosine similarity `C`.
   Two EPGs innervating the same glomerulus share their columnar partners almost exactly, so
   `C` is high within an azimuth and low across it.
3. Average-linkage clustering of `1 - C` into **8 azimuth groups** (sizes `[6,7,2,9,1,2,12,12]`
   — ragged, because the similarity is noisy; step 5 rebalances).
4. The **circular order** of those 8 groups from the Delta7 coupling `M = G (P Q) G'`, where `P`
   is EPG->Delta7 and `Q` is Delta7->EPG. Delta7 carries each glomerulus to the *far side* of the
   ring (the classic ~8-glomerulus offset), so the true cyclic order is the permutation that
   maximises offset-4 coupling and minimises offset-1. All 5040 cyclic permutations are
   enumerated; the winner is `[0, 7, 4, 6, 2, 5, 3, 1]`.
   **Validation:** the resulting circular offset profile is smooth and unimodal on 4 —
   `[0.0025, 0.0030, 0.0108, 0.0275, 0.0420, 0.0246, 0.0110, 0.0035]` — and only the offset-4
   sum and the offset-1 penalty were fitted, so the symmetric decay at offsets 3/5 and 2/6 is
   evidence the recovered order is real and not an artefact of the objective.
5. Per-EPG **continuous angle** = similarity-weighted circular mean of the group angles. The
   angles are cut at the largest angular gap and split into eight equal-count bins
   (7,7,7,6,6,6,6,6). Equal counts keep every wedge non-empty; the angle keeps **adjacent wedges
   at adjacent azimuths**, which is the property a bump spanning 2-3 wedges needs.
6. **PEN and PEG** take the synapse-weighted circular mean of their EPG partners' angles, binned
   with the same edges.

**Relation to the literature convention.** Wolff & Rubin (2015) / Turner-Evans (2017) have PB
glomeruli `L1..L8` and `R8..R1` tiling the EB ring in order, so `L(i)` and `R(9-i)` share an
azimuth: `w = i-1` for `L(i)`, `w = 8-i` for `R(i)`. We cannot *apply* that map without the
glomerulus label, but it is the **check**: each derived wedge should hold a mix of left and right
EPGs, roughly three of each. It does —

```
w0 LRRLLLR   w1 RLLLLRR   w2 LLLRRLR   w3 LLRRRL
w4 LLRLRR    w5 RLLLRR    w6 LLLRRR    w7 LLRRRR
```

— so the derived wedges behave like azimuths, not like hemispheres. Nothing is dropped:
**51/51 EPG and 62/62 PEN+PEG get a wedge.** A neuron with no columnar partner at all would
carry no wedge tag; `build_pack.py` prints that count on every build (currently 0 and 0).

`config.json` records the fitted group order, cluster sizes and offset profile under `wedge_map`.

**New tags.** P-EN keeps `sensory_pen_l` / `sensory_pen_r` (the adapter turns by driving the two
halves against each other) and now *also* carries `sensory_pen_l_w<k>` / `sensory_pen_r_w<k>`,
2-4 neurons each, so a later adapter can shift the bump by azimuth instead of by hemisphere.

## Calibration (`--recal-from`)

`ffbrain-flywire-v1` as first built is **not steppable as a brain**, for two reasons found by
`tests/test_connectome_realpack.gd`:

1. **The manifest `id` was the FlyWire `root_id`.** `fly_connectome.gd` reads manifest ids
   straight into neuron-array offsets, so a 19-digit id lands out of range and *every* role tag
   silently resolves to nothing: no injection reaches the net and every read-out is zero.
   `build_pack.py` now writes `"id": <CSR row index>` and keeps the FlyWire id under `"root_id"`.
   **Packs built before this fix must be rebuilt or re-run through `--recal-from`,** which
   renumbers the ids as it copies. `verify_pack.py` now asserts this.
2. **`bias` is zero everywhere**, so with no external current the net sits at rest forever and
   the EPG ring has no self-sustaining bump at all.

`--recal-from` reads a built pack back and rewrites only the three numbers the CSR carries beside
the weights — global weight scale, per-neuron bias, tau — into a **new** directory, so v1 is never
touched and the 100 MB parquet is not re-read:

```
python build_pack.py --recal-from D:/ix64-models/hexy/ffbrain-flywire-v1 \
    --out D:/ix64-models/hexy/ffbrain-flywire-v1-cal1 \
    --wscale-mult 1.0 --epg-bias 3.0 --pen-bias -1.0
```

| flag | effect |
| --- | --- |
| `--wscale-mult` | multiplies every weight (the recurrent gain) |
| `--bias` | bias pedestal on every neuron |
| `--epg-bias` / `--pen-bias` / `--gf-bias` / `--lnv-bias` | pedestal on one role group only |
| `--tau-ms` | overrides tau for every neuron |

### After the wedge map (2026-09-16, v1 rebuilt in place)

Same probe, same adapter; only the wedge map changed. The `--recal-from` variants carry
`--epg-bias 3.0`.

| variant | wscale x | epg bias | coherence | drift (10 s) | d heading @ +0.5 rad/s, 4 s | escape | activity | p95 |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| **v1 (rebuilt, azimuth wedges)** | 1 | 0 | 0.000 rest / **0.086** turning | 0.000 | **-2.634** | fires once, flat never | 0.345-1.000, 2/8 at clamp | 9.9 ms |
| w1.0 | 1 | 3.0 | 0.047 | 0.083 | 0.000 | fires once, flat never | 0.625-1.000, 2/8 at clamp | 5.2 ms |
| w2.0 | 2 | 3.0 | **0.070** | 0.226 | 0.000 | fires once, flat never | 0.499-1.000, 2/8 at clamp | 5.1 ms |
| w0.5 | 0.5 | 3.0 | 0.044 | 0.066 | -0.003 | fires once, flat never | 0.619-1.000, 2/8 at clamp | 5.3 ms |

Toy-pack reference, for comparison: coherence 0.726, drift 0.0000, +1.865 rad.

**What changed.** The wedge means are no longer flat. Un-biased v1 now reads
`[2.76, 6.86, 7.14, 5.18, 8.00, 6.85, 8.00, 7.05]` — a real, contiguous modulation across
neighbouring wedges (normalised range 0.345-1.000, against the old near-flat 0.82-1.00) — and yaw
moves the heading at all for the first time (-2.63 rad, where every earlier variant read exactly
0.000). The ring finally has azimuthal structure.

**What did not.** Coherence is still 0.04-0.09. That is now clearly the **read-out**, not the
map: `fly_connectome.gd` computes `coherence = |sum wedge*e^{i*theta}| / sum wedge` on the raw
wedge means, with **no baseline subtraction**, and those means sit on a pedestal of 5-8 against
`V_CLAMP = 8`. Even a perfect bump on that pedestal cannot exceed roughly
`(max-min)/sum ~= 5/55 ~= 0.09` — exactly where the measurements land. `--epg-bias` makes it
strictly *worse* by raising the pedestal and pushing 2/8 wedges into the clamp, which is why
w1.0 and w0.5 score below the un-biased pack.

**What the adapter would need** (not changed here — `scripts/` is out of scope for this pass):

- subtract a baseline before the population vector — the per-wedge minimum, the mean, or a slow
  running mean per wedge — so `coherence` measures bump **contrast** rather than DC level:
  `x = sum (wedge[w] - base) cos(theta_w)`, `coherence = |vec| / sum (wedge - base)`;
- keep the wedge means off `V_CLAMP` (normalise by the clamp, or apply a soft saturation) so a
  saturated wedge does not flatten the vector;
- drive the shift with the new per-wedge P-EN tags `sensory_pen_{l,r}_w<k>`: a yaw should inject
  into wedge `w+1` on one side and `w-1` on the other, rather than into a whole hemisphere, which
  is what would make `d_heading` track the commanded rate instead of lurching.

**What the earlier sweep said (pre-wedge-map, kept for the record).** The escape and clock
read-outs calibrate at the pack level and work at the shipped scale (a 0 -> 0.4 loom over 300 ms
fires exactly once, a flat frame never fires, s-LNv/l-LNv means 2.0). The ring did not: with the
`(side, type, root_id)` binning all eight wedge means were nearly equal, the population vector
cancelled, and coherence stayed below 0.06 under every gain (wscale x 0.05 to x 10) — because
those eight bins were not a ring at all.

### Edge-class knobs (2026-09-16 sweep) — **shipped in `ffbrain-flywire-v1`**

The bias/wscale knobs above move the whole net. The ring needed the *classes*
moved against each other, so `--recal-from` now also scales edges selected by
(pre type, post type) out of the manifest. Rows in the CSR are **post**synaptic
and `indices` carry the **pre**synaptic row, so a class is a mask on those pairs.

| flag | edges | class |
| --- | --- | --- |
| `--epg-recur-mult` | 478 | EPG->EPG plus EPG->Delta7 (the forward arm of the EPG -> D7 -> EPG loop) |
| `--d7-mult` | 607 | every Delta7 **outgoing** edge — the ring's global inhibition, incl. the loop's return arm |
| `--pen-mult` | — | P-EN -> EPG, the shift drive |
| `--er-mult` | 3141 | ER ring neurons -> EPG, the biological gain control |
| `--ring-tau-ms` | 155 n | tau for EPG/PEN/PEG/Delta7 only |

All five are recorded in `config.json` under `recal`. Recal is ~1 s (no parquet).

**The sweep** (all from `ffbrain-flywire-v1-hot`, the pre-sweep v1; probe is the
extended `tests/test_connectome_realpack.gd`, which now runs **+0.25 rad/s x 4 s**
as well as +0.5 and prints the eight rest wedge means in the TABLE row):

| variant | er | recur | d7 | pen | tau | coh | drift | d0.25 | d0.5 | ratio | rest wedge means | p95 |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| **hot (before)** | 1 | 1 | 1 | 1 | — | 0.131 | 0.026 | 2.398 | 2.097 | 0.87 | 2.45 6.47 7.05 4.27 7.70 5.86 7.77 6.54 | 5.2 |
| s1 | 2.0 | 1 | 1 | 1 | — | 0.089 | 1.356 | 1.207 | 2.331 | 1.93 | 0.79 0.25 1.33 1.07 0.78 0.11 1.93 1.15 | 5.9 |
| s2 | 4.0 | 1 | 1 | 1 | — | 0.164 | 3.134 | -4.399 | 12.763 | -2.90 | 0.29 4.66 4.11 3.15 5.23 4.44 6.77 5.11 | 5.3 |
| s3 | 1 | 1 | 2.0 | 1 | — | 0.153 | 0.215 | 2.128 | 1.989 | 0.93 | 2.22 6.14 6.62 3.71 7.64 5.88 7.83 6.61 | 5.2 |
| s4 | 1 | 0.5 | 1 | 1 | — | 0.116 | 0.103 | 2.594 | 0.366 | 0.14 | 2.05 6.17 7.00 4.18 7.46 5.26 7.32 6.42 | 5.6 |
| s5 | 1.5 | 1 | 1 | 1 | — | 0.138 | 0.153 | 2.691 | 1.238 | 0.46 | 2.04 5.81 7.23 4.12 7.57 5.49 7.48 6.23 | 5.2 |
| s6 | 1.5 | 1 | 2.0 | 1 | — | 0.119 | 0.127 | 2.305 | 2.122 | 0.92 | 1.19 4.21 5.64 2.71 6.34 3.13 6.33 5.63 | 5.1 |
| s7 | 1.5 | 1.5 | 2.0 | 1 | — | 0.194 | 0.565 | 1.934 | 2.331 | 1.21 | 1.52 4.45 5.50 1.50 6.86 4.07 7.05 5.97 | 5.0 |
| s8 | 1.5 | 2.0 | 3.0 | 1 | — | 0.409 | 0.066 | 1.660 | 1.665 | 1.00 | 2.51 3.99 0.00 0.24 6.75 5.92 8.00 6.64 | 5.2 |
| s9 | 2.0 | 2.0 | 3.0 | 1 | — | 0.563 | 0.102 | 1.853 | 0.010 | 0.01 | 0.74 0.70 0.00 0.36 6.68 4.28 7.46 5.46 | 5.2 |
| **s10 (winner)** | **2.5** | **2.5** | **4.0** | 1 | — | **0.691** | **0.042** | **1.529** | **3.046** | **1.99** | 0.00 0.00 0.00 0.16 4.10 2.92 5.39 1.89 | 5.3 |
| s11 | 2.0 | 2.0 | 3.0 | 0.5 | — | 0.913 | 0.061 | 0.081 | 1.575 | 19.35 | 0.02 0 0 0 0 0.40 5.68 2.83 | 5.0 |
| s12 | 1.75 | 2.0 | 3.0 | 1 | 40 | 0.420 | 0.000 | 1.436 | 0.550 | 0.38 | 2.84 4.42 0.00 0.06 5.00 5.95 7.93 6.80 | 5.0 |
| s13 | 3.0 | 3.0 | 5.0 | 1 | — | 0.751 | 0.161 | 1.249 | 2.757 | 2.21 | 0 0 0 0 2.62 3.98 6.51 2.36 | 5.5 |
| s14 | 2.5 | 2.5 | 4.0 | 0.7 | — | 0.886 | 0.112 | 0.202 | 2.386 | 11.83 | 0.02 0 0 0 0 1.45 7.28 3.86 | 5.0 |
| s15 | 2.2 | 2.5 | 4.0 | 1 | — | 0.689 | 0.029 | 1.707 | 1.770 | 1.04 | 0 0 0 0.20 6.82 6.17 7.95 3.81 | 5.4 |
| s16 | 2.5 | 2.5 | 4.0 | 1 | 30 | 0.697 | 0.007 | 1.653 | 3.084 | 1.87 | 0 0 0 0.19 6.84 6.07 7.61 3.23 | 5.2 |
| s17 | 2.5 | 2.5 | 4.0 | 0.85 | — | 0.731 | 0.180 | 1.213 | 2.729 | 2.25 | 0 0 0 0.04 3.08 3.46 6.29 2.22 | 7.3 |
| s18 | 2.6 | 2.6 | 4.3 | 1 | — | 0.702 | 0.070 | 1.414 | 2.945 | 2.08 | 0 0 0 0.10 3.67 2.76 5.25 1.72 | 5.2 |

Escape is unchanged in **every** row: flat never fires, the 0 -> 0.4 / 300 ms ramp
fires exactly once at frame 7/18. The clock is unchanged (s-LNv/l-LNv mean 2.0).

**What the sweep says.**

- `--er-mult` alone is the level knob and nothing else: it drags every wedge mean
  down together (s1 puts all eight under 2) but leaves the profile scattered, so
  coherence *falls*. It is gain control, not a bump.
- `--d7-mult` alone barely moves anything (s3): the global inhibition cannot
  sharpen a profile the local recurrence is not already shaping.
- The bump appears only when **recurrence and inhibition rise together** at a
  lowered level — s8 is the first row over 0.4, and every row past it is a real,
  contiguous, single-peaked profile with a zero floor rather than a pedestal.
- `--pen-mult` below 1 is a trap (s11, s14, s17): it looks like the best
  coherence in the table, but that is a bump so narrow it has stopped moving —
  the 0.25 leg reads ~0.1 rad while the 0.5 leg reads 1.6-2.4, a ratio of 12-19.
  Leave the shift drive at 1.
- **Proportionality is the scarce property.** Only s10 (1.99), s18 (2.08) and
  s16 (1.87) land near the 1:2 the rate demands; the pre-sweep pack read 0.87,
  i.e. the same snap for both rates.

**Chosen: `--er-mult 2.5 --epg-recur-mult 2.5 --d7-mult 4.0`** (s10), written into
`ffbrain-flywire-v1` and re-verified (`VERIFY OK`, mean |row sum| 1.3075,
`sha256:37b0d550...`). The pre-sweep pack is kept as `ffbrain-flywire-v1-hot`.

Shipped v1 now reads: rest coherence **0.691** (was 0.131), drift over 10 s
**0.042 rad** (want < 0.5), +0.25 rad/s x 4 s -> **+1.53 rad**, +0.5 rad/s x 4 s
-> **+3.05 rad** (ratio **1.99**, and the reverse leg -3.08 is symmetric), rest
wedge means `[0, 0, 0, 0.16, 4.10, 2.92, 5.39, 1.89]`, nothing on `V_CLAMP`,
escape fires once / never, p95 **5.3 ms**.

**What is still off.** Both turn legs run ~1.5x the commanded angle (1.53 where
1.00 was asked, 3.05 where 2.00 was asked). That is a scale on `PEN_WEDGE_GAIN` /
`PEN_WEDGE_LEAD` in `scripts/brain/fly_connectome.gd`, not a pack number, and
`scripts/` was out of scope for this pass — `--pen-mult` cannot do it, because
below 1 it kills proportionality before it touches the gain (s11/s14/s17). Three
wedge means sit at exactly 0 at rest: the bump is narrower than the "0.3-0.5 x
V_CLAMP on every wedge" target, which asked for a raised floor the pack does not
have; raising it with `--bias`/`--epg-bias` re-creates the pedestal that flattened
coherence in the earlier sweep.

## Licence and citation

FlyWire connectome data and annotations are **CC-BY 4.0**. Cite:

- Dorkenwald S. et al. (2024) *Neuronal wiring diagram of an adult brain.* Nature — FlyWire v783.
- Schlegel P. et al. (2024) *Whole-brain annotation and multi-connectome cell typing of Drosophila.*
  Nature — flyconnectome annotation tables (CC-BY 4.0).
- Shiu P.K. et al. (2024) *A leaky integrate-and-fire computational model based on the connectome
  of the entire adult Drosophila brain.* Nature — the connectivity/excitatory table used here.
- Wolff T. & Rubin G.M. (2015); Turner-Evans D. et al. (2017) — the EB/PB wedge convention the
  derived map is checked against.

Derived pack `ffbrain-flywire-v1` inherits CC-BY 4.0; keep these attributions with any redistribution.
