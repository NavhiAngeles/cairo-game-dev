class_name Player
extends CharacterBody3D

signal health_changed(current_health: int, max_health: int)
signal damage_taken(amount: int)
signal healed(amount: int)
signal damaged_from(source_position: Vector3)
signal died

const MAX_PITCH_DEGREES: float = 89.0

@export_group("Movement")
@export var walk_speed: float = 5.0
@export var sprint_speed: float = 8.0
@export var ground_acceleration: float = 45.0
@export var ground_deceleration: float = 55.0
@export var air_acceleration: float = 16.0
@export var air_deceleration: float = 4.0
@export var jump_velocity: float = 4.5
@export var gravity: float = 9.8

@export_group("Crouch")
@export var crouch_speed: float = 2.6
@export var stand_height: float = 1.8
@export var crouch_height: float = 1.1
@export var crouch_head_height: float = 0.95
@export var crouch_transition_speed: float = 12.0
@export var crouch_step_interval: float = 0.62
@export var crouch_bob_scale: float = 0.5

@export_group("Jump Feel")
@export var coyote_time: float = 0.12
@export var jump_buffer_time: float = 0.12

@export_group("Camera")
@export var mouse_sensitivity: float = 0.002

@export_group("Camera Feel")
@export var head_bob_enabled: bool = true
@export var head_bob_frequency: float = 2.2
@export var head_bob_amplitude_y: float = 0.04
@export var head_bob_amplitude_x: float = 0.02
@export var head_bob_smooth_speed: float = 12.0
@export var landing_dip_amount: float = 0.12
@export var landing_dip_min_fall_speed: float = 2.0
@export var landing_dip_max_fall_speed: float = 8.0
@export var landing_dip_recovery_speed: float = 10.0
@export var base_fov: float = 75.0
@export var sprint_fov_increase: float = 6.0
@export var fov_lerp_speed: float = 10.0
@export var recoil_recovery_speed: float = 14.0

@export_group("Health")
@export var max_health: int = 100
@export var low_health_audio_threshold: int = 30

@export_group("Feedback")
@export var walk_step_interval: float = 0.46
@export var sprint_step_interval: float = 0.3
@export var screen_shake_enabled: bool = true
@export var shake_decay: float = 4.5
@export var max_shake_offset: float = 0.045
@export var max_shake_roll_deg: float = 0.8
@export var damage_shake_strength: float = 0.65

var health: int = 100
var controls_enabled: bool = true

var _pitch: float = 0.0
var _is_dead: bool = false
var _is_sprinting: bool = false
var _is_crouching: bool = false
var _coyote_timer: float = 0.0
var _jump_buffer_timer: float = 0.0
var _was_on_floor: bool = true
var _last_air_vy: float = 0.0
var _head_base_pos: Vector3 = Vector3(0.0, 1.6, 0.0)
var _stand_head_height: float = 1.6
var _current_head_y: float = 1.6
var _capsule_shape: CapsuleShape3D = null
var _bob_phase: float = 0.0
var _bob_offset: Vector2 = Vector2.ZERO
var _landing_dip_offset: float = 0.0
var _recoil_offset: Vector2 = Vector2.ZERO
var _footstep_timer: float = 0.0
var _shake_strength: float = 0.0

@onready var collision_shape: CollisionShape3D = $CollisionShape3D
@onready var stand_check: ShapeCast3D = get_node_or_null("StandCheck") as ShapeCast3D
@onready var head: Node3D = $Head
@onready var camera: Camera3D = $Head/Camera3D
@onready var audio_listener: AudioListener3D = get_node_or_null("Head/Camera3D/AudioListener3D") as AudioListener3D


func _ready() -> void:
	health = max_health
	_is_dead = false
	_head_base_pos = head.position
	_stand_head_height = head.position.y
	_current_head_y = _stand_head_height

	if collision_shape != null and collision_shape.shape is CapsuleShape3D:
		_capsule_shape = (collision_shape.shape as CapsuleShape3D).duplicate() as CapsuleShape3D
		collision_shape.shape = _capsule_shape
		_capsule_shape.height = stand_height
		collision_shape.position.y = stand_height * 0.5

	camera.fov = base_fov
	if audio_listener != null:
		audio_listener.make_current()
	_sync_low_health_audio()
	if GameManager.game_state == GameManager.GameState.PLAYING:
		Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED)


