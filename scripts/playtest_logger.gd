class_name PlaytestLogger
extends RefCounted

const LOG_DIR: String = "user://playtest_logs"
const CSV_PATH: String = "user://playtest_logs/playtest_log.csv"
const CSV_HEADER: String = "timestamp,run_id,mode,wave,biome,enemies_total,time_sec,damage_taken,healed,shots,hits,kills,accuracy_pct,end_hp,end_ammo,died,session_deaths"

var enabled: bool = true
var save_csv: bool = true

var session_deaths: int = 0

var _run_id: int = 0
var _run_active: bool = false
var _run_mode: String = "NORMAL"
var _wave_active: bool = false

var _wave_number: int = 0
var _wave_biome: String = ""
var _wave_enemies_total: int = 0
var _wave_time_sec: float = 0.0
var _wave_damage_taken: int = 0
var _wave_healed: int = 0
var _wave_shots: int = 0
var _wave_hits: int = 0
var _wave_kills: int = 0

var _run_records: Array[Dictionary] = []


func start_run(is_endless: bool) -> void:
	if not enabled:
		return
	_run_id += 1
	_run_active = true
	_run_mode = "ENDLESS" if is_endless else "NORMAL"
	_wave_active = false
	_run_records.clear()
	print("\n[PLAYTEST] === RUN #%d STARTED (%s) | Session Deaths: %d ===" % [_run_id, _run_mode, session_deaths])


func start_wave(wave_number: int, total_enemies: int, biome_name: String) -> void:
	if not enabled or not _run_active:
		return
	_wave_active = true
	_wave_number = wave_number
	_wave_biome = biome_name
	_wave_enemies_total = total_enemies
	_wave_time_sec = 0.0
	_wave_damage_taken = 0
	_wave_healed = 0
	_wave_shots = 0
	_wave_hits = 0
	_wave_kills = 0


func tick_wave_time(delta: float) -> void:
	if not enabled or not _run_active or not _wave_active:
		return
	_wave_time_sec += delta


func record_shot() -> void:
	if not enabled or not _run_active or not _wave_active:
		return
	_wave_shots += 1


func record_hit(killed: bool) -> void:
	if not enabled or not _run_active or not _wave_active:
		return
	_wave_hits += 1
	if killed:
		_wave_kills += 1


func record_damage_taken(amount: int) -> void:
	if not enabled or not _run_active or not _wave_active or amount <= 0:
		return
	_wave_damage_taken += amount


func record_healed(amount: int) -> void:
	if not enabled or not _run_active or not _wave_active or amount <= 0:
		return
	_wave_healed += amount


func end_wave(cleared: bool, end_hp: int, end_ammo: int) -> void:
	if not enabled or not _run_active or not _wave_active:
		return

	_wave_active = false
	var died_flag: int = 0 if cleared else 1
	if not cleared:
		session_deaths += 1

	var acc: float = (float(_wave_hits) / float(_wave_shots) * 100.0) if _wave_shots > 0 else 0.0
	var rec: Dictionary = {
		"timestamp": Time.get_datetime_string_from_system(),
		"run_id": _run_id,
		"mode": _run_mode,
		"wave": _wave_number,
		"biome": _wave_biome,
		"enemies_total": _wave_enemies_total,
		"time_sec": _wave_time_sec,
		"damage_taken": _wave_damage_taken,
		"healed": _wave_healed,
		"shots": _wave_shots,
		"hits": _wave_hits,
		"kills": _wave_kills,
		"accuracy_pct": acc,
		"end_hp": end_hp,
		"end_ammo": end_ammo,
		"died": died_flag,
		"session_deaths": session_deaths,
	}
	_run_records.append(rec)

	var status_tag: String = "CLEARED" if cleared else "DIED"
	print("[PLAYTEST] W%02d (%s) [%s] | Time: %.1fs | DmgTaken: %d (Heal +%d) | Shots: %d | Hits: %d (%.1f%%) | EndHP: %d | AmmoLeft: %d" % [
		_wave_number,
		_wave_biome,
		status_tag,
		_wave_time_sec,
		_wave_damage_taken,
		_wave_healed,
		_wave_shots,
		_wave_hits,
		acc,
		end_hp,
		end_ammo,
	])

	if save_csv:
		_append_csv_row(rec)


