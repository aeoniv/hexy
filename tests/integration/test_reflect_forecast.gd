extends SceneTree
## Named fixture: rf11_repeat_20500. Five recorded local days repeat the
## same hourly figures; the sixth day at 10:00 forecasts 16:00 from DTW.
const TickTime = preload("res://scripts/integration/tick_time.gd")
const History = preload("res://scripts/logic/journal/lines_history.gd")
const Model = preload("res://scripts/integration/screen_model.gd")
const Face = preload("res://ui/faces/face_reflect.gd")
const Forecast = preload("res://scripts/logic/q6/oracle_forecast.gd")
const Scratch = preload("res://tests/support/scratch.gd")
var failed: bool = false

class MemoryHistory extends History:
	func save() -> bool:
		return true

func _initialize() -> void:
	var clock: Clock = Clock.fake(0, (20500 + 5) * 86400000 + 10 * 3600000, 0)
	var history = MemoryHistory.new("user://rf11_repeat_20500.json", false)
	var time = TickTime.new(clock, history, "user://rf11_absent_birth.json")
	var model = Model.new()
	model.state = 7
	var empty: Dictionary = time.tick(null, null)
	check(empty.forecast_today.history == 0 and not empty.forecast_today.has("figure"), "no history produces no forecast")
	model.update(empty, 0)
	model.face_tap({"do": "rf_today"}, 0)
	check(model.chat_line(0).text.contains("no recorded history"), "empty history is said plainly")
	for day in range(20500, 20506):
		for hour in range(24 if day < 20505 else 11):
			history.record(levels(hour), day, hour)
	time = TickTime.new(clock, history, "user://rf11_absent_birth.json")
	var tick: Dictionary = time.tick(null, figure(10))
	var today: Dictionary = tick.forecast_today
	check(today.get("figure") == figure(16) and today.get("method") == "stretch", "rf11_repeat_20500 forecasts recorded 16:00 figure using DTW")
	check(today.get("made") == 20505 * 24 + 10 and today.get("for") == 20505 * 24 + 16 and today.get("ahead") == 6,
		"today uses HORIZONS today and the recorded date")
	check(today.history == 131 and today.score == null, "history count is real; no score before the due reading")
	model.update(tick, 1)
	model.face_tap({"do": "rf_today"}, 1)
	check(model.chat_view().bubbles.any(func(row): return row.text.contains("Later today: figure %d" % figure(16))), "forecast result is a visible reading")
	check(today.get("distinct") > 1, "rf12: the varied history reports many distinct figures")
	check(not model.chat_view().bubbles.any(func(row): return row.text.contains("Every one of the")), "rf12: a varied history never says every hour was one figure")
	var flat = MemoryHistory.new("user://rf12_flat_20500.json", false)
	for day in range(20500, 20506):
		for hour in range(24 if day < 20505 else 11):
			flat.record([0.2, 0.2, 0.2, 0.2, 0.2, 0.2], day, hour)
	var flat_time = TickTime.new(clock, flat, "user://rf11_absent_birth.json")
	var flat_tick: Dictionary = flat_time.tick([0.2, 0.2, 0.2, 0.2, 0.2, 0.2], 0)
	var flat_today: Dictionary = flat_tick.forecast_today
	check(flat_today.get("figure") == 0 and flat_today.get("history") == 131 and flat_today.get("distinct") == 1 and flat_today.get("now") == 0,
		"rf12: a flat figure 0 history of the same shape forecasts a true 0 and says it is flat")
	var flat_model = Model.new()
	flat_model.state = 7
	flat_model.update(flat_tick, 3)
	flat_model.face_tap({"do": "rf_today"}, 3)
	check(flat_model.chat_view().bubbles.any(func(row): return row.text == "Later today: figure 0. Every one of the 131 recorded hours read figure 0."),
		"rf12: later today figure 0 on a flat history is said as flat")
	var face = Face.new()
	face.size = Vector2(388, 388)
	face.show_view(model.face_view(7), 1)
	check(not face.hits.any(func(h): return h.action.get("do") == "rf_fore") and model.face_view(7).get("rw", {}).has("forecast"), "(gd7) the forecast stays in the view, no later cell on the face")
	var n: int = history.forecasts().filter(func(f): return f.get("horizon") == "today").size()
	time.tick(null, figure(10))
	check(history.forecasts().filter(func(f): return f.get("horizon") == "today").size() == n, "same hour keeps one forecast")
	history.record(levels(16), 20505, 16)
	clock.advance_ms(6 * 3600000)
	time = TickTime.new(clock, history, "user://rf11_absent_birth.json")
	model.update(time.tick(null, figure(16)), 2)
	check(Forecast.running(history.forecasts(), "today") == {"mean": 6.0, "n": 1}, "the named history scores all six lines once when due")
	face.show_view(model.face_view(7), 1)
	check(not face.hits.any(func(h): return h.action.get("do") == "rf_fore"), "(gd7) settled forecast: still no later cell")
	clock.advance_ms(3 * 3600000)
	history.record(levels(19), 20505, 19)
	time = TickTime.new(clock, history, "user://rf11_absent_birth.json")
	check(not time.tick(null, figure(19)).forecast_today.has("figure"), "six hours after 19:00 is not labelled later today")
	clock.advance_ms(15 * 3600000)
	check(time.tick(null, null).forecast_today.reason.contains("no reading for this hour"), "yesterday's last row never becomes today's forecast")
	check(history.growth_evidence().tendency_days == 6, "growth counts distinct recorded days")
	var growth = MemoryHistory.new("user://rf11_scored_weeks.json", false)
	growth.record(levels(0), 70, 0)
	for week in range(5, 10):
		growth.add_forecast({"method": "stretch", "for": week * 7 * 24, "came": 5, "surprise": 10.0 - week})
	check(growth.growth_evidence().surprise_falling_weeks == 4, "rf11_scored_weeks: four consecutive completed weeks of falling recorded surprise")
	growth._forecasts.remove_at(2)
	growth.record(levels(0), 70, 1)
	check(growth.growth_evidence().surprise_falling_weeks == 1, "missing scored week breaks the falling trend")
	face.free()
	quit(1 if failed else 0)

static func figure(hour: int) -> int:
	return (hour * 37 + 5) % 64

static func levels(hour: int) -> Array:
	var out: Array = []
	for i in range(6):
		out.append(0.8 if (figure(hour) >> i) & 1 else 0.2)
	return out

func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	failed = failed or not ok
