extends SceneTree
## WORLD SENSE, pinned headless — Phase 6's first slice with no back camera in
## the room and no 1.7 GB of weights anywhere near it, which is the only way
## most of these can be asserted at all.
##
## What is asserted, in order:
##   1. VISION IS OFF, and off means nothing happens. Not "the flag is false" —
##      that a look fired with the switch down opens no lens, mints no event,
##      counts no look, and says exactly one thing (`vision is off`) and says it
##      on the instrument panel,
##   2. USER-INITIATED ONLY: an hour of clock against a consented sense that
##      nobody pressed anything on opens ZERO lenses — this lane has no duty
##      cycle at all, which is stricter than BODY and deliberately so,
##   3. one look produces ONE text event, and the lens is shut before the answer
##      lands,
##   4. THE FRAME NEVER BECOMES AN EVENT. Image-shaped keys and byte/float
##      arrays are refused at the seam, at any depth, under any name,
##   5. the camera dot is on the stage IF AND ONLY IF a lens is open,
##   6. every player-facing string is ASCII — the ji glyph is never rendered,
##   7. NOTHING IS PERSISTED: a whole look writes not one file,
##   8. the workshop's VISION lines, including the honest empty shapes,
##   9. the long-press rule that raises the look sheet,
##  10. THE CAMERA CHECK, rewired to the detector,
##  11. PHASE 11b - the inventory sentence, word for word,
##  12. PHASE 11b - THE VLM ROAD IS ABSENT from GDScript, Kotlin and C++,
##  13. PHASE 11b - the weights this build has no lane for are deleted.
##
## PHASE 11b IS WHY HALF THE OLD SECTIONS ARE GONE. The RAM gate, the optional
## lane, the pretend-eyes sentences, the A22 simulation, the English steer and
## the grounding-token scrub were all about a 1.7 GB vision-language model that
## LOOK no longer uses and this app no longer ships. What they asserted was that
## a phone too small for that model was told the truth; what replaced them is a
## detector every phone can run, which is a better answer than any sentence.

const WorldSense = preload("res://scripts/logic/brain/world_sense.gd")
const Finder = preload("res://scripts/logic/brain/finder.gd")
## (port batch 2) const ControlBar = preload("res://scripts/ui/control_bar.gd")  -- not in the port; the sections reading it are not carried.
## (port batch 2) const StageVoice = preload("res://scripts/ui/stage_voice.gd")  -- not in the port; the sections reading it are not carried.
## (port batch 2) const Workshop = preload("res://scripts/ui/workshop.gd")  -- not in the port; the sections reading it are not carried.
## (port batch 2) const ModelStore = preload("res://scripts/net/model_store.gd")  -- not in the port; the sections reading it are not carried.
## (port batch 2) const Main = preload("res://scripts/integration/net_shell.gd")  -- not in the port; the sections reading it are not carried.
## (port batch 2) const Tools = preload("res://scripts/brain/tools.gd")  -- not in the port; the sections reading it are not carried.

var _fails := 0
## EVERY CHECK IS COUNTED. A compile error in a depended script makes a whole
## section skip silently, and a suite that prints ALL PASS because it ran nothing
## is worse than a red one. Raise this floor when checks are added.
## (port batch 2) floor lowered from 298 to 186: the sections and checks marked "not carried" do not run.
const MIN_CHECKS := 186
var _checks := 0


func _check(cond: bool, what: String) -> void:
	_checks += 1
	if cond:
		print("PASS ", what)
	else:
		_fails += 1
		printerr("FAIL ", what)


func _initialize() -> void:
	_consent()
	_no_cadence()
	_one_look()
	_no_frames()
	# (port batch 2) _the_dot() not carried (see its note)
	# (port batch 2) _ascii() not carried (see its note)
	_no_files()
	# (port batch 2) _lines() not carried (see its note)
	# (port batch 2) _long_press() not carried (see its note)
	# (port batch 2) _look_test() not carried (see its note)
	_inventory()
	# (port batch 2) _the_vlm_is_gone() not carried (see its note)
	# (port batch 2) _the_purge() not carried (see its note)
	print("checks: ", _checks, " (floor ", MIN_CHECKS, ")")
	if _checks < MIN_CHECKS:
		_fails += 1
		printerr("FAIL only ", _checks, " checks ran; the floor is ", MIN_CHECKS)
	if _fails == 0:
		print("=== ALL PASS ===")
	quit(0 if _fails == 0 else 1)


