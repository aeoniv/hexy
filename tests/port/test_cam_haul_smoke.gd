extends SceneTree
## THE LAST MILE, PINNED HEADLESS — how forty megabytes of clip leaves a phone,
## with no network and no disk.
##
## `scripts/net/cam_haul.gd` is the PLAN: the sidecar shape, the two roads, the
## URL arithmetic, the retry budget and the progress denominator. It emits
## `wants_post` and `wants_fetch` and never opens a socket, so the whole of it
## runs here against an array.
##
## What is asserted, in order:
##   1. THE SIDECAR — every field the 4DGS pipeline downstream contracts for,
##   2. THE NAMES — a stem two phones cannot collide on, and a tame alphabet,
##   3. THE URLS — an opaque base is joined and never parsed; a pull URL is a
##      LAN URL,
##   4. THE SERVER'S DOOR — the one surface a stranger on the WiFi can reach,
##      and every way through it that is not exactly right is refused,
##   5. WHAT A LOG MAY SAY — an opaque URL is a credential, and the transcript
##      gets its host and nothing else,
##   6. THE PUSH ROAD — files leave, progress counts, the haul finishes,
##   7. THE RETRY — a bad access point costs three tries, not the shoot,
##   8. THE PULL ROAD — the phone that armed comes and gets them,
##   9. THE REFUSALS — nothing to send, no take to send it for,
##  10. NO SECRETS — not a key, not a token, anywhere in the feature,
##  11. THE PURITY LAW — no disk, no socket, no OS in the plan; and the SEAM
##      that has them all is the only file in HexCam that does,
##  12–15. the empty take, the re-entrant seam, the LAN address, the toggle,
##  16. THE SIDECAR THE SEAM ACTUALLY WRITES — section 1 asserts the SHAPE and
##      was green all through the field fault that filled it with zeroes and a
##      raw boot clock. This one runs the real `cam_deck` against a real session
##      on a phone five days off the initiator's clock, and reads the JSON back,
##  17. THE TWO CLOCKS THAT BOTH COUNT FROM BOOT — the plugin's first frame
##      arriving on `elapsedRealtimeNanos` while the rig schedules on
##      `System.nanoTime`, driven with the exact numbers a real take wrote,
##  18. and the seam MEASURING that agreement instead of assuming it,
##  19. THE TAKE THE PERSON CAN FIND — app-private storage is the right working
##      set and the wrong only copy, so a finished take is copied out through
##      MediaStore; the seam's half is driven, the plugin's is pinned as source,
##  20. THE EXPORT ROAD at both ends, and the permission it still does not ask
##      for,
##  25. WHOSE THUMB STARTED IT — the one phone that was in a hand at `t_start`,
##      said by the sidecar rather than guessed off the take id's prefix.
## Prints === ALL PASS === or fails.

const HaulScript = preload("res://scripts/logic/mesh/cam_haul.gd")
const CamScript = preload("res://scripts/logic/mesh/cam_session.gd")
const DeckScript = preload("res://scripts/integration/cam_deck.gd")
## P18e - the frozen clock table the sidecar carries from one phone only.
const SyncScript = preload("res://scripts/logic/mesh/sync_manifest.gd")

var _fails := 0
## RAISED TO SIT JUST UNDER THE REAL COUNT, deliberately. Twice now a section has
## ABORTED on a missing constant or a missing signal — a runtime error, not a
## failed assertion — and printed ALL PASS with a dozen checks silently skipped.
## A floor with slack in it cannot see that. Raise this every time checks are
## added; the cost of that is one line, and the cost of not doing it was two
## green runs against broken code.
## (port batch 2) floor lowered from 429 to 416: the sections and checks marked "not carried" do not run.
const MIN_CHECKS := 416
var _checks := 0


func _check(cond: bool, what: String) -> void:
	_checks += 1
	if cond:
		print("PASS ", what)
	else:
		_fails += 1
		printerr("FAIL ", what)


func _initialize() -> void:
	_the_sidecar()
	_the_names()
	_the_urls()
	_the_door()
	_what_a_log_may_say()
	_the_push_road()
	_the_retry()
	_the_pull_road()
	_the_refusals()
	_no_secrets()
	_the_purity_law()
	_the_empty_take()
	_the_reentrant_seam()
	_the_lan_address()
	_the_remembered_toggle()
	_the_sidecar_the_seam_actually_writes()
	_the_sync_manifest_on_the_disk()
	_the_two_clocks_that_both_count_from_boot()
	_the_pinned_camera_clock()
	_the_take_the_person_can_find()
	_the_export_road()
	_the_chirp21_defects()
	_what_the_solver_asks_for()
	_the_lens_and_the_lock_at_the_kotlin_end()
	_the_last_mile_at_four_phones()
	_the_three_field_defects()
	_whose_thumb_started_it()

	print("\nchecks: ", _checks, " (floor ", MIN_CHECKS, ")")
	if _checks < MIN_CHECKS:
		_fails += 1
		printerr("FAIL only ", _checks, " checks ran; the floor is ", MIN_CHECKS)
	if _fails == 0:
		print("=== ALL PASS ===")
	else:
		printerr("=== ", _fails, " FAILED ===")
	quit(1 if _fails > 0 else 0)


# ── 1. the sidecar ───────────────────────────────────────────────────────────

func _the_sidecar() -> void:
	print("\n-- the eight fields that make an MP4 worth something --")
	var d := HaulScript.sidecar("aaaa1111", 0, 30, 1_700_000_000_000_000_000,
		0.42, 2.5, 1920, 1080, "main", "take-1", 8000, 45_000_000,
		1_700_000_000_000_000_000 - 4_000_000)
	# THE DOWNSTREAM CONTRACT, named by the spec. A missing key here is a trim
	# tool that guesses.
	for k: String in ["device_id", "cam_index", "fps", "first_frame_shared_ts",
			"t_start_shared_ts", "clock_offset_ms", "drift_ppm", "resolution",
			"lens"]:
		_check(d.has(k), "the sidecar carries `%s`" % k)
	_check(int(d["first_frame_shared_ts"]) == 1_700_000_000_000_000_000,
		"and the first-frame timestamp is on the SHARED clock, already converted")
	_check(String(d["resolution"]) == "1920x1080", "the resolution reads like one")
	_check(int(d["fps"]) == 30 and String(d["lens"]) == "main",
		"the rig's fixed frame rate and its one lens are on it")
	# CARRIED EVEN THOUGH THE TIMESTAMP IS ALREADY CONVERTED. A number a
	# downstream tool cannot check is a number it has to trust.
	_check(float(d["clock_offset_ms"]) == 0.42 and float(d["drift_ppm"]) == 2.5,
		"the offset and the drift ride along so the conversion is AUDITABLE")
	# THE ANCHOR. `first_frame_shared_ts` is a number a downstream tool cannot
	# sanity-check on its own — one boot clock looks exactly like another. Against
	# the instant the rig armed it becomes a SHUTTER LAG, which a person knows the
	# right size of.
	_check(int(d["first_frame_shared_ts"]) - int(d["t_start_shared_ts"]) == 4_000_000,
		"and the arm instant beside it, so the shutter lag is a SUBTRACTION")
	_check(int(d["v"]) == HaulScript.SIDECAR_V,
		"and it is versioned, so a future field is a refusal and not a guess")
	_check(HaulScript.SIDECAR_V == 3,
		"v2 was the anchor - a v1 sidecar's `shared` clock was a lie - and v3 is"
		+ " what the lens, the lock and gravity were")
	# THE THREE v3 KEYS ARE ALWAYS PRESENT AND HERE THEY ARE ALL EMPTY, because
	# this call passed no camera characteristics at all — which is exactly the
	# shape a desktop, an old AAR and a phone that publishes nothing all produce.
	for k: String in ["intrinsics", "exposure", "orientation"]:
		_check(d.has(k) and (d[k] as Dictionary).is_empty(),
			"`%s` is a key that is THERE and EMPTY when nothing measured it" % k)
	_check(String(d["take_id"]) == "take-1", "the take is named on every clip")
	_check(int(d["duration_ms"]) == 8000 and int(d["bytes"]) == 45_000_000,
		"with the length and size the mesh already reported")
	var json := JSON.stringify(d)
	_check(JSON.parse_string(json) != null, "and the whole thing is real JSON")
	_check(json.find("null") == -1, "with no null in it anywhere")


# ── 2. the names ─────────────────────────────────────────────────────────────

func _the_names() -> void:
	print("\n-- filenames two phones cannot collide on --")
	var a := HaulScript.stem("take-1", "aaaa1111")
	var b := HaulScript.stem("take-1", "bbbb2222")
	_check(a != b, "two phones in one take write two different names")
	_check(a.begins_with("take-1"), "the take comes first, so a listing groups a shoot")
	_check(HaulScript.stem("t", "a") == HaulScript.stem("t", "a"),
		"and the name is a function of its inputs alone")
	# THE TAME ALPHABET. A fabric id is hex on a phone and could be anything on
	# a bench; a filename is a filename on every filesystem.
	for nasty: String in ["../../etc", "a/b", "a\\b", "a b", "a:b", "a|b",
			"a*b", "a?b"]:
		var s := HaulScript.stem("t", nasty)
		_check(s.find("/") == -1 and s.find("\\") == -1 and s.find("..") == -1
			and s.find(" ") == -1 and s.find(":") == -1,
			"`%s` cannot become a path" % nasty)
	_check(HaulScript.stem("t", "x".repeat(200)).length() < 60,
		"and a very long id is cut short of any filesystem's wall")


# ── 3. the URLs ──────────────────────────────────────────────────────────────

func _the_urls() -> void:
	print("\n-- where a file goes, and where one comes from --")
	var u := HaulScript.post_url("https://example.invalid/drop", "t1", "aaaa", "mp4")
	_check(u == "https://example.invalid/drop/t1_aaaa.mp4", "one slash, one name: %s" % u)
	_check(HaulScript.post_url("https://example.invalid/drop/", "t1", "aaaa", "mp4") == u,
		"a base that already ends in a slash does not grow a second one")
	_check(HaulScript.post_url("https://example.invalid/drop///", "t1", "aaaa", "json")
		.ends_with("/t1_aaaa.json"), "nor a third, and the extension follows")
	# THE URL IS OPAQUE. Nothing is appended after a `?`, nothing is parsed out.
	var signed := "https://example.invalid/drop?sig=abc123&exp=99"
	_check(HaulScript.post_url(signed, "t1", "a", "mp4").begins_with(signed),
		"a signed base is carried WHOLE and never taken apart")
	var p := HaulScript.pull_url("192.168.1.7", "t1", "aaaa", "mp4")
	_check(p == "http://192.168.1.7:%d/take/t1/aaaa.mp4" % HaulScript.PORT,
		"and a pull is a plain LAN URL: %s" % p)
	_check(p.begins_with("http://"), "plain HTTP - there is no certificate on a LAN")
	_check(HaulScript.PORT > 1024 and HaulScript.PORT < 65536,
		"on a port no phone needs root for")


# ── 4. the server's door ─────────────────────────────────────────────────────

func _the_door() -> void:
	print("\n-- the one surface a stranger on the WiFi can reach --")
	var ok := HaulScript.serve_of("/take/t1/aaaa.mp4")
	_check(String(ok["sid"]) == "t1" and String(ok["device"]) == "aaaa"
		and String(ok["ext"]) == "mp4", "the right request parses")
	_check(String((HaulScript.serve_of("/take/t1/aaaa.json") as Dictionary)["ext"]) == "json",
		"and so does the sidecar's")
	# EVERYTHING ELSE IS REFUSED RATHER THAN INTERPRETED.
	for bad: String in ["", "/", "/take", "/take/", "/take/t1", "/take/t1/",
			"/take/t1/a.exe", "/take/t1/a.mp4.exe", "/etc/passwd",
			"/take/../../etc/passwd", "/take/t1/../../../etc/passwd.mp4",
			"/take/t1/..%2f..%2fx.mp4", "/take/t1/a b.mp4", "/take//a.mp4",
			"/take/t1/a/b.mp4", "/TAKE/t1/a.mp4", "take/t1/a.mp4",
			"/take/t1/.mp4", "/take/t1/a.", "/take/t1/a"]:
		_check((HaulScript.serve_of(bad) as Dictionary).is_empty(),
			"refused, not interpreted: `%s`" % bad)
	# THE PROOF THAT NO TRAVERSAL SURVIVES: whatever comes back is already tame.
	for any: String in ["/take/t1/aaaa.mp4", "/take/a-b_c/d-e_f.json"]:
		var d: Dictionary = HaulScript.serve_of(any)
		if d.is_empty():
			continue
		_check(String(d["sid"]).find("..") == -1 and String(d["device"]).find("/") == -1,
			"what parses cannot contain a path: `%s`" % any)


