extends SceneTree
## (port batch 5) ix64-hexy tests/cast_smoke.gd, paths only (cast.gd -> scripts/integration/
## oracle_cast.gd, ledger.gd -> cast_ledger.gd). Not carried: "signed and in the tangle" (the
## original tangle.gd and the ledger state file); tests/port/test_reflect_oracle.gd signs a cast
## with cast_ledger.gd and checks the receipt instead.
## CAST SMOKE — three coins thrown six times, signed, and still there tomorrow.
##
## V9 step 2. WHAT THIS PINS, and every one of them is a gate the step writes
## down:
##
##   1. A TAP IS A THROW, and a throw is three coins: 6, 7, 8 or 9. The odds are
##      driven over four thousand seeded throws and have to land inside two
##      sigma of 1/8, 3/8, 3/8, 1/8 — a distribution, not a spot check.
##   2. THE THROW IS SEEDED from the synced millisecond, the caster and the
##      throw's index, so a record REPLAYS: the same three facts always draw the
##      same value, and a different one of the three draws a different one.
##      Nothing here touches the global RNG.
##   3. SIX THROWS ARE TWO FIGURES, derived by ONE helper each: the lines, the
##      moving marks and the transformed figure all fall out of the six values.
##      Five hand-worked cases, and a cast with nothing old in it HOLDS.
##   4. NO DURATION IS READ. A press and a release is one throw however long the
##      finger stayed, and a doubled event is still one throw.
##   5. AN ABANDONED CAST IS THROWN AWAY WHOLE. Twenty seconds with no thumb,
##      and there is no half-figure, nothing signed and nothing written.
##   6. THE SIXTH THROW MAKES A RECORD: the eight fields, the six throws, both
##      numbers, the source, an empty witness list, the caster's stable id, the
##      synced second, and the place — or NULL, never a dictionary at zero by
##      zero.
##   7. IT IS SIGNED WITH THIS PHONE'S ONE KEY and appended to the tangle as a
##      receipt, verifiable against the public half, and it MOVES NO 機.
##   8. IT SURVIVES A REBOOT. Written to `user://cast.cfg`, read back by a
##      second Cast that shares nothing with the first but the path.
##   9. AND BOTH SLOTS SHOW IT. The figure lands in `now` and the one it walks
##      toward in `becomes`, derived from the same six throws.
##
## Prints === ALL PASS === or fails.

const Cast = preload("res://scripts/integration/oracle_cast.gd")
const Ledger = preload("res://scripts/integration/cast_ledger.gd")
const Hexagram = preload("res://scripts/logic/q6/hexagram.gd")
const Surface = preload("res://scripts/integration/oracle_surface.gd")

## Nothing here writes where a real phone keeps its own answers — the same idiom
## `oracle_surface_smoke` and `ledger_smoke` use.
const STORE := "user://cast_smoke.cfg"
const KEY := "user://cast_smoke_key.pem"
const TANGLE := "user://cast_smoke_tangle.json"

## A tap a person means: fast enough that nobody would call it a hold.
const QUICK := 90
## A press a person means to be a press. NEITHER IS READ ANY MORE, and that is
## the point of keeping both: the same throw comes out of either.
const HELD := 700

## How many throws the odds are measured over, and how wide the gate is. Four
## thousand is enough that two sigma on the rarest outcome (1/8) is under a
## percentage point, and 2σ is the honest gate for a distribution nobody is
## allowed to tune.
const ODDS_THROWS := 4000
const SIGMAS := 2.0

const MIN_CHECKS := 150

var _checks := 0
var _fails := 0


func _check(cond: bool, what: String) -> void:
	_checks += 1
	if cond:
		print("PASS ", what)
	else:
		printerr("FAIL ", what)
		_fails += 1


func _initialize() -> void:
	_wipe()
	_a_tap_is_a_throw()
	_the_odds_are_three_coins()
	_a_seed_replays()
	_six_throws_are_two_figures()
	_an_abandoned_cast_is_thrown_away()
	_the_record_is_the_eight_fields()
	pass  # (port batch 5) not carried: _it_is_signed_and_in_the_tangle()
	_it_survives_a_reboot()
	_the_figures_land_in_the_two_slots()
	_wipe()
	print("checks: ", _checks, " (floor ", MIN_CHECKS, ")")
	if _checks < MIN_CHECKS:
		_fails += 1
		printerr("FAIL only ", _checks, " checks ran; the floor is ", MIN_CHECKS)
	if _fails == 0:
		print("=== ALL PASS ===")
	quit(0 if _fails == 0 else 1)


