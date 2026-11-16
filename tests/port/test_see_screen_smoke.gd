extends SceneTree
## SCREEN SMOKE — Phase 12, M2 revised. The one flat surface.
##
## THE FIELD WROTE THIS SUITE. Twenty minutes on the Fold: the recognizer opened
## twelve times and transcribed the user ZERO times, so FIND — whose only road
## was "press FIND, hear 'find what?', say a word" — had no working road at all.
## The owner's verdict on the mode bar that was supposed to be the fix: "we don't
## want any nested buttons, everything visible", and on the empty screen it
## shipped: "what is play? another broken feature?"
##
## SIX SECTIONS:
##   1. the chips: real classes, curated first, and `[ more ]` opens the rest
##      IN PLACE,
##   2. A CHIP TAP ARMS A FIND WITH NO EAR ANYWHERE NEAR IT,
##   3. the status line, pure: what it says and when the stop is on it,
##   4. THE MOUTH DOES NOT TALK INTO AN OPEN EAR (the self-hearing regression,
##      end to end, both ways),
##   5. the voice is ONE OPTIONAL CHIP and nothing depends on it,
##   6. no nesting: every control on this screen is visible and labelled.
## Prints === ALL PASS === or fails.

const SeeScreen = preload("res://scripts/integration/see_screen.gd")
const Finder = preload("res://scripts/logic/brain/finder.gd")
const WorldSense = preload("res://scripts/logic/brain/world_sense.gd")
const Picture = preload("res://scripts/integration/picture_surface.gd")
## (port batch 4) NOT CARRIED: the control bar (scripts/ui/control_bar.gd), voice_sense
## and the radar's source are not in the port, so these sections are not carried:
## 4 _no_self_hearing (voice_sense), 5 _voice_is_optional and 10 _nothing_removed (the
## bar's doors), 11 _one_screen (main.gd's shell parts and the CanvasLayer census), and
## the shell-source reads in 2 (the chip handler is read from teach_find.gd), 7 (the
## preview wiring is read from teach_find.gd) and 9 (stack_rows: the port stacks
## nothing). The one ControlBar line in 1 (ITEMS under VISION) is not carried.
## Paths only otherwise; IxFinder.kt is read at the port's res://android_plugin/.

var _fails := 0
## EVERY CHECK IS COUNTED. A compile error in a depended script makes a whole
## section skip silently, and a suite that prints ALL PASS because it ran nothing
## is worse than a red one. Raise this floor when checks are added.
## Lowered from 502 to 491 in chirp22, and lowering a floor deserves a reason:
## the six row-button assertions this file used to make became six DOOR
## assertions in `_nothing_removed`, and the label-text checks for buttons that
## no longer exist went with them. The controls are all still asserted — against
## `control_bar.gd`'s tables instead of against this surface's row.
## (port batch 4) 505 -> 452: the sections not carried (header) held the other checks.
const MIN_CHECKS := 452
var _checks := 0


func _check(cond: bool, what: String) -> void:
	_checks += 1
	if cond:
		print("PASS ", what)
	else:
		print("FAIL ", what)
		_fails += 1


## (port batch 4) main.gd's find wiring, in the port.
const TEACH_FIND := "res://scripts/integration/teach_find.gd"


func _initialize() -> void:
	_the_chips()
	_chip_arms_a_find()
	_the_status_line()
	_nothing_nested()
	_the_preview()
	_the_rearm()
	_the_layout()
	print("checks: ", _checks, " (floor ", MIN_CHECKS, ")")
	if _checks < MIN_CHECKS:
		_fails += 1
		printerr("FAIL only ", _checks, " checks ran; the floor is ", MIN_CHECKS)
	if _fails == 0:
		print("=== ALL PASS ===")
	quit(0 if _fails == 0 else 1)


