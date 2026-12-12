class_name HUD
extends CanvasLayer

@export_group("Safe Area")
@export var max_safe_width: float = 1240.0
@export var safe_margin: Vector2 = Vector2(20.0, 16.0)

@export_group("Feedback & Warnings")
@export var low_health_threshold: int = 30
@export var low_ammo_threshold: int = 3
@export var magazine_pip_count: int = 12
@export var hit_marker_duration: float = 0.12
@export var kill_marker_duration: float = 0.22
@export var damage_flash_alpha: float = 0.38
@export var damage_flash_duration: float = 0.32
@export var damage_dir_duration: float = 0.95

var _player: Node3D = null
var _last_health: int = 100
var _health_initialized: bool = false
var _last_score: int = 0
var _score_initialized: bool = false
var _total_waves: int = 15
var _is_endless: bool = false
var _is_reloading: bool = false
var _last_current_ammo: int = 12
var _last_reserve_ammo: int = 60
var _break_total_duration: float = 10.0
var _break_time_smooth: float = 0.0
var _is_in_break_banner: bool = false

var _pulse_time: float = 0.0
var _damage_dir_time_left: float = 0.0
var _last_damage_source: Vector3 = Vector3.ZERO
var _has_damage_source: bool = false

var _hit_marker_tween: Tween = null
var _damage_flash_tween: Tween = null
var _banner_tween: Tween = null
var _banner_tick_tween: Tween = null
var _banner_bar_tween: Tween = null
var _reload_bar_tween: Tween = null
var _health_nudge_tween: Tween = null
var _ammo_nudge_tween: Tween = null
var _score_nudge_tween: Tween = null
var _crosshair_tween: Tween = null
var _controls_hint_tween: Tween = null

var _controls_hint_panel: PanelContainer = null
var _controls_hint_label: Label = null
var _perf_panel: PanelContainer = null
var _perf_label: Label = null
var _perf_timer: float = 0.0
var _health_fill_style: StyleBoxFlat = null
var _banner_bar_fill_style: StyleBoxFlat = null
var _banner_badge_style: StyleBoxFlat = null
var _ammo_pips: Array[ColorRect] = []

@onready var root_control: Control = $Root
@onready var damage_flash: ColorRect = $Root/DamageFlash
@onready var low_health_vignette: Control = $Root/LowHealthVignette
@onready var damage_dir_pivot: Control = $Root/CrosshairCenter/DamageDirPivot
@onready var crosshair_top: ColorRect = $Root/CrosshairCenter/Crosshair/Top
@onready var crosshair_bottom: ColorRect = $Root/CrosshairCenter/Crosshair/Bottom
@onready var crosshair_left: ColorRect = $Root/CrosshairCenter/Crosshair/Left
@onready var crosshair_right: ColorRect = $Root/CrosshairCenter/Crosshair/Right
@onready var hit_marker_control: Control = $Root/CrosshairCenter/HitMarker

@onready var safe_area_frame: Control = $Root/SafeAreaFrame
@onready var wave_rail: ColorRect = $Root/SafeAreaFrame/WaveCard/Row/AccentRail
@onready var wave_eyebrow: Label = $Root/SafeAreaFrame/WaveCard/Row/Margin/Split/WaveCol/WaveEyebrow
@onready var wave_label: Label = $Root/SafeAreaFrame/WaveCard/Row/Margin/Split/WaveCol/WaveLabel
@onready var enemies_label: Label = $Root/SafeAreaFrame/WaveCard/Row/Margin/Split/MetaCol/EnemiesLabel
@onready var terrain_label: Label = $Root/SafeAreaFrame/WaveCard/Row/Margin/Split/MetaCol/TerrainLabel

@onready var break_banner: PanelContainer = $Root/SafeAreaFrame/BannerAnchor/BreakBanner
@onready var banner_left_rail: ColorRect = $Root/SafeAreaFrame/BannerAnchor/BreakBanner/FrameVBox/BodyRow/LeftRail
@onready var banner_right_rail: ColorRect = $Root/SafeAreaFrame/BannerAnchor/BreakBanner/FrameVBox/BodyRow/RightRail
@onready var banner_eyebrow: Label = $Root/SafeAreaFrame/BannerAnchor/BreakBanner/FrameVBox/BodyRow/InnerMargin/ContentVBox/TopRow/BannerEyebrow
@onready var banner_badge: PanelContainer = $Root/SafeAreaFrame/BannerAnchor/BreakBanner/FrameVBox/BodyRow/InnerMargin/ContentVBox/TopRow/BannerBadge
@onready var banner_badge_label: Label = $Root/SafeAreaFrame/BannerAnchor/BreakBanner/FrameVBox/BodyRow/InnerMargin/ContentVBox/TopRow/BannerBadge/BadgeLabel
@onready var break_label: Label = $Root/SafeAreaFrame/BannerAnchor/BreakBanner/FrameVBox/BodyRow/InnerMargin/ContentVBox/BreakLabel
@onready var banner_progress_bar: ProgressBar = $Root/SafeAreaFrame/BannerAnchor/BreakBanner/FrameVBox/BannerProgressBar

@onready var score_card: PanelContainer = $Root/SafeAreaFrame/ScoreAnchor/ScoreCard
@onready var score_label: Label = $Root/SafeAreaFrame/ScoreAnchor/ScoreCard/Row/Margin/VBox/ScoreLabel
@onready var score_popup_layer: Control = $Root/SafeAreaFrame/ScoreAnchor/ScorePopupLayer

