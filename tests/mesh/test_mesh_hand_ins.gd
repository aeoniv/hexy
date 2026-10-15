extends SceneTree
const MeshFabric = preload("res://scripts/logic/mesh/mesh_fabric.gd")
## THE MESH'S HAND-INS (this repo's own test, not a frozen one).
##
## Two directions cross the layer table here, both through the shell
## (scripts/integration/hand_ins.gd):
##   OUT  (B6) the bus schema HexyMsg lives on the floor now
##        (scripts/logic/floor/msg.gd); the shell still hands it to brain and
##        journal, which may load the floor;
##   IN   what the frozen mesh files loaded from techs mesh may not load is
##        handed in to the mesh receivers below, and (B6) the handshaken IxMesh
##        plugin POINTER is handed to MeshPeer.plugin.
## Each receiver is checked twice: with nothing handed in (and what it does
## then), and after HandIns.wire().

const HandIns = preload("res://scripts/integration/hand_ins.gd")
const HexyMsgScript = preload("res://scripts/logic/floor/msg.gd")
const Air = preload("res://tests/mesh/support/air.gd")
const CharacterScript = preload("res://scripts/logic/brain/character.gd")
const HexyStoreScript = preload("res://scripts/logic/journal/store.gd")
const MeshPeerScript = preload("res://scripts/logic/mesh/mesh_peer.gd")
const RoomScript = preload("res://scripts/logic/mesh/room.gd")
const WmnScript = preload("res://scripts/logic/mesh/wmn.gd")
const MatchWishScript = preload("res://scripts/logic/mesh/match_wish.gd")
const BirthMatchScript = preload("res://scripts/logic/q6/match.gd")
const CastScript = preload("res://scripts/logic/q6/cast.gd")
const Q6GraphScript = preload("res://scripts/logic/q6/graph.gd")
const PairRelationScript = preload("res://scripts/logic/q6/relation.gd")
const DuetCueScript = preload("res://scripts/logic/mesh/duet_cue.gd")
const DuetSessionScript = preload("res://scripts/logic/mesh/duet_session.gd")
const DuetExchangeScript = preload("res://scripts/logic/mesh/duet_exchange.gd")
const MeshFabricScript = preload("res://scripts/logic/mesh/mesh_fabric.gd")

var failed: bool = false


func _initialize() -> void:
	_schema_out()
	_mesh_peer_door()
	_q6_in()
	_duet_name_rule()
	_config_peek()
	quit(1 if failed else 0)


## OUT: the schema handed to brain and journal.
func _schema_out() -> void:
	CharacterScript.msg_schema = null
	HexyStoreScript.msg_schema = null
	var bare: RefCounted = CharacterScript.new()
	check(bare.body_msg(1000).is_empty() and bare.phase_msg(1000).is_empty(),
		"no schema: a Character's body_msg/phase_msg answer {}")
	HandIns.wire()
	check(MatchWishScript.rule_script == BirthMatchScript, "HandIns.wire() hands BirthMatch to MatchWish")
	check(CharacterScript.msg_schema == HexyMsgScript, "HandIns.wire() hands HexyMsg (floor) to Character.msg_schema")
	check(HexyStoreScript.msg_schema == HexyMsgScript, "HandIns.wire() hands HexyMsg (floor) to HexyStore.msg_schema")
	var ch: RefCounted = CharacterScript.new()
	var body: Dictionary = ch.body_msg(1000)
	check(HexyMsgScript.validate(body) and String(body.get("kind", "")) == "body",
		"a wired Character's body_msg is a valid HexyMsg Body")
	check(HexyMsgScript.validate(ch.phase_msg(1000)), "and its phase_msg a valid HexyMsg Phase")