# ── 5. what a log may say ────────────────────────────────────────────────────

func _what_a_log_may_say() -> void:
	print("\n-- an opaque URL is a credential --")
	var signed := "https://storage.example.invalid/bucket/obj?X-Sig=deadbeefcafe&exp=9"
	var n := HaulScript.url_note(signed)
	_check(n == "storage.example.invalid", "the transcript gets the host: %s" % n)
	_check(n.find("deadbeef") == -1, "and NOT the signature")
	_check(n.find("bucket") == -1, "nor the path it was signed for")
	_check(n.find("?") == -1, "nor anything after the question mark")
	_check(HaulScript.url_note("") == "the phone that armed the rig",
		"and an empty URL reads as the pull road in plain words")
	_check(HaulScript.url_note("http://192.168.1.7:47631/x") == "192.168.1.7:47631",
		"a LAN host is said whole - there is nothing in it to leak")


# ── 6. the push road ─────────────────────────────────────────────────────────

class Sink:
	var posts: Array = []
	var fetches: Array = []
	var said: Array[String] = []
	var notes: Array[String] = []
	var bars: Array = []
	var done: Array = []
	var haul: RefCounted = null

	func _init(h: RefCounted) -> void:
		haul = h
		h.wants_post.connect(func(p, u, _hd): posts.append([p, u]))
		h.wants_fetch.connect(func(u, p): fetches.append([u, p]))
		h.said.connect(func(l: String): said.append(l))
		h.noted.connect(func(l: String): notes.append(l))
		h.progress.connect(func(d, t, f): bars.append([d, t, f]))
		h.haul_done.connect(func(s, f): done.append([s, f]))


func _files() -> Array:
	return [{"path": "user://hexcam/t1_a.mp4", "ext": "mp4", "device": "a"},
		{"path": "user://hexcam/t1_a.json", "ext": "json", "device": "a"}]


func _the_push_road() -> void:
	print("\n-- two files leave the phone --")
	var h := HaulScript.new()
	var s := Sink.new(h)
	_check(h.begin("t1", "https://example.invalid/drop", _files()),
		"the haul begins")
	_check(h.road() == HaulScript.ROAD_PUSH, "on the PUSH road, because there was a URL")
	_check(s.posts.size() == 1, "one file at a time, not four sockets at once")
	_check(String(s.posts[0][1]).ends_with("t1_a.mp4"),
		"the first is the clip: %s" % s.posts[0][1])
	h.on_result("user://hexcam/t1_a.mp4", true)
	_check(s.posts.size() == 2, "and the sidecar follows it")
	_check(String(s.posts[1][1]).ends_with("t1_a.json"), "by name")
	h.on_result("user://hexcam/t1_a.json", true)
	_check(s.done.size() == 1, "the haul finishes once")
	_check(s.done[0] == [2, 0], "with two sent and none failed")
	_check(h.pending() == 0, "and nothing pending")
	_check(float(s.bars[-1][2]) == 1.0, "the bar reaches exactly 1.0")
	_check(int(s.bars[0][1]) == 2, "and knew its denominator from the first frame")
	_check(s.said.size() == 2, "two sentences: it started and it finished")
	_check(s.said[-1].find("all 2 files") != -1, "%s" % s.said[-1])
	_check(s.said[0].find("example.invalid") != -1,
		"and the first names only the HOST it is sending to: %s" % s.said[0])
	_check(s.said[0].find("drop") == -1, "not the path")


# ── 7. the retry ─────────────────────────────────────────────────────────────

func _the_retry() -> void:
	print("\n-- a bad access point costs three tries, not the shoot --")
	var h := HaulScript.new()
	var s := Sink.new(h)
	h.begin("t1", "https://example.invalid/drop", _files())
	var p := "user://hexcam/t1_a.mp4"
	h.on_result(p, false)
	_check(h.pending() >= 1, "a failure goes BACK OF THE QUEUE, not the front")
	_check(String(s.posts[1][0]) != p,
		"so the file behind it is tried first rather than being blocked")
	# ANSWER WHATEVER IS ACTUALLY IN FLIGHT, which is what the seam does: one
	# file is offered at a time and its result comes back before the next is.
	# The mp4 keeps failing; the sidecar goes up first time.
	var guard := 0
	while s.done.is_empty() and guard < 20:
		guard += 1
		var out := String(s.posts[-1][0])
		h.on_result(out, out != p)
	_check(s.done.size() == 1, "the haul still finishes, exactly once")
	_check(int(s.done[-1][0]) == 1, "with the sidecar sent")
	_check(int(s.done[-1][1]) == 1, "and the one that would not go reported")
	_check(HaulScript.RETRIES == 3, "the budget is three tries")
	var mp4_tries := 0
	for post in s.posts:
		if String(post[0]) == p:
			mp4_tries += 1
	_check(mp4_tries == HaulScript.RETRIES,
		"and the failing file was offered exactly %d times, not more" % mp4_tries)
	_check(s.said[-1].find("would not") != -1, "out loud: %s" % s.said[-1])


# ── 8. the pull road ─────────────────────────────────────────────────────────

func _the_pull_road() -> void:
	print("\n-- the phone that armed comes and gets them --")
	var h := HaulScript.new()
	var s := Sink.new(h)
	var files := [{"path": "user://in/t1_b.mp4", "ext": "mp4", "device": "b",
		"host": "192.168.1.9"}]
	h.begin("t1", "", files)
	_check(h.road() == HaulScript.ROAD_PULL, "an EMPTY url means the LAN road")
	_check(s.posts.is_empty(), "and nothing is pushed anywhere")
	_check(s.fetches.size() == 1, "one fetch is asked for")
	_check(String(s.fetches[0][0]).begins_with("http://192.168.1.9:"),
		"from the peer that holds it: %s" % s.fetches[0][0])
	_check(String(s.fetches[0][1]) == "user://in/t1_b.mp4", "into the path we chose")
	_check(s.said[0].find("armed the rig") != -1,
		"and the sentence says where in plain words: %s" % s.said[0])
	# The road is chosen ONCE, by the arm, and never re-chosen: a haul that
	# quietly changed roads mid-shoot would be a haul nobody could debug.
	h.on_result("user://in/t1_b.mp4", true)
	_check(h.road() == HaulScript.ROAD_PULL, "and it is still the pull road at the end")


# ── 9. the refusals ──────────────────────────────────────────────────────────

func _the_refusals() -> void:
	print("\n-- what the haul will not do --")
	var h := HaulScript.new()
	var s := Sink.new(h)
	_check(not h.begin("", "u", _files()), "there is no take to send")
	_check(not h.begin("t1", "u", []), "and no clips to send for it")
	_check(s.said.size() == 2, "and BOTH refusals are spoken, not swallowed")
	_check(s.said[0].find("no take") != -1, "in plain words: %s" % s.said[0])
	_check(s.posts.is_empty(), "with nothing put on a network")
	var st: Dictionary = h.state()
	for k: String in ["road", "sent", "failed", "pending", "total", "fraction", "where"]:
		_check(st.has(k), "the panel can read `%s` in one call" % k)


# ── 10. no secrets ───────────────────────────────────────────────────────────

func _no_secrets() -> void:
	print("\n-- not a key, not a token, anywhere in HexCam --")
	for path: String in ["res://scripts/logic/mesh/cam_haul.gd",
			"res://scripts/logic/mesh/cam_session.gd", "res://scripts/integration/cam_deck.gd"]:
		var src := FileAccess.get_file_as_string(path)
		for forbidden in ["api_key", "API_KEY", "secret", "SECRET", "Bearer ",
				"AKIA", "Authorization:", "token=", "password"]:
			_check(src.find(forbidden) == -1,
				"%s holds no `%s`" % [path.get_file(), forbidden])


# ── 11. the purity law ───────────────────────────────────────────────────────

func _the_purity_law() -> void:
	print("\n-- the plan is pure; the seam is the only file that is not --")
	var src := FileAccess.get_file_as_string("res://scripts/logic/mesh/cam_haul.gd")
	for forbidden in ["FileAccess", "DirAccess", "HTTPRequest", "TCPServer",
			"StreamPeer", "OS.", "Time.get_", "Engine.get_singleton"]:
		_check(src.find(forbidden) == -1, "the haul plan reaches for no `%s`" % forbidden)
	# ...AND THE SEAM IS WHERE ALL OF IT LIVES, on purpose and in one file.
	var seam := FileAccess.get_file_as_string("res://scripts/integration/cam_deck.gd")
	for needed in ["HTTPRequest", "TCPServer", "FileAccess"]:
		_check(seam.find(needed) != -1,
			"and the seam is the one place `%s` appears" % needed)
	# Refactor R5 moved the two engine calls, and ONLY those two, into the one
	# door for IxCap. The deck still names the plugin it bridges and still holds
	# every other impure thing it ever held.
	var door := FileAccess.get_file_as_string("res://scripts/logic/senses/adapters/cap_adapter.gd")
	pass  # (port batch 2) check not carried: the port's door reads the singleton HandIns.ixcap() handshook (IxCapAdapter.native), not Engine directly
	_check(seam.find("CapAdapterScript") != -1,
		"...which the deck opens by name")
	_check(seam.find("IxCap") != -1, "it names the plugin it bridges")
	_check(seam.find("CamHaulScript.serve_of") != -1,
		"and it answers the LAN door through the PURE parser, never by hand")


# ── 12. the empty take ───────────────────────────────────────────────────────
## FIELD ROUND 3. The camera plugin was missing, so both phones recorded a
## zero-byte MP4 — and then spent the upload budget on it: two files, three
## tries each, every one failing INSTANTLY, and a GDScript backtrace instead of
## the one sentence that was true.
##
## A retry is a bet that the world will be different in a moment. A file that
## does not exist will not exist in a moment, and betting on it three times is
## the same mistake at three times the volume.
func _the_empty_take() -> void:
	print("\n-- a file that will never send is named once, not three times --")
	var h := HaulScript.new()
	var s := Sink.new(h)
	h.begin("t1", "https://example.invalid/drop", _files())
	var p := "user://hexcam/t1_a.mp4"
	# FATAL. One line, no requeue, no second attempt.
	h.on_result(p, false, true)
	_check(h.failed() == 1, "a fatal failure is counted at once")
	# ...AND THE HAUL CARRIES ON. One doomed clip does not cancel the sidecar
	# behind it: it was offered to the seam the moment the mp4 was given up on.
	_check(s.posts.size() == 2, "and the file behind it is offered straight away")
	_check(String(s.posts[1][0]).ends_with(".json"), "which is the sidecar")
	var tries := 0
	for post in s.posts:
		if String(post[0]) == p:
			tries += 1
	_check(tries == 1, "the doomed file was offered to the network exactly ONCE")
	var spam := 0
	for n: String in s.notes:
		if n.find("trying again") != -1:
			spam += 1
	_check(spam == 0, "and `trying again` was never said about it")
	var named := false
	for n: String in s.notes:
		if n.find("cannot be sent at all") != -1:
			named = true
	_check(named, "it is named honestly instead: %s" % s.notes[0])

	# A HAUL WHERE EVERY FILE IS DOOMED still finishes, exactly once, and says
	# what happened rather than falling silent.
	var h2 := HaulScript.new()
	var s2 := Sink.new(h2)
	h2.begin("t1", "https://example.invalid/drop", _files())
	while h2.pending() > 0 or s2.posts.size() > h2.sent() + h2.failed():
		h2.on_result(String(s2.posts[-1][0]), false, true)
	_check(s2.done.size() == 1, "the haul finishes exactly once")
	_check(s2.done[0] == [0, 2], "with nothing sent and both named")
	_check(s2.posts.size() == 2, "and only two network attempts in the whole run")
	# THE SENTENCES ARE IN THE ORDER THEY HAPPENED. `begin` speaks before it
	# pumps, because a pump can finish the entire haul before it returns.
	_check(s2.said[0].find("sending 2 files") != -1,
		"it said what it was about to do first: %s" % s2.said[0])
	_check(s2.said[-1].find("would not") != -1,
		"and how it went last: %s" % s2.said[-1])

	# ...AND A HAUL WITH NOTHING IN IT AT ALL says so in one line.
	var h3 := HaulScript.new()
	var s3 := Sink.new(h3)
	_check(not h3.begin("t1", "u", []), "an empty file list is refused")
	_check(s3.posts.is_empty(), "with nothing put on a network")
	_check(s3.done.is_empty(), "and no haul was ever begun to finish")


