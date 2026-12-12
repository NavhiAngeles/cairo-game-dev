class_name Enemy
extends CharacterBody3D

signal died

enum EnemyType {
	GRUNT,
	RUNNER,
}

enum State {
	IDLE,
	CHASE,
	ATTACK,
	DEAD,
}

@export var enemy_type: EnemyType = EnemyType.GRUNT

@export_group("Grunt Stats")
@export var grunt_max_health: int = 50
@export var grunt_move_speed: float = 3.0
@export var grunt_attack_damage: int = 10
@export var grunt_attack_cooldown: float = 1.0
@export var grunt_windup_duration: float = 0.30

@export_group("Runner Stats")
@export var runner_max_health: int = 25
@export var runner_move_speed: float = 5.0
@export var runner_attack_damage: int = 5
@export var runner_attack_cooldown: float = 0.8
@export var runner_windup_duration: float = 0.22

@export_group("Combat & Movement")
@export var melee_range: float = 2.0
@export var turn_speed: float = 10.0
@export var gravity: float = 9.8
@export var path_update_interval: float = 0.1
@export var runner_intercept_lead: float = 0.35
@export var runner_flank_offset: float = 2.2

@export_group("Feel & Readability")
@export var spawn_duration: float = 0.30
@export var stagger_duration: float = 0.12
@export var stagger_knockback: float = 2.6
@export var separation_radius: float = 1.45
@export var separation_strength: float = 2.8
@export var stuck_check_interval: float = 0.6
@export var stuck_min_distance: float = 0.35

@export_group("Drops & VFX")
@export var health_pack_scene: PackedScene
@export_range(0.0, 1.0, 0.01) var health_pack_drop_chance: float = 0.2
@export var attack_vfx_scene: PackedScene

@export_group("Custom GLB Models")
@export var grunt_glb_scene: PackedScene
@export var runner_glb_scene: PackedScene
@export var glb_facing_yaw_deg: float = 180.0
@export var glb_scale: float = 1.0
@export var anim_idle: StringName = &"Idle"
@export var anim_move: StringName = &"Run"
@export var anim_attack: StringName = &"Attack"
@export var anim_death: StringName = &"Death"

@export_group("Debug")
@export var debug_print_events: bool = false

var state: State = State.IDLE
var max_health: int = 50
var health: int = 50

var _move_speed: float = 3.0
var _attack_damage: int = 10
var _attack_cooldown: float = 1.0
var _windup_duration: float = 0.30

var _target: Node3D = null
var _attack_cooldown_left: float = 0.0
var _path_update_left: float = 0.0
var _spawn_lock_left: float = 0.0
var _stagger_left: float = 0.0
var _stagger_velocity: Vector3 = Vector3.ZERO
var _is_attacking_anim: bool = false
var _has_emitted_died: bool = false
var _flank_sign: float = 1.0

var _walk_phase: float = 0.0
var _stuck_timer: float = 0.0
var _last_stuck_check_pos: Vector3 = Vector3.ZERO
var _stuck_strikes: int = 0
var _unstuck_left: float = 0.0
var _unstuck_dir: Vector3 = Vector3.ZERO

var _active_meshes: Array[MeshInstance3D] = []
var _upper_body: Node3D = null
var _arm_left: Node3D = null
var _arm_right: Node3D = null
var _leg_left: Node3D = null
var _leg_right: Node3D = null
var _upper_body_rest_rot: Vector3 = Vector3.ZERO
var _upper_body_rest_pos: Vector3 = Vector3.ZERO

var _hit_flash_overlay: StandardMaterial3D = null
var _windup_overlay: StandardMaterial3D = null
var _flash_tween: Tween = null
var _attack_tween: Tween = null
var _flinch_tween: Tween = null
var _spawn_tween: Tween = null
var _custom_glb_instance: Node3D = null
var _glb_anim_player: AnimationPlayer = null

@onready var collision_shape: CollisionShape3D = $CollisionShape3D
@onready var visual_root: Node3D = $VisualRoot
@onready var model_slot: Node3D = $VisualRoot/ModelSlot
@onready var grunt_visual: Node3D = $VisualRoot/ModelSlot/GruntVisual
@onready var runner_visual: Node3D = $VisualRoot/ModelSlot/RunnerVisual
@onready var nav_agent: NavigationAgent3D = $NavigationAgent3D
@onready var los_ray: RayCast3D = $LosRay
@onready var attack_vfx_origin: Marker3D = $AttackVfxOrigin
@onready var attack_light_3d: OmniLight3D = $AttackLight3D
@onready var attack_audio_3d: AudioStreamPlayer3D = $AttackAudio3D


