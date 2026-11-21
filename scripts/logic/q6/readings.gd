extends RefCounted
## THE 64 READINGS, IN PLAIN WORDS (King Wen order, index = number - 1).
## Written fresh for Hexy: one short reading per hexagram, and a one-line meaning per
## changing line built from the hexagram's theme and the line's place (line 1 the feet,
## the start; line 6 the head, the end). Not taken from any translation.
## Pure data: no clock, no file, no sensor.

const KingWen := preload("res://scripts/logic/q6/king_wen.gd")

const READING: Array[String] = [
	"Strong, steady energy. Act now and keep going without forcing.",
	"Receive and support. Let things grow; follow before you lead.",
	"A messy beginning. Take one small step and ask for help.",
	"You are new to this. Stay curious and learn from someone who knows.",
	"Wait with patience. Eat, rest, and be ready when the moment comes.",
	"A conflict. Say what you need plainly and stop before it grows.",
	"Organise your forces. Clear goals and fair rules bring people along.",
	"Join with others. Find your group and offer something real.",
	"Small gains add up. Gentle effort now, big moves later.",
	"Step carefully. Good manners get you past a risky place.",
	"Things flow. Share what is good and enjoy the ease while it lasts.",
	"Stuck. Keep your integrity, wait, and do not waste effort.",
	"Find your people. Common ground beats private interest.",
	"Plenty is here. Use it well and share it generously.",
	"Stay modest. Quiet work earns more than loud claims.",
	"Enthusiasm moves people. Prepare first, then inspire.",
	"Follow what is right now. Adapt without losing yourself.",
	"Something has gone stale. Find the cause and repair it.",
	"Good things approach. Be warm and ready to receive them.",
	"Step back and look. See the whole before you act.",
	"Bite through the problem. Be clear and decisive.",
	"Beauty matters, but keep it simple and true.",
	"Things fall away. Let go and protect what is essential.",
	"A return. Start again gently from where you are.",
	"Act simply and honestly, without a hidden plan.",
	"Gather your strength. Hold back and build reserves.",
	"Nourish yourself. Watch what you take in, words and food.",
	"Too much weight. Lighten the load before it breaks.",
	"Danger repeats. Stay true and keep moving like water.",
	"Clarity and warmth. Attach to what is bright and good.",
	"Attraction and influence. Stay open and listen.",
	"Endure. Keep a steady rhythm over time.",
	"Retreat wisely. Stepping back now is strength, not defeat.",
	"Great power. Use it with care and for what is right.",
	"Progress comes easily. Shine and let others see your work.",
	"Hide your light for a while. Stay true under pressure.",
	"Family and home. Care for the people closest to you.",
	"Opposites. Find small agreements across the difference.",
	"An obstacle. Turn around, ask for help, try another path.",
	"Release. Forgive, untie the knot, move on.",
	"Decrease. Give up a little to gain what matters.",
	"Increase. Help comes; use it to help others too.",
	"A breakthrough. Speak the truth openly and firmly.",
	"An unexpected meeting. Be friendly but keep your ground.",
	"Gathering. Bring people together around a shared aim.",
	"Rise step by step. Steady effort lifts you up.",
	"Exhausted or cornered. Save energy and keep your word.",
	"A deep well. Draw on what sustains you and share it.",
	"Change is due. Shed what no longer fits.",
	"A vessel. Cook and refine; turn raw things into value.",
	"A shock. Stay calm; it wakes you up.",
	"Stillness. Stop, rest the mind, stand like a mountain.",
	"Slow growth. Move gradually, like a tree.",
	"A position you did not choose. Act with care and modesty.",
	"Abundance at its peak. Enjoy it and use it fully.",
	"A traveller. Be polite, light and careful in new places.",
	"Gentle wind. Small, steady influence goes far.",
	"Joy. Share it with friends and talk openly.",
	"Dissolve what divides. Loosen tension and reconnect.",
	"Set limits. Good boundaries make freedom possible.",
	"Inner truth. Be sincere and you will be trusted.",
	"Small steps only. Pay attention to details.",
	"Done for now. Keep watch so it does not slip back.",
	"Almost there. Stay careful to the very end.",
]

## One word or two per hexagram for the line meanings.
const THEME: Array[String] = [
	"your strength", "receiving", "the beginning", "learning", "waiting", "the conflict",
	"leading", "joining", "small gains", "the risky step", "the flow", "being stuck",
	"your people", "plenty", "modesty", "enthusiasm", "following", "the repair",
	"what approaches", "looking", "biting through", "simple beauty", "letting go", "the return",
	"honesty", "gathering strength", "nourishment", "the heavy load", "the danger", "clarity",
	"attraction", "enduring", "retreat", "power", "progress", "hiding your light",
	"home", "the difference", "the obstacle", "release", "giving up a little", "increase",
	"the breakthrough", "the meeting", "gathering people", "rising", "being cornered", "the well",
	"change", "refining", "the shock", "stillness", "slow growth", "the unchosen place",
	"abundance", "travelling", "gentle influence", "joy", "dissolving", "limits",
	"sincerity", "small steps", "completion", "the last stretch",
]

## Line place, line 1 (the feet, the start) to line 6 (the head, the end): the line meaning.
const PLACE: Array[String] = [
	"At the start of %s: take one small first step.",
	"Inside %s: trust your centre and stay steady.",
	"At the edge of %s: slow down, a choice is coming.",
	"Crossing into %s: check before you commit.",
	"At the heart of %s: lead it with a clear mind.",
	"At the end of %s: do not overdo it; turn when it is done.",
]


static func reading(number: int) -> String:
	return READING[clampi(number, 1, 64) - 1]


static func theme(number: int) -> String:
	return THEME[clampi(number, 1, 64) - 1]


## The meaning of changing line `line` (1..6) of hexagram `number`.
static func line_meaning(number: int, line: int) -> String:
	return PLACE[clampi(line, 1, 6) - 1] % theme(number)


## Of figure bits: the reading.
static func of_bits(bits: int) -> String:
	return reading(KingWen.number(bits))
