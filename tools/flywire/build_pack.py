#!/usr/bin/env python3
"""Offline FlyWire v783 -> the Hexy brain pack (ffbrain-flywire-v2).

Runs on the build computer only, never on the phone. One command makes one
pack, and the same inputs give the same bytes:

  python tools/flywire/build_pack.py --out D:/ix64-work/hexy-build/pack/ffbrain-flywire-v2
  python tools/flywire/build_pack.py --dry-run     # selection counts only, writes nothing
  python tools/flywire/verify_pack.py <pack dir> [--v1 <v1 dir>] [--rebuild]

What it does, in order:
  1. BASE: the v1 selection, unchanged (central complex, mushroom body,
     escape, clock: 2078 cells), its edges, signs, normalisation, the 8-wedge
     EB azimuth map and the shipped ring calibration (CAL below, the s10 row of
     the 2026-09-16 sweep that v1 was rebuilt with). Verify those bytes first,
     then multiply incoming EPG weights by 0.03 and set EPG tau to 2000 ms.
     verify_pack.py checks that every other base value is unchanged.
  2. LINES (intent.md section 12, D26 to D31): the cells each of Hexy's six
     lines is read from, chosen by a written rule over what the tables say
     (LINES below). Cells the base lacks are APPENDED as rows 2078.. in
     annotation order. They LISTEN: every synapse into them from any pack cell
     is kept; their own synapses onto the base cells are not, so the base
     cell identities, signs and memberships stay the same.
     THE FOUR NEW LINES ARE READ-OUTS TODAY: nothing they do reaches the
     original 2078 cells. B4 deliberately keeps these readouts isolated;
     LINE_TO_BASE below is the one experimental switch
     that adds them, and it is OFF (off = today's bytes, tested by
     test_build_pack.py).
  3. A new cell is SIMULATED with the transmitter of the evidence that picked
     it (sim_transmitter below), never with a contradicting prediction: the
     octopamine and serotonin cells as those modulators, the NPF (hDeltaK)
     cells as the acetylcholine the same FISH names, the fly-odour PNs by their
     known_nt. The prediction (top_nt) stays in the manifest as nt_predicted,
     with nt_from naming the source of `nt`.
  4. The manifest tags every line cell `sensory_line_<word>` and
     `readout_line_<word>` and names its line; config.json writes each line's
     rule, evidence, weak points, cell ids and uncertain candidates; CREDITS.txt
     carries the FlyWire CC-BY 4.0 credit; SHA256SUMS holds every file's checksum.

Files are written with "\\n" line ends, json key order fixed and no time
stamp. THE SAME BYTES NEED THE SAME ENVIRONMENT: Python and every library
pinned in tools/flywire/requirements.txt (exact versions). The build checks
the running versions against that file and stops on any difference, so two
builds can never differ silently; `--unpinned` builds anyway and writes
"UNPINNED" into config.json, which changes the bytes on purpose.
`verify_pack.py --rebuild` rebuilds into a temp dir and compares SHA256SUMS.

CALIBRATION (stage "recal", kept from the v1 history):
  The raw FlyWire pack is a dead net: bias is zero everywhere, so with no
  external current every potential sits at zero, every rate is zero, and the
  EPG ring has no bump to hold. Calibration is therefore a PACK-LEVEL edit of
  the three numbers the CSR carries beside the weights -- the global weight
  scale, the per-neuron bias pedestal, and tau -- and not an edit of the
  adapter. `--recal-from` reads a built pack back, applies those edits and
  writes a new directory, so v1 is never touched and no parquet is re-read:

    python build_pack.py --recal-from D:/ix64-models/hexy/ffbrain-flywire-v1 \
        --out D:/ix64-models/hexy/ffbrain-flywire-v1-cal1 \
        --wscale-mult 4 --epg-bias 3.0 --pen-bias -1.0 --tau-ms 20

  --epg-bias lifts only the neurons the manifest tags as EPG wedges (the toy
  pack's EPG_BIAS 3.0 pedestal, which is what WIDENS the bump and lets it
  turn); --bias lifts everything; --gf-bias / --lnv-bias lift the escape and
  clock read-outs so their means can clear GF_THRESH / PDF_SCALE.
"""
import argparse, hashlib, importlib.metadata, itertools, json, os, re, struct, sys
import numpy as np
import pandas as pd
import pyarrow
import pyarrow.parquet as pq
import scipy
from scipy.cluster.hierarchy import fcluster, linkage
from scipy.spatial.distance import squareform

SRC = "D:/ix64-models/flywire"
OUT = "D:/ix64-work/hexy-build/pack/ffbrain-flywire-v2"
PACK_NAME = "ffbrain-flywire-v2"
ANN_FILE = "flywire_annotations_v783_Supplemental_file1_neuron_annotations.tsv"
CON_FILE = "flywire_v783_connectivity_shiu2024.parquet"
ANN = os.path.join(SRC, ANN_FILE)
CON = os.path.join(SRC, CON_FILE)
SEED = 8
MIN_SYN = 5
TAU_MS = 20.0
DT_MS = 16
FB_CAP = 240      # FB tangential neurons kept (stratified by layer)
KC_CAP = 500      # KCs kept (stratified by subtype)

MOD = {"dopamine": 1, "octopamine": 2, "serotonin": 3}
SIGN = {"acetylcholine": 1, "gaba": -1, "glutamate": -1}
# Every transmitter word known_nt uses that names a small-molecule transmitter
# (positive, or "<word>-negative"). Peptides (NPF, allatostatins, ...) are not
# in it: the pack has no peptide channel.
TX_WORDS = ("acetylcholine", "gaba", "glutamate", "dopamine", "octopamine", "serotonin",
            "tyramine", "histamine")

# THE ONE SWITCH for the new cells' synapses onto the 2078 original cells
# (build-order step B4). OFF: the four new lines are read-outs and the base is
# calibrated only at EPG destinations. ON (--line-to-base): those synapses enter
# base rows, signed by the new cell's simulated transmitter and scaled by the
# base wscale, UNCALIBRATED -- the ring calibration, Teach and Learn were tuned
# without them, so an ON pack is a B4 working pack, never one to ship as is.
LINE_TO_BASE = False

# B4 measured current calibration: real EPG rows, no output-angle correction.
# Keep all edges and their signs; reduce recurrent current at its destination.
B4_EPG_INPUT_SCALE = 0.03
B4_EPG_TAU_MS = 2000.0

# The build environment the bytes depend on (config.json records it, and
# numpy/pandas/scipy decide the wedge map and the float32 weights).
HERE = os.path.dirname(os.path.abspath(__file__))
REQUIREMENTS = os.path.join(HERE, "requirements.txt")

# The ring calibration v1 shipped with (README: "Edge-class knobs", row s10),
# applied here in the build instead of a second --recal-from pass. Same float
# operations in the same order as recal(), so the base block is v1's bytes.
CAL = {"wscale_mult": 1.0, "bias": 0.0, "epg_bias": 0.0, "pen_bias": 0.0,
       "gf_bias": 0.0, "lnv_bias": 0.0, "tau_ms": 0.0,
       "epg_recur_mult": 2.5, "d7_mult": 4.0, "pen_mult": 1.0, "er_mult": 2.5,
       "ring_tau_ms": 0.0}
# v1's weights.csr, which rows 0..2077 must reproduce (config.json of v1).
V1_SHA256 = "37b0d5500a3ce03fdb6c4cacbb90edef13dc833323a6466bd9a97ad9c47934d4"


def load_ann(path=None):
    a = pd.read_csv(path or ANN, sep="\t", dtype=str, usecols=[
        "root_id", "super_class", "cell_class", "cell_sub_class", "supertype",
        "cell_type", "hemibrain_type", "flow", "side", "top_nt", "top_nt_conf", "known_nt",
        "known_nt_source", "fru_dsx"])
    a = a.drop_duplicates("root_id").reset_index(drop=True)
    a["ct"] = a.cell_type.fillna("")
    a["hb"] = a.hemibrain_type.fillna("")
    a["name"] = a.ct.where(a.ct != "", a.hb)
    a["kn"] = a.known_nt.fillna("")
    a["kn_first"] = a.kn.map(lambda s: re.split(r"[;,]", s)[0].strip().lower())
    a["fru"] = a.fru_dsx.fillna("")
    a["kn_src"] = a.known_nt_source.fillna("")
    return a


def known_tx(kn):
    """known_nt -> (positive transmitters in the table's order, negated ones).
    "acetylcholine, NPF, gaba-negative" -> (["acetylcholine"], {"gaba"})."""
    pos, neg = [], set()
    for tok in re.split(r"[;,]", kn or ""):
        t = tok.strip().lower()
        if t.endswith("-negative"):
            if t[:-len("-negative")] in TX_WORDS:
                neg.add(t[:-len("-negative")])
        elif t in TX_WORDS and t not in pos:
            pos.append(t)
    return pos, neg


