class_name WatcherSessionAnchor
extends RefCounted

## ONE ANCHOR PAIR PER SESSION (frozen doc S1.6, S2.1 `clock_anchor_*`).
##
## `anchor_mono` (this session's `Clock.seconds()` clock, the one clock, read only
## here in the adapter layer) is paired, at the same instant, with
## `anchor_elapsed_ns` (the plugin's `SystemClock.elapsedRealtimeNanos()`,
## read via `IxMnn.get_system_anchor_json()` through `Seam.ixmnn()`). Every
## later native (`elapsed_realtime`) sample converts through the same pair:
## `t_mono(source_elapsed_ns) = anchor_mono + (source_elapsed_ns -
## anchor_elapsed_ns) / 1e9`.
##
## Captured ONCE per session and shared -- constructor/setter injected --
## across every `elapsed_realtime` adapter (light, proximity) and the mic
## probe's `audio_capture_start` call, so one native clock reading maps to
## the same session-mono instant everywhere. Battery is deliberately NOT an
## `elapsed_realtime` consumer (defect 4): its own poll timestamp is a read
## time, not an event time, so it stays `godot_poll` and never asks this
## class for a conversion.
##
## No plugin available (headless, no `get_system_anchor_json`, or the
## returned JSON has no `elapsed_ns`) -> [has_anchor] is false. Callers must
## then keep their own domain honestly labeled `godot_poll` and MUST NOT call
## [t_mono].

## HAND-IN (senses may load only itself; the frozen file preloaded
## scripts/seam.gd): the voice's Seam, set by scripts/integration/hand_ins.gd and
## read at call time by capture(). None: no plugin -- an anchor with
## has_anchor false, the desktop answer (Seam.ixmnn() was null there too).
static var seam: Script = null

var anchor_mono: float = -1.0
var anchor_elapsed_ns: int = -1
var _has_anchor: bool = false


func has_anchor() -> bool:
	return _has_anchor


## Pure conversion: native `elapsed_realtime` nanoseconds -> this session's
## mono clock, via the anchor pair. Callers must guard with [has_anchor]
## first; called with no anchor this still returns a number, just not a
## meaningful one, matching "pure function" (no internal state changes).
func t_mono(source_elapsed_ns: int) -> float:
	return anchor_mono + float(source_elapsed_ns - anchor_elapsed_ns) / 1e9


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


## Captures the anchor pair right now: `now_mono` from the caller's own
## injected session clock (kept out of this file so it stays pure/testable),
## `anchor_elapsed_ns` from the plugin. No plugin, no method, or unparseable
## JSON -> an anchor with [has_anchor] false, never a guessed pair.
static func capture(now_mono: float) -> WatcherSessionAnchor:
	var a := new()
	var node: Object = seam.ixmnn() if seam != null else null
	if node == null:
		return a
	if not preload("res://scripts/logic/senses/watcher/plugin_surface.gd").supports(node, "get_system_anchor_json"):
		return a
	var raw: Variant = JSON.parse_string(String(node.call("get_system_anchor_json")))
	if typeof(raw) != TYPE_DICTIONARY:
		return a
	var ns_v: Variant = (raw as Dictionary).get("elapsed_ns", null)
	if ns_v == null:
		return a
	a.anchor_mono = now_mono
	a.anchor_elapsed_ns = int(ns_v)
	a._has_anchor = true
	return a


## Test/offline seam: build an anchor from explicit values without touching
## `Seam.ixmnn()`, for headless unit tests that want a fixed pair.
static func from_values(anchor_mono_v: float, anchor_elapsed_ns_v: int) -> WatcherSessionAnchor:
	var a := new()
	a.anchor_mono = anchor_mono_v
	a.anchor_elapsed_ns = anchor_elapsed_ns_v
	a._has_anchor = true
	return a
