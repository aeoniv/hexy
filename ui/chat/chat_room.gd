extends Control
## (ch2, hm1) THE CHAT'S LINES (screen_model chat_view), floating over the
## field: no sheet, no divider, no handle (D120, D121).
##   floating  (the default) the last LINES_SHOWN lines over the lower third of
##             the field, newest at the bottom; a line fades out FADE_MS after
##             the next one arrives, unless it carries a live chip
##   history   (open) every line as a scrolling list over the field; a drag
##             scrolls and a flick goes on with inertia; a drag down at the
##             oldest line or a tap off the lines lowers it ("chat_close")
## Each line a plain rounded rectangle (radius RADIUS dp), its fill 12% of the
## line's colour, a 0.5 dp outline in that colour, 14 sp type: yours on the
## right (the accent), Hexy's on the left (the edge blue), the other person's
## on the left (gold) with the sender's name under it (mc1). A Hexy line's
## chips sit under it as small pills, CHIP_H dp high; a chip no longer
## possible is drawn dim and does nothing. While Hexy answers, three small
## dots, one lit in turn, sit under the last line. The room holds no app
## state: a chip goes to on_gesture ("chip", id), a pinch to ("pinch", dir).

const Kit = preload("res://ui/kit.gd")
const Gestures = preload("res://ui/gestures.gd")

## The screen's debug hit table follows scrolling and fading as well as ticks.
signal hits_changed
## (f5) Emitted with the debug line only when a whole bubble was drawn in view.
signal bubble_drawn(line: String)

## CSS px at u = 1: the type, the line's padding, its widest share, the gaps.
const FONT: float = 14.0
const SUB_FONT: float = 11.0
const LINE: float = 19.0
const SUB_LINE: float = 15.0
const PAD: float = 10.0
const PAD_V: float = 7.0
const RADIUS: float = 10.0
const SIDE: float = 12.0
const WIDE: float = 0.78
const GAP: float = 8.0
const CHIP_H: float = 28.0
const CHIP_GAP: float = 6.0
const TYPING_H: float = 24.0
const FILL_A: float = 0.12
const OUTLINE: float = 0.5
## The floating lines: how many, and how long a line stays once the next arrives.
const LINES_SHOWN: int = 3
## (b205a3, owner: "show one line only, the newest") floating, Hexy's own words are one line: the
## newest said line; a card waiting for its answer and a row of chips are not lines and stay.
const SAID_SHOWN: int = 1
const FADE_MS: int = 20000
const FADE_TAIL_MS: int = 1000
## A flick's speed decays by this factor each second.
const FRICTION: float = 0.02
const WHEEL_PX: float = 60.0
## The lines' colours: yours, Hexy's, the other person's.
const ME: Color = Kit.ACCENT
const HEXY: Color = Kit.EDGE
const THEM: Color = Kit.GOLD

var on_gesture: Callable = Callable()
## Floating (true, the default) or the history (false).
var collapsed: bool = true
var u: float = 1.0
var view: Dictionary = {}
## How far the history is scrolled up from its newest line, px.
var back: float = 0.0
var velocity: float = 0.0
## (tests) >= 0: the clock the fades read; else the one clock.
var now_override: int = -1
var _fling: float = 0.0
var _rows: Array[Dictionary] = []
var _fits: Dictionary = {}
var _lit: int = -1
## When each line was first seen (ms on the one clock): the fades' times.
var _seen: Dictionary = {}
var _drawn: Dictionary = {}
## How many lines were fitted since the room was made (tests read it).
var fitted: int = 0
var _content_h: float = 0.0
var _chips: Array[Dictionary] = []
var _gestures = Gestures.new()
## The next time a fade changes what is drawn (ms, -1 none).
var _fade_due: int = -1


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	clip_contents = true
	set_process(false)


func _now() -> int:
	return now_override if now_override >= 0 else Clock.now_ms()


func show_view(p_view: Dictionary, unit: float) -> void:
	var grew: bool = (p_view.get("bubbles", []) as Array).size() != (view.get("bubbles", []) as Array).size()
	var heard: bool = false
	view = p_view
	u = unit
	var now: int = _now()
	var ids: Dictionary = {}
	for b in view.get("bubbles", []):
		if b is Dictionary:
			var id: String = String(b.get("id", ""))
			ids[id] = true
			if not _seen.has(id):
				_seen[id] = now
				heard = heard or bool(b.get("them", false))
	for id in _seen.keys():
		if not ids.has(id):
			_seen.erase(id)
	_layout()
	if heard or (grew and back < 4.0 * u):
		back = 0.0  # at the newest line: a new line keeps it in view
	_clamp()
	_hits()
	_wake()
	queue_redraw()