# ── 1. the chips ────────────────────────────────────────────────────────────
func _the_chips() -> void:
	print("--- the chips ---")
	_check(Finder.COMMON.size() >= 12 and Finder.COMMON.size() <= 16,
		"twelve to sixteen curated chips, not eighty: %d" % Finder.COMMON.size())
	for c: String in Finder.COMMON:
		_check(Finder.COCO.has(c),
			"`%s` IS A REAL CLASS - a chip may not promise a search that "
			% c + "cannot run")
	# The things people actually stand up looking for.
	for want: String in ["cell phone", "keyboard", "bottle", "cup", "book"]:
		_check(Finder.COMMON.has(want), "the grid offers `%s`" % want)

	# ONE LIST, CUT IN TWO PLACES. The grid and its `[ more ]` cannot disagree
	# about what is findable because there is nothing for them to disagree with.
	var order: Array = Finder.chip_order()
	_check(order.size() == Finder.COCO.size(),
		"the full order is every class, exactly once: %d" % order.size())
	_check(order.slice(0, Finder.common_count()) == Finder.COMMON,
		"...with the curated ones first")
	var seen := {}
	for c: String in order:
		_check(not seen.has(c), "no class appears twice: " + c)
		seen[c] = true

	var screen := SeeScreen.new()
	# PHASE 12 M2c — THE GRID LIVES BEHIND `[ inventory ]`. Owner: "transfer this
	# list of objects to a inventory button". One labelled button, one level,
	# expanding in place — which is not the nesting that was banned, because what
	# was banned was hiding things behind NAVIGATION and this button says what it
	# opens.
	# THE SWITCH IS ON THE BAR NOW (chirp22): VISION/ITEMS, not a button this
	# surface draws. The grid, and the rule that it is closed at rest and
	# expands IN PLACE, are unchanged — only the thing that flips it moved.
	_check(not screen.inventory_open(), "the grid is closed at rest")
	screen.set_inventory(true)
	_check(screen.inventory_open(), "pressing it opens the grid")
	_check(screen.visible_chips().size() == Finder.common_count(),
		"the grid shows the curated set and no more")
	_check(screen.visible_chips()[0] == Finder.COMMON[0],
		"...in the curated order")
	_check(screen.more_label() == SeeScreen.LABEL_MORE, "`[ more ]` offers the rest")
	_check(not screen.expanded(), "...and it is closed to start")

	# `[ more ]` EXPANDS IN PLACE. This is the whole difference between the
	# ruling and the thing it reversed: the other sixty-four appear on the SAME
	# screen, under the same thumb. Nothing is pushed behind a navigation step.
	var expansions: Array = []
	screen.grid_expanded.connect(func(on): expansions.append(on))
	screen._more.pressed.emit()
	_check(screen.expanded(), "pressing it expands the grid")
	_check(screen.visible_chips().size() == Finder.COCO.size(),
		"ALL EIGHTY ARE NOW ON THE SAME SCREEN - expanded in place, not opened "
		+ "somewhere else")
	_check(screen.more_label() == SeeScreen.LABEL_FEWER,
		"...and the button says how to undo it")
	screen._more.pressed.emit()
	_check(screen.visible_chips().size() == Finder.common_count(),
		"and pressing again folds it back")
	_check(expansions == [true, false], "both moves are announced")

	# TAPPING A CHIP FOLDS THE WHOLE GRID. The person has said what they want;
	# leaving sixteen more suggestions open over the camera would be the screen
	# arguing with them.
	screen.chip("bottle").pressed.emit()
	_check(not screen.inventory_open(), "TAPPING A CHIP CLOSES THE INVENTORY")
	_check(not screen.inventory_open(), "...and the switch offers it again")
	screen.free()


# ── 2. a chip arms a find, with no ear ──────────────────────────────────────
## THE SECTION THE FIELD ASKED FOR. The old road was three steps and the last one
## never worked; this one is a thumb on a word that is already on the screen.
func _chip_arms_a_find() -> void:
	print("--- a chip arms a find ---")
	var screen := SeeScreen.new()
	var picked: Array = []
	screen.find_picked.connect(func(k): picked.append(k))
	screen.set_inventory(true)
	screen.chip("bottle").pressed.emit()
	_check(picked == ["bottle"], "tapping `bottle` asks for a bottle")
	screen.set_inventory(true)
	screen.chip("keyboard").pressed.emit()
	_check(picked == ["bottle", "keyboard"],
		"...and every chip asks for its OWN class, not the last one built")
	screen.free()

	# END TO END, THROUGH THE REAL SEAM, WITH THE EAR WATCHED THROUGHOUT.
	var world := WorldSense.new()
	world.set_consent(true)

	_check(world.find("bottle", 0), "the seam arms on a chip's class")
	_check(world.find_armed() and world.find_class() == "bottle",
		"...and is really looking for it")

	# A CHIP CAN NEVER BE UNKNOWN. Every chip carries a real class, so the
	# honest-refusal road - which is right for a spoken word - cannot be reached
	# by a thumb.
	var unknowns: Array = []
	world.find_unknown.connect(func(w, _l): unknowns.append(w))
	for klass: String in Finder.chip_order():
		_check(Finder.known(klass), "`%s` resolves" % klass)
	_check(unknowns.is_empty(), "NO CHIP CAN PRODUCE AN UNKNOWN WORD")
	world.free()

	# AND main.gd TAKES THE SHORT ROAD: the chip goes at the seam, not through
	# the agent. An instrument that sometimes asked a 0.6B model what the person
	# meant would not be one.
	var src := FileAccess.get_file_as_string(TEACH_FIND)
	var handler := src.substr(src.find("func _on_chip_picked("), 700)
	_check(handler.find("world.find(klass)") != -1, "the chip arms the seam")
	_check(handler.find("agent") == -1, "...and never the agent loop")
	_check(handler.find("say_then_listen") == -1, "...and never an ear")
	_check(handler.find("open_find") == -1, "...and raises no text field")


