extends SceneTree
## THE VOICE PACK'S DOWNLOAD (D40; build-order B12a), the REAL fetch code against
## a small HTTP server on the loopback address that this test starts inside its
## own process (tests/voice/support/loopback_server.gd: Godot's TCPServer, bytes
## the test made itself). Nothing leaves the machine; no real model, no real URL.
##
## The server and the fetch are pumped by hand in one loop (no thread, no frame,
## no wall-clock wait): the fetch's step(dt) is handed its seconds, and every
## test but the stall one hands it 0. Each scenario has its own folder under the
## scratch folder (tests/support/scratch.gd), never user://.
##
## What is held:
##   - a whole pack comes down, each file checked and renamed, config.json last,
##     progress a plain value that only grows, nothing started until ensure();
##   - a cut download resumes with `Range: bytes=N-` from the bytes saved;
##   - a server that answers 200 to a range request makes the file start again
##     (a garbage .part ends up as the right file, not as the garbage plus the
##     right file);
##   - a wrong digest removes the file and says so, and the next ensure is a
##     clean start; a resume that lands on a bad .part fails the same way;
##   - too little free space fetches nothing (the edge, a resume counted, an
##     unknown reading not refused);
##   - a finished file is never asked for again, a .part already whole is only
##     checked and renamed;
##   - redirects are followed with the range, a loop is cut;
##   - a 404, a stall, a refused connection, a server whose file is not the one
##     the table names, a file with no known digest, an unknown tier: each fails
##     with its reason and the right things left on disk.

const MF := preload("res://scripts/logic/voice/model_fetch.gd")
const LoopbackServer := preload("res://tests/voice/support/loopback_server.gd")
const Scratch := preload("res://tests/support/scratch.gd")

const FULL: Array = [
	{"name": "tokenizer.txt", "size": 40000, "seed": 1},
	{"name": "llm.mnn", "size": 120000, "seed": 2},
	{"name": "llm.mnn.weight", "size": 600000, "seed": 3},
	{"name": "config.json", "size": 400, "seed": 4},
]
const TWO: Array = [
	{"name": "llm.mnn.weight", "size": 600000, "seed": 3},
	{"name": "config.json", "size": 400, "seed": 4},
]
const GIB: int = 1024 * 1024 * 1024

var failed: bool = false
var _scratch: PackedStringArray = PackedStringArray()


func _initialize() -> void:
	_t_nothing_by_itself()
	_t_whole_pack()
	_t_cut_and_resume()
	_t_range_answered_200()
	_t_resume_on_bad_part()
	_t_wrong_hash()
	_t_free_space()
	_t_finished_files()
	_t_redirects()
	_t_http_errors()
	_t_server_file_is_not_the_table()
	_t_unchecked_and_unknown()
	_t_stall_and_refused()
	_t_cancel_and_one_at_a_time()
	_t_disk_state()
	for d: String in _scratch:
		Scratch.remove(d)
	quit(1 if failed else 0)


# -- the scenarios -------------------------------------------------------------

func _t_nothing_by_itself() -> void:
	var r: Dictionary = _rig(FULL)
	var f: MF = r["fetch"]
	var s: Dictionary = f.status()
	check(s["state"] == "absent" and s["total"] == 0 and s["had"] == 0 and s["file"] == "" and s["reason"] == "",
		"before any call: absent, nothing had, nothing in all")
	for i: int in range(40):
		(r["server"] as LoopbackServer).poll()
		f.step(0.5)
	check((r["server"] as LoopbackServer).requests.is_empty() and f.status()["state"] == "absent",
		"stepping with no ensure() fetches nothing: nothing starts by itself")
	check(MF.MODELS == ModelStore.PACKS and MF.MODELS.has("floor") and MF.MODELS.has("mid") and MF.MODELS.has("high"),
		"the packs the fetcher knows are the gate's three, by tier")
	_end(r)


