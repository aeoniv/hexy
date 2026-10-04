#!/usr/bin/env python3
"""The six lines' stimulus and readout, and the golden the script twin must hit.

Steps a built pack with the SAME contract as scripts/logic/brain/
fly_connectome_ref.gd (every intermediate float32, k ascending in each row,
no fused multiply-add), so its numbers are an independent twin of the GDScript
reference: tests/brain/test_ffbrain_lines.gd steps the pack itself and must
land on these values bit for bit.

The schedule: for each line in turn (bottom to top), a net at rest gets DRIVE
added to every cell tagged `sensory_line_<word>` for ON frames, then ON frames
of no input; the six line levels are read after each half. A line's level is
the mean rate of its `readout_line_<word>` cells (rate = max(0, v)). Last, all
six lines are driven at once from rest for ON frames: the potentials after
that are the golden (`golden_v`).

  python tools/flywire/line_probe.py <pack dir>                 # print the levels
  python tools/flywire/line_probe.py <pack dir> --golden <json> # also write the golden
"""
import argparse, json, os, struct, sys
import numpy as np

DRIVE = 2.0          # fly_connectome.gd INJECT_GAIN: one unit of sense, at full gain
ON = 10              # frames of drive, then the same number of frames at rest
V_CLAMP = np.float32(8.0)


def load(pack):
    b = open(os.path.join(pack, "weights.csr"), "rb").read()
    assert b[:4] == b"FFB1"
    n, nnz = struct.unpack_from("<ii", b, 4)
    o = 12
    indptr = np.frombuffer(b, "<i4", n + 1, o).astype(np.int64); o += 4 * (n + 1)
    indices = np.frombuffer(b, "<i4", nnz, o).astype(np.int64); o += 4 * nnz
    data = np.frombuffer(b, "<f4", nnz, o).astype(np.float32); o += 4 * nnz
    tau = np.frombuffer(b, "<f4", n, o).astype(np.float32); o += 4 * n
    bias = np.frombuffer(b, "<f4", n, o).astype(np.float32)
    man = json.load(open(os.path.join(pack, "manifest.json")))
    cfg = json.load(open(os.path.join(pack, "config.json")))
    roles = {}
    for e in man:
        for t in e["role"]:
            roles.setdefault(t, []).append(int(e["id"]))
    return n, indptr, indices, data, tau, bias, roles, cfg


class Twin:
    """fly_connectome_ref.gd's step(), vectorised across rows but not within
    one: position t of every row is added before position t+1, which is the
    row's own k-ascending order."""

    def __init__(self, n, indptr, indices, data, tau, bias):
        self.n, self.indptr, self.indices, self.data = n, indptr, indices, data
        self.tau, self.bias = tau, bias
        self.deg = np.diff(indptr)
        self.v = np.zeros(n, dtype=np.float32)

    def step(self, inp, dt_ms):
        r = np.maximum(np.float32(0.0), self.v)
        s = (self.bias + inp.astype(np.float32)).astype(np.float32)
        start = self.indptr[:-1]
        for t in range(int(self.deg.max()) if self.n else 0):
            rows = np.flatnonzero(self.deg > t)
            k = start[rows] + t
            prod = (self.data[k] * r[self.indices[k]]).astype(np.float32)
            s[rows] = (s[rows] + prod).astype(np.float32)
        coef = (np.float32(dt_ms) / self.tau).astype(np.float32)
        d = (-self.v + s).astype(np.float32)
        d = (coef * d).astype(np.float32)
        nv = (self.v + d).astype(np.float32)
        self.v = np.clip(nv, -V_CLAMP, V_CLAMP).astype(np.float32)
        return np.maximum(np.float32(0.0), self.v)


def level(rates, ids):
    s = 0.0
    for i in ids:                      # GDScript's _mean_of: a double sum in id order
        s += float(rates[i])
    return s / float(len(ids)) if ids else 0.0


