"""Read both full phone logs for one real song proof; no device access."""

from pathlib import Path
import re
import sys


START = re.compile(r"hexy proof: song_start ([a-f0-9]{8}) at=([0-9]+) members=2(?:\s|$)")
PLAY = re.compile(r"hexy proof: song_play ([a-f0-9]{8}) at=([0-9]+) gen=([0-9]+) pos_ms=([0-9]+) err_ms=(-?[0-9]+|unknown)(?:\s|$)")
TRACK = re.compile(r"hexy proof: song_track ([a-f0-9]{8}) bytes=([0-9]+) ms=([0-9]+) (sent|done)(?:\s|$)")


def read(log, phone):
    starts = set()
    plays = {}
    tracks = {}
    for line in log.splitlines():
        if "hexy proof: song_start " in line:
            match = START.search(line)
            if not match:
                raise ValueError(phone + " malformed song_start")
            starts.add(match.group(1))
        if "hexy proof: song_play " in line:
            match = PLAY.search(line)
            if not match:
                raise ValueError(phone + " malformed song_play")
            act, at, gen, pos, err = match.groups()
            key = (act, int(gen))
            if key in plays:
                raise ValueError("duplicate %s song_play %s gen=%d" % (phone, *key))
            plays[key] = (int(at), int(pos), None if err == "unknown" else int(err))
        if "hexy proof: song_track " in line:
            match = TRACK.search(line)
            if not match:
                raise ValueError(phone + " malformed song_track")
            act, size, ms, state = match.groups()
            if act in tracks:
                raise ValueError("duplicate %s song_track %s" % (phone, act))
            tracks[act] = (int(size), int(ms), state)
    return starts, plays, tracks


def check(a22_log, fold_log):
    a_starts, a_plays, a_tracks = read(a22_log, "a22")
    f_starts, f_plays, f_tracks = read(fold_log, "fold4")
    acts = a_starts | f_starts | {act for act, _ in a_plays} | {act for act, _ in f_plays}
    if not acts:
        return ["OVERALL FAIL no song act in either log"]
    rows = []
    failed = False
    for act in sorted(acts):
        generations = {gen for key_act, gen in a_plays if key_act == act}
        generations.update(gen for key_act, gen in f_plays if key_act == act)
        generations.update((0, 2))
        track_note = ""
        a_track = a_tracks.get(act)
        f_track = f_tracks.get(act)
        if a_track and f_track and a_track[2] == "sent" and f_track[2] == "done" and a_track[0] == f_track[0] and a_track[0] > 0 and a_track[1] > 0 and f_track[1] > 0:
            size = a_track[0]
            track_note = " track bytes=%d a22_ms=%d fold_ms=%d fold_s=%.3f fold_Bps=%.1f" % (size, a_track[1], f_track[1], f_track[1] / 1000, size * 1000 / f_track[1])
        else:
            track_note = " track=missing-or-mismatched"
        for gen in sorted(generations):
            errors = []
            a = a_plays.get((act, gen))
            f = f_plays.get((act, gen))
            if act not in a_starts or act not in f_starts:
                errors.append("song_start missing")
            if not a or not f:
                errors.append("song_play missing on " + ("a22" if not a else "fold4"))
            elif a[2] is None or f[2] is None:
                errors.append("err_ms=unknown")
            else:
                if a[0] != f[0]:
                    errors.append("start instant differs")
                if abs(a[2] - f[2]) > 50:
                    errors.append("pair delta exceeds 50 ms")
                if abs(a[2]) > 50 or abs(f[2]) > 50:
                    errors.append("phone error exceeds 50 ms")
            if gen == 0 and track_note == " track=missing-or-mismatched":
                errors.append("song_track missing or mismatched")
            status = "FAIL" if errors else "PASS"
            failed |= bool(errors)
            a_err = "missing" if not a else "unknown" if a[2] is None else str(a[2])
            f_err = "missing" if not f else "unknown" if f[2] is None else str(f[2])
            delta = "unknown" if not a or not f or a[2] is None or f[2] is None else str(abs(a[2] - f[2]))
            rows.append("%s act=%s gen=%d a22_err_ms=%s fold_err_ms=%s pair_delta_ms=%s%s%s" %
                        (status, act, gen, a_err, f_err, delta, track_note if gen == 0 else "", " reason=" + "; ".join(errors) if errors else ""))
    rows.append("OVERALL " + ("FAIL" if failed else "PASS"))
    return rows


def main():
    if len(sys.argv) != 2:
        print("usage: python -I phone_proofs/check_song.py <proof-folder>")
        return 2
    folder = Path(sys.argv[1])
    try:
        rows = check((folder / "a22.full.log").read_text(encoding="utf-8"),
                     (folder / "fold4.full.log").read_text(encoding="utf-8"))
    except (OSError, ValueError) as error:
        rows = ["OVERALL FAIL " + str(error)]
    print("\n".join(rows))
    return 0 if rows[-1] == "OVERALL PASS" else 1


if __name__ == "__main__":
    sys.exit(main())
