extends SceneTree
## SHELL WIRING: the FIRST Ring built in a process has every hand-in that the
## header of scripts/integration/hand_ins.gd lists under "WIRED HERE" actually
## set, and the techs it built were built after the wiring (its Senses holds
## both election lattices). Nothing in this file calls HandIns.wire(): the
## Ring must do it, before it builds anything.
##
## The header is parsed, so a row added there without a check here fails, and
## a check here for a row the header does not list fails too.

const HAND_INS: String = "res://scripts/integration/hand_ins.gd"
const Ring = preload("res://scripts/integration/ring.gd")

## header receiver -> [receiver script, static name, expected provider script]
const TABLE: Dictionary = {
	"Senses.debounce_script": ["res://scripts/logic/senses/senses.gd", "debounce_script",
		"res://scripts/logic/q6/lattice.gd"],
	"HexyGauge.king_wen": ["res://scripts/logic/senses/gauge.gd", "king_wen",
		"res://scripts/logic/q6/king_wen.gd"],
	"HexyStore.character_script": ["res://scripts/logic/journal/store.gd", "character_script",
		"res://scripts/logic/brain/character.gd"],
	"Consents.store": ["res://scripts/logic/senses/consents.gd", "store",
		"res://scripts/logic/journal/safe_write.gd"],
	"Character.msg_schema": ["res://scripts/logic/brain/character.gd", "msg_schema",
		"res://scripts/logic/floor/msg.gd"],
	"HexyStore.msg_schema": ["res://scripts/logic/journal/store.gd", "msg_schema",
		"res://scripts/logic/floor/msg.gd"],
	"WatcherOutput.msg_schema": ["res://scripts/logic/senses/watcher/output.gd", "msg_schema",
		"res://scripts/logic/floor/msg.gd"],
	"HexyAddon.msg_schema": ["res://scripts/logic/senses/addon.gd", "msg_schema",
		"res://scripts/logic/floor/msg.gd"],
	"Room.cast_script": ["res://scripts/logic/mesh/room.gd", "cast_script",
		"res://scripts/logic/q6/cast.gd"],
	"Room.graph_script": ["res://scripts/logic/mesh/room.gd", "graph_script",
		"res://scripts/logic/q6/graph.gd"],
	"Wmn.cast_script": ["res://scripts/logic/mesh/wmn.gd", "cast_script",
		"res://scripts/logic/q6/cast.gd"],
	"Wmn.relation_script": ["res://scripts/logic/mesh/wmn.gd", "relation_script",
		"res://scripts/logic/q6/relation.gd"],
	"MatchWish.rule_script": ["res://scripts/logic/mesh/match_wish.gd", "rule_script",
		"res://scripts/logic/q6/match.gd"],
	"DeviceProfile.model_store": ["res://scripts/logic/senses/device_profile.gd", "model_store",
		"res://scripts/logic/voice/model_store.gd"],
	"LightAdapter.skill_window": ["res://scripts/logic/senses/learning/adapters/light_adapter.gd", "skill_window",
		"res://scripts/logic/brain/learning/skill_window.gd"],
	"SensorRig.skill_window": ["res://scripts/logic/senses/learning/sensor_rig.gd", "skill_window",
		"res://scripts/logic/brain/learning/skill_window.gd"],
	"SensorRig.oracle_rig": ["res://scripts/logic/senses/learning/sensor_rig.gd", "oracle_rig",
		"res://scripts/logic/q6/oracle_rig.gd"],
	"SensorRig.oracle_feed_script": ["res://scripts/logic/senses/learning/sensor_rig.gd", "oracle_feed_script",
		"res://scripts/logic/q6/oracle_feed.gd"],
	"SensorRig.safe_write": ["res://scripts/logic/senses/learning/sensor_rig.gd", "safe_write",
		"res://scripts/logic/journal/safe_write.gd"],
	"SkillLesson.msg_schema": ["res://scripts/logic/brain/learning/skill_lesson.gd", "msg_schema",
		"res://scripts/logic/floor/msg.gd"],
	"DuetCue.name_rule": ["res://scripts/logic/mesh/duet_cue.gd", "name_rule",
		"res://scripts/logic/brain/learning/teaching_support.gd"],
	"SensorOracle.seam": ["res://scripts/logic/senses/sensor_oracle.gd", "seam",
		"res://scripts/logic/voice/seam.gd"],
	"SensorOracle.msg_schema": ["res://scripts/logic/senses/sensor_oracle.gd", "msg_schema",
		"res://scripts/logic/floor/msg.gd"],
	"WatcherSessionAnchor.seam": ["res://scripts/logic/senses/watcher/session_anchor.gd", "seam",
		"res://scripts/logic/voice/seam.gd"],
	"MicBandFeed.seam": ["res://scripts/logic/senses/learning/mic_band_feed.gd", "seam",
		"res://scripts/logic/voice/seam.gd"],
}

