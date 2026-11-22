extends "res://tests/integration/test_wiring_mesh.gd"
## (f1) BUILD 1, CONNECT: chat crosses between the two phones, always, and the
## proof lines every later build reads.
##   - the chat listener is connected where the mesh starts (actions._listen_chat),
##     once, with the wallet absent: a line heard on the mesh reaches the chat;
##     _close_exchanges leaves it, close() takes it off;
##   - two real rings with no wallet: a line typed on one shows on the other;
##   - the proof line ("hexy proof: <act> <peer8> <detail>") and its limits;
##   - the hit table ("hexy hit: <face> <handle> <fx> <fy>"): its formatting, its
##     handle ids, and the screen printing it only when the set changes.
const Proof = preload("res://scripts/logic/floor/proof.gd")
const HitTable = preload("res://ui/hit_table.gd")
const Model = preload("res://scripts/integration/screen_model.gd")
const Screen = preload("res://ui/screen.gd")
const Fakes = preload("res://tests/integration/support/screen_fakes.gd")


## A mesh that hears and sends chat and nothing else: no link, so no exchange is wired.
class ChatOnlyMesh:
	extends RefCounted
	signal chat_heard(id: String, msg: Dictionary)
	signal linked(id: String)
	signal wallet_heard(id: String, msg: Dictionary)
	signal history_heard(id: String, items: Array)
	signal pumped(now_ms: int)
	var key: CryptoKey = null
	var started: bool = false
	var link_after_ms: int = 0
	var sent: Array = []
	func has_link() -> bool:
		return false
	func start(_name: String) -> Dictionary:
		started = true
		return {"ok": true}
	func send_chat(to: String, msg: Dictionary) -> String:
		sent.append([to, msg])
		return ""
	func stop() -> void:
		started = false


func chat_conns(r: Object) -> int:
	var n: int = 0
	for c: Dictionary in r.mesh.chat_heard.get_connections():
		if c.callable.get_object() == r.actions:
			n += 1
	return n


func said_them(r: Object) -> Array:
	var tc: Variant = r.last_tick.get("together_chat")
	if not (tc is Dictionary):
		return []
	return (tc.lines as Array).filter(func(l): return l.side == "them").map(func(l): return l.text)


func run_case() -> void:
	_listener_alone()
	_two_rings_no_wallet()
	_proof_lines()
	_hit_table()
	_screen_prints_once()


## A stand-in mesh with no link: the exchanges are not wired, the chat is.
func _listener_alone() -> void:
	var r = new_ring(2)
	rings.erase(r)  # it is closed here: the other cases tick every ring in `rings`
	var mesh := ChatOnlyMesh.new()
	r.mesh = mesh
	var a: Object = r.actions
	check(not a.chat_listening(), "before the mesh starts, no listener")
	a._start_mesh()
	check(a.wallet_exchange == null and a.chat_listening(), "no link: no exchange, and the chat listens")
	check(chat_conns(r) == 1, "connected once")
	a._listen_chat()
	a._start_mesh()
	check(chat_conns(r) == 1, "a second start does not connect it twice")
	a._close_exchanges()
	check(a.chat_listening(), "closing the exchanges leaves the chat listener")
	# A line heard reaches the chat: the Hexy must be near to be answered, so it is in the tick.
	var peer: String = "abcdef0123456789abcdef0123456789"
	a.together_chat_tick({"peers": [{"id": peer, "name": "", "linked": true, "direct": true, "hops": 1, "near_s": 10.0}]}, 1000)
	a._together_chat_open(peer, a.OPEN_SAID, false)
	mesh.chat_heard.emit(peer, {"text": "hello without a wallet"})
	var heard: Array = (a._tc_lines as Array).filter(func(l): return l.side == "them").map(func(l): return l.text)
	check(heard == ["hello without a wallet"], "a line heard on a mesh with no wallet reaches the chat (%s)" % str(heard))
	var why: String = a._tc_send(peer, {"text": "back"})
	check(why == "" and mesh.sent.size() > 0 and (mesh.sent.back()[1] as Dictionary).get("text") == "back", "a line goes out through the same mesh")
	a.close()
	check(not a.chat_listening() and chat_conns(r) == 0, "close() takes the listener off the mesh")


