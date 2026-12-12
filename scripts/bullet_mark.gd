class_name BulletMark
extends Node3D

@export var stay_duration: float = 8.0
@export var fade_duration: float = 2.0

var is_pooled: bool = false
var _material: StandardMaterial3D = null
var _tween: Tween = null

@onready var mesh_instance: MeshInstance3D = $MeshInstance3D


func _ready() -> void:
	add_to_group("bullet_marks")
	_ensure_material()
	if is_pooled:
		visible = false
	else:
		_start_fade_tween()


func align_to_surface(hit_point: Vector3, hit_normal: Vector3) -> void:
	_ensure_material()
	var safe_normal: Vector3 = hit_normal.normalized() if hit_normal.length_squared() > 0.001 else Vector3.UP
	global_position = hit_point + safe_normal * 0.008

	var up_axis: Vector3 = Vector3.RIGHT if absf(safe_normal.dot(Vector3.UP)) > 0.99 else Vector3.UP
	# QuadMesh faces +Z; looking toward -safe_normal points +Z outward along +safe_normal.
	look_at(global_position - safe_normal, up_axis)
	rotate_object_local(Vector3.FORWARD, randf() * TAU)

	_material.albedo_color = Color(0.08, 0.09, 0.11, 0.92)
	visible = true
	_start_fade_tween()


func deactivate_pooled() -> void:
	if _tween != null and _tween.is_valid():
		_tween.kill()
	visible = false


func _start_fade_tween() -> void:
	if _tween != null and _tween.is_valid():
		_tween.kill()
	_tween = create_tween()
	_tween.tween_interval(stay_duration)
	_tween.tween_property(_material, "albedo_color:a", 0.0, fade_duration).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
	if is_pooled:
		_tween.tween_callback(deactivate_pooled)
	else:
		_tween.tween_callback(queue_free)


func _ensure_material() -> void:
	if _material != null:
		return
	_material = StandardMaterial3D.new()
	_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_material.albedo_color = Color(0.08, 0.09, 0.11, 0.92)
	_material.roughness = 0.95
	mesh_instance.material_override = _material
	mesh_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