func _ready() -> void:
	los_ray.enabled = false
	add_to_group("enemies")
	_flank_sign = 1.0 if randf() < 0.5 else -1.0
	_path_update_left = randf_range(0.0, path_update_interval)
	_last_stuck_check_pos = global_position
	_create_overlay_materials()
	apply_enemy_type(enemy_type)
	_find_player_target()
	_play_spawn_effect()


func apply_enemy_type(new_type: EnemyType) -> void:
	enemy_type = new_type
	match enemy_type:
		EnemyType.GRUNT:
			max_health = grunt_max_health
			_move_speed = grunt_move_speed
			_attack_damage = grunt_attack_damage
			_attack_cooldown = grunt_attack_cooldown
			_windup_duration = grunt_windup_duration
		EnemyType.RUNNER:
			max_health = runner_max_health
			_move_speed = runner_move_speed
			_attack_damage = runner_attack_damage
			_attack_cooldown = runner_attack_cooldown
			_windup_duration = runner_windup_duration

	health = max_health
	if attack_light_3d != null:
		attack_light_3d.light_color = Color(1.0, 0.55, 0.16, 1.0) if enemy_type == EnemyType.GRUNT else Color(0.22, 0.92, 1.0, 1.0)
		attack_light_3d.light_energy = 0.0
	_sync_visual_for_type()


func set_target(target_node: Node3D) -> void:
	_target = target_node


func is_dead() -> bool:
	return state == State.DEAD


func take_damage(amount: int) -> void:
	if amount <= 0 or state == State.DEAD:
		return

	health = maxi(health - amount, 0)
	_play_hit_flash()

	if debug_print_events:
		print("[%s] Took %d damage | HP: %d / %d" % [name, amount, health, max_health])

	if health == 0:
		_die()
	else:
		_apply_stagger()


func _physics_process(delta: float) -> void:
	if state == State.DEAD:
		return

	if not is_on_floor():
		velocity.y -= gravity * delta

	if _attack_cooldown_left > 0.0:
		_attack_cooldown_left = maxf(_attack_cooldown_left - delta, 0.0)

	if _target == null or not is_instance_valid(_target):
		_find_player_target()

	if _spawn_lock_left > 0.0:
		_spawn_lock_left = maxf(_spawn_lock_left - delta, 0.0)
		velocity.x = 0.0
		velocity.z = 0.0
		move_and_slide()
		return

	if _stagger_left > 0.0:
		_stagger_left = maxf(_stagger_left - delta, 0.0)
		var decay_ratio: float = _stagger_left / maxf(stagger_duration, 0.01)
		velocity.x = _stagger_velocity.x * decay_ratio
		velocity.z = _stagger_velocity.z * decay_ratio
		move_and_slide()
		_update_locomotion_animation(delta)
		return

	match state:
		State.IDLE:
			_process_idle()
		State.CHASE:
			_process_chase(delta)
		State.ATTACK:
			_process_attack(delta)

	move_and_slide()
	_update_locomotion_animation(delta)


func _process_idle() -> void:
	velocity.x = 0.0
	velocity.z = 0.0
	if _has_living_target():
		_last_stuck_check_pos = global_position
		_stuck_timer = 0.0
		_stuck_strikes = 0
		_path_update_left = 0.0
		_set_state(State.CHASE)


