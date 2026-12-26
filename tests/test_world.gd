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
	runner.assert_eq(TownMap.MAP_WIDTH_TILES, 264, "TownMap width is 264 tiles")
	runner.assert_eq(TownMap.MAP_HEIGHT_TILES, 180, "TownMap height is 180 tiles")
	runner.assert_true(town.tile_layer != null, "TownMap creates TileMapLayer even without tileset_texture")
	runner.assert_true(town.tile_layer.tile_set != null, "TownMap builds fallback TileSet when tileset_texture is null")
	_verify_stronghold_counts(runner, town, "seed_20261221")
	_verify_all_buildings(runner, town, "seed_20261221")
	_verify_landmarks(runner, town, "seed_20261221")

	var hosp_2026: BuildingZone = town.get_buildings_by_type(BuildingZone.BuildingType.HOSPITAL)[0]
	var hosp_outside: Vector2 = hosp_2026.get_outside_door_world_pos(TownMap.TILE_SIZE)
	var nearby_rng := RandomNumberGenerator.new()
	nearby_rng.seed = 314
	var nearby_pos: Vector2 = town.random_nearby_walkable_pos(hosp_outside, 512.0, nearby_rng)
	var nearby_tile: Vector2i = town.nav_grid.world_to_tile(nearby_pos)
	runner.assert_true(not town.nav_grid.zombie_astar.is_point_solid(nearby_tile), "random_nearby_walkable_pos returns walkable tile")
	runner.assert_true(nearby_pos.distance_to(hosp_outside) <= 512.0 + 16.0, "random_nearby_walkable_pos within max_radius_px + tile")
	var nearby_inside_building := false
	for b_check: BuildingZone in town.buildings:
		if b_check.world_rect.has_point(nearby_pos):
			nearby_inside_building = true
			break
	runner.assert_true(not nearby_inside_building, "random_nearby_walkable_pos is outdoors outside all buildings")

	# Verify building geometry, strongholds, river connectivity, and landmarks across seeds covering both hospital columns
	var saw_col1_hospital := false
	var saw_col2_hospital := false
	var multi_town := TownMap.new()
	for test_seed: int in [1, 2, 3, 4, 5, 20261221]:
		multi_town.generate_town(test_seed)
		var tag := "seed_%d" % test_seed
		_verify_stronghold_counts(runner, multi_town, tag)
		_verify_all_buildings(runner, multi_town, tag)
		_verify_landmarks(runner, multi_town, tag)
		var hospitals := multi_town.get_buildings_by_type(BuildingZone.BuildingType.HOSPITAL)
		var farms := multi_town.get_buildings_by_type(BuildingZone.BuildingType.FARM)
		if hospitals.size() == 1:
			var hosp: BuildingZone = hospitals[0]
			if hosp.tile_rect.position.x < 80:
				saw_col1_hospital = true
			else:
				saw_col2_hospital = true
			if farms.size() == 1:
				var hosp_out: Vector2 = hosp.get_outside_door_world_pos(TownMap.TILE_SIZE)
				var farm_out: Vector2 = farms[0].get_outside_door_world_pos(TownMap.TILE_SIZE)
				runner.assert_true(
					multi_town.nav_grid.find_world_path(hosp_out, farm_out, false).size() >= 2,
					"%s river bridge connects hospital to farm" % tag
				)
	runner.assert_true(saw_col1_hospital and saw_col2_hospital, "tested seeds cover both hospital_col == 1 and hospital_col == 2")
	multi_town.free()

	var shelter := town.get_nearest_shelter(Vector2(200, 200))
	runner.assert_true(shelter != null, "nearest shelter exists")
	var outside := shelter.get_outside_door_world_pos(TownMap.TILE_SIZE)
	var inside := shelter.random_interior_world_pos(RandomNumberGenerator.new())
	var human_path := town.nav_grid.find_world_path(outside, inside, false)
	var zombie_path := town.nav_grid.find_world_path(outside, inside, true)
	runner.assert_true(human_path.size() >= 2, "human can path through closed door into shelter")
	runner.assert_eq(zombie_path.size(), 0, "zombie blocked from pathing inside locked door")

	var clamped := town.nav_grid.clamp_to_walkable(shelter.door_world_pos, outside, true)
	runner.assert_eq(clamped, outside, "closed door blocks zombie clamp_to_walkable tunneling")

	var breached_events: Array = []
	SimEvents.building_breached.connect(func(bid: int, bname: String, cause: StringName) -> void: breached_events.append([bid, bname, cause]), CONNECT_ONE_SHOT)
	var just_breached := town.damage_building_door(shelter, shelter.max_door_hp + 10.0)
	runner.assert_true(just_breached, "door breaches when damaged past max_door_hp")
	runner.assert_true(shelter.is_breached(), "shelter reports breached after door HP reaches 0")
	runner.assert_eq(breached_events.size(), 1, "breach emits SimEvents.building_breached")
	runner.assert_eq(breached_events[0][0], shelter.building_id, "building_breached payload matches building_id")
	runner.assert_eq(breached_events[0][2] if breached_events.size() > 0 else null, &"zombies", "breach is blamed on zombies by default")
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
	runner.assert_true(orphan_town.buildings.size() >= 24, "orphan TownMap generates >= 24 buildings")
	var orphan_source: TileSetSource = orphan_town.tile_layer.tile_set.get_source(0)
	runner.assert_true(orphan_source is TileSetAtlasSource, "orphan TownMap creates atlas source for legacy 8-tile texture")
	if orphan_source is TileSetAtlasSource:
		runner.assert_eq((orphan_source as TileSetAtlasSource).get_tiles_count(), 8, "legacy 128x16 texture registers exactly 8 tiles")
	orphan_town.generate_town(100)
	runner.assert_true(orphan_town.buildings.size() >= 24, "re-generating TownMap cleanly resets to >= 24 buildings")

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

	_test_repair_and_place_names(runner, town)
	_test_zombie_index(runner)

	for occ in occupants_temp:
		occ.free()
	orphan_town.free()
	a.free()
	b.free()
	z_node.free()
	town.free()
	return true


