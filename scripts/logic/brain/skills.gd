extends RefCounted
## (s7 actions, slice 4) THE SKILL FACADE: contracts.json Memory corner, both
## NEW there --
##   Skill.record(window, need)  "wraps FlySkillMemory.teach(skill_id, values,
##                               label, reward_gain); tags the need"
##   Skill.match(window)         "wraps FlySkillMemory.score(skill_id, values)"
## over ffbrain-mb/1 (FlySkillMemory: KC code per window, s = clamp(PAM - PPL1)).
## No pack -> UNAVAILABLE with the reason, never a second engine (the
## frozen rule, interface states[n=3].how "No pack -> UNAVAILABLE").
##
## THE WINDOW. [C, T] in the CT layout (values[c * T + t]), T = SAMPLES rows
## of the live senses (LiveSenses.RATE_HZ = 16, so 2 s). C is the channels
## the recording had on EVERY row: body = 6 (accel xyz m/s2, gyro xyz rad/s),
## sound = 1 (the mic level 0..1). One FlySkillMemory per channel count,
## because FlySkillMemory.configure(C, T) fixes the contract and clears every
## skill when it changes. sd floors from FlySkillMemory.SD_FLOOR_BY_UNIT (a
## still phone drives nothing), the mic row at "normalized".
##
## A STEP of a skill is taught as its own column "<skill_id>#<k>": every
## full T-row window inside the step at a stride of STRIDE rows is one YES
## (all of it the person's own recording, nothing repeated or made up). A
## step needs at least MIN_STEP_ROWS rows (two windows, ~3 s): one window
## alone settles at s = eta (0.7) on its own replay, a hair under the pass
## line. NOT FROM THE RECORDS: T, the stride and the minimum are this port's.
## A step whose every window is quiet (no Kenyon cell clears the floor -- a
## phone lying still) forms no code and is refused with that reason.
##
## PERSISTENCE is the journal's (brain may not load it): record() hands back
## the step columns (FlySkillMemory.export_skill) for the shell to store, and
## restore() imports them on the next launch (same pack hash, or refused).

const FlySkillMemoryScript = preload("res://scripts/logic/brain/fly_skill_memory.gd")
const FlyConnectomeScript = preload("res://scripts/logic/brain/fly_connectome.gd")

## The live senses' rate (LiveSenses.RATE_HZ; brain may not load senses).
const RATE_HZ: float = 16.0
const SAMPLES: int = 32
const STRIDE: int = 16
const MIN_STEP_ROWS: int = SAMPLES + STRIDE
const SEED: int = 8
## The pass line (interface states[n=3].face: "pass >= 0.7 for 2 s").
const PASS_S: float = 0.7
const PASS_HOLD_S: float = 2.0

## channel count -> FlySkillMemory (loaded lazily, one per contract).
var _mb: Dictionary = {}
var _pack_dir: String = ""
var _why: String = ""
## (gd6 gesture_learn) channel count -> {c: floor}: a caller whose rows are not the phone's
## body / sound rows (the gesture channels) sets its own floors before the first use.
var floors_by_channels: Dictionary = {}


## {ok, reason}: whether a pack is on this device to make KC codes with.
func available() -> Dictionary:
	if _pack_dir == "":
		_pack_dir = FlyConnectomeScript.resolve_pack_dir()
	if _pack_dir == "":
		return {"ok": false, "reason": "no brain pack (%s) on this device: a skill is held as KC codes and there is nothing to make them" % FlyConnectomeScript.PACK_DIR_NAME}
	if _why != "":
		return {"ok": false, "reason": _why}
	return {"ok": true, "reason": "pack " + _pack_dir}


## The engine for `channels` rows, loaded on first use; null with _why set.
func _engine(channels: int) -> Object:
	if _mb.has(channels):
		return _mb[channels]
	if not bool(available().ok):
		return null
	var mb = FlySkillMemoryScript.new()
	if not mb.load_pack(_pack_dir):
		_why = "the brain pack would not load: %s" % String(mb.load_error)
		return null
	mb.configure(channels, SAMPLES, SEED)
	mb.set_sd_floors(floors_by_channels[channels] if floors_by_channels.has(channels) else sd_floors(channels))
	_mb[channels] = mb
	return mb


