extends "res://ui/pattern_comb.gd"
## 04 Learn (sh1): the same honeycomb as 03 with every arrow flipped (door ->
## pattern -> inputs; equivariant under the flip). The centre is the draft:
## a tap records (or keeps a finished one); an input cell picks the sense it
## records from (motion / tilt / body -> body, mic -> sound; the others say they
## have no skill reader yet). While recording or reviewing it is the opened
## frame: stations ask through a door / do it / inputs confirm / day counted /
## habit at 3 / body grows.
## (gd1) While recording the centre is the recorder: a ring that fills once every
## RING_S seconds (a pulse ring beats each second) and the elapsed m:ss inside;
## paused, the ring stands still, dashed. The next action is the guide line under
## the comb (learn.gd guide, drawn by the chat).

## One turn of the recording ring, s.
const RING_S: float = 10.0
var _ring_told: String = ""


func _init() -> void:
	super()
	inward = false


## (gd2) A draft Hexy catches by itself stays on the honeycomb: its cell is the reading.
func opened(v: Dictionary) -> bool:
	if bool(v.get("auto", false)):
		return false
	return String(v.get("phase", "idle")) in ["recording", "captured", "saving"] or String(v.get("state", "")) in ["paused", "finished"]


## (gd2) No record button: the centre keeps a caught set (save), and otherwise opens the
## card of the sense last used (motion at first), where Hexy catches by itself. A draft
## recorded the old way (from the chat) keeps its pause / resume on the centre.
func centre_action(v: Dictionary) -> Dictionary:
	var phase: String = String(v.get("phase", "idle"))
	if phase == "saving":
		return {}
	if phase == "captured":
		return {"do": "learn_keep"}
	if phase == "failed" and String(v.get("state", "")) == "finished":
		return {"do": "learn_record_discard"}
	if phase == "recording" and not bool(v.get("auto", false)):
		return {"do": "learn_record_pause"} if String(v.get("state", "")) == "recording" else {"do": "learn_record_resume"}
	return {"do": "sense", "sense": String(v.get("card_input", "motion"))}


func door_action(v: Dictionary, i: int) -> Dictionary:
	if (v.get("held", []) as Array).any(func(r): return r.door == PORTS[i]):
		return {"do": "learn_offer", "i": i}
	return {"do": "trace"}


## (gd5) 04's own comb: the senses only (pattern_comb.gd _closed_senses).
func _closed(v: Dictionary, comb: Dictionary) -> void:
	if not _closed_senses(v, comb):
		super._closed(v, comb)


## (gd2) A sense cell opens its card (sense.gd), every one of the twelve.
func input_action(v: Dictionary, i: int) -> Dictionary:
	return {"do": "sense", "sense": String(v["comb"]["inputs"][i].get("name", ""))}


func station_action(v: Dictionary, i: int) -> Dictionary:
	if i == 5 and String(v.get("state", "")) in ["recording", "paused"] and not bool(v.get("auto", false)):
		return {"do": "learn_record_finish"}
	return {"do": "mark", "k": i + 1}


func station(v: Dictionary) -> int:
	var phase: String = String(v.get("phase", "idle"))
	var n: int = 1
	if phase == "recording":
		n = 2
	if int(v.get("steps", 0)) > 0:
		n = 3
	if phase in ["captured", "saving"]:
		n = 4
	if phase == "saved":
		n = 5
	return n


## (gd1) The opened frame's centre while a draft is recorded or paused: the ring and the seconds.
func _centre_mark(v: Dictionary, c0: Vector2, R: float, row: Dictionary) -> void:
	var st: String = String(v.get("state", ""))
	if st not in ["recording", "paused"]:
		super._centre_mark(v, c0, R, row)
		_tell_ring(st)
		return
	var secs: float = float(v.get("elapsed")) if (v.get("elapsed") is float or v.get("elapsed") is int) else 0.0
	var r: float = R * 0.2
	var top: float = -PI / 2.0
	var live: bool = st == "recording"
	arc(c0, r, 0.0, TAU, TRACK, Style.STRUT * u)
	var turn: float = fmod(secs, RING_S) / RING_S
	if turn > 0.0:
		arc(c0, r, top, top + TAU * turn, GOLD if live else RIM, Style.STRUT * u)
	if live:
		# the beat: a thin ring just outside, on every other second
		if int(v.get("pulse", 0)) % 2 == 0:
			circle(c0, r + 4.0 * u, Color(GOLD, 0.7), false, Style.LINE_W * u)
		circle(c0 + Vector2(0.0, -r - 4.0 * u), R * 0.02, GOLD, true)
	else:
		circle(c0, r + 4.0 * u, RIM, false, Style.LINE_W * u, 3.0 * u, 3.0 * u)
	var fs: int = Style.type_px(Style.SMALL, u) + int(4.0 * u)
	text(Rect2(c0 + Vector2(-R * 0.25, -float(fs) * 0.7), Vector2(R * 0.5, float(fs) * 1.4)), "%d:%02d" % [int(secs) / 60, int(secs) % 60], fs, Kit.INK, true, 1)
	_tell_ring(st)


func _tell_ring(st: String) -> void:
	if st != _ring_told:
		_ring_told = st
		if st in ["recording", "paused"]:
			print("hexy drawn: learn ring %s" % st)
