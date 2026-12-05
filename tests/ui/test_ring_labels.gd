extends SceneTree
## (b206) RING CELL LABELS FIT THEIR CELLS. Every label the ring can carry today (Live's commands,
## Teach's practices and vision cells, Learn's learned things, Connect's remote, Share's acts, the
## reported ones: thumb, any H, cover, Motion, person) is fitted inside its hexagon at every phone
## size: the type shrinks to the floor first, then a clean short form (no ellipsis, no new mark).
const HexRing := preload("res://ui/hex_ring.gd")
const Style := preload("res://ui/style.gd")
const Kit := preload("res://ui/kit.gd")
const Commands := preload("res://scripts/logic/body/commands.gd")
const RemoteMap := preload("res://scripts/logic/body/remote_map.gd")
const PracticeRing := preload("res://scripts/integration/model/practice_ring.gd")
const SocialRing := preload("res://scripts/integration/model/social_ring.gd")
const TeachModel := preload("res://scripts/integration/model/teach.gd")
var failed: bool = false


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true


func labels() -> PackedStringArray:
	var out := PackedStringArray(["thumb", "any H", "any He", "cover", "Motion", "person", "Person",
		"sign", "form", PracticeRing.PLUS, "+ new", "+ pose", "64", "1", "hi"])
	for v in Commands.SHORT.values():
		out.append(String(v))
	for v in Commands.ACTION_WORDS.values():
		out.append(String(v))
	for v in RemoteMap.WORDS.values():
		out.append(String(v))
	for v in PracticeRing.VISION:
		out.append(String(v))
	for r: Array in SocialRing.REMOTE:
		out.append(String(r[1]))
	for a in SocialRing.SHARE_ACTS:
		out.append(String(a))
	for v in SocialRing.FACE_WORD.values():
		out.append(String(v))
	for row: Dictionary in TeachModel.VISION:
		out.append(String(row.word))
	var uniq := PackedStringArray()
	for w in out:
		if not uniq.has(w):
			uniq.append(w)
	return uniq


func _init() -> void:
	var f: Font = Kit.sans()
	var words: PackedStringArray = labels()
	check(words.size() >= 40, "every current label collected (%d)" % words.size())
	# phone cube views: width px x px-per-dp (A22 720 px at ~2, Fold cover / inner, small and large)
	var cases: Array = [[360.0, 1.0], [412.0, 1.5], [720.0, 1.75], [720.0, 2.0], [904.0, 2.625], [1080.0, 2.625], [1080.0, 3.0]]
	for cs: Array in cases:
		var w: float = float(cs[0])
		var u: float = float(cs[1])
		var shell: float = Style.disc_radius(Vector2(w, w * 1.4), u)
		var side: float = HexRing.side_for(shell)
		var px: int = maxi(1, Style.type_px(Style.TINY, u) - 1)
		var floor_px: int = Style.type_px(HexRing.LABEL_FLOOR_DP, u)
		var bad: Array = []
		var shrunk: int = 0
		var short: int = 0
		for word in words:
			var lab: Dictionary = HexRing.fit_label(word, side, px, floor_px, f)
			var t: String = String(lab.text)
			var p: int = int(lab.px)
			var width: float = f.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, p).x
			var ok: bool = t != "" and width <= HexRing.label_room(side, p, f) + 0.01 and p >= mini(floor_px, px) and p <= px
			# a short form only at the floor, never an ellipsis, always a form of the word itself
			if t != word.strip_edges():
				short += 1
				ok = ok and p == mini(floor_px, px) and not t.contains("…") and HexRing.short_forms(word).has(t)
				# the whole word really did not fit at the floor
				ok = ok and f.get_string_size(word, HORIZONTAL_ALIGNMENT_LEFT, -1, p).x > HexRing.label_room(side, p, f)
			elif p < px:
				shrunk += 1
			# the label's height stays inside the cell too (a flat-top hexagon is a sqrt3 tall)
			ok = ok and f.get_ascent(p) + f.get_descent(p) <= side * 0.9 * sqrt(3.0)
			if not ok:
				bad.append("%s->%s@%d" % [word, t, p])
		check(bad.is_empty(), "w=%d u=%.2f side=%.1f px=%d floor=%d: every label inside its cell (%d shrunk, %d short) %s" % [
			int(w), u, side, px, floor_px, shrunk, short, str(bad)])
	# the reported ones on the A22 (720 px at 2 px/dp): never a cut-off word
	var side22: float = HexRing.side_for(Style.disc_radius(Vector2(720, 1008), 2.0))
	for word in ["thumb", "any H", "cover", "Motion", "person"]:
		var lab: Dictionary = HexRing.fit_label(word, side22, Style.type_px(Style.TINY, 2.0) - 1, Style.type_px(HexRing.LABEL_FLOOR_DP, 2.0), f)
		check(String(lab.text) != "" and String(lab.text)[0] == word[0], "A22 '%s' starts with its own first letter -> '%s' @%dpx" % [word, String(lab.text), int(lab.px)])
	# the short forms: the word, then no inner vowels, then leading letters; never empty
	check(HexRing.short_forms("thumb")[1] == "thmb", "thumb -> thmb")
	check(HexRing.short_forms("Motion")[1] == "Mtn", "Motion -> Mtn")
	check(HexRing.short_forms("any H")[0] == "any H", "a form that fits stays whole")
	# a big cell keeps every word whole at full size
	for word in words:
		var big: Dictionary = HexRing.fit_label(word, 200.0, 20, 14, f)
		if String(big.text) != word.strip_edges() or int(big.px) != 20:
			check(false, "a big cell keeps '%s' whole" % word)
	check(true, "a big cell keeps every label whole at full size")
	quit(1 if failed else 0)