## Looking for zombies only has to give the same answer as looking for everyone and keeping the zombies.
func _test_zombie_index(runner: Node) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 5150
	var grid := SpatialGrid.new(64.0)
	var agents: Array[Agent] = []
	for i: int in range(200):
		var agent := Agent.new()
		agent.setup(i + 1, AgentStats.Role.ZOMBIE if i % 10 < 3 else AgentStats.Role.CIVILIAN, rng)
		agent.position = Vector2(rng.randf_range(0.0, 600.0), rng.randf_range(0.0, 600.0))
		grid.insert(agent, agent.position)
		agents.append(agent)
	# Some move far enough to change cell, and some leave.
	for i: int in range(0, 200, 7):
		agents[i].position = Vector2(rng.randf_range(0.0, 600.0), rng.randf_range(0.0, 600.0))
		grid.move(agents[i], agents[i].position)
	for i: int in range(3, 200, 23):
		grid.remove(agents[i])
	var same: int = 0
	for _i: int in range(50):
		var at := Vector2(rng.randf_range(0.0, 600.0), rng.randf_range(0.0, 600.0))
		var radius: float = rng.randf_range(10.0, 250.0)
		var expected: Array = []
		for node: Node2D in grid.query_radius(at, radius):
			if (node as Agent).stats.role == AgentStats.Role.ZOMBIE:
				expected.append(node.get_instance_id())
		var found: Array = []
		for node: Node2D in grid.query_radius(at, radius, AgentStats.Role.ZOMBIE):
			found.append(node.get_instance_id())
		expected.sort()
		found.sort()
		same += int(found == expected)
	runner.assert_eq(same, 50, "a zombie query finds the same agents as filtering everyone")

	var turner: Agent = agents[5]
	turner.stats.role = AgentStats.Role.CIVILIAN
	grid.clear()
	grid.insert(turner, turner.position)
	runner.assert_eq(grid.query_radius(turner.position, 1.0, AgentStats.Role.ZOMBIE).size(), 0, "the living are not listed as zombies")
	turner.stats.role = AgentStats.Role.ZOMBIE
	grid.move(turner, turner.position)
	runner.assert_eq(grid.query_radius(turner.position, 1.0, AgentStats.Role.ZOMBIE).size(), 1, "turning without stepping is picked up by move")
	grid.remove(turner)
	runner.assert_eq(grid.query_radius(turner.position, 1.0, AgentStats.Role.ZOMBIE).size(), 0, "a removed zombie is gone from the zombie query")
	grid.insert(turner, turner.position)
	grid.clear()
	runner.assert_eq(grid.query_radius(turner.position, 1.0, AgentStats.Role.ZOMBIE).size(), 0, "clear empties the zombie query")
	for agent: Agent in agents:
		agent.free()

	# Someone who turns while standing still (the scheduler's part of the job).
	var scheduler := AIScheduler.new()
	var still := Agent.new()
	still.setup(500, AgentStats.Role.CIVILIAN, rng)
	still.position = Vector2(300.0, 300.0)
	still.stats.is_infected = true
	still.stats.conversion_hours_left = 0.001
	grid.clear()
	grid.insert(still, still.position)
	scheduler.register_agent(still)
	scheduler.step_simulation(0.0, 0.01, {"grid": grid})
	runner.assert_eq(grid.query_radius(still.position, 1.0, AgentStats.Role.ZOMBIE).size(), 1, "someone who turns on the spot is found as a zombie at once")
	still.free()


