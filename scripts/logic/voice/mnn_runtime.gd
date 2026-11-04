extends RefCounted
class_name MnnRuntime
## Alibaba MNN Runtime bridge for on-device Qwen LLM and GTE embeddings.
## Connects to the native IxMnn Android plugin on device. Off device there is no
## model and nothing pretends to be one (NO MOCK MODEL IN THE PRODUCT): chat
## answers "" (the voice says Voice.NO_VOICE instead, see mnn.gd) and embed
## answers an EMPTY vector (absent, dim 0). The tokenizer/template desktop
## helpers below are kept (deterministic shapes, never shown as speech).
## Integrates canonical ix64-hexy ModelStore for RAM-gated tiers (0.6B Floor, 0.8B Mid, 1.7B High).

const ModelStore = preload("res://scripts/logic/voice/model_store.gd")
const Seam = preload("res://scripts/logic/voice/seam.gd")

signal chat_token(text: String)
## The reasoning half of a streamed turn, separated from the speech. Emitted
## only while `_streaming`; a plugin with no `chat_thought` simply never fires.
signal chat_thought(text: String)
signal chat_done(text: String)
signal chat_cancelled
## Fires once, right after `_init` decides there is no usable native plugin
## and every `chat`/`embed` call will answer absent ("" / empty) instead. UI/logs
## that only check `backend_name()` after the fact can miss this; the signal
## and `is_mock()` below make the absence loud instead of silent.
## NAMES KEPT FROM THE FROZEN API (s2 voice): `mock_fallback_active`,
## `is_mock()` and `mock_reason()` now mean "no native runtime", not "a mock answers".
signal mock_fallback_active(reason: String)

const EMBED_MODEL := "gte-embedding-mnn"
const CHAT_MODEL := "qwen3-0.6b-mnn"
const QWEN_NO_THINK := " /no_think"

## THE AAR THIS SCRIPT WAS WRITTEN AGAINST, checked at attach by
## `scripts/seam.gd`. A stale ixmnn answers `has_singleton` true and then loses
## whichever new method this script needs, silently; the handshake is what turns
## that into one loud line and an honest mock.
##
## NAMED `REQUIRES`, NOT `NEEDS`. `NEEDS` is already the fly-brain's six need
## lines (`scripts/creature/reading_words.gd`), and one word cannot mean both.
const REQUIRES := "ixmnn/12"

## The plugin name and version this seam requires, split. Read by
## `tests/plugin_version_smoke.gd` so the handshake string can never rot into a
## shape `seam.gd` would compare but nobody could parse.
const REQUIRES_TAG := "mnn"

var _android: Object = null
## 0 until a real embedder says its width; off device it stays 0 (absent).
var _dim := 0
var _chat_ready := false
## (st2) An accepted chat_start the plugin is still loading on its worker.
var _chat_loading := false
## (st2) The last history count read, answered while the worker is busy.
var _last_history_count := 0
var _chat_model := ""
var _lane_info: Dictionary = {}
var _streaming := false
var _cancelled := false
var _can_stream := false

func _init() -> void:
	# Initialise default lane info
	_lane_info = ModelStore.resolve_chat_lane()
	_chat_model = _lane_info.get("dir", CHAT_MODEL)

	if Engine.has_singleton("IxMnn"):
		var node: Object = Engine.get_singleton("IxMnn")
		# THE VERSION HANDSHAKE, BEFORE A SINGLE SIGNAL IS CONNECTED. On a
		# mismatch `seam.gd` prints the loud line and we keep `_android` null,
		# which `available()` already reads as "run the mock". A mock that says
		# it is a mock beats a plugin that lies about its age.
		if not Seam.check(node, REQUIRES, REQUIRES_TAG):
			_warn_mock_fallback("stale ixmnn plugin (needs %s)" % REQUIRES)
			return
		_android = node
		_can_stream = _android.has_signal("chat_token") and _android.has_signal("chat_done")
		if _can_stream:
			_android.connect("chat_token", _on_plugin_token)
			_android.connect("chat_done", _on_plugin_done)
		if _android.has_signal("chat_thought"):
			_android.connect("chat_thought", _on_plugin_thought)
		if _android.has_signal("chat_loaded"):
			_android.connect("chat_loaded", _on_plugin_chat_loaded)
	else:
		_warn_mock_fallback("no IxMnn singleton (desktop/headless)")