func _wipe() -> void:
	for p: String in [STORE, KEY, TANGLE]:
		if FileAccess.file_exists(p):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(p))


## A Cast with nowhere real to write, nothing to sign with, and a WOUND CLOCK —
## `wall_ms` is what seeds every throw, so the whole of a cast is provable with
## no key, no tangle and no clock but the one this file sets.
func _bare(at: int = 1_700_000_000_000) -> RefCounted:
	var c = Cast.new()
	c.store_path = STORE
	c.caster_id = "cafebabe0d15ea5e"
	c.wall_ms = at
	return c


## One tap, at `t`, lasting `ms`. Returns the moment the finger came off.
func _tap(c: RefCounted, t: int, ms: int) -> int:
	c.press(t)
	c.release(t + ms)
	return t + ms


# ── 1. a tap is a throw ─────────────────────────────────────────────────────


func _a_tap_is_a_throw() -> void:
	print("\n-- one tap is one throw of three coins, bottom line first --")
	var c := _bare()
	_check(not c.active(), "a fresh cast is not in progress")
	_check(c.drawn() == 0, "...and has thrown nothing")
	_check(c.last().is_empty(), "...and remembers no cast")

	var seen: Array = []
	c.throw_made.connect(func(i: int, v: int): seen.append([i, v]))
	var t := 1000
	for i in 5:
		# EVERY THROW IS A DIFFERENT MILLISECOND, the way six taps really are.
		c.wall_ms = 1_700_000_000_000 + i * 900
		t = _tap(c, t, QUICK if i % 2 == 0 else HELD) + 800
		_check(c.drawn() == i + 1, "tap %d makes throw %d" % [i + 1, i + 1])
		_check(Cast.VALUES.has(int(c.throws()[i])),
			"...and it is one of 6, 7, 8, 9: %d" % int(c.throws()[i]))
		_check(c.active(), "...and the cast is still in progress")
	_check(seen.size() == 5, "five throws were announced, one each")
	for i in seen.size():
		_check(int(seen[i][0]) == i + 1, "...throw %d announced itself by number" % [i + 1])
		_check(int(seen[i][1]) == int(c.throws()[i]), "...and by its value")

	# THE LINES AND THE MARKS ARE DERIVED, NOT DECIDED. Whatever the coins came
	# up, the face and the mark follow from the value and from nothing else.
	for i in 5:
		var v := int(c.throws()[i])
		_check(bool(c.lines()[i]) == (v == 7 or v == 9),
			"throw %d is %d, so its line is %s" % [i + 1, v,
				"yang" if (v == 7 or v == 9) else "yin"])
		_check(bool(c.moving()[i]) == (v == 6 or v == 9),
			"...and it moves only if it is old")

	# NO DURATION IS READ. The same three facts draw the same value whether the
	# finger stayed 90 ms or 700 — which is the whole of what step 2 took out.
	var quick := _bare(1_700_000_777_000)
	var held := _bare(1_700_000_777_000)
	_tap(quick, 500, QUICK)
	_tap(held, 500, HELD)
	_check(int(quick.throws()[0]) == int(held.throws()[0]),
		"a quick tap and a held press are the same throw")

	# A DOUBLED EVENT IS STILL ONE THROW — the mouse Godot emulates from touch.
	var e := _bare()
	e.press(100)
	e.press(120)
	_check(e.drawn() == 0, "a doubled press throws nothing on the way down")
	e.release(200)
	e.release(220)
	_check(e.drawn() == 1, "...and a doubled release is one throw")

	# AND A SEVENTH TAP DOES NOTHING, because a cast is six throws.
	var f := _bare()
	for i in 6:
		f.wall_ms = 1_700_000_000_000 + i * 700
		_tap(f, 1000 + i * 900, QUICK)
	_check(f.drawn() == 0 and not f.active(),
		"the sixth throw finishes the cast and clears the stage")
	_check(not f.last().is_empty(), "...and a record is what it left behind")


# ── 2. the odds are three coins ─────────────────────────────────────────────