## Door repair, breach causes, and place names used by the god powers.
func _test_repair_and_place_names(runner: Node, town: TownMap) -> void:
	var gb: BuildingZone = town.get_buildings_by_type(BuildingZone.BuildingType.SUPERMARKET)[0]
	var closed_coords: Vector2i = town.tile_layer.get_cell_atlas_coords(gb.door_tile)
	var causes: Array = []
	var on_breach := func(_bid: int, _bname: String, cause: StringName) -> void: causes.append(cause)
	SimEvents.building_breached.connect(on_breach)
	town.damage_building_door(gb, gb.door_hp, &"god")
	SimEvents.building_breached.disconnect(on_breach)
	runner.assert_eq(causes, [&"god"], "breach reports its cause")

	town.repair_building_door(gb)
	runner.assert_eq(gb.door_hp, gb.max_door_hp, "repair restores full door hp")
	runner.assert_true(town.nav_grid.zombie_astar.is_point_solid(gb.door_tile), "repaired door blocks zombies")
	runner.assert_true(not town.nav_grid.human_astar.is_point_solid(gb.door_tile), "repaired door admits humans")
	runner.assert_eq(town.tile_layer.get_cell_atlas_coords(gb.door_tile), closed_coords, "repaired door is drawn closed again")

	var farm: BuildingZone = town.get_buildings_by_type(BuildingZone.BuildingType.FARM)[0]
	runner.assert_eq(town.nearest_place_name(farm.world_rect.get_center()), "偏遠農場", "names the building under the point")
	for landmark: Dictionary in town.landmarks:
		if landmark["name"] == "北側大橋":
			runner.assert_eq(town.nearest_place_name(landmark["pos"]), "北側大橋", "names a bridge when standing on it")
	var house: BuildingZone = town.get_buildings_by_type(BuildingZone.BuildingType.HOUSE)[0]
	runner.assert_true(house.building_name.begins_with("民宅 "), "houses have Chinese names")


