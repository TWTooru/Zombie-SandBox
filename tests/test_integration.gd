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
	SimConfig.reset_to_defaults()
	return true
