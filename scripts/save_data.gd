class_name SaveData
extends RefCounted

const SAVE_PATH: String = "user://arena_survivor.cfg"

const REBINDABLE_ACTIONS: PackedStringArray = [
	"move_forward",
	"move_back",
	"move_left",
	"move_right",
	"jump",
	"sprint",
	"crouch",
	"fire",
	"reload",
]

# Settings
var mouse_sensitivity: float = 0.002
var fov: float = 75.0
var master_volume: float = 1.0
var sfx_volume: float = 1.0
var music_volume: float = 0.5
var fullscreen: bool = false
var screen_shake: bool = true
var head_bob: bool = true
var quality_preset: int = 1
var keybinds: Dictionary = {}

# Career Records
var best_score: int = 0
var best_accuracy: float = 0.0
var fastest_win_sec: float = 0.0
var highest_wave: int = 0
var endless_best_score: int = 0
var endless_best_wave: int = 0
var total_runs: int = 0
var total_wins: int = 0
var seen_controls_hint: bool = false

var _default_events: Dictionary = {}


func capture_default_input_map() -> void:
	_default_events.clear()
	for action: String in REBINDABLE_ACTIONS:
		var events: Array[InputEvent] = InputMap.action_get_events(action)
		if not events.is_empty():
			_default_events[action] = _serialize_event(events[0])


func load_from_disk() -> void:
	var cfg: ConfigFile = ConfigFile.new()
	var err: Error = cfg.load(SAVE_PATH)
	if err != OK:
		return

	mouse_sensitivity = float(cfg.get_value("settings", "mouse_sensitivity", mouse_sensitivity))
	fov = clampf(float(cfg.get_value("settings", "fov", fov)), 65.0, 100.0)
	master_volume = clampf(float(cfg.get_value("settings", "master_volume", master_volume)), 0.0, 1.0)
	sfx_volume = clampf(float(cfg.get_value("settings", "sfx_volume", sfx_volume)), 0.0, 1.0)
	music_volume = clampf(float(cfg.get_value("settings", "music_volume", music_volume)), 0.0, 1.0)
	fullscreen = bool(cfg.get_value("settings", "fullscreen", fullscreen))
	screen_shake = bool(cfg.get_value("settings", "screen_shake", screen_shake))
	head_bob = bool(cfg.get_value("settings", "head_bob", head_bob))
	quality_preset = clampi(int(cfg.get_value("settings", "quality_preset", quality_preset)), 0, 2)

	keybinds.clear()
	for action: String in REBINDABLE_ACTIONS:
		if cfg.has_section_key("keybinds", action):
			var raw: Variant = cfg.get_value("keybinds", action)
			if raw is Dictionary:
				keybinds[action] = raw

	best_score = maxi(int(cfg.get_value("records", "best_score", best_score)), 0)
	best_accuracy = clampf(float(cfg.get_value("records", "best_accuracy", best_accuracy)), 0.0, 100.0)
	fastest_win_sec = maxf(float(cfg.get_value("records", "fastest_win_sec", fastest_win_sec)), 0.0)
	highest_wave = clampi(int(cfg.get_value("records", "highest_wave", highest_wave)), 0, WaveSpawner.NORMAL_TOTAL_WAVES)
	endless_best_score = maxi(int(cfg.get_value("records", "endless_best_score", endless_best_score)), 0)
	endless_best_wave = maxi(int(cfg.get_value("records", "endless_best_wave", endless_best_wave)), 0)
	total_runs = maxi(int(cfg.get_value("records", "total_runs", total_runs)), 0)
	total_wins = maxi(int(cfg.get_value("records", "total_wins", total_wins)), 0)
	seen_controls_hint = bool(cfg.get_value("records", "seen_controls_hint", seen_controls_hint))


func save_to_disk() -> void:
	var cfg: ConfigFile = ConfigFile.new()
	cfg.set_value("settings", "mouse_sensitivity", mouse_sensitivity)
	cfg.set_value("settings", "fov", fov)
	cfg.set_value("settings", "master_volume", master_volume)
	cfg.set_value("settings", "sfx_volume", sfx_volume)
	cfg.set_value("settings", "music_volume", music_volume)
	cfg.set_value("settings", "fullscreen", fullscreen)
	cfg.set_value("settings", "screen_shake", screen_shake)
	cfg.set_value("settings", "head_bob", head_bob)
	cfg.set_value("settings", "quality_preset", quality_preset)

	for action: String in REBINDABLE_ACTIONS:
		if keybinds.has(action):
			cfg.set_value("keybinds", action, keybinds[action])

	cfg.set_value("records", "best_score", best_score)
	cfg.set_value("records", "best_accuracy", best_accuracy)
	cfg.set_value("records", "fastest_win_sec", fastest_win_sec)
	cfg.set_value("records", "highest_wave", highest_wave)
	cfg.set_value("records", "endless_best_score", endless_best_score)
	cfg.set_value("records", "endless_best_wave", endless_best_wave)
	cfg.set_value("records", "total_runs", total_runs)
	cfg.set_value("records", "total_wins", total_wins)
	cfg.set_value("records", "seen_controls_hint", seen_controls_hint)

	cfg.save(SAVE_PATH)


