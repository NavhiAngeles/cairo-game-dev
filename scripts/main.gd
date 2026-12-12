class_name Main
extends Node3D

@export var player_spawn_position: Vector3 = Vector3(0.0, 0.1, 6.0)
@export var break_reserve_ammo_refill: int = 60
@export var debug_print_events: bool = false

@onready var arena: Arena = $Arena
@onready var player: Player = $Player
@onready var entities: Node3D = $Entities
@onready var wave_spawner: WaveSpawner = $WaveSpawner
@onready var hud: HUD = $HUD
@onready var menus: Menus = $Menus

var _pistol: Pistol = null
var _master_volume: float = 1.0


func _ready() -> void:
	_pistol = player.get_node_or_null("Head/Camera3D/Pistol") as Pistol
	if _pistol == null:
		push_warning("Main: Could not find Pistol at Player/Head/Camera3D/Pistol.")

	var spawn_markers: Array[Marker3D] = _collect_spawn_points()
	wave_spawner.configure(player, entities, spawn_markers)

	_connect_signals()
	_apply_master_volume(_master_volume)
	menus.initialize_settings(player.mouse_sensitivity, _master_volume, player.head_bob_enabled)

	return_to_main_menu()


func start_new_run() -> void:
	wave_spawner.stop()
	_clear_entities()

	player.reset_player(player_spawn_position, 0.0)
	if _pistol != null:
		_pistol.reset_ammo()
		_pistol.enabled = true

	GameManager.start_game()
	arena.reset_terrain_bag()
	wave_spawner.start_waves()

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
		GameManager.score
	)
	hud.show_terrain_banner(GameManager.wave, arena.current_terrain_name)

	if debug_print_events:
		print("[Main] New run started (HP: %d, Wave: %d, Score: %d)" % [
			player.health,
			GameManager.wave,
			GameManager.score,
		])


func restart_game() -> void:
	if debug_print_events:
		print("[Main] Restarting game...")
	start_new_run()


func pause_game() -> void:
	if GameManager.game_state != GameManager.GameState.PLAYING:
		return
	GameManager.set_paused(true)


func resume_game() -> void:
	if GameManager.game_state != GameManager.GameState.PAUSED:
		return
	GameManager.set_paused(false)


func return_to_main_menu() -> void:
	wave_spawner.stop()
	_clear_entities()

	player.reset_player(player_spawn_position, 0.0, false)
	player.controls_enabled = false
	if _pistol != null:
		_pistol.reset_ammo()
		_pistol.enabled = false

	GameManager.reset_to_menu()
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)


func quit_game() -> void:
	get_tree().quit()


func _connect_signals() -> void:
	# Gameplay -> Main
	player.died.connect(_on_player_died)
	wave_spawner.wave_cleared.connect(_on_wave_cleared)
	wave_spawner.all_waves_cleared.connect(_on_all_waves_cleared)
	GameManager.game_state_changed.connect(_on_game_state_changed)

	# Gameplay -> HUD & Feedback
	player.health_changed.connect(hud.update_health)
	if _pistol != null:
		_pistol.fired.connect(_on_pistol_fired)
		_pistol.ammo_changed.connect(hud.update_ammo)
		_pistol.hit_marker.connect(hud.show_hit_marker)
		_pistol.kill_marker.connect(hud.show_kill_marker)
		_pistol.empty_fired.connect(hud.pulse_empty_ammo)
		_pistol.reload_started.connect(hud.show_reloading)
		_pistol.reload_finished.connect(hud.hide_reloading)
	GameManager.score_changed.connect(hud.update_score)
	GameManager.wave_changed.connect(hud.update_wave)
	GameManager.game_state_changed.connect(hud.update_visibility)
	wave_spawner.enemies_remaining_changed.connect(hud.update_enemies_remaining)
	wave_spawner.break_started.connect(hud.show_break_countdown)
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
	menus.master_volume_changed.connect(_on_master_volume_changed)
	menus.head_bob_toggled.connect(_on_head_bob_toggled)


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
	player.add_screen_shake(0.22)
	player.apply_recoil_kick(1.1, randf_range(-0.25, 0.25))


func _on_wave_started_for_hud(wave_number: int, _total_enemies: int) -> void:
	hud.hide_break_countdown()
	var terrain_name: String = arena.randomize_terrain_for_wave(player)
	hud.show_terrain_banner(wave_number, terrain_name)


func _on_wave_cleared(wave_number: int) -> void:
	if wave_number < wave_spawner.get_total_waves():
		if _pistol != null:
			_pistol.refill_reserve(break_reserve_ammo_refill)
			if debug_print_events:
				print("[Main] Break ammo refill -> reserve set to %d" % _pistol.reserve_ammo)


func _on_all_waves_cleared() -> void:
	player.controls_enabled = false
	if _pistol != null:
		_pistol.cancel_reload()
		_pistol.enabled = false
	AudioManager.play_sfx("win")
	GameManager.trigger_victory()

	if debug_print_events:
		print("[Main] VICTORY! Final score: %d" % GameManager.score)


func _on_player_died() -> void:
	wave_spawner.stop()
	player.controls_enabled = false
	if _pistol != null:
		_pistol.cancel_reload()
		_pistol.enabled = false
	AudioManager.play_sfx("lose")
	GameManager.trigger_game_over()

	if debug_print_events:
		print("[Main] GAME OVER! Wave: %d | Score: %d" % [
			GameManager.wave,
			GameManager.score,
		])


func _on_game_state_changed(new_state: GameManager.GameState) -> void:
	match new_state:
		GameManager.GameState.PLAYING:
			Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED)
		GameManager.GameState.MENU, GameManager.GameState.PAUSED, GameManager.GameState.GAME_OVER, GameManager.GameState.VICTORY:
			Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)


func _on_mouse_sensitivity_changed(new_sensitivity: float) -> void:
	player.mouse_sensitivity = new_sensitivity


func _on_master_volume_changed(linear_volume: float) -> void:
	_master_volume = linear_volume
	_apply_master_volume(_master_volume)


func _on_head_bob_toggled(enabled: bool) -> void:
	player.head_bob_enabled = enabled


func _apply_master_volume(linear_volume: float) -> void:
	var bus_idx: int = AudioServer.get_bus_index("Master")
	if bus_idx == -1:
		return
	var clamped: float = clampf(linear_volume, 0.0, 1.0)
	AudioServer.set_bus_mute(bus_idx, clamped <= 0.001)
	if clamped > 0.001:
		AudioServer.set_bus_volume_db(bus_idx, linear_to_db(clamped))
