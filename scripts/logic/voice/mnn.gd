class_name Mnn
extends Node

## The neural runtime, seen from the core as one small door.
##
## Wraps scripts/logic/voice/mnn_runtime.gd (the IxMnn bridge) and
## scripts/logic/voice/model_store.gd (the RAM-gated tier table) by composition.
##
## NO MOCK MODEL IN THE PRODUCT (port-map: "mnn.gd: remove the MockLlm
## fallback; no model -> the static line"). The frozen file kept a MockLlm
## behind the runtime and spoke a King Wen judgement plus the echoed sentences
## when no model was on the device. Here, with no model, `generate()` still
## answers -- so nothing upstream has to branch on availability -- but what it
## answers is exactly Voice.NO_VOICE ("Hexy · no voice yet — download the
## pack"), no tokens, and Qwen raises no card from it. The mock now lives in
## tests/voice/support/mock_llm.gd; a TEST may stand it in with
## `use_stand_in()`. The product never calls that, and hand_ins.gd does not wire
## it.
##
## Only scripts/logic/voice/qwen.gd talks to this node.

const MnnRuntimeScript = preload("res://scripts/logic/voice/mnn_runtime.gd")
const VoiceScript = preload("res://scripts/logic/voice/voice.gd")

## What the voice says when there is no model pack. One string, owned by voice.gd.
const NO_VOICE: String = VoiceScript.NO_VOICE

signal token(t: String)
signal done(text: String)
signal generation_rejected(reason: String)
signal generation_cancelled
## The lane is free again after a cancel held it for the native terminal
## callback; a caller that was refused as busy may ask now.
signal generation_idle

class GenerationResult extends RefCounted:
	signal done(text: String)

const TIER_FLOOR: String = "floor"
const TIER_MID: String = "mid"
const TIER_HIGH: String = "high"
const TIER_EMBED: String = "embed"

const TIER_LANE: Dictionary = {
	TIER_FLOOR: ModelStore.LANE_CHAT,
	TIER_MID: ModelStore.LANE_CHAT_35,
	TIER_HIGH: ModelStore.LANE_CHAT_BIG,
}

var _runtime: MnnRuntime = null
## TEST ONLY: a node with `token`/`done` signals and start(prompt, max_tokens)
## / cancel(), standing where the frozen MockLlm stood, optionally with
## embed(text)/embed_dim() to stand in for an embedder. Null in the product.
var _stand_in: Node = null
## Bumped by every no-voice answer and every cancel, so a deferred no-voice
## answer from a cancelled request never lands.
var _no_voice_gen: int = 0
var _tier: String = ""
var _loaded: bool = false
var _live: bool = false
var _generating: bool = false
var _last_generate_accepted: bool = false
var _active_result: GenerationResult = null
var _rejected_results: Array[GenerationResult] = []
var _cancel_pending: bool = false
var _starting: bool = false
var _free_storage: int = -2


func _init() -> void:
	_runtime = MnnRuntimeScript.new()
	_runtime.chat_token.connect(_on_runtime_token)
	_runtime.chat_done.connect(_on_runtime_done)
	_runtime.chat_cancelled.connect(_on_runtime_cancelled)


## TEST ONLY. Stand `node` in where the frozen MockLlm stood (see the header).
## Null takes it out again.
func use_stand_in(node: Node) -> void:
	if _stand_in != null:
		_stand_in.token.disconnect(_on_offline_token)
		_stand_in.done.disconnect(_on_offline_done)
		if _stand_in.get_parent() == self:
			remove_child(_stand_in)
		_stand_in.queue_free()
	_stand_in = node
	if node == null:
		return
	node.name = "StandIn"
	node.token.connect(_on_offline_token)
	node.done.connect(_on_offline_done)
	add_child(node)


# --- what the device can carry ----------------------------------------------

