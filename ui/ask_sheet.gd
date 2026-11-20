extends CanvasLayer
const Style = preload("res://ui/style.gd")
## THE ASK SHEET — the two places a person meets Phase 4.
##
## One node, two panels, because they are two halves of the same exchange and a
## phone is holding both ends of it:
##   • the OUTGOING sheet — tap a visitor whose rim carries the mind ring, type
##     one line, send it, and watch the one answer come back (or `declined`, or
##     `timeout`, which are answers too and are shown as such),
##   • the INCOMING sheet — somebody asked US something and `peer_minds` is
##     holding it. Yes or no, and until one of them is tapped nothing goes out.
##
## STYLE, and it is the whole brief: quiet. The room is monochrome on purpose
## (see hexy.gd's mind ring, radar.gd's palette), so this is a dark slab, one
## line of dim text, and the smallest number of words that can carry a meaning.
## No colour that means anything, no prose, nothing that reads as a score. The
## status of an answer is a single lowercase word, and it is the protocol's own
## word rather than a friendlier one — `declined` is what happened.
##
## This node knows NOTHING about the fabric. It emits what the person did and
## `main.gd` decides what that means; the gate itself lives in peer_minds.gd so
## it can be proved headless, with no screen anywhere near it.

## The person typed a question and tapped send.
signal sent(peer_id: String, prompt: String)
## The person ruled on somebody else's question. `approved` is the whole answer.
signal ruled(aid: String, approved: bool)
## The person ruled on a peer's request to have their practice witnessed
## (Phase 5 step 3). Same two words, same slab, and nothing is owed either way:
## signing is provenance, never payment.
signal witness_ruled(fact_hash: String, approved: bool)
## The person asked their OWN Hexy to look at something (Phase 6). Same slab
## shape as the outgoing ask, and deliberately so: "ask a friend's mind" and
## "ask my own eyes" are one gesture with two targets, and a person who has
## learned one has learned the other. Nothing about this crosses the mesh.
signal looked(question: String)
## The FIND field, opened from the control bar's FIND button (Phase 9.5). It is
## its own slab and not a second meaning for the look field: a look is a
## question about one frame and a find is a loop that keeps a camera coming
## back, and one field that sometimes did either would be unlearnable.
signal found(target: String)

## ── A SHEET YOU CAN READ THROUGH IS NOT A SHEET (field, m9) ─────────────────
##
## This was 0.94, and on the Fold the creature stood right behind the ask sheet
## and read through it: two green eyes and a wireframe ball under the field a
## person was being asked to type into. 6% is not a design flourish anybody
## chose — it is the amount of "the room is still there" that survives a panel,
## and behind a MODAL there is nothing to reassure anybody of. The workshop, one
## layer up, has always been opaque (`workshop.gd`, PANEL, alpha 1.0), and the
## two are the same kind of thing: a surface that takes the screen while it
## asks. So they are the same alpha, and the difference in the field shot goes
## away.
const BG := Style.ASK_BG
const EDGE := Style.ASK_EDGE
const TEXT := Style.ASK_TEXT
const DIM := Style.ASK_DIM
const PAD := 14.0
## Where this sheet sits in the stack of CanvasLayers. Above the transcript and
## the control bar (bar_wiring.gd, 15), below the workshop (workshop.gd, 20).
const LAYER := 18

## Both slabs live in one bottom-anchored column, so a question arriving while
## the person is typing one STACKS above their sheet instead of landing on top
## of it. A sheet is not a screen either way: the room stays visible above,
## which is what keeps the person aware that the character they are asking is
## still standing there. The top-right corner is left alone — the compass button
## lives there (radar.gd) and must stay tappable behind any sheet.
var _stack: VBoxContainer = null

var _ask: PanelContainer = null
var _ask_title: Label = null
var _ask_field: LineEdit = null
var _ask_send: Button = null
var _ask_answer: Label = null
var _ask_peer := ""

var _consent: PanelContainer = null
var _consent_title: Label = null
var _consent_body: Label = null
var _consent_aid := ""

var _witness: PanelContainer = null
var _witness_title: Label = null
var _witness_hash := ""

var _look: PanelContainer = null
var _look_field: LineEdit = null
var _look_button: Button = null
var _look_answer: Label = null

var _find: PanelContainer = null
var _find_field: LineEdit = null
var _find_button: Button = null

