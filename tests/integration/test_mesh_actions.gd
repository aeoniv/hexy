extends SceneTree
## OWN TEST (s7 actions, slice 6; b6w the mesh wired): the mesh behind the
## ring, link_request and the paid skill exchange -- rings in one
## process over the stand-in for the Nearby plugin (tests/mesh/support/air.gd,
## a test key each from tests/mesh/support/keys.gd).
##   - NO TAP (D37): before the first tick nothing runs (no Wmn, peers null);
##     the first tick starts the mesh by itself (its permissions are on
##     record), and two rings link with no act at all; my own node is always
##     on the ring, and a link is drawn only between two Hexys linked now;
##   - people reads 1 while a Hexy is linked; peers carry ring (here), hexagram
##     (the peer's X on the wire) and d; bearing is null (no ecoloc);
##   - AUTO-LINK (AC-S06): linked directly for mesh.link_after_s -> linked by
##     itself; the link is the connection act: one receipt keyed by the peer's
##     key id and the day, naming mine, NOT attested and so feeding nothing; a
##     restart the same day mints nothing again; rotating claimed ids cannot
##     mint past mesh.link_receipts_per_day; link_request only reports;
##   - WITHOUT THE PERMISSION (Android, Nearby devices not granted, no Allow
##     all on record): the mesh does not start, reads absent with the reason
##     and the one handle (Allow all), and links nobody; Allow all starts it,
##     the link waits for the grant, a refusal reads absent (denied), and the
##     grant links it by itself, no second tap;
##   - skill_request selects a linked teacher; confirmation starts the paid
##     exchange, refusal before confirmation moves nothing, and retry keeps
##     the same transaction until the teacher answers;
##   - a checked record costs one coin, restores into the learner's brain and
##     keeps provenance without need/line tags; the exchange mints no receipt.

const Scratch = preload("res://tests/support/scratch.gd")
const Character = preload("res://scripts/logic/brain/character.gd")
const Ring = preload("res://scripts/integration/ring.gd")
const ActionsScript = preload("res://scripts/integration/actions.gd")
const FlyConnectomeScript = preload("res://scripts/logic/brain/fly_connectome.gd")
const IdentityScript = preload("res://scripts/logic/mesh/identity.gd")
const ConfigScript = preload("res://scripts/integration/config.gd")
const Air = preload("res://tests/mesh/support/air.gd")
const Keys = preload("res://tests/mesh/support/keys.gd")
const NET_SCRIPTS: PackedStringArray = ["res://scripts/logic/mesh/wmn.gd", "res://scripts/logic/mesh/mesh_fabric.gd",
	"res://scripts/logic/mesh/mesh_peer.gd"]
## The Nearby devices group on Android 13 (IxMesh.kt requiredPermissions).
const NEARBY: PackedStringArray = ["android.permission.BLUETOOTH_ADVERTISE", "android.permission.BLUETOOTH_CONNECT",
	"android.permission.BLUETOOTH_SCAN", "android.permission.NEARBY_WIFI_DEVICES"]

var _dir: String = ""
var failed: bool = false
var _t: int = 90_000_000
var _sweep: bool = false
var _files: Array = []
var air = null
var _key_dir: String = ""


