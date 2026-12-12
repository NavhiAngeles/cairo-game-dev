class_name Pistol
extends Node3D

signal fired
signal hit_marker
signal kill_marker
signal empty_fired
signal ammo_changed(current_ammo: int, reserve_ammo: int)
signal reload_started(duration: float)
signal reload_finished

@export_group("Combat")
@export var damage: int = 25
@export var fire_cooldown: float = 0.3
@export var max_range: float = 100.0

@export_group("Ammo")
@export var magazine_size: int = 12
@export var starting_reserve: int = 60
@export var reload_time: float = 1.2

@export_group("Recoil & Sway")
@export var recoil_kick_back: float = 0.065
@export var recoil_kick_up: float = 0.018
@export var recoil_kick_pitch_deg: float = 11.0
@export var recoil_kick_roll_deg: float = 2.5
@export var sway_mouse_amount: float = 0.00045
@export var sway_max_offset: float = 0.032
@export var sway_move_tilt_deg: float = 2.5
@export var sway_smooth_speed: float = 10.0

@export_group("Effects")
@export var muzzle_flash_duration: float = 0.055
@export var muzzle_light_peak_energy: float = 3.2
@export var hit_particles_scene: PackedScene
@export var bullet_tracer_scene: PackedScene
@export var bullet_mark_scene: PackedScene
@export var tracer_pool_size: int = 8
@export var hit_particles_pool_size: int = 8
@export var max_bullet_marks: int = 24
@export var enemy_hit_spark_color: Color = Color(1.0, 0.35, 0.18, 1.0)
@export var world_hit_spark_color: Color = Color(0.95, 0.85, 0.58, 1.0)

@export_group("Custom GLB Model")
@export var custom_model_scene: PackedScene
@export var custom_model_scale: float = 1.0
@export var custom_model_yaw_deg: float = 0.0
@export var custom_fire_anim: StringName = &"Fire"
@export var custom_reload_anim: StringName = &"Reload"

@export_group("Debug")
@export var debug_print_events: bool = false

var current_ammo: int = 12
var reserve_ammo: int = 60
var enabled: bool = true

var _is_reloading: bool = false
var _fire_cooldown_left: float = 0.0
var _empty_click_cooldown_left: float = 0.0
var _reload_time_left: float = 0.0
var _flash_time_left: float = 0.0

var _gun_rest_pos: Vector3 = Vector3.ZERO
var _gun_rest_rot: Vector3 = Vector3.ZERO
var _slide_rest_pos: Vector3 = Vector3.ZERO
var _mag_rest_pos: Vector3 = Vector3.ZERO
var _left_hand_rest_pos: Vector3 = Vector3.ZERO

var _sway_mouse_target: Vector2 = Vector2.ZERO
var _gun_tween: Tween = null
var _slide_tween: Tween = null
var _vfx_pool_root: Node3D = null
var _tracer_pool: Array[BulletTracer] = []
var _particle_pool: Array[HitParticles] = []
var _mark_pool: Array[BulletMark] = []
var _tracer_cursor: int = 0
var _particle_cursor: int = 0
var _mark_cursor: int = 0

@onready var hit_ray: RayCast3D = $HitRay
@onready var sway_pivot: Node3D = $SwayPivot
@onready var gun_model: Node3D = $SwayPivot/GunModel
@onready var model_slot: Node3D = $SwayPivot/GunModel/ModelSlot
@onready var muzzle_flash: Node3D = $SwayPivot/GunModel/MuzzleFlash
@onready var flash_light: OmniLight3D = $SwayPivot/GunModel/MuzzleFlash/FlashLight

var _slide_group: Node3D = null
var _magazine_mesh: Node3D = null
var _left_hand: Node3D = null
var _custom_anim_player: AnimationPlayer = null


