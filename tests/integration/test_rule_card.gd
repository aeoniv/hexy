extends SceneTree
## OWN TEST (gd5): THE RULE CARD END TO END (owner on build 687: "very difficult to grasp
## what it needs to do ... the controls over simplified"), the screen model over the real
## ring and skill engine (ffbrain-mb/1 on the toy pack), the light and proximity readers'
## sources faked (this test only), a controlled clock (rows at 16 Hz, ticks at 1 Hz):
##   explicit  opening the light card starts nothing; Do it now starts the draft
##             (explicit) and arms one try of practice.gd TRY_MS
##   tries     a cover inside the try: accepted, "299 → 7.3 lx" (before = the room just
##             before the press, after = the plateau); nothing done: "no change seen";
##             a cover with no press: no example; "hexy proof: rule_try light n=<k>
##             before=<v> after=<v> unit=lx ok=<bool> why=<..>"
##   action    3 tries and no THEN: nothing saved; THEN quiet: saved as "cover" (Hexy's
##             name for a held light), bound to quiet and on: "rule_save cover sense=light
##             action=quiet"
##   comb      04's comb: the senses only (no door), light "300 lx", near its own cell
##             "5 cm"; the rule's arrows: light and near
##   toggle    off: not watched ("rule_toggle cover on=false"), on again watched
##   watch     the watch line carries the proximity's raw distance (near_cm=<v>)
##   forget    the record gone from the store ("rule_forget cover")
##   late yes  (gd5, A22 build 690) a yes after the cover ended counts (confirmed + 1) and
##             says "ok, next cover → go quiet" ("skill_confirm_late"), no "stays loud"
##   solo      no Hexy near: a rule's rhythm runs on this phone alone ("rhythm_start
##             members=1 via=solo"), its beat buzzing; hi is not asked ("skill_ask_alone"),
##             a hi run says "no Hexy near"

const Ring = preload("res://scripts/integration/ring.gd")
const PracticeScript = preload("res://scripts/logic/brain/practice.gd")
const ActionsScript = preload("res://scripts/integration/actions.gd")
const FlyConnectomeScript = preload("res://scripts/logic/brain/fly_connectome.gd")
const SkillStoreScript = preload("res://scripts/logic/journal/skill_store.gd")
const ProofScript = preload("res://scripts/logic/floor/proof.gd")
const ScreenModel = preload("res://scripts/integration/screen_model.gd")
const Sense = preload("res://scripts/integration/model/sense.gd")
const Isolate = preload("res://tests/integration/support/isolate.gd")
const Trigger = preload("res://scripts/integration/model/trigger.gd")
const TOY_PACK: String = "res://tests/golden/ffbrain-toy-pack"
const RECEIPTS: String = "user://test_rc_receipts.json"

var failed: bool = false
var _iso: Array = []
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _t: int = 0
var _skills_path: String = ""
var _lux: float = 300.0
var _near: bool = false


func _initialize() -> void:
	_iso = Isolate.paths("rc")
	_skills_path = ActionsScript.skills_path
	_clean()
	_rng.seed = 11
	FlyConnectomeScript.override_pack_dir = TOY_PACK
	var ring = _ring()
	var m = ScreenModel.new()
	m.ring = ring
	_run(ring, 1.0, "open", m)
	m.turn_until_ms = 0
	m.go(4, _t)
	m.turn_until_ms = 0
	_test_card(ring, m)
	ring.close()
	FlyConnectomeScript.override_pack_dir = ""
	_clean()
	Isolate.clean(_iso)
	quit(1 if failed else 0)


func _motion() -> Dictionary:
	return {"accel": Vector3(_rng.randfn(0.0, 0.05), -9.8 + _rng.randfn(0.0, 0.05), _rng.randfn(0.0, 0.05)), "gyro": Vector3.ZERO}


func _ring() -> Object:
	var ring = Ring.new(RECEIPTS, Clock.fake(60_000_000))
	ring.config.autosave = false
	ring.actions.live.motion_provider = _motion
	ring.actions.live.has_motion_sensors = true
	_t = 60_000_000
	ring.tick(_t)
	var rd = ring.actions.readers
	rd.sources["light"] = func() -> Variant: return maxf(0.0, _lux + (_rng.randf_range(-3.0, 5.0) if _near else _rng.randf_range(-1.0, 1.0)))
	rd.sources["near"] = func() -> Variant: return {"cm": 0.0 if _near else 5.0, "max_cm": 5.0, "near": _near}
	rd.present["light"] = func() -> String: return ""
	rd.present["near"] = func() -> String: return ""
	return ring


