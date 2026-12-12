extends Node

enum MusicState {
	NONE,
	MENU,
	COMBAT,
	BREAK,
}

const BUS_MASTER: StringName = &"Master"
const BUS_MUSIC: StringName = &"Music"
const BUS_SFX: StringName = &"SFX"

const SFX_DIR: String = "res://assets/audio/sfx/"
const MUSIC_DIR: String = "res://assets/audio/music/"

const SFX_NAMES: PackedStringArray = [
	"shoot",
	"shoot_low_ping",
	"reload",
	"reload_mag_out",
	"reload_mag_in",
	"reload_slide_rack",
	"empty_click",
	"hit_confirm",
	"kill_confirm",
	"bullet_impact_world",
	"footstep",
	"jump",
	"land",
	"player_hurt",
	"low_health_beat",
	"enemy_spawn_grunt",
	"enemy_spawn_runner",
	"enemy_warn_grunt",
	"enemy_warn_runner",
	"enemy_windup_grunt",
	"enemy_windup_runner",
	"enemy_attack",
	"enemy_attack_grunt",
	"enemy_attack_runner",
	"enemy_death",
	"enemy_death_grunt",
	"enemy_death_runner",
	"enemy_step_grunt",
	"enemy_step_runner",
	"pickup",
	"wave_start",
	"break_tick",
	"win",
	"lose",
]

# Balanced per-sound mix headroom (dB) before user bus sliders
const SFX_BASE_DB: Dictionary = {
	"shoot": -1.5,
	"shoot_low_ping": -7.5,
	"reload": -3.0,
	"reload_mag_out": -3.5,
	"reload_mag_in": -2.5,
	"reload_slide_rack": -2.5,
	"empty_click": -2.0,
	"hit_confirm": -3.0,
	"kill_confirm": -1.5,
	"bullet_impact_world": -6.0,
	"footstep": -9.5,
	"jump": -8.0,
	"land": -5.5,
	"player_hurt": -1.0,
	"low_health_beat": -4.0,
	"enemy_spawn_grunt": -3.0,
	"enemy_spawn_runner": -3.0,
	"enemy_warn_grunt": -1.5,
	"enemy_warn_runner": -1.5,
	"enemy_windup_grunt": 0.5,
	"enemy_windup_runner": 0.5,
	"enemy_attack": -1.0,
	"enemy_attack_grunt": -0.5,
	"enemy_attack_runner": -1.0,
	"enemy_death": -2.0,
	"enemy_death_grunt": -1.5,
	"enemy_death_runner": -2.0,
	"enemy_step_grunt": -7.5,
	"enemy_step_runner": -8.5,
	"pickup": -2.0,
	"wave_start": -2.5,
	"break_tick": -5.0,
	"win": -2.0,
	"lose": -2.0,
}

const SFX_SAMPLE_RATE: int = 44100
const MUSIC_SAMPLE_RATE: int = 22050
const SFX_2D_POOL_SIZE: int = 16
const SFX_3D_POOL_SIZE: int = 14
const MUSIC_BASE_DB: float = -7.0
const MUSIC_SILENT_DB: float = -48.0

var use_procedural_fallback: bool = true

var _streams: Dictionary = {}
var _custom_sfx_loaded: Dictionary = {}
var _music_streams: Dictionary = {}
var _last_pitch_by_sfx: Dictionary = {}

var _sfx_2d_pool: Array[AudioStreamPlayer] = []
var _sfx_3d_pool: Array[AudioStreamPlayer3D] = []
var _sfx_2d_cursor: int = 0
var _sfx_3d_cursor: int = 0

var _music_players: Array[AudioStreamPlayer] = []
var _active_music_idx: int = 0
var _current_music_state: MusicState = MusicState.NONE
var _music_wave_intensity: int = 1
var _music_paused: bool = false
var _music_duck_db: float = 0.0
var _music_crossfade_tween: Tween = null
var _music_duck_tween: Tween = null
var _music_lpf: AudioEffectLowPassFilter = null
var _music_bus_idx: int = -1
var _music_lpf_idx: int = -1

var _low_health_player: AudioStreamPlayer = null
var _low_health_active: bool = false
var _low_health_ratio: float = 1.0
var _low_health_timer: float = 0.0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_load_all_sfx()
	_setup_audio_pools()
	_setup_music_players()
	_setup_low_health_player()
	_cache_music_lowpass_effect()


func _process(delta: float) -> void:
	_update_low_health_cue(delta)


func get_stream(sfx_name: String) -> AudioStream:
	return _streams.get(sfx_name, null) as AudioStream


func has_custom_sfx(sfx_name: String) -> bool:
	return bool(_custom_sfx_loaded.get(sfx_name, false))


func play_sfx(
	sfx_name: String,
	pitch_min: float = 1.0,
	pitch_max: float = 1.0,
	volume_db: float = 0.0,
	volume_jitter_db: float = 0.0
) -> void:
	var stream: AudioStream = get_stream(sfx_name)
	if stream == null or _sfx_2d_pool.is_empty():
		return

	var player: AudioStreamPlayer = _acquire_2d_player()
	var base_db: float = float(SFX_BASE_DB.get(sfx_name, 0.0))
	var jitter_db: float = randf_range(-volume_jitter_db, volume_jitter_db) if volume_jitter_db > 0.0 else 0.0
	player.stream = stream
	player.bus = _resolve_bus(BUS_SFX)
	player.volume_db = base_db + volume_db + jitter_db
	player.pitch_scale = _pick_varied_pitch(sfx_name, pitch_min, pitch_max)
	player.play()


func play_sfx_3d(
	sfx_name: String,
	world_position: Vector3,
	_parent_node: Node = null,
	pitch_min: float = 1.0,
	pitch_max: float = 1.0,
	volume_db: float = 0.0,
	unit_size: float = 7.5,
	max_distance: float = 38.0,
	panning_strength: float = 1.5
) -> void:
	var stream: AudioStream = get_stream(sfx_name)
	if stream == null or _sfx_3d_pool.is_empty():
		return

	var player_3d: AudioStreamPlayer3D = _acquire_3d_player()
	var base_db: float = float(SFX_BASE_DB.get(sfx_name, 0.0))
	player_3d.stream = stream
	player_3d.bus = _resolve_bus(BUS_SFX)
	player_3d.volume_db = base_db + volume_db + randf_range(-0.5, 0.5)
	player_3d.pitch_scale = _pick_varied_pitch(sfx_name, pitch_min, pitch_max)
	player_3d.unit_size = unit_size
	player_3d.max_distance = max_distance
	player_3d.panning_strength = panning_strength
	player_3d.global_position = world_position
	player_3d.play()


