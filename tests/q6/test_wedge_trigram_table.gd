extends SceneTree

## B6: ONE wedge -> trigram table. A bijection Z8 -> Q3, a Gray ring (adjacent
## wedges differ by exactly one line), the half turn a constant XOR, and every
## surface that used to keep its own copy now reads this one.

const WedgeTrigram := preload("res://scripts/logic/q6/wedge_trigram.gd")
const KingWenScript := preload("res://scripts/logic/q6/king_wen.gd")
const FlyBrainScript := preload("res://scripts/logic/brain/fly_brain.gd")
const FlyConnectomeScript := preload("res://scripts/logic/brain/fly_connectome.gd")

var failures: int = 0


func check(ok: bool, label: String) -> void:
	if ok:
		print("PASS: ", label)
	else:
		failures += 1
		print("FAIL: ", label)


func _init() -> void:
	print("\n--- TEST WEDGE -> TRIGRAM TABLE ---")
	_test_bijection()
	_test_gray_ring()
	_test_headings()
	_test_one_table_everywhere()
	if failures == 0:
		print("--- ALL WEDGE TRIGRAM TESTS PASSED ---\n")
		quit(0)
	else:
		print("--- WEDGE TRIGRAM TESTS FAILED: ", failures, " ---\n")
		quit(1)


static func _popcount3(x: int) -> int:
	return (x & 1) + ((x >> 1) & 1) + ((x >> 2) & 1)


func _test_bijection() -> void:
	check(WedgeTrigram.TRIGRAM.size() == 8 and WedgeTrigram.WEDGE.size() == 8, "eight wedges, eight trigrams")
	var seen := {}
	for w in range(8):
		var t: int = WedgeTrigram.trigram(w)
		check(t >= 0 and t < 8, "wedge %d names a trigram code (%d)" % [w, t])
		seen[t] = true
		check(WedgeTrigram.wedge_of_trigram(t) == w, "trigram %d maps back to wedge %d" % [t, w])
	check(seen.size() == 8, "every trigram is used exactly once: the table is a bijection")
	check(WedgeTrigram.trigram(0) == 0, "wedge 0 (North) is Kun, as fly_central_complex says")


func _test_gray_ring() -> void:
	for w in range(8):
		var a: int = WedgeTrigram.trigram(w)
		var b: int = WedgeTrigram.trigram(w + 1)
		check(_popcount3(a ^ b) == 1, "wedge %d -> %d changes exactly one line" % [w, (w + 1) % 8])
		check(a == (w ^ (w >> 1)), "wedge %d is the reflected Gray code" % w)
		check(WedgeTrigram.trigram(w + 4) == (a ^ WedgeTrigram.HALF_TURN_MASK),
			"a half turn from wedge %d is XOR 0b110" % w)
	check(WedgeTrigram.trigram(-1) == WedgeTrigram.trigram(7) and WedgeTrigram.trigram(9) == WedgeTrigram.trigram(1),
		"wedge indices wrap round the ring")


func _test_headings() -> void:
	for w in range(8):
		var rad: float = float(w) * TAU / 8.0
		check(WedgeTrigram.wedge_of_heading(rad) == w, "the centre of wedge %d falls in wedge %d" % [w, w])
		check(WedgeTrigram.wedge_of_heading(rad + 0.3) == w, "and a little clockwise of it too")
	check(WedgeTrigram.wedge_of_heading(-0.1) == 0 and WedgeTrigram.wedge_of_heading(TAU - 0.1) == 0,
		"either side of north is wedge 0")


func _test_one_table_everywhere() -> void:
	# Labels agree with the codes, glyph for glyph.
	for w in range(8):
		var t: int = WedgeTrigram.trigram(w)
		var want: String = WedgeTrigram.HANZI[t] + " " + KingWenScript.trigram_glyph(t)
		check(WedgeTrigram.label(w) == want, "wedge %d label is %s" % [w, want])
	# KingWen (peer sheet, dashboard) is the same table, not a copy.
	check(KingWenScript.WEDGE_TRIGRAM == WedgeTrigram.TRIGRAM, "KingWen.WEDGE_TRIGRAM is the canonical table")
	for w in range(8):
		var rad: float = float(w) * TAU / 8.0
		check(KingWenScript.heading_glyph(rad) == KingWenScript.trigram_glyph(WedgeTrigram.trigram(w)),
			"KingWen.heading_glyph names wedge %d from the one table" % w)
	# PORT SPLIT (s1 brain): the radar's three checks (TRIGRAM_NAMES == LABELS,
	# eight BIO_SECTOR_NAMES, each carrying its wedge's hanzi) need
	# scripts/brain/fly_calcium_radar_2d.gd, a UI file of the screen step; they
	# are the deferred part tests/test_wedge_trigram_table_ui.gd in the ledger.
	# The brain tiers: `dominant_trigram` (what the Qwen voice hears) names the
	# wedge's trigram from the one table, and both tiers hold the same table.
	check(FlyConnectomeScript.TRIGRAM_NAMES == FlyBrainScript.TRIGRAM_NAMES,
		"both brain tiers name wedges with the same table")
	for w in range(8):
		var t: int = WedgeTrigram.trigram(w)
		check(FlyBrainScript.TRIGRAM_NAMES[w] == FlyBrainScript.TRIGRAM_NAMES_BY_CODE[t],
			"brain wedge %d is named for trigram code %d" % [w, t])
		check(_same_trigram_hanzi(String(FlyBrainScript.TRIGRAM_NAMES[w]).substr(0, 1), WedgeTrigram.HANZI[t]),
			"brain wedge %d hanzi matches the radar's %s" % [w, WedgeTrigram.HANZI[t]])


## The brain keeps traditional hanzi (兌 離), the radar simplified (兑 离).
static func _same_trigram_hanzi(a: String, b: String) -> bool:
	const TRAD_TO_SIMP := {"兌": "兑", "離": "离"}
	return String(TRAD_TO_SIMP.get(a, a)) == b
