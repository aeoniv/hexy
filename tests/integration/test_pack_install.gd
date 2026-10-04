extends SceneTree
## OWN TEST (B1 slice 3, the computer's part; fix-pack): THE PACK INSIDE THE
## APP, INSTALLED ON FIRST LAUNCH, AND THE SKILLS SAVED UNDER THE OLD PACK.
##   a. the app looks for the rebuilt pack: PACK_DIR_NAME names
##      ffbrain-flywire-v2, the pack inside the app (res://packs/...) is it;
##   b. FIRST LAUNCH: install_bundled_pack() copies it once to the app's
##      storage, a real directory the native loader can open (user://models/
##      <name>, redirected here to this test's own folder); every file holds its
##      SHA256SUMS line; a second launch copies nothing; a damaged copy is
##      replaced;
##   c. A FRESH INSTALL WITH NO NETWORK RUNS THE BRAIN FROM IT: the pack
##      resolves, Character comes up on the real tier with the pack's cells, a
##      ring tick says tier real and packs.brain present, and 01 is NOT dashed
##      with "no brain yet";
##   d. A SKILL SAVED UNDER THE OLD PACK (v1) is refused on the new one because
##      the pack's hash changed, and the refusal says so in the app's own words
##      for a refused skill: the skill row's why and the 03 tap's chat line name
##      the pack it was taught on and the pack this brain runs, never the bare
##      error code.
## The profile: every file goes under this test's own user:// paths
## (tests/integration/support/isolate.gd), removed at the end.

const FlyConnectomeScript := preload("res://scripts/logic/brain/fly_connectome.gd")
const FlySkillMemoryScript := preload("res://scripts/logic/brain/fly_skill_memory.gd")
const SkillsScript := preload("res://scripts/logic/brain/skills.gd")
const CharacterScript := preload("res://scripts/logic/brain/character.gd")
const SkillStoreScript := preload("res://scripts/logic/journal/skill_store.gd")
const Ring = preload("res://scripts/integration/ring.gd")
const ScreenModel = preload("res://scripts/integration/screen_model.gd")
const View = preload("res://scripts/integration/hexy_view.gd")
const ActionsScript = preload("res://scripts/integration/actions.gd")
const Isolate = preload("res://tests/integration/support/isolate.gd")

const RECEIPTS: String = "user://t_pi_receipts.json"
const V1_DIR: String = "D:/ix64-models/hexy/ffbrain-flywire-v1"
const V1_HASH: String = "sha256:37b0d5500a3ce03fdb6c4cacbb90edef13dc833323a6466bd9a97ad9c47934d4"

var passes: int = 0
var failures: int = 0
var _iso: Array = []


func check(ok: bool, label: String) -> void:
	if ok:
		passes += 1
		print("PASS: ", label)
	else:
		failures += 1
		print("FAIL: ", label)


func _initialize() -> void:
	print("\n--- TEST PACK INSTALL (the pack inside the app, first launch, old skills) ---")
	_iso = Isolate.paths("pi")
	FlyConnectomeScript.override_pack_dir = ""
	FlyConnectomeScript.external_models_dir = ""
	_test_name()
	var dir: String = _test_first_launch()
	if dir != "":
		_test_fresh_install_runs(dir)
		_test_old_skill_refused(dir)
	for f in [RECEIPTS, RECEIPTS + ".bak", RECEIPTS + ".tmp"]:
		if FileAccess.file_exists(f):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(f))
	Isolate.clean(_iso)
	check(not DirAccess.dir_exists_absolute(ProjectSettings.globalize_path("user://t_pi_models")),
		"the test's install folder is gone again")
	print("\nPassed: %d, Failed: %d" % [passes, failures])
	print("=== %s ===" % ("ALL PASS" if failures == 0 else "FAILURES"))
	quit(0 if failures == 0 else 1)


# -- a. the name -----------------------------------------------------------------

func _test_name() -> void:
	check(FlyConnectomeScript.PACK_DIR_NAME == "ffbrain-flywire-v2", "the app looks for ffbrain-flywire-v2 (PACK_DIR_NAME)")
	check(View.BUNDLED_PACK_DIR == "res://packs/ffbrain-flywire-v2", "the pack inside the app is res://packs/ffbrain-flywire-v2")
	var cfg: Variant = JSON.parse_string(FileAccess.get_file_as_string(View.BUNDLED_PACK_DIR.path_join("config.json")))
	check(cfg is Dictionary and String((cfg as Dictionary).get("name", "")) == FlyConnectomeScript.PACK_DIR_NAME,
		"the pack inside the app is the one it names (config.json name)")


# -- b. first launch -------------------------------------------------------------

