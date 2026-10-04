extends SceneTree
## PLUGIN STAMPS ON THE ONE CLOCK (B1; AC-P5h). Ported from the first
## prototype's field bug (ix64-hexy git c3abd97, scripts/voice/chirp_sense.gd
## lines 133 to 204): two phones measured their offset perfectly and then a cue
## landed 151,971,710 ms in the past, because a plugin's boot clock was mixed
## with the engine's ticks -- 42 hours of uptime on the A22 against 7.7
## minutes on the Fold.
##   - a plugin's base is pinned to the clock's base ONCE, by the gap measured
##     once; a second pin keeps the first gap;
##   - a stamp on a pinned base lands on engine_ticks;
##   - a stamp that cannot be true is refused aloud, with its reason: a base
##     never pinned; another phone's boot clock (up 8 min against 42 h): it
##     lands before the engine started; a stamp in the future; one further in
##     the past than its window;
##   - a "boot clock" that reads less than the engine's own ticks is not one:
##     the pin itself is refused aloud.

const H42_MS: int = 42 * 3_600_000
const M8_MS: int = 8 * 60_000
const MS: int = 1_000_000

var failed: bool = false


func _initialize() -> void:
	# This phone: up 42 h; the app started 3 min ago (engine ticks 180 s).
	var c: Clock = Clock.fake(180_000)
	var heard: Array = []
	c.refused.connect(func(why: String) -> void: heard.append(why))
	var boot_now_ns: int = H42_MS * MS
	var pinned: Dictionary = c.pin("ixvoice_boot", boot_now_ns)
	check(pinned.ok and int(pinned.gap_ns) == (H42_MS - 180_000) * MS and c.pinned("ixvoice_boot"),
		"a boot clock up 42 h is pinned to engine_ticks by one measured gap (%d ms)" % (int(pinned.get("gap_ns", 0)) / MS))

	# Measured once: later reads move with the base, the gap does not.
	c.advance_ms(60_000)
	var again: Dictionary = c.pin("ixvoice_boot", (H42_MS + 60_000 + 37) * MS)
	check(again.ok and int(again.gap_ns) == int(pinned.gap_ns) and int(c.gap_ns("ixvoice_boot")) == int(pinned.gap_ns),
		"pinned once: a second pin keeps the first gap")

	# A real window stamp from this phone's plugin: closed 200 ms ago.
	var window_end_ns: int = (H42_MS + 60_000 - 200) * MS
	var ok: Dictionary = c.to_base_ns("ixvoice_boot", window_end_ns, 1000)
	check(ok.ok and int(ok.t_ns) == (240_000 - 200) * MS and ok.why == "",
		"this phone's stamp lands on engine_ticks, 200 ms in the past (t = %s ns)" % str(ok.get("t_ns")))

	# THE FIELD BUG: the other phone (up 8 min) hands its own boot stamp in as
	# if it were on this base.
	var other_ns: int = (M8_MS - 200) * MS
	heard.clear()
	var bad: Dictionary = c.to_base_ns("ixvoice_boot", other_ns, 1000)
	check(not bad.ok and bad.t_ns == null and String(bad.why).contains("before the engine started"),
		"a stamp from a phone up 8 min, read against one up 42 h, is refused: it lands before the engine started (%s)" % String(bad.why))
	check(heard.size() == 1 and String(heard[0]) == String(bad.why) and c.refusals().has(bad.why),
		"refused aloud: the refusal is signalled and kept, with its reason")

	# Also refused: a base never pinned, the future, too far in the past.
	var unpinned: Dictionary = c.to_base_ns("camera_first_frame", window_end_ns)
	check(not unpinned.ok and String(unpinned.why).contains("never pinned"), "a stamp on a base never pinned is refused (%s)" % unpinned.why)
	var future: Dictionary = c.to_base_ns("ixvoice_boot", (H42_MS + 60_000 + 10_000) * MS)
	check(not future.ok and String(future.why).contains("future"), "a stamp 10 s in the future is refused (%s)" % future.why)
	var stale: Dictionary = c.to_base_ns("ixvoice_boot", (H42_MS + 60_000 - 30_000) * MS, 1000)
	check(not stale.ok and String(stale.why).contains("past"), "a stamp 30 s back with a 1 s window is refused (%s)" % stale.why)
	var slack: Dictionary = c.to_base_ns("ixvoice_boot", (H42_MS + 60_000 - 5_500) * MS, 1000)
	check(slack.ok, "within one window plus the slack (%d ms) a late stamp is kept" % Clock.BASE_SLACK_MS)

	# The two-phone check from the other side: phone B is up 8 min, its app
	# started 2 min ago. Its own stamp lands; phone A's stamp does not.
	var b: Clock = Clock.fake(120_000)
	check(b.pin("ixvoice_boot", M8_MS * MS).ok, "phone B (up 8 min) pins its own boot clock")
	check(b.to_base_ns("ixvoice_boot", (M8_MS - 100) * MS, 1000).ok, "phone B's own stamp lands")
	var a_on_b: Dictionary = b.to_base_ns("ixvoice_boot", (H42_MS - 100) * MS, 1000)
	check(not a_on_b.ok and String(a_on_b.why).contains("future"),
		"phone A's stamp read on phone B's base is refused: %d ms in the future" % ((H42_MS - M8_MS) ))

	# A "boot clock" younger than the engine is not one: the pin is refused.
	var d: Clock = Clock.fake(600_000)
	var p: Dictionary = d.pin("not_a_boot_clock", 5_000 * MS)
	check(not p.ok and not d.pinned("not_a_boot_clock") and String(p.why).contains("not a boot clock"),
		"a boot clock reading less than the engine's ticks is refused aloud (%s)" % String(p.why))
	check(d.pin("camera_session", 5_000 * MS, false).ok and d.to_base_ns("camera_session", 5_000 * MS).ok,
		"a plugin base that is not a boot clock may be pinned when it says so")
	quit(1 if failed else 0)


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true