func _process_chase(delta: float) -> void:
	if not _has_living_target():
		_set_state(State.IDLE)
		return

	if _is_in_melee_range() and _has_line_of_sight():
		_stuck_strikes = 0
		_unstuck_left = 0.0
		_set_state(State.ATTACK)
		return

	var desired_dir: Vector3 = Vector3.ZERO
	if _unstuck_left > 0.0:
		_unstuck_left = maxf(_unstuck_left - delta, 0.0)
		desired_dir = _unstuck_dir
	else:
		var hunt_target_pos: Vector3 = _compute_hunt_destination()
		var nav_ready: bool = NavigationServer3D.map_get_iteration_id(nav_agent.get_navigation_map()) != 0
		var move_target: Vector3 = hunt_target_pos

		if nav_ready:
			_path_update_left -= delta
			if _path_update_left <= 0.0:
				nav_agent.target_position = hunt_target_pos
				_path_update_left = path_update_interval

			if not nav_agent.is_navigation_finished():
				var next_nav_pos: Vector3 = nav_agent.get_next_path_position()
				if next_nav_pos.distance_squared_to(global_position) > 0.01:
					move_target = next_nav_pos

		var to_next: Vector3 = move_target - global_position
		to_next.y = 0.0
		if to_next.length_squared() > 0.001:
			desired_dir = to_next.normalized()
		else:
			# Direct pursuit fallback if nav point matches current position
			var direct: Vector3 = _target.global_position - global_position
			direct.y = 0.0
			if direct.length_squared() > 0.001:
				desired_dir = direct.normalized()

	var separation: Vector3 = _compute_separation_vector()
	var combined_vel: Vector3 = desired_dir * _move_speed + separation * separation_strength
	combined_vel.y = 0.0
	if combined_vel.length() > _move_speed:
		combined_vel = combined_vel.normalized() * _move_speed

	velocity.x = combined_vel.x
	velocity.z = combined_vel.z

	if combined_vel.length_squared() > 0.04:
		_face_direction(combined_vel.normalized(), delta)

	_update_stuck_recovery(delta)


func _compute_hunt_destination() -> Vector3:
	var target_pos: Vector3 = _target.global_position
	if enemy_type != EnemyType.RUNNER:
		return target_pos

	# Runners predict player motion & slightly flank when far, then lock straight in close
	var dist_to_player: float = global_position.distance_to(target_pos)
	if dist_to_player <= 4.5:
		return target_pos

	var lead_offset: Vector3 = Vector3.ZERO
	if _target is CharacterBody3D:
		var target_vel: Vector3 = (_target as CharacterBody3D).velocity
		target_vel.y = 0.0
		lead_offset = target_vel * runner_intercept_lead

	var to_player: Vector3 = target_pos - global_position
	to_player.y = 0.0
	var flank: Vector3 = Vector3.ZERO
	if to_player.length_squared() > 0.01:
		var dir: Vector3 = to_player.normalized()
		flank = Vector3(-dir.z, 0.0, dir.x) * (_flank_sign * runner_flank_offset)

	var desired: Vector3 = target_pos + lead_offset + flank
	desired.x = clampf(desired.x, -18.5, 18.5)
	desired.z = clampf(desired.z, -18.5, 18.5)
	return desired


func _process_attack(delta: float) -> void:
	# Gentle separation so melee attackers fan around the player instead of stacking
	var separation: Vector3 = _compute_separation_vector()
	if separation.length_squared() > 0.01:
		var nudge: Vector3 = separation.normalized() * minf(_move_speed * 0.45, 1.5)
		velocity.x = nudge.x
		velocity.z = nudge.z
	else:
		velocity.x = 0.0
		velocity.z = 0.0

	if not _has_living_target():
		_cancel_attack_animation()
		_set_state(State.IDLE)
		return

	var to_target: Vector3 = _target.global_position - global_position
	to_target.y = 0.0
	if to_target.length_squared() > 0.001:
		_face_direction(to_target.normalized(), delta)

	if _is_attacking_anim:
		return

	if not _is_in_melee_range() or not _has_line_of_sight():
		_last_stuck_check_pos = global_position
		_stuck_timer = 0.0
		_set_state(State.CHASE)
		return

	if _attack_cooldown_left <= 0.0:
		_start_attack_sequence()