func _unhandled_input(event: InputEvent) -> void:
	if _is_dead or not controls_enabled:
		return

	if event is InputEventMouseButton and (event as InputEventMouseButton).pressed:
		if Input.get_mouse_mode() != Input.MOUSE_MODE_CAPTURED and GameManager.game_state == GameManager.GameState.PLAYING:
			Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED)
			return

	if event is InputEventMouseMotion and Input.get_mouse_mode() == Input.MOUSE_MODE_CAPTURED:
		var mouse_motion: InputEventMouseMotion = event
		rotate_y(-mouse_motion.relative.x * mouse_sensitivity)
		var max_pitch_rad: float = deg_to_rad(MAX_PITCH_DEGREES)
		_pitch = clampf(_pitch - mouse_motion.relative.y * mouse_sensitivity, -max_pitch_rad, max_pitch_rad)
		head.rotation.x = _pitch


func _process(delta: float) -> void:
	_update_head_motion(delta)
	_update_sprint_fov(delta)
	_update_camera_recoil(delta)
	_update_screen_shake(delta)


func _physics_process(delta: float) -> void:
	if _is_dead or not controls_enabled:
		_is_sprinting = false
		return

	_update_crouch_state(delta)

	var on_floor_before: bool = is_on_floor()
	if on_floor_before:
		_coyote_timer = coyote_time
	else:
		_coyote_timer = maxf(_coyote_timer - delta, 0.0)
		velocity.y -= gravity * delta
		_last_air_vy = velocity.y

	if Input.is_action_just_pressed("jump"):
		_jump_buffer_timer = jump_buffer_time
	else:
		_jump_buffer_timer = maxf(_jump_buffer_timer - delta, 0.0)

	if _jump_buffer_timer > 0.0 and _coyote_timer > 0.0:
		velocity.y = jump_velocity
		_jump_buffer_timer = 0.0
		_coyote_timer = 0.0
		AudioManager.play_sfx("jump", 0.93, 1.07, 0.0, 0.5)

	var input_dir: Vector2 = Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	var move_dir: Vector3 = (transform.basis * Vector3(input_dir.x, 0.0, input_dir.y)).normalized()
	_is_sprinting = Input.is_action_pressed("sprint") and not _is_crouching and move_dir != Vector3.ZERO
	var current_speed: float = crouch_speed if _is_crouching else (sprint_speed if _is_sprinting else walk_speed)

	var rate: float
	if on_floor_before:
		rate = ground_acceleration if move_dir != Vector3.ZERO else ground_deceleration
	else:
		rate = air_acceleration if move_dir != Vector3.ZERO else air_deceleration

	var horiz: Vector2 = Vector2(velocity.x, velocity.z)
	var target_horiz: Vector2 = Vector2(move_dir.x * current_speed, move_dir.z * current_speed)
	horiz = horiz.move_toward(target_horiz, rate * delta)
	velocity.x = horiz.x
	velocity.z = horiz.y

	move_and_slide()

	var on_floor_after: bool = is_on_floor()
	if on_floor_after and not _was_on_floor:
		_handle_landing()
	_was_on_floor = on_floor_after

	_update_footsteps(delta, _is_sprinting)


func add_screen_shake(strength: float) -> void:
	if not screen_shake_enabled or strength <= 0.0:
		return
	_shake_strength = clampf(maxf(_shake_strength, strength), 0.0, 1.0)


func set_base_fov(new_fov: float) -> void:
	base_fov = clampf(new_fov, 65.0, 100.0)
	if camera != null and not _is_sprinting:
		camera.fov = base_fov


func apply_recoil_kick(pitch_deg: float, yaw_deg: float = 0.0) -> void:
	_recoil_offset.x = clampf(_recoil_offset.x + deg_to_rad(pitch_deg), -deg_to_rad(6.0), deg_to_rad(6.0))
	_recoil_offset.y = clampf(_recoil_offset.y + deg_to_rad(yaw_deg), -deg_to_rad(3.0), deg_to_rad(3.0))