func set_music_state(new_state: MusicState, crossfade_sec: float = 1.1) -> void:
	if new_state == _current_music_state:
		_refresh_active_music_mix()
		return

	_current_music_state = new_state
	if _music_crossfade_tween != null and _music_crossfade_tween.is_valid():
		_music_crossfade_tween.kill()

	var current_player: AudioStreamPlayer = _music_players[_active_music_idx]
	if new_state == MusicState.NONE:
		_music_crossfade_tween = create_tween()
		_music_crossfade_tween.tween_property(current_player, "volume_db", MUSIC_SILENT_DB, maxf(crossfade_sec, 0.05))
		_music_crossfade_tween.tween_callback(current_player.stop)
		return

	var next_stream: AudioStream = _get_music_stream(new_state)
	if next_stream == null:
		return

	var next_idx: int = 1 - _active_music_idx
	var next_player: AudioStreamPlayer = _music_players[next_idx]
	next_player.stream = next_stream
	next_player.bus = _resolve_bus(BUS_MUSIC)
	next_player.pitch_scale = _compute_music_pitch(new_state)
	next_player.volume_db = MUSIC_SILENT_DB
	next_player.play()

	var target_db: float = _compute_music_target_db(new_state)
	_active_music_idx = next_idx

	_music_crossfade_tween = create_tween()
	_music_crossfade_tween.tween_property(next_player, "volume_db", target_db, maxf(crossfade_sec, 0.08)).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	if current_player.playing:
		_music_crossfade_tween.parallel().tween_property(current_player, "volume_db", MUSIC_SILENT_DB, maxf(crossfade_sec, 0.08)).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
		_music_crossfade_tween.tween_callback(current_player.stop)


func set_music_wave_intensity(wave_number: int) -> void:
	_music_wave_intensity = maxi(wave_number, 1)
	_refresh_active_music_mix()


func set_music_paused(paused: bool) -> void:
	_music_paused = paused
	_refresh_active_music_mix()
	_update_music_lowpass()


func duck_music(duck_db: float = -10.0, hold_sec: float = 1.6, recover_sec: float = 0.8) -> void:
	if _music_duck_tween != null and _music_duck_tween.is_valid():
		_music_duck_tween.kill()
	_music_duck_db = duck_db
	_refresh_active_music_mix()
	_music_duck_tween = create_tween()
	_music_duck_tween.tween_interval(maxf(hold_sec, 0.1))
	_music_duck_tween.tween_method(_set_music_duck_db, duck_db, 0.0, maxf(recover_sec, 0.1))


func play_music() -> void:
	if _current_music_state == MusicState.NONE:
		set_music_state(MusicState.COMBAT, 0.8)


func stop_music() -> void:
	set_music_state(MusicState.NONE, 0.5)


func set_low_health_state(active: bool, health_ratio: float = 0.25) -> void:
	var was_active: bool = _low_health_active
	_low_health_active = active
	_low_health_ratio = clampf(health_ratio, 0.0, 1.0)
	if active and not was_active:
		_low_health_timer = 0.05
	elif not active:
		_low_health_timer = 0.0
		if _low_health_player != null and _low_health_player.playing:
			_low_health_player.stop()
	_update_music_lowpass()


func _set_music_duck_db(val: float) -> void:
	_music_duck_db = val
	_refresh_active_music_mix()


func _compute_music_target_db(state: MusicState) -> float:
	var base: float = MUSIC_BASE_DB
	match state:
		MusicState.COMBAT:
			var intensity_t: float = clampf(float(_music_wave_intensity - 1) / 14.0, 0.0, 1.25)
			base += intensity_t * 1.4
		MusicState.BREAK:
			base -= 1.5
		MusicState.MENU:
			base -= 2.5
		_:
			return MUSIC_SILENT_DB

	if _music_paused:
		base -= 5.0
	return base + _music_duck_db


func _compute_music_pitch(state: MusicState) -> float:
	if state == MusicState.COMBAT:
		var intensity_t: float = clampf(float(_music_wave_intensity - 1) / 14.0, 0.0, 1.25)
		return 1.0 + intensity_t * 0.045
	return 1.0


func _refresh_active_music_mix() -> void:
	if _music_players.is_empty() or _current_music_state == MusicState.NONE:
		return
	var active_player: AudioStreamPlayer = _music_players[_active_music_idx]
	if not active_player.playing:
		return
	active_player.pitch_scale = _compute_music_pitch(_current_music_state)
	if _music_crossfade_tween == null or not _music_crossfade_tween.is_valid():
		active_player.volume_db = _compute_music_target_db(_current_music_state)


func _update_low_health_cue(delta: float) -> void:
	if not _low_health_active or _low_health_player == null:
		return
	if GameManager.game_state != GameManager.GameState.PLAYING:
		return

	_low_health_timer -= delta
	if _low_health_timer <= 0.0:
		var stream: AudioStream = get_stream("low_health_beat")
		if stream != null:
			var urgency: float = clampf(1.0 - (_low_health_ratio / 0.3), 0.0, 1.0)
			var base_db: float = float(SFX_BASE_DB.get("low_health_beat", -4.0))
			_low_health_player.stream = stream
			_low_health_player.bus = _resolve_bus(BUS_SFX)
			_low_health_player.volume_db = base_db + lerpf(-2.0, 2.5, urgency)
			_low_health_player.pitch_scale = lerpf(0.95, 1.12, urgency) + randf_range(-0.02, 0.02)
			_low_health_player.play()
			_low_health_timer = lerpf(0.96, 0.54, urgency)
		else:
			_low_health_timer = 0.8


func _cache_music_lowpass_effect() -> void:
	_music_bus_idx = AudioServer.get_bus_index(BUS_MUSIC)
	if _music_bus_idx == -1:
		return
	var count: int = AudioServer.get_bus_effect_count(_music_bus_idx)
	for i: int in range(count):
		var fx: AudioEffect = AudioServer.get_bus_effect(_music_bus_idx, i)
		if fx is AudioEffectLowPassFilter:
			_music_lpf = fx as AudioEffectLowPassFilter
			_music_lpf_idx = i
			AudioServer.set_bus_effect_enabled(_music_bus_idx, _music_lpf_idx, false)
			return


func _update_music_lowpass() -> void:
	if _music_bus_idx == -1 or _music_lpf_idx == -1 or _music_lpf == null:
		return
	if _music_paused:
		_music_lpf.cutoff_hz = 950.0
		AudioServer.set_bus_effect_enabled(_music_bus_idx, _music_lpf_idx, true)
	elif _low_health_active:
		_music_lpf.cutoff_hz = 1350.0
		AudioServer.set_bus_effect_enabled(_music_bus_idx, _music_lpf_idx, true)
	else:
		AudioServer.set_bus_effect_enabled(_music_bus_idx, _music_lpf_idx, false)


func _pick_varied_pitch(sfx_name: String, pitch_min: float, pitch_max: float) -> float:
	if pitch_max <= pitch_min + 0.001:
		return pitch_min
	var picked: float = randf_range(pitch_min, pitch_max)
	if _last_pitch_by_sfx.has(sfx_name):
		var prev: float = float(_last_pitch_by_sfx[sfx_name])
		var min_gap: float = (pitch_max - pitch_min) * 0.25
		if absf(picked - prev) < min_gap:
			picked = randf_range(pitch_min, pitch_max)
	_last_pitch_by_sfx[sfx_name] = picked
	return picked


func _setup_audio_pools() -> void:
	var sfx_bus: StringName = _resolve_bus(BUS_SFX)
	for _i: int in range(SFX_2D_POOL_SIZE):
		var player_2d: AudioStreamPlayer = AudioStreamPlayer.new()
		player_2d.bus = sfx_bus
		player_2d.process_mode = Node.PROCESS_MODE_ALWAYS
		add_child(player_2d)
		_sfx_2d_pool.append(player_2d)

	for _i: int in range(SFX_3D_POOL_SIZE):
		var player_3d: AudioStreamPlayer3D = AudioStreamPlayer3D.new()
		player_3d.bus = sfx_bus
		player_3d.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
		player_3d.panning_strength = 1.5
		player_3d.process_mode = Node.PROCESS_MODE_PAUSABLE
		add_child(player_3d)
		_sfx_3d_pool.append(player_3d)