func apply_keybinds_to_input_map() -> void:
	for action: String in REBINDABLE_ACTIONS:
		if not keybinds.has(action):
			continue
		var ev: InputEvent = _deserialize_event(keybinds[action] as Dictionary)
		if ev != null and InputMap.has_action(action):
			InputMap.action_erase_events(action)
			InputMap.action_add_event(action, ev)


func set_action_bind(action: String, event: InputEvent) -> void:
	if not InputMap.has_action(action):
		return
	var serialized: Dictionary = _serialize_event(event)
	if serialized.is_empty():
		return
	keybinds[action] = serialized
	InputMap.action_erase_events(action)
	InputMap.action_add_event(action, event)
	save_to_disk()


func reset_default_keybinds() -> void:
	keybinds.clear()
	for action: String in REBINDABLE_ACTIONS:
		if _default_events.has(action):
			var ev: InputEvent = _deserialize_event(_default_events[action] as Dictionary)
			if ev != null and InputMap.has_action(action):
				InputMap.action_erase_events(action)
				InputMap.action_add_event(action, ev)
	save_to_disk()


func record_run_result(
	score: int,
	wave_reached: int,
	accuracy: float,
	run_time_sec: float,
	won: bool,
	is_endless: bool = false
) -> bool:
	var is_new_high_score: bool = false
	if is_endless:
		is_new_high_score = score > endless_best_score and score > 0
		if score > endless_best_score:
			endless_best_score = score
		if wave_reached > endless_best_wave:
			endless_best_wave = wave_reached
	else:
		is_new_high_score = score > best_score and score > 0
		if wave_reached > highest_wave:
			highest_wave = mini(wave_reached, WaveSpawner.NORMAL_TOTAL_WAVES)
		if won:
			total_wins += 1
			if fastest_win_sec <= 0.0 or run_time_sec < fastest_win_sec:
				fastest_win_sec = run_time_sec

	total_runs += 1
	if score > best_score:
		best_score = score
	if accuracy > best_accuracy:
		best_accuracy = accuracy
	save_to_disk()
	return is_new_high_score


static func get_action_key_label(action: String) -> String:
	if not InputMap.has_action(action):
		return "—"
	var events: Array[InputEvent] = InputMap.action_get_events(action)
	if events.is_empty():
		return "Unbound"
	var ev: InputEvent = events[0]
	if ev is InputEventMouseButton:
		match (ev as InputEventMouseButton).button_index:
			MOUSE_BUTTON_LEFT:
				return "LMB"
			MOUSE_BUTTON_RIGHT:
				return "RMB"
			MOUSE_BUTTON_MIDDLE:
				return "MMB"
			_:
				return "Mouse %d" % int((ev as InputEventMouseButton).button_index)
	if ev is InputEventKey:
		var k: InputEventKey = ev as InputEventKey
		var code: Key = k.physical_keycode if k.physical_keycode != KEY_NONE else k.keycode
		match code:
			KEY_SHIFT:
				return "Shift"
			KEY_CTRL:
				return "Ctrl"
			KEY_ALT:
				return "Alt"
			KEY_SPACE:
				return "Space"
			KEY_ESCAPE:
				return "Esc"
			_:
				return OS.get_keycode_string(code)
	return ev.as_text()


static func format_time(seconds: float) -> String:
	if seconds <= 0.0:
		return "--:--"
	var total: int = int(floorf(seconds))
	var mins: int = total / 60
	var secs: int = total % 60
	var tenths: int = int(floorf((seconds - floorf(seconds)) * 10.0))
	return "%02d:%02d.%d" % [mins, secs, tenths]


func _serialize_event(ev: InputEvent) -> Dictionary:
	if ev is InputEventKey:
		var k: InputEventKey = ev as InputEventKey
		var code: int = int(k.physical_keycode if k.physical_keycode != KEY_NONE else k.keycode)
		return {"type": "key", "code": code}
	if ev is InputEventMouseButton:
		var mb: InputEventMouseButton = ev as InputEventMouseButton
		return {"type": "mouse", "button": int(mb.button_index)}
	return {}


func _deserialize_event(data: Dictionary) -> InputEvent:
	var ev_type: String = str(data.get("type", ""))
	if ev_type == "key":
		var k: InputEventKey = InputEventKey.new()
		k.physical_keycode = int(data.get("code", 0)) as Key
		return k
	if ev_type == "mouse":
		var mb: InputEventMouseButton = InputEventMouseButton.new()
		mb.button_index = int(data.get("button", MOUSE_BUTTON_LEFT)) as MouseButton
		return mb
	return null
