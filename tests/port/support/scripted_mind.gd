extends RefCounted
## (port batch 7) test support: the desktop half of ix64-hexy scripts/brain/mnn_runtime.gd that
## the agent suites drive (cancel L173-177, chat_start L214-224 off device, chat L242-250, chat_stream L260-292,
## stream_chunks L303-314, set_scripted L325-329, scripted_left L331-332, partition_think
## L357-370, _mock_chat L450-455), verbatim with the `available()` (plugin) branches dropped.
## The port's MnnRuntime has no mock (NO MOCK MODEL IN THE PRODUCT), so the suites' scripted
## fake lives here, in tests only.

signal chat_token(text: String)
signal chat_thought(text: String)
signal chat_done(text: String)

const CHAT_MODEL := "qwen3-0.6b-mnn"

var _chat_ready := false
var _chat_model := ""
var _streaming := false
var _scripted: Array[String] = []


func chat_start(dir: String = "") -> bool:
	if dir == "":
		dir = CHAT_MODEL
	_chat_model = dir
	_chat_ready = true
	return true


func chat_ready() -> bool:
	return _chat_ready


func available() -> bool:
	return false


func chat(prompt: String) -> String:
	if not _chat_ready:
		return ""
	return _mock_chat(prompt)


func chat_stream(prompt: String) -> bool:
	if _streaming:
		return false
	if not _chat_ready:
		return false
	_streaming = true
	var whole := _mock_chat(prompt)
	var part := partition_think(whole)
	if part["thought"] != "":
		for chunk: String in stream_chunks(String(part["thought"])):
			if not _streaming:
				return true
			chat_thought.emit(chunk)
	for chunk: String in stream_chunks(String(part["speech"])):
		if not _streaming:
			return true
		chat_token.emit(chunk)
	_streaming = false
	chat_done.emit(String(part["speech"]))
	return true


func streaming() -> bool:
	return _streaming


func cancel() -> void:
	if not _streaming:
		return
	print("mnn: stream cancelled — a late chat_done will be ignored")
	_streaming = false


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


func set_scripted(lines: Array) -> void:
	_scripted = []
	for l: Variant in lines:
		_scripted.append(String(l))


func scripted_left() -> int:
	return _scripted.size()


static func partition_think(text: String) -> Dictionary:
	var open_tag := "<think>"
	var close_tag := "</think>"
	var b := text.find(open_tag)
	var e := text.find(close_tag)
	if b == -1:
		return {"thought": "", "speech": text.strip_edges()}
	if e == -1 or e < b:
		var thought_part := text.substr(b + open_tag.length()).strip_edges()
		var speech_part := text.substr(0, b).strip_edges()
		return {"thought": thought_part, "speech": speech_part}
	var thought_part := text.substr(b + open_tag.length(), e - (b + open_tag.length())).strip_edges()
	var speech_part := (text.substr(0, b) + text.substr(e + close_tag.length())).strip_edges()
	return {"thought": thought_part, "speech": speech_part}


func _mock_chat(prompt: String) -> String:
	if not _scripted.is_empty():
		return _scripted.pop_front()
	if prompt.strip_edges().is_empty():
		return ""
	return "[mock] heard: " + prompt.strip_edges().left(60)
