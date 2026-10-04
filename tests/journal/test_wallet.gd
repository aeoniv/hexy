extends SceneTree
## THE WALLET'S WEB, ONE PHONE AT A TIME (step B10; AC-A-wallet, AC-ECO1,
## AC-ECO2, AC-P4a, AC-H08, AC-H12, AC-P5d). scripts/logic/journal/tangle.gd
## with keys from scripts/logic/mesh/ledger.gd:
##   - the key: one RSA-2048 key per install, kept across launches; every
##     signature is 256 bytes;
##   - ids and signatures: the id is the SHA-256 of the entry's content; a
##     changed byte (content, id, signature, key) is refused aloud with the
##     reason; another key order, a JSON round trip or the parents' order keep
##     the id (graph law); a Hexy is the SHA-256 of its key, so an entry in a
##     Hexy's name under another key is refused; an entry whose parent this
##     web lacks waits and counts nothing;
##   - parents from the newest tips;
##   - the mint rule: six lines in one local day mint six, the seventh is
##     refused, the next local day mints again; a tap, typed text or a timer
##     mints nothing; nothing at install;
##   - the one-coin payment and its refusals (no coin, no link, no skill);
##   - saved, loaded and merged again: unchanged; a tampered file loads
##     without the tampered entry; a write that fails moves nothing.
## Keys and files go in this test's scratch folder (tests/support/scratch.gd).

const Tangle := preload("res://scripts/logic/journal/tangle.gd")
const Scratch := preload("res://tests/support/scratch.gd")

## 2026-09-22 22:00 UTC: late in a UTC day, so a zone can move the local day.
const WALL0: int = 1_790_028_000_000

var passes: int = 0
var failures: int = 0
var _dir: String = ""
var _ka: CryptoKey = null
var _kb: CryptoKey = null
var _kc: CryptoKey = null
## Each install's Hexy: the SHA-256 of its key.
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
	print("\n--- TEST WALLET (the web of signed entries, one phone at a time) ---")
	_dir = Scratch.make("wallet")
	check(_dir != "" and Scratch.outside_user_folder(_dir), "the test's own scratch folder (%s)" % _dir)
	if _dir == "":
		quit(1)
		return
	_clock = Clock.fake(0, WALL0, 0)
	Clock.use(_clock)
	_keys()
	if _ka != null and _kb != null and _kc != null:
		_fresh_install()
		_mint_rule()
		_ids_and_signatures()
		_parents()
		_pay()
		_save_and_load()
	Clock.use(null)
	check(Scratch.remove(_dir), "the scratch folder is removed")
	print("checks: %d passed, %d failed" % [passes, failures])
	quit(0 if failures == 0 else 1)


func _feed(line: int, act: String = "walk", kind: String = "sensed") -> Dictionary:
	return {"kind": kind, "completion_id": "%s:%d:%d" % [act, line, _clock.wall_ms()], "addon": "body",
		"line": line, "act": act, "frame": {"place": null, "time": {"t_ms": _clock.ticks_ms()}, "body": null}}


func _web(who: String, key: CryptoKey, file: String = "") -> Tangle:
	return Tangle.new(who, key, "" if file == "" else _dir.path_join(file))


func _json(v: Variant) -> Variant:
	return JSON.parse_string(JSON.stringify(v))


# -- the key ---------------------------------------------------------------------

