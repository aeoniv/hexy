extends RefCounted
## (lb1) 02 LIVE = BODY: THE FRONT CAMERA AS A SENSE, SWITCHED BY ONE HANDLE.
##
## Owner 2026-10-17: "Hexy watches your face/body pose through the front camera
## and reads your posture and mood as a sense", offline, shared with the near
## Hexy. This holds the switch and the reading; the words come from
## scripts/logic/senses/body_read.gd, the camera from the ixbody plugin through
## its one door (scripts/logic/senses/adapters/ixbody_adapter.gd).
##
##   switch   act body_sense: on arms the adapter (the front camera bound, the
##            face and pose graphs on), off disarms it. Nothing asks for the
##            camera here: a camera not granted is refused in plain words (the
##            one requester is Allow all on 01; a denial is the owner's answer).
##            Off screen (the app paused) the sense turns off, as it does when
##            the cube leaves Live (model/live.gd left): the camera is let go and
##            starts again only from the ring's tap.
##   reading  each poll: posture (head over shoulders, world pose) and mood (the
##            face's expression from the blendshapes), a confidence, the instant;
##            "unseen" for a part the camera did not see. The words go to the log
##            when they change: hexy proof: body_read posture=<w> mood=<w> conf=<f>
##   sense    telemetry() feeds the sixteen: pose_upright (SensePosture, human 7)
##            and face_on (SenseGaze, human 5), only while the sense is on.
##   share    the summary (two words, conf, at_ms; never an image or a point) to
##            every Hexy linked directly, over the signed linking path
##            (Mesh.send_wallet: the envelope is RSA-signed by the fabric), when
##            the words change and every RESEND_MS; heard ones are checked
##            (linked, mesh/clean.gd, body_read.summary_ok) and kept PEER_FRESH_MS.
##            hexy proof: body_sent <id8> / body_heard <id8> posture=<w> mood=<w>

const Spine = preload("res://scripts/logic/floor/spine.gd")
const BodyRead = preload("res://scripts/logic/senses/body_read.gd")
const IxBodyAdapterScript = preload("res://scripts/logic/senses/adapters/ixbody_adapter.gd")
const CleanScript = preload("res://scripts/logic/mesh/clean.gd")
const ProofScript = preload("res://scripts/logic/floor/proof.gd")
## (port batch 3) THE ORIGINAL SEAMS OWN THE CAMERA NOW. ix64-hexy's body_sense.gd (the face
## window, its hold and its picture gate) and pose_sense.gd (the body lane), copied verbatim to
## scripts/logic/body/; this file opens them in the original's own order (ix64-hexy main.gd
## _borrow_the_eye / _give_the_eye_back, copied below as _borrow / _give_back) and reads its
## words from them: posture from pose_sense.pose() (world), mood and its confidence from
## body_sense.expression() / confidence() (the original's expression_of, which body_read.mood
## copies). The port adapter stays the gate (why_unavailable) and the fault ear (listen()).
const BodySenseScript = preload("res://scripts/logic/body/body_sense.gd")
const PoseSenseScript = preload("res://scripts/logic/body/pose_sense.gd")
## The hold's name on the broker claim (ix64-hexy main.gd BODY_HOLD).
const HOLD: String = "body_deck"

## The reasons, in a person's words.
const NO_READER: String = "no front camera reader on this device"
const SWITCHED_OFF: String = "the camera sense is switched off in 08"
const BUSY: String = "the front camera is busy"
const NOT_OPENED: String = "the front camera did not open"
## A summary is sent again after this long with the same words (a keepalive the
## near Hexy's PEER_FRESH_MS outlasts), and never more often than MIN_SEND_MS.
const RESEND_MS: int = 10000
const MIN_SEND_MS: int = 1000
## A heard summary is drawn this long after it arrived.
const PEER_FRESH_MS: int = 30000

