extends SceneTree
## Learn saves once; Share sends its skill-name advert across the pair; Connect
## reads the name from the other phone's person card.
const SkillExchange = preload("res://scripts/logic/mesh/skill_exchange.gd")
const SkillStore = preload("res://scripts/logic/journal/skill_store.gd")
const ScreenModel = preload("res://scripts/integration/screen_model.gd")
const ScreenScript = preload("res://ui/screen.gd")
const Fakes = preload("res://tests/integration/support/screen_fakes.gd")
const Keys = preload("res://tests/mesh/support/keys.gd")

class Air:
	var queue: Array = []
	var peers: Array = []
	func flush() -> void:
		while not queue.is_empty():
			var item: Dictionary = queue.pop_front()
			(item.to as Phone).skills = (item.names as Array).duplicate()

class Phone:
	extends RefCounted
	signal wallet_heard(id: String, msg: Dictionary)
	signal linked(id: String)
	var id: String
	var other: Phone
	var air: Air
	var skills: Array = []
	var now_ms: int = 100000
	func _init(p_id: String, p_air: Air) -> void:
		id = p_id
		air = p_air
	func my_id() -> String:
		return id
	func is_linked(peer: String) -> bool:
		return other != null and peer == other.id
	func set_skills(names: Array) -> void:
		if other != null:
			air.queue.append({"to": other, "names": names.duplicate()})
	func peers() -> Array:
		return [] if other == null else [{"id": other.id, "linked": true, "direct": true, "skills": other.skills.duplicate()}]
	func send_wallet(peer: String, msg: Dictionary) -> bool:
		if not is_linked(peer):
			return false
		other.wallet_heard.emit(id, msg.duplicate(true))
		return true

class Wallet:
	extends RefCounted
	signal effect_changed(id: String, moves: bool)
	func balance(_id: String) -> int:
		return 1
	func status(_id: String) -> Dictionary:
		return {"moves": false}

var failed: bool = false

func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true

func _initialize() -> void:
	var air := Air.new()
	var a := Phone.new("a1b2c3d4aabb", air)
	var b := Phone.new("b1c2d3e4bbcc", air)
	a.other = b
	b.other = a
	var store_a := SkillStore.new("user://test_learn_pair_a.json")
	var store_b := SkillStore.new("user://test_learn_pair_b.json")
	var wallet_a := Wallet.new()
	var wallet_b := Wallet.new()
	var share_a := SkillExchange.new(a, wallet_a, store_a, Callable(self, "_restore"))
	var share_b := SkillExchange.new(b, wallet_b, store_b, Callable(self, "_restore"))
	check(bool(store_a.add({"id": "saved-skill", "name": "quiet sway", "senses": ["body"],
		"channels": 6, "steps": 1, "samples": 2, "step_seconds": [1],
		"columns": [{"skill_id": "saved-skill#0", "weights": "x"}]}).ok), "Learn's saved skill is in the journal")
	share_a.advert_saved("quiet sway")
	air.flush()
	share_b.observe_peer(a.id, b.skills)
	check(b.skills == ["quiet sway"], "Share advert arrives on the linked phone")
	var model := ScreenModel.new()
	model.go(5, 100000)
	var tick: Dictionary = Fakes.nothing()
	tick["peers"] = [{"id": a.id, "name": "A22", "band": "here", "wedge": 2,
		"hops": 1, "direct": true, "linked": true, "via": "", "skills": b.skills.duplicate()}]
	model.update(tick, 100000)
	model.face_tap({"do": "peer", "id": a.id, "name": "A22"}, 100001)
	var card: Dictionary = model.card_view()
	check(bool(card.get("visible", false)) and String(card.get("text", "")).contains("quiet sway"),
		"Connect's person card shows the skill name")
	var screen: Control = ScreenScript.new()
	root.add_child(screen)
	screen.set_anchors_preset(Control.PRESET_TOP_LEFT)
	screen.size = Vector2(412, 840)
	screen.call("bind", model)
	screen.call("refresh", 100002)
	check(String(model.card_view().get("text", "")).contains("quiet sway"),
		"the Connect card is present while the real screen redraws it")
	screen.free()
	quit(1 if failed else 0)

func _restore(_record: Dictionary) -> Dictionary:
	return {"ok": true}
