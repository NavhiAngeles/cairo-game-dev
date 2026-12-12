class_name Main
extends Node3D

@export var player_spawn_position: Vector3 = Vector3(0.0, 0.1, 6.0)
@export var break_reserve_ammo_refill: int = 60
@export var debug_print_events: bool = false
@export var enable_playtest_logger: bool = true
@export var save_playtest_csv: bool = true

@onready var arena: Arena = $Arena
@onready var player: Player = $Player
@onready var entities: Node3D = $Entities
@onready var wave_spawner: WaveSpawner = $WaveSpawner
@onready var hud: HUD = $HUD
@onready var menus: Menus = $Menus

var _pistol: Pistol = null
var _save_data: SaveData = SaveData.new()
var _playtest_logger: PlaytestLogger = PlaytestLogger.new()
var _current_mode: GameManager.GameMode = GameManager.GameMode.NORMAL
var _shots_fired: int = 0
var _shots_hit: int = 0
var _run_time_sec: float = 0.0


func _ready() -> void:
	_pistol = player.get_node_or_null("Head/Camera3D/Pistol") as Pistol
	if _pistol == null:
		push_warning("Main: Could not find Pistol at Player/Head/Camera3D/Pistol.")

	_save_data.capture_default_input_map()
	_save_data.load_from_disk()
	_save_data.apply_keybinds_to_input_map()

	var spawn_markers: Array[Marker3D] = _collect_spawn_points()
	wave_spawner.configure(player, entities, spawn_markers)
	hud.set_player(player)

	_playtest_logger.enabled = enable_playtest_logger
	_playtest_logger.save_csv = save_playtest_csv

	_connect_signals()
	_apply_all_saved_settings()
	menus.initialize_settings(_save_data)

	return_to_main_menu()


func _process(delta: float) -> void:
	if GameManager.game_state == GameManager.GameState.PLAYING:
		_run_time_sec += delta
		if not wave_spawner.is_in_break:
			_playtest_logger.tick_wave_time(delta)


func start_new_run(mode: GameManager.GameMode = GameManager.GameMode.NORMAL) -> void:
	wave_spawner.stop()
	_clear_entities()

	_current_mode = mode
	var is_endless: bool = (mode == GameManager.GameMode.ENDLESS)
	_shots_fired = 0
	_shots_hit = 0
	_run_time_sec = 0.0

	player.reset_player(player_spawn_position, 0.0)
	if _pistol != null:
		_pistol.reset_ammo()
		_pistol.enabled = true

	_playtest_logger.enabled = enable_playtest_logger
	_playtest_logger.save_csv = save_playtest_csv
	_playtest_logger.start_run(is_endless)

	GameManager.start_game(mode)
	arena.reset_terrain_bag()
	wave_spawner.start_waves(is_endless)

	var current_ammo: int = _pistol.current_ammo if _pistol != null else 0
	var reserve_ammo: int = _pistol.reserve_ammo if _pistol != null else 0
	hud.sync_initial_state(
		player.health,
		player.max_health,
		current_ammo,
		reserve_ammo,
		GameManager.wave,
		wave_spawner.get_total_waves(),
		wave_spawner.get_enemies_remaining(),
		GameManager.score,
		is_endless
	)
	hud.show_terrain_banner(GameManager.wave, arena.current_terrain_name)

	if not _save_data.seen_controls_hint:
		_save_data.seen_controls_hint = true
		_save_data.save_to_disk()
		hud.show_controls_hint(_build_controls_hint_text(), 7.0)

	if debug_print_events:
		print("[Main] New run started (Mode: %s, HP: %d, Wave: %d, Score: %d)" % [
			"ENDLESS" if is_endless else "NORMAL",
			player.health,
			GameManager.wave,
			GameManager.score,
		])


func restart_game() -> void:
	if debug_print_events:
		print("[Main] Restarting game...")
	start_new_run(_current_mode)


func pause_game() -> void:
	if GameManager.game_state != GameManager.GameState.PLAYING:
		return
	GameManager.set_paused(true)


func resume_game() -> void:
	if GameManager.game_state != GameManager.GameState.PAUSED:
		return
	GameManager.set_paused(false)


