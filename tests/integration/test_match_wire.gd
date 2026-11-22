extends SceneTree
const Ring = preload("res://scripts/integration/ring.gd")
const Scratch = preload("res://tests/support/scratch.gd")
const MatchWish = preload("res://scripts/logic/mesh/match_wish.gd")
const Model = preload("res://scripts/integration/screen_model.gd")
const Face = preload("res://ui/faces/face_connect.gd")
const Proof = preload("res://scripts/logic/floor/proof.gd")
const Keys = preload("res://tests/mesh/support/keys.gd")

class RelayMesh extends RefCounted:
	signal linked(id: String)
	signal wallet_heard(id: String, msg: Dictionary)
	signal history_heard(id: String, items: Array)
	signal pumped(now_ms: int)
	signal chat_heard(id: String, msg: Dictionary)
	var key: CryptoKey
	var started: bool = true
	var other: RelayMesh
	var sent: Array = []
	var refuse_wallet: bool = false
	var queued: bool = false
	var inbox: Array = []
	var wmn: Variant = null
	var heard_ms: int = 0
	func _init(k: CryptoKey) -> void:
		key = k
	func my_id() -> String:
		return Ledger.hexy_id(key)
	func peers() -> Array:
		return [{"id": other.my_id(), "name": "other", "linked": true, "direct": true,
			"wedge": -1, "hops": 1, "band": "here", "skills": [], "near_s": 10.0,
			"last_seen_ms": heard_ms}] if other != null else []
	func has_link() -> bool:
		return true
	func is_linked(id: String) -> bool:
		return other != null and id == other.my_id()
	func peer_count() -> int:
		return 1 if other != null else 0
	func needs() -> PackedStringArray:
		return PackedStringArray()
	func state() -> String:
		return "on"
	func why() -> String:
		return "wallet refused" if refuse_wallet else ""
	func set_wedge(_wedge: int) -> void:
		pass
	func set_facing(_facing: Dictionary) -> void:
		pass
	func send_chat(_to: String, _msg: Dictionary) -> String:
		return ""
	func set_skills(_skills: Array) -> void:
		pass
	func share(_judgement: Dictionary) -> Dictionary:
		return {"available": true, "sent": false}
	func pump(now_ms: int, _x: Variant) -> Array:
		heard_ms = now_ms
		pumped.emit(now_ms)
		return []
	func nodes() -> Array:
		return []
	func links() -> Array:
		return []
	func events() -> Array:
		return []
	func room_time() -> Variant:
		return null
	func gathering() -> Variant:
		return null
	func take_gatherings() -> Array:
		return []
	func gathering_company() -> Dictionary:
		return {"active": false}
	func send_wallet(to: String, msg: Dictionary) -> bool:
		if refuse_wallet:
			return false
		sent.append(msg.duplicate(true))
		if other == null or to != other.my_id():
			return false
		if queued:
			other.inbox.append({"peer": my_id(), "msg": msg.duplicate(true)})
		else:
			other.wallet_heard.emit(my_id(), msg.duplicate(true))
		return true
	func deliver() -> void:
		if not inbox.is_empty():
			var row: Dictionary = inbox.pop_front()
			wallet_heard.emit(row.peer, row.msg)
	# The real mesh's history door (scripts/logic/mesh/mesh.gd send_history):
	# this relay carries the wallet only, so a card goes nowhere.
	func send_history(_to: String, _items: Array) -> bool:
		return false
	func stop() -> void:
		started = false

var failures: int = 0
var proof_a: Array[String] = []
var proof_b: Array[String] = []

func _card(m: Object, r: Object, peer: String) -> Dictionary:
	m.update(r.tick(r.clock_ms()), r.clock_ms())
	m.face_tap({"do": "peer", "id": peer}, r.clock_ms())
	return m.face_view(5).shell

func _result_words(m: Object) -> Array:
	return m.stream_view().filter(func(d): return String(d.get("text", "")).begins_with("Match with "))

func check(ok: bool, label: String) -> void:
	print("PASS: " if ok else "FAIL: ", label)
	if not ok:
		failures += 1