func _initialize() -> void:
	_dir = Scratch.make("mesh_actions")
	_key_dir = Keys.isolate("mesh_actions_keys")
	Consents.use_path(_dir.path_join("consents.json"))
	ActionsScript.places_path = _dir.path_join("places.json")
	FlyConnectomeScript.override_pack_dir = "res://tests/golden/ffbrain-toy-pack"
	ConfigScript.save_path = _f("user://test_ma.cfg")
	for tag in ["a", "b", "c"]:
		_f("user://test_ma_identity_%s.cfg" % tag)
		_f("user://test_ma_skills_%s.json" % tag)
		_f("user://test_ma_receipts_%s.json" % tag)
	_clean()
	ActionsScript.practice_path = _f("user://test_ma_practice.json")
	air = Air.new()
	air.auto = false
	var a = _ring("a", 0)
	var b = _ring("b", 1)
	a.config.autosave = false
	a.config.set_value("mesh.link_after_s", 3)

	check(a.mesh.wmn == null and not a.mesh.started and a.mesh.peers() == null, "before the first tick: no mesh running, peers null")
	var nodes: PackedStringArray = PackedStringArray()
	_find_net(root, nodes)
	check(nodes.is_empty(), "no mesh node in the tree")

	# A skill on a to share later. Its ticks start a's mesh: no tap.
	_ident("a")
	_learn(a)
	var out: Dictionary = a.tick(_t)
	check(a.mesh.started and out.mesh.state == "on" and out.mesh.why == null,
		"the first tick started the mesh, no tap (%s)" % str(out.mesh))
	check(out.nodes.size() == 1 and out.nodes[0].me == true and out.nodes[0].id == a.mesh.my_id() and out.links == [],
		"alone: my own node on the ring, no link drawn (%s)" % str(out.nodes))
	check(out.peers == [] and out.human_lines[4] == 0 and out.human_signals[4].source == "mesh", "nobody near: people reads 0 from the mesh")

	_ident("b")
	b.tick(_t)
	check(b.mesh.started, "b's first tick started its mesh too")
	for i in range(3):
		_both(a, b)
	out = a.tick(_t)
	var bout: Dictionary = b.tick(_t)
	var bp: Array = bout.peers
	check(out.peers is Array and out.peers.size() == 1 and bp.size() == 1, "NO TAP: the two rings linked by themselves (%s)" % str(out.peers))
	var ids: Array = [a.mesh.my_id(), b.mesh.my_id()]
	ids.sort()
	check(out.nodes.size() == 2 and out.links == [ids] and bout.links == [ids],
		"the ring: two nodes, the one link both ends claim (%s)" % str(out.links))
	var pa: Dictionary = out.peers[0]
	check(pa.id == b.mesh.my_id() and pa.ring == "here" and pa.bearing == null, "same air: ring here; bearing null (no ecoloc)")
	var ax: Variant = a.tick(_t).X
	var bx: Variant = b.tick(_t).X
	_flush()
	bp = b.tick(_t).peers
	check(bp[0].hexagram == ax and bp[0].d == _pop(int(ax) ^ int(bx)), "a's X reaches b, d = Hamming (%s)" % str(bp[0]))
	check(out.human_lines[4] == 1 and out.human_signals[4].source == "mesh", "people reads 1: a Hexy is linked")
	check(pa.linked == false and not a.act("link_request", {"peer": pa.id}).ok, "not linked before link_after_s")
	var r: Dictionary = a.act("skill_request", {"name": "sweep", "peer": pa.id})
	check(not r.ok and r.reason.contains("linked Hexy"), "request from an unlinked peer: refused (%s)" % r.reason)

	var links: int = 0
	for i in range(4):
		var sa: Array = _both(a, b)
		links += sa.size()
	out = a.tick(_t)
	check(out.peers[0].linked == true and a.act("link_request", {"peer": pa.id}).ok, "linked by itself after 3 s near")
	check(links == 1, "one link -> one connection act on a (%d)" % links)
	var row: Dictionary = a.receipts.records[a.receipts.records.size() - 1]
	check(row.act.begins_with("another Hexy near") and row.line == 6 and row.need == "connection" and row.attested == false
		and row.addon == "people" and row.source == "mesh" and not row.has("restore")
		and row.completion_id.begins_with("link:" + b.mesh.my_id()) and row.own_id == a.mesh.my_id(),
		"the receipt: connection, keyed by b's key id, naming a's, NOT attested, no restoration (%s)" % row.completion_id)
	check(out.fed[5] == false, "need connection not fed: a link is not an attested act")
	var n_receipts: int = a.receipts.records.size()

	var teacher: String = a.mesh.my_id()
	check(not b.act("skill_confirm").ok and not b.act("skill_retry").ok, "no selected skill: neither confirm nor retry")
	r = b.act("skill_request", {"name": "sweep", "peer": teacher})
	check(r.ok and b.tick(_t).exchange.step == "confirm", "a linked teacher's skill awaits one-coin confirmation")
	check(b.act("skill_refuse").ok and b.tick(_t).exchange.reason == "refused"
		and b.tick(_t).skills.is_empty(), "refusing confirmation keeps no skill and spends nothing")
	b.act("skill_request", {"name": "sweep", "peer": teacher})
	r = b.act("skill_confirm")
	check(not r.ok and r.reason == "no coin" and b.tick(_t).skills.is_empty(), "no coin: no record imported")
	check(b.actions.commit({"kind": "sensed", "line": 3, "act": "walk", "source": "motion", "addon": "body",
		"frame": b.last_tick.frame, "completion_id": "learner-walk"}, _t).get("fed", false), "a sensed feed funds the learner")
	var b_receipts: int = b.receipts.records.size()
	var teacher_coins: int = a.actions.wallet.balance(teacher)
	b.act("skill_request", {"name": "nope", "peer": teacher})
	check(b.act("skill_confirm").ok, "unknown name is checked by the teacher")
	_both(a, b)
	check(b.tick(_t).exchange.done and b.tick(_t).exchange.step == "failed"
		and b.actions.wallet.balance(b.mesh.my_id()) == 1, "unknown skill refused without payment")
	b.act("skill_request", {"name": "sweep", "peer": teacher})
	r = b.act("skill_confirm")
	check(r.ok and b.tick(_t).exchange.step == "receive", "confirmation requests the record")
	var tx: String = r.tx
	for i in range(8):
		_t += 1000
		Clock.the().advance_ms(1000)
		b.tick(_t)
	check(b.act("skill_retry").ok and b.tick(_t).exchange.tx == tx and not b.tick(_t).exchange.done
		and b.actions.wallet.balance(b.mesh.my_id()) == 1, "no teacher response: retry keeps the transaction and spends nothing")
	_both(a, b)
	_both(a, b)
	check(b.tick(_t).exchange.done and b.tick(_t).exchange.step == "done", "the checked paid exchange completes")
	var received: Dictionary = b.actions.skill_store.by_name("sweep")
	check(not received.is_empty() and received.get("from_id") == teacher
		and not received.has("need") and not received.has("line"), "the stored skill keeps its teacher, not need/line tags")
	check(not received.is_empty() and b.actions.practice.skills.holds(String(received.id), int(received.steps), int(received.channels)).ok
		and b.tick(_t).skills.size() == 1 and b.tick(_t).skills[0].available, "one paid skill in the learner's brain and journal")
	check(b.actions.wallet.balance(b.mesh.my_id()) == 0 and a.actions.wallet.balance(teacher) == teacher_coins + 1,
		"one coin moves to the teacher despite repeated requests")
	check(not b.act("skill_refuse").ok and not b.act("skill_confirm").ok, "a completed exchange cannot be refused or confirmed again")
	check(a.receipts.records.size() == n_receipts and b.receipts.records.size() == b_receipts,
		"exchange minted no sensed receipt beyond the link and funding feed")

	# Rotating claimed ids cannot mint past the cap (3 a day, 1 already).
	var rot: Array = []
	for i in range(6):
		rot.append({"id": "rotating-%d" % i, "name": "x"})
	var minted: int = 0
	for c in a.actions.commit_links(rot, _t):
		if bool(c.ok):
			minted += 1
	check(minted == 2 and _links(a) == 3, "six rotating ids from one host: 2 more minted, capped at 3 a day (%d)" % _links(a))

	_without_permission(a, b)

	# b restarts the same day: same key, same id, so relinking mints nothing.
	var b_links: int = _links(b)
	var a_links: int = _links(a)
	var old_link: Object = b.mesh.link
	b.close()
	check(not bool(old_link.running), "b closed: its link stopped")
	b = _ring("b", 1)
	_ident("b")
	b.tick(_t)
	check(b.mesh.started, "b starts again by itself")
	for i in range(6):
		_both(a, b)
	check(b.tick(_t).peers.size() == 1 and b.tick(_t).peers[0].linked, "b relinked with a")
	check(_links(b) == b_links and _links(a) == a_links, "a restart the same day mints no new link receipt on either side")

	var held: Array = [a.mesh.link, b.mesh.link]
	b.close()
	a.close()
	check(not bool(held[0].running) and not bool(held[1].running), "closing the rings stops their links")
	FlyConnectomeScript.override_pack_dir = ""
	_clean()
	Consents.use_path("")
	IdentityScript.config_path = IdentityScript.CONFIG_PATH
	Keys.release(_key_dir)
	check(Scratch.remove(_dir), "scratch removed")
	quit(1 if failed else 0)