func typing() -> bool:
	return bool(view.get("typing", false))


## A line's alpha now (1 shown, 0 gone): floating, a line fades out FADE_MS
## after the next one arrives unless it holds a live chip; the history shows all.
func line_alpha(idx: int, bubbles: Array, now: int) -> float:
	if not collapsed or idx + 1 >= bubbles.size():
		return 1.0
	var b: Dictionary = bubbles[idx]
	for c in b.get("chips", []):
		if c is Dictionary and c.get("live", true) == true:
			return 1.0
	var next_at: int = int(_seen.get(String((bubbles[idx + 1] as Dictionary).get("id", "")), now))
	var left: int = next_at + FADE_MS - now
	return clampf(float(left) / float(FADE_TAIL_MS), 0.0, 1.0)


## The lines shown now: [{bubble, alpha}], floating the last LINES_SHOWN not
## faded, the history every one.
func shown() -> Array[Dictionary]:
	var all: Array = (view.get("bubbles", []) as Array).filter(func(b): return b is Dictionary)
	var now: int = _now()
	var out: Array[Dictionary] = []
	for i in range(all.size()):
		var a: float = line_alpha(i, all, now)
		if a > 0.0:
			out.append({"bubble": all[i], "alpha": a})
	if collapsed:
		out = _one_said(out)
	if collapsed and out.size() > LINES_SHOWN:
		out = out.slice(out.size() - LINES_SHOWN)
	return out


## The newest SAID_SHOWN plain Hexy lines kept (newest = the latest to arrive, then the latest in
## order; not a card, not a chip row, not a person's line), the others dropped.
func _one_said(items: Array[Dictionary]) -> Array[Dictionary]:
	var plain_at: Array = []  # [arrived ms, index]
	for i in range(items.size()):
		var b: Dictionary = items[i].bubble
		if String(b.get("side", "")) == "hexy" and not bool(b.get("them", false)) and String(b.get("text", "")) != "" 				and not bool(b.get("fold", false)) and not String(b.get("id", "")).begins_with("card:"):
			plain_at.append([int(_seen.get(String(b.get("id", "")), 0)), i])
	if plain_at.size() <= SAID_SHOWN:
		return items
	plain_at.sort_custom(func(x, y): return x[0] > y[0] or (x[0] == y[0] and x[1] > y[1]))
	var drop: Dictionary = {}
	for k in range(SAID_SHOWN, plain_at.size()):
		drop[int(plain_at[k][1])] = true
	var out: Array[Dictionary] = []
	for i in range(items.size()):
		if not drop.has(i):
			out.append(items[i])
	return out


