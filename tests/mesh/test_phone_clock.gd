extends SceneTree
## (gd6, build 706) An act never waits for the room's clock: with the room's
## clock not ready, mesh.room_time() is the phone clock (the wall), ready, and
## its conversions invert. The room clock names why it has no epoch.
const MeshScript = preload("res://scripts/logic/mesh/mesh.gd")
const RoomClock = preload("res://scripts/logic/mesh/room_clock.gd")

var failures: int = 0
var checks: int = 0


func check(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		failures += 1
	print(("PASS: " if ok else "FAIL: ") + what)


func _initialize() -> void:
	var mesh = MeshScript.new()
	var st: Dictionary = mesh.room_time()
	check(bool(st.get("ready", false)), "an unstarted mesh still gives a ready time")
	check(String(st.get("clock", "")) == "phone", "that time is the phone clock")
	var wall: float = float(Clock.the().wall_ms())
	check(absf(float(st.instant_ms) - wall) < 50.0, "the phone clock's instant is the wall")
	var local: float = float(Clock.now_ms()) + 1500.0
	var room: Variant = mesh.local_to_room(local)
	check(room != null and absf(float(mesh.room_to_local(float(room))) - local) < 1.0,
		"phone-clock conversions invert")
	check(float(st.get("error_bound_ms", 9999.0)) <= 2500.0, "the phone clock passes the act's width gate")

	var c = RoomClock.new()
	c.reset("aaaa")
	c.discipline(["aaaa", "bbbb"], 1000)
	var s: Dictionary = c.status(1000)
	check(not bool(s.ready) and String(s.why) == "epoch", "no beacons: the room clock has no epoch")
	check(String(s.get("epoch_why", "")) == "bbbb:not_heard", "and it names the peer it never heard")
	c.discipline(["aaaa"], 1100)
	check(String(c.status(1100).get("epoch_why", "")) == "members", "alone: the reason is members")
	print("PASS %d/%d" % [checks - failures, checks] if failures == 0 else "FAIL %d/%d" % [checks - failures, checks])
	quit(1 if failures > 0 else 0)
