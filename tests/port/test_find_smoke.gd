extends SceneTree
## FIND SMOKE — Phase 11. The detector lane, driven with no detector.
##
## Every line of this suite runs on a desktop with no camera, no MediaPipe, no
## plugin and no phone. That is possible because the whole of what is hard about
## finding is a PURE FUNCTION in `scripts/brain/finder.gd` — the eighty classes,
## the synonym table, the IoU tracker, the five guidance words, the rate limit
## and the battery floor — and the live half's only input is `feed_boxes`, which
## is the seam a real detector's signals land on and the seam a test hands boxes
## to. No mock ever invents a detection: the boxes below are written out here,
## in the test, where anybody can read what the phone is being pretended to see.
##
## TEN SECTIONS:
##   1. the vocabulary: eighty classes, and the synonym table points only at them,
##   2. THE HONEST SENTENCE for a word outside them, and NO CAMERA WITH IT,
##   3. the tracker: IoU keeps the thing it was already watching,
##   4. the guidance words, and the "got it" line that names what was found,
##   5. THE RATE LIMIT: twenty detections a second is one spoken line a second,
##   6. arm -> track -> guide -> stop -> REARM, the whole loop end to end,
##   7. NO BUDGET: an hour of clock does not end a find,
##   8. the battery guard, and that -1 never trips it,
##   9. the ends: the chip, the switch, a fault — and consent-off takes the
##      camera down with it,
##  10. THE VLM ROAD IS GONE from the source, not merely unused.
## Prints === ALL PASS === or fails.

const WorldSense = preload("res://scripts/logic/brain/world_sense.gd")
const Finder = preload("res://scripts/logic/brain/finder.gd")
## (port batch 2) const Tools = preload("res://scripts/brain/tools.gd")  -- not in the port; the sections reading it are not carried.
## (port batch 2) const Workshop = preload("res://scripts/ui/workshop.gd")  -- not in the port; the sections reading it are not carried.
## (port batch 2) const StageVoice = preload("res://scripts/ui/stage_voice.gd")  -- not in the port; the sections reading it are not carried.
## (port batch 2) const BodySense = preload("res://scripts/body/body_sense.gd")  -- not in the port; the sections reading it are not carried.

var _fails := 0
## EVERY CHECK IS COUNTED. A compile error in a depended script makes a whole
## section skip silently, and a suite that prints ALL PASS because it ran nothing
## is worse than a red one. Raise this floor when checks are added.
## (port batch 2) floor lowered from 351 to 265: the sections and checks marked "not carried" do not run.
const MIN_CHECKS := 265
var _checks := 0


func _check(cond: bool, what: String) -> void:
	_checks += 1
	if cond:
		print("PASS ", what)
	else:
		print("FAIL ", what)
		_fails += 1


func _initialize() -> void:
	_vocabulary()
	# (port batch 2) _honesty() not carried (see its note)
	_tracker()
	_guidance()
	_rate_limit()
	# (port batch 2) _the_loop() not carried (see its note)
	_no_budget()
	_battery()
	# (port batch 2) _the_ends() not carried (see its note)
	_the_vlm_road_is_gone()
	print("checks: ", _checks, " (floor ", MIN_CHECKS, ")")
	if _checks < MIN_CHECKS:
		_fails += 1
		printerr("FAIL only ", _checks, " checks ran; the floor is ", MIN_CHECKS)
	if _fails == 0:
		print("=== ALL PASS ===")
	quit(0 if _fails == 0 else 1)