@onready var health_card: PanelContainer = $Root/SafeAreaFrame/HealthAnchor/HealthCard
@onready var health_rail: ColorRect = $Root/SafeAreaFrame/HealthAnchor/HealthCard/Row/HealthRail
@onready var health_cross_h: ColorRect = $Root/SafeAreaFrame/HealthAnchor/HealthCard/Row/Margin/VBox/TopRow/CrossIcon/HBar
@onready var health_cross_v: ColorRect = $Root/SafeAreaFrame/HealthAnchor/HealthCard/Row/Margin/VBox/TopRow/CrossIcon/VBar
@onready var low_health_badge: Label = $Root/SafeAreaFrame/HealthAnchor/HealthCard/Row/Margin/VBox/TopRow/LowHealthBadge
@onready var health_label: Label = $Root/SafeAreaFrame/HealthAnchor/HealthCard/Row/Margin/VBox/TopRow/HealthLabel
@onready var health_max_label: Label = $Root/SafeAreaFrame/HealthAnchor/HealthCard/Row/Margin/VBox/TopRow/HealthMaxLabel
@onready var health_bar: ProgressBar = $Root/SafeAreaFrame/HealthAnchor/HealthCard/Row/Margin/VBox/BarStack/HealthBar
@onready var health_segments: HBoxContainer = $Root/SafeAreaFrame/HealthAnchor/HealthCard/Row/Margin/VBox/BarStack/SegmentsOverlay

@onready var ammo_card: PanelContainer = $Root/SafeAreaFrame/AmmoAnchor/AmmoCard
@onready var ammo_rail: ColorRect = $Root/SafeAreaFrame/AmmoAnchor/AmmoCard/Row/AmmoRail
@onready var ammo_title: Label = $Root/SafeAreaFrame/AmmoAnchor/AmmoCard/Row/Margin/VBox/TopRow/AmmoTitle
@onready var ammo_label: Label = $Root/SafeAreaFrame/AmmoAnchor/AmmoCard/Row/Margin/VBox/TopRow/AmmoLabel
@onready var reserve_label: Label = $Root/SafeAreaFrame/AmmoAnchor/AmmoCard/Row/Margin/VBox/TopRow/ReserveLabel
@onready var ammo_pips_box: HBoxContainer = $Root/SafeAreaFrame/AmmoAnchor/AmmoCard/Row/Margin/VBox/AmmoPips
@onready var reload_bar: ProgressBar = $Root/SafeAreaFrame/AmmoAnchor/AmmoCard/Row/Margin/VBox/ReloadBar


func _ready() -> void:
	damage_flash.modulate.a = 0.0
	low_health_vignette.modulate.a = 0.0
	damage_dir_pivot.modulate.a = 0.0
	hit_marker_control.modulate.a = 0.0
	break_banner.visible = false
	reload_bar.visible = false
	low_health_badge.visible = false

	var existing_fill: StyleBox = health_bar.get_theme_stylebox("fill")
	if existing_fill is StyleBoxFlat:
		_health_fill_style = (existing_fill as StyleBoxFlat).duplicate() as StyleBoxFlat
		health_bar.add_theme_stylebox_override("fill", _health_fill_style)

	var existing_banner_fill: StyleBox = banner_progress_bar.get_theme_stylebox("fill")
	if existing_banner_fill is StyleBoxFlat:
		_banner_bar_fill_style = (existing_banner_fill as StyleBoxFlat).duplicate() as StyleBoxFlat
		banner_progress_bar.add_theme_stylebox_override("fill", _banner_bar_fill_style)

	var existing_badge_style: StyleBox = banner_badge.get_theme_stylebox("panel")
	if existing_badge_style is StyleBoxFlat:
		_banner_badge_style = (existing_badge_style as StyleBoxFlat).duplicate() as StyleBoxFlat
		banner_badge.add_theme_stylebox_override("panel", _banner_badge_style)

	_build_health_bar_segments()
	_build_ammo_pips()

	get_viewport().size_changed.connect(_update_safe_area)
	_update_safe_area()
	_create_controls_hint_banner()
	_create_perf_overlay()

	hide_reloading()
	update_visibility(GameManager.game_state)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey:
		var k: InputEventKey = event as InputEventKey
		if k.pressed and not k.echo and (k.keycode == KEY_F3 or k.physical_keycode == KEY_F3):
			if _perf_panel != null:
				_perf_panel.visible = not _perf_panel.visible
				_perf_timer = 0.0


