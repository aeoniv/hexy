extends RefCounted
const Spine = preload("res://scripts/logic/floor/spine.gd")
const Connect = preload("res://scripts/integration/model/connect.gd")
const Out = preload("res://scripts/integration/model/out.gd")
const Share = preload("res://scripts/integration/model/share.gd")
const ProofScript = preload("res://scripts/logic/floor/proof.gd")
## (gd3, owner: "what is the purpose, what can the user do with it?" -> "it needs to
## trigger something") WHAT A SAVED SKILL TRIGGERS, on the screen's side. Not a face,
## no TAPS (learn.gd answers the sense card's "then" chip; the model's drop_pressed
## hands the ask's chips here). The watcher (actions.gd) recognises a bound skill on
## the live motion and puts it on the tick's skill_seen; here each recognition, once:
##   ask    while the skill has fewer than CONFIRM_NEEDED yes: Hexy's line
##          "Wave? → start rhythm" with [yes] [no]. yes = the trigger runs AND the
##          window is taught as one more example (skill_answer); no = taught as not it.
##   fire   from the CONFIRM_NEEDED-th yes on: the trigger runs directly, a short buzz
##          (ring.buzz: the acts' haptic door) and the line "Wave → rhythm".
## Never while typing, while a new skill is being caught or saved, or while an act
## together counts or runs; a trigger fires by itself (direct) at most once per
## FIRE_COOLDOWN_MS (the watcher already sees one gesture once; a yes is the person's own tap).
## THE TRIGGERS ARE THE CHAT'S OWN CHIPS (screen_model chips_now): rhythm, shot and
## song are act_start of that kind, cast is the cast -- each run as the chip runs it,
## and when the chip is not there now (not linked, no clock, no figure) its own why
## is said; hi is one line in the chat together (together_chat, opened first when
## none is open). (gd4) "Hexy quiet" is built (actions.gd quiet_set): the trigger turns
## it on (by the skill: a state skill's quiet ends with its state), a second trigger
## turns it off; while quiet, Hexy's line "Hexy is quiet" carries [loud], the asks are
## held back (not counted: skill_answer {dropped}), a direct fire still runs.
## (gd3 fix) check D2: a direct fire's line "Wave → rhythm" carries [undo] for UNDO_MS:
## the window is taught as NOT the skill and one confirmation is taken back (under
## CONFIRM_NEEDED it asks again), and an act together this phone started that is still
## counting down is stopped by its own stop (act_stop). D6: an ask the chat could not
## show is not counted (skill_answer {dropped}) and is logged. D7: an act offered to
## this phone is "in an act" too. "hi" is said at most once per HI_EVERY_MS.
## Proof: "hexy proof: skill_ask <name> action=<a>", "skill_fire <name> action=<a> via=yes|direct ok=<bool>",
## "skill_ask_dropped <name>", "skill_undo <name> action=<a> stopped=<bool>".

const HI: String = "hi"
const QUIET: String = "quiet"
## The order the card's chip cycles through (none after the last). (gd6, owner GO
## 2026-10-29) shared acts only: quiet and the solo oracle are no THEN any more.
const ORDER: Array[String] = [Spine.DOOR_RHYTHM, Spine.DOOR_SHOT, Spine.DOOR_SONG, HI, Spine.DOOR_PAY]
## The ask's words: "Wave? → start rhythm".
const ASK_WORDS: Dictionary = {Spine.DOOR_RHYTHM: "start rhythm", Spine.DOOR_SHOT: "shot", Spine.DOOR_SONG: "play song",
	Spine.ACT_CAST: "cast oracle", HI: "say hi", QUIET: "go quiet", Spine.DOOR_PAY: "trade a skill"}
