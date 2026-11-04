extends RefCounted
## (gd6, build 759) A PROXIMITY SENSOR THAT SAYS NOTHING. The A22's stk33562 was
## registered and delivered no event to anyone for two days (dumpsys: its last 50
## events ended 11-02), while its light sensor fell 776 -> 61 / 50 / 1 lx under the
## owner's hand three times. near_cm sat at 5.0 the whole time: a value from before,
## read as "far".
##
## The rule, from the two sensors that sit side by side at the top of a phone: a hand
## over the top darkens the light sensor (a drop under DROP of the light just before)
## and must move the proximity sensor too. A cover that ends (the light back over BACK
## of what it was) with no proximity event in it is a quiet cover; NEEDED quiet covers
## and near is SILENT on this phone. Any proximity event clears it. Nothing here makes
## a near value up: silent means near reads nothing, and cover is read from light.

## A cover: the light under this fraction of the light just before.
const DROP: float = 0.2
## The cover ends when the light is back over this fraction of the light before it.
const BACK: float = 0.5
## Below this the room is too dark for a hand to darken it: no cover is read.
const MIN_LUX: float = 5.0
## The light "just before" a cover: the brightest of this window.
const BASE_MS: int = 1500
## Quiet covers that make near silent.
const NEEDED: int = 2
const WHY: String = "no events while covered"

var silent: bool = false
var quiet_covers: int = 0
var _hist: Array = []          # [[ms, lux]] of the last BASE_MS, outside a cover
var _cover: Dictionary = {}    # {base, from_ms, event} while the light is covered
var _stamp: Variant = null     # the proximity's last event mark (count or time)
var _stamp_seen: bool = false


## What the last read() fed back ("silent", "heard" or "").
var said: String = ""


## One row read off the ixmnn adapter (proximity() and lux()): the proximity
## reading, or null while silent (never its stale cm) or with none.
func read(now_ms: int, mnn: Object) -> Variant:
	said = ""
	if mnn == null:
		return null
	var p: Dictionary = mnn.proximity()
	var stamp: Variant = p.get("events") if p.get("events") != null else p.get("at_ns")
	said = feed(now_ms, mnn.lux(), stamp)
	if silent or p.is_empty():
		return null
	return p


## One row: the light (lx or null) and the proximity's event mark (its event count or
## its last event's time; null when it never gave one). Returns "silent" on the row
## near turns silent, "heard" on the row an event clears it, "" otherwise.
func feed(now_ms: int, lux: Variant, stamp: Variant) -> String:
	var out: String = ""
	if _stamp_seen and stamp != _stamp:
		# the proximity moved: it works on this phone
		if not _cover.is_empty():
			_cover["event"] = true
		quiet_covers = 0
		if silent:
			silent = false
			out = "heard"
	_stamp = stamp
	_stamp_seen = true
	if not (lux is float or lux is int):
		return out
	var lx: float = float(lux)
	if _cover.is_empty():
		var base: float = lx
		var keep: Array = []
		for h: Array in _hist:
			if now_ms - int(h[0]) <= BASE_MS:
				keep.append(h)
				base = maxf(base, float(h[1]))
		_hist = keep
		if base >= MIN_LUX and lx < DROP * base:
			_cover = {"base": base, "from_ms": now_ms, "event": false}
			_hist = []
		else:
			_hist.append([now_ms, lx])
		return out
	if lx >= BACK * float(_cover.base):
		if not bool(_cover.event):
			quiet_covers += 1
			if quiet_covers >= NEEDED and not silent:
				silent = true
				out = "silent"
		_cover = {}
		_hist = [[now_ms, lx]]
	return out