## A third phone, Android 13, with Nearby devices not granted and no Allow
## all on record: absent with the reason, the one handle, nobody linked;
## Allow all starts it and it waits; refused it reads denied; the grant links
## it by itself.
func _without_permission(a: Object, b: Object) -> void:
	print("--- a ring without the permission ---")
	Consents.clear()
	# The microphone, coarse place, the camera and notifications granted before (Settings); Nearby devices not.
	var granted: Array = ["android.permission.RECORD_AUDIO", "android.permission.ACCESS_COARSE_LOCATION", "android.permission.CAMERA", "android.permission.POST_NOTIFICATIONS"]
	var requests: Array = []
	var c = _ring("c", 2)
	c.actions.is_android = true
	c.actions.os_granted = func() -> PackedStringArray: return PackedStringArray(granted)
	c.actions.os_request = func() -> bool:
		requests.append(1)
		return false
	var cl: Object = c.mesh.link
	cl.need = NEARBY
	cl.granted = func() -> bool:
		for p in NEARBY:
			if not granted.has(p):
				return false
		return true
	_ident("c")
	var out: Dictionary = {}
	for i in range(3):
		out = c.tick(_t)
		_both(a, b)
	check(not c.mesh.started and not bool(cl.running) and out.peers == null,
		"not on record: the mesh did not start; nobody linked (%s)" % str(out.mesh))
	check(out.mesh.state == "absent" and out.mesh.why == ActionsScript.UNKNOWN and out.mesh.allow == true,
		"it reads absent with the reason, a permission not granted, and the one handle (%s)" % str(out.mesh))
	check(out.human_why[4] == ActionsScript.UNKNOWN and out.permissions.people == "unknown" and out.grants.people == false,
		"people: absent with that reason; its tile unknown, not denied (%s)" % str(out.permissions.people))
	check(out.nodes.size() == 1 and out.nodes[0].me == true and out.links == [], "its ring: its own node, no link")
	check(a.tick(_t).peers.size() == 1 and b.tick(_t).peers.size() == 1, "a and b still see only each other")
	check(out.allow_all.due == true and Array(out.allow_all.not_on_record) == Array(NEARBY),
		"Allow all is due for the Nearby devices group (%s)" % str(out.allow_all.not_on_record))
	var r: Dictionary = c.act("allow_all")
	check(requests.size() == 1 and c.mesh.started and not bool(cl.running) and bool(cl.pending),
		"the tap: one request, and the mesh starts at once, waiting for the grant (%s)" % r.reason)
	check(String(r.reason).contains("Hexys near"), "the tap says it asked for Hexys near (%s)" % r.reason)
	# Refused: the round ends with no grant.
	for i in range(12):
		_t += 1000
		Clock.the().advance_ms(1000)
		out = c.tick(_t)
	check(out.mesh.state == "absent" and out.mesh.why == ActionsScript.DENIED and out.mesh.allow == true and out.peers == null,
		"refused: absent, denied, the handle still there, nobody linked (%s)" % str(out.mesh))
	check(out.permissions.people == "denied" and out.human_why[4] == ActionsScript.DENIED, "people: denied")
	# Granted later: the plugin starts by itself on the answer, no second tap.
	granted.append_array(NEARBY)
	cl.resume()
	for i in range(3):
		c.tick(_t)
		_both(a, b)
	out = c.tick(_t)
	check(bool(cl.running) and out.mesh.state == "on" and out.peers.size() == 2 and out.links.size() == 3,
		"granted: it links with both by itself, no second tap (%s / %s)" % [str(out.mesh), str(out.links)])
	check(requests.size() == 1, "and nothing more was asked")
	c.close()
	Consents.clear()
	for i in range(2):
		_both(a, b)


