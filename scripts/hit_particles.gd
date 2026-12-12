class_name HitParticles
extends CPUParticles3D


func _ready() -> void:
	one_shot = true
	emitting = true
	get_tree().create_timer(lifetime + 0.15, false).timeout.connect(queue_free)


func set_spark_color(spark_color: Color) -> void:
	color = spark_color
