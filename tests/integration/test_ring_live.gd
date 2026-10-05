extends SceneTree
## OWN TEST (s5 ring): the ring drives the REAL techs on a controlled clock.
##   sense    real Senses: the sixteen ticked on the ring's clock, the six
##            add-on signal slots read by sample(); H only from six lines
##   feel     real Character (built by the real HexyStore, as frozen): needs
##            decay with time, a need below 0.5 closes its line, X = lines()
##   judge    real Q6: d = Hamming(X, H), geodesic, becoming, King Wen names
##   speak    real Mnn: no model -> Voice.NO_VOICE, no card
##   share    mesh never started by a tick
##   remember nothing mints: not a tick, not an act entry (the rule is the owner's)
## Expected names and distances are read from sdlc's q6.json copy of the
## record (vertices[i].name), recomputed here independently of the techs.

const Ring = preload("res://scripts/integration/ring.gd")
const VoiceScript = preload("res://scripts/logic/voice/voice.gd")
const JournalScript = preload("res://scripts/logic/journal/journal.gd")
const ReceiptsScript = preload("res://scripts/logic/journal/receipts.gd")
const CharacterScript = preload("res://scripts/logic/brain/character.gd")
const BrainScript = preload("res://scripts/logic/brain/brain.gd")
const TopicScript = preload("res://scripts/logic/mesh/topic.gd")
const View = preload("res://scripts/integration/hexy_view.gd")
const NET_SCRIPTS: PackedStringArray = [
	"res://scripts/logic/mesh/wmn.gd", "res://scripts/logic/mesh/mesh_fabric.gd",
	"res://scripts/logic/mesh/mesh_peer.gd",
]
const RECEIPTS: String = "user://test_ring_live_receipts.json"
const MINT: String = "user://test_ring_live_mint.json"
## The 64 King Wen names of sdlc/hexy/design/q6.json (vertices[i].name, i =
## sum bit_i 2^i, line 1 = bit 0), copied verbatim; see _q6_names().
const Q6_JSON: String = "res://tests/golden/q6_vertices.json"

const Isolate = preload("res://tests/integration/support/isolate.gd")

var failed: bool = false
var _iso: Array = []


