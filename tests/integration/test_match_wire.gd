extends SceneTree
const Ring = preload("res://scripts/integration/ring.gd")
const Scratch = preload("res://tests/support/scratch.gd")
const MatchWish = preload("res://scripts/logic/mesh/match_wish.gd")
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
	var wmn: Variant = null
	func _init(k: CryptoKey) -> void:
		key = k
	func my_id() -> String:
		return Ledger.hexy_id(key)
	func peers() -> Array:
		return [{"id": other.my_id(), "name": "other", "linked": true, "direct": true,
			"wedge": -1, "skills": [], "near_s": 10.0}] if other != null else []
	func has_link() -> bool:
		return true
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
	func send_chat(_to: String, _msg: Dictionary) -> String:
		return ""
	func set_skills(_skills: Array) -> void:
		pass
	func share(_judgement: Dictionary) -> Dictionary:
		return {"available": true, "sent": false}
	func pump(now_ms: int, _x: Variant) -> Array:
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
		other.wallet_heard.emit(my_id(), msg.duplicate(true))
		return true
	# The real mesh's history door (scripts/logic/mesh/mesh.gd send_history):
	# this relay carries the wallet only, so a card goes nowhere.
	func send_history(_to: String, _items: Array) -> bool:
		return false
	func stop() -> void:
		started = false

var failures: int = 0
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
	check(a.match_wish != null and b.match_wish != null, "one match instance per shell")
	check(a.tick(a.clock_ms()).match[mb.my_id()].result == null, "tick has linked peer with no result")
	var no_birth: Dictionary = a.act("match_tap", {"peer": mb.my_id()})
	check(not no_birth.ok and String(no_birth.reason) == MatchWish.REASON_NO_FIGURE and ma.sent.is_empty(), "no birth sends nothing and answers why")
	check(bool(a.tick_time.birth_set({"date": "1990-01-02", "hour": "12:00", "place": "Z"}).ok), "A keeps birth locally")
	check(bool(b.tick_time.birth_set({"date": "1992-03-04", "hour": "08:30", "place": "Z"}).ok), "B keeps birth locally")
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
	check(ra is Dictionary and rb is Dictionary and ra == rb and ra.has("sun_figure_distance") and ra.has("sun_line_distance"), "both keep equal two-number result")
	check(completions.size() == 1, "the completed match emits one result event")
	check(bool(a.act("match_tap", {"peer": mb.my_id()}).ok) and bool(b.act("match_tap", {"peer": ma.my_id()}).ok),
		"a new pair of taps can match again")
	check(completions.size() == 2 and completions[0] == completions[1],
		"an equal result still emits a fresh completion event")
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
