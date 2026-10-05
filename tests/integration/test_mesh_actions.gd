extends SceneTree
## OWN TEST (s7 actions, slice 6): the mesh behind mesh_start, link_request,
## share_send, share_keep, share_refuse -- two rings in one process on the
## loopback LAN mesh (a private session token keeps them apart from any other
## Hexy on the network).
##   - before mesh_start: no socket, peers null, people absent, link/share refused;
##   - mesh_start opens the LAN mesh (the only way it opens); people reads 1
##     while a Hexy is heard; peers carry ring, hexagram (the peer's beaconed
##     X) and d; bearing is null (no ecoloc);
##   - AUTO-LINK (AC-S06): heard for mesh.link_after_s -> linked by itself; the
##     link is the connection act: one receipt keyed by the peer's persistent
##     install id and the day, NOT attested (no signature scheme is ported) and
##     so feeding nothing; a restart the same day mints nothing again; rotating
##     claimed ids cannot mint past mesh.link_receipts_per_day;
##     link_request only reports the state;
##   - share_send: refused for an unknown record or an unlinked peer; to a
##     linked peer it is pending and STAYS pending while the peer's mesh says
##     nothing (re-sent with the same id), delivered only on the peer's
##     acknowledgement, kept/refused only on the peer's person's answer (AC-S08);
##   - share_keep imports the skill into the recipient's brain and journal;
##     share_refuse applies nothing; an answered item cannot be answered again;
##     an exchange mints no receipt.

const Scratch = preload("res://tests/support/scratch.gd")
const Character = preload("res://scripts/logic/brain/character.gd")
const Ring = preload("res://scripts/integration/ring.gd")
const ActionsScript = preload("res://scripts/integration/actions.gd")
const FlyConnectomeScript = preload("res://scripts/logic/brain/fly_connectome.gd")
const IdentityScript = preload("res://scripts/logic/mesh/identity.gd")
const ConfigScript = preload("res://scripts/integration/config.gd")
const NET_SCRIPTS: PackedStringArray = ["res://scripts/logic/mesh/lan_mesh.gd"]

var _dir: String = ""
var failed: bool = false
var _t: int = 90_000_000
var _sweep: bool = false
var _files: Array = []