func _ready() -> void:
	current_ammo = magazine_size
	reserve_ammo = starting_reserve
	hit_ray.enabled = false
	hit_ray.target_position = Vector3(0.0, 0.0, -max_range)

	_gun_rest_pos = gun_model.position
	_gun_rest_rot = gun_model.rotation
	_apply_custom_model_if_set()
	if _custom_anim_player == null and custom_model_scene == null:
		_slide_group = gun_model.get_node_or_null("ModelSlot/SlideGroup") as Node3D
		_magazine_mesh = gun_model.get_node_or_null("ModelSlot/MagazineMesh") as Node3D
		_left_hand = gun_model.get_node_or_null("ModelSlot/HandsGroup/LeftHand") as Node3D
		if _slide_group != null:
			_slide_rest_pos = _slide_group.position
		if _magazine_mesh != null:
			_mag_rest_pos = _magazine_mesh.position
		if _left_hand != null:
			_left_hand_rest_pos = _left_hand.position

	muzzle_flash.visible = false
	flash_light.light_energy = 0.0
	call_deferred("_warm_vfx_pools")
	_emit_ammo_changed()


func _apply_custom_model_if_set() -> void:
	if custom_model_scene == null or model_slot == null:
		return
	for child: Node in model_slot.get_children():
		if child is Node3D:
			(child as Node3D).visible = false
	var inst: Node = custom_model_scene.instantiate()
	if inst is Node3D:
		var model_3d: Node3D = inst as Node3D
		model_3d.scale = Vector3.ONE * custom_model_scale
		model_3d.rotation_degrees = Vector3(0.0, custom_model_yaw_deg, 0.0)
		model_slot.add_child(model_3d)
		_custom_anim_player = model_3d.find_child("AnimationPlayer", true, false) as AnimationPlayer
	else:
		inst.queue_free()


func _unhandled_input(event: InputEvent) -> void:
	if not enabled or Input.get_mouse_mode() != Input.MOUSE_MODE_CAPTURED:
		return

	if event is InputEventMouseMotion:
		var motion: InputEventMouseMotion = event as InputEventMouseMotion
		_sway_mouse_target.x = clampf(
			_sway_mouse_target.x - motion.relative.x * sway_mouse_amount,
			-sway_max_offset,
			sway_max_offset
		)
		_sway_mouse_target.y = clampf(
			_sway_mouse_target.y + motion.relative.y * sway_mouse_amount,
			-sway_max_offset,
			sway_max_offset
		)


func _process(delta: float) -> void:
	_update_weapon_sway(delta)

	if _fire_cooldown_left > 0.0:
		_fire_cooldown_left = maxf(_fire_cooldown_left - delta, 0.0)

	if _empty_click_cooldown_left > 0.0:
		_empty_click_cooldown_left = maxf(_empty_click_cooldown_left - delta, 0.0)

	if _flash_time_left > 0.0:
		_flash_time_left = maxf(_flash_time_left - delta, 0.0)
		var flash_ratio: float = _flash_time_left / maxf(muzzle_flash_duration, 0.001)
		flash_light.light_energy = muzzle_light_peak_energy * flash_ratio
		if _flash_time_left == 0.0:
			muzzle_flash.visible = false

	if not enabled:
		return

	if _is_reloading:
		_reload_time_left = maxf(_reload_time_left - delta, 0.0)
		if _reload_time_left == 0.0:
			_finish_reload()
		return

	if Input.get_mouse_mode() != Input.MOUSE_MODE_CAPTURED:
		return

	if Input.is_action_just_pressed("reload"):
		start_reload()
		return

	if Input.is_action_just_pressed("fire") and current_ammo == 0 and reserve_ammo == 0:
		if _empty_click_cooldown_left == 0.0:
			_empty_click_cooldown_left = 0.25
			AudioManager.play_sfx("empty_click", 0.93, 1.07, 0.0, 0.5)
			_play_dry_fire_twitch()
			empty_fired.emit()
		return

	if Input.is_action_pressed("fire") and _fire_cooldown_left == 0.0:
		if current_ammo > 0:
			_fire()
		elif reserve_ammo > 0:
			start_reload()


