extends SceneTree
## NO MOCK MODEL IN THE PRODUCT (this repo's own test, not a frozen one).
##
## The binding record (port-map: "mnn.gd: remove the MockLlm fallback; no
## model -> the static line"; contracts absent.card: "no card is raised without
## a model; the line says 'Hexy · no voice yet — download the pack'"):
##   1. no product file under scripts/ names MockLlm or carries mock_llm.gd;
##   2. with no model pack and nothing stood in, Mnn is unavailable, says
##      backend "none", and generate() answers exactly Voice.NO_VOICE, with no
##      tokens, next idle (not inside the call), live() false;
##   3. Qwen stores and publishes exactly that line and reply_to_card() of it
##      is no card; the runtime has no canned chat line either;
##   4. a cancel before the idle frame drops the no-voice answer;
##   5. Voice.speak (the ring's door) still says the fixed line, available
##      false, card null;
##   6. no embedder, no vector: Mnn/MnnRuntime.embed answer EMPTY (dim 0,
##      embedding_name "none") -- absence over a fake -- and a test stand-in
##      with embed() is the only way a vector appears off device;
##   7. with nothing handed in (Qwen.config null) a two-sentence answer reaches
##      the store cut to one sentence (the frozen config defaults).

const VoiceScript = preload("res://scripts/logic/voice/voice.gd")
const MnnRuntimeScript = preload("res://scripts/logic/voice/mnn_runtime.gd")
const HexyStoreScript = preload("res://scripts/logic/journal/store.gd")

var failed: bool = false


## A stand-in that answers a two-sentence reply and carries an embedder.
class TwoSentences extends Node:
	signal token(t: String)
	signal done(text: String)
	func start(_prompt: String, _max_tokens: int = 80) -> void:
		_finish.call_deferred()
	func _finish() -> void:
		done.emit("The light is low. The room is quiet.")
	func cancel() -> void:
		pass
	func embed(_text: String) -> PackedFloat32Array:
		return PackedFloat32Array([1.0, 0.0])
	func embed_dim() -> int:
		return 2


func _initialize() -> void:
	await _run()
	quit(1 if failed else 0)