func _initialize() -> void:
	_dir = Scratch.make("mesh_actions")
	Consents.set_path(_dir.path_join("consents.json"))
	ActionsScript.places_path = _dir.path_join("places.json")
	FlyConnectomeScript.override_pack_dir = "res://tests/golden/ffbrain-toy-pack"
	ConfigScript.save_path = _f("user://test_ma.cfg")
	for tag in ["a", "b"]:
		_f("user://test_ma_identity_%s.cfg" % tag)
		_f("user://test_ma_skills_%s.json" % tag)
		_f("user://test_ma_receipts_%s.json" % tag)
	_clean()
	ActionsScript.practice_path = _f("user://test_ma_practice.json")
	var token: String = "test-ma-%d" % Time.get_ticks_usec()
	var a = _ring("a", token)
	var b = _ring("b", token)
	a.config.autosave = false
	a.config.set_value("mesh.link_after_s", 3)

	var out: Dictionary = a.tick(_t)
	check(out.peers == null and out.mesh.state == "off" and out.events == [], "before mesh_start: peers null, mesh off")
	check(out.human_why[4] == ActionsScript.PEOPLE_ABSENT, "people absent until the mesh is started")
	check(not a.act("link_request", {"peer": "x"}).ok and not a.act("share_send", {"record": "x", "peer": "y"}).ok,
		"link and share refused before the mesh is started")
	var nodes: PackedStringArray = PackedStringArray()
	_find_net(root, nodes)
	check(nodes.is_empty() and a.mesh.lan == null, "no socket, no mesh node")

	# A skill on a to share later.
	_teach(a)

	var ma: Dictionary = _start(a, "a")
	var mb: Dictionary = _start(b, "b")
	check(ma.ok and mb.ok, "mesh_start opens the LAN mesh on both (%s / %s)" % [ma.reason, mb.reason])
	if not (ma.ok and mb.ok):
		a.close()
		b.close()
		quit(1)
		return
	var a_to_b: Dictionary = {}
	for i in range(3):
		_both(a, b)
	out = a.tick(_t)
	var bp: Array = b.tick(_t).peers
	check(out.peers is Array and out.peers.size() == 1 and bp.size() == 1, "each hears the other (%s)" % str(out.peers))
	var pa: Dictionary = out.peers[0]
	check(pa.ring == "touch" and pa.bearing == null, "same machine: ring touch; bearing null (no ecoloc)")
	var ax: Variant = a.tick(_t).X
	var bx: Variant = b.tick(_t).X
	check(bp[0].hexagram == ax and bp[0].d == _pop(int(ax) ^ int(bx)), "a's beaconed X reaches b, d = Hamming (%s)" % str(bp[0]))
	check(out.human_lines[4] == 1 and out.human_signals[4].source == "lan_mesh", "people reads 1: a Hexy is heard")
	check(pa.linked == false and not a.act("link_request", {"peer": pa.id}).ok, "not linked before link_after_s")
	var r: Dictionary = a.act("share_send", {"record": "sweep", "peer": pa.id})
	check(not r.ok and r.reason.contains("not linked"), "share to an unlinked peer: refused (%s)" % r.reason)

	var links: int = 0
	for i in range(3):
		var sa: Array = _both(a, b)
		links += sa.size()
	out = a.tick(_t)
	check(out.peers[0].linked == true and a.act("link_request", {"peer": pa.id}).ok, "linked by itself after 3 s near")
	check(links == 1, "one link -> one connection act on a (%d)" % links)
	var row: Dictionary = a.receipts.records[a.receipts.records.size() - 1]
	check(row.act.begins_with("another Hexy near") and row.line == 6 and row.need == "connection" and row.attested == false
		and row.addon == "people" and not row.has("restore") and row.completion_id.begins_with("link:" + b.mesh.my_id()),
		"the receipt: connection, keyed by b's install id, NOT attested, no restoration (%s)" % row.completion_id)
	check(out.fed[5] == false, "need connection not fed: the link is claimed, not signed")
	var n_receipts: int = a.receipts.records.size()

	check(not a.act("share_send", {"record": "nope", "peer": pa.id}).ok, "share an unknown record: refused")
	r = a.act("share_send", {"record": "sweep", "peer": pa.id})
	check(r.ok and r.event.state == "pending", "share to a linked peer: pending (%s)" % r.reason)
	var tid: String = r.event.id
	for i in range(8):
		_t += 1000
		a.tick(_t)
	check(_event(a, tid).state == "pending" and int(_event(a, tid).attempts) >= 2,
		"8 s with no word from b: still pending, re-sent with the same id (%s)" % str(_event(a, tid)))
	_both(a, b)
	_both(a, b)
	check(_event(a, tid).state == "delivered", "b's mesh acknowledged: delivered")
	var inc: Dictionary = _event(b, tid)
	check(inc.dir == "in" and inc.state == "offered" and inc.item == "sweep", "b holds the offer: offered")
	check(b.tick(_t).events.size() == 1, "re-sends were taken in once")
	check(not b.act("share_keep", {"event": "nope"}).ok, "keep an unknown event: refused")
	r = b.act("share_keep", {"event": tid})
	check(r.ok and r.skill.name == "sweep" and r.skill.available == true, "b keeps it: a skill in b's brain (%s)" % r.reason)
	check(b.tick(_t).skills.size() == 1, "and in b's journal")
	check(not b.act("share_refuse", {"event": tid}).ok, "an answered item cannot be answered again")
	_both(a, b)
	_both(a, b)
	check(_event(a, tid).state == "kept", "a sees: kept")

	r = a.act("share_send", {"record": "sweep", "peer": pa.id})
	var tid2: String = r.event.id
	_both(a, b)
	_both(a, b)
	r = b.act("share_refuse", {"event": tid2})
	check(r.ok and b.tick(_t).skills.size() == 1, "b refuses the second: nothing applied (%s)" % r.reason)
	_both(a, b)
	_both(a, b)
	check(_event(a, tid2).state == "refused", "a sees: refused")
	check(a.receipts.records.size() == n_receipts and b.receipts.records.size() == 1,
		"exchanges minted no receipt (b's one is its own link)")

	# Rotating claimed ids cannot mint past the cap (3 a day, 1 already).
	var rot: Array = []
	for i in range(6):
		rot.append({"id": "rotating-%d" % i, "name": "x"})
	var minted: int = 0
	for c in a.actions.commit_links(rot, _t):
		if bool(c.ok):
			minted += 1
	check(minted == 2 and _links(a) == 3, "six rotating ids from one host: 2 more minted, capped at 3 a day (%d)" % _links(a))

	# b restarts the same day: same install id, so relinking mints nothing.
	var b_links: int = _links(b)
	var a_links: int = _links(a)
	var old_lan: Object = b.mesh.lan
	b.close()
	check(not is_instance_valid(old_lan), "b closed: its socket freed")
	b = _ring("b", token)
	check(_start(b, "b").ok, "b starts again")
	for i in range(6):
		_both(a, b)
	check(b.tick(_t).peers.size() == 1 and b.tick(_t).peers[0].linked, "b relinked with a")
	check(_links(b) == b_links and _links(a) == a_links, "a restart the same day mints no new link receipt on either side")

	var lans: Array = [a.mesh.lan, b.mesh.lan]
	b.close()
	a.close()
	check(not is_instance_valid(lans[0]) and not is_instance_valid(lans[1]), "closing the rings frees the mesh sockets")
	FlyConnectomeScript.override_pack_dir = ""
	_clean()
	Consents.set_path("")
	check(Scratch.remove(_dir), "scratch removed")
	quit(1 if failed else 0)