## A rule kept from before whose THEN is not a shared act: kept, never fired.
const NEEDS_SHARED: String = "needs a shared act"
## (build 736) a hand skill with a THEN and no WHO: kept, never asked.
const NEEDS_WHO: String = "needs a who"
## The act's word in "<name> is near, start our <act>?".
const OUR: Dictionary = {Spine.DOOR_PAY: "trade"}
## (gd4) The quiet line and its chip.
const QUIET_LINE: String = "Hexy is quiet"
const LOUD: String = "loud"
## The fire's words are the trigger's own key: "Wave → rhythm".
const YES: String = "yes"
const NO: String = "no"
const UNDO: String = "undo"
const UNDO_MS: int = 8000
const HI_EVERY_MS: int = 60000
const CONFIRM_NEEDED: int = 5
const FIRE_COOLDOWN_MS: int = 5000
const BUZZ_MS: int = 60
## (2026-12-07, owner) An act's ask ("<name> is near, start our shot?") shows on Share only;
## held while another face shows, it goes stale with the offer's own lapse.
const SHARE_STATE: int = 6
const ASK_STALE_MS: int = preload("res://scripts/logic/mesh/act_session.gd").OFFER_MS
## (gd5, A22 build 690: "rhythm: not linked yet", "rhythm doesn't work either") the actions
## with a form on this phone alone: with no Hexy near they run solo (together.gd solo).
const SOLO: PackedStringArray = [Spine.DOOR_RHYTHM, Spine.DOOR_SONG]
## The actions that need another phone: with no Hexy near they are not asked nor fired.
## (gd6, owner GO 2026-10-29) every THEN is a shared act: all of them.
const NEEDS_PEER: PackedStringArray = [HI, Spine.DOOR_SHOT, Spine.DOOR_RHYTHM, Spine.DOOR_SONG, Spine.DOOR_PAY]


## The names of the Hexys linked directly near now.
static func near_names(m: Object) -> Array:
	var out: Array = []
	for p in m._list("peers"):
		if p is Dictionary and p.get("linked") == true and p.get("direct", true) != false:
			out.append(String(p.get("name", String(p.get("id", "")).left(8))))
	return out


## (gd5) A Hexy linked directly near now.
static func peer_near(m: Object) -> bool:
	for p in m._list("peers"):
		if p is Dictionary and p.get("linked") == true and p.get("direct", true) != false:
			return true
	return false


## The trigger after `then` in ORDER ("" = none; after none, the first).
static func next(then: String) -> String:
	var i: int = ORDER.find(then)
	if then == "":
		return ORDER[0]
	return ORDER[i + 1] if i >= 0 and i + 1 < ORDER.size() else ""


## Why a recognition is not acted on now ("" = it is).
static func guard(m: Object) -> String:
	if float(m.typing) > 0.0:
		return "typing"
	if String(m.saving) != "":
		return "saving a skill"
	if int(m.state) == 3 and bool(m.get_meta("teach7_live", false)):
		return "a practice runs"  # (b205b2) a state skill (cover, light) never takes Teach's chat
	var t: Dictionary = m._dict("learn")
	if not t.is_empty() and String(t.get("state", "")) in ["recording", "paused"]:
		return "catching a new skill"
	var phase: String = String(Connect.together(m).get("phase", ""))
	if Connect.IN_ACT.has(phase) or phase == "offered":
		return "an act together is running"
	return ""


## Each tick: the recognitions not handled yet, in order. The first tick only takes
## the count (a recognition from before this screen is not replayed).
static func step(m: Object, now_ms: int) -> void:
	_quiet_step(m, now_ms)
	# (gd6) Hexy's words of the together coin and of the daily coach, each said once
	_notes_step(m, "together_notes", now_ms)
	_notes_step(m, "coach_notes", now_ms)
	# an [undo] past its time goes
	var undos: Dictionary = m.get_meta("trigger_undos", {})
	for id in undos.keys():
		if now_ms >= int((undos[id] as Dictionary).until_ms):
			undos.erase(id)
			_close_drop(m, String(id))
	m.set_meta("trigger_undos", undos)
	_act_asks_stale(m, now_ms)
	_social_step(m, now_ms)
	var seen: Array = m._list("skill_seen")
	var last: int = int(m.get_meta("trigger_n", -1))
	var top: int = last
	for e in seen:
		if e is Dictionary:
			top = maxi(top, int((e as Dictionary).get("n", 0)))
	if last < 0 and not m.has_meta("trigger_n"):
		m.set_meta("trigger_n", maxi(0, top))
		return
	for e in seen:
		if e is Dictionary and int((e as Dictionary).get("n", 0)) > last:
			_handle(m, e as Dictionary, now_ms)
	m.set_meta("trigger_n", maxi(last, top))


