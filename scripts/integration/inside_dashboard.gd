extends CanvasLayer
## THE INSIDE — v8 step 4, and the one law it exists to enforce.
##
##   > If a value is not on the dashboard, the character may not use it.
##
## `[ inside ]` at the centre of the ring used to open the fourteen-section
## developer workshop. That panel is a FACTORY BENCH: it prints backends, fault
## strings, window counts, probe qualities and thirty-odd controls, and the one
## question it cannot answer is the only question this glass is for — WHAT DOES
## THE CREATURE KNOW RIGHT NOW. So `[ inside ]` opens this instead, and the
## workshop stays exactly where it was, reachable from the classic surface's
## SETUP tray and from nowhere else.
##
## ── WHAT A ROW IS FOR ───────────────────────────────────────────────────────
##
## Every value that reaches `scripts/creature/creature.gd` and changes what the
## character does has a row here, and [CREATURE_READS] is that claim written
## down as a table rather than as a paragraph — `tests/inside_dashboard_smoke.gd`
## walks it and fails if any value maps to a row that does not exist. The table
## is read off `scripts/organs/creature_organ.gd`, which is the ONLY thing in
## this app that feeds the creature:
##
##   • the six needs themselves        (`creature.character()` fullness)
##   • the accelerometer's magnitude   (`ambient.sample`, arg 1) — MOTION
##   • whether the app is on screen    (`ambient.sample`, arg 2) — MOTION, and
##     it rides in the motion row because it is the second half of one reading:
##     ambient evidence is "how the phone was carried", and carried-while-dark
##     and carried-while-watched are the same sample seen twice.
##   • a sentence heard                (`heard()` <- `ear.heard`)    — AUDIO
##   • a find that landed              (`found()` <- `world`)        — VISION
##   • a meeting                       (`met()` <- `presence`)       — RADAR
##   • the clock                       (`_creature_now_ms`)          — CLOCK
##
## PLACE has a row and the creature reads nothing from it. That is not a
## contradiction of the law — the law is one-directional. Six organs are six
## rows because the ring has six petals; an organ with nothing behind it says so
## in plain words rather than being left off.
##
## ── WHAT THIS FILE DOES NOT DO ──────────────────────────────────────────────
##
## It reads NOTHING. Not a sensor, not a file, not a clock. `refresh()` is
## handed a dictionary and `scripts/shell/oracle_wiring.gd` is the only thing
## that builds one — the same seam `workshop.refresh()` and `workshop_wiring`
## already stand on, and the reason the whole of this glass is drivable in a
## headless test with no shell, no phone and no permission.
##
## ── THE ONE GESTURE ─────────────────────────────────────────────────────────
##
## Tap. The back control, and the four consent switches, are Buttons; there is
## no swipe, no drag, no pinch and no long press anywhere in this file. Android's
## own back closes it too (`NOTIFICATION_WM_GO_BACK_REQUEST`), by the same
## argument `ask_sheet.gd` makes for its slabs: a full-glass panel that the
## system back quits the app out from under is a panel with a trapdoor in it.

## ── THE LAYER ───────────────────────────────────────────────────────────────
## The map lives in `scripts/ui/overlay_stack.gd`: 15 the bar, 16 the dial, 17
## the oracle surface, 18 the ask sheet, 20 the workshop. NINETEEN is above the
## ask sheet — this panel is full-glass and modal, and a sheet drawn over it
## would be a control on top of a surface that already covers everything — and
## below the workshop, which is the one thing in this app nothing may cover.
const LAYER := 19

## HOW OFTEN THE GLASS IS REDRAWN. The step's own number. Fast enough that a
## bar visibly moves while somebody watches it and a peer arriving is seen
## rather than waited for; slow enough that four reads a second of state
## somebody else was keeping anyway costs nothing.
const REFRESH_MS := 250

