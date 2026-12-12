class_name Menus
extends CanvasLayer

signal play_requested
signal pause_requested
signal resume_requested
signal restart_requested
signal main_menu_requested
signal quit_requested
signal mouse_sensitivity_changed(new_sensitivity: float)
signal master_volume_changed(linear_volume: float)
signal head_bob_toggled(enabled: bool)

var _settings_return_state: GameManager.GameState = GameManager.GameState.MENU

@onready var root_control: Control = $Root
@onready var backdrop: ColorRect = $Root/Backdrop
@onready var main_menu_panel: PanelContainer = $Root/CenterContainer/MainMenuPanel
@onready var pause_menu_panel: PanelContainer = $Root/CenterContainer/PauseMenuPanel
@onready var victory_panel: PanelContainer = $Root/CenterContainer/VictoryPanel
@onready var game_over_panel: PanelContainer = $Root/CenterContainer/GameOverPanel
@onready var settings_panel: PanelContainer = $Root/CenterContainer/SettingsPanel

@onready var play_button: Button = $Root/CenterContainer/MainMenuPanel/Margin/VBox/PlayButton
@onready var main_settings_button: Button = $Root/CenterContainer/MainMenuPanel/Margin/VBox/SettingsButton
@onready var quit_button: Button = $Root/CenterContainer/MainMenuPanel/Margin/VBox/QuitButton

@onready var resume_button: Button = $Root/CenterContainer/PauseMenuPanel/Margin/VBox/ResumeButton
@onready var pause_restart_button: Button = $Root/CenterContainer/PauseMenuPanel/Margin/VBox/RestartButton
@onready var pause_settings_button: Button = $Root/CenterContainer/PauseMenuPanel/Margin/VBox/SettingsButton
@onready var pause_menu_button: Button = $Root/CenterContainer/PauseMenuPanel/Margin/VBox/MainMenuButton

@onready var victory_score_label: Label = $Root/CenterContainer/VictoryPanel/Margin/VBox/ScoreLabel
@onready var victory_restart_button: Button = $Root/CenterContainer/VictoryPanel/Margin/VBox/PlayAgainButton
@onready var victory_menu_button: Button = $Root/CenterContainer/VictoryPanel/Margin/VBox/MainMenuButton

@onready var game_over_stats_label: Label = $Root/CenterContainer/GameOverPanel/Margin/VBox/StatsLabel
@onready var game_over_retry_button: Button = $Root/CenterContainer/GameOverPanel/Margin/VBox/RetryButton
@onready var game_over_menu_button: Button = $Root/CenterContainer/GameOverPanel/Margin/VBox/MainMenuButton

@onready var sensitivity_value_label: Label = $Root/CenterContainer/SettingsPanel/Margin/VBox/SensitivityHeader/SensitivityValue
@onready var sensitivity_slider: HSlider = $Root/CenterContainer/SettingsPanel/Margin/VBox/SensitivitySlider
@onready var volume_value_label: Label = $Root/CenterContainer/SettingsPanel/Margin/VBox/VolumeHeader/VolumeValue
@onready var volume_slider: HSlider = $Root/CenterContainer/SettingsPanel/Margin/VBox/VolumeSlider
@onready var head_bob_toggle: CheckButton = $Root/CenterContainer/SettingsPanel/Margin/VBox/HeadBobRow/HeadBobToggle
@onready var settings_back_button: Button = $Root/CenterContainer/SettingsPanel/Margin/VBox/BackButton


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS

	play_button.pressed.connect(func() -> void: play_requested.emit())
	main_settings_button.pressed.connect(_open_settings)
	quit_button.pressed.connect(func() -> void: quit_requested.emit())

	resume_button.pressed.connect(func() -> void: resume_requested.emit())
	pause_restart_button.pressed.connect(func() -> void: restart_requested.emit())
	pause_settings_button.pressed.connect(_open_settings)
	pause_menu_button.pressed.connect(func() -> void: main_menu_requested.emit())

	victory_restart_button.pressed.connect(func() -> void: restart_requested.emit())
	victory_menu_button.pressed.connect(func() -> void: main_menu_requested.emit())

	game_over_retry_button.pressed.connect(func() -> void: restart_requested.emit())
	game_over_menu_button.pressed.connect(func() -> void: main_menu_requested.emit())

	sensitivity_slider.value_changed.connect(_on_sensitivity_slider_changed)
	volume_slider.value_changed.connect(_on_volume_slider_changed)
	head_bob_toggle.toggled.connect(_on_head_bob_toggled)
	settings_back_button.pressed.connect(_close_settings)

	_update_sensitivity_label(sensitivity_slider.value)
	_update_volume_label(volume_slider.value)
	_update_head_bob_text(head_bob_toggle.button_pressed)
	sync_to_game_state(GameManager.game_state)


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		if GameManager.game_state == GameManager.GameState.PLAYING:
			pause_requested.emit()


