extends SceneTree
## OWN TEST (lane W-b): THE ADD-ONS LOAD WITH THE RING, AND A SOUND SKILL
## HOLDS THE MICROPHONE.
##   ADD-ONS (scripts/integration/addon_host.gd): the ring's start loads every
##   add-on HexyAddons scans onto a bus of their own (a HexyTopic, a Broker),
##   the test fixture hexy_example never on it; the brain is not on that bus;
##   the tick's `addons` has one row per installed add-on with its source,
##   on or off and why -- absent on a desktop (no reader, nothing read, a
##   permission not granted), present once its sensor reads (hexy_baro fed a
##   pressure); the ring's close takes every add-on off the bus.
##   MICROPHONE (actions.gd hold_mic, D34): only a sound skill holds it -- a
##   learn naming sound, from its start (the recording begins once the sound
##   reads) to learn_record_finish; the practice of a skill that carries sound, from
##   teach_practice_start to its last step; a learn without sound, or with no grant,
##   holds nothing; a microphone that gives no level within the wait is given
##   up with why. The skill engine is a stand-in (no brain pack is needed to
##   show who holds the microphone).
## Every file the ring writes is this test's own (Isolate, t_wa_*).

const Ring = preload("res://scripts/integration/ring.gd")
const ActionsScript = preload("res://scripts/integration/actions.gd")
const AddonHostScript = preload("res://scripts/integration/addon_host.gd")
const TickTimeScript = preload("res://scripts/integration/tick_time.gd")
const Isolate = preload("res://tests/integration/support/isolate.gd")
const FlyConnectomeScript = preload("res://scripts/logic/brain/fly_connectome.gd")
const RECEIPTS: String = "user://t_wa_receipts.json"
const HISTORY: String = RECEIPTS + ".lines_history.json"
const BIRTH: String = RECEIPTS + ".birth.json"

var failed: bool = false
var _iso: Array = []
var _level: Variant = 0.5


## The skill engine, standing in: always available, holds any skill, matches nothing.
class StubSkills extends RefCounted:
	func available() -> Dictionary:
		return {"ok": true, "reason": ""}

	func holds(_id: String, _steps: int, _channels: int) -> Dictionary:
		return {"ok": true, "reason": ""}

	func match_step(_id: String, _k: int, _window: PackedFloat32Array, _channels: int) -> Dictionary:
		return {"ok": false, "reason": "stand-in"}


func _initialize() -> void:
	FlyConnectomeScript.override_pack_dir = "res://packs/ffbrain-flywire-v2"
	_iso = Isolate.paths("wa")
	Isolate.clean(_iso)
	_iso = Isolate.paths("wa")
	_iso.append_array([RECEIPTS, HISTORY, BIRTH])
	TickTimeScript.history_path = HISTORY
	TickTimeScript.birth_path = BIRTH
	_addons()
	_microphone()
	_microphone_exit()
	TickTimeScript.history_path = "user://lines_history.json"
	TickTimeScript.birth_path = "user://birth.json"
	FlyConnectomeScript.override_pack_dir = ""
	Isolate.clean(_iso)
	quit(1 if failed else 0)


