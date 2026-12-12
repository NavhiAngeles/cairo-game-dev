extends Node

const BUS_MASTER: StringName = &"Master"
const BUS_MUSIC: StringName = &"Music"
const BUS_SFX: StringName = &"SFX"

const SFX_DIR: String = "res://assets/audio/sfx/"
const MUSIC_PATHS: PackedStringArray = [
	"res://assets/audio/music/arena_theme.ogg",
	"res://assets/audio/music/arena_theme.wav",
]

const SFX_NAMES: PackedStringArray = [
	"shoot",
	"reload",
	"empty_click",
	"footstep",
	"enemy_attack",
	"enemy_death",
	"pickup",
	"wave_start",
	"win",
	"lose",
]

const SYNTH_SAMPLE_RATE: int = 22050
const SFX_2D_POOL_SIZE: int = 12
const SFX_3D_POOL_SIZE: int = 8

var use_procedural_fallback: bool = true

var _streams: Dictionary = {}
var _music_player: AudioStreamPlayer = null
var _sfx_2d_pool: Array[AudioStreamPlayer] = []
var _sfx_3d_pool: Array[AudioStreamPlayer3D] = []
var _sfx_2d_cursor: int = 0
var _sfx_3d_cursor: int = 0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_load_all_sfx()
	_setup_audio_pools()
	_setup_music_player()


func get_stream(sfx_name: String) -> AudioStream:
	return _streams.get(sfx_name, null) as AudioStream


func play_sfx(sfx_name: String, pitch_min: float = 1.0, pitch_max: float = 1.0, volume_db: float = 0.0) -> void:
	var stream: AudioStream = get_stream(sfx_name)
	if stream == null or _sfx_2d_pool.is_empty():
		return

	var player: AudioStreamPlayer = _acquire_2d_player()
	player.stream = stream
	player.bus = _resolve_bus(BUS_SFX)
	player.volume_db = volume_db
	player.pitch_scale = randf_range(pitch_min, pitch_max)
	player.play()


func play_sfx_3d(
	sfx_name: String,
	world_position: Vector3,
	_parent_node: Node = null,
	pitch_min: float = 1.0,
	pitch_max: float = 1.0,
	volume_db: float = 0.0,
	unit_size: float = 7.0,
	max_distance: float = 40.0
) -> void:
	var stream: AudioStream = get_stream(sfx_name)
	if stream == null or _sfx_3d_pool.is_empty():
		return

	var player_3d: AudioStreamPlayer3D = _acquire_3d_player()
	player_3d.stream = stream
	player_3d.bus = _resolve_bus(BUS_SFX)
	player_3d.volume_db = volume_db
	player_3d.pitch_scale = randf_range(pitch_min, pitch_max)
	player_3d.unit_size = unit_size
	player_3d.max_distance = max_distance
	player_3d.global_position = world_position
	player_3d.play()


func play_music() -> void:
	if _music_player == null or _music_player.stream == null:
		return
	if not _music_player.playing:
		_music_player.play()


func stop_music() -> void:
	if _music_player != null and _music_player.playing:
		_music_player.stop()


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
		player_3d.process_mode = Node.PROCESS_MODE_PAUSABLE
		add_child(player_3d)
		_sfx_3d_pool.append(player_3d)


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
		elif use_procedural_fallback:
			_streams[sfx_name] = _build_fallback_sfx(sfx_name)


func _try_load_sfx_file(sfx_name: String) -> AudioStream:
	for ext: String in [".wav", ".ogg"]:
		var full_path: String = SFX_DIR + sfx_name + ext
		if ResourceLoader.exists(full_path):
			var res: Resource = ResourceLoader.load(full_path)
			if res is AudioStream:
				return res as AudioStream
	return null


func _setup_music_player() -> void:
	_music_player = AudioStreamPlayer.new()
	_music_player.bus = _resolve_bus(BUS_MUSIC)
	add_child(_music_player)

	for path: String in MUSIC_PATHS:
		if ResourceLoader.exists(path):
			var res: Resource = ResourceLoader.load(path)
			if res is AudioStream:
				_music_player.stream = res as AudioStream
				_music_player.play()
				return