def sim_transmitter(word, kn, top_nt):
    """THE TRANSMITTER A NEW CELL IS SIMULATED WITH, and where it comes from.

    It agrees with the evidence that picked the cell, never with a prediction
    that contradicts it:
      arousal / calm: the line's own amine (octopamine / serotonin): the cell
        was picked for carrying it (known_nt, or the cell-type name);
      seeking (NPF, a peptide the pack cannot carry): the first transmitter
        known_nt names -- for every hDeltaK cell the FISH says acetylcholine;
      company (picked by the fru mark, not a transmitter): the first
        transmitter known_nt names, else the prediction top_nt.
    Returns (nt, nt_from), nt_from one of "known_nt", "type name", "top_nt".
    A transmitter known_nt names as negative is never returned."""
    pos, neg = known_tx(kn)
    if word in ("arousal", "calm"):
        nt = "octopamine" if word == "arousal" else "serotonin"
        frm = "known_nt" if nt in pos else "type name"
    else:
        sim = [t for t in pos if t in SIGN or t in MOD]
        if sim:
            nt, frm = sim[0], "known_nt"
        else:
            nt, frm = (top_nt if isinstance(top_nt, str) else ""), "top_nt"
    if nt in neg:
        raise SystemExit("a %s cell would be simulated with %s, which its known_nt negates (%s)"
                         % (word, nt, kn))
    return nt, frm


# -- THE SIX LINES (intent.md section 12, D26 to D31) --------------------------
#
# One entry per line, bottom to top. `take` is the written rule, evaluated over
# the annotation table; `base` names a group of the v1 selection instead. A
# cell already in the base keeps its base role and is never taken into a NEW
# line (the two Delta7 and two FB1H cells that a rule would also name are
# listed in config.json as excluded, with that reason). Each cell belongs to
# at most one line; ties go to the lower line.
LINES = [
    {"line": 1, "word": "reward", "chemical": "dopamine",
     "base": ("PAM", "PPL1"),
     "rule": "the memory centre's dopamine cells: every PAM and PPL1 cell of the base selection "
             "(cell types PAM01-PAM15, PPL101-PPL108; cell_class DAN)",
     "evidence": "cell type: PAM and PPL1 are the mushroom body's dopaminergic neuron clusters "
                 "(cell_class 'DAN' in the table); see counts.top_nt",
     "weak": "POOLED, NOT REWARD: the line's level is the mean rate of PAM and PPL1 together, and "
             "the two clusters carry reinforcement of OPPOSITE valence (PAM mostly appetitive, "
             "PPL1 mostly aversive; Aso et al. 2012, Liu et al. 2012), so punishment activity "
             "raises this level as much as reward activity does: it reads pooled dopaminergic "
             "activity, not reward strength (the PAM-against-PPL1 stimulus in line_probe.py and "
             "test_ffbrain_lines.gd measures it; FlySkillMemory's own signal is PAM minus PPL1, "
             "kept apart); a PAM cell whose predicted transmitter (top_nt) is not dopamine is kept "
             "by its type (see counts.top_nt) and, being a base cell, is simulated by v1's rule "
             "with that prediction (the base transmitter labels are unchanged)"},
    {"line": 2, "word": "seeking", "chemical": "NPF",
     "rule": "every cell whose known_nt names NPF (the word NPF, not sNPF)",
     "evidence": "known_nt, source Wolff et al. 2024 (EASI-FISH): all 31 are hDeltaK cells of the "
                 "fan-shaped body, labelled 'acetylcholine, allatostatin-a, allatostatin-c, NPF' and "
                 "negative for gaba, glutamate, dopamine, serotonin, tyramine and octopamine; the "
                 "pack simulates them with that acetylcholine (excitatory), nt_from known_nt",
     "weak": "WEAK. NPF is a peptide, not a transmitter label: the table names it only through "
             "known_nt, and only for one cell type (hDeltaK, 31 rows), by in-situ labelling of the "
             "type, not of each cell; the NPF is co-expressed with acetylcholine and two "
             "allatostatins, and the pack has no peptide channel, so the NPF itself is not "
             "simulated, only the cells' acetylcholine; the classic NPF cells tied to hunger and "
             "foraging (the large dorsal NPF neurons) carry no NPF mark in this table, so they are "
             "not in the line; top_nt predicts serotonin for 28 of the 31 and glutamate for one, "
             "which the same FISH contradicts: kept as nt_predicted, never simulated"},
    {"line": 3, "word": "arousal", "chemical": "octopamine",
     "rule": "every cell whose known_nt names octopamine first, or whose cell type is named OA-* "
             "(the Busch et al. 2009 octopaminergic/Tdc2 cell names) and whose known_nt names no "
             "other transmitter, that is not already a base cell",
     "evidence": "known_nt (literature transmitter) and cell-type names; every cell is simulated as "
                 "octopamine (a modulator, nt_from known_nt or type name); where top_nt also says "
                 "octopamine (counts.top_nt) two independent sources agree",
     "weak": "the predicted transmitter (top_nt) alone was NOT used: of the 216 cells it calls "
             "octopamine, 89 are R1-6 photoreceptors whose known_nt is histamine; EL (17) is taken "
             "by known_nt (immuno and FISH: octopamine, gaba-negative) though top_nt says gaba, and "
             "is simulated as octopamine; OA-ASM1-3 are predicted dopamine; UNCERTAIN, NOT IN THE "
             "LINE: OA-AL2b2 (4) carries an OA name but its known_nt is tyramine from an MCFO match "
             "the source itself marks unsure (Chiang et al. 2011), and later work questions its "
             "octopamine identity (Nat. Commun. 2024, doi 10.1038/s41467-024-45971-z), so it is listed under uncertain_candidates, kept out of the pack "
             "and out of the read-out"},
    {"line": 4, "word": "calm", "chemical": "serotonin",
     "rule": "every cell whose known_nt names serotonin first, or whose cell type is named for "
             "serotonin (5-HT*, CSD), that is not already a base cell",
     "evidence": "known_nt (literature transmitter) and cell-type names: TRANSMITTER IDENTITY only; "
                 "every cell is simulated as serotonin (a modulator, nt_from known_nt or type name); "
                 "where top_nt also says serotonin (counts.top_nt) two independent sources agree",
     "weak": "'CALM' IS THE OWNER'S LABEL FOR THIS LINE, NOT A MEASURED MEANING: the tables support "
             "that these cells are serotonergic, not that their pooled activity means calm -- "
             "serotonergic activation can also promote aggression and its effects depend on the "
             "downstream pathway (e.g. Alekseyenko et al. 2014), and no behaviour was validated "
             "here; the 18 base cells v1 labelled serotonin by top_nt (8 l-LNv, s-LNv_a, DN1a, 7 "
             "FB, one PEN_b) are predictions on clock and compass cells that known_nt does not "
             "confirm; they stay in their base groups and calm does not read them (the clock cells "
             "are another group, intent.md section 4); top_nt predicts dopamine for many of the "
             "chosen cells (the classifier conflates the two monoamines): kept as nt_predicted, "
             "never simulated"},
    {"line": 5, "word": "heading", "chemical": "acetylcholine",
     "base": ("EPG",),
     "rule": "the heading ring: the 51 EPG cells of the base selection, in their 8 wedges",
     "evidence": "cell type EPG; all 51 have top_nt acetylcholine; the wedges come from the wiring "
                 "(README: the wedge map)",
     "weak": "the wedge of each cell is inferred from connectivity, not annotated"},
    {"line": 6, "word": "company", "chemical": "fruitless",
     "rule": "every cell marked fru (or coexpress) in fru_dsx whose cell_class is ALPN and whose "
             "type is a projection neuron of glomerulus DA1, DL3, VA1v or VA1d",
     "evidence": "fru_dsx (the table's fruitless/doublesex mark) and the PN's glomerulus in its type "
                 "name. These four glomeruli are the fly-odour channels (Or67d and Or65a: the "
                 "pheromone cVA; Or47b; Or88a): the cells by which a fly senses other flies; each "
                 "cell is simulated with the transmitter its known_nt names (acetylcholine, or gaba "
                 "for VA1v_vPN)",
     "weak": "fruitless is a gene that marks cells, not a transmitter; the glomerulus-to-receptor "
             "map and 'fly odour' come from the literature (Couto et al. 2005; van der Goes van "
             "Naters & Carlson 2007; Kurtovic et al. 2007), not from these tables; FlyWire's brain "
             "is female and the fru mark is matched from fru clone images; 3254 cells carry a fru "
             "or coexpress mark and this line takes only these 44"},
]
LINE_WORDS = [ln["word"] for ln in LINES]


