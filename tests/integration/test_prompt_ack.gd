extends SceneTree
## OWN TEST (s7 actions, slice 8; ch1): prompt {text}. No model on this PC:
## Hexy answers in its hexagram speech, never 'heard: {text}' (moved, ch1).
##   - empty or blank text is refused (send disabled while empty);
##   - the reply is the record's line; nothing is committed, no need is fed,
##     no receipt is minted (AC-ECO1: a typed act mints nothing);
##   - human line 6 (prompt: typing or speaking) reads 1 for the freshness
##     window after a send, then 0 again.

const Ring = preload("res://scripts/integration/ring.gd")
const RECEIPTS: String = "user://test_pa_receipts.json"

const Isolate = preload("res://tests/integration/support/isolate.gd")

var failed: bool = false
var _iso: Array = []


func _initialize() -> void:
	_iso = Isolate.paths("pa")
	var ring = Ring.new(RECEIPTS)
	var t0: int = 97_000_000
	var out: Dictionary = ring.tick(t0)
	check(out.human_lines[5] == 0, "before a prompt: line 6 reads 0")
	check(not ring.act("prompt", {"text": ""}).ok and not ring.act("prompt", {"text": "   "}).ok, "an empty prompt: refused")
	var needs: Array = out.needs.duplicate()
	var r: Dictionary = ring.act("prompt", {"text": "  I walked 10 minutes "})
	check(r.ok and r.get("said") is Dictionary and String(r.said.text) != "" and not String(r.said.text).contains("heard")
		and not String(r.said.text).contains("I walked"), "the reply is Hexy's hexagram speech: %s" % str(r.get("said")))
	# (bg1) No model: the lowest line's plain sentence (D30), never the figure's title.
	var ask: Dictionary = out.ask if out.get("ask") is Dictionary else {}
	var want: String = String(ask.text) if ask.get("line") != null else String(ReadingWords.SAY_UNREADABLE[ReadingWords.lang(Qwen.language)])
	check(String(r.said.text) == want and not String(r.said.text).contains(" · "),
		"(bg1) the reply is the lowest line's sentence, no figure name: %s (want %s)" % [str(r.said.text), want])
	out = ring.tick(t0 + 1000)
	check(out.human_lines[5] == 1 and out.human_signals[5].source == "prompt", "line 6 reads 1: the person typed")
	check(out.sensed.is_empty() and ring.receipts.records.is_empty() and out.fed == [false, false, false, false, false, false],
		"a typed 'I walked' commits nothing, mints nothing, feeds nothing")
	check(out.levels == needs, "typed text changes no cell level, including absent ones")
	out = ring.tick(t0 + 1000 + int(ring.senses.signal_fresh_ms()) + 1000)
	check(out.human_lines[5] == 0, "after the freshness window: 0 again")
	ring.close()
	for f in [RECEIPTS, RECEIPTS + ".bak"]:
		if FileAccess.file_exists(f):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(f))
	Isolate.clean(_iso)
	quit(1 if failed else 0)


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true
