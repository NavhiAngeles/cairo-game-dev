class_name Menus
extends CanvasLayer

signal play_requested(game_mode: GameManager.GameMode)
signal pause_requested
signal resume_requested
signal restart_requested
signal main_menu_requested
signal quit_requested
signal mouse_sensitivity_changed(new_sensitivity: float)
signal fov_changed(new_fov: float)
signal master_volume_changed(linear_volume: float)
signal sfx_volume_changed(linear_volume: float)
signal music_volume_changed(linear_volume: float)
signal fullscreen_toggled(enabled: bool)
signal screen_shake_toggled(enabled: bool)
signal head_bob_toggled(enabled: bool)
signal quality_preset_changed(preset_index: int)
signal keybind_changed(action: String, event: InputEvent)
signal keybinds_reset_requested

const ACTION_DISPLAY_NAMES: Dictionary = {
	"move_forward": "Move Forward",
	"move_back": "Move Back",
	"move_left": "Move Left",
	"move_right": "Move Right",
	"jump": "Jump",
	"sprint": "Sprint",
	"crouch": "Crouch",
	"fire": "Fire Weapon",
	"reload": "Reload",
}

var _settings_return_state: GameManager.GameState = GameManager.GameState.MENU
var _selected_mode: GameManager.GameMode = GameManager.GameMode.NORMAL
var _rebinding_action: String = ""
var _rebind_buttons: Dictionary = {}
var _drawer_tween: Tween = null

@onready var root_control: Control = $Root
@onready var backdrop: ColorRect = $Root/Backdrop
@onready var landing_scrim: TextureRect = $Root/LandingScrim
@onready var main_menu_panel: Control = $Root/MainMenuPanel
@onready var pause_menu_panel: PanelContainer = $Root/CenterContainer/PauseMenuPanel
@onready var victory_panel: PanelContainer = $Root/CenterContainer/VictoryPanel
@onready var game_over_panel: PanelContainer = $Root/CenterContainer/GameOverPanel
@onready var settings_panel: PanelContainer = $Root/CenterContainer/SettingsPanel

# Asymmetric Landing Page (Left Command Rail + Right Intel Drawer)
@onready var top_best_label: Label = $Root/MainMenuPanel/TopStatusStrip/TopBestLabel
@onready var subtitle_label: Label = $Root/MainMenuPanel/LeftRail/SubtitleLabel
@onready var normal_mode_button: Button = $Root/MainMenuPanel/LeftRail/ModeRow/NormalModeButton
@onready var endless_mode_button: Button = $Root/MainMenuPanel/LeftRail/ModeRow/EndlessModeButton
@onready var mini_career_label: Label = $Root/MainMenuPanel/LeftRail/MiniCareerBar/MiniCareerLabel
@onready var play_button: Button = $Root/MainMenuPanel/LeftRail/PlayButton
@onready var how_to_play_tab: Button = $Root/MainMenuPanel/LeftRail/HowToPlayTab
@onready var controls_tab: Button = $Root/MainMenuPanel/LeftRail/ControlsTab
@onready var records_tab: Button = $Root/MainMenuPanel/LeftRail/RecordsTab
@onready var main_settings_button: Button = $Root/MainMenuPanel/LeftRail/SettingsButton
@onready var quit_button: Button = $Root/MainMenuPanel/LeftRail/QuitButton

@onready var intel_drawer: PanelContainer = $Root/MainMenuPanel/RightDrawerAnchor/IntelDrawer
@onready var drawer_title: Label = $Root/MainMenuPanel/RightDrawerAnchor/IntelDrawer/VBox/DrawerHeaderRow/DrawerTitle
@onready var how_to_play_content: VBoxContainer = $Root/MainMenuPanel/RightDrawerAnchor/IntelDrawer/VBox/HowToPlayContent
@onready var briefing_rule_line3: Label = $Root/MainMenuPanel/RightDrawerAnchor/IntelDrawer/VBox/HowToPlayContent/CombatRulesCard/VBox/Line3
@onready var controls_content: VBoxContainer = $Root/MainMenuPanel/RightDrawerAnchor/IntelDrawer/VBox/ControlsContent
@onready var controls_grid: GridContainer = $Root/MainMenuPanel/RightDrawerAnchor/IntelDrawer/VBox/ControlsContent/ControlsGrid
@onready var records_content: VBoxContainer = $Root/MainMenuPanel/RightDrawerAnchor/IntelDrawer/VBox/RecordsContent
@onready var records_grid: GridContainer = $Root/MainMenuPanel/RightDrawerAnchor/IntelDrawer/VBox/RecordsContent/RecordsGrid

