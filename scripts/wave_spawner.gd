class_name WaveSpawner
extends Node

signal wave_started(wave_number: int, total_enemies: int)
signal wave_cleared(wave_number: int)
signal break_started(duration: float)
signal break_time_updated(seconds_left: float)
signal enemies_remaining_changed(remaining: int)
signal all_waves_cleared

# Exact wave table for Waves 1..5:
# Wave 1:  5 Grunts, 0 Runners (5 total)
# Wave 2:  6 Grunts, 2 Runners (8 total)
# Wave 3:  7 Grunts, 4 Runners (11 total)
# Wave 4:  8 Grunts, 6 Runners (14 total)
# Wave 5: 10 Grunts, 7 Runners (17 total)
const WAVE_GRUNTS: PackedInt32Array = [5, 6, 7, 8, 10]
const WAVE_RUNNERS: PackedInt32Array = [0, 2, 4, 6, 7]

@export_group("Spawning")
@export var enemy_scene: PackedScene
@export var spawn_interval: float = 1.0
@export var spawn_retry_interval: float = 0.5
@export var max_alive_enemies: int = 8
@export var min_spawn_distance: float = 10.0

@export_group("Waves & Scoring")
@export var wave_break_duration: float = 10.0
@export var grunt_score: int = 100
@export var runner_score: int = 150

@export_group("Debug")
@export var debug_print_events: bool = false

var current_wave: int = 0
var is_running: bool = false
var is_in_break: bool = false

var _player: Node3D = null
var _entities_container: Node3D = null
var _spawn_points: Array[Marker3D] = []

var _spawn_queue: Array[Enemy.EnemyType] = []
var _alive_enemies: int = 0
var _remaining_enemies: int = 0
var _spawn_timer_left: float = 0.0
var _break_time_left: float = 0.0
var _last_reported_break_second: int = -1
var _run_id: int = 0


func configure(player_node: Node3D, entities_node: Node3D, spawn_markers: Array[Marker3D]) -> void:
	_player = player_node
	_entities_container = entities_node
	_spawn_points = spawn_markers


func start_waves() -> void:
	if enemy_scene == null:
		push_error("WaveSpawner: enemy_scene is not assigned in the Inspector.")
		return
	if _spawn_points.is_empty():
		push_error("WaveSpawner: No Marker3D spawn points configured.")
		return

	_run_id += 1
	is_running = true
	is_in_break = false
	_spawn_queue.clear()
	_alive_enemies = 0
	_remaining_enemies = 0
	_spawn_timer_left = 0.0
	_break_time_left = 0.0
	_last_reported_break_second = -1

	_begin_wave(1)


func stop() -> void:
	_run_id += 1
	is_running = false
	is_in_break = false
	_spawn_queue.clear()
	_alive_enemies = 0
	_remaining_enemies = 0
	_spawn_timer_left = 0.0
	_break_time_left = 0.0


func get_total_waves() -> int:
	return WAVE_GRUNTS.size()


func get_enemies_remaining() -> int:
	return _remaining_enemies


func _process(delta: float) -> void:
	if not is_running or GameManager.game_state != GameManager.GameState.PLAYING:
		return

	if is_in_break:
		_process_break(delta)
		return

	if _spawn_timer_left > 0.0:
		_spawn_timer_left = maxf(_spawn_timer_left - delta, 0.0)

	if not _spawn_queue.is_empty() and _alive_enemies < max_alive_enemies and _spawn_timer_left == 0.0:
		var spawn_point: Marker3D = _pick_valid_spawn_point()
		if spawn_point != null:
			_spawn_next_enemy(spawn_point)
			_spawn_timer_left = spawn_interval
		else:
			if debug_print_events:
				print("[WaveSpawner] No valid spawn point >= %.1fm from player; waiting to retry." % min_spawn_distance)
			_spawn_timer_left = spawn_retry_interval


