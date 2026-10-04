class_name WatcherSessionAnchor
extends RefCounted

## ONE ANCHOR PAIR PER SESSION (frozen doc S1.6, S2.1 `clock_anchor_*`), ON THE
## ONE CLOCK (B1, AC-P5h).
##
## The plugin's `SystemClock.elapsedRealtimeNanos()` (read via
## `IxMnn.get_system_anchor_json()` through `Seam.ixmnn()`) is a clock on
## another base, "elapsed_realtime". It is PINNED to the one clock's base
## (engine_ticks) by [method Clock.pin], with the span of the two reads
## measured, and every native stamp is put on the one clock by
## [method Clock.to_base_ns] -- or refused aloud there (before the engine
## started, in the future past the pin's read tolerance, or older than its
## window). The pair handed to the plugin is that pin, read now:
## `anchor_elapsed_ns` (the plugin's clock now) and `anchor_mono` (the same
## instant on engine_ticks, in seconds), so the plugin's own `ts_mono`
## (`anchor_mono + (source_elapsed_ns - anchor_elapsed_ns) / 1e9`) is on the
## one clock too.
##
## Captured ONCE per session and shared -- constructor/setter injected --
## across every `elapsed_realtime` adapter (light, proximity) and the mic
## probe's `audio_capture_start` call. Battery is deliberately NOT an
## `elapsed_realtime` consumer (defect 4): its own poll timestamp is a read
## time, not an event time, so it stays `godot_poll` and never asks this
## class for a conversion.
##
## THE PHONE MAY HAVE SLEPT since the base was first pinned: elapsed_realtime
## counts deep sleep and the engine's ticks do not. A session that reads the
## plugin's clock AHEAD of the kept gap by more than the read tolerance pins
## the base again, aloud ([method Clock.repin]); one that reads it behind is
## not that clock and gets no anchor.
##
## No plugin available (headless, no `get_system_anchor_json`, the returned
## JSON has no `elapsed_ns`, or the clock refused the pin) -> [has_anchor] is
## false and [member why] says which. Callers must then keep their own domain
## honestly labeled `godot_poll` and MUST NOT call [t_mono].

## The plugin's clock, as the one clock names it.
const BASE := "elapsed_realtime"

## HAND-IN (senses may load only itself; the frozen file preloaded
## scripts/seam.gd): the voice's Seam, set by scripts/integration/hand_ins.gd and
## read at call time by capture(). None: no plugin -- an anchor with
## has_anchor false, the desktop answer (Seam.ixmnn() was null there too).
static var seam: Script = null

var anchor_mono: float = -1.0
var anchor_elapsed_ns: int = -1
## Why there is no anchor ("" when there is one).
var why: String = ""
var _has_anchor: bool = false
## The clock the pair is pinned on (null for a from_values pair).
var _clock: Clock = null


func has_anchor() -> bool:
	return _has_anchor


## A NATIVE `elapsed_realtime` STAMP ON THE ONE CLOCK, through the pin:
## {ok, t_s (seconds on engine_ticks), why}. Refused aloud by the clock when
## the stamp cannot be true; `window_ms` is how far back it may legitimately
## lie (an audio window's length). No anchor: refused, nothing converted.
func to_mono(source_elapsed_ns: int, window_ms: int = 0) -> Dictionary:
	if not _has_anchor:
		return {"ok": false, "t_s": null, "why": "no anchor: %s" % why}
	if _clock == null:
		# A fixed pair (from_values, tests and offline): the pair's own arithmetic.
		return {"ok": true, "t_s": anchor_mono + float(source_elapsed_ns - anchor_elapsed_ns) / 1e9, "why": ""}
	var got: Dictionary = _clock.to_base_ns(BASE, source_elapsed_ns, window_ms)
	if not bool(got.get("ok", false)):
		return {"ok": false, "t_s": null, "why": String(got.get("why", ""))}
	return {"ok": true, "t_s": float(int(got.t_ns)) / 1e9, "why": ""}


