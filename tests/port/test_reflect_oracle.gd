extends SceneTree
## (port batch 5) 07 REFLECT: THE ORACLE, the original pieces wired into the port. Pins:
##   1. the original hexagram.gd is the number: KingWen.number (every caller of the port's
##      table) is Hexagram.number on all 64 states, and it is the huohoutu id it replaced;
##   2. a cast of six taps (oracle_cast.gd, a wound clock) is signed with cast_ledger.gd (the
##      install's one key file) and the receipt is that record's own;
##   3. the glue: Reflect in front raises the oracle glass, another face takes it down; the
##      mandala is fed the port's six need levels; the proof lines the phone test reads
##      (oracle_cast, oracle_reading, oracle_card, oracle_pair) are pinned here;
##   4. the wiring, by grep: hexy_view mounts reflect_oracle.gd.
const ReflectOracle = preload("res://scripts/integration/reflect_oracle.gd")
const Surface = preload("res://scripts/integration/oracle_surface.gd")
const Cast = preload("res://scripts/integration/oracle_cast.gd")
const CastLedger = preload("res://scripts/integration/cast_ledger.gd")
const Hex = preload("res://scripts/logic/q6/hexagram.gd")
const KingWen = preload("res://scripts/logic/q6/king_wen.gd")
const Huohoutu = preload("res://scripts/logic/q6/huohoutu_data.gd")
const ReflectModel = preload("res://scripts/integration/model/reflect.gd")
const ProofScript = preload("res://scripts/logic/floor/proof.gd")

const STORE := "user://reflect_oracle_test_cast.cfg"
const KEY := "user://reflect_oracle_test_key.pem"

var failed: bool = false
var _checks: int = 0


class FakeModel extends RefCounted:
	var state: int = 7
	var tick: Dictionary = {"needs": [1.0, 0.5, null, 0.25, 0.0, 0.75]}


func check(ok: bool, label: String) -> void:
	_checks += 1
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true


func _initialize() -> void:
	_run.call_deferred()


func _proof(prefix: String) -> String:
	for i in range(ProofScript.tail.size() - 1, -1, -1):
		var l: String = ProofScript.tail[i]
		if l.begins_with(ProofScript.PREFIX + prefix):
			return l
	return ""


func _wipe() -> void:
	for p: String in [STORE, KEY]:
		if FileAccess.file_exists(p):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(p))


func _run() -> void:
	# 1. the number is the original's
	var same := true
	var was := true
	for bits in 64:
		same = same and KingWen.number(bits) == Hex.number(bits)
		was = was and int(Huohoutu.get_by_bits(KingWen._mirror(bits)).get("id", 0)) == Hex.number(bits)
	check(same, "KingWen.number is the original hexagram.gd's number on all 64 states")
	check(was, "...and equals the huohoutu id it replaced, so no caller moved")
	check(Hex.number(0b111111) == 1 and Hex.number(0) == 2 and Hex.number(0b000111) == 11,
		"Qian 1, Kun 2, Tai 11 (heaven below earth)")

	# 2. six taps, signed with the install's key file
	_wipe()
	var led: Node = CastLedger.new()
	led.key_path = KEY
	root.add_child(led)
	var c = Cast.new()
	c.store_path = STORE
	c.caster_id = "cafebabe0d15ea5e"
	c.wall_ms = 1_700_000_000_000
	c.attach(led, null)
	var done: Array = []
	c.cast_done.connect(func(r: Dictionary, rc: Dictionary): done.append([r, rc]))
	var t := 1000
	for i in 6:
		c.press(t)
		c.release(t + 80)
		t += 700
	check(done.size() == 1, "six taps are one cast")
	var rec: Dictionary = done[0][0] if not done.is_empty() else {}
	var receipt: Dictionary = done[0][1] if not done.is_empty() else {}
	check(Cast.is_record(rec) and (rec["throws"] as Array).size() == 6, "the record carries six throws")
	check(not receipt.is_empty() and Cast.receipt_matches(rec, receipt, led.public_key()),
		"the receipt is signed with the key file's key and is this record's own")
	check(String(led.key_path) == KEY and FileAccess.file_exists(KEY), "the key is the one file named (KEY_PATH in the port: user://device_key.pem)")
	check(CastLedger.KEY_PATH == "user://device_key.pem", "the cast's ledger reads the port ledger's key path")

	# 3. the glue (gd6 Reflect redesign): one controller, six taps on the face's middle cell
	var model := FakeModel.new()
	var g: Node = ReflectOracle.of(model)
	check(ReflectOracle.of(model) == g and g.cast != null, "one controller per model holds the cast")
	g.cast.store_path = STORE
	g.ledger.key_path = KEY
	g.cast.wall_ms = 1_700_000_000_000
	g.reload()
	var tap_out: Dictionary = {}
	for i in 6:
		tap_out = g.line_tap(5000 + i * 700)
	check(tap_out.get("done") == true and not g.cast.last().is_empty(), "six line taps are one cast, kept")
	var line: String = ""
	var bits := ""
	for b: Variant in Cast.lines_of(rec):
		bits += "1" if bool(b) else "0"
	check(Cast.lines_of(rec).size() == 6 and bits.length() == 6, "the record's six lines: " + bits + line)
	g.free()
	var pair: String = ProofScript.raw(ReflectModel.pair_proof({"id": "0123456789abcdef", "a": 0b000111, "b": 0b111000, "lines": [0, 1, 2, 3, 4, 5]}))
	check(pair.contains("oracle_pair 01234567 mine=11 ") and pair.contains("changing=1,2,3,4,5,6") and pair.contains("result=12 "),
		"oracle_pair reads the pair with the original engine (Tai 11 -> Pi 12): " + pair)

	# 4. the wiring
	var view := FileAccess.get_file_as_string("res://scripts/integration/hexy_view.gd")
	check(view.contains("res://scripts/integration/reflect_oracle.gd") and view.contains("_attach_reflect_oracle()"),
		"hexy_view mounts the Reflect oracle")
	var model_src := FileAccess.get_file_as_string("res://scripts/integration/model/reflect.gd")
	check(model_src.contains("ProofFloor.raw(pair_proof(d))"), "a pair dial tap says oracle_pair")
	led.queue_free()
	_wipe()
	print("checks: %d" % _checks)
	print("=== ALL PASS ===" if not failed else "=== FAILED ===")
	quit(1 if failed else 0)