func _process(delta: float) -> void:
	if _perf_panel != null and _perf_panel.visible:
		_perf_timer -= delta
		if _perf_timer <= 0.0:
			_perf_timer = 0.25
			_refresh_perf_overlay()

	if not root_control.visible:
		return

	_pulse_time += delta * 5.2

	if _is_in_break_banner and break_banner.visible and GameManager.game_state == GameManager.GameState.PLAYING:
		_break_time_smooth = maxf(_break_time_smooth - delta, 0.0)
		banner_progress_bar.value = clampf(_break_time_smooth / maxf(_break_total_duration, 0.01), 0.0, 1.0)

	if _last_health > 0 and _last_health <= low_health_threshold:
		var pulse: float = 0.45 + 0.45 * (0.5 + 0.5 * sin(_pulse_time))
		low_health_vignette.modulate.a = pulse * 0.72
		low_health_badge.modulate.a = 0.6 + 0.4 * (0.5 + 0.5 * sin(_pulse_time * 1.4))
	elif low_health_vignette.modulate.a > 0.0:
		low_health_vignette.modulate.a = maxf(low_health_vignette.modulate.a - delta * 3.0, 0.0)

	if not _is_reloading and _last_current_ammo <= low_ammo_threshold:
		ammo_title.modulate.a = 0.55 + 0.45 * (0.5 + 0.5 * sin(_pulse_time * 1.3))
	else:
		ammo_title.modulate.a = 1.0

	if _damage_dir_time_left > 0.0:
		_damage_dir_time_left = maxf(_damage_dir_time_left - delta, 0.0)
		var alpha: float = clampf(_damage_dir_time_left / maxf(damage_dir_duration * 0.65, 0.01), 0.0, 1.0)
		damage_dir_pivot.modulate.a = alpha
		_update_damage_dir_angle()
	elif damage_dir_pivot.modulate.a > 0.0:
		damage_dir_pivot.modulate.a = 0.0


func set_player(player_node: Node3D) -> void:
	_player = player_node


func sync_initial_state(
	current_health: int,
	max_health: int,
	current_ammo: int,
	reserve_ammo: int,
	wave_number: int,
	total_waves: int,
	enemies_remaining: int,
	score: int,
	is_endless: bool = false
) -> void:
	_kill_all_tweens()
	_clear_score_popups()

	_is_endless = is_endless
	_total_waves = maxi(total_waves, 1)
	if _is_endless:
		wave_eyebrow.text = "ENDLESS"
		wave_eyebrow.add_theme_color_override("font_color", Color(1.0, 0.74, 0.28, 0.95))
		wave_rail.color = Color(1.0, 0.62, 0.18, 1.0)
	else:
		wave_eyebrow.text = "WAVE"
		wave_eyebrow.add_theme_color_override("font_color", Color(0.56, 0.78, 0.94, 0.95))
		wave_rail.color = Color(0.2, 0.88, 1.0, 1.0)
	_health_initialized = false
	_score_initialized = false
	_is_reloading = false
	_is_in_break_banner = false
	_has_damage_source = false
	_damage_dir_time_left = 0.0

	damage_flash.modulate.a = 0.0
	low_health_vignette.modulate.a = 0.0
	damage_dir_pivot.modulate.a = 0.0
	hit_marker_control.modulate = Color(1.0, 1.0, 1.0, 0.0)
	hit_marker_control.scale = Vector2.ONE
	ammo_label.modulate = Color.WHITE
	break_banner.visible = false
	reload_bar.visible = false
	if _controls_hint_panel != null:
		_controls_hint_panel.visible = false
	_reset_card_offsets()
	_reset_crosshair_offsets()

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
	health_label.text = "%d" % current_health
	health_max_label.text = "/%d" % max_health
	low_health_badge.visible = (current_health > 0 and current_health <= low_health_threshold)
	_update_health_bar_color(current_health, max_health)

	if took_damage:
		_play_damage_flash()
		_play_health_card_jolt()


func show_damage_direction(source_position: Vector3) -> void:
	_last_damage_source = source_position
	_has_damage_source = true
	_damage_dir_time_left = damage_dir_duration
	damage_dir_pivot.modulate.a = 1.0
	_update_damage_dir_angle()


func update_ammo(current_ammo: int, reserve_ammo: int) -> void:
	_last_current_ammo = current_ammo
	_last_reserve_ammo = reserve_ammo
	ammo_label.text = "%d" % current_ammo
	reserve_label.text = "/%d" % reserve_ammo
	_refresh_ammo_status()


func kick_crosshair() -> void:
	if _crosshair_tween != null and _crosshair_tween.is_valid():
		_crosshair_tween.kill()

	var bloom: float = 5.0
	crosshair_top.offset_top = -13.0 - bloom
	crosshair_top.offset_bottom = -5.0 - bloom
	crosshair_bottom.offset_top = 5.0 + bloom
	crosshair_bottom.offset_bottom = 13.0 + bloom
	crosshair_left.offset_left = -13.0 - bloom
	crosshair_left.offset_right = -5.0 - bloom
	crosshair_right.offset_left = 5.0 + bloom
	crosshair_right.offset_right = 13.0 + bloom

	_crosshair_tween = create_tween()
	_crosshair_tween.tween_property(crosshair_top, "offset_top", -13.0, 0.12).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_crosshair_tween.parallel().tween_property(crosshair_top, "offset_bottom", -5.0, 0.12).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_crosshair_tween.parallel().tween_property(crosshair_bottom, "offset_top", 5.0, 0.12).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_crosshair_tween.parallel().tween_property(crosshair_bottom, "offset_bottom", 13.0, 0.12).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_crosshair_tween.parallel().tween_property(crosshair_left, "offset_left", -13.0, 0.12).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_crosshair_tween.parallel().tween_property(crosshair_left, "offset_right", -5.0, 0.12).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_crosshair_tween.parallel().tween_property(crosshair_right, "offset_left", 5.0, 0.12).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_crosshair_tween.parallel().tween_property(crosshair_right, "offset_right", 13.0, 0.12).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)


