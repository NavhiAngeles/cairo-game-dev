class_name WaveSpawner
extends Node

signal wave_started(wave_number: int, total_enemies: int)
signal wave_cleared(wave_number: int)
signal break_started(duration: float)
signal break_time_updated(seconds_left: float)
signal enemies_remaining_changed(remaining: int)
signal all_waves_cleared

# Normal Mode 15-Wave Table (Waves 1..5 preserved, smoothly escalating through Wave 15):
# Wave  1:  5 Grunts,  0 Runners ( 5 total)
# Wave  2:  6 Grunts,  2 Runners ( 8 total)
# Wave  3:  7 Grunts,  4 Runners (11 total)
# Wave  4:  8 Grunts,  6 Runners (14 total)
# Wave  5: 10 Grunts,  7 Runners (17 total)
# Wave  6: 10 Grunts,  8 Runners (18 total)
# Wave  7: 11 Grunts,  9 Runners (20 total)
# Wave  8: 12 Grunts, 10 Runners (22 total)
# Wave  9: 13 Grunts, 10 Runners (23 total)
# Wave 10: 14 Grunts, 11 Runners (25 total)
# Wave 11: 14 Grunts, 12 Runners (26 total)
# Wave 12: 15 Grunts, 13 Runners (28 total)
# Wave 13: 16 Grunts, 14 Runners (30 total)
# Wave 14: 17 Grunts, 15 Runners (32 total)
# Wave 15: 18 Grunts, 16 Runners (34 total)
const NORMAL_TOTAL_WAVES: int = 15
const WAVE_GRUNTS: PackedInt32Array = [5, 6, 7, 8, 10, 10, 11, 12, 13, 14, 14, 15, 16, 17, 18]
const WAVE_RUNNERS: PackedInt32Array = [0, 2, 4, 6, 7, 8, 9, 10, 10, 11, 12, 13, 14, 15, 16]

@export_group("Spawning")
@export var enemy_scene: PackedScene
@export var spawn_interval: float = 1.0
@export var endless_min_spawn_interval: float = 0.55
@export var spawn_retry_interval: float = 0.5
@export var max_alive_enemies: int = 8
@export var enemy_pool_extra: int = 4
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
var endless_mode: bool = false

var _player: Node3D = null
var _entities_container: Node3D = null
var _spawn_points: Array[Marker3D] = []
var _enemy_pool_root: Node3D = null
var _enemy_pool: Array[Enemy] = []
var _enemy_run_ids: Dictionary = {}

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
	call_deferred("_warm_enemy_pool")


func start_waves(is_endless: bool = false) -> void:
	if enemy_scene == null:
		push_error("WaveSpawner: enemy_scene is not assigned in the Inspector.")
		return
	if _spawn_points.is_empty():
		push_error("WaveSpawner: No Marker3D spawn points configured.")
		return

	_run_id += 1
	endless_mode = is_endless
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
	_deactivate_all_pooled_enemies()


func get_total_waves() -> int:
	return 0 if endless_mode else WAVE_GRUNTS.size()


func is_endless() -> bool:
	return endless_mode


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
			_spawn_timer_left = _get_effective_spawn_interval()
		else:
			if debug_print_events:
				print("[WaveSpawner] No valid spawn point >= %.1fm from player; waiting to retry." % min_spawn_distance)
			_spawn_timer_left = spawn_retry_interval


func _get_wave_composition(wave_number: int) -> Vector2i:
	if wave_number <= WAVE_GRUNTS.size():
		var idx: int = clampi(wave_number - 1, 0, WAVE_GRUNTS.size() - 1)
		return Vector2i(WAVE_GRUNTS[idx], WAVE_RUNNERS[idx])

	# Endless Wave 16+: escalates smoothly while staying mathematically clearable on 72 rounds
	var extra_waves: int = wave_number - WAVE_GRUNTS.size()
	var grunts: int = mini(18 + int(extra_waves / 2), 20)
	var runners: int = mini(16 + extra_waves, 20)
	return Vector2i(grunts, runners)


func _get_effective_spawn_interval() -> float:
	if not endless_mode or current_wave <= WAVE_GRUNTS.size():
		return spawn_interval
	var extra: float = float(current_wave - WAVE_GRUNTS.size())
	return maxf(spawn_interval - extra * 0.045, endless_min_spawn_interval)


func _begin_wave(wave_number: int) -> void:
	current_wave = wave_number
	GameManager.wave = wave_number

	var comp: Vector2i = _get_wave_composition(wave_number)
	var grunt_count: int = comp.x
	var runner_count: int = comp.y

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
	var wave_pitch: float = clampf(0.95 + float(current_wave - 1) * 0.012, 0.95, 1.14)
	AudioManager.play_sfx("wave_start", wave_pitch, wave_pitch)

	if debug_print_events:
		print("[WaveSpawner] Wave %d started (%d Grunts, %d Runners = %d total | Endless: %s)" % [
			current_wave,
			grunt_count,
			runner_count,
			_remaining_enemies,
			str(endless_mode),
		])