## Floors per row: body rows are m/s2 then rad/s, the sound row normalized.
static func sd_floors(channels: int) -> Dictionary:
	var u: Dictionary = FlySkillMemoryScript.SD_FLOOR_BY_UNIT
	var out: Dictionary = {}
	for c in range(channels):
		if channels >= 6 and c < 3:
			out[c] = float(u["m_s2"])
		elif channels >= 6 and c < 6:
			out[c] = float(u["rad_s"])
		else:
			out[c] = float(u["normalized"])
	return out


## Every full window of a step: rows (Array of PackedFloat32Array, one per
## sample, C values) -> windows (PackedFloat32Array C*T, CT layout).
static func windows_of(rows: Array, channels: int) -> Array:
	var out: Array = []
	var start: int = 0
	while start + SAMPLES <= rows.size():
		out.append(window_at(rows, start, channels))
		start += STRIDE
	return out


static func window_at(rows: Array, start: int, channels: int) -> PackedFloat32Array:
	var w: PackedFloat32Array = PackedFloat32Array()
	w.resize(channels * SAMPLES)
	for t in range(SAMPLES):
		var row: PackedFloat32Array = rows[start + t]
		for c in range(channels):
			w[c * SAMPLES + t] = row[c]
	return w


## (t9 TEACH) THE MOVEMENT TO COPY: the stored prototype window of one step
## column (FlySkillMemory.dequantize_proto: the mean of that step's recorded
## windows, the same bytes a paid skill carries) as one lane per channel, each
## SAMPLES long. A lane is centred on its mid and scaled by its span, which is
## never under four floors of that channel (a channel that barely moved stays
## a quiet line, as the matcher hears it), so 0.5 is the mid and 0..1 the span.
## Empty when the column carries no prototype (an older record): nothing is
## invented. {lanes: [[SAMPLES floats]...], mid: [C], span: [C]}.
static func demo_of(column: Dictionary, channels: int) -> Dictionary:
	var proto: PackedFloat32Array = FlySkillMemoryScript.dequantize_proto(column, channels, SAMPLES)
	if proto.is_empty():
		return {}
	var floors: Dictionary = sd_floors(channels)
	var lanes: Array = []
	var mids: Array = []
	var spans: Array = []
	for c in range(channels):
		var lo: float = proto[c * SAMPLES]
		var hi: float = lo
		for t in range(SAMPLES):
			lo = minf(lo, proto[c * SAMPLES + t])
			hi = maxf(hi, proto[c * SAMPLES + t])
		var mid: float = (lo + hi) / 2.0
		var span: float = maxf(hi - lo, 4.0 * float(floors[c]))
		var lane: Array = []
		for t in range(SAMPLES):
			lane.append(0.5 + (proto[c * SAMPLES + t] - mid) / span)
		lanes.append(lane)
		mids.append(mid)
		spans.append(span)
	return {"lanes": lanes, "mid": mids, "span": spans}


## Skill.record: teach every step of `skill_id`. steps = Array of row Arrays.
## {ok, reason, columns: [export records], step_windows: [n per step]}.
func record(skill_id: String, steps: Array, channels: int, need: String) -> Dictionary:
	if steps.is_empty():
		return {"ok": false, "reason": "nothing recorded"}
	var mb: Object = _engine(channels)
	if mb == null:
		return {"ok": false, "reason": String(available().reason)}
	var columns: Array = []
	var counts: Array = []
	for k in range(steps.size()):
		var rows: Array = steps[k]
		if rows.size() < MIN_STEP_ROWS:
			return _undo(mb, skill_id, k, "step %d is %.1f s; a step needs at least %.1f s" % [
				k + 1, float(rows.size()) / RATE_HZ, float(MIN_STEP_ROWS) / RATE_HZ])
		var taught: int = 0
		for w in windows_of(rows, channels):
			var r: Dictionary = mb.teach(step_id(skill_id, k), w, "yes")
			if bool(r.get("ok", false)):
				taught += 1
		if taught == 0:
			return _undo(mb, skill_id, k + 1, "step %d formed no code: nothing moved enough for the brain to tell it from rest" % (k + 1))
		counts.append(taught)
		var rec: Dictionary = mb.export_skill(step_id(skill_id, k))
		rec["need"] = need
		columns.append(rec)
	return {"ok": true, "reason": "taught", "columns": columns, "step_windows": counts}


