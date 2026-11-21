extends RefCounted
## THE MERIDIAN CLOCK (game step 4, owner GO 2026-11-21). The day's twelve double-hours each
## have a sovereign hexagram (hour_figure.gd: the Huohoutu's closed walk, yang rising from the
## bottom from 23:00, then yin) and one of the twelve meridians of the standard organ clock.
## Your hexagram against the hour's: the lines that differ name the body level to tend now,
## and the lowest of them tunes the quest. Supportive words only: a moment for a meridian and a
## gentle practice, never a diagnosis or a medical claim.
## Pure: the local seconds of the day are handed in.

const HourFig := preload("res://scripts/logic/q6/hour_figure.gd")
const KingWen := preload("res://scripts/logic/q6/king_wen.gd")

## Index = double-hour k (k = 0 runs 23:00-00:59).
const MERIDIAN: Array[String] = ["Gallbladder", "Liver", "Lung", "Large Intestine", "Stomach", "Spleen",
	"Heart", "Small Intestine", "Bladder", "Kidney", "Pericardium", "Triple Burner"]
const PRACTICE: Array[String] = [
	"rest and let the day settle", "lie still and breathe easy", "slow breath, long out-breath",
	"a glass of water and an easy stretch", "a calm, unhurried meal", "a short walk after eating",
	"a warm pause with someone", "sort one thing out, gently", "drink water, loosen your back",
	"warm feet, slow down", "something kind for yourself", "soften the evening, dim the light",
]
const LEVEL: Array[String] = ["feet", "knees", "hips", "chest", "arms", "head"]


static func hour_of(local_seconds_of_day: int) -> int:
	return HourFig.double_hour_of_seconds(local_seconds_of_day)


## The hour's reading: {k, meridian, sovereign (bits), number, name, from, to, practice}.
static func now(local_seconds_of_day: int) -> Dictionary:
	var k: int = hour_of(local_seconds_of_day)
	var b: int = HourFig.bits_of_double_hour(k)
	var start: int = posmod(23 + 2 * k, 24)
	return {"k": k, "meridian": MERIDIAN[k], "sovereign": b, "number": KingWen.number(b), "name": KingWen.name(b),
		"from": start, "to": (start + 2) % 24, "practice": PRACTICE[k]}


## Lines (0 bottom .. 5 top) where your hexagram differs from the hour's sovereign.
static func differs(mine: int, local_seconds_of_day: int) -> Array[int]:
	var d: int = (mine ^ int(now(local_seconds_of_day).sovereign)) & 63
	var out: Array[int] = []
	for i in range(6):
		if (d >> i) & 1 == 1:
			out.append(i)
	return out


## The line that tunes the quest: the lowest that differs, -1 when you match the hour.
static func focus_line(mine: int, local_seconds_of_day: int) -> int:
	var d: Array[int] = differs(mine, local_seconds_of_day)
	return d[0] if not d.is_empty() else -1


## The chat lines for "meridian": the hour, the meridian, the practice, the body levels.
static func lines(mine: int, local_seconds_of_day: int) -> Array[String]:
	var h: Dictionary = now(local_seconds_of_day)
	var out: Array[String] = ["%02d:00-%02d:00, the %s meridian's hours: a moment for %s." % [int(h.from), int(h.to), String(h.meridian), String(h.practice)]]
	out.append("The hour's hexagram: %d %s." % [int(h.number), String(h.name)])
	if mine < 0:
		return out
	var d: Array[int] = differs(mine, local_seconds_of_day)
	if d.is_empty():
		out.append("You are in step with the hour.")
	else:
		var lv: PackedStringArray = []
		for i in d:
			lv.append(LEVEL[i])
		out.append("You differ from the hour at the %s: tend the %s first." % [", ".join(lv), LEVEL[d[0]]])
	out.append("A gentle practice, not medical advice.")
	return out
