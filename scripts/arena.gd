class_name Arena
extends Node3D

signal terrain_changed(terrain_name: String)

enum TerrainTheme {
	INDUSTRIAL_OUTPOST,
	DESERT_CANYON,
	ARCTIC_CRYO_BASE,
	VOLCANIC_FOUNDRY,
	JUNGLE_RUINS,
}

enum QualityPreset {
	LOW,
	MEDIUM,
	HIGH,
}

@export_group("Wave Terrain Randomization")
@export var randomize_terrain_each_wave: bool = true
@export var animate_cover_shift: bool = true

@export_group("Atmosphere & Motion")
@export var enable_procedural_surface_detail: bool = true
@export var radar_spin_speed_deg: float = 28.0
@export var beacon_pulse_speed: float = 2.4

@onready var world_env: WorldEnvironment = $Environment/WorldEnvironment
@onready var sun_light: DirectionalLight3D = $Environment/DirectionalLight3D
@onready var nav_region: NavigationRegion3D = $NavigationRegion3D
@onready var level_geometry: Node3D = $NavigationRegion3D/LevelGeometry
@onready var cover_blocks: Node3D = $NavigationRegion3D/LevelGeometry/CoverBlocks
@onready var environment_details: Node3D = $EnvironmentDetails
@onready var ground_markings: Node3D = $EnvironmentDetails/GroundMarkings
@onready var radar_dish_pivot: Node3D = get_node_or_null("EnvironmentDetails/Landmark_NorthTower/RadarDishPivot") as Node3D

var current_theme: TerrainTheme = TerrainTheme.INDUSTRIAL_OUTPOST
var current_terrain_name: String = "Industrial Outpost"
var current_quality: QualityPreset = QualityPreset.MEDIUM

var _terrain_bag: Array[int] = []
var _last_theme_id: int = -1
var _beacon_lights: Array[OmniLight3D] = []
var _beacon_base_energies: Array[float] = []
var _accent_spots: Array[SpotLight3D] = []
var _procedural_materials: Array[StandardMaterial3D] = []
var _beacon_time: float = 0.0

var _materials_by_role: Dictionary = {}
var _cover_rest_y: Dictionary = {}
var _cover_mesh_rest_y: Dictionary = {}
var _cover_shift_tweens: Array[Tween] = []
var _biome_decor_root: Node3D = null


func _ready() -> void:
	_biome_decor_root = Node3D.new()
	_biome_decor_root.name = "BiomeDecorations"
	environment_details.add_child(_biome_decor_root)

	_cache_cover_rest_transforms()
	_cache_material_roles()
	_disable_unnecessary_shadow_casters()
	if enable_procedural_surface_detail:
		_apply_procedural_surface_detail()
	_cache_landmark_lights()
	apply_quality_preset(current_quality)
	reset_terrain_bag()
	call_deferred("_ensure_navmesh_baked")


func _process(delta: float) -> void:
	if radar_dish_pivot != null:
		radar_dish_pivot.rotate_y(deg_to_rad(radar_spin_speed_deg) * delta)

	if not _beacon_lights.is_empty():
		_beacon_time += delta * beacon_pulse_speed
		for i: int in range(_beacon_lights.size()):
			var light: OmniLight3D = _beacon_lights[i]
			if is_instance_valid(light):
				var wave: float = 0.88 + 0.12 * sin(_beacon_time + float(i) * 1.4)
				light.light_energy = _beacon_base_energies[i] * wave


func reset_terrain_bag() -> void:
	_terrain_bag.clear()
	for i: int in range(TerrainTheme.size()):
		_terrain_bag.append(i)
	_terrain_bag.shuffle()
	# Avoid repeating the exact same terrain back-to-back across restarts
	if _terrain_bag.size() > 1 and _terrain_bag[_terrain_bag.size() - 1] == _last_theme_id:
		var tmp: int = _terrain_bag[0]
		_terrain_bag[0] = _terrain_bag[_terrain_bag.size() - 1]
		_terrain_bag[_terrain_bag.size() - 1] = tmp


func randomize_terrain_for_wave(player: Node3D = null) -> String:
	if not randomize_terrain_each_wave:
		return current_terrain_name

	if _terrain_bag.is_empty():
		reset_terrain_bag()

	var next_id: int = int(_terrain_bag.pop_back())
	var next_theme: TerrainTheme = next_id
	apply_terrain_theme(next_theme, player, animate_cover_shift)
	return current_terrain_name


func apply_terrain_theme(theme: TerrainTheme, player: Node3D = null, animate_shift: bool = true) -> void:
	current_theme = theme
	_last_theme_id = int(theme)
	current_terrain_name = _get_theme_display_name(theme)

	_clear_bullet_marks()
	_apply_cover_layout(theme, animate_shift)
	_ensure_player_clear_of_cover(player)
	_apply_theme_palette_and_lighting(theme)
	_rebuild_biome_decorations(theme)
	apply_quality_preset(current_quality)
	_rebake_navigation_now()

	terrain_changed.emit(current_terrain_name)


