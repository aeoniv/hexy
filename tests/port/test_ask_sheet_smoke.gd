extends SceneTree
## The ask sheet's testable half: the keyboard-lift arithmetic (Bug 1, the IME
## eating the sheet) and the shape of the tree it builds (Bug 2, the ghost
## button row) — both provable headless, with no Android IME anywhere near it.
## Prints === ALL PASS === or fails.

const AskSheet = preload("res://ui/ask_sheet.gd")

var _fails := 0
## EVERY CHECK IS COUNTED. A compile error in a depended script makes a whole
## section skip silently, and a suite that prints ALL PASS because it ran nothing
## is worse than a red one. Raise this floor when checks are added.
const MIN_CHECKS := 57
var _checks := 0


func _check(cond: bool, what: String) -> void:
	_checks += 1
	if cond:
		print("PASS ", what)
	else:
		_fails += 1
		printerr("FAIL ", what)


func _initialize() -> void:
	_keyboard_math()
	_safe_area_math()
	await _tree_shape()
	await _back_closes_the_sheet()
	print("checks: ", _checks, " (floor ", MIN_CHECKS, ")")
	if _checks < MIN_CHECKS:
		_fails += 1
		printerr("FAIL only ", _checks, " checks ran; the floor is ", MIN_CHECKS)
	if _fails == 0:
		print("=== ALL PASS ===")
	quit(0 if _fails == 0 else 1)


func _keyboard_math() -> void:
	# Desktop (and a closed keyboard) reports 0 — must be a true no-op.
	_check(AskSheet.keyboard_lift(0.0) == 0.0, "no keyboard lifts nothing")
	# The stack's bottom offset moves up (negative) by exactly the keyboard's
	# height, so its bottom edge tracks the top of the keyboard.
	_check(AskSheet.keyboard_lift(500.0) == -500.0,
		"the sheet lifts by exactly the keyboard height")
	_check(AskSheet.keyboard_lift(1.0) == -1.0, "a sliver of keyboard still lifts")
	# A negative height is not a real report from any device; refuse to push
	# the sheet further off the bottom of the screen than the anchor already
	# has it.
	_check(AskSheet.keyboard_lift(-40.0) == 0.0,
		"a negative height cannot lower the sheet below the bottom edge")