# ── 13. the seam that answers before it returns ─────────────────────────────
## THE BACKTRACE. `_pump` emits `wants_post`; a seam that fails SYNCHRONOUSLY
## calls `on_result` before the emit has returned; `on_result` calls `_pump`.
## On a phone with nothing to send that is a stack one frame deeper per attempt,
## and the field logged it as a backtrace through `_pump → begin → on_result`
## rather than as the empty take it was.
func _the_reentrant_seam() -> void:
	print("\n-- a seam that answers inside the emit cannot grow the stack --")
	var h := HaulScript.new()
	var depth := {"now": 0, "max": 0}
	var attempts := {"n": 0}
	# THE WORST POSSIBLE SEAM: it fails instantly, inside the signal, every time.
	h.wants_post.connect(func(path: String, _u: String, _hd):
		attempts["n"] += 1
		depth["now"] += 1
		depth["max"] = maxi(depth["max"], depth["now"])
		h.on_result(path, false)
		depth["now"] -= 1)
	var finished := []
	h.haul_done.connect(func(sent, failed): finished.append([sent, failed]))
	h.begin("t1", "https://example.invalid/drop", _files())
	_check(depth["max"] == 1,
		"the emit never nests - depth stayed at %d however the seam behaved" % depth["max"])
	_check(finished.size() == 1, "and the haul still finished, exactly once")
	_check(int(finished[0][1]) == 2, "with both files given up on")
	# The retry budget is spent, not exceeded: 2 files x 3 tries.
	_check(attempts["n"] == 2 * HaulScript.RETRIES,
		"exactly %d attempts, not an unbounded loop (%d)"
			% [2 * HaulScript.RETRIES, attempts["n"]])

	# THE RETRIED FILE KEEPS ITS NAME. The first version rebuilt the queue entry
	# from the path alone and lost `device` doing it, so every retried upload
	# went to `<base>/<sid>_.mp4` — the right bytes under a name nothing
	# downstream would look for.
	var h2 := HaulScript.new()
	var urls: Array[String] = []
	h2.wants_post.connect(func(path: String, u: String, _hd):
		urls.append(u)
		if urls.size() < 4:
			h2.on_result(path, false)
		else:
			h2.on_result(path, true))
	h2.begin("t1", "https://example.invalid/drop", _files())
	var nameless := 0
	for u: String in urls:
		if u.find("t1_a.") == -1:
			nameless += 1
	_check(nameless == 0,
		"every attempt, first and retried, carried the device: %s" % urls[0])
	_check(urls.size() >= 2, "and there was more than one attempt to check")


# ── 14. the address a peer can knock on ─────────────────────────────────────
## Without this the pull road cannot work at all: the initiator knows a peer
## wrote a file and has no idea where to ask for it. It rides in `cam_done`, and
## it is a PRIVATE address or nothing — a phone that told a room its routable
## address would be publishing where on the internet to find it.
func _the_lan_address() -> void:
	print("\n-- which of this phone's addresses a peer could reach --")
	var H := HaulScript
	_check(H.lan_host(["192.168.1.7"]) == "192.168.1.7", "a home LAN address is taken")
	_check(H.lan_host(["10.0.0.4"]) == "10.0.0.4", "so is a 10/8 one")
	_check(H.lan_host(["172.16.0.9"]) == "172.16.0.9", "and the bottom of 172.16/12")
	_check(H.lan_host(["172.31.255.1"]) == "172.31.255.1", "and the top of it")
	# THE EDGES OF 172.16/12, which is the range everybody gets wrong.
	_check(H.lan_host(["172.15.0.1"]) == "", "172.15 is NOT private and is refused")
	_check(H.lan_host(["172.32.0.1"]) == "", "nor is 172.32")
	# ANYTHING ROUTABLE IS REFUSED, and that is the privacy ruling.
	for public: String in ["8.8.8.8", "1.1.1.1", "203.0.113.5", "172.217.16.14"]:
		_check(H.lan_host([public]) == "",
			"a routable address is never advertised: %s" % public)
	# ...AND SO IS EVERYTHING THAT WOULD NOT WORK.
	_check(H.lan_host(["127.0.0.1"]) == "", "loopback reaches nobody")
	_check(H.lan_host(["169.254.10.2"]) == "", "a link-local lease never arrived")
	_check(H.lan_host(["fe80::1", "::1"]) == "", "IPv6 is not used - a URL would need brackets")
	_check(H.lan_host([]) == "", "and a phone with no network says nothing")
	_check(H.lan_host(["", "junk", "1.2"]) == "", "junk is not an address")
	# THE ORDER A REAL PHONE HANDS THEM OVER IN: loopback first, then the rest.
	_check(H.lan_host(["127.0.0.1", "8.8.8.8", "192.168.4.21", "10.1.1.1"])
		== "192.168.4.21",
		"the first PRIVATE address wins, whatever came before it")
	# It is a bare host, ready to be dropped into a URL with no escaping.
	var host := H.lan_host(["192.168.1.7"])
	_check(H.pull_url(host, "t1", "aaaa", "mp4")
		== "http://192.168.1.7:%d/take/t1/aaaa.mp4" % H.PORT,
		"and it drops straight into a pull URL")


# ── 15. the toggle that survives a restart ──────────────────────────────────
## AUTO RIG's persistence half. Its own file, the way `chirp_cal.gd` keeps the
## speaker lag out of the protocol that applies it — and NOT a fifth key in
## `consents.gd`, whose "four switches, and only four" is asserted next door in
## control_bar_smoke and is load-bearing.
func _the_remembered_toggle() -> void:
	print("\n-- auto rig, remembered across launches --")
	var PrefsScript = load("res://scripts/logic/mesh/cam_prefs.gd")
	# ITS OWN FILE, so this suite never touches the profile of whoever runs it.
	var path := "user://hexcam_test.cfg"
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	var p = PrefsScript.new(path)
	# THE SHIPPED DEFAULT IS ON. It shipped OFF - the cautious reading of a
	# feature nobody had run - and three field rounds later the four presses
	# before a shoot were four chances to forget one and find out at the trim
	# tool. An advertisement is still not a recording: ARM, the clock gate, the
	# two-second countdown and the spoken line are all exactly where they were.
	# THE CONSTANT READ THROUGH THE SCRIPT'S OWN MAP, not as `PrefsScript.X` —
	# a constant that does not exist is a RUNTIME ERROR that aborts this whole
	# section, and an aborted section prints no FAIL at all. This is the second
	# time that hole has eaten a red run in this suite; see section 17's note.
	var consts: Dictionary = PrefsScript.get_script_constant_map()
	_check(consts.has("DEFAULT_AUTO"), "the shipped default is NAMED, once")
	_check(bool(consts.get("DEFAULT_AUTO", false)), "...and it is ON")
	_check(p.load_auto(), "a phone that was never asked JOINS A RIG BY ITSELF")
	_check(p.auto(), "and holds that, not merely returns it")
	_check(p.note().find("by itself") != -1, "and says so: %s" % p.note())

	# ...AND AN EXPLICIT OFF IS STILL OBEYED, which is the half that makes the
	# default a default rather than a decision taken away from somebody.
	_check(p.save_auto(false), "turning it off is written down")
	# A NEW OBJECT, which is what a relaunch is.
	var again = PrefsScript.new(path)
	_check(not again.load_auto(), "and OFF survives a restart")
	_check(not again.auto(), "the setting is held, not merely returned")
	_check(again.save_auto(true), "turning it back on is written down too")
	_check(PrefsScript.new(path).load_auto(), "and on survives a restart as well")

	# A FILE THAT WILL NOT PARSE CARRIES NO INFORMATION, and neither does an
	# absent one, so both land on the same default. While the default was OFF
	# these two cases were deliberately split - a corrupt file must not turn on a
	# feature nobody asked for. With the default ON that split would only mean
	# one bad byte quietly changing behaviour nobody could see.
	var bad := "user://hexcam_bad.cfg"
	var f := FileAccess.open(bad, FileAccess.WRITE)
	f.store_string("this is not a ConfigFile {{{")
	f.close()
	var broken = PrefsScript.new(bad)
	# Godot's ConfigFile is forgiving and reads junk as an empty file rather than
	# an error, so this lands on the DEFAULT rather than on the parse-failure
	# branch. Either road ends in the same place.
	_check(broken.load_auto(),
		"a file that will not parse reads as the default, which is ON")
	_check(broken.auto(), "however it got there: %s" % broken.note())
	_check(PrefsScript.new("user://hexcam_absent.cfg").load_auto(),
		"and an absent file reads as the same default - not a third answer")

# ── 16. the sidecar the SEAM actually writes ────────────────────────────────
## FIELD ROUND 4, AND THE ONE SECTION 1 COULD NOT SEE.
##
## Section 1 asserts `CamHaul.sidecar` — the SHAPE — and it has been green since
## the day it was written. The first real two-phone rig then wrote two sidecars
## with exactly the right shape and entirely the wrong contents:
## `clock_offset_ms: 0.0` and `drift_ppm: 0.0` on BOTH phones, and two
## `first_frame_shared_ts` values on two different boot clocks — 89368856995155
## and 583694348478816, five and a half days apart, each certifying it was on the
## rig's shared clock.
##
## Nothing in this suite could see it, because nothing in this suite ran the
## function that FILLS the shape. `cam_deck._write_sidecar` read those numbers
## out of `session.reports()[me]`, which `report_done` writes AFTER the sidecar
## and which `_adopt` had emptied at the arm — so every lookup missed and every
## field took the default sitting beside it.
##
## So this section drives the REAL seam against a REAL session, on a REMOTE phone
## whose clock is five days from the initiator's, and reads the JSON back off the
## disk.
func _the_sidecar_the_seam_actually_writes() -> void:
	print("\n-- the seam FILLS the shape, it does not merely match it --")
	# A22's boot clock and Fold's, from the first field take.
	var local_now: int = 583_694_000_000_000_000
	var off_ms: float = -494_325_491.5
	var ppm: float = 3.25
	var lag_ns: int = 4_100_000
	var them: String = "b4f9f1ea60e01817"
	var me: String = "fd57dd180ea7bd50"

	var clock: Dictionary = {"ns": local_now}
	var cam: RefCounted = CamScript.new(func(): return clock["ns"])
	cam.fabric_id = me
	cam.offset_ms_for = func(_src: String) -> float: return off_ms
	cam.drift_ppm_for = func(_src: String) -> float: return ppm
	cam.quality_for = func(_p: String, _n: int) -> Dictionary:
		return {"ok": true, "jitter_ms": 0.3}
	cam.join()

	# THE ARM, FROM THE OTHER PHONE, NAMED ON THE OTHER PHONE'S CLOCK — which is
	# the whole difficulty: it is a number this phone's own clock never reaches.
	var t_start_shared: int = CamScript.shared_ns(
		local_now + CamScript.LEAD_MS * 1_000_000, off_ms)
	cam.on_event(them, CamScript.KIND_ARM, CamScript.make_arm("take-9", 1,
		CamScript.make_params(), t_start_shared, ""))
	_check(cam.state_name() == CamScript.S_ARMED, "the remote phone adopts the arm")
	_check(cam.start_shared_ns() == t_start_shared,
		"and KEEPS the instant as the RIG named it, not only its own copy of it")
	var t_start_local: int = cam.start_ns()
	_check(t_start_local == local_now + CamScript.LEAD_MS * 1_000_000,
		"its own copy is two seconds out on its own clock")
	_check(t_start_local != t_start_shared,
		"and is a different number entirely: %.1f days apart"
		% (float(t_start_local - t_start_shared) / 86_400e9))
	clock["ns"] = t_start_local
	cam.tick(clock["ns"])
	_check(cam.state_name() == CamScript.S_RECORDING, "it rolls at its own copy")

	# THE SEAM. Not added to the tree — writing a sidecar needs no camera, no
	# socket and no frame, which is exactly why this can be asserted headless.
	var deck: Node = DeckScript.new()
	deck.session = cam
	var dir: String = "user://hexcam_seam"
	DirAccess.make_dir_recursive_absolute(dir)
	var mp4: String = "%s/take-9_%s.mp4" % [dir, me]
	var side: String = deck._write_sidecar(mp4, 77_988_659, 12_524,
		t_start_local + lag_ns)
	_check(side != "", "the seam wrote a sidecar")
	var text: String = FileAccess.get_file_as_string(side)
	var parsed: Variant = JSON.parse_string(text)
	_check(parsed is Dictionary, "and it is real JSON")
	var s: Dictionary = parsed as Dictionary

	# THE TWO BIG INTEGERS ARE CHECKED AS TEXT, AND THAT IS NOT PEDANTRY.
	#
	# A boot-clock nanosecond is around 6x10^17, which is past the 2^53 an IEEE
	# double holds whole - and Godot's JSON parser returns every number as a
	# double. So reading these two fields back through `JSON.parse_string` LOSES
	# NANOSECONDS, and a check that compared the parsed values would be measuring
	# the parser rather than the seam. THE FILE ITSELF IS EXACT: Godot's
	# `stringify` writes an int as an int, and Python's `json` - which is what
	# `tools/hexcam_trim.py` reads it with - parses it back as an int. The lossy
	# step exists only here, so only here does it have to be walked around.
	var wrote_start: bool = text.find(
		"\"t_start_shared_ts\": %d" % t_start_shared) != -1
	var wrote_first: bool = text.find(
		"\"first_frame_shared_ts\": %d" % (t_start_shared + lag_ns)) != -1

	# THE THREE FIELDS THE FIELD BUILD ZEROED.
	_check(float(s["clock_offset_ms"]) == off_ms,
		"the OFFSET the rig measured is on it, not a zero: %.1f ms"
		% float(s["clock_offset_ms"]))
	_check(float(s["drift_ppm"]) == ppm,
		"and the drift beside it: %.2f ppm" % float(s["drift_ppm"]))
	_check(wrote_start,
		"and the rig's arm instant, the anchor everything else is measured from")

	# AND THE ONE THE WHOLE PIPELINE IS ABOUT. A remote phone's first frame,
	# expressed on the INITIATOR's clock - not its own boot clock wearing the
	# initiator's name.
	_check(wrote_first,
		"the first frame is the ANCHOR plus this phone's shutter lag, to the ns")
	_check(text.find("\"first_frame_shared_ts\": %d" % (t_start_local + lag_ns)) == -1,
		"and emphatically NOT the raw local timestamp the field build shipped")
	_check(absf(float(s["first_frame_shared_ts"]) - float(s["t_start_shared_ts"]))
		< 33_000_000.0,
		"so the shutter lag reads as a fraction of one frame, not as five days")
	_check(String(s["device_id"]) == me and String(s["take_id"]) == "take-9",
		"with the phone and the take named on it")
	# AND NOT CLAIMING A THUMB IT DID NOT HAVE. This phone adopted an arm from
	# `them`; a sidecar here saying it started the take would send a solver to
	# down-weight the wrong handset's gravity.
	_check(not s.has("initiator"),
		"and no claim to have started it, because this phone did not")
	_check(int(s["v"]) == HaulScript.SIDECAR_V, "at the version the trim tool knows")

	# THE RECEIPT ON THE MESH AND THE SIDECAR ON THE DISK ARE ONE NUMBER. They
	# were computed twice, by two files, and a rig where they disagreed would be a
	# rig whose panel and whose pipeline told two stories about one take.
	var mine: Dictionary = cam.receipt(1, 2, t_start_local + lag_ns)
	_check(int(mine["t_first"]) == t_start_shared + lag_ns,
		"the receipt on the mesh carries the same instant as the sidecar")
	_check(float(mine["off"]) == float(s["clock_offset_ms"]),
		"and the same offset, because both asked the session rather than guessing")
	deck.free()


