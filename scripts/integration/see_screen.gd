extends Control
## THE SCREEN — Phase 12, M2 revised. One flat surface, everything on it, always.
##
## THIS FILE REPLACES A NAVIGATION IDEA WITH A SURFACE. M1 built modes: five
## screens, one at a time, a bar to move between them. The owner used it on the
## Fold and ruled it out in one sentence — "we don't want any nested buttons,
## everything visible" — because a mode bar is a button that hides other buttons,
## which is the thing he banned on 2026-08-23 and which M1 reintroduced while
## trying to tidy up. `mode_shell.gd` and `mode_bar.gd` were kept unmounted for
## two phases in case screens came back; they did not, and both are deleted.
##
## WHAT IS ON THE GLASS, TOP TO BOTTOM, AT ALL TIMES:
##
##   the camera preview        the room, live, with the reticle drawn ON it
##   the status line         `finding bottle - 2:14 - [ stop ]`, while armed
##   the chip grid           behind `[ inventory ]`, expanding IN PLACE. Tap
##                           `bottle` -> the find arms and the grid folds. No
##                           voice, no "find what?", no text field. Sixteen
##                           common things and `[ more ]` for the other
##                           sixty-four, still on the same screen.
##
## ...and ABOVE it, the bar's six doors — VISION, AUDIO, VIDEO, CLOCK, PEERS,
## SETUP. This surface used to draw six buttons of its own there, which is why
## the grouped bar was invisible on the Fold in chirp22: the app built a
## `ControlBar`, logged it, and then mounted THIS row over it. One row now, and
## it belongs to `control_bar.gd`.
##
## ...and under all of it, unchanged, the transcript folded to three lines.
##
## WHY THE CHIPS ARE THE POINT. The Fold's log over twenty minutes: the
## recognizer opened twelve times and transcribed the user ZERO times. FIND's
## only road was "press FIND, hear 'find what?', say a word" — three steps, the
## last of which never worked. A chip is one thumb on a word that is already on
## the screen. **Nothing in this app may depend on the ear again**, and `[ say
## it ]` is the whole of the ear's remaining claim: one optional chip, whose
## failure costs a person nothing but the tap.
##
## THIS FILE COMMANDS NOTHING. It emits; main.gd acts. There is not one node
## reference in it to a sense, a seam or a plugin — the same bargain the turn
## machine and the mode shell make, for the same reason.

## A chip was tapped. `klass` is a real COCO class, so main.gd can arm a find
## with it and never has to guess what a word meant.
signal find_picked(klass: String)
## The stop on the status line. It is the last press this surface still owns:
## `[ look ]`, `[ say it ]` and `[ panel ]` went to the bar's doors in chirp22.
signal stop_asked()
## PHASE 12 M2c PUT TALK AND THE RADAR BACK ON THE GLASS after M2 had read "the
## ear is deaf" as licence to remove the button. They are still on the glass and
## they are still holds — they are the BAR's now (AUDIO/TALK, PEERS/RADAR), one
## row up, because chirp22 found this surface and the bar were two rows of
## controls and only this one was reachable. A demotion is not a deletion and
## neither one is a move.
## `[ more ]` / `[ fewer ]` — recorded because a person opening the full list is
## the app being asked for something it did not offer, which is worth knowing.
signal grid_expanded(open: bool)
## The chip grid was opened or closed. Driven from the bar's VISION/ITEMS action
## now rather than from a button on this surface — see [set_inventory].
signal inventory_toggled(open: bool)

const Finder = preload("res://scripts/logic/brain/finder.gd")

## A thumb, not a cursor.
const CHIP_H := 74.0
const PAD := 8.0
const SIZE_LABEL := 19
const SIZE_CHIP := 17
const SIZE_STATUS := 17

## How many chips fit across. Four at 720 px leaves a real target either side of
## a thumb; the grid wraps, so the number is a shape decision and not a limit.
const COLUMNS := 4