## (s2 voice) Hand-ins whose value is not a script. header receiver ->
## [receiver script, static name, value before any wiring, Callable giving the
## value the wiring must set]. Headless, the seam's singleton is null, so the
## Q6Core row expects null after wiring too; tests/voice/test_voice_hand_ins.gd
## proves a plugin at the seam does reach Q6Core.
var VALUES: Dictionary = {
	"Q6Core.attach_native(plugin)": ["res://scripts/logic/q6/q6_core.gd", "_native_source", null,
		func() -> Variant: return load("res://scripts/logic/voice/seam.gd").ixmnn()],
	## (B6c) The same pointer, handed to the brain's skill memory as well.
	"FlySkillMemory.attach_native(plugin)": ["res://scripts/logic/brain/fly_skill_memory.gd", "_native_source", null,
		func() -> Variant: return load("res://scripts/logic/voice/seam.gd").ixmnn()],
	"FlyConnectome.external_models_dir": ["res://scripts/logic/brain/fly_connectome.gd", "external_models_dir", "",
		func() -> Variant: return load("res://scripts/logic/voice/model_store.gd").get_external_storage_dir()],
	## (s2 learning) The config drawer: whatever HexyConfig.peek() answers. Since
	## s5 ring the Ring builds the drawer right after wire(), so after the first
	## Ring this is that drawer (tests/integration/test_config_drawer.gd: a
	## value in user://hexy.cfg reaches the readers; test_config_hand_ins.gd: a
	## built drawer reaches all four and a forgotten one leaves them).
	"Pacing.use_config(cfg)": ["res://scripts/logic/q6/pacing.gd", "_config", null,
		func() -> Variant: return load("res://scripts/integration/config.gd").peek()],
	"Qwen.config": ["res://scripts/logic/voice/qwen.gd", "config", null,
		func() -> Variant: return load("res://scripts/integration/config.gd").peek()],
	"Senses.config": ["res://scripts/logic/senses/senses.gd", "config", null,
		func() -> Variant: return load("res://scripts/integration/config.gd").peek()],
	"Wmn.config_peek": ["res://scripts/logic/mesh/wmn.gd", "config_peek", Callable(),
		func() -> Variant: return Callable(load("res://scripts/integration/config.gd"), "peek")],
	## (B1) q6 reads no clock: the local day is handed in from the one clock.
	"OracleTendency.day_source": ["res://scripts/logic/q6/oracle_tendency.gd", "day_source", Callable(),
		func() -> Variant: return Callable(load("res://scripts/logic/senses/clock.gd"), "local_day_now")],
	## (B6) The mesh plugin pointer, handshaken by the shell. Headless there is
	## no IxMesh singleton, so null before and after; a stand-in reaching the
	## mesh is tests/mesh/test_mesh_line.gd's.
	"MeshPeer.plugin": ["res://scripts/logic/mesh/mesh_peer.gd", "plugin", null,
		func() -> Variant: return load(HAND_INS).ixmesh()],
	## (pv1) The voice plugin pointer, handshaken by the shell the same way.
	## Headless there is no IxVoice singleton, so null before and after; a
	## stand-in reaching the adapter is tests/senses/test_ixvoice_adapter.gd's.
	"IxVoiceAdapter.native": ["res://scripts/logic/senses/adapters/ixvoice_adapter.gd", "native", null,
		func() -> Variant: return load(HAND_INS).ixvoice()],
	"SongStore.native": ["res://scripts/logic/journal/song_store.gd", "native", null,
		func() -> Variant: return load(HAND_INS).ixcap()],
	## (pv1) The body plugin pointer, the same way; a stand-in reaching the
	## adapter is tests/senses/test_ixbody_adapter_signals.gd's.
	"IxBodyAdapter.native": ["res://scripts/logic/senses/adapters/ixbody_adapter.gd", "native", null,
		func() -> Variant: return load(HAND_INS).ixbody()],
	## (b13s2) The keep service's sample door: wire() sets it to
	## HandIns.keep_sensors(), a lambda on the handshaken IxMnn; headless there
	## is no IxMnn, so the wiring sets the empty Callable, the same as before
	## (the fifth element: equal to the unwired value is the expected answer).
	"MotionSeam.sample_source": ["res://scripts/logic/senses/motion_seam.gd", "sample_source", Callable(),
		func() -> Variant: return load(HAND_INS).keep_sensors(), true],
	## (b13s2) The off-screen switch: wire() leaves it alone, only
	## HandIns.screen() at the activity's pause/resume sets it, so a fresh Ring
	## is on screen: false.
	"MotionSeam.off_screen": ["res://scripts/logic/senses/motion_seam.gd", "off_screen", false,
		func() -> Variant: return false, true],
	## (cu1) The catch-up doors, lambdas on the handshaken plugins; headless
	## the empty Callable, the same as before (fifth element).
	"IxKeepAdapter.drain_source": ["res://scripts/logic/senses/adapters/ixkeep_adapter.gd", "drain_source", Callable(),
		func() -> Variant: return load(HAND_INS).door_of(load("res://scripts/logic/voice/seam.gd").ixmnn(), "keep_drain"), true],
	"IxKeepAdapter.inbox_source": ["res://scripts/logic/senses/adapters/ixkeep_adapter.gd", "inbox_source", Callable(),
		func() -> Variant: return load(HAND_INS).door_of(load(HAND_INS).ixmesh(), "keep_inbox_drain"), true],
}