static func _handle(m: Object, e: Dictionary, now_ms: int) -> void:
	var why: String = guard(m)
	if why != "":
		m.log_line("%s seen · not acted on: %s" % [String(e.get("name", "")), why])
		return
	if not bool(e.get("social", false)):
		# (gd6, build 736: Motion 1 -> rhythm asked "hexy-65d8 is near, start our rhythm?")
		# a hand skill alone has no WHO: it needs one (a social skill's condition), never asks
		m.act(Spine.ACT_SKILL_ANSWER, {"ask": String(e.get("ask", "")), "dropped": true})
		ProofScript.raw("skill_needs_who %s action=%s" % [String(e.get("name", "")), String(e.get("then", ""))])
		return
	if not ORDER.has(String(e.get("then", ""))):
		# (gd6, owner GO 2026-10-29) kept from before with a solo THEN: never fired
		m.act(Spine.ACT_SKILL_ANSWER, {"ask": String(e.get("ask", "")), "dropped": true})
		ProofScript.raw("skill_needs_shared %s action=%s" % [String(e.get("name", "")), String(e.get("then", ""))])
		return
	if NEEDS_PEER.has(String(e.get("then", ""))) and not peer_near(m):
		# (gd5) an action that needs another phone, none near: not asked, not fired, not counted
		m.act(Spine.ACT_SKILL_ANSWER, {"ask": String(e.get("ask", "")), "dropped": true})
		m.log_line("%s seen · not asked: no Hexy near for %s" % [String(e.get("name", "")), String(e.get("then", ""))])
		ProofScript.raw("skill_ask_alone %s action=%s" % [String(e.get("name", "")), String(e.get("then", ""))])
		return
	if quiet_on(m) and not bool(e.get("direct", false)):
		# (gd4) quiet: the ask is held back and not counted; a direct fire still runs
		m.act(Spine.ACT_SKILL_ANSWER, {"ask": String(e.get("ask", "")), "dropped": true})
		m.log_line("%s seen · not asked: Hexy is quiet" % String(e.get("name", "")))
		ProofScript.raw("skill_ask_quiet %s" % String(e.get("name", "")))
		return
	if bool(e.get("direct", false)):
		fire(m, e, "direct", now_ms)
	else:
		ask(m, e, now_ms)


## (gd6) The tick's `key` notes [{n, text}] not said yet, said once each; the first tick
## only takes the count (nothing from before this screen is replayed).
static func _notes_step(m: Object, key: String, now_ms: int) -> void:
	var notes: Array = m._list(key)
	var meta: String = "notes_n_" + key
	var top: int = -1
	for e in notes:
		if e is Dictionary:
			top = maxi(top, int((e as Dictionary).get("n", 0)))
	if not m.has_meta(meta):
		m.set_meta(meta, maxi(0, top))
		return
	var last: int = int(m.get_meta(meta, 0))
	for e in notes:
		if e is Dictionary and int((e as Dictionary).get("n", 0)) > last:
			m.say(String((e as Dictionary).get("text", "")), now_ms)
	m.set_meta(meta, maxi(last, top))


## (connect refactor) Whether the ask `id` proposes an act together (rhythm, song, shot, pay).
static func ask_is_act(m: Object, id: String) -> bool:
	var row: Variant = (m.get_meta("trigger_asks", {}) as Dictionary).get(id)
	return row is Dictionary and String((row as Dictionary).get("then", "")) in [Spine.DOOR_RHYTHM, Spine.DOOR_SONG, Spine.DOOR_SHOT, Spine.DOOR_PAY]


## (2026-12-07) Whether `id` is the line of an act's ask (open, answered or stale): Share's only.
static func act_line(m: Object, id: String) -> bool:
	return (m.get_meta("trigger_act_lines", {}) as Dictionary).has(id) or (owns(m, id) and ask_is_act(m, id))