func _test_first_launch() -> String:
	var dir: String = FlyConnectomeScript.bundled_install_dir()
	check(dir == "user://t_pi_models/ffbrain-flywire-v2", "the install goes to <models>/ffbrain-flywire-v2 (%s)" % dir)
	var elsewhere: bool = FileAccess.file_exists("user://models".path_join(FlyConnectomeScript.PACK_DIR_NAME).path_join("weights.csr"))
	if elsewhere:
		print("SKIP: this profile already holds user://models/%s, so 'no brain before the first launch' cannot be shown" % FlyConnectomeScript.PACK_DIR_NAME)
	else:
		check(FlyConnectomeScript.resolve_pack_dir() == "" and FlyConnectomeScript.why_unavailable().begins_with("weights:"),
			"before the first launch no pack resolves (%s)" % FlyConnectomeScript.why_unavailable())
	var r: Dictionary = FlyConnectomeScript.install_bundled_pack(View.BUNDLED_PACK_DIR)
	check(bool(r.ok) and bool(r.copied) and String(r.dir) == dir and String(r.why) == "",
		"first launch: the pack inside the app is copied (%s)" % str(r))
	if not bool(r.ok):
		return ""
	var sums: String = FileAccess.get_file_as_string(View.BUNDLED_PACK_DIR.path_join("SHA256SUMS"))
	var listed: int = 0
	var bad: Array[String] = []
	for line in sums.split("\n", false):
		var p: PackedStringArray = line.split("  ", false)
		listed += 1
		if FileAccess.get_sha256(dir.path_join(p[1])) != p[0]:
			bad.append(p[1])
	check(listed == 4 and bad.is_empty() and FileAccess.get_file_as_string(dir.path_join("SHA256SUMS")) == sums,
		"every copied file holds its SHA256SUMS line, and SHA256SUMS is copied too (bad: %s)" % [bad])
	var os_path: String = ProjectSettings.globalize_path(dir)
	check(not os_path.begins_with("res://") and not os_path.begins_with("user://") and DirAccess.dir_exists_absolute(os_path)
		and FileAccess.file_exists(os_path.path_join("weights.csr")),
		"the copy is a real directory the native loader can open (%s)" % os_path)
	check(not DirAccess.dir_exists_absolute(ProjectSettings.globalize_path(dir + ".part")), "no half copy is left beside it")
	var again: Dictionary = FlyConnectomeScript.install_bundled_pack(View.BUNDLED_PACK_DIR)
	check(bool(again.ok) and not bool(again.copied), "the next launch copies nothing: the pack is copied once (%s)" % str(again))
	# a damaged copy (a truncated weights.csr) is found and replaced
	var w := FileAccess.open(dir.path_join("weights.csr"), FileAccess.WRITE)
	w.store_buffer(PackedByteArray([70, 70, 66, 49]))
	w.close()
	var fixed: Dictionary = FlyConnectomeScript.install_bundled_pack(View.BUNDLED_PACK_DIR)
	var line0: PackedStringArray = Array(sums.split("\n", false)).filter(func(s): return String(s).ends_with("weights.csr"))[0].split("  ")
	check(bool(fixed.ok) and bool(fixed.copied) and FileAccess.get_sha256(dir.path_join("weights.csr")) == line0[0],
		"a damaged copy is replaced by the pack inside the app")
	return dir


# -- c. a fresh install with no network runs the brain ------------------------------

func _test_fresh_install_runs(dir: String) -> void:
	var resolved: String = FlyConnectomeScript.resolve_pack_dir()
	check(resolved != "" and FlyConnectomeScript.why_unavailable() == "", "the installed pack resolves (%s)" % resolved)
	if not FileAccess.file_exists("user://models".path_join(FlyConnectomeScript.PACK_DIR_NAME).path_join("weights.csr")):
		check(resolved == dir, "and it is the installed copy that resolves")
	var ch: RefCounted = CharacterScript.new()
	check(ch.ffbrain_tier() == "real" and ch.ffbrain_why() == "", "Character comes up on the real tier (%s)" % ch.ffbrain_why())
	check(ch.fly_brain.get_script() == FlyConnectomeScript and int(ch.fly_brain.n) == 2300,
		"its brain is the rebuilt pack's 2300 cells (n=%d)" % int(ch.fly_brain.get("n")))
	var ring = Ring.new(RECEIPTS)
	var out: Dictionary = ring.tick(5_000_000)
	check(String(out.get("tier", "")) == "real", "a ring tick says tier real (%s)" % str(out.get("tier")))
	check(String((out.get("packs", {}) as Dictionary).get("brain", "")) == "present", "packs.brain: present")
	var m = ScreenModel.new()
	m.config = ring.config
	m.ring = ring
	m.update(out, 0)
	var v1: Dictionary = m.face_view(1)
	check(not bool(v1["absent"]) and String(v1["line"]) != ScreenModel.NO_BRAIN,
		"01 is not dashed with 'no brain yet': the brain runs from the pack it shipped with")
	m.ring = null
	m.config = null
	ring.close()