func _t_whole_pack() -> void:
	var r: Dictionary = _rig(FULL)
	var f: MF = r["fetch"]
	var server: LoopbackServer = r["server"]
	var total: int = _total(FULL)
	var prog: Array = []
	var ends: Array = []
	f.progress.connect(func(tier: String, had: int, all: int) -> void: prog.append([tier, had, all]))
	f.fetched.connect(func(tier: String, ok: bool, why: String) -> void: ends.append([tier, ok, why]))
	f.ensure("floor")
	var s0: Dictionary = f.status()
	check(s0["state"] == "filling" and s0["tier"] == "floor" and s0["total"] == total and s0["file_count"] == 4
		and s0["file"] == "tokenizer.txt" and s0["stage"] == "fetch" and s0["had"] == 0,
		"ensure: filling at once, the first file named, 0 of %d bytes" % total)
	f.ensure("floor")
	var seen: Dictionary = _drive(r)
	var s: Dictionary = f.status()
	check(s["state"] == "full" and s["had"] == total and s["total"] == total and s["files_done"] == 4 and s["reason"] == "",
		"a whole pack: full, %d of %d bytes, 4 of 4 files" % [s["had"], total])
	check(s["stage"] == "" and s["file"] == "" and s["restarts"] == 0, "full: no stage, no file in hand, no restart")
	_check_files_right(r, FULL, "whole pack")
	check(_no_part_left(r), "no .part file is left behind")
	check(ends == [["floor", true, "ok"]], "fetched is emitted once: ok (%s)" % str(ends))
	var order: PackedStringArray = PackedStringArray()
	for q: Variant in server.requests:
		order.append(String((q as Dictionary)["path"]).get_file())
	check(order == PackedStringArray(["tokenizer.txt", "llm.mnn", "llm.mnn.weight", "config.json"]),
		"each file asked for once, config.json LAST (%s)" % str(order))
	var ranged: int = 0
	for q: Variant in server.requests:
		if String((q as Dictionary)["range"]) != "":
			ranged += 1
	check(ranged == 0, "a fresh download sends no Range header")
	check(seen["states"] == ["filling"] and seen["stages"].has("fetch") and seen["stages"].has("check"),
		"while it ran the state read filling, in a fetch stage and in a check stage (%s)" % str(seen))
	check(seen["files"].has("tokenizer.txt") and seen["files"].has("llm.mnn.weight") and seen["files"].has("config.json"),
		"the file in hand is named as it goes (%s)" % str(seen["files"]))
	var grows: bool = prog.size() > 3
	var last_had: int = -1
	for p: Variant in prog:
		var pa: Array = p
		if int(pa[1]) < last_had or int(pa[2]) != total:
			grows = false
		last_had = int(pa[1])
	check(grows and int((prog[prog.size() - 1] as Array)[1]) == total,
		"progress is a plain value that only grows, to %d of %d (%d reports)" % [total, total, prog.size()])
	check(seen["mid_had"] > 0 and seen["mid_had"] < total, "somewhere in the middle: some bytes had, not all")
	_end(r)


func _t_cut_and_resume() -> void:
	var r: Dictionary = _rig(TWO)
	var f: MF = r["fetch"]
	var server: LoopbackServer = r["server"]
	var cut: int = 250000
	server.rules["/pack/llm.mnn.weight"] = {"cut_at": cut}
	f.ensure("floor")
	_drive(r)
	var s: Dictionary = f.status()
	check(s["state"] == "failed" and s["reason"] == "cut" and s["file"] == "llm.mnn.weight",
		"a server that closes in the middle: failed, reason cut, the file named (%s %s)" % [s["state"], s["reason"]])
	check(s["had"] == cut, "the bytes had are the bytes saved: %d" % s["had"])
	var part: String = r["dir"] + "/llm.mnn.weight.part"
	check(_len(part) == cut, ".part holds exactly those %d bytes (%d)" % [cut, _len(part)])
	check(_head_equals(part, (r["sources"] as Dictionary)["llm.mnn.weight"], cut), ".part is the first %d bytes of the file" % cut)
	check(_len(r["dir"] + "/llm.mnn.weight") == -1, "the file is not renamed while it is short")
	check(String((server.requests[0] as Dictionary)["range"]) == "", "the first request had no Range header")

	server.rules.clear()
	f.ensure("floor")
	_drive(r)
	s = f.status()
	check(s["state"] == "full" and s["restarts"] == 0, "ensure again: full, and not started over (restarts %d)" % s["restarts"])
	var weight: Array = server.asked("/pack/llm.mnn.weight")
	check(weight.size() == 2 and String((weight[1] as Dictionary)["range"]) == "bytes=%d-" % cut and int((weight[1] as Dictionary)["code"]) == 206,
		"the resume asked `Range: bytes=%d-` and was answered 206 (%s)" % [cut, str(weight.map(func(q: Variant) -> Variant: return (q as Dictionary)["range"]))])
	_check_files_right(r, TWO, "resumed")
	check(_no_part_left(r), "no .part left after the resume")
	_end(r)