func _start_attack_sequence() -> void:
	_is_attacking_anim = true
	_attack_cooldown_left = _attack_cooldown

	if _attack_tween != null and _attack_tween.is_valid():
		_attack_tween.kill()

	_apply_windup_highlight(true)
	_play_glb_anim(anim_attack, true)

	_attack_tween = create_tween()
	var windup_t: float = _windup_duration
	var strike_t: float = 0.09
	var recover_t: float = 0.18

	if enemy_type == EnemyType.GRUNT:
		# Grunt telegraph: rear back & raise heavy shock hammer + left arm high overhead
		_attack_tween.tween_property(visual_root, "position:z", 0.16, windup_t).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		if attack_light_3d != null:
			_attack_tween.parallel().tween_property(attack_light_3d, "light_energy", 2.8, windup_t).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		if _upper_body != null:
			_attack_tween.parallel().tween_property(_upper_body, "rotation:x", _upper_body_rest_rot.x + deg_to_rad(16.0), windup_t)
		if _arm_left != null:
			_attack_tween.parallel().tween_property(_arm_left, "rotation:x", deg_to_rad(145.0), windup_t).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		if _arm_right != null:
			_attack_tween.parallel().tween_property(_arm_right, "rotation:x", deg_to_rad(160.0), windup_t).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)

		# Strike impact callback + heavy shock-hammer slam down & forward
		_attack_tween.tween_callback(_on_attack_impact)
		_attack_tween.tween_property(visual_root, "position:z", -0.44, strike_t).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		if attack_light_3d != null:
			_attack_tween.parallel().tween_property(attack_light_3d, "light_energy", 4.5, strike_t * 0.5)
		if _upper_body != null:
			_attack_tween.parallel().tween_property(_upper_body, "rotation:x", _upper_body_rest_rot.x - deg_to_rad(20.0), strike_t)
		if _arm_left != null:
			_attack_tween.parallel().tween_property(_arm_left, "rotation:x", deg_to_rad(45.0), strike_t)
		if _arm_right != null:
			_attack_tween.parallel().tween_property(_arm_right, "rotation:x", deg_to_rad(35.0), strike_t)
	else:
		# Runner telegraph: crouch & coil twin forearm blades back to slash
		_attack_tween.tween_property(visual_root, "position", Vector3(0.0, -0.1, 0.14), windup_t).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		if attack_light_3d != null:
			_attack_tween.parallel().tween_property(attack_light_3d, "light_energy", 2.8, windup_t).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		if _upper_body != null:
			_attack_tween.parallel().tween_property(_upper_body, "rotation:y", deg_to_rad(-28.0), windup_t)
		if _arm_left != null:
			_attack_tween.parallel().tween_property(_arm_left, "rotation:x", deg_to_rad(-40.0), windup_t)
		if _arm_right != null:
			_attack_tween.parallel().tween_property(_arm_right, "rotation:x", deg_to_rad(150.0), windup_t)

		# Strike impact callback + fast lunging twin-blade slash forward
		_attack_tween.tween_callback(_on_attack_impact)
		_attack_tween.tween_property(visual_root, "position", Vector3(0.0, 0.03, -0.5), strike_t).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		if attack_light_3d != null:
			_attack_tween.parallel().tween_property(attack_light_3d, "light_energy", 4.0, strike_t * 0.5)
		if _upper_body != null:
			_attack_tween.parallel().tween_property(_upper_body, "rotation:y", deg_to_rad(32.0), strike_t)
		if _arm_left != null:
			_attack_tween.parallel().tween_property(_arm_left, "rotation:x", deg_to_rad(90.0), strike_t)
		if _arm_right != null:
			_attack_tween.parallel().tween_property(_arm_right, "rotation:x", deg_to_rad(38.0), strike_t)

	# Recover smoothly to neutral pose
	_attack_tween.tween_property(visual_root, "position", Vector3.ZERO, recover_t).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	if attack_light_3d != null:
		_attack_tween.parallel().tween_property(attack_light_3d, "light_energy", 0.0, recover_t)
	if _upper_body != null:
		_attack_tween.parallel().tween_property(_upper_body, "rotation", _upper_body_rest_rot, recover_t)
	if _arm_left != null:
		_attack_tween.parallel().tween_property(_arm_left, "rotation:x", 0.0, recover_t)
	if _arm_right != null:
		_attack_tween.parallel().tween_property(_arm_right, "rotation:x", 0.0, recover_t)

	_attack_tween.tween_callback(func() -> void: _is_attacking_anim = false)


func _on_attack_impact() -> void:
	if state == State.DEAD:
		return

	_apply_windup_highlight(false)
	_play_attack_sound_3d()
	_spawn_attack_vfx()

	if _has_living_target() and _is_in_melee_range() and _has_line_of_sight():
		if _target.has_method("take_damage"):
			_target.call("take_damage", _attack_damage)
			if debug_print_events:
				print("[%s] Landed attack for %d damage" % [name, _attack_damage])


func _spawn_attack_vfx() -> void:
	if attack_vfx_scene == null:
		return
	var parent_node: Node = get_parent()
	if parent_node == null:
		return

	var instance: Node = attack_vfx_scene.instantiate()
	if not (instance is AttackSlashVfx):
		instance.queue_free()
		return

	parent_node.add_child(instance)
	var vfx: AttackSlashVfx = instance as AttackSlashVfx
	if attack_vfx_origin != null:
		vfx.global_transform = attack_vfx_origin.global_transform
	else:
		vfx.global_position = global_position + Vector3(0.0, 1.15, 0.0)
		vfx.global_rotation = global_rotation
	vfx.play(enemy_type == EnemyType.GRUNT)