## How much of the bottom edge something else already owns - the Phase 9.5
## control bar. The stack sits above it rather than under it; a slab hidden
## behind the bar would be a field nobody could type in.
var bar_inset := 0.0


func _ready() -> void:
	# ABOVE THE TRANSCRIPT, and this number is the whole of bug 2's first half.
	#
	# FIELD LOG, A22/Fold 09-07: "the answer is rendered UNDER the transcript
	# panel and send/close are untappable". Both are one fact — the transcript
	# and the control bar live on `_bar_layer`, which bar_wiring.gd gives
	# `layer = 15`, and this sheet was on 10. A CanvasLayer with a higher
	# number draws on top AND takes the touch first, so the sheet was behind
	# the transcript on both counts: its answer was covered and its buttons
	# were being tapped through a panel that ate the event.
	#
	# 18, not 16: the workshop (workshop.gd, `layer = 20`) must still come out
	# on top of a sheet, and leaving daylight between the two means the next
	# overlay has somewhere to land without renumbering anybody.
	layer = LAYER
	_stack = VBoxContainer.new()
	_stack.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	_stack.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_stack.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_stack.add_theme_constant_override("separation", 8)
	_stack.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# The two panels are built in full BEFORE either one is ever added to the
	# tree: an empty PanelContainer added first and populated a moment later is
	# exactly the "added before positioned" trap — for one sort pass it is a
	# zero-size Control sitting at whatever default transform Godot gave it,
	# and on a slow device that pass can land on screen. Building first and
	# adding second means every child _stack ever sees already carries its
	# real content and size.
	# The incoming question is built first and therefore sits ABOVE the sheet
	# the person may be typing in: somebody waiting on you outranks a draft.
	_consent = _panel()
	_build_consent()
	# The witness slab is built with the other two and by the same rule — fully
	# populated before `_stack` ever sees it. It sits above the ask sheet and
	# below the question slab: somebody waiting on an answer outranks somebody
	# waiting on a signature, and both outrank a draft.
	_witness = _panel()
	_build_witness()
	_ask = _panel()
	_build_ask()
	# The look slab is built by the same rule and sits at the BOTTOM of the
	# stack: it is the only one of the four that nobody else is waiting on, so
	# it yields to every slab that has another person behind it.
	_look = _panel()
	_build_look()
	# And the find slab below it, by the same rule: it is the only slab that is
	# a LOOP rather than a question, so it yields to everything, including the
	# look.
	_find = _panel()
	_build_find()
	add_child(_stack)
	_stack.add_child(_consent)
	_stack.add_child(_witness)
	_stack.add_child(_ask)
	_stack.add_child(_look)
	_stack.add_child(_find)
	# The IME resizes the whole Godot window on Android (see class doc). Both
	# `size_changed` (fires on the resize/restore) and a light per-frame poll
	# (some OEM keyboards animate the resize without ever firing the signal
	# mid-transition) keep the sheet pinned above the keyboard instead of
	# anchored to a bottom edge the keyboard has covered. Desktop never has a
	# virtual keyboard, so `_keyboard_height()` there is always 0 and this is
	# a no-op.
	get_viewport().size_changed.connect(_reflow_for_keyboard)
	_reflow_for_keyboard()
	# BACK BECOMES OURS. See `_notification`: SceneTree quits on a back request
	# before any node is consulted, so the only way a sheet can close on back
	# is to take the default off and put the quit back where the decision is.
	get_tree().quit_on_go_back = false


## Godot 4.7 on Android: opening the on-screen keyboard resizes (or pans) the
## application window, and `DisplayServer.virtual_keyboard_get_height()`
## reports how much of the bottom of the window it now covers. Lifting the
## bottom-anchored stack by exactly that amount keeps the slab — field,
## buttons, and the answer text — above the keyboard rather than beneath it.
## Pulled out as a pure function so the offset math is testable headlessly,
## where there is no real DisplayServer/keyboard to open.
static func keyboard_lift(keyboard_height: float) -> float:
	return -maxf(keyboard_height, 0.0)


