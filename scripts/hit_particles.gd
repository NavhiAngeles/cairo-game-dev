class_name HitParticles
extends CPUParticles3D

var is_pooled: bool = false


func _ready() -> void:
	one_shot = true
	if not is_pooled:
		emitting = true
		get_tree().create_timer(lifetime + 0.15, false).timeout.connect(queue_free)
	else:
		emitting = false
		visible = false


func set_spark_color(spark_color: Color) -> void:
	color = spark_color


func play_pooled(hit_point: Vector3, hit_normal: Vector3, spark_color: Color) -> void:
	is_pooled = true
	var safe_normal: Vector3 = hit_normal.normalized() if hit_normal.length_squared() > 0.001 else Vector3.UP
	global_position = hit_point + safe_normal * 0.02
	var up_axis: Vector3 = Vector3.RIGHT if absf(safe_normal.dot(Vector3.UP)) > 0.99 else Vector3.UP
	look_at(global_position + safe_normal, up_axis)
	color = spark_color
	visible = true
	restart()
	emitting = true


func deactivate_pooled() -> void:
	emitting = false
	visible = false
