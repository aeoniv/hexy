extends SceneTree

## Headless checks for the card half of the qwen prompt
## (scripts/core/qwen/card_prompt.gd), reached without instantiating Qwen
## itself -- Qwen needs Mnn's native libs, card_prompt.gd does not. Covers:
## the "cards:" schema line naming all six types, at least one few-shot
## example riding along, and reply_to_card's three paths (a fenced card, a
## rejected garbage reply, and a bare sentence wrapped into a `line` card
## when hexagram/line context is given).

const CardPromptScript := preload("res://scripts/logic/voice/card_prompt.gd")
const CardsScript := preload("res://scripts/logic/voice/cards.gd")

var failures: int = 0


func check(ok: bool, label: String) -> void:
	if ok:
		print("PASS: ", label)
	else:
		failures += 1
		print("FAIL: ", label)


func _initialize() -> void:
	print("\n--- TEST QWEN CARDS SMOKE (the prompt's card half) ---")
	_test_cards_line_names_all_six_types()
	_test_fewshot_line_carries_at_least_one_example()
	_test_fewshot_relevance_pick()
	_test_fewshot_all_validate()
	_test_fewshot_needs_pick()
	_test_prompt_growth_is_bounded()
	_test_reply_to_card_parses_fenced_card()
	_test_reply_to_card_rejects_garbage()
	_test_reply_to_card_rejects_garbage_with_no_context()
	_test_reply_to_card_wraps_bare_sentence_with_context()
	print("\nFailures: %d" % failures)
	if failures == 0:
		print("--- ALL QWEN CARDS SMOKE TESTS PASSED ---\n")
		quit(0)
	else:
		print("--- QWEN CARDS SMOKE TESTS FAILED: ", failures, " ---\n")
		quit(1)


func _test_cards_line_names_all_six_types() -> void:
	print("\n[ cards: line names all six card types ]")
	var line: String = CardPromptScript.cards_line()
	check(line.begins_with("cards: "), "starts with 'cards: '")
	for t in ["line", "ask-name", "door", "peer", "forecast", "startle"]:
		check(line.find("\"" + t + "\"") >= 0, "names type '%s'" % t)
	check(line.find("$schema") == -1, "$schema is stripped")
	check(line.find("$id") == -1, "$id is stripped")
	check(line.find("description") == -1, "description is stripped")
	# The compact summary is a flat object built off Cards' own const tables
	# (CHIPS_BY_TYPE etc, not the ~1.9KB nested Cards.schema() tree, which
	# alone blows the growth budget) -- it must still parse and name the
	# chip enum per type.
	var json_text: String = line.substr("cards: ".length())
	var parsed: Variant = JSON.parse_string(json_text)
	check(typeof(parsed) == TYPE_DICTIONARY, "the cards line's JSON parses")
	check((parsed as Dictionary).has("types"), "and keeps 'types'")
	check((parsed as Dictionary).has("chips"), "and keeps 'chips'")
	check((parsed as Dictionary)["chips"].get("door", []) == ["open door", "install"],
		"with the door chip enum intact")

	print("\n[ compact_full_schema() keeps the full Cards.schema() shape, stripped ]")
	var full: Dictionary = CardPromptScript.compact_full_schema()
	check(full.has("properties"), "full compact schema keeps 'properties'")
	check(full.has("allOf"), "and keeps 'allOf'")


func _test_fewshot_line_carries_at_least_one_example() -> void:
	print("\n[ examples: line carries at least one few-shot example ]")
	var line: String = CardPromptScript.fewshot_line()
	check(line.begins_with("examples: "), "starts with 'examples: '")
	var json_text: String = line.substr("examples: ".length())
	var first_example: String = json_text.split("; ")[0]
	var parsed: Variant = JSON.parse_string(first_example)
	check(typeof(parsed) == TYPE_DICTIONARY, "the first example parses as JSON")
	check(not CardsScript.validate(parsed).is_empty(), "and it validates as a real card")
	var count: int = json_text.split("; ").size()
	check(count >= 1 and count <= 3, "carries 1..3 examples (got %d)" % count)


func _test_fewshot_relevance_pick() -> void:
	print("\n[ fewshot picks matching-hex examples first, else the first n ]")
	var examples: Array = CardPromptScript.load_fewshot()
	check(not examples.is_empty(), "the fewshot file actually has examples")
	var picked_default: Array = CardPromptScript.pick_fewshot(examples, 0, 3)
	check(picked_default.size() == 3, "no hex hint -> first 3")
	check(picked_default[0] == examples[0], "and they are literally the first 3")
	var picked_hex34: Array = CardPromptScript.pick_fewshot(examples, 34, 3)
	check(int((picked_hex34[0] as Dictionary).get("hex", -1)) == 34,
		"a matching hex is moved to the front")