## THE LOUD LINE. Called exactly once, from `_init`, whichever branch leaves
## `_android` null. `push_warning` so it survives outside logcat/print
## filters, plus the signal so a caller can surface it in UI rather than only
## in logs.
func _warn_mock_fallback(reason: String) -> void:
	## PORT EDIT (s2 voice): there is no mock LLM behind this any more; the
	## line says what is true. The signal keeps its frozen name for callers.
	push_warning("MnnRuntime: no native voice — %s" % reason)
	_mock_reason = reason
	# Deferred: this runs inside _init, before any caller could connect.
	mock_fallback_active.emit.call_deferred(reason)


var _mock_reason := ""

## Why there is no native runtime ("" when native). Latched so late listeners can poll.
func mock_reason() -> String:
	return _mock_reason

func _on_plugin_token(text: String) -> void:
	if _streaming and not _cancelled:
		chat_token.emit(text)

func _on_plugin_thought(text: String) -> void:
	if _streaming and not _cancelled:
		chat_thought.emit(text)

func _on_plugin_done(text: String) -> void:
	if not _streaming:
		return
	_streaming = false
	if _cancelled:
		_cancelled = false
		chat_cancelled.emit()
	else:
		chat_done.emit(text)

## (st2) The plugin's worker finished the load chat_start started.
func _on_plugin_chat_loaded(ok: Variant) -> void:
	_chat_loading = false
	_chat_ready = truthy(ok)


## (st3) A plugin's answer as a bool, whatever type the bridge handed back
## (a Kotlin Boolean can arrive as an int): null -> false, a number -> != 0.
static func truthy(v: Variant) -> bool:
	match typeof(v):
		TYPE_BOOL:
			return v
		TYPE_INT, TYPE_FLOAT:
			return v != 0
		TYPE_STRING, TYPE_STRING_NAME:
			return String(v).to_lower() in ["true", "1"]
	return false


## (st2) THE WORKER IS BUSY: a stream or a load holds the plugin's one chat
## worker, and a call that waits on it would hold the frame for seconds. Every
## read below answers its empty (or last) value at once instead.
func worker_busy() -> bool:
	return _streaming or chat_loading()


## (st2) True while an accepted chat_start is still loading on the worker
## (polled: the plugin's chat_ready turns true, or its chat_loading false).
func chat_loading() -> bool:
	if not _chat_loading:
		return false
	if _android == null:
		_chat_loading = false
		return false
	if truthy(_android.call("chat_ready")):
		_chat_loading = false
		_chat_ready = true
	elif not truthy(_android.call("chat_loading")):
		_chat_loading = false
		_chat_ready = false
	return _chat_loading


func cancel() -> void:
	if _streaming:
		# Native generation cannot be interrupted through this seam. Hold its
		# lane until its terminal callback, then discard that old completion.
		_cancelled = true

func available() -> bool:
	return _android != null and _android.call("runtime_ready")

## PORT EDIT (s2 voice): "none", not "mock", off device -- no mock model answers.
func backend_name() -> String:
	return "mnn" if available() else "none"

## True whenever there is no native runtime, so every chat/embed call below
## answers absent ("" / empty) rather than through the plugin. The flip side of `backend_name()`, named for
## callers that just need a boolean gate on UI/logs.
func is_mock() -> bool:
	return not available()

func model_info() -> Dictionary:
	return _lane_info

func tier_name() -> String:
	return str(_lane_info.get("tier", "Floor"))

func short_name() -> String:
	return str(_lane_info.get("short", "0.6b"))

func detected_ram_gb() -> float:
	return float(_lane_info.get("ram_gb", 0.0))

func is_gated() -> bool:
	return bool(_lane_info.get("gated_by_ram", false))

func embed_start(model_name: String = EMBED_MODEL) -> int:
	if worker_busy():
		return _dim
	if available():
		var ret: int = int(_android.call("embed_start", model_name))
		if ret > 0:
			_dim = ret
		return _dim
	## PORT EDIT (s2 voice): no runtime, no width (the frozen 64 was the mock's).
	_dim = 0
	return _dim

func embed_dim() -> int:
	return _dim

func embed(text: String) -> PackedFloat32Array:
	if worker_busy():
		return PackedFloat32Array()
	if available():
		var raw = _android.call("embed", text)
		if raw is PackedFloat32Array:
			return raw
	## PORT EDIT (s2 voice, owner decision "absence over a fake"): the frozen
	## fallback here was a sin(hash) pseudo-vector of MOCK_DIM floats -- a mock
	## embedding. No runtime, no vector: EMPTY. Tests stand an embedder in
	## through Mnn.use_stand_in (tests/voice/support/).
	return PackedFloat32Array()

