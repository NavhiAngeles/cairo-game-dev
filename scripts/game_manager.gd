extends Node

enum GameState {
	MENU,
	PLAYING,
	PAUSED,
	GAME_OVER,
	VICTORY,
}

enum GameMode {
	NORMAL,
	ENDLESS,
}

signal score_changed(new_score: int)
signal wave_changed(new_wave: int)
signal game_state_changed(new_state: GameState)
signal game_mode_changed(new_mode: GameMode)

const REQUIRED_INPUT_ACTIONS: PackedStringArray = [
	"move_forward",
	"move_back",
	"move_left",
	"move_right",
	"jump",
	"sprint",
	"fire",
	"reload",
	"pause",
]

var score: int = 0:
	set(value):
		var clamped: int = maxi(value, 0)
		if score == clamped:
			return
		score = clamped
		score_changed.emit(score)

var wave: int = 0:
	set(value):
		var clamped: int = maxi(value, 0)
		if wave == clamped:
			return
		wave = clamped
		wave_changed.emit(wave)

var game_mode: GameMode = GameMode.NORMAL:
	set(value):
		if game_mode == value:
			return
		game_mode = value
		game_mode_changed.emit(game_mode)

var game_state: GameState = GameState.MENU:
	set(value):
		if game_state == value:
			return
		game_state = value
		if is_inside_tree():
			get_tree().paused = (game_state == GameState.PAUSED)
		game_state_changed.emit(game_state)


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_validate_input_map()


func start_game(mode: GameMode = GameMode.NORMAL) -> void:
	game_mode = mode
	var score_was_zero: bool = (score == 0)
	var wave_was_one: bool = (wave == 1)
	score = 0
	wave = 1
	if score_was_zero:
		score_changed.emit(score)
	if wave_was_one:
		wave_changed.emit(wave)
	game_state = GameState.PLAYING


func is_endless_mode() -> bool:
	return game_mode == GameMode.ENDLESS


func reset_to_menu() -> void:
	score = 0
	wave = 0
	game_state = GameState.MENU


func set_paused(paused: bool) -> void:
	if paused and game_state == GameState.PLAYING:
		game_state = GameState.PAUSED
	elif not paused and game_state == GameState.PAUSED:
		game_state = GameState.PLAYING


func toggle_pause() -> void:
	if game_state == GameState.PLAYING:
		game_state = GameState.PAUSED
	elif game_state == GameState.PAUSED:
		game_state = GameState.PLAYING


func trigger_game_over() -> void:
	if game_state == GameState.GAME_OVER:
		return
	game_state = GameState.GAME_OVER


func trigger_victory() -> void:
	if game_state == GameState.VICTORY:
		return
	game_state = GameState.VICTORY


func add_score(points: int) -> void:
	if points <= 0:
		return
	score += points


func advance_wave() -> void:
	wave += 1


func _validate_input_map() -> void:
	for action_name: String in REQUIRED_INPUT_ACTIONS:
		if not InputMap.has_action(action_name):
			push_warning("GameManager: Missing Input Map action '%s'." % action_name)
