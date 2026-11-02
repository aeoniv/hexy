extends SceneTree
## OWN TEST (build-order step B3; AC-P1a, AC-P1b, AC-P1c, AC-P1e, AC-I17,
## AC-P4d, AC-P4l): ALLOW ALL, the one card and the one request.
##   - the card: the first and only card on 01 while a permission is not
##     granted and no Allow all tap is on record for it (its state "unknown",
##     never "never asked": what Android did before is not knowable here); its
##     words name exactly the senses whose readers ship in this build
##     (intent.md section 6); one button, Allow all, no Not now; a swipe of
##     40 px folds it for this launch, and the next launch (a new screen
##     model) shows it again while that holds;
##   - one tap, ONE OS request, and the declared permissions are exactly the
##     merged manifest's dialog permissions for the plugins turned on
##     (tests/android/test_android_manifest.gd's readers): the camera is among
##     them exactly when ixbody is on, one row (sense sight), one word on the
##     card, one tile (a refused camera reads denied: open Settings);
##   - the tap saves every consent on and records what it asked; the card does
##     not return for those permissions;
##   - grant: the senses resume (coarse place armed, its fix read as a place
##     never visited); the microphone stays CLOSED outside a sound skill or a
##     shared act (D34) and opens only while one holds it;
##   - deny: the tile on 02 and the row on 08 read "denied: open Settings" and
##     a tap opens Android's page; no card is pinned on 01; Hexy stays alive;
##   - resume: a permission answered while the app was paused reads granted
##     once focus is back; the dialogs are a blink: focus-out during the round
##     is not screen off and no hold breaks, however long the dialog is up
##     (outside the round it is, and does); the round ends at its real end
##     (every answer in); a real screen-off during the round (the engine's
##     frames stop) is screen off, in the telemetry too, and the hold breaks;
##   - relaunch: a new ring on the same files resumes the senses with no tap
##     and no card; a permission a later step adds (not in the asked record)
##     brings the card back once;
##   - a desktop has no permission system: the tap is the yes;
##   - (b6w) THE MESH'S GROUP, asked only where Nearby needs it on this phone
##     (the plugin's needs(), here the stand-in's): Android 13, the Nearby
##     devices group; Android 12, the trio (NEARBY_WIFI_DEVICES is no runtime
##     permission there: its tile never reads denied); Android 10 and 11,
##     precise location. A phone that tapped Allow all before the mesh shipped
##     sees the card once more, for that group only, and the tap asks only it.
## Every file the rings write is in this test's own scratch folder.

const Ring = preload("res://scripts/integration/ring.gd")
const ActionsScript = preload("res://scripts/integration/actions.gd")
const ScreenModel = preload("res://scripts/integration/screen_model.gd")
const ConfigScript = preload("res://scripts/integration/config.gd")
const IdentityScript = preload("res://scripts/logic/mesh/identity.gd")
const Manifest = preload("res://tests/android/test_android_manifest.gd")
const Plugins = preload("res://tests/android/support/plugin_sources.gd")
const Scratch = preload("res://tests/support/scratch.gd")
const Isolate = preload("res://tests/integration/support/isolate.gd")
const Air = preload("res://tests/mesh/support/air.gd")
const Keys = preload("res://tests/mesh/support/keys.gd")

const MIC: String = "android.permission.RECORD_AUDIO"
const PLACE: String = "android.permission.ACCESS_COARSE_LOCATION"
const FINE: String = "android.permission.ACCESS_FINE_LOCATION"
const CAMERA: String = "android.permission.CAMERA"
const NOTIFICATIONS: String = "android.permission.POST_NOTIFICATIONS"
## (sf5) the phone's own step detector (ixmnn step_events)
const STEPS: String = "android.permission.ACTIVITY_RECOGNITION"
## What IxMesh.kt requiredPermissions answers on each Android version.
const NEEDS_13: PackedStringArray = ["android.permission.BLUETOOTH_ADVERTISE", "android.permission.BLUETOOTH_CONNECT",
	"android.permission.BLUETOOTH_SCAN", "android.permission.NEARBY_WIFI_DEVICES"]
const NEEDS_12: PackedStringArray = ["android.permission.BLUETOOTH_ADVERTISE", "android.permission.BLUETOOTH_CONNECT",
	"android.permission.BLUETOOTH_SCAN"]