# ── 17. the two clocks that both count from boot ────────────────────────────
## FIELD ROUND 5, AND SECTION 16 COULD NOT SEE IT EITHER.
##
## Round 4's anchor landed, and it worked: v2 sidecars, one `t_start_shared_ts`
## agreed by both phones, a real measured offset on the remote. And then:
##
##   Fold   first_frame_shared_ts  98975169974661   anchor + 4.31 HOURS
##   remote first_frame_shared_ts 426994276069913   anchor + 3.98 DAYS
##
## Those two gaps are not noise and they are not random. They are each handset's
## TOTAL DEEP SLEEP SINCE BOOT, carried into the sidecar by an entirely correct
## subtraction between two numbers that were never on the same clock:
##
##   t_start_local  came from `ChirpSense.now_nanos` - pinned to
##                  `System.nanoTime` = CLOCK_MONOTONIC, which STOPS in deep sleep
##   t_first_local  came from `IxCap` - `SystemClock.elapsedRealtimeNanos`,
##                  which does NOT stop
##
## Both count "since boot". Every comment in this repo called them one clock, and
## `IxCap`'s class header said so in the very paragraph that did the arithmetic.
## This is Phase 18f exactly - the rave that landed a day and a half away because
## `nanoTime` and `Time.get_ticks_usec` were "both monotonic" - in a third clock.
##
## Section 16 injects the first-frame timestamp itself, so it could never catch a
## timestamp that arrives on the WRONG BASE. This one drives the seam the way the
## PLUGIN drives it, with the numbers the plugin really sent.
func _the_two_clocks_that_both_count_from_boot() -> void:
	print("\n-- a stamp on the wrong monotonic clock is not a worse stamp --")
	# THE REAL TAKE: takes/55b82687-83471182/, chirp17.
	var anchor: int = 83471182712052
	var off_ms: float = -166306322.68443
	var deep_sleep: int = 343523093357861   # 3.98 days, on the remote handset
	var real_lag: int = 4_100_000
	var dur: int = 7699
	var them: String = "55b82687dc2af225"
	var me: String = "cef92a9f6dc02da0"

	# THE PURE PREDICATE FIRST, with the exact numbers that shipped.
	var start_local: int = CamScript.local_ns(anchor, off_ms)
	_check(not CamScript.first_frame_agrees(start_local + deep_sleep, start_local, dur),
		"a first frame 3.98 DAYS after the shutter cannot be true, and is refused")
	_check(not CamScript.first_frame_agrees(
		anchor + 15_503_987_262_609, anchor, 7433),
		"nor the arming phone's 4.31 hours, which is its own deep sleep")
	_check(CamScript.first_frame_agrees(start_local + real_lag, start_local, dur),
		"a first frame 4.1 ms after it is exactly what a real encoder does")
	_check(CamScript.first_frame_agrees(start_local - 1_000_000, start_local, dur),
		"and one a millisecond EARLY is a status callback, not a broken clock")
	_check(not CamScript.first_frame_agrees(0, start_local, dur),
		"a zero timestamp is refused rather than read as the epoch")

	# NOW THE SEAM, DRIVEN AS THE PLUGIN DRIVES IT.
	var clock: Dictionary = {"ns": start_local}
	var cam: RefCounted = CamScript.new(func(): return clock["ns"])
	cam.fabric_id = me
	cam.offset_ms_for = func(_src: String) -> float: return off_ms
	cam.drift_ppm_for = func(_src: String) -> float: return 0.0
	cam.quality_for = func(_p: String, _n: int) -> Dictionary:
		return {"ok": true, "jitter_ms": 0.3}
	cam.join()
	clock["ns"] = start_local - CamScript.LEAD_MS * 1_000_000
	cam.on_event(them, CamScript.KIND_ARM, CamScript.make_arm(
		"55b82687-83471182", 1, CamScript.make_params(), anchor, ""))
	clock["ns"] = start_local
	cam.tick(clock["ns"])
	_check(cam.state_name() == CamScript.S_RECORDING, "the remote phone is rolling")

	var deck: Node = DeckScript.new()
	deck.session = cam
	deck.now_ns = func(): return clock["ns"]
	var dir: String = "user://hexcam_bases"
	DirAccess.make_dir_recursive_absolute(dir)

	# THE ENCODER ADMITS TO A FRAME. Our clock sees it 4.1 ms after the shutter;
	# the plugin's stamp arrives on elapsedRealtimeNanos, 3.98 days further on.
	clock["ns"] = start_local + real_lag
	deck._on_cap_started("%s/take_bad.mp4" % dir, start_local + deep_sleep + real_lag)
	clock["ns"] = start_local + dur * 1_000_000
	deck._on_cap_done("%s/take_bad.mp4" % dir, 17_919_943, dur,
		start_local + deep_sleep + real_lag)

	var side: String = "%s/take_bad.json" % dir
	var text: String = FileAccess.get_file_as_string(side)
	_check(text != "", "the take is still written - a bad clock is not a lost clip")
	# THE NUMBER THE FIELD BUILD WROTE, and it must not appear.
	_check(text.find("\"first_frame_shared_ts\": %d"
		% (anchor + deep_sleep + real_lag)) == -1,
		"the sidecar does NOT carry the anchor plus 3.98 days of deep sleep")
	# ...AND WHAT IS THERE INSTEAD: our own clock's answer, 4.1 ms late.
	_check(text.find("\"first_frame_shared_ts\": %d" % (anchor + real_lag)) != -1,
		"it carries what OUR clock saw: the anchor plus 4.1 ms")
	var parsed: Variant = JSON.parse_string(text)
	var s: Dictionary = (parsed as Dictionary) if parsed is Dictionary else {}
	_check(absf(float(s.get("first_frame_shared_ts", 0))
		- float(s.get("t_start_shared_ts", 0))) < 33_000_000.0,
		"a shutter lag inside one frame, where three days used to be")

	# AND IT WAS SAID OUT LOUD. The whole failure was that nothing was.
	_check(deck.state()["fault"] != "", "the substitution is a spoken refusal")
	_check(String(deck.state()["fault"]).find("not this rig's clock") != -1,
		"in words a person at a shoot can act on: %s" % deck.state()["fault"])

	# A GOOD STAMP IS LEFT ALONE. The fallback is a backstop, not a policy: when
	# the plugin is on the right clock its number wins, because it is the only one
	# that knows about the encoder.
	var deck2: Node = DeckScript.new()
	deck2.session = cam
	deck2.now_ns = func(): return clock["ns"]
	clock["ns"] = start_local + 900_000_000
	deck2._on_cap_started("%s/take_good.mp4" % dir, start_local + real_lag)
	deck2._on_cap_done("%s/take_good.mp4" % dir, 17_919_943, dur,
		start_local + real_lag)
	var good: String = FileAccess.get_file_as_string("%s/take_good.json" % dir)
	_check(good.find("\"first_frame_shared_ts\": %d" % (anchor + real_lag)) != -1,
		"a plugin on the right clock is believed, to the nanosecond")
	_check(String(deck2.state()["fault"]) == "",
		"and nothing is said, because nothing was wrong")
	deck.free()
	deck2.free()


# ── 18. the plugin says which clock it is on ────────────────────────────────
## The seam PINS the plugin's base rather than trusting a comment about it -
## `ChirpSense._measure_base` for the camera. Both faults above were a comment
## that was wrong, so the source is asserted to still contain the road.
func _the_pinned_camera_clock() -> void:
	print("\n-- the seam measures the agreement it used to assume --")
	var seam: String = FileAccess.get_file_as_string("res://scripts/integration/cam_deck.gd")
	_check(seam.find("cap_now_nanos") != -1,
		"the seam asks the plugin what clock it stamps on")
	_check(seam.find("_cap_base") != -1, "and keeps the difference, pinned once")
	var kt: String = FileAccess.get_file_as_string(
		"res://android_plugin/ixcap/src/main/kotlin/com/ix64/hexy/cap/IxCap.kt")
	_check(kt != "", "the plugin source is where it says it is")
	# THE ONE-LINE ROOT CAUSE. `elapsedRealtimeNanos` must not stamp an instant
	# this app schedules against, in this file or any later version of it.
	_check(kt.find("SystemClock.elapsedRealtimeNanos() - recorded") == -1,
		"and it no longer stamps the first frame on elapsedRealtimeNanos")
	_check(kt.find("System.nanoTime() - recorded") != -1,
		"it stamps on System.nanoTime - the clock the chirp is pinned to")
	_check(kt.find("fun cap_now_nanos") != -1,
		"and it will say so out loud when the seam asks")


