extends SceneTree
## (cl1) THE STYLE AUDIT: every face and the shell draw only through
## ui/style.gd. Fails when any file under ui/faces or ui/*.gd (style.gd aside)
## holds
##   a Color literal      Color("#..."), Color(0.2, ...), Color.WHITE ...
##                        (Color(Style.LINE, a) is a stop at an opacity: allowed)
##   a numeric width      a number literal in the width argument of draw_line,
##                        draw_arc, draw_polyline, draw_dashed_line,
##                        draw_multiline, the faces' line / polyline / arc, the
##                        kit's outline / dash_line / dash_circle / dash_arc
##   a font size literal  a number literal in the size argument of draw_string,
##                        add_theme_font_size_override, the kit's text_centre /
##                        text_mid / fit / width_of, the faces' label / text,
##                        the chat's _draw_text, or fpx( / vfs( with a number
## and checks the style itself: three stops of one hue, one amber, the three
## weights, the two type sizes, the disc 16 dp inside the field.

const Style = preload("res://ui/style.gd")

const WIDTH: Dictionary = {"draw_line": 3, "draw_arc": 6, "draw_polyline": 2, "draw_dashed_line": 3,
	"draw_multiline": 2, "line": 3, "polyline": 2, "arc": 5, "outline": 3, "dash_line": 4,
	"dash_circle": 4, "dash_arc": 6}
const FONT: Dictionary = {"draw_string": 5, "add_theme_font_size_override": 1, "text_centre": 4,
	"text_mid": 4, "label": 2, "text": 2, "_draw_text": 2, "width_of": 1, "fit": 1}

var failed: bool = false
var _num: RegEx = RegEx.create_from_string(r"(?<![\w.])\d+(\.\d+)?(?!\w)")
var _col: RegEx = RegEx.create_from_string(r"""Color\(\s*["'#0-9.\-]|\bColor\.[A-Z]""")
var _fpx: RegEx = RegEx.create_from_string(r"\b(fpx|vfs)\(\s*[\d.]")


func _initialize() -> void:
	var files: PackedStringArray = PackedStringArray()
	for dir in ["res://ui", "res://ui/faces"]:
		for f in DirAccess.get_files_at(dir):
			if f.ends_with(".gd") and f != "style.gd":
				files.append(dir + "/" + f)
	check(files.size() >= 20, "the audit reads the ui and ui/faces scripts (%d)" % files.size())
	var bad: Array = []
	for path in files:
		bad.append_array(audit(FileAccess.get_file_as_string(path), path))
	for b in bad.slice(0, 120):
		print("  ", b)
	check(bad.is_empty(), "no Color literal, numeric width or font size literal outside style.gd (%d found)" % bad.size())
	# The audit itself catches each kind.
	check(audit("\tdraw_line(a, b, c, 2.0, true)", "t").size() == 1, "a numeric draw_line width is caught")
	check(audit("\tdraw_arc(c, r, 0.0, TAU, 24, col, px(1.0), true)", "t").size() == 1, "a px(1.0) draw_arc width is caught")
	check(audit("\tvar k := Color(0.2, 0.3, 0.4)", "t").size() == 1 and audit("\tvar k := Color.WHITE", "t").size() == 1, "colour literals are caught")
	check(audit("\tdraw_string(f, p, s, 0, -1, 12, c)", "t").size() == 1 and audit("\tvar fs := fpx(8.0)", "t").size() == 1, "font size literals are caught")
	check(audit("\tdraw_line(a, b, Color(Style.LINE, 0.5), Style.HAIR * u, true)", "t").is_empty(), "a Style stop and weight pass")
	# The style.
	var h: float = Style.LINE.h
	check(absf(Style.DIM.h - h) < 0.02 and absf(Style.BRIGHT.h - h) < 0.03, "one hue, three stops")
	check(Style.DIM.v < Style.LINE.v and Style.LINE.get_luminance() < Style.BRIGHT.get_luminance(), "dim < line < bright")
	check(Style.AMBER.h < 0.15, "one amber")
	check(is_equal_approx(Style.HAIR, 0.5) and is_equal_approx(Style.LINE_W, 1.0) and is_equal_approx(Style.STRUT, 2.0), "weights 0.5 / 1 / 2 dp")
	check(Style.SMALL == 12 and Style.BODY == 14, "type 12 / 14 dp")
	check(is_equal_approx(Style.disc_radius(Vector2(412, 574), 1.0), 206.0 - 16.0), "disc = inscribed radius - 16 dp")
	quit(1 if failed else 0)


## The offences in `src` (file `path`): "path:line kind text".
func audit(src: String, path: String) -> Array:
	var out: Array = []
	var lines: PackedStringArray = src.split("\n")
	for n in range(lines.size()):
		var code: String = lines[n].get_slice("##", 0)
		if code.strip_edges().begins_with("#"):
			continue
		if _col.search(code) != null:
			out.append("%s:%d colour %s" % [path, n + 1, lines[n].strip_edges()])
		if _fpx.search(code) != null:
			out.append("%s:%d font %s" % [path, n + 1, lines[n].strip_edges()])
	for tbl: Dictionary in [WIDTH, FONT]:
		for name: String in tbl:
			var re: RegEx = RegEx.create_from_string(r"\b" + name + r"\(")
			for m in re.search_all(src):
				var a: Array = args(src, m.get_end())
				var idx: int = int(tbl[name])
				if a.size() <= idx or _num.search(String(a[idx])) == null or String(a[idx]) == "-1":
					continue
				var ln: int = src.substr(0, m.get_start()).count("\n")
				if lines[ln].strip_edges().begins_with("#"):
					continue
				out.append("%s:%d %s %s" % [path, ln + 1, "width" if tbl == WIDTH else "font", a[idx]])
	return out


## The top-level arguments of a call whose "(" ends at `i`.
static func args(s: String, i: int) -> Array:
	var depth: int = 0
	var cur: String = ""
	var out: Array = []
	while i < s.length():
		var c: String = s[i]
		if c in ["(", "[", "{"]:
			depth += 1
		elif c in [")", "]", "}"]:
			if depth == 0:
				out.append(cur.strip_edges())
				return out
			depth -= 1
		if c == "," and depth == 0:
			out.append(cur.strip_edges())
			cur = ""
		else:
			cur += c
		i += 1
	out.append(cur.strip_edges())
	return out


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true
