extends SceneTree
## OWN TEST (s7 actions, slice 1): the ring's tick carries the six add-ons
## and the gauge.
##   - GAUGE (contracts invariants.laws.sixG.gauge; t6 proposal F-D#1): every
##     tick carries a frame {place, time, body}, each a reading or null with
##     its reason;
##   - each human line is a named reading or absent with its reason
##     (human_why): sight and place have no source in this build, people
##     waits for the mesh, sound waits for the person's Allow all, body has no
##     motion sensor on a desktop, prompt is always read (0 until a prompt);
##   - H, d and the geodesic stay absent while any line is absent (C03);
##   - with a microphone level (the live senses' provider seam) and the
##     person's Allow all, the microphone stays closed (D34, B3) until a
##     sound skill or a shared act holds it; then the sound line is the
##     microphone's;
##   - k is an index, becoming takes a mask (C02): line_mask(3) = 4, (0) = 0,
##     and the tick's becoming is X ^ (the moving mask).

const Ring = preload("res://scripts/integration/ring.gd")
const ActionsScript = preload("res://scripts/integration/actions.gd")
const Q6Script = preload("res://scripts/logic/q6/q6.gd")
const RECEIPTS: String = "user://test_tick_frame_receipts.json"

const Isolate = preload("res://tests/integration/support/isolate.gd")

var failed: bool = false
var _iso: Array = []


func _initialize() -> void:
	preload("res://scripts/logic/brain/fly_connectome.gd").override_pack_dir = "res://packs/ffbrain-flywire-v2"
	_iso = Isolate.paths("tf")
	Isolate.clean(_iso)
	_iso = Isolate.paths("tf")
	var ring = Ring.new(RECEIPTS)
	Consents.clear()
	ring.actions._asked_here.clear()
	ring.has_motion_sensors = false
	ring.actions.live.has_motion_sensors = false
	var t0: int = 7_000_000
	var all_framed: bool = true
	var out: Dictionary = {}
	for i in range(5):
		out = ring.tick(t0 + i * 1000)
		var f: Variant = out.get("frame")
		all_framed = all_framed and f is Dictionary and (f as Dictionary).has("place") \
			and (f as Dictionary).has("time") and (f as Dictionary).has("body") \
			and int((f as Dictionary).time.t_ms) == t0 + i * 1000
	check(all_framed, "gauge: every tick carries a frame {place, time, body} on the tick's clock")
	check(out.frame.place == null and String(out.frame.why.place).contains("ixloc"), "frame.place absent, with why")
	check(out.frame.body == null and out.frame.why.body != null, "frame.body absent on a desktop, with why")

	var why: Array = out.human_why
	check(why.size() == 6, "human_why has six entries")
	check(why[0] == ActionsScript.SIGHT_ABSENT, "sight: absent, no camera reader (%s)" % str(why[0]))
	check(String(why[1]).contains("Allow all"), "sound: absent until the person allows it (%s)" % str(why[1]))
	check(why[2] == "no motion sensor read on this device", "body: absent, no motion sensor (%s)" % str(why[2]))
	check(why[3] == ActionsScript.PLACE_ABSENT, "place: absent, no location source")
	check(why[4] == ActionsScript.PEOPLE_ABSENT, "people: absent, no Nearby on this device (the mesh starts by itself where there is)")
	check(why[5] == null and out.human_lines[5] == 0 and out.human_signals[5].source == "prompt",
		"prompt: always read, 0 while nobody typed")
	check(out.H == null and out.d == null and out.geodesic == null, "H, d and the geodesic absent (C03)")

	var level: Array = [0.8]
	ring.actions.live.sound_provider = func() -> Variant: return level[0]
	ring.actions.is_android = false
	ring.act("allow_all")
	out = ring.tick(t0 + 5500)
	check(out.human_why[1] == ActionsScript.MIC_CLOSED and not ring.actions.live.mic_open(),
		"allowed, and no sound skill or shared act: the microphone stays closed (%s)" % str(out.human_why[1]))
	ring.actions.hold_mic("a sound skill", true)
	out = ring.tick(t0 + 6000)
	check(out.human_why[1] == null and out.human_signals[1].source == "microphone" and out.human_lines[1] == 1,
		"with the mic open the sound line is the microphone's (yang at 0.8)")
	level[0] = 0.1
	out = ring.tick(t0 + 7000)
	check(out.human_lines[1] == 0, "and yin when the room is quiet (0.1)")
	check(out.H == null, "H still absent: sight and place have no source on this build")

	check(Q6Script.line_mask(3) == 4 and Q6Script.line_mask(0) == 0 and Q6Script.line_mask(1) == 1
		and Q6Script.line_mask(6) == 32 and Q6Script.line_mask(7) == -1, "k is an index: line_mask(3) = 4, (0) = 0, (7) refused")
	var q = Q6Script.new()
	var x: int = 0b101010
	var b3: int = int(q.judge(null, x, 3, Q6Script.line_mask(3)).becoming)
	check(b3 == (x ^ 4), "becoming with k = 3 flips only line 3 (%d -> %d)" % [x, b3])
	check(int(q.judge(null, x, 0, Q6Script.line_mask(0)).becoming) == x, "k = 0 leaves X unchanged")
	check(out.becoming == (int(out.X) ^ int(out.moving)), "the tick's becoming is X ^ the moving mask")

	# The frame's body is line 3's own reading (one source, one value).
	ring.actions.live.motion_provider = func() -> Dictionary:
		return {"accel": Vector3(0.0, 9.81, 0.0), "gyro": Vector3.ZERO}
	var t: int = t0 + 8000
	for i in range(20):
		t += 63
		ring.actions.live.poll(t)
	out = ring.tick(t)
	check(out.human_why[2] == null and out.human_signals[2].source == "accelerometer+gyroscope"
		and out.frame.body is Dictionary and is_equal_approx(float(out.frame.body.level), float(out.human_signals[2].value)),
		"with motion rows: line 3 and the frame's body are the same reading (%s)" % str(out.frame.body))
	ring.close()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(RECEIPTS))
	Isolate.clean(_iso)
	quit(1 if failed else 0)


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true