func _run() -> void:
	# 1. The product carries no mock model.
	var hits: PackedStringArray = PackedStringArray()
	_scan("res://scripts", hits)
	check(hits.is_empty(), "no file under scripts/ names MockLlm or mock_llm.gd %s" % str(hits))
	check(not FileAccess.file_exists("res://scripts/logic/voice/mock_llm.gd"), "mock_llm.gd is not a product file")
	check(VoiceScript.NO_VOICE == "Hexy · no voice yet — download the pack", "the fixed line is the record's line")
	check(Mnn.NO_VOICE == VoiceScript.NO_VOICE, "Mnn speaks voice.gd's line, not a copy of its own")

	# 2. Mnn with no model.
	var m: Mnn = Mnn.new()
	root.add_child(m)
	await process_frame
	check(not m.available(), "headless: no model")
	check(m.backend_name() == "none", "backend is 'none', not 'mock'")
	check(m.get_children().is_empty(), "no mock node rides along")
	var tokens: Array[String] = []
	m.token.connect(func(t: String) -> void: tokens.append(t))
	var heard: Array[String] = []
	var sig: Signal = m.generate("figure 1 Creative; machine: the room is still; human: the breath is slow", 40)
	sig.connect(func(t: String) -> void: heard.append(t))
	check(m.last_generate_accepted() and m.busy() and heard.is_empty(),
		"accepted, and not answered inside the call")
	await process_frame
	check(heard == [VoiceScript.NO_VOICE], "generate() answers exactly the fixed line (%s)" % str(heard))
	check(tokens.is_empty() and not m.live() and not m.busy(), "no tokens, not live, lane free")

	# 4. Cancel before the idle frame drops it.
	var late: Array[String] = []
	m.done.connect(func(t: String) -> void: late.append(t))
	var cancelled: Signal = m.generate("anything")
	var terminal: Array[String] = []
	cancelled.connect(func(t: String) -> void: terminal.append(t))
	m.cancel()
	await process_frame
	await process_frame
	check(terminal == [""] and late.is_empty() and not m.busy(),
		"a cancelled no-voice request resolves empty and never says the line")

	# 3. Qwen with no model.
	var store: Node = HexyStoreScript.new()
	var qwen: Qwen = Qwen.new()
	root.add_child(store)
	root.add_child(qwen)
	store.set_head({"bits": 63, "moving": 1})
	store.set_last_flip({"line": 0, "to_yang": true, "reason": "body line lit", "when": 7})
	qwen.bind(store, m)
	var answers: Array[String] = []
	qwen.answer_ready.connect(func(a: String) -> void: answers.append(a))
	qwen.ask("What is this moment?")
	await process_frame
	await process_frame
	check(answers.size() >= 1 and answers[answers.size() - 1] == VoiceScript.NO_VOICE,
		"Qwen publishes exactly the fixed line (%s)" % str(answers))
	check(store.answer == VoiceScript.NO_VOICE, "and stores it as the answer")
	check(qwen.reply_to_card(VoiceScript.NO_VOICE).is_empty(),
		"reply_to_card(fixed line) is no card, even with a figure and a turned line")
	check(not qwen.reply_to_card("the foot settles.").is_empty(),
		"control: a real sentence with the same context does make a card")
	var rt: MnnRuntimeScript = MnnRuntimeScript.new()
	check(rt.chat("figure 1") == "" and rt.backend_name() == "none",
		"the runtime has no canned chat line off device")
	store.queue_free()
	qwen.queue_free()
	m.queue_free()

	# 6. Embedding: absent, not faked.
	var bare: Mnn = Mnn.new()
	root.add_child(bare)
	var rt2: MnnRuntimeScript = MnnRuntimeScript.new()
	check(rt2.embed("hello").is_empty() and rt2.embed_start() == 0 and rt2.embed_dim() == 0,
		"MnnRuntime.embed off device is EMPTY, width 0 (no sin(hash) vector)")
	check(rt2.embedding_name() == "none", "embedding_name says 'none', not 'mock_hash'")
	check(bare.embed("hello").is_empty() and bare.embed_dim() == 0, "Mnn.embed off device is EMPTY too")
	var two := TwoSentences.new()
	bare.use_stand_in(two)
	check(bare.embed("hello") == PackedFloat32Array([1.0, 0.0]) and bare.embed_dim() == 2,
		"only a test stand-in can answer a vector off device")

	# 7. One sentence on the glass with nothing handed in.
	check(Qwen.config == null, "no config handed in")
	var store2: Node = HexyStoreScript.new()
	var qwen2: Qwen = Qwen.new()
	root.add_child(store2)
	root.add_child(qwen2)
	qwen2.bind(store2, bare)
	var said: Array[String] = []
	qwen2.answer_ready.connect(func(a: String) -> void: said.append(a))
	qwen2.ask("What is this moment?")
	await process_frame
	await process_frame
	check(said == ["The light is low."] and store2.answer == "The light is low.",
		"a two-sentence answer is cut to one with nothing handed in (%s)" % str(said))
	store2.queue_free()
	qwen2.queue_free()
	bare.queue_free()

	# 5. The ring's door.
	var spoken: Dictionary = VoiceScript.new().speak({"H": null, "X": null, "d": null})
	check(not spoken.available and spoken.card == null and spoken.line == VoiceScript.NO_VOICE,
		"Voice.speak: the fixed line, available false, card null")
	await process_frame


func _scan(dir: String, hits: PackedStringArray) -> void:
	var d := DirAccess.open(dir)
	if d == null:
		return
	for f in d.get_files():
		if f.ends_with(".gd"):
			var path: String = dir.path_join(f)
			var src: String = FileAccess.get_file_as_string(path)
			var code: String = ""
			for line in src.split("\n"):
				var t: String = line.strip_edges()
				if not t.begins_with("#"):
					code += line + "\n"
			if code.contains("MockLlm") or code.contains("mock_llm.gd"):
				hits.append(path)
	for sub in d.get_directories():
		_scan(dir.path_join(sub), hits)


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true