func _cancel_attack_animation() -> void:
	if _attack_tween != null and _attack_tween.is_valid():
		_attack_tween.kill()
	_is_attacking_anim = false
	_apply_windup_highlight(false)
	if attack_light_3d != null:
		attack_light_3d.light_energy = 0.0
	visual_root.position = Vector3.ZERO


func _play_attack_sound_3d() -> void:
	if attack_audio_3d == null:
		return
	var stream: AudioStream = AudioManager.get_stream("enemy_attack")
	if stream == null:
		return
	attack_audio_3d.stream = stream
	attack_audio_3d.pitch_scale = randf_range(0.92, 1.08)
	attack_audio_3d.play()


func _apply_stagger() -> void:
	_stagger_left = stagger_duration
	var push_dir: Vector3 = Vector3.ZERO
	if _target != null and is_instance_valid(_target):
		push_dir = global_position - _target.global_position
		push_dir.y = 0.0
	if push_dir.length_squared() > 0.001:
		_stagger_velocity = push_dir.normalized() * stagger_knockback
	else:
		_stagger_velocity = transform.basis.z * stagger_knockback

	if _upper_body != null and not _is_attacking_anim:
		if _flinch_tween != null and _flinch_tween.is_valid():
			_flinch_tween.kill()
		var flinch_z: float = deg_to_rad(randf_range(-8.0, 8.0))
		_flinch_tween = create_tween()
		_flinch_tween.tween_property(
			_upper_body,
			"rotation",
			_upper_body_rest_rot + Vector3(deg_to_rad(14.0), 0.0, flinch_z),
			0.045
		).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		_flinch_tween.tween_property(
			_upper_body,
			"rotation",
			_upper_body_rest_rot,
			0.11
		).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)


func _die() -> void:
	if state == State.DEAD:
		return

	_set_state(State.DEAD)
	remove_from_group("enemies")
	_cancel_attack_animation()
	if _flinch_tween != null and _flinch_tween.is_valid():
		_flinch_tween.kill()
	if _spawn_tween != null and _spawn_tween.is_valid():
		_spawn_tween.kill()

	velocity = Vector3.ZERO
	collision_layer = 0
	collision_mask = 0
	collision_shape.set_deferred("disabled", true)

	if not _has_emitted_died:
		_has_emitted_died = true
		died.emit()

	AudioManager.play_sfx_3d("enemy_death", global_position + Vector3(0.0, 1.0, 0.0), get_parent(), 0.92, 1.08)
	_try_drop_health_pack()

	if _play_glb_anim(anim_death, true):
		var glb_death_tween: Tween = create_tween()
		glb_death_tween.tween_interval(0.55)
		glb_death_tween.tween_property(visual_root, "scale", Vector3(0.05, 0.05, 0.05), 0.18).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		glb_death_tween.tween_callback(queue_free)
		return

	# Topple backward onto the arena floor with a crisp bounce, then sink & despawn
	var death_tween: Tween = create_tween()
	var fall_yaw_twist: float = deg_to_rad(randf_range(-18.0, 18.0))
	death_tween.tween_property(
		visual_root,
		"rotation",
		Vector3(deg_to_rad(88.0), fall_yaw_twist, 0.0),
		0.32
	).set_trans(Tween.TRANS_BOUNCE).set_ease(Tween.EASE_OUT)
	death_tween.parallel().tween_property(
		visual_root,
		"position",
		Vector3(0.0, 0.16, 0.35),
		0.32
	).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	if _arm_left != null:
		death_tween.parallel().tween_property(_arm_left, "rotation:x", deg_to_rad(55.0), 0.25)
	if _arm_right != null:
		death_tween.parallel().tween_property(_arm_right, "rotation:x", deg_to_rad(45.0), 0.25)
	death_tween.tween_interval(0.18)
	death_tween.tween_property(visual_root, "scale", Vector3(0.05, 0.05, 0.05), 0.16).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	death_tween.tween_callback(queue_free)


func _try_drop_health_pack() -> void:
	if GameManager.game_state != GameManager.GameState.PLAYING:
		return
	if health_pack_scene == null:
		return
	if randf() >= health_pack_drop_chance:
		return

	var pack_instance: Node = health_pack_scene.instantiate()
	var parent_node: Node = get_parent()
	if parent_node == null:
		pack_instance.queue_free()
		return

	if pack_instance is Node3D:
		(pack_instance as Node3D).position = position
	parent_node.add_child(pack_instance)

	if debug_print_events:
		print("[%s] Dropped HealthPack!" % name)