func _ident(tag: String) -> void:
	IdentityScript.config_path = _f("user://test_ma_identity_%s.cfg" % tag)


func _links(ring: Object) -> int:
	var n: int = 0
	for row in ring.receipts.records:
		if String(row.get("completion_id", "")).begins_with("link:"):
			n += 1
	return n


func _clean() -> void:
	for p in _files:
		for f in [p, p + ".bak", p + ".tmp", p + ".feeds.json", p + ".feeds.json.bak", p + ".feeds.json.tmp", p + ".feeds.jsonl"]:
			if FileAccess.file_exists(f):
				DirAccess.remove_absolute(ProjectSettings.globalize_path(f))


func _f(p: String) -> String:
	var path: String = _dir.path_join(p.trim_prefix("user://"))
	if not _files.has(path):
		_files.append(path)
	return path


## A ring on the stand-in air with test key number `k`, on a desktop (no
## permission system: nothing to ask, so its mesh starts at the first tick).
func _ring(tag: String, k: int) -> Object:
	ActionsScript.skills_path = _f("user://test_ma_skills_%s.json" % tag)
	var ring = Ring.new(_f("user://test_ma_receipts_%s.json" % tag), Clock.fake(_t))
	FlyConnectomeScript.override_pack_dir = "res://packs/ffbrain-flywire-v2"
	ring.brain.character = Character.new()
	FlyConnectomeScript.override_pack_dir = "res://tests/golden/ffbrain-toy-pack"
	ring.mesh.link = air.link()
	ring.mesh.key = Keys.key(k)
	ring.actions.is_android = false
	ring.actions.live.has_motion_sensors = true
	ring.actions.live.motion_provider = _motion
	return ring