func _keys() -> void:
	Ledger.key_path = _dir.path_join("keys/a.pem")
	_ka = Ledger.load_or_mint_key()
	check(_ka != null and FileAccess.file_exists(_dir.path_join("keys/a.pem")), "an install's key is made and kept in its file")
	var again: CryptoKey = Ledger.load_or_mint_key()
	check(again != null and Ledger.public_key(again) == Ledger.public_key(_ka) and Ledger.public_key(_ka) != "",
		"the next launch reads the same key back")
	_kb = Ledger.load_or_mint_key(_dir.path_join("keys/b.pem"))
	_kc = Ledger.load_or_mint_key(_dir.path_join("keys/c.pem"))
	check(_kb != null and _kc != null and Ledger.public_key(_kb) != Ledger.public_key(_ka)
		and Ledger.public_key(_kc) != Ledger.public_key(_kb), "each install has its own key")
	_ida = Ledger.hexy_id(_ka)
	_idb = Ledger.hexy_id(_kb)
	_idc = Ledger.hexy_id(_kc)
	check(Tangle.is_id(_ida) and Tangle.is_id(_idb) and _ida != _idb and _ida == Ledger.hexy_id(again),
		"each install's Hexy is the SHA-256 of its key: its own, the same every launch")
	var junk: String = _dir.path_join("keys/junk.pem")
	var f := FileAccess.open(junk, FileAccess.WRITE)
	f.store_string("not a key")
	f.close()
	check(Ledger.load_or_mint_key(junk) == null and FileAccess.get_file_as_string(junk) == "not a key",
		"a key file that is not a key is never overwritten: no key, not a stranger's")


# -- nothing at install ---------------------------------------------------------------

func _fresh_install() -> void:
	var a: Tangle = _web("A", _ka, "fresh/wallet.json")
	var got: Dictionary = a.load_web()
	check(bool(got.get("ok", false)) and int(got.get("loaded", -1)) == 0 and a.size() == 0 and a.balance(_ida) == 0,
		"a fresh install holds no entry and 0 coins: nothing is given at install (AC-A-wallet)")
	check(a.public_key() == Ledger.public_key(_ka) and a.me == _ida and a.name == "A",
		"the web signs with the key handed in, as that key's Hexy; 'A' is only its name")


# -- the mint rule ------------------------------------------------------------------

func _mint_rule() -> void:
	_clock.set_wall_ms(WALL0)
	_clock.set_zone_minutes(0)
	var a: Tangle = _web("A", _ka)
	var said: Array = []
	a.refused.connect(func(r: String) -> void: said.append(r))
	var day: Dictionary = _clock.local_day()
	for kind in ["tap", "typed", "timer", "prompt"]:
		var r: Dictionary = a.mint(_feed(1, "walk", kind), day)
		check(not bool(r.ok) and String(r.reason).contains("sensed"), "a %s mints nothing: %s (AC-P4a)" % [kind, String(r.get("reason", ""))])
	var unfed: Dictionary = _feed(6, "another Hexy near")
	unfed["feeds"] = false
	check(not bool(a.mint(unfed, day).ok), "an act that fed no line mints nothing")
	var nobody: Dictionary = _feed(1)
	nobody["addon"] = ""
	check(not bool(a.mint(nobody, day).ok), "an act no add-on sensed mints nothing")
	check(not bool(a.mint(_feed(0), day).ok) and not bool(a.mint(_feed(7), day).ok), "no line 0, no line 7")
	check(not bool(a.mint(_feed(1), {}).ok) and not bool(a.mint(_feed(1), {"frame": "local_time", "day": 5}).ok),
		"no coin without the local day frame")
	check(a.size() == 0 and a.balance(_ida) == 0, "every refusal wrote nothing")
	check(said.size() >= 10 and a.refusals().size() == said.size(), "each refusal is said aloud, with its reason (%d)" % said.size())

	var ids: Array[String] = []
	for line in range(1, 7):
		_clock.advance_ms(60_000)
		var r: Dictionary = a.mint(_feed(line), day)
		check(bool(r.ok) and int(r.balance) == line, "the first feed of line %d today mints one coin (%d)" % [line, a.balance(_ida)])
		if bool(r.ok):
			ids.append(String(r.id))
	_clock.advance_ms(60_000)
	var seventh: Dictionary = a.mint(_feed(1, "walk again"), day)
	check(not bool(seventh.ok) and String(seventh.reason).contains("already fed today"),
		"a second feed of line 1 the same local day mints nothing: '%s' (AC-ECO1)" % String(seventh.get("reason", "")))
	check(a.balance(_ida) == 6 and a.size() == 6, "at most six coins a day for one Hexy")
	var e: Dictionary = a.get_entry(ids[0])
	check(String(e.kind) == "mint" and String(e.by) == _ida and String(e.name) == "A" and int(e.n) == 1 and int(e.line) == 1
		and int(e.day) == int(day.day) and String(e.act) == "walk" and String(e.to) == "",
		"a mint names the Hexy (its key's id, its name as a label), one coin, its line, its local day and the act sensed")

	# The next local day, though the UTC day is the same: the local day counts.
	_clock.advance_ms(3_600_000)
	_clock.set_zone_minutes(180)
	var next: Dictionary = _clock.local_day()
	check(int(next.day) == int(day.day) + 1, "the zone moved the clock's local day on (%d -> %d)" % [int(day.day), int(next.day)])
	var r2: Dictionary = a.mint(_feed(1), next)
	check(bool(r2.ok) and a.balance(_ida) == 7, "the next local day line 1 mints again (7 coins)")
	check(not bool(a.mint(_feed(1), next).ok), "and only once that day")
	_clock.set_zone_minutes(0)


