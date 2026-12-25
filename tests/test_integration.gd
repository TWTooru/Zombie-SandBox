extends RefCounted

## Multi-day end-to-end integration test for MainSimulation assembly and full subsystem reset.


func run(runner: Node) -> bool:
	SimConfig.reset_to_defaults()
	SimConfig.initial_population = 80
	SimConfig.initial_infected = 2
	SimConfig.armed_ratio = 0.2
	SimConfig.sim_speed = 5.0

	var packed: PackedScene = load("res://main/main_simulation.tscn")
	runner.assert_true(packed != null, "main_simulation.tscn loads cleanly")
	var sim: MainSimulation = packed.instantiate()
	runner.add_child(sim)

	var counts0 := sim.get_population_counts()
	runner.assert_eq(counts0["humans"] + counts0["zombies"], 80, "spawns exact initial_population")
	runner.assert_eq(counts0["zombies"], 2, "spawns exact initial_infected")
	runner.assert_eq(counts0["armed"], 16, "spawns exact armed survivor ratio")

	# Indoor-spawned survivors are registered in their BuildingZone; patient zero keeps current_building == null
	for a: Agent in sim.agents:
		if a.stats.role == AgentStats.Role.ZOMBIE:
			runner.assert_eq(a.current_building, null, "initial zombie keeps current_building == null")
		else:
			var inside_any := false
			for b: BuildingZone in sim.town_map.buildings:
				if b.world_rect.has_point(a.position):
					inside_any = true
					break
			if inside_any and a.current_building != null:
				runner.assert_eq(a.stats.state_name, &"SHELTERED", "indoor-spawned survivor starts SHELTERED")

	# MainSimulation._process clamps huge frame delta to <= 0.1s
	SimConfig.sim_speed = 1.0
	var accum_before: float = sim.clock.accum_hours
	sim._process(5.0)
	runner.assert_true(is_equal_approx(sim.clock.accum_hours - accum_before, 0.1), "_process clamps huge delta to 0.1s")
	SimConfig.sim_speed = 5.0

	# Simulate 40 seconds of 5x gameplay (~200 sim hours = >8 days)
	for _i in range(400):
		sim.step_frame(0.1)

	runner.assert_true(sim.clock.current_day >= 8, "simulation advances past Day 8 autonomously")
	runner.assert_true(sim.chart.samples.size() >= 8, "chart records multi-day population curve")

	# Click selection via spatial grid
	var any_agent: Agent = sim.agents[0]
	var picked := sim.pick_agent_at_world_pos(any_agent.position)
	runner.assert_true(picked != null, "world click picks pixel agent")
	runner.assert_eq(sim.pick_agent_at_world_pos(Vector2(-9999.0, -9999.0)), null, "empty click returns null")

	# Review Focus #4: Mid-run reset clears all subsystems (sounds, evolution tiers, chart, dead count)
	sim.sound_manager.emit_noise(Vector2(200, 200), &"gunshot", 1.0)
	sim.evolution_manager.unlocked_tier = 3
	sim.dead_count = 12
	SimConfig.initial_population = 60
	SimConfig.initial_infected = 1
	SimEvents.simulation_reset_requested.emit()

	var counts_reset := sim.get_population_counts()
	runner.assert_eq(counts_reset["humans"] + counts_reset["zombies"], 60, "reset respawns updated population")
	runner.assert_eq(counts_reset["zombies"], 1, "reset restores single patient zero")
	runner.assert_eq(sim.sound_manager.get_active_sounds().size(), 0, "reset leaves zero stale sounds")
	runner.assert_eq(sim.evolution_manager.unlocked_tier, 0, "reset clears unlocked evolution tiers")
	runner.assert_eq(sim.clock.current_day, 1, "reset rewinds clock to Day 1")
	runner.assert_eq(sim.dead_count, 0, "reset clears dead count")
	runner.assert_eq(sim.chart.samples.size(), 1, "reset clears stale chart samples")

	sim.free()

	_test_regional_start(runner, packed)
	_test_world_outlives_outcome(runner, packed)
	_test_crates_in_main_scene(runner, packed)
	SimConfig.reset_to_defaults()
	return true


