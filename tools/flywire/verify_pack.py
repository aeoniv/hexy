#!/usr/bin/env python3
"""Verify the ffbrain-flywire-v1 pack: magic, sizes, hash, role coverage."""
import hashlib, json, os, struct, sys
import numpy as np

OUT = sys.argv[1] if len(sys.argv) > 1 else "D:/ix64-models/hexy/ffbrain-flywire-v1"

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


def main():
    p = os.path.join(OUT, "weights.csr")
    blob = open(p, "rb").read()
    cfg = json.load(open(os.path.join(OUT, "config.json")))
    man = json.load(open(os.path.join(OUT, "manifest.json")))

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

    assert (n, nnz) == (cfg["n"], cfg["nnz"]), "config n/nnz mismatch"
    assert len(man) == n, "manifest length != n"
    # `id` MUST be the CSR row index, in order: fly_connectome.gd indexes its
    # neuron arrays with it, so a root_id here silently empties every role tag.
    ids = [e["id"] for e in man]
    assert ids == list(range(n)), "manifest ids are not 0..n-1 in CSR row order"
    assert all("root_id" in e for e in man), "manifest entries lost their root_id"
    assert indptr[0] == 0 and indptr[-1] == nnz, "indptr endpoints"
    assert np.all(np.diff(indptr) >= 0), "indptr not monotone"
    assert indices.min() >= 0 and indices.max() < n, "index out of range"
    assert np.isfinite(data).all() and np.isfinite(tau).all() and np.isfinite(bias).all()
    if "recal" not in cfg:                       # a freshly built pack, not a calibration copy
        assert np.all(tau == 20.0) and np.all(bias == 0.0), "raw pack must ship tau=20, bias=0"
    assert mod.max() <= 3

    h = "sha256:" + hashlib.sha256(blob).hexdigest()
    assert h == cfg["hash"], "hash mismatch\n %s\n %s" % (h, cfg["hash"])

    rowsum = np.add.reduceat(np.abs(data), indptr[:-1].clip(max=max(nnz - 1, 0)))
    rowsum[np.diff(indptr) == 0] = 0.0
    counts = {}
    for e in man:
        for t in e["role"]:
            counts[t] = counts.get(t, 0) + 1
    empty = [t for t in REQUIRED if counts.get(t, 0) == 0]
    # the EB ring is only a ring if every wedge holds someone
    wedges = {w: counts.get("readout_epg_w%d" % w, 0) for w in range(8)}
    empty_wedges = [w for w, c in wedges.items() if c == 0]

    print("pack:", OUT)
    print("  n=%d nnz=%d wscale=%.8g dt_ms=%s" % (n, nnz, cfg["wscale"], cfg["dt_ms"]))
    print("  hash OK:", cfg["hash"])
    for f in ("weights.csr", "config.json", "manifest.json"):
        print("  %-14s %9d bytes" % (f, os.path.getsize(os.path.join(OUT, f))))
    print("  mean |row sum| = %.4f (target 1.0)" % rowsum.mean())
    print("  regions:", {r: sum(1 for e in man if e["region"] == r) for r in ("cx", "mb", "escape", "clock")})
    print("  mod_class:", {int(k): int(v) for k, v in zip(*np.unique(mod, return_counts=True))})
    print("  role counts:")
    for t in REQUIRED:
        print("    %-24s %5d" % (t, counts.get(t, 0)))
    extra = sorted(set(counts) - set(REQUIRED))
    if extra:
        print("  extra tags:", {t: counts[t] for t in extra})
    print("  EPG wedge sizes:", [wedges[w] for w in range(8)])
    assert not empty_wedges, "EMPTY EPG WEDGES: %s" % empty_wedges
    assert not empty, "EMPTY ROLE TAGS: %s" % empty
    print("VERIFY OK")


if __name__ == "__main__":
    main()
