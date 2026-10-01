extends SceneTree

## skill-contract §1a: rows declared `circular_sincos` (tilt heading rad,
## clock phase day_fraction) are fed to the mushroom body as sin/cos, never
## z-scored, so 23:59 and 00:01 land on the same KC code.

const FlySkillMemoryScript := preload("res://scripts/logic/brain/fly_skill_memory.gd")
const TOY_PACK := "res://tests/golden/ffbrain-toy-pack"
const C := 2
const T := 32

var _failures := 0


func _initialize() -> void:
	_test_manifest_map()
	_test_wrap_lands_on_same_code()
	quit(0 if _failures == 0 else 1)


func _test_manifest_map() -> void:
	var manifest: Array = [
		{"channel_id": "light", "unit": "log10_lux", "invariance": []},
		{"channel_id": "context.tilt_heading", "unit": "rad", "invariance": ["circular_sincos"]},
		{"channel_id": "context.clock_phase", "unit": "day_fraction", "invariance": ["circular_sincos"]},
	]
	var map: Dictionary = FlySkillMemoryScript.circular_map_from_manifest(manifest)
	_check(not map.has(0), "a linear row is not circular")
	_check(is_equal_approx(float(map.get(1, 0.0)), 1.0), "rad rows scale by 1")
	_check(is_equal_approx(float(map.get(2, 0.0)), TAU), "phase rows scale by TAU")


func _window(phase: float) -> PackedFloat32Array:
	var v := PackedFloat32Array()
	v.resize(C * T)
	for t in T:
		v[t] = sin(float(t) * 0.4)      # row 0: a wave, linear
		v[T + t] = phase                # row 1: clock phase held across the window
	return v


func _test_wrap_lands_on_same_code() -> void:
	var mb: RefCounted = FlySkillMemoryScript.new()
	_check(mb.load_pack(TOY_PACK), "toy pack loads (%s)" % mb.load_error)
	mb.configure(C, T, 8)
	mb.set_circular_channels({1: TAU})
	var late: PackedInt32Array = mb.encode(_window(0.999))
	var early: PackedInt32Array = mb.encode(_window(0.001))
	var noon: PackedInt32Array = mb.encode(_window(0.5))
	_check(late.size() > 0, "a circular row still yields a code (%d cells under the APL)" % late.size())
	_check(_overlap(late, early) >= 0.75,
		"23:59 and 00:01 share the code (overlap %.2f)" % _overlap(late, early))
	_check(_overlap(late, noon) < _overlap(late, early),
		"midnight is closer to itself than to noon (%.2f vs %.2f)" % [_overlap(late, noon), _overlap(late, early)])
	mb.streaming = true
	var bag_late: Dictionary = mb.encode_stream(_window(0.999))
	var bag_early: Dictionary = mb.encode_stream(_window(0.001))
	_check(not bag_late.is_empty(), "streaming yields a bag with a circular row")
	var shared := 0
	for k in bag_late:
		if bag_early.has(k):
			shared += 1
	_check(float(shared) / float(maxi(1, bag_late.size())) >= 0.75,
		"streaming: 23:59 and 00:01 share the bag (%d/%d)" % [shared, bag_late.size()])


func _overlap(a: PackedInt32Array, b: PackedInt32Array) -> float:
	var hit := 0
	for x in a:
		if b.has(x):
			hit += 1
	return float(hit) / float(maxi(1, a.size()))


func _check(condition: bool, label: String) -> void:
	if condition:
		print("PASS ", label)
	else:
		_failures += 1
		printerr("FAIL ", label)