## THE BOTTOM EDGE, KEYBOARD AND CUTOUT TOGETHER — and on the Fold it is the
## cutout that was missing.
##
## FIELD LOG, Fold 09-07: "the sheet is off-screen while the keyboard is open".
## `keyboard_lift` alone was lifting the slab clear of the IME and straight
## into the part of the panel the system bars and the hinge cutout own, which
## on a Fold's inner screen is a real band of pixels the app is drawn behind.
## `DisplayServer.get_display_safe_area()` is the rectangle that is actually
## visible; everything below its bottom edge belongs to the OS, and the two
## insets ADD rather than compete — the keyboard covers the safe area, it does
## not replace it.
##
## Pure and static for the same reason `keyboard_lift` is: there is no real
## screen, no cutout and no IME in a headless test, and this is the arithmetic
## that actually decides whether a person can reach the send button.
static func bottom_lift(keyboard_height: float, safe_inset: float,
		bar: float) -> float:
	return keyboard_lift(keyboard_height) - maxf(safe_inset, 0.0) - bar


## HOW MUCH OF THE BOTTOM OF THE WINDOW THE SYSTEM OWNS. The gap between the
## window's own height and the bottom of the safe rectangle, never negative —
## a DisplayServer that reports a safe area larger than the window (or none at
## all, which is every desktop) answers 0 and the sheet sits on the real edge.
static func safe_bottom_inset(window_height: float, safe_bottom: float) -> float:
	if window_height <= 0.0 or safe_bottom <= 0.0:
		return 0.0
	return maxf(window_height - safe_bottom, 0.0)


## The same reading for the TOP edge. The stack itself is bottom-anchored and
## grows upward from its own content, so nothing multiplies this in yet; it is
## here because a safe area read from only one end is the half-answer that
## produced the Fold bug, and the next slab that needs a ceiling should find
## the arithmetic already written and already tested.
static func safe_top_inset(safe_top: float) -> float:
	return maxf(safe_top, 0.0)


func _reflow_for_keyboard() -> void:
	if _stack == null:
		return
	var kb := 0.0
	if DisplayServer.has_feature(DisplayServer.FEATURE_VIRTUAL_KEYBOARD):
		kb = DisplayServer.virtual_keyboard_get_height()
	var safe := DisplayServer.get_display_safe_area()
	var win := DisplayServer.window_get_size()
	_stack.offset_bottom = bottom_lift(kb,
		safe_bottom_inset(float(win.y), float(safe.position.y + safe.size.y)),
		bar_inset)


func _process(_delta: float) -> void:
	# Cheap: one DisplayServer call, skipped entirely when nothing is open.
	if (_ask != null and _ask.visible) or (_consent != null and _consent.visible) \
			or (_look != null and _look.visible) 			or (_find != null and _find.visible):
		_reflow_for_keyboard()


## ── the back button ─────────────────────────────────────────────────────────
##
## FIELD LOG, Fold 09-07: "two back presses exit the app". Nothing in this node
## listened for back at all, so both presses went straight to the window's
## default close — the first one dismissed the IME (Android does that itself,
## before Godot sees anything) and the second one quit, with an open sheet and
## an unread answer still on the glass. A person closing a sheet is not a
## person closing the app, and until now this app could not tell the two apart.
##
## ONE SLAB PER PRESS, TOP OF THE STACK FIRST, and the order is the same order
## the stack is built in: whatever is drawn nearest the person is what a back
## press means. `close_topmost` is pure of the window entirely — it returns
## whether it closed something — so `main.gd`'s quit path and a headless test
## read the same answer.


## THE ORDER BACK CLOSES THINGS IN. Deliberately NOT the visual order of the
## column: a slab somebody else is waiting on (`consent`, `witness`) is the one
## thing back must NOT dismiss by accident, because dismissing it silently is
## a ruling nobody made. So back takes the drafts first — find, look, ask —
## and a question from another person is left standing until it is ruled on or
## its own clock expires.
func close_topmost() -> bool:
	if find_open():
		close_find()
		return true
	if look_open():
		close_look()
		return true
	if ask_open():
		close_ask()
		return true
	return false


## IS ANY SLAB UP AT ALL — including the two back will not close. `main.gd` and
## the shell read this to decide whether a gesture belongs to the sheet.
func any_open() -> bool:
	return ask_open() or consent_open() or witness_open() 		or look_open() or find_open()