# ── 1. the camera starts ON, and off still means off ────────────────────
## PHASE 11b MADE THE DEFAULT UNCONDITIONAL. It used to be the RAM gate - a phone
## too small for the 1.7 GB vision lane started with the switch DOWN, because an
## ON toggle it could never honour would have been a promise. The detector is
## 4.6 MB and runs on anything, so there is no phone to be coy at. Every other
## assertion here is untouched, because the default was never what made this lane
## safe: no camera opens without a thumb, and OFF means off at once, mid-look.
func _consent() -> void:
	var w := WorldSense.new()
	_check(w.consented(), "the camera consent starts ON")
	_check(WorldSense.default_consent(), "...which is what `default_consent()` says")
	_check(not w.lens_open(), "AND NO LENS IS OPEN ON IT - a default is not a camera")
	_check(w.last_event().is_empty(), "and nothing has been looked at")
	_check(w.note() == WorldSense.NOTE_NONE, "and there is nothing to report yet")

	# THE LOAD-BEARING ONE. A look fired with the switch down does nothing at
	# all, and the one thing it does say is said in the workshop.
	var lenses := []
	var answers := []
	w.lens_changed.connect(func(open): lenses.append(open))
	w.answered.connect(func(q, t): answers.append([q, t]))
	w.set_consent(false)
	_check(not w.consented(), "the visible OFF switch still turns it off")
	_check(not w.look("what is here"), "a look with the camera off is refused")
	_check(not w.find("bottle"), "...and so is a find")
	_check(lenses.is_empty(), "...and NO LENS EVER OPENED")
	_check(answers.is_empty(), "...and nothing was answered")
	_check(w.looks_run() == 0, "...and it was not even counted as a look")
	_check(w.last_event().is_empty(), "...and no event was minted")
	_check(w.note() == WorldSense.NOTE_OFF, "...and the note says the camera is off")
	_check(WorldSense.NOTE_OFF == "the camera is off", "which is those words exactly")

	# And a yes is a yes, announced once.
	var consents := []
	w.consent_changed.connect(func(on): consents.append(on))
	w.set_consent(true)
	_check(w.consented(), "set_consent(true) turns it on")
	_check(consents == [true], "...and announces it once")
	w.set_consent(true)
	_check(consents == [true], "...and a repeat is free")

	# A no is a no NOW: the shot in flight is dropped and never answers.
	w.look("what do you see", 0)
	_check(w.looking(), "a consented look is outstanding")
	w.set_consent(false)
	_check(not w.looking(), "turning the camera off drops the shot at once")
	w.tick(999999)
	_check(answers.is_empty(), "...and the shot in flight never answers")
	w.free()


# ── 2. no duty cycle, because a look is a thumb ──────────────────────────────
func _no_cadence() -> void:
	var w := WorldSense.new()
	w.set_consent(true)
	var lenses := []
	w.lens_changed.connect(func(open): lenses.append(open))
	# An hour of clock. BODY would have opened 120 windows in this; this lane
	# must open none, because nobody pressed anything.
	for t in range(0, 3600000, 500):
		w.tick(t)
	_check(lenses.is_empty(), "AN HOUR OF CLOCK OPENS ZERO LENSES — there is no cadence here")
	_check(w.looks_run() == 0, "...and no look was ever counted")
	_check(w.last_event().is_empty(), "...and no event was ever minted")
	w.free()