## A DISTRIBUTION, NOT A SPOT CHECK. Four thousand seeded throws, and each of the
## four values has to land inside two standard deviations of what three coins
## really give. A generator that quietly drew 6 and 9 too often would be an
## oracle with its thumb on the scale, and no single throw could ever show it.
func _the_odds_are_three_coins() -> void:
	print("\n-- 6 and 9 fall one time in eight, 7 and 8 three times in eight --")
	var count := {6: 0, 7: 0, 8: 0, 9: 0}
	for i in ODDS_THROWS:
		# A DIFFERENT MILLISECOND EACH TIME, which is what a real cast has.
		var v := Cast.throw_value(1_700_000_000_000 + i * 37, "cafebabe0d15ea5e",
			i % 6)
		_check_silent(Cast.VALUES.has(v), "throw %d is a coin value" % i)
		count[v] = int(count[v]) + 1
	var want := {6: 1.0 / 8.0, 7: 3.0 / 8.0, 8: 3.0 / 8.0, 9: 1.0 / 8.0}
	for v: int in [6, 7, 8, 9]:
		var p: float = want[v]
		var mean := p * float(ODDS_THROWS)
		var sigma := sqrt(float(ODDS_THROWS) * p * (1.0 - p))
		var got := float(count[v])
		_check(absf(got - mean) <= SIGMAS * sigma,
			"%d came up %d times; %d ± %d is two sigma"
			% [v, int(got), int(round(mean)), int(round(SIGMAS * sigma))])
	_check(int(count[6]) + int(count[7]) + int(count[8]) + int(count[9])
		== ODDS_THROWS, "and every throw was one of the four")
	# ...AND NOBODY ELSE'S SHUFFLE MOVES A CAST. `randomize()` reseeds the GLOBAL
	# generator, which every other node in the process shares; a throw drawn from
	# it could never be replayed.
	var src := FileAccess.get_file_as_string("res://scripts/integration/oracle_cast.gd")
	_check(src.contains("RandomNumberGenerator.new()"),
		"a throw is drawn from a generator of its own")
	_check(src.contains("rng.seed = seed_of("), "...seeded explicitly")
	_check(src.contains("rng.randi_range("), "...and drawn off that generator")
	_check(not src.contains("randomize()"), "...and never from the global RNG")


## The odds loop makes four thousand assertions and only their failures are
## interesting; this keeps the count honest without four thousand PASS lines.
func _check_silent(cond: bool, what: String) -> void:
	_checks += 1
	if not cond:
		printerr("FAIL ", what)
		_fails += 1


# ── 3. a seed replays ───────────────────────────────────────────────────────


func _a_seed_replays() -> void:
	print("\n-- the same millisecond, caster and index draw the same value --")
	var when := 1_700_000_123_456
	var who := "cafebabe0d15ea5e"
	for i in 6:
		var a := Cast.throw_value(when, who, i)
		var b := Cast.throw_value(when, who, i)
		_check(a == b, "throw %d replays to the same value: %d" % [i, a])
	# ...AND EACH OF THE THREE FACTS REALLY CHANGES IT. A seed that ignored one
	# of them would make six identical throws, or two phones one cast.
	var base := Cast.seed_of(when, who, 0)
	_check(Cast.seed_of(when + 1, who, 0) != base, "a different millisecond is a different seed")
	_check(Cast.seed_of(when, "another0000beef", 0) != base, "...so is a different caster")
	_check(Cast.seed_of(when, who, 1) != base, "...and so is a different throw index")

	# AND A WHOLE CAST REPLAYS OFF WHAT IT KEPT. The moments it recorded and the
	# caster's id draw the same six values again, one at a time.
	var c := _bare()
	var t := 1000
	for i in 6:
		c.wall_ms = when + i * 1100
		t = _tap(c, t, QUICK) + 700
		if i < 5:
			pass
	var rec: Dictionary = c.last()
	_check(rec.get("throws", []).size() == 6, "a whole cast was thrown")
	var again: Array = []
	for i in 6:
		again.append(Cast.throw_value(when + i * 1100, "cafebabe0d15ea5e", i))
	_check(rec["throws"] == again,
		"...and its six throws are drawn again from their own seeds: %s vs %s"
		% [str(rec["throws"]), str(again)])