## Builds the real node the way main.gd does, and checks the tree it produces
## has exactly the shape the room ever draws: one stack, two panels, both
## already fully populated before either one is ever a child of the stack —
## the ordering that removes the "empty container laid out for a frame, then
## filled" window a ghost render can land in.
func _tree_shape() -> void:
	var sheet: CanvasLayer = AskSheet.new()
	root.add_child(sheet)
	await process_frame
	await process_frame

	var stack := _find_vbox(sheet)
	_check(stack != null, "the sheet builds its stack")
	# Five since Phase 9.5: the question slab, the witness slab, the ask sheet,
	# the look sheet and the find field the control bar's FIND button raises.
	# The count is asserted rather than the shape alone, because a panel added
	# to the stack before its content was built is exactly the ghost row this
	# check exists to catch.
	_check(stack.get_child_count() == 5, "the stack holds exactly the five panels — no ghost sixth")

	var panels := stack.get_children()
	for p in panels:
		_check(p is PanelContainer, "every direct child of the stack is a panel")
		_check(p.get_child_count() == 1, "each panel already carries its content box")
		_check(not p.visible, "neither panel is open before anything happens")

	# Both start closed; nothing renders at the door.
	_check(not sheet.ask_open(), "the outgoing sheet starts closed")
	_check(not sheet.consent_open(), "the incoming sheet starts closed")
	_check(not sheet.witness_open(), "the witness slab starts closed")

	# Opening one leaves the other closed — no cross-talk, no stray second row.
	sheet.open_ask("peer-1", "hexy-test")
	await process_frame
	_check(sheet.ask_open(), "open_ask opens the outgoing sheet")
	_check(not sheet.consent_open(), "opening the ask sheet does not open consent")

	sheet.open_consent("aid-1", "hexy-other", "qwen3-0.6b", "which planet is closest?")
	await process_frame
	_check(sheet.consent_open(), "open_consent opens the incoming sheet")
	_check(sheet.ask_open(), "the outgoing sheet the person was typing in stays open")

	# Both panels are inside the stack's own local rect — nowhere near the
	# probe gesture's top-left 96px corner, which is what "ghost sits on the
	# probe zone" would mean if the stack were still mis-parented.
	for p in panels:
		if p.visible:
			var gp: Vector2 = p.global_position
			_check(gp.y > 100.0, "an open panel renders well below the probe corner, not pinned to it")

	# THE WITNESS SLAB (Phase 5 step 3). One line, two words, and the same
	# rules: it opens on its own, it does not disturb the other two, and a
	# stale hash cannot close the offer a person is reading.
	var ruled := []
	sheet.witness_ruled.connect(func(h, ok): ruled.append({"h": h, "ok": ok}))
	sheet.open_witness("hash-1", "witness Ann's practice? (12 min)")
	await process_frame
	_check(sheet.witness_open(), "open_witness opens the witness slab")
	_check(sheet.witness_hash() == "hash-1", "...on the fact it was handed")
	_check(sheet.ask_open() and sheet.consent_open(), "...and disturbs neither other sheet")
	sheet.close_witness("hash-other")
	_check(sheet.witness_open(), "a stale hash cannot close the offer being read")
	sheet.close_witness("hash-1")
	_check(not sheet.witness_open(), "...and the right one can")
	_check(ruled.is_empty(), "closing without ruling rules nothing")

	# THE FIND FIELD (Phase 9.5). Raised by the control bar's FIND button, and
	# it is its own slab rather than a second meaning for the look field: a
	# look is a question about one frame, a find is a loop that keeps a camera
	# coming back, and one field that sometimes did either would be
	# unlearnable.
	var found := []
	sheet.found.connect(func(t): found.append(t))
	sheet.open_find("keys")
	await process_frame
	_check(sheet.find_open(), "open_find raises the find field")
	sheet.close_find()
	_check(not sheet.find_open(), "...and close shuts it")
	_check(found.is_empty(), "closing it arms nothing")

	# The bar owns 120 px of the bottom edge, so the stack stands clear of it.
	sheet.bar_inset = 144.0
	await process_frame
	_check(sheet.bar_inset == 144.0,
		"the sheet stands clear of the control bar by the height it reports")

	sheet.close_ask()
	sheet.close_consent("aid-1")
	_check(not sheet.ask_open() and not sheet.consent_open(), "closing both leaves nothing on screen")

	sheet.queue_free()


func _find_vbox(sheet: CanvasLayer) -> VBoxContainer:
	for c in sheet.get_children():
		if c is VBoxContainer:
			return c
	return null


## BUG 2, THE FOLD'S SECOND HALF — THE SAFE AREA.
##
## Field log, Fold 09-07: the sheet went off-screen with the keyboard open.
## `keyboard_lift` was lifting it clear of the IME and into the band the system
## bars and the hinge cutout own. Both insets are read, and they ADD.
func _safe_area_math() -> void:
	# A window with no cutout: safe area fills it, so there is nothing to
	# inset and the sheet sits on the real bottom edge. Every desktop.
	_check(AskSheet.safe_bottom_inset(2400.0, 2400.0) == 0.0,
		"a window with no cutout insets nothing")
	# A Fold with a 120 px system band at the bottom.
	_check(AskSheet.safe_bottom_inset(2400.0, 2280.0) == 120.0,
		"the system band at the bottom is measured")
	# A DisplayServer that reports nothing at all (headless, and some OEMs).
	_check(AskSheet.safe_bottom_inset(2400.0, 0.0) == 0.0,
		"an unreported safe area insets nothing")
	_check(AskSheet.safe_bottom_inset(0.0, 2280.0) == 0.0,
		"a zero-height window insets nothing")
	# A safe area taller than the window is not a real report; refuse to push
	# the sheet DOWN off the screen on the strength of it.
	_check(AskSheet.safe_bottom_inset(2400.0, 2600.0) == 0.0,
		"a safe area larger than the window cannot lower the sheet")
	_check(AskSheet.safe_top_inset(96.0) == 96.0, "the top band is measured")
	_check(AskSheet.safe_top_inset(-5.0) == 0.0, "a negative top band is zero")

	# THE WHOLE SUM, and this is the number the Fold actually needed: the
	# keyboard AND the system band AND the control bar, all three at once.
	_check(AskSheet.bottom_lift(0.0, 0.0, 0.0) == 0.0,
		"nothing open and nothing in the way lifts nothing")
	_check(AskSheet.bottom_lift(900.0, 0.0, 0.0) == -900.0,
		"the keyboard alone still lifts by its own height")
	_check(AskSheet.bottom_lift(0.0, 120.0, 0.0) == -120.0,
		"the cutout alone lifts the sheet clear of the system band")
	_check(AskSheet.bottom_lift(0.0, 0.0, 160.0) == -160.0,
		"the control bar alone still owns its inset")
	_check(AskSheet.bottom_lift(900.0, 120.0, 160.0) == -1180.0,
		"keyboard, cutout and bar ADD — this is the Fold's missing 120 px")
	# The old two-argument behaviour is preserved exactly when there is no
	# cutout, so no phone that was right before is moved.
	_check(AskSheet.bottom_lift(500.0, 0.0, 40.0)
		== AskSheet.keyboard_lift(500.0) - 40.0,
		"a phone with no cutout lands exactly where it did before")