# ── 3. one look, one sentence ───────────────────────────────────
## PHASE 11b - THE SHOT. One tap, one detector pass, one sentence. The frame is
## handed over by the test, because that is exactly what the plugin does: there
## is no mock answer any more and nothing in this seam can invent a detection.
func _one_look() -> void:
	var w := WorldSense.new()
	w.set_consent(true)
	var answers := []
	w.answered.connect(func(q, t): answers.append([q, t]))

	_check(w.look("what is here", 0), "a consented look starts")
	_check(w.looking(), "...and a shot is outstanding")
	_check(w.looks_run() == 1, "the look is counted")
	_check(w.note() == WorldSense.NOTE_LOOKING, "the panel says it is looking")

	# A second look while the first is outstanding is refused rather than
	# queued: there is one camera, and a queued shot would answer about a room
	# the person has already walked out of.
	_check(not w.look("and now", 0), "a second look mid-look is refused")
	_check(w.note() == WorldSense.NOTE_BUSY, "...and says why")
	_check(w.looks_run() == 1, "...and is not counted")
	_check(answers.is_empty(), "nothing is answered until a frame arrives")

	# THE FRAME. A bottle on the left and two chairs on the right.
	w.feed_boxes([
		Finder.make_box("bottle", 0.9, 0.05, 0.40, 0.10, 0.20),
		Finder.make_box("chair", 0.8, 0.55, 0.40, 0.15, 0.30),
		Finder.make_box("chair", 0.7, 0.78, 0.40, 0.15, 0.30)], 100)
	_check(answers.size() == 1, "ONE LOOK PRODUCES EXACTLY ONE TEXT EVENT")
	_check(String(answers[0][0]) == "what is here", "the answer carries the question")
	_check(String(answers[0][1]) == "a bottle and two chairs, left to right",
		"AND THE SENTENCE IS THE INVENTORY: `%s`" % String(answers[0][1]))
	_check(not w.looking(), "...and the shot is over")
	_check(w.looks_answered() == 1, "the answered counter moved")

	# A SECOND LOOK REARMS. The complaint that has followed this app through
	# three phases, asked of the new road.
	_check(w.look("again", 200), "a second look starts from cold")
	w.feed_boxes([], 300)
	_check(String(answers[-1][1]) == Finder.NOTHING_LINE,
		"AN EMPTY FRAME IS A WHOLE ANSWER: `%s`" % String(answers[-1][1]))
	_check(w.looks_run() == 2 and w.looks_answered() == 2, "both were counted")

	var ev := w.last_event()
	_check(not ev.is_empty(), "a finished look mints an event")
	_check(WorldSense.event_is_valid(ev), "...a valid one")
	_check(String(ev["backend"]) == "mock",
		"THE EVENT SAYS IT CAME FROM A MOCK on a rig with no plugin")
	_check(w.backend_name() == "mock" or w.available(),
		"the backend name is honest about which engine answered")

	# Every field is a word or a number. There is nowhere for a picture to sit.
	for k: Variant in ev:
		var t := typeof(ev[k])
		_check(t == TYPE_STRING or t == TYPE_FLOAT or t == TYPE_INT,
			"event field `%s` is a word or a number" % k)

	# A SHOT THAT NOBODY ANSWERS SAYS SO. The plugin has its own 1.2 s ceiling;
	# this is the net under it, for a plugin that never answers at all.
	var q := WorldSense.new()
	q.set_consent(true)
	var late := []
	q.answered.connect(func(_qq, t): late.append(t))
	q.look("what is here", 0)
	q.tick(WorldSense.LOOK_MS - 1)
	_check(late.is_empty(), "nothing is said before the deadline")
	q.tick(WorldSense.LOOK_MS)
	_check(late.size() == 1, "A LOOK THAT GOT NO FRAME STILL ANSWERS")
	_check(String(late[0]) == Finder.NO_EYES_LINE,
		"...and on a rig it says there is no camera: `%s`" % String(late[0]))
	_check(not q.looking(), "...and the shot is not left outstanding")
	q.free()

	# ONE CAMERA, ONE CLAIM ON IT.
	var c := WorldSense.new()
	c.set_consent(true)
	c.find("bottle", 0)
	_check(not c.look("what is here", 10),
		"A LOOK IS REFUSED WHILE A FIND HOLDS THE CAMERA")
	_check(c.note().find("bottle") != -1, "...and the refusal says which lane has it")
	c.disarm("done")
	_check(c.look("what is here", 20), "and it works again once the find ends")
	c.free()
	w.free()


