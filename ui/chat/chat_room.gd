extends Control
## (ch2) THE CHAT AS A CHATBOT: the stream of bubbles that fills the screen
## under the dials when the chat is its own state (screen_model chat_view).
## Hexy's bubbles on the left, the person's on the right, at 16 px x u (16 sp
## on a 412 dp phone), wrapped, newest at the bottom; a drag scrolls and a
## flick goes on with inertia. A bubble by Hexy may carry chips: flat-top
## hexagons (the faces' cells, ui/hex_handle.gd) with the act's own name; a
## chip no longer possible is drawn dim and does nothing. While Hexy answers,
## a moving mark (three small hexagons, no words) sits under the last bubble.
## The room holds no app state: a touch on a chip goes to on_gesture
## ("chip", id), a pinch to ("pinch", dir), as every band's touch does.

const Kit = preload("res://ui/kit.gd")
const HexHandle = preload("res://ui/hex_handle.gd")
const Gestures = preload("res://ui/gestures.gd")

## CSS px at u = 1: the type, the bubble's padding, its widest share, the gaps.
const FONT: float = 16.0
const SUB_FONT: float = 13.0
const LINE: float = 22.0
const SUB_LINE: float = 18.0
const PAD: float = 12.0
const SIDE: float = 12.0
const WIDE: float = 0.80
const GAP: float = 10.0
const CHIP_H: float = 44.0
const CHIP_GAP: float = 8.0
const TYPING_H: float = 30.0
## A flick's speed decays by this factor each second.
const FRICTION: float = 0.02
const WHEEL_PX: float = 60.0

var on_gesture: Callable = Callable()
## (ui1) The band's default size under the rings: a swipe up at the newest
## bubble opens the chat (on_gesture "chat_open").
var collapsed: bool = false
var u: float = 1.0
var view: Dictionary = {}
## How far the stream is scrolled up from its newest line, px.
var back: float = 0.0
var velocity: float = 0.0
var _fling: float = 0.0
var _rows: Array[Dictionary] = []
var _fits: Dictionary = {}
var _lit: int = -1
## How many bubbles were fitted since the room was made (tests read it).
var fitted: int = 0
var _content_h: float = 0.0
var _chips: Array[Dictionary] = []
var _gestures = Gestures.new()


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	clip_contents = true
	set_process(false)


func show_view(p_view: Dictionary, unit: float) -> void:
	var grew: bool = (p_view.get("bubbles", []) as Array).size() != (view.get("bubbles", []) as Array).size()
	view = p_view
	u = unit
	_layout()
	if grew and back < 4.0 * u:
		back = 0.0  # at the newest line: a new bubble keeps it in view
	_clamp()
	_hits()
	set_process(typing() or absf(velocity) > 1.0)
	queue_redraw()


func typing() -> bool:
	return bool(view.get("typing", false))


## The bubbles' rects from the top of the content, at the room's width.
func _layout() -> void:
	_rows.clear()
	var kept: Dictionary = {}
	var y: float = 0.0
	var fs: int = font_px()
	var sfs: int = maxi(8, int(round(SUB_FONT * u)))
	var max_w: float = maxf(40.0, size.x * WIDE)
	for b in view.get("bubbles", []):
		if not b is Dictionary:
			continue
		var own: bool = String(b.get("side", "")) == "me"
		var inner: float = max_w - 2.0 * PAD * u
		# The fitted words are kept per bubble (its id, words and width): only a
		# new bubble, a changed one or a new width is fitted again.
		var key: String = "%s|%s|%s|%d" % [String(b.get("id", "")), String(b.get("text", "")), str(b.get("sub", [])), int(inner)]
		var fit: Dictionary = _fits.get(key, {})
		if fit.is_empty():
			fit = _fit(b, inner, fs, sfs)
			_fits[key] = fit
		kept[key] = fit
		var lines: PackedStringArray = fit.lines
		var subs: PackedStringArray = fit.subs
		var widest: float = fit.widest
		var text_h: float = float(lines.size()) * LINE * u + float(subs.size()) * SUB_LINE * u
		var w: float = minf(max_w, widest + 2.0 * PAD * u)
		var h: float = text_h + (2.0 * PAD * u if text_h > 0.0 else 0.0)
		var chips: Array = b.get("chips", []) if not own else []
		var chip_rows: Array = _chip_rows(chips, max_w)
		var chips_h: float = float(chip_rows.size()) * (CHIP_H + CHIP_GAP) * u
		var x: float = size.x - SIDE * u - w if own else SIDE * u
		_rows.append({"id": String(b.get("id", "")), "own": own, "fold": b.get("fold") == true, "rect": Rect2(x, y, w, h), "lines": lines, "subs": subs,
			"chips": chip_rows, "chip_top": y + h + (CHIP_GAP * u if h > 0.0 else 0.0)})
		y += h + chips_h + (CHIP_GAP * u if h > 0.0 and chips_h > 0.0 else 0.0) + GAP * u
	if typing():
		_rows.append({"id": "", "typing": true, "rect": Rect2(SIDE * u, y, 72.0 * u, TYPING_H * u)})
		y += TYPING_H * u + GAP * u
	_content_h = maxf(0.0, y - GAP * u)
	_fits = kept  # bubbles that left the stream are forgotten