func _t_range_answered_200() -> void:
	var r: Dictionary = _rig(TWO)
	var f: MF = r["fetch"]
	var server: LoopbackServer = r["server"]
	# a .part of the right length so far but WRONG bytes: appended to, it would give a
	# file of the right size and the wrong digest; started over, it gives the right file
	var junk: PackedByteArray = _bytes(90000, 99)
	_write(r["dir"] + "/llm.mnn.weight.part", junk)
	server.rules["/pack/llm.mnn.weight"] = {"ignore_range": true}
	f.ensure("floor")
	_drive(r)
	var s: Dictionary = f.status()
	var weight: Array = server.asked("/pack/llm.mnn.weight")
	check(weight.size() == 1 and String((weight[0] as Dictionary)["range"]) == "bytes=90000-" and int((weight[0] as Dictionary)["code"]) == 200,
		"the resume asked for bytes=90000- and the server answered 200 with the whole file")
	check(s["state"] == "full" and s["restarts"] == 1,
		"a 200 to a range request: the file starts again (state %s, restarts %d)" % [s["state"], s["restarts"]])
	_check_files_right(r, TWO, "restarted")
	check(_no_part_left(r), "no .part left after the restart")
	_end(r)


func _t_resume_on_bad_part() -> void:
	var r: Dictionary = _rig(TWO)
	var f: MF = r["fetch"]
	# the same garbage .part, a server that honours the range: the tail is right, the
	# head is not, and only the check before the rename can tell
	_write(r["dir"] + "/llm.mnn.weight.part", _bytes(90000, 99))
	f.ensure("floor")
	_drive(r)
	var s: Dictionary = f.status()
	check(s["state"] == "failed" and s["reason"] == "wrong_hash" and s["file"] == "llm.mnn.weight",
		"a resume on a bad .part ends in the digest check: failed, wrong_hash, the file named")
	check(_len(r["dir"] + "/llm.mnn.weight") == -1 and _len(r["dir"] + "/llm.mnn.weight.part") == -1,
		"the bad file is removed, the .part too: nothing wrong is kept")
	check(s["had"] == 0, "and nothing counts as had (%d)" % s["had"])
	f.ensure("floor")
	_drive(r)
	check(f.status()["state"] == "full", "the next ensure starts clean and ends full")
	_check_files_right(r, TWO, "after the bad part")
	_end(r)


func _t_wrong_hash() -> void:
	var r: Dictionary = _rig(FULL)
	var f: MF = r["fetch"]
	var server: LoopbackServer = r["server"]
	var pack: Dictionary = (f.packs_override["floor"] as Dictionary)
	for spec: Variant in pack["files"]:
		var d: Dictionary = spec
		if d["name"] == "llm.mnn":
			var h: String = String(d["sha256"])
			d["sha256"] = ("0" if h[0] != "0" else "1") + h.substr(1)  # one digit off
	var ends: Array = []
	f.fetched.connect(func(tier: String, ok: bool, why: String) -> void: ends.append([ok, why]))
	f.ensure("floor")
	_drive(r)
	var s: Dictionary = f.status()
	check(s["state"] == "failed" and s["reason"] == "wrong_hash" and s["file"] == "llm.mnn",
		"a wrong SHA-256: failed, reason wrong_hash, the file named (%s %s %s)" % [s["state"], s["reason"], s["file"]])
	check(ends == [[false, "wrong_hash"]], "fetched says so once: not ok, wrong_hash")
	check(_len(r["dir"] + "/llm.mnn") == -1 and _len(r["dir"] + "/llm.mnn.part") == -1,
		"the file is removed: neither llm.mnn nor llm.mnn.part is left")
	check(_len(r["dir"] + "/tokenizer.txt") == 40000, "a file that passed before it stays")
	check(server.asked("/pack/llm.mnn.weight").is_empty() and server.asked("/pack/config.json").is_empty(),
		"nothing after the bad file was asked for, config.json (the gate) least of all")
	_end(r)