func start_reload() -> void:
	if _is_reloading:
		return
	if current_ammo >= magazine_size or reserve_ammo <= 0:
		return

	_is_reloading = true
	_reload_time_left = reload_time
	if _use_single_custom_reload_sfx():
		AudioManager.play_sfx("reload", 0.97, 1.03)
	_play_cs_reload_animation()
	reload_started.emit(reload_time)

	if debug_print_events:
		print("[Pistol] Reloading (%.1fs)..." % reload_time)


func cancel_reload() -> void:
	if not _is_reloading:
		return
	_kill_animations()
	_is_reloading = false
	_reload_time_left = 0.0
	_restore_viewmodel_parts(current_ammo == 0)
	reload_finished.emit()


func add_ammo(amount: int) -> void:
	if amount <= 0:
		return
	reserve_ammo += amount
	_emit_ammo_changed()


func refill_reserve(target_reserve: int) -> void:
	var clamped: int = maxi(target_reserve, 0)
	if reserve_ammo == clamped:
		return
	reserve_ammo = clamped
	_emit_ammo_changed()


func reset_ammo() -> void:
	_kill_animations()
	var was_reloading: bool = _is_reloading
	_is_reloading = false
	_reload_time_left = 0.0
	_fire_cooldown_left = 0.0
	_empty_click_cooldown_left = 0.0
	_flash_time_left = 0.0
	_sway_mouse_target = Vector2.ZERO
	sway_pivot.position = Vector3.ZERO
	sway_pivot.rotation = Vector3.ZERO
	muzzle_flash.visible = false
	flash_light.light_energy = 0.0
	_restore_viewmodel_parts(false)
	clear_pooled_vfx()
	current_ammo = magazine_size
	reserve_ammo = starting_reserve
	if was_reloading:
		reload_finished.emit()
	_emit_ammo_changed()


func is_reloading() -> bool:
	return _is_reloading


func _fire() -> void:
	current_ammo -= 1
	_fire_cooldown_left = fire_cooldown
	_emit_ammo_changed()
	fired.emit()

	AudioManager.play_sfx("shoot", 0.93, 1.07, 0.0, 0.6)
	if current_ammo <= 3:
		var low_pitch: float = 1.0 + float(3 - current_ammo) * 0.05
		AudioManager.play_sfx("shoot_low_ping", low_pitch - 0.02, low_pitch + 0.02)
	_trigger_muzzle_flash()
	_play_recoil()
	_play_slide_blowback(current_ammo == 0)
	if _custom_anim_player != null and _custom_anim_player.has_animation(custom_fire_anim):
		_custom_anim_player.stop()
		_custom_anim_player.play(custom_fire_anim)

	hit_ray.force_raycast_update()
	var tracer_start: Vector3 = muzzle_flash.global_position
	var tracer_end: Vector3 = hit_ray.to_global(hit_ray.target_position)

	if hit_ray.is_colliding():
		var collider: Object = hit_ray.get_collider()
		var hit_point: Vector3 = hit_ray.get_collision_point()
		var hit_normal: Vector3 = hit_ray.get_collision_normal()
		var hit_damageable: bool = collider != null and collider.has_method("take_damage")
		tracer_end = hit_point

		_spawn_hit_particles(hit_point, hit_normal, hit_damageable)

		if hit_damageable:
			collider.call("take_damage", damage)
			if _is_target_killed(collider):
				AudioManager.play_sfx("kill_confirm", 0.97, 1.05, 0.0, 0.4)
				kill_marker.emit()
			else:
				AudioManager.play_sfx("hit_confirm", 0.95, 1.07, 0.0, 0.5)
				hit_marker.emit()
			if debug_print_events:
				var target_name: String = (collider as Node).name if collider is Node else str(collider)
				print("[Pistol] Hit %s for %d damage" % [target_name, damage])
		else:
			AudioManager.play_sfx_3d("bullet_impact_world", hit_point, null, 0.88, 1.14, 0.0, 6.0, 32.0, 1.4)
			_spawn_bullet_mark(hit_point, hit_normal)

	_spawn_tracer(tracer_start, tracer_end)


func _is_target_killed(collider: Object) -> bool:
	if collider == null:
		return false
	if collider.has_method("is_dead") and bool(collider.call("is_dead")):
		return true
	if "health" in collider and int(collider.get("health")) <= 0:
		return true
	return false