## The lines' rects from the top of the content, at the room's width.
func _layout() -> void:
	_rows.clear()
	var kept: Dictionary = {}
	var y: float = 0.0
	var fs: int = font_px()
	var sfs: int = maxi(8, int(round(SUB_FONT * u)))
	var max_w: float = maxf(40.0, size.x * WIDE)
	for item: Dictionary in shown():
		var b: Dictionary = item.bubble
		var own: bool = String(b.get("side", "")) == "me"
		var inner: float = max_w - 2.0 * PAD * u
		# The fitted words are kept per line (its id, words and width): only a
		# new line, a changed one or a new width is fitted again.
		var key: String = "%s|%s|%s|%d" % [String(b.get("id", "")), String(b.get("text", "")), str(b.get("sub", [])), int(inner)]
		var fit: Dictionary = _fits.get(key, {})
		if fit.is_empty():
			fit = _fit(b, inner, fs, sfs)
			_fits[key] = fit
		kept[key] = fit
		var lines: PackedStringArray = fit.lines
		var subs: PackedStringArray = fit.subs
		var text_h: float = float(lines.size()) * LINE * u + float(subs.size()) * SUB_LINE * u
		var w: float = minf(max_w, float(fit.widest) + 2.0 * PAD * u)
		var h: float = text_h + (2.0 * PAD_V * u if text_h > 0.0 else 0.0)
		var chips: Array = b.get("chips", []) if not own else []
		var chip_rows: Array = _chip_rows(chips, max_w)
		var chips_h: float = float(chip_rows.size()) * (CHIP_H + CHIP_GAP) * u
		var x: float = size.x - SIDE * u - w if own else SIDE * u
		var colour: Color = ME if own else (THEM if b.get("them") == true else HEXY)
		_rows.append({"id": String(b.get("id", "")), "text": String(b.get("text", "")), "own": own, "them": b.get("them") == true, "fold": b.get("fold") == true,
			"rect": Rect2(x, y, w, h), "lines": lines, "subs": subs, "colour": colour, "alpha": float(item.alpha),
			"chips": chip_rows, "chip_top": y + h + (CHIP_GAP * u if h > 0.0 else 0.0), "guide": String(b.get("guide", "")),
			"card": bool(b.get("field", false)) or b.get("fold") == true, "field": bool(b.get("field", false)), "live": chips.any(func(c): return c is Dictionary and c.get("live", true) == true)})
		y += h + chips_h + (CHIP_GAP * u if h > 0.0 and chips_h > 0.0 else 0.0) + GAP * u
	if typing():
		_rows.append({"id": "", "typing": true, "rect": Rect2(SIDE * u, y, 52.0 * u, TYPING_H * u)})
		y += TYPING_H * u + GAP * u
	_content_h = maxf(0.0, y - GAP * u)
	_fits = kept  # lines that left are forgotten
	_whole_lines()


## (gd2, owner's shot of Teach: "a Hexy near: you are Field..." cut at its top) FLOATING,
## A LINE IS SHOWN WHOLE OR NOT AT ALL: while the lines are taller than the room, one
## line goes -- the oldest with nothing to touch first, then the oldest that is not a
## card (a card waits for its answer: Allow all, a name; chips of the moment with no
## words go here too), then a card that asks no word (the entry is the asking card's
## field), last the oldest. The newest to arrive of the lines with words and the cards
## always stays whole. The history scrolls, so it keeps every line.
func _whole_lines() -> void:
	if not collapsed or size.y <= 0.0:
		return
	while _content_h > size.y + 0.5 and _rows.size() > 1:
		var all: Array = range(_rows.size()).filter(func(i): return not bool(_rows[i].get("typing", false)))
		var card: Callable = func(i): return bool(_rows[i].get("card", false))
		# The line kept whole: the newest to arrive of the lines with words and the cards
		# (a card asking a word first on a tie, then the lower one).
		var keep: int = -1
		var best: Array = []
		for i in all:
			if not card.call(i) and String(_rows[i].get("text", "")) == "":
				continue
			# (b186) the card asking a word (its field is the entry) outranks a newer plain line: a
			# refused Save's reason (also on its card) must not push the name card and its Save out
			var waits: int = 1 if bool(_rows[i].get("field", false)) else 0
			var rank: Array = [waits, int(_seen.get(String(_rows[i].get("id", "")), 0)), 1 if bool(_rows[i].get("field", false)) else 0, i]
			if best.is_empty() or rank > best:
				best = rank
				keep = i
		var rest: Array = all.filter(func(i): return i != keep)
		var pick: Array = rest.filter(func(i): return not card.call(i) and not bool(_rows[i].get("live", false)))
		if pick.is_empty():
			pick = rest.filter(func(i): return not card.call(i))
		if pick.is_empty():
			pick = rest.filter(func(i): return card.call(i) and not bool(_rows[i].get("field", false)))
		if pick.is_empty():
			pick = rest
		if pick.is_empty() or rest.size() == all.size() and all.size() <= 1:
			return
		_drop_row(int(pick[0]))


## Takes row k out of the floating lines, the rows under it moved up into its place.
func _drop_row(k: int) -> void:
	var top: float = float((_rows[k].rect as Rect2).position.y)
	var gone: float = (float((_rows[k + 1].rect as Rect2).position.y) - top) if k + 1 < _rows.size() else (_content_h - top + (GAP * u if k > 0 else 0.0))
	_rows.remove_at(k)
	for i in range(k, _rows.size()):
		var r: Dictionary = _rows[i]
		var rr: Rect2 = r.rect
		r["rect"] = Rect2(rr.position - Vector2(0.0, gone), rr.size)
		if r.has("chip_top"):
			r["chip_top"] = float(r.chip_top) - gone
	_content_h = maxf(0.0, _content_h - gone)