const BG := Color(0.05, 0.08, 0.09, 0.92)
const EDGE := Color(0.30, 0.52, 0.48, 0.35)
const DIM := Color(0.58, 0.66, 0.64)
const LIT := Color(0.92, 0.97, 0.95)
## The chip of the thing being looked for right now. One filled slab, for the
## same reason the mode bar's active button had one: "which of sixteen" has to be
## readable at arm's length, and a brightness difference is not.
const ARMED_BG := Color(0.12, 0.26, 0.23, 1.0)

## The labels this surface still owns. The rule that produced them — a label
## names what pressing it will DO, and a hold says that it is a hold — moved to
## `control_bar.gd` with the buttons it was written for.
const LABEL_STOP := "[ stop ]"
const LABEL_MORE := "[ more ]"
const LABEL_FEWER := "[ fewer ]"
## What the status line says when nothing is being looked for. It is not blank:
## a line that vanished would make "nothing is happening" and "the app is broken"
## look the same, which is the whole complaint this revision answers.
const STATUS_IDLE := "tap a thing to find it"
const STATUS_FINDING := "finding %s  ·  %s"


## HOW TALL THIS SCREEN ACTUALLY IS, computed from what is on it.
##
## PHASE 12 M2b. The transcript rendered BEHIND the chip grid on the Fold —
## `16:53 find: camera -> face` sitting underneath the chips — because everything
## stacked above this surface was told its height by
## `get_combined_minimum_size()`, asked at construction, before the grid had ever
## been laid out. A container that has not been laid out reports the size of
## nothing, and every row above it was placed against that nothing.
##
## So the screen says how tall it is from its OWN content, arithmetic that is
## true before any layout has happened and stays true after: a status row, as
## many chip rows as the visible chips need, the `[ more ]` button, the three
## big buttons, and the padding between them. It is a static function of one
## integer so the number a test checks is the number the screen uses.
static func height_for(chips: int) -> float:
	# ZERO CHIPS IS THE RESTING SHAPE — the grid and its `[ more ]` are behind
	# `[ inventory ]` and take no room at all until somebody asks for them.
	var body := 0.0
	if chips > 0:
		var rows: int = int(ceil(float(chips) / float(COLUMNS)))
		body = float(rows) * CHIP_H + float(rows - 1) * PAD  # the grid
		body += PAD + CHIP_H                                 # and its [ more ]
		body += PAD
	# Status row, whatever the grid needs, and the panel's own margins. The two
	# rows of buttons that used to be in this number are the BAR's now, and
	# `_stack_rows` adds `bar.total_height()` on top of this — counting them here
	# as well is how the transcript ends up floating a bar's height too high.
	#
	# THIS BAND IS VISION'S TRAY (owner, 2026-09-01). The status line and the
	# chip grid are on the glass exactly while VISION's tray is open, and
	# main.gd stacks against 0 for them the rest of the time — which is how
	# `tap a thing to find it` stopped floating below every control in the app
	# with nothing beside it to tap.
	return SIZE_STATUS + PAD + body + PAD * 2.0


## THE CLOCK ON THE STATUS LINE, as a pure function of a number of seconds, so
## the wording is asserted with no timer anywhere. `2:14`, and it counts UP
## because a find has no budget any more — there is nothing to count down to.
static func elapsed_text(seconds: int) -> String:
	var s: int = maxi(0, seconds)
	return "%d:%02d" % [s / 60, s % 60]


## The whole status line. `target` empty means nothing is armed.
static func status_text(target: String, seconds: int) -> String:
	if target == "":
		return STATUS_IDLE
	return STATUS_FINDING % [target, elapsed_text(seconds)]


var _panel: PanelContainer = null
var _status: Label = null
var _stop: Button = null
var _grid: GridContainer = null
var _more: Button = null
var _chips := {}
## Is the grid open at all. Closed at rest since M2c: the chips live behind
## `[ inventory ]`, one labelled button, expanding in place.
var _inventory := false
## Is an ear open right now. Told by main.gd, off the seam, once a frame.
var _expanded := false
var _armed := ""


