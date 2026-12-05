extends SceneTree
## (b206) THE POSE RATE. The A22 gave 3-6 bodies a second: the face window's 150 ms throttle
## capped the body lane at 6.7 frames a second, and all three graphs (face, body, hands) ran on
## the CPU with frames queueing in them. Pinned here, headless:
##   1. the plugin's Godot-side contract: ixbody/9 everywhere, `pose_rate()` in the Kotlin and in
##      the adapter's METHODS, and the reading's keys in the order the proof line prints them,
##   2. the Kotlin's shape: GPU first with a CPU fallback (a build that throws, a crash guard, a
##      GPU that faults before it answers), the lite model on the CPU, one frame in each graph
##      at a time, the face keeping its 150 ms while the body takes every free frame, 640x480,
##   3. the proof line: once a second while the lane is on, from the plugin's reading, and the
##      mock's own count with no plugin; never while the lane is off.
const PoseSense := preload("res://scripts/logic/body/pose_sense.gd")
const BodySense := preload("res://scripts/logic/body/body_sense.gd")
const WorldSense := preload("res://scripts/logic/brain/world_sense.gd")
const OnlineLlm := preload("res://scripts/integration/online_llm.gd")
const IxBodyAdapter := preload("res://scripts/logic/senses/adapters/ixbody_adapter.gd")
const Plugins := preload("res://tests/android/support/plugin_sources.gd")
const KT := "res://android_plugin/ixbody/src/main/kotlin/com/ix64/hexy/body/"
var failed: bool = false


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true


class FakeBody extends Object:
	var reading: String = "in=30 out=14 ms_infer=41 delegate=gpu model=full res=640x480"
	var asked: int = 0
	func pose_set(want: bool) -> bool:
		return want
	func pose_rate() -> String:
		asked += 1
		return reading


func _init() -> void:
	_contract()
	_kotlin()
	_proof_line()
	quit(1 if failed else 0)


func _contract() -> void:
	var info: Dictionary = Plugins.describe("ixbody")
	var v: String = String(info["version"])
	check(v == "ixbody/9", "the Kotlin says ixbody/9 (%s)" % v)
	for need: String in [PoseSense.NEEDS, BodySense.NEEDS, WorldSense.NEEDS, OnlineLlm.VAULT_NEEDS, IxBodyAdapter.REQUIRES]:
		check(need == v, "every seam that binds IxBody needs %s (%s)" % [v, need])
	check(FileAccess.get_file_as_string("res://addons/ixbody/bin/VERSION").strip_edges() == v, "the staged stamp says %s" % v)
	check((info["methods"] as PackedStringArray).has("pose_rate"), "pose_rate is an @UsedByGodot method")
	check(IxBodyAdapter.METHODS.get("pose_rate", -1) == 0, "the adapter speaks pose_rate with no argument")
	var body: String = FileAccess.get_file_as_string(KT + "IxBody.kt")
	check(body.contains("fun pose_rate(): String"), "pose_rate answers a String")
	var pose: String = FileAccess.get_file_as_string(KT + "IxPose.kt")
	var at: int = pose.find("fun rateLine()")
	var line: String = pose.substr(at, 500)
	var last: int = -1
	var ordered: bool = at >= 0
	for k: String in PoseSense.RATE_KEYS:
		var i: int = line.find(k + "=")
		ordered = ordered and i > last
		last = i
	check(ordered, "the plugin's reading carries %s in that order" % str(PoseSense.RATE_KEYS))