# ── 4. no frame ever becomes an event ────────────────────────────────────────
func _no_frames() -> void:
	var ev := WorldSense.make_event("find my keys", "on the shelf", 1000.0)
	_check(WorldSense.event_is_valid(ev), "a made event is a valid event")
	_check(WorldSense.event_is_clean(ev), "...and it is clean")

	# Named exhaustively rather than "there is no image field": the check is
	# what stops one being added, so it is the check that has to be tested.
	for key: String in ["image", "frame", "bytes", "raw_bytes", "jpeg", "jpg",
			"png", "pixels", "rgb", "yuv", "buffer", "photo", "landmarks",
			"thumbnail", "crop", "bbox"]:
		var dirty := ev.duplicate()
		dirty[key] = "anything at all"
		_check(not WorldSense.event_is_clean(dirty),
			"an event carrying `%s` is refused" % key)

	var bytes := ev.duplicate()
	bytes["detail"] = PackedByteArray([1, 2, 3])
	_check(not WorldSense.event_is_clean(bytes),
		"bytes under an innocent name are refused too")
	var floats := ev.duplicate()
	floats["detail"] = PackedFloat32Array([0.1, 0.2])
	_check(not WorldSense.event_is_clean(floats), "so is a float array")
	var nested := ev.duplicate()
	nested["detail"] = {"inner": {"deeper": PackedByteArray([9])}}
	_check(not WorldSense.event_is_clean(nested),
		"...and so are bytes buried two dictionaries deep")
	var in_array := ev.duplicate()
	in_array["detail"] = [1, 2, {"png": "x"}]
	_check(not WorldSense.event_is_clean(in_array),
		"...and a forbidden key inside an array element")
	var obj := ev.duplicate()
	obj["detail"] = Image.new()
	_check(not WorldSense.event_is_clean(obj), "...and an Image object outright")

	var blank := ev.duplicate()
	blank["question"] = "   "
	_check(not WorldSense.event_is_valid(blank), "an event with no question is not valid")
	var short := ev.duplicate()
	short.erase("backend")
	_check(not WorldSense.event_is_valid(short),
		"nor an event that will not say which engine answered")

	# THE SEAM ITSELF has no method that could take or return one. Asserted
	# rather than trusted, because a method added later is exactly how it would
	# stop being true.
	var w := WorldSense.new()
	for bad: String in ["frame", "image", "bitmap", "pixels", "capture", "bytes",
			"last_frame", "photo"]:
		_check(not w.has_method(bad),
			"WorldSense has no `%s` method — there is nothing to hand over" % bad)
	w.free()


# ── 5. the honesty dot ───────────────────────────────────────────────────────
## (port batch 2) _the_dot() not carried: it reads StageVoice, which the port does not have.
## (port batch 2) _ascii() not carried: it reads Workshop, which the port does not have.
func _no_files() -> void:
	var before := _tree_of("user://")
	var w := WorldSense.new()
	w.set_consent(true)
	for i in 5:
		w.look("look %d" % i, i * 1000)
		w.feed_boxes([Finder.make_box("cup", 0.9, 0.4, 0.4, 0.2, 0.2)], i * 1000 + 10)
	_check(w.looks_answered() == 5, "five looks, five answers")
	var after := _tree_of("user://")
	_check(after == before,
		"FIVE WHOLE LOOKS WROTE NOT ONE FILE — there is no frame on disk to leak")
	w.free()


## Every file under a directory, one level deep and then recursively, as a
## sorted list. Compared before and after rather than merely counted: a file
## replaced by another of the same name is still a file that was written.
func _tree_of(path: String) -> PackedStringArray:
	var out := PackedStringArray()
	var d := DirAccess.open(path)
	if d == null:
		return out
	for f in d.get_files():
		out.append(path.path_join(f))
	for sub in d.get_directories():
		out.append_array(_tree_of(path.path_join(sub)))
	out.sort()
	return out


# ── 8. what the panel says ───────────────────────────────────────────────────
## (port batch 2) _lines() not carried: it reads Workshop, which the port does not have.
## (port batch 2) _long_press() not carried: it reads ControlBar, which the port does not have.
## (port batch 2) _look_test() not carried: it reads StageVoice, which the port does not have.
static func _ascii_line(t: String) -> bool:
	for c in t.to_utf8_buffer():
		if c < 32 or c > 126:
			return false
	return true