## One bubble's words fitted to `inner` px: {lines, subs, widest}.
func _fit(b: Dictionary, inner: float, fs: int, sfs: int) -> Dictionary:
	fitted += 1
	var lines: PackedStringArray = Kit.fit(String(b.get("text", "")), fs, inner, 64, Kit.sans()) if String(b.get("text", "")) != "" else PackedStringArray()
	var subs: PackedStringArray = PackedStringArray()
	for s in b.get("sub", []):
		subs.append_array(Kit.fit(String(s), sfs, inner, 8, Kit.sans()))
	var widest: float = 0.0
	for l in lines:
		widest = maxf(widest, Kit.width_of(String(l), fs, Kit.sans()))
	for l in subs:
		widest = maxf(widest, Kit.width_of(String(l), sfs, Kit.sans()))
	return {"lines": lines, "subs": subs, "widest": widest}


## How many bubbles' fits are kept (tests read it).
func fits_kept() -> int:
	return _fits.size()


## The bubble's band: a wide hexagon, its two ends pointed as the faces' cells
## (flat top and bottom, a 60 degree point at each side), never a rounded box.
static func band(r: Rect2, k_max: float = 12.0) -> PackedVector2Array:
	var k: float = minf(minf(r.size.y * 0.5 * 0.57735, r.size.x * 0.25), k_max)
	return PackedVector2Array([Vector2(r.position.x, r.get_center().y), Vector2(r.position.x + k, r.position.y),
		Vector2(r.end.x - k, r.position.y), Vector2(r.end.x, r.get_center().y), Vector2(r.end.x - k, r.end.y), Vector2(r.position.x + k, r.end.y)])


func _band(r: Rect2, fill: Color, stroke: Color) -> void:
	var pts: PackedVector2Array = band(r, PAD * u)
	draw_colored_polygon(pts, fill)
	Kit.outline(self, pts, stroke, maxf(1.0, u))


func font_px() -> int:
	return maxi(16, int(round(FONT * u)))


func chip_size(label: String) -> Vector2:
	var fs: int = maxi(12, int(round(14.0 * u)))
	return Vector2(maxf(76.0 * u, Kit.width_of(label, fs, Kit.sans_bold()) + 40.0 * u), CHIP_H * u)


## The chips laid out in rows within `width`, each row [{chip, x, w}].
func _chip_rows(chips: Array, width: float) -> Array:
	var rows: Array = []
	var row: Array = []
	var x: float = 0.0
	for c in chips:
		var w: float = minf(chip_size(String(c.get("label", ""))).x, width)
		if not row.is_empty() and x + w > width:
			rows.append(row)
			row = []
			x = 0.0
		row.append({"chip": c, "x": x, "w": w})
		x += w + CHIP_GAP * u
	if not row.is_empty():
		rows.append(row)
	return rows


## Where the content's top sits in the room now (newest at the bottom).
func _top() -> float:
	return size.y - _content_h + back


func _clamp() -> void:
	back = clampf(back, 0.0, maxf(0.0, _content_h - size.y))


## The chips' touch rects as drawn now.
func _hits() -> void:
	_chips.clear()
	var top: float = _top()
	for r in _rows:
		if r.get("typing", false):
			continue
		var y: float = top + float(r.chip_top)
		for row in r.chips:
			for item in row:
				_chips.append({"id": String(item.chip.get("id", "")), "live": item.chip.get("live", true) == true,
					"label": String(item.chip.get("label", "")),
					"rect": Rect2(SIDE * u + float(item.x), y, float(item.w), CHIP_H * u),
					"touch": Kit.touch_rect(Rect2(SIDE * u + float(item.x), y, float(item.w), CHIP_H * u))})
			y += (CHIP_H + CHIP_GAP) * u


## The chips as drawn: {id, label, live, rect} (tests read it).
func chips() -> Array[Dictionary]:
	return _chips


## The bubbles as drawn: {id, own, rect} in the room's coordinates.
func bubbles() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var top: float = _top()
	for r in _rows:
		if not r.get("typing", false):
			out.append({"id": r.id, "own": r.own, "fold": r.get("fold", false), "rect": Rect2(r.rect.position + Vector2(0.0, top), r.rect.size), "lines": r.lines})
	return out


func _process(dt: float) -> void:
	if absf(velocity) > 1.0:
		back += velocity * dt
		velocity *= pow(FRICTION, dt)
		var was: float = back
		_clamp()
		if back != was:
			velocity = 0.0
		_hits()
		queue_redraw()
	elif not typing():
		velocity = 0.0
		set_process(false)
	elif _lit_index() != _lit:
		# Answering: a redraw only when the mark's lit hexagon moves on.
		queue_redraw()