func show_reloading(duration: float = 1.2) -> void:
	_is_reloading = true
	_refresh_ammo_status()
	reload_bar.visible = true
	reload_bar.value = 0.0

	if _reload_bar_tween != null and _reload_bar_tween.is_valid():
		_reload_bar_tween.kill()
	if duration > 0.0:
		_reload_bar_tween = create_tween()
		_reload_bar_tween.tween_property(reload_bar, "value", 1.0, duration)


func hide_reloading() -> void:
	var was_reloading: bool = _is_reloading
	_is_reloading = false
	if _reload_bar_tween != null and _reload_bar_tween.is_valid():
		_reload_bar_tween.kill()
	reload_bar.visible = false
	reload_bar.value = 0.0
	_refresh_ammo_status()
	if was_reloading:
		_play_ammo_pop()


func pulse_empty_ammo() -> void:
	if _ammo_nudge_tween != null and _ammo_nudge_tween.is_valid():
		_ammo_nudge_tween.kill()

	ammo_card.offset_left = 0.0
	ammo_card.offset_right = 0.0
	ammo_label.modulate = Color(1.0, 0.25, 0.2, 1.0)
	_ammo_nudge_tween = create_tween()
	_ammo_nudge_tween.tween_property(ammo_card, "offset_left", -7.0, 0.04)
	_ammo_nudge_tween.parallel().tween_property(ammo_card, "offset_right", -7.0, 0.04)
	_ammo_nudge_tween.tween_property(ammo_card, "offset_left", 6.0, 0.05)
	_ammo_nudge_tween.parallel().tween_property(ammo_card, "offset_right", 6.0, 0.05)
	_ammo_nudge_tween.tween_property(ammo_card, "offset_left", -3.0, 0.05)
	_ammo_nudge_tween.parallel().tween_property(ammo_card, "offset_right", -3.0, 0.05)
	_ammo_nudge_tween.tween_property(ammo_card, "offset_left", 0.0, 0.06)
	_ammo_nudge_tween.parallel().tween_property(ammo_card, "offset_right", 0.0, 0.06)


func update_wave(wave_number: int) -> void:
	if _is_endless:
		wave_label.text = "W-%02d" % wave_number
	else:
		wave_label.text = "%02d/%02d" % [wave_number, _total_waves]


func update_enemies_remaining(remaining: int) -> void:
	if remaining == 1:
		enemies_label.text = "1 HOSTILE"
	else:
		enemies_label.text = "%d HOSTILES" % remaining

	if remaining <= 2 and remaining > 0:
		enemies_label.add_theme_color_override("font_color", Color(0.38, 0.94, 0.56, 1.0))
	elif remaining == 0:
		enemies_label.add_theme_color_override("font_color", Color(0.24, 0.9, 1.0, 1.0))
	else:
		enemies_label.add_theme_color_override("font_color", Color(1.0, 0.78, 0.32, 1.0))


func update_score(new_score: int) -> void:
	var gained: int = new_score - _last_score if _score_initialized else 0
	_last_score = new_score
	_score_initialized = true
	score_label.text = "%d" % new_score

	if gained > 0:
		_play_score_pop()
		_spawn_score_popup(gained)


func show_hit_marker() -> void:
	_play_marker_flash(Color(1.0, 0.94, 0.78, 1.0), 1.08, 0.88, hit_marker_duration)


func show_kill_marker() -> void:
	_play_marker_flash(Color(1.0, 0.22, 0.18, 1.0), 1.6, 1.08, kill_marker_duration)


func show_break_countdown(duration: float) -> void:
	if _banner_tween != null and _banner_tween.is_valid():
		_banner_tween.kill()
	if _banner_bar_tween != null and _banner_bar_tween.is_valid():
		_banner_bar_tween.kill()

	_is_in_break_banner = true
	_break_total_duration = maxf(duration, 0.1)
	_break_time_smooth = _break_total_duration
	banner_progress_bar.value = 1.0

	_style_banner(
		Color(0.2, 0.88, 1.0, 1.0),
		"// INTERMISSION  •  RESUPPLY COMPLETE",
		"+60 RESERVE",
		Color(0.1, 0.32, 0.22, 0.94),
		Color(0.28, 0.94, 0.54, 0.9),
		Color(0.84, 1.0, 0.9, 1.0)
	)
	update_break_countdown(duration)

	break_banner.visible = true
	break_banner.modulate.a = 0.0
	break_banner.offset_top = -30.0
	break_banner.offset_bottom = -30.0

	_banner_tween = create_tween()
	_banner_tween.tween_property(break_banner, "offset_top", 0.0, 0.26).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_banner_tween.parallel().tween_property(break_banner, "offset_bottom", 0.0, 0.26).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_banner_tween.parallel().tween_property(break_banner, "modulate:a", 1.0, 0.2)


func update_break_countdown(seconds_left: float) -> void:
	_break_time_smooth = maxf(seconds_left, 0.0)
	var whole_sec: int = maxi(ceili(seconds_left), 0)
	break_label.text = "NEXT WAVE IN  %02ds" % whole_sec

	if whole_sec <= 3 and whole_sec > 0:
		var urgent_accent: Color = Color(1.0, 0.45, 0.18, 1.0)
		banner_left_rail.color = urgent_accent
		banner_right_rail.color = urgent_accent
		banner_eyebrow.add_theme_color_override("font_color", Color(1.0, 0.72, 0.34, 1.0))
		banner_eyebrow.text = "// HOSTILES INBOUND  •  PREPARE FOR DEPLOYMENT"
		if _banner_bar_fill_style != null:
			_banner_bar_fill_style.bg_color = urgent_accent
		_play_banner_tick_pulse()