const NEEDS_11: PackedStringArray = ["android.permission.ACCESS_FINE_LOCATION"]


## A stand-in for the IxLoc singleton (ixloc/4): has_permission reads the OS
## list the test holds; open_settings is counted.
class FakeLoc extends RefCounted:
	signal location_changed(lat: float, lon: float, acc: float)
	signal heading_changed(deg: float)
	signal declination_changed(deg: float)
	signal heading_accuracy_changed(level: int)
	signal pose_changed(pose: String, tilt_deg: float)
	var granted: Array = []
	var started: int = 0
	var settings_opened: int = 0
	func plugin_version() -> String:
		return "ixloc/4"
	func available() -> bool:
		return true
	func has_permission() -> bool:
		return granted.has("android.permission.ACCESS_COARSE_LOCATION")
	func open_settings() -> bool:
		settings_opened += 1
		return true
	func start() -> void:
		started += 1
	func set_mode(_h: bool) -> void:
		pass
	func high_accuracy() -> bool:
		return false
	func stop() -> void:
		pass


var failed: bool = false
var _dir: String = ""


func _initialize() -> void:
	preload("res://scripts/logic/brain/fly_connectome.gd").override_pack_dir = "res://packs/ffbrain-flywire-v2"
	_dir = Scratch.make("allow_all")
	check(_dir != "" and Scratch.outside_user_folder(_dir), "the test's own scratch folder (%s)" % _dir)
	_paths()
	_declared_is_the_manifest()
	_android_round()
	_focus_rule()
	_relaunch()
	_mesh_group()
	_desktop()
	_reset_paths()
	check(Scratch.remove(_dir), "the scratch folder is removed again")
	quit(1 if failed else 0)


func _paths() -> void:
	ActionsScript.skills_path = _dir.path_join("skills.json")
	ActionsScript.practice_path = _dir.path_join("practice.json")
	ActionsScript.leave_path = _dir.path_join("leave.json")
	ActionsScript.needs_path = _dir.path_join("needs.json")
	ActionsScript.places_path = _dir.path_join("places.json")
	ConfigScript.save_path = _dir.path_join("hexy.cfg")
	IdentityScript.config_path = _dir.path_join("identity.cfg")
	Consents.use_path(_dir.path_join("consents.json"))


## The defaults come back through isolate.gd, the one place that names them.
func _reset_paths() -> void:
	ActionsScript.place_override = null
	Isolate.clean([])


## An Android ring whose OS grants what `granted` holds, counting requests.
func _android_ring(granted: Array, requests: Array, loc: FakeLoc, clock: Clock) -> Object:
	ActionsScript.place_override = loc
	var ring = Ring.new(_dir.path_join("receipts.json"), clock)
	ActionsScript.place_override = null
	var a = ring.actions
	a.is_android = true
	a.os_granted = func() -> PackedStringArray: return PackedStringArray(granted)
	a.os_request = func() -> bool:
		requests.append(1)
		return false
	a.live.sound_provider = func() -> Variant: return 0.9
	return ring


func _declared_is_the_manifest() -> void:
	var on: PackedStringArray = Plugins.enabled()
	var dialog: PackedStringArray = PackedStringArray()
	for p in Manifest.expected(on):
		if bool((Manifest.READERS[p] as Dictionary)["dialog"]):
			dialog.append(p)
	var declared: Array = ActionsScript.DECLARED.values()
	declared.sort()
	check(on.has("ixloc") and Array(dialog) == declared,
		"the one request covers exactly the manifest's dialog permissions for %s: %s" % [str(on), str(declared)])
	check(ActionsScript.DECLARED.get("mesh_fine") == FINE and (Manifest.READERS[FINE] as Dictionary).get("max_sdk", "") == "",
		"(build 750) FINE location declared once, uncapped (the loc card's precise place; the mesh on Android 10 and 11)")
	# The camera is asked exactly when an enabled plugin declares it (ixbody),
	# by the rule test_android_manifest.gd reads the manifest with: one row in
	# DECLARED (the sense is sight), its word on the card.
	var camera_shipped: bool = Manifest.spec_ships(String((Manifest.READERS[CAMERA] as Dictionary)["plugin"]), on)
	check(declared.has(CAMERA) == camera_shipped and (ActionsScript.DECLARED.get("sight") == CAMERA) == camera_shipped
		and ActionsScript.CARD_SENSES.has("camera") == camera_shipped and on.has("ixbody") == camera_shipped,
		"the camera is asked exactly when an enabled plugin declares it (ixbody on: %s; asked: %s; on the card: %s)"
		% [str(on.has("ixbody")), str(declared.has(CAMERA)), str(ActionsScript.CARD_SENSES.has("camera"))])
	for p in Manifest.NEARBY_DEVICES:
		check(declared.has(p), "the Nearby devices group is in the one request: %s" % p)
	check(declared.has(NOTIFICATIONS) and ActionsScript.DECLARED.get("notifications") == NOTIFICATIONS,
		"the notification grant is in Allow all's one request")


