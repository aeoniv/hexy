extends SceneTree
## OWN TEST (gd6, build 782: the A22 counted down alone and said "song · not played"; the Fold
## logged nothing; "no visual feedback of what is going on"). TWO RINGS:
##   dropped   the first offer is lost: the starter's card says "asking hexy-xxxx...", nothing
##             counts down alone, and at the start it says "hexy-xxxx did not answer, tap to
##             retry" (a retry handle); the tap offers the same song again
##   direct    the other phone takes the offer from a Hexy it hears directly though its own
##             link still waits (the Fold dropped the A22's offer that way)
##   steps     the card says each step in plain words on both phones: "hexy-xxxx offers a
##             song", "sending song N%" / "getting song N%", then "playing"

const Together = preload("res://scripts/integration/together.gd")
const ScreenModel = preload("res://scripts/integration/screen_model.gd")
const Fakes = preload("res://tests/integration/support/screen_fakes.gd")
const Pair = preload("res://tests/integration/test_song_pair.gd")
const Keys = preload("res://tests/mesh/support/keys.gd")


## The air that loses the first act_start.
class LossyAir:
	extends "res://tests/integration/test_song_pair.gd".Air
	var lost: int = 0

	func flush(limit: int = 8) -> void:
		var keep: Array = []
		for row: Dictionary in queue:
			if lost == 0 and String(row.msg.get("m", "")) == "act_start":
				lost += 1
				continue
			keep.append(row)
		queue = keep
		super.flush(limit)


## A phone whose own link to the starter still waits (not linked), heard directly.
class WaitingWire:
	extends "res://tests/integration/test_song_pair.gd".Wire
	var waiting: bool = true

	func is_linked(peer: String) -> bool:
		return not waiting and peers.has(peer)

	func send_wallet(to: String, msg: Dictionary) -> bool:
		var was: bool = waiting
		waiting = false
		var ok: bool = super.send_wallet(to, msg)
		waiting = was
		return ok

	func is_direct(peer: String) -> bool:
		return peers.has(peer)


class Ring:
	extends RefCounted
	var together = null

	func act(id: String, args: Dictionary) -> Dictionary:
		match id:
			"act_start":
				var act_args: Dictionary = args.get("args", {})
				if bool(act_args.get("retry", false)):
					return together.retry_song()
				return together.start("song", act_args)
			"act_join": return together.join(String(args.get("by", "")))
		return {"ok": false, "reason": "unknown act"}


var failed: bool = false


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true


