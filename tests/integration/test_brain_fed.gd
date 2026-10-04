extends SceneTree

## THE BRAIN IS STEPPED BY THE RUNNING APP. Boots hexy.tscn, advances ticker
## beats, and checks the one fly brain the store owns was stepped -- through
## the bus (app._on_tick -> Character.bus_tick -> fly_brain.bus_tick -> feed),
## not through a direct feed_senses call, which the gauge wall forbids.
## (port, s6 screen) The app is scripts/integration/hexy_view.gd: its beat is
## step() (ring.tick -> Brain.step -> Character.bus_tick), and the store is the
## one its ring built (app.ring.store), not a "Store" child node.

var passes := 0
var failures := 0


func check(ok: bool, msg: String) -> void:
	if ok:
		passes += 1
		print("PASS: %s" % msg)
	else:
		failures += 1
		print("FAIL: %s" % msg)


func _init() -> void:
	var iso: Script = load("res://tests/integration/support/isolate.gd")
	iso.call("pack_root", "bf")  # the app's first-launch pack copy: this test's folder
	var app: Node = (load("res://scenes/hexy.tscn") as PackedScene).instantiate()
	root.add_child(app)
	await process_frame
	await process_frame
	var store: Variant = app.ring.store if app.get("ring") != null else null
	var ch: Variant = store.get_character() if store != null else null
	check(ch != null and ch.has_method("brain_steps"), "the character exposes brain_steps")
	if ch == null:
		iso.call("clean_pack")
		quit(1)
		return
	var before: int = int(ch.brain_steps())
	var t0: Variant = ch.get_fly_state().get("heading_rad", 0.0)
	for i in 5:
		await process_frame
		app.step()
	var after: int = int(ch.brain_steps())
	check(after - before == 5, "five app beats step the brain five times (%d -> %d, tier=%s)" % [
		before, after, ch.ffbrain_tier()])
	check(ch.get_fly_state().has("heading_rad"), "and the stepped brain still reads out (heading %s)" % str(t0))
	print("Passed: %d, Failed: %d" % [passes, failures])
	app.queue_free()
	await process_frame
	iso.call("clean_pack")
	quit(0 if failures == 0 else 1)
