class_name TestTarget
extends StaticBody3D

@export var max_health: int = 100
@export var base_color: Color = Color(0.85, 0.22, 0.18, 1.0)
@export var flash_color: Color = Color(1.0, 1.0, 1.0, 1.0)
@export var flash_duration: float = 0.12

var health: int = 100
var _material: StandardMaterial3D = null
var _flash_tween: Tween = null

@onready var mesh_instance: MeshInstance3D = $MeshInstance3D


func _ready() -> void:
	health = max_health
	var existing_mat: Material = mesh_instance.get_active_material(0)
	if existing_mat is StandardMaterial3D:
		_material = (existing_mat as StandardMaterial3D).duplicate() as StandardMaterial3D
		base_color = _material.albedo_color
	else:
		_material = StandardMaterial3D.new()
		_material.albedo_color = base_color
	mesh_instance.material_override = _material


func take_damage(amount: int) -> void:
	if amount <= 0 or health <= 0:
		return

	health = maxi(health - amount, 0)
	print("[%s] Took %d damage | HP: %d / %d" % [name, amount, health, max_health])
	_play_hit_flash()

	if health == 0:
		print("[%s] Destroyed!" % name)
		queue_free()


func _play_hit_flash() -> void:
	if _material == null:
		return

	if _flash_tween != null and _flash_tween.is_valid():
		_flash_tween.kill()

	_material.albedo_color = flash_color
	_flash_tween = create_tween()
	_flash_tween.tween_property(_material, "albedo_color", base_color, flash_duration)