## ── THE COLOURS, AND THEY ARE THE SURFACE'S OWN ─────────────────────────────
## Same values as `oracle_surface.gd`, restated rather than imported: a preload
## of that file from this one is a cycle (the wiring builds both, and the
## surface would then carry a panel it never opens). Two constants that must
## not drift are pinned equal by the suite instead.
const BG := Color(0.04, 0.07, 0.08, 1.0)
const EDGE_COL := Color(0.30, 0.52, 0.48, 0.55)
const DIM := Color(0.58, 0.66, 0.64)
const LIT := Color(0.92, 0.97, 0.95)

const EDGE := 24.0
const ROW_FONT := 17.0
const HEAD_FONT := 15.0
const BUTTON_H := 72.0

## The word on the one door off this glass. It names the surface the press takes
## you TO — the same rule `oracle_wiring.surface_label` keeps, and the only way a
## single control can be read without a second one saying where you are.
const CLASSIC_LABEL := "[ classic surface ]"

## The six needs, in line order, bottom-to-top. The SAME six words
## `creature.gd::NEEDS` uses, and the suite asserts the two lists are equal so a
## rename in one file cannot leave a bar here labelled with a need that no
## longer exists.
## (b186) the spine's labels through its global class: no preload here (the smoke test holds it)
const NEEDS: Array[String] = Spine.LINE_LABELS

## The six organs, in the ring's line order: 1 motion, 2 place, 3 vision,
## 4 audio, 5 radar, 6 clock. Same list and same order as
## `oracle_surface.PETALS`, pinned equal by the suite.
const ORGANS := ["motion", "place", "vision", "audio", "radar", "clock"]

## The four consents, and they are the four that are really in
## `scripts/consents.gd` — no fifth, no invented one. Pinned equal by the suite.
const CONSENTS := ["voice", "vision", "body", "agent"]

## ── EVERY ROW ON THE GLASS, BY KEY, IN ORDER ────────────────────────────────
##
## `kind` is how the row is drawn: `bar` is a name, a horizontal bar and a
## number; `text` is a name and one plain line; `switch` is a Button a tap
## toggles. `head` is not a row — it is the word above a group — and carries no
## key, which is why the suite counts rows by key and never by child.
const KIND_BAR := "bar"
const KIND_TEXT := "text"
const KIND_SWITCH := "switch"

const ROWS := [
	{"key": "need.body", "name": "body", "kind": KIND_BAR},
	{"key": "need.food", "name": "food", "kind": KIND_BAR},
	{"key": "need.breath", "name": "breath", "kind": KIND_BAR},
	{"key": "need.rest", "name": "rest", "kind": KIND_BAR},
	{"key": "need.focus", "name": "focus", "kind": KIND_BAR},
	{"key": "need.connection", "name": "connection", "kind": KIND_BAR},

	{"key": "sense.motion", "name": "1 motion", "kind": KIND_TEXT},
	{"key": "sense.place", "name": "2 place", "kind": KIND_TEXT},
	{"key": "sense.vision", "name": "3 vision", "kind": KIND_TEXT},
	{"key": "sense.audio", "name": "4 audio", "kind": KIND_TEXT},
	{"key": "sense.radar", "name": "5 radar", "kind": KIND_TEXT},
	{"key": "sense.clock", "name": "6 clock", "kind": KIND_TEXT},

	{"key": "consent.voice", "name": "voice", "kind": KIND_SWITCH},
	{"key": "consent.vision", "name": "vision", "kind": KIND_SWITCH},
	{"key": "consent.body", "name": "body", "kind": KIND_SWITCH},
	{"key": "consent.agent", "name": "agent", "kind": KIND_SWITCH},

	{"key": "fact.clock", "name": "clock offset", "kind": KIND_TEXT},
	{"key": "fact.peers", "name": "mesh peers", "kind": KIND_TEXT},
	{"key": "fact.model", "name": "model", "kind": KIND_TEXT},
	{"key": "fact.caster", "name": "caster", "kind": KIND_TEXT},
	{"key": "fact.build", "name": "build", "kind": KIND_TEXT},

	{"key": "fact.cast", "name": "last cast", "kind": KIND_TEXT},

	## ── THE ADD-ONS, ONE SWITCH PER ORGAN PLUGIN (v9 step 2) ────────────────
	##
	## An organ's plugin is the Kotlin (or, for motion, the sensor) behind a
	## sense. A row appears here for each organ whose plugin this phone really
	## has — the snapshot's `senses.<organ>.plugin`, the same bool the sense row
	## above already prints — and a phone without a plugin gets no switch for a
	## thing it cannot switch. The answer is remembered the way a consent is:
	## a person who turns one off finds it off tomorrow.
	{"key": "addon.motion", "name": "motion", "kind": KIND_SWITCH},
	{"key": "addon.place", "name": "place", "kind": KIND_SWITCH},
	{"key": "addon.vision", "name": "vision", "kind": KIND_SWITCH},
	{"key": "addon.audio", "name": "audio", "kind": KIND_SWITCH},
	{"key": "addon.radar", "name": "radar", "kind": KIND_SWITCH},
	{"key": "addon.clock", "name": "clock", "kind": KIND_SWITCH},
]

