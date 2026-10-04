extends SceneTree
## THE WALLET'S WEB ACROSS PHONES (step B10; AC-ECO4, AC-H12, AC-SIXG4,
## AC-P5d). scripts/logic/journal/tangle.gd, the sync messages of
## scripts/logic/mesh/ledger.gd, every message through a JSON round trip as on
## the wire:
##   - three webs merged in every order (into a fourth phone, batches given
##     children first; and phone to phone, a third linking later) give one
##     result: the same ids, the same walk, the same balances;
##   - THE DOUBLE-SPEND RULE: one coin paid twice (a Hexy restored from a copy
##     of itself): the payment first in the walk keeps the coin -- the earlier
##     time, then, at the same time, the smaller id -- and the other is void
##     on every phone, said aloud where it had counted;
##   - two clocks hours apart: a payment stamped earlier than the coin that
##     funds it still counts after that coin, the same on every phone;
##   - a payment by a payer with no coin at that point stays in the web and
##     moves nothing, on every phone;
##   - a Hexy is the SHA-256 of its key: an entry in a Hexy's name under
##     another key is refused on every phone for one reason; a Hexy that
##     takes another's name as its label is still itself.
## Keys and files go in this test's scratch folder (tests/support/scratch.gd).

const Tangle := preload("res://scripts/logic/journal/tangle.gd")
const Scratch := preload("res://tests/support/scratch.gd")

const WALL0: int = 1_790_000_000_000
const HOUR: int = 3_600_000

var passes: int = 0
var failures: int = 0
var _dir: String = ""
var _ka: CryptoKey = null
var _kb: CryptoKey = null
var _kc: CryptoKey = null
## Each install's Hexy: the SHA-256 of its key (A and P share _ka, B and Q
## _kb, C and R _kc, in webs of their own).
var _ida: String = ""
var _idb: String = ""
var _idc: String = ""
var _clock: Clock = null


func check(ok: bool, label: String) -> void:
	if ok:
		passes += 1
		print("PASS: ", label)
	else:
		failures += 1
		print("FAIL: ", label)


func _initialize() -> void:
	print("\n--- TEST WALLET MERGE (one web whatever the order, one rule for a double spend) ---")
	_dir = Scratch.make("wallet_merge")
	check(_dir != "" and Scratch.outside_user_folder(_dir), "the test's own scratch folder (%s)" % _dir)
	if _dir == "":
		quit(1)
		return
	_clock = Clock.fake(0, WALL0, 0)
	Clock.use(_clock)
	_ka = Ledger.load_or_mint_key(_dir.path_join("keys/a.pem"))
	_kb = Ledger.load_or_mint_key(_dir.path_join("keys/b.pem"))
	_kc = Ledger.load_or_mint_key(_dir.path_join("keys/c.pem"))
	check(_ka != null and _kb != null and _kc != null, "three installs, three keys")
	if _ka != null and _kb != null and _kc != null:
		_ida = Ledger.hexy_id(_ka)
		_idb = Ledger.hexy_id(_kb)
		_idc = Ledger.hexy_id(_kc)
		_three_webs()
		_double_spend()
		_clock_skew_and_void()
	Clock.use(null)
	check(Scratch.remove(_dir), "the scratch folder is removed")
	print("checks: %d passed, %d failed" % [passes, failures])
	quit(0 if failures == 0 else 1)


func _feed(line: int, act: String = "walk") -> Dictionary:
	return {"kind": "sensed", "completion_id": "%s:%d:%d" % [act, line, _clock.wall_ms()], "addon": "body",
		"line": line, "act": act, "frame": {"place": null, "time": {"t_ms": _clock.ticks_ms()}, "body": null}}


func _json(v: Variant) -> Variant:
	return JSON.parse_string(JSON.stringify(v))


## The same Hexy, another copy of its web in memory.
func _copy(web: Tangle, who: String, key: CryptoKey) -> Tangle:
	var c: Tangle = Tangle.new(who, key, "")
	c.merge(_json(web.entries()))
	return c


## Two linked Hexys meet: each says what it holds, asks for what it lacks and
## takes what it is given, every message through JSON. Returns how many
## entries moved.
func _meet(p: Tangle, q: Tangle) -> int:
	var moved: int = 0
	for pair: Array in [[p, q], [q, p]]:
		var mine: Tangle = pair[0]
		var theirs: Tangle = pair[1]
		var summary: Dictionary = _json(Ledger.wallet_summary(theirs))
		var want: Dictionary = _json(Ledger.wallet_want(mine, summary))
		var give: Dictionary = _json(Ledger.wallet_give(theirs, want))
		var got: Dictionary = Ledger.wallet_take(mine, give)
		moved += (got.added as Array).size()
	return moved