# Pause
@onready var resume_button: Button = $Root/CenterContainer/PauseMenuPanel/VBox/ResumeButton
@onready var pause_restart_button: Button = $Root/CenterContainer/PauseMenuPanel/VBox/RestartButton
@onready var pause_settings_button: Button = $Root/CenterContainer/PauseMenuPanel/VBox/SettingsButton
@onready var pause_menu_button: Button = $Root/CenterContainer/PauseMenuPanel/VBox/MainMenuButton

# Victory
@onready var victory_new_best: Label = $Root/CenterContainer/VictoryPanel/VBox/NewBestLabel
@onready var victory_stats_grid: GridContainer = $Root/CenterContainer/VictoryPanel/VBox/StatsGrid
@onready var victory_best_label: Label = $Root/CenterContainer/VictoryPanel/VBox/BestPill/BestLabel
@onready var victory_restart_button: Button = $Root/CenterContainer/VictoryPanel/VBox/PlayAgainButton
@onready var victory_menu_button: Button = $Root/CenterContainer/VictoryPanel/VBox/MainMenuButton

# Game Over
@onready var game_over_new_best: Label = $Root/CenterContainer/GameOverPanel/VBox/NewBestLabel
@onready var game_over_stats_grid: GridContainer = $Root/CenterContainer/GameOverPanel/VBox/StatsGrid
@onready var game_over_best_label: Label = $Root/CenterContainer/GameOverPanel/VBox/BestPill/BestLabel
@onready var game_over_retry_button: Button = $Root/CenterContainer/GameOverPanel/VBox/RetryButton
@onready var game_over_menu_button: Button = $Root/CenterContainer/GameOverPanel/VBox/MainMenuButton

# Settings
@onready var general_tab: Button = $Root/CenterContainer/SettingsPanel/VBox/SettingsTabs/GeneralTab
@onready var keybinds_tab: Button = $Root/CenterContainer/SettingsPanel/VBox/SettingsTabs/KeybindsTab
@onready var general_scroll: ScrollContainer = $Root/CenterContainer/SettingsPanel/VBox/GeneralScroll
@onready var keybinds_scroll: ScrollContainer = $Root/CenterContainer/SettingsPanel/VBox/KeybindsScroll
@onready var keybind_prompt: Label = $Root/CenterContainer/SettingsPanel/VBox/KeybindsScroll/KeybindsVBox/KeybindPrompt
@onready var keybind_rows: VBoxContainer = $Root/CenterContainer/SettingsPanel/VBox/KeybindsScroll/KeybindsVBox/KeybindRows
@onready var reset_keys_button: Button = $Root/CenterContainer/SettingsPanel/VBox/KeybindsScroll/KeybindsVBox/ResetKeysButton