func _relay(r: Object) -> RelayMesh:
	var mesh := RelayMesh.new(r.mesh.key)
	r.mesh = mesh
	mesh.wallet_heard.connect(r.actions._match_heard)
	mesh.linked.connect(r.actions._match_linked)
	mesh.pumped.connect(r.actions._match_pumped)
	return mesh

func _initialize() -> void:
	var dir: String = Scratch.make("wg_match_wire")
	if dir == "":
		check(false, "scratch folder available")
		quit(1)
		return
	var old_key: String = Ledger.key_path
	Ledger.key_path = dir.path_join("a.pem")
	var a = Ring.new(dir.path_join("a.receipts.json"))
	Ledger.key_path = dir.path_join("b.pem")
	var b = Ring.new(dir.path_join("b.receipts.json"))
	var ma: RelayMesh = _relay(a)
	var mb: RelayMesh = _relay(b)
	ma.other = mb
	mb.other = ma
	var model_a = Model.new()
	var model_b = Model.new()
	model_a.ring = a
	model_b.ring = b
	a.actions.match_proof.connect(func(line: String): proof_a.append(line))
	b.actions.match_proof.connect(func(line: String): proof_b.append(line))
	a.match_completed.connect(func(row: Dictionary): model_a.match_result(row, a.clock_ms()))
	b.match_completed.connect(func(row: Dictionary): model_b.match_result(row, b.clock_ms()))
	_card(model_a, a, mb.my_id())
	_card(model_b, b, ma.my_id())
	check(a.match_wish != null and b.match_wish != null, "one match instance per shell")
	check(a.tick(a.clock_ms()).match[mb.my_id()].result == null, "tick has linked peer with no result")
	var before_no_birth: int = ma.sent.size()
	var no_birth: Dictionary = a.act("match_tap", {"peer": mb.my_id()})
	check(not no_birth.ok and String(no_birth.reason) == MatchWish.REASON_NO_FIGURE and ma.sent.size() == before_no_birth, "no birth sends nothing and answers why")
	check(proof_a.has(Proof.line("match_wait", mb.my_id(), "birth_missing mine")), "local missing birth prints its proof")
	# The person postponed the greeting's birth question before tapping match.
	model_a.birth_answer(Model.BirthAsk.LATER_LABEL, a.clock_ms())
	model_a.face_tap({"do": "peer_act", "act": "match"}, a.clock_ms())
	var offer: Array = model_a.chat_view(a.clock_ms()).bubbles.filter(func(d): return String(d.get("text", "")).begins_with("Your birth is missing"))
	check(offer.size() == 1 and offer[0].chips.size() == 1 and offer[0].chips[0].id == Model.BIRTH_ASK_CHIP, "missing local birth offers exactly one ask chip")
	model_a.chip_pressed(Model.BIRTH_ASK_CHIP, a.clock_ms())
	check(model_a.birth_ask.step == "date", "ask chip starts the existing birth question")
	model_a.birth_answer("1990-01-01", a.clock_ms())
	model_a.birth_answer("12:00", a.clock_ms())
	model_a.birth_answer("-02:00", a.clock_ms())
	check(a.tick_time.birth_figure() is Dictionary, "A keeps proof birth locally through the ask (Sao Paulo UTC-02:00)")
	check(a.actions.match_view(a.clock_ms())[mb.my_id()].mine, "keeping birth resumes the tapped match over the real ring")
	var missing: Dictionary = a.actions.match_view(a.clock_ms())[mb.my_id()]
	check(missing.missing == "theirs" and missing.result == null, "caller knows the peer birth is missing, with no numbers")
	check(proof_a.has(Proof.line("match_wait", mb.my_id(), "birth_missing theirs")) and proof_b.has(Proof.line("match_wait", ma.my_id(), "birth_missing mine")), "both phones print which birth is missing")
	model_b.birth_answer(Model.BirthAsk.LATER_LABEL, b.clock_ms())
	_card(model_b, b, ma.my_id())
	check(model_b._match_birth_offer and b.actions.match_view(b.clock_ms())[ma.my_id()].missing == "mine", "receiving phone names its own missing birth and offers the ask")
	var missing_msg: Dictionary = mb.sent.filter(func(msg): return msg.m == MatchWish.KIND_MISSING)[0].duplicate(true)
	missing_msg.sg = "forged"
	check(not a.match_wish.hear(mb.my_id(), missing_msg, a.clock_ms()).ok, "forged missing-birth report is refused")
	a.match_wish.cancel(mb.my_id())
	b.match_wish.cancel(ma.my_id())
	ma.sent.clear()
	mb.sent.clear()
	check(bool(b.tick_time.birth_set({"by": "chat", "date": "1985-06-15", "hour": "08:30", "place": 60}).ok), "B keeps proof birth locally (Lisbon UTC+01:00)")
	ma.refuse_wallet = true
	var refused: Dictionary = a.act("match_tap", {"peer": mb.my_id()})
	check(not refused.ok and refused.reason == "wallet refused" and not a.actions.match_view(a.clock_ms())[mb.my_id()].mine,
		"mesh refusal is said and leaves no standing wish")
	ma.refuse_wallet = false
	var completions: Array = []
	a.match_completed.connect(func(row: Dictionary) -> void: completions.append(row.duplicate()))
	check(bool(a.act("match_tap", {"peer": mb.my_id()}).ok) and ma.sent.size() >= 1 and ma.sent[0].m == "match_challenge", "one tap requests a fresh challenge")
	check(not JSON.stringify(ma.sent[0]).contains("fig") and not JSON.stringify(ma.sent[0]).contains("given"), "no figure leaves on one tap")
	check(a.tick(a.clock_ms()).match[mb.my_id()].mine and not a.last_tick.match[mb.my_id()].theirs, "tick marks one standing tap")
	check(b.actions.match_view(b.clock_ms())[ma.my_id()].theirs, "the other phone shows the received wish")
	model_b.update(b.tick(b.clock_ms()), b.clock_ms())
	model_b.face_tap({"do": "peer_close"}, b.clock_ms())
	check(model_b.face_view(5).marks[0].wish, "incoming wish is visible on the radar before opening the card")
	check(proof_a.has(Proof.line(MatchWish.KIND_WISH, mb.my_id(), "sent")) and proof_b.has(Proof.line(MatchWish.KIND_WISH, ma.my_id(), "heard")), "wish proofs come from both mesh endpoints")
	var pending_at: int = a.clock_ms() + MatchWish.LAPSE_MS
	ma.pumped.emit(pending_at)
	var pending_lapsed: Dictionary = a.actions.match_view(pending_at)[mb.my_id()]
	check(not pending_lapsed.mine and not pending_lapsed.theirs, "unanswered standing wish lapses at 60 seconds")
	check(bool(a.act("match_tap", {"peer": mb.my_id()}).ok), "a new wish follows the lapse")
	var sent_before_link: int = ma.sent.size()
	ma.linked.emit(mb.my_id())
	# (ad2) A new link also offers this phone's add-ons (addon_share._linked);
	# the match's own message must still be among what the link sent.
	var owed: Array = ma.sent.slice(sent_before_link).filter(func(x: Dictionary) -> bool: return String(x.m) != "addon_offer")
	check(not owed.is_empty() and (owed[-1].m == "match_challenge" or owed[-1].m == "match_wish"), "new link repeats what is owed")
	check(bool(b.act("match_tap", {"peer": ma.my_id()}).ok), "other side taps")
	var ra: Variant = a.tick(a.clock_ms()).match[mb.my_id()].result
	var rb: Variant = b.tick(b.clock_ms()).match[ma.my_id()].result
	# (gd6 connect) each phone also keeps the friend's design Moon (their_moon) and the seven relation rows, so the two
	# results differ in their_moon; the two numbers are what both must agree on.
	check(ra is Dictionary and rb is Dictionary and _numbers(ra) == _numbers(rb) and ra.has("sun_figure_distance") and ra.has("sun_line_distance"), "both keep equal two-number result")
	check(completions.size() == 1, "the completed match emits one result event")
	var detail: String = "sun=%d lines=%d" % [int(ra.sun_figure_distance), int(ra.sun_line_distance)]
	check(detail == "sun=3 lines=0", "the two real rings compute the phone proof's exact numbers")
	check(proof_a.has(Proof.line("match_result", mb.my_id(), detail)) and proof_b.has(Proof.line("match_result", ma.my_id(), detail)), "both actual result proof lines contain identical numbers")
	var ca: Dictionary = _card(model_a, a, mb.my_id())
	var cb: Dictionary = _card(model_b, b, ma.my_id())
	check(ca.acts.map(func(c): return c.act) == ["chat", "match", "together", "leave"] and cb.acts == ca.acts, "(owner build 139) both cards hold only chat, match, together and leave (Hexy's chips)")
	check(ca.match.result == ra and cb.match.result == rb and _numbers(ca.match.result) == _numbers(cb.match.result), "both cards carry identical result numbers")
	var words_a: Array = _result_words(model_a)
	var words_b: Array = _result_words(model_b)
	check(words_a.size() == 1 and words_b.size() == 1 and words_a[0].text == words_b[0].text, "each phone says exactly one matching chat result")
	var face = Face.new()
	face.size = Vector2(232, 232)
	face.show_view(model_a.face_view(5), 1.0)
	# (gd6 connect) the match icon says the share of the six figure lines the two agree on (face_connect.match_score)
	var share: int = int(roundf(100.0 * float(6 - clampi(int(ra.sun_figure_distance), 0, 6)) / 6.0))
	# (gd6 fix, owner 2026-11-17) nothing is drawn over the radar: the share is the card's reading
	check(face.match_score(ca.match) != null and int(face.match_score(ca.match)) == share, "the card's match reads the computed number as a share (match %d%%)" % share)
	face.free()
	check(bool(a.act("match_tap", {"peer": mb.my_id()}).ok) and bool(b.act("match_tap", {"peer": ma.my_id()}).ok),
		"a new pair of taps can match again")
	check(completions.size() == 2 and completions[0] == completions[1],
		"an equal result still emits a fresh completion event")
	ma.queued = true
	mb.queued = true
	check(bool(a.act("match_tap", {"peer": mb.my_id()}).ok) and bool(b.act("match_tap", {"peer": ma.my_id()}).ok), "both can tap before either wish arrives")
	for i in range(40):
		ma.deliver()
		mb.deliver()
	check(completions.size() == 3 and _numbers(a.match_wish.result_of(mb.my_id())) == _numbers(b.match_wish.result_of(ma.my_id())), "queued mesh also completes with identical results")
	ma.queued = false
	mb.queued = false
	check(not JSON.stringify(a.match_wish.state()).contains("personality"), "stored match holds no other figure")
	var prior: Dictionary = a.match_wish.state()
	var marks: Dictionary = a.actions.match_view(a.clock_ms())[mb.my_id()]
	var outsider = MatchWish.new(Keys.key(2), Callable(), func() -> Variant: return a.tick_time.birth_figure())
	var signed_outsider: Dictionary = outsider.tap(ma.my_id(), a.clock_ms())
	ma.wallet_heard.emit(outsider.my_id(), (signed_outsider.send as Array)[0].msg)
	check(a.match_wish.state() == prior and a.actions.match_view(a.clock_ms())[mb.my_id()] == marks, "signed message from unlinked phone changes no mark or result")
	var lapsed_at: int = a.clock_ms() + MatchWish.LAPSE_MS
	ma.pumped.emit(lapsed_at)
	var lapsed: Dictionary = a.actions.match_view(lapsed_at)[mb.my_id()]
	check(not lapsed.mine and not lapsed.theirs and lapsed.result == ra, "60 second lapse clears marks and keeps result")
	Ledger.key_path = dir.path_join("a.pem")
	a.close()
	var restarted = Ring.new(dir.path_join("a.receipts.json"))
	check(restarted.match_wish.result_of(mb.my_id()) == ra, "restart restores the two numbers")
	restarted.close()
	b.close()
	Ledger.key_path = old_key
	Scratch.remove(dir)
	quit(1 if failures else 0)


## The two numbers of a kept result (the rest differs per phone: the friend's Moon).
func _numbers(r: Variant) -> Dictionary:
	if not (r is Dictionary):
		return {}
	return {"sun_figure_distance": (r as Dictionary).get("sun_figure_distance"), "sun_line_distance": (r as Dictionary).get("sun_line_distance")}