func _setup_music_players() -> void:
	var music_bus: StringName = _resolve_bus(BUS_MUSIC)
	for i: int in range(2):
		var mp: AudioStreamPlayer = AudioStreamPlayer.new()
		mp.name = "MusicDeck%d" % i
		mp.bus = music_bus
		mp.volume_db = MUSIC_SILENT_DB
		mp.process_mode = Node.PROCESS_MODE_ALWAYS
		add_child(mp)
		_music_players.append(mp)


func _setup_low_health_player() -> void:
	_low_health_player = AudioStreamPlayer.new()
	_low_health_player.name = "LowHealthPlayer"
	_low_health_player.bus = _resolve_bus(BUS_SFX)
	_low_health_player.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(_low_health_player)


func _acquire_2d_player() -> AudioStreamPlayer:
	for player: AudioStreamPlayer in _sfx_2d_pool:
		if not player.playing:
			return player
	var chosen: AudioStreamPlayer = _sfx_2d_pool[_sfx_2d_cursor]
	_sfx_2d_cursor = (_sfx_2d_cursor + 1) % _sfx_2d_pool.size()
	return chosen


func _acquire_3d_player() -> AudioStreamPlayer3D:
	for player_3d: AudioStreamPlayer3D in _sfx_3d_pool:
		if not player_3d.playing:
			return player_3d
	var chosen: AudioStreamPlayer3D = _sfx_3d_pool[_sfx_3d_cursor]
	_sfx_3d_cursor = (_sfx_3d_cursor + 1) % _sfx_3d_pool.size()
	return chosen


func _resolve_bus(bus_name: StringName) -> StringName:
	if AudioServer.get_bus_index(bus_name) != -1:
		return bus_name
	return BUS_MASTER


func _load_all_sfx() -> void:
	for sfx_name: String in SFX_NAMES:
		var loaded: AudioStream = _try_load_sfx_file(sfx_name)
		if loaded != null:
			_streams[sfx_name] = loaded
			_custom_sfx_loaded[sfx_name] = true
		elif use_procedural_fallback:
			_streams[sfx_name] = _build_fallback_sfx(sfx_name)
			_custom_sfx_loaded[sfx_name] = false


func _try_load_sfx_file(sfx_name: String) -> AudioStream:
	for ext: String in [".wav", ".ogg"]:
		var full_path: String = SFX_DIR + sfx_name + ext
		if ResourceLoader.exists(full_path):
			var res: Resource = ResourceLoader.load(full_path)
			if res is AudioStream:
				return res as AudioStream
	return null


func _get_music_stream(state: MusicState) -> AudioStream:
	if _music_streams.has(state):
		return _music_streams[state] as AudioStream

	var candidates: PackedStringArray = []
	match state:
		MusicState.COMBAT:
			candidates = [
				MUSIC_DIR + "music_combat.ogg",
				MUSIC_DIR + "music_combat.wav",
				MUSIC_DIR + "arena_theme.ogg",
				MUSIC_DIR + "arena_theme.wav",
			]
		MusicState.BREAK:
			candidates = [
				MUSIC_DIR + "music_break.ogg",
				MUSIC_DIR + "music_break.wav",
			]
		MusicState.MENU:
			candidates = [
				MUSIC_DIR + "music_menu.ogg",
				MUSIC_DIR + "music_menu.wav",
				MUSIC_DIR + "music_break.ogg",
				MUSIC_DIR + "music_break.wav",
			]

	for path: String in candidates:
		if ResourceLoader.exists(path):
			var res: Resource = ResourceLoader.load(path)
			if res is AudioStream:
				_ensure_looping(res as AudioStream)
				_music_streams[state] = res
				return res as AudioStream

	if use_procedural_fallback:
		var synth: AudioStreamWAV = _build_fallback_music(state)
		_music_streams[state] = synth
		return synth

	return null


func _ensure_looping(stream: AudioStream) -> void:
	if stream is AudioStreamOggVorbis:
		(stream as AudioStreamOggVorbis).loop = true
	elif stream is AudioStreamWAV:
		var wav: AudioStreamWAV = stream as AudioStreamWAV
		if wav.loop_mode == AudioStreamWAV.LOOP_DISABLED:
			wav.loop_mode = AudioStreamWAV.LOOP_FORWARD


func _build_fallback_sfx(sfx_name: String) -> AudioStreamWAV:
	match sfx_name:
		"shoot":
			return _synth_shoot()
		"shoot_low_ping":
			return _synth_shoot_low_ping()
		"reload":
			return _synth_reload_combined()
		"reload_mag_out":
			return _synth_reload_mag_out()
		"reload_mag_in":
			return _synth_reload_mag_in()
		"reload_slide_rack":
			return _synth_reload_slide_rack()
		"empty_click":
			return _synth_empty_click()
		"hit_confirm":
			return _synth_hit_confirm()
		"kill_confirm":
			return _synth_kill_confirm()
		"bullet_impact_world":
			return _synth_bullet_impact_world()
		"footstep":
			return _synth_footstep()
		"jump":
			return _synth_jump()
		"land":
			return _synth_land()
		"player_hurt":
			return _synth_player_hurt()
		"low_health_beat":
			return _synth_low_health_beat()
		"enemy_spawn_grunt":
			return _synth_enemy_spawn(true)
		"enemy_spawn_runner":
			return _synth_enemy_spawn(false)
		"enemy_warn_grunt":
			return _synth_enemy_warn(true)
		"enemy_warn_runner":
			return _synth_enemy_warn(false)
		"enemy_windup_grunt":
			return _synth_enemy_windup(true)
		"enemy_windup_runner":
			return _synth_enemy_windup(false)
		"enemy_attack", "enemy_attack_grunt":
			return _synth_enemy_attack(true)
		"enemy_attack_runner":
			return _synth_enemy_attack(false)
		"enemy_death", "enemy_death_grunt":
			return _synth_enemy_death(true)
		"enemy_death_runner":
			return _synth_enemy_death(false)
		"enemy_step_grunt":
			return _synth_enemy_step(true)
		"enemy_step_runner":
			return _synth_enemy_step(false)
		"pickup":
			return _synth_pickup()
		"wave_start":
			return _synth_wave_start()
		"break_tick":
			return _synth_break_tick()
		"win":
			return _synth_win()
		"lose":
			return _synth_lose()
		_:
			return _synth_empty_click()


func _make_wav(samples: PackedFloat32Array, sample_rate: int = SFX_SAMPLE_RATE, looping: bool = false) -> AudioStreamWAV:
	var byte_data: PackedByteArray = PackedByteArray()
	byte_data.resize(samples.size() * 2)
	for i: int in range(samples.size()):
		var clamped: float = clampf(samples[i], -1.0, 1.0)
		var pcm: int = clampi(roundi(clamped * 32767.0), -32768, 32767)
		byte_data.encode_s16(i * 2, pcm)

	var wav: AudioStreamWAV = AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = sample_rate
	wav.stereo = false
	wav.data = byte_data
	if looping:
		wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
		wav.loop_begin = 0
		wav.loop_end = samples.size()
	return wav


