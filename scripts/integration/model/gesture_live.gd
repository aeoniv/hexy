extends RefCounted
## (gd6 gesture_learn) 02 LIVE'S LINE after an own gesture fired: "I saw your <name>, <action>"
## with yes / no chips; the answer is the reward the fly-brain memory learns from
## (gesture_skill.gd reward: yes = PAM +1, no = PPL1 -1). The chips stay ASK_MS.
const GestureSkill = preload("res://scripts/integration/gesture_skill.gd")
const ASK_MS: int = 8000


static func guide(m: Object) -> Dictionary:
	var ask: Variant = m.get_meta("gesture_ask", {})
	if not (ask is Dictionary) or (ask as Dictionary).is_empty():
		return {}
	if int(m._now_ms) - int(ask.ms) > ASK_MS:
		m.set_meta("gesture_ask", {})
		return {}
	return {"face": "live", "phase": "gesture_ask", "text": "Was that your %s?" % String(ask.name), "chips": [
		{"label": "yes", "taps": [{"do": "gesture_answer", "v": true}]},
		{"label": "no", "taps": [{"do": "gesture_answer", "v": false}]}]}


static func answer(m: Object, yes: bool, now_ms: int) -> Dictionary:
	m.set_meta("gesture_ask", {})
	var r: Dictionary = GestureSkill.of(m).reward(yes)
	m.say(String(r.line), now_ms)
	return r
