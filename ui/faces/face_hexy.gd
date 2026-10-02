extends "res://ui/face.gd"
## 01 Hexy (extras.ts FACES.core), the flat .core-wrap content over the 3D
## core: without the brain pack, .fc-empty.core-empty: "no brain yet —
## download the pack" and the Download pack button (data-do download). The
## tensegrity itself is drawn by ui/cube_view.gd in 3D.
## A tap anywhere else on it raises today's ask (engine.ts: a tap on the
## face content raises the state's component).


func build(v: Dictionary) -> void:
	if bool(v.get("absent", false)):
		missing(String(v["line"]), String(v["button"]), {"do": "download", "pack": "brain"})