func _addons() -> void:
	var ring = Ring.new(RECEIPTS, Clock.fake(60_000_000))
	ring.config.autosave = false
	var host = ring.addon_host
	var names: Array = host.loader.names()
	var installed: PackedStringArray = PackedStringArray()
	for p in host.installed:
		installed.append(p.get_base_dir().get_file())
	var scanned: PackedStringArray = PackedStringArray()
	for p in HexyAddons.scan_paths():
		scanned.append(p.get_base_dir().get_file())
	check(scanned.has("hexy_example") and not installed.has("hexy_example"),
		"the scan finds the fixture hexy_example on this desktop and the host leaves it out (%s)" % str(installed))
	for id in ["hexy_baro", "hexy_ecoloc", "hexy_sight", "hexy_wificsi"]:
		check(installed.has(id) and names.has(id), "%s is installed and on the bus at the ring's start" % id)
	check(not names.has("hexy_example") and host.broker.holder("wifi") == "",
		"the fixture never reaches the bus: not attached, its wifi door free (%s)" % str(names))
	check(host.broker.holder("barometer") == "hexy_baro" and host.broker.holder("gps") == "hexy_ecoloc"
		and host.broker.holder("mesh") == "hexy_ecoloc" and host.broker.holder("wifi_csi") == "hexy_wificsi",
		"each add-on holds the doors it declares on the bus's broker")
	var subs: int = 0
	for k in host.topic._subs:
		subs += (host.topic._subs[k] as Array).size()
	check(subs == 3 and (host.topic._subs.get("/sense", []) as Array).size() == 1,
		"the bus carries the add-ons' own three subscriptions and no brain (%d)" % subs)

	# -- absent: a desktop ------------------------------------------------------------
	Consents.clear()
	ring.actions._asked_here.clear()
	var out: Dictionary = ring.tick(60_000_000)
	check(out.permissions.sight == "unknown", "the camera: not granted, no Allow all tap on record (%s)" % str(out.permissions.sight))
	var rows: Array = out.get("addons", [])
	check(rows.size() == installed.size(), "the tick's addons: one row per installed add-on (%d)" % rows.size())
	var by: Dictionary = {}
	for r in rows:
		by[r.id] = r
		check(r.has_all(["id", "source", "doors", "version", "on", "missing", "why"]), "%s: the row's shape" % r.id)
	check(by.hexy_sight.source == "sight" and by.hexy_baro.source == "place" and by.hexy_ecoloc.source == "people"
		and by.hexy_wificsi.source == "people", "each add-on's source, from the door its Sense fans out on")
	check(not by.hexy_sight.on and by.hexy_sight.missing == ["permission", "sensor"]
		and String(by.hexy_sight.why).contains("permission missing: sight unknown") and String(by.hexy_sight.why).contains("it reads no source"),
		"sight: off, the camera not asked yet and no camera reader: it says it reads no source (%s)" % str(by.hexy_sight.why))
	check(not by.hexy_baro.on and by.hexy_baro.missing == ["sensor"] and String(by.hexy_baro.why).contains("no source"),
		"baro: off, its sensor missing: it says it reads no source (%s)" % str(by.hexy_baro.why))
	check(not by.hexy_wificsi.on and String(by.hexy_wificsi.why).contains("nothing read yet"),
		"wificsi: off, nothing read yet (%s)" % str(by.hexy_wificsi.why))
	check(not by.hexy_ecoloc.on and by.hexy_ecoloc.missing == ["sensor"] and String(by.hexy_ecoloc.why).contains("no place reader")
		and String(by.hexy_ecoloc.why).contains("no people reader"),
		"ecoloc: off, no coarse place and no Nearby here (%s)" % str(by.hexy_ecoloc.why))
	for r in rows:
		check(r.on == false and r.why != null, "%s: off on a desktop, with why" % r.id)

	# -- a permission missing --------------------------------------------------------
	var asked: Array = host.entries({"sight": "denied", "place": "unknown", "people": "granted", "sound": "granted"})
	var by2: Dictionary = {}
	for r in asked:
		by2[r.id] = r
	check(by2.hexy_sight.missing.has("permission") and String(by2.hexy_sight.why).contains("permission missing: sight denied"),
		"sight with the camera refused: its permission missing (%s)" % str(by2.hexy_sight.why))
	check(by2.hexy_ecoloc.missing.has("permission") and String(by2.hexy_ecoloc.why).contains("place unknown")
		and not String(by2.hexy_ecoloc.why).contains("people"),
		"ecoloc with place not asked: its permission missing, the people grant held (%s)" % str(by2.hexy_ecoloc.why))
	check(not by2.hexy_baro.missing.has("permission"), "baro needs no permission")

	# -- present: a sensor reads ------------------------------------------------------
	var baro: Object = null
	for a in host.loader.addons():
		if a.addon_name() == "hexy_baro":
			baro = a
	check(baro != null and bool(baro.call("feed", 1013.25, 61_000_000_000_000)), "the barometer is fed one pressure")
	out = ring.tick(61_000_000)
	for r in out.addons:
		if r.id == "hexy_baro":
			check(r.on == true and r.missing == [] and r.why == null, "baro: on once its sensor reads (%s)" % str(r))
		else:
			check(r.on == false, "%s: still off" % r.id)

	# -- the ring closes: every add-on off the bus ------------------------------------
	var topic = host.topic
	ring.close()
	var left: int = 0
	for k in topic._subs:
		left += (topic._subs[k] as Array).size()
	check(left == 0 and host.loader == null and host.broker == null,
		"the ring's close takes every add-on off the bus and frees the loader (%d left)" % left)