func _initialize() -> void:
	preload("res://scripts/logic/brain/fly_connectome.gd").override_pack_dir = "res://packs/ffbrain-flywire-v2"
	_iso = Isolate.paths("rl")
	_clean()
	var ring = Ring.new(RECEIPTS)
	var ch: Object = ring.brain.character
	check(ch != null and ch.get_script() == CharacterScript, "the ring's brain holds the real Character (built by HexyStore)")
	var t0: int = 5_000_000
	var out: Dictionary = ring.tick(t0)
	check(out.sixteen_ran == true, "the first tick reads the sixteen")
	var one_s_later: bool = bool(ring.tick(t0 + 1000).sixteen_ran)
	check(one_s_later == (1000 >= int(ring.senses.period_ms)),
		"a tick 1 s later reads the sixteen only if their period has passed")

	# -- feel: X from the needs -------------------------------------------
	check(out.X is int and int(out.X) >= 0 and int(out.X) <= 63, "X is a 6-bit value (%s)" % str(out.X))
	check(out.X == _bits_from_needs(ch), "X = the six needs read directly (need_i >= 0.5 -> line i)")
	check(out.needs.size() == 6 and _needs_match(out.needs, ch), "the tick reports the six need levels")
	check(out.k == _k_from_needs(ch), "k = the line nearest 0.5 inside the 0.15 band (0 = none): %d" % int(out.k))
	check(out.moving == _moving_from_needs(ch), "moving = every line inside the band, as a mask")
	check(out.becoming == (int(out.X) ^ int(out.moving)), "becoming = X ^ moving")
	check(out.fed == [false, false, false, false, false, false], "at launch no need is fed: fed is six false")
	var before: Array = out.levels.duplicate()
	ch.tick(t0 + 3_600_000)
	check(ch.readout().levels == before, "clock alone has no independent need decay")
	var now: int = t0 + 1000
	ch.route_sense({"kind": "sense", "organ": "tarsi", "value": {"line": 0, "amount": 1.0}})
	out = ring.tick(now)
	check(out.levels == before and out.fed == [false, false, false, false, false, false], "touch cannot feed a line")

	# -- sense / judge: no lines, no H, no d ---------------------------------
	check(out.H == null and out.d == null and out.geodesic == null, "no sensed lines: H, d and geodesic absent")
	check(out.human_lines == [null, null, null, null, null, 0],
		"(s7) only the prompt is read on a desktop (0, nobody typed): five absent human lines")
	check(ring.senses.get("_last_tick_ms") >= t0, "the sixteen ran on the ring's clock")

	# Five lines are not a hexagram.
	# (s7) The ring feeds the six slots from the add-ons every tick, so the
	# readings come in through the actions' provider seam (the
	# SensorSource.set_provider pattern), one named source per line.
	var vals: Array[float] = [0.8, 0.2, 0.9, 0.1, 0.6, 0.4]
	var addons: PackedStringArray = ["sight", "sound", "body", "place", "people", "prompt"]
	for i in range(6):
		var v: float = vals[i]
		var src: String = "test_addon_%d" % (i + 1)
		ring.actions.providers[addons[i]] = func(_now: int) -> Dictionary: return {"value": v, "source": src}
	ring.actions.providers["prompt"] = func(_now: int) -> Dictionary: return {"absent": "test: the sixth line withheld"}
	out = ring.tick(now)
	check(out.H == null and out.d == null, "five sensed lines: H and d still absent")
	ring.actions.providers.erase("prompt")
	ring.actions.providers["prompt"] = func(_now: int) -> Dictionary: return {"value": vals[5], "source": "test_addon_6"}
	out = ring.tick(now)
	var want_h: int = 0b010101
	check(out.H == want_h, "six sensed lines through Senses.put_signal: H = %d (got %s)" % [want_h, str(out.H)])
	var hamming: int = 0
	for i in range(6):
		if ((int(out.X) >> i) & 1) != ((want_h >> i) & 1):
			hamming += 1
	check(out.d == hamming, "d = Hamming(X, H) = %d (got %s)" % [hamming, str(out.d)])
	var walk: Array[int] = []
	for i in range(6):
		if ((int(out.X) ^ want_h) >> i) & 1 == 1:
			walk.append(i + 1)
	check(out.geodesic == walk, "geodesic = the differing lines, ascending %s" % str(walk))
	var names: Array = _q6_names()
	check(names.size() == 64, "q6.json vertex names loaded (64)")
	if names.size() == 64:
		check(out.name_X == names[int(out.X)], "King Wen name of X matches q6.json: %s" % String(out.name_X))
		check(out.name_H == names[want_h], "King Wen name of H matches q6.json: %s" % String(out.name_H))

	# -- speak -------------------------------------------------------------
	check(out.line == VoiceScript.NO_VOICE and out.card == null and not out.voice_available,
		"no model: the voice's fixed no-voice line, no card")
	check(out.ask is Dictionary and out.ask.line != null and String(out.ask.text).contains(" is lowest: ") and out.line != out.ask.text,
		"the lowest line's deterministic ask is its own key, never the voice's line (%s)" % str(out.ask.get("text")))

	# -- share ---------------------------------------------------------------
	var found: PackedStringArray = PackedStringArray()
	_find_net_nodes(root, found)
	check(found.is_empty(), "no mesh node exists after the ticks %s" % str(found))
	check(not bool(out.mesh_available), "the mesh reports absent")

	# -- remember ------------------------------------------------------------
	check(not bool(out.receipt.minted) and out.receipt.kind == "tick", "a tick mints nothing")
	check(ring.receipts.records.is_empty() and not FileAccess.file_exists(RECEIPTS),
		"no receipt row and no receipts file after %d ticks" % 14)
	check(_mint_check() == 0, "an act entry mints nothing yet, whatever its source (typed, add-on named, unnamed)")

	# -- desktop zeros never reach the sixteen --------------------------------
	var zeros: Dictionary = {"accel": Vector3.ZERO, "gravity": Vector3.ZERO, "gyro": Vector3.ZERO,
		"magnet": Vector3.ZERO, "heading_deg": 0.0, "local_hour": 9.5, "screen_on": true}
	var gated: Dictionary = Ring.gate_telemetry(zeros, false)
	check(not gated.has("accel") and not gated.has("gravity") and not gated.has("gyro")
		and not gated.has("magnet") and not gated.has("heading_deg"),
		"no motion sensor on this platform: motion/magnet keys are dropped")
	check(gated.get("local_hour") == 9.5 and gated.get("screen_on") == true, "the clock and focus keys are kept")
	check(Ring.gate_telemetry(zeros, true).has("accel"), "a platform with motion sensors keeps them")
	var partial_topic: RefCounted = TopicScript.new()
	var partial: RefCounted = CharacterScript.new()
	partial.attach_bus(partial_topic)
	partial.readout().levels = [null, 0.5, 0.5, 0.5, 0.5, 0.5]
	check(partial.vitality() == null and partial.mood() == null and is_nan(partial.to_q6_bias()[0]), "an absent level makes vitality, mood and the Q6 bias absent")
	check(partial.publish_body(now + 2) and partial_topic.last("/body").bits == null and partial_topic.last("/body").lines[0] == null and partial_topic.last("/body").has("stage"), "a partial Body keeps known fields without inventing the absent line")
	partial.detach_bus()
	preload("res://scripts/logic/brain/fly_connectome.gd").override_pack_dir = "res://tests/no-pack"
	var absent_brain: RefCounted = BrainScript.new(CharacterScript.new())
	var absent_step: Dictionary = absent_brain.step({"time_ms": 0, "compass_present": false}, 0.016)
	check(absent_step.X == null and absent_step.k == null and absent_step.moving == null, "an absent brain keeps figure, changing line and moving mask absent")
	preload("res://scripts/logic/brain/fly_connectome.gd").override_pack_dir = "res://packs/ffbrain-flywire-v2"

	var nodes: Array = [ring.senses, ring.store, ring.mnn]
	ring.close()
	check(nodes.all(func(n): return not is_instance_valid(n)), "close() frees every node the ring built")
	var after: Dictionary = ring.tick(now + 1000)
	check(after.get("closed") == true and after.get("X") == null and after.get("H") == null,
		"a tick after close() answers closed, touches no freed node")
	ring = null
	_clean()
	Isolate.clean(_iso)
	quit(1 if failed else 0)