func _initialize() -> void:
	var air := LossyAir.new()
	var dir: String = Keys.isolate("song_step")
	var phones: Array = []
	for i in range(2):
		var mesh = Pair.Wire.new() if i == 0 else WaitingWire.new()
		mesh.key = Keys.key(i + 4)
		mesh.air = air
		mesh.now = 100000
		var host = Pair.Host.new()
		host.dir = dir.path_join("songs_%d" % i)
		DirAccess.make_dir_recursive_absolute(host.dir)
		var hold = Together.new(mesh, dir.path_join("p%d.allies.json" % i), host)
		hold.player = Pair.Player.new()
		hold.fallback_ms = 6000000
		hold.cue_wait_ms = 6000000
		hold.song_lead_ms = 1000
		hold.lag_ns = func() -> Variant: return null
		var voiced: Array = []
		hold.voice = func(line: String) -> bool:
			voiced.append(line)
			return true
		var ring := Ring.new()
		ring.together = hold
		var model = ScreenModel.new()
		model.ring = ring
		model.state = 6
		hold.tick(mesh.now)
		mesh.id = hold.session.my_id()
		air.by_id[mesh.id] = mesh
		phones.append({"mesh": mesh, "host": host, "hold": hold, "model": model, "voiced": voiced})
	var a: Dictionary = phones[0]
	var b: Dictionary = phones[1]
	for phone: Dictionary in phones:
		var other: Dictionary = b if phone == a else a
		phone.mesh.who = [a.mesh.id, b.mesh.id]
		phone.mesh.peers[other.mesh.id] = true
	var f := FileAccess.open(String(a.host.dir).path_join("song.wav"), FileAccess.WRITE)
	f.store_buffer(_wav())
	f.close()
	a.hold._picked_name = "song.wav"
	var b_name: String = Together.hexy_name(b.mesh.id)
	var a_name: String = Together.hexy_name(a.mesh.id)
	check(bool(a.hold.start("song", {"peer": b.mesh.id}).ok), "the starter offers the song")
	_step(phones, air, 100000)
	check(a.hold.song_step() == "asking %s..." % b_name, "the starter's card: '%s'" % a.hold.song_step())
	var t: int = 100100
	while not a.hold.song_step().ends_with("tap to retry") and t < 140000:
		_step(phones, air, t)
		t += 100
	check(a.hold.song_step() == "%s did not answer, tap to retry" % b_name, "the lost offer: '%s'" % a.hold.song_step())
	check(a.voiced.is_empty(), "nothing counted down alone (%s)" % str(a.voiced))
	check(b.hold.session.current(t).is_empty(), "the other phone never heard the lost offer")
	_update(a, b, t)
	check(bool(a.model.face_view(6).get("song_retry", false)) and String(a.model.face_view(6).get("song_step", "")).ends_with("tap to retry"),
		"Share shows the failure as a retry handle")
	a.model.face_tap({"do": "song_retry"}, t)
	# the stale act's stop names an instant a little out: the retry starts on the first tick past it
	var retry_end: int = t + 5000
	while String(b.hold.session.current(t).get("state", "")) != "offered" and t < retry_end:
		_step(phones, air, t)
		t += 100
	check(String(b.hold.session.current(t).get("state", "")) == "offered", "the retry reaches the other phone, heard directly while its own link still waits")
	check(b.hold.song_step() == "%s offers a song" % a_name, "the other phone's card: '%s'" % b.hold.song_step())
	check(bool(b.hold.join(a.mesh.id).ok), "it joins")
	var steps_a: Dictionary = {}
	var steps_b: Dictionary = {}
	var end_t: int = t + 60000
	while not (a.hold.song_step() == "playing" and b.hold.song_step() == "playing") and t < end_t:
		_step(phones, air, t)
		steps_a[a.hold.song_step().split(" ")[0]] = a.hold.song_step()
		steps_b[b.hold.song_step().split(" ")[0]] = b.hold.song_step()
		t += 100
	check(a.hold.song_step() == "playing" and b.hold.song_step() == "playing", "then both cards say playing")
	check(steps_a.has("sending") or steps_a.has(b_name), "the starter's card said the steps between %s" % str(steps_a.values()))
	check(steps_b.has("getting") or steps_b.has("joined"), "the joiner's card said the steps between %s" % str(steps_b.values()))
	for phone: Dictionary in phones:
		phone.hold.close()
	quit(1 if failed else 0)


func _step(phones: Array, air, t: int) -> void:
	for phone: Dictionary in phones:
		phone.mesh.now = t
		phone.hold.tick(t)
	air.flush(64)


func _update(phone: Dictionary, other: Dictionary, t: int) -> void:
	var tk: Dictionary = Fakes.nothing()
	tk.merge({"mesh": {"state": "on", "why": null, "allow": false},
		"peers": [{"id": other.mesh.id, "name": "Fold", "band": "here", "wedge": null, "hops": 1,
			"direct": true, "linked": true, "via": "", "skills": []}],
		"room_time": phone.mesh.room_time(), "together": phone.hold.tick(t),
		"together_seams": phone.hold.seams()}, true)
	phone.model.update(tk, t)


func _wav() -> PackedByteArray:
	var data := PackedByteArray()
	data.resize(44 + 8000 * 8)
	for row: Dictionary in [{"at": 0, "text": "RIFF"}, {"at": 8, "text": "WAVE"},
		{"at": 12, "text": "fmt "}, {"at": 36, "text": "data"}]:
		var mark: PackedByteArray = String(row.text).to_ascii_buffer()
		for i in range(mark.size()):
			data[int(row.at) + i] = mark[i]
	data.encode_u32(4, data.size() - 8)
	data.encode_u32(16, 16)
	data.encode_u16(20, 1)
	data.encode_u16(22, 1)
	data.encode_u32(24, 8000)
	data.encode_u32(28, 8000)
	data.encode_u16(32, 1)
	data.encode_u16(34, 8)
	data.encode_u32(40, 8000 * 8)
	for i in range(44, data.size()):
		data[i] = 128
	return data