def line_masks(a, base_ids):
    """The new-cell rule of each line, as a boolean mask over the table rows.
    Lines named by a base group return None here (they are tagged in build)."""
    out = {}
    inb = a.root_id.isin(base_ids).values
    for ln in LINES:
        w = ln["word"]
        if "base" in ln:
            out[w] = None
            continue
        if w == "seeking":
            m = a.kn.str.contains(r"(?<![A-Za-z])NPF(?![A-Za-z])", regex=True).values
        elif w == "arousal":
            m = (a.kn_first == "octopamine").values | (match(a, r"OA-") & ~other_tx(a, "octopamine"))
        elif w == "calm":
            m = (a.kn_first == "serotonin").values | match(a, r"(5-HT|CSD$)")
        elif w == "company":
            m = (a.fru.isin(["fru", "coexpress"]).values
                 & (a.cell_class.fillna("") == "ALPN").values
                 & match(a, r"(DA1|DL3|VA1v|VA1d)_"))
        else:
            raise ValueError(w)
        out[w] = (m, m & inb)
    return out


def match(a, pat):
    return (a.ct.str.match(pat) | a.hb.str.match(pat)).values


def other_tx(a, own):
    """Rows whose known_nt names a transmitter other than `own` and not `own`."""
    def f(kn):
        pos, _neg = known_tx(kn)
        return bool(pos) and own not in pos
    return a.kn.map(f).values


def uncertain_candidates(a, base_ids):
    """Cells a line's NAME rule would take but its transmitter evidence does not
    support: kept out of the pack and out of the read-out, recorded here.
    Today: OA-* cells whose known_nt names another transmitter (OA-AL2b2,
    tyramine, an MCFO match marked unsure)."""
    out = {w: [] for w in LINE_WORDS}
    m = match(a, r"OA-") & other_tx(a, "octopamine") & ~a.root_id.isin(base_ids).values
    for i in np.flatnonzero(m):
        out["arousal"].append({
            "root_id": str(a.root_id.values[i]), "type": a.name.values[i],
            "known_nt": a.kn.values[i], "known_nt_source": a.kn_src.values[i],
            "top_nt": a.top_nt.values[i] if isinstance(a.top_nt.values[i], str) else "",
            "reason": "named OA-* but known_nt names %s, not octopamine; uncertain candidate, "
                      "not in the pack, not read" % ", ".join(known_tx(a.kn.values[i])[0])})
    return out


def kc_sub(name):
    if name.startswith("KCab"):
        return "KCab"
    if name.startswith("KCa") or name.startswith("KCapbp"):
        return "KCapbp"
    if name.startswith("KCg"):
        return "KCg"
    return "KCother"


def fb_layer(name):
    m = re.match(r"FB(\d)", name)
    return int(m.group(1)) if m else 0


PATS = {
    "EPG":    r"EPG",                      # EPG, EPGt
    "PEN":    r"PEN",                      # PEN_a(PEN1), PEN_b(PEN2)
    "PEG":    r"PEG$",
    "Delta7": r"Delta7",
    "ER":     r"ER\d",                     # ER1..ER6 ring neurons (excludes photoreceptor R7/R8)
    "FB":     r"FB\d",                     # FB1A..FB9x tangential
    "MBON":   r"MBON",
    "PAM":    r"PAM\d",
    "PPL1":   r"PPL1\d",
    "KC":     r"KC",
    "GF":     r"(Giant Fiber|^GF$)",
    "LPLC2":  r"LPLC2$",
    "LC4":    r"LC4$",
    "LC6":    r"LC6$",
    "DNp":    r"DNp(0[1-9]|1[01])$",
    "clock":  r"(s-LNv|l-LNv|LNd|DN1a|DN1p|DN3)",
}
REGION = {"EPG": "cx", "PEN": "cx", "PEG": "cx", "Delta7": "cx", "ER": "cx", "FB": "cx",
          "MBON": "mb", "PAM": "mb", "PPL1": "mb", "KC": "mb",
          "GF": "escape", "LPLC2": "escape", "LC4": "escape", "LC6": "escape", "DNp": "escape",
          "clock": "clock"}