func take_damage(amount: int, source_position: Vector3 = Vector3.INF) -> void:
	if amount <= 0 or _is_dead:
		return

	health = maxi(health - amount, 0)
	add_screen_shake(damage_shake_strength)
	AudioManager.play_sfx("player_hurt", 0.91, 1.09, 0.0, 0.6)
	damage_taken.emit(amount)
	if source_position.is_finite():
		damaged_from.emit(source_position)
	health_changed.emit(health, max_health)
	_sync_low_health_audio()

	if health == 0:
		_is_dead = true
		_is_sprinting = false
		_is_crouching = false
		velocity = Vector3.ZERO
		Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
		died.emit()


func heal(amount: int) -> void:
	if amount <= 0 or _is_dead:
		return

	var new_health: int = mini(health + amount, max_health)
	if new_health == health:
		return

	var gained: int = new_health - health
	health = new_health
	healed.emit(gained)
	health_changed.emit(health, max_health)
	_sync_low_health_audio()


func reset_player(spawn_position: Vector3, spawn_yaw: float = 0.0, capture_mouse: bool = true) -> void:
	_is_dead = false
	controls_enabled = true
	_is_sprinting = false
	_is_crouching = false
	health = max_health
	velocity = Vector3.ZERO
	_coyote_timer = 0.0
	_jump_buffer_timer = 0.0
	_was_on_floor = true
	_last_air_vy = 0.0
	_current_head_y = _stand_head_height
	if _capsule_shape != null:
		_capsule_shape.height = stand_height
		collision_shape.position.y = stand_height * 0.5
	_bob_phase = 0.0
	_bob_offset = Vector2.ZERO
	_landing_dip_offset = 0.0
	_recoil_offset = Vector2.ZERO
	_footstep_timer = 0.0
	_shake_strength = 0.0
	head.position = _head_base_pos
	head.rotation = Vector3.ZERO
	camera.fov = base_fov
	camera.h_offset = 0.0
	camera.v_offset = 0.0
	camera.rotation = Vector3.ZERO
	global_position = spawn_position
	rotation = Vector3(0.0, spawn_yaw, 0.0)
	_pitch = 0.0
	if capture_mouse:
		Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED)
	_sync_low_health_audio()
	health_changed.emit(health, max_health)


func is_dead() -> bool:
	return _is_dead


func is_crouching() -> bool:
	return _is_crouching


func _update_crouch_state(delta: float) -> void:
	var wants_crouch: bool = Input.is_action_pressed("crouch")
	if wants_crouch:
		_is_crouching = true
	elif _is_crouching and _can_stand_up():
		_is_crouching = false

	var target_height: float = crouch_height if _is_crouching else stand_height
	var smooth_t: float = minf(crouch_transition_speed * delta, 1.0)
	if _capsule_shape != null:
		_capsule_shape.height = lerpf(_capsule_shape.height, target_height, smooth_t)
		collision_shape.position.y = _capsule_shape.height * 0.5


func _can_stand_up() -> bool:
	if stand_check == null:
		return true
	stand_check.force_shapecast_update()
	return not stand_check.is_colliding()


func _handle_landing() -> void:
	var impact_speed: float = absf(minf(_last_air_vy, 0.0))
	if impact_speed >= landing_dip_min_fall_speed:
		var denom: float = maxf(landing_dip_max_fall_speed - landing_dip_min_fall_speed, 0.01)
		var ratio: float = clampf((impact_speed - landing_dip_min_fall_speed) / denom, 0.0, 1.0)
		var dip: float = landing_dip_amount * lerpf(0.35, 1.0, ratio)
		_landing_dip_offset = maxf(_landing_dip_offset, dip)
		AudioManager.play_sfx("land", 0.86, 1.04, lerpf(-4.0, 1.5, ratio), 0.5)
	_last_air_vy = 0.0