func _build_fallback_sfx(sfx_name: String) -> AudioStreamWAV:
	match sfx_name:
		"shoot":
			return _synth_shoot()
		"reload":
			return _synth_reload()
		"empty_click":
			return _synth_empty_click()
		"footstep":
			return _synth_footstep()
		"enemy_attack":
			return _synth_enemy_attack()
		"enemy_death":
			return _synth_enemy_death()
		"pickup":
			return _synth_pickup()
		"wave_start":
			return _synth_wave_start()
		"win":
			return _synth_win()
		"lose":
			return _synth_lose()
		_:
			return _synth_empty_click()


func _make_wav(samples: PackedFloat32Array) -> AudioStreamWAV:
	var byte_data: PackedByteArray = PackedByteArray()
	byte_data.resize(samples.size() * 2)
	for i: int in range(samples.size()):
		var clamped: float = clampf(samples[i], -1.0, 1.0)
		var pcm: int = clampi(roundi(clamped * 32767.0), -32768, 32767)
		byte_data.encode_s16(i * 2, pcm)

	var wav: AudioStreamWAV = AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = SYNTH_SAMPLE_RATE
	wav.stereo = false
	wav.data = byte_data
	return wav


func _synth_shoot() -> AudioStreamWAV:
	var count: int = int(SYNTH_SAMPLE_RATE * 0.16)
	var samples: PackedFloat32Array = PackedFloat32Array()
	samples.resize(count)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 101
	var phase: float = 0.0
	for i: int in range(count):
		var t: float = float(i) / float(SYNTH_SAMPLE_RATE)
		var env: float = exp(-t * 28.0)
		var freq: float = lerpf(210.0, 55.0, minf(t / 0.1, 1.0))
		phase += TAU * freq / float(SYNTH_SAMPLE_RATE)
		var punch: float = sin(phase) * 0.65
		var crack: float = rng.randf_range(-1.0, 1.0) * exp(-t * 42.0) * 0.75
		samples[i] = (punch + crack) * env * 0.7
	return _make_wav(samples)


func _synth_reload() -> AudioStreamWAV:
	var count: int = int(SYNTH_SAMPLE_RATE * 0.35)
	var samples: PackedFloat32Array = PackedFloat32Array()
	samples.resize(count)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 202
	for i: int in range(count):
		var t: float = float(i) / float(SYNTH_SAMPLE_RATE)
		var s: float = 0.0
		if t < 0.08:
			s += (sin(TAU * 620.0 * t) * 0.5 + rng.randf_range(-0.4, 0.4)) * exp(-t * 55.0)
		if t >= 0.16 and t < 0.28:
			var lt: float = t - 0.16
			s += (sin(TAU * 920.0 * lt) * 0.6 + rng.randf_range(-0.3, 0.3)) * exp(-lt * 48.0)
		samples[i] = s * 0.55
	return _make_wav(samples)


func _synth_empty_click() -> AudioStreamWAV:
	var count: int = int(SYNTH_SAMPLE_RATE * 0.07)
	var samples: PackedFloat32Array = PackedFloat32Array()
	samples.resize(count)
	for i: int in range(count):
		var t: float = float(i) / float(SYNTH_SAMPLE_RATE)
		samples[i] = sin(TAU * 1450.0 * t) * exp(-t * 95.0) * 0.45
	return _make_wav(samples)


func _synth_footstep() -> AudioStreamWAV:
	var count: int = int(SYNTH_SAMPLE_RATE * 0.09)
	var samples: PackedFloat32Array = PackedFloat32Array()
	samples.resize(count)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 303
	for i: int in range(count):
		var t: float = float(i) / float(SYNTH_SAMPLE_RATE)
		var env: float = exp(-t * 48.0)
		var thud: float = sin(TAU * 115.0 * t) * 0.6
		var grit: float = rng.randf_range(-0.35, 0.35)
		samples[i] = (thud + grit) * env * 0.32
	return _make_wav(samples)


