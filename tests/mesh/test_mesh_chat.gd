extends "res://tests/integration/test_wiring_mesh.gd"
## (mc1; D106, D108, D109) Two stand-in Hexys (two real rings over the signed
## test air): the meeting asked once per Hexy per hour with its one chip; the
## chip opens the chat on both sides; a line travels as a signed chat message
## and shows on the other side under "a Hexy near", never an id; one line a
## second and 280 characters, dropped otherwise both ways; leave both ways;
## an unlink ends it; 08's auto.chat (on by default) opens it on its own.
const Drive = preload("res://scripts/creature/drive.gd")
const Clean = preload("res://scripts/logic/mesh/clean.gd")


var _failed_labels: Array = []


func check(ok: bool, label: String) -> void:
	super.check(ok, label)
	if not ok:
		_failed_labels.append(label)


func said(r: Object) -> Array:
	var tc: Variant = r.last_tick.get("together_chat")
	return (tc.lines as Array).map(func(l): return l.text) if tc is Dictionary else []


func running(r: Object) -> bool:
	var tc: Variant = r.last_tick.get("together_chat")
	return tc is Dictionary and tc.since_ms != null


func run_case() -> void:
	var a = new_ring(0)
	var b = new_ring(1)
	check(a.actions.auto_chat and b.actions.auto_chat, "auto.chat is on by default")
	check(a.act("setting_set", {"key": "auto.chat", "value": false}).ok and not a.actions.auto_chat, "08's switch turns it off")
	check(not a.act("setting_set", {"key": "auto.chat", "value": "yes"}).ok, "the switch is on or off only")
	b.actions.auto_chat = false
	beat(4)
	var a_id: String = a.mesh.my_id()
	var b_id: String = b.mesh.my_id()
	check(a.last_tick.peers is Array and a.last_tick.peers.size() == 1 and a.last_tick.peers[0].linked, "the two Hexys are linked")
	var tc: Dictionary = a.last_tick.together_chat
	check(tc.asking and tc.since_ms == null and said(a).count(a.actions.ASK_SAID) == 1, "the meeting: Hexy asks once")
	check(tc.bearing is float and Drive.of(a.last_tick, clock.ticks_ms()).lean_bearing == tc.bearing, "the creature leans toward the glance's bearing")
	check(not str(tc).contains(b_id) and not str(tc).contains("hexy-"), "no raw id in the tick's together_chat")
	beat(3)
	check(said(a).count(a.actions.ASK_SAID) == 1, "asked once, not each tick")
	# The chip: the chat opens here and the other side hears it.
	check(a.act("together_chat").ok, "the chip opens the chat")
	beat(2)
	check(running(a) and running(b), "the chat together runs on both sides")
	check(not b.last_tick.together_chat.asking, "the other side's ask gives way to the chat")
	# A line travels.
	check(a.act("together_chat", {"text": "hello from a"}).ok, "a line is sent")
	beat(2)
	var heard: Array = (b.last_tick.together_chat.lines as Array).filter(func(l): return l.side == "them")
	check(heard.size() == 1 and heard[0].text == "hello from a" and heard[0].who == "a Hexy near", "it shows on the other side under a Hexy near")
	check(not str(b.last_tick.together_chat).contains(a_id), "no id on the other side")
	# Rate and size, sending.
	check(a.act("together_chat", {"text": "one"}).ok, "a line a second later goes")
	var fast: Dictionary = a.act("together_chat", {"text": "two"})
	check(not fast.ok and String(fast.reason).contains("second"), "a second line inside the second is dropped")
	beat(1)
	var long: Dictionary = a.act("together_chat", {"text": "x".repeat(281)})
	check(not long.ok and String(long.reason).contains("280"), "a line of 281 characters is dropped")
	var full: Dictionary = a.act("together_chat", {"text": "y".repeat(280)})
	check(full.ok, "a line of 280 goes (%s)" % str(full))
	beat(2)
	# Bounds, hearing: shape and rate checked on the receiving side too.
	var n: int = (b.last_tick.together_chat.lines as Array).size()
	b.mesh._chat_take(a_id, {"text": "z", "extra": 1})
	b.mesh._chat_take(a_id, {"text": "w".repeat(300)})
	b.mesh._chat_take(a_id, {"text": "ok now"})
	b.mesh._chat_take(a_id, {"text": "too soon"})
	beat(2)
	var after: Array = (b.last_tick.together_chat.lines as Array).slice(n).map(func(l): return l.text)
	check(after == ["ok now"], "heard: not text only, too long, too soon dropped (%s)" % str(after))
	check(Clean.allowance("chat", [b_id]).kind == "chat" and Clean.refusal({"text": "hi"}, a_id, Clean.allowance("chat", [b_id])) != "",
		"the chat allowance names its Hexy only")
	var env: Dictionary = a.mesh.wmn.fabric._envelope("wmn6chat", {"to": b_id, "msg": {"text": "y".repeat(280)}}, 1, "self")
	var short: Dictionary = a.mesh.wmn.fabric._envelope("wmn6chat", {"to": b_id, "msg": {"text": "hi"}}, 1, "self")
	print("mc1 bytes: a line of 280 = %d bytes signed, of 2 = %d" % [JSON.stringify(env).to_utf8_buffer().size(), JSON.stringify(short).to_utf8_buffer().size()])
	# Hexy's own answer is not sent: a prompt while the chat runs travels nowhere.
	n = (b.last_tick.together_chat.lines as Array).size()
	a.act("prompt", {"text": "what is the weather"})
	beat(2)
	check((b.last_tick.together_chat.lines as Array).slice(n).all(func(l): return l.side != "them"), "Hexy's model answers do not travel")
	# Closing the map saves state even with a chat open; only chat_leave ends it.
	check(not a.act("leave").ok, "the ambiguous leave id is refused")
	check(a.act("map_close").ok, "map_close saves while chatting")
	beat(2)
	check(running(a) and running(b), "map_close leaves the chat connected on both sides")
	# Leave from the other side.
	var lv: Dictionary = b.act("chat_leave")
	beat(2)
	check(lv.ok and not running(b), "leave ends it here (%s)" % str(lv))
	check(not running(a) and said(a).has(a.actions.LEFT_SAID), "the other side hears it")
	check(said(a).count(a.actions.ASK_SAID) == 1, "no new ask after leave inside the hour")
	# (fix) A line sent after leave shows nothing on the other side.
	var them_n: int = (b.last_tick.together_chat.lines as Array).filter(func(l): return l.side == "them").size()
	a.mesh.send_chat(b_id, {"text": "late"})
	beat(2)
	check((b.last_tick.together_chat.lines as Array).filter(func(l): return l.side == "them").size() == them_n, "a line after leave shows nothing")
	# (fix) The other's open, with this phone's auto.chat off and no ask standing: Hexy asks, the chat waits.
	check(a.act("together_chat").ok, "the chip opens it again")
	beat(2)
	check(running(a) and not running(b) and b.last_tick.together_chat.asking, "auto.chat off: the other side asks with its chip, not opened")
	check(b.act("together_chat").ok, "its chip opens it")
	beat(2)
	check(running(b) and running(a), "opened on both")
	check(a.act("chat_leave").ok, "leave from the first side")
	beat(2)
	check(not running(b) and said(b).has(b.actions.LEFT_SAID), "heard on the second")
	# Unlink ends it.
	a.act("together_chat")
	beat(2)
	b.act("together_chat")
	beat(2)
	check(running(a) and running(b), "running before the unlink")
	air.reach(a.mesh.link, b.mesh.link, false)
	beat(4)
	check(not running(a) and not running(b) and said(a).has(a.actions.GONE_SAID), "an unlink ends the chat on both")
	check(a.last_tick.together_chat.peer == null and Drive.of(a.last_tick, clock.ticks_ms()).lean_bearing == null, "no Hexy: no lean")
	air.reach(a.mesh.link, b.mesh.link, true)
	beat(4)
	check(said(a).count(a.actions.ASK_SAID) == 1 and not running(a), "a relink inside the hour does not ask again")
	# Past the hour: asked again (switch off).
	air.reach(a.mesh.link, b.mesh.link, false)
	beat(4)
	clock.advance_ms(3_600_000)
	air.reach(a.mesh.link, b.mesh.link, true)
	beat(4)
	check(said(a).count(a.actions.ASK_SAID) == 2 and a.last_tick.together_chat.asking, "past the hour, asked again")
	# The default: auto.chat on, the chat opens by itself with its bubble.
	a.act("together_chat")
	beat(2)
	a.act("chat_leave")
	air.reach(a.mesh.link, b.mesh.link, false)
	beat(4)
	clock.advance_ms(3_600_000)
	a.act("setting_set", {"key": "auto.chat", "value": true})
	b.actions.auto_chat = true
	air.reach(a.mesh.link, b.mesh.link, true)
	beat(4)
	check(running(a) and running(b) and said(a).has(a.actions.AUTO_SAID), "auto.chat on: the chat opens on its own, the bubble says so")
	check(not a.last_tick.together_chat.asking, "no meeting chip when it opened on its own")
	check(a.act("chat_leave").ok, "and leave ends it")
	beat(2)
	check(not running(a) and not running(b), "on both sides")
	# (fix) Two near: fewest hops, then the most recently heard first.
	var rows: Array = a.actions._near_rows({"peers": [
		{"id": "x", "linked": true, "direct": true, "hops": 1, "near_s": 5.0},
		{"id": "y", "linked": true, "direct": true, "hops": 1, "near_s": 50.0}]})
	check(rows.map(func(p): return p.id) == ["y", "x"], "tie-break: near_s descending")
	for l: String in _failed_labels:
		print("FAILED: ", l)
