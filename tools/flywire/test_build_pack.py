#!/usr/bin/env python3
"""The exporter's own checks (build-computer only; not part of the Godot gate,
it needs the FlyWire tables under D:/ix64-models/flywire and the pinned
environment of requirements.txt).

  python tools/flywire/test_build_pack.py [--pack packs/ffbrain-flywire-v2]

  a. THE B4 SWITCH IS OFF, AND OFF IS TODAY'S BYTES: LINE_TO_BASE is False, and a
     build with the switch off (explicitly, and by default) writes the same
     SHA256SUMS as the pack inside the app.
  b. THE SWITCH ON adds the new cells' fast synapses onto the base rows and
     says so (config line_to_base.on, base.is_v1 false); the line block rows
     stay the same.
  c. THE NEW CELLS' TRANSMITTER follows the evidence that picked them
     (sim_transmitter), never a transmitter known_nt negates.
  d. THE PINNED ENVIRONMENT: a version differing from requirements.txt stops
     the build; --unpinned writes UNPINNED into config.json.

Every line is PASS, FAIL or SKIP; exit 1 on any FAIL. Without the FlyWire
tables or outside the pinned environment the build checks print SKIP (never
PASS).
"""
import argparse, os, shutil, sys, tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import build_pack as bp  # noqa: E402
import verify_pack as vp  # noqa: E402

fails = 0


def check(ok, label):
    global fails
    print(("PASS: " if ok else "FAIL: ") + label)
    if not ok:
        fails += 1


def sums(d):
    return open(os.path.join(d, "SHA256SUMS"), "rb").read()


