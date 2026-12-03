extends SceneTree
## (b205 A2 / A3 / A4, mock v7) THE SHELL'S RING: one true hexagonal ring (axial k = 7, flat-top,
## 42 cells) between the cube's disc and the old disc's rim, clockwise from the top, no cell over
## the disc, neighbours edge to edge. LIVE'S COMMANDS: found by doing (gold while new, then lit),
## one entry per shape whatever its source, one merged action list (photo = shot), a tap on a cell
## offers it, a chip sets it. A held stance sets the Sun. FIRST CONTACT: a fresh profile opens on
## Live with "I see you. Wave at me!", the first wave asks the birth.
const HexRing := preload("res://ui/hex_ring.gd")
const Commands := preload("res://scripts/logic/body/commands.gd")
const RemoteMap := preload("res://scripts/logic/body/remote_map.gd")
const BodyRemote := preload("res://scripts/logic/body/body_remote.gd")
const LiveRing := preload("res://scripts/integration/model/live_ring.gd")
const Scratch := preload("res://tests/support/scratch.gd")
var failed: bool = false


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true


class FakeAsk extends RefCounted:
	var started: int = 0
	func start() -> String:
		started += 1
		return "When were you born?"


class FakeModel extends Object:
	var state: int = 2
	var _now_ms: int = 0
	var lines: Array = []
	var birth_ask = FakeAsk.new()
	func _dict(_k: String) -> Dictionary:
		return {}
	func say(t: String, _n: int = 0, _a = null, _b = null, _c = null) -> void:
		lines.append(t)
	func command_found(id: String) -> bool:
		return LiveRing.found(self, id, _now_ms)


## A standing body, both arms down, all joints seen (still: no jitter).
func body() -> PackedFloat32Array:
	var n := PackedFloat32Array()
	for i in range(33):
		n.append_array([0.5 + 0.08 * sin(float(i) * 1.3), 0.15 + float(i) / 45.0, 0.0, 1.0])
	for p in [[11, 0.45, 0.4], [12, 0.55, 0.4], [23, 0.46, 0.7], [24, 0.54, 0.7], [13, 0.44, 0.5], [14, 0.56, 0.5],
			[15, 0.44, 0.6], [16, 0.56, 0.6], [25, 0.46, 0.85], [26, 0.54, 0.85], [27, 0.46, 1.0], [28, 0.54, 1.0]]:
		n[int(p[0]) * 4] = float(p[1])
		n[int(p[0]) * 4 + 1] = float(p[2])
	return n