## Hexy's ask: one line with [yes] [no]; an older ask still open closes (its chips go).
static func ask(m: Object, e: Dictionary, now_ms: int) -> void:
	var then: String = String(e.get("then", ""))
	var asks: Dictionary = m.get_meta("trigger_asks", {})
	for id in asks.keys():
		_close_drop(m, String(id))
	asks = {}
	var serial: int = int(m._drop_serial)
	var names: Array = e.get("names", near_names(m)) if e.get("names") is Array else near_names(m)
	m._append_drop({"kind": "line", "text": "%s is near, start our %s?" % [", ".join(names), String(OUR.get(then, then))], "buttons": [YES, NO]}, now_ms)
	if int(m._drop_serial) == serial:
		# not shown: not counted, no cooldown (check D6)
		m.act(Spine.ACT_SKILL_ANSWER, {"ask": String(e.get("ask", "")), "dropped": true})
		ProofScript.raw("skill_ask_dropped %s" % String(e.get("name", "")))
		return
	var id: String = "said:%d" % int(m._drop_serial)
	asks[id] = {"ask": String(e.get("ask", "")), "name": String(e.get("name", "")), "then": then, "id": String(e.get("id", "")),
		"social": bool(e.get("social", false)), "hi": bool(e.get("hi", false)), "peers": (e.get("peers", []) as Array).duplicate() if e.get("peers") is Array else [],
		"at_ms": now_ms}
	m.set_meta("trigger_asks", asks)
	if ask_is_act(m, id):
		# its line, open or answered or stale, is Share's: never said on another face
		var lines: Dictionary = m.get_meta("trigger_act_lines", {})
		lines[id] = true
		while lines.size() > 16:
			lines.erase(lines.keys()[0])
		m.set_meta("trigger_act_lines", lines)
	if ask_is_act(m, id) and int(m.state) != SHARE_STATE:
		# (2026-12-07, owner) an act's ask is shown on Share only (screen_model chat_view): held here
		ProofScript.raw("skill_ask_held %s action=%s face=%d" % [String(e.get("name", "")), then, int(m.state)])
	if not bool(e.get("social", false)):
		ProofScript.raw("skill_ask %s action=%s" % [String(e.get("name", "")), then])


## (2026-12-07, owner) An act's ask held off Share goes stale: past the offer's own lapse
## (act_session.gd OFFER_MS), or with its Hexy no longer linked near; its line closes, not counted.
static func _act_asks_stale(m: Object, now_ms: int) -> void:
	var asks: Dictionary = m.get_meta("trigger_asks", {})
	for id in asks.keys():
		var a: Dictionary = asks[id]
		if not ask_is_act(m, String(id)):
			continue
		var why: String = ""
		if now_ms - int(a.get("at_ms", now_ms)) > ASK_STALE_MS:
			why = "old"
		elif not peer_near(m):
			why = "no_hexy_near"
		if why == "":
			continue
		asks.erase(id)
		# dropped: its line leaves the chat (never said late on Share)
		var sid: String = String(id)
		m._said = (m._said as Array).filter(func(d: Variant) -> bool: return not (d is Dictionary and String((d as Dictionary).get("id", "")) == sid))
		m.chat_changed.emit()
		if not bool(a.get("social", false)) and String(a.get("ask", "")) != "":
			m.act(Spine.ACT_SKILL_ANSWER, {"ask": String(a.get("ask", "")), "dropped": true})
		ProofScript.raw("skill_ask_stale %s action=%s why=%s" % [String(a.get("name", "")), String(a.get("then", "")), why])
	m.set_meta("trigger_asks", asks)


## Whether `id` is an open ask's line, or a direct fire's line with its [undo].
static func owns(m: Object, id: String) -> bool:
	return (m.get_meta("trigger_asks", {}) as Dictionary).has(id) or (m.get_meta("trigger_undos", {}) as Dictionary).has(id) \
		or (id != "" and String(m.get_meta("trigger_quiet", "")) == id)