@onready var sensitivity_value_label: Label = $Root/CenterContainer/SettingsPanel/VBox/GeneralScroll/GeneralVBox/SensitivityHeader/SensitivityValue
@onready var sensitivity_slider: HSlider = $Root/CenterContainer/SettingsPanel/VBox/GeneralScroll/GeneralVBox/SensitivitySlider
@onready var fov_value_label: Label = $Root/CenterContainer/SettingsPanel/VBox/GeneralScroll/GeneralVBox/FovHeader/FovValue
@onready var fov_slider: HSlider = $Root/CenterContainer/SettingsPanel/VBox/GeneralScroll/GeneralVBox/FovSlider
@onready var volume_value_label: Label = $Root/CenterContainer/SettingsPanel/VBox/GeneralScroll/GeneralVBox/VolumeHeader/VolumeValue
@onready var volume_slider: HSlider = $Root/CenterContainer/SettingsPanel/VBox/GeneralScroll/GeneralVBox/VolumeSlider
@onready var sfx_value_label: Label = $Root/CenterContainer/SettingsPanel/VBox/GeneralScroll/GeneralVBox/SfxHeader/SfxValue
@onready var sfx_slider: HSlider = $Root/CenterContainer/SettingsPanel/VBox/GeneralScroll/GeneralVBox/SfxSlider
@onready var music_value_label: Label = $Root/CenterContainer/SettingsPanel/VBox/GeneralScroll/GeneralVBox/MusicHeader/MusicValue
@onready var music_slider: HSlider = $Root/CenterContainer/SettingsPanel/VBox/GeneralScroll/GeneralVBox/MusicSlider
@onready var fullscreen_toggle: CheckButton = $Root/CenterContainer/SettingsPanel/VBox/GeneralScroll/GeneralVBox/FullscreenRow/FullscreenToggle
@onready var screen_shake_toggle: CheckButton = $Root/CenterContainer/SettingsPanel/VBox/GeneralScroll/GeneralVBox/ScreenShakeRow/ScreenShakeToggle
@onready var head_bob_toggle: CheckButton = $Root/CenterContainer/SettingsPanel/VBox/GeneralScroll/GeneralVBox/HeadBobRow/HeadBobToggle
@onready var quality_option: OptionButton = $Root/CenterContainer/SettingsPanel/VBox/GeneralScroll/GeneralVBox/QualityRow/QualityOption
@onready var settings_back_button: Button = $Root/CenterContainer/SettingsPanel/VBox/BackButton


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS

	play_button.pressed.connect(func() -> void: play_requested.emit(_selected_mode))
	normal_mode_button.pressed.connect(func() -> void: _select_game_mode(GameManager.GameMode.NORMAL))
	endless_mode_button.pressed.connect(func() -> void: _select_game_mode(GameManager.GameMode.ENDLESS))
	main_settings_button.pressed.connect(_open_settings)
	quit_button.pressed.connect(func() -> void: quit_requested.emit())
	if OS.has_feature("web"):
		quit_button.visible = false

	how_to_play_tab.pressed.connect(func() -> void: _select_landing_tab(0))
	controls_tab.pressed.connect(func() -> void: _select_landing_tab(1))
	records_tab.pressed.connect(func() -> void: _select_landing_tab(2))

	resume_button.pressed.connect(func() -> void: resume_requested.emit())
	pause_restart_button.pressed.connect(func() -> void: restart_requested.emit())
	pause_settings_button.pressed.connect(_open_settings)
	pause_menu_button.pressed.connect(func() -> void: main_menu_requested.emit())

	victory_restart_button.pressed.connect(func() -> void: restart_requested.emit())
	victory_menu_button.pressed.connect(func() -> void: main_menu_requested.emit())

	game_over_retry_button.pressed.connect(func() -> void: restart_requested.emit())
	game_over_menu_button.pressed.connect(func() -> void: main_menu_requested.emit())

	general_tab.pressed.connect(func() -> void: _select_settings_tab(0))
	keybinds_tab.pressed.connect(func() -> void: _select_settings_tab(1))
	reset_keys_button.pressed.connect(func() -> void:
		_cancel_rebind()
		keybinds_reset_requested.emit()
	)

	sensitivity_slider.value_changed.connect(_on_sensitivity_slider_changed)
	fov_slider.value_changed.connect(_on_fov_slider_changed)
	volume_slider.value_changed.connect(_on_volume_slider_changed)
	sfx_slider.value_changed.connect(_on_sfx_slider_changed)
	music_slider.value_changed.connect(_on_music_slider_changed)
	fullscreen_toggle.toggled.connect(_on_fullscreen_toggled)
	screen_shake_toggle.toggled.connect(_on_screen_shake_toggled)
	head_bob_toggle.toggled.connect(_on_head_bob_toggled)
	quality_option.item_selected.connect(_on_quality_selected)
	settings_back_button.pressed.connect(_close_settings)

	_build_keybind_rows()
	refresh_controls_display()
	_select_game_mode(GameManager.GameMode.NORMAL)
	_select_landing_tab(0, false)
	_select_settings_tab(0)
	sync_to_game_state(GameManager.game_state)


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		if GameManager.game_state == GameManager.GameState.PLAYING:
			pause_requested.emit()