func _compute_separation_vector() -> Vector3:
	var push: Vector3 = Vector3.ZERO
	var sep_sq: float = separation_radius * separation_radius

	for node: Node in get_tree().get_nodes_in_group("enemies"):
		if node == self or not (node is Node3D):
			continue
		var other: Node3D = node as Node3D
		var diff: Vector3 = global_position - other.global_position
		diff.y = 0.0
		var dist_sq: float = diff.length_squared()
		if dist_sq < sep_sq:
			if dist_sq < 0.0001:
				var angle: float = float(get_instance_id() % 360) * PI / 180.0
				push += Vector3(cos(angle), 0.0, sin(angle))
			else:
				var dist: float = sqrt(dist_sq)
				var weight: float = (separation_radius - dist) / separation_radius
				push += (diff / dist) * weight

	return push


func _update_stuck_recovery(delta: float) -> void:
	_stuck_timer += delta
	if _stuck_timer < stuck_check_interval:
		return
	_stuck_timer = 0.0

	var moved_sq: float = global_position.distance_squared_to(_last_stuck_check_pos)
	_last_stuck_check_pos = global_position

	if moved_sq >= stuck_min_distance * stuck_min_distance:
		_stuck_strikes = 0
		return

	_stuck_strikes += 1
	nav_agent.target_position = _target.global_position

	var to_target: Vector3 = _target.global_position - global_position
	to_target.y = 0.0
	var forward: Vector3 = to_target.normalized() if to_target.length_squared() > 0.001 else -transform.basis.z
	var side_sign: float = 1.0 if (_stuck_strikes % 2 == 1) else -1.0
	var lateral: Vector3 = Vector3(-forward.z, 0.0, forward.x) * side_sign

	_unstuck_dir = (lateral * 0.85 + forward * 0.35).normalized()
	_unstuck_left = 0.45

	if _stuck_strikes >= 2 and is_on_floor():
		velocity.y = 3.2

	if _stuck_strikes >= 4:
		var nav_map: RID = nav_agent.get_navigation_map()
		if NavigationServer3D.map_get_iteration_id(nav_map) != 0:
			var safe_point: Vector3 = NavigationServer3D.map_get_closest_point(nav_map, global_position)
			global_position = safe_point + Vector3(0.0, 0.1, 0.0)
		_stuck_strikes = 0

	if debug_print_events:
		print("[%s] Stuck recovery triggered (strike %d)" % [name, _stuck_strikes])


func _update_locomotion_animation(delta: float) -> void:
	var horiz_speed: float = Vector2(velocity.x, velocity.z).length()
	if _glb_anim_player != null:
		if not _is_attacking_anim and state != State.DEAD:
			if horiz_speed > 0.35 and state == State.CHASE:
				_play_glb_anim(anim_move, false)
			else:
				_play_glb_anim(anim_idle, false)
		return

	if _leg_left == null or _leg_right == null:
		return

	var blend_t: float = minf(12.0 * delta, 1.0)
	var is_runner: bool = (enemy_type == EnemyType.RUNNER)

	if horiz_speed > 0.35 and state == State.CHASE:
		var freq: float = 3.4 if is_runner else 2.5
		_walk_phase += delta * horiz_speed * freq

		var leg_amp: float = deg_to_rad(46.0 if is_runner else 28.0)
		var arm_amp: float = deg_to_rad(48.0 if is_runner else 22.0)
		var bounce_amp: float = 0.065 if is_runner else 0.035
		var roll_amp: float = deg_to_rad(5.5 if is_runner else 3.5)

		var swing: float = sin(_walk_phase)
		_leg_left.rotation.x = lerpf(_leg_left.rotation.x, swing * leg_amp, blend_t)
		_leg_right.rotation.x = lerpf(_leg_right.rotation.x, -swing * leg_amp, blend_t)

		if not _is_attacking_anim:
			if _arm_left != null:
				_arm_left.rotation.x = lerpf(_arm_left.rotation.x, -swing * arm_amp, blend_t)
			if _arm_right != null:
				_arm_right.rotation.x = lerpf(_arm_right.rotation.x, swing * arm_amp, blend_t)
			if _upper_body != null and (_flinch_tween == null or not _flinch_tween.is_valid()):
				var bounce_y: float = absf(cos(_walk_phase)) * bounce_amp
				_upper_body.position.y = lerpf(_upper_body.position.y, _upper_body_rest_pos.y + bounce_y, blend_t)
				var extra_lean: float = deg_to_rad(-6.0) if is_runner else deg_to_rad(-3.0)
				_upper_body.rotation.x = lerpf(_upper_body.rotation.x, _upper_body_rest_rot.x + extra_lean, blend_t)
				_upper_body.rotation.z = lerpf(_upper_body.rotation.z, swing * roll_amp, blend_t)
	else:
		_leg_left.rotation.x = lerpf(_leg_left.rotation.x, 0.0, blend_t)
		_leg_right.rotation.x = lerpf(_leg_right.rotation.x, 0.0, blend_t)
		if not _is_attacking_anim:
			if _arm_left != null:
				_arm_left.rotation.x = lerpf(_arm_left.rotation.x, 0.0, blend_t)
			if _arm_right != null:
				_arm_right.rotation.x = lerpf(_arm_right.rotation.x, 0.0, blend_t)
			if _upper_body != null and (_flinch_tween == null or not _flinch_tween.is_valid()):
				_upper_body.position.y = lerpf(_upper_body.position.y, _upper_body_rest_pos.y, blend_t)
				_upper_body.rotation = _upper_body.rotation.lerp(_upper_body_rest_rot, blend_t)


