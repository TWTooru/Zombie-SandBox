extends RefCounted


func run(runner: Node) -> bool:
	var grid := SpatialGrid.new(64.0)
	var a := Node2D.new()
	var b := Node2D.new()
	grid.insert(a, Vector2(30, 30))
	grid.insert(b, Vector2(300, 300))
	runner.assert_eq(grid.query_radius(Vector2(40, 40), 50.0).size(), 1, "spatial grid finds nearby only")
	grid.move(b, Vector2(45, 45))
	runner.assert_eq(grid.query_radius(Vector2(40, 40), 50.0).size(), 2, "spatial grid updates after move")

	# Role filtering and removal
	var stats_script := GDScript.new()
	stats_script.source_code = "extends RefCounted\nvar role: int = 2\n"
	stats_script.reload()
	var zombie_stats: Variant = stats_script.new()
	var role_script := GDScript.new()
	role_script.source_code = "extends Node2D\nvar stats: RefCounted\n"
	role_script.reload()
	var z_node := Node2D.new()
	z_node.set_script(role_script)
	z_node.set("stats", zombie_stats)
	grid.insert(z_node, Vector2(42, 42))
	runner.assert_eq(grid.query_radius(Vector2(40, 40), 50.0, 2).size(), 1, "spatial grid filters by role")
	grid.remove(b)
	runner.assert_eq(grid.query_radius(Vector2(40, 40), 50.0).size(), 2, "spatial grid remove removes agent")
	grid.clear()
	runner.assert_eq(grid.query_radius(Vector2(40, 40), 50.0).size(), 0, "spatial grid clear empties grid")

	var town := TownMap.new()
	runner.add_child(town)
	town.generate_town(20261221)
	runner.assert_true(town.tile_layer != null, "TownMap creates TileMapLayer even without tileset_texture")
	runner.assert_true(town.tile_layer.tile_set != null, "TownMap builds fallback TileSet when tileset_texture is null")
	runner.assert_eq(town.get_buildings_by_type(BuildingZone.BuildingType.HOSPITAL).size(), 1, "town has 1 hospital")
	runner.assert_true(town.get_buildings_by_type(BuildingZone.BuildingType.ARMORY).size() >= 2, "town has >=2 armories")
	runner.assert_true(town.get_buildings_by_type(BuildingZone.BuildingType.HOUSE).size() >= 10, "town has >=10 houses")
	_verify_all_buildings(runner, town, "seed_20261221")

	# Verify building geometry and pathability across seeds covering both hospital columns
	var saw_col1_hospital := false
	var saw_col2_hospital := false
	var multi_town := TownMap.new()
	for test_seed: int in [1, 2, 3, 4, 5, 20261221]:
		multi_town.generate_town(test_seed)
		_verify_all_buildings(runner, multi_town, "seed_%d" % test_seed)
		var hospitals := multi_town.get_buildings_by_type(BuildingZone.BuildingType.HOSPITAL)
		runner.assert_eq(hospitals.size(), 1, "seed_%d has 1 hospital" % test_seed)
		if hospitals.size() == 1:
			var hosp: BuildingZone = hospitals[0]
			if hosp.tile_rect.position.x < 44:
				saw_col1_hospital = true
			else:
				saw_col2_hospital = true
	runner.assert_true(saw_col1_hospital and saw_col2_hospital, "tested seeds cover both hospital_col == 1 and hospital_col == 2")
	multi_town.free()

	var shelter := town.get_nearest_shelter(Vector2(200, 200))
	runner.assert_true(shelter != null, "nearest shelter exists")
	var outside := shelter.door_world_pos + Vector2(0, 16)
	var inside := shelter.random_interior_world_pos(RandomNumberGenerator.new())
	var human_path := town.nav_grid.find_world_path(outside, inside, false)
	var zombie_path := town.nav_grid.find_world_path(outside, inside, true)
	runner.assert_true(human_path.size() >= 2, "human can path through closed door into shelter")
	runner.assert_eq(zombie_path.size(), 0, "zombie blocked from pathing inside locked door")

	var clamped := town.nav_grid.clamp_to_walkable(shelter.door_world_pos, outside, true)
	runner.assert_eq(clamped, outside, "closed door blocks zombie clamp_to_walkable tunneling")

	var breached_events: Array = []
	SimEvents.building_breached.connect(func(bid: int, bname: String) -> void: breached_events.append([bid, bname]), CONNECT_ONE_SHOT)
	var just_breached := town.damage_building_door(shelter, shelter.max_door_hp + 10.0)
	runner.assert_true(just_breached, "door breaches when damaged past max_door_hp")
	runner.assert_true(shelter.is_breached(), "shelter reports breached after door HP reaches 0")
	runner.assert_eq(breached_events.size(), 1, "breach emits SimEvents.building_breached")
	runner.assert_eq(breached_events[0][0], shelter.building_id, "building_breached payload matches building_id")
	runner.assert_true(not town.damage_building_door(shelter, 10.0), "already breached door does not re-breach")
	runner.assert_true(town.nav_grid.find_world_path(outside, inside, true).size() >= 2, "zombie paths inside after breach")

	var open_rng := RandomNumberGenerator.new()
	open_rng.seed = 123
	var open_pos := town.random_road_or_open_pos(open_rng)
	runner.assert_true(town.nav_grid.find_world_path(open_pos, outside, true).size() >= 2, "random road/open pos is walkable")

	# NavigationGrid bounds clamping
	var out_of_bounds_clamped := town.nav_grid.clamp_to_walkable(Vector2(-100, -100), outside, false)
	runner.assert_eq(out_of_bounds_clamped, outside, "clamp_to_walkable blocks perimeter wall at map border")
	var valid_step := town.nav_grid.clamp_to_walkable(outside + Vector2(4, 0), outside, false)
	runner.assert_eq(valid_step, outside + Vector2(4, 0), "clamp_to_walkable allows walkable step")

	# BuildingZone capacity, enter/leave, and nearest shelter fallback
	var small_house: BuildingZone = town.get_buildings_by_type(BuildingZone.BuildingType.HOUSE)[1]
	var occupants_temp: Array[Node2D] = []
	small_house.max_occupants = 2
	var occ1 := Node2D.new()
	var occ2 := Node2D.new()
	var occ3 := Node2D.new()
	occupants_temp.append_array([occ1, occ2, occ3])
	runner.assert_true(not shelter.enter(occ1), "breached shelter rejects entry")
	runner.assert_true(small_house.enter(occ1), "first occupant enters intact shelter")
	runner.assert_true(small_house.enter(occ2), "second occupant enters up to max_occupants")
	runner.assert_true(not small_house.can_enter(), "full shelter reports can_enter() == false")
	runner.assert_true(not small_house.enter(occ3), "third occupant rejected when full")
	var fallback_shelter := town.get_nearest_shelter(small_house.door_world_pos)
	runner.assert_true(fallback_shelter != null and fallback_shelter != small_house, "get_nearest_shelter skips full shelter")
	small_house.leave(occ1)
	runner.assert_true(small_house.can_enter(), "leaving frees capacity")

	# Orphan TownMap (not in tree) + explicit tileset_texture + re-generation
	var custom_img := Image.create(128, 16, false, Image.FORMAT_RGBA8)
	custom_img.fill(Color.DARK_SLATE_GRAY)
	var custom_tex := ImageTexture.create_from_image(custom_img)
	var orphan_town := TownMap.new()
	orphan_town.generate_town(99, custom_tex)
	runner.assert_eq(orphan_town.buildings.size(), 16, "orphan TownMap generates all 16 buildings")
	orphan_town.generate_town(100)
	runner.assert_eq(orphan_town.buildings.size(), 16, "re-generating TownMap cleanly resets to 16 buildings")

	# Freed agent safety in SpatialGrid
	var ephemeral := Node2D.new()
	grid.insert(ephemeral, Vector2(60, 60))
	ephemeral.free()
	runner.assert_eq(grid.query_radius(Vector2(60, 60), 20.0).size(), 0, "spatial grid skips and prunes freed agents")

	# Stronghold BuildingZone types, door orientation, ammo replenishment, landmarks, and interior_tiles
	runner.assert_eq(BuildingZone.BuildingType.TRANSIT_HUB, 3, "BuildingType.TRANSIT_HUB == 3")
	runner.assert_eq(BuildingZone.BuildingType.SUPERMARKET, 4, "BuildingType.SUPERMARKET == 4")
	runner.assert_eq(BuildingZone.BuildingType.PRISON, 5, "BuildingType.PRISON == 5")
	runner.assert_eq(BuildingZone.BuildingType.FARM, 6, "BuildingType.FARM == 6")

	var bz := BuildingZone.new()
	runner.assert_eq(bz.door_outward, Vector2i(0, 1), "BuildingZone default door_outward is south (0, 1)")
	bz.door_tile = Vector2i(10, 20)
	bz.door_outward = Vector2i(-1, 0)
	runner.assert_eq(bz.get_outside_door_tile(), Vector2i(9, 20), "west door outside tile is (9, 20)")
	runner.assert_eq(bz.get_outside_door_world_pos(16), Vector2(152.0, 328.0), "west door outside world pos")
	runner.assert_eq(bz.get_inside_door_world_pos(16), Vector2(184.0, 328.0), "west door inside world pos")

	var ammo_types := [BuildingZone.BuildingType.ARMORY, BuildingZone.BuildingType.PRISON]
	var non_ammo_types := [
		BuildingZone.BuildingType.HOUSE,
		BuildingZone.BuildingType.HOSPITAL,
		BuildingZone.BuildingType.TRANSIT_HUB,
		BuildingZone.BuildingType.SUPERMARKET,
		BuildingZone.BuildingType.FARM,
	]
	for t: int in ammo_types:
		bz.building_type = t
		runner.assert_true(bz.can_replenish_ammo(), "building_type %d can replenish ammo" % t)
	for t: int in non_ammo_types:
		bz.building_type = t
		runner.assert_true(not bz.can_replenish_ammo(), "building_type %d cannot replenish ammo" % t)

	bz.building_type = BuildingZone.BuildingType.HOUSE
	runner.assert_true(not bz.is_major_landmark(), "HOUSE is not a major landmark")
	for t: int in [
		BuildingZone.BuildingType.HOSPITAL,
		BuildingZone.BuildingType.ARMORY,
		BuildingZone.BuildingType.TRANSIT_HUB,
		BuildingZone.BuildingType.SUPERMARKET,
		BuildingZone.BuildingType.PRISON,
		BuildingZone.BuildingType.FARM,
	]:
		bz.building_type = t
		runner.assert_true(bz.is_major_landmark(), "stronghold type %d is a major landmark" % t)

	var interior_sample_rng := RandomNumberGenerator.new()
	interior_sample_rng.seed = 42
	bz.interior_tiles = [Vector2i(12, 12)]
	runner.assert_eq(bz.random_interior_world_pos(interior_sample_rng, 16), Vector2(200.0, 200.0), "random_interior_world_pos samples interior_tiles")

	for occ in occupants_temp:
		occ.free()
	orphan_town.free()
	a.free()
	b.free()
	z_node.free()
	town.free()
	return true