func _verify_stronghold_counts(runner: Node, town_map: TownMap, label_prefix: String) -> void:
	runner.assert_eq(town_map.get_buildings_by_type(BuildingZone.BuildingType.HOSPITAL).size(), 1, "%s has 1 hospital" % label_prefix)
	runner.assert_true(town_map.get_buildings_by_type(BuildingZone.BuildingType.ARMORY).size() >= 2, "%s has >=2 armories" % label_prefix)
	runner.assert_eq(town_map.get_buildings_by_type(BuildingZone.BuildingType.TRANSIT_HUB).size(), 1, "%s has 1 transit hub" % label_prefix)
	runner.assert_eq(town_map.get_buildings_by_type(BuildingZone.BuildingType.SUPERMARKET).size(), 1, "%s has 1 supermarket" % label_prefix)
	runner.assert_eq(town_map.get_buildings_by_type(BuildingZone.BuildingType.PRISON).size(), 1, "%s has 1 prison" % label_prefix)
	runner.assert_eq(town_map.get_buildings_by_type(BuildingZone.BuildingType.FARM).size(), 1, "%s has 1 farm" % label_prefix)
	runner.assert_true(town_map.get_buildings_by_type(BuildingZone.BuildingType.HOUSE).size() >= 18, "%s has >=18 houses" % label_prefix)


func _verify_landmarks(runner: Node, town_map: TownMap, label_prefix: String) -> void:
	runner.assert_true(town_map.landmarks.size() >= 9, "%s has >= 9 landmarks (7 strongholds + 2 bridges)" % label_prefix)
	var names: Array[String] = []
	for lm: Dictionary in town_map.landmarks:
		names.append(str(lm.get("name", "")))
		runner.assert_true(lm.has("pos") and lm.has("kind"), "%s landmark entry has pos and kind" % label_prefix)
	runner.assert_true("北側大橋" in names, "%s landmarks includes 北側大橋" % label_prefix)
	runner.assert_true("南側大橋" in names, "%s landmarks includes 南側大橋" % label_prefix)
	for b in town_map.buildings:
		if b.is_major_landmark():
			runner.assert_true(b.building_name in names, "%s landmarks includes stronghold %s" % [label_prefix, b.building_name])


func _verify_all_buildings(runner: Node, town_map: TownMap, label_prefix: String) -> void:
	var interior_rng := RandomNumberGenerator.new()
	interior_rng.seed = 777
	for b in town_map.buildings:
		var tag := "%s[%s]" % [label_prefix, b.building_name]
		runner.assert_true(b.tile_rect.size.x >= 12 and b.tile_rect.size.y >= 10, "%s tile_rect >= 12x10" % tag)
		runner.assert_true(
			b.tile_rect.position.x >= 1 and b.tile_rect.position.y >= 1 and b.tile_rect.end.x <= TownMap.MAP_WIDTH_TILES - 1 and b.tile_rect.end.y <= TownMap.MAP_HEIGHT_TILES - 1,
			"%s tile_rect inside map bounds" % tag
		)
		runner.assert_true(b.world_rect.size.x > 0.0 and b.world_rect.size.y > 0.0, "%s world_rect positive size" % tag)
		runner.assert_true(not b.interior_tiles.is_empty(), "%s interior_tiles is non-empty" % tag)
		for itile: Vector2i in b.interior_tiles:
			runner.assert_true(
				not town_map.nav_grid.human_astar.is_point_solid(itile) and not town_map.nav_grid.zombie_astar.is_point_solid(itile),
				"%s interior tile %s walkable for both grids" % [tag, str(itile)]
			)
		var b_outside := b.get_outside_door_world_pos(TownMap.TILE_SIZE)
		var b_inside := b.random_interior_world_pos(interior_rng)
		var b_inside_tile := town_map.nav_grid.world_to_tile(b_inside)
		runner.assert_true(
			not town_map.nav_grid.human_astar.is_point_solid(b_inside_tile) and not town_map.nav_grid.zombie_astar.is_point_solid(b_inside_tile),
			"%s random interior pos walkable in nav_grid" % tag
		)
		runner.assert_true(b.world_rect.has_point(b_inside), "%s interior pos inside world_rect" % tag)
		runner.assert_true(town_map.nav_grid.find_world_path(b_outside, b_inside, false).size() >= 2, "%s human can path through door" % tag)
		if not b.is_breached():
			runner.assert_eq(town_map.nav_grid.find_world_path(b_outside, b_inside, true).size(), 0, "%s zombie blocked by closed door" % tag)