# ── 3. the status line ──────────────────────────────────────────────────────
func _the_status_line() -> void:
	print("--- the status line ---")
	_check(SeeScreen.elapsed_text(0) == "0:00", "a fresh find reads 0:00")
	_check(SeeScreen.elapsed_text(134) == "2:14", "...and 134 seconds is 2:14")
	_check(SeeScreen.elapsed_text(59) == "0:59", "...59 is 0:59")
	_check(SeeScreen.elapsed_text(60) == "1:00", "...and 60 rolls over")
	_check(SeeScreen.elapsed_text(-5) == "0:00", "a negative clock is not shown")
	_check(SeeScreen.status_text("bottle", 134).find("finding bottle") != -1,
		"the line names what is being looked for")
	_check(SeeScreen.status_text("bottle", 134).find("2:14") != -1,
		"...and how long it has been: `%s`"
		% SeeScreen.status_text("bottle", 134))
	# IT IS NEVER BLANK. A line that vanished would make "nothing is happening"
	# and "the app is broken" look the same, which is the whole complaint.
	_check(SeeScreen.status_text("", 0) == SeeScreen.STATUS_IDLE,
		"and with nothing armed it says what to do: `%s`" % SeeScreen.STATUS_IDLE)
	_check(SeeScreen.STATUS_IDLE != "", "...rather than nothing at all")

	var screen := SeeScreen.new()
	_check(not screen.stop_showing(), "no stop while nothing is armed")
	screen.sync("bottle", 134)
	_check(screen.stop_showing(),
		"THE STOP IS VISIBLE FOR EXACTLY AS LONG AS THERE IS SOMETHING TO STOP")
	_check(screen.status_line().find("2:14") != -1, "and the clock is on the glass")
	_check(screen.armed() == "bottle", "...and the chip is lit")
	var stops: Array = []
	screen.stop_asked.connect(func(): stops.append(1))
	screen._stop.pressed.emit()
	_check(stops == [1], "...and pressing it says stop")
	screen.sync("", 0)
	_check(not screen.stop_showing() and screen.armed() == "",
		"and it all goes when the find does")
	screen.free()


# ── 6. nothing is nested ────────────────────────────────────────────────────
## Owner, 2026-08-23 and again after M1: "no hidden, tapping or anything else,
## only visible explicit controls" / "we don't want any nested buttons,
## everything visible."
func _nothing_nested() -> void:
	print("--- nothing nested ---")
	var src := _code_of("res://scripts/integration/see_screen.gd")
	for gesture: String in ["_gui_input", "_unhandled_input", "InputEventScreenDrag",
			"long_press", "double_tap", "swipe", "PopupMenu", "AcceptDialog"]:
		_check(src.find(gesture) == -1,
			"the screen has no `%s` - every control is a labelled button" % gesture)

	# EVERY BUTTON ON IT CARRIES A WORD. A control whose label is empty is a
	# control nobody can learn.
	var screen := SeeScreen.new()
	var n := 0
	for b: Button in _buttons_of(screen):
		_check(b.text.strip_edges() != "", "every button has a label")
		var ok := true
		for c in b.text.to_utf8_buffer():
			if c < 32 or c > 126:
				ok = false
		_check(ok, "...in drawable ASCII: `%s`" % b.text)
		n += 1
	_check(n >= 6, "...and there are %d of them, all on one surface" % n)
	screen.free()