func _get_vfx_pool_parent() -> Node3D:
	if _vfx_pool_root != null and is_instance_valid(_vfx_pool_root):
		return _vfx_pool_root
	var current_scene: Node = get_tree().current_scene
	if current_scene == null:
		return null
	var existing: Node3D = current_scene.get_node_or_null("VfxPool") as Node3D
	if existing != null:
		_vfx_pool_root = existing
		return _vfx_pool_root
	_vfx_pool_root = Node3D.new()
	_vfx_pool_root.name = "VfxPool"
	current_scene.add_child(_vfx_pool_root)
	return _vfx_pool_root


func _warm_vfx_pools() -> void:
	var parent_node: Node3D = _get_vfx_pool_parent()
	if parent_node == null:
		return

	if _tracer_pool.is_empty() and bullet_tracer_scene != null:
		for _i: int in range(maxi(tracer_pool_size, 1)):
			var inst: Node = bullet_tracer_scene.instantiate()
			if inst is BulletTracer:
				var tracer: BulletTracer = inst as BulletTracer
				tracer.is_pooled = true
				parent_node.add_child(tracer)
				_tracer_pool.append(tracer)
			else:
				inst.queue_free()

	if _particle_pool.is_empty() and hit_particles_scene != null:
		for _i: int in range(maxi(hit_particles_pool_size, 1)):
			var inst: Node = hit_particles_scene.instantiate()
			if inst is HitParticles:
				var hp: HitParticles = inst as HitParticles
				hp.is_pooled = true
				parent_node.add_child(hp)
				_particle_pool.append(hp)
			else:
				inst.queue_free()

	if _mark_pool.is_empty() and bullet_mark_scene != null:
		for _i: int in range(maxi(max_bullet_marks, 1)):
			var inst: Node = bullet_mark_scene.instantiate()
			if inst is BulletMark:
				var mark: BulletMark = inst as BulletMark
				mark.is_pooled = true
				parent_node.add_child(mark)
				_mark_pool.append(mark)
			else:
				inst.queue_free()


func clear_pooled_vfx() -> void:
	for tracer: BulletTracer in _tracer_pool:
		if is_instance_valid(tracer):
			tracer.deactivate_pooled()
	for hp: HitParticles in _particle_pool:
		if is_instance_valid(hp):
			hp.deactivate_pooled()
	for mark: BulletMark in _mark_pool:
		if is_instance_valid(mark):
			mark.deactivate_pooled()


func _spawn_tracer(start_pos: Vector3, end_pos: Vector3) -> void:
	if _tracer_pool.is_empty():
		_warm_vfx_pools()
	if _tracer_pool.is_empty():
		return

	var tracer: BulletTracer = _tracer_pool[_tracer_cursor]
	_tracer_cursor = (_tracer_cursor + 1) % _tracer_pool.size()
	if is_instance_valid(tracer):
		tracer.setup(start_pos, end_pos)


func _spawn_hit_particles(hit_point: Vector3, hit_normal: Vector3, hit_damageable: bool) -> void:
	if _particle_pool.is_empty():
		_warm_vfx_pools()
	if _particle_pool.is_empty():
		return

	var hp: HitParticles = _particle_pool[_particle_cursor]
	_particle_cursor = (_particle_cursor + 1) % _particle_pool.size()
	if is_instance_valid(hp):
		var spark_color: Color = enemy_hit_spark_color if hit_damageable else world_hit_spark_color
		hp.play_pooled(hit_point, hit_normal, spark_color)


func _spawn_bullet_mark(hit_point: Vector3, hit_normal: Vector3) -> void:
	if _mark_pool.is_empty():
		_warm_vfx_pools()
	if _mark_pool.is_empty():
		return

	var mark: BulletMark = _mark_pool[_mark_cursor]
	_mark_cursor = (_mark_cursor + 1) % _mark_pool.size()
	if is_instance_valid(mark):
		mark.align_to_surface(hit_point, hit_normal)