# ── 1. the vocabulary ────────────────────────────────────────────────────────
## EIGHTY THINGS, AND THE TABLE MAY NOT PROMISE AN EIGHTY-FIRST. A synonym whose
## value is not a real class would be a word that resolves, arms a camera, and
## then never matches anything the graph reports — a search that runs forever
## over a class that does not exist, which is worse than the honest refusal it
## was written to avoid.
func _vocabulary() -> void:
	print("--- the eighty ---")
	_check(Finder.COCO.size() == 80, "EfficientDet-Lite0 knows eighty things")
	var seen := {}
	for c: String in Finder.COCO:
		_check(not seen.has(c), "no class is listed twice: " + c)
		seen[c] = true
	for k: Variant in Finder.SYNONYMS:
		var v := String(Finder.SYNONYMS[k])
		# "" is a word deliberately known to be UNFINDABLE ("keys", "wallet").
		_check(v == "" or Finder.COCO.has(v),
			"the synonym `%s` points at a real class (`%s`)" % [String(k), v])

	# The four roads into a class, cheapest first.
	_check(Finder.resolve("bottle") == "bottle", "a class is itself")
	_check(Finder.resolve("Bottle") == "bottle", "...whatever the case")
	_check(Finder.resolve("  bottle  ") == "bottle", "...and the whitespace")
	_check(Finder.resolve("mug") == "cup", "A SYNONYM RESOLVES: mug is a cup")
	_check(Finder.resolve("phone") == "cell phone", "...and phone is a cell phone")
	_check(Finder.resolve("sofa") == "couch", "...and a sofa is a couch")
	_check(Finder.resolve("bottles") == "bottle", "A PLURAL IS SINGULAR: bottles")
	_check(Finder.resolve("mugs") == "cup", "...and it goes through the table too")
	_check(Finder.resolve("chairs") == "chair", "...and chairs are a chair")
	_check(Finder.known("laptop") and Finder.known("dog") and Finder.known("tv"),
		"the everyday things a person actually asks for are all there")


# ── 2. the honest sentence ───────────────────────────────────────────────────
## THE PHASE'S WHOLE VOCABULARY LAW. EfficientDet cannot find keys. The old road
## would have armed a camera, searched a room for a minute and said "i could not
## find your keys" — a sentence that means "they are not here" and was actually
## "i was never looking". This is the sentence that replaced it, and the thing
## that matters most about it is what does NOT happen beside it: no camera, no
## arming, no frame, not one.
## (port batch 2) _honesty() not carried: it reads Tools, which the port does not have.
func _tracker() -> void:
	print("--- the tracker ---")
	var a := Finder.make_box("bottle", 0.9, 0.10, 0.10, 0.20, 0.20)
	var same := Finder.make_box("bottle", 0.5, 0.12, 0.11, 0.20, 0.20)
	var far := Finder.make_box("bottle", 0.99, 0.70, 0.70, 0.20, 0.20)
	_check(Finder.iou(a, a) > 0.99, "a box overlaps itself entirely")
	_check(Finder.iou(a, far) == 0.0, "and two boxes that do not touch, not at all")
	_check(Finder.iou(a, same) > Finder.TRACK_IOU,
		"a box that moved a little is still the same box")

	# THE RULE: overlap beats score. The 0.99-confidence bottle across the room
	# is not the bottle we were following.
	var picked := Finder.track(a, [far, same], "bottle")
	_check(float(picked["x"]) == 0.12,
		"WITH A TRACK, THE OVERLAP WINS — not the more confident stranger")
	# With NO track, score wins, because there is nothing to be loyal to.
	var first := Finder.track({}, [same, far], "bottle")
	_check(float(first["x"]) == 0.70, "with no track, the best score wins")
	# A class we are not looking for is not a candidate at any score.
	_check(Finder.track({}, [Finder.make_box("cat", 0.99, 0.1, 0.1, 0.3, 0.3)],
		"bottle").is_empty(), "another class is never the answer")
	# Below the floor is not a detection.
	_check(Finder.track({}, [Finder.make_box("bottle", 0.1, 0.1, 0.1, 0.3, 0.3)],
		"bottle").is_empty(), "and neither is a guess under the score floor")
	# A THING THAT JUMPED IS RE-ACQUIRED rather than lost: a fast pan moves a box
	# further than TRACK_IOU in one frame every time, and a reticle that gave up
	# on every pan would be a reticle that never survived being used.
	var jumped := Finder.track(a, [far], "bottle")
	_check(not jumped.is_empty() and float(jumped["x"]) == 0.70,
		"a track that nothing overlapped is RE-ACQUIRED, not dropped")