func _soft_clip(x: float, drive: float = 1.6) -> float:
	return tanh(x * drive)


func _synth_shoot() -> AudioStreamWAV:
	# Multi-layer 9mm tactical pistol: transient snap + saturated blast + low chest punch + slide click + room tail
	var sr: float = float(SFX_SAMPLE_RATE)
	var count: int = int(sr * 0.28)
	var samples: PackedFloat32Array = PackedFloat32Array()
	samples.resize(count)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 1011
	var lp_blast: float = 0.0
	var lp_tail: float = 0.0
	var lp_body: float = 0.0
	var punch_phase: float = 0.0
	var tail_delay: int = int(sr * 0.036)

	for i: int in range(count):
		var t: float = float(i) / sr
		var white: float = rng.randf_range(-1.0, 1.0)

		# 1. Supersonic muzzle crack (first 8 ms)
		var crack: float = white * exp(-t * 210.0) * 1.1

		# 2. Saturated gunpowder blast (low-passed noise sweeping down)
		var blast_alpha: float = lerpf(0.55, 0.09, minf(t / 0.14, 1.0))
		lp_blast += (white - lp_blast) * blast_alpha
		var blast: float = lp_blast * exp(-t * 22.0) * 1.25

		# 3. Tight low-end punch (175 Hz -> 44 Hz)
		var punch_freq: float = lerpf(175.0, 44.0, minf(t / 0.065, 1.0))
		punch_phase += TAU * punch_freq / sr
		var punch: float = sin(punch_phase) * exp(-t * 30.0) * 0.85

		# 4. Crisp mechanical slide snap around 28 ms
		var slide: float = 0.0
		if t >= 0.024 and t < 0.065:
			var st: float = t - 0.024
			slide = (sin(TAU * 2350.0 * st) * 0.22 + white * 0.16) * exp(-st * 130.0)

		# 5. Subtle arena concrete tail
		lp_tail += (white - lp_tail) * 0.08
		var tail: float = lp_tail * exp(-t * 10.5) * 0.22

		var raw: float = crack + blast + punch + slide + tail
		lp_body += (raw - lp_body) * 0.72
		samples[i] = _soft_clip(lp_body, 1.75) * 0.88

	# Add crisp short slapback reflection for arena space
	for i: int in range(tail_delay, count):
		samples[i] = clampf(samples[i] + samples[i - tail_delay] * 0.16, -0.98, 0.98)

	return _make_wav(samples)


func _synth_shoot_low_ping() -> AudioStreamWAV:
	# Subtle metallic chamber resonance cue on the last 3 rounds
	var sr: float = float(SFX_SAMPLE_RATE)
	var count: int = int(sr * 0.09)
	var samples: PackedFloat32Array = PackedFloat32Array()
	samples.resize(count)
	for i: int in range(count):
		var t: float = float(i) / sr
		var env: float = exp(-t * 48.0)
		var ping: float = sin(TAU * 2980.0 * t) * 0.55 + sin(TAU * 4420.0 * t) * 0.3
		samples[i] = ping * env * 0.5
	return _make_wav(samples)


func _synth_reload_mag_out() -> AudioStreamWAV:
	# Crisp latch click + hollow magazine slide-out
	var sr: float = float(SFX_SAMPLE_RATE)
	var count: int = int(sr * 0.20)
	var samples: PackedFloat32Array = PackedFloat32Array()
	samples.resize(count)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 2021
	var lp: float = 0.0
	for i: int in range(count):
		var t: float = float(i) / sr
		var w: float = rng.randf_range(-1.0, 1.0)
		lp += (w - lp) * 0.28
		var click: float = (sin(TAU * 1850.0 * t) * 0.45 + w * 0.5) * exp(-t * 140.0)
		var slide_out: float = 0.0
		if t >= 0.03:
			var st: float = t - 0.03
			var freq: float = lerpf(580.0, 320.0, minf(st / 0.14, 1.0))
			slide_out = (lp * 0.6 + sin(TAU * freq * st) * 0.25) * exp(-st * 24.0)
		samples[i] = _soft_clip((click + slide_out) * 0.72, 1.3)
	return _make_wav(samples)


func _synth_reload_mag_in() -> AudioStreamWAV:
	# Tactile upward seat thump + metallic locking catch
	var sr: float = float(SFX_SAMPLE_RATE)
	var count: int = int(sr * 0.19)
	var samples: PackedFloat32Array = PackedFloat32Array()
	samples.resize(count)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 2022
	var lp: float = 0.0
	for i: int in range(count):
		var t: float = float(i) / sr
		var w: float = rng.randf_range(-1.0, 1.0)
		lp += (w - lp) * 0.22
		var thump: float = (sin(TAU * 155.0 * t) * 0.75 + lp * 0.45) * exp(-t * 42.0)
		var latch: float = 0.0
		if t >= 0.048:
			var lt: float = t - 0.048
			latch = (sin(TAU * 1420.0 * lt) * 0.55 + sin(TAU * 2650.0 * lt) * 0.28 + w * 0.3) * exp(-lt * 85.0)
		samples[i] = _soft_clip((thump + latch) * 0.78, 1.4)
	return _make_wav(samples)


func _synth_reload_slide_rack() -> AudioStreamWAV:
	# Metallic slide pull-back zip + crisp spring snap-forward clack
	var sr: float = float(SFX_SAMPLE_RATE)
	var count: int = int(sr * 0.24)
	var samples: PackedFloat32Array = PackedFloat32Array()
	samples.resize(count)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 2023
	var hp_prev: float = 0.0
	for i: int in range(count):
		var t: float = float(i) / sr
		var w: float = rng.randf_range(-1.0, 1.0)
		var hp: float = w - hp_prev * 0.72
		hp_prev = w
		var pull: float = 0.0
		if t < 0.11:
			var env: float = sin(PI * (t / 0.11))
			pull = (hp * 0.45 + sin(TAU * lerpf(950.0, 1450.0, t / 0.11) * t) * 0.28) * env
		var snap: float = 0.0
		if t >= 0.125:
			var st: float = t - 0.125
			snap = (sin(TAU * 1750.0 * st) * 0.55 + sin(TAU * 3100.0 * st) * 0.3 + hp * 0.55) * exp(-st * 72.0)
			snap += sin(TAU * 240.0 * st) * exp(-st * 55.0) * 0.45
		samples[i] = _soft_clip((pull + snap) * 0.75, 1.45)
	return _make_wav(samples)


func _synth_reload_combined() -> AudioStreamWAV:
	return _synth_reload_slide_rack()


func _synth_empty_click() -> AudioStreamWAV:
	# Crisp two-part mechanical hammer/firing-pin dry fire click
	var sr: float = float(SFX_SAMPLE_RATE)
	var count: int = int(sr * 0.075)
	var samples: PackedFloat32Array = PackedFloat32Array()
	samples.resize(count)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 3031
	for i: int in range(count):
		var t: float = float(i) / sr
		var w: float = rng.randf_range(-1.0, 1.0)
		var c1: float = (sin(TAU * 2100.0 * t) * 0.5 + w * 0.4) * exp(-t * 180.0)
		var c2: float = 0.0
		if t >= 0.014:
			var t2: float = t - 0.014
			c2 = (sin(TAU * 3400.0 * t2) * 0.55 + sin(TAU * 1250.0 * t2) * 0.3) * exp(-t2 * 130.0)
		samples[i] = (c1 + c2) * 0.65
	return _make_wav(samples)


