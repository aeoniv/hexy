extends SceneTree
## (game step 1) The one cast: shake + brain -> 3 coins -> the line; the standard method;
## final after six; the result's names, numbers, moving lines and reading.
const Cast := preload("res://scripts/logic/q6/cast.gd")
const KW := preload("res://scripts/logic/q6/king_wen.gd")
const RD := preload("res://scripts/logic/q6/readings.gd")
var failures: int = 0
var checks: int = 0

func check(ok: bool, label: String) -> void:
	checks += 1
	print("PASS: " if ok else "FAIL: ", label)
	if not ok: failures += 1

func _initialize() -> void:
	check(is_equal_approx(Cast.shake_strength([9.8, 18.0, 25.81, 12.0]), 16.0), "strength = the peak above gravity")
	check(Cast.shake_strength([9.0, 9.81]) == 0.0, "no shake reads 0")
	check(Cast.line_of([1, 1, 1]) == 9 and Cast.line_of([0, 0, 0]) == 6 and Cast.line_of([1, 0, 0]) == 7 and Cast.line_of([1, 1, 0]) == 8, "heads 3, tails 2: 9 6 7 8")
	check(Cast.coins_of(14.2, 0.37, 99) == Cast.coins_of(14.2, 0.37, 99), "the same cause gives the same coins")
	# the coins follow both causes, and over many shakes the standard odds hold (1/8, 3/8, 3/8, 1/8)
	var counts: Dictionary = {6: 0, 7: 0, 8: 0, 9: 0}
	var brain_moves: int = 0
	for i in range(4000):
		var st: float = 6.0 + float(i % 400) * 0.037
		var v: int = Cast.line_of(Cast.coins_of(st, 0.5, i))
		counts[v] += 1
		if Cast.coins_of(st, 0.2, i) != Cast.coins_of(st, 0.8, i):
			brain_moves += 1
	check(absf(counts[6] / 4000.0 - 0.125) < 0.03 and absf(counts[9] / 4000.0 - 0.125) < 0.03 and absf(counts[7] / 4000.0 - 0.375) < 0.04 and absf(counts[8] / 4000.0 - 0.375) < 0.04,
		"three-coin odds: 6=%d 7=%d 8=%d 9=%d of 4000" % [counts[6], counts[7], counts[8], counts[9]])
	check(brain_moves > 2500, "the fly brain's value changes the coins (%d of 4000)" % brain_moves)
	# a session: weak shakes do not count, six lines and it is final
	var s = Cast.Session.new("question", "Where now?")
	check(s.shake(3.0, 0.5, 1).is_empty() and s.throws.is_empty(), "a shake under %.0f m/s2 is not a line" % Cast.SHAKE_MIN)
	var causes: Array = []
	for i in range(6):
		causes.append(s.shake(8.0 + i, 0.3, 1000 + i))
	check(s.done() and s.throws.size() == 6 and s.shake(20.0, 0.9, 7).is_empty() and s.throws.size() == 6, "six lines and the cast is final")
	var c0: Dictionary = causes[0]
	check(int(c0.line) == 1 and (c0.coins as Array).size() == 3 and int(c0.value) == Cast.line_of(c0.coins) and float(c0.strength) == 8.0 and float(c0.brain) == 0.3, "the cause: strength, brain, 3 coins, the line")
	var txt: String = Cast.cause_text(c0)
	check(txt.begins_with("Line 1: shake 8.0, brain 0.30 -> coins ") and txt.contains("-> %d " % int(c0.value)), "the cause in chat: " + txt)
	# the result, standard method: 6 and 9 move and give the relating figure
	var r: Dictionary = Cast.result_of([7, 9, 8, 6, 7, 8])
	check(int(r.bits) == 0b010011 and int(r.moving) == 0b001010 and int(r.relating) == 0b011001, "bits, moving, relating")
	check(int(r.number) == KW.number(0b010011) and String(r.name) == KW.name(0b010011) and int(r.relating_number) == KW.number(0b011001), "both King Wen numbers and names")
	check(r.moving_lines == [2, 4] and (r.line_meanings as Array).size() == 2 and String(r.reading) == RD.reading(int(r.number)), "moving lines 2 and 4 with their meanings")
	var lines: Array[String] = Cast.result_lines(r)
	check(lines[0] == "%d %s -> %d %s. Moving: 2, 4." % [int(r.number), r.name, int(r.relating_number), r.relating_name] and lines.size() == 4, "chat: " + lines[0])
	var still: Dictionary = Cast.result_of([7, 7, 7, 7, 7, 7])
	check(int(still.number) == 1 and int(still.relating_number) == 1 and Cast.result_lines(still)[0].ends_with("it holds."), "no moving line: it holds")
	# the readings: 64, plain, short, one meaning per line place
	var ok_len: bool = RD.READING.size() == 64 and RD.THEME.size() == 64
	for t in RD.READING:
		ok_len = ok_len and t.length() <= 120 and t.length() > 10
	check(ok_len, "64 readings, each a short plain line")
	check(RD.line_meaning(29, 1).begins_with("At the start of the danger") and RD.line_meaning(29, 6).contains("the danger"), "a line meaning per changing line")
	print("PASS %d/%d" % [checks - failures, checks])
	# (b190, owner: cast by tapping Hexy) a tap's timing and the brain make the line
	var t := Cast.Session.new("tap")
	var tc: Array = []
	for i in range(6):
		tc.append(t.tap(300 + i * 137, 0.4, 50 + i))
	check(t.done() and t.throws.size() == 6 and t.tap(500, 0.4, 9).is_empty(), "six taps, six lines, then final")
	var tt: String = Cast.cause_text(tc[0])
	check(tt.begins_with("Line 1: tap after 300 ms, brain 0.40 -> coins ") and [6, 7, 8, 9].has(int(tc[0].value)), "the tap's cause in chat: " + tt)
	quit(1 if failures > 0 else 0)