func _init() -> void:
	name = "SeeScreen"
	set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	grow_horizontal = Control.GROW_DIRECTION_BOTH
	grow_vertical = Control.GROW_DIRECTION_BEGIN
	# Transparent to touch itself; the slab inside is not. A finger that lands on
	# this surface must never also reach the room behind it.
	mouse_filter = Control.MOUSE_FILTER_IGNORE

	_panel = PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.bg_color = BG
	style.border_color = EDGE
	style.border_width_top = 1
	style.set_content_margin_all(PAD)
	_panel.add_theme_stylebox_override("panel", style)
	_panel.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_panel.mouse_filter = Control.MOUSE_FILTER_STOP

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", int(PAD))

	# THE STATUS LINE, and the stop that lives on it. Both are always in the
	# tree; the stop is visible exactly while something is armed, which is the
	# only chrome on this screen that moves without being pressed.
	var status_row := HBoxContainer.new()
	status_row.add_theme_constant_override("separation", int(PAD))
	_status = _label(STATUS_IDLE, DIM, SIZE_STATUS)
	_status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	status_row.add_child(_status)
	_stop = _button(LABEL_STOP, SIZE_CHIP)
	_stop.visible = false
	_stop.pressed.connect(func(): stop_asked.emit())
	status_row.add_child(_stop)
	col.add_child(status_row)

	# THE GRID. Every chip is built once, at start; `[ more ]` only changes what
	# is VISIBLE. Building the other sixty-four on demand would make the first
	# tap of `[ more ]` the slowest thing in the app.
	_grid = GridContainer.new()
	_grid.columns = COLUMNS
	_grid.add_theme_constant_override("h_separation", int(PAD))
	_grid.add_theme_constant_override("v_separation", int(PAD))
	for klass: String in Finder.chip_order():
		var c := _button(klass, SIZE_CHIP)
		c.custom_minimum_size = Vector2(0.0, CHIP_H)
		c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		# CAPTURED BY VALUE, or every chip asks for the last class in the list.
		var mine := klass
		c.pressed.connect(func():
			# TAPPING A CHIP FOLDS THE GRID. The person has said what they are
			# looking for; leaving sixteen more suggestions open over the camera
			# would be the screen arguing with them.
			set_inventory(false)
			find_picked.emit(mine))
		_chips[klass] = c
		_grid.add_child(c)
	col.add_child(_grid)

	_more = _button(LABEL_MORE, SIZE_CHIP)
	_more.pressed.connect(_toggle_more)
	col.add_child(_more)

	# ── THE ROW IS GONE, AND THE DOORS TOOK ITS PLACE (chirp22) ──────────────
	#
	# THIS SCREEN USED TO CARRY ITS OWN SIX BUTTONS — talk, look, inventory, say
	# it, radar, panel — in two rows of three. That is why the grouped bar was
	# invisible on the Fold: the app builds a `ControlBar`, announces it to the
	# log, and then mounts THIS surface, whose row was the one a thumb actually
	# reached. Two bars existed; the wrong one was on the glass.
	#
	# So this surface keeps what only it has — the status line, the stop, and
	# the chip grid — and the six DOORS above it are the bar's, which means
	# there is now exactly one implementation of the row and one place a
	# control can be added. The five that were here are doors or actions under
	# one (talk -> AUDIO/TALK, look -> VISION/LOOK, say it -> VISION/FIND,
	# radar -> PEERS/RADAR, panel -> SETUP/WORKSHOP); the sixth, `[ inventory ]`,
	# became VISION/ITEMS and still toggles this grid through [set_inventory].
	#
	# NOTHING BECAME UNREACHABLE. That is asserted in `screen_smoke`, against
	# the bar's own tables rather than against a list written down here.

	_panel.add_child(col)
	add_child(_panel)
	_apply_expanded()
	_apply_inventory()


# ── what main.gd tells it ────────────────────────────────────────────────────


## THE ONE SYNC. `target` is what is being looked for ("" for nothing) and
## `seconds` is how long it has been. Called every frame; it rebuilds no chrome
## that has not changed, exactly as the control bar's sync does.
func sync(target: String, seconds: int) -> void:
	if _status != null:
		_status.text = status_text(target, seconds)
		_status.add_theme_color_override("font_color", LIT if target != "" else DIM)
	if _stop != null:
		_stop.visible = target != ""
	if _armed == target:
		return
	_armed = target
	for klass: Variant in _chips:
		_light(String(klass), String(klass) == target)