func _start(ring: Object, tag: String) -> Dictionary:
	IdentityScript.config_path = _f("user://test_ma_identity_%s.cfg" % tag)
	var r: Dictionary = ring.act("mesh_start")
	IdentityScript.config_path = IdentityScript.CONFIG_PATH
	return r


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
	_files.append(path)
	return path


func _ring(tag: String, token: String) -> Object:
	ActionsScript.skills_path = _f("user://test_ma_skills_%s.json" % tag)
	var ring = Ring.new(_f("user://test_ma_receipts_%s.json" % tag), Clock.fake(_t))
	FlyConnectomeScript.override_pack_dir = "res://packs/ffbrain-flywire-v2"
	ring.brain.character = Character.new()
	FlyConnectomeScript.override_pack_dir = "res://tests/golden/ffbrain-toy-pack"
	ring.mesh.token = token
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


func _teach(a: Object) -> void:
	_sweep = true
	for i in range(16):
		_t += 63
		a.actions.live.poll(_t)
	a.tick(_t)
	var started: Dictionary = a.act("teach_start", {"need": "body"})
	check(started.ok, "a: teach_start (%s)" % started.reason)
	var end: int = _t + 4000
	while _t < end:
		_t += 63
		a.actions.live.poll(_t)
	a.tick(_t)
	a.act("teach_finish")
	var r: Dictionary = a.act("teach_save", {"name": "sweep"})
	check(r.ok, "a: a skill to share (%s)" % r.reason)
	_sweep = false


## One second on both rings' clock; a's sensed commits returned.
func _both(a: Object, b: Object) -> Array:
	_t += 1000
	var sa: Array = a.tick(_t).sensed
	b.tick(_t)
	return sa


func _event(ring: Object, tid: String) -> Dictionary:
	for e in ring.mesh.events():
		if String(e.id) == tid:
			return e
	return {}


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