func _t_free_space() -> void:
	var total: int = _total(TWO)
	var need: int = total + ModelStore.STORAGE_HEADROOM
	# one byte short: nothing is fetched, and the value says why
	var r: Dictionary = _rig(TWO)
	var f: MF = r["fetch"]
	var server: LoopbackServer = r["server"]
	f.free_reader = func(_d: String) -> int: return need - 1
	f.ensure("floor")
	var s: Dictionary = f.status()
	check(s["state"] == "failed" and s["reason"] == "no_space" and s["need"] == need and s["free"] == need - 1,
		"one byte short of room: failed, no_space, need %d, free %d" % [s["need"], s["free"]])
	_pump(r, 200)
	check(server.requests.is_empty(), "too little free space: no request is made")
	check(not DirAccess.dir_exists_absolute(r["dir"]), "and nothing is written: no folder, no .part")
	# exactly enough: it goes
	f.free_reader = func(_d: String) -> int: return need
	f.ensure("floor")
	_drive(r)
	check(f.status()["state"] == "full", "exactly the room it needs (%d): it fetches" % need)
	_end(r)
	# a resume counts what is already there
	r = _rig(TWO)
	f = r["fetch"]
	_write(r["dir"] + "/llm.mnn.weight.part", (r["sources"] as Dictionary)["llm.mnn.weight"].slice(0, 100000))
	var need2: int = total - 100000 + ModelStore.STORAGE_HEADROOM
	f.free_reader = func(_d: String) -> int: return need2 - 1
	f.ensure("floor")
	check(f.status()["state"] == "failed" and f.status()["need"] == need2,
		"the room asked for is less what a .part already holds (%d)" % need2)
	f.free_reader = func(_d: String) -> int: return need2
	f.ensure("floor")
	_drive(r)
	check(f.status()["state"] == "full", "with exactly that room the resume goes through")
	_end(r)
	# a phone that will not say is not refused
	r = _rig(TWO)
	f = r["fetch"]
	f.free_reader = func(_d: String) -> int: return -1
	f.ensure("floor")
	_drive(r)
	check(f.status()["state"] == "full", "free space unknown (-1): not a refusal, the write reports a full disk")
	_end(r)


func _t_finished_files() -> void:
	var r: Dictionary = _rig(FULL)
	var f: MF = r["fetch"]
	var server: LoopbackServer = r["server"]
	f.ensure("floor")
	_drive(r)
	check(f.status()["state"] == "full", "setup: a whole pack on disk")
	# a finished pack is never fetched again
	server.requests.clear()
	var ends: Array = []
	f.fetched.connect(func(tier: String, ok: bool, why: String) -> void: ends.append([ok, why]))
	f.ensure("floor")
	var s: Dictionary = f.status()
	check(s["state"] == "full" and s["had"] == s["total"] and not f.is_busy(), "a finished pack: full at once")
	_pump(r, 100)
	check(server.requests.is_empty(), "a finished pack: no request is made")
	check(ends == [[true, "present"]], "and fetched says it was already there")
	_check_files_right(r, FULL, "untouched")
	# one file missing: only that one is asked for
	DirAccess.remove_absolute(r["dir"] + "/llm.mnn")
	f.ensure("floor")
	_drive(r)
	check(server.requests.size() == 1 and String((server.requests[0] as Dictionary)["path"]) == "/pack/llm.mnn",
		"one file gone: only that file is asked for (%d requests)" % server.requests.size())
	check(f.status()["state"] == "full", "and the pack is full again")
	# a finished file of the wrong size is not finished
	server.requests.clear()
	_write(r["dir"] + "/tokenizer.txt", _bytes(123, 5))
	f.ensure("floor")
	_drive(r)
	check(server.asked("/pack/tokenizer.txt").size() == 1 and server.requests.size() == 1, "a wrong-sized file is fetched again, alone")
	_check_files_right(r, FULL, "after the wrong-sized one")
	# a .part that already holds the whole file (killed before the rename): checked, renamed, not fetched
	server.requests.clear()
	DirAccess.remove_absolute(r["dir"] + "/llm.mnn.weight")
	_write(r["dir"] + "/llm.mnn.weight.part", (r["sources"] as Dictionary)["llm.mnn.weight"])
	f.ensure("floor")
	_drive(r)
	check(server.requests.is_empty() and f.status()["state"] == "full", "a whole .part: checked and renamed, no request")
	_check_files_right(r, FULL, "after the whole .part")
	check(_no_part_left(r), "no .part left")
	_end(r)