func _input(event: InputEvent) -> void:
	if _rebinding_action.is_empty():
		return

	if event is InputEventKey:
		var k: InputEventKey = event as InputEventKey
		if not k.pressed or k.echo:
			return
		get_viewport().set_input_as_handled()
		if k.keycode == KEY_ESCAPE or k.physical_keycode == KEY_ESCAPE:
			_cancel_rebind()
			return
		var clean_key: InputEventKey = InputEventKey.new()
		clean_key.physical_keycode = k.physical_keycode if k.physical_keycode != KEY_NONE else k.keycode
		var target_action: String = _rebinding_action
		_rebinding_action = ""
		keybind_changed.emit(target_action, clean_key)
		keybind_prompt.text = "Bound %s to %s!" % [ACTION_DISPLAY_NAMES.get(target_action, target_action), SaveData.get_action_key_label(target_action)]
		refresh_controls_display()
		return

	if event is InputEventMouseButton:
		var mb: InputEventMouseButton = event as InputEventMouseButton
		if not mb.pressed:
			return
		get_viewport().set_input_as_handled()
		var clean_mb: InputEventMouseButton = InputEventMouseButton.new()
		clean_mb.button_index = mb.button_index
		var target_action: String = _rebinding_action
		_rebinding_action = ""
		keybind_changed.emit(target_action, clean_mb)
		keybind_prompt.text = "Bound %s to %s!" % [ACTION_DISPLAY_NAMES.get(target_action, target_action), SaveData.get_action_key_label(target_action)]
		refresh_controls_display()


func _unhandled_input(event: InputEvent) -> void:
	if not _rebinding_action.is_empty():
		return
	if not event.is_action_pressed("pause"):
		return

	match GameManager.game_state:
		GameManager.GameState.PLAYING:
			pause_requested.emit()
			get_viewport().set_input_as_handled()
		GameManager.GameState.PAUSED:
			if settings_panel.visible:
				_close_settings()
			else:
				resume_requested.emit()
			get_viewport().set_input_as_handled()
		GameManager.GameState.MENU:
			if settings_panel.visible:
				_close_settings()
				get_viewport().set_input_as_handled()


func initialize_settings(save_data: SaveData) -> void:
	sensitivity_slider.set_value_no_signal(clampf(save_data.mouse_sensitivity, sensitivity_slider.min_value, sensitivity_slider.max_value))
	fov_slider.set_value_no_signal(clampf(save_data.fov, fov_slider.min_value, fov_slider.max_value))
	volume_slider.set_value_no_signal(clampf(save_data.master_volume, 0.0, 1.0))
	sfx_slider.set_value_no_signal(clampf(save_data.sfx_volume, 0.0, 1.0))
	music_slider.set_value_no_signal(clampf(save_data.music_volume, 0.0, 1.0))
	fullscreen_toggle.set_pressed_no_signal(save_data.fullscreen)
	screen_shake_toggle.set_pressed_no_signal(save_data.screen_shake)
	head_bob_toggle.set_pressed_no_signal(save_data.head_bob)
	if quality_option.item_count > 0:
		quality_option.select(clampi(save_data.quality_preset, 0, quality_option.item_count - 1))

	_update_sensitivity_label(sensitivity_slider.value)
	_update_fov_label(fov_slider.value)
	_update_volume_label(volume_value_label, volume_slider.value)
	_update_volume_label(sfx_value_label, sfx_slider.value)
	_update_volume_label(music_value_label, music_slider.value)
	_update_toggle_text(fullscreen_toggle, fullscreen_toggle.button_pressed)
	_update_toggle_text(screen_shake_toggle, screen_shake_toggle.button_pressed)
	_update_toggle_text(head_bob_toggle, head_bob_toggle.button_pressed)

	refresh_controls_display()
	refresh_records_display(save_data)