func _kotlin() -> void:
	var pose: String = FileAccess.get_file_as_string(KT + "IxPose.kt")
	var body: String = FileAccess.get_file_as_string(KT + "IxBody.kt")
	check(pose.contains("Delegate.GPU") and pose.contains("Delegate.CPU"), "the graphs build on the GPU or on the CPU")
	var b: String = pose.substr(pose.find("private fun build(): Boolean"), 1400)
	check(b.find("buildOn(DELEGATE_GPU)") >= 0 and b.find("buildOn(DELEGATE_GPU)") < b.find("buildOn(DELEGATE_CPU)"), "GPU first, the CPU when the GPU will not build")
	check(b.contains("KEY_GPU_PENDING") and b.contains("KEY_GPU_BAD"), "a GPU build that took the process down is never tried again on that phone")
	check(pose.contains("fun fallBackToCpu()") and pose.contains("GPU_FAULTS_TO_FALLBACK"), "a GPU that faults before its first result rebuilds on the CPU")
	check(pose.contains("POSE_MODEL_LITE") and pose.contains("if (!gpu && hasAsset(POSE_MODEL_LITE)) POSE_MODEL_LITE else POSE_MODEL"), "the lite body model on the CPU, the full one on the GPU")
	check(pose.contains("free(poseBusySince, now)") and pose.contains("free(handBusySince, now)") and pose.contains("BUSY_STALE_MS"), "one frame in each graph at a time: the latest frame, never a queue")
	check(body.contains("val faceDue = now - lastAnalyzeMs >= ANALYZE_EVERY_MS") and body.contains("if (faceDue && gen == generation) lm.detectAsync(image, ts)"), "the face keeps its 150 ms")
	check(body.contains("if (!faceDue && !poseDue) return") and body.contains("if (poseDue) p?.offer(image, ts, atNs)"), "the body takes every frame a graph is free for, and an unwanted frame is closed before any copy")
	check(body.contains("Size(640, 480)") and body.contains("setResolutionSelector"), "640x480 asked of the camera by name")
	check(body.contains("STRATEGY_KEEP_ONLY_LATEST"), "the camera keeps only the latest frame")
	var gradle: String = FileAccess.get_file_as_string("res://android_plugin/ixbody/build.gradle.kts")
	var plug: String = FileAccess.get_file_as_string("res://tools/android/build_plugins.sh")
	check(gradle.contains("\"pose_landmarker_lite.task\" to") and plug.contains("pose_landmarker_lite.task"), "the lite model rides in the AAR (fetchModel and build_plugins)")


func _proof_line() -> void:
	var r: Dictionary = PoseSense.parse_rate("in=30 out=14 ms_infer=41 delegate=gpu model=full res=640x480 junk")
	check(PoseSense.rate_line(r) == "pose_rate in=30 out=14 ms_infer=41 delegate=gpu model=full res=640x480", "the reading parses and prints back whole")
	check(PoseSense.rate_line(PoseSense.parse_rate("")) == "pose_rate in=- out=- ms_infer=- delegate=- model=- res=-", "an empty reading says - for every key")
	# with the plugin
	var p: Node = PoseSense.new()
	var fake := FakeBody.new()
	p.set("_android", fake)
	check(p.rate_proof(0) == "", "off: no line")
	p.set_on(true)
	check(p.rate_proof(1000) == "", "the first call starts the window")
	check(p.rate_proof(1500) == "", "half a second: no line")
	var said: String = p.rate_proof(2000)
	check(said == "hexy proof: pose_rate in=30 out=14 ms_infer=41 delegate=gpu model=full res=640x480", "a second on: the proof line (%s)" % said)
	check(p.rate_proof(2400) == "" and p.rate_proof(3001) != "" and fake.asked == 2, "about once a second")
	p.set_on(false)
	check(p.rate_proof(9000) == "", "off again: no line")
	p.free()
	fake.free()
	# the mock: its own bodies a second
	var m: Node = PoseSense.new()
	m.set_on(true)
	m.rate_proof(0)
	for i in range(12):
		m.offer_mock(PoseSense.mock_pose(float(i)))
	var ms: String = m.rate_proof(1000)
	check(ms == "hexy proof: pose_rate in=- out=12 ms_infer=- delegate=none model=mock res=0x0", "the mock says its own rate (%s)" % ms)
	m.free()