func _microphone() -> void:
	var clock: Clock = Clock.fake(70_000_000)
	var ring = Ring.new(RECEIPTS, clock)
	ring.config.autosave = false
	Consents.clear()
	ring.actions._asked_here.clear()
	ring.actions.practice.skills = StubSkills.new()
	ring.actions.live.motion_provider = func() -> Dictionary:
		return {"accel": Vector3(0.1, 9.7, 0.2), "gyro": Vector3(0.01, 0.02, 0.03)}
	ring.actions.live.sound_provider = func() -> Variant: return _level
	var a = ring.actions
	var t: int = 70_000_000
	var out: Dictionary = ring.tick(t)

	# no grant: a sound learn holds nothing
	var r: Dictionary = ring.act("learn_record_start", {"need": "body", "senses": ["sound"]})
	check(not r.ok and not a.mic_held(), "no grant: a sound learn is refused by the practice and holds nothing (%s)" % r.reason)
	check(ring.act("allow_all").ok, "allow_all: on a desktop the tap is the yes")

	# a learn without sound holds nothing
	t += 1000
	clock.advance_ms(1000)
	ring.tick(t)
	r = ring.act("learn_record_start", {"need": "body"})
	check(r.ok and not a.mic_held(), "a learn without sound records the body and holds nothing (%s)" % r.reason)
	check(ring.act("learn_record_discard").ok and not a.mic_held(), "discarded, nothing held")

	# a sound learn: held from its start, recording once the sound reads, released at finish
	r = ring.act("learn_record_start", {"need": "body", "senses": ["sound"]})
	check(r.ok and bool(r.get("opening", false)) and a.mic_held() and not a.live.mic_open(),
		"a sound learn holds the microphone at once; it opens on the next tick (%s)" % r.reason)
	check(not ring.act("learn_record_start", {"need": "body", "senses": ["sound"]}).ok, "a second start while it opens: refused")
	out = ring.tick(t)
	check(out.sound_skill.learn != null and out.sound_skill.learn.state == "opening", "the tick: the sound learn is opening")
	t += 1000
	clock.advance_ms(1000)
	out = ring.tick(t)
	check(a.live.mic_open() and out.learn != null and out.learn.senses == ["sound"] and out.learn.state == "recording",
		"the next tick: the microphone open, the recording begun on the sound (%s)" % str(out.learn))
	check(out.sound_skill.learn.state == "on" and out.human_signals[1] != null, "the sound skill is on; the sound line reads")
	check(ring.act("learn_record_pause").ok and a.mic_held(), "a pause cuts a step and keeps the microphone")
	check(ring.act("learn_record_resume").ok and a.mic_held(), "resume: still held")
	t += 1000
	clock.advance_ms(1000)
	ring.tick(t)
	ring.act("learn_record_finish")
	check(not a.mic_held(), "learn_record_finish: the microphone released")
	t += 1000
	clock.advance_ms(1000)
	out = ring.tick(t)
	check(not a.live.mic_open() and out.human_why[1] == ActionsScript.MIC_CLOSED and out.sound_skill.learn == null,
		"the next tick: closed again (%s)" % str(out.human_why[1]))
	check(ring.act("learn_record_discard").ok, "the draft discarded")

	# a microphone that gives no level: the start is given up, with why
	_level = null
	r = ring.act("learn_record_start", {"need": "body", "senses": ["sound"]})
	check(r.ok and a.mic_held(), "a sound learn while the microphone gives no level: held, waiting")
	for i in range(5):
		t += 1000
		clock.advance_ms(1000)
		out = ring.tick(t)
	check(not a.mic_held() and out.learn == null and out.sound_skill.learn != null and out.sound_skill.learn.state == "refused"
		and String(out.sound_skill.learn.why).contains("no level"),
		"after the wait: given up, released, with why (%s)" % str(out.sound_skill.learn))
	_level = 0.5

	# a sound skill's practice: held from teach_practice_start to its last step
	a.skill_store.records.append({"id": "hum-1", "name": "hum", "need": "body", "line": 1, "senses": ["sound"],
		"channels": 1, "steps": 2, "at_ms": 0})
	r = ring.act("teach_practice_start", {"skill": "hum"})
	check(r.ok and a.mic_held() and out.teach == null, "teach a sound skill: held, waiting for the sound (%s)" % r.reason)
	t += 1000
	clock.advance_ms(1000)
	out = ring.tick(t)
	check(out.teach != null and out.teach.skill == "hum" and out.sound_skill.teach.state == "on" and a.mic_held(),
		"the next tick: practising on the sound (%s)" % str(out.teach))
	check(ring.act("teach_practice_skip").ok and a.mic_held(), "a step skipped: still practising, still held")
	check(ring.act("teach_practice_skip").ok and not a.mic_held(), "the last step: the practice ends, released")
	out = ring.tick(t + 1000)
	check(out.teach == null and out.sound_skill.teach == null, "the tick: nothing practised, nothing held")
	ring.close()