func _synth_enemy_attack() -> AudioStreamWAV:
	var count: int = int(SYNTH_SAMPLE_RATE * 0.22)
	var samples: PackedFloat32Array = PackedFloat32Array()
	samples.resize(count)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 404
	var phase: float = 0.0
	for i: int in range(count):
		var t: float = float(i) / float(SYNTH_SAMPLE_RATE)
		var env: float = sin(PI * minf(t / 0.22, 1.0)) * exp(-t * 8.0)
		var freq: float = lerpf(280.0, 110.0, t / 0.22)
		phase += TAU * freq / float(SYNTH_SAMPLE_RATE)
		var rasp: float = sin(phase) * 0.65 + rng.randf_range(-0.45, 0.45)
		samples[i] = rasp * env * 0.65
	return _make_wav(samples)


func _synth_enemy_death() -> AudioStreamWAV:
	var count: int = int(SYNTH_SAMPLE_RATE * 0.32)
	var samples: PackedFloat32Array = PackedFloat32Array()
	samples.resize(count)
	var phase: float = 0.0
	for i: int in range(count):
		var t: float = float(i) / float(SYNTH_SAMPLE_RATE)
		var env: float = exp(-t * 9.5)
		var freq: float = lerpf(360.0, 75.0, t / 0.32)
		phase += TAU * freq / float(SYNTH_SAMPLE_RATE)
		samples[i] = (sin(phase) * 0.65 + sin(phase * 2.0) * 0.25) * env * 0.6
	return _make_wav(samples)


func _synth_pickup() -> AudioStreamWAV:
	var count: int = int(SYNTH_SAMPLE_RATE * 0.26)
	var samples: PackedFloat32Array = PackedFloat32Array()
	samples.resize(count)
	for i: int in range(count):
		var t: float = float(i) / float(SYNTH_SAMPLE_RATE)
		var freq: float = 587.33 if t < 0.11 else 880.0
		var lt: float = t if t < 0.11 else (t - 0.11)
		samples[i] = sin(TAU * freq * t) * exp(-lt * 16.0) * 0.48
	return _make_wav(samples)


func _synth_wave_start() -> AudioStreamWAV:
	var count: int = int(SYNTH_SAMPLE_RATE * 0.45)
	var samples: PackedFloat32Array = PackedFloat32Array()
	samples.resize(count)
	for i: int in range(count):
		var t: float = float(i) / float(SYNTH_SAMPLE_RATE)
		var freq: float = 330.0 if t < 0.18 else 440.0
		var lt: float = t if t < 0.18 else (t - 0.18)
		var env: float = minf(lt / 0.02, 1.0) * exp(-lt * 7.0)
		samples[i] = (sin(TAU * freq * t) * 0.7 + sin(TAU * freq * 1.5 * t) * 0.25) * env * 0.5
	return _make_wav(samples)


func _synth_win() -> AudioStreamWAV:
	var notes: PackedFloat32Array = [523.25, 659.25, 783.99, 1046.5]
	var note_len: float = 0.14
	var count: int = int(SYNTH_SAMPLE_RATE * (note_len * notes.size() + 0.18))
	var samples: PackedFloat32Array = PackedFloat32Array()
	samples.resize(count)
	for i: int in range(count):
		var t: float = float(i) / float(SYNTH_SAMPLE_RATE)
		var idx: int = mini(int(t / note_len), notes.size() - 1)
		var lt: float = t - float(idx) * note_len
		var freq: float = notes[idx]
		var env: float = minf(lt / 0.015, 1.0) * exp(-lt * 8.0)
		samples[i] = sin(TAU * freq * t) * env * 0.48
	return _make_wav(samples)


func _synth_lose() -> AudioStreamWAV:
	var notes: PackedFloat32Array = [392.0, 349.23, 311.13, 261.63]
	var note_len: float = 0.18
	var count: int = int(SYNTH_SAMPLE_RATE * (note_len * notes.size() + 0.22))
	var samples: PackedFloat32Array = PackedFloat32Array()
	samples.resize(count)
	for i: int in range(count):
		var t: float = float(i) / float(SYNTH_SAMPLE_RATE)
		var idx: int = mini(int(t / note_len), notes.size() - 1)
		var lt: float = t - float(idx) * note_len
		var freq: float = notes[idx]
		var env: float = minf(lt / 0.015, 1.0) * exp(-lt * 6.5)
		samples[i] = (sin(TAU * freq * t) * 0.75 + sin(TAU * freq * 0.5 * t) * 0.25) * env * 0.5
	return _make_wav(samples)