def rows(d):
    n, nnz, indptr, indices, data, tau, bias, mod = vp.parse(open(os.path.join(d, "weights.csr"), "rb").read())
    return n, nnz, indptr, indices, data, tau, bias, mod


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--pack", default=os.path.join(HERE, "..", "..", "packs", "ffbrain-flywire-v2"))
    args = ap.parse_args()
    import json

    # -- c. the transmitter rule, on the table's own known_nt strings
    hdk = ("acetylcholine, allatostatin-a, allatostatin-c, NPF, gaba-negative, glutamate-negative, "
           "dopamine-negative, serotonin-negative, tyramine-negative, octopamine-negative")
    el = "octopamine; octopamine, acetylcholine-negative, gaba-negative, glutamate-negative"
    check(bp.sim_transmitter("seeking", hdk, "serotonin") == ("acetylcholine", "known_nt"),
          "an hDeltaK (NPF) cell predicted serotonin is simulated with the FISH's acetylcholine")
    check(bp.sim_transmitter("seeking", hdk, "glutamate") == ("acetylcholine", "known_nt"),
          "an hDeltaK cell predicted glutamate (glutamate-negative) is simulated with acetylcholine")
    check(bp.sim_transmitter("arousal", el, "gaba") == ("octopamine", "known_nt"),
          "an EL cell predicted gaba (gaba-negative) is simulated as octopamine")
    check(bp.sim_transmitter("arousal", "", "dopamine") == ("octopamine", "type name"),
          "an OA-* cell with no known_nt is octopamine by its type name, and says so")
    check(bp.sim_transmitter("company", "acetylcholine; gaba-negative", "acetylcholine")
          == ("acetylcholine", "known_nt"), "a fly-odour PN takes its known_nt")
    check(bp.sim_transmitter("company", "", "gaba") == ("gaba", "top_nt"),
          "with no transmitter evidence the prediction is used, and nt_from says top_nt")
    try:
        bp.sim_transmitter("calm", "acetylcholine, serotonin-negative", "serotonin")
        check(False, "a transmitter known_nt negates is refused")
    except SystemExit:
        check(True, "a transmitter known_nt negates is refused (the build stops)")

    # -- d. the pinned environment
    tmp = tempfile.mkdtemp(prefix="hexy-pack-test-")
    try:
        pins = bp.read_pins()
        check(all(v and "=" not in v for v in pins.values()) and "python" in pins and "numpy" in pins,
              "requirements.txt pins python and every library to one exact version (%d pins)" % len(pins))
        bad = os.path.join(tmp, "requirements.txt")
        with open(bad, "w") as f:
            f.write("# python==%s\nnumpy==0.0.1\n" % pins["python"])
        keep = bp.REQUIREMENTS
        bp.REQUIREMENTS = bad
        try:
            bp.environment()
            check(False, "a version other than the pinned one stops the build")
        except SystemExit as e:
            check("NOT THE PINNED ONE" in str(e), "a version other than the pinned one stops the build")
        rec = bp.environment(allow_unpinned=True)
        check("UNPINNED" in rec and rec["UNPINNED"]["numpy"]["pinned"] == "0.0.1",
              "--unpinned builds a pack whose config says UNPINNED (the bytes differ on purpose)")
        bp.REQUIREMENTS = keep
        try:
            env = bp.environment()
            pinned = True
        except SystemExit as e:
            pinned = False
            print("SKIP: the builds below need the pinned environment (%s)" % e)

        # -- a, b. the switch
        check(bp.LINE_TO_BASE is False, "the B4 switch LINE_TO_BASE is off in the exporter")
        if not (os.path.exists(bp.ANN) and os.path.exists(bp.CON)):
            print("SKIP: no FlyWire tables at %s: the switch's builds cannot run" % bp.SRC)
        elif not pinned:
            pass
        else:
            a = bp.load_ann()
            sel = bp.select(a, verbose=False)
            off = os.path.join(tmp, "off")
            dflt = os.path.join(tmp, "default")
            on = os.path.join(tmp, "on")
            bp.build(sel, a, off, verbose=False, line_to_base=False, env=env)
            bp.build(sel, a, dflt, verbose=False, env=env)
            bp.build(sel, a, on, verbose=False, line_to_base=True, env=env)
            today = sums(args.pack)
            check(sums(off) == today, "switch off: the build's SHA256SUMS equal the pack inside the app's, "
                                      "byte for byte (today's bytes)")
            check(sums(dflt) == today, "no switch given: the same bytes (the default is off)")
            check(sums(on) != today, "switch on: the bytes differ")
            c_off = json.load(open(os.path.join(off, "config.json")))
            c_on = json.load(open(os.path.join(on, "config.json")))
            n0 = int(c_off["base"]["n"])
            fo, fn = rows(off), rows(on)
            reads_line = int((fn[3][:int(fn[2][n0])] >= n0).sum())
            check(c_on["line_to_base"]["on"] is True and c_on["base"]["is_v1"] is False
                  and c_off["line_to_base"]["on"] is False and c_off["base"]["is_v1"] is False and c_off["heading_drive"]["incoming_scale"] == 0.03,
                  "the config says which: both bases declare the B4 EPG calibration; the line output switch is explicit")
            check(reads_line == c_on["line_to_base"]["fast_pairs"] > 0
                  and fn[1] == fo[1] + reads_line,
                  "switch on writes the %d fast line->base synapse pairs into the base rows (nnz %d -> %d)"
                  % (reads_line, fo[1], fn[1]))
            ko, kn = int(fo[2][n0]), int(fn[2][n0])
            same_lines = ((fo[2][n0:] - ko) == (fn[2][n0:] - kn)).all() \
                and (fo[3][ko:] == fn[3][kn:]).all() and (fo[4][ko:] == fn[4][kn:]).all()
            check(bool(same_lines), "the line block rows are the same either way")
            check("READ-OUTS TODAY" in c_off["line_to_base"]["statement"]
                  and "B4" in c_off["line_to_base"]["statement"],
                  "switch off: config.json says the four new lines are read-outs today and B4 keeps them isolated")
    finally:
        shutil.rmtree(tmp, ignore_errors=True)
    print("%s (%d failed)" % ("ALL PASS" if fails == 0 else "FAILURES", fails))
    return 1 if fails else 0


if __name__ == "__main__":
    sys.exit(main())