# ── 4. the guidance ──────────────────────────────────────────────────────────
func _guidance() -> void:
	print("--- the guidance ---")
	var left := Finder.make_box("bottle", 0.9, 0.02, 0.45, 0.10, 0.10)
	var right := Finder.make_box("bottle", 0.9, 0.88, 0.45, 0.10, 0.10)
	var high := Finder.make_box("bottle", 0.9, 0.45, 0.02, 0.10, 0.10)
	var low := Finder.make_box("bottle", 0.9, 0.45, 0.88, 0.10, 0.10)
	var small := Finder.make_box("bottle", 0.9, 0.45, 0.45, 0.10, 0.10)
	var big := Finder.make_box("bottle", 0.9, 0.30, 0.30, 0.40, 0.40)
	_check(Finder.guidance(left) == Finder.GUIDE_LEFT, "a thing on the left is `left`")
	_check(Finder.guidance(right) == Finder.GUIDE_RIGHT, "...and on the right, `right`")
	_check(Finder.guidance(high) == Finder.GUIDE_UP, "...high, `up`")
	_check(Finder.guidance(low) == Finder.GUIDE_DOWN, "...low, `down`")
	_check(Finder.guidance(small) == Finder.GUIDE_CLOSER,
		"centred but small is `closer` — the one word that says walk")
	_check(Finder.guidance(big) == Finder.GUIDE_GOT_IT,
		"centred and near is `got it`, and nothing is left to steer")
	_check(Finder.guidance({}) == Finder.GUIDE_LOST, "and no box at all is `lost it`")
	# ORDER IS THE ARGUMENT: a thing off the side cannot be judged for distance,
	# so `left` beats `closer` even when the box is tiny.
	_check(Finder.guidance(Finder.make_box("bottle", 0.9, 0.0, 0.45, 0.05, 0.05))
		== Finder.GUIDE_LEFT, "SIDE BEATS DISTANCE — a thing off the edge is `left`")

	# The one line that names what was found.
	var line := Finder.spoken("bottle", big)
	_check(line == "got it - bottle, center",
		"the found line names the thing and where it is: `%s`" % line)
	_check(Finder.spoken("mug", big) == "got it - mug, center",
		"AND IT USES THE PERSON'S WORD, not the class the graph was given")
	_check(Finder.spoken("bottle", left) == "left",
		"...while a steer is one word, because a person acting on it is moving")
	for b: Dictionary in [left, right, high, low, small, big]:
		_check(_ascii(Finder.spoken("bottle", b)), "every guidance line is ASCII")


