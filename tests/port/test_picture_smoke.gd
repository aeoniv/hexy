extends SceneTree
## THE ONE BACKGROUND — `scripts/ui/picture_surface.gd`, pinned headless.
##
## THE LAW (docs/SURFACE.md): one screen, and the camera is its background.
## There were two surfaces drawing camera pixels before this — a TextureRect on
## layer 5 for IxFinder's back-camera JPEGs and another inside `lens_view.gd` on
## layer 6 for ARCore's RGBA — each with its own staleness clock, its own stretch
## mode and its own idea of when to be visible, and neither aware of the other.
## The front camera would have been a third, once it had a picture at all.
##
## What is asserted, in order:
##   1. the priority: three producers, ranked, and the ranking is pure,
##   2. ONE AT A TIME: a lower producer pushing under a higher one is dropped,
##   3. the mirror: the front lens only, and it is a display convention,
##   4. staleness: a stream that stops takes its picture down,
##   5. release: a named producer letting go clears the glass, and one that has
##      already lost it cannot blank the winner's picture,
##   6. it is one layer, under everything, and it eats no touches,
##   7. NO DARK STATES (docs/SURFACE.md, owner 2026-09-04): a surface with no
##      producer shows a state card with words on it, the four causes read
##      differently, and a running take's countdown is on the glass.
## Prints === ALL PASS === or fails.

const Picture = preload("res://scripts/integration/picture_surface.gd")

var _fails := 0
## EVERY CHECK IS COUNTED. A suite that prints ALL PASS because it ran nothing is
## worse than a red one. Raise this floor when checks are added.
const MIN_CHECKS := 71
var _checks := 0


func _check(cond: bool, what: String) -> void:
	_checks += 1
	if cond:
		print("PASS ", what)
	else:
		_fails += 1
		printerr("FAIL ", what)


func _initialize() -> void:
	_priority()
	_one_at_a_time()
	_the_mirror()
	_staleness()
	_release()
	_the_surface()
	_the_state_card()
	print("")
	print("checks: ", _checks, " (floor ", MIN_CHECKS, ")")
	if _checks < MIN_CHECKS:
		_fails += 1
		printerr("FAIL only ", _checks, " checks ran; the floor is ", MIN_CHECKS)
	if _fails == 0:
		print("=== ALL PASS ===")
	else:
		printerr("=== %d FAILED ===" % _fails)
	quit(1 if _fails > 0 else 0)


## A real RGBA buffer of the size it claims, and a real JPEG. Nothing here is a
## picture of anything; what matters is that the decode succeeds, because a
## surface that dropped every frame would pass half this suite otherwise.
static func _rgba(w: int, h: int) -> PackedByteArray:
	var b := PackedByteArray()
	b.resize(w * h * 4)
	b.fill(120)
	return b


static func _jpeg(w: int, h: int) -> PackedByteArray:
	var img := Image.create(w, h, false, Image.FORMAT_RGB8)
	img.fill(Color(0.4, 0.5, 0.6))
	return img.save_jpg_to_buffer(0.7)


# ── 1. the priority ─────────────────────────────────────────────────────────
func _priority() -> void:
	print("--- who outranks whom ---")
	_check(Picture.PRODUCERS.size() == 3, "three producers, and the list is closed")
	_check(Picture.PRODUCERS[0] == Picture.LENS,
		"the AR session is first — while it is up, it owns the camera")
	_check(Picture.PRODUCERS[1] == Picture.FACE,
		"the front lens second")
	_check(Picture.PRODUCERS[2] == Picture.BACK, "the back lens third")
	_check(Picture.rank_of("nobody") == Picture.PRODUCERS.size(),
		"AN UNKNOWN PRODUCER IS THE WORST, never the best - a name nobody "
		+ "decided about may not take the glass from one somebody did")

	# Pure, so the whole policy is assertable with no texture and no camera.
	_check(Picture.may_draw("", Picture.BACK), "an empty glass is anybody's")
	_check(Picture.may_draw(Picture.BACK, Picture.BACK),
		"and the one already drawing may go on drawing")
	_check(Picture.may_draw(Picture.BACK, Picture.LENS),
		"the lens takes the glass off the back preview")
	_check(not Picture.may_draw(Picture.LENS, Picture.BACK),
		"...and never the other way round")
	_check(Picture.may_draw(Picture.BACK, Picture.FACE),
		"the front lens outranks the back one")
	_check(not Picture.may_draw(Picture.FACE, Picture.BACK),
		"...and not the reverse")