func apply_quality_preset(preset: QualityPreset) -> void:
	current_quality = preset
	var vp: Viewport = get_viewport()
	var env: Environment = world_env.environment if world_env != null else null

	match preset:
		QualityPreset.LOW:
			if vp != null:
				vp.msaa_3d = Viewport.MSAA_DISABLED
				vp.positional_shadow_atlas_size = 0
			RenderingServer.directional_shadow_atlas_set_size(1024, true)
			RenderingServer.directional_soft_shadow_filter_set_quality(RenderingServer.SHADOW_QUALITY_HARD)
			RenderingServer.positional_soft_shadow_filter_set_quality(RenderingServer.SHADOW_QUALITY_HARD)
			if sun_light != null:
				sun_light.shadow_enabled = true
				sun_light.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
				sun_light.directional_shadow_max_distance = 36.0
				sun_light.shadow_blur = 0.7
			if env != null:
				env.glow_enabled = false
				env.fog_enabled = false
				env.adjustment_enabled = false
			_set_accent_lights_enabled(false, false)
			_set_procedural_normals_enabled(false)

		QualityPreset.MEDIUM:
			if vp != null:
				vp.msaa_3d = Viewport.MSAA_2X
				vp.positional_shadow_atlas_size = 0
			RenderingServer.directional_shadow_atlas_set_size(1024, true)
			RenderingServer.directional_soft_shadow_filter_set_quality(RenderingServer.SHADOW_QUALITY_SOFT_LOW)
			RenderingServer.positional_soft_shadow_filter_set_quality(RenderingServer.SHADOW_QUALITY_HARD)
			if sun_light != null:
				sun_light.shadow_enabled = true
				sun_light.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
				sun_light.directional_shadow_max_distance = 48.0
				sun_light.shadow_blur = 1.15
			if env != null:
				env.glow_enabled = true
				env.glow_intensity = 0.48
				env.glow_bloom = 0.08
				env.fog_enabled = true
				env.adjustment_enabled = true
			_set_accent_lights_enabled(true, false)
			_set_procedural_normals_enabled(enable_procedural_surface_detail)

		QualityPreset.HIGH:
			if vp != null:
				vp.msaa_3d = Viewport.MSAA_2X
				vp.positional_shadow_atlas_size = 1024
			RenderingServer.directional_shadow_atlas_set_size(2048, true)
			RenderingServer.directional_soft_shadow_filter_set_quality(RenderingServer.SHADOW_QUALITY_SOFT_MEDIUM)
			RenderingServer.positional_soft_shadow_filter_set_quality(RenderingServer.SHADOW_QUALITY_SOFT_LOW)
			if sun_light != null:
				sun_light.shadow_enabled = true
				sun_light.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
				sun_light.directional_shadow_max_distance = 56.0
				sun_light.shadow_blur = 1.5
			if env != null:
				env.glow_enabled = true
				env.glow_intensity = 0.62
				env.glow_bloom = 0.14
				env.fog_enabled = true
				env.adjustment_enabled = true
			_set_accent_lights_enabled(true, true)
			_set_procedural_normals_enabled(enable_procedural_surface_detail)


func _set_accent_lights_enabled(lights_on: bool, spot_shadows_on: bool) -> void:
	for omni: OmniLight3D in _beacon_lights:
		if is_instance_valid(omni):
			omni.visible = lights_on
	for spot: SpotLight3D in _accent_spots:
		if is_instance_valid(spot):
			spot.visible = lights_on
			spot.shadow_enabled = spot_shadows_on
			if spot_shadows_on:
				spot.shadow_blur = 1.6


func _set_procedural_normals_enabled(enabled: bool) -> void:
	for std: StandardMaterial3D in _procedural_materials:
		if is_instance_valid(std):
			std.normal_enabled = enabled


func _ensure_navmesh_baked() -> void:
	if nav_region == null or nav_region.navigation_mesh == null:
		return
	if nav_region.navigation_mesh.get_polygon_count() == 0:
		nav_region.bake_navigation_mesh(false)


func _rebake_navigation_now() -> void:
	if nav_region == null or nav_region.navigation_mesh == null:
		return
	nav_region.bake_navigation_mesh(false)


func _clear_bullet_marks() -> void:
	for mark: Node in get_tree().get_nodes_in_group("bullet_marks"):
		if not is_instance_valid(mark):
			continue
		if mark.has_method("deactivate_pooled"):
			mark.call("deactivate_pooled")
		else:
			mark.queue_free()


