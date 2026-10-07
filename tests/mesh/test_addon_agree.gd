extends SceneTree
## (lg1) The add-on handshake agree: both halves on -> both sides learn it.

const Agree = preload("res://scripts/logic/mesh/addon_agree.gd")

var _fail := 0

func check(ok: bool, label: String) -> void:
	print(("PASS " if ok else "FAIL ") + label)
	if not ok:
		_fail += 1

func _initialize() -> void:
	var h: String = "ab".repeat(32)
	var a: RefCounted = Agree.new()
	var b: RefCounted = Agree.new()
	check(a.set_mine([{"hash": h, "id": "hexy_metro"}]).send.is_empty(), "mine alone: no agree")
	check(a.offer_heard("B", {"hash": "cd".repeat(32), "name": "hexy_other.gd"}).send.is_empty(), "their other add-on: no agree")
	b.set_mine([{"hash": h, "id": "hexy_metro"}])
	var oa: Dictionary = a.offer_heard("B", {"hash": h, "name": "hexy_metro.gd"})
	check(oa.send.size() == 1 and String(oa.send[0].to) == "B" and String(oa.send[0].msg.m) == "addon_agree", "both halves on: one addon_agree to the peer")
	check(a.offer_heard("B", {"hash": h, "name": "hexy_metro.gd"}).send.is_empty(), "the agree is said once")
	check(not a.agreed("B", h), "A has not learned before B speaks")
	var hb: Dictionary = b.heard("A", oa.send[0].msg)
	check(hb.send.size() == 1 and String(hb.send[0].to) == "A", "B answers with its own agree")
	check(hb.learned.size() == 1 and String(hb.learned[0].peer) == "A" and String(hb.learned[0].id) == "hexy_metro", "B learns the pair")
	var ha: Dictionary = a.heard("B", hb.send[0].msg)
	check(ha.learned.size() == 1 and String(ha.learned[0].peer) == "B", "A learns the pair from B's agree")
	check(ha.send.is_empty(), "A says nothing more")
	check(a.agreed("B", h) and b.agreed("A", h), "both sides agreed")
	check(a.pairs() == [{"peer": "B", "hash": h, "id": "hexy_metro"}], "pairs lists the agreed one")
	b.set_mine([])
	check(not b.agreed("A", h), "detached here: the pair is forgotten")
	check(b.heard("A", Agree.message(h, "hexy_metro")).learned.is_empty(), "an agree for an add-on not here is ignored")
	var again: Dictionary = b.set_mine([{"hash": h, "id": "hexy_metro"}])
	check(again.send.size() == 1, "attached again: the agree is said again")
	a.set_linked([])
	check(a.pairs().is_empty(), "the peer unlinked: forgotten")
	check(a.heard("B", {"m": "addon_offer", "addon_offer": {"hash": h}}).send.is_empty(), "other kinds are not the agree's")
	print("addon_agree: %s" % ("OK" if _fail == 0 else "%d FAIL" % _fail))
	quit(1 if _fail > 0 else 0)
