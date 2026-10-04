extends SceneTree
## WHAT EVERY PHONE CAN TRUST IN THE WALLET'S WEB (step B10; the six findings
## on b10-pure, checks/b2/b10-pure.gpt-6-astra). scripts/logic/journal/tangle.gd:
##   1. a Hexy is the SHA-256 of its public key, nothing else: an entry naming
##      a Hexy under another key is refused on every phone, however early it is
##      stamped, and that Hexy's own entries count everywhere; the name a person
##      gives a Hexy is a signed label, and two Hexys may share one;
##   2. every phone admits or refuses an entry by one rule: entries grown after
##      a refused one meet the same answer everywhere, and the phones count
##      the same;
##   3. a file that cannot be read never clears the web held, and nothing is
##      written over it until a load succeeds;
##   4. a child that comes before its parent is refused without being kept;
##      another offer after its parents is taken regardless of attacker orphans;
##   5. a merge that cannot be written takes nothing and says so; the same
##      exchange again, once the file can be written, is taken and kept, and
##      the next load holds what was counted;
##   6. a number in an entry is a whole number or the entry is refused; what
##      is kept spells exactly the bytes that were signed.
## Keys and files go in this test's scratch folder (tests/support/scratch.gd).

const Tangle := preload("res://scripts/logic/journal/tangle.gd")
const Scratch := preload("res://tests/support/scratch.gd")

const WALL0: int = 1_790_100_000_000
const HOUR: int = 3_600_000

var passes: int = 0
var failures: int = 0
var _dir: String = ""
var _ka: CryptoKey = null
var _kb: CryptoKey = null
var _kc: CryptoKey = null
var _clock: Clock = null


func check(ok: bool, label: String) -> void:
	if ok:
		passes += 1
		print("PASS: ", label)
	else:
		failures += 1
		print("FAIL: ", label)


func _initialize() -> void:
	print("\n--- TEST WALLET TRUST (one identity, one rule, nothing lost or half kept) ---")
	_dir = Scratch.make("wallet_trust")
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
		_identity()
		_one_rule()
		_load_keeps()
		_damaged_history()
		_pending_union()
		_batches()
		_unsaved_merge()
		_whole_numbers()
	Clock.use(null)
	check(Scratch.remove(_dir), "the scratch folder is removed")
	print("checks: %d passed, %d failed" % [passes, failures])
	quit(0 if failures == 0 else 1)


func _feed(line: int, act: String = "walk") -> Dictionary:
	return {"kind": "sensed", "completion_id": "%s:%d:%d" % [act, line, _clock.wall_ms()], "addon": "body",
		"line": line, "act": act, "frame": {"place": null, "time": {"t_ms": _clock.ticks_ms()}, "body": null}}


func _json(v: Variant) -> Variant:
	return JSON.parse_string(JSON.stringify(v))


func _write(file: String, text: String) -> void:
	DirAccess.make_dir_recursive_absolute(file.get_base_dir())
	var f := FileAccess.open(file, FileAccess.WRITE)
	f.store_string(text)
	f.close()


## The SHA-256 of a key's public half (its DER bytes), worked out here apart
## from the wallet's own code.
func _key_id(key: CryptoKey) -> String:
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(Marshalls.base64_to_raw(Ledger.public_key(key)))
	return ctx.finish().hex_encode()


## The first refusal's reason in a merge's result, "" when none.
func _why(got: Dictionary) -> String:
	var r: Variant = got.get("refused", [])
	if r is Array and not (r as Array).is_empty():
		return String(((r as Array)[0] as Dictionary).get("why", ""))
	return ""


## What a phone counts: its ids, its walk, its balances, its voids.
func _view(web: Tangle) -> String:
	return JSON.stringify({"ids": web.ids(), "order": web.order(), "bal": web.balances(), "void": web.voids()})


## Two linked Hexys meet, every message through JSON. How many entries moved.
func _meet(p: Tangle, q: Tangle) -> int:
	var moved: int = 0
	for pair: Array in [[p, q], [q, p]]:
		var mine: Tangle = pair[0]
		var theirs: Tangle = pair[1]
		var want: Dictionary = _json(Ledger.wallet_want(mine, _json(Ledger.wallet_summary(theirs))))
		var got: Dictionary = Ledger.wallet_take(mine, _json(Ledger.wallet_give(theirs, want)))
		moved += (got.get("added", []) as Array).size()
	return moved