# ── 2. one producer at a time ───────────────────────────────────────────────
func _one_at_a_time() -> void:
	print("--- one at a time ---")
	var p := Picture.new()
	_check(p.source() == "" and not p.showing(),
		"nothing is showing at the start, and nobody owns the glass")

	_check(p.show_jpeg(Picture.BACK, _jpeg(64, 48), 0), "the back preview draws")
	_check(p.source() == Picture.BACK and p.showing(), "...and owns the glass")
	_check(p.frame_size() == Vector2i(64, 48), "...at the size it really was")

	_check(p.show_lens(_rgba(32, 24), 32, 24, 10),
		"THE LENS TAKES IT — a session that is up owns the camera")
	_check(p.source() == Picture.LENS, "...and the glass is the lens's")

	_check(not p.show_jpeg(Picture.BACK, _jpeg(64, 48), 20),
		"AND THE BACK PREVIEW IS DROPPED UNDER IT — not queued, not blended")
	_check(not p.show_jpeg(Picture.FACE, _jpeg(64, 48), 20),
		"...and so is the front one")
	_check(p.source() == Picture.LENS, "...the glass did not change hands")
	_check(p.frames_from(Picture.BACK) == 1,
		"...and the dropped frame was not counted as drawn")

	# A malformed buffer is dropped in silence and changes nothing: a fault
	# sentence about a byte count is the app complaining at somebody who cannot
	# act on it.
	var before: int = p.frames()
	_check(not p.show_lens(_rgba(4, 4), 32, 24, 30),
		"a buffer that does not match its own claimed size is refused")
	_check(not p.show_jpeg(Picture.LENS, _jpeg(8, 8), 30),
		"a JPEG under the LENS name is refused - that producer is RGBA")
	_check(p.frames() == before, "...and neither counted as a frame")
	p.free()


# ── 3. the mirror ───────────────────────────────────────────────────────────
## A person watching themselves expects a mirror; every other camera is pointed
## at the world, where mirroring would be a lie about which way to turn.
func _the_mirror() -> void:
	print("--- the mirror ---")
	var p := Picture.new()
	p.show_jpeg(Picture.BACK, _jpeg(32, 24), 0)
	_check(not p.mirrored(), "the BACK lens is not mirrored")
	p.show_jpeg(Picture.FACE, _jpeg(32, 24), 10)
	_check(p.mirrored(), "THE FRONT LENS IS - the glass behaves like a mirror")
	p.show_lens(_rgba(32, 24), 32, 24, 20)
	_check(not p.mirrored(), "and the AR room is not, or every arrow points wrong")
	_check(Picture.MIRRORED.size() == 1,
		"exactly one producer is mirrored, and it is named in one place")
	p.free()


# ── 4. staleness ────────────────────────────────────────────────────────────
func _staleness() -> void:
	print("--- a stream that stopped ---")
	var p := Picture.new()
	_check(p.stale(0), "an empty surface is stale, not fresh")
	p.show_jpeg(Picture.BACK, _jpeg(32, 24), 1000)
	_check(not p.stale(1000), "a frame just in is live")
	_check(not p.stale(1000 + Picture.STALE_MS - 1), "...and still live just under the line")
	_check(p.stale(1000 + Picture.STALE_MS + 1), "...and stale just over it")
	p.tick(1000 + Picture.STALE_MS + 1)
	_check(not p.showing(),
		"A STREAM THAT STOPPED TAKES ITS PICTURE DOWN - a still of a room "
		+ "somebody walked out of is a lie the same size as any other")
	_check(p.source() == "", "...and nobody owns the glass any more")
	_check(p.frame_size() == Vector2i.ZERO,
		"...and the picture is FORGOTTEN, not merely hidden")
	p.free()


# ── 5. letting go ───────────────────────────────────────────────────────────
func _release() -> void:
	print("--- letting go ---")
	var p := Picture.new()
	p.show_jpeg(Picture.BACK, _jpeg(32, 24), 0)
	p.release(Picture.BACK)
	_check(not p.showing() and p.source() == "",
		"a producer letting go clears the glass")

	# THE ONE THAT MATTERS. A lane that lost the camera to a better claim must
	# not be able to blank the picture the winner is drawing — its own release,
	# on the way down, would otherwise take the winner's frame with it. That is
	# the same shape as the broker's "only the holder may release".
	p.show_lens(_rgba(16, 16), 16, 16, 10)
	p.release(Picture.BACK)
	_check(p.showing() and p.source() == Picture.LENS,
		"A RELEASE BY SOMEBODY WHO LOST THE GLASS CHANGES NOTHING")
	p.release(Picture.LENS)
	_check(not p.showing(), "...and the real holder's release does")

	# The signal is how the panel and the transcript learn about it, and it
	# fires on the CHANGE rather than per frame.
	var seen: Array = []
	p.source_changed.connect(func(who: String): seen.append(who))
	p.show_jpeg(Picture.BACK, _jpeg(16, 16), 20)
	p.show_jpeg(Picture.BACK, _jpeg(16, 16), 30)
	p.show_jpeg(Picture.FACE, _jpeg(16, 16), 40)
	p.clear()
	_check(seen == [Picture.BACK, Picture.FACE, ""],
		"the glass changing hands is three lines, not five: %s"
		% ", ".join(PackedStringArray(seen)))
	p.free()