## (gd2) Skill.record for examples caught one by one (practice.gd auto capture): ONE
## step, each example exactly one window of SAMPLES rows taught as its own YES (no
## stride across two examples). {ok, reason, columns: [one export record], step_windows}.
func record_examples(skill_id: String, examples: Array, channels: int, need: String) -> Dictionary:
	if examples.is_empty():
		return {"ok": false, "reason": "nothing recorded"}
	var mb: Object = _engine(channels)
	if mb == null:
		return {"ok": false, "reason": String(available().reason)}
	var taught: int = 0
	for k in range(examples.size()):
		var rows: Array = examples[k]
		if rows.size() != SAMPLES:
			return _undo(mb, skill_id, 1, "example %d is %d rows; the grid is %d" % [k + 1, rows.size(), SAMPLES])
		var r: Dictionary = mb.teach(step_id(skill_id, 0), window_at(rows, 0, channels), "yes")
		if bool(r.get("ok", false)):
			taught += 1
	if taught == 0:
		return _undo(mb, skill_id, 1, "the examples formed no code: nothing moved enough for the brain to tell it from rest")
	var rec: Dictionary = mb.export_skill(step_id(skill_id, 0))
	rec["need"] = need
	return {"ok": true, "reason": "taught", "columns": [rec], "step_windows": [taught]}


## Forget the first `upto` steps already taught: a refused record keeps nothing.
func _undo(mb: Object, skill_id: String, upto: int, reason: String) -> Dictionary:
	for k in range(upto):
		mb.forget(step_id(skill_id, k))
	return {"ok": false, "reason": reason}


static func step_id(skill_id: String, k: int) -> String:
	return "%s#%d" % [skill_id, k]


## Skill.match (match is a GDScript keyword): s for step `k` of `skill_id` against one live window.
## {ok, s, verdict, reason}.
func match_step(skill_id: String, k: int, window: PackedFloat32Array, channels: int) -> Dictionary:
	var mb: Object = _engine(channels)
	if mb == null:
		return {"ok": false, "s": null, "reason": String(available().reason)}
	if not mb.has_skill(step_id(skill_id, k)):
		return {"ok": false, "s": null, "reason": "this brain does not hold step %d of that skill" % (k + 1)}
	if window.size() != channels * SAMPLES:
		return {"ok": false, "s": null, "reason": "the window is not %d x %d" % [channels, SAMPLES]}
	var sc: Dictionary = mb.score(step_id(skill_id, k), window)
	return {"ok": true, "s": float(sc.get("s", 0.0)), "verdict": String(sc.get("verdict", "")), "reason": "scored"}


## (gd3) Skill.match for several skills on one live window (the watcher): step `k`
## of each id, the window encoded once. [{id, ok, s, verdict, reason}] in id order.
func match_many(skill_ids: Array, k: int, window: PackedFloat32Array, channels: int) -> Array:
	var out: Array = []
	var mb: Object = _engine(channels)
	if mb == null or window.size() != channels * SAMPLES:
		var why: String = String(available().reason) if mb == null else "the window is not %d x %d" % [channels, SAMPLES]
		for id in skill_ids:
			out.append({"id": String(id), "ok": false, "s": null, "verdict": "", "reason": why})
		return out
	var held: Array = []
	for id in skill_ids:
		if mb.has_skill(step_id(String(id), k)):
			held.append(step_id(String(id), k))
	var scored: Dictionary = {}
	for sc: Dictionary in mb.score_each(held, window):
		scored[String(sc.skill_id)] = sc
	for id in skill_ids:
		var sc: Dictionary = scored.get(step_id(String(id), k), {})
		if sc.is_empty():
			out.append({"id": String(id), "ok": false, "s": null, "verdict": "", "reason": "this brain does not hold step %d of that skill" % (k + 1)})
		else:
			out.append({"id": String(id), "ok": true, "s": float(sc.get("s", 0.0)), "verdict": String(sc.get("verdict", "")), "reason": "scored"})
	return out