## What a phone counts: its ids, its walk, its balances, its voids.
func _view(web: Tangle) -> String:
	return JSON.stringify({"ids": web.ids(), "order": web.order(), "bal": web.balances(), "void": web.voids()})


const PERMS: Array = [[0, 1, 2], [0, 2, 1], [1, 0, 2], [1, 2, 0], [2, 0, 1], [2, 1, 0]]


# -- three webs, every order ----------------------------------------------------------

func _three_webs() -> void:
	_clock.set_wall_ms(WALL0)
	var day: Dictionary = _clock.local_day()
	var a: Tangle = Tangle.new("A", _ka, "")
	var b: Tangle = Tangle.new("B", _kb, "")
	var c: Tangle = Tangle.new("C", _kc, "")
	_clock.advance_ms(1000)
	a.mint(_feed(1), day)
	_clock.advance_ms(1000)
	a.mint(_feed(2), day)
	_clock.advance_ms(1000)
	b.mint(_feed(1), day)
	_clock.advance_ms(1000)
	c.mint(_feed(3), day)
	check(_meet(a, b) == 3 and _view(a) == _view(b), "A and B link: each takes the entries it lacks, and they count the same")
	_clock.advance_ms(1000)
	check(bool(a.pay(_idb, "wave", [_idb]).ok), "A learns 'wave' from B for one coin")
	_clock.advance_ms(1000)
	b.mint(_feed(2), day)
	_clock.advance_ms(1000)
	check(bool(b.pay(_ida, "hum", [_ida]).ok), "B learns 'hum' from A")
	_clock.advance_ms(1000)
	c.mint(_feed(4), day)
	_clock.advance_ms(1000)
	a.mint(_feed(3), day)
	var webs: Array = [a, b, c]
	check(a.size() == 5 and b.size() == 5 and c.size() == 2 and a.ids() != b.ids(), "three webs apart: A and B hold 5 entries each, not the same 5; C holds 2")

	# Into a fourth phone, in every order, each batch children first. Reoffer
	# the complete set after missing parents have arrived.
	var views: Dictionary = {}
	var first: Tangle = null
	for perm: Array in PERMS:
		var o: Tangle = Tangle.new("", null, "")
		var refused: int = 0
		for i: int in perm:
			var batch: Array = (webs[i] as Tangle).entries()
			batch.reverse()
			refused += ((o.merge(_json(batch)) as Dictionary).refused as Array).size()
		var complete: Array = []
		for web: Tangle in webs:
			complete.append_array(web.entries())
		o.merge(_json(complete))
		views[_view(o)] = true
		if first == null:
			first = o
		check(o.size() == 9, "merged in the order %s, children first then reoffered: 9 entries (%d early refusals)" % [str(perm), refused])
	check(views.size() == 1, "every order gives one result: the same ids, walk and balances (%d results)" % views.size())
	check(first.balances() == {_ida: 3, _idb: 2, _idc: 2} and first.voids().is_empty(),
		"the balances, walked: A 3, B 2, C 2 (%s)" % str(first.balances()))

	# Phone to phone, every order: the third links later and catches up.
	var pairs: Dictionary = {}
	for perm: Array in PERMS:
		var x: Tangle = _copy(webs[perm[0]], ["A", "B", "C"][perm[0]], [_ka, _kb, _kc][perm[0]])
		var y: Tangle = _copy(webs[perm[1]], ["A", "B", "C"][perm[1]], [_ka, _kb, _kc][perm[1]])
		var z: Tangle = _copy(webs[perm[2]], ["A", "B", "C"][perm[2]], [_ka, _kb, _kc][perm[2]])
		_meet(x, y)
		_meet(y, z)
		_meet(z, x)
		var same: bool = _view(x) == _view(y) and _view(y) == _view(z) and _view(x) == _view(first)
		pairs[_view(x)] = true
		check(same, "linked two at a time in the order %s: all three count what the fourth phone counts" % str(perm))
		check(_meet(x, y) == 0 and _meet(y, z) == 0, "(and a second meeting sends nothing)")
	check(pairs.size() == 1, "one result phone to phone")

	# Graph law: the ids are the content's, whoever holds them.
	var ids_a: Array = []
	for e: Dictionary in first.entries():
		ids_a.append(Tangle.entry_id(e))
	ids_a.sort()
	check(ids_a == _plain(first.ids()), "every id is made again from its content alone (AC-P5d)")


