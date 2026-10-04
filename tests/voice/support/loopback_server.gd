extends RefCounted
## A SMALL HTTP SERVER ON THE LOOPBACK ADDRESS, for the download's tests only
## (never in the app). It listens on 127.0.0.1 through TCPServer inside the test
## process, answers GET from a table of bytes the test made itself, and records
## every request, so a test can say what the real fetch code asked for and what
## it was answered. Nothing here leaves the machine: no real file, no real URL.
##
## It is polled by hand (poll()), never waited on: the test pumps this and the
## fetch's step() in one loop, so no thread and no wall-clock wait is needed.
##
##   files  path -> bytes served at it (a GET with `Range: bytes=N-` is answered
##          206 with a Content-Range, the way a real server does)
##   rules  path -> a Dictionary of what to do instead:
##            ignore_range  bool   answer 200 with the whole file to a range request
##            cut_at        int    send only this many body bytes, then close
##            hold          bool   with cut_at: keep the connection open, send nothing more
##            no_length     bool   answer with no Content-Length (the body ends when the server closes)
##            chunked       bool   answer with Transfer-Encoding: chunked, the body in 10,000-byte chunks
##            redirect      String 302 to this (a path, or a whole URL)
##            status        int    answer with this code and no body
##            stall         bool   read the request and never answer
##   requests  every request seen: {path, range, headers, code}

var port: int = 0
var files: Dictionary = {}
var rules: Dictionary = {}
var requests: Array = []
## Body bytes written per poll to one connection (a small value makes a slow link).
var write_chunk: int = 262144

var _server: TCPServer = TCPServer.new()
var _conns: Array = []


## Listen on a free loopback port. False when none could be had.
func start() -> bool:
	if _server.listen(0, "127.0.0.1") == OK and _server.get_local_port() > 0:
		port = _server.get_local_port()
		return true
	_server.stop()
	for p: int in range(47311, 47411):
		if _server.listen(p, "127.0.0.1") == OK:
			port = p
			return true
	return false


func stop() -> void:
	for c: Variant in _conns:
		((c as Dictionary)["peer"] as StreamPeerTCP).disconnect_from_host()
	_conns = []
	_server.stop()


func base() -> String:
	return "http://127.0.0.1:%d" % port


## The requests that asked for `path`.
func asked(path: String) -> Array:
	return requests.filter(func(r: Variant) -> bool: return String((r as Dictionary)["path"]) == path)


## Accept, read, answer: a little of each, never blocking.
func poll() -> void:
	while _server.is_connection_available():
		var peer: StreamPeerTCP = _server.take_connection()
		_conns.append({"peer": peer, "inbuf": PackedByteArray(), "out": PackedByteArray(),
			"sent": 0, "handled": false, "close_after": false})
	var keep: Array = []
	for c: Variant in _conns:
		if _service(c as Dictionary):
			keep.append(c)
	_conns = keep


func _service(c: Dictionary) -> bool:
	var peer: StreamPeerTCP = c["peer"]
	peer.poll()
	var alive: bool = peer.get_status() == StreamPeerTCP.STATUS_CONNECTED
	if alive and not bool(c["handled"]):
		var n: int = peer.get_available_bytes()
		var inbuf: PackedByteArray = c["inbuf"]
		if n > 0:
			var got: Array = peer.get_data(n)
			if int(got[0]) == OK:
				inbuf.append_array(got[1])
				c["inbuf"] = inbuf  # a packed array is copied on write: put it back
		var text: String = inbuf.get_string_from_ascii()
		if text.contains("\r\n\r\n"):
			c["handled"] = true
			_handle(c, text)
	if not alive:
		return false  # the client went away
	var out: PackedByteArray = c["out"]
	var sent: int = int(c["sent"])
	if sent < out.size():
		var w: Array = peer.put_partial_data(out.slice(sent, mini(out.size(), sent + write_chunk)))
		if int(w[0]) == OK:
			c["sent"] = sent + int(w[1])
	elif bool(c["close_after"]):
		peer.disconnect_from_host()  # a graceful close: what was sent is still delivered
		return false
	return true


func _handle(c: Dictionary, text: String) -> void:
	var lines: PackedStringArray = text.split("\r\n")
	var parts: PackedStringArray = lines[0].split(" ")
	var path: String = parts[1] if parts.size() > 1 else "/"
	var headers: Dictionary = {}
	for i: int in range(1, lines.size()):
		var colon: int = lines[i].find(":")
		if colon > 0:
			headers[lines[i].substr(0, colon).to_lower()] = lines[i].substr(colon + 1).strip_edges()
	var req: Dictionary = {"path": path, "range": String(headers.get("range", "")), "headers": headers, "code": 0}
	requests.append(req)
	var rule: Dictionary = rules.get(path, {})
	if bool(rule.get("stall", false)):
		req["code"] = -1
		return
	c["close_after"] = true
	if rule.has("status"):
		_answer(c, req, int(rule["status"]), {"Content-Length": "0"}, PackedByteArray())
		return
	if rule.has("redirect"):
		_answer(c, req, 302, {"Location": String(rule["redirect"]), "Content-Length": "0"}, PackedByteArray())
		return
	if not files.has(path):
		_answer(c, req, 404, {"Content-Length": "0"}, PackedByteArray())
		return
	var body: PackedByteArray = files[path]
	var size: int = body.size()
	var start: int = 0
	var ranged: bool = false
	var r: String = String(req["range"])
	if r.begins_with("bytes=") and r.ends_with("-") and not bool(rule.get("ignore_range", false)):
		start = int(r.substr(6, r.length() - 7))
		ranged = start > 0
	if ranged and start >= size:
		_answer(c, req, 416, {"Content-Range": "bytes */%d" % size, "Content-Length": "0"}, PackedByteArray())
		return
	var slice: PackedByteArray = body.slice(start)
	var head: Dictionary = {"Content-Length": str(slice.size())}
	if ranged:
		head["Content-Range"] = "bytes %d-%d/%d" % [start, size - 1, size]
	if rule.has("cut_at"):
		slice = slice.slice(0, int(rule["cut_at"]))
		if bool(rule.get("hold", false)):
			c["close_after"] = false  # send that much and then say nothing, connection open
	if bool(rule.get("no_length", false)):
		head.erase("Content-Length")
	if bool(rule.get("chunked", false)):
		head.erase("Content-Length")
		head["Transfer-Encoding"] = "chunked"
		slice = _chunked(slice)
	_answer(c, req, 206 if ranged else 200, head, slice)


## A body as HTTP/1.1 chunks of 10,000 bytes and the closing zero chunk.
func _chunked(body: PackedByteArray) -> PackedByteArray:
	var out: PackedByteArray = PackedByteArray()
	var i: int = 0
	while i < body.size():
		var n: int = mini(10000, body.size() - i)
		out.append_array(("%x\r\n" % n).to_utf8_buffer())
		out.append_array(body.slice(i, i + n))
		out.append_array("\r\n".to_utf8_buffer())
		i += n
	out.append_array("0\r\n\r\n".to_utf8_buffer())
	return out


func _answer(c: Dictionary, req: Dictionary, code: int, headers: Dictionary, body: PackedByteArray) -> void:
	req["code"] = code
	var head: String = "HTTP/1.1 %d X\r\n" % code
	for k: Variant in headers:
		head += "%s: %s\r\n" % [k, headers[k]]
	head += "Connection: close\r\n\r\n"
	c["out"] = head.to_utf8_buffer() + body