func _play_spawn_effect() -> void:
	_spawn_lock_left = spawn_duration * 0.75
	visual_root.scale = Vector3(0.05, 0.05, 0.05)

	if _spawn_tween != null and _spawn_tween.is_valid():
		_spawn_tween.kill()
	_spawn_tween = create_tween()
	_spawn_tween.tween_property(visual_root, "scale", Vector3.ONE, spawn_duration).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)

	# Expanding low-poly glowing spawn ring on the floor
	var ring_mesh_inst: MeshInstance3D = MeshInstance3D.new()
	var ring_mesh: CylinderMesh = CylinderMesh.new()
	ring_mesh.top_radius = 0.65
	ring_mesh.bottom_radius = 0.75
	ring_mesh.height = 0.08
	ring_mesh.radial_segments = 8
	ring_mesh.rings = 1
	ring_mesh_inst.mesh = ring_mesh
	ring_mesh_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	var ring_color: Color = Color(1.0, 0.35, 0.25, 0.85) if enemy_type == EnemyType.GRUNT else Color(0.25, 0.92, 1.0, 0.85)
	var ring_mat: StandardMaterial3D = StandardMaterial3D.new()
	ring_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	ring_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	ring_mat.albedo_color = ring_color
	ring_mesh_inst.material_override = ring_mat

	add_child(ring_mesh_inst)
	ring_mesh_inst.position = Vector3(0.0, 0.05, 0.0)
	ring_mesh_inst.scale = Vector3(0.25, 1.0, 0.25)

	var ring_tween: Tween = create_tween()
	ring_tween.tween_property(ring_mesh_inst, "scale", Vector3(2.2, 0.3, 2.2), 0.42).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	ring_tween.parallel().tween_property(ring_mat, "albedo_color:a", 0.0, 0.42).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	ring_tween.tween_callback(ring_mesh_inst.queue_free)


func _find_player_target() -> void:
	var found: Node = get_tree().get_first_node_in_group("player")
	if found is Node3D:
		_target = found as Node3D


func _has_living_target() -> bool:
	if _target == null or not is_instance_valid(_target):
		return false
	if _target.has_method("is_dead") and bool(_target.call("is_dead")):
		return false
	return true


func _is_in_melee_range() -> bool:
	if _target == null:
		return false
	return global_position.distance_to(_target.global_position) <= melee_range


func _has_line_of_sight() -> bool:
	if _target == null:
		return false

	var target_aim_pos: Vector3 = _target.global_position + Vector3(0.0, 1.0, 0.0)
	los_ray.target_position = los_ray.to_local(target_aim_pos)
	los_ray.force_raycast_update()
	if not los_ray.is_colliding():
		return false
	return los_ray.get_collider() == _target


func _face_direction(direction: Vector3, delta: float) -> void:
	var target_yaw: float = atan2(-direction.x, -direction.z)
	rotation.y = lerp_angle(rotation.y, target_yaw, minf(turn_speed * delta, 1.0))


func _set_state(new_state: State) -> void:
	if state == new_state:
		return
	state = new_state
	if debug_print_events:
		print("[%s] State -> %s" % [name, State.keys()[state]])


