extends SceneTree

## PORT SPLIT PART (s2 voice) of tests/fly_brain_smoke.gd: test 4,
## ReadingWords tri-lingual observations. The frozen file preloads
## scripts/creature/reading_words.gd; here it is scripts/logic/voice/reading_words.gd.
## The other four tests are ported in tests/brain/test_fly_brain_smoke.gd.
## Same harness as the frozen file (one printerr per failed check, the
## === ALL PASS === line with the count).
##
## Prints === ALL PASS === or exits with error code 1.

const ReadingWordsScript := preload("res://scripts/logic/voice/reading_words.gd")

var _fails := 0
var _checks := 0


func _check(cond: bool, msg: String) -> void:
	_checks += 1
	if not cond:
		_fails += 1
		printerr("FAIL: ", msg)


func _init() -> void:
	print("HEXY_TEST: Starting Fruit Fly Brain Biological Smoke Test (words)...")

	_test_reading_words_trilingual()

	if _fails == 0:
		print("=== ALL PASS === (%d checks clean)" % _checks)
		quit(0)
	else:
		printerr("=== %d FAILS === (%d checks completed)" % [_fails, _checks])
		quit(1)


func _test_reading_words_trilingual() -> void:
	print("  • Testing ReadingWords Tri-Lingual Observations...")
	for lang in ["en", "pt", "zh"]:
		for line in range(1, 7):
			var obs_yang: String = ReadingWordsScript.biological_sentence(line, 0.8, lang)
			_check(obs_yang.length() > 5, "Valid Yang observation in %s for line %d: %s" % [lang, line, obs_yang])
			var obs_yin: String = ReadingWordsScript.biological_sentence(line, 0.2, lang)
			_check(obs_yin.length() > 5, "Valid Yin observation in %s for line %d: %s" % [lang, line, obs_yin])
	
	# Verify King Wen title lookups in Portuguese and Chinese
	var title_pt: String = ReadingWordsScript.name_of(1, "pt")
	_check(title_pt == "O Criador", "Hexagram 1 in PT should be 'O Criador', got '%s'" % title_pt)
	var zh_char: String = ReadingWordsScript.NAMES[1]["zh"]
	_check(zh_char == "乾", "Hexagram 1 Chinese character should be '乾', got '%s'" % zh_char)
	var title_zh: String = ReadingWordsScript.title(1, "zh")
	_check(title_zh == "1 · qián", "Hexagram 1 title in ZH should be '1 · qián', got '%s'" % title_zh)