func _init() -> void:
	# --- A2 the ring's geometry ---
	var shell: float = 190.0
	var s: float = HexRing.side_for(shell)
	var cs: Array[Vector2] = HexRing.centres(s)
	check(cs.size() == 42 and HexRing.COUNT == 42, "42 cells on ring k=7")
	var far: float = 0.0
	var near: float = INF
	for c: Vector2 in cs:
		for p: Vector2 in HexRing.hexagon(c, s):
			far = maxf(far, p.length())
			near = minf(near, p.length())
	var disc: float = HexRing.disc_for(shell, 2.0)
	check(far <= shell + 0.01, "ring inside the shell (%.1f <= %.1f)" % [far, shell])
	check(near > disc, "no cell over the disc (%.1f > %.1f)" % [near, disc])
	check(disc > 0.6 * shell and disc < 0.8 * shell, "the disc keeps the centre (%.1f of %.1f)" % [disc, shell])
	check(absf(cs[0].x) < 0.01 and cs[0].y < 0.0, "cell 0 at the top")
	var cw: bool = true
	for i in range(1, cs.size()):
		var a0: float = fposmod(rad_to_deg(atan2(cs[i - 1].x, -cs[i - 1].y)), 360.0)
		var a1: float = fposmod(rad_to_deg(atan2(cs[i].x, -cs[i].y)), 360.0)
		cw = cw and a1 >= a0
	check(cw, "filled clockwise")
	var edge: bool = true
	for i in range(cs.size()):
		edge = edge and absf(cs[i].distance_to(cs[(i + 1) % cs.size()]) - s * sqrt(3.0)) < 0.01
	check(edge, "each cell touches the next (a true ring)")
	check(HexRing.cell_at(cs[5], s) == 5 and HexRing.cell_at(Vector2.ZERO, s) == -1, "cell hit test")

	# --- A3 the commands ---
	var dir: String = Scratch.make("shell")
	check(dir != "", "scratch folder")
	Commands.path = dir.path_join("commands.json")
	RemoteMap.path = dir.path_join("remote.json")
	Commands.reset_cache()
	RemoteMap.reset_cache()
	check(Commands.actions().has("photo") and Commands.action_word("photo") == "shot", "one action list, photo = shot")
	check(Commands.source_of("fist") == "hand" and Commands.source_of("both_up") == "body" and Commands.source_of("stance") == "stance" \
		and Commands.source_of("sense:wave") == "sense" and Commands.source_of("my_x") == "own", "each source once")
	check(Commands.found_ids().is_empty(), "nothing found on a fresh profile")
	var m := FakeModel.new()
	m._now_ms = 1000
	check(LiveRing.found(m, "fist", 1000), "fist found")
	check(not LiveRing.found(m, "fist", 1100), "found once")
	check(Commands.is_new("fist", 1500) and not Commands.is_new("fist", 1000 + Commands.NEW_MS + 1), "gold while new, then lit")
	check(String(m.lines[-1]).begins_with("New command: fist"), "Hexy says the new command")
	check(not bool((RemoteMap.current().get("peace") as Dictionary).on), "peace off before")
	LiveRing.found(m, "peace", 1200)
	check(bool((RemoteMap.current().get("peace") as Dictionary).on), "found by doing switches it on")
	var cells: Array = LiveRing.cells(m)
	check(cells.size() == 2 and String(cells[0].word) == "fist" and bool(cells[0].gold), "Live's ring holds them in order")
	m.state = 3
	check(LiveRing.cells(m).is_empty() and LiveRing.waiting(m), "off Live: the menu cube's gold dot")
	m.state = 2
	LiveRing.tap(m, {"do": "ring_cell", "id": "fist"}, 1300)
	check(not Commands.is_new("fist", 1301), "a tapped cell is lit")
	var g: Dictionary = LiveRing.guide(m)
	check(String(g.get("phase", "")) == "ring_pick" and (g.chips as Array).size() == Commands.actions().size(), "the cell offers the one list")
	LiveRing.tap(m, {"do": "ring_set", "id": "fist", "a": "photo"}, 1400)
	check(Commands.action_of("fist") == "photo", "a chip sets the action")
	check(not Commands.set_action("fist", "nope"), "an unknown action is refused")
	# the held shape is found once per hold, whatever the map says
	var br := BodyRemote.new()
	var up := body()
	for i in [15, 16]:
		up[i * 4 + 1] = 0.05  # both wrists over the head
	br.feed_pose(up, 0)
	check(br.held(100) == "", "not held yet")
	br.feed_pose(up, 700)
	check(br.held(700) == "both_up" and br.held(800) == "", "held once per hold")

	# --- A3 the stance sets the Sun; the stance wins in a practice ---
	var bits: int = -1
	for t in range(0, 1600, 50):
		var b: int = LiveRing.feed(m, body(), 5000 + t)
		if b >= 0:
			bits = b
	check(bits >= 0 and LiveRing.sun_bits(m) == bits, "a held stance sets the Sun (%d)" % bits)
	check(Commands.is_found("stance"), "the stance is a command found")
	check(not LiveRing.stance_wins(m), "no practice: arm shapes fire")
	m.set_meta("learn_board_practice", {"sign": 1})
	check(LiveRing.stance_wins(m), "a practice runs: the stance wins")
	m.set_meta("learn_board_practice", {})

	# --- A4 first contact ---
	var f := FakeModel.new()
	f.set_meta("first_contact", "wave")
	check(LiveRing.guide(f).is_empty() and LiveRing.FIRST_LINE == "I see you. Wave at me!", "Hexy asks a wave (the greeting), Allow all stays newest")
	LiveRing.found(f, "wave", 2000)
	check(f.birth_ask.started == 1 and String(f.get_meta("first_contact")) == "birth" and f.lines.has("When were you born?"), "the first wave asks the birth")
	LiveRing.found(f, "wave", 2100)
	check(f.birth_ask.started == 1, "asked once")
	# the real model: a fresh profile opens on Live with the greeting, Allow all the newest line
	var SM: GDScript = load("res://scripts/integration/screen_model.gd")
	var keep_greeted: String = SM.GREETED_PATH
	SM.GREETED_PATH = dir.path_join("greeted.json")
	var sm: Object = SM.new()
	sm.update({"birth": null, "receipts_count": 0, "last_feeds": [], "skills": [], "allow_all": {"due": true, "text": "Let Hexy sense", "accept": "Allow all"}}, 1000)
	var bs: Array = sm.chat_view(1000).bubbles
	check(int(sm.state) == 2 and String(bs[0].text) == "I see you. Wave at me!", "fresh profile: Live, I see you")
	check(String(bs[-1].id).contains("permission"), "Allow all stays the newest line")
	check(not bool(sm.birth_ask.active()), "the birth waits for the wave")
	SM.GREETED_PATH = keep_greeted
	print("hexy proof: shell_ring cells=%d disc=%.1f found=%d" % [cs.size(), disc, Commands.found_ids().size()])
	m.free()
	f.free()
	Commands.path = Commands.DEFAULT_PATH
	RemoteMap.path = RemoteMap.DEFAULT_PATH
	Commands.reset_cache()
	RemoteMap.reset_cache()
	Scratch.remove(dir)
	quit(1 if failed else 0)
