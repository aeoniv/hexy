"""Scripted log fixtures test the reader; they are not phone proof."""

import importlib.util
from pathlib import Path
import unittest


spec = importlib.util.spec_from_file_location("check_song", Path(__file__).with_name("check_song.py"))
module = importlib.util.module_from_spec(spec)
spec.loader.exec_module(module)
check = module.check


ACT = "abcdef12"


def log(phone, start=12, resume=-8):
    track = "sent" if phone == "a22" else "done"
    return "\n".join([
        "10-15 12:00:00.000 hexy proof: song_track %s bytes=4000000 ms=8000 %s" % (ACT, track),
        "10-15 12:00:01.000 hexy proof: song_start %s at=100000 members=2" % ACT,
        "10-15 12:00:02.000 hexy proof: song_play %s at=100000 gen=0 pos_ms=800 err_ms=%s" % (ACT, start),
        "10-15 12:00:08.000 hexy proof: song_play %s at=108000 gen=2 pos_ms=3100 err_ms=%s" % (ACT, resume),
    ])


class SongProofTest(unittest.TestCase):
    def test_paired_generations_and_transfer(self):
        rows = check(log("a22"), log("fold4", 20, -10))
        self.assertEqual(len(rows), 3)
        self.assertIn("gen=0", rows[0])
        self.assertIn("pair_delta_ms=8", rows[0])
        self.assertIn("bytes=4000000", rows[0])
        self.assertIn("fold_s=8.000", rows[0])
        self.assertIn("fold_Bps=500000.0", rows[0])
        self.assertEqual(rows[-1], "OVERALL PASS")

    def test_plus_fifty_minus_fifty_fails(self):
        rows = check(log("a22", 50), log("fold4", -50))
        self.assertIn("pair_delta_ms=100", rows[0])
        self.assertIn("pair delta exceeds 50 ms", rows[0])
        self.assertEqual(rows[-1], "OVERALL FAIL")

    def test_unknown_fails_either_phone(self):
        for phone in ("a22", "fold4"):
            with self.subTest(phone=phone):
                a22 = log("a22")
                fold = log("fold4")
                if phone == "a22":
                    a22 = a22.replace("err_ms=-8", "err_ms=unknown")
                else:
                    fold = fold.replace("err_ms=-8", "err_ms=unknown")
                rows = check(a22, fold)
                self.assertIn("err_ms=unknown", rows[1])
                self.assertEqual(rows[-1], "OVERALL FAIL")

    def test_missing_generation_fails(self):
        fold = "\n".join(line for line in log("fold4").splitlines() if "gen=2" not in line)
        rows = check(log("a22"), fold)
        self.assertIn("song_play missing on fold4", rows[1])
        self.assertEqual(rows[-1], "OVERALL FAIL")

    def test_mismatched_act_fails(self):
        rows = check(log("a22"), log("fold4").replace(ACT, "fedcba98"))
        self.assertEqual(len(rows), 5)
        self.assertEqual(rows[-1], "OVERALL FAIL")

    def test_mismatched_transfer_fails(self):
        rows = check(log("a22"), log("fold4").replace("bytes=4000000", "bytes=3999999"))
        self.assertIn("song_track missing or mismatched", rows[0])
        self.assertEqual(rows[-1], "OVERALL FAIL")


if __name__ == "__main__":
    unittest.main()
