class_name BulletTracer
extends Node3D

@export var fade_duration: float = 0.065
@export var thickness: float = 0.012

var _material: StandardMaterial3D = null

@onready var mesh_instance: MeshInstance3D = $MeshInstance3D


func setup(start_pos: Vector3, end_pos: Vector3) -> void:
	var delta_vec: Vector3 = end_pos - start_pos
	var length: float = delta_vec.length()
	if length < 0.05:
		queue_free()
		return

	global_position = (start_pos + end_pos) * 0.5
	var dir: Vector3 = delta_vec / length
	var up_axis: Vector3 = Vector3.RIGHT if absf(dir.dot(Vector3.UP)) > 0.99 else Vector3.UP
	look_at(end_pos, up_axis)

	mesh_instance.scale = Vector3(thickness, thickness, length)

	_material = StandardMaterial3D.new()
	_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_material.albedo_color = Color(1.0, 0.93, 0.58, 0.9)
	mesh_instance.material_override = _material

	var tween: Tween = create_tween()
	tween.tween_property(_material, "albedo_color:a", 0.0, fade_duration).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.parallel().tween_property(mesh_instance, "scale:x", thickness * 0.25, fade_duration)
	tween.parallel().tween_property(mesh_instance, "scale:y", thickness * 0.25, fade_duration)
	tween.tween_callback(queue_free)