func return_to_main_menu() -> void:
	if GameManager.game_state == GameManager.GameState.PLAYING or GameManager.game_state == GameManager.GameState.PAUSED:
		_playtest_logger.finish_run("ABORTED", player.health, _get_total_ammo())
	wave_spawner.stop()
	_clear_entities()

	player.reset_player(player_spawn_position, 0.0, false)
	player.controls_enabled = false
	if _pistol != null:
		_pistol.reset_ammo()
		_pistol.enabled = false

	menus.refresh_records_display(_save_data)
	GameManager.reset_to_menu()
	AudioManager.set_low_health_state(false)
	AudioManager.set_music_paused(false)
	AudioManager.set_music_state(AudioManager.MusicState.MENU, 0.9)
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)


func quit_game() -> void:
	_save_data.save_to_disk()
	get_tree().quit()


func _connect_signals() -> void:
	# Gameplay -> Main
	player.died.connect(_on_player_died)
	player.damage_taken.connect(_on_player_damage_taken)
	player.healed.connect(_on_player_healed)
	wave_spawner.wave_cleared.connect(_on_wave_cleared)
	wave_spawner.all_waves_cleared.connect(_on_all_waves_cleared)
	GameManager.game_state_changed.connect(_on_game_state_changed)

	# Gameplay -> HUD & Stats
	player.health_changed.connect(hud.update_health)
	player.damaged_from.connect(hud.show_damage_direction)
	if _pistol != null:
		_pistol.fired.connect(_on_pistol_fired)
		_pistol.ammo_changed.connect(hud.update_ammo)
		_pistol.hit_marker.connect(_on_pistol_hit)
		_pistol.kill_marker.connect(_on_pistol_kill)
		_pistol.empty_fired.connect(hud.pulse_empty_ammo)
		_pistol.reload_started.connect(hud.show_reloading)
		_pistol.reload_finished.connect(hud.hide_reloading)
	GameManager.score_changed.connect(hud.update_score)
	GameManager.wave_changed.connect(hud.update_wave)
	GameManager.game_state_changed.connect(hud.update_visibility)
	wave_spawner.enemies_remaining_changed.connect(hud.update_enemies_remaining)
	wave_spawner.break_started.connect(_on_break_started)
	wave_spawner.break_time_updated.connect(hud.update_break_countdown)
	wave_spawner.wave_started.connect(_on_wave_started_for_hud)

	# GameManager -> Menus
	GameManager.game_state_changed.connect(menus.sync_to_game_state)

	# Menus -> Main
	menus.play_requested.connect(start_new_run)
	menus.pause_requested.connect(pause_game)
	menus.resume_requested.connect(resume_game)
	menus.restart_requested.connect(restart_game)
	menus.main_menu_requested.connect(return_to_main_menu)
	menus.quit_requested.connect(quit_game)
	menus.mouse_sensitivity_changed.connect(_on_mouse_sensitivity_changed)
	menus.fov_changed.connect(_on_fov_changed)
	menus.master_volume_changed.connect(_on_master_volume_changed)
	menus.sfx_volume_changed.connect(_on_sfx_volume_changed)
	menus.music_volume_changed.connect(_on_music_volume_changed)
	menus.fullscreen_toggled.connect(_on_fullscreen_toggled)
	menus.screen_shake_toggled.connect(_on_screen_shake_toggled)
	menus.head_bob_toggled.connect(_on_head_bob_toggled)
	menus.quality_preset_changed.connect(_on_quality_preset_changed)
	menus.keybind_changed.connect(_on_keybind_changed)
	menus.keybinds_reset_requested.connect(_on_keybinds_reset)


func _apply_all_saved_settings() -> void:
	player.mouse_sensitivity = _save_data.mouse_sensitivity
	player.set_base_fov(_save_data.fov)
	player.screen_shake_enabled = _save_data.screen_shake
	player.head_bob_enabled = _save_data.head_bob
	_apply_bus_volume("Master", _save_data.master_volume)
	_apply_bus_volume("SFX", _save_data.sfx_volume)
	_apply_bus_volume("Music", _save_data.music_volume)
	_apply_fullscreen(_save_data.fullscreen)
	var preset: Arena.QualityPreset = clampi(_save_data.quality_preset, 0, Arena.QualityPreset.size() - 1)
	arena.apply_quality_preset(preset)


