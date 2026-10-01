extends SceneTree

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var wmn := Wmn.new()
	root.add_child(wmn)
	await process_frame
	wmn.keep_ledger = false
	wmn._take_figure("legacy", 12, {})
	var failures := 0
	for row in wmn.peers():
		if row.who == "legacy" and row.body_seen:
			failures += 1
	print("%s Head-only packet is not a Body receipt" % ("PASS" if failures == 0 else "FAIL"))
	wmn._take_figure("legacy", 12, {"body": 0})
	var known := false
	for row in wmn.peers():
		if row.who == "legacy":
			known = row.body_seen and row.body == 0
	if not known:
		failures += 1
	print("%s Explicit zero Body remains a valid figure" % ("PASS" if known else "FAIL"))
	wmn._take_figure("legacy", 12, {})
	var unknown := false
	for row in wmn.peers():
		if row.who == "legacy":
			unknown = not row.body_seen
	if not unknown:
		failures += 1
	print("%s Missing Body cannot refresh prior figure" % ("PASS" if unknown else "FAIL"))
	wmn.stop()
	wmn.queue_free()
	await process_frame
	quit(1 if failures else 0)