## IN (B6): MeshPeer.plugin, the handshaken IxMesh pointer the shell hands in.
func _mesh_peer_door() -> void:
	MeshPeerScript.plugin = null
	var bare: Node = MeshPeerScript.new()
	root.add_child(bare)
	var err: int = bare.start("hexy-handin")
	check(err == ERR_UNAVAILABLE and bare.backend_name() == "none" and bare.state == "absent",
		"no plugin handed in: MeshPeer.start says the mesh is absent; there is no LAN to fall back on")
	HandIns.wire()
	check(MeshPeerScript.plugin == null, "headless, the shell hands in no plugin (no IxMesh singleton)")
	bare.queue_free()

	# Built BEFORE the hand-in: the pointer is read in start(), not at construction.
	var early: Node = MeshPeerScript.new()
	root.add_child(early)
	var air := Air.new()
	var plugin: Air.Link = air.link()
	MeshPeerScript.plugin = plugin
	err = early.start("hexy-handin")
	check(err == OK and early.backend_name() == "nearby" and plugin.endpoint_name == "hexy-handin",
		"a peer built before the hand-in still starts through the handed-in pointer (nearby)")
	check(early.peer_count() == 0, "and counts the links it holds (none yet), never a guess")
	early.stop()
	check(not plugin.running and early.backend_name() == "none", "stop() stops the plugin and lets go of it")
	plugin.version = "ixmesh/1"
	check(early.start("hexy-handin") == ERR_UNAVAILABLE and early.state == "absent" and String(early.why).contains("ixmesh/1"),
		"a pointer answering another version is refused aloud")
	early.queue_free()
	MeshPeerScript.plugin = null


## IN: Cast, Q6 and PairRelation (q6) handed to Room and Wmn.
func _q6_in() -> void:
	RoomScript.cast_script = null
	RoomScript.graph_script = null
	WmnScript.cast_script = null
	WmnScript.relation_script = null
	# Built before anything is handed in: both read the hand-ins at call time.
	var room: RefCounted = RoomScript.new()
	room.set_self(0b000111, 0, 1000, "a")
	room.set_peer("b", 0b000111, 0, 1000)
	room.set_peer("c", 0b111000, 0, 1000)
	check(room.figure().is_empty(), "no Cast: the room has no figure ({})")
	var sr: Dictionary = room.as_store_room()
	check(int(sr["bits"]) == room.majority() and int(sr["moving"]) == 0 and int(sr["peers"]) == 2,
		"and as_store_room still carries the majority and the count, moving 0")
	check(room.drifting().is_empty(), "and nobody is listed as drifting (no centre)")
	check(WmnScript.relation(5, 6, "a", "b").is_empty(), "no PairRelation: Wmn.relation answers {}")
	check(WmnScript._throws_of({}, 5, 1).is_empty() and (WmnScript._figure_from("x", 5, {"moving": 1})["throws"] as Array).is_empty(),
		"no Cast: a figure without six throws carries throws []")

	HandIns.wire()
	check(RoomScript.cast_script == CastScript and RoomScript.graph_script == Q6GraphScript
		and WmnScript.cast_script == CastScript and WmnScript.relation_script == PairRelationScript,
		"HandIns.wire() hands Cast + Q6 to Room and Cast + PairRelation to Wmn")
	check(room.figure() == CastScript.room_cast(room.all_bits(), room.all_ids()),
		"a room built before the wiring now casts its figure with Cast.room_cast")
	var centre: int = int(room.figure()["bits"])
	var expect: Array[String] = ([] as Array[String])
	for k: String in room.names():
		if Q6GraphScript.distance(int(room.peers[k]["bits"]), centre) > RoomScript.DRIFT_HOPS:
			expect.append(k)
	check(room.drifting() == expect, "and drifting() is measured in Q6 hops from it")
	check(WmnScript.relation(5, 6, "a", "b") == PairRelationScript.relate("a", 5, "b", 6),
		"Wmn.relation is PairRelation.relate")
	var throws: Array = []
	for v: int in CastScript.throws_of(5, 1):
		throws.append(v)
	check(WmnScript._throws_of({}, 5, 1) == throws, "and derived throws are Cast.throws_of")


## IN: DuetCue.name_rule, the skill-name rule (TeachingSupport, wired since s2 learning).
class FakeLesson extends RefCounted:
	var skill_id: String = "skill-1"
	func consent_granted() -> bool:
		return true
	func confirmed_skill_name() -> String:
		return "wave hello"
	func exemplar_count() -> int:
		return 2
	func revision() -> int:
		return 3
	func last_scored_ms() -> int:
		return 5000