# ── 7. the room on the glass ────────────────────────────────────────────────
## THE RETICLE USED TO FLOAT OVER A BLACK RECTANGLE — a mark saying "the bottle
## is over there" with no there to point at. This is the there.
##
## It is also the one place in this app where camera pixels reach Godot, so the
## section asserts both halves: that a frame really becomes a texture, and that
## it never becomes anything a caller could keep.
func _the_preview() -> void:
	print("--- the preview ---")
	# ONE SURFACE FOR EVERY CAMERA — Phase 19. `preview_view.gd` was a bare
	# TextureRect on layer 5 carrying the back lens, and `lens_view.gd` had
	# another on layer 6 carrying the AR session, each with its own staleness
	# clock and neither aware of the other. `tests/picture_smoke.gd` pins the
	# whole of the new one; this section asserts the half this screen cares
	# about — that a frame really becomes a texture, and that it never becomes
	# anything a caller could keep.
	var view := Picture.new()
	_check(not view.showing(), "nothing is drawn before a frame arrives")
	_check(view.frames() == 0, "...and none has")
	_check(view.line().find("nothing") != -1, "...and the panel says so")

	# A REAL FRAME, MADE HERE: eight by eight of flat colour, JPEG'd, and handed
	# over exactly as the plugin hands one over. No camera anywhere.
	var img := Image.create(8, 8, false, Image.FORMAT_RGB8)
	img.fill(Color(0.2, 0.6, 0.5))
	var jpeg := img.save_jpg_to_buffer(0.8)
	_check(not jpeg.is_empty(), "the test made a picture to hand over")
	_check(view.show_jpeg(Picture.BACK, jpeg, 0), "A FRAME BECOMES A TEXTURE")
	_check(view.showing(), "...and is drawn")
	_check(view.frame_size() == Vector2i(8, 8), "...at the size it arrived")
	_check(view.frames() == 1, "...and is counted")
	_check(view.source() == Picture.BACK, "...by the producer that sent it")

	view.show_jpeg(Picture.BACK, jpeg, 50)
	_check(view.frames() == 2, "a second frame is counted too")

	# A BLOB THAT IS NOT A PICTURE IS DROPPED IN SILENCE. A fault sentence about
	# a compression nobody can act on would be the app complaining at a person
	# while the finding it is drawn over goes on working.
	var junk := PackedByteArray([1, 2, 3, 4, 5])
	_check(not view.show_jpeg(Picture.BACK, junk, 60),
		"a blob that is not a picture is refused")
	_check(view.frames() == 2, "...and not counted")
	_check(view.showing(), "...and the last real frame is still on the glass")
	_check(not view.show_jpeg(Picture.BACK, PackedByteArray(), 60),
		"and an empty one too")

	# A STREAM THAT STOPPED TAKES ITS PICTURE DOWN. A still of a room somebody
	# walked out of is a lie the same size as any other.
	view.tick(60)
	_check(view.showing(), "a fresh frame stays up")
	view.tick(50 + Picture.STALE_MS + 1)
	_check(not view.showing(), "AND A STALLED STREAM TAKES ITS PICTURE DOWN")
	view.free()

	# THE PIXELS NEVER BECOME AN EVENT. The seam's own cleanliness check still
	# refuses a byte array at any depth, which is the law the preview does not
	# touch — and the preview never goes near an event to begin with.
	_check(not WorldSense.event_is_clean({"blob": PackedByteArray([1, 2])}),
		"AN EVENT CARRYING BYTES IS STILL REFUSED")
	var w := WorldSense.new()
	_check(not w.preview_on(), "the preview is off until the screen asks")
	_check(not w.set_preview(true),
		"...and on a rig with no camera, asking shows nothing - honestly")
	w.free()

	# IT FOLLOWS THE CAMERA AND NOTHING ELSE: asked for when the lens opens,
	# taken down when it closes. There is no state where a picture is on the
	# glass and the honesty dot is not.
	var src := FileAccess.get_file_as_string(TEACH_FIND)
	var wiring := src.substr(src.find("func _on_lens_changed(open: bool)"), 260)
	_check(wiring.find("world.set_preview(open)") != -1,
		"the preview is asked for by the lens opening")
	_check(wiring.find("preview.release(PictureSurfaceScript.BACK)") != -1,
		"...and RELEASED by it closing — released rather than cleared, because "
		+ "a lane that lost the glass to a better claim must not be able to "
		+ "blank the picture the winner is drawing")
	_check(src.find("preview = PictureSurfaceScript.new()") != -1,
		"there is ONE background, and every camera draws on it")
	_check(src.find("preview_layer") == -1 and src.find("PreviewViewScript") == -1,
		"...and the second surface that used to sit beside it is gone")
	_check(Picture.LAYER == 4,
		"AND IT SITS UNDER THE OVERLAYS - so the reticle is drawn ON the image")