func _disable_unnecessary_shadow_casters() -> void:
	if ground_markings != null:
		for node: Node in ground_markings.find_children("*", "MeshInstance3D", true, false):
			(node as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if environment_details != null:
		for node: Node in environment_details.find_children("*", "MeshInstance3D", true, false):
			var mi: MeshInstance3D = node as MeshInstance3D
			var mat: Material = mi.material_override
			if mat is StandardMaterial3D and (mat as StandardMaterial3D).shading_mode == BaseMaterial3D.SHADING_MODE_UNSHADED:
				mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func _cache_cover_rest_transforms() -> void:
	_cover_rest_y.clear()
	_cover_mesh_rest_y.clear()
	if cover_blocks == null:
		return
	for child: Node in cover_blocks.get_children():
		if child is StaticBody3D:
			var body: StaticBody3D = child as StaticBody3D
			_cover_rest_y[body.name] = body.position.y
			for sub: Node in body.get_children():
				if sub is MeshInstance3D:
					_cover_mesh_rest_y[sub.get_instance_id()] = (sub as MeshInstance3D).position.y


func _cache_material_roles() -> void:
	_materials_by_role.clear()
	_register_mat_from("ground", "NavigationRegion3D/LevelGeometry/Floor/MeshInstance3D")
	_register_mat_from("wall", "NavigationRegion3D/LevelGeometry/Walls/WallNorth/MeshInstance3D")
	_register_mat_from("concrete", "NavigationRegion3D/LevelGeometry/CornerBastions/Bastion_NW/MeshInstance3D")
	_register_mat_from("deck", "NavigationRegion3D/LevelGeometry/PlatformGroup/RaisedPlatform/DeckMesh")
	_register_mat_from("steel", "NavigationRegion3D/LevelGeometry/PlatformGroup/RaisedPlatform/PierNW")
	_register_mat_from("hazard", "NavigationRegion3D/LevelGeometry/PlatformGroup/RaisedPlatform/TrimNorth")
	_register_mat_from("rust_orange", "NavigationRegion3D/LevelGeometry/CoverBlocks/Cover_WestContainer/BodyMesh")
	_register_mat_from("teal", "NavigationRegion3D/LevelGeometry/CoverBlocks/Cover_EastGenerator/BodyMesh")
	_register_mat_from("olive", "NavigationRegion3D/LevelGeometry/CoverBlocks/Cover_NW_Crates/CrateLarge")
	_register_mat_from("sandbag", "NavigationRegion3D/LevelGeometry/CoverBlocks/Cover_CenterBarricade/SandbagRow")
	_register_mat_from("rock", "NavigationRegion3D/LevelGeometry/CoverBlocks/Cover_NorthOutcrop/RockMain")
	_register_mat_from("earth", "NavigationRegion3D/LevelGeometry/CoverBlocks/Cover_NorthOutcrop/RockWest")
	_register_mat_from("road", "EnvironmentDetails/GroundMarkings/RoadLane_NS")


func _register_mat_from(role: String, node_path: String) -> void:
	var mesh_inst: MeshInstance3D = get_node_or_null(node_path) as MeshInstance3D
	if mesh_inst != null and mesh_inst.material_override is StandardMaterial3D:
		_materials_by_role[role] = mesh_inst.material_override as StandardMaterial3D


func _set_role_color(role: String, albedo: Color, roughness: float = -1.0) -> void:
	if not _materials_by_role.has(role):
		return
	var mat: StandardMaterial3D = _materials_by_role[role] as StandardMaterial3D
	mat.albedo_color = albedo
	if roughness >= 0.0:
		mat.roughness = roughness


func _cache_landmark_lights() -> void:
	_beacon_lights.clear()
	_beacon_base_energies.clear()
	_accent_spots.clear()
	if environment_details == null:
		return
	for child: Node in environment_details.find_children("*", "OmniLight3D", true, false):
		if child is OmniLight3D:
			var omni: OmniLight3D = child as OmniLight3D
			_beacon_lights.append(omni)
			_beacon_base_energies.append(omni.light_energy)
	for child: Node in environment_details.find_children("*", "SpotLight3D", true, false):
		if child is SpotLight3D:
			_accent_spots.append(child as SpotLight3D)


func _get_theme_display_name(theme: TerrainTheme) -> String:
	match theme:
		TerrainTheme.INDUSTRIAL_OUTPOST:
			return "Industrial Outpost"
		TerrainTheme.DESERT_CANYON:
			return "Desert Canyon"
		TerrainTheme.ARCTIC_CRYO_BASE:
			return "Arctic Cryo Base"
		TerrainTheme.VOLCANIC_FOUNDRY:
			return "Volcanic Foundry"
		TerrainTheme.JUNGLE_RUINS:
			return "Jungle Ruins"
	return "Sector 09"


func _get_cover_layout(theme: TerrainTheme) -> Dictionary:
	# Format: CoverNodeName -> Vector3(x, z, yaw_degrees)
	match theme:
		TerrainTheme.INDUSTRIAL_OUTPOST:
			return {
				"Cover_WestContainer": Vector3(-10.0, 1.5, 15.0),
				"Cover_EastGenerator": Vector3(10.0, 1.5, -15.0),
				"Cover_CenterBarricade": Vector3(0.0, 1.5, 0.0),
				"Cover_NW_Crates": Vector3(-13.5, -11.5, -20.0),
				"Cover_NE_SiloTank": Vector3(13.5, -11.5, 20.0),
				"Cover_SW_BunkerWall": Vector3(-9.5, 10.5, 25.0),
				"Cover_SE_RadarRelay": Vector3(9.5, 10.5, -25.0),
				"Cover_SouthBarricade": Vector3(0.0, 13.5, 0.0),
				"Cover_NorthOutcrop": Vector3(0.0, -15.2, 0.0),
			}
		TerrainTheme.DESERT_CANYON:
			return {
				"Cover_WestContainer": Vector3(-7.5, 4.5, 38.0),
				"Cover_EastGenerator": Vector3(7.5, -0.5, -38.0),
				"Cover_CenterBarricade": Vector3(-2.5, -1.5, 18.0),
				"Cover_NW_Crates": Vector3(-13.5, -4.0, 10.0),
				"Cover_NE_SiloTank": Vector3(13.5, -10.5, -25.0),
				"Cover_SW_BunkerWall": Vector3(-12.5, 10.5, -20.0),
				"Cover_SE_RadarRelay": Vector3(10.5, 8.5, 30.0),
				"Cover_SouthBarricade": Vector3(2.5, 13.0, -15.0),
				"Cover_NorthOutcrop": Vector3(-4.5, -15.5, 12.0),
			}
		TerrainTheme.ARCTIC_CRYO_BASE:
			return {
				"Cover_WestContainer": Vector3(-11.5, -1.0, 0.0),
				"Cover_EastGenerator": Vector3(11.5, -1.0, 0.0),
				"Cover_CenterBarricade": Vector3(0.0, -1.2, 0.0),
				"Cover_NW_Crates": Vector3(-13.5, -12.0, 0.0),
				"Cover_NE_SiloTank": Vector3(13.5, -12.0, 0.0),
				"Cover_SW_BunkerWall": Vector3(-6.5, 10.5, 35.0),
				"Cover_SE_RadarRelay": Vector3(6.5, 10.5, -35.0),
				"Cover_SouthBarricade": Vector3(0.0, 14.5, 0.0),
				"Cover_NorthOutcrop": Vector3(0.0, -15.8, 0.0),
			}
		TerrainTheme.VOLCANIC_FOUNDRY:
			return {
				"Cover_WestContainer": Vector3(-6.8, 0.5, -28.0),
				"Cover_EastGenerator": Vector3(6.8, 0.5, 28.0),
				"Cover_CenterBarricade": Vector3(0.0, 10.2, 0.0),
				"Cover_NW_Crates": Vector3(-14.2, -10.5, 35.0),
				"Cover_NE_SiloTank": Vector3(14.2, -10.5, -35.0),
				"Cover_SW_BunkerWall": Vector3(-11.5, 9.5, -30.0),
				"Cover_SE_RadarRelay": Vector3(11.5, 9.5, 30.0),
				"Cover_SouthBarricade": Vector3(0.0, -1.8, 0.0),
				"Cover_NorthOutcrop": Vector3(5.5, -15.2, -18.0),
			}
		TerrainTheme.JUNGLE_RUINS:
			return {
				"Cover_WestContainer": Vector3(-10.5, 6.5, -40.0),
				"Cover_EastGenerator": Vector3(10.5, 0.5, 40.0),
				"Cover_CenterBarricade": Vector3(3.5, 2.5, -28.0),
				"Cover_NW_Crates": Vector3(-12.5, -12.5, 25.0),
				"Cover_NE_SiloTank": Vector3(13.0, -12.5, -15.0),
				"Cover_SW_BunkerWall": Vector3(-4.5, 12.5, 15.0),
				"Cover_SE_RadarRelay": Vector3(11.0, 10.5, -45.0),
				"Cover_SouthBarricade": Vector3(-5.5, -1.0, 28.0),
				"Cover_NorthOutcrop": Vector3(0.0, -15.5, 15.0),
			}
	return {}


func _apply_cover_layout(theme: TerrainTheme, animate_shift: bool) -> void:
	for tw: Tween in _cover_shift_tweens:
		if tw != null and tw.is_valid():
			tw.kill()
	_cover_shift_tweens.clear()

	if cover_blocks == null:
		return

	var layout: Dictionary = _get_cover_layout(theme)
	for cover_key in layout.keys():
		var cover_name: String = str(cover_key)
		var body: StaticBody3D = cover_blocks.get_node_or_null(cover_name) as StaticBody3D
		if body == null:
			continue

		var spec: Vector3 = layout[cover_name] as Vector3
		var rest_y: float = float(_cover_rest_y.get(cover_name, body.position.y))
		body.position = Vector3(spec.x, rest_y, spec.y)
		body.rotation_degrees = Vector3(0.0, spec.z, 0.0)

		if animate_shift:
			var tw: Tween = create_tween()
			var has_mesh: bool = false
			for sub: Node in body.get_children():
				if sub is MeshInstance3D:
					var mesh_node: MeshInstance3D = sub as MeshInstance3D
					var mesh_rest_y: float = float(_cover_mesh_rest_y.get(mesh_node.get_instance_id(), mesh_node.position.y))
					mesh_node.position.y = mesh_rest_y - 1.4
					if not has_mesh:
						tw.tween_property(mesh_node, "position:y", mesh_rest_y, 0.36).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
						has_mesh = true
					else:
						tw.parallel().tween_property(mesh_node, "position:y", mesh_rest_y, 0.36).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
			if has_mesh:
				_cover_shift_tweens.append(tw)


func _ensure_player_clear_of_cover(player: Node3D) -> void:
	if player == null or not is_instance_valid(player) or cover_blocks == null:
		return

	var player_margin: float = 0.75
	for attempt: int in range(2):
		var p_pos: Vector3 = player.global_position
		var overlapped: bool = false

		for child: Node in cover_blocks.get_children():
			if not (child is StaticBody3D):
				continue
			var body: StaticBody3D = child as StaticBody3D
			var col: CollisionShape3D = body.get_node_or_null("CollisionShape3D") as CollisionShape3D
			if col == null or not (col.shape is BoxShape3D):
				continue

			var box: BoxShape3D = col.shape as BoxShape3D
			var half: Vector3 = box.size * 0.5
			var local_p: Vector3 = body.to_local(p_pos)
			var overlap_x: bool = absf(local_p.x) < (half.x + player_margin)
			var overlap_z: bool = absf(local_p.z) < (half.z + player_margin)
			var overlap_y: bool = p_pos.y < (body.global_position.y + half.y + 0.25)

			if overlap_x and overlap_z and overlap_y:
				overlapped = true
				if attempt == 1:
					player.global_position = Vector3(0.0, 0.15, 6.0)
					return

				var push_x: float = (half.x + player_margin + 0.25) - absf(local_p.x)
				var push_z: float = (half.z + player_margin + 0.25) - absf(local_p.z)
				if push_x < push_z:
					local_p.x = (half.x + player_margin + 0.25) * (1.0 if local_p.x >= 0.0 else -1.0)
				else:
					local_p.z = (half.z + player_margin + 0.25) * (1.0 if local_p.z >= 0.0 else -1.0)

				var escaped: Vector3 = body.to_global(local_p)
				escaped.y = maxf(p_pos.y, 0.12)
				if absf(escaped.x) > 17.5 or absf(escaped.z) > 17.5:
					escaped = Vector3(0.0, 0.15, 6.0)
				player.global_position = escaped
				break

		if not overlapped:
			return


func _apply_theme_palette_and_lighting(theme: TerrainTheme) -> void:
	var env: Environment = world_env.environment if world_env != null else null
	var sky_mat: ProceduralSkyMaterial = null
	if env != null and env.sky != null and env.sky.sky_material is ProceduralSkyMaterial:
		sky_mat = env.sky.sky_material as ProceduralSkyMaterial

	var show_roads: bool = (theme == TerrainTheme.INDUSTRIAL_OUTPOST)
	if ground_markings != null:
		var road_ns: Node3D = ground_markings.get_node_or_null("RoadLane_NS") as Node3D
		var road_we: Node3D = ground_markings.get_node_or_null("RoadLane_WE") as Node3D
		if road_ns != null:
			road_ns.visible = show_roads
		if road_we != null:
			road_we.visible = show_roads

	match theme:
		TerrainTheme.INDUSTRIAL_OUTPOST:
			_set_sky_and_fog(sky_mat, env,
				Color(0.17, 0.30, 0.48), Color(0.78, 0.68, 0.56), Color(0.42, 0.39, 0.35),
				Color(0.68, 0.64, 0.58), 0.004, 0.55)
			_set_sun(Vector3(-38.0, 35.0, 0.0), Color(1.0, 0.90, 0.76), 1.35)
			_set_role_color("ground", Color(0.26, 0.28, 0.30), 0.92)
			_set_role_color("wall", Color(0.24, 0.26, 0.29), 0.86)
			_set_role_color("concrete", Color(0.48, 0.49, 0.47), 0.88)
			_set_role_color("deck", Color(0.31, 0.33, 0.36), 0.62)
			_set_role_color("hazard", Color(0.88, 0.64, 0.12), 0.65)
			_set_role_color("rust_orange", Color(0.68, 0.31, 0.16), 0.70)
			_set_role_color("teal", Color(0.16, 0.44, 0.49), 0.58)
			_set_role_color("olive", Color(0.30, 0.35, 0.24), 0.78)
			_set_role_color("sandbag", Color(0.60, 0.52, 0.38), 0.94)
			_set_role_color("rock", Color(0.30, 0.29, 0.28), 0.95)
			_set_role_color("earth", Color(0.42, 0.36, 0.29), 0.95)
			_set_landmark_lights(Color(1.0, 0.82, 0.55), Color(0.25, 0.88, 1.0), Color(1.0, 0.65, 0.25), Color(0.45, 0.95, 0.62))

		TerrainTheme.DESERT_CANYON:
			_set_sky_and_fog(sky_mat, env,
				Color(0.28, 0.46, 0.72), Color(0.95, 0.73, 0.48), Color(0.66, 0.47, 0.30),
				Color(0.88, 0.72, 0.52), 0.0055, 0.65)
			_set_sun(Vector3(-48.0, -30.0, 0.0), Color(1.0, 0.86, 0.64), 1.55)
			_set_role_color("ground", Color(0.64, 0.47, 0.31), 0.95)
			_set_role_color("wall", Color(0.55, 0.33, 0.22), 0.92)
			_set_role_color("concrete", Color(0.69, 0.56, 0.40), 0.92)
			_set_role_color("deck", Color(0.46, 0.36, 0.27), 0.76)
			_set_role_color("hazard", Color(0.92, 0.55, 0.14), 0.68)
			_set_role_color("rust_orange", Color(0.74, 0.29, 0.14), 0.78)
			_set_role_color("teal", Color(0.36, 0.47, 0.46), 0.72)
			_set_role_color("olive", Color(0.52, 0.45, 0.28), 0.85)
			_set_role_color("sandbag", Color(0.76, 0.64, 0.44), 0.95)
			_set_role_color("rock", Color(0.58, 0.30, 0.18), 0.95)
			_set_role_color("earth", Color(0.72, 0.54, 0.35), 0.96)
			_set_landmark_lights(Color(1.0, 0.76, 0.42), Color(1.0, 0.68, 0.32), Color(1.0, 0.55, 0.20), Color(0.92, 0.82, 0.45))

		TerrainTheme.ARCTIC_CRYO_BASE:
			_set_sky_and_fog(sky_mat, env,
				Color(0.24, 0.38, 0.58), Color(0.76, 0.86, 0.95), Color(0.68, 0.76, 0.84),
				Color(0.78, 0.86, 0.94), 0.006, 0.72)
			_set_sun(Vector3(-28.0, 62.0, 0.0), Color(0.86, 0.93, 1.0), 1.30)
			_set_role_color("ground", Color(0.74, 0.81, 0.88), 0.82)
			_set_role_color("wall", Color(0.34, 0.42, 0.52), 0.78)
			_set_role_color("concrete", Color(0.64, 0.72, 0.80), 0.80)
			_set_role_color("deck", Color(0.32, 0.40, 0.50), 0.52)
			_set_role_color("hazard", Color(1.0, 0.46, 0.12), 0.58)
			_set_role_color("rust_orange", Color(0.86, 0.36, 0.16), 0.60)
			_set_role_color("teal", Color(0.22, 0.62, 0.76), 0.48)
			_set_role_color("olive", Color(0.42, 0.50, 0.58), 0.75)
			_set_role_color("sandbag", Color(0.82, 0.86, 0.90), 0.90)
			_set_role_color("rock", Color(0.45, 0.58, 0.70), 0.68)
			_set_role_color("earth", Color(0.84, 0.90, 0.96), 0.92)
			_set_landmark_lights(Color(0.55, 0.85, 1.0), Color(0.22, 0.92, 1.0), Color(1.0, 0.55, 0.22), Color(0.42, 0.95, 0.88))

		TerrainTheme.VOLCANIC_FOUNDRY:
			_set_sky_and_fog(sky_mat, env,
				Color(0.11, 0.07, 0.09), Color(0.56, 0.22, 0.12), Color(0.20, 0.10, 0.08),
				Color(0.34, 0.16, 0.11), 0.0065, 0.48)
			_set_sun(Vector3(-32.0, -55.0, 0.0), Color(1.0, 0.58, 0.32), 1.35)
			_set_role_color("ground", Color(0.16, 0.15, 0.16), 0.92)
			_set_role_color("wall", Color(0.14, 0.13, 0.15), 0.88)
			_set_role_color("concrete", Color(0.24, 0.22, 0.24), 0.88)
			_set_role_color("deck", Color(0.20, 0.19, 0.22), 0.56)
			_set_role_color("hazard", Color(1.0, 0.36, 0.08), 0.52)
			_set_role_color("rust_orange", Color(0.58, 0.18, 0.10), 0.65)
			_set_role_color("teal", Color(0.32, 0.24, 0.26), 0.58)
			_set_role_color("olive", Color(0.26, 0.22, 0.20), 0.82)
			_set_role_color("sandbag", Color(0.34, 0.26, 0.22), 0.94)
			_set_role_color("rock", Color(0.13, 0.12, 0.13), 0.95)
			_set_role_color("earth", Color(0.24, 0.15, 0.12), 0.95)
			_set_landmark_lights(Color(1.0, 0.42, 0.12), Color(1.0, 0.32, 0.10), Color(1.0, 0.55, 0.14), Color(1.0, 0.28, 0.12))

		TerrainTheme.JUNGLE_RUINS:
			_set_sky_and_fog(sky_mat, env,
				Color(0.16, 0.39, 0.42), Color(0.62, 0.78, 0.64), Color(0.22, 0.34, 0.22),
				Color(0.48, 0.64, 0.52), 0.0055, 0.62)
			_set_sun(Vector3(-42.0, 18.0, 0.0), Color(0.98, 0.96, 0.78), 1.40)
			_set_role_color("ground", Color(0.24, 0.31, 0.20), 0.95)
			_set_role_color("wall", Color(0.28, 0.32, 0.26), 0.92)
			_set_role_color("concrete", Color(0.42, 0.46, 0.38), 0.92)
			_set_role_color("deck", Color(0.35, 0.38, 0.31), 0.84)
			_set_role_color("hazard", Color(0.76, 0.64, 0.22), 0.78)
			_set_role_color("rust_orange", Color(0.48, 0.34, 0.22), 0.86)
			_set_role_color("teal", Color(0.20, 0.42, 0.32), 0.82)
			_set_role_color("olive", Color(0.25, 0.38, 0.20), 0.88)
			_set_role_color("sandbag", Color(0.52, 0.48, 0.32), 0.95)
			_set_role_color("rock", Color(0.30, 0.36, 0.28), 0.95)
			_set_role_color("earth", Color(0.28, 0.23, 0.16), 0.96)
			_set_landmark_lights(Color(0.95, 0.90, 0.55), Color(0.45, 0.95, 0.65), Color(0.92, 0.78, 0.36), Color(0.38, 0.98, 0.52))


func _set_sky_and_fog(
	sky_mat: ProceduralSkyMaterial,
	env: Environment,
	top_col: Color,
	horizon_col: Color,
	ground_col: Color,
	fog_col: Color,
	fog_density: float,
	ambient_energy: float
) -> void:
	if sky_mat != null:
		sky_mat.sky_top_color = top_col
		sky_mat.sky_horizon_color = horizon_col
		sky_mat.ground_horizon_color = ground_col
	if env != null:
		env.fog_light_color = fog_col
		env.fog_density = fog_density
		env.ambient_light_energy = ambient_energy


func _set_sun(rot_deg: Vector3, color: Color, energy: float) -> void:
	if sun_light == null:
		return
	sun_light.rotation_degrees = rot_deg
	sun_light.light_color = color
	sun_light.light_energy = energy


func _set_landmark_lights(north_c: Color, east_c: Color, west_c: Color, south_c: Color) -> void:
	var n_light: OmniLight3D = get_node_or_null("EnvironmentDetails/Landmark_NorthTower/NorthTowerLight") as OmniLight3D
	var e_light: OmniLight3D = get_node_or_null("EnvironmentDetails/Landmark_EastCryoSilos/EastCryoLight") as OmniLight3D
	var w_light: OmniLight3D = get_node_or_null("EnvironmentDetails/Landmark_WestCargoGantry/WestCargoLight") as OmniLight3D
	var s_light: OmniLight3D = get_node_or_null("EnvironmentDetails/Landmark_SouthBunker/SouthBunkerLight") as OmniLight3D
	var platform_spot: SpotLight3D = get_node_or_null("EnvironmentDetails/AccentLights/PlatformKeySpot") as SpotLight3D
	var west_spot: SpotLight3D = get_node_or_null("EnvironmentDetails/AccentLights/WestRampFloodSpot") as SpotLight3D
	var east_spot: SpotLight3D = get_node_or_null("EnvironmentDetails/AccentLights/EastRampFloodSpot") as SpotLight3D
	if n_light != null:
		n_light.light_color = north_c
	if e_light != null:
		e_light.light_color = east_c
	if w_light != null:
		w_light.light_color = west_c
	if s_light != null:
		s_light.light_color = south_c
	if platform_spot != null:
		platform_spot.light_color = north_c
	if west_spot != null:
		west_spot.light_color = west_c
	if east_spot != null:
		east_spot.light_color = east_c


func _rebuild_biome_decorations(theme: TerrainTheme) -> void:
	if _biome_decor_root == null:
		return
	for child: Node in _biome_decor_root.get_children():
		child.queue_free()

	match theme:
		TerrainTheme.INDUSTRIAL_OUTPOST:
			return
		TerrainTheme.DESERT_CANYON:
			var mesa_mat: StandardMaterial3D = _make_simple_mat(Color(0.62, 0.34, 0.21), 0.95)
			var dune_mat: StandardMaterial3D = _make_simple_mat(Color(0.74, 0.56, 0.36), 0.96)
			var spires: Array[Vector3] = [
				Vector3(-22.5, 4.5, -14.0),
				Vector3(22.5, 5.2, -13.5),
				Vector3(-22.5, 4.0, 14.0),
				Vector3(22.5, 4.8, 13.5),
				Vector3(-11.0, 5.5, -22.5),
				Vector3(11.0, 6.0, -22.5),
			]
			for i: int in range(spires.size()):
				var pos: Vector3 = spires[i]
				var mesh: CylinderMesh = CylinderMesh.new()
				mesh.top_radius = 1.4
				mesh.bottom_radius = 2.8
				mesh.height = pos.y * 2.0
				mesh.radial_segments = 6
				_spawn_decor_mesh(mesh, mesa_mat, pos, Vector3(0.0, float(i) * 35.0, 0.0))

			# Low visual sand drifts along outer edges
			var dunes: Array[Vector3] = [
				Vector3(-16.5, 0.06, -9.5),
				Vector3(16.5, 0.06, 8.5),
				Vector3(-7.0, 0.06, 17.5),
				Vector3(8.5, 0.06, -17.5),
			]
			for d: Vector3 in dunes:
				var dune_box: BoxMesh = BoxMesh.new()
				dune_box.size = Vector3(5.5, 0.12, 3.2)
				_spawn_decor_mesh(dune_box, dune_mat, d, Vector3(0.0, 22.0, 0.0), false)

		TerrainTheme.ARCTIC_CRYO_BASE:
			var ice_mat: StandardMaterial3D = _make_simple_mat(Color(0.48, 0.84, 0.98), 0.25, 0.15)
			var snow_mat: StandardMaterial3D = _make_simple_mat(Color(0.90, 0.94, 0.98), 0.92)
			var shards: Array[Vector3] = [
				Vector3(-21.2, 3.8, -14.0),
				Vector3(21.2, 4.2, -14.0),
				Vector3(-21.2, 3.5, 13.5),
				Vector3(21.2, 4.0, 13.5),
				Vector3(-12.5, 4.4, 21.2),
				Vector3(12.5, 4.4, 21.2),
			]
			for i: int in range(shards.size()):
				var pos: Vector3 = shards[i]
				var shard: CylinderMesh = CylinderMesh.new()
				shard.top_radius = 0.08
				shard.bottom_radius = 1.45
				shard.height = pos.y * 2.0
				shard.radial_segments = 5
				var tilt: float = 12.0 if (i % 2 == 0) else -12.0
				_spawn_decor_mesh(shard, ice_mat, pos, Vector3(tilt, float(i) * 40.0, -tilt))

			var drifts: Array[Vector3] = [
				Vector3(-16.0, 0.06, -7.5),
				Vector3(16.0, 0.06, -7.5),
				Vector3(-15.5, 0.06, 8.5),
				Vector3(15.5, 0.06, 8.5),
			]
			for dr: Vector3 in drifts:
				var drift_mesh: BoxMesh = BoxMesh.new()
				drift_mesh.size = Vector3(5.0, 0.12, 3.6)
				_spawn_decor_mesh(drift_mesh, snow_mat, dr, Vector3(0.0, -18.0, 0.0), false)

		TerrainTheme.VOLCANIC_FOUNDRY:
			var magma_mat: StandardMaterial3D = StandardMaterial3D.new()
			magma_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			magma_mat.albedo_color = Color(1.0, 0.38, 0.08)
			magma_mat.emission_enabled = true
			magma_mat.emission = Color(1.0, 0.30, 0.05)
			magma_mat.emission_energy_multiplier = 2.4

			var obsidian_mat: StandardMaterial3D = _make_simple_mat(Color(0.11, 0.10, 0.12), 0.35, 0.3)

			# Glowing molten lava fissures flush on the arena floor
			var fissure_pos: Array[Vector3] = [
				Vector3(-7.0, 0.018, -3.0),
				Vector3(7.0, 0.018, -3.0),
				Vector3(0.0, 0.018, 10.5),
				Vector3(-12.5, 0.018, 6.5),
				Vector3(12.5, 0.018, 6.5),
			]
			var fissure_size: Array[Vector3] = [
				Vector3(11.0, 0.03, 0.45),
				Vector3(11.0, 0.03, 0.45),
				Vector3(14.0, 0.03, 0.4),
				Vector3(0.45, 0.03, 10.5),
				Vector3(0.45, 0.03, 10.5),
			]
			var fissure_yaw: PackedFloat32Array = PackedFloat32Array([24.0, -24.0, 6.0, -14.0, 14.0])
			for i: int in range(fissure_pos.size()):
				var f_mesh: BoxMesh = BoxMesh.new()
				f_mesh.size = fissure_size[i]
				_spawn_decor_mesh(f_mesh, magma_mat, fissure_pos[i], Vector3(0.0, fissure_yaw[i], 0.0), false)

			# Jagged obsidian spires framing the perimeter
			var spikes: Array[Vector3] = [
				Vector3(-21.5, 4.6, -12.0),
				Vector3(21.5, 4.6, -12.0),
				Vector3(-21.5, 4.2, 12.0),
				Vector3(21.5, 4.2, 12.0),
				Vector3(-10.0, 5.0, -21.8),
				Vector3(10.0, 5.0, -21.8),
			]
			for i: int in range(spikes.size()):
				var pos: Vector3 = spikes[i]
				var spike: CylinderMesh = CylinderMesh.new()
				spike.top_radius = 0.15
				spike.bottom_radius = 1.6
				spike.height = pos.y * 2.0
				spike.radial_segments = 5
				_spawn_decor_mesh(spike, obsidian_mat, pos, Vector3(8.0, float(i) * 50.0, -8.0))

		TerrainTheme.JUNGLE_RUINS:
			var trunk_mat: StandardMaterial3D = _make_simple_mat(Color(0.32, 0.22, 0.14), 0.94)
			var canopy_mat: StandardMaterial3D = _make_simple_mat(Color(0.16, 0.44, 0.18), 0.88)
			var moss_mat: StandardMaterial3D = _make_simple_mat(Color(0.22, 0.42, 0.19), 0.95)

			# Towering jungle trees rising behind the perimeter walls
			var tree_positions: Array[Vector3] = [
				Vector3(-22.2, 0.0, -14.0),
				Vector3(22.2, 0.0, -14.0),
				Vector3(-22.2, 0.0, 13.0),
				Vector3(22.2, 0.0, 13.0),
				Vector3(-12.0, 0.0, -22.2),
				Vector3(12.0, 0.0, -22.2),
				Vector3(-12.0, 0.0, 22.2),
				Vector3(12.0, 0.0, 22.2),
			]
			for i: int in range(tree_positions.size()):
				var tp: Vector3 = tree_positions[i]
				var trunk: CylinderMesh = CylinderMesh.new()
				trunk.top_radius = 0.42
				trunk.bottom_radius = 0.65
				trunk.height = 8.0
				trunk.radial_segments = 7
				_spawn_decor_mesh(trunk, trunk_mat, tp + Vector3(0.0, 4.0, 0.0), Vector3.ZERO)

				var crown: CylinderMesh = CylinderMesh.new()
				crown.top_radius = 0.6
				crown.bottom_radius = 3.4
				crown.height = 3.6
				crown.radial_segments = 7
				_spawn_decor_mesh(crown, canopy_mat, tp + Vector3(0.0, 8.8, 0.0), Vector3(0.0, float(i) * 30.0, 0.0))

			# Overgrown moss & fern patches on the courtyard floor
			var patches: Array[Vector3] = [
				Vector3(-13.0, 0.015, 2.5),
				Vector3(13.0, 0.015, -4.5),
				Vector3(-5.0, 0.015, 9.0),
				Vector3(6.0, 0.015, 11.5),
				Vector3(0.0, 0.015, -14.5),
			]
			for p: Vector3 in patches:
				var patch_mesh: CylinderMesh = CylinderMesh.new()
				patch_mesh.top_radius = 2.6
				patch_mesh.bottom_radius = 2.9
				patch_mesh.height = 0.03
				patch_mesh.radial_segments = 8
				_spawn_decor_mesh(patch_mesh, moss_mat, p, Vector3.ZERO, false)


func _make_simple_mat(color: Color, roughness: float, metallic: float = 0.0) -> StandardMaterial3D:
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.albedo_color = color
	mat.roughness = roughness
	mat.metallic = metallic
	return mat


func _spawn_decor_mesh(
	mesh: Mesh,
	mat: Material,
	pos: Vector3,
	rot_deg: Vector3,
	cast_shadows: bool = true
) -> void:
	var inst: MeshInstance3D = MeshInstance3D.new()
	inst.mesh = mesh
	inst.material_override = mat
	inst.position = pos
	inst.rotation_degrees = rot_deg
	if not cast_shadows:
		inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_biome_decor_root.add_child(inst)


func _apply_procedural_surface_detail() -> void:
	# Shared procedural normal maps for tactile concrete, rock/earth, and industrial metal
	var concrete_normal: NoiseTexture2D = _make_normal_noise(0.08, 4, 2.2, FastNoiseLite.TYPE_SIMPLEX)
	var rock_normal: NoiseTexture2D = _make_normal_noise(0.045, 5, 5.5, FastNoiseLite.TYPE_CELLULAR)
	var metal_normal: NoiseTexture2D = _make_normal_noise(0.14, 3, 1.4, FastNoiseLite.TYPE_PERLIN)

	_procedural_materials.clear()
	var seen_mats: Dictionary = {}
	var roots: Array[Node] = [level_geometry, environment_details]
	for root: Node in roots:
		if root == null:
			continue
		for node: Node in root.find_children("*", "MeshInstance3D", true, false):
			var mesh_inst: MeshInstance3D = node as MeshInstance3D
			var mat: Material = mesh_inst.material_override
			if not (mat is StandardMaterial3D):
				continue
			var std: StandardMaterial3D = mat as StandardMaterial3D
			if std.shading_mode == BaseMaterial3D.SHADING_MODE_UNSHADED:
				continue

			var mat_id: int = std.get_instance_id()
			if seen_mats.has(mat_id):
				continue
			seen_mats[mat_id] = true
			_procedural_materials.append(std)

			std.uv1_triplanar = true
			std.uv1_world_triplanar = true
			std.normal_enabled = true

			if std.metallic >= 0.35:
				std.normal_texture = metal_normal
				std.normal_scale = 0.45
				std.uv1_scale = Vector3(0.5, 0.5, 0.5)
			elif std.roughness >= 0.93:
				std.normal_texture = rock_normal
				std.normal_scale = 1.1
				std.uv1_scale = Vector3(0.35, 0.35, 0.35)
			else:
				std.normal_texture = concrete_normal
				std.normal_scale = 0.75
				std.uv1_scale = Vector3(0.28, 0.28, 0.28)


func _make_normal_noise(freq: float, octaves: int, bump: float, noise_type: FastNoiseLite.NoiseType) -> NoiseTexture2D:
	var noise: FastNoiseLite = FastNoiseLite.new()
	noise.seed = 407
	noise.noise_type = noise_type
	noise.frequency = freq
	noise.fractal_octaves = octaves

	var tex: NoiseTexture2D = NoiseTexture2D.new()
	tex.width = 256
	tex.height = 256
	tex.seamless = true
	tex.as_normal_map = true
	tex.bump_strength = bump
	tex.noise = noise
	return tex
