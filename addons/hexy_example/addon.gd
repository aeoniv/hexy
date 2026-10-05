extends HexyAddon

## HEXY_EXAMPLE -- a tiny "csi sensors" style mock add-on, and nothing more.
##
## It declares one door ("wifi"), reads "/body" so it can shape its guess
## around what the body is already doing, and writes a Sense on "/sense/wifi"
## -- one made-up "how crowded the wifi looks" number, published as an
## antenna organ. Used by tests/senses/test_addon_bus_example.gd (frozen name:
## tests/test_addon_bus.gd) to prove the contract end to end: a real add-on's
## Sense reaches the brain and a Body on "/body" changes because of it.
##
## NOTHING IN THE APP CALLS sample(): the add-on holds its door and listens, and
## says nothing until a reader (or a test) hands it a number. A made-up value
## never reaches the bus on its own.

## PORT CUT (as hexy_sight): the frozen file typed its bus as HexyTopic, read
## HexyTopic.TOPIC_BODY / TOPIC_SENSE and called HexyMsg.sense (scripts/core/
## topic.gd, msg.gd: mesh). An add-on is senses and may not load mesh: the topic
## names are spelled here, the same strings, the bus is duck typed, and the
## schema is HexyAddon.msg_schema, handed in by the shell. With none handed in
## sample() shapes and publishes nothing (it answers false).
const TOPIC_BODY := "/body"
const TOPIC_SENSE := "/sense"

const DOOR := "wifi"

var _topic: Object = null
var _broker = null
var _sub_id: int = -1
var _last_body: Dictionary = {}
var _ticks: int = 0


func doors() -> PackedStringArray:
	return PackedStringArray([DOOR])


func reads() -> PackedStringArray:
	return PackedStringArray([TOPIC_BODY])


func writes() -> PackedStringArray:
	return PackedStringArray(["%s/%s" % [TOPIC_SENSE, DOOR]])


func version() -> String:
	return "1"


func attach(bus: Dictionary) -> void:
	_topic = bus.get("topic", null) as Object
	_broker = bus.get("broker", null)
	if _broker != null:
		_broker.acquire(DOOR, addon_name())
	if _topic != null:
		_sub_id = int(_topic.subscribe(TOPIC_BODY, _on_body))


func detach() -> void:
	if _topic != null and _sub_id >= 0:
		_topic.unsubscribe(_sub_id)
	_sub_id = -1
	if _broker != null:
		_broker.release_door(DOOR)
	_broker = null
	_topic = null
	_last_body = {}


func _on_body(msg: Dictionary) -> void:
	_last_body = msg


## THE ONE READING: a made-up "wifi crowding" number, published as an
## antenna Sense -- the mushroom body listens to antenna, so this is what
## reaches the brain in the test.
func sample(t_ns: int, crowding: float) -> bool:
	_ticks += 1
	if _topic == null or HexyAddon.msg_schema == null:
		return false
	return bool(_topic.publish(TOPIC_SENSE,
		HexyAddon.msg_schema.sense("antenna", DOOR, t_ns, clampf(crowding, 0.0, 1.0), {})))


func view() -> Control:
	var label := Label.new()
	label.name = "WifiLabel"
	label.text = "wifi · %d samples" % _ticks
	return label
