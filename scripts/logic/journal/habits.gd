extends RefCounted

## intent.md D61; hb brief settles the yesterday grace and keeps D79 growth separate.
const HABIT_DAYS: int = 3

## Rows: {line: 1..6, day: local civil-day index}, already dated by the journal's
## owner. Adjacent indices are adjacent calendar dates, including month ends/DST.
## Supply the complete first-feed history; duplicate rows do not lengthen a run.
static func measure(rows: Array, today: int, habit_days: int = HABIT_DAYS) -> Dictionary:
	assert(habit_days > 0)
	var lines: Dictionary = {}
	var count: int = 0
	for line in range(1, 7):
		var days: Dictionary = {}
		for value: Variant in rows:
			if not value is Dictionary:
				continue
			var row: Dictionary = value
			if row.get("line") == line and row.get("day") is int and int(row.day) <= today:
				days[int(row.day)] = true
		var cursor: int = today if days.has(today) else today - 1
		var run: int = 0
		while days.has(cursor):
			run += 1
			cursor -= 1
		var habit: bool = run >= habit_days
		lines[line] = {"run": run, "habit": habit}
		if habit:
			count += 1
	return {"lines": lines, "count": count}