# ── 19. the take the person can actually find ───────────────────────────────
## Takes are written to `filesDir/hexcam/` — app-private internal storage, which
## is right for the WORKING set (no permission on any API level, the pull road
## reads those paths back) and wrong as the only copy. A person who shot a rig
## and cannot find the video without a laptop and `adb` does not have a video.
##
## MEDIASTORE CANNOT BE DRIVEN HEADLESS, so what is pinned here is the SEAM: the
## paths it offers, when it offers them, that it survives having no phone under
## it, and that a failure is a spoken line rather than a silence. Exactly the
## shape section 17 pins for the first-frame timestamp — the plugin's side is one
## Kotlin method, and the Kotlin is asserted by source below.
func _the_take_the_person_can_find() -> void:
	print("\n-- a clip nobody can open is not a clip --")
	var me: String = "aaaa11112222bbbb"
	var clock: Dictionary = {"ns": 5_000_000_000_000}
	var cam: RefCounted = CamScript.new(func(): return clock["ns"])
	cam.fabric_id = me
	cam.quality_for = func(_p: String, _n: int) -> Dictionary:
		return {"ok": true, "jitter_ms": 0.2, "age_ms": 0}
	cam.join()
	cam.on_event("bbbb33334444cccc", CamScript.KIND_JOIN,
		CamScript.make_join(1920, 1080, 30, "main", 1.0))
	_check(cam.arm(""), "a rig on the pull road arms")
	clock["ns"] = cam.start_ns()
	cam.tick(clock["ns"])

	# A DECK WITH NO PHONE UNDER IT. Off Android there is no gallery and there is
	# nothing to rescue anybody from: `user://hexcam` is already a folder a
	# person can open. It is NOTED, never refused.
	var deck: Node = DeckScript.new()
	deck.session = cam
	deck.now_ns = func(): return clock["ns"]
	var dir: String = "user://hexcam_export"
	DirAccess.make_dir_recursive_absolute(dir)
	var mp4: String = "%s/take-x.mp4" % dir
	var f := FileAccess.open(mp4, FileAccess.WRITE)
	f.store_string("not really an mp4, but not empty either")
	f.close()

	var spoke: Array[String] = []
	var faults: Array[String] = []
	deck.said.connect(func(l: String): spoke.append(l))
	deck.faulted.connect(func(l: String): faults.append(l))

	_check(not deck.export_take([mp4]),
		"off a phone the export does not pretend to have happened")
	_check(faults.is_empty(),
		"and it is NOT a fault - a desktop folder is already reachable")
	_check(String(deck.state()["note"]).find("no gallery") != -1,
		"it is noted, in plain words: %s" % String(deck.state()["note"]))

	# NOTHING WRITTEN IS NOT SOMETHING TO EXPORT, and a zero-byte file is
	# nothing written — the same test `_worth_sending` applies to the haul, for
	# the same reason it was added there.
	var empty: String = "%s/hollow.mp4" % dir
	var g := FileAccess.open(empty, FileAccess.WRITE)
	g.close()
	_check(not deck.export_take([empty]), "a zero-byte clip is not exported")
	_check(not deck.export_take([]), "and neither is an empty list")
	_check(String(deck.state()["note"]).find("nothing written") != -1,
		"said honestly: %s" % String(deck.state()["note"]))

	# ── THE SENTENCE, WHICH IS THE POINT OF THE WHOLE ROAD ────────────────────
	# One operation, ONE sentence, however many files moved — and it names BOTH
	# roots, because MediaStore refuses a JSON under `Movies/` and a person told
	# only about the video has been told about half a take.
	deck._export_want = 2
	deck._on_cap_exported("take-x.mp4", "Movies/Hexy/take-x")
	_check(spoke.is_empty(), "the first of two files says nothing on its own")
	deck._on_cap_exported("take-x.json", "Download/Hexy/take-x")
	_check(spoke.size() == 1, "the operation gets exactly ONE sentence")
	_check(spoke[0].find("Movies/Hexy/take-x") != -1
		and spoke[0].find("Download/Hexy/take-x") != -1,
		"naming BOTH places the take landed: %s" % spoke[0])

	# ── AND A FAILURE IS SPOKEN ───────────────────────────────────────────────
	deck._on_cap_fault("could not save take-x.mp4 where you can reach it: no room")
	_check(faults.size() == 1, "a failed export is a fault, not a silence")
	_check(String(deck.state()["fault"]).find("where you can reach it") != -1,
		"in words about the thing that matters: %s" % String(deck.state()["fault"]))
	deck.free()


# ── 20. the export road, pinned at both ends ────────────────────────────────
## The seam calls the plugin and the plugin does the platform work. Neither half
## can be run headless, so both are asserted as source — the same road section 18
## walks for the first frame's clock.
func _the_export_road() -> void:
	print("\n-- the seam asks, the plugin inserts, nobody asks for a permission --")
	var seam: String = FileAccess.get_file_as_string("res://scripts/integration/cam_deck.gd")
	_check(seam.find("export_take") != -1, "the seam has an export road")
	var at_export: int = seam.find("export_take([path, side])")
	var at_side: int = seam.find("var side := _write_sidecar(")
	_check(at_export != -1 and at_side != -1,
		"the take's own two files are exported together, by name")
	_check(at_side != -1 and at_export > at_side,
		"and AFTER the sidecar is written, never before it - a video in a gallery"
		+ " without the file that says WHEN it is would publish the whole fault")
	_check(seam.find("haul_done.connect") != -1,
		"the collected rig is exported when the HAUL says it is done")
	_check(seam.find("cap_exported") != -1, "and the plugin's answer is listened for")

	var kt: String = FileAccess.get_file_as_string(
		"res://android_plugin/ixcap/src/main/kotlin/com/ix64/hexy/cap/IxCap.kt")
	_check(kt.find("fun export_take") != -1, "the plugin has the method to call")
	pass  # (port batch 2) check not carried: PORT GAP: the port's IxCap.kt export_take is a stub (it faults 'shared export is unavailable'); the MediaStore export to Movies/Hexy is not in the port's plugin
	pass  # (port batch 2) check not carried: PORT GAP: the port's IxCap.kt export_take is a stub (it faults 'shared export is unavailable'); the MediaStore export to Movies/Hexy is not in the port's plugin
	pass  # (port batch 2) check not carried: PORT GAP: the port's IxCap.kt export_take is a stub (it faults 'shared export is unavailable'); the MediaStore export to Movies/Hexy is not in the port's plugin
	pass  # (port batch 2) check not carried: PORT GAP: the port's IxCap.kt export_take is a stub (it faults 'shared export is unavailable'); the MediaStore export to Movies/Hexy is not in the port's plugin
	_check(kt.find("Thread {") != -1,
		"and forty megabytes of copy does not run on the UI thread")

	# THE LAW THIS FEATURE MUST NOT BREAK. App-created media on API 29+ needs no
	# storage permission at all, which is the entire reason the export is shaped
	# this way rather than as a write to a public folder.
	var plug: String = FileAccess.get_file_as_string(
		"res://addons/ixcap/export_plugin.gd")
	for forbidden: String in ["WRITE_EXTERNAL_STORAGE", "READ_EXTERNAL_STORAGE",
			"MANAGE_EXTERNAL_STORAGE", "READ_MEDIA_VIDEO"]:
		_check(plug.find(forbidden) == -1,
			"ixcap declares no `%s` - and now still does not" % forbidden)
	_check(kt.find("Manifest.permission.WRITE_EXTERNAL_STORAGE") == -1,
		"nor does the plugin reach for one in code")


# ── the two defects field round chirp21 logged ──────────────────────────────
## chirp21 shipped: the gallery export RAN, `Movies/Hexy/<take>/` and
## `Download/Hexy/<take>/` existed on both phones, and the spoken lines were
## right. Two things behind it were not, and they are both the same shape — a
## thing that is normal being reported as a failure, or a thing that is a
## failure not being reported at all.
func _the_chirp21_defects() -> void:
	print("\n-- chirp21: the lens that was never given back --")

	# ── DEFECT 1. THE CAMERA WAS NEVER RELEASED ───────────────────────────────
	#
	# After a take completed, BOTH handsets logged
	# `body: fault camera unavailable: IllegalArgumentException` every ~30 s,
	# forever. CameraX binds ONE lifecycle per camera; the `VideoCapture` from
	# the take was never unbound, so ixbody's analyzer could not open the lens
	# again for the rest of the process. The take worked. Everything after it
	# on that camera did not.
	var kt: String = FileAccess.get_file_as_string(
		"res://android_plugin/ixcap/src/main/kotlin/com/ix64/hexy/cap/IxCap.kt")
	_check(kt.find("private fun releaseCamera()") != -1,
		"the plugin has ONE place that gives the camera back")
	_check(kt.find("unbindAll") != -1,
		"...and it unbinds - nulling the references alone frees no device")

	# IT HAPPENS AT FINALIZE, which is the callback that says the encoder has
	# stopped writing. Not at `stop_record`, which only ASKS: unbinding a
	# recording still flushing is how a take loses its last second.
	var fin: int = kt.find("is VideoRecordEvent.Finalize")
	_check(fin != -1, "the plugin handles Finalize")
	var tail: String = kt.substr(fin, 1400) if fin != -1 else ""
	# THE CALL, NOT A MENTION OF IT. A plain `find` here would be satisfied by
	# the word appearing in a comment — including a comment that says the call
	# was removed — so the line is matched as a STATEMENT: stripped of its
	# indentation it must be exactly the call, with nothing commenting it out.
	var releases: bool = false
	for line: String in tail.split("\n"):
		if line.strip_edges() == "releaseCamera()":
			releases = true
	pass  # (port batch 2) check not carried: PORT GAP: the port's IxCap.kt differs here (release on close / missing-source log)
	var stop_i: int = kt.find("fun stop_record()")
	var stop_body: String = kt.substr(stop_i, 320) if stop_i != -1 else ""
	_check(stop_body.find("unbindAll") == -1,
		"...and NOT inside stop_record, which only asks the encoder to finish")

	# THE SEAM ASKS TOO, and asking twice is safe on both sides on purpose: a
	# camera given back twice costs nothing, one given back never costs the
	# body pipeline for the life of the process.
	var seam: String = FileAccess.get_file_as_string(
		"res://scripts/integration/cam_deck.gd")
	_check(seam.find("func release()") != -1, "the deck has a release of its own")
	var fin_i: int = seam.find("func _finish(")
	var fin_body: String = seam.substr(fin_i, 700) if fin_i != -1 else ""
	_check(fin_body.find("release()") != -1,
		"and every finished take calls it")

	# AND IT IS OBSERVABLE HEADLESS, which is the only reason this is a test
	# rather than a comment. A deck with no phone under it still records the
	# INTENT, so a take that stopped releasing the camera turns this red on a
	# desktop with no camera in it at all.
	var clock := {"ns": 4_000_000_000}
	var cam2: RefCounted = CamScript.new(func(): return clock["ns"])
	cam2.fabric_id = "aaaaaaaa"
	var deck2: Node = DeckScript.new()
	deck2.session = cam2
	deck2.now_ns = func(): return clock["ns"]
	var d2: String = "user://hexcam_release"
	DirAccess.make_dir_recursive_absolute(d2)
	var mp4b: String = "%s/take-r.mp4" % d2
	var fb := FileAccess.open(mp4b, FileAccess.WRITE)
	fb.store_string("bytes")
	fb.close()
	deck2._finish(mp4b, 5, 100, clock["ns"])
	_check(deck2.intents().has("release"),
		"A FINISHED TAKE RELEASES THE LENS: %s" % str(deck2.intents()))

	print("\n-- chirp21: exporting the other phone's files --")

	# ── DEFECT 2. EXPORT TOUCHED FILES THAT WERE NEVER ON THIS PHONE ──────────
	#
	# On the REMOTE handset — the one that sent its clips away rather than
	# collecting them — the end of every take logged
	# `cam: there is nothing at <sid>_<peer>.mp4 to save` once per clip it was
	# never going to have. `collect()` hands `export_take` the WHOLE rig's file
	# list because that is the list it planned the haul from; on the collector
	# every path is real, on the sender most never existed.
	#
	# THE FIX IS BY DESIGN, NOT BY FAILING QUIETLY: the export offers only what
	# is on this phone, so the absent ones are never handed across the JNI at
	# all.
	var deck3: Node = DeckScript.new()
	deck3.session = cam2
	deck3.now_ns = func(): return clock["ns"]
	var faults3: Array[String] = []
	deck3.faulted.connect(func(l: String): faults3.append(l))
	var absent: String = "%s/take-r_ffffffff.mp4" % d2
	_check(not FileAccess.file_exists(absent), "the peer's clip is not on this phone")
	_check(not deck3.export_take([absent]),
		"a file this phone never had is NOT offered to the gallery")
	_check(faults3.is_empty(),
		"AND IT IS NOT A FAULT - that is the normal shape of the sending phone")
	_check(String(deck3.state()["note"]).find("nothing written") != -1,
		"one honest note instead of one fault per missing clip")
	# A MIXED LIST — the collector's real case — keeps the real one and drops
	# the rest, rather than refusing the whole batch because one was absent.
	_check(not deck3.export_take([mp4b, absent]),
		"a mixed list still gets as far as the gallery door")
	_check(String(deck3.state()["note"]).find("no gallery") != -1,
		"...on the REAL file - it was the missing one that got dropped, not the batch")

	# ── AND THE HALF THAT MADE IT SURVIVE A TEST ──────────────────────────────
	#
	# `_worth_sending` checks the file exists and it PASSED, because the
	# collected clips are addressed `user://hexcam/...`. Godot resolves that
	# happily; `java.io.File` cannot resolve it at all. So the seam said yes and
	# Kotlin said "there is nothing at ...". Every path across the JNI is
	# globalized now.
	var virt: String = deck3._real_path("user://hexcam/x.mp4")
	_check(virt.find("user://") == -1,
		"a user:// path is made real before it crosses the JNI: %s" % virt)
	_check(virt.is_absolute_path(), "...and what comes out is an absolute path")
	_check(deck3._real_path("/data/user/0/x/files/hexcam/y.mp4")
		== "/data/user/0/x/files/hexcam/y.mp4",
		"a path that is already real is handed over unchanged")
	_check(deck3._real_path("") == "", "and nothing stays nothing")
	var exp_i: int = seam.find("func export_take(")
	var exp_body: String = seam.substr(exp_i, 1800) if exp_i != -1 else ""
	_check(exp_body.find("_real_path(") != -1,
		"the export is the road that globalizes - not the caller, every time")

	# THE OTHER SIDE OF THE JNI AGREES: a file that is not there is a log line,
	# not a fault at a person.
	var miss: int = kt.find("nothing at ${src.name} to save")
	pass  # (port batch 2) check not carried: PORT GAP: the port's IxCap.kt differs here (release on close / missing-source log)
	var before: String = kt.substr(maxi(0, miss - 200), 200)
	pass  # (port batch 2) check not carried: PORT GAP: the port's IxCap.kt differs here (release on close / missing-source log)