func _t_redirects() -> void:
	var r: Dictionary = _rig(TWO)
	var f: MF = r["fetch"]
	var server: LoopbackServer = r["server"]
	var src: Dictionary = r["sources"]
	server.files["/cdn/llm.mnn.weight"] = server.files["/pack/llm.mnn.weight"]
	server.files["/cdn/config.json"] = server.files["/pack/config.json"]
	server.rules["/pack/llm.mnn.weight"] = {"redirect": server.base() + "/cdn/llm.mnn.weight"}  # a whole URL
	server.rules["/pack/config.json"] = {"redirect": "/cdn/config.json"}  # a path
	# resume through a redirect: the range goes to the place it lands
	_write(r["dir"] + "/llm.mnn.weight.part", (src["llm.mnn.weight"] as PackedByteArray).slice(0, 100000))
	f.ensure("floor")
	_drive(r)
	check(f.status()["state"] == "full", "a 302 is followed (to a URL and to a path): full")
	_check_files_right(r, TWO, "through redirects")
	var a: Array = server.asked("/pack/llm.mnn.weight")
	var b: Array = server.asked("/cdn/llm.mnn.weight")
	check(a.size() == 1 and int((a[0] as Dictionary)["code"]) == 302 and String((a[0] as Dictionary)["range"]) == "bytes=100000-"
		and b.size() == 1 and int((b[0] as Dictionary)["code"]) == 206 and String((b[0] as Dictionary)["range"]) == "bytes=100000-",
		"the range is sent at both hops and the end of the chain answers 206")
	check(server.asked("/cdn/config.json").size() == 1, "a redirect to a path lands on the same server")
	_end(r)
	# a loop is cut
	r = _rig(TWO)
	f = r["fetch"]
	server = r["server"]
	server.rules["/pack/llm.mnn.weight"] = {"redirect": "/pack/llm.mnn.weight"}
	f.ensure("floor")
	_drive(r)
	check(f.status()["state"] == "failed" and f.status()["reason"] == "redirects"
		and server.asked("/pack/llm.mnn.weight").size() == MF.MAX_REDIRECTS + 1,
		"a redirect loop is cut after %d hops: failed, redirects" % MF.MAX_REDIRECTS)
	_end(r)


func _t_http_errors() -> void:
	for code: int in [404, 500, 403]:
		var r: Dictionary = _rig(TWO)
		var f: MF = r["fetch"]
		(r["server"] as LoopbackServer).rules["/pack/llm.mnn.weight"] = {"status": code}
		f.ensure("floor")
		_drive(r)
		var s: Dictionary = f.status()
		check(s["state"] == "failed" and s["reason"] == "http_%d" % code and s["file"] == "llm.mnn.weight",
			"a %d answer: failed, http_%d, the file named" % [code, code])
		check(DirAccess.get_files_at(r["dir"]).is_empty(), "a %d answer leaves no file, no empty .part" % code)
		_end(r)
	# a 416 to a range: the .part is dropped and the file asked for again whole, once;
	# a server that answers 416 to that too fails it
	var r2: Dictionary = _rig(TWO)
	_write(r2["dir"] + "/llm.mnn.weight.part", _bytes(599999, 8))
	(r2["server"] as LoopbackServer).rules["/pack/llm.mnn.weight"] = {"status": 416}
	var f2: MF = r2["fetch"]
	f2.ensure("floor")
	_drive(r2)
	var s2: Dictionary = f2.status()
	check(s2["state"] == "failed" and s2["reason"] == "http_416" and s2["restarts"] == 1,
		"a 416 is met by starting the file over once, and a second 416 fails (%s, restarts %d)" % [s2["reason"], s2["restarts"]])
	var asks: Array = (r2["server"] as LoopbackServer).asked("/pack/llm.mnn.weight")
	check(asks.size() == 2 and String((asks[0] as Dictionary)["range"]) == "bytes=599999-" and String((asks[1] as Dictionary)["range"]) == "",
		"the first ask resumed at 599999, the second was a whole one with no Range")
	check(_len(r2["dir"] + "/llm.mnn.weight.part") == -1, "and the dropped .part is gone")
	_end(r2)