## Which class the screen is showing as armed, or "" — read by the tests and by
## nothing else.
func armed() -> String:
	return _armed


func expanded() -> bool:
	return _expanded


## THE EAR IS OPEN, OR IT IS NOT. Told by main.gd from `ear.ear_open()`, which is
## the seam's own truth about the microphone.
##
## DRIVEN OFF THE EAR AND NOT OFF THE PRESS, deliberately. A button that said
## `listening` because it had been touched — while the microphone had refused to
## open, or the consent line was up, or the recognizer was missing — would be a
## worse lie than the silence it replaced. The label follows the hardware.
## Is the chip grid open. Closed at rest.
func inventory_open() -> bool:
	return _inventory


## OPEN OR CLOSE THE GRID. Public because a chip tap closes it and because
## main.gd may want it shut when a find ends.
func set_inventory(open: bool) -> void:
	if _inventory == open:
		return
	_inventory = open
	_apply_inventory()
	inventory_toggled.emit(open)


## THE GRID AND ITS `[ more ]` ARE ONE THING: both are behind `[ inventory ]`,
## because `[ more ]` with no grid under it would be a button offering to expand
## something that is not there.
func _apply_inventory() -> void:
	if _grid != null:
		_grid.visible = _inventory
	if _more != null:
		_more.visible = _inventory


func stop_showing() -> bool:
	return _stop != null and _stop.visible


func status_line() -> String:
	return "" if _status == null else _status.text


func chip(klass: String) -> Button:
	return _chips.get(klass, null)


## The chips a person can actually see right now. The test walks this rather than
## trusting the flag: a `[ more ]` that flipped a boolean and hid nothing would
## pass every assertion about the boolean.
func visible_chips() -> Array:
	var out: Array = []
	for klass: String in Finder.chip_order():
		var c: Button = _chips.get(klass, null)
		if c != null and c.visible:
			out.append(klass)
	return out


## How tall it is RIGHT NOW — taller once `[ more ]` is open, because the grid
## really is bigger. main.gd asks on every expansion so the rows above move with
## it rather than being overlapped by it.
func screen_height() -> float:
	return height_for(visible_chips().size() if _inventory else 0)


func more_label() -> String:
	return "" if _more == null else _more.text


func _toggle_more() -> void:
	_expanded = not _expanded
	_apply_expanded()
	grid_expanded.emit(_expanded)


## THE EXPANSION IS IN PLACE. The other sixty-four appear in the same grid, on
## the same screen, under the same thumb — nothing is pushed behind a navigation
## step, which is the whole of the ruling this file was rewritten under.
func _apply_expanded() -> void:
	var order: Array = Finder.chip_order()
	var shown: int = order.size() if _expanded else Finder.common_count()
	for i in order.size():
		var c: Button = _chips.get(String(order[i]), null)
		if c != null:
			c.visible = i < shown
	if _more != null:
		_more.text = LABEL_FEWER if _expanded else LABEL_MORE


func _light(klass: String, on: bool) -> void:
	var b: Button = _chips.get(klass, null)
	if b == null:
		return
	b.add_theme_color_override("font_color", LIT if on else DIM)
	var style := StyleBoxFlat.new()
	style.bg_color = ARMED_BG if on else Color(0, 0, 0, 0)
	style.border_color = EDGE if on else Color(0, 0, 0, 0)
	style.set_border_width_all(1 if on else 0)
	style.set_corner_radius_all(6)
	style.set_content_margin_all(int(PAD))
	b.add_theme_stylebox_override("normal", style)


func _label(text: String, col: Color, size: int) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", col)
	l.autowrap_mode = TextServer.AUTOWRAP_OFF
	return l


func _button(text: String, size: int) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_size_override("font_size", size)
	b.add_theme_color_override("font_color", DIM)
	b.add_theme_color_override("font_pressed_color", LIT)
	b.add_theme_color_override("font_hover_color", LIT)
	return b