# ── 5. the rate limit ────────────────────────────────────────────────────────
## TWENTY DETECTIONS A SECOND IS TWENTY SPOKEN WORDS A SECOND, and that is the
## difference between guidance and a machine shouting at somebody.
func _rate_limit() -> void:
	print("--- the rate limit ---")
	_check(Finder.GUIDE_MS == 1000, "the floor between spoken lines is one second")
	_check(Finder.should_speak(0, -1, "left", ""), "the FIRST beat always speaks")
	_check(not Finder.should_speak(500, 0, "left", "left"),
		"...and nothing else does inside the second")
	_check(not Finder.should_speak(500, 0, "right", "left"),
		"NOT EVEN A CHANGED WORD — the floor is a floor")
	_check(Finder.should_speak(1001, 0, "right", "left"),
		"a changed word after the second is spoken")
	_check(not Finder.should_speak(1001, 0, "left", "left"),
		"AN UNCHANGED WORD IS NOT REPEATED at one second")
	_check(Finder.should_speak(2001, 0, "left", "left"),
		"...but it is at two — silence and a dead app look the same from outside")
	_check(not Finder.should_speak(9999, 0, "", "left"),
		"and an empty phrase is never spoken at all")

	# End to end, against the live seam: fifty detections in a second is ONE line
	# and fifty reticle updates.
	var w := WorldSense.new()
	w.set_consent(true)
	var said := []
	var marks := []
	w.guided.connect(func(_t, phrase): said.append(phrase))
	w.located.connect(func(_t, _p, cx, _cy): marks.append(cx))
	w.find("bottle", 0)
	for i in 50:
		# Same place every frame: a person holding still.
		w.feed_box("bottle", 0.9, 0.02, 0.45, 0.10, 0.10, i * 20)
	_check(said.size() == 1, "FIFTY DETECTIONS IN A SECOND ARE ONE SPOKEN LINE")
	_check(String(said[0]) == "left", "...and it is the guidance word")
	_check(marks.size() == 50,
		"WHILE THE RETICLE MOVED ON EVERY ONE — the mark is not rate-limited")
	w.free()


# ── 6. the whole loop ────────────────────────────────────────────────────────
## ARM -> TRACK -> GUIDE -> STOP -> REARM, which is the ruling's own done-when
## sentence, run with boxes written out in this file.
## (port batch 2) _the_loop() not carried: it reads Workshop, StageVoice, which the port does not have.
func _no_budget() -> void:
	print("--- no budget ---")
	var w := WorldSense.new()
	w.set_consent(true)
	w.find("bottle", 0)
	for t in range(0, 3600000, 1000):
		w.tick(t)
	_check(w.find_armed(), "AN HOUR OF CLOCK DOES NOT END A FIND")
	_check(w.find_left_ms(3600000) == -1,
		"...and the seam says so honestly: -1 is `open-ended`")
	w.disarm("test over")
	_check(w.find_left_ms(0) == 0, "a disarmed find has no time at all, which is 0")
	w.free()

	# THE CANON TEST, in its Phase 11 form: an hour of clock on a CONSENTED sense
	# with NOTHING ARMED starts nothing whatsoever.
	var q := WorldSense.new()
	q.set_consent(true)
	var opened := []
	q.lens_changed.connect(func(open): opened.append(open))
	q.find_changed.connect(func(on, _t): opened.append(on))
	for t in range(0, 3600000, 500):
		q.tick(t)
	_check(opened.is_empty(),
		"AN HOUR WITH NOTHING ARMED STARTS NO CAMERA AND NO FIND")
	_check(q.find_reopens() == 0, "...and nothing was ever re-opened on a clock")
	q.free()

	# A DETECTION FOR A FIND NOBODY ARMED IS DROPPED, which is the same law from
	# the other side: a stray frame from a detector that has not been stopped yet
	# may not put a mark on the glass.
	var d := WorldSense.new()
	d.set_consent(true)
	var stray := []
	d.located.connect(func(_t, _p, _x, _y): stray.append(1))
	d.feed_box("bottle", 0.9, 0.3, 0.3, 0.4, 0.4, 0)
	_check(stray.is_empty(), "A BOX WITH NO FIND BEHIND IT IS NOT DRAWN")
	d.free()