func _t_server_file_is_not_the_table() -> void:
	# the table names 600000 bytes; the server's file is longer, then shorter
	for served: int in [650000, 500000]:
		var r: Dictionary = _rig(TWO)
		var f: MF = r["fetch"]
		(r["server"] as LoopbackServer).files["/pack/llm.mnn.weight"] = _bytes(served, 3)
		f.ensure("floor")
		_drive(r)
		var s: Dictionary = f.status()
		check(s["state"] == "failed" and s["reason"] == "size_mismatch" and s["file"] == "llm.mnn.weight",
			"a server file of %d bytes where the table says 600000: failed, size_mismatch" % served)
		check(DirAccess.get_files_at(r["dir"]).is_empty(), "and nothing of it is kept")
		_end(r)


func _t_unchecked_and_unknown() -> void:
	for missing: String in ["sha256", "bytes"]:
		var r: Dictionary = _rig(TWO)
		var f: MF = r["fetch"]
		for spec: Variant in (f.packs_override["floor"] as Dictionary)["files"]:
			if (spec as Dictionary)["name"] == "config.json":
				(spec as Dictionary).erase(missing)
		f.ensure("floor")
		_pump(r, 100)
		var s: Dictionary = f.status()
		check(s["state"] == "failed" and s["reason"] == "unchecked" and s["file"] == "config.json",
			"a file with no known %s: the pack is not fetched (failed, unchecked, the file named)" % missing)
		check((r["server"] as LoopbackServer).requests.is_empty() and not DirAccess.dir_exists_absolute(r["dir"]),
			"and not one byte is asked for or written")
		_end(r)
	var r2: Dictionary = _rig(TWO)
	var f2: MF = r2["fetch"]
	f2.ensure("nonsense")
	check(f2.status()["state"] == "failed" and f2.status()["reason"] == "unknown_tier", "an unknown tier: failed, unknown_tier")
	_end(r2)


func _t_stall_and_refused() -> void:
	var r: Dictionary = _rig(TWO)
	var f: MF = r["fetch"]
	var server: LoopbackServer = r["server"]
	server.rules["/pack/llm.mnn.weight"] = {"stall": true}
	f.ensure("floor")
	var steps: int = _drive_seconds(r, 100)
	var s: Dictionary = f.status()
	check(s["state"] == "failed" and s["reason"] == "stalled" and steps >= int(MF.STALL_S) + 1 and steps <= int(MF.STALL_S) + 10,
		"a server that never answers: failed, stalled, after about %d handed-in seconds (%d)" % [int(MF.STALL_S), steps])
	check(DirAccess.get_files_at(r["dir"]).is_empty(), "a stall before the first byte leaves no file")
	_end(r)

	# a link that stops in the middle of the file: the bytes had are kept, the next ensure resumes
	r = _rig(TWO)
	f = r["fetch"]
	server = r["server"]
	var held: int = 200000
	server.rules["/pack/llm.mnn.weight"] = {"cut_at": held, "hold": true}
	f.ensure("floor")
	steps = _drive_seconds(r, 100)
	s = f.status()
	check(s["state"] == "failed" and s["reason"] == "stalled" and s["had"] == held and s["file"] == "llm.mnn.weight",
		"a link that stops mid-file: failed, stalled, the %d bytes had kept (%s, had %d)" % [held, s["reason"], s["had"]])
	check(_len(r["dir"] + "/llm.mnn.weight.part") == held, ".part holds those bytes")
	server.rules.clear()
	f.ensure("floor")
	_drive(r)
	var asks: Array = server.asked("/pack/llm.mnn.weight")
	check(f.status()["state"] == "full" and asks.size() == 2 and String((asks[1] as Dictionary)["range"]) == "bytes=%d-" % held,
		"and the next ensure resumes from them")
	_check_files_right(r, TWO, "after a stall")
	_end(r)

	# a refused connection: nobody listening. A phone says so at once; Windows may leave the connect
	# pending until the stall limit. Either way it fails, says why, and writes nothing.
	r = _rig(TWO)
	f = r["fetch"]
	(r["server"] as LoopbackServer).stop()
	f.ensure("floor")
	_drive_seconds(r, 100)
	var why: String = String(f.status()["reason"])
	check(f.status()["state"] == "failed" and (why == "transport" or why == "stalled"),
		"nobody listening: failed, transport or stalled (%s)" % why)
	check(DirAccess.get_files_at(r["dir"]).is_empty(), "and no empty file is left")
	_end(r)