# ── 11. the inventory sentence ──────────────────────────────────────────────
## LOOK IS ONE PURE FUNCTION NOW, so the sentence a phone says is asserted here
## word for word with no camera, no plugin and no model.
func _inventory() -> void:
	print("--- the inventory ---")
	var bottle := Finder.make_box("bottle", 0.9, 0.05, 0.4, 0.10, 0.2)
	var chair_a := Finder.make_box("chair", 0.8, 0.55, 0.4, 0.15, 0.3)
	var chair_b := Finder.make_box("chair", 0.7, 0.78, 0.4, 0.15, 0.3)
	var laptop := Finder.make_box("laptop", 0.8, 0.35, 0.4, 0.12, 0.2)
	var apple := Finder.make_box("apple", 0.8, 0.90, 0.4, 0.05, 0.05)

	_check(Finder.inventory_line([]) == Finder.NOTHING_LINE,
		"an empty frame is the honest sentence: `%s`" % Finder.NOTHING_LINE)
	_check(Finder.inventory_line([bottle]) == "a bottle",
		"ONE THING IS `a bottle` - with no placement clause to pad it out")
	_check(Finder.inventory_line([apple]) == "an apple",
		"...and a vowel takes `an`")
	_check(Finder.inventory_line([chair_a, chair_b]) == "two chairs",
		"TWO OF A KIND ARE COUNTED AND PLURALISED, not listed twice - and one and one kind still earns no placement clause")
	var three := Finder.inventory_line([chair_b, bottle, chair_a])
	_check(three == "a bottle and two chairs, left to right",
		"AND THE WORDS RUN ACROSS THE FRAME whatever order they arrived in: `%s`"
		% three)
	var four := Finder.inventory_line([chair_a, laptop, bottle, chair_b])
	_check(four == "a bottle, a laptop and two chairs, left to right",
		"three kinds read with one `and` and no Oxford comma: `%s`" % four)

	# THE CAP. A room with more in it than one sentence can hold ends honestly.
	var many: Array = []
	var i := 0
	for label: String in ["bottle", "cup", "chair", "laptop", "book", "clock"]:
		many.append(Finder.make_box(label, 0.9, 0.05 + 0.1 * float(i), 0.4, 0.05, 0.05))
		i += 1
	var capped := Finder.inventory_line(many)
	_check(capped.find(Finder.INVENTORY_MORE) != -1,
		"SIX KINDS ENDS IN `and more` rather than reading a list: `%s`" % capped)
	_check(capped.find("bottle") != -1, "...and the leftmost thing is still named")

	# A LOW-CONFIDENCE BOX IS NOT A THING. The same floor the tracker uses, so
	# anything solid enough to be guided towards is solid enough to be named.
	_check(Finder.inventory_line([Finder.make_box("dog", 0.1, 0.4, 0.4, 0.2, 0.2)])
		== Finder.NOTHING_LINE, "a guess under the score floor is not named")

	# THE PLURALS THE `+s` RULE GETS WRONG.
	_check(Finder.plural_of("person") == "people", "people, not persons")
	_check(Finder.plural_of("mouse") == "mice", "mice, not mouses")
	_check(Finder.plural_of("knife") == "knives", "knives")
	_check(Finder.plural_of("bus") == "buses", "buses")
	_check(Finder.plural_of("couch") == "couches", "couches")
	_check(Finder.plural_of("chair") == "chairs", "...and the ordinary rule still runs")
	# EVERY CLASS PLURALISES INTO SOMETHING SAYABLE.
	for c: String in Finder.COCO:
		var line := Finder.inventory_line([
			Finder.make_box(c, 0.9, 0.1, 0.1, 0.2, 0.2),
			Finder.make_box(c, 0.9, 0.5, 0.1, 0.2, 0.2)])
		_check(_ascii_line(line) and line.find("  ") == -1,
			"`%s` reads as `%s`" % [c, line])
	_check(_ascii_line(Finder.NOTHING_LINE), "the nothing line is drawable ASCII")
	_check(_ascii_line(Finder.NO_EYES_LINE), "and so is the no-camera line")


# ── 12. THE VLM ROAD IS ABSENT, in three languages ──────────────────────────
## NOT MERELY UNUSED. A vision-language road left standing in the tree is a road
## somebody reconnects in six months, and the whole ruling of 11b is that nothing
## in this app asks a language model what it can see.
## (port batch 2) _the_vlm_is_gone() not carried: it reads ModelStore, which the port does not have.
static func _code_of(path: String) -> String:
	var raw := FileAccess.get_file_as_string(path)
	if raw == "":
		return ""
	var out := ""
	for line: String in raw.split("\n"):
		var t := line.strip_edges()
		if t.begins_with("#") or t.begins_with("//") or t.begins_with("*") \
				or t.begins_with("/*"):
			continue
		out += line + "\n"
	return out


# ── 13. the gigabyte is given back ──────────────────────────────────────────
## An app that stops using 1.7 GB of somebody's phone gives it back, and does it
## without being asked. It deletes NAMES THE STORE SPELLS OUT and nothing else.
## (port batch 2) _the_purge() not carried: it reads ModelStore, which the port does not have.