func _verify_all_buildings(runner: Node, town_map: TownMap, label_prefix: String) -> void:
	var interior_rng := RandomNumberGenerator.new()
	interior_rng.seed = 777
	for b in town_map.buildings:
		var tag := "%s[%s]" % [label_prefix, b.building_name]
		runner.assert_true(b.tile_rect.size.x >= 4 and b.tile_rect.size.y >= 4, "%s tile_rect >= 4x4" % tag)
		runner.assert_true(
			b.tile_rect.position.x >= 1 and b.tile_rect.position.y >= 1 and b.tile_rect.end.x <= TownMap.MAP_WIDTH_TILES - 1 and b.tile_rect.end.y <= TownMap.MAP_HEIGHT_TILES - 1,
			"%s tile_rect inside map bounds" % tag
		)
		runner.assert_true(b.world_rect.size.x > 0.0 and b.world_rect.size.y > 0.0, "%s world_rect positive size" % tag)
		var b_outside := b.door_world_pos + Vector2(0, 16)
		var b_inside := b.random_interior_world_pos(interior_rng)
		runner.assert_true(b.world_rect.has_point(b_inside), "%s interior pos inside world_rect" % tag)
		runner.assert_true(town_map.nav_grid.find_world_path(b_outside, b_inside, false).size() >= 2, "%s human can path through door" % tag)
		if not b.is_breached():
			runner.assert_eq(town_map.nav_grid.find_world_path(b_outside, b_inside, true).size(), 0, "%s zombie blocked by closed door" % tag)