## A bubble's text in rows: a newline in the text starts a new row (Kit.fit
## splits on spaces only, so a break inside a word was drawn as no break).
static func fit_text(text: String, fs: int, inner: float) -> PackedStringArray:
	var rows: PackedStringArray = PackedStringArray()
	for part: String in text.split("\n", false):
		rows.append_array(Kit.fit(part, fs, inner, 64 - rows.size(), Kit.sans()))
		if rows.size() >= 64:
			break
	return rows


## One line's words fitted to `inner` px: {lines, subs, widest}.
func _fit(b: Dictionary, inner: float, fs: int, sfs: int) -> Dictionary:
	fitted += 1
	var lines: PackedStringArray = fit_text(String(b.get("text", "")), fs, inner)
	var subs: PackedStringArray = PackedStringArray()
	for s in b.get("sub", []):
		subs.append_array(Kit.fit(String(s), sfs, inner, 8, Kit.sans()))
	var widest: float = 0.0
	for l in lines:
		widest = maxf(widest, Kit.width_of(String(l), fs, Kit.sans()))
	for l in subs:
		widest = maxf(widest, Kit.width_of(String(l), sfs, Kit.sans()))
	return {"lines": lines, "subs": subs, "widest": widest}


## How many lines' fits are kept (tests read it).
func fits_kept() -> int:
	return _fits.size()


## A rounded rectangle's outline points (corner radius `r`), closed.
static func rounded(rect: Rect2, r: float, steps: int = 4) -> PackedVector2Array:
	var rr: float = minf(r, minf(rect.size.x, rect.size.y) / 2.0)
	var pts: PackedVector2Array = PackedVector2Array()
	var corners: Array[Vector2] = [Vector2(rect.end.x - rr, rect.position.y + rr), Vector2(rect.end.x - rr, rect.end.y - rr),
		Vector2(rect.position.x + rr, rect.end.y - rr), Vector2(rect.position.x + rr, rect.position.y + rr)]
	for k in range(4):
		var a0: float = -PI / 2.0 + PI / 2.0 * float(k)
		for j in range(steps + 1):
			var q: Vector2 = corners[k] + Vector2.from_angle(a0 + PI / 2.0 * float(j) / float(steps)) * rr
			if pts.is_empty() or pts[pts.size() - 1].distance_to(q) > 0.01:
				pts.append(q)
	if pts.size() > 1 and pts[0].distance_to(pts[pts.size() - 1]) <= 0.01:
		pts.remove_at(pts.size() - 1)
	return pts


## A plain rounded line: FILL_A of its colour inside, OUTLINE dp of it around.
func draw_line_box(rect: Rect2, colour: Color, alpha: float, radius_px: float) -> void:
	if rect.size.x < 1.0 or rect.size.y < 1.0:
		return
	var pts: PackedVector2Array = rounded(rect, radius_px)
	draw_colored_polygon(pts, Color(colour, FILL_A * alpha))
	var closed: PackedVector2Array = pts.duplicate()
	closed.append(pts[0])
	draw_polyline(closed, Color(colour, 0.85 * alpha), maxf(0.5, OUTLINE * u), true)


func font_px() -> int:
	return maxi(12, int(round(FONT * u)))


func chip_size(label: String) -> Vector2:
	var fs: int = maxi(11, int(round(12.0 * u)))
	return Vector2(maxf(48.0 * u, Kit.width_of(label, fs, Kit.sans()) + 24.0 * u), CHIP_H * u)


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
	back = clampf(back, 0.0, maxf(0.0, _content_h - size.y)) if not collapsed else 0.0


## The chips' touch rects as drawn now (48 dp targets around 28 dp pills).
func _hits() -> void:
	_chips.clear()
	var top: float = _top()
	for r in _rows:
		if r.get("typing", false):
			continue
		var y: float = top + float(r.chip_top)
		for row in r.chips:
			for item in row:
				var rect: Rect2 = Rect2(SIDE * u + float(item.x), y, float(item.w), CHIP_H * u)
				_chips.append({"id": String(item.chip.get("id", "")), "live": item.chip.get("live", true) == true,
					"label": String(item.chip.get("label", "")), "rect": rect, "touch": Kit.touch_rect(rect)})
			y += (CHIP_H + CHIP_GAP) * u
	hits_changed.emit()


