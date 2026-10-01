extends HexyAddon

## HEXY_SIGHT -- declares the canonical `eye` door (HEXY.md Cards, N15 §5).
##
## Until this add-on existed no add-on declared `eye`, so HexyAddons.doors()
## never carried it and the `[doors:]` line stayed silent on device
## (ping-gemini-ixbody-doors.md). This add-on only declares the door and
## reads "/body"; it holds no camera. Whether the eye is open is the
## broker's word (front_lens / back_lens held), read by glass/app.gd
## _needs_ctx. It writes one honest "declared, no reader" Sense at attach.

const DOOR := "eye"
const ORGAN := "compound_eye"

## PORT CUT (s2 learning, as hexy_ecoloc in s3 mesh): the frozen file typed its
## bus as HexyTopic, read HexyTopic.TOPIC_BODY / TOPIC_SENSE and called
## HexyMsg.sense (scripts/core/topic.gd, msg.gd: mesh). An add-on is senses and
## may not load mesh: the topic names are spelled here, the same strings, the
## bus is duck typed, and the schema is HexyAddon.msg_schema, handed in by the
## shell. With none handed in the attach-time "declared, no reader" Sense is
## not published; the door is still declared and /body still read.
const TOPIC_BODY := "/body"
const TOPIC_SENSE := "/sense"

var _topic: Object = null
var _broker = null
var _sub_id: int = -1
var _last_body: Dictionary = {}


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
	if _topic != null:
		_sub_id = int(_topic.subscribe(TOPIC_BODY, _on_body))
		if HexyAddon.msg_schema != null:
			_topic.publish(TOPIC_SENSE, HexyAddon.msg_schema.sense(ORGAN, DOOR,
				Time.get_ticks_usec() * 1000, 0.0, {"source": "none"}))


func detach() -> void:
	if _topic != null and _sub_id >= 0:
		_topic.unsubscribe(_sub_id)
	_sub_id = -1
	_broker = null
	_topic = null
	_last_body = {}


func _on_body(msg: Dictionary) -> void:
	_last_body = msg


func view() -> Control:
	var label := Label.new()
	label.name = "EyeLabel"
	label.text = "eye · declared"
	return label