# -- ids and signatures -----------------------------------------------------------

func _ids_and_signatures() -> void:
	_clock.set_wall_ms(WALL0 + 86_400_000 * 3)
	var a0: Tangle = _web("A", _ka)
	var day: Dictionary = _clock.local_day()
	var r0: Dictionary = a0.mint(_feed(1, "walk"), day)
	_clock.advance_ms(1000)
	var r1: Dictionary = a0.mint(_feed(2, "run"), day)
	check(bool(r0.ok) and bool(r1.ok), "A mints two entries")
	if not (bool(r0.ok) and bool(r1.ok)):
		return
	var first: Dictionary = r0.entry
	var e: Dictionary = r1.entry
	check(String(e.id) == Tangle.entry_id(e) and String(e.id).length() == 64 and String(e.id).is_valid_hex_number(),
		"the id is the SHA-256 (hex) of the entry's content")
	check(Tangle.signature_holds(e) and Marshalls.base64_to_raw(String(e.sg)).size() == 256
		and String(e.pk) == Ledger.public_key(_ka), "the entry is signed with A's key, 256 bytes")

	var b: Tangle = _web("B", _kb)
	check(bool(b.append(first).ok) and bool(b.append(e).ok) and b.has(String(e.id)) and b.balance(_ida) == 2,
		"another phone takes them and counts A's coins")

	var bent: Dictionary = e.duplicate(true)
	bent["act"] = "runs"
	var r: Dictionary = b.append(bent)
	check(not bool(r.ok) and String((r.refused[0] as Dictionary).why).begins_with("bad id"), "one byte of content changed: refused, bad id")
	bent["id"] = Tangle.entry_id(bent)
	r = b.append(bent)
	check(not bool(r.ok) and String((r.refused[0] as Dictionary).why) == "bad signature",
		"content changed and its id made again: refused, bad signature")
	var flipped: Dictionary = e.duplicate(true)
	var sig: PackedByteArray = Marshalls.base64_to_raw(String(e.sg))
	sig[100] = sig[100] ^ 1
	flipped["sg"] = Marshalls.raw_to_base64(sig)
	r = b.append(flipped)
	check(not bool(r.ok) and String((r.refused[0] as Dictionary).why) == "bad signature", "one bit of the signature changed: refused")
	var other_key: Dictionary = e.duplicate(true)
	other_key["pk"] = Ledger.public_key(_kb)
	other_key["id"] = Tangle.entry_id(other_key)
	r = b.append(other_key)
	check(not bool(r.ok) and String((r.refused[0] as Dictionary).why).begins_with("its author is not its key's"),
		"another key put in its place: refused, A is not that key's Hexy")
	other_key["by"] = _idb
	other_key["id"] = Tangle.entry_id(other_key)
	r = b.append(other_key)
	check(not bool(r.ok) and String((r.refused[0] as Dictionary).why) == "bad signature",
		"another key and its Hexy put in their place: refused, the signature is not that key's")
	for k in ["t", "line", "day"]:
		var moved: Dictionary = e.duplicate(true)
		moved[k] = int(moved[k]) + 1
		check(not bool(b.append(moved).ok), "%s changed: refused" % k)
	check(b.size() == 2 and b.balance(_ida) == 2, "nothing refused was kept or counted")
	check(b.refusals().size() >= 8, "each refusal was said aloud (%d)" % b.refusals().size())

	# Graph law (AC-P5d): another key order, a JSON round trip, the parents
	# given the other way round: the same entry, the same id.
	var relabelled: Dictionary = {}
	var keys: Array = e.keys()
	keys.reverse()
	for k: Variant in keys:
		relabelled[k] = e[k]
	relabelled["p"] = [String((e.p as Array)[1]), String((e.p as Array)[0])]
	relabelled["note"] = "not signed"
	check(String((relabelled.p as Array)[0]) == String(first.id), "(its parents given the other way round)")
	var wire: Variant = _json(relabelled)
	var c: Tangle = _web("C", _kc)
	r = c.merge([wire, _json(first)])
	check(bool(r.ok) and _list(c.ids()) == _sorted([e.id, first.id]) and c.balance(_ida) == 2,
		"keys reordered, numbers through JSON, parents reversed, the child first: the same ids and the same coins")
	check(not c.get_entry(String(e.id)).has("note"), "a field outside the signed content is not kept")
	check(int(b.append(_json(e) as Dictionary).duplicates) == 1 and b.size() == 2, "the same entry twice is held once")

	# Signed in A's name with another key: every web refuses it, A's own and
	# another's, for one reason.
	var forged: Dictionary = Tangle.make_entry("mint", _ida, "", 3, int(_clock.local_day().day), "walk", _clock.wall_ms() + 1,
		["", ""], Ledger.public_key(_kc), "A")
	Tangle.sign_entry(forged, _kc)
	check(Tangle.signature_holds(forged), "a forger can sign an entry naming A with its own key")
	var a: Tangle = _web("A", _ka)
	r = a.append(forged)
	var at_c: Dictionary = c.append(forged)
	check(not bool(r.ok) and String((r.refused[0] as Dictionary).why).begins_with("its author is not its key's") and a.size() == 0,
		"A's web refuses an entry in A's name under another key")
	check(not bool(at_c.ok) and not c.has(String(forged.id)) and String((at_c.refused[0] as Dictionary).why) == String((r.refused[0] as Dictionary).why),
		"and so does C's, for the same reason")

	# Shapes: one coin, a line, a skill, never paying oneself, ids for Hexys.
	var two: Dictionary = Tangle.make_entry("mint", _idc, "", 1, 9, "walk", 5, ["", ""], Ledger.public_key(_kc))
	two["n"] = 2
	Tangle.sign_entry(two, _kc)
	r = c.append(two)
	check(not bool(r.ok) and String((r.refused[0] as Dictionary).why).contains("one coin"), "an entry of two coins: refused")
	var shapes: Array = [
		[Tangle.make_entry("mint", _idc, "", 7, 9, "walk", 5, ["", ""], Ledger.public_key(_kc)), "no such line"],
		[Tangle.make_entry("mint", _idc, "", 1, 0, "walk", 5, ["", ""], Ledger.public_key(_kc)), "local day"],
		[Tangle.make_entry("pay", _idc, _idc, 0, 0, "wave", 5, ["", ""], Ledger.public_key(_kc)), "cannot pay itself"],
		[Tangle.make_entry("pay", _idc, _ida, 0, 0, "", 5, ["", ""], Ledger.public_key(_kc)), "taught skill"],
		[Tangle.make_entry("pay", _idc, "A", 0, 0, "wave", 5, ["", ""], Ledger.public_key(_kc)), "by its id"],
		[Tangle.make_entry("mint", "C", "", 1, 9, "walk", 5, ["", ""], Ledger.public_key(_kc)), "SHA-256 of a key"],
		[Tangle.make_entry("mint", _idc, "", 1, 9, "walk", 5, ["", ""], Ledger.public_key(_kc), "x".repeat(65)), "at most 64 bytes"],
		[Tangle.make_entry("gift", _idc, _ida, 0, 0, "x", 5, ["", ""], Ledger.public_key(_kc)), "minted or paid"],
	]
	for s: Array in shapes:
		var bad: Dictionary = s[0]
		Tangle.sign_entry(bad, _kc)
		r = c.append(bad)
		check(not bool(r.ok) and String((r.refused[0] as Dictionary).why).contains(String(s[1])),
			"refused: %s" % String((r.refused[0] as Dictionary).why if not (r.refused as Array).is_empty() else "nothing"))
	r = c.append({"kind": "mint"})
	check(not bool(r.ok), "not an entry: refused (%s)" % String((r.refused[0] as Dictionary).why))

	# An unknown parent: the entry waits, and counts nothing.
	var nowhere: String = Tangle.sha256_hex("nowhere")
	var orphan: Dictionary = Tangle.make_entry("mint", _idc, "", 1, 9, "walk", 5, [nowhere, ""], Ledger.public_key(_kc))
	Tangle.sign_entry(orphan, _kc)
	r = c.append(orphan)
	var w: Array = r.get("waiting", [])
	check(bool(r.ok) and not c.has(String(orphan.id)) and w.size() == 1 and String((w[0] as Dictionary).id) == String(orphan.id)
		and _list((w[0] as Dictionary).missing) == [nowhere] and c.balance(_idc) == 0,
		"an entry naming a parent this web lacks: not taken, it waits for that parent and counts nothing")
	check(_list(c.lacking([orphan.id, nowhere])) == [nowhere], "it is not asked for again; its parent is")
	check(c.size() == 2, "the web holds only what it took")