## A chip of an ask touched: the answer taught (skill_answer); yes runs the trigger.
## [undo] on a direct fire's line: undo().
static func answer(m: Object, id: String, label: String, now_ms: int) -> Dictionary:
	if id != "" and String(m.get_meta("trigger_quiet", "")) == id:
		if label != LOUD:
			return {}
		var r0: Dictionary = m.act(Spine.ACT_QUIET_SET, {"on": false, "via": "loud"})
		_quiet_closed(m)
		return r0
	if (m.get_meta("trigger_undos", {}) as Dictionary).has(id):
		return undo(m, id, label, now_ms)
	var asks: Dictionary = m.get_meta("trigger_asks", {})
	var a: Dictionary = asks.get(id, {})
	if a.is_empty() or not (label in [YES, NO]):
		return {}
	asks.erase(id)
	m.set_meta("trigger_asks", asks)
	_close_drop(m, id)
	if bool(a.get("hi", false)):
		# a stranger's match: a yes is the hi act
		return {"ok": run(m, HI, now_ms) if label == YES else true}
	if bool(a.get("social", false)):
		var rs: Dictionary = m.act(Spine.ACT_SOCIAL_ANSWER, {"name": String(a.name), "yes": label == YES})
		if label == YES and bool(rs.get("ok", false)):
			fire(m, a, "yes", now_ms)
		return rs
	var r: Dictionary = m.act(Spine.ACT_SKILL_ANSWER, {"ask": String(a.ask), "yes": label == YES})
	if not bool(r.get("ok", false)):
		m.say(String(r.get("reason", "")), now_ms)
		return r
	if label == YES and _state_ended(m, String(a.name)):
		# (gd5, A22 build 690: a yes after the cover ended said "stays loud", ok=false) the yes
		# counts (skill_answer yes above); nothing runs for a state that is over
		ProofScript.raw("skill_confirm_late %s action=%s" % [String(a.name), String(a.then)])
		m.say("ok, next %s → %s" % [String(a.name), String(ASK_WORDS.get(String(a.then), String(a.then)))], now_ms)
	elif label == YES:
		fire(m, a, "yes", now_ms)
	else:
		m.say("Not %s · Hexy learns from it" % String(a.name), now_ms)
	return r


## (gd5) A state skill whose state is over now (its row not held).
static func _state_ended(m: Object, name: String) -> bool:
	for r in m._list("skills"):
		if r is Dictionary and String(r.get("name", "")) == name:
			return String(r.get("kind", "")) == "state" and r.get("held") != true
	return false


## The trigger runs; direct: the buzz and "Wave → rhythm" first.
static func fire(m: Object, e: Dictionary, via: String, now_ms: int) -> bool:
	var then: String = String(e.get("then", ""))
	# (b205 A3) a sense trigger is a command too: its first fire lands it on Live's ring
	if m.has_method("command_found") and String(e.get("name", "")) != "":
		m.call("command_found", "sense:" + String(e.get("name", "")))
	if via == "direct":
		var last: int = int(m.get_meta("trigger_fired_ms", -FIRE_COOLDOWN_MS - 1))
		# (gd4 fix D1) a state's enter has its own edge: no fire cooldown for it
		if now_ms - last < FIRE_COOLDOWN_MS and String(e.get("edge", "")) != "enter":
			m.log_line("%s → %s: fired %d ms ago" % [String(e.get("name", "")), then, now_ms - last])
			return false
		m.set_meta("trigger_fired_ms", now_ms)
		var ring: Variant = m.ring
		if ring != null and is_instance_valid(ring) and (ring as Object).has_method("buzz"):
			(ring as Object).call("buzz", BUZZ_MS)
		var serial: int = int(m._drop_serial)
		m._append_drop({"kind": "line", "text": "%s → %s" % [String(e.get("name", "")), then], "buttons": [UNDO]}, now_ms)
		if int(m._drop_serial) != serial:
			var undos: Dictionary = m.get_meta("trigger_undos", {})
			undos["said:%d" % int(m._drop_serial)] = {"ask": String(e.get("ask", "")), "name": String(e.get("name", "")), "then": then, "until_ms": now_ms + UNDO_MS}
			m.set_meta("trigger_undos", undos)
	var peers: Array = e.get("peers", []) if e.get("peers") is Array else []
	var ok: bool = run(m, then, now_ms, String(e.get("id", "")), via, String(peers[0]) if not peers.is_empty() else "")
	ProofScript.raw("skill_fire %s action=%s via=%s ok=%s" % [String(e.get("name", "")), then, via, str(ok).to_lower()])
	return ok


