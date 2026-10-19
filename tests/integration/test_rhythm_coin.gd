extends "res://tests/integration/test_wiring_mesh.gd"
## (ck4) A judged rhythm's coin on the real completion road (actions.gd
## together_journal -> commit -> journal.sign -> the brain -> the wallet).
## On r11c both phones judged their rhythm and printed
##   hexy proof: coin_none <id> act=rhythm why=no frame: every value carries its place, time and body
## journal.gd sign refuses a receipt without a frame, and together.gd's entry
## has none (the radio road refuses a key named "frame"). The entry here is the
## one together.gd builds (together.gd _end), with no frame; the receipt must
## carry this phone's own: its time, local day and body (or why not), and its
## coarse place (or why not), never coordinates.

func run_case() -> void:
	var a = new_ring(0, true)
	var b = new_ring(1, true)
	beat(3)
	var ida: String = a.mesh.my_id()
	var idb: String = b.mesh.my_id()
	check(a.actions.wallet.balance(ida) == 0, "no coin before the rhythm")
	var entry: Dictionary = _rhythm_entry("65d8c4aed18a7dfb", ida, idb)
	check(not entry.has("frame"), "together.gd's entry carries no frame of its own")
	var done: Dictionary = a.actions.together_journal(entry)
	var coin: Dictionary = done.get("coin", {}) if done.get("coin") is Dictionary else {}
	check(bool(done.get("ok", false)) and bool(coin.get("minted", false)) and int(coin.get("balance", 0)) == 1,
		"a judged rhythm is signed, feeds line 6 and mints one coin (%s)" % str(done))
	check(not String(done.get("reason", "")).contains("no frame"), "the r11c refusal is gone (%s)" % String(done.get("reason", "")))
	var row: Dictionary = a.journal.find(String(entry.completion_id))
	var frame: Variant = row.get("frame")
	check(frame is Dictionary, "the receipt carries a frame")
	if frame is Dictionary:
		var f: Dictionary = frame
		var time: Variant = f.get("time")
		check(time is Dictionary and absi(int((time as Dictionary).get("t_ms", -1)) - clock.ticks_ms()) <= 1000 and String((time as Dictionary).get("frame", "")) == "local_time",
			"its time is this phone's local time at the commit (%s)" % str(time))
		check(f.get("day") is Dictionary and String((f.day as Dictionary).get("frame", "")) == "local_day", "its local day (%s)" % str(f.get("day")))
		var why: Dictionary = f.get("why", {}) if f.get("why") is Dictionary else {}
		check(f.get("body") is Dictionary or String(why.get("body", "")) != "",
			"its body is a reading or null with the reason beside it (%s / %s)" % [str(f.get("body")), str(why.get("body"))])
		check(f.get("place") == null and String(why.get("place", "")) == Actions.PLACE_ABSENT,
			"no coarse place on a PC: null, with the reason (%s)" % str(why.get("place")))
	# A coarse fix held: the place is its reading (new or visited), no coordinates.
	Consents.remember_asked(PackedStringArray(["android.permission.ACCESS_COARSE_LOCATION"]))
	var sensor = LocTest.FakeLoc.new()
	var adapter = Adapter.new(sensor)
	adapter.bind_deps(func(_key: String) -> bool: return true, Callable(), func() -> int: return clock.ticks_ms() * 1000000)
	a.actions.place = adapter
	a.actions._on_fix(48.8584, 2.2945, 1500.0, 6.5, 0)
	var again: Dictionary = _rhythm_entry("b99829ee16cef331", idb, ida)
	var second: Dictionary = a.actions.together_journal(again)
	var coin2: Dictionary = second.get("coin", {}) if second.get("coin") is Dictionary else {}
	check(not bool(coin2.get("minted", true)) and String(coin2.get("why", "")).contains("already fed today (line 6)")
		and a.actions.wallet.balance(ida) == 1, "a second rhythm the same day is signed and mints no second coin (%s)" % str(coin2))
	var place: Variant = a.journal.find(String(again.completion_id)).get("frame", {}).get("place")
	check(place is Dictionary and bool((place as Dictionary).get("new", false)) and String((place as Dictionary).get("source", "")) == "coarse place"
		and is_equal_approx(float((place as Dictionary).get("acc_m", 0.0)), 1500.0),
		"with a coarse fix the place is its reading: new, its accuracy, its source (%s)" % str(place))
	var text: String = JSON.stringify(a.journal.find(String(again.completion_id)).get("frame", {}))
	check(not text.contains("48.85") and not text.contains("2.29") and not text.contains("lat") and not text.contains("lon"),
		"the receipt's frame holds no coordinates (%s)" % text)
	# A frame the caller already gave is kept as it is.
	var given: Dictionary = _rhythm_entry("0011223344556677", ida, idb)
	given["frame"] = {"place": null, "time": {"t_ms": 5}, "body": null}
	given["feeds"] = false
	a.actions.together_journal(given)
	check(int(a.journal.find(String(given.completion_id)).get("frame", {}).get("time", {}).get("t_ms", -1)) == 5,
		"a frame the entry already carries is kept")


## The entry together.gd _end builds for a judged two-phone rhythm.
func _rhythm_entry(act: String, by: String, other: String) -> Dictionary:
	var at: int = 99557
	return {"kind": "sensed", "act": "together rhythm", "line": 6, "addon": "people", "source": "mesh", "feeds": true,
		"evidence": {"act": act, "by": by, "at": at, "end_at": at + 40000, "roster": [by, other],
			"result": {"on_beat": false, "judged": 57}},
		"completion_id": "together:%s:%d" % [act, at]}