# ── 6. the surface itself ───────────────────────────────────────────────────
func _the_surface() -> void:
	print("--- the surface ---")
	var p := Picture.new()
	_check(p is CanvasLayer, "it is one CanvasLayer")
	_check(p.layer == Picture.LAYER and Picture.LAYER == 4,
		"...at 4, beneath the overlays at 8, the sheet at 10 and the bar at 15")
	_check(p.get_child_count() == 2,
		"...with two children - the picture, and the card that explains its "
		+ "absence; a background is those two or it is a stack")
	var view := p.get_child(0) as TextureRect
	_check(view != null, "...and that child is the TextureRect")
	_check(view.mouse_filter == Control.MOUSE_FILTER_IGNORE,
		"IT EATS NO TOUCHES. A Control defaults to STOP, and a full-rect one "
		+ "that stops input is a screen where nothing below it can be pressed")
	_check(view.anchor_right == 1.0 and view.anchor_bottom == 1.0,
		"...and it fills the glass, because it IS the glass")

	# The panel line names what is on the glass and whether it is live. A row
	# that said nothing when nothing was showing would make "no camera" and "the
	# panel is broken" look the same.
	_check(p.line().find("nothing") != -1
			and p.line().find(Picture.SAY_NOTHING) != -1,
		"the panel row says `nothing` rather than going blank: `%s`" % p.line())
	p.show_jpeg(Picture.FACE, _jpeg(32, 24), 0)
	var l: String = p.line()
	_check(l.find("face") != -1 and l.find("32x24") != -1
			and l.find("mirrored") != -1,
		"...and names the producer, the shape and the mirror: `%s`" % l)
	p.free()