## One trigger by the road its chip takes; false (and its why said) when it cannot now.
## (gd4) quiet: on by the skill `by` (via yes / direct), off when Hexy is quiet already.
static func run(m: Object, then: String, now_ms: int, by: String = "", via: String = "", peer: String = "") -> bool:
	# (gd6, owner GO 2026-10-29) a skill's THEN is a shared act: never on this phone alone
	if NEEDS_PEER.has(then) and not peer_near(m):
		m.say("%s: no Hexy near" % then, now_ms)
		return false
	if then == QUIET:
		var q: Dictionary = m.act(Spine.ACT_QUIET_SET, {"on": false, "via": "again"}) if quiet_on(m) \
			else m.act(Spine.ACT_QUIET_SET, {"on": true, "via": via if via != "" else "yes", "by": by})
		if not bool(q.get("ok", false)):
			m.say(String(q.get("reason", "")), now_ms)
		return bool(q.get("ok", false))
	if then == HI:
		var said_ms: int = int(m.get_meta("trigger_hi_ms", -HI_EVERY_MS - 1))
		if now_ms - said_ms < HI_EVERY_MS:
			m.log_line("hi: said %d s ago" % ((now_ms - said_ms) / 1000))
			return false
		m.set_meta("trigger_hi_ms", now_ms)
		if not m.together_open():
			var opened: Dictionary = m.act(Spine.ACT_TOGETHER_CHAT, {})
			if not bool(opened.ok):
				m.say(String(opened.reason), now_ms)
				return false
		var said: Dictionary = m.act(Spine.ACT_TOGETHER_CHAT, {"text": HI})
		if not bool(said.ok):
			m.say(String(said.reason), now_ms)
		return bool(said.ok)
	if then in [Spine.DOOR_PAY, Spine.DOOR_SONG, Spine.DOOR_SHOT, Spine.DOOR_RHYTHM]:
		# (gd6, build 738: a song skill's yes played "hexy_tune.wav" here alone, nothing on the
		# Fold) a skill's THEN is a tap on Share's own door with that Hexy picked: the same act
		# as the door (the baked song for both phones, the shot, the rhythm, the pay picker)
		var to: Dictionary = {}
		for p in m._list("peers"):
			if p is Dictionary and p.get("linked") == true and p.get("direct", true) != false and (peer == "" or String(p.get("id", "")) == peer):
				to = p
				break
		if to.is_empty():
			m.say("%s: no Hexy near" % then, now_ms)
			return false
		# that Hexy picked on Share, as a touch on its node does (no record pending)
		Share._put(m, "pending", "")
		Share._put(m, "peer", String(to.get("id", "")))
		var before: int = int(m._drop_serial)
		ProofScript.raw("skill_door %s peer=%s" % [then, String(to.get("id", "")).left(8)])
		if then == Spine.DOOR_SONG:
			# (gd6, build 740) the door's song act without its picker: the song starts now
			var sr: Dictionary = m.act(Spine.ACT_ACT_START, {"kind": then, "args": {"peer": String(to.get("id", "")), "now": true}})
			if not bool(sr.get("ok", false)):
				m.say("song · " + String(sr.get("reason", "")), now_ms)
			return bool(sr.get("ok", false))
		Share.tap(m, {"do": "activity_door", "act": then}, Share.view(m), now_ms)
		if then == Spine.DOOR_PAY:
			m.go(6, now_ms)
		return int(m._drop_serial) == before or then == Spine.DOOR_PAY
	var key: String = Spine.ACT_CAST if then == Spine.ACT_CAST else "%s:%s" % [Spine.ACT_ACT_START, then]
	for c: Dictionary in m.chips_now():
		if String(c.key) == key:
			return bool(m._do(String(c.act), c.args, "", now_ms))
	if then == Spine.DOOR_RHYTHM:
		# (gd6 fix, build 696) a rhythm always runs: no chip now (no room clock yet) ->
		# the start itself, which runs it on this phone when the shared offer cannot go
		var r0: Dictionary = m.act(Spine.ACT_ACT_START, {"kind": then})
		if not bool(r0.get("ok", false)):
			m.say(String(r0.get("reason", "")), now_ms)
		return bool(r0.get("ok", false))
	# The chip is not there now: the cell's own why (08's and 05's together cells).
	for c: Dictionary in Out.together_cells(m):
		if String(c.get("act", "")) == then and String(c.get("line", "")) != "":
			m.say(String(c.line), now_ms)
			return false
	m.say("%s: not now" % then, now_ms)
	return false