## Native `elapsed_realtime` nanoseconds -> seconds on the one clock, through
## [method to_mono]. Callers must guard with [has_anchor] first. A stamp the
## clock refuses (aloud) answers -1.0, never a guessed time.
func t_mono(source_elapsed_ns: int, window_ms: int = 0) -> float:
	var got: Dictionary = to_mono(source_elapsed_ns, window_ms)
	return float(got.t_s) if bool(got.ok) else -1.0


## The dict shape Capability records tuck under `clock_anchor_mono` /
## `clock_anchor_elapsed_ns` (section 2.1): both null when there is no
## anchor, never a placeholder number.
func to_capability_fields() -> Dictionary:
	if not _has_anchor:
		return {"clock_anchor_mono": null, "clock_anchor_elapsed_ns": null}
	return {
		"clock_anchor_mono": anchor_mono,
		"clock_anchor_elapsed_ns": anchor_elapsed_ns,
	}


## Captures the anchor pair right now on `clock` (the one clock when null):
## the plugin's clock is read between two reads of the engine's ticks, pinned,
## and the pair is that pin read now. No plugin, no method, unparseable JSON
## or a refused pin -> an anchor with [has_anchor] false, never a guessed pair.
static func capture(clock: Clock = null) -> WatcherSessionAnchor:
	var c: Clock = clock if clock != null else Clock.the()
	var a := new()
	var node: Object = seam.ixmnn() if seam != null else null
	if node == null:
		a.why = "no plugin"
		return a
	if not preload("res://scripts/logic/senses/watcher/plugin_surface.gd").supports(node, "get_system_anchor_json"):
		a.why = "the plugin has no get_system_anchor_json"
		return a
	var read_started_ns: int = c.ticks_ns()
	var raw: Variant = JSON.parse_string(String(node.call("get_system_anchor_json")))
	if typeof(raw) != TYPE_DICTIONARY:
		a.why = "the plugin's anchor is not JSON"
		return a
	var ns_v: Variant = (raw as Dictionary).get("elapsed_ns", null)
	if ns_v == null:
		a.why = "the plugin's anchor has no elapsed_ns"
		return a
	return pinned(int(ns_v), read_started_ns, c)


## THE PIN, from a plugin reading `elapsed_ns` taken after the engine read
## `read_started_ns` (-1: not measured). The capture's seam, and what a test
## drives with a fake clock.
static func pinned(elapsed_ns: int, read_started_ns: int = -1, clock: Clock = null) -> WatcherSessionAnchor:
	var c: Clock = clock if clock != null else Clock.the()
	var a := new()
	var p: Dictionary = c.pin(BASE, elapsed_ns, true, read_started_ns)
	if not bool(p.get("ok", false)):
		a.why = String(p.get("why", "the clock refused the pin"))
		return a
	if String(p.get("why", "")) == "pinned once already":
		var ahead: int = int(c.ahead_ns(BASE, elapsed_ns))
		if ahead > int(c.read_tolerance_ns(BASE)):
			var rp: Dictionary = c.repin(BASE, elapsed_ns, true, read_started_ns,
				"its clock reads %d ms ahead of the kept gap: the phone slept" % (ahead / 1_000_000))
			if not bool(rp.get("ok", false)):
				a.why = String(rp.get("why", "the clock refused the pin"))
				return a
	var on: Dictionary = c.to_base_ns(BASE, elapsed_ns, 0)
	if not bool(on.get("ok", false)):
		a.why = String(on.get("why", "the clock refused the anchor"))
		return a
	a._clock = c
	a.anchor_elapsed_ns = elapsed_ns
	a.anchor_mono = float(int(on.t_ns)) / 1e9
	a._has_anchor = true
	return a


## Test/offline seam: build an anchor from explicit values without touching
## `Seam.ixmnn()` or the clock, for headless unit tests that want a fixed pair.
static func from_values(anchor_mono_v: float, anchor_elapsed_ns_v: int) -> WatcherSessionAnchor:
	var a := new()
	a.anchor_mono = anchor_mono_v
	a.anchor_elapsed_ns = anchor_elapsed_ns_v
	a._has_anchor = true
	return a