## Which group each row belongs under, and the word drawn above that group. In
## the same order the groups appear, so the builder walks one list.
const GROUPS := [
	{"head": "needs", "prefix": "need."},
	{"head": "senses", "prefix": "sense."},
	{"head": "consents", "prefix": "consent."},
	{"head": "this phone", "prefix": "fact."},
	{"head": "add-ons", "prefix": "addon."},
]

## ── THE LAW, AS A TABLE ─────────────────────────────────────────────────────
##
## Every value `creature.gd` reads to change its behaviour, mapped to the row
## that shows it. `tests/inside_dashboard_smoke.gd` asserts every value on the
## left resolves to a key on the right that ROWS really has. Adding a feed to
## `creature_organ.gd` without adding a line here is not caught by the compiler
## and is caught by the suite the moment somebody adds the value to this list —
## which is the point: the list is the promise, and it is short enough to keep.
const CREATURE_READS := {
	"needs.body": "need.body",
	"needs.food": "need.food",
	"needs.breath": "need.breath",
	"needs.rest": "need.rest",
	"needs.focus": "need.focus",
	"needs.connection": "need.connection",
	# `ambient.sample(Input.get_accelerometer().length(), _app_visible, now)`
	"ambient.accelerometer": "sense.motion",
	"ambient.app_on_screen": "sense.motion",
	# `creature_organ.found()` — a find that landed feeds BODY.
	"vision.found": "sense.vision",
	# `creature_organ.heard()` — a sentence said to it feeds FOCUS.
	"audio.heard": "sense.audio",
	# `creature_organ.met()` — a meeting feeds CONNECTION, attested.
	"radar.met": "sense.radar",
	# `_creature_now_ms()` — decay is a function of this and nothing else.
	"clock.now_ms": "sense.clock",
}


## A consent switch was tapped. `key` is one of [CONSENTS]; the wiring routes it
## into the SAME seam the workshop's own row presses, never a second one.
signal consent_set(key: String, on: bool)
## AN ADD-ON SWITCH WAS TAPPED. `key` is one of [ORGANS]; the wiring remembers
## it, on the same terms a consent is remembered and in a file of its own.
signal addon_set(key: String, on: bool)
## `[ classic surface ]` WAS PRESSED — the road back to the six-door band. It is
## a signal rather than a call because this panel knows nothing about surfaces:
## `oracle_wiring.set_oracle(false)` is the one seam that owns the swap, and it
## is the very seam the workshop's own SETUP row presses.
signal classic_asked()
## The panel went down — by the back control, by Android's back, or because the
## surface left the glass.
signal closed()
## FOUR TIMES A SECOND, WHILE IT IS OPEN AND NEVER OTHERWISE. The wiring builds
## a snapshot and calls [refresh]; this file asks and reads nothing itself.
signal refresh_asked()