## ANDROID'S BACK, AND THE ONE PLACE IT IS HANDLED.
##
## `NOTIFICATION_WM_GO_BACK_REQUEST` is what Godot 4 sends for the system back
## gesture. SceneTree's own handler quits the app the moment it sees one, and
## it does that BEFORE any node gets a say — which is why consuming the input
## here is not enough and `quit_on_go_back` has to go off in `_ready`. With it
## off, back means nothing until somebody gives it a meaning, and this is the
## one place that does: close the topmost slab, or, if there was none, do the
## thing the default would have done. THE QUIT IS STILL THE LAST LINE — the
## app does exit on back, exactly as Android users expect; it just no longer
## exits over the top of an open sheet.
func _notification(what: int) -> void:
	if what != NOTIFICATION_WM_GO_BACK_REQUEST:
		return
	if close_topmost():
		print("ask: back closed a slab — the app stays up")
		return
	if any_open():
		# A consent or a witness slab is up. Back does NOT rule on it and back
		# does NOT quit out from under it: somebody is waiting on an answer,
		# and leaving is not one of the two answers.
		print("ask: back — a slab is waiting on a ruling; nothing to close")
		return
	get_tree().quit()


## THE SAME PRESS BY ITS OTHER NAME. `ui_cancel` is escape on a desktop and is
## what an OEM launcher's back sometimes arrives as instead of the window
## notification, so both roads end in `close_topmost` and neither one has its
## own idea of what back means. `_unhandled_input` rather than `_input`: a
## LineEdit with the caret in it gets escape first, which is correct — a person
## dismissing an autocomplete is not a person closing the sheet.
func _unhandled_input(event: InputEvent) -> void:
	if not event.is_action_pressed("ui_cancel"):
		return
	if close_topmost():
		get_viewport().set_input_as_handled()


# ── outgoing ─────────────────────────────────────────────────────────────────


## Open the sheet on one peer. Any answer still on it from last time is cleared:
## an old answer under a new question would be read as a reply to it.
func open_ask(peer_id: String, peer_name: String) -> void:
	_ask_peer = peer_id
	_ask_title.text = "ask %s" % peer_name
	_ask_answer.text = ""
	_ask_field.text = ""
	_ask_field.editable = true
	_ask_send.disabled = false
	_ask.visible = true
	_ask_field.grab_focus()


func ask_open() -> bool:
	return _ask != null and _ask.visible


func ask_peer() -> String:
	return _ask_peer


## The question is on the wire. The field locks rather than clearing, so the
## person can still read what they asked while they wait for the reply.
func waiting() -> void:
	_ask_field.editable = false
	_ask_send.disabled = true
	_ask_answer.text = "…"


## One answer, whatever it turned out to be. `timeout` and `declined` are shown
## in the same place and the same colour as `ok`: they are answers, and dressing
## them up as failures would teach the person to read silence as a bug.
func show_answer(status: String, text: String) -> void:
	_ask_field.editable = true
	_ask_send.disabled = false
	_ask_answer.text = text if status == "ok" and text != "" else status


func close_ask() -> void:
	_ask_peer = ""
	_ask.visible = false


# ── incoming ─────────────────────────────────────────────────────────────────


## Somebody is waiting on us. One question at a time on screen: a second one
## arriving while the first is up replaces it, and the first is left for the
## gate's own clock to expire — a stack of consent dialogs is how a person ends
## up tapping yes to something they did not read.
func open_consent(aid: String, from_name: String, model: String, prompt: String) -> void:
	_consent_aid = aid
	_consent_title.text = "%s asks your %s" % [from_name, model]
	_consent_body.text = prompt
	_consent.visible = true


## Take it down without ruling — the gate expired it, or the peer walked off.
## Only for the question actually on screen: a stale id must not close a live
## sheet out from under the person reading it.
func close_consent(aid: String) -> void:
	if aid != "" and aid != _consent_aid:
		return
	_consent_aid = ""
	_consent.visible = false


func consent_open() -> bool:
	return _consent != null and _consent.visible


func consent_aid() -> String:
	return _consent_aid


# ── the slabs ────────────────────────────────────────────────────────────────


