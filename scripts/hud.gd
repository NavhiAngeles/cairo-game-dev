class_name HUD
extends CanvasLayer

@export var hit_marker_duration: float = 0.12
@export var kill_marker_duration: float = 0.22
@export var damage_flash_alpha: float = 0.42
@export var damage_flash_duration: float = 0.35

var _last_health: int = 100
var _health_initialized: bool = false
var _total_waves: int = 5
var _is_reloading: bool = false
var _last_current_ammo: int = 12
var _last_reserve_ammo: int = 60

var _hit_marker_tween: Tween = null
var _damage_flash_tween: Tween = null
var _empty_ammo_tween: Tween = null
var _terrain_banner_tween: Tween = null
var _health_fill_style: StyleBoxFlat = null

@onready var root_control: Control = $Root
@onready var damage_flash: ColorRect = $Root/DamageFlash
@onready var hit_marker_control: Control = $Root/CrosshairCenter/HitMarker
@onready var wave_label: Label = $Root/HUDMargin/TopLeftBox/WaveLabel
@onready var enemies_label: Label = $Root/HUDMargin/TopLeftBox/EnemiesLabel
@onready var break_banner: PanelContainer = $Root/HUDMargin/BreakBanner
@onready var break_label: Label = $Root/HUDMargin/BreakBanner/BreakMargin/BreakLabel
@onready var score_label: Label = $Root/HUDMargin/ScoreLabel
@onready var health_label: Label = $Root/HUDMargin/HealthBox/HealthLabel
@onready var health_bar: ProgressBar = $Root/HUDMargin/HealthBox/HealthBar
@onready var ammo_title: Label = $Root/HUDMargin/AmmoBox/AmmoTitle
@onready var ammo_label: Label = $Root/HUDMargin/AmmoBox/AmmoLabel


func _ready() -> void:
	damage_flash.modulate.a = 0.0
	hit_marker_control.modulate.a = 0.0
	break_banner.visible = false

	var existing_fill: StyleBox = health_bar.get_theme_stylebox("fill")
	if existing_fill is StyleBoxFlat:
		_health_fill_style = (existing_fill as StyleBoxFlat).duplicate() as StyleBoxFlat
		health_bar.add_theme_stylebox_override("fill", _health_fill_style)

	hide_reloading()
	update_visibility(GameManager.game_state)


func sync_initial_state(
	current_health: int,
	max_health: int,
	current_ammo: int,
	reserve_ammo: int,
	wave_number: int,
	total_waves: int,
	enemies_remaining: int,
	score: int
) -> void:
	if _hit_marker_tween != null and _hit_marker_tween.is_valid():
		_hit_marker_tween.kill()
	if _damage_flash_tween != null and _damage_flash_tween.is_valid():
		_damage_flash_tween.kill()
	if _empty_ammo_tween != null and _empty_ammo_tween.is_valid():
		_empty_ammo_tween.kill()
	if _terrain_banner_tween != null and _terrain_banner_tween.is_valid():
		_terrain_banner_tween.kill()

	_total_waves = maxi(total_waves, 1)
	_health_initialized = false
	_is_reloading = false
	damage_flash.modulate.a = 0.0
	hit_marker_control.modulate = Color(1.0, 1.0, 1.0, 0.0)
	hit_marker_control.scale = Vector2.ONE
	ammo_label.modulate = Color.WHITE
	break_banner.visible = false

	update_health(current_health, max_health)
	update_ammo(current_ammo, reserve_ammo)
	update_wave(wave_number)
	update_enemies_remaining(enemies_remaining)
	update_score(score)


func update_visibility(game_state: GameManager.GameState) -> void:
	var should_show: bool = (
		game_state == GameManager.GameState.PLAYING
		or game_state == GameManager.GameState.PAUSED
	)
	root_control.visible = should_show


func update_health(current_health: int, max_health: int) -> void:
	var took_damage: bool = _health_initialized and current_health < _last_health
	_last_health = current_health
	_health_initialized = true

	health_bar.max_value = float(maxi(max_health, 1))
	health_bar.value = float(current_health)
	health_label.text = "HP: %d / %d" % [current_health, max_health]
	_update_health_bar_color(current_health, max_health)

	if took_damage:
		_play_damage_flash()


func update_ammo(current_ammo: int, reserve_ammo: int) -> void:
	_last_current_ammo = current_ammo
	_last_reserve_ammo = reserve_ammo
	ammo_label.text = "%d / %d" % [current_ammo, reserve_ammo]
	_refresh_ammo_status()


func show_reloading(_duration: float = 0.0) -> void:
	_is_reloading = true
	_refresh_ammo_status()


func hide_reloading() -> void:
	_is_reloading = false
	_refresh_ammo_status()


func pulse_empty_ammo() -> void:
	if _empty_ammo_tween != null and _empty_ammo_tween.is_valid():
		_empty_ammo_tween.kill()
	if _terrain_banner_tween != null and _terrain_banner_tween.is_valid():
		_terrain_banner_tween.kill()

	ammo_label.modulate = Color(1.0, 0.25, 0.2, 1.0)
	_empty_ammo_tween = create_tween()
	_empty_ammo_tween.tween_property(ammo_label, "modulate", Color(1.0, 0.72, 0.72, 1.0), 0.12)
	_empty_ammo_tween.tween_property(ammo_label, "modulate", Color(1.0, 0.32, 0.26, 1.0), 0.12)