# -- 1. a Hexy is the SHA-256 of its key ------------------------------------------------

func _identity() -> void:
	_clock.set_wall_ms(WALL0)
	var day: Dictionary = _clock.local_day()
	var v: Tangle = Tangle.new("Vee", _ka, "")
	var w: Tangle = Tangle.new("Wim", _kb, "")
	var s: Tangle = Tangle.new("Stranger", _kc, "")
	check(v.me == _key_id(_ka) and w.me == _key_id(_kb) and s.me == _key_id(_kc),
		"a Hexy's id is the SHA-256 of its public key, worked out the same apart from the wallet ('%s')" % v.me.substr(0, 12))
	_clock.advance_ms(HOUR)
	var m1: Dictionary = v.mint(_feed(1), day)
	_clock.advance_ms(1000)
	var m2: Dictionary = v.mint(_feed(2), day)
	_clock.advance_ms(1000)
	w.mint(_feed(1), day)
	_meet(v, w)
	_clock.advance_ms(1000)
	var paid: Dictionary = w.pay(v.me, "wave", [v.me])
	_meet(v, w)
	check(bool(m1.ok) and bool(m2.ok) and bool(paid.ok) and v.balance(v.me) == 3, "V mints two coins; W pays V one for a skill")
	if not (bool(m1.ok) and bool(m2.ok) and bool(paid.ok)):
		return
	check(String((m1.entry as Dictionary).get("by", "")) == _key_id(_ka), "an entry names its author by that id")

	# A stranger signs, with its own key, a mint naming V stamped an hour before
	# V's first entry, and a payment of V's coin to itself.
	var t_early: int = int(m1.entry.t) - HOUR
	var forged: Dictionary = Tangle.make_entry("mint", v.me, "", 3, int(day.day), "walk", t_early, ["", ""], Ledger.public_key(_kc))
	Tangle.sign_entry(forged, _kc)
	var stolen: Dictionary = Tangle.make_entry("pay", v.me, s.me, 0, 0, "wave", t_early + 1, [String(forged.id), ""], Ledger.public_key(_kc))
	Tangle.sign_entry(stolen, _kc)
	check(Tangle.signature_holds(forged) and Tangle.signature_holds(stolen), "a stranger can sign entries naming V with its own key")

	var o: Tangle = Tangle.new("", null, "")
	var batch: Array = [forged, stolen]
	batch.append_array(v.entries())
	var got: Dictionary = o.merge(_json(batch))
	check(not o.has(String(forged.id)) and not o.has(String(stolen.id)),
		"a third phone refuses both: their author is not their key's ('%s')" % _why(got))
	check(o.balance(v.me) == 3 and o.balance(s.me) == 0 and o.balance(w.me) == 0 and o.voids().is_empty(),
		"and counts V's own: V 3 (two mints, W's coin), the stranger 0 (%s)" % str(o.balances()))
	var at_v: Dictionary = v.append(_json(forged) as Dictionary)
	var at_w: Dictionary = w.append(_json(forged) as Dictionary)
	var at_o: Dictionary = o.append(_json(forged) as Dictionary)
	check(not v.has(String(forged.id)) and not w.has(String(forged.id)) and _why(at_v) != ""
		and _why(at_v) == _why(at_w) and _why(at_w) == _why(at_o),
		"V's phone, W's and the third refuse it for the one same reason: '%s'" % _why(at_v))

	# The name is a label the entry carries, signed; two Hexys may share it.
	var pat1: Tangle = Tangle.new("Pat", _ka, "")
	var pat2: Tangle = Tangle.new("Pat", _kb, "")
	_clock.advance_ms(1000)
	var e1: Dictionary = pat1.mint(_feed(4), day)
	var e2: Dictionary = pat2.mint(_feed(4), day)
	var both: Tangle = Tangle.new("", null, "")
	both.merge(_json(pat1.entries()))
	both.merge(_json(pat2.entries()))
	check(bool(e1.ok) and bool(e2.ok) and pat1.me != pat2.me and both.balance(pat1.me) == 1 and both.balance(pat2.me) == 1
		and both.voids().is_empty(), "two Hexys both named 'Pat' are two Hexys: each counts its own coin")
	if bool(e1.ok):
		check(String(both.get_entry(String(e1.id)).get("name", "")) == "Pat", "the name travels in the entry, as a label")
		var renamed: Dictionary = (_json(e1.entry) as Dictionary)
		renamed["name"] = "Vee"
		var fresh: Tangle = Tangle.new("", null, "")
		check(not bool(fresh.append(renamed).ok) and not fresh.has(String(e1.id)), "the label is signed: renamed, the entry is refused")