func _plain(a: Variant) -> Array:
	var out: Array = []
	for v: Variant in a:
		out.append(String(v))
	return out


# -- the double-spend rule --------------------------------------------------------------

func _double_spend() -> void:
	_clock.set_wall_ms(WALL0 + 24 * HOUR)
	var day: Dictionary = _clock.local_day()
	var a1: Tangle = Tangle.new("A", _ka, "")
	_clock.advance_ms(1000)
	check(bool(a1.mint(_feed(1), day).ok), "A holds one coin")
	# A restored from a copy of itself: the same Hexy, the same key, two webs.
	var a2: Tangle = _copy(a1, "A", _ka)
	var b: Tangle = Tangle.new("B", _kb, "")
	var c: Tangle = Tangle.new("C", _kc, "")
	_clock.advance_ms(60_000)
	var to_b: Dictionary = a1.pay(_idb, "wave", [_idb])
	_clock.advance_ms(60_000)
	var to_c: Dictionary = a2.pay(_idc, "hum", [_idc])
	check(bool(to_b.ok) and bool(to_c.ok), "each copy pays its one coin: to B, and a minute later to C")
	if not (bool(to_b.ok) and bool(to_c.ok)):
		return
	_meet(b, a1)
	_meet(c, a2)
	check(b.balance(_idb) == 1 and c.balance(_idc) == 1, "apart, B and C each count the coin as theirs")
	var said: Array = []
	c.voided.connect(func(id: String, why: String) -> void: said.append([id, why]))
	var got: Dictionary = c.merge(_json(b.entries()))
	var flipped: bool = false
	for x: Dictionary in got.changed:
		if String(x.id) == String(to_c.id) and not bool(x.moves):
			flipped = true
	check(flipped and said.size() == 1 and String(said[0][0]) == String(to_c.id),
		"when C meets the earlier payment, its own coin is void, and that is said aloud: '%s'" % (String(said[0][1]) if said.size() > 0 else ""))
	_meet(b, c)
	_meet(a1, b)
	_meet(a2, c)
	for w: Array in [[a1, "A"], [a2, "A"], [b, "B"], [c, "C"]]:
		var web: Tangle = w[0]
		check(web.balance(_ida) == 0 and web.balance(_idb) == 1 and web.balance(_idc) == 0
			and bool(web.status(String(to_b.id)).moves) and not bool(web.status(String(to_c.id)).moves)
			and web.has(String(to_c.id)),
			"on %s's phone: the double-spend rule -- the payment first in the walk (the earlier time) keeps the coin, the later one stays in the web and moves nothing" % String(w[1]))
	check(String(c.status(String(to_c.id)).why) == "the payer held no coin at that point", "its reason: the payer held no coin at that point")

	# At the same millisecond, the smaller id goes first.
	var a3: Tangle = Tangle.new("A", _ka, "")
	_clock.set_wall_ms(WALL0 + 48 * HOUR)
	check(bool(a3.mint(_feed(2), _clock.local_day()).ok), "A holds one coin again (another web)")
	var a4: Tangle = _copy(a3, "A", _ka)
	_clock.advance_ms(60_000)
	var p1: Dictionary = a3.pay(_idb, "wave", [_idb])
	var p2: Dictionary = a4.pay(_idc, "hum", [_idc])
	check(bool(p1.ok) and bool(p2.ok) and int(p1.entry.t) == int(p2.entry.t), "both copies pay at the same millisecond")
	if not (bool(p1.ok) and bool(p2.ok)):
		return
	var win: String = String(p1.id) if String(p1.id) < String(p2.id) else String(p2.id)
	var lose: String = String(p2.id) if win == String(p1.id) else String(p1.id)
	for perm: Array in [[a3, a4], [a4, a3]]:
		var o: Tangle = Tangle.new("", null, "")
		o.merge(_json((perm[0] as Tangle).entries()))
		o.merge(_json((perm[1] as Tangle).entries()))
		check(bool(o.status(win).moves) and not bool(o.status(lose).moves) and o.balance(_ida) == 0
			and o.balance(_idb) + o.balance(_idc) == 1,
			"at the same time the smaller id keeps the coin, whichever arrives first (B %d, C %d)" % [o.balance(_idb), o.balance(_idc)])


# -- clocks hours apart, a void payment, a borrowed name ---------------------------------

