extends "res://ui/face.gd"
## 01 Hexy (face-f): no word and no button on the face (the console's core()
## is an empty span: extras.ts:300, interface.test.ts:937-962). The creature
## is the 3D stage the scene host (ui/cube_view.gd) shows in the disc, framed
## inside the creature circle; a touch on a strut says its line in the chat,
## a tip stops the touch, anywhere else in the disc says the ask. The words
## the model's view still carries (the missing pack line, what is fed, the
## receipts) are for the chat, never drawn here. No radar on 01.


func build(_v: Dictionary) -> void:
	pass