func _sync_visual_for_type() -> void:
	if grunt_visual == null or runner_visual == null:
		return

	if _custom_glb_instance != null and is_instance_valid(_custom_glb_instance):
		_custom_glb_instance.queue_free()
		_custom_glb_instance = null
	_glb_anim_player = null

	var is_grunt: bool = (enemy_type == EnemyType.GRUNT)
	var custom_scene: PackedScene = grunt_glb_scene if is_grunt else runner_glb_scene
	if custom_scene != null and model_slot != null:
		grunt_visual.visible = false
		runner_visual.visible = false
		_upper_body = null
		_arm_left = null
		_arm_right = null
		_leg_left = null
		_leg_right = null

		var inst: Node = custom_scene.instantiate()
		if inst is Node3D:
			_custom_glb_instance = inst as Node3D
			_custom_glb_instance.rotation_degrees = Vector3(0.0, glb_facing_yaw_deg, 0.0)
			_custom_glb_instance.scale = Vector3.ONE * glb_scale
			model_slot.add_child(_custom_glb_instance)
			_glb_anim_player = _custom_glb_instance.find_child("AnimationPlayer", true, false) as AnimationPlayer
			_active_meshes.clear()
			_collect_meshes(_custom_glb_instance)
			_play_glb_anim(anim_idle, true)
			return
		inst.queue_free()

	grunt_visual.visible = is_grunt
	runner_visual.visible = not is_grunt

	var active_visual: Node3D = grunt_visual if is_grunt else runner_visual
	_upper_body = active_visual.get_node_or_null("UpperBody") as Node3D
	_leg_left = active_visual.get_node_or_null("LegPivotLeft") as Node3D
	_leg_right = active_visual.get_node_or_null("LegPivotRight") as Node3D
	if _upper_body != null:
		_upper_body_rest_rot = _upper_body.rotation
		_upper_body_rest_pos = _upper_body.position
		_arm_left = _upper_body.get_node_or_null("ArmPivotLeft") as Node3D
		_arm_right = _upper_body.get_node_or_null("ArmPivotRight") as Node3D
	else:
		_arm_left = null
		_arm_right = null

	_active_meshes.clear()
	_collect_meshes(active_visual)


func _play_glb_anim(clip_name: StringName, force_restart: bool) -> bool:
	if _glb_anim_player == null or not _glb_anim_player.has_animation(clip_name):
		return false
	if not force_restart and _glb_anim_player.is_playing() and _glb_anim_player.current_animation == clip_name:
		return true
	_glb_anim_player.play(clip_name)
	return true


func _collect_meshes(node: Node) -> void:
	if node is MeshInstance3D:
		_active_meshes.append(node as MeshInstance3D)
	for child: Node in node.get_children():
		_collect_meshes(child)


func _create_overlay_materials() -> void:
	_hit_flash_overlay = StandardMaterial3D.new()
	_hit_flash_overlay.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_hit_flash_overlay.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_hit_flash_overlay.albedo_color = Color(1.0, 1.0, 1.0, 0.0)

	_windup_overlay = StandardMaterial3D.new()
	_windup_overlay.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_windup_overlay.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_windup_overlay.albedo_color = Color(1.0, 0.85, 0.25, 0.42)


func _apply_windup_highlight(active: bool) -> void:
	if _windup_overlay == null:
		return
	for mesh_node: MeshInstance3D in _active_meshes:
		if not is_instance_valid(mesh_node):
			continue
		if active:
			if mesh_node.material_overlay != _hit_flash_overlay:
				mesh_node.material_overlay = _windup_overlay
		elif mesh_node.material_overlay == _windup_overlay:
			mesh_node.material_overlay = null


func _play_hit_flash() -> void:
	if _hit_flash_overlay == null or _active_meshes.is_empty():
		return
	if _flash_tween != null and _flash_tween.is_valid():
		_flash_tween.kill()

	_hit_flash_overlay.albedo_color = Color(1.0, 1.0, 1.0, 0.85)
	for mesh_node: MeshInstance3D in _active_meshes:
		if is_instance_valid(mesh_node):
			mesh_node.material_overlay = _hit_flash_overlay

	_flash_tween = create_tween()
	_flash_tween.tween_property(_hit_flash_overlay, "albedo_color:a", 0.0, 0.1)
	_flash_tween.tween_callback(_clear_hit_flash_overlay)


func _clear_hit_flash_overlay() -> void:
	for mesh_node: MeshInstance3D in _active_meshes:
		if is_instance_valid(mesh_node) and mesh_node.material_overlay == _hit_flash_overlay:
			mesh_node.material_overlay = null