func _clock_skew_and_void() -> void:
	var t0: int = WALL0 + 96 * HOUR
	var p: Tangle = Tangle.new("P", _ka, "")
	var q: Tangle = Tangle.new("Q", _kb, "")
	var r: Tangle = Tangle.new("R", _kc, "")
	# Q's clock runs five hours ahead of P's.
	_clock.set_wall_ms(t0 + 5 * HOUR)
	var coin: Dictionary = q.mint(_feed(1), _clock.local_day())
	_clock.advance_ms(60_000)
	var to_p: Dictionary = q.pay(_ida, "wave", [_ida])
	check(bool(coin.ok) and bool(to_p.ok), "Q, its clock five hours ahead, mints a coin and pays it to P")
	_meet(p, q)
	_clock.set_wall_ms(t0 + 120_000)
	var to_r: Dictionary = p.pay(_idc, "hum", [_idc])
	check(bool(to_r.ok) and int(to_r.entry.t) < int(to_p.entry.t) and int(to_r.entry.t) < int(coin.entry.t),
		"P pays R with that coin, stamped hours earlier than the coin and the payment that fund it")
	if not bool(to_r.ok):
		return
	_meet(r, p)
	_meet(q, r)
	var order: Array = _plain(r.order())
	check(order.find(String(coin.id)) < order.find(String(to_p.id)) and order.find(String(to_p.id)) < order.find(String(to_r.id)),
		"the walk puts the coin and its payment before P's payment: a parent always first")
	for w: Array in [[p, "P"], [q, "Q"], [r, "R"]]:
		var web: Tangle = w[0]
		check(web.balance(_ida) == 0 and web.balance(_idb) == 0 and web.balance(_idc) == 1 and web.voids().is_empty(),
			"on %s's phone the payment counts: P 0, Q 0, R 1" % String(w[1]))
	check(_view(p) == _view(q) and _view(q) == _view(r), "and the three phones count the same, clocks apart")

	# Q, with no coin left, pays again (a phone that does not ask): kept, void
	# on every phone.
	var free: Dictionary = Tangle.make_entry("pay", _idb, _idc, 0, 0, "wave", _clock.wall_ms() + 5 * HOUR, q.select_parents(), Ledger.public_key(_kb))
	Tangle.sign_entry(free, _kb)
	var before: Dictionary = r.balances()
	for w: Array in [[p, "P"], [q, "Q"], [r, "R"]]:
		var web: Tangle = w[0]
		var got: Dictionary = web.append(_json(free) as Dictionary)
		check(bool(got.ok) and web.has(String(free.id)) and (got.void as Array).size() == 1
			and String((got.void[0] as Dictionary).why) == "the payer held no coin at that point" and web.balances() == before,
			"on %s's phone a payment by a payer with no coin stays in the web and moves nothing" % String(w[1]))

	# An entry in P's name under R's key: every phone refuses it, R's as P's,
	# for one reason (a Hexy is the SHA-256 of its key).
	var borrowed: Dictionary = Tangle.make_entry("mint", p.me, "", 2, int(_clock.local_day().day), "walk", _clock.wall_ms() + 6 * HOUR,
		r.select_parents(), Ledger.public_key(_kc), "P")
	Tangle.sign_entry(borrowed, _kc)
	var whys: Array = []
	for w: Array in [[p, "P"], [q, "Q"], [r, "R"]]:
		var web: Tangle = w[0]
		var got: Dictionary = web.append(_json(borrowed) as Dictionary)
		var why: String = String((got.refused[0] as Dictionary).why) if not (got.refused as Array).is_empty() else ""
		whys.append(why)
		check(not bool(got.ok) and not web.has(String(borrowed.id)) and why.begins_with("its author is not its key's"),
			"on %s's phone a mint in P's name under another key is refused: '%s'" % [String(w[1]), why])
	check(whys[0] == whys[1] and whys[1] == whys[2] and _view(p) == _view(q) and _view(q) == _view(r),
		"one reason on every phone, and the three still count the same")
	# A Hexy that calls itself 'P' is its own Hexy: taken everywhere, its coin its own.
	var namesake: Tangle = _copy(r, "P", _kc)
	var own: Dictionary = namesake.mint(_feed(5), _clock.local_day())
	check(bool(own.ok) and String(own.entry.name) == "P" and String(own.entry.by) == _idc, "R names itself 'P' and mints: the entry is R's")
	_meet(namesake, p)
	_meet(p, q)
	check(p.has(String(own.id)) and q.has(String(own.id)) and p.balance(_ida) == 0 and p.balance(_idc) == 2 and _view(p) == _view(q),
		"P's phone and Q's take it, and the coin is R's, not P's")