func refresh_records_display(save_data: SaveData) -> void:
	top_best_label.text = "HIGH SCORE: %d" % save_data.best_score
	mini_career_label.text = "NORMAL: %d/%d  •  ENDLESS: W-%d  •  WINS: %d" % [
		save_data.highest_wave,
		WaveSpawner.NORMAL_TOTAL_WAVES,
		save_data.endless_best_wave,
		save_data.total_wins,
	]
	_clear_children(records_grid)
	_add_stat_card(records_grid, "BEST SCORE", "%d" % save_data.best_score, Color(1.0, 0.78, 0.3, 1.0))
	_add_stat_card(records_grid, "NORMAL BEST", "%d / %d" % [save_data.highest_wave, WaveSpawner.NORMAL_TOTAL_WAVES], Color(0.24, 0.9, 1.0, 1.0))
	_add_stat_card(records_grid, "ENDLESS WAVE", "WAVE %d" % save_data.endless_best_wave, Color(1.0, 0.56, 0.28, 1.0))
	_add_stat_card(records_grid, "ENDLESS SCORE", "%d" % save_data.endless_best_score, Color(1.0, 0.78, 0.3, 1.0))
	_add_stat_card(records_grid, "FASTEST 15W CLEAR", SaveData.format_time(save_data.fastest_win_sec), Color(0.36, 0.96, 0.56, 1.0))
	_add_stat_card(records_grid, "BEST ACCURACY", "%.1f%%" % save_data.best_accuracy, Color(0.88, 0.92, 0.98, 1.0))


func refresh_controls_display() -> void:
	_clear_children(controls_grid)
	for action: String in SaveData.REBINDABLE_ACTIONS:
		var title: String = str(ACTION_DISPLAY_NAMES.get(action, action))
		var key_str: String = SaveData.get_action_key_label(action)
		_add_control_pill(controls_grid, title, key_str)
		if _rebind_buttons.has(action):
			var btn: Button = _rebind_buttons[action] as Button
			if is_instance_valid(btn):
				btn.text = key_str
	_add_control_pill(controls_grid, "Pause / Back", SaveData.get_action_key_label("pause"))


func set_end_of_run_stats(
	won: bool,
	score: int,
	wave_reached: int,
	total_waves: int,
	accuracy: float,
	run_time_sec: float,
	best_score: int,
	is_new_best: bool,
	is_endless: bool = false
) -> void:
	var target_grid: GridContainer = victory_stats_grid if won else game_over_stats_grid
	var best_lbl: Label = victory_best_label if won else game_over_best_label
	var new_best_lbl: Label = victory_new_best if won else game_over_new_best

	var wave_title: String = "ENDLESS WAVE" if is_endless else "WAVES"
	var wave_val: String = "WAVE %d (∞)" % wave_reached if is_endless else "%d / %d" % [wave_reached, total_waves]

	_clear_children(target_grid)
	_add_stat_card(target_grid, "FINAL SCORE", "%d" % score, Color(1.0, 0.78, 0.3, 1.0))
	_add_stat_card(target_grid, wave_title, wave_val, Color(0.24, 0.9, 1.0, 1.0))
	_add_stat_card(target_grid, "ACCURACY", "%.1f%%" % accuracy, Color(0.36, 0.96, 0.56, 1.0))
	_add_stat_card(target_grid, "TIME", SaveData.format_time(run_time_sec), Color(1.0, 0.56, 0.28, 1.0))

	best_lbl.text = (
		"Endless High Score: %d" % best_score
		if is_endless
		else "Saved High Score: %d" % best_score
	)
	new_best_lbl.visible = is_new_best


func sync_to_game_state(new_state: GameManager.GameState) -> void:
	_cancel_rebind()
	_hide_all_panels()

	match new_state:
		GameManager.GameState.MENU:
			root_control.visible = true
			backdrop.visible = false
			landing_scrim.visible = true
			main_menu_panel.visible = true
			play_button.grab_focus()
		GameManager.GameState.PLAYING:
			root_control.visible = false
		GameManager.GameState.PAUSED:
			root_control.visible = true
			backdrop.visible = true
			landing_scrim.visible = false
			pause_menu_panel.visible = true
			resume_button.grab_focus()
		GameManager.GameState.VICTORY:
			root_control.visible = true
			backdrop.visible = true
			landing_scrim.visible = false
			victory_panel.visible = true
			victory_restart_button.grab_focus()
		GameManager.GameState.GAME_OVER:
			root_control.visible = true
			backdrop.visible = true
			landing_scrim.visible = false
			game_over_panel.visible = true
			game_over_retry_button.grab_focus()


