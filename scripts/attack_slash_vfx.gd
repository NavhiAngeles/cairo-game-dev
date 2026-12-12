class_name AttackSlashVfx
extends Node3D

@export var duration: float = 0.24

var is_pooled: bool = false
var _primary_mat: StandardMaterial3D = null
var _secondary_mat: StandardMaterial3D = null
var _ring_mat: StandardMaterial3D = null
var _tween: Tween = null

@onready var slash_primary: MeshInstance3D = $SlashPrimary
@onready var slash_secondary: MeshInstance3D = $SlashSecondary
@onready var shock_ring: MeshInstance3D = $ShockRing


func _ready() -> void:
	_ensure_materials()
	if is_pooled:
		visible = false


func play(is_grunt: bool) -> void:
	_ensure_materials()
	if _tween != null and _tween.is_valid():
		_tween.kill()

	visible = true
	_tween = create_tween()

	if is_grunt:
		_primary_mat.albedo_color = Color(1.0, 0.52, 0.16, 0.92)
		_secondary_mat.albedo_color = Color(1.0, 0.85, 0.35, 0.85)
		_ring_mat.albedo_color = Color(1.0, 0.35, 0.15, 0.8)

		slash_primary.position = Vector3.ZERO
		slash_primary.rotation_degrees = Vector3(0.0, 0.0, 8.0)
		slash_primary.scale = Vector3(0.4, 0.25, 0.3)
		slash_secondary.position = Vector3.ZERO
		slash_secondary.rotation_degrees = Vector3(0.0, 0.0, -8.0)
		slash_secondary.scale = Vector3(0.3, 0.18, 0.25)
		shock_ring.visible = true
		shock_ring.position = Vector3(0.0, -0.35, -0.35)
		shock_ring.scale = Vector3(0.25, 1.0, 0.25)

		_tween.tween_property(slash_primary, "scale", Vector3(1.85, 0.12, 1.15), duration).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		_tween.parallel().tween_property(slash_secondary, "scale", Vector3(1.55, 0.08, 0.95), duration).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		_tween.parallel().tween_property(shock_ring, "scale", Vector3(2.0, 0.25, 2.0), duration).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		_tween.parallel().tween_property(_primary_mat, "albedo_color:a", 0.0, duration)
		_tween.parallel().tween_property(_secondary_mat, "albedo_color:a", 0.0, duration)
		_tween.parallel().tween_property(_ring_mat, "albedo_color:a", 0.0, duration)
	else:
		_primary_mat.albedo_color = Color(0.25, 0.95, 1.0, 0.95)
		_secondary_mat.albedo_color = Color(1.0, 0.65, 0.18, 0.85)
		shock_ring.visible = false

		slash_primary.rotation_degrees = Vector3(0.0, 0.0, 38.0)
		slash_primary.position = Vector3(-0.08, 0.08, -0.15)
		slash_primary.scale = Vector3(0.35, 0.16, 0.3)

		slash_secondary.rotation_degrees = Vector3(0.0, 0.0, -34.0)
		slash_secondary.position = Vector3(0.08, -0.05, -0.25)
		slash_secondary.scale = Vector3(0.3, 0.14, 0.3)

		var fast_t: float = duration * 0.8
		_tween.tween_property(slash_primary, "scale", Vector3(1.6, 0.06, 1.25), fast_t).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		_tween.parallel().tween_property(slash_secondary, "scale", Vector3(1.45, 0.05, 1.15), fast_t).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		_tween.parallel().tween_property(slash_primary, "position:z", -0.55, fast_t)
		_tween.parallel().tween_property(slash_secondary, "position:z", -0.6, fast_t)
		_tween.parallel().tween_property(_primary_mat, "albedo_color:a", 0.0, fast_t)
		_tween.parallel().tween_property(_secondary_mat, "albedo_color:a", 0.0, fast_t)

	if is_pooled:
		_tween.tween_callback(deactivate_pooled)
	else:
		_tween.tween_callback(queue_free)


func deactivate_pooled() -> void:
	if _tween != null and _tween.is_valid():
		_tween.kill()
	visible = false


func _ensure_materials() -> void:
	if _primary_mat != null:
		return
	_primary_mat = StandardMaterial3D.new()
	_primary_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_primary_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_primary_mat.cull_mode = BaseMaterial3D.CULL_DISABLED

	_secondary_mat = _primary_mat.duplicate() as StandardMaterial3D
	_ring_mat = _primary_mat.duplicate() as StandardMaterial3D

	slash_primary.material_override = _primary_mat
	slash_secondary.material_override = _secondary_mat
	shock_ring.material_override = _ring_mat
	slash_primary.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	slash_secondary.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	shock_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