func _android_round() -> void:
	print("--- Android: the card, one request, deny, grant ---")
	Consents.clear()
	var granted: Array = []
	var requests: Array = []
	var loc := FakeLoc.new()
	loc.granted = granted
	var clock: Clock = Clock.fake(5_000_000)
	var ring = _android_ring(granted, requests, loc, clock)
	var t: int = 5_000_000
	var out: Dictionary = ring.tick(t)
	var m = ScreenModel.new()
	m.ring = ring
	m.update(out, t)
	m.go(1, t)
	# AC-P1a: the only card on 01, its words, one button.
	var card: Dictionary = m.card_view()
	check(out.allow_all.due == true and card.visible == true and card.kind == "permission",
		"a fresh install: the only card on 01 is Allow all")
	check(card.text == "Let Hexy sense: camera, motion, compass, coarse place, Hexys near"
		and card.sub == "the microphone is used only during a sound skill or a shared act",
		"its words name exactly the senses that ship: '%s' / '%s'" % [card.text, card.sub])
	check(card.accept == "Allow all" and card.dismiss == "" and not str(card).contains("Not now"),
		"one button, Allow all; no Not now")
	# No local record: GDScript cannot know whether Android asked before (another
	# build, adb, Settings), so the state is unknown; the record only says this
	# app's Allow all tap is not known yet.
	var actions_script: Script = ActionsScript
	var unknown_why: String = String(actions_script.get_script_constant_map().get("UNKNOWN", ""))
	check(out.permissions.sound == "unknown" and out.permissions.place == "unknown" and out.permissions.sight == "unknown"
		and unknown_why != "" and String(out.human_why[1]) == unknown_why and String(out.human_why[3]) == unknown_why
		and out.grants.sight == false,
		"before the tap, with no record: the microphone, coarse place and the camera read unknown (%s / %s / %s)" % [out.permissions.sound, out.permissions.place, out.permissions.sight])
	var tiles0: Array = m.face_view(2).tiles
	check(tiles0[0].foot == "unknown" and tiles0[1].foot == "unknown" and tiles0[1].status == "unknown" and tiles0[3].foot == "unknown",
		"02's tiles keep their look, only the value is honest: 'unknown' (%s / %s)" % [tiles0[1].foot, tiles0[1].status])
	m.out_open = "Add-ons"
	var said: String = str(out) + str(m.face_view(2)) + str(m.face_view(8)) + m.tile_line(1)
	m.out_open = ""
	check(not said.contains("never asked") and not said.contains("never_asked"),
		"nothing on the tick or the screen claims 'never asked'")
	check(ring.senses.screen_on() and out.X != null, "Hexy is alive under the card (a tick, a figure)")
	check(m.go(2, t + 1) and m.state == 2, "turned to 02")
	check(not m.card_view().visible or m.card_view().kind != "permission", "02 carries no Allow all card")
	var hv: Dictionary = m.face_view(2)
	check(String(hv.button) != "Allow all" and hv.tiles.size() == 6 and hv.tiles[1].status == "unknown",
		"02: no Allow all button; six source cells retain unknown permissions (%s / %s)" % [hv.line, hv.button])
	# AC-I17: a swipe folds it for this launch.
	check(m.go(1, t + 900) and m.state == 1, "back on 01")
	check(not m.card_swipe(30.0, t) and m.card_view().visible, "a 30 px swipe does not fold it")
	check(m.card_swipe(-45.0, t) and not m.card_view().visible, "a 45 px swipe folds it")
	check(String(m.chat_line(t).text).contains("folded for this launch"), "and the chat says it is back at the next launch")
	var next_launch = ScreenModel.new()
	next_launch.ring = ring
	next_launch.update(ring.tick(t + 500), t + 500)
	next_launch.go(1, t + 500)
	check(next_launch.card_view().visible and next_launch.card_view().kind == "permission",
		"the next launch: the card is back while a permission has no Allow all tap on record")
	check(requests.is_empty(), "nothing was asked before the tap")

	# AC-P1b: one tap, one OS request; consents saved; the round opens.
	t += 1000
	ring.tick(t)
	var r: Dictionary = next_launch.card_accept(t)
	check(requests.size() == 1, "one tap, ONE OS request (%d)" % requests.size())
	check(ring.senses.dialog_round_open(), "the tap opened the dialogs' round (a blink, not leaving)")
	var all_on: bool = true
	for k in Consents.KEYS:
		all_on = all_on and Consents.saved(String(k)) == true
	check(all_on, "every consent is saved on %s" % str(Consents.load_all()))
	check(Consents.asked().has(MIC) and Consents.asked().has(PLACE) and Consents.asked().has(CAMERA)
		and Consents.asked().has(NOTIFICATIONS),
		"the asked record holds microphone, place, camera and notifications (one request, one card)")
	check(not next_launch.card_view().visible, "the card goes at the tap")
	check(String(next_launch.chat_line(t).text).contains("asked the OS for the microphone and coarse place and the camera"),
		"the chat says what was asked, the camera with the rest (%s)" % next_launch.chat_line(t).text)

	# Android's dialogs take the focus; deny coarse place, grant the microphone.
	ring.senses.notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	granted.append(MIC)
	ring.senses.notification(Node.NOTIFICATION_APPLICATION_FOCUS_IN)
	t += 1000
	clock.advance_ms(1000)
	out = ring.tick(t)
	next_launch.update(out, t)
	check(not ring.senses.dialog_round_open(), "focus back after the dialogs: the round is closed")
	check(out.permissions.place == "denied" and out.permissions.sound == "granted",
		"place denied, the microphone granted: %s" % str(out.permissions))
	check(out.permissions.sight == "denied" and out.grants.sight == false and String(out.human_why[0]) == ActionsScript.SIGHT_ABSENT,
		"the camera refused: its state reads denied, as the place's does (its line still has no reader: %s)" % str(out.human_why[0]))
	check(out.allow_all.due == false and not next_launch.card_view().visible, "AC-P1c: no card is pinned on 01 after a denial")
	check(out.X != null and out.human_why[2] != null or out.X != null, "Hexy stays alive with less")
	var tiles: Array = next_launch.face_view(2).tiles
	check(tiles[3].foot == "denied: open Settings" and tiles[3].status == "denied", "02: the place tile reads denied: open Settings")
	check(tiles[0].foot == "denied: open Settings" and tiles[0].status == "denied", "02: the refused camera's tile reads denied: open Settings, the same")
	check(next_launch.go(2, t) and next_launch.state == 2, "turned to 02")
	next_launch.face_tap({"do": "tile", "i": 3}, t)
	check(loc.settings_opened == 1 and String(next_launch.chat_line(t).text).contains("place: denied: open Settings"),
		"a tap on it opens Android's page and says so (%s)" % next_launch.chat_line(t).text)
	next_launch.face_tap({"do": "tile", "i": 0}, t)
	check(loc.settings_opened == 2 and String(next_launch.chat_line(t).text).contains("sight: denied: open Settings"),
		"a tap on the camera's tile does the same (%s)" % next_launch.chat_line(t).text)
	next_launch.out_open = "Senses"
	var rows: Array = next_launch.face_view(8).map.cells
	var place_row: Dictionary = rows.filter(func(it): return it.key == "sense:place")[0]
	var sight_row: Dictionary = rows.filter(func(it): return it.key == "sense:sight")[0]
	check(place_row.permission == "denied" and place_row.status == "dim", "08 map: place is refused")
	check(sight_row.permission == "denied" and sight_row.status == "dim", "08 map: camera is refused")
	next_launch.turn_until_ms = 0
	next_launch.go(8, t)
	next_launch.face_tap({"do": "cell", "key": "sense:place"}, t)
	check(loc.settings_opened == 3, "08 refused permission cell opens the system settings")
	check(String(out.human_why[3]) == ActionsScript.DENIED, "the place line reads denied, nothing made up")

	# AC-P4l: granted, and still closed outside a sound skill or a shared act.
	check(out.grants.sound == true and not ring.actions.live.mic_open() and out.human_why[1] == ActionsScript.MIC_CLOSED,
		"the microphone granted stays closed outside a sound skill or a shared act")
	check(String(next_launch.tile_line(1)).contains("only during a sound skill or a shared act"),
		"a tap on the sound tile says when it opens (%s)" % next_launch.tile_line(1))
	ring.actions.hold_mic("sound skill", true)
	t += 1000
	clock.advance_ms(1000)
	out = ring.tick(t)
	check(ring.actions.live.mic_open() and out.human_signals[1] != null, "a sound skill holding it opens it")
	ring.actions.hold_mic("sound skill", false)
	t += 1000
	clock.advance_ms(1000)
	out = ring.tick(t)
	check(not ring.actions.live.mic_open() and out.human_why[1] == ActionsScript.MIC_CLOSED, "and it closes after")

	# The camera and place granted later in Android's settings: read on the next tick.
	granted.append(CAMERA)
	granted.append(PLACE)
	t += 1000
	clock.advance_ms(1000)
	out = ring.tick(t)
	check(out.permissions.place == "granted" and ring.actions.place.is_armed() and loc.started == 1,
		"coarse place granted: the adapter is armed with no tap")
	check(out.permissions.sight == "granted" and out.grants.sight == true, "the camera granted in Settings reads granted from the OS, with no tap")
	check(String(out.human_why[3]) == "no coarse fix yet", "and reads no fix yet until one comes")
	loc.location_changed.emit(52.52, 13.40, 2000.0)
	t += 1000
	clock.advance_ms(1000)
	out = ring.tick(t)
	check(out.human_signals[3] != null and float(out.human_signals[3].value) == 1.0 and out.place.new == true,
		"a coarse fix in a cell never visited reads a place never visited (%s)" % str(out.place))
	check(not (out.place as Dictionary).has("lat") and not (out.place as Dictionary).has("lon"), "no coordinates on the tick")
	next_launch.update(out, t)
	check(String(next_launch.tile_line(3)).contains("only to tell a place never visited"),
		"a tap on the place tile says what place is used for (%s)" % next_launch.tile_line(3))
	ring.close()