# ── 8. the battery guard ─────────────────────────────────────────────────────
## THE ONLY AUTOMATIC END A FIND HAS, and it says why. A continuous camera plus a
## continuous detector will flatten a phone, and a phone that dies in somebody's
## hand mid-search is a worse outcome than a search that stopped and explained.
func _battery() -> void:
	print("--- the battery guard ---")
	_check(Finder.BATTERY_FLOOR == 15, "the floor is fifteen percent")
	_check(Finder.battery_low(14) and Finder.battery_low(0), "under it is low")
	_check(not Finder.battery_low(15) and not Finder.battery_low(80),
		"at it and above it is not")
	_check(not Finder.battery_low(-1),
		"AND UNKNOWN IS NEVER LOW — silence is not a flat battery")
	_check(Finder.battery_line().find("15") != -1,
		"the sentence says the number: `%s`" % Finder.battery_line())
	_check(_ascii(Finder.battery_line()), "...in ASCII, because it is spoken")

	var w := WorldSense.new()
	w.set_consent(true)
	var said := []
	w.guided.connect(func(_t, phrase): said.append(phrase))
	w.set_mock_battery(80)
	w.find("bottle", 0)
	w.tick(1000)
	_check(w.find_armed(), "a healthy battery leaves the find running")
	w.set_mock_battery(9)
	w.tick(2000)
	_check(not w.find_armed(), "NINE PERCENT STOPS THE FIND")
	_check(said.size() == 1 and String(said[0]) == Finder.battery_line(),
		"...AND SAYS WHY — a search that went quiet looks like a crash")
	# Unknown does not stop it, however long it runs.
	w.set_mock_battery(-1)
	w.find("bottle", 3000)
	for t in range(3000, 600000, 1000):
		w.tick(t)
	_check(w.find_armed(), "and a phone that will not say its battery is left alone")
	w.free()


# ── 9. the ends ──────────────────────────────────────────────────────────────
## (port batch 2) _the_ends() not carried: it reads BodySense, which the port does not have.
func _the_vlm_road_is_gone() -> void:
	print("--- the VLM find road ---")
	var src := FileAccess.get_file_as_string("res://scripts/logic/brain/world_sense.gd")
	for gone: String in ["const FIND_PROMPT", "static func find_prompt(",
			"static func parse_box(", "static func spatial_phrase(",
			"static func find_line(", "const NOT_HERE", "const BOX_SCALE",
			"const FIND_MAX_MS", "const FIND_PERIOD_MS", "_find_prompt_sent"]:
		_check(src.find(gone) == -1, "`%s` is gone from the seam" % gone)
	# LOOK IS STILL A BUTTON THAT ANSWERS, and Phase 11b moved it onto this same
	# detector: one pass, one inventory sentence. Phase 11 left it on the VLM and
	# 11b finished the job, so what this section asserted about a surviving
	# qwen-vl road is now asserted the other way round in `vision_smoke`.
	_check(src.find("func look(") != -1, "the one-shot look is still there")
	_check(src.find("Finder.inventory_line") != -1,
		"...and it answers with an inventory of what the detector saw")

	# The find lane reaches a DETECTOR and never a language model.
	var find_body := src.substr(src.find("func find("), 1800)
	_check(find_body.find("look(") == -1, "a find never calls `look`")
	_check(find_body.find("Finder.resolve") != -1,
		"...it resolves a class instead, which is the whole new road")
	_check(WorldSense.DETECTOR == "IxBody",
		"and the detector lives in ixbody, beside the face task")

	# The model is EMBEDDED, not downloaded: no lane, no manifest entry, no gate.
	# Since 11b that is true of EVERY model this app sees with.
	var gradle := FileAccess.get_file_as_string(
		"res://../android_plugin/ixbody/build.gradle.kts")
	if gradle == "":
		gradle = FileAccess.get_file_as_string(
			"res://android_plugin/ixbody/build.gradle.kts")
	pass  # (port batch 2) check not carried: the port does not bundle the detector in the ixbody APK; it is the finder pack (ModelStore.TIER_FINDER, fetched from the same MediaPipe URL)
	pass  # (port batch 2) check not carried: the port does not bundle the detector in the ixbody APK; it is the finder pack (ModelStore.TIER_FINDER, fetched from the same MediaPipe URL)
	_check(src.find("ModelStoreScript") == -1,
		"AND THE SEAM ASKS THE MODEL STORE NOTHING - there is no lane to ask about")


static func _ascii(s: String) -> bool:
	for c in s.to_utf8_buffer():
		if c < 32 or c > 126:
			return false
	return true