def select(a, verbose=True):
    rng = np.random.RandomState(SEED)
    masks = {k: match(a, p) for k, p in PATS.items()}
    counts_raw = {k: int(v.sum()) for k, v in masks.items()}

    # --- FB tangential: stratified sample by layer number (1..9) down to FB_CAP ---
    fb_idx = np.flatnonzero(masks["FB"])
    if len(fb_idx) > FB_CAP:
        lay = np.array([fb_layer(n) for n in a.name.values[fb_idx]])
        layers = sorted(set(lay))
        per = max(1, FB_CAP // len(layers))
        keep = []
        for L in layers:
            cand = np.sort(fb_idx[lay == L])
            keep.extend(cand if len(cand) <= per else rng.choice(cand, per, replace=False))
        keep = np.sort(np.array(keep, dtype=np.int64))
        masks["FB"] = np.zeros(len(a), bool)
        masks["FB"][keep] = True

    # --- KC: stratified sample by subtype down to KC_CAP, deterministic ---
    kc_idx = np.flatnonzero(masks["KC"])
    subs = np.array([kc_sub(n) for n in a.name.values[kc_idx]])
    uniq = sorted(set(subs))
    per = KC_CAP // len(uniq)
    kc_keep = []
    for s in uniq:
        cand = np.sort(kc_idx[subs == s])
        kc_keep.extend(cand if len(cand) <= per else rng.choice(cand, per, replace=False))
    kc_keep = np.sort(np.array(kc_keep, dtype=np.int64))
    masks["KC"] = np.zeros(len(a), bool)
    masks["KC"][kc_keep] = True

    region = {}
    for grp in PATS:
        for i in np.flatnonzero(masks[grp]):
            region.setdefault(i, REGION[grp])   # cx > mb > escape > clock priority (dict order)

    idx = np.sort(np.array(sorted(region.keys()), dtype=np.int64))
    sel = a.iloc[idx].copy().reset_index(drop=True)
    sel["region"] = [region[i] for i in idx]
    sel["grp"] = ""
    for grp in PATS:
        gm = masks[grp][idx]
        sel.loc[gm & (sel.grp.values == ""), "grp"] = grp
    if verbose:
        print("group counts (raw match -> kept):")
        for k in PATS:
            print("  %-8s %6d -> %5d" % (k, counts_raw[k], int(masks[k].sum())))
        print("  region:", sel.region.value_counts().to_dict())
        print("  TOTAL SELECTED n =", len(sel))
    return sel



COLUMNAR = ("EPG", "PEN", "PEG", "Delta7")


def wedge_assign(sel, pre, post, conn, verbose=True):
    """Derive the 8-wedge EB AZIMUTH map for EPG / PEN / PEG from connectivity.

    The v783 annotation table carries NO protocerebral-bridge glomerulus: its
    `cell_type` / `hemibrain_type` for these cells are the bare strings `EPG`,
    `EPGt`, `PEN_a(PEN1)`, `PEN_b(PEN2)`, `PEG`, `Delta7` -- no `(PB08)_L2`
    suffix, no `_L4R5`, nothing (grep for "PB0" in the tsv returns 0 lines).
    So the azimuth has to come out of the wiring instead. See the README for
    the full derivation and its validation; in brief:

      1. symmetrised synapse counts among the columnar CX cells;
      2. EPG x (PEN,PEG,Delta7) partner vectors -> cosine similarity C.
         Two EPGs of the same glomerulus share their columnar partners, so C
         is high within a glomerulus/azimuth and low across;
      3. average-linkage clustering of (1-C) into 8 azimuth groups;
      4. the circular ORDER of those 8 groups from the Delta7 coupling
         M = G (P Q) G^T: Delta7 carries each glomerulus to the far side of
         the ring, so the true order is the cyclic permutation that maximises
         offset-4 coupling and minimises offset-1. The fitted order is
         validated by the offset profile being smooth and unimodal at 4;
      5. a continuous per-EPG angle = similarity-weighted circular mean of the
         group angles, then eight equal-count bins cut at the largest angular
         gap. Equal counts keep every wedge non-empty; the angle keeps
         ADJACENT WEDGES AT ADJACENT AZIMUTHS, which is the property the bump
         needs and which the old (side, type, root_id) sort did not have;
      6. PEN and PEG get the synapse-weighted circular mean of their EPG
         partners' angles, binned with the same edges.

    Returns (epg_wedge, other_wedge, info); neurons with no columnar partner
    at all are absent from both dicts and get no wedge tag.
    """
    grp = sel.grp.values
    n = len(sel)
    cxm = np.isin(grp, COLUMNAR)
    m = cxm[pre] & cxm[post]
    A = np.zeros((n, n), dtype=np.float64)
    np.add.at(A, (pre[m], post[m]), conn[m].astype(np.float64))
    S = A + A.T
    epg = np.flatnonzero(grp == "EPG")
    d7 = np.flatnonzero(grp == "Delta7")
    part = np.flatnonzero(cxm & (grp != "EPG"))
    if len(epg) < 8 or len(d7) == 0 or len(part) == 0:
        print("  wedge map: NOT ENOUGH columnar cells -- no wedge tags")
        return {}, {}, {"epg_total": len(epg), "epg_assigned": 0, "pen_peg_assigned": 0}

    F = S[np.ix_(epg, part)]
    norm = np.linalg.norm(F, axis=1)
    live = norm > 0
    Fn = F / np.maximum(norm, 1e-9)[:, None]
    C = Fn @ Fn.T
    np.fill_diagonal(C, 1.0)

    Z = linkage(squareform(np.clip(1.0 - C, 0, None), checks=False), "average")
    lab = fcluster(Z, 8, "maxclust") - 1

    P, Q = A[np.ix_(epg, d7)], A[np.ix_(d7, epg)]
    G = np.zeros((8, len(epg)))
    for g in range(8):
        k = lab == g
        if k.any():
            G[g, k] = 1.0 / k.sum()
    M = G @ (P @ Q) @ G.T

    best = None
    for p in itertools.permutations(range(1, 8)):     # 5040, fixes group 0 at rank 0
        o = (0,) + p
        sc = (sum(M[o[i], o[(i + 4) % 8]] for i in range(8))
              - sum(M[o[i], o[(i + 1) % 8]] for i in range(8)))
        if best is None or sc > best[0]:
            best = (sc, o)
    order = best[1]
    rank = {g: k for k, g in enumerate(order)}
    Mo = M[np.ix_(order, order)]
    Mo = Mo / max(Mo.sum(), 1e-9)
    prof = [float(np.mean([Mo[i, (i + k) % 8] for i in range(8)])) for k in range(8)]

    gth = np.array([2.0 * np.pi * rank[g] / 8.0 for g in range(8)])
    W = np.clip(C, 0, None).copy()
    np.fill_diagonal(W, 0.0)
    ang = np.arctan2(W @ np.sin(gth[lab]), W @ np.cos(gth[lab]))

    idx = np.argsort(ang)
    a = ang[idx]
    gaps = np.diff(np.concatenate([a, [a[0] + 2.0 * np.pi]]))
    idx = np.roll(idx, -(int(np.argmax(gaps)) + 1))
    epg_wedge, chunks = {}, np.array_split(idx, 8)
    for b, chunk in enumerate(chunks):
        for k in chunk:
            if live[k]:
                epg_wedge[int(epg[k])] = b
    edges = np.array([ang[c[0]] for c in chunks])

    def ang_to_wedge(t):
        return int(np.argmin((t - edges) % (2.0 * np.pi)))

    epg_ang = np.array([ang[k] for k in range(len(epg))])
    ok = np.array([int(epg[k]) in epg_wedge for k in range(len(epg))])
    other_wedge = {}
    for g in ("PEN", "PEG"):
        for i in np.flatnonzero(grp == g):
            w = S[i, epg][ok]
            if w.sum() <= 0:
                continue
            t = epg_ang[ok]
            other_wedge[int(i)] = ang_to_wedge(
                np.arctan2(float(np.sum(w * np.sin(t))), float(np.sum(w * np.cos(t)))))

    npen = int((grp == "PEN").sum()) + int((grp == "PEG").sum())
    info = {"order": list(order), "offset_profile": prof,
            "group_sizes": np.bincount(lab, minlength=8).tolist(),
            "epg_total": len(epg), "epg_assigned": len(epg_wedge),
            "pen_peg_total": npen, "pen_peg_assigned": len(other_wedge)}
    if verbose:
        print("  wedge map: azimuth group order %s, cluster sizes %s"
              % (list(order), info["group_sizes"]))
        print("  Delta7 circular offset profile (want unimodal peak at 4): %s"
              % ["%.4f" % v for v in prof])
        print("  EPG with a wedge: %d/%d (dropped %d); PEN+PEG: %d/%d (dropped %d)"
              % (len(epg_wedge), len(epg), len(epg) - len(epg_wedge),
                 len(other_wedge), npen, npen - len(other_wedge)))
    return epg_wedge, other_wedge, info


def roles(sel, epg_wedge=None, other_wedge=None):
    """Assign role tags. sel is already in final CSR row order."""
    tags = [[] for _ in range(len(sel))]
    name = sel.name.values
    side = sel.side.fillna("na").values
    grp = sel.grp.values
    nt = sel.top_nt.fillna("").values
    rid = sel.root_id.values

    def S(s):
        return "L" if s == "left" else ("R" if s == "right" else "C")

    epg_wedge = epg_wedge or {}
    other_wedge = other_wedge or {}

    # P-EN keeps its side tag (the adapter drives the two halves against each
    # other to turn) and ALSO gets a per-wedge side tag, so a later adapter can
    # shift the bump by azimuth instead of by hemisphere.
    for i in np.flatnonzero(grp == "PEN"):
        sd = "l" if S(side[i]) == "L" else "r"
        tags[i].append("sensory_pen_%s" % sd)
        w = other_wedge.get(int(i))
        if w is not None:
            tags[i].append("sensory_pen_%s_w%d" % (sd, w))

    # EPG -> 8 EB wedges by DERIVED AZIMUTH (wedge_assign; see README). Adjacent
    # wedge indices are adjacent azimuths, so the recurrence carries cosine
    # structure. EPGs with no columnar partner get no wedge tag at all.
    for i in np.flatnonzero(grp == "EPG"):
        w = epg_wedge.get(int(i))
        if w is not None:
            tags[i] += ["sensory_epg_w%d" % w, "readout_epg_w%d" % w]

    for i in np.flatnonzero(grp == "FB"):
        tags[i].append("sensory_fb%d" % (fb_layer(name[i]) % 8))

    for i in np.flatnonzero((grp == "LPLC2") | (grp == "LC4")):
        tags[i].append("sensory_lplc2")
    for i in np.flatnonzero(grp == "GF"):
        tags[i] += ["sensory_gf", "readout_gf"]
    for i in np.flatnonzero(grp == "PPL1"):
        tags[i] += ["sensory_ppl1", "readout_ppl1"]
    for i in np.flatnonzero(grp == "PAM"):
        tags[i] += ["sensory_pam", "readout_pam"]

    for i in np.flatnonzero(grp == "clock"):
        if name[i].startswith("s-LNv"):
            tags[i] += ["sensory_lnv", "readout_slnv"]
        elif name[i].startswith("l-LNv"):
            tags[i] += ["sensory_lnv", "readout_llnv"]

    kcs = np.flatnonzero(grp == "KC")
    for k, i in enumerate(kcs):
        tags[i].append("readout_kc")
        if k < 64:
            tags[i].append("sensory_kc_a")
        elif k < 64 + 192:
            tags[i].append("sensory_kc_b")

    # MBON polarity (Aso 2014 convention, see README)
    for i in np.flatnonzero(grp == "MBON"):
        if nt[i] == "glutamate":
            tags[i].append("readout_mbon_approach")
        elif nt[i] == "acetylcholine":
            tags[i].append("readout_mbon_avoid")

    for i in np.flatnonzero(sel.mod_class.values > 0):
        tags[i].append("modulator")
    return tags


def file_sha256(path):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def text_sha256_lf(path):
    """A text file's sha256 with CRLF folded to LF, so a git checkout's line
    ends (core.autocrlf) do not change the provenance."""
    return hashlib.sha256(open(path, "rb").read().replace(b"\r\n", b"\n")).hexdigest()


def read_pins(path=None):
    """requirements.txt -> {name: exact version}; the Python version is the
    comment line `# python==X.Y.Z` (pip cannot pin the interpreter)."""
    pins = {}
    for raw in open(path or REQUIREMENTS, encoding="ascii"):
        line = raw.strip()
        m = re.match(r"#\s*python==(\S+)$", line)
        if m:
            pins["python"] = m.group(1)
            continue
        line = line.split("#", 1)[0].strip()
        if not line:
            continue
        name, sep, ver = line.partition("==")
        if not sep:
            raise SystemExit("requirements.txt: %r is not pinned with ==" % line)
        pins[name.strip().lower()] = ver.strip()
    if "python" not in pins:
        raise SystemExit("requirements.txt names no '# python==X.Y.Z'")
    return pins


def environment(allow_unpinned=False):
    """The build environment, checked against requirements.txt. A difference
    stops the build (two builds must never differ silently); with
    allow_unpinned it is written into config.json as UNPINNED, which changes
    the pack's bytes on purpose."""
    pins = read_pins()
    have = {}
    for name in pins:
        if name == "python":
            have[name] = "%d.%d.%d" % sys.version_info[:3]
        else:
            try:
                have[name] = importlib.metadata.version(name)
            except importlib.metadata.PackageNotFoundError:
                have[name] = "(not installed)"
    diff = {k: {"pinned": pins[k], "running": have[k]} for k in pins if pins[k] != have[k]}
    if diff and not allow_unpinned:
        raise SystemExit("THE BUILD ENVIRONMENT IS NOT THE PINNED ONE (tools/flywire/requirements.txt): "
                         "%s. The same bytes need that environment: install it "
                         "(pip install -r tools/flywire/requirements.txt, Python %s), or pass "
                         "--unpinned to build a pack marked UNPINNED." % (diff, pins["python"]))
    rec = {"pinned_in": "tools/flywire/requirements.txt",
           "requirements_sha256_lf": text_sha256_lf(REQUIREMENTS),
           "versions": dict(sorted(have.items()))}
    if diff:
        rec["UNPINNED"] = diff
    return rec


def load_edges(ids, con=None):
    """Every edge with Connectivity >= MIN_SYN between two of `ids`, in the
    parquet's own order, as positions into `ids`."""
    pos = {int(r): k for k, r in enumerate(ids)}
    pf = pq.ParquetFile(con or CON)
    keep = []
    for batch in pf.iter_batches(batch_size=1_000_000,
                                 columns=["Presynaptic_ID", "Postsynaptic_ID", "Connectivity", "Excitatory"]):
        d = batch.to_pandas()
        d = d[d.Connectivity >= MIN_SYN]
        d = d[d.Presynaptic_ID.isin(pos) & d.Postsynaptic_ID.isin(pos)]
        if len(d):
            keep.append(d)
    e = pd.concat(keep, ignore_index=True)
    pre = e.Presynaptic_ID.map(pos).values.astype(np.int64)
    post = e.Postsynaptic_ID.map(pos).values.astype(np.int64)
    return pre, post, e.Connectivity.values.astype(np.int64), e.Excitatory.values


def signed(nt_of_pre, pre, excit):
    """v1's sign rule: the presynaptic cell's top_nt (acetylcholine +1, gaba and
    glutamate -1, a modulator 0 = the edge is dropped); the Excitatory column
    only when a cell has no top_nt at all."""
    sign_pre = np.array([SIGN.get(x, 0) for x in nt_of_pre], dtype=np.int32)
    has_nt = np.array([(x in SIGN) or (x in MOD) for x in nt_of_pre])
    sgn = sign_pre[pre].copy()
    fallback = ~has_nt[pre]
    sgn[fallback] = np.sign(excit[fallback]).astype(np.int32)
    return sgn, int(fallback.sum())


def to_csr(n, pre, post, data):
    order = np.lexsort((pre, post))
    post, pre, data = post[order], pre[order], data[order]
    indptr = np.zeros(n + 1, dtype=np.int64)
    np.add.at(indptr, post + 1, 1)
    indptr = np.cumsum(indptr).astype(np.int32)
    return indptr, pre.astype(np.int32), data


def csr_bytes(n, indptr, indices, data, tau, bias, mod):
    return b"".join([b"FFB1", struct.pack("<ii", int(n), int(len(data))),
                     indptr.astype("<i4").tobytes(), indices.astype("<i4").tobytes(),
                     data.astype("<f4").tobytes(), tau.astype("<f4").tobytes(),
                     bias.astype("<f4").tobytes(), mod.astype(np.uint8).tobytes()])


def calibrate(names, indptr, indices, data, verbose=True):
    """recal()'s edge-class knobs with CAL's values, in recal()'s order and
    with its float32 arithmetic, applied to the base block."""
    n = len(names)
    data = data * float(CAL["wscale_mult"])

    def is_t(pat):
        return np.array([bool(re.match(pat, t)) for t in names], dtype=bool)

    m_epg, m_pen, m_d7, m_er = is_t(r"EPG"), is_t(r"PEN"), is_t(r"Delta7"), is_t(r"ER")
    post_of = np.repeat(np.arange(n), np.diff(indptr.astype(np.int64)))
    pre_of = np.asarray(indices, dtype=np.int64)

    def scale(mask, mult, label):
        if mult == 1.0:
            return
        data[mask] = data[mask] * np.float32(mult)
        if verbose:
            print("  calibration %-10s %6d edges  w *= %.3f" % (label, int(mask.sum()), mult))

    scale((m_epg[pre_of] & m_epg[post_of]) | (m_epg[pre_of] & m_d7[post_of]), CAL["epg_recur_mult"], "EPG recur")
    scale(m_d7[pre_of], CAL["d7_mult"], "Delta7 out")
    scale(m_pen[pre_of] & m_epg[post_of], CAL["pen_mult"], "PEN->EPG")
    scale(m_er[pre_of] & m_epg[post_of], CAL["er_mult"], "ER->EPG")
    tau = np.full(n, TAU_MS, dtype=np.float32)
    bias = np.zeros(n, dtype=np.float32) + np.float32(CAL["bias"])
    return data, tau, bias


def choose_lines(a, sel, verbose=True):
    """Each line's cells. Returns (new rows of `a` to append, {word: info})."""
    base_ids = set(sel.root_id.values)
    masks = line_masks(a, base_ids)
    taken = {}                       # annotation row -> word (new cells)
    info = {}
    for ln in LINES:
        w = ln["word"]
        if masks[w] is None:
            info[w] = {"excluded_base": []}
            continue
        m, m_base = masks[w]
        info[w] = {"excluded_base": [
            {"root_id": str(a.root_id.values[i]), "type": a.name.values[i],
             "reason": "already a base cell (%s); it keeps its base role" %
                       sel.grp.values[np.flatnonzero(sel.root_id.values == a.root_id.values[i])[0]]}
            for i in np.flatnonzero(m_base)]}
        for i in np.flatnonzero(m & ~a.root_id.isin(base_ids).values):
            taken.setdefault(int(i), w)          # lines are visited bottom to top: ties go low
    unc = uncertain_candidates(a, base_ids)
    for w in LINE_WORDS:
        info[w]["uncertain_candidates"] = unc[w]
    new_idx = np.array(sorted(taken), dtype=np.int64)
    new = a.iloc[new_idx].copy().reset_index(drop=True)
    new["region"] = "line"
    new["grp"] = ["line_" + taken[int(i)] for i in new_idx]
    sim = [sim_transmitter(taken[int(i)], a.kn.values[i], a.top_nt.values[i]) for i in new_idx]
    new["sim_nt"] = [s[0] for s in sim]
    new["nt_from"] = [s[1] for s in sim]
    if verbose:
        print("line cells appended: %d" % len(new))
        for ln in LINES:
            if "base" not in ln:
                g = new[new.grp == "line_" + ln["word"]]
                pred = g.top_nt.fillna("").values
                print("  %-8s %4d new cells, %d named but already base, %d uncertain left out; "
                      "simulated as %s, %d against the prediction top_nt"
                      % (ln["word"], len(g), len(info[ln["word"]]["excluded_base"]),
                         len(unc[ln["word"]]), _hist(g.sim_nt.values),
                         int((pred != g.sim_nt.values).sum())))
    return new, info


def _hist(values):
    out = {}
    for v in values:
        k = str(v) if isinstance(v, str) and v != "" else "(none)"
        out[k] = out.get(k, 0) + 1
    return dict(sorted(out.items(), key=lambda kv: (-kv[1], kv[0])))


def _dump(obj):
    return (json.dumps(obj, indent=1, ensure_ascii=True) + "\n").encode("ascii")


CREDITS = """Hexy brain pack {name}

Derived from the FlyWire connectome, release v783, and its annotation tables.
Licence: Creative Commons Attribution 4.0 International (CC BY 4.0),
https://creativecommons.org/licenses/by/4.0/ . This derived pack is shared
under the same licence. Changes made: a subset of cells was selected, their
synapse counts were signed by predicted transmitter, scaled and calibrated,
and each cell was tagged with the roles and lines named in manifest.json and
config.json (rules in config.json, exporter tools/flywire/build_pack.py).

Credit the FlyWire Consortium and cite:
- Dorkenwald S. et al. (2024) Neuronal wiring diagram of an adult brain.
  Nature 634, 124-138. (FlyWire v783 connectome)
- Schlegel P. et al. (2024) Whole-brain annotation and multi-connectome cell
  typing of Drosophila. Nature 634, 139-152. (annotation table: cell types,
  known_nt, fru_dsx)
- Eckstein N. et al. (2024) Neurotransmitter classification from electron
  microscopy images at synaptic sites in Drosophila melanogaster. Cell 187,
  2574-2594. (top_nt, the predicted transmitter)
- Shiu P.K. et al. (2024) A Drosophila computational brain model reveals
  sensorimotor processing. Nature 634, 210-219. (connectivity table)
- Wolff T. & Rubin G.M. (2015); Turner-Evans D.B. et al. (2017): the EB/PB
  wedge convention the derived heading wedges are checked against.
Line rules also lean on: Busch S. et al. (2009) (OA-* cell names); Couto A.
et al. (2005), van der Goes van Naters W. & Carlson J.R. (2007), Kurtovic A.
et al. (2007) (the fly-odour glomeruli); Wolff T. et al. (2024) (the hDeltaK
NPF label, through the table's known_nt).

Input files (sha256 in config.json, provenance.inputs):
- {ann}
- {con}
"""


def build(sel, a, out=None, verbose=True, line_to_base=None, env=None):
    out = out or OUT
    line_to_base = LINE_TO_BASE if line_to_base is None else bool(line_to_base)
    env = env if env is not None else environment()
    nb = len(sel)
    sel = sel.copy()
    new, line_info = choose_lines(a, sel, verbose)
    allc = pd.concat([sel, new], ignore_index=True)
    n = len(allc)
    # THE TRANSMITTER EACH CELL IS SIMULATED WITH: the base keeps v1's rule
    # (top_nt); a new cell takes the evidence that picked it (sim_transmitter).
    nt = allc.top_nt.fillna("").values.astype(object)
    nt[nb:] = new.sim_nt.values
    nt_from = np.array(["top_nt"] * nb + list(new.nt_from.values), dtype=object)
    allc["mod_class"] = np.array([MOD.get(x, 0) for x in nt], dtype=np.uint8)
    sel["mod_class"] = allc.mod_class.values[:nb]
    names = np.array([x or "unknown" for x in allc.name.values])

    pre, post, conn, excit = load_edges(allc.root_id.astype(np.int64).values)
    if verbose:
        print("edges among all %d cells with Connectivity>=%d: %d" % (n, MIN_SYN, len(pre)))

    # -- 1. THE BASE BLOCK: v1, exactly -----------------------------------------
    bm = (pre < nb) & (post < nb)
    bpre, bpost, bconn, bexc = pre[bm], post[bm], conn[bm], excit[bm]
    epg_wedge, other_wedge, wedge_info = wedge_assign(sel, bpre, bpost, bconn, verbose)
    sgn, nfall = signed(nt[:nb], bpre, bexc)
    m = sgn != 0
    raw = sgn[m] * bconn[m].astype(np.float64)
    rowsum = np.zeros(nb)
    np.add.at(rowsum, bpost[m], np.abs(raw))
    wscale = 1.0 / rowsum.mean()
    data_b = (raw * wscale).astype(np.float32)
    indptr_b, indices_b, data_b = to_csr(nb, bpre[m], bpost[m], data_b)
    data_b, tau_b, bias_b = calibrate(names[:nb], indptr_b, indices_b, data_b, verbose)
    base_blob = csr_bytes(nb, indptr_b, indices_b, data_b, tau_b, bias_b, sel.mod_class.values)
    base_sha = hashlib.sha256(base_blob).hexdigest()
    if verbose:
        print("base: n=%d nnz=%d wscale=%.8g (Excitatory fallback %d) sha256=%s"
              % (nb, len(data_b), wscale, nfall, base_sha))
    if base_sha != V1_SHA256:
        raise SystemExit("BASE BLOCK IS NOT v1: %s != %s -- the inputs or the exporter changed"
                         % (base_sha, V1_SHA256))

    # -- 1b. THE NEW CELLS' SYNAPSES ONTO THE BASE: the switch (B4) -------------
    lb = (pre >= nb) & (post < nb)
    lbpre, lbpost, lbconn = pre[lb], post[lb], conn[lb]
    lbsgn, _ = signed(nt, lbpre, excit[lb])
    lbm = lbsgn != 0
    l2b = {"switch": "LINE_TO_BASE in tools/flywire/build_pack.py (--line-to-base)",
           "on": line_to_base,
           "pairs": int(lb.sum()), "synapses": int(lbconn.sum()),
           "fast_pairs": int(lbm.sum()), "fast_synapses": int(lbconn[lbm].sum()),
           "modulatory_pairs": int((~lbm).sum()),
           "statement": "THE FOUR NEW LINES (seeking, arousal, calm, company) ARE READ-OUTS TODAY: "
                        "their cells listen to the pack, but none of their synapses onto the 2078 "
                        "original cells is in the pack, so nothing they do reaches the ring, escape, "
                        "clock, Teach or Learn, and driving them cannot act on the original brain. "
                        "B4 keeps this switch OFF: these are sensed-act readouts, not feedback to the "
                        "base. The base transmitter defects and modulatory dynamics need separate work."}
    if line_to_base:
        l2b["statement"] = ("SWITCH ON (a B4 working pack, not one to ship): the fast synapses of the "
                            "new cells onto the 2078 original cells are written into the base rows, "
                            "signed by the new cell's simulated transmitter and scaled by the base "
                            "wscale, UNCALIBRATED; the base is no longer v1")
        bpost_of = np.repeat(np.arange(nb), np.diff(indptr_b.astype(np.int64)))
        xdata = (lbsgn[lbm] * lbconn[lbm].astype(np.float64) * wscale).astype(np.float32)
        indptr_b, indices_b, data_b = to_csr(
            nb, np.concatenate([indices_b.astype(np.int64), lbpre[lbm]]),
            np.concatenate([bpost_of, lbpost[lbm]]),
            np.concatenate([data_b, xdata]).astype(np.float32))
        base_sha = hashlib.sha256(csr_bytes(nb, indptr_b, indices_b, data_b, tau_b, bias_b,
                                            sel.mod_class.values)).hexdigest()
    if verbose:
        print("line->base: %d pairs (%d synapses), %d fast (%d synapses), %d modulatory: %s"
              % (l2b["pairs"], l2b["synapses"], l2b["fast_pairs"], l2b["fast_synapses"],
                 l2b["modulatory_pairs"], "WRITTEN (switch on)" if line_to_base else "left out"))

    # -- 2. THE LINE BLOCK: new cells listen to every pack cell ------------------
    into_line = post >= nb
    dropped = l2b["modulatory_pairs"] if line_to_base else l2b["pairs"]
    lpre, lpost, lconn, lexc = pre[into_line], post[into_line], conn[into_line], excit[into_line]
    lsgn, lfall = signed(nt, lpre, lexc)
    lm = lsgn != 0
    lraw = lsgn[lm] * lconn[lm].astype(np.float64)
    lrows = np.zeros(n - nb)
    np.add.at(lrows, lpost[lm] - nb, np.abs(lraw))
    wscale_line = 1.0 / lrows.mean()
    ldata = (lraw * wscale_line).astype(np.float32)
    lindptr, lindices, ldata = to_csr(n - nb, lpre[lm], lpost[lm] - nb, ldata)
    if verbose:
        print("line block: %d rows, %d edges in (%d modulatory dropped, %d Excitatory fallback), "
              "%d line->base edges left out, wscale_line=%.8g, rows with no input: %d"
              % (n - nb, int(lm.sum()), int((~lm).sum()), lfall, dropped, wscale_line,
                 int((np.diff(lindptr) == 0).sum())))

    indptr = np.concatenate([indptr_b, lindptr[1:] + indptr_b[-1]]).astype(np.int32)
    indices = np.concatenate([indices_b, lindices]).astype(np.int32)
    data = np.concatenate([data_b, ldata]).astype(np.float32)
    tau = np.concatenate([tau_b, np.full(n - nb, TAU_MS, dtype=np.float32)])
    bias = np.concatenate([bias_b, np.zeros(n - nb, dtype=np.float32)])
    # The original base was verified above, before this explicit calibration.
    epg_ids = sorted(epg_wedge)
    epg_edges = 0
    for j in epg_ids:
        lo, hi = int(indptr[j]), int(indptr[j + 1])
        data[lo:hi] = (data[lo:hi].astype(np.float64) * B4_EPG_INPUT_SCALE).astype(np.float32)
        tau[j] = B4_EPG_TAU_MS
        epg_edges += hi - lo
    base_sha = hashlib.sha256(csr_bytes(nb, indptr[:nb + 1], indices[:indptr[nb]],
        data[:indptr[nb]], tau[:nb], bias[:nb], allc.mod_class.values[:nb])).hexdigest()
    blob = csr_bytes(n, indptr, indices, data, tau, bias, allc.mod_class.values)
    nnz = len(data)

    # -- 3. TAGS, LINES, MANIFEST ------------------------------------------------
    tags = roles(sel, epg_wedge, other_wedge) + [[] for _ in range(n - nb)]
    for i in range(nb, n):
        if allc.mod_class.values[i] > 0:
            tags[i].append("modulator")
    line_of = {}
    for ln in LINES:
        w = ln["word"]
        if "base" in ln:
            rows = [i for i in range(nb) if sel.grp.values[i] in ln["base"]]
            if w == "heading":
                rows = [i for i in rows if int(i) in epg_wedge]
        else:
            rows = [i for i in range(nb, n) if allc.grp.values[i] == "line_" + w]
        for i in rows:
            assert i not in line_of, "cell %d in two lines" % i
            line_of[i] = w
            tags[i] += ["sensory_line_%s" % w, "readout_line_%s" % w]

    def side(s):
        return "L" if s == "left" else ("R" if s == "right" else "C")

    man = []
    for i in range(n):
        e = {"id": i,
             "root_id": str(allc.root_id.values[i]),
             "type": names[i],
             "region": allc.region.values[i],
             "side": side(allc.side.values[i]),
             "nt": nt[i],
             "role": tags[i]}
        if i in line_of:
            e["line"] = line_of[i]
        if i >= nb:
            # a new cell: `nt` is what it is simulated with, nt_from says from
            # which evidence, nt_predicted is the classifier's guess (top_nt)
            e["nt_from"] = nt_from[i]
            e["nt_predicted"] = (allc.top_nt.values[i] if isinstance(allc.top_nt.values[i], str) else "")
        man.append(e)

    lines_cfg = []
    for ln in LINES:
        w = ln["word"]
        rows = sorted(i for i, x in line_of.items() if x == w)
        lines_cfg.append({
            "line": ln["line"], "word": w, "chemical": ln["chemical"],
            "sensory": "sensory_line_%s" % w, "readout": "readout_line_%s" % w,
            "rule": ln["rule"], "evidence": ln["evidence"], "weak": ln["weak"],
            "count": len(rows),
            "counts": {"type": _hist(names[rows]), "top_nt": _hist(allc.top_nt.values[rows]),
                       "known_nt_first": _hist(allc.kn_first.values[rows]),
                       "nt_simulated": _hist(nt[rows]), "nt_from": _hist(nt_from[rows]),
                       "nt_against_prediction": int(sum(1 for i in rows if nt[i] != (
                           allc.top_nt.values[i] if isinstance(allc.top_nt.values[i], str) else ""))),
                       "side": _hist([side(s) for s in allc.side.values[rows]]),
                       "in_base": int(sum(1 for i in rows if i < nb)),
                       "with_input": int(sum(1 for i in rows if indptr[i + 1] > indptr[i]))},
            "excluded_base": line_info[w]["excluded_base"],
            "uncertain_candidates": line_info[w]["uncertain_candidates"],
            "acts_on_base": bool(w in ("reward", "heading") or line_to_base),
            "ids": rows,
            "root_ids": [str(allc.root_id.values[i]) for i in rows]})

    h = hashlib.sha256(blob).hexdigest()
    script = os.path.abspath(__file__)
    cfg = {
        "version": 2,
        "name": PACK_NAME,
        "n": int(n), "nnz": int(nnz),
        "wscale": float(wscale),
        "dt_ms": DT_MS,
        "hash": "sha256:" + h,
        "source": "FlyWire v783 (Dorkenwald et al. 2024; Shiu et al. 2024 connectivity table; "
                  "flyconnectome annotations CC-BY 4.0)",
        "licence": "CC-BY-4.0 (FlyWire data and annotations; this derived pack is shared under the "
                   "same licence; credit and citations in CREDITS.txt)",
        "seed": SEED,
        "wedge_map": wedge_info,
        "recal": CAL,
        "base": {"from": "ffbrain-flywire-v1", "rows": [0, nb - 1], "n": nb, "nnz": int(len(data_b)),
                 "sha256": base_sha, "is_v1": False, "uncalibrated_sha256": V1_SHA256,
                 "rule": "v1 verified before B4 calibration; the 51 EPG rows keep their edges and signs, "
                         "incoming weights multiplied by 0.03 and tau 20 -> 2000 ms; other rows unchanged "
                         "unless line_to_base is explicitly enabled"},
        "heading_drive": {"incoming_scale": B4_EPG_INPUT_SCALE, "tau_ms": B4_EPG_TAU_MS,
                          "cells": epg_ids, "edges": epg_edges, "pedestal": 2.0, "cosine": 2.0,
                          "tonic_without_compass": 0.0,
                          "rule": "externally driven EPG ring, no autonomous tonic; compass current "
                                  "2*(1 + cos(wedge-bearing)); pedestal equals cosine amplitude, "
                                  "the minimum that keeps compass current nonnegative; "
                                  "heading remains the cell population vector; "
                                  "the slow cell integration is a numerical calibration, not a measured biological tau"},
        "line_block": {"rows": [nb, n - 1], "n": int(n - nb), "nnz": int(lm.sum()),
                       "wscale": float(wscale_line),
                       "edges_line_to_base_left_out": dropped,
                       "rule": "the cells appended for the lines LISTEN: every edge with Connectivity "
                               ">= %d into them from any pack cell is kept, signed by the presynaptic "
                               "cell's simulated transmitter (a base cell: top_nt, as in v1; a new "
                               "cell: its manifest nt, see nt_from) with modulators dropped, and "
                               "scaled so the mean |row sum| over these rows is 1 (the base's own "
                               "rule, applied to this block); tau %.0f ms, bias 0; their edges onto "
                               "base cells: see line_to_base" % (MIN_SYN, TAU_MS)},
        "line_to_base": l2b,
        "transmitters": {
            "rule": "a base cell is simulated with its predicted transmitter top_nt (v1's rule, "
                    "unchanged); a NEW cell with the transmitter of the evidence that picked it "
                    "(manifest nt, nt_from 'known_nt' or 'type name'; 'top_nt' only where no "
                    "evidence names one), never with a prediction that contradicts it, and never "
                    "with a transmitter its known_nt negates; the prediction stays in the manifest "
                    "as nt_predicted",
            "acetylcholine": "+1", "gaba": "-1", "glutamate": "-1",
            "dopamine, octopamine, serotonin": "modulator (mod_class 1, 2, 3): its synapses are "
                                               "not in the CSR",
            "peptides": "not simulated (NPF, allatostatins: the pack has no peptide channel)"},
        "lines": lines_cfg,
        "provenance": {
            "exporter": "tools/flywire/build_pack.py",
            "exporter_sha256_lf": text_sha256_lf(script),
            "command": "python tools/flywire/build_pack.py --out <dir>" + (
                " --line-to-base" if line_to_base else ""),
            "inputs": [{"file": f, "bytes": os.path.getsize(os.path.join(SRC, f)),
                        "sha256": file_sha256(os.path.join(SRC, f))} for f in (ANN_FILE, CON_FILE)],
            "min_syn": MIN_SYN, "fb_cap": FB_CAP, "kc_cap": KC_CAP,
            "built_with": env,
            "deterministic": "no time stamp; json key order fixed; LF line ends; the base block is "
                             "checked against v1's sha256 on every build; THE SAME BYTES NEED THE "
                             "PINNED ENVIRONMENT (tools/flywire/requirements.txt, exact versions, "
                             "checked by the build, which stops on any difference)"},
    }

    os.makedirs(out, exist_ok=True)
    files = {"weights.csr": blob, "manifest.json": _dump(man), "config.json": _dump(cfg),
             "CREDITS.txt": CREDITS.format(name=PACK_NAME, ann=ANN_FILE, con=CON_FILE).encode("ascii")}
    for f, b in files.items():
        with open(os.path.join(out, f), "wb") as fh:
            fh.write(b)
    sums = "".join("%s  %s\n" % (hashlib.sha256(files[f]).hexdigest(), f) for f in sorted(files))
    with open(os.path.join(out, "SHA256SUMS"), "wb") as fh:
        fh.write(sums.encode("ascii"))
    if verbose:
        total = sum(len(b) for b in files.values()) + len(sums)
        print("wrote %s: n=%d nnz=%d, %d bytes in all" % (out, n, nnz, total))
        for f in sorted(files):
            print("  %-14s %8d bytes" % (f, len(files[f])))
        for lc in lines_cfg:
            print("  line %d %-8s %-13s %4d cells  %s" % (lc["line"], lc["word"], lc["chemical"],
                                                         lc["count"], lc["counts"]["type"]))
    return out


def read_csr(path):
    """Parse the FFB1 binary back into its seven arrays. The exact inverse of
    the writer in build(), and the same layout fly_connectome_ref.gd parses."""
    b = open(path, "rb").read()
    assert b[:4] == b"FFB1", "bad magic in %s" % path
    n, nnz = struct.unpack_from("<ii", b, 4)
    o = 12
    indptr = np.frombuffer(b, "<i4", n + 1, o); o += 4 * (n + 1)
    indices = np.frombuffer(b, "<i4", nnz, o); o += 4 * nnz
    data = np.frombuffer(b, "<f4", nnz, o); o += 4 * nnz
    tau = np.frombuffer(b, "<f4", n, o); o += 4 * n
    bias = np.frombuffer(b, "<f4", n, o); o += 4 * n
    mod = np.frombuffer(b, np.uint8, n, o)
    return n, nnz, indptr, indices, data.copy(), tau.copy(), bias.copy(), mod


def write_csr(path, n, indptr, indices, data, tau, bias, mod):
    with open(path, "wb") as f:
        f.write(b"FFB1")
        f.write(struct.pack("<ii", int(n), int(len(data))))
        f.write(indptr.astype("<i4").tobytes())
        f.write(indices.astype("<i4").tobytes())
        f.write(data.astype("<f4").tobytes())
        f.write(tau.astype("<f4").tobytes())
        f.write(bias.astype("<f4").tobytes())
        f.write(mod.astype(np.uint8).tobytes())
    return hashlib.sha256(open(path, "rb").read()).hexdigest()


def recal(args):
    src, out = args.recal_from, args.out
    assert out and os.path.abspath(out) != os.path.abspath(src), "--out must differ from --recal-from"
    n, nnz, indptr, indices, data, tau, bias, mod = read_csr(os.path.join(src, "weights.csr"))
    man = json.load(open(os.path.join(src, "manifest.json")))
    cfg = json.load(open(os.path.join(src, "config.json")))

    def tagged(prefix):
        return np.array([i for i, e in enumerate(man)
                         if any(str(r).startswith(prefix) for r in e.get("role", []))], dtype=np.int64)

    data = data * float(args.wscale_mult)
    if args.tau_ms:
        tau = np.full(n, float(args.tau_ms), dtype=np.float32)

    # -- EDGE-CLASS KNOBS ----------------------------------------------------
    # Rows are POSTsynaptic (see build(): indptr is built on `post`, indices
    # carry `pre`), so an edge class is a (pre type, post type) pair and is
    # selected by masking `indices` (pre) inside the row span of each post.
    ctype = np.array([str(e.get("type", "")) for e in man])

    def is_t(pat):
        return np.array([bool(re.match(pat, t)) for t in ctype], dtype=bool)

    m_epg = is_t(r"EPG")
    m_pen = is_t(r"PEN")
    m_peg = is_t(r"PEG")
    m_d7 = is_t(r"Delta7")
    m_er = is_t(r"ER")
    post_of = np.repeat(np.arange(n), np.diff(indptr.astype(np.int64)))
    pre_of = np.asarray(indices, dtype=np.int64)

    def scale(mask, mult, label):
        if mult == 1.0:
            return
        k = int(mask.sum())
        data[mask] = data[mask] * np.float32(mult)
        print("  %-18s %6d edges  w *= %.3f" % (label, k, mult))

    # EPG recurrence: the EPG->EPG self-excitation plus the forward arm of the
    # EPG -> Delta7 -> EPG loop. (The return arm is Delta7 outgoing = --d7-mult.)
    scale((m_epg[pre_of] & m_epg[post_of]) | (m_epg[pre_of] & m_d7[post_of]),
          args.epg_recur_mult, "EPG recur")
    # Delta7 outgoing: the ring's global inhibition.
    scale(m_d7[pre_of], args.d7_mult, "Delta7 out")
    # P-EN -> EPG: the shift drive.
    scale(m_pen[pre_of] & m_epg[post_of], args.pen_mult, "PEN->EPG")
    # ER ring neurons -> EPG: the biological gain control.
    scale(m_er[pre_of] & m_epg[post_of], args.er_mult, "ER->EPG")

    if args.ring_tau_ms:
        ring = m_epg | m_pen | m_peg | m_d7
        tau = tau.copy()
        tau[ring] = np.float32(args.ring_tau_ms)
        print("  ring tau           %6d neurons tau = %.1f ms" % (int(ring.sum()), args.ring_tau_ms))
    bias = bias + np.float32(args.bias)
    for prefix, val in (("sensory_epg_w", args.epg_bias), ("sensory_pen_", args.pen_bias),
                        ("readout_gf", args.gf_bias), ("sensory_lnv", args.lnv_bias)):
        if val:
            idx = tagged(prefix)
            bias[idx] = bias[idx] + np.float32(val)
            print("  %-16s %4d neurons  bias += %+.3f" % (prefix, len(idx), val))

    os.makedirs(out, exist_ok=True)
    h = write_csr(os.path.join(out, "weights.csr"), n, indptr, indices, data, tau, bias, mod)
    # Renumber `id` to the CSR row index (the manifest array is already in row
    # order). Packs built before this fix carry the FlyWire root_id there, which
    # the adapter cannot use -- see the note in build().
    man = [dict(e, id=i, root_id=e.get("root_id", e.get("id"))) for i, e in enumerate(man)]
    json.dump(man, open(os.path.join(out, "manifest.json"), "w"), indent=1)
    cfg = dict(cfg)
    cfg.update({"hash": "sha256:" + h,
                "wscale": cfg.get("wscale", 1.0) * float(args.wscale_mult),
                "dt_ms": DT_MS,
                "recal_from": os.path.basename(os.path.abspath(src)),
                "recal": {"wscale_mult": args.wscale_mult, "bias": args.bias,
                          "epg_bias": args.epg_bias, "pen_bias": args.pen_bias,
                          "gf_bias": args.gf_bias, "lnv_bias": args.lnv_bias,
                          "tau_ms": args.tau_ms,
                          "epg_recur_mult": args.epg_recur_mult, "d7_mult": args.d7_mult,
                          "pen_mult": args.pen_mult, "er_mult": args.er_mult,
                          "ring_tau_ms": args.ring_tau_ms}})
    json.dump(cfg, open(os.path.join(out, "config.json"), "w"), indent=1)
    rs = np.zeros(n)
    np.add.at(rs, np.repeat(np.arange(n), np.diff(indptr)), np.abs(data))
    print("wrote %s: n=%d nnz=%d mean |row sum| = %.4f" % (out, n, len(data), rs.mean()))


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--dry-run", action="store_true")
    ap.add_argument("--recal-from", default="", help="an existing pack dir to recalibrate (v1 history)")
    ap.add_argument("--out", default="", help="destination dir (build, or --recal-from)")
    ap.add_argument("--wscale-mult", type=float, default=1.0, help="multiply every weight")
    ap.add_argument("--bias", type=float, default=0.0, help="bias pedestal, every neuron")
    ap.add_argument("--epg-bias", type=float, default=0.0, help="bias pedestal, EPG wedges only")
    ap.add_argument("--pen-bias", type=float, default=0.0, help="bias pedestal, P-EN only")
    ap.add_argument("--gf-bias", type=float, default=0.0, help="bias pedestal, giant fibre only")
    ap.add_argument("--lnv-bias", type=float, default=0.0, help="bias pedestal, lateral neurons only")
    ap.add_argument("--tau-ms", type=float, default=0.0, help="override tau for every neuron")
    ap.add_argument("--epg-recur-mult", type=float, default=1.0,
                    help="scale EPG->EPG and EPG->Delta7 (the recurrent loop's forward arm)")
    ap.add_argument("--d7-mult", type=float, default=1.0,
                    help="scale every Delta7 outgoing edge (the ring's global inhibition)")
    ap.add_argument("--pen-mult", type=float, default=1.0, help="scale PEN->EPG (the shift drive)")
    ap.add_argument("--er-mult", type=float, default=1.0,
                    help="scale ER->EPG (the biological gain control)")
    ap.add_argument("--ring-tau-ms", type=float, default=0.0,
                    help="override tau for EPG/PEN/PEG/Delta7 only")
    ap.add_argument("--line-to-base", action="store_true",
                    help="THE B4 SWITCH (LINE_TO_BASE): also write the new cells' synapses onto the "
                         "2078 original cells, uncalibrated. Off by default: off is the shipped pack")
    ap.add_argument("--unpinned", action="store_true",
                    help="build outside the pinned environment (requirements.txt); config.json "
                         "then says UNPINNED, so the bytes differ on purpose")
    args = ap.parse_args()
    if args.recal_from:
        recal(args)
        return
    env = environment(allow_unpinned=args.unpinned)
    a = load_ann()
    sel = select(a)
    if args.dry_run:
        choose_lines(a, sel)
        print("dry run: nothing written")
        return
    build(sel, a, args.out or OUT, line_to_base=args.line_to_base or LINE_TO_BASE, env=env)


if __name__ == "__main__":
    main()