func _select_game_mode(mode: GameManager.GameMode) -> void:
	_selected_mode = mode
	var is_endless: bool = (mode == GameManager.GameMode.ENDLESS)
	normal_mode_button.theme_type_variation = &"" if is_endless else &"TabActiveButton"
	endless_mode_button.theme_type_variation = &"TabActiveButton" if is_endless else &""

	if is_endless:
		subtitle_label.text = "ENDLESS SURVIVAL  •  5 SHIFTING BIOMES  •  NO LIMIT"
		play_button.text = "▶   DEPLOY: ENDLESS (∞)"
		briefing_rule_line3.text = "▸  ENDLESS MODE: Infinite escalating waves with 10s ammo-refill breaks (reserve → 60) and 20% +25 HP Medkit drops. Survive as long as you can!"
	else:
		subtitle_label.text = "15 WAVES  •  5 SHIFTING BIOMES  •  ONE PISTOL"
		play_button.text = "▶   DEPLOY: NORMAL (15W)"
		briefing_rule_line3.text = "▸  NORMAL MODE: 10s wave breaks refill reserve ammo to 60. Kills have a 20% chance to drop +25 HP Medkits. Clear Wave 15 to win!"


func _select_landing_tab(index: int, animate: bool = true) -> void:
	how_to_play_content.visible = (index == 0)
	controls_content.visible = (index == 1)
	records_content.visible = (index == 2)
	how_to_play_tab.theme_type_variation = &"TabActiveButton" if index == 0 else &""
	controls_tab.theme_type_variation = &"TabActiveButton" if index == 1 else &""
	records_tab.theme_type_variation = &"TabActiveButton" if index == 2 else &""

	match index:
		0:
			drawer_title.text = "// MISSION BRIEFING"
		1:
			drawer_title.text = "// COMBAT CONTROLS"
		2:
			drawer_title.text = "// CAREER TELEMETRY"

	if animate and intel_drawer != null:
		if _drawer_tween != null and _drawer_tween.is_valid():
			_drawer_tween.kill()
		intel_drawer.offset_left = 24.0
		intel_drawer.offset_right = 24.0
		intel_drawer.modulate.a = 0.6
		_drawer_tween = create_tween()
		_drawer_tween.tween_property(intel_drawer, "offset_left", 0.0, 0.18).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		_drawer_tween.parallel().tween_property(intel_drawer, "offset_right", 0.0, 0.18).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		_drawer_tween.parallel().tween_property(intel_drawer, "modulate:a", 1.0, 0.16)


func _select_settings_tab(index: int) -> void:
	_cancel_rebind()
	general_scroll.visible = (index == 0)
	keybinds_scroll.visible = (index == 1)
	general_tab.theme_type_variation = &"TabActiveButton" if index == 0 else &""
	keybinds_tab.theme_type_variation = &"TabActiveButton" if index == 1 else &""


func _build_keybind_rows() -> void:
	_clear_children(keybind_rows)
	_rebind_buttons.clear()
	for action: String in SaveData.REBINDABLE_ACTIONS:
		var row: HBoxContainer = HBoxContainer.new()
		var lbl: Label = Label.new()
		lbl.text = str(ACTION_DISPLAY_NAMES.get(action, action))
		lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(lbl)

		var btn: Button = Button.new()
		btn.custom_minimum_size = Vector2(150.0, 34.0)
		btn.text = SaveData.get_action_key_label(action)
		btn.pressed.connect(_start_rebind.bind(action, btn))
		row.add_child(btn)

		keybind_rows.add_child(row)
		_rebind_buttons[action] = btn


func _start_rebind(action: String, btn: Button) -> void:
	_cancel_rebind()
	_rebinding_action = action
	btn.text = "Press key..."
	keybind_prompt.text = "Listening for '%s'... Press any key/mouse button (Esc cancels)." % str(ACTION_DISPLAY_NAMES.get(action, action))


func _cancel_rebind() -> void:
	if _rebinding_action.is_empty():
		return
	var prev: String = _rebinding_action
	_rebinding_action = ""
	if _rebind_buttons.has(prev):
		var btn: Button = _rebind_buttons[prev] as Button
		if is_instance_valid(btn):
			btn.text = SaveData.get_action_key_label(prev)
	keybind_prompt.text = "Click an action to rebind. Press Esc to cancel."