var _open := false
var _root: Control = null
var _rows := {}
var _bars := {}
var _switches := {}
var _timer: Timer = null
## What the last [refresh] was told each consent is, so a tap can send the
## OPPOSITE without asking anybody. A switch that has to read the world to know
## which way it is pointing is a switch that can point the wrong way.
var _consent_now := {}
## And the same for the add-on switches, for the same reason.
var _addon_now := {}


func _init() -> void:
	name = "InsideDashboard"
	layer = LAYER
	visible = false
	_build()
	_timer = Timer.new()
	_timer.name = "Refresh"
	_timer.wait_time = float(REFRESH_MS) / 1000.0
	_timer.timeout.connect(func(): refresh_asked.emit())
	add_child(_timer)


# ── the glass ───────────────────────────────────────────────────────────────


func _build() -> void:
	_root = PanelContainer.new()
	_root.name = "Glass"
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	# FULL-GLASS AND IT EATS EVERY TOUCH. `overlay_stack`'s rule 2 — no tenant
	# eats a touch — is a rule about TENANTS of that stack, and this is not one:
	# it is a modal panel, like the workshop, and a modal panel that let a press
	# through to the ring underneath would be two controls under one thumb.
	_root.mouse_filter = Control.MOUSE_FILTER_STOP
	var st := StyleBoxFlat.new()
	st.bg_color = BG
	st.set_content_margin_all(EDGE)
	_root.add_theme_stylebox_override("panel", st)
	add_child(_root)

	var outer := VBoxContainer.new()
	outer.add_theme_constant_override("separation", 12)
	_root.add_child(outer)

	var scroll := ScrollContainer.new()
	scroll.name = "Scroll"
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	outer.add_child(scroll)

	var col := VBoxContainer.new()
	col.name = "Rows"
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_theme_constant_override("separation", 6)
	scroll.add_child(col)

	for g: Dictionary in GROUPS:
		col.add_child(_head(String(g["head"])))
		for r: Dictionary in ROWS:
			if not String(r["key"]).begins_with(String(g["prefix"])):
				continue
			col.add_child(_row(r))

	# ── THE ONE CONTROL AT THE BOTTOM, AND IT IS OUTSIDE THE SCROLL ─────────
	#
	# A way out that a person has to scroll to find is a way out that is not on
	# the glass. `[ back ]` sits under the scroll region, centre, always
	# visible, whatever the rows above it are doing.
	var back := Button.new()
	back.name = "Back"
	back.text = "[ back ]"
	back.custom_minimum_size = Vector2(220.0, BUTTON_H)
	back.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	back.pressed.connect(close)

	# ── THE ROAD BACK TO THE CLASSIC SURFACE (v9 step 2) ────────────────────
	#
	# It is OUTSIDE the scroll and beside `[ back ]` for the same reason `[ back ]`
	# is: a way out somebody has to scroll to find is a way out that is not on the
	# glass. It is not a ROW because a row on this panel is a VALUE — this is a
	# door, and it is the only one, and it lives until step 4 deletes the surface
	# it leads to.
	var classic := Button.new()
	classic.name = "Classic"
	classic.text = CLASSIC_LABEL
	classic.custom_minimum_size = Vector2(220.0, BUTTON_H)
	classic.pressed.connect(func():
		print("inside: back to the classic surface")
		classic_asked.emit())

	var feet := HBoxContainer.new()
	feet.name = "Feet"
	feet.alignment = BoxContainer.ALIGNMENT_CENTER
	feet.add_theme_constant_override("separation", 16)
	feet.add_child(classic)
	feet.add_child(back)
	outer.add_child(feet)