func _run(ring: Object, seconds: float, mode: String, m: Object) -> void:
	_lux = 3.0 if mode == "covered" else 300.0
	_near = mode == "covered"
	var end: int = _t + int(seconds * 1000.0)
	var next_tick: int = _t + 1000
	while _t < end:
		_t += 63
		Clock.the().advance_ms(63)
		ring.actions.live.poll(_t)
		if _t >= next_tick:
			m.update(ring.tick(_t), _t)
			next_tick += 1000
	m.update(ring.tick(_t), _t)


func _proof(prefix: String) -> Array:
	return ProofScript.tail.filter(func(l): return String(l).begins_with("hexy proof: " + prefix))


func _rec(name: String) -> Dictionary:
	var store = SkillStoreScript.new(_skills_path)
	store.load_records()
	return store.by_name(name)


func _test_card(ring: Object, m: Object) -> void:
	ProofScript.tail.clear()
	m.face_tap({"do": "sense", "sense": "near"}, _t)
	var v: Dictionary = m.sense_card_view()
	check(String(v.get("input", "")) == "light" and ring.tick(_t).learn == null, "the near cell opens the light card (one skill of both); nothing starts by itself")
	check(String(v.show.phase) == "ready" and v.dots == [false, false, false], "SHOW IT ready: Do it now, no try yet (%s)" % str(v.show))
	# a cover with no press: no example
	_run(ring, 2.0, "open", m)
	_run(ring, 2.5, "covered", m)
	_run(ring, 2.5, "open", m)
	check(ring.tick(_t).learn == null, "a cover with no press catches nothing (no draft)")
	# try 1: pressed, then covered
	m.face_tap({"do": "rule_try"}, _t)
	var st: Variant = ring.tick(_t).learn
	check(st is Dictionary and bool(st.explicit) and bool(st.armed), "Do it now: the explicit draft, one try armed (%s)" % str(st))
	_run(ring, 0.5, "open", m)
	_run(ring, 2.5, "covered", m)
	_run(ring, 3.0, "open", m)
	var tries: Array = _proof("rule_try light")
	check(tries.size() == 1 and String(tries[0]).contains("n=1") and String(tries[0]).contains("unit=lx ok=true why=-"), "a cover inside the try: accepted %s" % str(tries))
	v = m.sense_card_view()
	var words: String = String((v.tries as Array)[0].words) if not (v.tries as Array).is_empty() else ""
	check(absf(float(words.get_slice(" ", 0)) - 300.0) <= 5.0 and words.ends_with(" lx") and float(words.get_slice(" ", 2)) < 10.0 and v.dots == [true, false, false],
		"the try's numbers: the room before, the cover after (%s), one dot" % words)
	check(m.face_view(4).comb.learn.ring1.filter(func(c): return c.name == "light")[0].slots.any(func(sl): return sl.kind == "caught" and absf(float(sl.level) - 1.0 / 3.0) < 0.01),
		"the light cell's next edge: a third caught")
	# try 2: pressed, nothing done
	m.face_tap({"do": "rule_try"}, _t)
	_run(ring, 7.5, "open", m)
	tries = _proof("rule_try light")
	check(tries.size() == 2 and String(tries[1]).contains("ok=false why=no change seen"), "a try with nothing done: 'no change seen' %s" % str(tries))
	check(m.sense_card_view().dots == [true, false, false] and String(m.sense_card_view().tries[-1].why) == "no change seen", "no dot for it, its why on the card")
	# a cover outside a try (pressed long ago) is not an example
	_run(ring, 2.5, "covered", m)
	_run(ring, 2.5, "open", m)
	check(_proof("rule_try light").size() == 2 and m.sense_card_view().dots == [true, false, false], "a cover with no try open: nothing counted")
	# (build 761) THEN starts picked (hi); (gd6, owner GO 2026-10-29) the card's THEN is a
	# shared act only: quiet is not offered and changes nothing; song is picked before the
	# last tries, and the third try saves with it
	check(String(m.sense_card_view().then) == "hi" and String(m.sense_card_view().line) == "When you cover the top of the phone, Hexy says hi.",
		"THEN starts picked: hi, and the line says the skill (%s)" % String(m.sense_card_view().line))
	m.face_tap({"do": "rule_then", "key": "quiet"}, _t)
	check(String(m.sense_card_view().then) == "hi" and _rec("cover").is_empty(), "THEN quiet: not a choice, nothing saved")
	m.face_tap({"do": "rule_then", "key": "song"}, _t)
	check(_rec("cover").is_empty() and String(m.sense_card_view().line) == "When you cover the top of the phone, Hexy plays a song.", "THEN song picked: nothing saved before the tries are in")
	check(String(m.sense_card_view().when) == "cover", "WHEN: Hexy's name for a held light: cover (%s)" % String(m.sense_card_view().when))
	for k in range(2):
		m.face_tap({"do": "rule_try"}, _t)
		_run(ring, 0.5, "open", m)
		_run(ring, 2.5, "covered", m)
		_run(ring, 3.0, "open", m)
	var rec: Dictionary = _rec("cover")
	check(not rec.is_empty() and String((rec.get("trigger", {}) as Dictionary).get("then", "")) == "song" and rec.senses == ["light", "near"],
		"three tries in: saved as cover, bound to song (%s)" % str(rec.get("trigger")))
	check(_proof("rule_save cover sense=light action=song").size() == 1, "'rule_save cover sense=light action=song' %s" % str(_proof("rule_save")))
	m.update(ring.tick(_t), _t)
	v = m.sense_card_view()
	check(v.rules.size() == 1 and String(v.rules[0].name) == "cover" and bool(v.rules[0].on) and String(v.rules[0].then_words) == "play song" and v.dots == [false, false, false],
		"the rule listed on, the builder empty for the next (%s)" % str(v.rules))
	# the Learn comb: senses only, each its number; near its own cell; the rule's arrows
	var lc: Dictionary = m.face_view(4).comb.learn
	var names: Array = (lc.ring1 as Array).map(func(c): return String(c.name)) + (lc.ring2 as Array).filter(func(c): return not c.is_empty()).map(func(c): return String(c.name))
	check(names.has("near") and names.has("light") and not names.any(func(n): return n in ["chat", "audio", "vision", "movement", "payment", "people"]),
		"04's comb: the senses only, near its own cell %s" % str(names))
	var light: Dictionary = (lc.ring1 as Array).filter(func(c): return c.name == "light")[0]
	var near: Dictionary = (lc.ring1 as Array).filter(func(c): return c.name == "near")[0]
	check(String(light.value).ends_with(" lx") and String(near.value) == "5 cm", "the cells' numbers: light %s, near %s" % [light.value, near.value])
	check(lc.rules == [["light", "near"]] and bool(light.active) and bool(near.active) and light.slots[0].on == true, "the rule's cells: light and near, their edge lit %s" % str(lc.rules))
	# toggle off: not watched; on again
	m.face_tap({"do": "rule_toggle", "name": "cover", "on": false}, _t)
	check(_proof("rule_toggle cover on=false").size() == 1 and ring.actions._watch_targets().is_empty(), "off: 'rule_toggle cover on=false', not watched")
	m.update(ring.tick(_t), _t)
	check(m.face_view(4).comb.learn.rules.is_empty(), "off: no arrow on the comb")
	m.face_tap({"do": "rule_toggle", "name": "cover", "on": true}, _t)
	check(_proof("rule_toggle cover on=true").size() == 1 and ring.actions._watch_targets().size() == 1, "on again: watched")
	m.face_tap({"do": "sense_close"}, _t)
	ProofScript.tail.clear()
	_run(ring, 4.0, "open", m)
	var watch: Array = _proof("watch light,near ")
	check(not watch.is_empty() and String(watch[0]).contains(" near_cm=5.0 "), "the watch line carries the raw proximity: near_cm=5.0 %s" % str(watch))
	_test_alone(ring, m)
	# (build 763: the owner had cover, cover 3 and cover 4, all cover -> hi) duplicates merge:
	# same sense, condition and THEN are one skill, the best known kept, the counts summed
	var base: Dictionary = _rec("cover")
	var store: Object = ring.actions.skill_store
	var t0: Dictionary = ActionsScript.trigger_of(base)
	for k in [3, 4]:
		var dup: Dictionary = base.duplicate(true)
		dup["id"] = "dup-%d" % k
		dup["name"] = "cover %d" % k
		dup["trigger"] = {"then": String(t0.then), "seen": k, "yes": 1, "no": 0, "on": true}
		store.add(dup)
	var other: Dictionary = base.duplicate(true)
	other["id"] = "dup-hi"
	other["name"] = "cover hi"
	other["trigger"] = {"then": "hi", "seen": 1, "yes": 0, "no": 0, "on": true}
	store.add(other)
	ProofScript.tail.clear()
	var merged: int = ring.actions.merge_duplicates()
	var covers: Array = store.records.filter(func(r): return ActionsScript.input_of(r) == "light" and String(ActionsScript.trigger_of(r).then) == String(t0.then))
	var kept: Dictionary = covers[0] if covers.size() == 1 else {}
	check(merged == 2 and covers.size() == 1 and int(ActionsScript.trigger_of(kept).seen) == int(t0.seen) + 7 and int(ActionsScript.trigger_of(kept).yes) == int(t0.yes) + 2,
		"duplicates merge: one cover -> %s kept, seen and yes summed (%d merged, %s)" % [String(t0.then), merged, str(ActionsScript.trigger_of(kept))])
	check(not _rec("cover hi").is_empty() and _proof("skill_merge").size() == 2, "a skill with another THEN is its own; 'skill_merge' said per merge %s" % str(_proof("skill_merge")))
	ring.actions.skill_store.remove("dup-hi")
	var kept_name: String = String(kept.get("name", "cover"))
	# forget
	m.face_tap({"do": "sense", "sense": "light"}, _t)
	m.face_tap({"do": "rule_forget", "name": kept_name}, _t)
	check(_rec(kept_name).is_empty() and _proof("rule_forget " + kept_name).size() == 1 and ring.actions._watch_targets().is_empty(), "forget: gone from the store, not watched")