var failed: bool = false


func _initialize() -> void:
	var listed: PackedStringArray = _wired_rows()
	check(listed.size() > 0, "the hand_ins.gd header lists %d wired hand-ins" % listed.size())
	for name: String in listed:
		check(TABLE.has(name) or VALUES.has(name), "header row %s has a check here" % name)
	for name: String in TABLE.keys() + VALUES.keys():
		check(listed.has(name), "checked hand-in %s is listed in the header" % name)

	# A fresh process: nothing is wired before the first Ring.
	var unset_before: bool = true
	for name: String in TABLE:
		var row: Array = TABLE[name]
		if (load(row[0]) as Script).get(row[1]) != null:
			unset_before = false
	for name: String in VALUES:
		var vrow: Array = VALUES[name]
		if (load(vrow[0]) as Script).get(vrow[1]) != vrow[2]:
			unset_before = false
	check(unset_before, "before the first Ring every hand-in is unset (a fresh process)")

	var ring = Ring.new()
	for name: String in TABLE:
		var row: Array = TABLE[name]
		var got: Variant = (load(row[0]) as Script).get(row[1])
		check(got != null and got == load(row[2]), "%s is %s after the first Ring" % [name, row[2]])
	for name: String in VALUES:
		var vrow: Array = VALUES[name]
		var vgot: Variant = (load(vrow[0]) as Script).get(vrow[1])
		var want: Variant = (vrow[3] as Callable).call()
		var same_ok: bool = vrow.size() > 4 and bool(vrow[4])
		check(vgot == want and (want == null or same_ok or vgot != vrow[2]),
			"%s is %s after the first Ring" % [name, str(want)])

	var senses: Object = ring.senses
	check(senses != null, "the Ring built its Senses")
	check(senses.get("machine_lattice") != null and senses.get("human_lattice") != null,
		"the first Ring's Senses holds both election lattices (built after wiring)")
	check(senses.get("machine_lattice") != null
		and (senses.get("machine_lattice") as Object).get_script() == load("res://scripts/logic/q6/lattice.gd"),
		"and they are q6's Lattice")
	if senses is Node:
		(senses as Node).free()
	ring = null
	var motion: Script = load("res://scripts/logic/senses/motion_seam.gd")
	check(motion.get("sample_source") == load(HAND_INS).keep_sensors(),
		"MotionSeam.sample_source after the ring's release: still the wired door (a static hand-in, not the ring's)")
	check(motion.get("off_screen") == false,
		"MotionSeam.off_screen after the ring's release: false (only HandIns.screen sets it)")
	quit(1 if failed else 0)


## The receivers named in the header's "WIRED HERE" block.
func _wired_rows() -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()
	var inside: bool = false
	for raw: String in FileAccess.get_file_as_string(HAND_INS).split("\n"):
		var line: String = raw.strip_edges()
		if line.begins_with("## WIRED HERE"):
			inside = true
			continue
		if not inside:
			continue
		if line.begins_with("## UNWIRED") or not line.begins_with("##"):
			break
		var body: String = line.trim_prefix("##").strip_edges()
		if body.is_empty() and not out.is_empty():
			break  # (B6) the table ends at its first blank row
		if body.is_empty() or body.begins_with("receiver"):
			continue
		var first: String = body.split(" ", false)[0]
		if first.contains("."):
			out.append(first)
	return out


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true