func _head(word: String) -> Control:
	var l := Label.new()
	l.text = word
	l.add_theme_color_override("font_color", EDGE_COL)
	l.add_theme_font_size_override("font_size", HEAD_FONT)
	return l


func _row(r: Dictionary) -> Control:
	var key := String(r["key"])
	var kind := String(r["kind"])
	if kind == KIND_SWITCH:
		var b := Button.new()
		b.name = key
		b.text = _switch_text(String(r["name"]), false)
		b.custom_minimum_size = Vector2(0.0, BUTTON_H)
		b.add_theme_font_size_override("font_size", ROW_FONT)
		b.pressed.connect(func(): _tap_switch(key))
		_switches[key] = b
		_rows[key] = b
		return b

	var box := HBoxContainer.new()
	box.name = key
	box.add_theme_constant_override("separation", 12)

	var name_label := Label.new()
	name_label.text = String(r["name"])
	name_label.custom_minimum_size = Vector2(120.0, 0.0)
	name_label.add_theme_color_override("font_color", DIM)
	name_label.add_theme_font_size_override("font_size", ROW_FONT)
	box.add_child(name_label)

	if kind == KIND_BAR:
		var bar := NeedBar.new()
		bar.ink = LIT
		bar.edge = EDGE_COL
		box.add_child(bar)
		_bars[key] = bar

	var value := Label.new()
	value.name = "Value"
	value.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	value.add_theme_color_override("font_color", LIT)
	value.add_theme_font_size_override("font_size", ROW_FONT)
	box.add_child(value)
	_rows[key] = value
	return box


## A HORIZONTAL BAR AND NOTHING ELSE. Its own Control rather than a ProgressBar
## so the two colours are this file's two colours and not whatever theme the
## editor last wrote.
class NeedBar extends Control:
	var value := 0.0
	var ink := Color.WHITE
	var edge := Color.GRAY

	func _init() -> void:
		custom_minimum_size = Vector2(180.0, 16.0)
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func set_fill(v: float) -> void:
		var next := clampf(v, 0.0, 1.0)
		if is_equal_approx(next, value):
			return
		value = next
		queue_redraw()

	func _draw() -> void:
		var whole := Rect2(Vector2.ZERO, size)
		draw_rect(whole, edge, false, 1.0)
		if value <= 0.0:
			return
		draw_rect(Rect2(Vector2(1.0, 1.0),
			Vector2(maxf(0.0, (size.x - 2.0) * value), size.y - 2.0)), ink)


# ── up and down ─────────────────────────────────────────────────────────────


## OPEN IT. The refresh clock only runs while somebody is looking — the same
## rule `workshop_wiring.refresh_workshop` keeps ("the panel is a window") and
## for the same reason: nothing here is worth four reads a second of a phone
## that is showing something else.
func open() -> void:
	if _open:
		return
	_open = true
	visible = true
	_sync_clock()
	refresh_asked.emit()
	print("inside: open")


func close() -> void:
	if not _open:
		return
	_open = false
	visible = false
	_sync_clock()
	print("inside: closed")
	closed.emit()


## THE CLOCK FOLLOWS THE PANEL, and it is guarded because a Timer outside the
## tree cannot be started — a suite that builds this panel before the tree is
## standing (which is every `-s` run) would otherwise print an engine error per
## open. [_ready] catches it up the moment the node really lands.
func _sync_clock() -> void:
	if _timer == null or not _timer.is_inside_tree():
		return
	if _open:
		_timer.start()
	else:
		_timer.stop()


func _ready() -> void:
	_sync_clock()


func is_open() -> bool:
	return _open


## ANDROID'S BACK. `ask_sheet.gd` turned `quit_on_go_back` off in `_ready` and
## gave back its meaning; this panel is a second thing back can mean, and it
## takes precedence while it is up because it is the top of the glass. When it
## is down this handler does nothing at all and the sheet's own answer stands.
func _notification(what: int) -> void:
	if what != NOTIFICATION_WM_GO_BACK_REQUEST:
		return
	if not _open:
		return
	close()
	print("inside: back closed the dashboard — the app stays up")


