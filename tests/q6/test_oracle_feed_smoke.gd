extends SceneTree

## ORACLE FEED SMOKE — scripts/core/iching/oracle_feed.gd (N12 §6).
##   1. the surprise ring keeps the last 40, oldest dropped
##   2. oracle_row_strings yields the glyph line for a known result
##   3. the DOORS sheet paints the ORACLE row from the feed
## Prints === ALL PASS === or fails.

const OracleFeed = preload("res://scripts/logic/q6/oracle_feed.gd")
const KingWen = preload("res://scripts/logic/q6/king_wen.gd")
## PORT SPLIT (s2 learning): 1 and 2 run here on the ported OracleFeed (q6).
## 3, _sheet (2 checks), paints scripts/glass/doors_sheet.gd (shell UI, the
## screen step): the deferred part tests/oracle_feed_smoke_sheet.gd.

var _fails: int = 0


func _init() -> void:
	_ring()
	_strings()
	print("\n=== ALL PASS ===" if _fails == 0 else "\n=== %d FAIL ===" % _fails)
	quit(0 if _fails == 0 else 1)


func _check(ok: bool, what: String) -> void:
	print(("  ok   " if ok else "  FAIL ") + what)
	if not ok:
		_fails += 1


func _ring() -> void:
	print("\n- ring keeps 40")
	var f := OracleFeed.new()
	for i in 55:
		f.update({"h": i & 63, "moving": 0, "novelty": 0.0, "surprise": float(i)})
	_check(f.surprises.size() == 40, "size 40 after 55 updates (%d)" % f.surprises.size())
	_check(f.surprises[0] == 15.0 and f.surprises[39] == 54.0, "oldest 15, newest 54")
	_check(int(f.last["h"]) == 54 and f.count == 55, "last result kept")


func _known() -> Dictionary:
	var h: int = KingWen.bits_of(24)  # Fu: thunder under earth
	return {"h": h, "king_wen": 24, "lines": h, "moving": 1 << 2, "novelty": 1.0 / 6.0,
		"thin": false, "surprise": 0.8,
		"forecast": [{"h": h, "p": 0.41}, {"h": KingWen.bits_of(2), "p": 0.22}, {"h": KingWen.bits_of(19), "p": 0.10}]}


func _strings() -> void:
	print("\n- strings helper")
	var f := OracleFeed.new()
	var empty: Dictionary = OracleFeed.oracle_row_strings(f)
	_check(empty["pill"] == "sense" and not bool(empty["live"]), "empty feed: pill sense, not live")
	f.update(_known())
	var s: Dictionary = OracleFeed.oracle_row_strings(f)
	var want := "䷗ 24 %s · line 3 moving · novelty 0.17 · surprise 0.8" % KingWen.name(KingWen.bits_of(24))
	print("    glyph_line: " + String(s["glyph_line"]))
	_check(s["glyph_line"] == want, "glyph line == '%s'" % want)
	_check(s["glyph"] == "䷗" and int(s["number"]) == 24, "glyph ䷗ number 24")
	_check(s["leds"] == [false, false, true, false, false, false], "six LEDs, line 3 on")
	_check((s["forecast"] as Array).size() == 3 and String(s["forecast"][0]).ends_with("p 0.41"), "forecast top-3 with p: %s" % [s["forecast"]])
	_check((s["sparkline"] as PackedFloat32Array).size() == 1, "sparkline carries the ring")