var adapter: Object = null
var mesh: Object = null
## The person's switch.
var on: bool = false
## Why the sense reads nothing ("" while it reads or while it is off).
var why: String = ""
## The last reading: {posture, mood, conf, upright, face, at_ms, figure}; {} none.
var _reading: Dictionary = {}
var _said: String = ""
## peer -> {key, ms} of the last summary sent.
var _sent: Dictionary = {}
## peer -> {posture, mood, conf, at_ms, heard_ms}.
var _heard: Dictionary = {}
var _now_ms: int = 0
## (port batch 3) The original seams (see the preloads), and the stand-in plugin a test hands in.
var body_sense: Node = BodySenseScript.new()
var pose_sense: Node = PoseSenseScript.new()
var _plugin: Object = null
## ix64-hexy main.gd _lit_pose: the pose lane was switched on by this screen.
var _lit_pose: bool = false


func _init(p_mesh: Object, plugin: Object = null) -> void:
	mesh = p_mesh
	_plugin = plugin
	adapter = IxBodyAdapterScript.new(plugin)
	adapter.bind_deps(null, func(_k: String) -> bool: return Consents.resolve(Consents.VISION, true))
	if mesh != null and mesh.has_signal("wallet_heard") and mesh.has_signal("linked"):
		mesh.wallet_heard.connect(hear)
		mesh.linked.connect(_linked)
	else:
		mesh = null  # a stand-in with no mesh signals: nothing shared, nothing heard


## Let go of the camera and the mesh. Idempotent.
func close() -> void:
	if on:
		_give_back()
	if adapter != null and bool(adapter.is_armed()):
		adapter.disarm()
	on = false
	for n: Node in [body_sense, pose_sense]:
		if is_instance_valid(n) and not n.is_inside_tree():
			n.free()
	if mesh != null:
		if mesh.wallet_heard.is_connected(hear):
			mesh.wallet_heard.disconnect(hear)
		if mesh.linked.is_connected(_linked):
			mesh.linked.disconnect(_linked)


## act body_sense: the switch turned. `camera_why` is the shell's word for a
## camera not granted ("denied: open Settings", "unknown: ..."). {ok, reason, on}.
func switch(want: bool, now_ms: int, camera_why: String) -> Dictionary:
	_now_ms = now_ms
	if not want:
		if on:
			_give_back()
		on = false
		why = ""
		_reading = {}
		_said = ""
		ProofScript.raw("body_off by=%s" % ",".join(get_stack().slice(1, 9).map(func(f): return "%s:%d" % [String(f.source).get_file(), int(f.line)])))
		return {"ok": true, "reason": "", "on": false}
	var shut: String = _refusal(camera_why)
	if shut != "":
		ProofScript.raw("body_refused why=%s" % shut)
		return {"ok": false, "reason": shut, "on": false}
	adapter.last_fault = ""  # a fault of an earlier switch is not this one's
	var refused: String = _borrow()
	if refused != "":
		var fault: String = String(adapter.last_fault)
		var said: String = fault if fault != "" else refused
		ProofScript.raw("body_refused why=%s" % said)
		return {"ok": false, "reason": said, "on": false}
	on = true
	why = ""
	ProofScript.raw("body_on src=front")
	return {"ok": true, "reason": "", "on": true}


## (port batch 3) THE ORIGINAL SEAMS FIND THE PLUGIN: the port's singleton
## (IxBodyAdapter.native, through their BodyAdapter door), or the stand-in a test handed in.
func _attach() -> void:
	var keep: Object = IxBodyAdapterScript.native
	if _plugin != null:
		IxBodyAdapterScript.native = _plugin
	body_sense.attach()
	pose_sense.attach()
	IxBodyAdapterScript.native = keep