func hide_break_countdown() -> void:
	_is_in_break_banner = false
	if _banner_tween != null and _banner_tween.is_valid():
		_banner_tween.kill()
	if _banner_tick_tween != null and _banner_tick_tween.is_valid():
		_banner_tick_tween.kill()
	if _banner_bar_tween != null and _banner_bar_tween.is_valid():
		_banner_bar_tween.kill()
	break_banner.visible = false
	break_banner.modulate.a = 1.0
	break_banner.offset_top = 0.0
	break_banner.offset_bottom = 0.0


func show_terrain_banner(wave_number: int, terrain_name: String) -> void:
	terrain_label.text = terrain_name.to_upper()
	_is_in_break_banner = false

	if _banner_tween != null and _banner_tween.is_valid():
		_banner_tween.kill()
	if _banner_tick_tween != null and _banner_tick_tween.is_valid():
		_banner_tick_tween.kill()
	if _banner_bar_tween != null and _banner_bar_tween.is_valid():
		_banner_bar_tween.kill()

	var wave_badge_text: String = (
		"ENDLESS  •  WAVE %02d" % wave_number
		if _is_endless
		else "WAVE %02d / %02d" % [wave_number, _total_waves]
	)
	_style_banner(
		Color(0.98, 0.36, 0.18, 1.0),
		"// SECTOR TERRAIN ACTIVE  •  ELIMINATE ALL HOSTILES",
		wave_badge_text,
		Color(0.32, 0.12, 0.08, 0.94),
		Color(1.0, 0.56, 0.24, 0.92),
		Color(1.0, 0.92, 0.82, 1.0)
	)
	break_label.text = terrain_name.to_upper()
	banner_progress_bar.value = 1.0

	break_banner.visible = true
	break_banner.modulate.a = 0.0
	break_banner.offset_top = -32.0
	break_banner.offset_bottom = -32.0

	_banner_bar_tween = create_tween()
	_banner_bar_tween.tween_property(banner_progress_bar, "value", 0.0, 2.55)

	_banner_tween = create_tween()
	_banner_tween.tween_property(break_banner, "offset_top", 0.0, 0.28).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_banner_tween.parallel().tween_property(break_banner, "offset_bottom", 0.0, 0.28).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_banner_tween.parallel().tween_property(break_banner, "modulate:a", 1.0, 0.22)
	_banner_tween.tween_interval(2.3)
	_banner_tween.tween_property(break_banner, "offset_top", -22.0, 0.35).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	_banner_tween.parallel().tween_property(break_banner, "offset_bottom", -22.0, 0.35).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	_banner_tween.parallel().tween_property(break_banner, "modulate:a", 0.0, 0.35)
	_banner_tween.tween_callback(func() -> void:
		break_banner.visible = false
		break_banner.modulate.a = 1.0
		break_banner.offset_top = 0.0
		break_banner.offset_bottom = 0.0
	)


func show_controls_hint(hint_text: String, hold_seconds: float = 7.0) -> void:
	if _controls_hint_panel == null or _controls_hint_label == null:
		return
	if _controls_hint_tween != null and _controls_hint_tween.is_valid():
		_controls_hint_tween.kill()

	_controls_hint_label.text = hint_text
	_controls_hint_panel.visible = true
	_controls_hint_panel.modulate.a = 0.0
	_controls_hint_panel.offset_top = -34.0
	_controls_hint_panel.offset_bottom = 14.0

	_controls_hint_tween = create_tween()
	_controls_hint_tween.tween_property(_controls_hint_panel, "offset_top", -54.0, 0.28).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_controls_hint_tween.parallel().tween_property(_controls_hint_panel, "offset_bottom", -6.0, 0.28).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_controls_hint_tween.parallel().tween_property(_controls_hint_panel, "modulate:a", 1.0, 0.22)
	_controls_hint_tween.tween_interval(hold_seconds)
	_controls_hint_tween.tween_property(_controls_hint_panel, "modulate:a", 0.0, 0.5)
	_controls_hint_tween.tween_callback(func() -> void: _controls_hint_panel.visible = false)


func _build_health_bar_segments() -> void:
	for child: Node in health_segments.get_children():
		child.queue_free()
	for i: int in range(10):
		var spacer: Control = Control.new()
		spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
		health_segments.add_child(spacer)
		if i < 9:
			var notch: ColorRect = ColorRect.new()
			notch.custom_minimum_size = Vector2(2.0, 0.0)
			notch.color = Color(0.03, 0.045, 0.068, 0.92)
			notch.mouse_filter = Control.MOUSE_FILTER_IGNORE
			health_segments.add_child(notch)


func _build_ammo_pips() -> void:
	for child: Node in ammo_pips_box.get_children():
		child.queue_free()
	_ammo_pips.clear()
	for _i: int in range(magazine_pip_count):
		var pip: ColorRect = ColorRect.new()
		pip.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		pip.size_flags_vertical = Control.SIZE_EXPAND_FILL
		pip.color = Color(0.24, 0.9, 1.0, 0.95)
		pip.mouse_filter = Control.MOUSE_FILTER_IGNORE
		ammo_pips_box.add_child(pip)
		_ammo_pips.append(pip)