func _synth_hit_confirm() -> AudioStreamWAV:
	# Crisp tactical FPS hit-marker tick
	var sr: float = float(SFX_SAMPLE_RATE)
	var count: int = int(sr * 0.065)
	var samples: PackedFloat32Array = PackedFloat32Array()
	samples.resize(count)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 4041
	for i: int in range(count):
		var t: float = float(i) / sr
		var env: float = exp(-t * 110.0)
		var tick: float = sin(TAU * 1750.0 * t) * 0.55 + sin(TAU * 3200.0 * t) * 0.3 + rng.randf_range(-0.25, 0.25)
		samples[i] = tick * env * 0.65
	return _make_wav(samples)


func _synth_kill_confirm() -> AudioStreamWAV:
	# Satisfying punchy kill crunch + crisp high confirmation chime
	var sr: float = float(SFX_SAMPLE_RATE)
	var count: int = int(sr * 0.17)
	var samples: PackedFloat32Array = PackedFloat32Array()
	samples.resize(count)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 4042
	for i: int in range(count):
		var t: float = float(i) / sr
		var crunch: float = (sin(TAU * 220.0 * t) * 0.5 + rng.randf_range(-0.4, 0.4)) * exp(-t * 58.0)
		var ping1: float = sin(TAU * 1174.66 * t) * exp(-t * 36.0) * 0.45
		var ping2: float = 0.0
		if t >= 0.042:
			var t2: float = t - 0.042
			ping2 = (sin(TAU * 1760.0 * t2) * 0.5 + sin(TAU * 2637.0 * t2) * 0.22) * exp(-t2 * 24.0)
		samples[i] = _soft_clip((crunch + ping1 + ping2) * 0.72, 1.3)
	return _make_wav(samples)


func _synth_bullet_impact_world() -> AudioStreamWAV:
	# Concrete/metal chip impact with subtle ricochet ping
	var sr: float = float(SFX_SAMPLE_RATE)
	var count: int = int(sr * 0.14)
	var samples: PackedFloat32Array = PackedFloat32Array()
	samples.resize(count)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 4043
	var lp: float = 0.0
	var phase: float = 0.0
	for i: int in range(count):
		var t: float = float(i) / sr
		var w: float = rng.randf_range(-1.0, 1.0)
		lp += (w - lp) * 0.35
		var thud: float = lp * exp(-t * 48.0) * 0.85
		var freq: float = lerpf(2800.0, 1200.0, minf(t / 0.09, 1.0))
		phase += TAU * freq / sr
		var zing: float = sin(phase) * exp(-t * 36.0) * 0.24
		samples[i] = _soft_clip((thud + zing) * 0.72, 1.35)
	return _make_wav(samples)


func _synth_footstep() -> AudioStreamWAV:
	# Textured concrete boot heel-thud + grit scuff
	var sr: float = float(SFX_SAMPLE_RATE)
	var count: int = int(sr * 0.11)
	var samples: PackedFloat32Array = PackedFloat32Array()
	samples.resize(count)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 5051
	var lp_thud: float = 0.0
	var lp_scuff: float = 0.0
	var phase: float = 0.0
	for i: int in range(count):
		var t: float = float(i) / sr
		var w: float = rng.randf_range(-1.0, 1.0)
		lp_thud += (w - lp_thud) * 0.06
		lp_scuff += (w - lp_scuff) * 0.32
		var f: float = lerpf(105.0, 52.0, minf(t / 0.06, 1.0))
		phase += TAU * f / sr
		var heel: float = (sin(phase) * 0.45 + lp_thud * 1.1) * exp(-t * 44.0)
		var scuff: float = (lp_scuff - lp_thud) * exp(-maxf(t - 0.015, 0.0) * 52.0) * 0.55
		samples[i] = _soft_clip((heel + scuff) * 0.65, 1.2)
	return _make_wav(samples)


func _synth_jump() -> AudioStreamWAV:
	# Crisp tactical boot push-off + subtle gear rustle
	var sr: float = float(SFX_SAMPLE_RATE)
	var count: int = int(sr * 0.13)
	var samples: PackedFloat32Array = PackedFloat32Array()
	samples.resize(count)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 5052
	var lp: float = 0.0
	var phase: float = 0.0
	for i: int in range(count):
		var t: float = float(i) / sr
		var w: float = rng.randf_range(-1.0, 1.0)
		lp += (w - lp) * 0.14
		var f: float = lerpf(90.0, 175.0, minf(t / 0.09, 1.0))
		phase += TAU * f / sr
		var env: float = sin(PI * minf(t / 0.13, 1.0)) * exp(-t * 14.0)
		samples[i] = (sin(phase) * 0.35 + lp * 0.85) * env * 0.65
	return _make_wav(samples)


func _synth_land() -> AudioStreamWAV:
	# Heavier dual-boot landing impact thump + grit
	var sr: float = float(SFX_SAMPLE_RATE)
	var count: int = int(sr * 0.18)
	var samples: PackedFloat32Array = PackedFloat32Array()
	samples.resize(count)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 5053
	var lp: float = 0.0
	var phase: float = 0.0
	for i: int in range(count):
		var t: float = float(i) / sr
		var w: float = rng.randf_range(-1.0, 1.0)
		lp += (w - lp) * 0.09
		var f: float = lerpf(115.0, 38.0, minf(t / 0.11, 1.0))
		phase += TAU * f / sr
		var thump: float = (sin(phase) * 0.72 + lp * 1.15) * exp(-t * 25.0)
		var grit: float = w * exp(-t * 75.0) * 0.25
		samples[i] = _soft_clip((thump + grit) * 0.78, 1.4)
	return _make_wav(samples)


func _synth_player_hurt() -> AudioStreamWAV:
	# Heavy armor thud + sharp brief shock crunch
	var sr: float = float(SFX_SAMPLE_RATE)
	var count: int = int(sr * 0.22)
	var samples: PackedFloat32Array = PackedFloat32Array()
	samples.resize(count)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 6061
	var lp: float = 0.0
	var phase: float = 0.0
	for i: int in range(count):
		var t: float = float(i) / sr
		var w: float = rng.randf_range(-1.0, 1.0)
		lp += (w - lp) * 0.18
		var f: float = lerpf(160.0, 48.0, minf(t / 0.14, 1.0))
		phase += TAU * f / sr
		var punch: float = (sin(phase) * 0.8 + lp * 0.9) * exp(-t * 18.0)
		var sting: float = sin(TAU * 420.0 * t) * exp(-t * 42.0) * 0.25
		samples[i] = _soft_clip((punch + sting) * 0.82, 1.6)
	return _make_wav(samples)


