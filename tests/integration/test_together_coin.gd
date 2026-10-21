extends "res://tests/integration/test_wiring_mesh.gd"
## OWN TEST (gd6, owner round 4 A): THE TOGETHER COIN on the real road. Two real Rings
## over simulated air (two real Mesh peers, real keys, the real journal, brain feed and
## wallet). Each phone recognises its skill "wave" (actions.gd _recognised, the
## watcher's own road), 1 s apart -> "together_seen", one coin minted on EACH phone
## ("together_coin wave coin=<id> members=2"), balance 1 each, the tick's
## together_notes "together: wave · +1 coin"; after the 60 s cooldown, the same day:
## the wallet's own law (one line-6 coin a day) answers "already fed today (line 6)".
const ProofScript = preload("res://scripts/logic/floor/proof.gd")


func _proof(prefix: String) -> Array:
	return ProofScript.tail.filter(func(l): return String(l).begins_with("hexy proof: " + prefix))


func _both(a: Object, b: Object) -> void:
	a.actions._recognised({"id": "w-a", "name": "wave", "s": 0.8, "verdict": "recognized"}, {"window": [], "channels": 6})
	clock.advance_ms(1000)
	b.actions._recognised({"id": "w-b", "name": "wave", "s": 0.8, "verdict": "recognized"}, {"window": [], "channels": 6})
	beat(2)


func run_case() -> void:
	var a = new_ring(0, true)
	var b = new_ring(1, true)
	beat(3)
	var ida: String = a.mesh.my_id()
	var idb: String = b.mesh.my_id()
	check(a.mesh.is_linked(idb) and b.mesh.is_linked(ida), "the two Hexys are linked")
	check(a.actions.wallet.balance(ida) == 0 and b.actions.wallet.balance(idb) == 0, "no coin before")
	for pair in [[a, "w-a"], [b, "w-b"]]:
		pair[0].actions.skill_store.add({"id": String(pair[1]), "name": "wave", "steps": 1, "channels": 6, "senses": ["body"],
			"input": "motion", "kind": "gesture", "examples": 3, "columns": [], "at_ms": 0})
	ProofScript.tail.clear()
	_both(a, b)
	var coins: Array = _proof("together_coin wave")
	check(coins.size() == 2 and coins.all(func(l): return String(l).ends_with("members=2")), "together_coin on both phones %s" % str(_proof("together_")))
	check(_proof("together_seen wave").size() == 2, "together_seen on both %s" % str(_proof("together_seen")))
	check(a.actions.wallet.balance(ida) == 1 and b.actions.wallet.balance(idb) == 1, "one coin in each wallet (%d, %d)" % [a.actions.wallet.balance(ida), b.actions.wallet.balance(idb)])
	var notes: Array = a.tick(clock.ticks_ms()).get("together_notes", [])
	check(notes.any(func(n): return String(n.text) == "together: wave · +1 coin"), "the tick carries 'together: wave · +1 coin' %s" % str(notes))
	var kinds: Array = (a.actions.wallet_view().entries as Array).map(func(e): return String(e.kind))
	check(kinds.has("mint"), "the coin is an entry of the share face's ledger (wallet_view) %s" % str(kinds))
	clock.advance_ms(61000)
	ProofScript.tail.clear()
	_both(a, b)
	var none: Array = _proof("together_none wave why=")
	check(none.size() == 2 and String(none[0]).contains("already fed today (line 6)"), "a second match the same day: no coin, the wallet says why %s" % str(_proof("together_")))
	check(a.actions.wallet.balance(ida) == 1 and b.actions.wallet.balance(idb) == 1, "still one coin each")