func _begin_wave(wave_number: int) -> void:
	current_wave = wave_number
	GameManager.wave = wave_number

	var wave_index: int = wave_number - 1
	var grunt_count: int = WAVE_GRUNTS[wave_index]
	var runner_count: int = WAVE_RUNNERS[wave_index]

	_spawn_queue.clear()
	for _i: int in range(grunt_count):
		_spawn_queue.append(Enemy.EnemyType.GRUNT)
	for _i: int in range(runner_count):
		_spawn_queue.append(Enemy.EnemyType.RUNNER)
	_spawn_queue.shuffle()

	_alive_enemies = 0
	_remaining_enemies = _spawn_queue.size()
	_spawn_timer_left = 0.0

	wave_started.emit(current_wave, _remaining_enemies)
	enemies_remaining_changed.emit(_remaining_enemies)
	AudioManager.play_sfx("wave_start")

	if debug_print_events:
		print("[WaveSpawner] Wave %d started (%d Grunts, %d Runners = %d total)" % [
			current_wave,
			grunt_count,
			runner_count,
			_remaining_enemies,
		])


func _process_break(delta: float) -> void:
	_break_time_left = maxf(_break_time_left - delta, 0.0)

	var whole_sec: int = ceili(_break_time_left)
	if whole_sec != _last_reported_break_second:
		_last_reported_break_second = whole_sec
		break_time_updated.emit(_break_time_left)
		if debug_print_events and whole_sec > 0:
			print("[WaveSpawner] Next wave in %ds..." % whole_sec)

	if _break_time_left == 0.0:
		is_in_break = false
		_last_reported_break_second = -1
		_begin_wave(current_wave + 1)


func _pick_valid_spawn_point() -> Marker3D:
	if _player == null or not is_instance_valid(_player):
		return null

	var valid_points: Array[Marker3D] = []
	var player_pos: Vector3 = _player.global_position
	var min_dist_sq: float = min_spawn_distance * min_spawn_distance

	for marker: Marker3D in _spawn_points:
		if marker == null or not is_instance_valid(marker):
			continue
		if marker.global_position.distance_squared_to(player_pos) >= min_dist_sq:
			valid_points.append(marker)

	if valid_points.is_empty():
		return null

	return valid_points[randi() % valid_points.size()]


func _spawn_next_enemy(spawn_point: Marker3D) -> void:
	if _entities_container == null or enemy_scene == null:
		return

	var next_type: Enemy.EnemyType = _spawn_queue.pop_back()
	var instance: Node = enemy_scene.instantiate()
	if not (instance is Enemy):
		push_error("WaveSpawner: enemy_scene root must use Enemy script.")
		instance.queue_free()
		return

	var enemy: Enemy = instance as Enemy
	enemy.enemy_type = next_type
	enemy.set_target(_player)
	enemy.died.connect(_on_enemy_died.bind(next_type, _run_id))

	_entities_container.add_child(enemy)
	enemy.global_position = spawn_point.global_position

	_alive_enemies += 1

	if debug_print_events:
		var type_label: String = "Grunt" if next_type == Enemy.EnemyType.GRUNT else "Runner"
		print("[WaveSpawner] Spawned %s at %s (alive: %d/%d, queued: %d)" % [
			type_label,
			spawn_point.name,
			_alive_enemies,
			max_alive_enemies,
			_spawn_queue.size(),
		])


func _on_enemy_died(enemy_type: Enemy.EnemyType, callback_run_id: int) -> void:
	if not is_running or callback_run_id != _run_id:
		return
	if GameManager.game_state != GameManager.GameState.PLAYING:
		return

	_alive_enemies = maxi(_alive_enemies - 1, 0)
	_remaining_enemies = maxi(_remaining_enemies - 1, 0)

	var points: int = grunt_score if enemy_type == Enemy.EnemyType.GRUNT else runner_score
	GameManager.add_score(points)
	enemies_remaining_changed.emit(_remaining_enemies)

	if debug_print_events:
		print("[WaveSpawner] Enemy killed (+%d pts, score: %d) | Remaining in wave: %d" % [
			points,
			GameManager.score,
			_remaining_enemies,
		])

	if _spawn_queue.is_empty() and _alive_enemies == 0:
		_on_wave_completed()


func _on_wave_completed() -> void:
	wave_cleared.emit(current_wave)

	if current_wave >= WAVE_GRUNTS.size():
		is_running = false
		if debug_print_events:
			print("[WaveSpawner] Wave %d cleared! All waves complete — VICTORY!" % current_wave)
		all_waves_cleared.emit()
		return

	is_in_break = true
	_break_time_left = wave_break_duration
	_last_reported_break_second = -1
	break_started.emit(wave_break_duration)

	if debug_print_events:
		print("[WaveSpawner] Wave %d cleared! Starting %.0fs break." % [current_wave, wave_break_duration])