func _draw() -> void:
	var top: float = _top()
	var fs: int = font_px()
	var sfs: int = maxi(8, int(round(SUB_FONT * u)))
	for r in _rows:
		var rect: Rect2 = Rect2(r.rect.position + Vector2(0.0, top), r.rect.size)
		if rect.end.y + 200.0 * u < 0.0 or rect.position.y > size.y:
			continue
		if r.get("typing", false):
			_draw_typing(rect)
			continue
		if rect.size.y > 0.0:
			var fill: Color = Color(Kit.ACCENT, 0.16) if r.own else Color(Kit.FACE_ACTIVE, 0.92)
			var stroke: Color = Color(Kit.ACCENT, 0.45) if r.own else Color(Kit.EDGE, 0.35)
			_band(rect, fill, stroke)
			var ty: float = rect.position.y + PAD * u
			for l in r.lines:
				draw_string(Kit.sans(), Vector2(rect.position.x + PAD * u, ty + LINE * u * 0.75), String(l), HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Kit.INK)
				ty += LINE * u
			for l in r.subs:
				draw_string(Kit.sans(), Vector2(rect.position.x + PAD * u, ty + SUB_LINE * u * 0.75), String(l), HORIZONTAL_ALIGNMENT_LEFT, -1, sfs, Kit.MUTED)
				ty += SUB_LINE * u
	var cfs: int = maxi(12, int(round(14.0 * u)))
	for c in _chips:
		var cr: Rect2 = c.rect
		if cr.end.y < 0.0 or cr.position.y > size.y:
			continue
		var pts: PackedVector2Array = HexHandle.shape(cr.get_center(), cr.size.x, cr.size.y)
		if c.live:
			draw_colored_polygon(pts, Kit.HEX_SOLID)
			Kit.outline(self, pts, Kit.ACCENT, maxf(1.0, 1.5 * u))
			Kit.text_centre(self, cr.get_center(), String(c.label), cfs, Kit.HEX_TEXT_DARK, Kit.sans_bold())
		else:
			draw_colored_polygon(pts, Color(Kit.HEX_DIM, Kit.HEX_DIM.a * Kit.HEX_DIM_OPACITY))
			Kit.text_centre(self, cr.get_center(), String(c.label), cfs, Color(Kit.SLATE, 0.6), Kit.sans_bold())


func _lit_index() -> int:
	return int(Clock.now_ms() / 300) % 3


## Three small hexagons, one lit in turn: the mark that Hexy is answering.
func _draw_typing(rect: Rect2) -> void:
	_band(rect, Color(Kit.FACE_ACTIVE, 0.92), Color(Kit.EDGE, 0.35))
	var lit: int = _lit_index()
	_lit = lit
	for i in range(3):
		var c: Vector2 = rect.get_center() + Vector2((float(i) - 1.0) * 16.0 * u, 0.0)
		draw_colored_polygon(HexHandle.shape(c, 10.0 * u, 9.0 * u), Kit.ACCENT if i == lit else Color(Kit.ACCENT, 0.3))


func _gui_input(event: InputEvent) -> void:
	for r: Dictionary in _gestures.feed(event):
		match String(r.kind):
			"tap":
				velocity = 0.0
				for c in _chips:
					# (ly1) the 48 dp target; a release off the chip it was pressed on cancels.
					if (c.touch as Rect2).has_point(r.pos) and (c.touch as Rect2).has_point(Vector2(_gestures.get("_origin"))):
						if c.live:
							_emit("chip", String(c.id))
						break
			"drag", "swipe":
				# (ui1) A sideways swipe on a card's bubble folds it, as the old stream did.
				var fin: bool = String(r.get("phase", "")) == "end" or String(r.kind) == "swipe"
				if fin and String(r.get("axis", "")) == "x" and r.get("delta") is Vector2 and absf((r.delta as Vector2).x) > 80.0 * u:
					var o: Vector2 = Vector2(_gestures.get("_origin"))
					for b in bubbles():
						if (b.rect as Rect2).has_point(o) and b.get("fold", false):
							_emit("drop_folded", String(b.id))
							break
				if String(r.get("axis", "")) == "y":
					var dy: float = (r.step as Vector2).y
					back += dy
					_clamp()
					velocity = 0.0
					if dy != 0.0:
						_fling = dy  # the finger's last move: the release often brings none
					var ended: bool = String(r.get("phase", "")) == "end" or String(r.kind) == "swipe"
					if ended and collapsed and back <= 0.5 and r.get("delta") is Vector2 and (r.delta as Vector2).y < -24.0 * u:
						_emit("chat_open", null)
					if ended:
						velocity = _fling * 60.0  # px per event, at about 60 events a second
						_fling = 0.0
						set_process(true)
					_hits()
					queue_redraw()
			"wheel":
				back += WHEEL_PX * u * (1.0 if String(r.dir) == "down" else -1.0)
				_clamp()
				_hits()
				queue_redraw()
			"pinch":
				_emit("pinch", String(r.dir))
	accept_event()


func _emit(kind: String, arg: Variant) -> void:
	if on_gesture.is_valid():
		on_gesture.call(kind, arg)