func _bits_from_needs(ch: Object) -> int:
	var b: int = 0
	for i in range(6):
		if ch.get_fullness(i) >= 0.5:
			b |= 1 << i
	return b


func _needs_match(needs: Array, ch: Object) -> bool:
	for i in range(6):
		if not is_equal_approx(float(needs[i]), ch.get_fullness(i)):
			return false
	return true


func _k_from_needs(ch: Object) -> int:
	var best: int = 0
	var dist: float = 0.15
	for i in range(6):
		var d: float = absf(ch.get_fullness(i) - 0.5)
		if d < dist:
			dist = d
			best = i + 1
	return best


func _moving_from_needs(ch: Object) -> int:
	var m: int = 0
	for i in range(6):
		if absf(ch.get_fullness(i) - 0.5) < 0.15:
			m |= 1 << i
	return m


## Nothing mints yet: the rule for "an act an add-on sensed" is the owner's
## (economy work). An act entry of any kind -- a typed one, an add-on-named
## one, an unnamed one -- mints nothing and writes no row.
func _mint_check() -> int:
	var r = ReceiptsScript.new(MINT)
	var j = JournalScript.new(r)
	var minted: int = 0
	for act in [{"door": "keyboard", "source": "keyboard"}, {"door": "tarsi", "source": "hexy_sight"},
			{"door": "tarsi", "source": ""}]:
		var row: Dictionary = j.remember({"time_ms": 1, "acts": [act]}, {}, {}, {})
		if bool(row.minted):
			minted += 1
	return minted + r.records.size() + (1 if FileAccess.file_exists(MINT) else 0)


func _q6_names() -> Array:
	var text: String = FileAccess.get_file_as_string(Q6_JSON)
	var doc: Variant = JSON.parse_string(text) if text != "" else null
	if not (doc is Dictionary):
		return []
	var out: Array = []
	out.resize(64)
	for v in (doc as Dictionary).get("vertices", []):
		out[int(v["index"])] = String(v["name"])
	return out


func _find_net_nodes(n: Node, found: PackedStringArray) -> void:
	var s: Script = n.get_script() as Script
	if s != null and NET_SCRIPTS.has(s.resource_path):
		found.append(String(n.get_path()))
	for c in n.get_children():
		_find_net_nodes(c, found)


func _clean() -> void:
	for p in [RECEIPTS, MINT]:
		for f in [p, p + ".bak", p + ".tmp"]:
			if FileAccess.file_exists(f):
				DirAccess.remove_absolute(ProjectSettings.globalize_path(f))


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true