func _motion() -> Dictionary:
	var accel: Vector3 = Vector3(0.0, -9.6, 0.0)
	var gyro: Vector3 = Vector3.ZERO
	if _sweep:
		var s: float = float(_t - 80_000_000) / 1000.0
		accel.x += 3.0 * s
		gyro.z += s
	return {"accel": accel, "gyro": gyro}


func _learn(a: Object) -> void:
	_sweep = true
	for i in range(16):
		_t += 63
		a.actions.live.poll(_t)
	a.tick(_t)
	var started: Dictionary = a.act("learn_record_start", {"need": "body"})
	check(started.ok, "a: learn_record_start (%s)" % started.reason)
	var end: int = _t + 4000
	while _t < end:
		_t += 63
		a.actions.live.poll(_t)
	a.tick(_t)
	a.act("learn_record_finish")
	var r: Dictionary = a.act("learn_record_save", {"name": "sweep"})
	check(r.ok, "a: a skill to share (%s)" % r.reason)
	_sweep = false


func _flush() -> void:
	air.flush()


## One second on both rings' clock, then the air delivers; a's sensed commits returned.
func _both(a: Object, b: Object) -> Array:
	_t += 1000
	Clock.the().advance_ms(1000)  # the one clock in use (the last ring built): heartbeats run on it
	var sa: Array = a.tick(_t).sensed
	b.tick(_t)
	_flush()
	return sa


func _pop(v: int) -> int:
	var n: int = 0
	while v != 0:
		n += v & 1
		v >>= 1
	return n


func _find_net(n: Node, found: PackedStringArray) -> void:
	var s: Script = n.get_script() as Script
	if s != null and NET_SCRIPTS.has(s.resource_path):
		found.append(str(n.get_path()))
	for c: Node in n.get_children():
		_find_net(c, found)


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true