func _refresh_ammo_pips(active_color: Color) -> void:
	var spent_color: Color = Color(0.14, 0.19, 0.26, 0.65)
	for i: int in range(_ammo_pips.size()):
		var pip: ColorRect = _ammo_pips[i]
		if is_instance_valid(pip):
			pip.color = active_color if i < _last_current_ammo else spent_color


func _style_banner(
	accent: Color,
	eyebrow_text: String,
	badge_text: String,
	badge_bg: Color,
	badge_border: Color,
	badge_font: Color
) -> void:
	banner_left_rail.color = accent
	banner_right_rail.color = accent
	banner_eyebrow.text = eyebrow_text
	banner_eyebrow.add_theme_color_override("font_color", accent.lerp(Color.WHITE, 0.25))
	banner_badge_label.text = badge_text
	banner_badge_label.add_theme_color_override("font_color", badge_font)
	if _banner_bar_fill_style != null:
		_banner_bar_fill_style.bg_color = accent
	if _banner_badge_style != null:
		_banner_badge_style.bg_color = badge_bg
		_banner_badge_style.border_color = badge_border


func _play_banner_tick_pulse() -> void:
	if _banner_tick_tween != null and _banner_tick_tween.is_valid():
		_banner_tick_tween.kill()
	break_banner.offset_top = 0.0
	break_banner.offset_bottom = 0.0
	_banner_tick_tween = create_tween()
	_banner_tick_tween.tween_property(break_banner, "offset_top", 5.0, 0.06).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_banner_tick_tween.parallel().tween_property(break_banner, "offset_bottom", 5.0, 0.06).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_banner_tick_tween.tween_property(break_banner, "offset_top", 0.0, 0.14).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	_banner_tick_tween.parallel().tween_property(break_banner, "offset_bottom", 0.0, 0.14).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)


func _create_controls_hint_banner() -> void:
	_controls_hint_panel = PanelContainer.new()
	_controls_hint_panel.name = "FirstRunControlsHint"
	_controls_hint_panel.visible = false
	_controls_hint_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_controls_hint_panel.theme_type_variation = &"BannerPanel"
	_controls_hint_panel.anchor_left = 0.5
	_controls_hint_panel.anchor_right = 0.5
	_controls_hint_panel.anchor_top = 1.0
	_controls_hint_panel.anchor_bottom = 1.0
	_controls_hint_panel.offset_left = -315.0
	_controls_hint_panel.offset_right = 315.0
	_controls_hint_panel.offset_top = -54.0
	_controls_hint_panel.offset_bottom = -6.0

	var row: HBoxContainer = HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", 0)

	var rail: ColorRect = ColorRect.new()
	rail.custom_minimum_size = Vector2(4.0, 0.0)
	rail.color = Color(0.2, 0.88, 1.0, 1.0)
	rail.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(rail)

	var margin: MarginContainer = MarginContainer.new()
	margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_theme_constant_override("margin_left", 14)
	margin.add_theme_constant_override("margin_right", 14)
	margin.add_theme_constant_override("margin_top", 6)
	margin.add_theme_constant_override("margin_bottom", 6)

	var inner: VBoxContainer = VBoxContainer.new()
	inner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	inner.add_theme_constant_override("separation", 1)

	var eyebrow: Label = Label.new()
	eyebrow.text = "// FIELD CONTROLS"
	eyebrow.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	eyebrow.add_theme_font_size_override("font_size", 9)
	eyebrow.add_theme_color_override("font_color", Color(0.24, 0.9, 1.0, 0.95))
	inner.add_child(eyebrow)

	_controls_hint_label = Label.new()
	_controls_hint_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_controls_hint_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_controls_hint_label.add_theme_font_size_override("font_size", 12)
	_controls_hint_label.add_theme_color_override("font_color", Color(0.95, 0.97, 1.0, 1.0))
	inner.add_child(_controls_hint_label)

	margin.add_child(inner)
	row.add_child(margin)
	_controls_hint_panel.add_child(row)
	safe_area_frame.add_child(_controls_hint_panel)


func _create_perf_overlay() -> void:
	_perf_panel = PanelContainer.new()
	_perf_panel.name = "PerfOverlay"
	_perf_panel.visible = false
	_perf_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_perf_panel.anchor_left = 0.0
	_perf_panel.anchor_top = 0.0
	_perf_panel.offset_left = 20.0
	_perf_panel.offset_top = 74.0
	_perf_panel.offset_right = 248.0
	_perf_panel.offset_bottom = 148.0

	var margin: MarginContainer = MarginContainer.new()
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_theme_constant_override("margin_left", 8)
	margin.add_theme_constant_override("margin_right", 8)
	margin.add_theme_constant_override("margin_top", 5)
	margin.add_theme_constant_override("margin_bottom", 5)

	_perf_label = Label.new()
	_perf_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_perf_label.add_theme_font_size_override("font_size", 11)
	_perf_label.add_theme_color_override("font_color", Color(0.74, 0.96, 0.84, 1.0))
	margin.add_child(_perf_label)
	_perf_panel.add_child(margin)
	root_control.add_child(_perf_panel)