## The dialogs are a blink: focus-out in the round is not screen off and no
## hold breaks, however long the person reads the dialog; the round ends at its
## real end (every answer in, MainLoop.on_request_permissions_result); outside
## the round a focus-out is screen off and the still hold breaks. A REAL
## SCREEN-OFF during the round is not a dialog: the activity stops and the
## engine's frames stop with it (a dialog leaves them running), so the screen
## reads off -- in screen_on() and in the telemetry -- and the hold breaks.
func _focus_rule() -> void:
	print("--- the focus-out rule during the permission round ---")
	Consents.clear()
	var granted: Array = []
	var requests: Array = []
	var clock: Clock = Clock.fake(8_000_000, 23 * 3_600_000)
	var ring = _android_ring(granted, requests, FakeLoc.new(), clock)
	ring.actions.providers["body"] = func(_now: int) -> Dictionary:
		return {"value": 0.1, "source": "accelerometer+gyroscope"}
	var frames: bool = ring.senses.has_method("engine_frame")
	check(frames, "the senses hear the engine's frames (a stopped app stops them; a dialog does not)")
	var t: int = 8_000_000
	for i in range(4):
		ring.tick(t)
		t += 1000
		clock.advance_ms(1000)
	check(float(ring.actions.held.holding(t - 1000).get("night", -1.0)) >= 2.9, "a still phone in front: the still hold runs")
	ring.act("allow_all")
	ring.senses.notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	check(ring.senses.screen_on(), "a dialog takes the focus during the round: not screen off")
	for i in range(3):
		if frames:
			ring.senses.engine_frame(t)  # the app runs on under the dialog
		ring.tick(t)
		t += 1000
		clock.advance_ms(1000)
	check(float(ring.actions.held.holding(t - 1000).get("night", -1.0)) >= 5.9, "and the still hold does not break (%s)" % str(ring.actions.held.holding(t - 1000)))
	check(ring.senses.telemetry_from_input().get("screen_on") == true, "the telemetry says the screen is on under the dialog")
	# Read for 70 s: a dialog is a dialog for as long as it is up (no window).
	for i in range(70):
		if frames:
			ring.senses.engine_frame(t)
		t += 1000
		clock.advance_ms(1000)
	if frames:
		ring.senses.engine_frame(t)
	check(ring.senses.screen_on() and ring.senses.dialog_round_open(), "70 s on the dialog, the frames running: still a blink, the round still open")
	# The answers arrive (Android's onRequestPermissionsResult, as Godot emits it).
	granted.append(MIC)
	emit_signal("on_request_permissions_result", MIC, true)
	check(ring.senses.dialog_round_open(), "one answer of the three asked: the round stays open")
	emit_signal("on_request_permissions_result", PLACE, false)
	check(ring.senses.dialog_round_open(), "two of the three: the camera's answer is still to come, the round stays open")
	emit_signal("on_request_permissions_result", CAMERA, false)
	check(ring.senses.dialog_round_open(), "the notification answer is still to come")
	emit_signal("on_request_permissions_result", STEPS, false)
	check(ring.senses.dialog_round_open(), "(sf5) the steps answered: the notification answer is still to come")
	emit_signal("on_request_permissions_result", NOTIFICATIONS, false)
	check(not ring.senses.dialog_round_open(), "every permission asked has its answer: the round ends there, at its real end")
	ring.senses.notification(Node.NOTIFICATION_APPLICATION_FOCUS_IN)
	var out: Dictionary = ring.tick(t)
	check(out.grants.sound == true and ring.senses.screen_on(), "focus back: the answer given while paused reads granted")
	t += 1000
	clock.advance_ms(1000)
	ring.senses.notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	check(not ring.senses.screen_on(), "after the round a focus-out is screen off at once")
	ring.tick(t)
	check(not ring.actions.held.holding(t).has("night"), "and the still hold breaks")
	ring.senses.notification(Node.NOTIFICATION_APPLICATION_FOCUS_IN)
	# A real screen-off during the round.
	granted.clear()
	Consents.clear()
	ring.actions._asked_here = PackedStringArray()
	for i in range(4):
		if frames:
			ring.senses.engine_frame(t)
		ring.tick(t)
		t += 1000
		clock.advance_ms(1000)
	check(float(ring.actions.held.holding(t - 1000).get("night", -1.0)) >= 2.9, "in front again: a new still hold runs")
	ring.act("allow_all")
	ring.senses.notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	if frames:
		ring.senses.engine_frame(t)
	check(ring.senses.screen_on(), "the dialog is up: a blink")
	# The power key: the activity stops, no frame runs for 3 s.
	t += 3000
	clock.advance_ms(3000)
	if frames:
		ring.senses.engine_frame(t)  # the first frame after the stop
	check(not ring.senses.screen_on(), "the frames stopped while the focus was out: the screen was off, not a dialog")
	check(ring.senses.telemetry_from_input().get("screen_on") == false, "the telemetry reports the screen off too")
	ring.tick(t)
	check(not ring.actions.held.holding(t).has("night"), "and the still hold breaks (%s)" % str(ring.actions.held.holding(t)))
	emit_signal("on_request_permissions_result", MIC, false)
	emit_signal("on_request_permissions_result", PLACE, false)
	emit_signal("on_request_permissions_result", CAMERA, false)
	emit_signal("on_request_permissions_result", NOTIFICATIONS, false)
	ring.senses.notification(Node.NOTIFICATION_APPLICATION_FOCUS_IN)
	check(ring.senses.screen_on() and not ring.senses.dialog_round_open(), "the focus back: the screen is on, the round over")
	# A round no dialog took the focus from and no answer reached ends by itself.
	ring.actions._asked_here = PackedStringArray()
	Consents.clear()
	ring.act("allow_all")
	var closed_at: int = -1
	for i in range(12):
		t += 1000
		clock.advance_ms(1000)
		ring.tick(t)
		if closed_at < 0 and not ring.senses.dialog_round_open():
			closed_at = i + 1
	check(closed_at > 0, "a round with no dialog and no answer closes by itself (after %d s)" % closed_at)
	ring.close()


