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
		"k: %s" % moving_line(r.get("k")),
		"needs: %s" % needs_text(r.get("needs", [])),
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


static func needs_text(needs: Array) -> String:
	if needs.size() != 6:
		return "absent"
	var parts: PackedStringArray = PackedStringArray()
	for i in range(6):
		parts.append("%s %s" % [NEED_NAMES[i], "absent" if needs[i] == null else "%.2f" % float(needs[i])])
	return " · ".join(parts)


static func _sensed(lines: Array) -> int:
	var n: int = 0
	for v in lines:
		if v != null:
			n += 1
	return n


static func fmt(v: Variant) -> String:
	return "absent" if v == null else str(v)
