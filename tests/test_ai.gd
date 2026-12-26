extends RefCounted


func run(runner: Node) -> bool:
	var cfg := SimConfigNode.new()
	var town := TownMap.new()
	town.generate_town(20261221)
	var grid := SpatialGrid.new(64.0)
	var sound := SoundManager.new()
	var sched := AIScheduler.new()
	var rng := RandomNumberGenerator.new()
	rng.seed = 99

	# 1. Armed survivor shoots zombie -> emits gunshot -> zombie out of sight investigates gunshot
	var road_origin: Vector2 = town.nav_grid.tile_to_world(Vector2i(90, 47))
	var road_y: float = road_origin.y
	var shooter := Agent.new()
	shooter.setup(1, AgentStats.Role.ARMED, rng)
	shooter.stats.nerve = 0.95
	shooter.stats.skill = 1.0
	shooter.position = road_origin
	var near_z := Agent.new()
	near_z.setup(2, AgentStats.Role.ZOMBIE, rng)
	near_z.position = Vector2(road_origin.x + 60.0, road_y)
	var far_z := Agent.new()
	far_z.setup(3, AgentStats.Role.ZOMBIE, rng)
	far_z.position = Vector2(road_origin.x + 240.0, road_y) # 240px away: outside 72px sight, inside 460px gunshot!

	for a: Agent in [shooter, near_z, far_z]:
		grid.insert(a, a.position)
		sched.register_agent(a)

	var ctx := {
		"town": town,
		"grid": grid,
		"sound": sound,
		"config": cfg,
		"is_night": false,
		"rng": rng,
		"active_mutation": AgentStats.Mutation.NORMAL,
		"long_term_scale": 1.0,
	}
	for _i in range(6):
		sched.step_simulation(0.2, 0.2 / 3600.0, ctx)

	runner.assert_eq(shooter.stats.state_name, &"ENGAGE_COMBAT", "armed survivor engages nearby zombie")
	runner.assert_true(shooter.stats.ammo < 24, "shooting consumes ammo when infinite_ammo is false")
	runner.assert_eq(far_z.stats.state_name, &"INVESTIGATE_SOUND", "distant zombie investigates gunshot sound")

	# 2. Review Focus #5: ammo == 0 flees without firing; infinite_ammo restores combat; armory reloads
	sound.clear()
	shooter.stats.ammo = 0
	SurvivorFSM.decide(shooter, ctx)
	runner.assert_eq(shooter.stats.state_name, &"FLEE_TO_SHELTER", "0-ammo armed survivor flees to shelter")
	runner.assert_eq(sound.get_active_sounds().size(), 0, "0-ammo survivor emits no phantom gunshots")

	cfg.infinite_ammo = true
	shooter.attack_cooldown = 0.0
	SurvivorFSM.decide(shooter, ctx)
	runner.assert_eq(shooter.stats.state_name, &"ENGAGE_COMBAT", "infinite_ammo toggle immediately enables combat")
	runner.assert_eq(shooter.stats.ammo, 0, "infinite_ammo never decrements ammo negative")

	cfg.infinite_ammo = false
	var armory: BuildingZone = town.get_buildings_by_type(BuildingZone.BuildingType.ARMORY)[0]
	armory.enter(shooter)
	shooter.current_building = armory
	shooter.position = armory.random_interior_world_pos(rng)
	grid.move(shooter, shooter.position)
	sched.step_simulation(0.5, 1.0, ctx) # 1.0 sim hour inside unbroken armory
	runner.assert_true(shooter.stats.ammo >= 2, "sheltering inside armory replenishes ammo")

	# 3. Review Focus #3: Zombie drops target immediately once victim converts to ZOMBIE
	var victim := Agent.new()
	victim.setup(4, AgentStats.Role.CIVILIAN, rng)
	victim.position = near_z.position + Vector2(10.0, 0.0)
	grid.insert(victim, victim.position)
	victim.stats.role = AgentStats.Role.ZOMBIE
	ZombieFSM.decide(near_z, ctx)
	runner.assert_true(near_z.stats.state_name != &"BITE_INFECT", "zombie does not bite already-converted zombie")

	# 4. Review Focus #3: Freed agent in SpatialGrid or stale target does not crash FSMs
	var ephemeral := Agent.new()
	ephemeral.setup(5, AgentStats.Role.ZOMBIE, rng)
	ephemeral.position = armory.get_outside_door_world_pos(TownMap.TILE_SIZE) + Vector2(armory.door_outward) * 24.0
	grid.insert(ephemeral, ephemeral.position)
	ephemeral.free()
	var civ := Agent.new()
	civ.setup(6, AgentStats.Role.CIVILIAN, rng)
	civ.position = armory.get_outside_door_world_pos(TownMap.TILE_SIZE) + Vector2(armory.door_outward) * 4.0
	grid.insert(civ, civ.position)
	SurvivorFSM.decide(civ, ctx)
	runner.assert_eq(civ.stats.state_name, &"IDLE_WANDER", "freed zombie is ignored safely by SurvivorFSM")

	# 5. Civilian flees with scream when nerve < 0.45 and zombie is visible
	sound.clear()
	civ.stats.nerve = 0.25
	var spot_z := Agent.new()
	spot_z.setup(7, AgentStats.Role.ZOMBIE, rng)
	spot_z.position = civ.position + Vector2(30.0, 0.0)
	grid.insert(spot_z, spot_z.position)
	SurvivorFSM.decide(civ, ctx)
	runner.assert_eq(civ.stats.state_name, &"FLEE_TO_SHELTER", "panicked civilian flees visible zombie")
	runner.assert_true(sound.get_active_sounds().size() >= 1, "low-nerve survivor emits scream on fleeing")

	# 6. Zombie attacks unbroken door with sheltered occupant and breaches it
	var house: BuildingZone = town.get_buildings_by_type(BuildingZone.BuildingType.HOUSE)[0]
	var occupant := Agent.new()
	occupant.setup(8, AgentStats.Role.CIVILIAN, rng)
	house.enter(occupant)
	occupant.current_building = house
	occupant.stats.state_name = &"SHELTERED"
	occupant.position = house.random_interior_world_pos(rng)
	grid.insert(occupant, occupant.position)

	var door_z := Agent.new()
	door_z.setup(9, AgentStats.Role.ZOMBIE, rng)
	door_z.stats.apply_mutation(AgentStats.Mutation.BRUTE, 1.0)
	door_z.position = house.get_outside_door_world_pos(TownMap.TILE_SIZE) - Vector2(house.door_outward) * 2.0
	grid.insert(door_z, door_z.position)
	door_z.attack_cooldown = 0.0
	house.door_hp = 20.0
	sound.clear()
	ZombieFSM.decide(door_z, ctx)
	runner.assert_eq(door_z.stats.state_name, &"ATTACK_DOOR", "zombie near occupied unbroken door attacks door")
	runner.assert_true(house.is_breached(), "door breaches when zombie door damage exceeds remaining door_hp")

	# Sheltered occupant evacuates once building is breached
	SurvivorFSM.decide(occupant, ctx)
	runner.assert_true(occupant.current_building == null, "occupant leaves breached building")
	runner.assert_true(occupant.stats.state_name != &"SHELTERED", "occupant exits SHELTERED state after breach")

	# 7. AIScheduler sub-steps movement <= 8.0 px and removes dead agents cleanly
	var dead_z := Agent.new()
	dead_z.setup(10, AgentStats.Role.ZOMBIE, rng)
	dead_z.position = town.random_road_or_open_pos(rng)
	grid.insert(dead_z, dead_z.position)
	sched.register_agent(dead_z)
	dead_z.apply_bite_or_damage(500.0, false, 0.0, rng)
	var removed: Array[Agent] = sched.step_simulation(0.2, 0.2 / 3600.0, ctx)
	runner.assert_true(dead_z in removed, "AIScheduler returns dead agent in removed array")
	runner.assert_true(not (dead_z in grid.query_radius(dead_z.position, 64.0)), "dead agent removed from SpatialGrid")

	# 8. Sub-stepped movement blocks zombie from tunneling through unbroken door on large dt
	var intact_house: BuildingZone = town.get_buildings_by_type(BuildingZone.BuildingType.HOUSE)[1]
	var runner_z := Agent.new()
	runner_z.setup(11, AgentStats.Role.ZOMBIE, rng)
	runner_z.stats.apply_mutation(AgentStats.Mutation.RUNNER, 1.0)
	runner_z.position = intact_house.get_outside_door_world_pos(TownMap.TILE_SIZE) + Vector2(intact_house.door_outward) * 4.0
	runner_z.stats.state_name = &"CHASE_PREY"
	runner_z.path = PackedVector2Array([intact_house.random_interior_world_pos(rng)])
	runner_z.path_index = 0
	grid.insert(runner_z, runner_z.position)
	sched.register_agent(runner_z)
	sched.step_simulation(1.0, 1.0 / 3600.0, ctx) # ~44.8 px total movement (> 8.0 px)
	runner.assert_true(not intact_house.world_rect.has_point(runner_z.position), "sub-stepping blocks zombie from tunneling into unbroken building")

	# 9. Converting agent is NOT removed as dead, does not move, and converts after conversion_hours_left
	var conv_civ := Agent.new()
	conv_civ.setup(12, AgentStats.Role.CIVILIAN, rng)
	conv_civ.position = town.random_road_or_open_pos(rng)
	conv_civ.path = PackedVector2Array([conv_civ.position + Vector2(40.0, 0.0)])
	conv_civ.path_index = 0
	conv_civ.apply_bite_or_damage(150.0, true, 1.0, rng)
	var start_conv_pos: Vector2 = conv_civ.position
	grid.insert(conv_civ, conv_civ.position)
	sched.register_agent(conv_civ)
	var removed_conv: Array[Agent] = sched.step_simulation(0.2, 0.1, ctx)
	runner.assert_true(not (conv_civ in removed_conv), "converting agent is not removed as dead")
	runner.assert_eq(conv_civ.position, start_conv_pos, "converting agent does not move")
	sched.step_simulation(0.2, 2.0, ctx)
	runner.assert_eq(conv_civ.stats.role, AgentStats.Role.ZOMBIE, "converting agent becomes ZOMBIE after conversion duration")

	# 10. Freed agent in AIScheduler is pruned cleanly without errors
	var freed_a := Agent.new()
	freed_a.setup(13, AgentStats.Role.CIVILIAN, rng)
	freed_a.position = town.random_road_or_open_pos(rng)
	grid.insert(freed_a, freed_a.position)
	sched.register_agent(freed_a)
	freed_a.free()
	var removed_after_free: Array[Agent] = sched.step_simulation(0.2, 0.2 / 3600.0, ctx)
	runner.assert_eq(removed_after_free.size(), 0, "freed agent pruned cleanly by AIScheduler")

	# 11. Sheltered civilian inside an unbroken building containing a living zombie evacuates safely
	var compromised_house: BuildingZone = town.get_buildings_by_type(BuildingZone.BuildingType.HOUSE)[2]
	var trapped_civ := Agent.new()
	trapped_civ.setup(14, AgentStats.Role.CIVILIAN, rng)
	compromised_house.enter(trapped_civ)
	trapped_civ.current_building = compromised_house
	trapped_civ.stats.state_name = &"SHELTERED"
	trapped_civ.position = compromised_house.world_rect.get_center()
	grid.insert(trapped_civ, trapped_civ.position)
	sched.register_agent(trapped_civ)

	var inside_z := Agent.new()
	inside_z.setup(15, AgentStats.Role.ZOMBIE, rng)
	inside_z.position = trapped_civ.position + Vector2(12.0, 0.0)
	grid.insert(inside_z, inside_z.position)

	SurvivorFSM.decide(trapped_civ, ctx)
	runner.assert_true(trapped_civ.current_building != compromised_house, "civilian evacuates compromised unbroken shelter")
	runner.assert_true(trapped_civ.stats.state_name != &"SHELTERED", "evacuating civilian does not immediately re-enter SHELTERED")
	runner.assert_eq(trapped_civ.stats.state_name, &"FLEE_TO_SHELTER", "evacuating civilian enters FLEE_TO_SHELTER")
	runner.assert_true(
		not trapped_civ.path.is_empty() and not compromised_house.world_rect.has_point(trapped_civ.path[trapped_civ.path.size() - 1]),
		"evacuating civilian paths out of compromised shelter toward another shelter"
	)

	for _i in range(6):
		sched.step_simulation(0.2, 0.2 / 3600.0, ctx)
	runner.assert_true(trapped_civ.current_building != compromised_house, "civilian does not re-enter compromised shelter during movement")

	# 12. Fallback to fleeing outdoors away from threat when no safe shelter exists
	var saved_door_hps: Dictionary = {}
	for b: BuildingZone in town.buildings:
		saved_door_hps[b] = b.door_hp
		if b != compromised_house:
			b.door_hp = 0.0
	var solo_civ := Agent.new()
	solo_civ.setup(16, AgentStats.Role.CIVILIAN, rng)
	solo_civ.stats.nerve = 0.9  # the timid would freeze first
	compromised_house.enter(solo_civ)
	solo_civ.current_building = compromised_house
	solo_civ.stats.state_name = &"SHELTERED"
	solo_civ.position = compromised_house.world_rect.get_center()
	grid.insert(solo_civ, solo_civ.position)
	SurvivorFSM.decide(solo_civ, ctx)
	runner.assert_true(solo_civ.current_building == null, "civilian evacuates compromised shelter even when no other shelter exists")
	runner.assert_eq(solo_civ.stats.state_name, &"FLEE_TO_SHELTER", "civilian uses FLEE_TO_SHELTER outdoor fallback")
	runner.assert_true(not solo_civ.path.is_empty(), "outdoor fallback assigns a flee path out of compromised building")

	# Outdoor survivor with no safe shelter flees away from visible threat
	solo_civ.position = compromised_house.get_outside_door_world_pos(TownMap.TILE_SIZE) + Vector2(compromised_house.door_outward) * float(TownMap.TILE_SIZE)
	grid.move(solo_civ, solo_civ.position)
	inside_z.position = compromised_house.get_outside_door_world_pos(TownMap.TILE_SIZE)
	grid.move(inside_z, inside_z.position)
	solo_civ.path = PackedVector2Array()
	SurvivorFSM.decide(solo_civ, ctx)
	runner.assert_true(not solo_civ.path.is_empty(), "outdoor fallback sets flee-away path when threatened outside")
	runner.assert_true(
		solo_civ.path[solo_civ.path.size() - 1].distance_to(inside_z.position) > solo_civ.position.distance_to(inside_z.position),
		"outdoor fallback flees away from nearest threat"
	)
	for b: BuildingZone in saved_door_hps.keys():
		b.door_hp = float(saved_door_hps[b])

	# 13. Wall occlusion: outdoor armed survivor ignores zombie inside unbroken building;
	#     indoor-converted zombie (current_building == null) chases/bites sheltered human in same room
	var occ_house: BuildingZone = town.get_buildings_by_type(BuildingZone.BuildingType.HOUSE)[3]
	var outdoor_armed := Agent.new()
	outdoor_armed.setup(17, AgentStats.Role.ARMED, rng)
	outdoor_armed.stats.nerve = 0.95
	outdoor_armed.position = occ_house.get_outside_door_world_pos(TownMap.TILE_SIZE)
	grid.insert(outdoor_armed, outdoor_armed.position)
	# Zombies left wandering by earlier scenes are not part of this one.
	for stray: Node2D in grid.query_radius(outdoor_armed.position, 400.0, AgentStats.Role.ZOMBIE):
		grid.remove(stray)

	var indoor_z := Agent.new()
	indoor_z.setup(18, AgentStats.Role.ZOMBIE, rng)
	indoor_z.position = occ_house.get_inside_door_world_pos(TownMap.TILE_SIZE)
	grid.insert(indoor_z, indoor_z.position)

	SurvivorFSM.decide(outdoor_armed, ctx)
	runner.assert_true(outdoor_armed.stats.state_name != &"ENGAGE_COMBAT", "outdoor armed survivor does not shoot zombie behind unbroken wall")

	var sheltered_human := Agent.new()
	sheltered_human.setup(19, AgentStats.Role.CIVILIAN, rng)
	occ_house.enter(sheltered_human)
	sheltered_human.current_building = occ_house
	sheltered_human.stats.state_name = &"SHELTERED"
	sheltered_human.position = occ_house.world_rect.get_center()
	grid.insert(sheltered_human, sheltered_human.position)

	indoor_z.position = sheltered_human.position + Vector2(24.0, 0.0)
	indoor_z.current_building = null
	grid.move(indoor_z, indoor_z.position)
	ZombieFSM.decide(indoor_z, ctx)
	runner.assert_eq(indoor_z.stats.state_name, &"CHASE_PREY", "zombie converted inside unbroken building chases sheltered human in same room")

	# 14. PRISON replenishes armed survivor ammo and keeps reloading survivor sheltered
	var prisons: Array[BuildingZone] = town.get_buildings_by_type(BuildingZone.BuildingType.PRISON)
	runner.assert_true(not prisons.is_empty(), "town has a PRISON building")
	var prison: BuildingZone = prisons[0]
	if shooter.current_building != null and shooter.current_building is BuildingZone:
		(shooter.current_building as BuildingZone).leave(shooter)
	shooter.stats.ammo = 0
	shooter.reload_accum = 0.0
	prison.enter(shooter)
	shooter.current_building = prison
	shooter.stats.state_name = &"SHELTERED"
	shooter.position = prison.random_interior_world_pos(rng)
	grid.move(shooter, shooter.position)
	SurvivorFSM.decide(shooter, ctx)
	runner.assert_eq(shooter.stats.state_name, &"SHELTERED", "armed survivor stays sheltered in prison while reloading")
	sched.step_simulation(0.5, 1.0, ctx)
	runner.assert_true(shooter.stats.ammo >= 2, "sheltering inside prison replenishes ammo")

	# 15. Non-south door evacuation paths to get_outside_door_tile(), not door_tile + (0, 1)
	var west_building: BuildingZone = null
	for b: BuildingZone in town.buildings:
		if b.door_outward == Vector2i(-1, 0):
			west_building = b
			break
	runner.assert_true(west_building != null, "town has at least one west-facing building")
	var evac_civ := Agent.new()
	evac_civ.setup(20, AgentStats.Role.CIVILIAN, rng)
	var threat_z := Agent.new()
	threat_z.setup(21, AgentStats.Role.ZOMBIE, rng)
	if west_building != null:
		evac_civ.position = west_building.get_inside_door_world_pos(TownMap.TILE_SIZE)
		threat_z.position = west_building.world_rect.get_center()
		SurvivorFSM._flee_outdoors_away_from_threat(evac_civ, town, [threat_z] as Array[Agent], west_building, rng)
		runner.assert_true(not evac_civ.path.is_empty(), "west-door evacuation assigns a path")
		if not evac_civ.path.is_empty():
			var evac_end_tile: Vector2i = town.nav_grid.world_to_tile(evac_civ.path[evac_civ.path.size() - 1])
			runner.assert_eq(evac_end_tile, west_building.get_outside_door_tile(), "west-door evacuation exits to door_tile + (-1, 0)")
			runner.assert_true(evac_end_tile != west_building.door_tile + Vector2i(0, 1), "west-door evacuation does not use hardcoded south offset")

	# 16. Zombie goal-tile path cache reuses path for <= 2 Manhattan shift and invalidates on > 2 shift or state change
	sound.clear()
	var cache_z := Agent.new()
	cache_z.setup(22, AgentStats.Role.ZOMBIE, rng)
	cache_z.position = town.nav_grid.tile_to_world(Vector2i(129, 47))
	var cache_prey := Agent.new()
	cache_prey.setup(23, AgentStats.Role.CIVILIAN, rng)
	cache_prey.position = town.nav_grid.tile_to_world(Vector2i(127, 47))
	grid.insert(cache_z, cache_z.position)
	grid.insert(cache_prey, cache_prey.position)

	ZombieFSM.decide(cache_z, ctx)
	runner.assert_eq(cache_z.stats.state_name, &"CHASE_PREY", "cache zombie enters CHASE_PREY")
	runner.assert_eq(cache_z.cached_goal_tile, Vector2i(127, 47), "initial CHASE_PREY caches goal tile")
	runner.assert_eq(cache_z.cached_goal_state, &"CHASE_PREY", "initial CHASE_PREY caches state tag")
	var cached_path: PackedVector2Array = cache_z.path.duplicate()
	runner.assert_true(cached_path.size() > 1, "initial CHASE_PREY path has multiple waypoints")
	cache_z.path_index = 1

	# Move prey by 1 tile (Manhattan distance 1 <= 2): keep cached path and path_index
	cache_prey.position = town.nav_grid.tile_to_world(Vector2i(126, 47))
	grid.move(cache_prey, cache_prey.position)
	ZombieFSM.decide(cache_z, ctx)
	runner.assert_eq(cache_z.path, cached_path, "1-tile prey move keeps cached path")
	runner.assert_eq(cache_z.path_index, 1, "1-tile prey move does not reset path_index")
	runner.assert_eq(cache_z.cached_goal_tile, Vector2i(127, 47), "1-tile prey move keeps cached goal tile")

	# Move prey 4 tiles from cached tile (127 -> 131, Manhattan distance 4 > 2): invalidate and recompute
	cache_prey.position = town.nav_grid.tile_to_world(Vector2i(131, 47))
	grid.move(cache_prey, cache_prey.position)
	ZombieFSM.decide(cache_z, ctx)
	runner.assert_eq(cache_z.cached_goal_tile, Vector2i(131, 47), "4-tile prey move updates cached_goal_tile")
	runner.assert_eq(cache_z.path_index, 0, "4-tile prey move resets path_index to 0")

	# Entering BITE_INFECT clears cached_goal_state and cached_goal_tile
	cache_prey.position = cache_z.position + Vector2(8.0, 0.0)
	grid.move(cache_prey, cache_prey.position)
	ZombieFSM.decide(cache_z, ctx)
	runner.assert_eq(cache_z.stats.state_name, &"BITE_INFECT", "adjacent prey triggers BITE_INFECT")
	runner.assert_eq(cache_z.cached_goal_state, &"", "BITE_INFECT clears cached_goal_state")
	runner.assert_eq(cache_z.cached_goal_tile, Vector2i(-1, -1), "BITE_INFECT clears cached_goal_tile")

	# Cleanup
	sched.clear()
	grid.clear()
	for n: Node in [shooter, near_z, far_z, victim, civ, spot_z, occupant, door_z, dead_z, runner_z, conv_civ, trapped_civ, inside_z, solo_civ, outdoor_armed, indoor_z, sheltered_human, evac_civ, threat_z, cache_z, cache_prey, sound, town, cfg]:
		if is_instance_valid(n):
			n.free()
	return true