# -- 2. one rule on every phone: the web does not split ---------------------------------

func _one_rule() -> void:
	_clock.set_wall_ms(WALL0 + 24 * HOUR)
	var day: Dictionary = _clock.local_day()
	var p: Tangle = Tangle.new("P", _ka, "")
	var r: Tangle = Tangle.new("R", _kc, "")
	_clock.advance_ms(1000)
	p.mint(_feed(1), day)
	_clock.advance_ms(1000)
	r.mint(_feed(1), day)
	_meet(p, r)
	# An entry in P's name under R's key reaches R's phone and P's.
	var borrowed: Dictionary = Tangle.make_entry("mint", p.me, "", 2, int(day.day), "walk", _clock.wall_ms() + 6 * HOUR,
		r.select_parents(), Ledger.public_key(_kc))
	Tangle.sign_entry(borrowed, _kc)
	var at_r: Dictionary = r.append(_json(borrowed) as Dictionary)
	var at_p: Dictionary = p.append(_json(borrowed) as Dictionary)
	check(not r.has(String(borrowed.id)) and not p.has(String(borrowed.id)), "R's phone refuses it as P's does")
	check(_why(at_r) != "" and _why(at_r) == _why(at_p), "for the same reason: '%s' / '%s'" % [_why(at_r), _why(at_p)])
	# R goes on: its next entries name its newest tips.
	for line: int in [2, 3]:
		_clock.advance_ms(1000)
		r.mint(_feed(line), day)
	_clock.advance_ms(1000)
	p.mint(_feed(2), day)
	_meet(p, r)
	check(_view(p) == _view(r) and p.size() == 5, "after R goes on, P and R hold and count the same (%d and %d entries)" % [p.size(), r.size()])
	check(_meet(p, r) == 0, "and a second meeting sends nothing")


# -- 3. a load never clears the web held --------------------------------------------------

func _load_keeps() -> void:
	_clock.set_wall_ms(WALL0 + 48 * HOUR)
	var day: Dictionary = _clock.local_day()
	var file: String = _dir.path_join("load/wallet.json")
	var w: Tangle = Tangle.new("W", _ka, file)
	for line: int in [1, 2, 3]:
		_clock.advance_ms(1000)
		w.mint(_feed(line), day)
	var n: int = w.size()
	var coins: int = w.balance(w.me)
	var good: String = FileAccess.get_file_as_string(file)
	check(n == 3 and coins == 3 and good != "", "a web of three coins, written")

	# The file and its backup both spoiled.
	_write(file, "{ not json")
	_write(file + ".bak", "{ not json")
	var got: Dictionary = w.load_web()
	check(not bool(got.ok) and String(got.get("reason", "")) != "", "a file that cannot be read: the load says so ('%s')" % String(got.get("reason", "")))
	check(w.size() == n and w.balance(w.me) == coins, "and the web held is not cleared (%d entries, %d coins)" % [w.size(), w.balance(w.me)])
	_clock.advance_ms(1000)
	var r: Dictionary = w.mint(_feed(4), day)
	check(not bool(r.ok) and w.size() == n, "no coin is written over a file that could not be read: '%s'" % String(r.get("reason", "")))
	check(not w.save() and FileAccess.get_file_as_string(file) == "{ not json", "nothing is saved over it: it stays as it was, to be mended")
	var other: Tangle = Tangle.new("X", _kb, "")
	other.mint(_feed(1), day)
	var m: Dictionary = w.merge(_json(other.entries()))
	check(not bool(m.ok) and w.size() == n and FileAccess.get_file_as_string(file) == "{ not json", "no merge is taken in over it either")

	# A file that reads but holds no web: the same.
	_write(file, "{\"v\": 1}")
	got = w.load_web()
	check(not bool(got.ok) and w.size() == n and not bool(w.mint(_feed(4), day).ok), "a file that holds no web: the web held stays, nothing is written")

	# Mended: the load takes it, and writing goes on.
	_write(file, good)
	got = w.load_web()
	check(bool(got.ok) and w.size() == n and w.balance(w.me) == coins, "the file mended, it loads")
	_clock.advance_ms(1000)
	check(bool(w.mint(_feed(4), day).ok) and w.balance(w.me) == 4, "and coins are written again")
	var back: Tangle = Tangle.new("W", _ka, file)
	check(bool(back.load_web().ok) and back.balance(back.me) == 4 and back.ids() == w.ids(), "the next launch reads all four")