func _open_settings() -> void:
	_settings_return_state = GameManager.game_state
	_hide_all_panels()
	root_control.visible = true
	backdrop.visible = true
	landing_scrim.visible = false
	settings_panel.visible = true
	_select_settings_tab(0)
	settings_back_button.grab_focus()


func _close_settings() -> void:
	_cancel_rebind()
	sync_to_game_state(_settings_return_state)


func _hide_all_panels() -> void:
	main_menu_panel.visible = false
	pause_menu_panel.visible = false
	victory_panel.visible = false
	game_over_panel.visible = false
	settings_panel.visible = false


func _add_stat_card(grid: GridContainer, title: String, value_text: String, value_color: Color) -> void:
	var card: PanelContainer = PanelContainer.new()
	card.theme_type_variation = &"SubCard"
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL

	var vbox: VBoxContainer = VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 2)

	var eyebrow: Label = Label.new()
	eyebrow.text = title
	eyebrow.add_theme_font_size_override("font_size", 11)
	eyebrow.add_theme_color_override("font_color", Color(0.62, 0.74, 0.86, 1.0))

	var val: Label = Label.new()
	val.text = value_text
	val.add_theme_font_size_override("font_size", 21)
	val.add_theme_color_override("font_color", value_color)

	vbox.add_child(eyebrow)
	vbox.add_child(val)
	card.add_child(vbox)
	grid.add_child(card)


func _add_control_pill(grid: GridContainer, action_title: String, key_text: String) -> void:
	var card: PanelContainer = PanelContainer.new()
	card.theme_type_variation = &"SubCard"
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL

	var hbox: HBoxContainer = HBoxContainer.new()
	var name_lbl: Label = Label.new()
	name_lbl.text = action_title
	name_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_lbl.add_theme_font_size_override("font_size", 12)

	var key_lbl: Label = Label.new()
	key_lbl.text = "[%s]" % key_text
	key_lbl.add_theme_font_size_override("font_size", 12)
	key_lbl.add_theme_color_override("font_color", Color(0.24, 0.92, 1.0, 1.0))
	key_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT

	hbox.add_child(name_lbl)
	hbox.add_child(key_lbl)
	card.add_child(hbox)
	grid.add_child(card)


func _clear_children(node: Node) -> void:
	for child: Node in node.get_children():
		child.queue_free()


func _on_sensitivity_slider_changed(value: float) -> void:
	_update_sensitivity_label(value)
	mouse_sensitivity_changed.emit(value)


func _on_fov_slider_changed(value: float) -> void:
	_update_fov_label(value)
	fov_changed.emit(value)


func _on_volume_slider_changed(value: float) -> void:
	_update_volume_label(volume_value_label, value)
	master_volume_changed.emit(value)


func _on_sfx_slider_changed(value: float) -> void:
	_update_volume_label(sfx_value_label, value)
	sfx_volume_changed.emit(value)


func _on_music_slider_changed(value: float) -> void:
	_update_volume_label(music_value_label, value)
	music_volume_changed.emit(value)


func _on_fullscreen_toggled(toggled_on: bool) -> void:
	_update_toggle_text(fullscreen_toggle, toggled_on)
	fullscreen_toggled.emit(toggled_on)


func _on_screen_shake_toggled(toggled_on: bool) -> void:
	_update_toggle_text(screen_shake_toggle, toggled_on)
	screen_shake_toggled.emit(toggled_on)


func _on_head_bob_toggled(toggled_on: bool) -> void:
	_update_toggle_text(head_bob_toggle, toggled_on)
	head_bob_toggled.emit(toggled_on)


func _on_quality_selected(index: int) -> void:
	quality_preset_changed.emit(index)


func _update_sensitivity_label(value: float) -> void:
	sensitivity_value_label.text = "%.4f" % value


func _update_fov_label(value: float) -> void:
	fov_value_label.text = "%d°" % roundi(value)


func _update_volume_label(lbl: Label, value: float) -> void:
	lbl.text = "%d%%" % roundi(value * 100.0)


func _update_toggle_text(toggle: CheckButton, enabled: bool) -> void:
	toggle.text = "On" if enabled else "Off"