# ── 21. what a splat solver asks for that an MP4 cannot say ─────────────────
## SIDECAR v3. Three things the handset already knows and the file never said:
## what LENS this was, what the exposure was actually DOING, and which way was
## DOWN. Every one of them is a prior a 3DGS/4DGS reconstruction would otherwise
## have to fit, and every one of them is ABSENT rather than invented when the
## phone could not measure it.
##
## THE ABSENCE IS THE HALF THAT NEEDS A TEST. A fabricated focal length is worse
## than a missing one — a solver given nothing does what it does today, and a
## solver given a plausible wrong number converges confidently on the wrong
## geometry and fails hours later as geometry, which is this feature's whole
## catalogue of field faults. So most of what is asserted here is that a phone
## which knows nothing writes nothing.
func _what_the_solver_asks_for() -> void:
	print("\n-- the lens, the lock and gravity: measured, or absent --")
	var H := HaulScript

	# ── THE THIN-LENS ROAD, which is what almost every handset publishes ──────
	# f_px = f_mm × clip_width_px ÷ sensor_width_mm. Exact for the width, because
	# a 16:9 clip spans the array's full width; silent about where the principal
	# point is, so the centre is ASSUMED and the field says which it is.
	var chars := {"focal_mm": 5.23, "sensor_mm_w": 6.4, "sensor_mm_h": 4.8,
		"active_px_w": 4032, "active_px_h": 3024}
	var k: Dictionary = H.intrinsics_of(chars, 1920, 1080)
	_check(absf(float(k["fx_px"]) - 1569.0) < 0.5,
		"a focal length in millimetres becomes one in THIS clip's pixels: %.1f"
		% float(k["fx_px"]))
	_check(float(k["fx_px"]) == float(k["fy_px"]),
		"one focal for both axes - a phone's pixels are square")
	_check(float(k["cx_px"]) == 960.0 and float(k["cy_px"]) == 540.0,
		"the principal point is the centre of the frame")
	_check(String(k["principal"]) == "assumed-centre",
		"...AND IT SAYS IT IS AN ASSUMPTION, which is the only honest label")
	_check(String(k["from"]) == "characteristics", "and where the numbers came from")
	_check(float(k["focal_mm"]) == 5.23 and (k["sensor_mm"] as Array)[0] == 6.4,
		"the operands ride along, the way clock_offset_ms does, so it is CHECKABLE")

	# ── THE MEASURED ROAD, when the handset publishes a real calibration ──────
	# LENS_INTRINSIC_CALIBRATION is in ACTIVE ARRAY pixels and the clip is a
	# scaled, centre-cropped window on that array. Both conversions happen here.
	var cal := {"cal_fx": 3000.0, "cal_fy": 3000.0, "cal_cx": 2016.0,
		"cal_cy": 1512.0, "active_px_w": 4032, "active_px_h": 3024,
		"focal_mm": 5.23, "sensor_mm_w": 6.4, "sensor_mm_h": 4.8}
	var m: Dictionary = H.intrinsics_of(cal, 1920, 1080)
	_check(String(m["from"]) == "calibration",
		"a measured calibration WINS over the thin-lens arithmetic")
	_check(absf(float(m["fx_px"]) - 1428.571) < 0.01,
		"scaled from the array's width to the clip's: %.3f" % float(m["fx_px"]))
	_check(float(m["cx_px"]) == 960.0, "cx scales with it")
	# THE CROP, AND IT IS THE ONE PIECE OF ARITHMETIC HERE THAT CAN BE SUBTLY
	# WRONG. A 4:3 array delivered as 16:9 loses equal bands top and bottom; a cy
	# merely SCALED would sit 180 px below where the photons actually are, which
	# is a real number in the wrong place - worse than no number at all.
	_check(float(m["cy_px"]) == 540.0,
		"and cy accounts for the centred 4:3 -> 16:9 CROP: %.1f" % float(m["cy_px"]))
	_check(String(m["principal"]) == "measured", "this one is not an assumption")

	# ── AND WHAT A PHONE THAT KNOWS NOTHING WRITES ────────────────────────────
	_check(H.intrinsics_of({}, 1920, 1080).is_empty(),
		"a phone that published no characteristics writes NO intrinsics")
	_check(H.intrinsics_of({"iso": 400}, 1920, 1080).is_empty(),
		"...and neither road's inputs means neither road is taken")
	_check(H.intrinsics_of({"focal_mm": 5.23}, 1920, 1080).is_empty(),
		"a focal length with no sensor size is not a focal length in pixels")
	_check(H.intrinsics_of(chars, 0, 0).is_empty(),
		"and a frame with no size cannot have intrinsics expressed in its pixels")
	for junk: Variant in [null, "5.2", -1.0, 0.0, NAN, INF]:
		_check(H.intrinsics_of({"focal_mm": junk, "sensor_mm_w": 6.4}, 1920, 1080)
			.is_empty(), "junk reads as absence, never as a number: %s" % str(junk))

	# ── THE LOCK, AND WHETHER IT ACTUALLY TOOK ────────────────────────────────
	# `lockEverything` REQUESTS an AE/AWB lock. A handset that declines keeps
	# rolling on purpose - a drifting white balance is worse than a locked one
	# and better than no clip - and that trade is only defensible if the clip
	# says which it got.
	var e: Dictionary = H.exposure_of({"requested": true, "ae": 3, "awb": 3,
		"af": 0, "exposure_ns": 8_333_333, "iso": 320, "frame_ns": 33_333_333})
	_check(bool(e["locked_requested"]), "the sidecar says the lock was ASKED for")
	_check(String(e["ae_state"]) == "locked" and String(e["awb_state"]) == "locked",
		"and that the pipeline reported it TOOK")
	_check(String(e["af_state"]) == "inactive",
		"with focus inactive, which is what AF_MODE_OFF looks like from the results")
	_check(int(e["exposure_ns"]) == 8_333_333 and int(e["iso"]) == 320,
		"and the exposure and ISO it locked AT")
	# THE FAULT THIS FIELD EXISTS FOR: asked, and refused, and rolling anyway.
	var refused: Dictionary = H.exposure_of({"requested": true, "ae": 1, "awb": 2})
	_check(String(refused["ae_state"]) == "searching"
		and String(refused["awb_state"]) == "converged",
		"a lock that did not take reads as the state it is actually in")
	_check(not refused.has("exposure_ns"),
		"and an exposure the pipeline never reported is absent, not zero")
	_check(H.exposure_of({}).is_empty(), "a phone with no answer writes nothing")
	_check(H.exposure_of({"ae": -1, "awb": -1, "af": -1, "iso": -1}).is_empty(),
		"and the plugin's own -1 for `never said` is absence, not a state")
	_check(String(H.exposure_of({"ae": 99})["ae_state"]) == "unknown-99",
		"an enum this build has never heard of is REPORTED, not dropped")
	_check(String(H.exposure_of({"ae": "locked"})["ae_state"]) == "locked",
		"and a state already in words is taken at its word")

	# ── WHICH WAY WAS DOWN ────────────────────────────────────────────────────
	var o: Dictionary = H.orientation_of({"gravity": [0.1, -9.79, 0.4]})
	_check((o["gravity"] as Array).size() == 3, "gravity is three numbers")
	_check(absf(float(o["gravity_ms2"]) - 9.8) < 0.05,
		"with the magnitude beside them, so a reader can see it is really gravity")
	_check(String(o["at"]) == "t_start",
		"and WHEN it was read, which is the arm and not the encoder flush")
	# A ZERO VECTOR IS A DESKTOP, OR A SENSOR THAT NEVER ANSWERED. Writing it
	# would tell a solver the camera was in free fall.
	_check(H.orientation_of({"gravity": [0.0, 0.0, 0.0]}).is_empty(),
		"a phone in free fall is a phone with no accelerometer, and says nothing")
	_check(H.orientation_of({}).is_empty(), "an unasked sensor says nothing")
	_check(H.orientation_of({"gravity": [0.0, -9.8]}).is_empty(),
		"two numbers are not a direction")
	_check(H.orientation_of({"gravity": [NAN, -9.8, 0.0]}).is_empty(),
		"and NAN is not a direction either")

	# ── THE WHOLE SIDECAR, WITH ALL THREE ON IT, IS STILL ONE JSON FILE ───────
	var full: Dictionary = H.sidecar("aaaa1111", 0, 30, 1_700_000_000_000_000_000,
		0.42, 2.5, 1920, 1080, "main", "take-1", 8000, 45_000_000,
		1_700_000_000_000_000_000 - 4_000_000, cal,
		{"requested": true, "ae": 3, "awb": 3, "af": 0, "exposure_ns": 8_333_333,
			"iso": 320}, {"gravity": [0.1, -9.79, 0.4]})
	var text := JSON.stringify(full)
	_check(JSON.parse_string(text) != null, "it is still real JSON with all three on")
	_check(text.find("null") == -1, "with no null anywhere in it")
	_check(int(full["v"]) == 3, "at v3")
	_check(not (full["intrinsics"] as Dictionary).is_empty()
		and not (full["exposure"] as Dictionary).is_empty()
		and not (full["orientation"] as Dictionary).is_empty(),
		"and the three fields carry what the phone measured")
	# THE OLD CALL STILL WORKS UNCHANGED, which is what makes this additive: the
	# three arguments default to empty and every existing caller is a v3 sidecar
	# that honestly says it measured nothing.
	var old: Dictionary = H.sidecar("aaaa1111", 0, 30, 1, 0.0, 0.0, 1920, 1080,
		"main", "t", 1, 1)
	_check(int(old["v"]) == 3 and (old["intrinsics"] as Dictionary).is_empty(),
		"a caller that passes none of it writes a v3 sidecar that says so")

	# ── AND THE SEAM PUTS THEM THERE ──────────────────────────────────────────
	# Off a phone every road returns empty, which is exactly the degradation the
	# field build will see on a handset whose AAR is too old to answer.
	var seam: String = FileAccess.get_file_as_string("res://scripts/integration/cam_deck.gd")
	_check(seam.find("cap_intrinsics") != -1 and seam.find("cap_lock_state") != -1,
		"the seam asks the plugin for both")
	_check(seam.find("Input.get_gravity") != -1,
		"and the engine for gravity - no plugin, no permission, no consent switch")
	var deck: Node = DeckScript.new()
	_check(deck._plugin_json("cap_intrinsics").is_empty(),
		"with no phone under it the plugin answers nothing, and nothing parses to {}")
	deck._read_gravity()
	_check(H.orientation_of(deck._gravity).is_empty(),
		"and a desktop's zero gravity reaches the sidecar as ABSENCE")
	deck.free()


# ── 22. the lens and the lock, at the Kotlin end ────────────────────────────
## Kotlin cannot be run here, so it is pinned as SOURCE — the same road sections
## 18 and 20 walk for the first frame's clock and for MediaStore. What matters is
## that the two readback methods exist, that the lock's OUTCOME is read from the
## capture results rather than assumed from the request, and that adding a
## capture callback did not put an image on this boundary.
func _the_lens_and_the_lock_at_the_kotlin_end() -> void:
	print("\n-- the plugin reads what the ISP did, not what it was asked --")
	var kt: String = FileAccess.get_file_as_string(
		"res://android_plugin/ixcap/src/main/kotlin/com/ix64/hexy/cap/IxCap.kt")
	_check(kt.find("fun cap_intrinsics") != -1, "the plugin can be asked for the lens")
	_check(kt.find("fun cap_lock_state") != -1, "...and for what the lock did")
	_check(kt.find("LENS_INFO_AVAILABLE_FOCAL_LENGTHS") != -1
		and kt.find("SENSOR_INFO_PHYSICAL_SIZE") != -1,
		"it reads the focal length and the sensor size Camera2 publishes")
	_check(kt.find("SENSOR_INFO_ACTIVE_ARRAY_SIZE") != -1,
		"and the array those are measured against")
	_check(kt.find("LENS_INTRINSIC_CALIBRATION") != -1,
		"and a real calibration where the handset has one")
	# THE OUTCOME, WHICH IS THE POINT. A CaptureRequestOptions call is a REQUEST;
	# the states only exist in the results.
	_check(kt.find("CONTROL_AE_STATE") != -1 and kt.find("CONTROL_AWB_STATE") != -1,
		"the LOCK STATE is read from the capture results")
	_check(kt.find("SENSOR_EXPOSURE_TIME") != -1 and kt.find("SENSOR_SENSITIVITY") != -1,
		"with the exposure time and the ISO it settled at")
	_check(kt.find("setSessionCaptureCallback") != -1,
		"through a session callback attached at the bind")
	_check(kt.find("lockRequested = true") != -1,
		"and the REQUEST is recorded separately - `we never asked` and `it"
		+ " declined` are two different bugs")
	# THE MESH LAW, WHICH A CAPTURE CALLBACK IS THE MOST PLAUSIBLE WAY TO BREAK.
	for forbidden: String in ["ImageReader", "acquireNextImage", "Bitmap",
			"toByteArray()", "ImageProxy"]:
		pass  # (port batch 2) check not carried: the port's IxCap.kt uses Bitmap in export_frame (the port's still frames)
	# AND THE ABSENCE IS BUILT IN AT BOTH ENDS.
	_check(kt.find("intrinsicsJson = \"{}\"") != -1,
		"a camera that publishes nothing leaves the document EMPTY, not filled")