# ── 4. six throws are two figures ───────────────────────────────────────────


## FIVE HAND-WORKED CASES, each one a row a reader can check against a printed
## chart: the six values bottom-first, the King Wen number they make, and the
## number the moving lines walk to.
##
## THE OWNER'S NOTE SAID 7 8 9 7 6 8 → 21. It is 55. The six values bottom-first
## are yang, yin, yang, yang, yin, yin — fire below thunder, which is 55 Feng —
## and turning its two old lines (3 and 5) over gives 17 Sui, which IS the number
## the note gives for the transformed figure. 21 has neither of those trigrams
## and no reading of those six digits produces it. The table this repo counts in
## is `hexagram.gd`'s own King Wen grid, and it is what both numbers come from.
const CASES := [
	{"throws": [7, 8, 9, 7, 6, 8], "primary": 55, "transformed": 17,
		"moving": [false, false, true, false, true, false]},
	{"throws": [7, 7, 7, 7, 7, 7], "primary": 1, "transformed": 1,
		"moving": [false, false, false, false, false, false]},
	{"throws": [9, 9, 9, 9, 9, 9], "primary": 1, "transformed": 2,
		"moving": [true, true, true, true, true, true]},
	{"throws": [6, 6, 6, 6, 6, 6], "primary": 2, "transformed": 1,
		"moving": [true, true, true, true, true, true]},
	{"throws": [8, 7, 8, 8, 9, 8], "primary": 29, "transformed": 7,
		"moving": [false, false, false, false, true, false]},
]


func _six_throws_are_two_figures() -> void:
	print("\n-- the lines, the marks and the figure it walks to are derived --")
	for row: Dictionary in CASES:
		var t: Array = row["throws"]
		var tag := str(t)
		_check(Cast.number_from(t) == int(row["primary"]),
			"%s is %d" % [tag, int(row["primary"])])
		_check(Cast.transformed_number(t) == int(row["transformed"]),
			"...and walks to %d" % int(row["transformed"]))
		_check(Cast.moving_from(t) == row["moving"], "...moving on %s" % str(row["moving"]))
		# THE LINES ARE THE VALUES' OWN FACES, and the transform turns over the
		# old ones and nothing else.
		var lines: Array = Cast.lines_from(t)
		var walked: Array = Cast.transformed_from(t)
		for i in 6:
			var v: int = t[i]
			_check(bool(lines[i]) == (v == 7 or v == 9),
				"%s: line %d is %s" % [tag, i + 1, "yang" if bool(lines[i]) else "yin"])
			if bool(row["moving"][i]):
				_check(bool(walked[i]) != bool(lines[i]),
					"%s: line %d moves, so it turns over" % [tag, i + 1])
			else:
				_check(bool(walked[i]) == bool(lines[i]),
					"%s: line %d is still, so it stays" % [tag, i + 1])
		# AND THE RECORD'S OWN TWO NUMBERS ARE THOSE TWO NUMBERS.
		var rec := Cast.make_record("who", 1, null, t)
		_check(int(rec["primary"]) == int(row["primary"])
				and int(rec["transformed"]) == int(row["transformed"]),
			"...and a record carries both numbers")
		_check(Cast.number_of(rec) == int(row["primary"])
				and Cast.transformed_of(rec) == int(row["transformed"]),
			"...which are the ones read back off it")
		_check(Cast.bits_of(rec) == Hexagram.bits_from(lines),
			"...over the same six bits `hexagram.gd` counts in")

	# A CAST WITH NOTHING OLD IN IT HOLDS: it walks to itself, and the glass says
	# so with one word rather than by drawing the same figure twice unlabelled.
	_check(not Cast.any_moving([7, 8, 7, 8, 7, 8]), "a cast with no old line moves nowhere")
	_check(Cast.transformed_from([7, 8, 7, 8, 7, 8]) == Cast.lines_from([7, 8, 7, 8, 7, 8]),
		"...so the figure it walks to is itself")
	_check(Cast.any_moving([7, 8, 7, 8, 7, 6]), "one old line is enough to move")
	# AND A VALUE THAT IS NOT A COIN VALUE IS NOT BELIEVED.
	_check(Cast.lines_from([3, 3, 3, 3, 3, 3]) == [false, false, false, false, false, false],
		"a value that is not a throw reads as young yin, never as a crash")