func chat_start(model_name: String = "") -> bool:
	if model_name == "":
		_lane_info = ModelStore.resolve_chat_lane()
		_chat_model = _lane_info.get("dir", CHAT_MODEL)
	else:
		_chat_model = model_name
		
	print("HEXY_MNN: Resolving Chat Lane -> %s [%s Tier] (Pick: %s, RAM: %0.2f GB)" % [
		_chat_model,
		tier_name(),
		_lane_info.get("pick_reason", "direct"),
		detected_ram_gb()
	])
	
	if available():
		# (st2) ASYNC: the plugin starts the load on its worker and returns at
		# once (true: under way or up). Ready when chat_ready says so; an older
		# plugin that loaded in the call is ready here already.
		if not truthy(_android.call("chat_start", _chat_model)):
			_chat_ready = false
			_chat_loading = false
			return false
		_chat_ready = truthy(_android.call("chat_ready"))
		_chat_loading = not _chat_ready
		return true
	_chat_ready = true
	return true

func chat_ready() -> bool:
	chat_loading()
	return _chat_ready

func chat_model() -> String:
	return _chat_model if _chat_model != "" else CHAT_MODEL

func _format_prompt(prompt: String) -> String:
	if ModelStore.wants_no_think(_chat_model):
		return prompt + QWEN_NO_THINK
	return prompt

## Formats prompt with dynamic Drosophila biological state context
func format_biological_prompt(user_query: String, bio_telemetry: Dictionary) -> String:
	var mood_prefix := ""
	if not bio_telemetry.is_empty():
		var da := int(bio_telemetry.get("da", 0.5) * 100.0)
		var oa := int(bio_telemetry.get("oa", 0.5) * 100.0)
		var dfb := int(bio_telemetry.get("dfb", 0.2) * 100.0)
		var compass: String = bio_telemetry.get("compass_trigram", "Heaven 乾")
		var posture: String = bio_telemetry.get("posture", "Upright")
		var circadian: String = bio_telemetry.get("circadian_phase", "Day")
		mood_prefix = "[Organism State: DA=%d%%, OA=%d%%, Rest=%d%% | Heading: %s | Posture: %s | Phase: %s]\n" % [
			da, oa, dfb, compass, posture, circadian
		]
	return _format_prompt(mood_prefix + user_query)

## `cast_version` is the Q6 warm-state stamp the prompt was written under; the
## native side drops a kv-cache warmed under an older cube rather than answer
## for a figure the body has left. -1 means "don't care", which is the old
## behaviour exactly, and is also what a plugin without `chat_at` gets.
func chat(prompt: String, cast_version: int = -1) -> String:
	if available():
		if not _chat_ready:
			chat_start()
		var formatted := _format_prompt(prompt)
		# NO has_method HERE. A JNISingleton answers has_method FALSE for every
		# @UsedByGodot method it owns, so the guard that used to stand here took
		# the else branch on every real phone and silently dropped the Q6
		# cast-version cache guard. The handshake at `_init` is the only gate:
		# past it, `chat_at` exists because ixmnn/4 owns it.
		var res: String = str(_android.call("chat_at", formatted, cast_version))
		if res != "":
			return res
	## PORT EDIT (s2 voice): the frozen line here was a canned oracle sentence
	## ("The ancient Book of Changes whispers: ...") -- a mock model answer. No
	## model, no words: "" (a caller with no text falls back to its own static
	## line; Mnn never reaches this without a model).
	return ""

func chat_stream(prompt: String, cast_version: int = -1) -> bool:
	if _streaming:
		return false
	_cancelled = false
	if not _can_stream or not available():
		# Fallback simulation
		_streaming = true
		var response := chat(prompt, cast_version)
		# Keep the request open until the next idle frame so a caller can
		# connect/await the returned Signal, and cancellation can still win.
		_on_plugin_done.call_deferred(response)
		return true
	_streaming = true
	var formatted := _format_prompt(prompt)
	# Handshake-gated, not has_method-gated — see `chat()` above.
	var accepted: bool = bool(_android.call("chat_stream_at", formatted, cast_version))
	if not accepted:
		_streaming = false
	return accepted