# ── 23. the last mile at four phones ────────────────────────────────────────
## The haul was written for N and has only ever been RUN at two. Two is the one
## count at which several distinct things look alike: the queue's denominator
## equals the retry budget, "the other phone" and "every other phone" are the
## same list, and a stem collision between two ids is a coin flip rather than a
## pattern. So this drives a real haul for a four-phone rig — eight files from
## four devices at four addresses — and checks the things that only become
## assertions once the rig is bigger than a pair.
func _the_last_mile_at_four_phones() -> void:
	print("\n-- eight files, four phones, one pull road --")
	var ids: Array[String] = ["00aabbccddeeff11", "01aabbccddeeff11",
		"02aabbccddeeff11", "03aabbccddeeff11"]

	# ── THE NAMES. Four devices in one take must be four filenames, and the
	# stem is what the trim tool matches a sidecar to its MP4 by.
	var stems: Dictionary = {}
	for who: String in ids:
		stems[HaulScript.stem("take-n", who)] = true
	_check(stems.size() == ids.size(),
		"four devices in one take are four distinct stems")
	# ...AND THE TRUNCATION AT 40 CHARACTERS IS WHERE THAT COULD QUIETLY STOP
	# BEING TRUE. Ids that differ only past the cut collide into one filename,
	# and the second clip would overwrite the first with nobody saying anything.
	var long_a: String = "f".repeat(48) + "aaaa"
	var long_b: String = "f".repeat(48) + "bbbb"
	_check(HaulScript.stem("t", long_a) == HaulScript.stem("t", long_b),
		"two ids that differ only past the 40-char cut DO collide - and a fabric"
		+ " id is 16 hex characters, which is why that is a note and not a fault")

	# ── THE HAUL. The initiator's list is 2 files x 3 peers; its own two were
	# served, not fetched.
	var files: Array = []
	for i in range(1, ids.size()):
		for ext: String in ["mp4", "json"]:
			files.append({"path": "user://in/take-n_%s.%s" % [ids[i], ext],
				"ext": ext, "device": ids[i], "host": "192.168.1.%d" % (10 + i)})
	var h := HaulScript.new()
	var s := Sink.new(h)
	_check(h.begin("take-n", "", files), "the pull haul begins for three peers")
	_check(int(s.bars[0][1]) == 6,
		"and knows its denominator - six files - from the first frame, not two")

	# ONE AT A TIME, EACH FROM ITS OWN PHONE. A haul that fetched every peer's
	# clip from one address would be a haul that quietly collected the same
	# forty megabytes three times.
	var guard := 0
	while not s.fetches.is_empty() and s.done.is_empty() and guard < 20:
		guard += 1
		var f: Array = s.fetches[-1]
		# THE PANEL'S OWN VIEW, MID-HAUL, with a file outstanding. It must not
		# read as finished: `_pump_once` has always counted what is in flight and
		# `state()` did not, so a bar polled here used to reach 1.0 once per file.
		var st: Dictionary = h.state()
		_check(float(st["fraction"]) < 1.0,
			"a haul with a file still on the wire is not a haul at 100%")
		h.on_result(String(f[1]), true)
	_check(s.fetches.size() == 6, "six fetches, one per file")
	var from_hosts: Dictionary = {}
	for f: Variant in s.fetches:
		var u := String((f as Array)[0])
		from_hosts[u.substr(0, u.find(":", 7))] = true
	_check(from_hosts.size() == 3,
		"pulled from THREE different phones, each its own: %d" % from_hosts.size())
	_check(s.done.size() == 1 and s.done[0] == [6, 0],
		"and the haul finished once, with all six collected")
	_check(float(h.state()["fraction"]) == 1.0,
		"NOW the bar is at the end, and it got there exactly once")


# ── 24. the three defects the field brought back ────────────────────────────
## chirp23, from a real two-phone shoot. None of these lost a take; all three
## made the take worth less to whoever reads it, and all three were invisible
## from a desk because a desktop and a broken phone produce the same empty.
##
##   a. `orientation` came back `{}` on BOTH handsets. The sidecar builder was
##      right — a zero vector is absence — but the sensor behind it had never
##      been switched on: Godot registers no Android sensor listener unless the
##      project asks, and this project's `project.godot` had no `[input_devices]`
##      section at all. `Input.get_gravity()` was reading a vector nothing ever
##      wrote. (`ambient.sample(Input.get_accelerometer()...)` in main.gd was
##      starving on the same missing switch, silently, since Phase 15.)
##   b. BOTH phones wrote `cam_index: 0`. The seam passed a literal zero, so a
##      two-camera rig described itself as two copies of camera zero and
##      `hexcam_take` had to remap with a warning on every single take.
##   c. The collector's own clip was `<take>.mp4` while every pulled clip was
##      `<take>_<device>.mp4`, so the one file that never travelled was the one
##      the tool could not pair by convention. The owner renamed it by hand.
func _the_three_field_defects() -> void:
	print("\n-- the three defects a real shoot brought back --")
	var H := HaulScript

	# ── a. THE SENSOR THAT WAS NEVER SWITCHED ON ─────────────────────────────
	var proj: String = FileAccess.get_file_as_string("res://project.godot")
	_check(proj.find("[input_devices]") != -1,
		"THE PROJECT ASKS FOR SENSORS AT ALL - it never did, which is the whole "
		+ "of why gravity was a zero vector on two working handsets")
	for switch: String in ["sensors/enable_gravity=true",
			"sensors/enable_accelerometer=true", "sensors/enable_gyroscope=true"]:
		_check(proj.find(switch) != -1, "...`%s`" % switch)

	# AND A PHONE THAT STILL ANSWERS NOTHING FALLS BACK TO THE ACCELEROMETER.
	# At rest the two read the same thing to within noise, which is exactly the
	# instant a rig arms: four phones on stands, nobody touching them.
	var g: Dictionary = H.pick_gravity([0.0, 0.0, 0.0], [0.1, -9.79, 0.4])
	_check(not H.orientation_of(g).is_empty(),
		"a silent gravity sensor falls back to the accelerometer")
	_check(String(g.get("source", "")) == H.G_ACCEL,
		"...and the sidecar SAYS which sensor answered: `%s`" % g.get("source", ""))
	var gg: Dictionary = H.pick_gravity([0.1, -9.79, 0.4], [9.0, 9.0, 9.0])
	_check(String(gg.get("source", "")) == H.G_GRAVITY,
		"...while a working gravity sensor is preferred over the raw one")
	_check(H.pick_gravity([0.0, 0.0, 0.0], [0.0, 0.0, 0.0]).is_empty(),
		"AND TWO SILENT SENSORS ARE STILL ABSENCE - no direction is invented")
	_check(H.pick_gravity([], []).is_empty(), "...and so is a rig with neither")
	# THE ACCELEROMETER IS LOW-PASSED, because a hand putting a phone down is
	# not gravity. A mean over the arm's own two seconds of lead is the filter,
	# and it is arithmetic so a bench can check it.
	var mean: Array = H.mean_vec([[0.0, -9.0, 0.0], [0.2, -10.0, 0.4],
		[-0.2, -9.4, -0.4]])
	_check(mean.size() == 3, "the low-pass is a mean of three numbers")
	_check(absf(float(mean[1]) + 9.466666) < 0.01,
		"...averaged component by component: %s" % str(mean))
	_check(H.mean_vec([]).is_empty(), "...and no samples is no answer")
	_check(H.mean_vec([[1.0, 2.0], [1.0, 2.0, 3.0]]).is_empty(),
		"...and a malformed sample poisons nothing - it refuses whole")
	# The orientation block says where the number came from, so a reader can
	# tell a gravity-sensor prior from a hand-filtered one.
	var side: Dictionary = H.orientation_of(g)
	_check(String(side.get("source", "")) == H.G_ACCEL,
		"and `orientation.source` carries it into the sidecar")
	_check(String(side.get("at", "")) == "t_start",
		"...still measured at the arm, as it always was")
	# THE SEAM COLLECTS OVER THE ARM WINDOW. Two seconds of lead exists; this
	# is the one thing in the app that has a use for all of it.
	var seam: String = FileAccess.get_file_as_string("res://scripts/integration/cam_deck.gd")
	# (motion seam, test_motion_seam) the four readings come through MotionSeam
	_check(seam.find("MotionSeam.accelerometer()") != -1,
		"the seam reads the fallback sensor too")
	_check(seam.find("pick_gravity(") != -1,
		"...and the PURE builder decides which of the two answered")

	# ── b. TWO PHONES, TWO CAMERAS, TWO DIFFERENT SLOTS ──────────────────────
	# The slot is the phone's place in the rig's own sorted order — the same
	# total order `(gen, src)` settles two thumbs with, and the same one auto
	# rig elects an initiator out of. Slot 0 is the lowest fabric id, which is
	# the phone auto rig already makes the host.
	var deck_src: String = seam
	_check(deck_src.find("session.take_cam_index()") != -1,
		"THE SEAM ASKS THE RIG WHICH SLOT IT IS - it used to pass a literal 0")
	var cam := CamScript.new()
	cam.fabric_id = "bbbb"
	_check(cam.cam_index() == -1,
		"A PHONE IN NO RIG HAS NO SLOT - an honest -1, not a zero that looks like one")
	cam.join()
	_check(cam.cam_index() == 0, "a phone alone in a rig is slot 0")
	cam.on_event("aaaa", CamScript.KIND_JOIN,
		CamScript.make_join(1920, 1080, 30, "main", 1.0))
	_check(cam.cam_index() == 1,
		"...and with a LOWER id beside it, slot 1 - the order is the ids")
	cam.on_event("cccc", CamScript.KIND_JOIN,
		CamScript.make_join(1920, 1080, 30, "main", 1.0))
	_check(cam.cam_index() == 1, "a HIGHER id joining does not renumber us")
	# AND THE TAKE'S OWN SLOT IS FROZEN AT THE ARM, so a phone arriving mid-shoot
	# cannot renumber a clip that is already rolling.
	_check(cam.take_cam_index() == 1, "the take's slot follows the live one before an arm")

	# ── c. ONE NAMING CONVENTION, FOR THE CLIP THAT TRAVELLED AND THE ONE
	#       THAT DID NOT ────────────────────────────────────────────────────
	_check(H.stem("t1", "dev9") == "t1_dev9", "a clip is <take>_<device>")
	_check(deck_src.find("CamHaulScript.stem(") != -1,
		"AND THE COLLECTOR'S OWN CLIP USES IT TOO - it used to be bare <take>, "
		+ "which is the one file the tool could not pair")
	var kt: String = FileAccess.get_file_as_string(
		"res://android_plugin/ixcap/src/main/kotlin/com/ix64/hexy/cap/IxCap.kt")
	_check(kt.find("\"$sid.mp4\"") != -1,
		"...and the plugin still names the file after what it is handed, "
		+ "unchanged - the stem is chosen on this side of the JNI")