# ── 5. an abandoned cast is thrown away ─────────────────────────────────────


func _an_abandoned_cast_is_thrown_away() -> void:
	print("\n-- twenty seconds with no thumb, and there is no half-figure --")
	_wipe()
	var c := _bare()
	var cancels: Array = []
	var dones: Array = []
	c.cast_cancelled.connect(func(): cancels.append(true))
	c.cast_done.connect(func(_r: Dictionary, _rc: Dictionary): dones.append(true))
	var t := 1000
	var touched := 0
	for i in 3:
		c.wall_ms = 1_700_000_000_000 + i * 800
		touched = _tap(c, t, QUICK)
		t = touched + 500
	_check(c.drawn() == 3, "three throws are on the stage")
	c.tick(touched + Cast.TIMEOUT_MS - 1)
	_check(c.drawn() == 3 and cancels.is_empty(), "a cast is not cancelled early")
	c.tick(touched + Cast.TIMEOUT_MS)
	_check(cancels.size() == 1, "...and is cancelled when the timeout runs out")
	_check(dones.is_empty(), "...with nothing signed")
	_check(c.drawn() == 0 and not c.active(), "...and nothing left on the stage")
	_check(c.last().is_empty(), "...and no record kept")
	_check(not FileAccess.file_exists(STORE), "...and nothing written to disk")
	c.tick(touched + Cast.TIMEOUT_MS * 3)
	_check(cancels.size() == 1, "an idle surface raises no second cancellation")

	# A FINGER STILL ON THE GLASS TIMES OUT LIKE ANYTHING ELSE. A press whose
	# release never came — the app backgrounded, the event eaten by the window —
	# is a cast held open forever if abandonment is only checked between throws.
	var s := _bare()
	var scancels: Array = []
	s.cast_cancelled.connect(func(): scancels.append(true))
	var st := 1000
	for i in 4:
		s.wall_ms = 1_700_000_000_000 + i * 800
		st = _tap(s, st, QUICK) + 500
	s.press(st + 100)
	_check(s.drawn() == 4 and s.active(), "four throws and a finger still on the glass")
	s.tick(st + 100 + Cast.TIMEOUT_MS - 1)
	_check(scancels.is_empty(), "...not cancelled a millisecond early")
	s.tick(st + 100 + Cast.TIMEOUT_MS)
	_check(scancels.size() == 1, "...but a stuck finger times out like anything else")
	_check(s.drawn() == 0 and not s.active(), "...and leaves nothing on the stage")

	# AND A FINGER THAT WANDERED OFF THE CREATURE LEAVES NO HALF-PRESS BEHIND.
	var w := _bare()
	w.press(1000)
	w.abandon_press()
	_check(w.drawn() == 0 and not w.active(), "a press taken back throws nothing")
	w.release(1100)
	_check(w.drawn() == 0, "...and the release that follows it is not a throw")


# ── 6. the record is the eight fields ───────────────────────────────────────


## Throw a whole figure, one throw per millisecond stamp, and hand back the
## record it made.
func _throw(c: RefCounted, at: int = 1_700_000_000_000) -> Dictionary:
	var t := 1000
	for i in 6:
		c.wall_ms = at + i * 1000
		t = _tap(c, t, QUICK) + 600
	return c.last()