## KNOB 2 (N8 step 7) / N10 step 4: NATIVE ENCODE. `frames` steps of the SAME
## `input` from a reset potential; the rates after the last step are returned.
##
## TWO PATHS, ONE ANSWER. On a phone with the canonical aar this is one post to
## the `ixmnn-ffbrain` thread (`IxMnn.ffbrain_encode` -> `FFBrain::encode`),
## which is `reset(); frames x step()` in C++ and nothing else. Everywhere else
## -- desktop, headless, an aar too old to own the method, a native network that
## is not the one `ref` was loaded from -- it is the ref path: `ref.reset()`
## then `frames` calls to `FlyConnectomeRef.step`. The two are the same five
## lines in the same order, so they agree to the float; that is the whole
## contract of `fly_connectome_ref.gd` and `tests/test_ffbrain_encode_ref_parity.gd`
## holds this seam to it.
##
## THE GATE IS NOT `has_method`. A JNISingleton answers `has_method` FALSE for
## every `@UsedByGodot` method it owns (see `chat()` above), so the plugin is
## probed the only way that works: call it once and look at what comes back. A
## missing method answers null, an unloaded network answers empty, and either
## one latches `_ffbrain_encode_native` off for the life of this runtime rather
## than paying for the same disappointment once per window.
##
## SHAPE IS THE SECOND GATE. The native lease holds ONE network -- the
## creature's, loaded by `fly_connectome.gd` from `ffbrain-flywire-v1`. A
## `FlySkillMemory` on some other pack must not be answered by it, so the
## neuron count has to match `ref.n` before a single native float is trusted.
##
## `ref` is an already-loaded `FlyConnectomeRef`. Resetting first is the
## contract `FlySkillMemory.encode` keeps: one window, one clean potential.
func ffbrain_encode(ref: RefCounted, input: PackedFloat32Array, frames: int, dt_ms: float = 4.0) -> PackedFloat32Array:
	var native: PackedFloat32Array = _ffbrain_encode_on_plugin(ref, input, frames, dt_ms)
	if not native.is_empty():
		return native
	ref.reset()
	var rates := PackedFloat32Array()
	for _f in range(frames):
		rates = ref.step(input, dt_ms)
	return rates


## True until the plugin has disappointed us once. See `ffbrain_encode`.
var _ffbrain_encode_ok := true


## The native half of [ffbrain_encode], or an EMPTY array meaning "use the ref
## path". Never raises: every way this can go wrong is a fallback, because a
## skill window that encodes differently on a phone is worse than a slow one.
func _ffbrain_encode_on_plugin(ref: RefCounted, input: PackedFloat32Array, frames: int, dt_ms: float) -> PackedFloat32Array:
	var empty := PackedFloat32Array()
	if not _ffbrain_encode_ok or frames <= 0 or ref == null:
		return empty
	if not available():
		return empty
	var want: int = int(ref.n)
	if want <= 0:
		return empty
	# The lease must be holding the SAME network this ref was loaded from.
	if int(_android.call("ffbrain_count")) != want:
		return empty
	var raw: Variant = _android.call("ffbrain_encode", input, frames, dt_ms)
	if not (raw is PackedFloat32Array):
		# null: an aar older than this seam. Stop asking.
		_ffbrain_encode_ok = false
		push_warning("MnnRuntime: ixmnn has no ffbrain_encode — skill windows encode on the ref path")
		return empty
	var out: PackedFloat32Array = raw
	if out.size() != want:
		return empty
	return out


static func cosine(a: PackedFloat32Array, b: PackedFloat32Array) -> float:
	if a.size() != b.size() or a.is_empty():
		return 0.0
	var dot := 0.0
	var norm_a := 0.0
	var norm_b := 0.0
	for i in range(a.size()):
		dot += a[i] * b[i]
		norm_a += a[i] * a[i]
		norm_b += b[i] * b[i]
	var denom := sqrt(norm_a) * sqrt(norm_b)
	return dot / denom if denom > 0.00001 else 0.0


# ── MNN ENGINE EXTENSIONS: TOKENIZER, SAMPLING, PERF & CONTEXT ──────────────
#
# Every one of these calls a method the ixmnn/4 aar owns. `REQUIRES` above is
# THE ONLY GATE. There is no second has_method fence, and there must not be: a
# JNISingleton answers `has_method` FALSE for every @UsedByGodot method it
# owns, so that fence fired on every real phone and sent the whole extension
# surface to the desktop mock while blaming a stale aar that was fine. If the
# handshake at `_init` passed at REQUIRES, every /2 method is called bare; if
# the singleton is absent (desktop, headless), `available()` is false and the
# mock below answers. Those are the two states, and there is no third.