# ── the reading, handed in ──────────────────────────────────────────────────


## THE WHOLE GLASS, FROM ONE DICTIONARY. Every key is optional and every missing
## one draws a word rather than a blank: a row that says nothing and a row that
## is not there look the same from a metre away, and only one of them is honest.
func refresh(snap: Dictionary) -> void:
	var needs: Dictionary = snap.get("needs", {})
	for need: String in NEEDS:
		var key := "need." + need
		var v := float(needs.get(need, 0.0))
		if _bars.has(key):
			_bars[key].set_fill(v)
		_set_row(key, "%.2f" % v if needs.has(need) else "unknown")

	var senses: Dictionary = snap.get("senses", {})
	for organ: String in ORGANS:
		var row: Dictionary = senses.get(organ, {})
		_set_row("sense." + organ, sense_line(row))

	var consents: Dictionary = snap.get("consents", {})
	for key: String in CONSENTS:
		var on := bool(consents.get(key, false))
		_consent_now[key] = on
		if _switches.has(key_of_consent(key)):
			_switches[key_of_consent(key)].text = _switch_text(key, on)

	# ── THE ADD-ON SWITCHES, AND ONLY FOR PLUGINS THIS PHONE HAS ────────────
	#
	# `plugin` is the same bool the organ's own row above prints, out of the same
	# dictionary, so a switch and a reading cannot disagree about whether the
	# thing behind them exists. An organ with no plugin has no row on the glass —
	# a switch for a sense this phone cannot have is a control that can only ever
	# do nothing.
	var addons: Dictionary = snap.get("addons", {})
	for organ: String in ORGANS:
		var row_key := key_of_addon(organ)
		var here := bool((senses.get(organ, {}) as Dictionary).get("plugin", false))
		var on := bool(addons.get(organ, true))
		_addon_now[organ] = on
		if _switches.has(row_key):
			_switches[row_key].visible = here
			_switches[row_key].text = _switch_text(organ, on)

	_set_row("fact.clock", clock_line(snap.get("clock", {})))
	_set_row("fact.peers", peers_line(snap.get("mesh", {})))
	_set_row("fact.model", model_line(snap.get("model", {})))
	_set_row("fact.caster", short_id(String(snap.get("caster", ""))))
	_set_row("fact.build", _or_unknown(String(snap.get("build", ""))))
	_set_row("fact.cast", cast_line(snap.get("cast", {})))


func _set_row(key: String, text: String) -> void:
	if _rows.has(key) and _rows[key] is Label:
		_rows[key].text = text


## The whole row list, by key, in order — for the suite and for anybody who
## needs to ask what is on the glass without building one.
static func row_keys() -> Array:
	var out: Array = []
	for r: Dictionary in ROWS:
		out.append(String(r["key"]))
	return out


func has_row(key: String) -> bool:
	return _rows.has(key)


static func key_of_consent(key: String) -> String:
	return "consent." + key


static func key_of_addon(organ: String) -> String:
	return "addon." + organ


## Which way an add-on switch is pointing on the glass right now. Public for the
## suite, exactly as `consent_shown` is.
func addon_shown(organ: String) -> bool:
	return bool(_addon_now.get(organ, false))


## Is this organ's add-on row on the glass at all? False for a plugin this phone
## does not have.
func addon_row_shown(organ: String) -> bool:
	var k := key_of_addon(organ)
	return _switches.has(k) and _switches[k].visible


func _switch_text(key: String, on: bool) -> String:
	return "[%s] %s" % ["x" if on else " ", key]