## The chips as drawn: {id, label, live, rect, touch} (tests read it).
func chips() -> Array[Dictionary]:
	return _chips


## The lines as drawn: {id, own, them, fold, rect, lines, alpha} in the room's coordinates.
func bubbles() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var top: float = _top()
	for r in _rows:
		if not r.get("typing", false):
			out.append({"id": r.id, "own": r.own, "them": r.them, "fold": r.get("fold", false),
				"rect": Rect2(r.rect.position + Vector2(0.0, top), r.rect.size), "lines": r.lines, "alpha": r.alpha})
	return out


## (hm1) Floating, the room takes a touch only on a line or a chip: the field
## under it keeps every other touch. The history takes all.
func _has_point(p: Vector2) -> bool:
	if not Rect2(Vector2.ZERO, size).has_point(p):
		return false
	if not collapsed:
		return true
	for c in _chips:
		if (c.touch as Rect2).has_point(p):
			return true
	for b in bubbles():
		if (b.rect as Rect2).has_point(p):
			return true
	return false


## The next fade's time, and the process that waits for it.
func _wake() -> void:
	_fade_due = -1
	if collapsed:
		var all: Array = (view.get("bubbles", []) as Array).filter(func(b): return b is Dictionary)
		var now: int = _now()
		for i in range(all.size()):
			var a: float = line_alpha(i, all, now)
			if a <= 0.0:
				continue
			var live: bool = false
			for c in (all[i] as Dictionary).get("chips", []):
				live = live or (c is Dictionary and c.get("live", true) == true)
			if i + 1 < all.size() and not live:
				var end_at: int = int(_seen.get(String((all[i + 1] as Dictionary).get("id", "")), now)) + FADE_MS
				var due: int = end_at - FADE_TAIL_MS if now < end_at - FADE_TAIL_MS else now + 100
				_fade_due = due if _fade_due < 0 else mini(_fade_due, due)
	set_process(typing() or absf(velocity) > 1.0 or _fade_due >= 0)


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
		return
	velocity = 0.0
	if _fade_due >= 0 and _now() >= _fade_due:
		_layout()
		_hits()
		_wake()
		queue_redraw()
		return
	if typing() and _lit_index() != _lit:
		queue_redraw()  # answering: a redraw only when the lit dot moves on
	elif not typing() and _fade_due < 0:
		set_process(false)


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
		var a: float = float(r.alpha)
		if rect.size.y > 0.0:
			draw_line_box(rect, r.colour, a, RADIUS * u)
			var ty: float = rect.position.y + PAD_V * u
			for l in r.lines:
				draw_string(Kit.sans(), Vector2(rect.position.x + PAD * u, ty + LINE * u * 0.75), String(l), HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(Kit.INK, a))
				ty += LINE * u
			for l in r.subs:
				draw_string(Kit.sans(), Vector2(rect.position.x + PAD * u, ty + SUB_LINE * u * 0.75), String(l), HORIZONTAL_ALIGNMENT_LEFT, -1, sfs, Color(Kit.MUTED, a))
				ty += SUB_LINE * u
			_note_drawn(r, rect)
			_note_guide(r, rect)
	var cfs: int = maxi(11, int(round(12.0 * u)))
	for c in _chips:
		var cr: Rect2 = c.rect
		if cr.end.y < 0.0 or cr.position.y > size.y:
			continue
		var col: Color = HEXY if c.live else Kit.GREY
		draw_line_box(cr, col, 1.0 if c.live else 0.45, cr.size.y / 2.0)
		Kit.text_centre(self, cr.get_center(), String(c.label), cfs, Color(Kit.INK, 0.95) if c.live else Color(Kit.SLATE, 0.5), Kit.sans())


## (f5) The proof belongs to the drawer, after the words and sender were drawn.
## Clipped, faded, hidden and chip-only rows cannot claim to have been seen.
func _note_drawn(row: Dictionary, rect: Rect2) -> void:
	if not OS.is_debug_build() or _drawn.has(row.id) or String(row.text) == "" or float(row.alpha) < 1.0:
		return
	if not is_visible_in_tree() or not Rect2(Vector2.ZERO, size).encloses(rect):
		return
	if not get_viewport_rect().encloses(get_global_transform_with_canvas() * rect):
		return
	_drawn[row.id] = true
	var line: String = "hexy drawn: bubble %s %s" % ["right" if row.own else "left", String(row.text).replace("\n", " ").replace("\r", " ")]
	print(line)
	bubble_drawn.emit(line)