## [{id, params, dir, tier, allowed, reason}] read straight from ModelStore,
## floor first. EVERY ROW CARRIES ITS VERDICT, so a list can show the refused
## tiers greyed with the reason instead of offering a phone a model it cannot
## hold. The verdict comes from the one gate, ModelStore.tier_allowed().
func tiers() -> Array[Dictionary]:
	var ram: int = ram_bytes()
	var free: int = free_storage_bytes()
	var arch: String = Engine.get_architecture_name()
	var out: Array[Dictionary] = ([] as Array[Dictionary])
	for id in [TIER_FLOOR, TIER_MID, TIER_HIGH]:
		var lane: String = String(TIER_LANE[id])
		for row in ModelStore.CHAT_LANES:
			if String(row["lane"]) == lane:
				var v: Dictionary = ModelStore.tier_allowed(id, ram, free, arch)
				out.append({
					"id": id,
					"params": String(row["short"]).to_upper(),
					"dir": String(row["dir"]),
					"tier": String(row["tier"]),
					"allowed": bool(v["allowed"]),
					"reason": String(v["reason"]),
				})
				break
	var ve: Dictionary = ModelStore.tier_allowed(TIER_EMBED, ram, free, arch)
	out.append({
		"id": TIER_EMBED,
		"params": "gte",
		"dir": String(ModelStore.LANE_DIRS[ModelStore.LANE_EMBED]),
		"tier": "Embed",
		"allowed": bool(ve["allowed"]),
		"reason": String(ve["reason"]),
	})
	return out


## The RAM this phone is judged by: the number DeviceProfile.resolve() reads,
## so the lane the profile names and the tiers the list offers are read off the
## same number.
## PORT CUT (s2 voice): the frozen line was
## `DeviceProfile.resolve().get("resolved_ram_bytes", 0)`, and resolve() with
## no arguments sets resolved_ram_bytes to ModelStore.detect_total_ram_bytes()
## and nothing else (scripts/core/device_profile.gd, cb18a61). DeviceProfile is
## not voice (baseline: senses) and is not loaded; the value is identical.
func ram_bytes() -> int:
	return ModelStore.detect_total_ram_bytes()


## Free bytes where the weights would land, or -1 when the phone will not say.
## Measured once; a df per frame would cost more than the answer is worth.
func free_storage_bytes() -> int:
	if _free_storage == -2:
		_free_storage = ModelStore.free_storage_bytes()
	return _free_storage


## Why a tier is or is not allowed on this phone. Empty string means allowed.
func tier_refusal(tier_id: String) -> String:
	var v: Dictionary = ModelStore.tier_allowed(
		tier_id, ram_bytes(), free_storage_bytes(), Engine.get_architecture_name())
	return "" if bool(v["allowed"]) else String(v["reason"])


## One line naming every tier and its verdict, for the boot lamp.
func tier_lamp_line() -> String:
	var parts: Array[String] = ([] as Array[String])
	for row in tiers():
		if bool(row["allowed"]):
			parts.append("%s=yes" % String(row["id"]))
		else:
			parts.append("%s=no(%s)" % [String(row["id"]), String(row["reason"])])
	var free: int = free_storage_bytes()
	parts.append("free_storage=%s" % ("unknown" if free < 0 else "%.1fGB" % (float(free) / 1073741824.0)))
	return "hexy tiers: " + " ".join(parts)


## True only when the IxMnn singleton is present AND weights are on disk.
func available() -> bool:
	if not _runtime.available():
		return false
	return ModelStore.check_model_files_exist(_runtime.chat_model())


## Diagnostic twin of [available]: "" when available, else which gate failed
## and, for the weights gate, the directory it looked for. Never used for
## control flow -- only for the boot line and logcat, so a caller can see WHY
## `mnn=no` instead of guessing between the plugin and the weights.
func why_unavailable() -> String:
	if not _runtime.available():
		return "plugin"
	var dir: String = _runtime.chat_model()
	if not ModelStore.check_model_files_exist(dir):
		return "weights:%s" % dir
	return ""


## "mnn" with a model, "none" without one. "mock" only while a test has stood
## the mock in (use_stand_in) -- never in the product.
func backend_name() -> String:
	if available():
		return "mnn"
	return "mock" if _stand_in != null else "none"