## Two real rings whose wallets are absent: the line typed on A shows on B.
func _two_rings_no_wallet() -> void:
	var a = new_ring(0)
	var b = new_ring(1)
	for r: Object in [a, b]:
		r.actions._wallet_built = true  # the wallet is never built: absent, as when it faults
	b.actions.auto_chat = false
	beat(8)  # the link needs a few beats without a wallet to answer
	check(a.actions.chat_listening() and b.actions.chat_listening(), "both listen after the mesh started")
	check(a.actions.wallet_exchange == null and b.actions.wallet_exchange == null, "and neither has an exchange (no wallet)")
	check(a.last_tick.peers is Array and a.last_tick.peers.size() == 1 and a.last_tick.peers[0].linked, "the two Hexys are linked")
	check(a.act("together_chat").ok, "A opens the chat")
	beat(2)
	check(b.act("together_chat").ok, "B opens it too")
	beat(2)
	var m = Model.new()
	m.set_meta("connect_birth_asked", true)  # (gd6) the birth asked on opening has its own tests
	m.ring = b
	m.update(b.last_tick, clock.ticks_ms())
	var s = Screen.new()
	root.add_child(s)
	s.set_anchors_preset(Control.PRESET_TOP_LEFT)
	s.size = Vector2(412, 840)
	s.bind(m)
	b.actions.chat_changed.connect(func(lines: Array): m.receive_chat(lines, clock.ticks_ms()))
	check(a.act("together_chat", {"text": "across with no wallet"}).ok, "A sends a line")
	beat(2)
	check(said_them(b) == ["across with no wallet"], "it shows on B (%s)" % str(said_them(b)))
	s._process(0.0)  # the next screen frame consumes the store invalidation, without input
	var heard: Array = s.chat.room.bubbles().filter(func(row): return " ".join(row.lines) == "across with no wallet")
	check(not m.chat_open and heard.size() == 1 and not heard[0].own and heard[0].them
		and Rect2(Vector2.ZERO, s.chat.room.size).encloses(heard[0].rect),
		"the checked mesh line reaches B's visible floating left bubble without a screen tick or tap %s %s" % [str(m.chat_open), str(s.chat.room.bubbles().map(func(r): return [" ".join(r.lines), r.own, r.them, r.rect]))])
	s.queue_free()


func _proof_lines() -> void:
	var id: String = "abcdef0123456789abcdef"
	check(Proof.line("chat_send", id, "hi there") == "hexy proof: chat_send abcdef01 hi there", "proof: act, first 8 of the peer, the detail")
	check(Proof.line("chat_heard", "", "hi") == "hexy proof: chat_heard - hi", "proof: no peer is a dash")
	check(Proof.peer8("abc") == "abc" and Proof.peer8("  ") == "-", "proof: a short id stays whole")
	check(Proof.line("chat_send", id, "a\nb\r\nc\td") == "hexy proof: chat_send abcdef01 a b  c d", "proof: one line only")
	var long: String = Proof.line("chat_send", id, "x ".repeat(100))
	check(long.length() <= ("hexy proof: chat_send abcdef01 ").length() + 120 and not long.contains("\n"), "proof: the detail stops at 120 characters")
	var key_like: String = "A".repeat(40)
	check(Proof.line("chat_send", id, "key " + key_like).ends_with("key [hidden]"), "proof: a key-like run is never printed")
	check(Proof.line("two words", id, "x").begins_with("hexy proof: two_words "), "proof: the act is one word")
	check(Proof.say("chat_heard", id, "printed") == "hexy proof: chat_heard abcdef01 printed", "proof: say prints and returns the line")
	check(Proof.line("chat_send", id, "refused one line a second") == "hexy proof: chat_send abcdef01 refused one line a second", "proof: a refusal names why")