func _t_cancel_and_one_at_a_time() -> void:
	var r: Dictionary = _rig(TWO)
	var f: MF = r["fetch"]
	var server: LoopbackServer = r["server"]
	server.write_chunk = 30000  # a slow link: the file arrives over many polls
	f.ensure("floor")
	f.ensure("floor")  # a second call while filling does nothing
	f.ensure("high")
	check(f.status()["tier"] == "floor" and f.is_busy(), "a call while one download runs does nothing (still floor)")
	var guard: int = 0
	while f.status()["had"] < 60000 and guard < 5000:
		server.poll()
		f.step(0.0)
		guard += 1
	check(f.is_busy() and f.status()["had"] >= 60000 and f.status()["had"] < 600000, "some of the file is in")
	f.cancel()
	var kept: int = f.status()["had"]
	check(f.status()["state"] == "absent" and not f.is_busy(), "cancel: stopped, not full")
	var part_len: int = _len(r["dir"] + "/llm.mnn.weight.part")
	check(part_len > 0 and part_len == kept, "the bytes saved stay on disk (%d)" % part_len)
	server.write_chunk = 262144
	f.ensure("floor")
	_drive(r)
	var weight: Array = server.asked("/pack/llm.mnn.weight")
	check(f.status()["state"] == "full" and weight.size() == 2 and String((weight[1] as Dictionary)["range"]) == "bytes=%d-" % part_len,
		"ensure after a cancel resumes from the bytes saved")
	_check_files_right(r, TWO, "after a cancel")
	_end(r)


func _t_disk_state() -> void:
	var r: Dictionary = _rig(TWO)
	var f: MF = r["fetch"]
	var pack: Dictionary = (f.packs_override["floor"] as Dictionary)
	var d0: Dictionary = MF.disk_state(pack, r["dir"])
	check(d0["state"] == "absent" and d0["had"] == 0 and d0["total"] == _total(TWO), "disk_state of an empty folder: absent, 0 of %d" % _total(TWO))
	_write(r["dir"] + "/llm.mnn.weight.part", (r["sources"] as Dictionary)["llm.mnn.weight"].slice(0, 5000))
	check(MF.disk_state(pack, r["dir"])["had"] == 5000 and MF.disk_state(pack, r["dir"])["state"] == "absent",
		"a .part counts as bytes had, and the pack is still absent")
	f.ensure("floor")
	_drive(r)
	var d1: Dictionary = MF.disk_state(pack, r["dir"])
	check(d1["state"] == "full" and d1["had"] == d1["total"] and d1["files_done"] == 2, "disk_state of a whole pack: full")
	DirAccess.remove_absolute(r["dir"] + "/config.json")
	check(MF.disk_state(pack, r["dir"])["state"] == "absent", "without config.json (the last file) the pack is not full")
	_end(r)


# -- the rig -------------------------------------------------------------------

## A server holding `specs` under /pack/, a pack table that names them with their
## real digests, a scratch folder, and a fetch aimed at both. The fetch is a Node
## that is never put in the tree: the test steps it by hand.
func _rig(specs: Array) -> Dictionary:
	var server: LoopbackServer = LoopbackServer.new()
	check(server.start(), "(a loopback port was had)")
	var sources: Dictionary = {}
	var files: Array = []
	for spec: Variant in specs:
		var sp: Dictionary = spec
		var b: PackedByteArray = _bytes(int(sp["size"]), int(sp["seed"]))
		sources[sp["name"]] = b
		server.files["/pack/" + String(sp["name"])] = b
		files.append({"name": sp["name"], "bytes": b.size(), "sha256": _sha(b)})
	var pack: Dictionary = {"dir": "pk", "base_url": server.base() + "/pack/", "files": files}
	var root: String = Scratch.make("mf")
	_scratch.append(root)
	var f: MF = MF.new()
	f.dir_override = root
	f.packs_override = {"floor": pack}
	f.free_reader = func(_d: String) -> int: return 1024 * GIB
	return {"server": server, "fetch": f, "pack": pack, "root": root, "dir": root + "/pk", "sources": sources}


func _end(r: Dictionary) -> void:
	(r["server"] as LoopbackServer).stop()
	(r["fetch"] as MF).free()