func _build_ask() -> void:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	_ask.add_child(box)
	_ask_title = _label("", TEXT, 18)
	box.add_child(_ask_title)
	_ask_field = LineEdit.new()
	_ask_field.placeholder_text = "one line"
	_ask_field.add_theme_color_override("font_color", TEXT)
	_ask_field.add_theme_color_override("font_placeholder_color", DIM * Color(Style.TINT, 0.6))
	_ask_field.add_theme_font_size_override("font_size", Style.ASK_FIELD_PX)
	_ask_field.max_length = 240  # a mesh question is a line, not an essay
	_ask_field.text_submitted.connect(func(_t): _send())
	box.add_child(_ask_field)
	_ask_answer = _label("", DIM, 16)
	_ask_answer.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(_ask_answer)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	box.add_child(row)
	_ask_send = _button("send")
	_ask_send.pressed.connect(_send)
	row.add_child(_ask_send)
	var shut := _button("close")
	shut.pressed.connect(close_ask)
	row.add_child(shut)


func _send() -> void:
	var q := _ask_field.text.strip_edges()
	if q == "" or _ask_peer == "":
		return
	sent.emit(_ask_peer, q)


func _build_consent() -> void:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	_consent.add_child(box)
	_consent_title = _label("", TEXT, 18)
	box.add_child(_consent_title)
	_consent_body = _label("", DIM, 16)
	_consent_body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(_consent_body)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	box.add_child(row)
	var yes := _button("answer")
	yes.pressed.connect(func(): _rule(true))
	row.add_child(yes)
	var no := _button("no")
	no.pressed.connect(func(): _rule(false))
	row.add_child(no)


func _rule(approved: bool) -> void:
	if _consent_aid == "":
		return
	var aid := _consent_aid
	close_consent(aid)
	ruled.emit(aid, approved)


## ── witnessing (Phase 5 step 3) ─────────────────────────────────────────────
##
## A peer's phone says its owner practised for N minutes and asks this phone to
## co-sign the fact. ONE LINE AND TWO WORDS, because there is nothing else to
## show: what arrived is a hash and a minute count, and there is no reading of
## anybody's face on this side of the wire to display even if it were wanted.
##
## `line` is built by Practice.witness_line() and is already ASCII-scrubbed —
## a peer name off the mesh, drawn in a font with no CJK coverage, is a row of
## tofu boxes otherwise.
func open_witness(fact_hash: String, line: String) -> void:
	_witness_hash = fact_hash
	_witness_title.text = line
	_witness.visible = true


## Take it down without ruling — the peer walked off, or a newer offer arrived.
func close_witness(fact_hash: String = "") -> void:
	if fact_hash != "" and fact_hash != _witness_hash:
		return
	_witness_hash = ""
	_witness.visible = false


func witness_open() -> bool:
	return _witness != null and _witness.visible


func witness_hash() -> String:
	return _witness_hash


func _build_witness() -> void:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	_witness.add_child(box)
	_witness_title = _label("", TEXT, 18)
	_witness_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(_witness_title)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	box.add_child(row)
	var yes := _button("sign")
	yes.pressed.connect(func(): _rule_witness(true))
	row.add_child(yes)
	var no := _button("decline")
	no.pressed.connect(func(): _rule_witness(false))
	row.add_child(no)


func _rule_witness(approved: bool) -> void:
	if _witness_hash == "":
		return
	var h := _witness_hash
	close_witness(h)
	witness_ruled.emit(h, approved)


## ── looking (Phase 6) ───────────────────────────────────────────────────────
##
## THE FIND-ANYTHING SHEET. One line in, one line out, and the whole of it is
## local: the question goes to this phone's own back camera and its own model,
## and no part of it touches the fabric. Opened by a long press on own-Hexy.


func open_look(placeholder: String) -> void:
	_look_field.placeholder_text = placeholder
	_look_field.text = ""
	_look_field.editable = true
	_look_button.disabled = false
	_look_answer.text = ""
	_look.visible = true
	_look_field.grab_focus()


func look_open() -> bool:
	return _look != null and _look.visible


## The lens is open and the model is thinking. Locked rather than cleared, for
## the reason `waiting()` above is: a person should be able to re-read what they
## asked while they wait.
func look_waiting() -> void:
	_look_field.editable = false
	_look_button.disabled = true
	_look_answer.text = "…"


## THE WHOLE ANSWER. The stage bubble says the first 48 characters of it; this
## is where the rest of a sentence like "your keys are on the shelf beside the
## door" actually lives.
func show_look_answer(text: String) -> void:
	_look_field.editable = true
	_look_button.disabled = false
	_look_answer.text = text


func close_look() -> void:
	if _look != null:
		_look.visible = false


