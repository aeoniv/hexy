#!/usr/bin/env python3
"""Verify a Hexy brain pack: magic, sizes, hash, role coverage, the six lines,
the v1 base block, the checksums, and (with --rebuild) that the exporter makes
the same bytes again.

  python tools/flywire/verify_pack.py <pack dir> [--v1 <v1 pack dir>] [--rebuild]
"""
import argparse, hashlib, json, os, struct, subprocess, sys, tempfile
import numpy as np

REQUIRED = (["sensory_pen_l", "sensory_pen_r"]
            + ["sensory_pen_l_w%d" % i for i in range(8)]
            + ["sensory_pen_r_w%d" % i for i in range(8)]
            + ["sensory_epg_w%d" % i for i in range(8)]
            + ["readout_epg_w%d" % i for i in range(8)]
            + ["sensory_fb%d" % i for i in range(8)]
            + ["sensory_lplc2", "sensory_gf", "readout_gf", "sensory_ppl1", "readout_ppl1",
               "sensory_pam", "readout_pam", "sensory_lnv", "readout_slnv", "readout_llnv",
               "sensory_kc_a", "sensory_kc_b", "readout_kc",
               "readout_mbon_approach", "readout_mbon_avoid", "modulator"])
LINE_WORDS = ["reward", "seeking", "arousal", "calm", "heading", "company"]
LINE_CHEM = ["dopamine", "NPF", "octopamine", "serotonin", "acetylcholine", "fruitless"]
MOD = {"dopamine": 1, "octopamine": 2, "serotonin": 3}


def parse(blob):
    assert blob[:4] == b"FFB1", "bad magic"
    n, nnz = struct.unpack_from("<ii", blob, 4)
    off = 12
    indptr = np.frombuffer(blob, "<i4", n + 1, off); off += 4 * (n + 1)
    indices = np.frombuffer(blob, "<i4", nnz, off); off += 4 * nnz
    data = np.frombuffer(blob, "<f4", nnz, off); off += 4 * nnz
    tau = np.frombuffer(blob, "<f4", n, off); off += 4 * n
    bias = np.frombuffer(blob, "<f4", n, off); off += 4 * n
    mod = np.frombuffer(blob, np.uint8, n, off); off += n
    assert off == len(blob), "trailing bytes: %d vs %d" % (off, len(blob))
    return n, nnz, indptr, indices, data, tau, bias, mod