def run(pack):
    n, indptr, indices, data, tau, bias, roles, cfg = load(pack)
    words = [ln["word"] for ln in cfg["lines"]]
    dt = float(cfg.get("dt_ms", 16))
    zero = np.zeros(n, dtype=np.float32)

    def levels(rates):
        return [level(rates, roles.get("readout_line_" + x, [])) for x in words]

    def drive(ws):
        inp = zero.copy()
        for w in ws:
            for i in roles.get("sensory_line_" + w, []):
                inp[i] = np.float32(inp[i] + np.float32(DRIVE))
        return inp

    tw = Twin(n, indptr, indices, data, tau, bias)
    rest = levels(tw.step(zero, dt))
    driven, after = [], []
    for w in words:                    # each line from rest: a fresh net per line
        tw = Twin(n, indptr, indices, data, tau, bias)
        inp = drive([w])
        for _ in range(ON):
            rates = tw.step(inp, dt)
        driven.append(levels(rates))
        for _ in range(ON):
            rates = tw.step(zero, dt)
        after.append(levels(rates))
    # PAM AGAINST PPL1: the reward line pools two clusters of opposite valence
    # (PAM mostly appetitive, PPL1 mostly aversive). Drive each alone from
    # rest and read the reward line and both clusters: if driving the
    # punishment cells raises "reward", the line reads pooled dopaminergic
    # activity, not reward strength.
    valence = {}
    for grp in ("pam", "ppl1"):
        tw = Twin(n, indptr, indices, data, tau, bias)
        inp = zero.copy()
        for i in roles.get("sensory_" + grp, []):
            inp[i] = np.float32(inp[i] + np.float32(DRIVE))
        for _ in range(ON):
            rates = tw.step(inp, dt)
        valence[grp] = {"reward": level(rates, roles.get("readout_line_reward", [])),
                        "pam": level(rates, roles.get("readout_pam", [])),
                        "ppl1": level(rates, roles.get("readout_ppl1", []))}
    # the golden state: all six lines driven at once from rest, ON frames
    tw = Twin(n, indptr, indices, data, tau, bias)
    inp = drive(words)
    for _ in range(ON):
        rates = tw.step(inp, dt)
    return {"pack": cfg.get("name", ""), "hash": cfg["hash"], "n": n, "dt_ms": dt,
            "drive": DRIVE, "frames_on": ON, "frames_off": ON, "words": words,
            "rest": rest, "driven": driven, "after": after,
            "all_driven": levels(rates),
            "pam_vs_ppl1": valence,
            "golden_v": [float(x) for x in tw.v]}


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("pack")
    ap.add_argument("--golden", default="")
    args = ap.parse_args()
    g = run(args.pack)
    print("pack %s %s n=%d" % (g["pack"], g["hash"][:23], g["n"]))
    print("rest   " + " ".join("%8.4f" % x for x in g["rest"]))
    print("driven  " + " ".join("%8s" % w for w in g["words"]))
    for w, row in zip(g["words"], g["driven"]):
        print("%-8s" % w + " ".join("%8.4f" % x for x in row))
    print("all six " + " ".join("%8.4f" % x for x in g["all_driven"]))
    print("after (%d frames at rest)" % g["frames_off"])
    for w, row in zip(g["words"], g["after"]):
        print("%-8s" % w + " ".join("%8.4f" % x for x in row))
    print("PAM against PPL1 (one cluster driven, %d frames): reward line, PAM mean, PPL1 mean" % g["frames_on"])
    for grp, v in g["pam_vs_ppl1"].items():
        print("  %-5s %8.4f %8.4f %8.4f" % (grp, v["reward"], v["pam"], v["ppl1"]))
    if args.golden:
        with open(args.golden, "wb") as f:
            f.write((json.dumps(g, indent=1) + "\n").encode("ascii"))
        print("wrote", args.golden)


if __name__ == "__main__":
    sys.exit(main())