func _build_look() -> void:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	_look.add_child(box)
	box.add_child(_label("look", TEXT, 18))
	_look_field = LineEdit.new()
	_look_field.add_theme_color_override("font_color", TEXT)
	_look_field.add_theme_color_override("font_placeholder_color", DIM * Color(Style.TINT, 0.6))
	_look_field.add_theme_font_size_override("font_size", Style.ASK_FIELD_PX)
	_look_field.max_length = 240
	_look_field.text_submitted.connect(func(_t): _do_look())
	box.add_child(_look_field)
	_look_answer = _label("", DIM, 16)
	_look_answer.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(_look_answer)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	box.add_child(row)
	_look_button = _button("look")
	_look_button.pressed.connect(_do_look)
	row.add_child(_look_button)
	var shut := _button("close")
	shut.pressed.connect(close_look)
	row.add_child(shut)


## An EMPTY field is a look, not a refusal — it means the default question, and
## "what do you see" is the one a person holding a phone up at a room actually
## wants most of the time. The seam cleans and defaults it (WorldSense.
## clean_question), so nothing here has to know what the default is.
func _do_look() -> void:
	looked.emit(_look_field.text)


## ── finding (Phase 9.5) ─────────────────────────────────────────────────────
##
## THE FIND FIELD, and it is a field rather than a button because a find needs
## a NOUN. Pressing FIND on the bar raises this; typing "keys" and pressing
## find arms the loop. Stopping it is the bar's own `[ stop find ]` chip, which
## is on screen for as long as the loop is - there is no "any tap disarms" any
## more, and there is no second stop in here to disagree with the first.


func open_find(placeholder: String) -> void:
	_find_field.placeholder_text = placeholder
	_find_field.text = ""
	_find.visible = true
	_find_field.grab_focus()


func find_open() -> bool:
	return _find != null and _find.visible


func close_find() -> void:
	if _find != null:
		_find.visible = false


func _build_find() -> void:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	_find.add_child(box)
	box.add_child(_label("find", TEXT, 18))
	_find_field = LineEdit.new()
	_find_field.add_theme_color_override("font_color", TEXT)
	_find_field.add_theme_color_override("font_placeholder_color", DIM * Color(Style.TINT, 0.6))
	_find_field.add_theme_font_size_override("font_size", Style.ASK_FIELD_PX)
	_find_field.max_length = 60
	_find_field.text_submitted.connect(func(_t): _do_find())
	box.add_child(_find_field)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	box.add_child(row)
	_find_button = _button("find")
	_find_button.pressed.connect(_do_find)
	row.add_child(_find_button)
	var shut := _button("close")
	shut.pressed.connect(close_find)
	row.add_child(shut)


## An EMPTY field arms nothing: a find with no noun in it is not a question the
## seam can answer, and WorldSense.find would refuse it anyway. The slab simply
## stays open, waiting for the word.
func _do_find() -> void:
	var t := _find_field.text.strip_edges()
	if t == "":
		return
	close_find()
	found.emit(t)


## A slab across the bottom of the screen, hidden until something needs it.
## Not yet in the tree and not yet parented to `_stack` — the caller builds
## its content first, then adds it, so `_stack` never sorts an empty child.
func _panel() -> PanelContainer:
	var p := PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.bg_color = BG
	style.border_color = EDGE
	style.border_width_top = 2
	style.content_margin_left = PAD
	style.content_margin_right = PAD
	style.content_margin_top = PAD
	style.content_margin_bottom = PAD
	p.add_theme_stylebox_override("panel", style)
	p.visible = false
	return p


func _label(text: String, col: Color, size: int) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_color_override("font_color", col)
	l.add_theme_font_size_override("font_size", size)
	return l


func _button(text: String) -> Button:
	var b := Button.new()
	b.text = text
	b.add_theme_color_override("font_color", TEXT)
	b.add_theme_color_override("font_hover_color", TEXT)
	b.add_theme_font_size_override("font_size", Style.ASK_BTN_PX)
	var flat := StyleBoxFlat.new()
	flat.bg_color = Style.ASK_BTN
	flat.border_color = EDGE
	flat.set_border_width_all(1)
	flat.set_content_margin_all(10.0)
	b.add_theme_stylebox_override("normal", flat)
	var down := flat.duplicate()
	down.bg_color = Style.ASK_BTN_DOWN
	b.add_theme_stylebox_override("pressed", down)
	b.add_theme_stylebox_override("hover", down)
	return b