## Default view, outbreak locations, and how the starting population spreads over the region.
func _test_regional_start(runner: Node, packed: PackedScene) -> void:
	SimConfig.reset_to_defaults()
	var sim: MainSimulation = packed.instantiate()
	runner.add_child(sim)
	runner.assert_true(is_equal_approx(sim.camera.zoom.x, 0.34), "opens zoomed out to 0.34x")
	runner.assert_eq(sim.camera.world_bounds, Rect2(0.0, 0.0, 4224.0, 2880.0), "camera covers the regional map")

	var occupied := 0
	var majors := 0
	for b: BuildingZone in sim.town_map.buildings:
		if b.is_major_landmark():
			majors += 1
			if not b.occupants.is_empty():
				occupied += 1
	runner.assert_true(float(occupied) / float(majors) >= 0.8, "most strongholds start inhabited")

	SimConfig.initial_population = 200
	SimConfig.initial_infected = 3
	SimConfig.patient_zero_spawn = SimConfigNode.SpawnMode.TRANSIT_HUB
	sim.start_new_simulation()
	var hub: BuildingZone = sim.town_map.get_buildings_by_type(BuildingZone.BuildingType.TRANSIT_HUB)[0]
	var infected_in_hub := 0
	for a: Agent in sim.agents:
		if a.stats.role == AgentStats.Role.ZOMBIE and hub.world_rect.has_point(a.position):
			infected_in_hub += 1
	runner.assert_eq(infected_in_hub, 3, "TRANSIT_HUB spawn starts the outbreak inside the hub")
	var farm: BuildingZone = sim.town_map.get_buildings_by_type(BuildingZone.BuildingType.FARM)[0]
	runner.assert_true(not farm.occupants.is_empty(), "the remote farm starts inhabited")

	sim.free()


## One side dying out shows the banner but never freezes the world.
func _test_world_outlives_outcome(runner: Node, packed: PackedScene) -> void:
	SimConfig.reset_to_defaults()
	SimConfig.initial_population = 60
	SimConfig.sim_speed = 5.0
	var sim: MainSimulation = packed.instantiate()
	runner.add_child(sim)
	for a: Agent in sim.agents:
		if a.stats.role != AgentStats.Role.ZOMBIE:
			a.stats.hp = 0.0
	sim.step_frame(0.1)
	var after_first: float = sim.clock.get_day_float()
	sim.step_frame(0.1)
	runner.assert_true(sim.hud.get_outcome_text() != "", "extinction shows the outcome banner")
	runner.assert_true(sim.clock.get_day_float() > after_first, "time keeps passing after the outcome")
	sim.free()


## Crates dropped in the real scene are seen by survivors, and a restart removes them.
func _test_crates_in_main_scene(runner: Node, packed: PackedScene) -> void:
	SimConfig.reset_to_defaults()
	SimConfig.initial_population = 60
	var sim: MainSimulation = packed.instantiate()
	runner.add_child(sim)
	var spot: Vector2 = sim.town_map.nav_grid.tile_to_world(Vector2i(90, 47))
	var civ: Agent = null
	for a: Agent in sim.agents:
		if a.stats.role == AgentStats.Role.CIVILIAN and a.current_building == null:
			civ = a
			break
	for a: Agent in sim.agents:
		if a.stats.role == AgentStats.Role.ZOMBIE:
			a.stats.hp = 0.0
	civ.position = spot
	civ.stats.nerve = 0.9
	sim.spatial_grid.move(civ, spot)
	sim.supply_manager.add_drop(SupplyDrop.Kind.WEAPON, spot + Vector2(40.0, 0.0))
	for _i in range(60):
		sim.step_frame(0.1)
		if civ.stats.role == AgentStats.Role.ARMED:
			break
	runner.assert_eq(civ.stats.role, AgentStats.Role.ARMED, "a survivor in the main scene fetches a crate")
	sim.start_new_simulation()
	runner.assert_eq(sim.supply_manager.drops.size(), 0, "restart removes crates")
	sim.free()
