extends SceneTree
## NEGATIVE CONTROL for tests/integration/test_clean_exit.gd: leaves one Node
## unfreed (not in the tree) and quits, so the engine reports a leak at exit.
## Not a test (the runner collects test_*.gd only).

var _kept: Node = null


func _initialize() -> void:
	_kept = Node.new()
	quit(0)
