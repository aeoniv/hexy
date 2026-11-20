class_name PhaseDebug
extends Control

## (debug, owner build 158) A thin slider of the dragon's six phases, debug
## builds only: seven snap stops, egg..elder (0..5) and "auto" (the real
## rhythm phase). A tap or a drag picks the stop under the finger; the pick
## holds after release until "auto" is tapped.

signal picked(phase: int)

const STYLE := preload("res://ui/style.gd")
const WORDS: Array[String] = ["egg", "hatch", "pup", "juv", "comp", "elder", "auto"]
const STOPS: int = 7
const AUTO: int = -1

## The stop chosen: 0..5, or AUTO.
var phase: int = AUTO


func _init() -> void:
	name = "PhaseDebug"
	mouse_filter = Control.MOUSE_FILTER_STOP


## The stop index (0..6) nearest to x on a track `w` wide.
static func stop_at(x: float, w: float) -> int:
	if w <= 0.0:
		return STOPS - 1
	return clampi(roundi(clampf(x / w, 0.0, 1.0) * (STOPS - 1)), 0, STOPS - 1)


## The phase a stop means: 0..5, or AUTO for the seventh.
static func phase_of(stop: int) -> int:
	return AUTO if stop >= STOPS - 1 else clampi(stop, 0, 5)


func pick(stop: int) -> void:
	var p: int = phase_of(stop)
	if p == phase:
		return
	phase = p
	print("hexy proof: phase_debug override=%s" % ("auto" if p == AUTO else "%d %s" % [p, WORDS[p]]))
	picked.emit(p)
	queue_redraw()


func _gui_input(event: InputEvent) -> void:
	var x: float = -1.0
	if event is InputEventScreenTouch and (event as InputEventScreenTouch).pressed:
		x = (event as InputEventScreenTouch).position.x
	elif event is InputEventScreenDrag:
		x = (event as InputEventScreenDrag).position.x
	elif event is InputEventMouseButton and (event as InputEventMouseButton).pressed and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
		x = (event as InputEventMouseButton).position.x
	elif event is InputEventMouseMotion and ((event as InputEventMouseMotion).button_mask & MOUSE_BUTTON_MASK_LEFT) != 0:
		x = (event as InputEventMouseMotion).position.x
	if x < 0.0:
		return
	pick(stop_at(x - _pad(), size.x - 2.0 * _pad()))
	accept_event()


func _pad() -> float:
	return size.y * 0.5


func _draw() -> void:
	var pad: float = _pad()
	var w: float = size.x - 2.0 * pad
	var y: float = size.y * 0.42
	draw_line(Vector2(pad, y), Vector2(pad + w, y), STYLE.LINE, STYLE.LINE_W, true)
	var font: Font = get_theme_default_font()
	var fs: int = maxi(int(size.y * 0.32), 8)
	var cur: int = STOPS - 1 if phase == AUTO else phase
	for i in range(STOPS):
		var x: float = pad + w * float(i) / float(STOPS - 1)
		draw_line(Vector2(x, y - 3.0), Vector2(x, y + 3.0), STYLE.LINE, STYLE.LINE_W, true)
		var tw: float = font.get_string_size(WORDS[i], HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		draw_string(font, Vector2(x - tw * 0.5, size.y - 1.0), WORDS[i], HORIZONTAL_ALIGNMENT_LEFT, -1, fs,
			STYLE.BRIGHT if i == cur else STYLE.LINE)
	draw_circle(Vector2(pad + w * float(cur) / float(STOPS - 1), y), size.y * 0.16, STYLE.BRIGHT)