class LettersRule extends RefCounted:
	static func validate_skill_name(raw: Variant) -> String:
		return "" if raw is String and not String(raw).is_empty() else "bad"


func _duet_name_rule() -> void:
	DuetCueScript.name_rule = null
	var lesson := FakeLesson.new()
	var score: Dictionary = {"ok": true, "verdict": "recognized", "revision": 3, "s": 0.9}
	check(DuetCueScript.from_lesson(lesson, score, 1000).is_empty(),
		"no name rule: no learned cue is minted")
	var cue: Dictionary = {"v": DuetCueScript.VERSION, "skill_id": "skill-1", "name": "wave hello",
		"revision": 3, "consent": true,
		"recognition": {"verdict": "recognized", "s": 0.9, "t_ns": 1000, "scored_ms": 5000}}
	check(not DuetCueScript.validate(cue), "and none is accepted")
	DuetCueScript.name_rule = LettersRule
	var minted: Dictionary = DuetCueScript.from_lesson(lesson, score, 1000)
	check(minted == cue and DuetCueScript.validate(cue),
		"a handed-in rule mints and accepts the same cue the frozen file did")
	DuetCueScript.name_rule = null
	# DuetExchange (ported, its frozen test waits on SkillLesson): it attaches
	# to one session, and with no fabric it issues nothing.
	var session: Node = DuetSessionScript.new()
	var exchange: RefCounted = DuetExchangeScript.new()
	exchange.attach(session)
	check(session.register_exchange(exchange) and not session.register_exchange(DuetExchangeScript.new()),
		"DuetExchange attaches to one DuetSession, and a second exchange is refused")
	check(exchange.issue_call("sid", cue) == "", "with no fabric an exchange issues no call")
	session.free()


## IN: Wmn.config_peek (HexyConfig.peek, wired since s2 learning). Observed at the fabric:
## a spy fabric records what the bio beat hands broadcast_bio_state. No socket.
class SpyFabric extends MeshFabric:
	var got: Array = []
	func broadcast_bio_state(heading_rad: float, oa: float, habit_bias: Array = [],
			q6: PackedFloat32Array = PackedFloat32Array(), q6_topk: int = 0,
			phase: float = -1.0, stage: int = -1) -> Dictionary:
		got = [q6.size(), q6_topk]
		return {}


class FlyStub extends RefCounted:
	func get_fly_state() -> Dictionary:
		return {"heading_rad": 0.5, "octopamine": 0.5}


class StoreStub extends Node:
	var ch := FlyStub.new()
	func get_character() -> Object:
		return ch
	func q6_mass() -> PackedFloat32Array:
		var m := PackedFloat32Array()
		m.resize(64)
		m.fill(1.0 / 64.0)
		return m


class CfgStub extends RefCounted:
	var on_wire: bool = true
	var topk: int = 0
	func get_value(key: String) -> Variant:
		return on_wire if key == "mesh.q6_on_wire" else topk


func _bio(wmn: Node, spy: SpyFabric) -> Array:
	wmn.set("_bio_next_ms", 0)
	wmn.call("_bio_beat", 1000)
	return spy.got


func _config_peek() -> void:
	WmnScript.config_peek = Callable()
	var wmn: Node = WmnScript.new()
	var spy := SpyFabric.new()
	var store := StoreStub.new()
	wmn.fabric = spy
	wmn.set("_store", store)
	check(_bio(wmn, spy) == [64, 8], "no config handed in: the cube rides the pulse at topk 8, the config default")
	var cfg := CfgStub.new()
	WmnScript.config_peek = func() -> Object: return cfg
	check(_bio(wmn, spy) == [64, 0], "a handed-in config's topk 0 sends all 64")
	cfg.on_wire = false
	cfg.topk = 8
	check(_bio(wmn, spy)[0] == 0, "and its q6_on_wire false keeps the cube off the wire")
	WmnScript.config_peek = Callable()
	wmn.free()
	spy.free()
	store.free()


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true