# -- parents from the newest tips ---------------------------------------------------

func _parents() -> void:
	_clock.set_wall_ms(WALL0 + 86_400_000 * 5)
	var a: Tangle = _web("A", _ka)
	var day: Dictionary = _clock.local_day()
	var e1: Dictionary = a.mint(_feed(1), day).entry
	check(_sorted(e1.p) == ["", ""], "the first entry of a web names no parent")
	_clock.advance_ms(1000)
	var e2: Dictionary = a.mint(_feed(2), day).entry
	check(_sorted(e2.p) == ["", String(e1.id)], "the second names the first (and no second one)")
	_clock.advance_ms(1000)
	var e3: Dictionary = a.mint(_feed(3), day).entry
	check(_sorted(e3.p) == _sorted([e1.id, e2.id]), "the third names the tip and the newest entry after it")
	check(_list(a.tips()) == [String(e3.id)], "one tip: the newest entry")

	# B and C mint apart; A takes theirs: three tips, the newest two named.
	var b: Tangle = _web("B", _kb)
	var c: Tangle = _web("C", _kc)
	_clock.advance_ms(1000)
	var eb: Dictionary = b.mint(_feed(4), day).entry
	_clock.advance_ms(1000)
	var ec: Dictionary = c.mint(_feed(5), day).entry
	check(bool(a.merge(b.entries()).ok) and bool(a.merge(c.entries()).ok), "A takes B's and C's entries")
	check(_list(a.tips()) == [String(ec.id), String(eb.id), String(e3.id)], "three tips, newest first")
	_clock.advance_ms(1000)
	var e4: Dictionary = a.mint(_feed(6), day).entry
	check(_sorted(e4.p) == _sorted([ec.id, eb.id]), "a new entry names the two newest tips")
	check(_list(a.tips()) == [String(e4.id), String(e3.id)], "the tip left over is named by the next one")
	_clock.advance_ms(1000)
	var e5: Dictionary = a.mint(_feed(1), _next_day()).entry
	check(_sorted(e5.p) == _sorted([e4.id, e3.id]), "and so the web closes again")