## Whether the last generate() actually went to the real runtime (true) or not
## (false: the no-voice line, or a test's stand-in).
func live() -> bool:
	return _live


func tier() -> String:
	return _tier


## The lane the runtime resolved, plus HOW HARD THE DECODE LOOP HEARS THE CUBE.
##
## `q6_prior_weight` is 0 everywhere the native plugin is not: on desktop there
## is no decode loop to lean on, so there is nothing to report but zero. Above 0
## it is the w in `logits[figure word] += w * p[h] * 64`, added once per token
## inside ixmnn, to the 64 King Wen words and nothing else.
##
## Q6Core answers this statically -- the weight belongs to the one decode loop,
## not to whichever object holds the cube -- so reading it does not take the
## native lease away from Pacing.
func info() -> Dictionary:
	var out: Dictionary = _runtime.model_info().duplicate()
	out["q6_prior_weight"] = Q6Core.prior_weight()
	## The warm-state stamp the next prompt will carry, the stamp the native
	## side last saw with its figure words, and how often the decode loop had
	## to throw a stale warm cache away. Off device: 0 mismatches, version -1.
	out["q6_cast_version"] = Q6Core.cast_version()
	out["q6_figure_version"] = Q6Core.native_figure_version()
	out["q6_prior_mismatches"] = Q6Core.prior_mismatches()
	return out


## How hard Qwen hears the cube. 0 leaves every logit alone and runs MNN's own
## decode path, which is the default and the old behaviour exactly.
func set_prior_weight(w: float) -> void:
	Q6Core.set_prior_weight(w)


# --- loading ----------------------------------------------------------------

## Bring up one tier by id ("floor" | "mid" | "high"). Returns false when the
## weights are not there; the voice then says NO_VOICE.
func load_tier(tier_id: String = TIER_FLOOR) -> bool:
	_tier = tier_id
	var dir: String = ""
	for row in tiers():
		if String(row["id"]) == tier_id:
			dir = String(row["dir"])
			break
	if dir == "" or tier_id == TIER_EMBED:
		_loaded = false
		return false
	## THE SAME GATE THE LIST USED. A tier the phone was never offered may not
	## be loaded by a caller that asked for it by name either; the voice then
	## says NO_VOICE, which is what a refusal means here.
	var refusal: String = tier_refusal(tier_id)
	if refusal != "":
		push_warning("hexy tiers: %s refused, %s" % [tier_id, refusal])
		_loaded = false
		return false
	if not available():
		_loaded = false
		return false
	_loaded = _runtime.chat_start(dir)
	return _loaded


## (st2) An accepted load still under way on the plugin's worker: the tier is
## not ready to speak yet (try_generate refuses "loading").
func loading() -> bool:
	return _runtime != null and _runtime.has_method("chat_loading") and bool(_runtime.chat_loading())


## (st2) The loaded tier is up and can speak.
func speaks() -> bool:
	return _loaded and not loading()


# --- speaking ---------------------------------------------------------------

## The returned Signal belongs to this request. Accepted requests emit their
## answer; a refusal emits "" next idle and generation_rejected supplies why.
func generate(prompt: String, max_tokens: int = 80) -> Signal:
	var result := GenerationResult.new()
	if not _generating:
		_active_result = result
	if not try_generate(prompt, max_tokens):
		if _active_result == result:
			_active_result = null
		_rejected_results.append(result)
		_finish_rejected.call_deferred(result)
	return result.done


func _finish_rejected(result: GenerationResult) -> void:
	_rejected_results.erase(result)
	result.done.emit("")