## Desktop truth for the sampling knobs: the plugin does not own a getter, so
## the last values set are kept here and handed back by [get_sampling].
var _sampling_params := {
	"temperature": 0.7,
	"top_p": 0.9,
	"repetition_penalty": 1.15,
}

var _mock_history_count := 0
var _mock_vocab: Dictionary = {}
var _mock_inv_vocab: Dictionary = {}
var _last_perf := {
	"prompt_len": 0,
	"gen_seq_len": 0,
	"all_seq_len": 0,
	"prefill_ms": 0.0,
	"decode_ms": 0.0,
	"tps": 0.0,
	"status": 0,
}


## THE ONLY GATE, kept as a name so every extension below reads the same way.
## True means: a singleton is here and it passed the REQUIRES handshake, so the
## whole ixmnn/4 method surface may be called bare. False means desktop/headless
## and the mock answers. `method` is documentation for the reader, not a probe.
func _plugin_owns(method: String) -> bool:
	return available()


## TEST SEAM. Attaches `node` exactly the way `_init` attaches a real
## singleton — version handshake first, signals after — so a headless test can
## pin the on-device branch without an aar. Returns whether the handshake passed.
func _attach_plugin_for_test(node: Object) -> bool:
	_android = null
	_can_stream = false
	if node == null:
		return false
	if not Seam.check(node, REQUIRES, REQUIRES_TAG):
		return false
	_android = node
	_can_stream = node.has_signal("chat_token") and node.has_signal("chat_done")
	if _can_stream:
		node.connect("chat_token", _on_plugin_token)
		node.connect("chat_done", _on_plugin_done)
	if node.has_signal("chat_loaded"):
		node.connect("chat_loaded", _on_plugin_chat_loaded)
	return true


## True between `chat_stream()` and its `chat_done`.
func streaming() -> bool:
	return _streaming


## The same question `chat_ready()` answers, under the name the agent loop asks.
func chat_loaded() -> bool:
	return chat_ready()


## PORT EDIT (s2 voice): "none" off device (frozen: "mock_hash").
func embedding_name() -> String:
	return "mnn" if available() else "none"


## THE PROMPT SWITCH, FENCED BY FAMILY. True only for the Qwen3 line, the only
## line that reads `/no_think` as a command rather than as words. The dash does
## the work: "qwen3-" excludes "qwen3.5-0.8b-mnn", which has no such switch.
static func _wants_no_think(dir: String) -> bool:
	return dir.begins_with("qwen3-")


## Splits a reply into its reasoning (`<think>...</think>`) and its speech.
## Pure, so a test can pin the shape without owning a model.
static func partition_think(text: String) -> Dictionary:
	var open_tag := "<think>"
	var close_tag := "</think>"
	var b := text.find(open_tag)
	var e := text.find(close_tag)
	if b == -1:
		return {"thought": "", "speech": text.strip_edges()}
	if e == -1 or e < b:
		return {
			"thought": text.substr(b + open_tag.length()).strip_edges(),
			"speech": text.substr(0, b).strip_edges(),
		}
	var thought := text.substr(b + open_tag.length(), e - (b + open_tag.length()))
	var speech := text.substr(0, b) + text.substr(e + close_tag.length())
	return {"thought": thought.strip_edges(), "speech": speech.strip_edges()}


## THE MOCK'S TOKENS, a pure function so a test can pin the shape of a stream.
## Words with their trailing space kept on the chunk — the shape a real
## tokenizer produces, and therefore the shape a sentence splitter must survive.
static func stream_chunks(text: String) -> Array:
	var out: Array = []
	var cur := ""
	for i in text.length():
		var c := text[i]
		cur += c
		if c == " " or c == "\n":
			out.append(cur)
			cur = ""
	if cur != "":
		out.append(cur)
	return out


