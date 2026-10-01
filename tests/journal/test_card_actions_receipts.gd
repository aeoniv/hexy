extends SceneTree
## PORT SPLIT (s4 journal): the ActionReceipts half of tests/test_card_actions.gd
## -- the two receipt checks of run() ("wall durable", "cap readback") and the
## temp-file cleanup, unchanged. The card dispatch, the app's owners and the
## reward checks load scripts/glass/card_actions.gd, scripts/glass/app.gd,
## scripts/core/qwen/cards.gd, scripts/core/needs_edge.gd (shell/voice); they
## stay with the parent entry. Like the frozen file it passes silently: ck
## prints only on failure (push_error) and the exit code carries the verdict.
const R := preload("res://scripts/logic/journal/receipts.gd")
var fails := 0
func ck(x: bool, label: String) -> void:
	if not x:
		fails += 1
		push_error(label)
func _initialize() -> void:
	run()
	quit(1 if fails else 0)
func run() -> void:
	var path := "user://test_actions_%d.json" % Time.get_ticks_usec()
	var receipts := R.new(path)
	for i in 500: receipts.records.append({"event_id":str(i)})
	var saved: Dictionary = receipts.append({"type":"line","card_id":"test-id","state":"requested"})
	var reload := R.new(path)
	ck(saved.durable and saved.at > 1000000000000,"wall durable")
	ck(reload.load_records() and reload.records.size()==500 and reload.records[0].event_id=="1","cap readback")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