def base_block(n0, indptr, indices, data, tau, bias, mod):
    """Rows 0..n0-1 written as an FFB1 file of their own."""
    k = int(indptr[n0])
    assert k == 0 or int(indices[:k].max()) < n0, "a base row reads a cell outside the base"
    return b"".join([b"FFB1", struct.pack("<ii", n0, k), indptr[:n0 + 1].astype("<i4").tobytes(),
                     indices[:k].astype("<i4").tobytes(), data[:k].astype("<f4").tobytes(),
                     tau[:n0].astype("<f4").tobytes(), bias[:n0].astype("<f4").tobytes(),
                     mod[:n0].astype(np.uint8).tobytes()])


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("pack")
    ap.add_argument("--v1", default="", help="ffbrain-flywire-v1 dir: its weights.csr must equal the base block")
    ap.add_argument("--rebuild", action="store_true", help="rebuild into a temp dir and compare SHA256SUMS")
    args = ap.parse_args()
    out = args.pack
    blob = open(os.path.join(out, "weights.csr"), "rb").read()
    cfg = json.load(open(os.path.join(out, "config.json")))
    man = json.load(open(os.path.join(out, "manifest.json")))
    n, nnz, indptr, indices, data, tau, bias, mod = parse(blob)

    assert (n, nnz) == (cfg["n"], cfg["nnz"]), "config n/nnz mismatch"
    assert len(man) == n, "manifest length != n"
    # `id` MUST be the CSR row index, in order: fly_connectome.gd indexes its
    # neuron arrays with it, so a root_id here silently empties every role tag.
    assert [e["id"] for e in man] == list(range(n)), "manifest ids are not 0..n-1 in CSR row order"
    assert all("root_id" in e for e in man), "manifest entries lost their root_id"
    assert indptr[0] == 0 and indptr[-1] == nnz, "indptr endpoints"
    assert np.all(np.diff(indptr) >= 0), "indptr not monotone"
    assert indices.min() >= 0 and indices.max() < n, "index out of range"
    for j in range(n):
        row = indices[indptr[j]:indptr[j + 1]]
        assert np.all(np.diff(row) > 0), "row %d indices not strictly ascending" % j
    assert np.isfinite(data).all() and np.isfinite(tau).all() and np.isfinite(bias).all()
    assert np.all(tau > 0), "tau must be positive"
    assert mod.max() <= 3
    h = "sha256:" + hashlib.sha256(blob).hexdigest()
    assert h == cfg["hash"], "hash mismatch\n %s\n %s" % (h, cfg["hash"])

    # -- the files' checksums
    sums = {}
    for line in open(os.path.join(out, "SHA256SUMS"), "rb").read().decode("ascii").splitlines():
        s, f = line.split("  ", 1)
        sums[f] = s
    for f, s in sums.items():
        got = hashlib.sha256(open(os.path.join(out, f), "rb").read()).hexdigest()
        assert got == s, "SHA256SUMS: %s is %s, listed %s" % (f, got, s)
    assert set(sums) == {"CREDITS.txt", "config.json", "manifest.json", "weights.csr"}, sums.keys()
    credits = open(os.path.join(out, "CREDITS.txt"), "rb").read().decode("ascii")
    assert "CC BY 4.0" in credits and "FlyWire" in credits, "CREDITS.txt lacks the CC-BY 4.0 credit"

    # -- the base block is v1 (unless the B4 switch line_to_base was on)
    b = cfg["base"]
    n0 = int(b["n"])
    l2b_on = bool(cfg.get("line_to_base", {}).get("on", False))
    if l2b_on:
        bsha = "(line_to_base on: base rows carry the new cells' synapses; not v1)"
        assert b.get("is_v1") is False, "line_to_base on but the base claims to be v1"
    else:
        bb = base_block(n0, indptr, indices, data, tau, bias, mod)
        bsha = hashlib.sha256(bb).hexdigest()
        assert bsha == b["sha256"], "base block sha %s != config %s" % (bsha, b["sha256"])
    if args.v1 and not l2b_on:
        v1 = hashlib.sha256(open(os.path.join(args.v1, "weights.csr"), "rb").read()).hexdigest()
        if cfg.get("heading_drive"):
            vn, vnnz, vp, vi, vd, vt, vb, vm = parse(open(os.path.join(args.v1, "weights.csr"), "rb").read())
            vd, vt = vd.copy(), vt.copy()
            for j in cfg["heading_drive"]["cells"]:
                vd[vp[j]:vp[j+1]] = (vd[vp[j]:vp[j+1]].astype(np.float64) * cfg["heading_drive"]["incoming_scale"]).astype(np.float32)
                vt[j] = cfg["heading_drive"]["tau_ms"]
            assert base_block(vn, vp, vi, vd, vt, vb, vm) == bb, "base differs outside declared B4 calibration"
            assert b.get("is_v1") is False
        else:
            assert v1 == bsha, "base block is not v1's weights.csr (%s vs %s)" % (bsha, v1)
        v1man = json.load(open(os.path.join(args.v1, "manifest.json")))
        for e, f in zip(man[:n0], v1man):
            assert e["root_id"] == f["root_id"] and e["type"] == f["type"], "base cell %d differs" % e["id"]
            assert e["role"][:len(f["role"])] == f["role"], "base cell %d lost a v1 role" % e["id"]
        print("  base matches declared calibration of %s/weights.csr, every v1 role kept" % args.v1)

    # -- roles
    counts = {}
    for e in man:
        for t in e["role"]:
            counts[t] = counts.get(t, 0) + 1
    empty = [t for t in REQUIRED if counts.get(t, 0) == 0]
    wedges = {w: counts.get("readout_epg_w%d" % w, 0) for w in range(8)}

    # -- the six lines
    lines = cfg["lines"]
    assert [l["word"] for l in lines] == LINE_WORDS, [l["word"] for l in lines]
    assert [l["chemical"] for l in lines] == LINE_CHEM
    seen = set()
    for l in lines:
        w = l["word"]
        ids = l["ids"]
        assert ids and len(ids) == l["count"], "line %s is empty or miscounted" % w
        assert not (seen & set(ids)), "line %s shares cells with another line" % w
        seen |= set(ids)
        tagged = sorted(e["id"] for e in man if "readout_line_" + w in e["role"])
        assert tagged == ids, "line %s: manifest tags != config ids" % w
        assert tagged == sorted(e["id"] for e in man if "sensory_line_" + w in e["role"])
        assert all(man[i].get("line") == w for i in ids), "line %s: manifest 'line' key" % w
        assert [man[i]["root_id"] for i in ids] == l["root_ids"], "line %s root_ids" % w
        for k in ("rule", "evidence", "weak"):
            assert l.get(k), "line %s has no %s" % (w, k)
        # uncertain candidates are recorded, never in the pack, never read
        rids = {e["root_id"] for e in man}
        for c in l.get("uncertain_candidates", []):
            assert c["root_id"] not in rids, "uncertain candidate %s is in the pack" % c["root_id"]

    # -- the new cells' transmitters agree with the evidence that picked them
    want = {"seeking": ("acetylcholine",), "arousal": ("octopamine",), "calm": ("serotonin",),
            "company": ("acetylcholine", "gaba", "glutamate")}
    for e in man[n0:]:
        w = e.get("line", "")
        assert w in want, "new cell %d is in no new line" % e["id"]
        assert e["nt"] in want[w], "new %s cell %d simulated as %s" % (w, e["id"], e["nt"])
        assert e.get("nt_from") in ("known_nt", "type name", "top_nt"), "cell %d nt_from" % e["id"]
        assert "nt_predicted" in e, "cell %d lost nt_predicted" % e["id"]
        assert int(mod[e["id"]]) == MOD.get(e["nt"], 0), "cell %d mod_class != its nt" % e["id"]
    assert "READ-OUTS TODAY" in cfg["line_to_base"]["statement"] or l2b_on, "line_to_base statement"

    rowsum = np.zeros(n)
    np.add.at(rowsum, np.repeat(np.arange(n), np.diff(indptr)), np.abs(data))
    print("pack:", out)
    print("  n=%d nnz=%d wscale=%.8g dt_ms=%s" % (n, nnz, cfg["wscale"], cfg["dt_ms"]))
    print("  hash OK:", cfg["hash"])
    print("  SHA256SUMS OK (%d files), CREDITS.txt carries CC BY 4.0" % len(sums))
    print("  base block rows 0..%d sha256 %s OK" % (n0 - 1, bsha))
    total = 0
    for f in sorted(sums) + ["SHA256SUMS"]:
        sz = os.path.getsize(os.path.join(out, f))
        total += sz
        print("  %-14s %9d bytes" % (f, sz))
    print("  %-14s %9d bytes" % ("total", total))
    print("  mean |row sum| base %.4f, lines %.4f" % (rowsum[:n0].mean(), rowsum[n0:].mean() if n > n0 else 0))
    print("  regions:", {r: sum(1 for e in man if e["region"] == r) for r in ("cx", "mb", "escape", "clock", "line")})
    print("  mod_class:", {int(k): int(v) for k, v in zip(*np.unique(mod, return_counts=True))})
    for l in lines:
        print("  line %d %-8s %-13s %4d cells (%d listen to pack cells)"
              % (l["line"], l["word"], l["chemical"], l["count"], l["counts"]["with_input"]))
    print("  EPG wedge sizes:", [wedges[w] for w in range(8)])
    assert not [w for w, c in wedges.items() if c == 0], "EMPTY EPG WEDGES"
    assert not empty, "EMPTY ROLE TAGS: %s" % empty

    if args.rebuild:
        here = os.path.dirname(os.path.abspath(__file__))
        tmp = tempfile.mkdtemp(prefix="hexy-pack-rebuild-")
        subprocess.check_call([sys.executable, os.path.join(here, "build_pack.py"), "--out", tmp],
                              stdout=subprocess.DEVNULL)
        a = open(os.path.join(out, "SHA256SUMS"), "rb").read()
        b2 = open(os.path.join(tmp, "SHA256SUMS"), "rb").read()
        assert a == b2, "REBUILD DIFFERS:\n%s\n%s" % (a.decode(), b2.decode())
        print("  rebuild into %s: SHA256SUMS identical" % tmp)
    print("VERIFY OK")


if __name__ == "__main__":
    main()
