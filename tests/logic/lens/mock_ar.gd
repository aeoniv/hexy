extends Object
## Stand-in for the IxAr singleton.
signal anchors_changed(json: String)

var ver := "ixar/2"
var why := ""
var list: Array = []
var calls: Array[String] = []

func version() -> String: return ver
func support_reason() -> String: return why
func start(room: String) -> String:
	calls.append("start:" + room)
	return why
func stop() -> void: calls.append("stop")
func place_anchor() -> String:
	var id := "a%d" % list.size()
	list.append({"id": id, "x": 0.5, "y": 0.0, "z": -1.0, "distance": 1.1, "tracking": "tracking"})
	anchors_changed.emit(JSON.stringify(list))
	return id
func anchors() -> String: return JSON.stringify(list)
