class_name HealthPack
extends Area3D

@export var heal_amount: int = 25
@export var max_health_cap: int = 100
@export var spin_speed: float = 2.0
@export var bob_amplitude: float = 0.08
@export var bob_speed: float = 3.0

@export_group("Custom GLB Model")
@export var custom_model_scene: PackedScene
@export var custom_model_scale: float = 1.0

var _elapsed_time: float = 0.0
var _visual_base_y: float = 0.45
var _collected: bool = false

@onready var visual_root: Node3D = $VisualRoot
@onready var model_slot: Node3D = $VisualRoot/ModelSlot
@onready var built_in_medkit: Node3D = get_node_or_null("VisualRoot/ModelSlot/BuiltInMedkit") as Node3D


func _ready() -> void:
	_visual_base_y = visual_root.position.y
	_apply_custom_model_if_set()
	body_entered.connect(_on_body_entered)


func _process(delta: float) -> void:
	_elapsed_time += delta
	visual_root.rotate_y(spin_speed * delta)
	visual_root.position.y = _visual_base_y + sin(_elapsed_time * bob_speed) * bob_amplitude


func _apply_custom_model_if_set() -> void:
	if custom_model_scene == null or model_slot == null:
		return
	if built_in_medkit != null:
		built_in_medkit.visible = false
	var inst: Node = custom_