# -- d. a skill saved under the old pack ---------------------------------------------

func _test_old_skill_refused(dir: String) -> void:
	# THE SAVED RECORD. On a machine with the v1 pack, it is taught and exported
	# there: exactly what a phone saved before B1. Without it, the same column is
	# taught on v2 (whose rows 0..2077 are v1's bytes, so the KC codes are the
	# same) and stamped with v1's pack hash -- the one field that differs.
	var from_v1: bool = FileAccess.file_exists(V1_DIR.path_join("weights.csr"))
	var rec: Dictionary = _taught_column(V1_DIR if from_v1 else dir)
	if rec.is_empty():
		check(false, "a skill column can be taught to save")
		return
	if from_v1:
		print("  (the saved skill was taught on the real v1 pack at %s)" % V1_DIR)
	else:
		print("  (no v1 pack on this machine: the column is taught on v2 and stamped with v1's hash)")
		rec["pack_hash"] = V1_HASH
	check(String(rec.get("pack_hash", "")) == V1_HASH, "the saved column carries v1's pack hash")
	var store = SkillStoreScript.new(ActionsScript.skills_path)
	var saved: Dictionary = store.add({"id": "s-old", "name": "old wave", "need": "body", "line": 1,
		"senses": ["body"], "channels": 6, "samples": SkillsScript.SAMPLES, "steps": 1,
		"step_seconds": [3.0], "at_ms": 0, "columns": [rec]})
	check(bool(saved.ok), "the old skill is on disk as the app saves it (%s)" % saved.reason)
	var ring = Ring.new(RECEIPTS)
	var out: Dictionary = ring.tick(6_000_000)
	var row: Dictionary = {}
	for r in (out.get("skills", []) as Array):
		if String((r as Dictionary).get("id", "")) == "s-old":
			row = r
	var why: String = str(row.get("why", ""))
	check(not row.is_empty() and row.get("available") == false, "on the new pack the old skill is refused (available false)")
	check(why.contains("ffbrain-flywire-v1") and why.contains("ffbrain-flywire-v2") and why.contains("teach it again")
		and not why.contains("pack_hash_mismatch"),
		"the refusal is honest: it names the pack it was taught on and the pack this brain runs (%s)" % why)
	var m = ScreenModel.new()
	m.config = ring.config
	m.ring = ring
	m.update(out, 0)
	var shown: Dictionary = {}
	for s in (m.face_view(3).get("skills", []) as Array):
		if String((s as Dictionary).get("name", "")) == "old wave":
			shown = s
	m.face_tap({"do": "skill", "row": shown if not shown.is_empty() else row}, 1000)
	var said: String = String(m.chat_line(1000).get("text", ""))
	check(said.contains("old wave: — (") and said.contains(why),
		"the 03 tap says it on the chat line, the way a refused skill is reported (%s)" % said)
	m.ring = null
	m.config = null
	ring.close()
	# the control: a column taught on THIS pack loads
	var here: Dictionary = _taught_column(dir)
	var sk = SkillsScript.new()
	check(bool(sk.restore([here], 6).ok), "the control: a skill taught on this pack loads on it")
	check(SkillsScript.pack_refusal("", "sha256:abc", "").contains("an unknown brain pack"),
		"a record with no pack hash is named an unknown brain pack")


## One step column, taught and exported the way Skills.record does it.
func _taught_column(pack: String) -> Dictionary:
	var mb = FlySkillMemoryScript.new()
	if not mb.load_pack(pack):
		print("  (pack %s would not load: %s)" % [pack, mb.load_error])
		return {}
	mb.configure(6, SkillsScript.SAMPLES, SkillsScript.SEED)
	mb.set_sd_floors(SkillsScript.sd_floors(6))
	var w := PackedFloat32Array()
	w.resize(6 * SkillsScript.SAMPLES)
	for c in range(6):
		for t in range(SkillsScript.SAMPLES):
			var x: float = float(t) / float(SkillsScript.SAMPLES - 1)
			w[c * SkillsScript.SAMPLES + t] = (6.0 if c < 3 else 2.0) * sin(x * TAU * 2.0 + float(c))
	var taught: Dictionary = mb.teach("s-old#0", w, "yes")
	if not bool(taught.get("ok", false)):
		print("  (the window formed no code: %s)" % str(taught))
		return {}
	return mb.export_skill("s-old#0")
