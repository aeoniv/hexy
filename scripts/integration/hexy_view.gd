extends Control
## Page 01, plain text: ticks the ring once per second and draws X, H, d, the
## moving line, the six need levels and the voice line. An absent value is
## drawn as "absent", never as a number.

const Ring = preload("res://scripts/integration/ring.gd")
const NEED_NAMES: Array[String] = ["body", "food", "breath", "rest", "focus", "connection"]

var ring = null
var last: Dictionary = {}

@onready var label: Label = $Readout

func _ready() -> void:
	ring = Ring.new()
	step()
	var timer := Timer.new()
	timer.wait_time = 1.0
	timer.autostart = true
	timer.timeout.connect(step)
	add_child(timer)


func _exit_tree() -> void:
	if ring != null:
		ring.close()
		ring = null


func step() -> void:
	if ring == null:
		return
	last = ring.tick(Time.get_ticks_msec())
	label.text = render(last)
	print(label.text.replace("\n", " | "))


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