## AC-P1e: a relaunch after Allow all resumes the senses with no tap and no
## card; the microphone stays closed. A permission a later step adds brings
## the card back once.
func _relaunch() -> void:
	print("--- relaunch ---")
	Consents.clear()
	var granted: Array = [MIC, PLACE, CAMERA]
	var requests: Array = []
	var clock: Clock = Clock.fake(9_000_000)
	var first = _android_ring([], requests, FakeLoc.new(), clock)
	first.tick(9_000_000)
	first.act("allow_all")
	first.close()
	var loc := FakeLoc.new()
	loc.granted = granted
	var ring = _android_ring(granted, requests, loc, clock)
	var out: Dictionary = ring.tick(9_001_000)
	var m = ScreenModel.new()
	m.ring = ring
	m.update(out, 9_001_000)
	check(requests.size() == 1, "the relaunch asks the OS nothing (%d request in all)" % requests.size())
	check(out.allow_all.due == false and not m.card_view().visible, "no Allow all card after a relaunch")
	check(out.permissions.sound == "granted" and out.permissions.place == "granted" and out.permissions.sight == "granted" and ring.actions.place.is_armed(),
		"the senses resume with no tap: coarse place armed")
	check(not ring.actions.live.mic_open() and out.human_why[1] == ActionsScript.MIC_CLOSED, "the microphone stays closed")
	ring.close()
	# A later step declares a permission with no Allow all tap on record: the card returns once.
	var doc: Dictionary = {"voice": true, "vision": true, "body": true, "agent": true, "place": true, "asked": [MIC, CAMERA, NOTIFICATIONS, STEPS]}
	var f := FileAccess.open(Consents.path(), FileAccess.WRITE)
	f.store_string(JSON.stringify(doc))
	f.close()
	var later = _android_ring([MIC, NOTIFICATIONS], requests, FakeLoc.new(), clock)
	out = later.tick(9_002_000)
	check(out.allow_all.due == true and Array(out.allow_all.get("not_on_record", [])) == [PLACE] and out.permissions.place == "unknown",
		"a permission with no Allow all tap on record reads unknown and brings the card back (%s)" % str(out.allow_all.get("not_on_record")))
	later.act("allow_all")
	check(requests.size() == 2 and later.tick(9_003_000).allow_all.due == false, "one more tap, one more request, and it is gone")
	later.close()