## Pump the server and the fetch until the fetch is done. Returns what was seen
## on the way: the states, stages and files named, and the bytes had at some
## point in the middle of the run. The wall-clock limit is only a guard against a
## hang (a failing build must fail, not wait for the runner's 120 s).
func _drive(r: Dictionary, dt: float = 0.0, limit_ms: int = 25000) -> Dictionary:
	var server: LoopbackServer = r["server"]
	var f: MF = r["fetch"]
	var seen: Dictionary = {"states": [], "stages": [], "files": [], "mid_had": 0}
	var t0: int = Time.get_ticks_msec()
	var n: int = 0
	while f.is_busy() and Time.get_ticks_msec() - t0 < limit_ms:
		server.poll()
		f.step(dt)
		var s: Dictionary = f.status()
		if f.is_busy():
			if not (seen["states"] as Array).has(s["state"]):
				(seen["states"] as Array).append(s["state"])
			if not (seen["stages"] as Array).has(s["stage"]):
				(seen["stages"] as Array).append(s["stage"])
			if s["file"] != "" and not (seen["files"] as Array).has(s["file"]):
				(seen["files"] as Array).append(s["file"])
			if s["had"] > 0 and s["had"] < s["total"] and int(seen["mid_had"]) == 0:
				seen["mid_had"] = s["had"]
		n += 1
		if n % 3 == 0:
			OS.delay_usec(150)
	if f.is_busy():
		check(false, "(the download finished within %d ms)" % limit_ms)
		f.cancel()
	return seen


## Rounds of one handed-in second each, until the fetch is done or `cap` rounds:
## the stall limit is reached without waiting for it. Returns the rounds taken.
func _drive_seconds(r: Dictionary, cap: int) -> int:
	var n: int = 0
	while (r["fetch"] as MF).is_busy() and n < cap:
		(r["server"] as LoopbackServer).poll()
		(r["fetch"] as MF).step(1.0)
		n += 1
		OS.delay_usec(300)
	return n


## A fixed number of rounds of server and fetch, for a call that must do nothing.
func _pump(r: Dictionary, rounds: int) -> void:
	for i: int in range(rounds):
		(r["server"] as LoopbackServer).poll()
		(r["fetch"] as MF).step(0.0)


func _check_files_right(r: Dictionary, specs: Array, what: String) -> void:
	var bad: PackedStringArray = PackedStringArray()
	for spec: Variant in specs:
		var fname: String = String((spec as Dictionary)["name"])
		var path: String = String(r["dir"]) + "/" + fname
		var want: PackedByteArray = (r["sources"] as Dictionary)[fname]
		# the digest is read by the engine's own FileAccess, not by the code under test
		if _len(path) != want.size() or FileAccess.get_sha256(path) != _sha(want):
			bad.append(fname)
	check(bad.is_empty(), "%s: every file is there with exactly the right bytes %s" % [what, str(bad) if not bad.is_empty() else ""])


func _no_part_left(r: Dictionary) -> bool:
	for f: String in DirAccess.get_files_at(r["dir"]):
		if f.ends_with(".part"):
			return false
	return true


func _total(specs: Array) -> int:
	var t: int = 0
	for spec: Variant in specs:
		t += int((spec as Dictionary)["size"])
	return t


## Deterministic bytes (a seeded generator), `n` of them.
func _bytes(n: int, seed_value: int) -> PackedByteArray:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = seed_value
	var b: PackedByteArray = PackedByteArray()
	b.resize(n)
	var i: int = 0
	while i + 4 <= n:
		b.encode_u32(i, rng.randi())
		i += 4
	while i < n:
		b[i] = rng.randi() & 255
		i += 1
	return b


func _sha(b: PackedByteArray) -> String:
	var h: HashingContext = HashingContext.new()
	h.start(HashingContext.HASH_SHA256)
	h.update(b)
	return h.finish().hex_encode()


func _write(path: String, b: PackedByteArray) -> void:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var f: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	f.store_buffer(b)
	f.close()


func _len(path: String) -> int:
	if not FileAccess.file_exists(path):
		return -1
	var f: FileAccess = FileAccess.open(path, FileAccess.READ)
	var n: int = f.get_length()
	f.close()
	return n


func _head_equals(path: String, whole: PackedByteArray, n: int) -> bool:
	var f: FileAccess = FileAccess.open(path, FileAccess.READ)
	if f == null:
		return false
	var got: PackedByteArray = f.get_buffer(n)
	f.close()
	return got == whole.slice(0, n)


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true