func _test_fewshot_all_validate() -> void:
	print("
[ every entry of cards_fewshot.json validates against Cards ]")
	var examples: Array = CardPromptScript.load_fewshot()
	check(examples.size() >= 21, "10 seed + 11 need rows (got %d)" % examples.size())
	var tagged: int = 0
	for i in range(examples.size()):
		var e: Dictionary = examples[i]
		check(not CardsScript.validate(e).is_empty(),
			"fewshot #%d (%s) validates" % [i + 1, String(e.get("type", "?"))])
		if e.has("needs"):
			tagged += 1
			check(typeof(e["needs"]) == TYPE_ARRAY and not (e["needs"] as Array).is_empty(),
				"fewshot #%d needs tag is a non-empty array" % (i + 1))
	check(tagged == 12, "twelve entries carry a needs tag (got %d)" % tagged)


func _test_fewshot_needs_pick() -> void:
	print("
[ pick_fewshot_for prefers a needs-tagged example, else hex-matched ]")
	var examples: Array = CardPromptScript.load_fewshot()
	var picked: Array = CardPromptScript.pick_fewshot_for(examples, 34, ["dawn_unknown"], 1)
	check(picked.size() == 1 and (picked[0] as Dictionary).get("needs", []) == ["dawn_unknown"],
		"a dawn_unknown example wins over the hex-34 match")
	var fallback: Array = CardPromptScript.pick_fewshot_for(examples, 34, ["no_such_need"], 1)
	check(int((fallback[0] as Dictionary).get("hex", -1)) == 34, "unknown need falls back to hex match")
	var none: Array = CardPromptScript.pick_fewshot_for(examples, 34, [], 1)
	check(none == CardPromptScript.pick_fewshot(examples, 34, 1), "no needs is exactly pick_fewshot")
	var line: String = CardPromptScript.fewshot_line_for(34, ["door_closed:lens"], 1)
	check(line.contains("see the floor") and not line.contains("needs"),
		"fewshot_line_for carries the lens door example with its tag stripped")


func _test_prompt_growth_is_bounded() -> void:
	print("\n[ the cards+fewshot growth stays under ~900 chars ]")
	var cards_line: String = CardPromptScript.cards_line()
	var fewshot_line: String = CardPromptScript.fewshot_line(7, 3)
	var growth: int = cards_line.length() + 2 + fewshot_line.length()
	print("cards_line=%d fewshot_line=%d growth=%d" % [
		cards_line.length(), fewshot_line.length(), growth])
	check(growth < 900, "growth %d is under 900 chars" % growth)


func _test_reply_to_card_parses_fenced_card() -> void:
	print("\n[ reply_to_card parses a fenced JSON card ]")
	var raw: String = "```json\n{\"type\": \"startle\", \"sentence\": \"That was sudden.\", \"chips\": [], \"line_ref\": null, \"hex\": null}\n```"
	var got: Dictionary = CardPromptScript.reply_to_card(raw)
	check(not got.is_empty(), "a fenced card is returned")
	check(got.get("type", "") == "startle", "and keeps its type")


func _test_reply_to_card_rejects_garbage() -> void:
	print("\n[ reply_to_card rejects garbage even with context ]")
	# Garbage that is not JSON and not a sentence a `line` card would accept
	# either (empty after strip): still {}.
	var got: Dictionary = CardPromptScript.reply_to_card("   ", 7, 3)
	check(got.is_empty(), "blank text with context still yields {}")


func _test_reply_to_card_rejects_garbage_with_no_context() -> void:
	print("\n[ a bare sentence with NO hexagram/line context yields {} ]")
	var got: Dictionary = CardPromptScript.reply_to_card("The room is calm today.")
	check(got.is_empty(), "no context -> no wrapped card")


func _test_reply_to_card_wraps_bare_sentence_with_context() -> void:
	print("\n[ a bare sentence WITH context is wrapped into a line card ]")
	var got: Dictionary = CardPromptScript.reply_to_card("The room is calm today.", 7, 3)
	check(not got.is_empty(), "wraps into a card")
	check(got.get("type", "") == "line", "as type 'line'")
	check(got.get("hex", 0) == 7, "carrying the given hex")
	check(got.get("line_ref", 0) == 3, "carrying the given line_ref")
	check(got.get("chips", ["x"]) == [], "with no chips")

	print("\n[ an oversized bare sentence is cut down, not rejected ]")
	var long_sentence: String = ""
	for i in 13:
		long_sentence += "0123456789"
	long_sentence += "x"  # 131 chars, no terminator
	var got_long: Dictionary = CardPromptScript.reply_to_card(long_sentence, 7, 3)
	check(not got_long.is_empty(), "an oversized reply still yields a card")
	check(String(got_long.get("sentence", "")).length() <= CardsScript.MAX_SENTENCE_LEN,
		"its sentence is cut to the card's own limit")