func _build_controls_hint_text() -> String:
	var move_keys: String = "%s%s%s%s" % [
		SaveData.get_action_key_label("move_forward"),
		SaveData.get_action_key_label("move_left"),
		SaveData.get_action_key_label("move_back"),
		SaveData.get_action_key_label("move_right"),
	]
	return "%s Move  •  %s Sprint  •  %s Crouch  •  %s Jump  •  %s Fire  •  %s Reload  •  Esc Pause" % [
		move_keys,
		SaveData.get_action_key_label("sprint"),
		SaveData.get_action_key_label("crouch"),
		SaveData.get_action_key_label("jump"),
		SaveData.get_action_key_label("fire"),
		SaveData.get_action_key_label("reload"),
	]


func _get_run_accuracy() -> float:
	if _shots_fired <= 0:
		return 0.0
	return (float(_shots_hit) / float(_shots_fired)) * 100.0


func _collect_spawn_points() -> Array[Marker3D]:
	var markers: Array[Marker3D] = []
	var spawn_parent: Node = arena.get_node_or_null("EnemySpawnPoints")
	if spawn_parent == null:
		push_error("Main: Could not find Arena/EnemySpawnPoints.")
		return markers

	for child: Node in spawn_parent.get_children():
		if child is Marker3D:
			markers.append(child as Marker3D)
	return markers


func _clear_entities() -> void:
	for child: Node in entities.get_children():
		child.queue_free()


func _on_pistol_fired() -> void:
	_shots_fired += 1
	_playtest_logger.record_shot()
	player.add_screen_shake(0.22)
	player.apply_recoil_kick(1.1, randf_range(-0.25, 0.25))
	hud.kick_crosshair()


func _on_pistol_hit() -> void:
	_shots_hit += 1
	_playtest_logger.record_hit(false)
	hud.show_hit_marker()


func _on_pistol_kill() -> void:
	_shots_hit += 1
	_playtest_logger.record_hit(true)
	hud.show_kill_marker()


func _on_player_damage_taken(amount: int) -> void:
	_playtest_logger.record_damage_taken(amount)


func _on_player_healed(amount: int) -> void:
	_playtest_logger.record_healed(amount)


func _get_total_ammo() -> int:
	if _pistol == null:
		return 0
	return _pistol.current_ammo + _pistol.reserve_ammo


func _on_wave_started_for_hud(wave_number: int, total_enemies: int) -> void:
	hud.hide_break_countdown()
	AudioManager.set_music_wave_intensity(wave_number)
	AudioManager.set_music_state(AudioManager.MusicState.COMBAT, 0.95)
	var terrain_name: String = arena.randomize_terrain_for_wave(player)
	_playtest_logger.start_wave(wave_number, total_enemies, terrain_name)
	hud.show_terrain_banner(wave_number, terrain_name)


func _on_break_started(duration: float) -> void:
	hud.show_break_countdown(duration)
	AudioManager.set_music_state(AudioManager.MusicState.BREAK, 1.3)


func _on_wave_cleared(wave_number: int) -> void:
	_playtest_logger.end_wave(true, player.health, _get_total_ammo())
	var has_next_wave: bool = wave_spawner.is_endless() or wave_number < wave_spawner.get_total_waves()
	if has_next_wave:
		if _pistol != null:
			_pistol.refill_reserve(break_reserve_ammo_refill)
			if debug_print_events:
				print("[Main] Break ammo refill -> reserve set to %d" % _pistol.reserve_ammo)


func _on_all_waves_cleared() -> void:
	_playtest_logger.finish_run("VICTORY", player.health, _get_total_ammo())
	player.controls_enabled = false
	if _pistol != null:
		_pistol.cancel_reload()
		_pistol.enabled = false
	AudioManager.set_low_health_state(false)
	AudioManager.duck_music(-12.0, 1.8, 1.0)
	AudioManager.set_music_state(AudioManager.MusicState.MENU, 1.8)
	AudioManager.play_sfx("win")

	var acc: float = _get_run_accuracy()
	var is_new_best: bool = _save_data.record_run_result(
		GameManager.score,
		wave_spawner.get_total_waves(),
		acc,
		_run_time_sec,
		true,
		false
	)
	menus.refresh_records_display(_save_data)
	menus.set_end_of_run_stats(
		true,
		GameManager.score,
		wave_spawner.get_total_waves(),
		wave_spawner.get_total_waves(),
		acc,
		_run_time_sec,
		_save_data.best_score,
		is_new_best,
		false
	)
	GameManager.trigger_victory()