func _unhandled_input(event: InputEvent) -> void:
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


func initialize_settings(initial_sensitivity: float, initial_volume: float, initial_head_bob: bool = true) -> void:
	sensitivity_slider.set_value_no_signal(clampf(initial_sensitivity, sensitivity_slider.min_value, sensitivity_slider.max_value))
	volume_slider.set_value_no_signal(clampf(initial_volume, volume_slider.min_value, volume_slider.max_value))
	head_bob_toggle.set_pressed_no_signal(initial_head_bob)
	_update_sensitivity_label(sensitivity_slider.value)
	_update_volume_label(volume_slider.value)
	_update_head_bob_text(head_bob_toggle.button_pressed)


func sync_to_game_state(new_state: GameManager.GameState) -> void:
	_hide_all_panels()

	match new_state:
		GameManager.GameState.MENU:
			root_control.visible = true
			backdrop.visible = true
			main_menu_panel.visible = true
		GameManager.GameState.PLAYING:
			root_control.visible = false
		GameManager.GameState.PAUSED:
			root_control.visible = true
			backdrop.visible = true
			pause_menu_panel.visible = true
		GameManager.GameState.VICTORY:
			root_control.visible = true
			backdrop.visible = true
			victory_score_label.text = "All 5 Waves Cleared!\nFinal Score: %d" % GameManager.score
			victory_panel.visible = true
		GameManager.GameState.GAME_OVER:
			root_control.visible = true
			backdrop.visible = true
			game_over_stats_label.text = "Reached Wave %d  |  Score: %d" % [GameManager.wave, GameManager.score]
			game_over_panel.visible = true


func _open_settings() -> void:
	_settings_return_state = GameManager.game_state
	_hide_all_panels()
	root_control.visible = true
	backdrop.visible = true
	settings_panel.visible = true


func _close_settings() -> void:
	sync_to_game_state(_settings_return_state)


func _hide_all_panels() -> void:
	main_menu_panel.visible = false
	pause_menu_panel.visible = false
	victory_panel.visible = false
	game_over_panel.visible = false
	settings_panel.visible = false


func _on_sensitivity_slider_changed(value: float) -> void:
	_update_sensitivity_label(value)
	mouse_sensitivity_changed.emit(value)


func _on_volume_slider_changed(value: float) -> void:
	_update_volume_label(value)
	master_volume_changed.emit(value)


func _on_head_bob_toggled(toggled_on: bool) -> void:
	_update_head_bob_text(toggled_on)
	head_bob_toggled.emit(toggled_on)


func _update_sensitivity_label(value: float) -> void:
	sensitivity_value_label.text = "%.4f" % value


func _update_volume_label(value: float) -> void:
	volume_value_label.text = "%d%%" % roundi(value * 100.0)


func _update_head_bob_text(enabled: bool) -> void:
	head_bob_toggle.text = "On" if enabled else "Off"