func _ask_chip(m: Object, label: String) -> String:
	for b: Dictionary in m.chat_view(_t).bubbles:
		if String(b.text).begins_with("cover? → "):
			for c: Dictionary in b.chips:
				if String(c.label) == label:
					return String(c.id)
	return ""


## (gd6, owner GO 2026-10-29) no Hexy near: a rule is never asked and nothing runs alone.
func _test_alone(ring: Object, m: Object) -> void:
	_run(ring, 4.0, "open", m)
	ProofScript.tail.clear()
	_run(ring, 3.0, "covered", m)
	check(_ask_chip(m, "yes") == "" and _proof("skill_needs_who cover action=song").size() >= 1, "covered: a hand skill alone needs a WHO: not asked %s" % str(_proof("skill_")))
	_run(ring, 2.5, "open", m)
	ProofScript.tail.clear()
	check(not Trigger.run(m, "rhythm", _t) and _proof("rhythm_start").is_empty(), "no Hexy near: a rhythm does not run alone")
	Trigger._handle(m, {"n": 9999, "ask": "ask-hi", "name": "cover", "then": "hi", "direct": false}, _t)
	check(_proof("skill_needs_who cover action=hi").size() == 1 and _proof("skill_ask cover").is_empty(), "hi without a WHO: not asked")
	check(not Trigger.run(m, "hi", _t) and String(m.chat_line(_t)["text"]).ends_with("hi: no Hexy near"), "a hi run alone says 'no Hexy near'")
	_run(ring, 3.0, "open", m)


func _clean() -> void:
	for p in [RECEIPTS, _skills_path]:
		for f in [p, p + ".bak", p + ".tmp", p + ".feeds.json", p + ".feeds.json.bak", p + ".feeds.json.tmp", p + ".feeds.jsonl", p + ".staged", p + ".offered"]:
			if f != "" and FileAccess.file_exists(f):
				DirAccess.remove_absolute(ProjectSettings.globalize_path(f))


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true