func _damaged_history() -> void:
	_clock.set_wall_ms(WALL0 + 60 * HOUR)
	var day: Dictionary = _clock.local_day()
	var file: String = _dir.path_join("damage/wallet.json")
	var maker: Tangle = Tangle.new("A", _ka, file)
	var mint: Dictionary = maker.mint(_feed(1), day)
	_clock.advance_ms(1000)
	var pay: Dictionary = maker.pay(Ledger.hexy_id(_kb), "wave", [Ledger.hexy_id(_kb)])
	check(bool(mint.ok) and bool(pay.ok) and maker.balance(maker.me) == 0, "a minted coin was spent and saved")
	if not (bool(mint.ok) and bool(pay.ok)):
		return
	var good_backup: String = FileAccess.get_file_as_string(file + ".bak")
	var good_primary: String = FileAccess.get_file_as_string(file)
	check(good_backup != "" and good_primary != "" and good_backup != good_primary,
		"the backup is older than the saved payment")
	var doc: Dictionary = JSON.parse_string(good_primary)
	var rows: Array = doc["entries"]
	for row: Dictionary in rows:
		if String(row["id"]) == String(pay.id):
			row["act"] = "damaged"
	_write(file, JSON.stringify(doc))
	var reader: Tangle = Tangle.new("A", _ka, file)
	var got: Dictionary = reader.load_web()
	check(not bool(got.ok) and reader.fault() != "" and bool(got.get("backup_available", false))
		and reader.balance(reader.me) == 0 and reader.size() == 0,
		"a damaged payment faults the file; the older backup cannot revive the coin")
	check(not reader.save() and FileAccess.get_file_as_string(file + ".bak") == good_backup,
		"a fault cannot replace the good backup")
	doc = JSON.parse_string(good_primary)
	doc["waiting"] = "wrong shape"
	_write(file, JSON.stringify(doc))
	got = reader.load_web()
	check(not bool(got.ok) and reader.fault() != "" and reader.balance(reader.me) == 0,
		"a non-array waiting field faults the complete file")
	_write(file, good_primary)
	got = reader.load_web()
	check(bool(got.ok) and reader.fault() == "" and reader.has(String(pay.id)) and reader.balance(reader.me) == 0,
		"the complete repaired file restores the payment")


func _pending_union() -> void:
	_clock.set_wall_ms(WALL0 + 66 * HOUR)
	var day: Dictionary = _clock.local_day()
	var file: String = _dir.path_join("union/wallet.json")
	var w: Tangle = Tangle.new("A", _ka, file)
	var mint: Dictionary = w.mint(_feed(1), day)
	var older: String = FileAccess.get_file_as_string(file)
	_clock.advance_ms(1000)
	var pay: Dictionary = w.pay(Ledger.hexy_id(_kb), "wave", [Ledger.hexy_id(_kb)])
	if not (bool(mint.ok) and bool(pay.ok)):
		check(false, "the union scenario has a mint and a payment")
		return
	_write(file, "{ broken")
	var failed: Dictionary = w.load_web()
	check(not bool(failed.ok) and w.fault() != "" and w.has(String(pay.id)),
		"an unreadable file faults the wallet without losing its memory payment")
	_write(file, older)
	var got: Dictionary = w.load_web()
	check(bool(got.ok) and bool(got.get("pending_save", false)) and w.needs_save()
		and w.has(String(pay.id)) and w.balance(w.me) == 0,
		"a valid older file leaves the memory-only payment pending save")
	check(w.save() and not w.needs_save(), "the next save persists the union")
	var back: Tangle = Tangle.new("A", _ka, file)
	check(bool(back.load_web().ok) and back.has(String(pay.id)) and back.balance(back.me) == 0,
		"a restart still sees the spent coin")


# -- 4. a child before its parent, in another call ----------------------------------------

