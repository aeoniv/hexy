#!/usr/bin/env python3
"""N7 Step 1: offline FlyWire v783 -> ffbrain-flywire-v1 pack.

Two stages in one script:
  stage "select" : pick ~2000 neurons (central complex, mushroom body, escape, clock)
  stage "weights": pull edges, sign them by neurotransmitter, emit weights.csr/config.json/manifest.json

Usage:
  python build_pack.py --dry-run     # selection counts only, writes nothing
  python build_pack.py               # full build into OUT_DIR

CALIBRATION (stage "recal"):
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
import argparse, hashlib, itertools, json, os, re, struct
import numpy as np
import pandas as pd
import pyarrow.parquet as pq
from scipy.cluster.hierarchy import fcluster, linkage
from scipy.spatial.distance import squareform

SRC = "D:/ix64-models/flywire"
OUT = "D:/ix64-models/hexy/ffbrain-flywire-v1"
ANN = os.path.join(SRC, "flywire_annotations_v783_Supplemental_file1_neuron_annotations.tsv")
CON = os.path.join(SRC, "flywire_v783_connectivity_shiu2024.parquet")
SEED = 8
MIN_SYN = 5
TAU_MS = 20.0
DT_MS = 16
FB_CAP = 240      # FB tangential neurons kept (stratified by layer)
KC_CAP = 500      # KCs kept (stratified by subtype)

MOD = {"dopamine": 1, "octopamine": 2, "serotonin": 3}
SIGN = {"acetylcholine": 1, "gaba": -1, "glutamate": -1}


def load_ann():
    a = pd.read_csv(ANN, sep="\t", dtype=str, usecols=[
        "root_id", "super_class", "cell_class", "cell_sub_class", "supertype",
        "cell_type", "hemibrain_type", "flow", "side", "top_nt", "top_nt_conf", "known_nt"])
    a = a.drop_duplicates("root_id").reset_index(drop=True)
    a["ct"] = a.cell_type.fillna("")
    a["hb"] = a.hemibrain_type.fillna("")
    a["name"] = a.ct.where(a.ct != "", a.hb)
    return a


def match(a, pat):
    return (a.ct.str.match(pat) | a.hb.str.match(pat)).values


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


def build(sel):
    ids = sel.root_id.astype(np.int64).values
    pos = {int(r): k for k, r in enumerate(ids)}
    n = len(ids)
    nt = sel.top_nt.fillna("").values
    sign_pre = np.array([SIGN.get(x, 0) for x in nt], dtype=np.int32)
    has_nt = np.array([(x in SIGN) or (x in MOD) for x in nt])
    sel["mod_class"] = np.array([MOD.get(x, 0) for x in nt], dtype=np.uint8)

    pf = pq.ParquetFile(CON)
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
    print("edges among selected with Connectivity>=%d: %d" % (MIN_SYN, len(e)))

    epg_wedge, other_wedge, wedge_info = wedge_assign(sel, pre, post, e.Connectivity.values)

    sgn = sign_pre[pre].copy()
    fallback = ~has_nt[pre]
    sgn[fallback] = np.sign(e.Excitatory.values[fallback]).astype(np.int32)
    print("  sign from top_nt: %d, from Excitatory fallback: %d, dropped (modulatory/sign 0): %d"
          % (int((~fallback).sum()), int(fallback.sum()), int((sgn == 0).sum())))

    m = sgn != 0
    pre, post, sgn = pre[m], post[m], sgn[m]
    raw = sgn * e.Connectivity.values[m].astype(np.float64)

    rowsum = np.zeros(n)
    np.add.at(rowsum, post, np.abs(raw))
    wscale = 1.0 / rowsum.mean()
    print("  mean |row sum| before scale = %.4f -> wscale = %.8g" % (rowsum.mean(), wscale))
    data = (raw * wscale).astype(np.float32)

    order = np.lexsort((pre, post))
    post, pre, data = post[order], pre[order], data[order]
    indptr = np.zeros(n + 1, dtype=np.int64)
    np.add.at(indptr, post + 1, 1)
    indptr = np.cumsum(indptr).astype(np.int32)
    nnz = len(data)

    os.makedirs(OUT, exist_ok=True)
    p = os.path.join(OUT, "weights.csr")
    with open(p, "wb") as f:
        f.write(b"FFB1")
        f.write(struct.pack("<ii", n, nnz))
        f.write(indptr.astype("<i4").tobytes())
        f.write(pre.astype("<i4").tobytes())
        f.write(data.astype("<f4").tobytes())
        f.write(np.full(n, TAU_MS, dtype="<f4").tobytes())
        f.write(np.zeros(n, dtype="<f4").tobytes())
        f.write(sel.mod_class.values.astype(np.uint8).tobytes())
    h = hashlib.sha256(open(p, "rb").read()).hexdigest()

    tags = roles(sel, epg_wedge, other_wedge)
    # `id` MUST be the CSR ROW INDEX, not the FlyWire root_id: fly_connectome.gd
    # reads manifest ids straight into `_input`/`_rates` offsets, and a 19-digit
    # root_id lands out of range, which silently empties every role tag and
    # leaves the whole tier reading zero. The root_id keeps its own key.
    man = [{"id": i,
            "root_id": str(sel.root_id.values[i]),
            "type": sel.name.values[i] or "unknown",
            "region": sel.region.values[i],
            "side": ("L" if sel.side.values[i] == "left" else "R" if sel.side.values[i] == "right" else "C"),
            "nt": (sel.top_nt.values[i] if isinstance(sel.top_nt.values[i], str) else ""),
            "role": tags[i]} for i in range(n)]
    with open(os.path.join(OUT, "manifest.json"), "w") as f:
        json.dump(man, f, indent=1)
    with open(os.path.join(OUT, "config.json"), "w") as f:
        json.dump({"version": 1, "n": int(n), "nnz": int(nnz), "wscale": float(wscale), "dt_ms": DT_MS,
                   "hash": "sha256:" + h,
                   "source": "FlyWire v783 (Dorkenwald et al. 2024; Shiu et al. 2024 connectivity table; "
                             "flyconnectome annotations CC-BY 4.0)",
                   "seed": SEED,
                   "wedge_map": wedge_info}, f, indent=1)
    print("wrote %s: n=%d nnz=%d weights.csr=%d bytes" % (OUT, n, nnz, os.path.getsize(p)))
    from collections import Counter
    c = Counter(t for tl in tags for t in tl)
    print("role counts:", dict(sorted(c.items())))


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
    ap.add_argument("--recal-from", default="", help="an existing pack dir to recalibrate")
    ap.add_argument("--out", default="", help="destination dir for --recal-from")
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
    args = ap.parse_args()
    if args.recal_from:
        recal(args)
        return
    sel = select(load_ann())
    if args.dry_run:
        print("dry run: nothing written")
        return
    build(sel)


if __name__ == "__main__":
    main()