# ── 7. no dark states ───────────────────────────────────────────────────────
## docs/SURFACE.md, THE LAW OF THE DARK. The field fault: during a field test
## the glass went black for a whole minute with no words on it. Nothing was
## broken — a take had seized the front lens — but a take recording, a
## consent switched off, a lane that lost the lens and a phone that is simply
## idle were four different facts drawn as one black rectangle.
func _the_state_card() -> void:
	print("--- no dark states ---")

	# The words are pure: no node, no camera, no broker, no clock.
	var idle: String = Picture.words_for({})
	_check(idle != "", "an empty fact still has a sentence: `%s`" % idle)
	_check(idle == Picture.SAY_NOTHING,
		"...and it is `no camera open`, which is a state and not a failure")

	var rec: String = Picture.words_for({"holder": "rig", "take_left_ms": 42000})
	_check(rec.find("recording") != -1, "a take says `recording`: `%s`" % rec)
	_check(rec.find("0:42") != -1,
		"...AND CARRIES THE COUNTDOWN, so a dark minute is a legible minute")
	var rec2: String = Picture.words_for({"holder": "rig", "take_left_ms": 61500})
	_check(rec2.find("1:02") != -1,
		"...counting in minutes and seconds, rounded up: `%s`" % rec2)
	_check(Picture.words_for({"holder": "rig", "take_left_ms": -1})
			.find("recording") != -1,
		"...and a take with no scheduled end still says it is recording")

	var off: String = Picture.words_for({"consent_off": "body"})
	_check(off.find("BODY") != -1 and off.find("consent is off") != -1,
		"A SWITCH THAT IS DOWN IS NAMED: `%s`" % off)
	_check(Picture.words_for({"consent_off": "vision"}).find("VISION") != -1,
		"...by its own name, so a person knows which toggle they threw")

	var why: String = Picture.words_for({"why": "look has the front lens"})
	_check(why == "look has the front lens",
		"THE BROKER OWNS ITS OWN WORDING - the card repeats `why_not`, it does "
		+ "not paraphrase it: `%s`" % why)
	var held: String = Picture.words_for({"holder": "look", "reason": "the AR stage"})
	_check(held.find("look") != -1 and held.find("the AR stage") != -1,
		"a bare holder is named with the reason standing on it: `%s`" % held)

	# THE FOUR CAUSES MUST READ DIFFERENTLY. This is the whole defect: one black
	# rectangle for four facts. Four sentences, four distinct strings.
	var four: Array = [idle, rec, off, why]
	var uniq := {}
	for w: String in four:
		uniq[w] = true
	_check(uniq.size() == 4,
		"THE FOUR CAUSES OF A DARK GLASS READ DIFFERENTLY, which is the "
		+ "whole of the ruling: %d distinct sentences from 4 facts" % uniq.size())

	# A take beats a switch beats the arbiter beats the bare holder: a person
	# asks about the loudest, most finite thing first.
	_check(Picture.words_for({"holder": "rig", "take_left_ms": 1000,
			"consent_off": "body", "why": "somebody has it"}).find("recording") != -1,
		"a running take is said before anything else that is also true")
	_check(Picture.words_for({"consent_off": "body", "why": "somebody has it"})
			.find("BODY") != -1,
		"...and a switch a person threw before the arbiter's refusal")

	# Now the node. THE CARD EXPLAINS A MISSING PICTURE TO WHOEVER ASKED FOR
	# ONE — both halves of that, and the second half was missing. It used to be
	# up whenever no producer was drawing, which on a phone whose owner never
	# opened a camera door is the whole session: "no camera open" sat over the
	# creature stage permanently (field, 2026-09-07), announcing the absence of
	# a thing nobody had asked for. `want` is the question it answers to.
	var p := Picture.new()
	_check(not p.card_showing(),
		"NOBODY ASKED FOR A PICTURE, so there is no card over the stage")
	_check(not p.wanted(), "...and the surface says so")
	p.want(true)
	_check(p.card_showing(), "THE CARD IS UP BEFORE ANY FRAME ARRIVES, once one is wanted")
	_check(p.card_words() != "", "...with words on it: `%s`" % p.card_words())
	var card := p.get_node("StateCard") as Control
	_check(card != null, "the card is one named node")
	_check(card.mouse_filter == Control.MOUSE_FILTER_IGNORE,
		"...that eats no touches - the way out of every state it names is a "
		+ "button on the bar above it")
	_check(card is CenterContainer,
		"...and it is CENTRED AND SIZED TO ITS TEXT, not a full-rect fill: a "
		+ "fill is the very shape that made the black screen")
	# A REAL WIDTH, or "sized to its text" means one letter per line. A
	# CenterContainer gives its child the child's MINIMUM size, and an
	# autowrapping Label's minimum width is one character — so the sentence came
	# out as a vertical column of letters down the middle of the glass.
	var words := card.get_node("Words") as Label
	_check(words != null and words.autowrap_mode != TextServer.AUTOWRAP_OFF,
		"the sentence wraps")
	_check(words != null and words.custom_minimum_size.x >= 200.0,
		"...WITH A WIDTH TO WRAP INSIDE (%.0f px), not one letter per line"
		% (0.0 if words == null else words.custom_minimum_size.x))

	p.tell({"holder": "rig", "take_left_ms": 42000})
	_check(p.card_words().find("0:42") != -1,
		"`tell` is the one door - the fact goes in, the sentence comes out")

	# A PICTURE TAKES THE CARD DOWN, AND LOSING ONE PUTS IT BACK, in the same
	# breath. One frame of unexplained black is the defect, only shorter.
	p.show_jpeg(Picture.BACK, _jpeg(16, 16), 0)
	_check(p.showing() and not p.card_showing(),
		"a picture arriving takes the card down")
	p.tick(0 + Picture.STALE_MS + 1)
	_check(not p.showing() and p.card_showing(),
		"...and a stream that stops puts it back at once, not a frame later")
	p.show_jpeg(Picture.BACK, _jpeg(16, 16), 0)
	p.release(Picture.BACK)
	_check(p.card_showing(), "...as does a producer letting go")

	# THE INVARIANT, said once: there is never a moment where neither the
	# picture nor the card is on the glass. That is the black rectangle.
	_check(p.showing() != p.card_showing(),
		"EXACTLY ONE OF THE TWO IS ALWAYS UP WHILE A PICTURE IS WANTED - never "
		+ "neither, which is the unexplained black this section exists to "
		+ "make unreachable")
	# ...AND THE OTHER HALF: with no camera door open there is nothing to
	# explain, so neither is up and the stage behind is clear.
	p.want(false)
	_check(not p.card_showing() and not p.showing(),
		"and with no picture wanted, the surface is out of the way entirely")
	p.want(true)
	p.say("")
	_check(p.card_words() != "",
		"an empty sentence is refused - a blank card is the black screen with "
		+ "extra steps")
	p.free()