func _batches() -> void:
	_clock.set_wall_ms(WALL0 + 72 * HOUR)
	var day: Dictionary = _clock.local_day()
	var a: Tangle = Tangle.new("A", _ka, "")
	var b: Tangle = Tangle.new("B", _kb, "")
	var c: Tangle = Tangle.new("C", _kc, "")
	for step: Array in [[a, 1], [a, 2], [b, 1], [c, 3]]:
		_clock.advance_ms(1000)
		(step[0] as Tangle).mint(_feed(int(step[1])), day)
	_meet(a, b)
	_clock.advance_ms(1000)
	a.pay(b.me, "wave", [b.me])
	_clock.advance_ms(1000)
	b.mint(_feed(2), day)
	_meet(b, c)
	_clock.advance_ms(1000)
	c.pay(a.me, "hum", [a.me])
	var whole: Tangle = Tangle.new("", null, "")
	for web: Tangle in [a, b, c]:
		whole.merge(_json(web.entries()))
	var walk: Array = whole.entries()
	check(walk.size() == 7 and whole.voids().is_empty(), "three webs: seven entries, one walk (%d)" % walk.size())

	# The newest entry is refused until its parents have arrived.
	var child: Dictionary = walk[walk.size() - 1]
	var o: Tangle = Tangle.new("", null, "")
	var first: Dictionary = o.merge(_json([child]))
	check(not bool(first.ok) and not o.has(String(child.id)) and _why(first).contains("missing parents")
		and o.lacking([String(child.id)]).size() == 1,
		"a child before its parents is refused and remains requestable")
	check(o.balances().is_empty(), "and counts nothing while refused")
	var rest: Array = walk.slice(0, walk.size() - 1)
	rest.reverse()
	for e: Dictionary in rest:
		o.merge(_json([e]))
	o.merge(_json(walk))
	check(o.has(String(child.id)) and _view(o) == _view(whole),
		"after its parents, a second offer admits the child and gives the one web")

	# A refused child is requestable across a launch.
	var file: String = _dir.path_join("wait/wallet.json")
	var k1: Tangle = Tangle.new("K", _ka, file)
	var kept: Dictionary = k1.merge(_json([child]))
	var k2: Tangle = Tangle.new("K", _ka, file)
	var back: Dictionary = k2.load_web()
	check(not bool(kept.ok) and bool(back.ok) and k2.size() == 0 and k2.lacking([String(child.id)]).size() == 1,
		"a refused child is still requested after the next launch")
	k2.merge(_json(walk))
	check(k2.has(String(child.id)) and _view(k2) == _view(whole), "its parents come after the launch: it is taken")

	# Every cut into batches gives the one web.
	var cuts: Array = [[3, 4], [1, 6], [5, 2], [2, 2, 3], [1, 1, 1, 1, 1, 1, 1]]
	var views: Dictionary = {}
	for cut: Array in cuts:
		var rev: Array = walk.duplicate()
		rev.reverse()
		var x: Tangle = Tangle.new("", null, "")
		var at: int = 0
		for k: Variant in cut:
			x.merge(_json(rev.slice(at, at + int(k))))
			at += int(k)
		x.merge(_json(walk))
		views[_view(x)] = true
	check(views.size() == 1 and views.has(_view(whole)), "cut %s, children first then reoffered: one web every time" % str(cuts))

	# Attacker orphans cannot occupy admission slots for an honest child.
	var pk_c: String = Ledger.public_key(_kc)
	var orphans: Array = []
	for i: int in range(300):
		var e: Dictionary = Tangle.make_entry("mint", c.me, "", 1 + i % 6, int(day.day) + 10 + i, "walk", _clock.wall_ms() + i,
			[Tangle.sha256_hex("nowhere %d" % i), ""], pk_c)
		Tangle.sign_entry(e, _kc)
		orphans.append(e)
	var y: Tangle = Tangle.new("", null, "")
	var full: Dictionary = y.merge(_json(orphans))
	check((full.refused as Array).size() == orphans.size() and y.waiting().is_empty() and y.size() == 0,
		"300 attacker orphans cannot occupy the wallet's state")
	var honest_parent: Dictionary = walk[0]
	var honest_child: Dictionary = Tangle.make_entry("mint", c.me, "", 6, int(day.day) + 1000, "walk", _clock.wall_ms() + 1000,
		[String(honest_parent.id), ""], pk_c)
	Tangle.sign_entry(honest_child, _kc)
	var before_parent: Dictionary = y.merge(_json([honest_child]))
	y.merge(_json([honest_parent]))
	var after_parent: Dictionary = y.merge(_json([honest_child]))
	var z: Tangle = Tangle.new("", null, "")
	z.merge(_json([honest_parent, honest_child]))
	check(not bool(before_parent.ok) and _why(before_parent).contains(String(honest_parent.id))
		and bool(after_parent.ok) and y.has(String(honest_child.id)) and _view(y) == _view(z),
		"after attacker orphans, reoffering the honest child after its parent converges")