func _synth_low_health_beat() -> AudioStreamWAV:
	# Deep organic double-thump heartbeat (lub-dub)
	var sr: float = float(SFX_SAMPLE_RATE)
	var count: int = int(sr * 0.44)
	var samples: PackedFloat32Array = PackedFloat32Array()
	samples.resize(count)
	var p1: float = 0.0
	var p2: float = 0.0
	for i: int in range(count):
		var t: float = float(i) / sr
		var s: float = 0.0
		if t < 0.16:
			var f1: float = lerpf(72.0, 38.0, minf(t / 0.12, 1.0))
			p1 += TAU * f1 / sr
			var e1: float = minf(t / 0.012, 1.0) * exp(-t * 22.0)
			s += sin(p1) * e1 * 0.95
		if t >= 0.18 and t < 0.38:
			var t2: float = t - 0.18
			var f2: float = lerpf(62.0, 34.0, minf(t2 / 0.11, 1.0))
			p2 += TAU * f2 / sr
			var e2: float = minf(t2 / 0.012, 1.0) * exp(-t2 * 26.0)
			s += sin(p2) * e2 * 0.68
		samples[i] = _soft_clip(s, 1.25)
	return _make_wav(samples)


func _synth_enemy_spawn(is_grunt: bool) -> AudioStreamWAV:
	# 3D directional breach cue: deep mechanical drop horn (Grunt) vs fast cyber-chirp warp (Runner)
	var sr: float = float(SFX_SAMPLE_RATE)
	var dur: float = 0.38 if is_grunt else 0.28
	var count: int = int(sr * dur)
	var samples: PackedFloat32Array = PackedFloat32Array()
	samples.resize(count)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 7001 if is_grunt else 7002
	var phase: float = 0.0
	var lp: float = 0.0
	for i: int in range(count):
		var t: float = float(i) / sr
		var w: float = rng.randf_range(-1.0, 1.0)
		lp += (w - lp) * (0.12 if is_grunt else 0.35)
		if is_grunt:
			var f: float = lerpf(140.0, 68.0, minf(t / dur, 1.0))
			phase += TAU * f / sr
			var env: float = minf(t / 0.025, 1.0) * exp(-t * 6.5)
			var horn: float = sin(phase) * 0.7 + sin(phase * 2.0) * 0.28 + lp * 0.4
			samples[i] = _soft_clip(horn * env * 0.85, 1.5)
		else:
			var f: float = lerpf(420.0, 1280.0, minf(t / 0.16, 1.0))
			phase += TAU * f / sr
			var env: float = minf(t / 0.015, 1.0) * exp(-t * 10.0)
			var chirp: float = sin(phase) * 0.6 + sin(phase * 1.5) * 0.25 + lp * 0.35
			samples[i] = _soft_clip(chirp * env * 0.72, 1.35)
	return _make_wav(samples)


func _synth_enemy_warn(is_grunt: bool) -> AudioStreamWAV:
	# Clear 3D proximity warning: metallic heavy growl (Grunt) vs sharp serrated chitter-alert (Runner)
	var sr: float = float(SFX_SAMPLE_RATE)
	var dur: float = 0.32 if is_grunt else 0.24
	var count: int = int(sr * dur)
	var samples: PackedFloat32Array = PackedFloat32Array()
	samples.resize(count)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 7101 if is_grunt else 7102
	var phase: float = 0.0
	var lp: float = 0.0
	for i: int in range(count):
		var t: float = float(i) / sr
		var w: float = rng.randf_range(-1.0, 1.0)
		lp += (w - lp) * 0.22
		if is_grunt:
			var f: float = lerpf(165.0, 92.0, t / dur) + sin(TAU * 28.0 * t) * 14.0
			phase += TAU * f / sr
			var env: float = sin(PI * minf(t / dur, 1.0))
			var growl: float = sin(phase) * 0.6 + sin(phase * 2.02) * 0.35 + lp * 0.45
			samples[i] = _soft_clip(growl * env * 0.82, 1.65)
		else:
			var pulse: float = 0.55 + 0.45 * sin(TAU * 36.0 * t)
			var f: float = lerpf(780.0, 1420.0, t / dur)
			phase += TAU * f / sr
			var env: float = sin(PI * minf(t / dur, 1.0))
			var shriek: float = (sin(phase) * 0.55 + sin(phase * 1.48) * 0.3 + lp * 0.35) * pulse
			samples[i] = _soft_clip(shriek * env * 0.72, 1.45)
	return _make_wav(samples)


func _synth_enemy_windup(is_grunt: bool) -> AudioStreamWAV:
	# Unmistakable attack wind-up warning BEFORE damage lands!
	var sr: float = float(SFX_SAMPLE_RATE)
	var dur: float = 0.28 if is_grunt else 0.20
	var count: int = int(sr * dur)
	var samples: PackedFloat32Array = PackedFloat32Array()
	samples.resize(count)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 7201 if is_grunt else 7202
	var phase: float = 0.0
	var lp: float = 0.0
	for i: int in range(count):
		var t: float = float(i) / sr
		var progress: float = t / dur
		var w: float = rng.randf_range(-1.0, 1.0)
		lp += (w - lp) * 0.3
		if is_grunt:
			# Rising shock-hammer energy charge + heavy pneumatic hiss
			var f: float = lerpf(145.0, 420.0, progress * progress)
			phase += TAU * f / sr
			var env: float = minf(t / 0.02, 1.0) * (1.0 - maxf(progress - 0.85, 0.0) / 0.15)
			var sig: float = sin(phase) * 0.65 + sin(phase * 2.0) * 0.3 + lp * 0.45 * progress
			samples[i] = _soft_clip(sig * env * 0.86, 1.6)
		else:
			# Sharp twin-blade metallic unsheathe / high energy whine
			var f: float = lerpf(920.0, 2150.0, progress)
			phase += TAU * f / sr
			var env: float = minf(t / 0.015, 1.0) * (1.0 - maxf(progress - 0.82, 0.0) / 0.18)
			var sig: float = sin(phase) * 0.55 + sin(phase * 1.5) * 0.3 + (w - lp) * 0.38
			samples[i] = _soft_clip(sig * env * 0.78, 1.45)
	return _make_wav(samples)


func _synth_enemy_attack(is_grunt: bool) -> AudioStreamWAV:
	# Grunt: heavy shock-hammer slam; Runner: fast razor dual-blade slash
	var sr: float = float(SFX_SAMPLE_RATE)
	var dur: float = 0.30 if is_grunt else 0.19
	var count: int = int(sr * dur)
	var samples: PackedFloat32Array = PackedFloat32Array()
	samples.resize(count)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 7301 if is_grunt else 7302
	var phase: float = 0.0
	var lp: float = 0.0
	for i: int in range(count):
		var t: float = float(i) / sr
		var w: float = rng.randf_range(-1.0, 1.0)
		if is_grunt:
			lp += (w - lp) * 0.15
			var f: float = lerpf(190.0, 42.0, minf(t / 0.16, 1.0))
			phase += TAU * f / sr
			var slam: float = (sin(phase) * 0.85 + lp * 1.0) * exp(-t * 14.0)
			var spark: float = sin(TAU * 680.0 * t) * exp(-t * 45.0) * 0.35
			samples[i] = _soft_clip((slam + spark) * 0.9, 1.75)
		else:
			lp += (w - lp) * 0.42
			var f: float = lerpf(1650.0, 380.0, minf(t / 0.14, 1.0))
			phase += TAU * f / sr
			var env: float = sin(PI * minf(t / dur, 1.0)) * exp(-t * 8.0)
			var slash: float = (w - lp * 0.4) * 0.8 + sin(phase) * 0.45
			samples[i] = _soft_clip(slash * env * 0.85, 1.5)
	return _make_wav(samples)