func _finish_reload() -> void:
	var needed: int = magazine_size - current_ammo
	var loaded: int = mini(needed, reserve_ammo)
	current_ammo += loaded
	reserve_ammo -= loaded
	_is_reloading = false
	_restore_viewmodel_parts(false)
	reload_finished.emit()
	_emit_ammo_changed()

	if debug_print_events:
		print("[Pistol] Reload complete: %d / %d" % [current_ammo, reserve_ammo])


func _trigger_muzzle_flash() -> void:
	muzzle_flash.rotation.z = randf() * TAU
	var flash_scale: float = randf_range(0.85, 1.15)
	muzzle_flash.scale = Vector3.ONE * flash_scale
	muzzle_flash.visible = true
	flash_light.light_energy = muzzle_light_peak_energy
	_flash_time_left = muzzle_flash_duration


func _update_weapon_sway(delta: float) -> void:
	var smooth_t: float = minf(sway_smooth_speed * delta, 1.0)
	_sway_mouse_target = _sway_mouse_target.lerp(Vector2.ZERO, smooth_t)

	var move_input: Vector2 = Vector2.ZERO
	if enabled and Input.get_mouse_mode() == Input.MOUSE_MODE_CAPTURED:
		move_input = Input.get_vector("move_left", "move_right", "move_forward", "move_back")

	var target_pos: Vector3 = Vector3(
		_sway_mouse_target.x - move_input.x * 0.014,
		_sway_mouse_target.y - absf(move_input.x) * 0.005,
		move_input.y * 0.01
	)
	var target_rot: Vector3 = Vector3(
		_sway_mouse_target.y * 1.4,
		_sway_mouse_target.x * 1.8,
		deg_to_rad(-move_input.x * sway_move_tilt_deg) + _sway_mouse_target.x * 2.2
	)

	sway_pivot.position = sway_pivot.position.lerp(target_pos, smooth_t)
	sway_pivot.rotation = sway_pivot.rotation.lerp(target_rot, smooth_t)


func _play_recoil() -> void:
	if _gun_tween != null and _gun_tween.is_valid():
		_gun_tween.kill()

	var random_roll: float = deg_to_rad(randf_range(-recoil_kick_roll_deg, recoil_kick_roll_deg))
	_gun_tween = create_tween()
	_gun_tween.tween_property(
		gun_model,
		"position",
		_gun_rest_pos + Vector3(0.0, recoil_kick_up, recoil_kick_back),
		0.04
	).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_gun_tween.parallel().tween_property(
		gun_model,
		"rotation",
		_gun_rest_rot + Vector3(deg_to_rad(recoil_kick_pitch_deg), 0.0, random_roll),
		0.04
	).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)

	_gun_tween.tween_property(
		gun_model,
		"position",
		_gun_rest_pos,
		0.15
	).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	_gun_tween.parallel().tween_property(
		gun_model,
		"rotation",
		_gun_rest_rot,
		0.15
	).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)


func _play_slide_blowback(lock_open: bool) -> void:
	if _slide_group == null:
		return
	if _slide_tween != null and _slide_tween.is_valid():
		_slide_tween.kill()

	var slide_back_pos: Vector3 = _slide_rest_pos + Vector3(0.0, 0.0, 0.048)
	_slide_tween = create_tween()
	_slide_tween.tween_property(_slide_group, "position", slide_back_pos, 0.03).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	if not lock_open:
		_slide_tween.tween_property(_slide_group, "position", _slide_rest_pos, 0.07).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)


func _play_dry_fire_twitch() -> void:
	if _gun_tween != null and _gun_tween.is_valid():
		_gun_tween.kill()
	_gun_tween = create_tween()
	_gun_tween.tween_property(gun_model, "rotation:x", _gun_rest_rot.x - deg_to_rad(2.5), 0.035)
	_gun_tween.tween_property(gun_model, "rotation:x", _gun_rest_rot.x, 0.06)


func _use_single_custom_reload_sfx() -> bool:
	return (
		AudioManager.has_custom_sfx("reload")
		and not AudioManager.has_custom_sfx("reload_mag_out")
		and not AudioManager.has_custom_sfx("reload_mag_in")
		and not AudioManager.has_custom_sfx("reload_slide_rack")
	)


