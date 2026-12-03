extends RefCounted
## (b205 A1) THE GAME PATH'S FILE: data/journey/game_path.json (a byte copy of
## packages/game/src/data/game-path.json) read once and handed to the pure q6 journey.gd.

const Journey = preload("res://scripts/logic/q6/journey.gd")
const PATH: String = "res://data/journey/game_path.json"


## The journey loaded (once); false when the file is missing or broken.
static func read_once() -> bool:
	if Journey.loaded():
		return true
	if not FileAccess.file_exists(PATH):
		return false
	return Journey.load_text(FileAccess.get_file_as_string(PATH))