func _synth_enemy_death(is_grunt: bool) -> AudioStreamWAV:
	# Grunt: heavy armor collapse + low power-down; Runner: high servo short-circuit + shatter
	var sr: float = float(SFX_SAMPLE_RATE)
	var dur: float = 0.46 if is_grunt else 0.34
	var count: int = int(sr * dur)
	var samples: PackedFloat32Array = PackedFloat32Array()
	samples.resize(count)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 7401 if is_grunt else 7402
	var phase: float = 0.0
	var lp: float = 0.0
	for i: int in range(count):
		var t: float = float(i) / sr
		var w: float = rng.randf_range(-1.0, 1.0)
		lp += (w - lp) * 0.2
		if is_grunt:
			var f: float = lerpf(260.0, 46.0, minf(t / 0.34, 1.0))
			phase += TAU * f / sr
			var powerdown: float = (sin(phase) * 0.65 + sin(phase * 2.0) * 0.25) * exp(-t * 6.5)
			var thud: float = 0.0
			if t >= 0.18:
				var tt: float = t - 0.18
				thud = (sin(TAU * 68.0 * tt) * 0.7 + lp * 0.85) * exp(-tt * 22.0)
			samples[i] = _soft_clip((powerdown + thud) * 0.8, 1.55)
		else:
			var f: float = lerpf(920.0, 140.0, minf(t / 0.28, 1.0)) + sin(TAU * 42.0 * t) * 45.0
			phase += TAU * f / sr
			var fizzle: float = (sin(phase) * 0.55 + (w - lp) * 0.45) * exp(-t * 9.5)
			samples[i] = _soft_clip(fizzle * 0.78, 1.45)
	return _make_wav(samples)


func _synth_enemy_step(is_grunt: bool) -> AudioStreamWAV:
	# 3D enemy footsteps: heavy armored stomp (Grunt) vs fast light metallic patter (Runner)
	var sr: float = float(SFX_SAMPLE_RATE)
	var dur: float = 0.13 if is_grunt else 0.075
	var count: int = int(sr * dur)
	var samples: PackedFloat32Array = PackedFloat32Array()
	samples.resize(count)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 7501 if is_grunt else 7502
	var lp: float = 0.0
	var phase: float = 0.0
	for i: int in range(count):
		var t: float = float(i) / sr
		var w: float = rng.randf_range(-1.0, 1.0)
		if is_grunt:
			lp += (w - lp) * 0.08
			var f: float = lerpf(92.0, 38.0, minf(t / 0.09, 1.0))
			phase += TAU * f / sr
			var stomp: float = (sin(phase) * 0.75 + lp * 0.9) * exp(-t * 32.0)
			var clank: float = sin(TAU * 520.0 * t) * exp(-t * 85.0) * 0.18
			samples[i] = _soft_clip((stomp + clank) * 0.72, 1.35)
		else:
			lp += (w - lp) * 0.35
			var click: float = (sin(TAU * 980.0 * t) * 0.35 + lp * 0.65) * exp(-t * 68.0)
			samples[i] = _soft_clip(click * 0.62, 1.2)
	return _make_wav(samples)


func _synth_pickup() -> AudioStreamWAV:
	# Medkit latch click + clean rising major triad heal chime
	var sr: float = float(SFX_SAMPLE_RATE)
	var count: int = int(sr * 0.34)
	var samples: PackedFloat32Array = PackedFloat32Array()
	samples.resize(count)
	for i: int in range(count):
		var t: float = float(i) / sr
		var s: float = 0.0
		if t < 0.05:
			s += sin(TAU * 1650.0 * t) * exp(-t * 120.0) * 0.3
		var n1: float = sin(TAU * 587.33 * t) * exp(-t * 14.0) * 0.45
		var n2: float = 0.0
		if t >= 0.075:
			var t2: float = t - 0.075
			n2 = (sin(TAU * 739.99 * t2) * 0.42 + sin(TAU * 1479.98 * t2) * 0.12) * exp(-t2 * 13.0)
		var n3: float = 0.0
		if t >= 0.15:
			var t3: float = t - 0.15
			n3 = (sin(TAU * 1174.66 * t3) * 0.48 + sin(TAU * 2349.32 * t3) * 0.12) * exp(-t3 * 10.5)
		samples[i] = (s + n1 + n2 + n3) * 0.72
	return _make_wav(samples)


func _synth_wave_start() -> AudioStreamWAV:
	# Authoritative sci-fi brass horn double-pulse for wave deployment
	var sr: float = float(SFX_SAMPLE_RATE)
	var count: int = int(sr * 0.58)
	var samples: PackedFloat32Array = PackedFloat32Array()
	samples.resize(count)
	for i: int in range(count):
		var t: float = float(i) / sr
		var freq: float = 293.66 if t < 0.22 else 440.0
		var lt: float = t if t < 0.22 else (t - 0.22)
		var env: float = minf(lt / 0.018, 1.0) * exp(-lt * 5.8)
		var brass: float = (
			sin(TAU * freq * t) * 0.55
			+ sin(TAU * freq * 2.0 * t) * 0.26
			+ sin(TAU * freq * 1.5 * t) * 0.18
			+ sin(TAU * freq * 0.5 * t) * 0.24
		)
		samples[i] = _soft_clip(brass * env * 0.72, 1.35)
	return _make_wav(samples)


func _synth_break_tick() -> AudioStreamWAV:
	# Crisp tactical HUD countdown blip for 3..2..1
	var sr: float = float(SFX_SAMPLE_RATE)
	var count: int = int(sr * 0.085)
	var samples: PackedFloat32Array = PackedFloat32Array()
	samples.resize(count)
	for i: int in range(count):
		var t: float = float(i) / sr
		var env: float = minf(t / 0.005, 1.0) * exp(-t * 42.0)
		samples[i] = (sin(TAU * 987.77 * t) * 0.65 + sin(TAU * 1975.53 * t) * 0.2) * env * 0.6
	return _make_wav(samples)


func _synth_win() -> AudioStreamWAV:
	# Heroic harmonic victory fanfare chord progression
	var sr: float = float(SFX_SAMPLE_RATE)
	var notes: PackedFloat32Array = [523.25, 659.25, 783.99, 1046.5]
	var note_len: float = 0.15
	var count: int = int(sr * (note_len * notes.size() + 0.45))
	var samples: PackedFloat32Array = PackedFloat32Array()
	samples.resize(count)
	for i: int in range(count):
		var t: float = float(i) / sr
		var idx: int = mini(int(t / note_len), notes.size() - 1)
		var lt: float = t - float(idx) * note_len
		var freq: float = notes[idx]
		var decay: float = 3.2 if idx == notes.size() - 1 else 7.5
		var env: float = minf(lt / 0.015, 1.0) * exp(-lt * decay)
		var sig: float = (
			sin(TAU * freq * t) * 0.55
			+ sin(TAU * freq * 1.5 * t) * 0.2
			+ sin(TAU * freq * 0.5 * t) * 0.25
		)
		samples[i] = _soft_clip(sig * env * 0.72, 1.25)
	return _make_wav(samples)