func _the_record_is_the_eight_fields() -> void:
	print("\n-- six throws make a CastRecord, and where is null when it is --")
	_wipe()
	var c := _bare()
	var done: Array = []
	c.cast_done.connect(func(r: Dictionary, rc: Dictionary): done.append([r, rc]))
	var rec := _throw(c)
	_check(done.size() == 1, "the sixth throw finishes the cast")
	_check(int(rec["v"]) == Cast.RECORD_VERSION, "the record says which format it is")
	_check(int(rec["v"]) == 2, "...and it is version 2, which carries throws")
	_check((rec["throws"] as Array).size() == 6,
		"...and carries the six throws, bottom first")
	for v: int in rec["throws"]:
		_check(Cast.VALUES.has(v), "...every one of them a coin value: %d" % v)
	_check(int(rec["primary"]) == Cast.number_from(rec["throws"]),
		"...the number they make")
	_check(int(rec["transformed"]) == Cast.transformed_number(rec["throws"]),
		"...and the number they walk to")
	_check(not rec.has("lines") and not rec.has("moving"),
		"...and the lines and marks are NOT written down beside them")
	_check(String(rec["source"]) == "taps", "...it says a thumb made it")
	_check(rec["witnesses"] == [], "...with an empty witness list, in the format")
	_check(String(rec["caster"]) == "cafebabe0d15ea5e", "...and who cast it")
	_check(rec["where"] == null, "...and NULL where, when nothing knows where")
	_check(int(rec["when"]) > 1_600_000_000, "...and a real second, not a tick count")
	_check(rec.size() == 9, "nine keys: the eight fields and the version")
	_check(Cast.is_record(rec), "the record is a record by its own shape check")
	_check(c.drawn() == 0 and not c.active(), "the stage is clear behind it")

	# ── THE SYNCED SECOND ────────────────────────────────────────────────────
	_check(Cast.synced_unix(1_700_000_000_000, 0.0) == 1_700_000_000,
		"with no room to sync to, `when` is this phone's own second")
	_check(Cast.synced_unix(1_700_000_000_000, 1500.0) == 1_700_000_001,
		"...and a room a second and a half ahead moves it")
	_check(Cast.synced_unix(1_700_000_000_000, -2000.0) == 1_699_999_998,
		"...in both directions")
	# AND THE OFFSET IS FOLDED INTO THE SEED TOO, because the millisecond a throw
	# is drawn from is the SYNCED one.
	var off := _bare(-1)
	off.clock_offset_ms = 2500.0
	_check(off.synced_ms() > 0, "a phone with no override reads its own clock")

	# ── AND A PLACE, WHEN THE PLACE ORGAN HAS ONE ────────────────────────────
	var p := _bare()
	p.where = {"lat": 51.5074, "lon": -0.1278, "acc": 12.0}
	var prec := _throw(p, 1_700_000_500_000)
	_check(prec["where"] is Dictionary, "a fix on the phone is a place in the record")
	_check(is_equal_approx(float((prec["where"] as Dictionary)["lat"]), 51.5074),
		"...and it is the fix that was there")
	# THE PLACE IS IN THE HASH, so a record cannot be moved after it is signed.
	var moved := prec.duplicate(true)
	moved["where"] = {"lat": 48.8566, "lon": 2.3522, "acc": 12.0}
	_check(Cast.record_hash(moved) != Cast.record_hash(prec),
		"...and moving it changes the record's name")
	# AND SO ARE THE THROWS — including the difference between a 6 and an 8,
	# which are the same LINE and not the same cast.
	var swapped := prec.duplicate(true)
	var t6: Array = (prec["throws"] as Array).duplicate()
	t6[0] = 6 if int(t6[0]) == 8 else 8
	swapped["throws"] = t6
	_check(Cast.record_hash(swapped) != Cast.record_hash(prec),
		"a 6 where an 8 was is a different record, though the line is the same")
	_check(Cast.record_hash(prec) == Cast.record_hash(prec.duplicate(true)),
		"and the same record hashes the same twice")

	# ...AND A RECORD THAT IS NOT ONE IS NOT BELIEVED.
	_check(not Cast.is_record(null), "null is not a record")
	_check(not Cast.is_record({"v": 2}), "a dictionary missing its throws is not one")
	var short := rec.duplicate(true)
	short["throws"] = [7, 8]
	_check(not Cast.is_record(short), "and a figure with two throws in it is not one")
	var junk := rec.duplicate(true)
	junk["throws"] = [7, 8, 7, 8, 7, 4]
	_check(not Cast.is_record(junk), "...nor one with a value no coin can make")


# ── 7. signed, and in the tangle ────────────────────────────────────────────


# ── 8. it survives a reboot ─────────────────────────────────────────────────


