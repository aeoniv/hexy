extends SceneTree
## OWN TEST (gd6): the body remote's torch and its friend mode.
##   torch adapter mock (live_glass.toggle_torch), the remote_cmd allow-list, rate limit,
##   seq and peer check, the Clean chat gate for the command, and the glass's send/recv.

const Cmd = preload("res://scripts/logic/mesh/remote_cmd.gd")
const Clean = preload("res://scripts/logic/mesh/clean.gd")
const LiveGlass = preload("res://scripts/integration/live_glass.gd")
const Remote = preload("res://scripts/logic/body/body_remote.gd")

var failed: bool = false


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true


func _initialize() -> void:
	# the map: one arm up is the torch, song stays on thumbs up
	check(String(Remote.STARTER["one_up"][0]) == "torch" and String(Remote.STARTER["thumbs_up"][0]) == "song",
		"one arm up -> torch; thumbs up -> song")

	# torch adapter mock
	var g = LiveGlass.new()
	var torch := FakeTorch.new()
	g.torch_of = func() -> Object: return torch
	var a: Dictionary = g.run_action("torch")
	check(bool(a.ok) and bool(a.on) and torch.calls == [true], "torch on (%s)" % str(a))
	var b: Dictionary = g.run_action("torch")
	check(bool(b.ok) and not bool(b.on) and torch.calls == [true, false], "torch off again")
	torch.answer = "camera in use"
	var c: Dictionary = g.run_action("torch")
	check(not bool(c.ok) and String(c.reason) == "camera in use" and not g.torch_lit, "camera in use: false + reason, state kept")
	torch.answer = "no flash"
	check(String(g.run_action("torch").reason) == "no flash", "no flash: false + reason")

	# shape + allow-list
	var good := {"op": "remote", "action": "torch", "from": "Vini", "seq": 1}
	check(Cmd.shape_refusal(good) == "", "a remote command passes its shape")
	check(Cmd.shape_refusal({"op": "remote", "action": "song", "from": "Vini", "seq": 1}) != "", "song is not on the allow-list")
	check(Cmd.shape_refusal({"op": "remote", "action": "rest", "from": "Vini", "seq": 1}) != "", "rest is not on the allow-list")
	check(Cmd.shape_refusal({"op": "remote", "action": "torch", "from": "Vini", "seq": 1, "x": 1}) != "", "no extra field")
	check(Cmd.shape_refusal({"op": "remote", "action": "torch", "from": "Vini", "seq": 2.0}) == "", "a JSON float seq is whole")
	for act: String in ["sound", "vibrate", "torch", "photo"]:
		check(Cmd.shape_refusal({"op": "remote", "action": act, "from": "V", "seq": 3}) == "", "allowed: " + act)
	# the chat gate carries it, and still refuses a bad one
	var allow: Dictionary = Clean.allowance(Clean.KIND_CHAT, ["peer"])
	check(Clean.refusal(good, "peer", allow) == "", "Clean lets the command through on the direct link")
	check(Clean.refusal({"op": "remote", "action": "song", "from": "V", "seq": 1}, "peer", allow) != "", "Clean refuses a non-allowed action")
	check(Clean.refusal({"op": "open"}, "peer", allow) == "", "chat ops unchanged")

	# send side: allow-list + rate limit + rising seq
	var s := Cmd.new()
	var m1: Dictionary = s.make("torch", "Vini", 0)
	check(m1.has("msg") and int(m1.msg.seq) == 1, "first send")
	check(String(s.make("sound", "Vini", 500).get("why", "")) == "too soon", "send rate limit")
	var m2: Dictionary = s.make("sound", "Vini", 1000)
	check(m2.has("msg") and int(m2.msg.seq) == 2, "send after the gap, seq rises")
	check(String(s.make("song", "Vini", 5000).get("why", "")) == "action not allowed", "send allow-list")

	# receive side: peer, seq, rate
	var r := Cmd.new()
	check(r.accept("p", m1.msg, false, 0) == "not a linked peer", "an unlinked peer is refused")
	check(r.accept("p", m1.msg, true, 0) == "", "a linked peer runs")
	check(r.accept("p", m1.msg, true, 5000) == "old seq", "a replay is refused")
	check(r.accept("p", m2.msg, true, 300) == "too soon", "receive rate limit")
	check(r.accept("p", m2.msg, true, 1300) == "", "after the gap it runs")
	check(r.accept("q", m1.msg, true, 1300) == "", "another peer has its own clock")

	# nearest linked
	var peers: Array = [{"id": "a", "linked": false, "direct": true, "hops": 0},
		{"id": "b", "linked": true, "direct": false, "hops": 2},
		{"id": "c", "linked": true, "direct": true, "hops": 1, "last_seen_ms": 5}]
	check(Cmd.nearest_linked(peers) == "c", "nearest: the direct linked one")
	check(Cmd.nearest_linked([]) == "" and Cmd.nearest_linked(null) == "", "nobody linked -> none")

	# the glass end to end: friend mode sends, the friend's glass runs and says it
	var ring := FakeRing.new()
	g.ring_of = func() -> Object: return ring
	g.target = "friend"
	g._fire({"name": "one_up", "conf": 0.9, "range": "far", "action": "torch"})
	check(ring.mesh.sent.size() == 1 and String(ring.mesh.sent[0][0]) == "c" and String(ring.mesh.sent[0][1].action) == "torch",
		"friend mode: torch sent to the nearest linked phone (%s)" % str(ring.mesh.sent))
	check(torch.calls.size() == 4, "friend mode: own torch untouched")
	var g2 = LiveGlass.new()
	var ring2 := FakeRing.new()
	var torch2 := FakeTorch.new()
	var model := FakeModel.new()
	g2.ring_of = func() -> Object: return ring2
	g2.torch_of = func() -> Object: return torch2
	g2.model_of = func() -> Object: return model
	var heard: Dictionary = g2.on_remote_heard("c", ring.mesh.sent[0][1])
	check(bool(heard.ok) and torch2.calls == [true], "the friend's phone ran the torch")
	check(model.said.size() == 1 and String(model.said[0]).ends_with("'s gesture: torch"), "Hexy says it (%s)" % str(model.said))
	check(not bool(g2.on_remote_heard("zz", {"op": "remote", "action": "torch", "from": "x", "seq": 9}).ok), "an unlinked sender is refused")
	# (2026-12-07, owner) Connect's "hi": chat on the allow-list; the friend's phone opens the chat
	# with that Hexy and Hexy says "hi from <name>"
	check(Cmd.shape_refusal({"op": "remote", "action": "chat", "from": "V", "seq": 3}) == "", "allowed: chat")
	check(Clean.refusal({"op": "remote", "action": "chat", "from": "V", "seq": 1}, "peer", allow) == "", "Clean lets chat through on the direct link")
	ring.mesh.sent.clear()
	g.cmd = Cmd.new()
	var hs: Dictionary = g.send_remote("chat", "c")
	check(bool(hs.ok) and ring.mesh.sent.size() == 1 and String(ring.mesh.sent[0][1].action) == "chat", "hi sent over the direct link (%s)" % str(hs))
	var Proof = load("res://scripts/logic/floor/proof.gd")
	var mark: int = Proof.tail.size()
	model.said.clear()
	g2.cmd = Cmd.new()  # the torch above was just heard from c: its receive gap starts fresh
	var hh: Dictionary = g2.on_remote_heard("c", ring.mesh.sent[0][1])
	check(bool(hh.ok) and model.acts == [["together_chat", {"peer": "c"}]] and model.opened == 1, "hi heard: the chat with that Hexy opened (%s)" % str(model.acts))
	check(model.said == ["hi from Vini"], "hi heard: Hexy says 'hi from Vini' (%s)" % str(model.said))
	var rl: Array = []
	for i in range(mark, Proof.tail.size()):
		if String(Proof.tail[i]).contains("remote_recv action=chat from=c ok=true"):
			rl.append(Proof.tail[i])
	check(rl.size() == 1, "proof: remote_recv action=chat ok=true")
	check(torch2.calls == [true], "hi heard: no actuator ran")
	g.free()
	g2.free()
	quit(1 if failed else 0)


class FakeTorch extends RefCounted:
	var calls: Array = []
	var answer: String = ""
	func torch_set(on: bool) -> String:
		calls.append(on)
		return answer


class FakeMesh extends RefCounted:
	signal remote_heard(id: String, msg: Dictionary)
	var sent: Array = []
	var joined_name: String = "Vini"
	func peers() -> Array:
		return [{"id": "c", "linked": true, "direct": true, "hops": 1}]
	func is_linked(id: String) -> bool:
		return id == "c"
	func send_remote(to: String, msg: Dictionary) -> String:
		sent.append([to, msg])
		return ""


class FakeRing extends RefCounted:
	var mesh: FakeMesh = FakeMesh.new()
	func buzz(_ms: int) -> bool:
		return true


class FakeModel extends RefCounted:
	var said: Array = []
	var acts: Array = []
	var opened: int = 0
	func act(id: String, args: Dictionary) -> Dictionary:
		acts.append([id, args])
		return {"ok": true, "reason": ""}
	func open_chat(_now: int) -> void:
		opened += 1
	func say(text: String, _now: int, _a: bool = false, _b: bool = false, _c: bool = false) -> void:
		said.append(text)
