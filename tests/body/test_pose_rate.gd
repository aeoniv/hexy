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


class OldBody extends Object:
	func pose_set(want: bool) -> bool:
		return want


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
	var line: String = pose.substr(at, 700)
	var last: int = -1
	var ordered: bool = at >= 0
	for k: String in PoseSense.RATE_KEYS.slice(0, 8):  # got= is this seam's own
		var i: int = line.find(k + "=")
		ordered = ordered and i > last
		last = i
	check(ordered, "the plugin's reading carries %s in that order" % str(PoseSense.RATE_KEYS.slice(0, 8)))


func _kotlin() -> void:
	var pose: String = FileAccess.get_file_as_string(KT + "IxPose.kt")
	var body: String = FileAccess.get_file_as_string(KT + "IxBody.kt")
	check(pose.contains("Delegate.GPU") and pose.contains("Delegate.CPU"), "the graphs build on the GPU or on the CPU")
	var b: String = pose.substr(pose.find("private fun build(): Boolean"), 1400)
	check(b.contains("buildOn(COMBO_CPU)") and b.contains("buildGuarded("), "a placement with a GPU graph that will not build falls through to the CPU")
	check(b.contains("KEY_GPU_PENDING") and b.contains("KEY_GPU_BAD"), "a GPU build that took the process down is never tried again on that phone")
	check(pose.contains("fun fallBackToCpu()") and pose.contains("GPU_FAULTS_TO_FALLBACK"), "a GPU that faults before its first result rebuilds on the CPU")
	check(pose.contains("POSE_MODEL_LITE") and pose.contains("val wantLite = combo.substringBefore(\"+\") != DELEGATE_GPU") and pose.contains("if (wantLite && hasAsset(POSE_MODEL_LITE)) POSE_MODEL_LITE else POSE_MODEL"), "the lite body model on the CPU, the full one on the GPU")
	# (b208) the A22: body 145 ms and hands 210-290 ms with both on the one GPU. Never both there.
	check(pose.contains("val COMBOS = arrayOf(COMBO_BODY_GPU_LITE, COMBO_BODY_GPU, COMBO_HANDS_GPU, COMBO_CPU)") and pose.contains("const val COMBO_BODY_GPU_LITE = \"gpu-lite+cpu\"") and pose.contains("const val COMBO_BODY_GPU = \"gpu+cpu\"")
		and pose.contains("const val COMBO_HANDS_GPU = \"cpu+gpu\"") and pose.contains("const val COMBO_CPU = \"cpu+cpu\"") and not pose.contains("\"gpu+gpu\""),
		"(b210) four placements, body+hands: gpu-lite+cpu first, gpu+cpu, cpu+gpu, cpu+cpu; never both on the GPU")
	check(pose.contains("delegate.replace(\"-lite\", \"\")"), "the proof line's delegate says the devices; model= says which body")
	check(pose.contains("setDelegate(if (bodyGpu) Delegate.GPU else Delegate.CPU)") and pose.contains("setDelegate(if (handGpu) Delegate.GPU else Delegate.CPU)"), "each graph takes its own delegate")
	check(pose.contains("const val KEY_CHOICE = \"choice_v4\""), "71f9eda's stored choice is not read again (choice_v4): the A22 reruns the trial")
	# (b210) 71f9eda's trial timed an empty room
	var res: String = pose.substr(pose.find("private fun onPoseResult("), 1600)
	check(res.contains("if (found && sent != null && trial.pose(now - sent)) trialStep(stage)") and res.find("val found = emitPose(result)") < res.find("trial.pose("),
		"(b210) the trial counts only frames a body was found in")
	check(res.contains("else if (now - trialStageStartMs > TRIAL_STAGE_MAX_MS) abandonTrial(stage)") and pose.contains("const val TRIAL_STAGE_MAX_MS = 20_000L"),
		"(b210) too few bodies in 20 s: the stage is abandoned")
	var ab_at: int = pose.find("private fun abandonTrial(")
	var ab: String = pose.substr(ab_at, pose.find("private fun maybeRetryTrial(") - ab_at)
	check(not ab.contains("KEY_CHOICE") and ab.contains("trialRetryAtMs = SystemClock.uptimeMillis() + TRIAL_RETRY_MS"), "(b210) an abandoned trial stores no choice and is retried later")
	check(pose.contains("maybeRetryTrial(SystemClock.uptimeMillis())"), "(b210) the retry runs from the frames, on the analysis thread")
	check(pose.contains("if (trialStage != 0) return true") and pose.contains("trialCost[i] = if (hand > TRIAL_HAND_MAX_MS) Double.MAX_VALUE / 2 else body")
		and pose.contains("const val TRIAL_HAND_MAX_MS = 1000.0"),
		"(b209) the body rate wins: a placement is judged by its body, its hands need only one look a second")
	# (b209) the A22's numbers through the same rule: gpu+cpu (body 96, hands 660) is kept
	var costs: Array = []
	for t: Array in [[96.0, 660.0], [134.0, 125.0], [125.0, 276.0], [140.0, 1200.0]]:
		costs.append(INF if float(t[1]) > 1000.0 else float(t[0]))
	check(costs.find(costs.min()) == 0, "the A22's trial keeps gpu+cpu by the body rate (%s)" % str(costs))
	check(pose.contains("if (now < handRestUntil) return false") and pose.contains("if (delegate.endsWith(DELEGATE_CPU)) handRestUntil = now + ((now - sent) * HAND_REST_SHARE).toLong()"),
		"(b209) CPU hands rest as long as they worked: at most half the CPU")
	var step: String = pose.substr(pose.find("private fun trialStep("), 600)
	var stop: String = pose.substr(pose.find("fun shutdown()"), 900)
	check(step.contains("trialEpoch != epoch") and stop.contains("trialEpoch++") and stop.contains("trialStage = 0"),
		"(b209) a lane switched off mid-trial drops the stage's queued verdict: no partial result is recorded")
	check(pose.contains("free(poseBusySince, now)") and pose.contains("free(handBusySince, now)") and pose.contains("BUSY_STALE_MS"), "one frame in each graph at a time: the latest frame, never a queue")
	check(body.contains("val faceDue = now - lastAnalyzeMs >= ANALYZE_EVERY_MS") and body.contains("if (faceDue && gen == generation) lm.detectAsync(image, ts)"), "the face keeps its 150 ms")
	check(body.contains("if (!faceDue && !poseDue) return") and body.contains("if (poseDue) p?.offer(image, ts, atNs)"), "the body takes every frame a graph is free for, and an unwanted frame is closed before any copy")
	check(body.contains("Size(640, 480)") and body.contains("setResolutionSelector"), "640x480 asked of the camera by name")
	check(body.contains("STRATEGY_KEEP_ONLY_LATEST"), "the camera keeps only the latest frame")
	check(pose.contains("KEY_CHOICE") and pose.contains("fun trialStep(") and pose.contains("TRIAL_FRAMES") and pose.contains("for (k in trialCost.indices) if (trialCost[k] < trialCost[best]) best = k"),
		"(b207) the faster path is timed once per phone (GPU/full against CPU/lite) and kept")
	check(pose.contains("if (gen == buildGen) onPoseResult(r)") and pose.contains("if (gen == buildGen) onHandResult(r)"), "a replaced graph's late results are dropped")
	check(pose.contains("handsWanted(now)") and pose.contains("const val HAND_EVERY_MS = 250L") and pose.contains("WRIST_SEEN") and pose.contains("image[i].y() <= hipY")
		and pose.contains("return now - wristSeenMs < WRIST_HOLD_MS && now - movedMs < MOVED_HOLD_MS") and pose.contains("const val MOVED_HOLD_MS = 500L"),
		"the hands run at most 4 a second, only with a wrist above the hips AND the arms moving in the last 0.5 s")
	check(pose.contains(".setNumHands(2)"), "(b210) both hands stay: two-hand shapes")
	# (b210) Teach after Live: the lane's graphs are kept a moment, not rebuilt
	var en: String = pose.substr(pose.find("fun enable(on: Boolean)"), 1400)
	check(en.contains("park()") and not en.contains("			shutdown()
			enabled = false"), "(b210) a lane switched off parks its graphs")
	check(en.contains("if (parked && pose != null && hands != null && storedChoice() in COMBOS)") and pose.contains("const val PARK_MS = 15_000L"),
		"(b210) back within 15 s on a stored placement: the parked graphs are reused (no rebuild, no GPU warm-up)")
	var pk: String = pose.substr(pose.find("private fun park()"), 1200)
	check(pk.contains("trialEpoch++") and pk.contains("trialStage = 0") and pk.contains("if (parkGen == g && parked && !enabled)"), "(b210) parking drops a trial and closes the graphs when not reused")
	var off: String = pose.substr(pose.find("fun offer("), 1400)
	check(off.find("p.detectAsync(image, ts)") >= 0 and off.find("p.detectAsync(image, ts)") < off.find("h.detectAsync(image, ts)"), "the body is sent before the hands")
	var gradle: String = FileAccess.get_file_as_string("res://android_plugin/ixbody/build.gradle.kts")
	var plug: String = FileAccess.get_file_as_string("res://tools/android/build_plugins.sh")
	check(gradle.contains("\"pose_landmarker_lite.task\" to") and plug.contains("pose_landmarker_lite.task"), "the lite model rides in the AAR (fetchModel and build_plugins)")


func _proof_line() -> void:
	var r: Dictionary = PoseSense.parse_rate("in=30 out=14 ms_infer=41 delegate=gpu model=full res=640x480 ms_hand=33 hands=9 junk")
	r["got"] = "14"
	var whole: String = "pose_rate in=30 out=14 ms_infer=41 delegate=gpu model=full res=640x480 ms_hand=33 hands=9 got=14"
	check(PoseSense.rate_line(r) == whole, "the reading parses and prints back whole")
	check(("hexy proof: " + whole).length() <= 120, "the line fits the proof line's 120 characters whole")
	var worst: Dictionary = PoseSense.parse_rate("in=30 out=30 ms_infer=999 delegate=gpu+cpu~ model=lite res=1280x960 ms_hand=1042 hands=10")
	worst["got"] = "30"
	check(("hexy proof: " + PoseSense.rate_line(worst)).length() <= 120, "even a trial's widest line fits whole (%d)" % ("hexy proof: " + PoseSense.rate_line(worst)).length())
	check(PoseSense.rate_line(PoseSense.parse_rate("")).begins_with("pose_rate in=- out=- ms_infer=- delegate=- model=- res=-"), "an empty reading says - for every key")
	var clock: Clock = Clock.fake(10_000)
	Clock.use(clock)
	# (b207) THE A22 REGRESSION: body_live.gd holds its PoseSense OUT of the tree, where _process
	# never runs. The line must come from the signals alone.
	var p: Node = PoseSense.new()
	var fake := FakeBody.new()
	fake.reading = "in=30 out=14 ms_infer=41 delegate=gpu model=full res=640x480 ms_hand=33 hands=9"
	p.set("_android", fake)
	check(not p.is_inside_tree(), "the sense under test is out of the tree, as body_live.gd holds it")
	p.offer_mock(PoseSense.mock_pose(0.0))
	check(ProofScriptTail.count() == 0, "off: a body says nothing")
	p.set_on(true)
	var n0: int = ProofScriptTail.count()
	for i in range(25):  # 2.5 s of bodies at 10 a second, delivered as the plugin's signal
		clock.advance_ms(100)
		p.call("_on_pose_seen", 0, PoseSense.mock_pose(float(i)), PackedFloat32Array())
	var said: int = ProofScriptTail.count() - n0
	check(said == 2, "out of the tree, the signals alone say the line about once a second (%d in 2.5 s)" % said)
	check(ProofScriptTail.last().begins_with("hexy proof: pose_rate in=30 out=14 ms_infer=41 delegate=gpu model=full res=640x480 ms_hand=33 hands=9 got=10"),
		"the plugin's reading and this seam's own got=10 (%s)" % ProofScriptTail.last())
	var asked: int = fake.asked
	clock.advance_ms(400)
	p.call("_on_hand_seen", "left", PoseSense.mock_hand(0.0))
	check(fake.asked == asked, "a hand inside the second says nothing more")
	clock.advance_ms(700)
	p.call("_on_hand_seen", "left", PoseSense.mock_hand(1.0))
	check(fake.asked == asked + 1, "a hand after the second says the line too (no body needed)")
	p.set_on(false)
	var n: int = ProofScriptTail.count()
	clock.advance_ms(5000)
	p.offer_mock(PoseSense.mock_pose(0.0))
	check(p.rate_proof() == "" and ProofScriptTail.count() == n, "off again: no line")
	p.free()
	fake.free()
	# a stand-in with no pose_rate (an older surface, test_body_pair.gd's): a line, no script error
	var o: Node = PoseSense.new()
	var old := OldBody.new()
	o.set("_android", old)
	o.set_on(true)
	o.rate_proof()
	clock.advance_ms(1000)
	var ol: String = o.rate_proof()
	check(ol.begins_with("hexy proof: pose_rate in=- out=- ms_infer=- delegate=- model=-"), "a plugin without pose_rate is not called; the line says - (%s)" % ol)
	o.free()
	old.free()
	# the mock: its own bodies a second
	var m: Node = PoseSense.new()
	m.set_on(true)
	m.rate_proof()
	for i in range(12):
		clock.advance_ms(80)
		m.offer_mock(PoseSense.mock_pose(float(i)))
	clock.advance_ms(40)
	var ms: String = m.rate_proof()
	check(ms.begins_with("hexy proof: pose_rate in=- out=12 ms_infer=- delegate=none model=mock res=0x0") and ms.ends_with("got=12"), "the mock says its own rate (%s)" % ms)
	m.free()
	Clock.use(null)


## The proof tail, read as a count and a last line.
class ProofScriptTail:
	const Proof := preload("res://scripts/logic/floor/proof.gd")
	static func count() -> int:
		var n: int = 0
		for l: String in Proof.tail:
			if l.begins_with("hexy proof: pose_rate"):
				n += 1
		return n
	static func last() -> String:
		for i in range(Proof.tail.size() - 1, -1, -1):
			if String(Proof.tail[i]).begins_with("hexy proof: pose_rate"):
				return Proof.tail[i]
		return ""