func _hit_table() -> void:
	check(HitTable.line("connect", "chat_field", 0.5, 0.9) == "hexy hit: connect chat_field 0.500 0.900", "hit line: face handle fx fy, 3 decimals")
	check(HitTable.line("any", "chat_send", 0.123456, 1.0) == "hexy hit: any chat_send 0.123 1.000", "hit line: rounded to 3 decimals")
	var id: String = "abcdef0123456789zzzz"
	check(HitTable.handle_id({"do": "peer", "id": id, "name": "x"}) == "blip_abcdef01", "hit id: a blip is blip_<peer8>")
	check(HitTable.handle_id({"do": "peer_act", "act": "chat"}) == "card_chat", "hit id: card_chat")
	check(HitTable.handle_id({"do": "peer_act", "act": "match"}) == "card_match", "hit id: card_match")
	check(HitTable.handle_id({"do": "peer_close"}) == "card_close", "hit id: card_close")
	check(HitTable.handle_id({"do": "dial", "i": 2}) == "dial_2", "hit id: a dial by its index")
	check(HitTable.handle_id({"do": "rf_cast"}) == "rf_cast", "hit id: a bare action is its name")
	check(HitTable.handle_id({"do": "rf_read", "kind": "seat", "i": 3}) == "rf_seat_3", "hit id: a reading by kind and index")
	check(HitTable.token("a b/c|d") == "a_b_c_d" and HitTable.token("") == "x", "hit id: one token, no space")
	var lines: PackedStringArray = HitTable.lines_of([
		{"face": "any", "handle": "gear", "at": Vector2(380, 40)},
		{"face": "connect", "handle": "blip_a", "at": Vector2(206, 420)},
		{"face": "connect", "handle": "blip_a", "at": Vector2(100, 420)}], Vector2(412, 840))
	check(lines.size() == 3 and lines[0] == "hexy hit: any gear 0.922 0.048" and lines[1] == "hexy hit: connect blip_a 0.500 0.500"
		and lines[2] == "hexy hit: connect blip_a_2 0.243 0.500", "hit lines: fractions of the viewport, a repeat gets _2 (%s)" % str(lines))
	check(HitTable.lines_of([{"face": "any", "handle": "gear", "at": Vector2(1, 1)}], Vector2.ZERO).is_empty(), "no viewport, no table")


## The screen prints the table when the set of handles changes, not at each refresh.
func _screen_prints_once() -> void:
	var m = Model.new()
	m.ring = Fakes.FakeBackend.new()
	var s = Screen.new()
	root.add_child(s)
	s.set_anchors_preset(Control.PRESET_TOP_LEFT)
	s.size = Vector2(412, 840)
	s.bind(m)
	m.defer_save = false
	m.update(Fakes.nothing(), 1000)
	s.refresh(1000)
	s._hit_hash = 0
	var first: PackedStringArray = s.print_hits(1000)
	check(not first.is_empty() and Array(first).all(func(l): return l.begins_with("hexy hit: ")), "the screen prints its table (%d lines)" % first.size())
	var handles: Array = Array(first).map(func(l): return l.split(" ")[3])
	check(handles.has("chat_field") and handles.has("chat_send") and handles.has("gear"), "the chat field, its send mark and the gear are in it (%s)" % str(handles))
	var any_faces: bool = Array(first).filter(func(l): return l.split(" ")[3] in ["chat_field", "chat_send", "gear"]).all(func(l): return l.split(" ")[2] == "any")
	check(any_faces, "and they belong to every face")
	var in_view: bool = Array(first).all(func(l): return float(l.split(" ")[4]) >= 0.0 and float(l.split(" ")[4]) <= 1.0 and float(l.split(" ")[5]) >= 0.0 and float(l.split(" ")[5]) <= 1.0)
	check(in_view, "every centre lies inside the viewport")
	check(s.print_hits(1001).is_empty(), "the same set prints nothing again")
	s.queue_free()