## (gd6, owner GO 2026-10-29) the social skills' asks and the strangers' matches from the
## tick, each said once (its n): "<names> is near, start our <act>?" / "<name> also <does
## X>, say hi?", both [yes] [no]; never with no Hexy near.
static func _social_step(m: Object, now_ms: int) -> void:
	for key: String in ["social_asks", "social_matches"]:
		var rows: Array = m._list(key)
		var meta: String = "trigger_" + key
		var top: int = -1
		for e in rows:
			if e is Dictionary:
				top = maxi(top, int((e as Dictionary).get("n", 0)))
		if not m.has_meta(meta):
			m.set_meta(meta, maxi(0, top))
			continue
		var last: int = int(m.get_meta(meta, 0))
		for e in rows:
			if not (e is Dictionary) or int((e as Dictionary).get("n", 0)) <= last:
				continue
			var d: Dictionary = e
			if not peer_near(m) or guard(m) != "":
				continue
			if key == "social_asks":
				ask(m, {"name": String(d.name), "then": String(d.then), "names": d.get("names", []), "peers": d.get("peers", []), "social": true}, now_ms)
			else:
				_ask_hi(m, d, now_ms)
		m.set_meta(meta, maxi(last, top))


static func _ask_hi(m: Object, d: Dictionary, now_ms: int) -> void:
	var asks: Dictionary = m.get_meta("trigger_asks", {})
	var serial: int = int(m._drop_serial)
	m._append_drop({"kind": "line", "text": String(d.get("text", "")), "buttons": [YES, NO]}, now_ms)
	if int(m._drop_serial) == serial:
		return
	asks["said:%d" % int(m._drop_serial)] = {"ask": "", "name": String(d.get("name", "")), "then": HI, "id": "", "hi": true}
	m.set_meta("trigger_asks", asks)


## (gd4) Whether Hexy is quiet now (the tick's quiet, actions.gd quiet_view).
static func quiet_on(m: Object) -> bool:
	var q: Variant = m.tick.get("quiet")
	return q is Dictionary and bool((q as Dictionary).get("on", false))


## (gd4) Each tick: Hexy turned quiet -> one line "Hexy is quiet" with [loud] (kept as
## the chat's newest line while it lasts); loud again -> its chip goes.
static func _quiet_step(m: Object, now_ms: int) -> void:
	var on: bool = quiet_on(m)
	var was: bool = bool(m.get_meta("trigger_quiet_on", false))
	m.set_meta("trigger_quiet_on", on)
	if on and not was:
		var serial: int = int(m._drop_serial)
		m._append_drop({"kind": "line", "text": QUIET_LINE, "buttons": [LOUD]}, now_ms)
		if int(m._drop_serial) != serial:
			m.set_meta("trigger_quiet", "said:%d" % int(m._drop_serial))
	elif was and not on:
		_quiet_closed(m)


static func _quiet_closed(m: Object) -> void:
	var id: String = String(m.get_meta("trigger_quiet", ""))
	if id != "":
		_close_drop(m, id)
	m.set_meta("trigger_quiet", "")


## An ask's line answered or replaced: its chips go.
static func _close_drop(m: Object, id: String) -> void:
	for d in m._said:
		if d is Dictionary and String((d as Dictionary).get("id", "")) == id:
			(d as Dictionary)["done"] = true
	m.chat_changed.emit()


## [undo] on "Wave → rhythm": the window taught as NOT the skill, one confirmation
## back (skill_answer {undo}); the act together this phone started, still counting
## down, stopped by its own stop.
static func undo(m: Object, id: String, label: String, now_ms: int) -> Dictionary:
	var undos: Dictionary = m.get_meta("trigger_undos", {})
	var u: Dictionary = undos.get(id, {})
	if u.is_empty() or label != UNDO:
		return {}
	undos.erase(id)
	m.set_meta("trigger_undos", undos)
	_close_drop(m, id)
	var then: String = String(u.then)
	var t: Dictionary = Connect.together(m)
	var stopped: bool = false
	if t.get("kind") is String and t.get("kind") == then and t.get("phase") in ["counting", "no_clock"] and Connect.together_handles(m).values().has("stop"):
		stopped = bool(m.act(Spine.ACT_ACT_STOP, {}).get("ok", false))
	var r: Dictionary = m.act(Spine.ACT_SKILL_ANSWER, {"ask": String(u.ask), "yes": false, "undo": true})
	ProofScript.raw("skill_undo %s action=%s stopped=%s" % [String(u.name), then, str(stopped).to_lower()])
	m.say(("Undone · Hexy learns that was not %s" % String(u.name)) if bool(r.get("ok", false)) else String(r.get("reason", "")), now_ms)
	return r