func _play_reload_step_sfx(sfx_name: String) -> void:
	if _use_single_custom_reload_sfx():
		return
	AudioManager.play_sfx(sfx_name, 0.95, 1.05, 0.0, 0.4)


func _play_cs_reload_animation() -> void:
	_kill_animations()

	if _custom_anim_player != null and _custom_anim_player.has_animation(custom_reload_anim):
		_custom_anim_player.play(custom_reload_anim)
		if not _use_single_custom_reload_sfx():
			var s_custom: float = reload_time / 1.2
			_gun_tween = create_tween()
			_gun_tween.tween_interval(0.18 * s_custom)
			_gun_tween.tween_callback(_play_reload_step_sfx.bind("reload_mag_out"))
			_gun_tween.tween_interval(0.36 * s_custom)
			_gun_tween.tween_callback(_play_reload_step_sfx.bind("reload_mag_in"))
			_gun_tween.tween_interval(0.26 * s_custom)
			_gun_tween.tween_callback(_play_reload_step_sfx.bind("reload_slide_rack"))
		return

	var s: float = reload_time / 1.2
	var tilt_pos: Vector3 = _gun_rest_pos + Vector3(-0.045, 0.025, 0.035)
	var tilt_rot: Vector3 = _gun_rest_rot + Vector3(deg_to_rad(14.0), deg_to_rad(22.0), deg_to_rad(32.0))
	var seat_bump_pos: Vector3 = tilt_pos + Vector3(0.0, 0.024, 0.0)
	var seat_bump_rot: Vector3 = tilt_rot + Vector3(deg_to_rad(5.0), 0.0, deg_to_rad(-3.0))
	var rack_pos: Vector3 = _gun_rest_pos + Vector3(-0.025, 0.01, 0.02)
	var rack_rot: Vector3 = _gun_rest_rot + Vector3(deg_to_rad(6.0), deg_to_rad(12.0), deg_to_rad(16.0))
	var mag_out_pos: Vector3 = _mag_rest_pos + Vector3(0.0, -0.24, 0.064)
	var slide_rack_pos: Vector3 = _slide_rest_pos + Vector3(0.0, 0.0, 0.055)
	var lh_drop_pos: Vector3 = _left_hand_rest_pos + Vector3(-0.02, -0.22, 0.05)
	var lh_reach_pos: Vector3 = _left_hand_rest_pos + Vector3(-0.06, -0.28, 0.04)
	var lh_slap_pos: Vector3 = _left_hand_rest_pos + Vector3(0.01, -0.04, 0.03)
	var lh_slide_front: Vector3 = _left_hand_rest_pos + Vector3(0.015, 0.125, -0.03)
	var lh_slide_back: Vector3 = lh_slide_front + Vector3(0.0, 0.0, 0.055)

	_gun_tween = create_tween()

	# Phase 1: Cant pistol sideways into CS reload angle (0.18s)
	_gun_tween.tween_property(gun_model, "position", tilt_pos, 0.18 * s).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	_gun_tween.parallel().tween_property(gun_model, "rotation", tilt_rot, 0.18 * s).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)

	# Phase 2: Left hand pulls & ejects old magazine downward out of grip (0.22s)
	_gun_tween.tween_callback(_play_reload_step_sfx.bind("reload_mag_out"))
	if _magazine_mesh != null:
		_gun_tween.tween_property(_magazine_mesh, "position", mag_out_pos, 0.22 * s).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		_gun_tween.parallel().tween_property(gun_model, "position", tilt_pos + Vector3(0.0, -0.012, 0.0), 0.12 * s)
		if _left_hand != null:
			_gun_tween.parallel().tween_property(_left_hand, "position", lh_drop_pos, 0.22 * s).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		_gun_tween.tween_callback(func() -> void: _magazine_mesh.visible = false)
	else:
		_gun_tween.tween_interval(0.22 * s)

	# Phase 3: Left hand reaches down for fresh magazine (0.14s)
	if _left_hand != null:
		_gun_tween.tween_property(_left_hand, "position", lh_reach_pos, 0.14 * s)
	else:
		_gun_tween.tween_interval(0.14 * s)

	# Phase 4: Left hand slaps fresh magazine into grip with CS upward seat punch (0.26s)
	_gun_tween.tween_callback(_play_reload_step_sfx.bind("reload_mag_in"))
	if _magazine_mesh != null:
		_gun_tween.tween_callback(func() -> void:
			_magazine_mesh.position = mag_out_pos
			_magazine_mesh.visible = true
		)
		_gun_tween.tween_property(_magazine_mesh, "position", _mag_rest_pos, 0.19 * s).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		if _left_hand != null:
			_gun_tween.parallel().tween_property(_left_hand, "position", lh_slap_pos, 0.19 * s).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		_gun_tween.parallel().tween_property(gun_model, "position", seat_bump_pos, 0.14 * s).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		_gun_tween.parallel().tween_property(gun_model, "rotation", seat_bump_rot, 0.14 * s).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		_gun_tween.tween_property(gun_model, "position", rack_pos, 0.07 * s).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
		_gun_tween.parallel().tween_property(gun_model, "rotation", rack_rot, 0.07 * s).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
		if _left_hand != null:
			_gun_tween.parallel().tween_property(_left_hand, "position", lh_slide_front, 0.07 * s)
	else:
		_gun_tween.tween_property(gun_model, "position", rack_pos, 0.26 * s)
		_gun_tween.parallel().tween_property(gun_model, "rotation", rack_rot, 0.26 * s)

	# Phase 5: Left hand grips & pulls slide back, then snaps forward (0.21s)
	_gun_tween.tween_callback(_play_reload_step_sfx.bind("reload_slide_rack"))
	if _slide_group != null:
		_gun_tween.tween_property(_slide_group, "position", slide_rack_pos, 0.11 * s).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		_gun_tween.parallel().tween_property(gun_model, "position", rack_pos + Vector3(0.0, 0.0, 0.025), 0.11 * s)
		if _left_hand != null:
			_gun_tween.parallel().tween_property(_left_hand, "position", lh_slide_back, 0.11 * s).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		_gun_tween.tween_interval(0.03 * s)
		_gun_tween.tween_property(_slide_group, "position", _slide_rest_pos, 0.07 * s).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		_gun_tween.parallel().tween_property(gun_model, "position", rack_pos + Vector3(0.0, 0.0, -0.015), 0.07 * s)
	else:
		_gun_tween.tween_interval(0.21 * s)

	# Phase 6: Return pistol & support hand cleanly to ready stance (0.16s)
	_gun_tween.tween_property(gun_model, "position", _gun_rest_pos, 0.16 * s).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	_gun_tween.parallel().tween_property(gun_model, "rotation", _gun_rest_rot, 0.16 * s).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	if _left_hand != null:
		_gun_tween.parallel().tween_property(_left_hand, "position", _left_hand_rest_pos, 0.16 * s).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)


func _kill_animations() -> void:
	if _gun_tween != null and _gun_tween.is_valid():
		_gun_tween.kill()
	if _slide_tween != null and _slide_tween.is_valid():
		_slide_tween.kill()


func _restore_viewmodel_parts(lock_slide_open: bool) -> void:
	gun_model.position = _gun_rest_pos
	gun_model.rotation = _gun_rest_rot
	if _slide_group != null:
		_slide_group.position = _slide_rest_pos + (Vector3(0.0, 0.0, 0.048) if lock_slide_open else Vector3.ZERO)
	if _magazine_mesh != null:
		_magazine_mesh.position = _mag_rest_pos
		_magazine_mesh.visible = true
	if _left_hand != null:
		_left_hand.position = _left_hand_rest_pos


func _emit_ammo_changed() -> void:
	ammo_changed.emit(current_ammo, reserve_ammo)
	if debug_print_events:
		print("[Pistol] Ammo: %d / %d" % [current_ammo, reserve_ammo])