## (gd1) A face's guide line (03 / 04, screen_model _guide_bubble): "hexy drawn: <face> line
## <phase>" and one "hexy drawn: chip <label>" per chip, when the phase shown changes.
var _guide_told: String = ""


func _note_guide(row: Dictionary, rect: Rect2) -> void:
	var g: String = String(row.get("guide", ""))
	if not OS.is_debug_build() or g == "" or g == _guide_told or float(row.alpha) < 1.0:
		return
	if not is_visible_in_tree() or not Rect2(Vector2.ZERO, size).encloses(rect):
		return
	_guide_told = g
	print("hexy drawn: %s" % g)
	for chip_row in row.chips:
		for item in chip_row:
			print("hexy drawn: chip %s" % String(item.chip.get("label", "")).to_lower())


func _lit_index() -> int:
	return int(Clock.now_ms() / 300) % 3


## Three small dots, one lit in turn: Hexy is answering.
func _draw_typing(rect: Rect2) -> void:
	draw_line_box(rect, HEXY, 1.0, RADIUS * u)
	var lit: int = _lit_index()
	_lit = lit
	for i in range(3):
		var c: Vector2 = rect.get_center() + Vector2((float(i) - 1.0) * 10.0 * u, 0.0)
		draw_circle(c, 2.5 * u, HEXY if i == lit else Color(HEXY, 0.3))


## A real empty point for the debug hit table's chat_lower handle. Leave a
## margin around text and touch boxes for the table's rounded coordinates.
func lower_point() -> Vector2:
	if collapsed:
		return Vector2.INF
	var occupied: Array = bubbles().map(func(b): return b.rect)
	occupied.append_array(_chips.map(func(c): return c.touch))
	var gap: float = maxf(4.0, 4.0 * u)
	for y in range(int(gap), int(size.y - gap), int(gap * 2.0)):
		for x in range(int(gap), int(size.x - gap), int(gap * 2.0)):
			var p := Vector2(x, y)
			if not occupied.any(func(r): return (r as Rect2).grow(2.0).has_point(p)):
				return p
	return Vector2.INF


func _gui_input(event: InputEvent) -> void:
	for r: Dictionary in _gestures.feed(event):
		match String(r.kind):
			"tap":
				velocity = 0.0
				var hit: bool = false
				for c in _chips:
					# (ly1) the 48 dp target; a release off the chip it was pressed on cancels.
					if (c.touch as Rect2).has_point(r.pos) and (c.touch as Rect2).has_point(Vector2(_gestures.get("_origin"))):
						hit = true
						if c.live:
							_emit("chip", String(c.id))
						break
				if not hit and not collapsed and not bubbles().any(func(b): return (b.rect as Rect2).has_point(r.pos)):
					_emit("chat_close", null)  # (hm1) a tap off the lines lowers the history
			"drag", "swipe":
				# (ui1) A sideways swipe on a card's line folds it.
				var fin: bool = String(r.get("phase", "")) == "end" or String(r.kind) == "swipe"
				if fin and String(r.get("axis", "")) == "x" and r.get("delta") is Vector2 and absf((r.delta as Vector2).x) > 80.0 * u:
					var o: Vector2 = Vector2(_gestures.get("_origin"))
					for b in bubbles():
						if (b.rect as Rect2).has_point(o) and b.get("fold", false):
							_emit("drop_folded", String(b.id))
							break
				if String(r.get("axis", "")) == "y" and not collapsed:
					var dy: float = (r.step as Vector2).y
					var at_oldest: bool = back >= maxf(0.0, _content_h - size.y) - 0.5
					if fin and at_oldest and r.get("delta") is Vector2 and (r.delta as Vector2).y > 48.0 * u:
						_emit("chat_close", null)  # (hm1) a drag down at the oldest line lowers it
						continue
					back += dy
					_clamp()
					velocity = 0.0
					if dy != 0.0:
						_fling = dy  # the finger's last move: the release often brings none
					if fin:
						velocity = _fling * 60.0  # px per event, at about 60 events a second
						_fling = 0.0
						set_process(true)
					_hits()
					queue_redraw()
			"wheel":
				if not collapsed:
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