## (gd3) THE PERSON'S ANSWER TAUGHT: one more window of step `k`, labelled "yes" (it
## was the skill: PAM) or "no" (it was not: PPL1), through FlySkillMemory.teach, the
## path a recording's windows take; then the step column again for the journal.
## {ok, reason, column, yes, no}.
func teach_window(skill_id: String, k: int, window: PackedFloat32Array, channels: int, label: String) -> Dictionary:
	if not (label in ["yes", "no"]):
		return {"ok": false, "reason": "an answer is yes or no"}
	var mb: Object = _engine(channels)
	if mb == null:
		return {"ok": false, "reason": String(available().reason)}
	if not mb.has_skill(step_id(skill_id, k)):
		return {"ok": false, "reason": "this brain does not hold step %d of that skill" % (k + 1)}
	if window.size() != channels * SAMPLES:
		return {"ok": false, "reason": "the window is not %d x %d" % [channels, SAMPLES]}
	var r: Dictionary = mb.teach(step_id(skill_id, k), window, label)
	if not bool(r.get("ok", false)):
		return {"ok": false, "reason": "the window formed no code" if String(r.get("error", "")) == "empty_code" else String(r.get("error", "not taught"))}
	return {"ok": true, "reason": "taught %s" % label, "column": mb.export_skill(step_id(skill_id, k)), "yes": int(r.yes), "no": int(r.no)}


## {ok, reason}: whether this brain holds every step of the skill.
func holds(skill_id: String, steps: int, channels: int) -> Dictionary:
	var mb: Object = _engine(channels)
	if mb == null:
		return {"ok": false, "reason": String(available().reason)}
	for k in range(steps):
		if not mb.has_skill(step_id(skill_id, k)):
			return {"ok": false, "reason": "this brain does not hold step %d of that skill" % (k + 1)}
	return {"ok": true, "reason": "held"}


## Import a stored skill's step columns. {ok, reason}.
func restore(columns: Array, channels: int) -> Dictionary:
	var mb: Object = _engine(channels)
	if mb == null:
		return {"ok": false, "reason": String(available().reason)}
	for rec in columns:
		var r: Dictionary = mb.import_skill(rec as Dictionary)
		if not bool(r.get("ok", false)):
			if String(r.get("error", "")) == "pack_hash_mismatch":
				return {"ok": false, "reason": pack_refusal(String((rec as Dictionary).get("pack_hash", "")),
					String(mb.pack_hash), _pack_dir.get_file())}
			return {"ok": false, "reason": "a stored step would not load: %s" % String(r.get("error", ""))}
	return {"ok": true, "reason": "restored"}


## Earlier packs by their weights.csr hash. B4 recalibrated the EPG rows;
## saved cell codes remain gated on the whole pack hash, without migration.
const KNOWN_PACKS: Dictionary = {
	"sha256:37b0d5500a3ce03fdb6c4cacbb90edef13dc833323a6466bd9a97ad9c47934d4": "ffbrain-flywire-v1",
	"sha256:417c098370a7d9e2b1ba1d4ec8f99b299596fb914601f6bd93bde89ae5a98a30": "ffbrain-flywire-v2 (B1, before heading calibration)",
	"sha256:436be450e86b1c82c88ee830fbb20dfe176078d2974b9816ef28c587ed1a758e": "ffbrain-flywire-v2 (B4 heading calibration)",
}


## WHY A SKILL SAVED ON ANOTHER BRAIN PACK IS REFUSED (B1 slice 3), in the
## words the app already shows for a refused skill (the skill row's why, the
## 03 tap's chat line): which pack it was taught on, which pack this brain
## runs, and what to do. A skill is held as the Kenyon-cell codes of the pack
## it was taught on, so it does not load on another one.
static func pack_refusal(saved_hash: String, here_hash: String, here_name: String) -> String:
	var here: String = here_name if here_name != "" else _short(here_hash)
	var saved: String = String(KNOWN_PACKS.get(saved_hash, ""))
	if saved == "":
		saved = "another brain pack (%s)" % _short(saved_hash) if saved_hash != "" else "an unknown brain pack"
	# (bg1) The pack ids go to the log; the person reads what they can act on.
	print("hexy skills: taught on %s; this brain is %s; a skill's cell codes do not carry over to another pack" % [saved, here])
	return PACK_REFUSAL


## (bg1) The refusal's words on the screen: plain, no pack id.
const PACK_REFUSAL: String = "learned on an earlier brain: teach it again"


static func _short(h: String) -> String:
	return h.left(19) if h != "" else "no hash"


## Drop a skill's columns from the engine (discard / clear).
func forget(skill_id: String, steps: int, channels: int) -> void:
	if _mb.has(channels):
		for k in range(steps):
			(_mb[channels] as Object).forget(step_id(skill_id, k))