func _on_player_died() -> void:
	_playtest_logger.finish_run("DEATH", player.health, _get_total_ammo())
	wave_spawner.stop()
	player.controls_enabled = false
	if _pistol != null:
		_pistol.cancel_reload()
		_pistol.enabled = false
	AudioManager.set_low_health_state(false)
	AudioManager.duck_music(-12.0, 1.8, 1.0)
	AudioManager.set_music_state(AudioManager.MusicState.MENU, 1.8)
	AudioManager.play_sfx("lose")

	var is_endless: bool = wave_spawner.is_endless()
	var acc: float = _get_run_accuracy()
	var is_new_best: bool = _save_data.record_run_result(
		GameManager.score,
		GameManager.wave,
		acc,
		_run_time_sec,
		false,
		is_endless
	)
	var shown_best: int = _save_data.endless_best_score if is_endless else _save_data.best_score
	menus.refresh_records_display(_save_data)
	menus.set_end_of_run_stats(
		false,
		GameManager.score,
		GameManager.wave,
		wave_spawner.get_total_waves(),
		acc,
		_run_time_sec,
		shown_best,
		is_new_best,
		is_endless
	)
	GameManager.trigger_game_over()


func _on_game_state_changed(new_state: GameManager.GameState) -> void:
	AudioManager.set_music_paused(new_state == GameManager.GameState.PAUSED)
	match new_state:
		GameManager.GameState.PLAYING:
			Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED)
		GameManager.GameState.MENU, GameManager.GameState.PAUSED, GameManager.GameState.GAME_OVER, GameManager.GameState.VICTORY:
			Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)


func _on_mouse_sensitivity_changed(new_sensitivity: float) -> void:
	player.mouse_sensitivity = new_sensitivity
	_save_data.mouse_sensitivity = new_sensitivity
	_save_data.save_to_disk()


func _on_fov_changed(new_fov: float) -> void:
	player.set_base_fov(new_fov)
	_save_data.fov = new_fov
	_save_data.save_to_disk()


func _on_master_volume_changed(linear_volume: float) -> void:
	_save_data.master_volume = linear_volume
	_apply_bus_volume("Master", linear_volume)
	_save_data.save_to_disk()


func _on_sfx_volume_changed(linear_volume: float) -> void:
	_save_data.sfx_volume = linear_volume
	_apply_bus_volume("SFX", linear_volume)
	_save_data.save_to_disk()


func _on_music_volume_changed(linear_volume: float) -> void:
	_save_data.music_volume = linear_volume
	_apply_bus_volume("Music", linear_volume)
	_save_data.save_to_disk()


func _on_fullscreen_toggled(enabled: bool) -> void:
	_save_data.fullscreen = enabled
	_apply_fullscreen(enabled)
	_save_data.save_to_disk()


func _on_screen_shake_toggled(enabled: bool) -> void:
	player.screen_shake_enabled = enabled
	_save_data.screen_shake = enabled
	_save_data.save_to_disk()


func _on_head_bob_toggled(enabled: bool) -> void:
	player.head_bob_enabled = enabled
	_save_data.head_bob = enabled
	_save_data.save_to_disk()


func _on_quality_preset_changed(preset_index: int) -> void:
	var clamped: int = clampi(preset_index, 0, Arena.QualityPreset.size() - 1)
	_save_data.quality_preset = clamped
	var preset: Arena.QualityPreset = clamped
	arena.apply_quality_preset(preset)
	_save_data.save_to_disk()


func _on_keybind_changed(action: String, event: InputEvent) -> void:
	_save_data.set_action_bind(action, event)
	menus.refresh_controls_display()


func _on_keybinds_reset() -> void:
	_save_data.reset_default_keybinds()
	menus.refresh_controls_display()


func _apply_bus_volume(bus_name: String, linear_volume: float) -> void:
	var bus_idx: int = AudioServer.get_bus_index(bus_name)
	if bus_idx == -1:
		return
	var clamped: float = clampf(linear_volume, 0.0, 1.0)
	AudioServer.set_bus_mute(bus_idx, clamped <= 0.001)
	if clamped > 0.001:
		AudioServer.set_bus_volume_db(bus_idx, linear_to_db(clamped))


func _apply_fullscreen(enabled: bool) -> void:
	var target_mode: DisplayServer.WindowMode = DisplayServer.WINDOW_MODE_FULLSCREEN if enabled else DisplayServer.WINDOW_MODE_WINDOWED
	if DisplayServer.window_get_mode() != target_mode:
		DisplayServer.window_set_mode(target_mode)
