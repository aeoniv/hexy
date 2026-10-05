extends "res://tests/integration/test_wiring_mesh.gd"

func run_case() -> void:
	var a = new_ring(0, true)
	var b = new_ring(1, true)
	beat(3)
	check(a.last_tick.wallet.balance == 0 and a.last_tick.wallet.entries == [], "linked ticks alone mint nothing")
	check(a.actions.wallet.me == a.mesh.my_id() and b.actions.wallet.me == b.mesh.my_id(), "wallet and mesh share each phone's key")
	check(a.last_tick.exchange == null and b.last_tick.exchange == null, "linked rings without a request have absent exchange")
	var act: Dictionary = {"kind": "sensed", "line": 3, "act": "walk", "source": "motion", "addon": "body", "frame": a.last_tick.frame, "completion_id": "walk-1"}
	check(a.actions.commit(act, clock.ticks_ms()).ok, "a sensed line is fed through the real completion route")
	beat()
	check(a.last_tick.wallet.balance == 1, "first successful line feed mints one coin")
	act.completion_id = "walk-2"
	a.actions.commit(act, clock.ticks_ms())
	beat()
	check(a.last_tick.wallet.balance == 1, "same line on same day mints no second coin")
	var entry: Dictionary = a.last_tick.wallet.entries[0]
	check(entry.kind == "mint" and entry.parents.size() == 2 and not entry.void and entry.id.length() == 64, "wallet entries expose id, kind, two parents and void")
	check(b.actions.wallet.has(entry.id), "linked wallet exchange replicates the signed entry")
	check(a.last_tick.wallet.holds.coins == 1 and a.last_tick.wallet.holds.skills == 0 and a.last_tick.wallet.holds.history_hours > 0, "wallet holds count actual skills, coins and sampled hours")
	# The history link hook sends only held samples, and keeps provenance on arrival.
	check(b.actions.history.met_ids().has(a.mesh.my_id()), "the linked hook automatically exchanges held hourly history")
	check(b.tick_time.history.met().get(a.mesh.my_id()) == a.history.mine(), "time reads the same peer rows received by the mesh")
	for i in 1000:
		var day: int = 1000 + i / 24
		var hour: int = i % 24
		a.actions.history._mine[day * 24 + hour] = Actions.HistoryScript.row_of([0.1, 0.2, 0.3, 0.4, 0.5, 0.6], day, hour)
	a.actions._history_linked(b.mesh.my_id())
	air.flush()
	check(b.actions.history.met()[a.mesh.my_id()].size() == a.actions.history.mine().size(), "long held history crosses the mesh in bounded pages")
	# Teach a real mushroom-body column, save it, then buy through the action seam.
	var mb: Object = b.actions.practice.skills._engine(6)
	var values := PackedFloat32Array()
	for ch in 6:
		for t in 32: values.append(sin(float(t) * 0.5 + ch) * 6.0)
	mb.teach("wave#0", values, "yes")
	var column: Dictionary = mb.export_skill("wave#0")
	var rec: Dictionary = {"id": "wave", "name": "wave", "senses": ["body"], "channels": 6,
		"steps": 1, "samples": 32, "step_seconds": [2.0], "columns": [column]}
	check(b.actions.skill_store.add(rec).ok, "teacher saves a real skill")
	beat(3)
	check(a.last_tick.peers[0].skills.has("wave"), "changed saved names go out on the mesh")
	check(a.act("skill_request", {"peer": b.mesh.my_id(), "name": "wave"}).ok, "a skill request awaits confirmation")
	check(a.tick(clock.ticks_ms()).exchange.step == "confirm" and a.actions.wallet.balance(a.mesh.my_id()) == 1, "unconfirmed request spends nothing")
	check(a.act("skill_refuse").ok and a.tick(clock.ticks_ms()).exchange.done, "refuse ends the unconfirmed request")
	a.act("skill_request", {"peer": b.mesh.my_id(), "name": "wave"})
	check(a.act("skill_confirm").ok, "confirm starts the exchange's receive-check-stage-pay-restore order")
	air.flush()
	beat(3)
	check(a.last_tick.exchange.done and a.last_tick.exchange.step == "done", "exchange completion reaches the tick: " + str(a.last_tick.exchange))
	check(a.last_tick.wallet.balance == 0 and b.last_tick.wallet.balance == 1, "one coin moved to the real teacher")
	check(a.actions.skill_store.by_name("wave").get("from_id") == b.mesh.my_id(), "paid record restored with teacher provenance")
	var pay_rows: Array = a.last_tick.wallet.entries.filter(func(e: Dictionary) -> bool: return e.kind == "pay")
	check(pay_rows.size() == 1 and not pay_rows[0].void, "tick carries the counted payment")
	check(a.last_tick.wallet.entries.size() <= Actions.WALLET_ENTRIES, "wallet view is bounded to fifty entries")
	a.act("skill_request", {"peer": b.mesh.my_id(), "name": "another"})
	check(not a.act("skill_confirm").ok and a.tick(clock.ticks_ms()).exchange.reason == "no coin", "a failed exchange carries the API's reason")
	var void_entry: Dictionary = Actions.TangleScript.make_entry("pay", a.mesh.my_id(), b.mesh.my_id(), 0, 0,
		"unfunded", clock.wall_ms(), a.actions.wallet.select_parents(), Actions.TangleScript.public_of(Keys.key(0)), "learner")
	Actions.TangleScript.sign_entry(void_entry, Keys.key(0))
	a.actions.wallet.append(void_entry)
	var void_rows: Array = a.tick(clock.ticks_ms()).wallet.entries.filter(func(e: Dictionary) -> bool: return e.void)
	check(void_rows.size() == 1 and void_rows[0].id == void_entry.id, "a signed unfunded payment remains visible as void")
	# The view keeps the newest fifty walk entries, with exact total balance.
	air.reach(a.mesh.link, b.mesh.link, false)
	for i in 51:
		a.actions.wallet.mint({"kind": "sensed", "line": 1, "addon": "body", "act": "bounded"}, {"frame": "local_day", "day": 1000 + i})
	var bounded: Dictionary = a.tick(clock.ticks_ms()).wallet
	check(bounded.entries.size() == 50 and bounded.balance == 51 and bounded.entries[0].id != entry.id, "newest fifty entries retained without capping balance")
	var kept = Actions.TangleScript.new("", Keys.key(0), a.actions.wallet.path)
	kept.load_web()
	check(kept.size() == a.actions.wallet.size() and kept.balance(kept.me) == 51, "wallet survives a reload")
	# A corrupt wallet is absent, not a made-up empty balance.
	var d = new_ring(3)
	var file = FileAccess.open(String(d.receipts.path) + ".wallet.json", FileAccess.WRITE)
	file.store_string("false")
	file.close()
	deny(d)
	check(d.tick(clock.ticks_ms()).wallet == null, "unreadable wallet is absent")