func _refresh_perf_overlay() -> void:
	if _perf_label == null:
		return
	var fps: float = Performance.get_monitor(Performance.TIME_FPS)
	var frame_ms: float = Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0
	var draws: int = int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
	var tris: int = int(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME))
	var nodes: int = int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT))
	var mem_mb: float = Performance.get_monitor(Performance.MEMORY_STATIC) / 1048576.0
	_perf_label.text = "FPS: %.0f  (%.1f ms)\nDraws: %d  |  Prims: %d\nNodes: %d  |  Mem: %.1f MB" % [
		fps,
		frame_ms,
		draws,
		tris,
		nodes,
		mem_mb,
	]


func _update_safe_area() -> void:
	if safe_area_frame == null or get_viewport() == null:
		return
	var view_size: Vector2 = get_viewport().get_visible_rect().size
	var usable_w: float = minf(view_size.x - safe_margin.x * 2.0, max_safe_width)
	var side_pad: float = maxf((view_size.x - usable_w) * 0.5, safe_margin.x)
	safe_area_frame.offset_left = side_pad
	safe_area_frame.offset_right = -side_pad
	safe_area_frame.offset_top = safe_margin.y
	safe_area_frame.offset_bottom = -safe_margin.y


func _update_damage_dir_angle() -> void:
	if not _has_damage_source or _player == null or not is_instance_valid(_player):
		return
	var to_source: Vector3 = _last_damage_source - _player.global_position
	to_source.y = 0.0
	if to_source.length_squared() < 0.001:
		return
	to_source = to_source.normalized()

	var forward: Vector3 = -_player.global_transform.basis.z
	forward.y = 0.0
	forward = forward.normalized() if forward.length_squared() > 0.001 else Vector3.FORWARD

	var right: Vector3 = _player.global_transform.basis.x
	right.y = 0.0
	right = right.normalized() if right.length_squared() > 0.001 else Vector3.RIGHT

	var local_x: float = to_source.dot(right)
	var local_y: float = to_source.dot(forward)
	damage_dir_pivot.rotation = atan2(local_x, local_y)


func _spawn_score_popup(points: int) -> void:
	var accent: Color = Color(1.0, 0.78, 0.28, 1.0)
	var label_text: String = "+%d" % points
	if points == 150:
		label_text = "+150  RUNNER"
		accent = Color(0.24, 0.92, 1.0, 1.0)
	elif points == 100:
		label_text = "+100  GRUNT"
		accent = Color(1.0, 0.56, 0.24, 1.0)

	var pill: PanelContainer = PanelContainer.new()
	pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = Color(0.04, 0.06, 0.09, 0.84)
	style.border_width_left = 3
	style.border_width_top = 1
	style.border_width_right = 1
	style.border_width_bottom = 1
	style.border_color = accent
	style.content_margin_left = 9.0
	style.content_margin_right = 9.0
	style.content_margin_top = 2.0
	style.content_margin_bottom = 2.0
	style.corner_radius_top_left = 2
	style.corner_radius_top_right = 2
	style.corner_radius_bottom_left = 2
	style.corner_radius_bottom_right = 2
	pill.add_theme_stylebox_override("panel", style)

	var popup: Label = Label.new()
	popup.text = label_text
	popup.add_theme_color_override("font_color", accent.lerp(Color.WHITE, 0.25))
	popup.add_theme_font_size_override("font_size", 13)
	popup.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	popup.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pill.add_child(popup)

	pill.anchor_left = 0.2
	pill.anchor_right = 1.0
	pill.anchor_top = 0.0
	pill.anchor_bottom = 0.0
	pill.offset_left = 0.0
	pill.offset_right = 0.0
	pill.offset_top = 10.0
	pill.offset_bottom = 32.0
	score_popup_layer.add_child(pill)

	var tw: Tween = create_tween()
	tw.tween_property(pill, "offset_top", -18.0, 0.85).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_property(pill, "offset_bottom", 4.0, 0.85).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_property(pill, "modulate:a", 0.0, 0.85).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.tween_callback(pill.queue_free)


func _clear_score_popups() -> void:
	for child: Node in score_popup_layer.get_children():
		child.queue_free()


func _play_health_card_jolt() -> void:
	if _health_nudge_tween != null and _health_nudge_tween.is_valid():
		_health_nudge_tween.kill()
	health_card.offset_left = 0.0
	health_card.offset_right = 0.0
	_health_nudge_tween = create_tween()
	_health_nudge_tween.tween_property(health_card, "offset_left", -7.0, 0.04)
	_health_nudge_tween.parallel().tween_property(health_card, "offset_right", -7.0, 0.04)
	_health_nudge_tween.tween_property(health_card, "offset_left", 5.0, 0.05)
	_health_nudge_tween.parallel().tween_property(health_card, "offset_right", 5.0, 0.05)
	_health_nudge_tween.tween_property(health_card, "offset_left", 0.0, 0.08)
	_health_nudge_tween.parallel().tween_property(health_card, "offset_right", 0.0, 0.08)


func _play_ammo_pop() -> void:
	if _ammo_nudge_tween != null and _ammo_nudge_tween.is_valid():
		_ammo_nudge_tween.kill()
	ammo_card.offset_top = 0.0
	ammo_card.offset_bottom = 0.0
	_ammo_nudge_tween = create_tween()
	_ammo_nudge_tween.tween_property(ammo_card, "offset_top", -6.0, 0.07).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_ammo_nudge_tween.parallel().tween_property(ammo_card, "offset_bottom", -6.0, 0.07).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_ammo_nudge_tween.tween_property(ammo_card, "offset_top", 0.0, 0.12).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	_ammo_nudge_tween.parallel().tween_property(ammo_card, "offset_bottom", 0.0, 0.12).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)