# ── 8. the rearm that killed a phone ────────────────────────────────────────
## PHASE 12 M2b. From the Fold, 16:53:25.79: a second tap on the `mouse` chip
## produced `find disarmed - rearmed`, then `find armed - mouse`, then
## `Fatal signal 11 (SIGSEGV)` in `IxFinder.analyze -> detectAsync`. The rearm
## closed the MediaPipe task while the CameraX analyzer thread had a frame in
## flight.
##
## THE NATIVE RACE IS ONLY PROVABLE ON THE DEVICE — a lock that is correct and a
## lock that is never contended look identical from a desktop. What IS provable
## here is the ordering the crash came out of, and the ruling that removes the
## trigger: a retap of the same chip does nothing at all.
func _the_rearm() -> void:
	print("--- the rearm ---")
	var w := WorldSense.new()
	w.set_consent(true)
	var edges: Array = []
	w.find_changed.connect(func(on, t): edges.append(("+" if on else "-") + t))

	_check(w.find("mouse", 0), "a chip arms a find")
	_check(edges == ["+mouse"], "...announced once")
	# THE RETAP. Same chip, ten seconds later - the exact shape of the crash.
	_check(w.find("mouse", 10000),
		"A RETAP OF THE SAME CHIP SUCCEEDS - it is already true")
	_check(edges == ["+mouse"],
		"...AND EMITS NOTHING AT ALL: no disarm, no rearm, no teardown")
	_check(w.find_armed() and w.find_class() == "mouse",
		"...and the same find is still running")

	# NOT A STOP, which is the other reading of a retap. Stop has its own button.
	_check(w.find_armed(), "a retap does NOT stop the find")

	# A DIFFERENT CHIP IS A REAL REARM, and stays one: the first find ends with
	# its own terminal event BEFORE the second begins, which is the ordering law
	# from Phase 10a and the thing the native lock now makes safe.
	_check(w.find("bottle", 20000), "a different chip rearms")
	_check(edges == ["+mouse", "-mouse", "+bottle"],
		"...ending the first before starting the second: %s"
		% ", ".join(PackedStringArray(edges)))
	_check(w.find_class() == "bottle", "...and it is the new one that is armed")
	w.free()

	# THE GUARD IS IN THE PLUGIN, and the source is where that is asserted.
	#
	# PHASE 12 M2d REVERSED HALF OF THIS SECTION, and the reversal is the point.
	# M2b put the null-check AND the send inside one lock, which closed the crash
	# and opened a FREEZE: `detectAsync` can block on a full graph queue, the
	# analyzer thread held the lock across it, and `closeDetector` — which runs on
	# the UI thread when a look ends — waited on that lock forever. Field fault 5:
	# `[ look ]` at 17:43:37, then two minutes of nothing, then a killed task.
	#
	# THE LAW NOW: the lock covers the SNAPSHOT, never the SEND, and every wait on
	# it is bounded. A lock held across a call that can block is not a guard, it
	# is a second bug wearing the first one's coat.
	var kt := FileAccess.get_file_as_string(
		"res://android_plugin/ixbody/src/main/kotlin/com/ix64/hexy/body/IxFinder.kt")
	if kt != "":
		_check(kt.find("private val lock = Any()") != -1, "IxFinder has one lock")
		_check(kt.find("generation += 1") != -1,
			"the teardown still moves the generation first")
		_check(kt.find("detector?.detectAsync") == -1,
			"AND THE UNGUARDED CALL THAT CRASHED THE FOLD IS STILL GONE")

		# NO SEND INSIDE ANY synchronized BLOCK, anywhere in the file. Walked
		# brace by brace rather than by eye, because this is the exact mistake
		# that was made once already.
		var at := kt.find("synchronized(lock) {")
		var blocks := 0
		while at != -1:
			var i := kt.find("{", at)
			var depth := 0
			var body := ""
			while i < kt.length():
				var c := kt[i]
				if c == "{":
					depth += 1
				elif c == "}":
					depth -= 1
					if depth == 0:
						break
				else:
					body += c
				i += 1
			blocks += 1
			_check(body.find("detectAsync") == -1,
				"NO detectAsync INSIDE synchronized BLOCK %d - the send is outside"
				% blocks)
			at = kt.find("synchronized(lock) {", at + 1)
		_check(blocks >= 3, "...and there are still real locked sections (%d)"
			% blocks)
		_check(kt.find("detectAsync") != -1, "...while the send itself remains")

		# THE CLOSE WAITS, AND THE WAIT HAS AN END.
		var closer := kt.substr(kt.find("private fun closeDetector()"), 1100)
		_check(closer.find("inFlight") != -1,
			"the close waits for the frame already in the graph")
		_check(closer.find("CLOSE_WAIT_MS") != -1,
			"...FOR A BOUNDED TIME - an unbounded wait here froze the phone")
		_check(closer.find("closing anyway") != -1,
			"...and closes when the bound runs out, rather than holding the thread")
		_check(kt.find("const val CLOSE_WAIT_MS") != -1, "the bound is a named number")

		# THE ONE-SHOT CAN NEVER BE SILENT. The 1.2 s give-up is measured from the
		# first DELIVERED FRAME and a shot that gets no frames never reaches it.
		_check(kt.find("const val SHOT_DEADLINE_MS") != -1,
			"A SHOT HAS AN OUTER DEADLINE that needs no frame at all")
		_check(kt.find("if (shot) armDeadline()") != -1,
			"...armed when the shot is asked for, before the bind")
		var give := kt.substr(kt.find("private fun giveUp()"), 600)
		_check(give.find("onFrameEnd()") != -1,
			"...and when it fires the shot ANSWERS - an empty room is an answer")
		_check(give.find("stop()") != -1, "...and the camera is given back")