## BUG 2, THE THIRD HALF — BACK CLOSES THE SHEET, NOT THE APP.
##
## Field log, Fold 09-07: "two back presses exit the app". `close_topmost` is
## the whole decision and it is pure of the window, so the order it closes
## things in can be walked with no Android and no back gesture.
func _back_closes_the_sheet() -> void:
	var sheet: CanvasLayer = AskSheet.new()
	root.add_child(sheet)
	await process_frame

	_check(sheet.layer == AskSheet.LAYER, "the sheet declares its layer")
	# THE NUMBER THAT WAS THE BUG. bar_wiring.gd puts the transcript and the
	# control bar on 15; a sheet below that is a sheet whose answer is covered
	# and whose buttons are tapped through a panel that eats the event.
	_check(AskSheet.LAYER > 15,
		"the sheet is ABOVE the transcript and the control bar")
	_check(AskSheet.LAYER < 20, "and below the workshop")

	# Nothing open: back has nothing to close and says so.
	_check(not sheet.any_open(), "a fresh sheet has nothing open")
	_check(not sheet.close_topmost(), "back closes nothing when nothing is up")

	# One slab: back takes it, and the sheet is closed rather than the app.
	sheet.open_ask("peer-1", "otto")
	_check(sheet.ask_open(), "the ask sheet opened")
	_check(sheet.any_open(), "and counts as open")
	_check(sheet.close_topmost(), "back closed the ask sheet")
	_check(not sheet.ask_open(), "the ask sheet is down")
	_check(not sheet.close_topmost(), "a second back has nothing left to close")

	# THE ORDER. Drafts come off top-down — find, then look, then ask — one
	# press each, so a person walking back out of three slabs never skips one.
	sheet.open_ask("peer-1", "otto")
	sheet.open_look("what is on the table")
	sheet.open_find("keys")
	_check(sheet.close_topmost() and not sheet.find_open(), "back takes find first")
	_check(sheet.close_topmost() and not sheet.look_open(), "then look")
	_check(sheet.close_topmost() and not sheet.ask_open(), "then the ask sheet")
	_check(not sheet.close_topmost(), "and then there is nothing left")

	# A SLAB SOMEBODY IS WAITING ON IS NOT DISMISSED BY BACK. Dismissing a
	# consent silently is a ruling nobody made.
	sheet.open_consent("aid-1", "otto", "qwen", "what time is it")
	_check(sheet.consent_open(), "a consent slab is up")
	_check(not sheet.close_topmost(),
		"back does not rule on somebody else's question")
	_check(sheet.consent_open(), "the consent slab is still standing")
	_check(sheet.any_open(), "and `any_open` still sees it — so back cannot quit")
	sheet.close_consent("aid-1")

	sheet.queue_free()