# -- 5. a merge is written, or says it is not ------------------------------------------------

func _unsaved_merge() -> void:
	_clock.set_wall_ms(WALL0 + 96 * HOUR)
	var day: Dictionary = _clock.local_day()
	var src: Tangle = Tangle.new("S", _kb, "")
	for line: int in [1, 2]:
		_clock.advance_ms(1000)
		src.mint(_feed(line), day)
	var blocker: String = _dir.path_join("blocked")
	_write(blocker, "a file where a folder should be")
	var file: String = blocker.path_join("wallet.json")
	var t: Tangle = Tangle.new("T", _ka, file)
	var said: Array = []
	t.refused.connect(func(why: String) -> void: said.append(why))
	var got: Dictionary = Ledger.wallet_take(t, _json(Ledger.wallet_give(src, Ledger.wallet_want(t, Ledger.wallet_summary(src)))))
	check(not bool(got.ok) and not bool(got.get("saved", true)), "a merge that cannot be written is not ok, and says it was not saved")
	check(t.size() == 0 and t.balance(src.me) == 0, "and nothing is counted: the next load would hold nothing (%d entries)" % t.size())
	var loud: bool = false
	for why: Variant in said:
		loud = loud or String(why).contains("not written")
	check(loud, "said aloud: %s" % str(said))
	check(Ledger.wallet_want(t, Ledger.wallet_summary(src)).ids.size() == 2, "the entries are still wanted at the next meeting")

	# The file can be written again: the same exchange is taken and kept.
	DirAccess.remove_absolute(blocker)
	got = Ledger.wallet_take(t, _json(Ledger.wallet_give(src, Ledger.wallet_want(t, Ledger.wallet_summary(src)))))
	check(bool(got.ok) and bool(got.get("saved", false)) and t.size() == 2 and t.balance(src.me) == 2,
		"the same exchange again is taken and written")
	var back: Tangle = Tangle.new("T", _ka, file)
	check(bool(back.load_web().ok) and back.ids() == t.ids() and back.balances() == t.balances(), "and the next load holds what was counted")


# -- 6. whole numbers, and the bytes signed are the bytes checked ----------------------------

func _whole_numbers() -> void:
	_clock.set_wall_ms(WALL0 + 120 * HOUR)
	var day: Dictionary = _clock.local_day()
	var src: Tangle = Tangle.new("N", _kc, "")
	var made: Dictionary = src.mint(_feed(1), day)
	check(bool(made.ok), "an entry to change")
	if not bool(made.ok):
		return
	var e: Dictionary = made.entry
	var wire: Dictionary = _json(e)
	var o: Tangle = Tangle.new("", null, "")
	check(bool(o.append(wire.duplicate(true)).ok) and o.has(String(e.id)), "through JSON every number is a float with no fraction: still the entry")
	check(Tangle.canonical(o.get_entry(String(e.id))) == Tangle.canonical(e) and Tangle.canonical(wire) == Tangle.canonical(e),
		"what is kept spells exactly the bytes that were signed")
	var cases: Array = [["n", 1.9], ["n", 1.000001], ["t", float(int(e.t)) + 0.5], ["line", 1.25], ["day", float(int(e.day)) + 0.5],
		["n", NAN], ["t", INF], ["v", 1.5]]
	for kv: Array in cases:
		var bent: Dictionary = wire.duplicate(true)
		bent[kv[0]] = kv[1]
		var fresh: Tangle = Tangle.new("", null, "")
		var r: Dictionary = fresh.append(bent)
		check(not bool(r.ok) and fresh.size() == 0, "%s = %s: refused, a number in an entry is a whole number ('%s')" % [kv[0], str(kv[1]), _why(r)])
	# A whole number too large to cross JSON exactly is refused, even signed.
	var huge: Dictionary = Tangle.make_entry("mint", src.me, "", 2, int(day.day), "walk", 1 << 60, ["", ""], Ledger.public_key(_kc))
	Tangle.sign_entry(huge, _kc)
	var hr: Dictionary = Tangle.new("", null, "").append(huge)
	check(not bool(hr.ok), "a time past 2^53, signed by its author: refused ('%s')" % _why(hr))