func _synth_lose() -> AudioStreamWAV:
	# Heavy somber descending defeat motif
	var sr: float = float(SFX_SAMPLE_RATE)
	var notes: PackedFloat32Array = [349.23, 311.13, 277.18, 220.0]
	var note_len: float = 0.20
	var count: int = int(sr * (note_len * notes.size() + 0.45))
	var samples: PackedFloat32Array = PackedFloat32Array()
	samples.resize(count)
	for i: int in range(count):
		var t: float = float(i) / sr
		var idx: int = mini(int(t / note_len), notes.size() - 1)
		var lt: float = t - float(idx) * note_len
		var freq: float = notes[idx]
		var decay: float = 3.0 if idx == notes.size() - 1 else 6.0
		var env: float = minf(lt / 0.02, 1.0) * exp(-lt * decay)
		var sig: float = (
			sin(TAU * freq * t) * 0.58
			+ sin(TAU * freq * 0.5 * t) * 0.34
			+ sin(TAU * freq * 2.0 * t) * 0.12
		)
		samples[i] = _soft_clip(sig * env * 0.72, 1.3)
	return _make_wav(samples)


func _build_fallback_music(state: MusicState) -> AudioStreamWAV:
	match state:
		MusicState.COMBAT:
			return _synth_music_combat()
		MusicState.BREAK:
			return _synth_music_break()
		_:
			return _synth_music_menu()


func _synth_music_combat() -> AudioStreamWAV:
	# Seamless 2-bar 128 BPM industrial tactical FPS loop (3.75 s)
	var sr: float = float(MUSIC_SAMPLE_RATE)
	var bpm: float = 128.0
	var step_sec: float = 60.0 / bpm / 4.0  # 16th note
	var total_steps: int = 32               # 2 bars
	var total_sec: float = step_sec * float(total_steps)
	var count: int = int(roundf(total_sec * sr))
	var samples: PackedFloat32Array = PackedFloat32Array()
	samples.resize(count)

	# D minor driving bass pattern (Hz)
	var bass_notes: PackedFloat32Array = [
		73.42, 73.42, 146.83, 73.42, 87.31, 73.42, 98.00, 87.31,
		73.42, 73.42, 146.83, 73.42, 110.00, 98.00, 87.31, 65.41,
		73.42, 73.42, 146.83, 73.42, 87.31, 73.42, 98.00, 110.00,
		116.54, 110.00, 98.00, 87.31, 82.41, 73.42, 65.41, 73.42,
	]
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 9001
	var bass_phase: float = 0.0
	var lp_bass: float = 0.0
	var hp_prev: float = 0.0

	for i: int in range(count):
		var t: float = float(i) / sr
		var step_f: float = t / step_sec
		var step_idx: int = mini(int(step_f), total_steps - 1)
		var st: float = (step_f - float(step_idx)) * step_sec
		var w: float = rng.randf_range(-1.0, 1.0)

		# Driving synth bass (filtered pseudo-saw)
		var b_freq: float = bass_notes[step_idx]
		bass_phase = fmod(bass_phase + b_freq / sr, 1.0)
		var saw: float = (bass_phase * 2.0 - 1.0)
		lp_bass += (saw - lp_bass) * 0.22
		var bass_env: float = exp(-st * 11.0)
		var bass: float = lp_bass * bass_env * 0.42

		# Punchy 4-on-the-floor kick (every 4 steps)
		var kick: float = 0.0
		if step_idx % 4 == 0:
			var kf: float = lerpf(135.0, 42.0, minf(st / 0.08, 1.0))
			kick = sin(TAU * kf * st) * exp(-st * 26.0) * 0.62

		# Crisp snare on steps 4, 12, 20, 28
		var snare: float = 0.0
		if step_idx % 8 == 4:
			snare = (w * 0.55 + sin(TAU * 195.0 * st) * 0.35) * exp(-st * 28.0) * 0.42

		# Tight off-beat 16th hi-hat
		var hp: float = w - hp_prev * 0.82
		hp_prev = w
		var hat_gain: float = 0.16 if (step_idx % 2 == 1) else 0.08
		var hat: float = hp * exp(-st * 75.0) * hat_gain

		# Subtle dark lead ostinato accent
		var lead_freq: float = 293.66 if step_idx < 16 else (349.23 if step_idx < 24 else 329.63)
		var lead: float = sin(TAU * lead_freq * t) * 0.08 * (0.5 + 0.5 * sin(TAU * 2.0 * t / total_sec))

		samples[i] = _soft_clip(bass + kick + snare + hat + lead, 1.25) * 0.72

	return _make_wav(samples, MUSIC_SAMPLE_RATE, true)


func _synth_music_break() -> AudioStreamWAV:
	# Calm 4-second tactical intermission synth pad + soft crystalline arpeggio
	var sr: float = float(MUSIC_SAMPLE_RATE)
	var total_sec: float = 4.0
	var count: int = int(total_sec * sr)
	var samples: PackedFloat32Array = PackedFloat32Array()
	samples.resize(count)

	# D minor 9 gentle arpeggio (8 half-second pulses)
	var arp: PackedFloat32Array = [293.66, 349.23, 440.0, 523.25, 659.25, 523.25, 440.0, 349.23]
	var step_sec: float = 0.5

	for i: int in range(count):
		var t: float = float(i) / sr
		var swell: float = 0.72 + 0.28 * sin(TAU * t / total_sec)

		# Warm breathing pad (D3 + A3 + F4 + E4) — integer cycle frequencies for clickless loop
		var pad: float = (
			sin(TAU * 146.75 * t) * 0.30
			+ sin(TAU * 220.0 * t) * 0.22
			+ sin(TAU * 349.25 * t) * 0.16
			+ sin(TAU * 329.5 * t) * 0.12
		) * swell * 0.45

		# Soft plucked tactical beacon arpeggio
		var step_idx: int = mini(int(t / step_sec), arp.size() - 1)
		var st: float = t - float(step_idx) * step_sec
		var af: float = arp[step_idx]
		var arp_env: float = minf(st / 0.015, 1.0) * exp(-st * 6.5)
		var pluck: float = (sin(TAU * af * t) * 0.65 + sin(TAU * af * 2.0 * t) * 0.18) * arp_env * 0.26

		# Gentle low sub breath
		var sub: float = sin(TAU * 73.5 * t) * (0.55 + 0.45 * cos(TAU * t / total_sec)) * 0.24

		samples[i] = _soft_clip(pad + pluck + sub, 1.1) * 0.68

	return _make_wav(samples, MUSIC_SAMPLE_RATE, true)


func _synth_music_menu() -> AudioStreamWAV:
	# Atmospheric dark sci-fi drone with subtle pulse (4-second seamless loop)
	var sr: float = float(MUSIC_SAMPLE_RATE)
	var total_sec: float = 4.0
	var count: int = int(total_sec * sr)
	var samples: PackedFloat32Array = PackedFloat32Array()
	samples.resize(count)

	for i: int in range(count):
		var t: float = float(i) / sr
		var pulse: float = 0.65 + 0.35 * sin(TAU * 2.0 * t / total_sec)
		var shimmer: float = 0.6 + 0.4 * sin(TAU * t / total_sec)
		var drone: float = (
			sin(TAU * 73.5 * t) * 0.38
			+ sin(TAU * 110.0 * t) * 0.26 * pulse
			+ sin(TAU * 147.0 * t) * 0.20
			+ sin(TAU * 293.5 * t) * 0.10 * shimmer
		)
		samples[i] = _soft_clip(drone, 1.15) * 0.58

	return _make_wav(samples, MUSIC_SAMPLE_RATE, true)