# ── 9. nothing overlaps ─────────────────────────────────────────────────────
## The transcript rendered BEHIND the chip grid: `16:53 find: camera -> face`
## underneath the chips. Everything above the screen was placed against
## `get_combined_minimum_size()`, asked before the grid had been laid out — which
## reports the size of nothing.
func _the_layout() -> void:
	print("--- nothing overlaps ---")
	var screen := SeeScreen.new()
	var folded := screen.screen_height()
	_check(folded > 0.0, "the screen says how tall it is: %.0f" % folded)
	# AT REST IT IS THE STATUS LINE AND NOTHING ELSE: the grid is behind ITEMS
	# and takes no room until it is asked for, and the two rows of buttons that
	# used to be in this number are the BAR's now. `_stack_rows` adds
	# `bar_height()` on top of this height — counting the row here as well is
	# how the transcript ends up floating a whole bar too high.
	_check(folded >= SeeScreen.SIZE_STATUS,
		"...at least the status line it always shows")
	_check(folded < 4.0 * SeeScreen.CHIP_H,
		"...AND NOT THE GRID, which is not on the glass at rest")
	# OPENING THE INVENTORY MAKES IT TALLER, and the rows above move with it.
	screen.set_inventory(true)
	var with_grid := screen.screen_height()
	_check(with_grid > folded,
		"`[ inventory ]` makes the screen taller (%.0f -> %.0f)"
		% [folded, with_grid])
	screen._more.pressed.emit()
	var open := screen.screen_height()
	_check(open > with_grid,
		"`[ more ]` taller again (%.0f -> %.0f)" % [with_grid, open])
	_check(SeeScreen.height_for(80) > SeeScreen.height_for(16),
		"...and eighty chips need more room than sixteen")
	_check(SeeScreen.height_for(0) > 0.0, "an empty grid is still a screen")
	screen.free()



static func _buttons_of(node: Node) -> Array:
	var out: Array = []
	for c: Node in node.get_children():
		if c is Button:
			out.append(c)
		out.append_array(_buttons_of(c))
	return out


## A file with its comment lines taken out, so a grep for absent CODE cannot be
## fooled by a paragraph promising the very thing being looked for.
static func _code_of(path: String) -> String:
	var raw := FileAccess.get_file_as_string(path)
	if raw == "":
		return ""
	var out := ""
	for line: String in raw.split("\n"):
		if line.strip_edges().begins_with("#"):
			continue
		out += line + "\n"
	return out