## Encodes a prompt into model token ids. The mock keeps a growing word->id
## vocabulary, so the same word is the same id for the life of the runtime.
func tokenize(text: String) -> PackedInt32Array:
	if _plugin_owns("tokenize") and worker_busy():
		return PackedInt32Array()
	if _plugin_owns("tokenize"):
		# The engine marshals a Kotlin IntArray as PackedInt32Array, but an older
		# aar may hand back a plain Array; both are accepted rather than assumed.
		var raw: Variant = _android.call("tokenize", text)
		if raw is PackedInt32Array:
			return raw
		var ids := PackedInt32Array()
		if raw is Array:
			var arr: Array = raw
			ids.resize(arr.size())
			for i in arr.size():
				ids[i] = int(arr[i])
		return ids
	var out := PackedInt32Array()
	for w in text.split(" ", false):
		var lower := String(w).to_lower().strip_edges()
		if lower == "":
			continue
		if not _mock_vocab.has(lower):
			var new_id := 1000 + int(_mock_vocab.size())
			_mock_vocab[lower] = new_id
			_mock_inv_vocab[new_id] = lower
		out.append(int(_mock_vocab[lower]))
	return out


## Decodes one token id back into text. Round-trips whatever [tokenize] made.
func detokenize(token_id: int) -> String:
	if _plugin_owns("detokenize") and worker_busy():
		return ""
	if _plugin_owns("detokenize"):
		return String(_android.call("detokenize", token_id))
	if _mock_inv_vocab.has(token_id):
		return String(_mock_inv_vocab[token_id]) + " "
	return "[tok_%d] " % token_id


## Native execution telemetry: prefill/decode latency, tokens per second and the
## three sequence lengths. Milliseconds out, microseconds in.
func get_perf() -> Dictionary:
	if _plugin_owns("get_perf") and not worker_busy():
		var parsed: Variant = JSON.parse_string(String(_android.call("get_perf")))
		if parsed is Dictionary:
			var d: Dictionary = parsed
			var p_us := float(d.get("prefill_us", 0))
			var d_us := float(d.get("decode_us", 0))
			var gen_len := int(d.get("gen_seq_len", 0))
			var tps := 0.0
			if d_us > 0.0 and gen_len > 0:
				tps = (float(gen_len) * 1000000.0) / d_us
			_last_perf = {
				"prompt_len": int(d.get("prompt_len", 0)),
				"gen_seq_len": gen_len,
				"all_seq_len": int(d.get("all_seq_len", 0)),
				"prefill_ms": p_us / 1000.0,
				"decode_ms": d_us / 1000.0,
				"tps": snappedf(tps, 0.1),
				"status": int(d.get("status", 0)),
			}
	return _last_perf.duplicate()


## Sets runtime sampling. The clamps are this seam's, not the plugin's, so the
## mock and the phone agree about what a legal temperature is.
func set_sampling(temperature: float, top_p: float = 0.9, repetition_penalty: float = 1.15) -> bool:
	_sampling_params["temperature"] = clampf(temperature, 0.05, 2.0)
	_sampling_params["top_p"] = clampf(top_p, 0.1, 1.0)
	_sampling_params["repetition_penalty"] = clampf(repetition_penalty, 1.0, 2.0)
	if _plugin_owns("set_sampling"):
		return bool(_android.call("set_sampling",
			_sampling_params["temperature"],
			_sampling_params["top_p"],
			_sampling_params["repetition_penalty"]))
	return true


func get_sampling() -> Dictionary:
	return _sampling_params.duplicate()


## How many tokens of context history the session is carrying.
func get_history_count() -> int:
	if _plugin_owns("get_history_count"):
		if not worker_busy():
			_last_history_count = int(_android.call("get_history_count"))
		return _last_history_count
	return _mock_history_count


## Trims the sliding window [begin, end) out of the kv-cache, so a long turn on
## a phone does not grow until the OS takes the process away.
func trim_history(begin: int, end: int) -> bool:
	if _plugin_owns("trim_history"):
		return bool(_android.call("trim_history", begin, end))
	_mock_history_count = maxi(0, _mock_history_count - maxi(0, end - begin))
	return true


## Formats a prompt with the model's own ChatML template. The mock writes the
## Qwen shape by hand so a caller can be tested against a real-looking string.
func apply_template(prompt: String) -> String:
	if _plugin_owns("apply_template") and worker_busy():
		return ""
	if _plugin_owns("apply_template"):
		return String(_android.call("apply_template", prompt))
	return "<|im_start|>user\n" + prompt.strip_edges() + "<|im_end|>\n<|im_start|>assistant\n"


## PORT EDIT (s2 voice): the frozen desktop fallbacks `_mock_chat` ("[mock]
## heard: ...") and `_mock_embed` (a hash pseudo-vector) are gone -- mock
## models, and nothing called them.