func _next_day() -> Dictionary:
	var d: Dictionary = _clock.local_day()
	d["day"] = int(d.day) + 1
	return d


## The ids as a plain sorted list.
func _sorted(a: Variant) -> Array:
	var out: Array = _list(a)
	out.sort()
	return out


## The ids as a plain list, in their order.
func _list(a: Variant) -> Array:
	var out: Array = []
	for v: Variant in a:
		out.append(String(v))
	return out


# -- one coin for a taught skill ---------------------------------------------------------

func _pay() -> void:
	_clock.set_wall_ms(WALL0 + 86_400_000 * 7)
	var a: Tangle = _web("A", _ka)
	var b: Tangle = _web("B", _kb)
	var c: Tangle = _web("C", _kc)
	var day: Dictionary = _clock.local_day()
	a.mint(_feed(1), day)
	_clock.advance_ms(1000)
	a.mint(_feed(2), day)
	var before: Array[String] = a.ids()
	var r: Dictionary = a.pay(_idb, "wave", [])
	check(not bool(r.ok) and String(r.reason).contains("no link"), "with no link a payment is refused: '%s'" % String(r.get("reason", "")))
	r = a.pay(_idb, "wave", [_idc])
	check(not bool(r.ok), "a link to another Hexy is not a link to the teacher")
	check(not bool(a.pay(_idb, "  ", [_idb]).ok), "a coin pays only for a taught skill: no skill, refused")
	check(not bool(a.pay(_ida, "wave", [_ida]).ok), "a Hexy cannot pay itself")
	check(a.ids() == before and a.balance(_ida) == 2, "the refusals moved nothing")
	_clock.advance_ms(1000)
	r = a.pay(_idb, "wave", [_idb])
	check(bool(r.ok) and a.balance(_ida) == 1 and a.balance(_idb) == 1, "the learner pays the teacher one coin")
	var e: Dictionary = r.entry if bool(r.ok) else {}
	check(String(e.get("kind", "")) == "pay" and String(e.get("by", "")) == _ida and String(e.get("to", "")) == _idb
		and int(e.get("n", 0)) == 1 and String(e.get("act", "")) == "wave", "the entry: one coin, A to B, for the skill 'wave'")
	check(bool(b.merge(a.entries()).ok) and b.balance(_ida) == 1 and b.balance(_idb) == 1, "the teacher's phone counts the same")

	# A learner with no coin is refused at the tap, and nothing moves.
	var c_before: Array[String] = c.ids()
	r = c.pay(_ida, "wave", [_ida])
	check(not bool(r.ok) and String(r.reason).begins_with("no coin"), "a learner with no coin is refused: '%s'" % String(r.get("reason", "")))
	check(c.ids() == c_before and c.balance(_idc) == 0, "and nothing moved")
	check(bool(c.merge(a.entries()).ok) and not bool(c.pay(_ida, "wave", [_ida]).ok), "coins held by others are not the learner's")
	_clock.advance_ms(1000)
	r = a.pay(_idb, "wave", [_idb])
	check(bool(r.ok) and a.balance(_ida) == 0 and a.balance(_idb) == 2, "the last coin pays too")
	r = a.pay(_idb, "wave", [_idb])
	check(not bool(r.ok) and a.balance(_ida) == 0 and a.balance(_idb) == 2, "then the learner is refused: no coin")
	var reader: Tangle = _web("", null)
	reader.merge(a.entries())
	check(not bool(reader.mint(_feed(3), day).ok) and not bool(reader.pay(_ida, "x", [_ida]).ok) and reader.balance(_idb) == 2,
		"a web with no key counts and signs nothing")


