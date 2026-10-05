extends Control
## THE APP (s6 screen): builds the ring, ticks it once per second, and hands
## each tick to the screen model (scripts/integration/screen_model.gd), which
## the screen (ui/screen.gd) draws: dials, the cube with the active face, the
## chat band. The ring and the model are the shell; ui/ sees only the model.
## Each tick is also printed as one plain-text readout of page 01 (render()
## below; logcat on a phone, the clean-exit test on desktop). An absent value
## is "absent", never a number.

const CreatureStage = preload("res://scripts/creature/stage.gd")
const Ring = preload("res://scripts/integration/ring.gd")
const FlyConnectomeScript = preload("res://scripts/logic/brain/fly_connectome.gd")
## (B1 slice 3) The brain pack inside the app: the export carries packs/, the
## shell's to read (the layer table), handed to the brain's first-launch copy.
const BUNDLED_PACK_DIR: String = "res://packs/" + FlyConnectomeScript.PACK_DIR_NAME
const ScreenModel = preload("res://scripts/integration/screen_model.gd")
const ScreenScript = preload("res://ui/screen.gd")
const NEED_NAMES: Array[String] = ["body", "food", "breath", "rest", "focus", "connection"]

var ring = null
var model = null
var screen: Control = null
var last: Dictionary = {}
var creature_stage: SubViewport = null
var _match_announced: Dictionary = {}
var _match_seen_once: bool = false


func _ready() -> void:
	# (B1 slice 3) First launch: the brain pack inside the app is copied once to
	# the app's storage, before the ring builds the brain, so a fresh install
	# with no network runs the brain from it.
	var pack: Dictionary = FlyConnectomeScript.install_bundled_pack(BUNDLED_PACK_DIR)
	print("hexy pack: %s %s%s" % [FlyConnectomeScript.PACK_DIR_NAME,
		("installed at " if bool(pack.copied) else "at ") + String(pack.dir) if bool(pack.ok) else "not installed",
		"" if bool(pack.ok) else " (%s)" % String(pack.why)])
	ring = Ring.new()
	model = ScreenModel.new()
	model.config = ring.config
	model.ring = ring
	model.settings["k"] = ring.actions.habit_days
	model.close_requested.connect(_on_close_requested)
	screen = ScreenScript.new()
	add_child(screen)
	creature_stage = CreatureStage.new()
	screen.cube.call("set_creature_stage", creature_stage)
	step()
	screen.call("bind", model)
	var timer := Timer.new()
	timer.wait_time = 1.0
	timer.autostart = true
	timer.timeout.connect(step)
	add_child(timer)


func _exit_tree() -> void:
	if model != null:
		model.finish_save()
	if ring != null:
		ring.close()
		ring = null
	if model != null:
		model.config = null
		model.ring = null


func step() -> void:
	if ring == null:
		return
	# A 04 Save is encoding on its worker over the ring's skill state: the
	# ring waits (the screen keeps drawing "saving ...").
	if model != null and model.saving_now():
		return
	var now: int = ring.clock_ms()
	last = ring.tick(now)
	model.update(last, now)
	if last.get("match") is Dictionary:
		for peer: String in (last.match as Dictionary):
			var row: Dictionary = last.match[peer]
			if row.get("result") is Dictionary and _match_announced.get(peer) != row.result:
				_match_announced[peer] = row.result.duplicate()
				if _match_seen_once:
					model.say("match %s: Sun figure %d of 6, Sun line %d of 5" % [peer,
						int(row.result.sun_figure_distance), int(row.result.sun_line_distance)], now)
	_match_seen_once = true
	if creature_stage != null:
		creature_stage.set_growth(int((last.get("growth", {}) as Dictionary).get("phase", 1)) - 1)
		creature_stage.set_corners(last.get("corners", []) as Array)
		creature_stage.creature.body.brain.set_lines(creature_lines(last))
		var heading: Variant = last.get("heading")
		creature_stage.creature.body.brain.heading = deg_to_rad(float(heading)) if heading != null else null
	if screen != null and screen.get("model") != null:
		screen.call("refresh", now)
	print(render(last).replace("\n", " | "))