## Acceptance is separate from completion: the native lane may refuse a
## concurrent stream without ever emitting chat_done.
func try_generate(prompt: String, max_tokens: int = 80) -> bool:
	_last_generate_accepted = false
	if _generating:
		generation_rejected.emit("busy")
		return false
	if available():
		if not _loaded:
			load_tier(_tier if _tier != "" else TIER_FLOOR)
		if _loaded and loading():
			generation_rejected.emit("loading")
			return false
		if _loaded:
			_live = true
			_generating = true
			print("hexy.mnn generate live=%s loaded=%s" % [_live, _loaded])
			_starting = true
			var accepted: bool = _runtime.chat_stream(prompt, Q6Core.cast_version())
			_starting = false
			if not accepted:
				_generating = false
				_live = false
				generation_rejected.emit("runtime_busy")
				return false
			_last_generate_accepted = true
			return true
	_live = false
	_generating = true
	print("hexy.mnn generate live=%s loaded=%s" % [_live, _loaded])
	if _stand_in != null:
		_stand_in.start(prompt, max_tokens)
	else:
		## NO MODEL: accepted, and answered next idle with the fixed line --
		## never inside this call, so a caller can still await `done`.
		_no_voice_gen += 1
		_finish_no_voice.call_deferred(_no_voice_gen)
	_last_generate_accepted = true
	return true


## The no-model answer: exactly NO_VOICE, no tokens. Dropped when a cancel
## (or a newer request) moved the counter on.
func _finish_no_voice(gen: int) -> void:
	if gen != _no_voice_gen:
		return
	_on_offline_done(NO_VOICE)


func last_generate_accepted() -> bool:
	return _last_generate_accepted


## true while a stream holds the lane, including a cancelled native stream
## whose terminal callback has not arrived yet (generate() would refuse).
func busy() -> bool:
	return _generating


func cancel() -> void:
	if not _generating or _cancel_pending:
		return
	var result := _active_result
	_active_result = null
	if result != null:
		_rejected_results.append(result)
		_finish_rejected.call_deferred(result)
	generation_cancelled.emit()
	if _live:
		_cancel_pending = true
		_runtime.cancel()
	else:
		_generating = false
		_no_voice_gen += 1
		if _stand_in != null:
			_stand_in.cancel()


func _on_runtime_cancelled() -> void:
	if _starting:
		_on_runtime_cancelled.call_deferred()
		return
	if not _cancel_pending:
		return
	_cancel_pending = false
	_generating = false
	_live = false
	generation_idle.emit()


## Tokens from a stream we cancelled are dropped: the lane stays busy until
## the terminal (43548c8), but nothing of the old stream reaches listeners.
func _on_runtime_token(t: String) -> void:
	if _live and _generating and not _cancel_pending:
		token.emit(t)


func _on_runtime_done(text: String) -> void:
	if _starting:
		_on_runtime_done.call_deferred(text)
		return
	if not _generating or not _live:
		return
	if _cancel_pending:
		## A runtime that finished instead of confirming the cancel: this is
		## still the old stream's terminal. Discard its text, free the lane.
		_cancel_pending = false
		_generating = false
		_live = false
		generation_idle.emit()
		return
	_generating = false
	_live = false
	var result := _active_result
	_active_result = null
	done.emit(text)
	if result != null:
		result.done.emit(text)


func _on_offline_token(t: String) -> void:
	if not _live and _generating:
		token.emit(t)


func _on_offline_done(text: String) -> void:
	if _generating and not _live:
		_generating = false
		var result := _active_result
		_active_result = null
		done.emit(text)
		if result != null:
			result.done.emit(text)


# --- embedding --------------------------------------------------------------

## The MnnRuntime this node wraps, for callers that need the raw bridge.
func runtime() -> Object:
	return _runtime


## The text vector, or EMPTY when there is no embedder (absence over a fake:
## off device the runtime answers empty). A test's stand-in may answer instead
## when it carries embed()/embed_dim().
func embed(text: String) -> PackedFloat32Array:
	if not _runtime.available() and _stand_in != null and _stand_in.has_method("embed"):
		return _stand_in.embed(text)
	return _runtime.embed(text)


func embed_dim() -> int:
	if not _runtime.available() and _stand_in != null and _stand_in.has_method("embed_dim"):
		return int(_stand_in.embed_dim())
	return _runtime.embed_dim()