# -- saved, loaded, merged again --------------------------------------------------------

func _save_and_load() -> void:
	_clock.set_wall_ms(WALL0 + 86_400_000 * 9)
	var a: Tangle = _web("A", _ka, "a/wallet.json")
	var b: Tangle = _web("B", _kb, "b/wallet.json")
	var day: Dictionary = _clock.local_day()
	for line in [1, 2, 3]:
		_clock.advance_ms(1000)
		a.mint(_feed(line), day)
	_clock.advance_ms(1000)
	b.mint(_feed(4), day)
	Ledger.wallet_take(a, Ledger.wallet_give(b, Ledger.wallet_want(a, Ledger.wallet_summary(b))))
	_clock.advance_ms(1000)
	check(bool(a.pay(_idb, "wave", [_idb]).ok), "a web with mints, a merge and a payment")
	var file: String = _dir.path_join("a/wallet.json")
	check(FileAccess.file_exists(file), "each entry is written through SafeWrite as it is made")
	var text: String = FileAccess.get_file_as_string(file)

	var back: Tangle = _web("A", _ka, "a/wallet.json")
	var got: Dictionary = back.load_web()
	check(bool(got.ok) and int(got.loaded) == a.size() and (got.refused as Array).is_empty(), "the web loads back, every entry checked again")
	check(back.ids() == a.ids() and back.order() == a.order() and back.balances() == a.balances(),
		"the same ids, the same walk and the same balances")
	var again: Dictionary = back.merge(a.entries())
	check(bool(again.ok) and (again.added as Array).is_empty() and int(again.duplicates) == a.size(), "merged again with itself: nothing new")
	check(back.save() and FileAccess.get_file_as_string(file) == text, "saved again: the same file, byte for byte")
	_clock.advance_ms(1000)
	check(bool(back.mint(_feed(5), day).ok) and not bool(back.mint(_feed(1), day).ok), "the loaded web goes on with its rule (line 1 already fed today)")

	# A file changed behind the wallet's back loads without the changed entry
	# and what grew from it.
	var doc: Dictionary = JSON.parse_string(text)
	var rows: Array = doc.entries
	(rows[1] as Dictionary)["act"] = "swim"
	var bent_file: String = _dir.path_join("bent/wallet.json")
	DirAccess.make_dir_recursive_absolute(bent_file.get_base_dir())
	var f := FileAccess.open(bent_file, FileAccess.WRITE)
	f.store_string(JSON.stringify(doc))
	f.close()
	var bent: Tangle = _web("A", _ka, "bent/wallet.json")
	got = bent.load_web()
	var whys: Array = []
	for x: Dictionary in got.refused:
		whys.append(String(x.why).substr(0, 14))
	check(bool(got.ok) and not bent.has(String((rows[1] as Dictionary).id)) and whys.has("bad id: its co"),
		"a tampered entry is refused on load (%s)" % str(whys))
	check(bent.size() < a.size() and bent.size() > 0, "the rest loads (%d of %d)" % [bent.size(), a.size()])
	check(bent.size() + (got.waiting as Array).size() == (rows as Array).size() - 1,
		"what grew from it waits for it, counting nothing (%d waiting)" % (got.waiting as Array).size())

	# A write that fails: the coin is not minted.
	var blocker: String = _dir.path_join("blocked")
	f = FileAccess.open(blocker, FileAccess.WRITE)
	f.store_string("a file where a folder should be")
	f.close()
	var stuck: Tangle = Tangle.new("A", _ka, blocker.path_join("wallet.json"))
	var r: Dictionary = stuck.mint(_feed(1), day)
	check(not bool(r.ok) and String(r.reason).contains("not written") and stuck.size() == 0 and stuck.balance(_ida) == 0,
		"a wallet that cannot be written mints nothing: '%s'" % String(r.get("reason", "")))