func _process_break(delta: float) -> void:
	_break_time_left = maxf(_break_time_left - delta, 0.0)

	var whole_sec: int = ceili(_break_time_left)
	if whole_sec != _last_reported_break_second:
		_last_reported_break_second = whole_sec
		break_time_updated.emit(_break_time_left)
		if whole_sec >= 1 and whole_sec <= 3:
			var tick_pitch: float = 0.96 + float(3 - whole_sec) * 0.09
			AudioManager.play_sfx("break_tick", tick_pitch, tick_pitch)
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


func _get_enemy_pool_root() -> Node3D:
	if _enemy_pool_root != null and is_instance_valid(_enemy_pool_root):
		return _enemy_pool_root
	var current_scene: Node = get_tree().current_scene
	if current_scene == null:
		return null
	var existing: Node3D = current_scene.get_node_or_null("EnemyPool") as Node3D
	if existing != null:
		_enemy_pool_root = existing
		return _enemy_pool_root
	_enemy_pool_root = Node3D.new()
	_enemy_pool_root.name = "EnemyPool"
	current_scene.add_child(_enemy_pool_root)
	return _enemy_pool_root


func _warm_enemy_pool() -> void:
	if enemy_scene == null:
		return
	var pool_root: Node3D = _get_enemy_pool_root()
	if pool_root == null:
		return
	var target_size: int = maxi(max_alive_enemies + enemy_pool_extra, 1)
	while _enemy_pool.size() < target_size:
		if _create_pooled_enemy(pool_root) == null:
			break


func _create_pooled_enemy(pool_root: Node3D) -> Enemy:
	var instance: Node = enemy_scene.instantiate()
	if not (instance is Enemy):
		push_error("WaveSpawner: enemy_scene root must use Enemy script.")
		instance.queue_free()
		return null
	var enemy: Enemy = instance as Enemy
	enemy.is_pooled = true
	enemy.died.connect(_on_pooled_enemy_died.bind(enemy))
	pool_root.add_child(enemy)
	_enemy_pool.append(enemy)
	return enemy


func _acquire_pooled_enemy() -> Enemy:
	for enemy: Enemy in _enemy_pool:
		if is_instance_valid(enemy) and enemy.is_available_in_pool():
			return enemy
	var pool_root: Node3D = _get_enemy_pool_root()
	if pool_root == null:
		return null
	return _create_pooled_enemy(pool_root)


func _deactivate_all_pooled_enemies() -> void:
	for enemy: Enemy in _enemy_pool:
		if is_instance_valid(enemy):
			enemy.deactivate_to_pool()


func _spawn_next_enemy(spawn_point: Marker3D) -> void:
	if enemy_scene == null:
		return

	var enemy: Enemy = _acquire_pooled_enemy()
	if enemy == null:
		return

	var next_type: Enemy.EnemyType = _spawn_queue.pop_back()
	_enemy_run_ids[enemy.get_instance_id()] = _run_id
	enemy.activate_from_pool(next_type, _player, spawn_point.global_position)

	_alive_enemies += 1

	if debug_print_events:
		var type_label: String = "Grunt" if next_type == Enemy.EnemyType.GRUNT else "Runner"
		print("[WaveSpawner] Spawned %s at %s (alive: %d/%d, queued: %d, pool: %d)" % [
			type_label,
			spawn_point.name,
			_alive_enemies,
			max_alive_enemies,
			_spawn_queue.size(),
			_enemy_pool.size(),
		])


func _on_pooled_enemy_died(enemy: Enemy) -> void:
	if enemy == null or not is_instance_valid(enemy):
		return
	var callback_run_id: int = int(_enemy_run_ids.get(enemy.get_instance_id(), -1))
	_on_enemy_died(enemy.enemy_type, callback_run_id)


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

	if not endless_mode and current_wave >= WAVE_GRUNTS.size():
		is_running = false
		if debug_print_events:
			print("[WaveSpawner] Wave %d cleared! All %d waves complete — VICTORY!" % [current_wave, WAVE_GRUNTS.size()])
		all_waves_cleared.emit()
		return

	is_in_break = true
	_break_time_left = wave_break_duration
	_last_reported_break_second = -1
	break_started.emit(wave_break_duration)

	if debug_print_events:
		print("[WaveSpawner] Wave %d cleared! Starting %.0fs break." % [current_wave, wave_break_duration])