func update_wave(wave_number: int) -> void:
	wave_label.text = "Wave %d / %d" % [wave_number, _total_waves]


func update_enemies_remaining(remaining: int) -> void:
	enemies_label.text = "Enemies Left: %d" % remaining


func update_score(new_score: int) -> void:
	score_label.text = "Score: %d" % new_score


func show_hit_marker() -> void:
	_play_marker_flash(Color(1.0, 0.94, 0.78, 1.0), 1.05, 0.9, hit_marker_duration)


func show_kill_marker() -> void:
	_play_marker_flash(Color(1.0, 0.22, 0.18, 1.0), 1.55, 1.1, kill_marker_duration)


func show_break_countdown(duration: float) -> void:
	if _terrain_banner_tween != null and _terrain_banner_tween.is_valid():
		_terrain_banner_tween.kill()
	break_banner.modulate.a = 1.0
	break_banner.visible = true
	update_break_countdown(duration)


func update_break_countdown(seconds_left: float) -> void:
	var whole_sec: int = maxi(ceili(seconds_left), 0)
	break_label.text = "Next wave in %ds  |  Reserve ammo refilled to 60" % whole_sec


func hide_break_countdown() -> void:
	if _terrain_banner_tween != null and _terrain_banner_tween.is_valid():
		_terrain_banner_tween.kill()
	break_banner.visible = false
	break_banner.modulate.a = 1.0


func show_terrain_banner(wave_number: int, terrain_name: String) -> void:
	if _terrain_banner_tween != null and _terrain_banner_tween.is_valid():
		_terrain_banner_tween.kill()

	break_label.text = "WAVE %d  —  %s" % [wave_number, terrain_name.to_upper()]
	break_banner.modulate.a = 1.0
	break_banner.visible = true

	_terrain_banner_tween = create_tween()
	_terrain_banner_tween.tween_interval(2.4)
	_terrain_banner_tween.tween_property(break_banner, "modulate:a", 0.0, 0.45).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_terrain_banner_tween.tween_callback(func() -> void:
		break_banner.visible = false
		break_banner.modulate.a = 1.0
	)


func _play_marker_flash(tint: Color, start_scale: float, end_scale: float, duration: float) -> void:
	if _hit_marker_tween != null and _hit_marker_tween.is_valid():
		_hit_marker_tween.kill()

	hit_marker_control.modulate = tint
	hit_marker_control.scale = Vector2.ONE * start_scale
	_hit_marker_tween = create_tween()
	_hit_marker_tween.tween_property(hit_marker_control, "modulate:a", 0.0, duration).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_hit_marker_tween.parallel().tween_property(hit_marker_control, "scale", Vector2.ONE * end_scale, duration).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)


func _refresh_ammo_status() -> void:
	if _is_reloading:
		ammo_title.text = "RELOADING..."
		ammo_title.add_theme_color_override("font_color", Color(1.0, 0.78, 0.25, 1.0))
		ammo_label.modulate = Color(1.0, 0.92, 0.7, 1.0)
	elif _last_current_ammo == 0 and _last_reserve_ammo == 0:
		ammo_title.text = "EMPTY"
		ammo_title.add_theme_color_override("font_color", Color(1.0, 0.3, 0.24, 1.0))
		ammo_label.modulate = Color(1.0, 0.32, 0.26, 1.0)
	elif _last_current_ammo == 0:
		ammo_title.text = "RELOAD [R]"
		ammo_title.add_theme_color_override("font_color", Color(1.0, 0.62, 0.2, 1.0))
		ammo_label.modulate = Color(1.0, 0.65, 0.25, 1.0)
	elif _last_current_ammo <= 3:
		ammo_title.text = "LOW AMMO"
		ammo_title.add_theme_color_override("font_color", Color(1.0, 0.78, 0.28, 1.0))
		ammo_label.modulate = Color(1.0, 0.88, 0.55, 1.0)
	else:
		ammo_title.text = "AMMO"
		ammo_title.add_theme_color_override("font_color", Color(0.75, 0.78, 0.84, 1.0))
		ammo_label.modulate = Color.WHITE


func _play_damage_flash() -> void:
	if _damage_flash_tween != null and _damage_flash_tween.is_valid():
		_damage_flash_tween.kill()

	damage_flash.modulate.a = damage_flash_alpha
	_damage_flash_tween = create_tween()
	_damage_flash_tween.tween_property(damage_flash, "modulate:a", 0.0, damage_flash_duration).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)


func _update_health_bar_color(current_health: int, max_health: int) -> void:
	if _health_fill_style == null:
		return

	var ratio: float = float(current_health) / float(maxi(max_health, 1))
	if ratio > 0.5:
		_health_fill_style.bg_color = Color(0.2, 0.78, 0.35, 1.0)
	elif ratio > 0.25:
		_health_fill_style.bg_color = Color(0.92, 0.68, 0.16, 1.0)
	else:
		_health_fill_style.bg_color = Color(0.88, 0.22, 0.2, 1.0)