## 08 Leave · Close: the app closes; the ring is closed on exit.
func _on_close_requested() -> void:
	get_tree().quit()


static func render(r: Dictionary) -> String:
	return "\n".join(PackedStringArray([
		"01",
		"X: %s" % figure(r.get("X"), r.get("number_X"), r.get("name_X")),
		"H: %s" % (figure(r.get("H"), r.get("number_H"), r.get("name_H")) if r.get("H") != null
			else "absent (%d/6 lines sensed)" % _sensed(r.get("human_lines", []))),
		"d: %s" % fmt(r.get("d")),
		"k%s: %s" % [k_qualifier(r.get("k"), r.get("fed", [])), moving_line(r.get("k"))],
		"needs%s: %s" % [" (unfed since launch)" if _none_fed(r.get("fed", [])) and r.get("X") != null else "",
			needs_text(r.get("needs", []), r.get("fed", []))],
		String(r.get("line")) if r.get("line") != null else "voice: absent",
	]))


static func figure(bits: Variant, number: Variant, name: Variant) -> String:
	if bits == null:
		return "absent"
	return "%d · %s %s" % [int(bits), str(number), str(name)]


static func moving_line(k: Variant) -> String:
	if k == null:
		return "absent"
	if int(k) == 0:
		return "none"
	return "%d (%s)" % [int(k), NEED_NAMES[int(k) - 1]]


## Every need still at its seed: none fed or touched by an act since launch.
static func _none_fed(fed: Array) -> bool:
	for f in fed:
		if f == true:
			return false
	return true


## The moving line read from a need nothing has fed comes from the seed alone.
static func k_qualifier(k: Variant, fed: Array) -> String:
	if k == null or int(k) == 0 or fed.size() != 6:
		return ""
	return " (unfed since launch)" if fed[int(k) - 1] != true else ""


## When some needs were fed and some not, the unfed ones are marked one by one.
static func needs_text(needs: Array, fed: Array = []) -> String:
	if needs.size() != 6:
		return "absent"
	var mark_each: bool = fed.size() == 6 and not _none_fed(fed)
	var parts: PackedStringArray = PackedStringArray()
	for i in range(6):
		var v: String = "absent" if needs[i] == null else "%.2f" % float(needs[i])
		if mark_each and needs[i] != null and fed[i] != true:
			v += " (unfed)"
		parts.append("%s %s" % [NEED_NAMES[i], v])
	return " · ".join(parts)


static func _sensed(lines: Array) -> int:
	var n: int = 0
	for v in lines:
		if v != null:
			n += 1
	return n


static func fmt(v: Variant) -> String:
	return "absent" if v == null else str(v)


## A missing owner leaves its evidence absent, not a measured zero.
static func creature_evidence(tick: Dictionary) -> Dictionary:
	if bool(tick.get("mock", false)):
		return {"mock": true}
	var evidence: Dictionary = {}
	if tick.get("skills") is Array:
		var count: int = 0
		for row: Variant in tick.skills:
			if row is Dictionary and not bool(row.get("mock", false)) and int(row.get("steps", 0)) > 0:
				count += 1
		evidence["skills"] = count
	for key: String in ["tendency_days", "surprise_falling_weeks", "reply_rate"]:
		if tick.get(key) != null:
			evidence[key] = tick[key]
	return evidence


## Never expose the current port's seeded, unfed needs as known line lengths.
## B4 replaces these legacy need bits with the new six-line readings.
static func creature_lines(tick: Dictionary) -> Array:
	var out: Array = [null, null, null, null, null, null]
	var bits: Variant = tick.get("X")
	var fed: Array = tick.get("fed", [])
	var values: Array = tick.get("needs", [])
	if bool(tick.get("mock", false)) or bits == null:
		return out
	for i in range(6):
		if i < fed.size() and fed[i] == true and i < values.size() and values[i] != null:
			out[i] = ((int(bits) >> i) & 1) == 1
	return out