## ix64-hexy main.gd _borrow_the_eye, the body screen's half: consent, then the camera
## window held open, then the picture gate, then the pose lane. "" when the eye is borrowed,
## else why not (the original's refusal words).
func _borrow() -> String:
	_attach()
	if not body_sense.consented():
		return "the camera is off - turn it on and I will show the body"
	if not body_sense.hold_open(HOLD):
		var w: String = String(body_sense.why_not_open())
		return "%s - %s" % [w if w != "" else "the front camera is not mine to hold", "I cannot show the body"]
	body_sense.set_face_preview(true)
	_lit_pose = not pose_sense.on()
	if _lit_pose and not pose_sense.set_on(true):
		_lit_pose = false
		_give_back()
		return "the pose models would not load - there will be no skeleton"
	adapter.listen()
	return ""


## ix64-hexy main.gd _give_the_eye_back: put back, not turned off.
func _give_back() -> void:
	if _lit_pose:
		pose_sense.set_on(false)
	_lit_pose = false
	body_sense.set_face_preview(false)
	body_sense.release_open(HOLD)
	adapter.unlisten()


## (build 754) A plugin fault in a person's words.
static func plain_fault(fault: String) -> String:
	if fault.contains("model missing or unloadable"):
		return "the body model could not load (is the phone's storage full?)"
	if fault.contains("camera unavailable"):
		return "the camera is busy or unavailable"
	return fault.left(80)


## The first shut gate in a person's words, "" when the camera can open now.
func _refusal(camera_why: String) -> String:
	match String(adapter.why_unavailable()):
		"":
			return ""
		IxBodyAdapterScript.REASON_PLUGIN:
			return NO_READER
		IxBodyAdapterScript.REASON_CONSENT:
			return SWITCHED_OFF
		IxBodyAdapterScript.REASON_PERMISSION:
			return camera_why if camera_why != "" else "the camera is not allowed"
		IxBodyAdapterScript.REASON_BUSY:
			return BUSY
	return NOT_OPENED


## Once a tick: follow the screen, read the camera, say and share what changed.
## Off screen the sense turns off (no auto-restart: the ring's tap starts it).
func poll(now_ms: int, off_screen: bool) -> void:
	_now_ms = now_ms
	if not on:
		return
	if off_screen:
		switch(false, now_ms, "")
		return
	var fault: String = String(adapter.last_fault)
	if fault.contains("denied"):
		# The person answered Android's dialog no: a state, said once, never retried.
		_give_back()
		on = false
		why = "the camera is denied: open Settings"
		ProofScript.raw("body_refused why=%s" % why)
		return
	if fault != "":
		# (gd6, build 754: the Fold's pose model failed to build, body went off without a word)
		# the plugin's own why, in one line, and the body handle starts it again
		_give_back()
		on = false
		why = "body is off: %s · tap body to try again" % plain_fault(fault)
		ProofScript.raw("body_fault why=%s" % fault)
		return
	# (port batch 3) the readings from the original seams: the held body (world) and the
	# face's state and expression word.
	var world: PackedFloat32Array = pose_sense.pose()
	var pose: Dictionary = BodyRead.posture(world)
	var face: bool = String(body_sense.state()) == BodySenseScript.STATE_WATCHING
	if pose.is_empty() and not face:
		_reading = {}
		why = "no face in view"
		return
	why = ""
	var mood: String = String(body_sense.expression()) if face else BodyRead.UNSEEN
	var confs: Array[float] = []
	if not pose.is_empty():
		confs.append(float(pose.conf))
	if face:
		confs.append(float(body_sense.confidence()))
	var conf: float = confs.min()
	_reading = {"posture": String(pose.word) if not pose.is_empty() else BodyRead.UNSEEN, "mood": mood,
		"conf": conf, "upright": float(pose.upright) if not pose.is_empty() else null, "face": face,
		"at_ms": Clock.wall_now_ms(), "figure": BodyRead.figure(world)}
	var key: String = "posture=%s mood=%s" % [_reading.posture, _reading.mood]
	if key != _said:
		_said = key
		ProofScript.raw("body_read %s conf=%.2f" % [key, conf])
	_share(now_ms, key)