## A TAP IS THE OTHER ANSWER, IMMEDIATELY. The switch flips on the glass before
## the wiring has done anything, because a control that waits for a round trip
## to redraw is a control a person presses twice.
func _tap_switch(row_key: String) -> void:
	if row_key.begins_with("addon."):
		var organ := row_key.trim_prefix("addon.")
		var on := not bool(_addon_now.get(organ, false))
		_addon_now[organ] = on
		if _switches.has(row_key):
			_switches[row_key].text = _switch_text(organ, on)
		print("inside: add-on ", organ, " -> ", "on" if on else "off")
		addon_set.emit(organ, on)
		return
	var key := row_key.trim_prefix("consent.")
	var want := not bool(_consent_now.get(key, false))
	_consent_now[key] = want
	if _switches.has(row_key):
		_switches[row_key].text = _switch_text(key, want)
	print("inside: consent ", key, " -> ", "on" if want else "off")
	consent_set.emit(key, want)


func consent_shown(key: String) -> bool:
	return bool(_consent_now.get(key, false))


# ── the plain words, and they are static so a test needs no panel ───────────


## ONE ORGAN'S ROW: is the plugin there, and what is it saying right now.
## `plugin` is a bool, `reading` is already-plain words the wiring wrote — this
## file does not know what a fix or a decibel is and must not learn.
static func sense_line(row: Dictionary) -> String:
	if row.is_empty():
		return "plugin ? · unknown"
	var yes := "yes" if bool(row.get("plugin", false)) else "no"
	var reading := String(row.get("reading", ""))
	if reading == "":
		reading = "nothing"
	return "plugin %s · %s" % [yes, reading]


## MILLISECONDS AND WHETHER ANYBODY AGREED THEM. A phone alone in a room reads
## `0 ms · synced no`, which is the honest pair: its own wall clock IS the
## room's, and nothing has confirmed that.
static func clock_line(row: Dictionary) -> String:
	if row.is_empty():
		return "unknown"
	return "%+d ms · synced %s" % [int(round(float(row.get("offset_ms", 0.0)))),
		"yes" if bool(row.get("synced", false)) else "no"]


## HOW MANY, AND WHO. The names are the app's own words for those phones
## (`Identity.short_name`), never a transport handle — the same names the radar
## and the PEERS tray draw.
static func peers_line(row: Dictionary) -> String:
	var count := int(row.get("count", 0))
	if count <= 0:
		return "0 · nobody"
	var names: Array = row.get("names", [])
	if names.is_empty():
		return "%d · unnamed" % count
	return "%d · %s" % [count, ", ".join(PackedStringArray(names))]


## WHICH MIND, AND WHETHER IT IS REALLY THERE. Two facts, never one: a name with
## no weights behind it is exactly the thing the workshop's MIND section exists
## to stop somebody believing.
static func model_line(row: Dictionary) -> String:
	if row.is_empty():
		return "unknown"
	return "%s · loaded %s" % [_or_unknown(String(row.get("name", ""))),
		"yes" if bool(row.get("loaded", false)) else "no"]


## THE LAST FIGURE THROWN: the number, when, and who signed it. `unsigned` is a
## real answer and is printed as one — a record with no receipt is not a record
## nobody made.
static func cast_line(row: Dictionary) -> String:
	if row.is_empty() or int(row.get("number", 0)) <= 0:
		return "none yet"
	var when := int(row.get("when", 0))
	var stamp := "unknown when"
	if when > 0:
		stamp = Clock.utc_stamp_of(when)
	var signer := String(row.get("signer", ""))
	return "%d · %s · %s" % [int(row["number"]), stamp,
		signer if signer != "" else "unsigned"]


## The head of an id, which is all a person needs to tell two phones apart and
## all this glass ever shows. A whole fabric id on the screen is a thing that
## ends up in a photograph.
static func short_id(id: String) -> String:
	return _or_unknown(id.substr(0, 8))


static func _or_unknown(s: String) -> String:
	return s if s.strip_edges() != "" else "unknown"