func _it_survives_a_reboot() -> void:
	print("\n-- and it is still there when the phone comes back --")
	_wipe()
	var c := _bare()
	var kept := _throw(c, 1_700_003_000_000)
	_check(FileAccess.file_exists(STORE), "the cast was written to disk")
	_check(Cast.STORE_PATH == "user://cast.cfg", "and the store is a file of its own")
	_check(Cast.STORE_PATH != Surface.PATH, "...not a second key in surface.cfg")

	# THE REBOOT: a new object, a cold read, and the figure has to come back
	# whole — the six throws, and both numbers derived from them again.
	var back = Cast.new()
	back.store_path = STORE
	_check(back.load_state(), "a cold Cast reads the file back")
	_check(back.last() == kept, "...and the record is the one that was thrown")
	_check(back.last()["throws"] == kept["throws"], "...throw for throw")
	_check(Cast.number_of(back.last()) == Cast.number_of(kept)
			and Cast.transformed_of(back.last()) == Cast.transformed_of(kept),
		"...and both figures come back with it")
	_check(back.last_receipt() == c.last_receipt(), "...and its receipt's name with it")
	_check(Cast.record_hash(back.last()) == Cast.record_hash(kept),
		"...and it hashes to the same name it was signed under")

	# A TORN OR HAND-EDITED FILE READS AS A PHONE THAT HAS NEVER CAST.
	var cfg := ConfigFile.new()
	cfg.set_value(Cast.SECTION, "record", {"v": 2, "throws": "not an array"})
	cfg.save(STORE)
	var torn = Cast.new()
	torn.store_path = STORE
	_check(not torn.load_state(), "a record that is not one is refused")
	_check(torn.last().is_empty(), "...and nothing is left behind by refusing it")
	# AND SO DOES A VERSION 1 RECORD, which carried lines and marks and no
	# throws: it cannot be replayed, and a cast that cannot be replayed is not
	# one this build can claim to hold.
	var old := ConfigFile.new()
	old.set_value(Cast.SECTION, "record", {"v": 1, "when": 1, "caster": "x",
		"source": "taps", "lines": [true, false, true, false, true, false],
		"moving": [false, false, false, false, false, false], "witnesses": []})
	old.save(STORE)
	var v1 = Cast.new()
	v1.store_path = STORE
	_check(not v1.load_state(), "a version 1 record has no throws and is refused")
	# AND SO DOES NO FILE AT ALL.
	_wipe()
	var fresh = Cast.new()
	fresh.store_path = STORE
	_check(not fresh.load_state(), "a phone that has never cast reads nothing")
	_check(fresh.last().is_empty(), "...and knows it")
	_check(fresh.line() == "cast: none", "...and says so in one line")


# ── 9. and the figures land in the two slots ────────────────────────────────


func _the_figures_land_in_the_two_slots() -> void:
	print("\n-- the cast is the top figure, and what it walks to is the bottom --")
	_wipe()
	var s = Surface.new()
	s.show_surface(true)
	s.fit(Vector2(1080, 2400), Rect2(), 0.0)
	_check(not s.cast_known(), "a surface that has never cast shows ghosts")
	_check(s.cast != null, "the surface owns a cast")

	var done: Array = []
	s.cast.cast_done.connect(func(r: Dictionary, _rc: Dictionary):
		done.append(r)
		s.show_cast(r))
	s.cast.store_path = STORE
	s.cast.caster_id = "cafebabe0d15ea5e"
	var t := 1000
	for i in 6:
		s.cast.wall_ms = 1_700_004_000_000 + i * 1000
		t = _tap(s.cast, t, QUICK) + 600
	_check(done.size() == 1, "a cast on the surface finishes")
	var rec: Dictionary = done[0]
	_check(s.cast_known(), "...and both slots know a figure now")
	_check(s.get("_now") == Cast.lines_from(rec["throws"]),
		"the top slot is the six lines the throws made")
	_check(s.get("_becomes") == Cast.transformed_from(rec["throws"]),
		"...and the bottom is the figure they walk to")
	_check(s.moves() == Cast.any_moving(rec["throws"]),
		"...and the glass agrees about whether anything moves")

	# WHILE A CAST IS IN PROGRESS THE SURFACE SAYS SO — the one allowed third
	# place a figure may be.
	_check(not s.cast.active(), "the stage is clear between casts")
	s.cast.press(9000)
	s.cast.release(9090)
	_check(s.cast.active(), "one throw, and the stage is drawing")
	_check(s.cast.drawn() == 1, "...one of six")
	# LEAVING THE GLASS THROWS IT AWAY.
	s.show_surface(false)
	_check(not s.cast.active(), "leaving the oracle surface discards a live cast")
	_check(s.cast.drawn() == 0, "...whole")
	s.free()
	_wipe()