func _microphone_exit() -> void:
	for exit_kind in ["leave", "close"]:
		for kind in ["learn", "teach"]:
			for active in [false, true]:
				var clock: Clock = Clock.fake(80_000_000)
				var ring = Ring.new(RECEIPTS, clock)
				ring.config.autosave = false
				var a = ring.actions
				a.practice.skills = StubSkills.new()
				a.live.sound_provider = func() -> Variant: return 0.5 if active else null
				a.skill_store.records.append({"id": "exit-hum", "name": "exit-hum", "senses": ["sound"],
					"channels": 1, "steps": 2, "at_ms": 0})
				ring.act("allow_all")
				ring.tick(clock.ticks_ms())
				var args: Dictionary = {"need": "body", "senses": ["sound"]} if kind == "learn" else {"skill": "exit-hum"}
				var started: Dictionary = ring.act("learn_record_start" if kind == "learn" else "teach_practice_start", args)
				clock.advance_ms(1000)
				ring.tick(clock.ticks_ms())
				check(started.ok and a.mic_held() and a.sound_skill_view()[kind].state == ("on" if active else "opening"),
					"%s %s active=%s: holds while %s" % [exit_kind, kind, active, a.sound_skill_view()[kind].state])
				if exit_kind == "leave":
					ring.act("map_close")
				else:
					ring.close()
				var teaching: Variant = a.practice.learn_state(clock.ticks_ms())
				check(not a.mic_held() and a.sound_skill_view()[kind] == null
					and (a.live == null or not a.live.mic_open())
					and a.practice.teach_state(clock.ticks_ms()) == null
					and (teaching == null or teaching.state == "finished"),
					"%s %s active=%s: stopped and microphone released" % [exit_kind, kind, active])
				if exit_kind == "leave":
					clock.advance_ms(1000)
					ring.tick(clock.ticks_ms())
					check(not a.mic_held() and not a.live.mic_open(), "leaving cannot restart a pending sound skill")
				ring.close()


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true