## (b6w) An Android ring whose mesh link (the stand-in) needs `needs`, with
## test key `k`; the link starts once every one of them is granted.
func _mesh_ring(granted: Array, requests: Array, needs: PackedStringArray, k: int, clock: Clock) -> Object:
	var ring = _android_ring(granted, requests, FakeLoc.new(), clock)
	var air = Air.new()
	air.auto = false
	var l: Object = air.link()
	l.need = needs
	l.granted = func() -> bool:
		for p in needs:
			if not granted.has(p):
				return false
		return true
	ring.mesh.link = l
	ring.mesh.key = Keys.key(k)
	return ring


func _mesh_group() -> void:
	print("--- the mesh's group (b6w) ---")
	var key_dir: String = Keys.isolate("allow_all_keys")
	IdentityScript.config_path = _dir.path_join("identity.cfg")
	# A phone that tapped Allow all before this build: mic and place granted and
	# on record, the Nearby devices group never asked (Android 13).
	Consents.clear()
	Consents.remember_asked(PackedStringArray([MIC, PLACE, CAMERA, NOTIFICATIONS, STEPS]))
	var granted: Array = [MIC, PLACE, CAMERA, NOTIFICATIONS, STEPS]
	var requests: Array = []
	var clock: Clock = Clock.fake(12_000_000)
	var ring = _mesh_ring(granted, requests, NEEDS_13, 3, clock)
	var t: int = 12_000_000
	var out: Dictionary = ring.tick(t)
	check(out.allow_all.due == true and Array(out.allow_all.not_on_record) == Array(NEEDS_13),
		"allowed before: the card is back once, for the Nearby devices group only (%s)" % str(out.allow_all.not_on_record))
	check(out.permissions.people == "unknown" and out.permissions.sound == "granted" and out.permissions.place == "granted"
		and not ring.mesh.started and out.mesh.state == "absent" and out.mesh.allow == true,
		"people unknown (never denied before it is asked), the rest granted; the mesh waits for the tap (%s)" % str(out.mesh))
	var r: Dictionary = ring.act("allow_all")
	var waiting: Array = Array(ring.senses.get("_round_wait"))
	waiting.sort()
	var want: Array = Array(NEEDS_13)
	want.sort()
	check(requests.size() == 1 and waiting == want and Array(r.asked) == ["mesh_advertise", "mesh_connect", "mesh_scan", "mesh_wifi"],
		"the tap: one request, for the missing group only (%s)" % str(r.asked))
	check(String(r.reason).contains("Hexys near") and not String(r.reason).contains("microphone"), "and says so (%s)" % r.reason)
	check(ring.mesh.started and ring.tick(t + 1000).mesh.state == "waiting", "the mesh starts right after the tap, waiting for the grant")
	granted.append_array(NEEDS_13)
	ring.mesh.link.resume()
	out = ring.tick(t + 2000)
	check(out.mesh.state == "on" and out.permissions.people == "granted" and out.allow_all.due == false,
		"granted: the mesh is on, people granted, no card")
	ring.close()
	var again = _mesh_ring(granted, requests, NEEDS_13, 3, clock)
	out = again.tick(t + 3000)
	check(out.allow_all.due == false and requests.size() == 1 and again.mesh.started and out.mesh.state == "on",
		"a relaunch asks nothing more and the mesh starts by itself, no tap")
	again.close()

	# Android 12: the trio; NEARBY_WIFI_DEVICES is no runtime permission there.
	Consents.clear()
	granted = [MIC, PLACE, CAMERA, NOTIFICATIONS, STEPS]
	requests = []
	ring = _mesh_ring(granted, requests, NEEDS_12, 4, clock)
	out = ring.tick(t)
	check(Array(out.allow_all.not_on_record) == Array(NEEDS_12),
		"Android 12: the card names the trio, never NEARBY_WIFI_DEVICES (%s)" % str(out.allow_all.not_on_record))
	ring.act("allow_all")
	granted.append_array(NEEDS_12)
	ring.mesh.link.resume()
	for i in range(12):
		t += 1000
		clock.advance_ms(1000)
		out = ring.tick(t)
	check(out.permissions.people == "granted" and out.mesh.state == "on" and not str(out.permissions).contains("denied"),
		"Android 12, the trio granted: people granted, the mesh on, no tile reads denied for NEARBY_WIFI_DEVICES")
	ring.close()

	# Android 10 and 11: Nearby rides on precise location; the one request asks it.
	Consents.clear()
	granted = []
	requests = []
	ring = _mesh_ring(granted, requests, NEEDS_11, 5, clock)
	out = ring.tick(t)
	check(Array(out.allow_all.not_on_record).has(FINE) and out.permissions.people == "unknown",
		"Android 10 and 11: precise location is on the card's list (%s)" % str(out.allow_all.not_on_record))
	r = ring.act("allow_all")
	check(requests.size() == 1 and Array(r.asked).has("mesh_fine") and Array(ring.senses.get("_round_wait")).has(FINE)
		and Array(r.asked).has("sight") and Array(ring.senses.get("_round_wait")).has(CAMERA)
		and Consents.asked().has(FINE) and not Array(r.asked).has("mesh_advertise"),
		"the one request asks precise location with the rest, and not the Android 12 group (%s)" % str(r.asked))
	granted.append_array([MIC, PLACE, CAMERA, FINE])
	ring.mesh.link.resume()
	out = ring.tick(t + 1000)
	check(out.mesh.state == "on" and out.permissions.people == "granted" and bool(ring.mesh.link.running),
		"granted: the mesh starts on Android 10 and 11 as on the others")
	ring.close()
	Consents.clear()
	Keys.release(key_dir)
	IdentityScript.config_path = _dir.path_join("identity.cfg")


func _desktop() -> void:
	print("--- desktop ---")
	Consents.clear()
	var ring = Ring.new(_dir.path_join("receipts.json"))
	ring.actions.is_android = false
	ring.actions.live.sound_provider = func() -> Variant: return 0.2
	var out: Dictionary = ring.tick(11_000_000)
	check(out.grants.sound == false and not ring.actions.live.mic_open(), "desktop, before the tap: the mic is not opened")
	check(out.grants.place == null and out.permissions.place == "no reader" and out.human_why[3] == ActionsScript.PLACE_ABSENT,
		"desktop: no ixloc plugin here, place reads absent")
	var r: Dictionary = ring.act("allow_all")
	check(r.ok and r.asked.is_empty() and r.reason.contains("no permission system"), "desktop: the tap is the yes, no OS request")
	out = ring.tick(11_001_000)
	check(out.grants.sound == true and out.human_why[1] == ActionsScript.MIC_CLOSED and not ring.actions.live.mic_open(),
		"and the microphone stays closed outside a sound skill or a shared act")
	check(out.grants.body == null, "body: null on a platform with no motion sensor")
	ring.close()


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true
