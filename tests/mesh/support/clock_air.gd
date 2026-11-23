extends "res://tests/mesh/support/air.gd"
## B11 stand-in radios. World time is test input, never a product clock.
## Directional delay: 8..12 ms, plus 4 ms for lower -> higher endpoint.
## Clock crystals: -20, +15, +35, -10 ppm; initial gaps: 7 ms to 3 hours.
var world_ms: int = 0
var shift_ms: int = 0
var offsets: Array = [10000, 10007, 10810000, 7200000]
var ppm: Array = [-20.0, 15.0, 35.0, -10.0]
var delayed: Array = []
var serial: int = 0
var clock_messages: int = 0
var wire_bad: int = 0
var delay_min_ms: int = 8
var delay_jitter_ms: int = 5
var delay_forward_ms: int = 4


func local_ms(index: int, at: int) -> int:
	return shift_ms + int(offsets[index]) + int(round(float(at) * (1.0 + float(ppm[index]) / 1000000.0)))


func use_phone(index: int, at: int) -> void:
	Clock.use(Clock.fake(local_ms(index, at), 1790000000000 + local_ms(index, at)))


func _send(from: Link, json: String, except_ep: String = "") -> void:
	var packet: Dictionary = JSON.parse_string(json)
	if String(packet.get("kind", "")) == "wmn-room-clock/1":
		clock_messages += 1
		if int(packet.get("t0", 0)) != 1 or String(packet.get("sg", "")) == "":
			wire_bad += 1
	serial += 1
	var a: int = _links.find(from)
	for ep in from.peers:
		if String(ep) == except_ep:
			continue
		var to: Link = from.peers[ep]
		var b: int = _links.find(to)
		var delay: int = delay_min_ms + ((serial * 7 + a * 3 + b * 5) % delay_jitter_ms) \
			+ (delay_forward_ms if a < b else 0)
		delayed.append({"due": world_ms + delay, "to": to, "from": from.endpoint, "json": json, "index": b})


func advance(at: int) -> void:
	while true:
		var first: int = -1
		for i in range(delayed.size()):
			if int(delayed[i].due) <= at and (first < 0 or int(delayed[i].due) < int(delayed[first].due)):
				first = i
		if first < 0:
			break
		var m: Dictionary = delayed[first]
		delayed.remove_at(first)
		world_ms = int(m.due)
		use_phone(int(m.index), world_ms)
		if m.to.running and m.to.peers.has(m.from):
			m.to.event_received.emit(String(m.from), String(m.json))
	world_ms = at