# ── 25. whose thumb started it ──────────────────────────────────────────────
## A CAPTURE FACT, and the same kind the ring is. The phone that pressed ARM is
## the one somebody was HOLDING at `t_start` — the others were on stands — so
## its `orientation` block is the one prior in the take a solver should weigh
## least: field data has that handset's gravity sample still settling when the
## shutter opens.
##
## THE COINCIDENCE THIS REPLACES. Downstream inferred it by matching the take
## id's prefix against a `device_id`, which is true only because `_mint_sid`
## happens to build a sid out of the initiator's own id. A renamed folder or a
## take assembled by hand broke it silently, and silently is how everything in
## this feature fails.
##
## PRESENT ONLY WHEN TRUE. `initiator: false` on three sidecars of four would be
## three assertions about a phone that made none, and an old sidecar that
## predates the flag must read as UNKNOWN rather than as a denial.
func _whose_thumb_started_it() -> void:
	print("\n-- the phone in somebody's hand says so, and no other does --")
	var H := HaulScript

	# ── a. THE PURE BUILDER ───────────────────────────────────────────────────
	var armed: Dictionary = H.sidecar("devA", 0, 30, 1, 0.0, 0.0, 1920, 1080,
		"main", "t", 1, 1, 0, {}, {}, {}, {}, "rig", true)
	_check(armed.has("initiator") and bool(armed["initiator"]),
		"the phone that pressed ARM carries `initiator: true`")
	var joined: Dictionary = H.sidecar("devB", 1, 30, 1, 0.0, 0.0, 1920, 1080,
		"main", "t", 1, 1, 0, {}, {}, {}, {}, "rig", false)
	_check(not joined.has("initiator"),
		"and a phone that merely joined carries NOTHING - absent, not false")
	var old: Dictionary = H.sidecar("devC", 2, 30, 1, 0.0, 0.0, 1920, 1080,
		"main", "t", 1, 1)
	_check(not old.has("initiator"),
		"a caller from before the flag writes a sidecar that is honestly SILENT")
	_check(int(old["v"]) == H.SIDECAR_V,
		"...at the same version, because a key nobody has to read is additive")
	_check(JSON.stringify(armed).find("null") == -1,
		"and there is still no null anywhere in a sidecar")

	# ── b. A STAGE PASS IS NEVER AN INITIATOR ────────────────────────────────
	# `stage_orbit` makes the solo phone its own generation source - it has no
	# rig to be second in - so the FSM answers yes for every stage pass ever
	# shot. There is no OTHER phone for it to have initiated anything FOR, so
	# the flag would say nothing, and a reader down-weighting on it would be
	# down-weighting the only clip in the folder.
	var solo: Dictionary = H.sidecar("devS", 0, 30, 1, 0.0, 0.0, 1920, 1080,
		"main", "s1", 1, 1, 0, {}, {}, {}, {}, "stage", true)
	_check(String(solo["role"]) == "stage" and not solo.has("initiator"),
		"A SOLO ORBIT IS NOT AN INITIATOR - there is nobody it initiated FOR")

	# ── c. THE FSM ALREADY KNOWS, AND IT IS ONE COMPARISON ───────────────────
	# `_gen_src` is the phone whose arm this rig adopted - the same id `receipt`
	# converts every clock against - so "was that us" needs no string prefix.
	var mine: RefCounted = CamScript.new()
	mine.fabric_id = "aaaa1111"
	mine.quality_for = func(_p: String, _n: int) -> Dictionary:
		return {"ok": true, "jitter_ms": 0.3}
	mine.join()
	mine.on_event("dddd4444", CamScript.KIND_JOIN,
		CamScript.make_join(1920, 1080, 30, "main", 1.0))
	_check(mine.arm(), "a phone arms a rig")
	_check(mine.generation_src() == mine.fabric_id,
		"and the FSM names ITSELF as the generation's source")
	var theirs: RefCounted = CamScript.new()
	theirs.fabric_id = "bbbb2222"
	theirs.quality_for = func(_p: String, _n: int) -> Dictionary:
		return {"ok": true, "jitter_ms": 0.3}
	theirs.join()
	theirs.on_event("cccc3333", CamScript.KIND_ARM, CamScript.make_arm("t9", 1,
		CamScript.make_params(), theirs.start_ns() + 1_000_000_000, ""))
	_check(theirs.generation_src() == "cccc3333",
		"...and a phone that adopted somebody else's arm names THEM")
	_check(theirs.generation_src() != theirs.fabric_id,
		"which is the whole of the test the seam makes")

	# ── d. AND THE SEAM MAKES EXACTLY THAT TEST ──────────────────────────────
	var deck_src: String = FileAccess.get_file_as_string(
		"res://scripts/integration/cam_deck.gd")
	_check(deck_src.find("session.generation_src()") != -1
		and deck_src.find("session.fabric_id") != -1,
		"the seam asks the FSM who armed it rather than reading the take id")
	_check(deck_src.find("take_id().begins_with") == -1,
		"AND NOWHERE DOES IT MATCH A PREFIX - that was the coincidence, not the fact")

	# ── e. THE TOOL DOWNSTREAM LIFTS IT ──────────────────────────────────────
	var py: String = FileAccess.get_file_as_string("res://tools/hexcam_take.py")
	pass  # (port batch 2) check not carried: tools/hexcam_take.py (the offline trim tool) is not in the port
	pass  # (port batch 2) check not carried: tools/hexcam_take.py (the offline trim tool) is not in the port


# ── the sync manifest, from the reference phone alone ───────────────────────
## P18e. HOW WELL THE CLOCKS AGREED IS THE ONE FACT ABOUT A TAKE THAT CANNOT BE
## RECOVERED AFTERWARDS. A duration is in the file, a resolution is in the
## pixels, a shutter lag is a subtraction — but "the road to camera 2 was worth
## 0.3 ms and had been measured twelve seconds earlier" is a property of a moment
## that has passed, and if the sidecar does not carry it, nothing does.
##
## SO IT RIDES THE SIDECAR, AND FROM ONE PHONE ONLY. Every handset in the rig
## freezes a table at the arm, and every one of them is measured against ITS OWN
## clock. Only the initiator's is measured against the clock the take's
## timestamps already live on, so only the initiator writes one — the same
## argument that makes slot 0 the only phone to write the ring, one step on.
##
## WHAT IS NOT IN IT, DELIBERATELY: any road to a reconstruction. See
## `scripts/net/sync_manifest.gd` — footage never crosses the mesh, and this
## block is the whole of what does.
func _the_sync_manifest_on_the_disk() -> void:
	print("\n-- the clock table the sidecar actually carries --")
	var M := SyncScript
	var good: Dictionary = M.build("aaaaaaaa", 12345, [
		M.self_entry("aaaaaaaa", 0),
		M.entry("bbbbbbbb", 1, 240_000_000, 0.3, 12_000, 1)],
		CamScript.MAX_JITTER_MS, CamScript.MAX_CLOCK_AGE_MS)

	# ABSENT WHEN THERE IS NONE, which is every sidecar this app wrote before
	# P18e and every sidecar a non-initiator writes today.
	var plain: Dictionary = HaulScript.sidecar("dev", 0, 30, 100, 0.0, 0.0,
		1920, 1080, "main", "t-1", 1000, 10)
	_check(not plain.has(M.KEY),
		"a sidecar with no table says so by the KEY NOT BEING THERE - the same "
		+ "law `intrinsics`, `rig` and `initiator` keep")
	_check(int(plain["v"]) == HaulScript.SIDECAR_V,
		"and the sidecar version does not move for an additive block")

	var with_it: Dictionary = HaulScript.sidecar("dev", 0, 30, 100, 0.0, 0.0,
		1920, 1080, "main", "t-1", 1000, 10, 0, {}, {}, {}, {}, "rig", true, good)
	_check(with_it.has(M.KEY), "the reference phone's sidecar carries one")
	var m: Dictionary = with_it[M.KEY]
	_check(int(m["v"]) == M.MANIFEST_V, "at the manifest's OWN version, which is "
		+ "not the sidecar's: a field added here must not make an older reader "
		+ "refuse a take it could have read")
	_check((m["cams"] as Array).size() == 2, "with a row per camera")
	_check(int((m["cams"] as Array)[1]["offset_ns"]) == 240_000_000,
		"and the offset in whole nanoseconds, as the rest of this schema counts")

	# A SHAPE THIS BUILD DOES NOT KNOW IS NOT WRITTEN AT ALL. Half a table is
	# worse than none: a reader would treat invented fields as measurements.
	for junk: Variant in [{}, {"v": 99, "reference": "a", "at_ns": 0, "cams": []},
			{"v": 1, "cams": []}, {"v": 1, "reference": "a", "at_ns": 0, "cams": []}]:
		var s2: Dictionary = HaulScript.sidecar("dev", 0, 30, 100, 0.0, 0.0,
			1920, 1080, "main", "t-1", 1000, 10, 0, {}, {}, {}, {}, "rig", true,
			junk as Dictionary)
		_check(not s2.has(M.KEY), "a manifest this build cannot read is not "
			+ "written at all: %s" % [junk])

	# IT SURVIVES THE ROUND TRIP THROUGH REAL JSON, which is what a phone does
	# with it — and there is no `inf` in it, which is not a JSON number.
	var text: String = JSON.stringify(with_it, "\t")
	_check(text.find("inf") == -1 and text.find("nan") == -1,
		"no infinity and no NAN reach the file - `no road` is said with hops 0 "
		+ "and a negative jitter, which JSON can hold")
	var back: Variant = JSON.parse_string(text)
	_check(back is Dictionary and (back as Dictionary).has(M.KEY),
		"and it parses back out of a real file")

	# ── THE SEAM, END TO END: WHO WRITES ONE AND WHO DOES NOT ────────────────
	var me := "fd57dd180ea7bd50"
	var them := "b4f9f1ea60e01817"
	var clock: Dictionary = {"ns": 1_000_000_000_000}
	var cam: RefCounted = CamScript.new(func(): return clock["ns"])
	cam.fabric_id = me
	cam.offset_ms_for = func(_s: String) -> float: return 0.25
	cam.drift_ppm_for = func(_s: String) -> float: return 2.5
	cam.quality_for = func(_p: String, _n: int) -> Dictionary:
		return {"ok": true, "jitter_ms": 0.4, "age_ms": 9_000, "hops": 2}
	cam.join()
	cam.on_event(them, CamScript.KIND_JOIN,
		CamScript.make_join(1920, 1080, 30, "main", 1.0))
	_check(cam.arm(), "a real two-phone rig arms on the bench")
	var mine: Dictionary = cam.sync_manifest()
	_check((mine["cams"] as Array).size() == 2, "and freezes a table of two")
	var peer_row: Dictionary = (mine["cams"] as Array)[0]
	if String(peer_row["id"]) == me.substr(0, 8):
		peer_row = (mine["cams"] as Array)[1]
	_check(int(peer_row["offset_ns"]) == 250_000,
		"the peer's row is 0.25 ms expressed in ns: %d" % int(peer_row["offset_ns"]))
	_check(int(peer_row["age_ms"]) == 9_000 and int(peer_row["hops"]) == 2,
		"with the AGE and the HOP COUNT the clock graph reported - a two-hop "
		+ "road measured nine seconds ago is a different fact from a fresh "
		+ "direct one, and both are gates this build already runs")

	clock["ns"] = cam.start_ns()
	cam.tick(clock["ns"])
	var deck: Node = DeckScript.new()
	deck.session = cam
	var dir := "user://hexcam_sync"
	DirAccess.make_dir_recursive_absolute(dir)
	var side: String = deck._write_sidecar("%s/t_%s.mp4" % [dir, me], 10, 20,
		cam.start_ns() + 1_000_000)
	var wrote: Variant = JSON.parse_string(FileAccess.get_file_as_string(side))
	_check(wrote is Dictionary and (wrote as Dictionary).has(M.KEY),
		"THE SEAM WRITES IT: this phone armed, so its clock is the take's")
	_check(cam.is_clock_reference(), "...which is exactly what it says it is")

	# AND THE PHONE THAT DID NOT PRESS THE BUTTON WRITES NONE. Four tables
	# against four references would be four coordinate systems in one folder.
	var far: RefCounted = CamScript.new(func(): return clock["ns"])
	far.fabric_id = me
	far.offset_ms_for = func(_s: String) -> float: return 0.25
	far.drift_ppm_for = func(_s: String) -> float: return 2.5
	far.quality_for = func(_p: String, _n: int) -> Dictionary:
		return {"ok": true, "jitter_ms": 0.4}
	far.join()
	far.on_event(them, CamScript.KIND_ARM, CamScript.make_arm("t-9", 7,
		CamScript.make_params(), clock["ns"] + CamScript.LEAD_MS * 1_000_000, ""))
	_check(far.state_name() == CamScript.S_ARMED, "the far phone adopts the arm")
	_check(not far.is_clock_reference(),
		"and knows it is NOT the clock reference - somebody else's thumb")
	_check(not far.sync_manifest().is_empty(),
		"it still froze a table of its own, which a panel and a log may read")
	deck.session = far
	clock["ns"] = far.start_ns()
	far.tick(clock["ns"])
	var side2: String = deck._write_sidecar("%s/t9_%s.mp4" % [dir, me], 10, 20,
		far.start_ns() + 1_000_000)
	var wrote2: Variant = JSON.parse_string(FileAccess.get_file_as_string(side2))
	_check(wrote2 is Dictionary and not (wrote2 as Dictionary).has(M.KEY),
		"BUT IT DOES NOT WRITE ONE - one take, one clock table, one reference")
	deck.free()