func _update_head_motion(delta: float) -> void:
	var smooth_t: float = minf(head_bob_smooth_speed * delta, 1.0)
	var crouch_t: float = minf(crouch_transition_speed * delta, 1.0)
	var target_head_y: float = crouch_head_height if _is_crouching else _stand_head_height
	_current_head_y = lerpf(_current_head_y, target_head_y, crouch_t)

	var horiz_speed: float = Vector2(velocity.x, velocity.z).length()
	if head_bob_enabled and not _is_dead and controls_enabled and is_on_floor() and horiz_speed > 0.5:
		_bob_phase += delta * horiz_speed * head_bob_frequency
		var speed_scale: float = clampf(horiz_speed / maxf(walk_speed, 0.01), 0.5, 1.35)
		if _is_crouching:
			speed_scale *= crouch_bob_scale
		var target_bob: Vector2 = Vector2(
			cos(_bob_phase) * head_bob_amplitude_x * speed_scale,
			sin(_bob_phase * 2.0) * head_bob_amplitude_y * speed_scale
		)
		_bob_offset = _bob_offset.lerp(target_bob, smooth_t)
	else:
		_bob_offset = _bob_offset.lerp(Vector2.ZERO, smooth_t)

	_landing_dip_offset = lerpf(_landing_dip_offset, 0.0, minf(landing_dip_recovery_speed * delta, 1.0))
	if _landing_dip_offset < 0.0005:
		_landing_dip_offset = 0.0

	head.position = Vector3(
		_head_base_pos.x + _bob_offset.x,
		_current_head_y + _bob_offset.y - _landing_dip_offset,
		_head_base_pos.z
	)


func _update_sprint_fov(delta: float) -> void:
	var horiz_speed: float = Vector2(velocity.x, velocity.z).length()
	var sprinting_actively: bool = _is_sprinting and not _is_dead and controls_enabled and horiz_speed > walk_speed + 0.5
	var target_fov: float = base_fov + (sprint_fov_increase if sprinting_actively else 0.0)
	camera.fov = lerpf(camera.fov, target_fov, minf(fov_lerp_speed * delta, 1.0))


func _update_camera_recoil(delta: float) -> void:
	_recoil_offset = _recoil_offset.lerp(Vector2.ZERO, minf(recoil_recovery_speed * delta, 1.0))
	if _recoil_offset.length_squared() < 0.000001:
		_recoil_offset = Vector2.ZERO
	camera.rotation.x = _recoil_offset.x
	camera.rotation.y = _recoil_offset.y


func _update_footsteps(delta: float, is_sprinting: bool) -> void:
	var horiz_speed_sq: float = velocity.x * velocity.x + velocity.z * velocity.z
	if not is_on_floor() or horiz_speed_sq < 0.25:
		_footstep_timer = minf(_footstep_timer, 0.08)
		return

	_footstep_timer -= delta
	if _footstep_timer <= 0.0:
		var volume_db: float = -4.5 if _is_crouching else (1.5 if is_sprinting else 0.0)
		var pitch_min: float = 0.85 if _is_crouching else (0.94 if is_sprinting else 0.88)
		var pitch_max: float = 0.98 if _is_crouching else (1.14 if is_sprinting else 1.1)
		AudioManager.play_sfx("footstep", pitch_min, pitch_max, volume_db, 0.8)
		if _is_crouching:
			_footstep_timer = crouch_step_interval
		else:
			_footstep_timer = sprint_step_interval if is_sprinting else walk_step_interval


func _sync_low_health_audio() -> void:
	var is_low: bool = (not _is_dead) and health > 0 and health <= low_health_audio_threshold
	var ratio: float = float(health) / float(maxi(max_health, 1))
	AudioManager.set_low_health_state(is_low, ratio)


func _update_screen_shake(delta: float) -> void:
	if not screen_shake_enabled:
		_shake_strength = 0.0
	if _shake_strength <= 0.0:
		if camera.h_offset != 0.0 or camera.v_offset != 0.0 or camera.rotation.z != 0.0:
			camera.h_offset = 0.0
			camera.v_offset = 0.0
			camera.rotation.z = 0.0
		return

	var amount: float = _shake_strength * _shake_strength
	camera.h_offset = randf_range(-1.0, 1.0) * max_shake_offset * amount
	camera.v_offset = randf_range(-1.0, 1.0) * max_shake_offset * amount
	camera.rotation.z = deg_to_rad(randf_range(-1.0, 1.0) * max_shake_roll_deg * amount)
	_shake_strength = maxf(_shake_strength - shake_decay * delta, 0.0)
