extends SceneTree

## Two actual Wmn peers over a link (B6: the stand-in for the Nearby plugin,
## each signing with its own key). One restarts with its persistent fabric
## identity while the other retains its seen-set. Fresh events must cross in
## both directions immediately; retransmissions must still be deduplicated.
const Air := preload("res://tests/mesh/support/air.gd")
const Keys := preload("res://tests/mesh/support/keys.gd")
const WmnScript := preload("res://scripts/logic/mesh/wmn.gd")
var _air = Air.new()
var _key_i := 0
var _checks := 0
var _fails := 0
var _rx := {"alpha": 0, "beta": 0}
var _token := ""


func _initialize() -> void:
	call_deferred("_run")


func _check(ok: bool, label: String) -> void:
	_checks += 1
	if not ok:
		_fails += 1
	print("%s %s" % ["PASS" if ok else "FAIL", label])


func _peer(who: String) -> Wmn:
	var peer := WmnScript.new()
	peer.link = _air.link()
	peer.key = Keys.key(0 if who == "alpha" else 1)
	peer.keep_ledger = false
	peer.bio_pulse = false
	root.add_child(peer)
	peer.peer_figure.connect(func(_src, _h): _rx[who] += 1)
	_check(peer.start(who) == OK, "%s starts" % who)
	# Send explicit events only; discovery remains on in the transport child.
	peer.set_process(false)
	return peer


func _wait_for(predicate: Callable, seconds: float = 3.0) -> void:
	var deadline := Time.get_ticks_msec() + int(seconds * 1000)
	while not predicate.call() and Time.get_ticks_msec() < deadline:
		await create_timer(0.02).timeout


func _figure(peer: Wmn, bits: int) -> Dictionary:
	return peer.fabric.emit_event(Wmn.WIRE_KIND, {Wmn.WIRE_KEY:
		Envelope6.to_wire(Envelope6.KIND_FIGURE, bits,
			{"when": 1, "body": bits, "who": peer.display_name()})}, 2)


func _run() -> void:
	_token = "wmn-restart-%d" % Time.get_ticks_usec()
	var a := _peer("alpha")
	var b := _peer("beta")
	await _wait_for(func(): return a.fabric.peer_count() == 1 and b.fabric.peer_count() == 1)
	_check(a.fabric.peer_count() == 1 and b.fabric.peer_count() == 1, "both discover the initial link")
	var old := _figure(a, 1)
	_figure(b, 2)
	await _wait_for(func(): return _rx.alpha == 1 and _rx.beta == 1)
	_check(_rx.alpha == 1 and _rx.beta == 1, "both rx counters advance before restart")
	var stable_id := a.fabric_id()
	a.stop()
	a.free()
	a = _peer("alpha")
	_check(a.fabric_id() == stable_id, "restart preserves the creature identity")
	await _wait_for(func(): return a.fabric.peer_count() == 1 and b.fabric.peer_count() >= 1)
	# Discovery must be mutual: b can still have the old transport in its roster.
	await _wait_for(func(): return b.fabric._transports[0].connected_peers().has(a.fabric._transports[0].link.endpoint))
	_check(b.fabric._transports[0].connected_peers().has(a.fabric._transports[0].link.endpoint), "survivor discovers the restarted transport")
	var fresh := _figure(a, 3)
	_figure(b, 4)
	await _wait_for(func(): return _rx.alpha == 2 and _rx.beta == 2)
	_check(String(fresh.src) == String(old.src), "new event keeps the original source")
	_check(String(fresh.eid) != String(old.eid), "first event after restart has a new event id")
	_check(_rx.alpha == 2, "restarted peer receives the survivor immediately")
	_check(_rx.beta == 2, "survivor receives the restarted peer immediately")
	_check(int(b.room.peers.get(stable_id, {}).get("bits", -1)) == 3, "survivor receives fresh body state")
	# Exact replay stays a duplicate, even after the sender has restarted.
	a.fabric._send(fresh)
	a.fabric._send(old)
	await create_timer(0.3).timeout
	_check(_rx.beta == 2, "fresh duplicate and previous-run replay are both suppressed")
	_check(_rx.alpha == 2, "relays never echo back to the restarted origin")
	a.stop()
	b.stop()
	a.free()
	b.free()
	_check(_checks >= 14, "all restart checks executed")
	print("WMN RESTART: %d checks, %d failures" % [_checks, _fails])
	quit(0 if _fails == 0 else 1)