## The summary to every Hexy linked directly: when the words changed for that
## Hexy, or RESEND_MS after the last send; never twice within MIN_SEND_MS.
func _share(now_ms: int, key: String) -> void:
	if mesh == null or _reading.is_empty():
		return
	var peers: Variant = mesh.peers()
	if not (peers is Array):
		return
	for peer: Dictionary in peers:
		if not (bool(peer.get("linked", false)) and bool(peer.get("direct", false))):
			continue
		var id: String = String(peer.get("id", ""))
		var last: Dictionary = _sent.get(id, {})
		var since: int = now_ms - int(last.get("ms", -RESEND_MS))
		if since < MIN_SEND_MS or (String(last.get("key", "")) == key and since < RESEND_MS):
			continue
		_send(id, key, now_ms)


func _send(id: String, key: String, now_ms: int) -> void:
	var msg: Dictionary = BodyRead.summary(String(_reading.posture), String(_reading.mood), float(_reading.conf), int(_reading.at_ms))
	msg["m"] = Spine.RADIO.body_read
	if CleanScript.refusal(msg) != "":
		return
	if bool(mesh.send_wallet(id, msg)):
		_sent[id] = {"key": key, "ms": now_ms}
		ProofScript.raw("body_sent %s" % ProofScript.peer8(id))


## A Hexy linked anew hears this phone's reading at once.
func _linked(peer: String) -> void:
	if on and not _reading.is_empty():
		_sent.erase(peer)
		_send(peer, _said, _now_ms)


## A summary from a Hexy linked directly: checked, kept, said.
func hear(peer: String, msg: Dictionary) -> void:
	if String(msg.get("m", "")) != Spine.RADIO.body_read or mesh == null or not bool(mesh.is_linked(peer)):
		return
	if CleanScript.refusal(msg) != "" or not BodyRead.summary_ok(msg):
		return
	_heard[peer] = {"posture": String(msg.posture), "mood": String(msg.mood), "conf": float(msg.conf),
		"at_ms": int(msg.at_ms), "heard_ms": Clock.the().ticks_ms()}
	ProofScript.raw("body_heard %s posture=%s mood=%s" % [ProofScript.peer8(peer), String(msg.posture), String(msg.mood)])


## (gd4) The last reading while the sense is on ({} off or with nothing seen): the
## pose reader's source (readers.gd: upright, face, posture).
func reading() -> Dictionary:
	if not on or _reading.is_empty():
		return {}
	return {"upright": _reading.get("upright"), "face": bool(_reading.get("face", false)), "posture": String(_reading.get("posture", ""))}


## The sense's telemetry for the sixteen: {} while off or with nothing read.
func telemetry() -> Dictionary:
	if not on:
		return {}
	var out: Dictionary = {"face_on": bool(_reading.get("face", false))}
	if _reading.get("upright") != null:
		out["pose_upright"] = float(_reading.upright)
	return out


## What Live draws: the switch, the reading (or why none), and the newest
## fresh reading heard from a Hexy linked directly.
func view(now_ms: int) -> Dictionary:
	var peer: Dictionary = {}
	var newest: int = -1
	for id: String in _heard:
		var h: Dictionary = _heard[id]
		var age: int = now_ms - int(h.heard_ms)
		if age < 0 or age > PEER_FRESH_MS or (mesh != null and not bool(mesh.is_linked(id))):
			continue
		if int(h.heard_ms) > newest:
			newest = int(h.heard_ms)
			peer = {"id8": ProofScript.peer8(id), "posture": String(h.posture), "mood": String(h.mood),
				"conf": float(h.conf), "lines": BodyRead.lines(BodyRead.figure_of_word(String(h.posture)))}
	var out: Dictionary = {"on": on, "why": why, "peer": peer}
	if on and not _reading.is_empty():
		out.merge({"posture": String(_reading.posture), "mood": String(_reading.mood),
			"conf": snappedf(float(_reading.conf), 0.01), "lines": BodyRead.lines(_reading.figure as Dictionary)})
	return out