func _play_score_pop() -> void:
	if _score_nudge_tween != null and _score_nudge_tween.is_valid():
		_score_nudge_tween.kill()
	score_card.offset_top = 0.0
	score_card.offset_bottom = 0.0
	_score_nudge_tween = create_tween()
	_score_nudge_tween.tween_property(score_card, "offset_top", -5.0, 0.06).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_score_nudge_tween.parallel().tween_property(score_card, "offset_bottom", -5.0, 0.06).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_score_nudge_tween.tween_property(score_card, "offset_top", 0.0, 0.11).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	_score_nudge_tween.parallel().tween_property(score_card, "offset_bottom", 0.0, 0.11).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)


func _play_marker_flash(tint: Color, start_scale: float, end_scale: float, duration: float) -> void:
	if _hit_marker_tween != null and _hit_marker_tween.is_valid():
		_hit_marker_tween.kill()

	hit_marker_control.modulate = tint
	hit_marker_control.scale = Vector2.ONE * start_scale
	_hit_marker_tween = create_tween()
	_hit_marker_tween.tween_property(hit_marker_control, "modulate:a", 0.0, duration).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_hit_marker_tween.parallel().tween_property(hit_marker_control, "scale", Vector2.ONE * end_scale, duration).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)


func _refresh_ammo_status() -> void:
	var accent: Color = Color(0.2, 0.88, 1.0, 1.0)
	if _is_reloading:
		accent = Color(1.0, 0.8, 0.25, 1.0)
		ammo_title.text = "RELOAD..."
		ammo_title.add_theme_color_override("font_color", accent)
		ammo_label.modulate = Color(1.0, 0.92, 0.7, 1.0)
	elif _last_current_ammo == 0 and _last_reserve_ammo == 0:
		accent = Color(1.0, 0.28, 0.24, 1.0)
		ammo_title.text = "EMPTY"
		ammo_title.add_theme_color_override("font_color", accent)
		ammo_label.modulate = accent
	elif _last_current_ammo == 0:
		accent = Color(1.0, 0.52, 0.18, 1.0)
		ammo_title.text = "RELOAD [R]"
		ammo_title.add_theme_color_override("font_color", accent)
		ammo_label.modulate = Color(1.0, 0.65, 0.26, 1.0)
	elif _last_current_ammo <= low_ammo_threshold:
		accent = Color(1.0, 0.78, 0.26, 1.0)
		ammo_title.text = "LOW AMMO"
		ammo_title.add_theme_color_override("font_color", accent)
		ammo_label.modulate = Color(1.0, 0.88, 0.52, 1.0)
	else:
		ammo_title.text = "AMMO"
		ammo_title.add_theme_color_override("font_color", Color(0.56, 0.78, 0.94, 0.95))
		ammo_label.modulate = Color.WHITE

	ammo_rail.color = accent
	_refresh_ammo_pips(accent)


func _play_damage_flash() -> void:
	if _damage_flash_tween != null and _damage_flash_tween.is_valid():
		_damage_flash_tween.kill()

	damage_flash.modulate.a = damage_flash_alpha
	_damage_flash_tween = create_tween()
	_damage_flash_tween.tween_property(damage_flash, "modulate:a", 0.0, damage_flash_duration).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)


func _update_health_bar_color(current_health: int, max_health: int) -> void:
	var ratio: float = float(current_health) / float(maxi(max_health, 1))
	var col: Color
	if ratio > 0.5:
		col = Color(0.2, 0.88, 0.48, 1.0)
	elif ratio > 0.3:
		col = Color(0.96, 0.68, 0.16, 1.0)
	else:
		col = Color(0.95, 0.2, 0.18, 1.0)

	if _health_fill_style != null:
		_health_fill_style.bg_color = col
	health_rail.color = col
	health_cross_h.color = col
	health_cross_v.color = col


func _kill_all_tweens() -> void:
	var tweens: Array[Tween] = [
		_hit_marker_tween,
		_damage_flash_tween,
		_banner_tween,
		_banner_tick_tween,
		_banner_bar_tween,
		_reload_bar_tween,
		_health_nudge_tween,
		_ammo_nudge_tween,
		_score_nudge_tween,
		_crosshair_tween,
		_controls_hint_tween,
	]
	for tw: Tween in tweens:
		if tw != null and tw.is_valid():
			tw.kill()


func _reset_card_offsets() -> void:
	for card: PanelContainer in [health_card, ammo_card, score_card, break_banner]:
		card.offset_left = 0.0
		card.offset_top = 0.0
		card.offset_right = 0.0
		card.offset_bottom = 0.0


func _reset_crosshair_offsets() -> void:
	crosshair_top.offset_top = -13.0
	crosshair_top.offset_bottom = -5.0
	crosshair_bottom.offset_top = 5.0
	crosshair_bottom.offset_bottom = 13.0
	crosshair_left.offset_left = -13.0
	crosshair_left.offset_right = -5.0
	crosshair_right.offset_left = 5.0
	crosshair_right.offset_right = 13.0
