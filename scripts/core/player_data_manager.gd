extends Node
# Autoload: PlayerDataManager
# Persists player data to user://player_data.json (IndexedDB on web).
# When your server is ready, replace load_data/write_to_file with HTTP calls.

signal progress_reset
signal progress_loaded

# Pre-per-account save file. On web, user:// is one IndexedDB store per browser origin,
# so this single file leaked one account's progress into every other account on that browser.
const LEGACY_SAVE_PATH: String = "user://player_data.json"

const ACHIEVEMENTS: Array = [
	{
		"id": "level0_complete",
		"title": "First Blood Draw",
		"description": "Completed the diagnostic test. Your knowledge has been measured, catalogued, and filed appropriately.",
	},
	{
		"id": "level1_complete",
		"title": "In a Row",
		"description": "Tamed the single-dimensional array. One dimension down — the others are watching.",
	},
	{
		"id": "level2_complete",
		"title": "Around and Around",
		"description": "Conquered loops and iteration. The code runs endlessly — you just decide when it stops.",
	},
	{
		"id": "level3_complete",
		"title": "The Grid Whisperer",
		"description": "Survived multidimensional arrays and nested loops. You can traverse a grid in your sleep now.",
	},
	{
		"id": "final_boss_complete",
		"title": "Return 0",
		"description": "The final boss is defeated. The program exits cleanly — no errors, no exceptions, just you, victorious.",
	},
]

var user_id: String = ""
var has_played: bool = false
var player_name: String = ""
var selected_character: String = "playerm"
var achievements: Array[String] = []
var last_level_name: String = ""
var last_position: Vector2 = Vector2.ZERO
var triggered_dialogues: Array[String] = []
var defeated_enemies: Array[String] = []

# Intentionally NOT called on startup (debug mode).
# Reads local JSON; swap for an HTTP call when server is ready.
func load_data() -> void:
	# Drop the shared legacy save: it belongs to whichever account last played on this
	# browser, not necessarily this one. The server copy is the source of truth anyway.
	if FileAccess.file_exists(LEGACY_SAVE_PATH):
		DirAccess.remove_absolute(LEGACY_SAVE_PATH)

	var save_path := _save_path()
	if not FileAccess.file_exists(save_path):
		# New device: no local save, but the account may have progress on the server.
		# Fetch it so Continue/New Game reflects the real state.
		has_played = false
		ApiClient.get_game_state()
		return

	var file := FileAccess.open(save_path, FileAccess.ModeFlags.READ)
	if file == null:
		return

	var json := JSON.new()
	if json.parse(file.get_as_text()) != OK:
		return

	var data: Dictionary = json.data
	has_played = true
	selected_character = data.get("selected_character", "playerm")
	player_name        = data.get("player_name", "")
	last_level_name    = data.get("last_level", "")
	var pos_x          = data.get("last_position_x", 0.0)
	var pos_y          = data.get("last_position_y", 0.0)
	last_position      = Vector2(pos_x, pos_y)

	achievements = []
	for b in data.get("achievements", data.get("badges", [])):
		achievements.append(str(b))

	triggered_dialogues = []
	Globals.triggered_dialogues.clear()
	for t in data.get("triggered_dialogues", []):
		triggered_dialogues.append(str(t))
		Globals.triggered_dialogues[str(t)] = true

	defeated_enemies = []
	Globals.defeated_enemies.clear()
	for e in data.get("defeated_enemies", []):
		defeated_enemies.append(str(e))
		Globals.defeated_enemies[str(e)] = true

	apply_audio_settings(data)

	# Async: fetch from server — set_from_server() will override local state when it arrives
	ApiClient.get_game_state()

func save_character(character: String) -> void:
	selected_character = character
	has_played = true
	_write_to_file()

func save_progress(level_name: String, position: Vector2 = Vector2.ZERO) -> void:
	last_level_name = level_name
	last_position = position
	_write_to_file()

func mark_dialogue_triggered(trigger_id: String) -> void:
	if not trigger_id in triggered_dialogues:
		triggered_dialogues.append(trigger_id)
	_write_to_file()

func mark_enemy_defeated(enemy_id: String) -> void:
	if not enemy_id in defeated_enemies:
		defeated_enemies.append(enemy_id)
	_write_to_file()

func unlock_achievement(id: String) -> void:
	if id not in achievements:
		achievements.append(id)
		_write_to_file()

func reset_to_defaults() -> void:
	has_played = false
	player_name = ""
	selected_character = "playerm"
	achievements = []
	last_level_name = ""
	last_position = Vector2.ZERO
	triggered_dialogues = []
	defeated_enemies = []
	Globals.triggered_dialogues.clear()
	Globals.defeated_enemies.clear()
	# Delete local file so next boot also starts fresh
	if FileAccess.file_exists(_save_path()):
		DirAccess.remove_absolute(_save_path())
	progress_reset.emit()

# One save file per account, so accounts sharing a browser never see each other's progress.
func _save_path() -> String:
	var uid := user_id.strip_edges()
	if uid.is_empty():
		uid = "local_dev"
	return "user://player_data_%s.json" % uid.validate_filename()

func set_from_server(
		p_has_played: bool,
		p_player_name: String,
		p_character: String,
		p_achievements: Array[String],
		p_last_level: String = "",
		p_last_position: Vector2 = Vector2.ZERO,
		p_triggered_dialogues: Array[String] = []) -> void:
	has_played          = p_has_played
	player_name         = p_player_name
	selected_character  = p_character if p_character != "" else "playerm"
	achievements        = p_achievements
	last_level_name     = p_last_level
	last_position       = p_last_position
	triggered_dialogues = p_triggered_dialogues
	Globals.triggered_dialogues.clear()
	for t in triggered_dialogues:
		Globals.triggered_dialogues[t] = true
	progress_loaded.emit()

func apply_audio_settings(data: Dictionary) -> void:
	var music_bus := AudioServer.get_bus_index("Music")
	var sfx_bus   := AudioServer.get_bus_index("SFX")
	if music_bus >= 0 and data.has("music_volume"):
		AudioServer.set_bus_volume_db(music_bus, linear_to_db(float(data["music_volume"])))
	if sfx_bus >= 0 and data.has("sfx_volume"):
		AudioServer.set_bus_volume_db(sfx_bus, linear_to_db(float(data["sfx_volume"])))

func _write_to_file() -> void:
	var music_bus := AudioServer.get_bus_index("Music")
	var sfx_bus   := AudioServer.get_bus_index("SFX")
	var data := {
		"selected_character":  selected_character,
		"player_name":         player_name,
		"achievements":        achievements.duplicate(),
		"last_level":          last_level_name,
		"last_position_x":     last_position.x,
		"last_position_y":     last_position.y,
		"triggered_dialogues": triggered_dialogues.duplicate(),
		"defeated_enemies":    defeated_enemies.duplicate(),
		"music_volume": db_to_linear(AudioServer.get_bus_volume_db(music_bus)) if music_bus >= 0 else 0.5,
		"sfx_volume":   db_to_linear(AudioServer.get_bus_volume_db(sfx_bus))   if sfx_bus   >= 0 else 0.5,
	}
	var file := FileAccess.open(_save_path(), FileAccess.ModeFlags.WRITE)
	if file != null:
		file.store_string(JSON.stringify(data))
	# Mirror to server for cross-device sync
	ApiClient.put_game_state(data)