func finish_run(outcome: String, current_hp: int, current_ammo_total: int) -> void:
	if not enabled or not _run_active:
		return

	if _wave_active and outcome == "DEATH":
		end_wave(false, current_hp, current_ammo_total)
	elif _wave_active and outcome == "ABORTED":
		_wave_active = false

	_run_active = false
	_print_run_summary(outcome)


func _print_run_summary(outcome: String) -> void:
	var total_time: float = 0.0
	var total_dmg: int = 0
	var total_heal: int = 0
	var total_shots: int = 0
	var total_hits: int = 0
	var total_kills: int = 0
	var run_deaths: int = 0

	print("\n[PLAYTEST] ================= RUN #%d SUMMARY (%s — %s) =================" % [_run_id, _run_mode, outcome])
	print("[PLAYTEST] Wave | Biome               |  Time | DmgIn | Heal | Shots | Hits |  Acc%% | EndHP | Ammo | Result")
	for rec: Dictionary in _run_records:
		var t: float = float(rec["time_sec"])
		var dmg: int = int(rec["damage_taken"])
		var heal: int = int(rec["healed"])
		var shots: int = int(rec["shots"])
		var hits: int = int(rec["hits"])
		var kills: int = int(rec["kills"])
		var died_val: int = int(rec["died"])

		total_time += t
		total_dmg += dmg
		total_heal += heal
		total_shots += shots
		total_hits += hits
		total_kills += kills
		run_deaths += died_val

		print("[PLAYTEST]  W%02d | %-19s | %4.1fs | %5d | %4d | %5d | %4d | %5.1f | %5d | %4d | %s" % [
			int(rec["wave"]),
			str(rec["biome"]).left(19),
			t,
			dmg,
			heal,
			shots,
			hits,
			float(rec["accuracy_pct"]),
			int(rec["end_hp"]),
			int(rec["end_ammo"]),
			"DIED" if died_val == 1 else "OK",
		])

	var avg_acc: float = (float(total_hits) / float(total_shots) * 100.0) if total_shots > 0 else 0.0
	var avg_wave_time: float = (total_time / float(_run_records.size())) if not _run_records.is_empty() else 0.0
	print("[PLAYTEST] TOTALS -> Waves: %d | CombatTime: %.1fs (Avg %.1fs/w) | DmgTaken: %d | Heal: +%d | Shots: %d | Hits: %d (%.1f%%) | Kills: %d | Deaths(Run/Session): %d/%d" % [
		_run_records.size(),
		total_time,
		avg_wave_time,
		total_dmg,
		total_heal,
		total_shots,
		total_hits,
		avg_acc,
		total_kills,
		run_deaths,
		session_deaths,
	])
	if save_csv:
		print("[PLAYTEST] CSV Log: %s" % ProjectSettings.globalize_path(CSV_PATH))
	print("[PLAYTEST] ================================================================\n")


func _append_csv_row(rec: Dictionary) -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(LOG_DIR))
	var needs_header: bool = not FileAccess.file_exists(CSV_PATH)
	var file: FileAccess
	if needs_header:
		file = FileAccess.open(CSV_PATH, FileAccess.WRITE)
		if file == null:
			push_warning("PlaytestLogger: Could not create %s" % CSV_PATH)
			return
		file.store_line(CSV_HEADER)
	else:
		file = FileAccess.open(CSV_PATH, FileAccess.READ_WRITE)
		if file == null:
			push_warning("PlaytestLogger: Could not open %s" % CSV_PATH)
			return
		file.seek_end()

	var row: String = "%s,%d,%s,%d,\"%s\",%d,%.2f,%d,%d,%d,%d,%d,%.1f,%d,%d,%d,%d" % [
		str(rec["timestamp"]),
		int(rec["run_id"]),
		str(rec["mode"]),
		int(rec["wave"]),
		str(rec["biome"]).replace("\"", "'"),
		int(rec["enemies_total"]),
		float(rec["time_sec"]),
		int(rec["damage_taken"]),
		int(rec["healed"]),
		int(rec["shots"]),
		int(rec["hits"]),
		int(rec["kills"]),
		float(rec["accuracy_pct"]),
		int(rec["end_hp"]),
		int(rec["end_ammo"]),
		int(rec["died"]),
		int(rec["session_deaths"]),
	]
	file.store_line(row)
	file.close()
