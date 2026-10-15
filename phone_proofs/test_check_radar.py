"""Scripted log fixtures test the reader, never constitute phone proof."""

import unittest

from check_radar import AWAY, TURN, check


class RadarProofTest(unittest.TestCase):
    def setUp(self):
        self.result = {
            "mode": "live", "overall": "PASS", "started": "2026-10-15 12:00:00",
            "phones": {"a22": {"skew_s": 1}, "fold4": {"skew_s": -2}},
            "steps": [{"name": TURN, "mark": "10-15 12:00:11.000"},
                      {"name": AWAY, "mark": "10-15 12:00:31.000"}],
        }
        self.a22 = "\n".join([
            "10-15 12:00:01.000 hexy proof: radar_heading 350.0 acc=none",
            "10-15 12:00:13.000 hexy proof: radar_heading 80.0 acc=none",
            "10-15 12:00:13.001 hexy drawn: needle 80.0",
        ])
        self.fold = "\n".join([
            "10-15 11:59:58.000 hexy proof: radar_blip abcdef12 slot=0 level=bright age_ms=0",
            "10-15 12:00:34.000 hexy proof: radar_blip abcdef12 slot=0 level=dim age_ms=6000",
            "10-15 12:00:44.000 hexy proof: radar_blip abcdef12 slot=0 level=gone age_ms=16000",
        ])

    def test_wrap_and_clock_skew(self):
        rows = check(self.result, self.a22, self.fold)
        self.assertIn("90.0 degrees in 2.00 s", rows[0])
        self.assertIn("dim at 6.00 s, gone at 16.00 s", rows[1])
        self.assertTrue(rows[-1].endswith("PASS"))

    def test_small_turn_rejected(self):
        with self.assertRaisesRegex(ValueError, "60 degrees"):
            check(self.result, self.a22.replace("80.0", "10.0"), self.fold)

    def test_missing_draw_rejected(self):
        with self.assertRaisesRegex(ValueError, "matching drawn"):
            check(self.result, self.a22.replace("hexy drawn", "not drawn"), self.fold)

    def test_slot_change_rejected(self):
        with self.assertRaisesRegex(ValueError, "changed slot"):
            check(self.result, self.a22, self.fold.replace("slot=0 level=dim", "slot=1 level=dim"))

    def test_gone_before_dim_rejected(self):
        with self.assertRaisesRegex(ValueError, "preceded by dim"):
            check(self.result, self.a22, self.fold.replace("12:00:44.000", "12:00:32.000"))

    def test_dim_bright_gone_rejected(self):
        fold = self.fold + "\n10-15 12:00:38.000 hexy proof: radar_blip abcdef12 slot=0 level=bright age_ms=0"
        with self.assertRaisesRegex(ValueError, "reversed"):
            check(self.result, self.a22, fold)

    def test_slot_change_before_turn_rejected(self):
        fold = self.fold.replace("11:59:58.000 hexy proof: radar_blip abcdef12 slot=0",
                                 "11:59:58.000 hexy proof: radar_blip abcdef12 slot=1")
        fold += "\n10-15 12:00:03.000 hexy proof: radar_blip abcdef12 slot=0 level=bright age_ms=0"
        with self.assertRaisesRegex(ValueError, "changed slot"):
            check(self.result, self.a22, fold)

    def test_expired_window_rejected(self):
        with self.assertRaisesRegex(ValueError, "within 90 seconds"):
            check(self.result, self.a22, self.fold.replace("12:00:44.000", "12:02:44.000"))

    def test_three_second_target_reported(self):
        rows = check(self.result, self.a22.replace("12:00:13.", "12:00:16."), self.fold)
        self.assertTrue(rows[-1].endswith("NOT MET"))

    def test_dry_run_rejected(self):
        self.result["mode"] = "dry"
        with self.assertRaisesRegex(ValueError, "live harness"):
            check(self.result, self.a22, self.fold)


if __name__ == "__main__":
    unittest.main()
