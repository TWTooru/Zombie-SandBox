extends RefCounted


func run(runner: Node) -> bool:
	var frames := PixelArtGenerator.get_character_frames(AgentStats.Role.ARMED, AgentStats.Mutation.NORMAL)
	runner.assert_eq(frames.size(), 2, "pixel generator builds 2 walk frames")
	runner.assert_eq(frames[0].get_size(), Vector2(16, 16), "character sprite is 16x16 pixel art")
	runner.assert_eq(frames[1].get_size(), Vector2(16, 16), "second walk frame is 16x16 pixel art")

	# Verify caching returns identical texture references
	var frames_cached := PixelArtGenerator.get_character_frames(AgentStats.Role.ARMED, AgentStats.Mutation.NORMAL)
	runner.assert_eq(frames_cached[0], frames[0], "get_character_frames caches textures statically")

	# Verify distinct zombie mutation sprites and town tileset atlas
	for mut: int in [
		AgentStats.Mutation.NORMAL,
		AgentStats.Mutation.RUNNER,
		AgentStats.Mutation.STALKER,
		AgentStats.Mutation.BRUTE,
	]:
		var z_frames := PixelArtGenerator.get_character_frames(AgentStats.Role.ZOMBIE, mut)
		runner.assert_eq(z_frames.size(), 2, "zombie mutation %d builds 2 walk frames" % mut)
		runner.assert_eq(z_frames[0].get_size(), Vector2(16, 16), "zombie mutation %d sprite is 16x16" % mut)

	var tileset_tex := PixelArtGenerator.create_town_tileset_texture()
	runner.assert_true(tileset_tex != null, "create_town_tileset_texture returns texture")
	runner.assert_eq(tileset_tex.get_size(), Vector2(288, 16), "town tileset atlas is 288x16 (18 tiles of 16x16)")
	var tileset_img := tileset_tex.get_image()
	for idx: int in range(16):
		runner.assert_true(tileset_img.get_pixel(idx * 16 + 8, 8).a > 0.9, "town tile %d has opaque center pixel" % idx)

	# Verify TownMap accepts PixelArtGenerator tileset cleanly
	var town := TownMap.new()
	town.generate_town(20261221, tileset_tex)
	runner.assert_true(town.tile_layer != null and town.tile_layer.tile_set != null, "TownMap uses PixelArtGenerator tileset")
	town.free()

	# Verify distinct role/mutation textures
	var civ_frames := PixelArtGenerator.get_character_frames(AgentStats.Role.CIVILIAN, AgentStats.Mutation.NORMAL)
	var stalker_frames := PixelArtGenerator.get_character_frames(AgentStats.Role.ZOMBIE, AgentStats.Mutation.STALKER)
	runner.assert_true(civ_frames[0].get_image().get_data() != stalker_frames[0].get_image().get_data(), "distinct pixel art across roles and mutations")
	runner.assert_true(frames[0].get_image().get_data() != frames[1].get_image().get_data(), "walk cycle frame 0 and frame 1 differ")

	# Track SimEvents emissions
	var infected_agents: Array[Node2D] = []
	var died_events: Array[Dictionary] = []
	var converted_events: Array[Dictionary] = []

	var on_infected := func(a: Node2D) -> void:
		infected_agents.append(a)
	var on_died := func(a: Node2D, cause: StringName) -> void:
		died_events.append({"agent": a, "cause": cause})
	var on_converted := func(a: Node2D, mut: int) -> void:
		converted_events.append({"agent": a, "mutation": mut})

	SimEvents.agent_infected.connect(on_infected)
	SimEvents.agent_died.connect(on_died)
	SimEvents.agent_converted.connect(on_converted)

	var rng := RandomNumberGenerator.new()
	rng.seed = 42
	var agent := Agent.new()
	runner.assert_true(agent.visual != null, "Agent creates visual in _init before entering tree")
	runner.assert_true(agent.visual.sprite != null, "AgentVisual creates Sprite2D in _init")
	runner.assert_eq(agent.visual.sprite.texture_filter, CanvasItem.TEXTURE_FILTER_NEAREST, "AgentVisual Sprite2D uses TEXTURE_FILTER_NEAREST")
	runner.assert_true(agent.stats != null, "Agent initializes stats in _init")
	agent.setup(7, AgentStats.Role.ARMED, rng)

	# Verify SpatialGrid compatibility
	var grid := SpatialGrid.new(64.0)
	grid.insert(agent, Vector2(100, 100))
	runner.assert_eq(grid.query_radius(Vector2(100, 100), 32.0, AgentStats.Role.ARMED).size(), 1, "SpatialGrid filters Agent by stats.role")
	grid.clear()
	runner.assert_eq(agent.stats.agent_id, 7, "setup assigns agent_id")
	runner.assert_eq(agent.stats.ammo, 24, "armed survivor starts with 24 ammo")
	runner.assert_true(agent.stats.fitness >= 0.2 and agent.stats.fitness <= 1.0, "fitness in [0.2, 1.0]")
	runner.assert_true(agent.stats.nerve >= 0.2 and agent.stats.nerve <= 1.0, "nerve in [0.2, 1.0]")
	runner.assert_true(agent.stats.skill >= 0.2 and agent.stats.skill <= 1.0, "skill in [0.2, 1.0]")
	runner.assert_true(agent.stats.trust >= 0.2 and agent.stats.trust <= 1.0, "trust in [0.2, 1.0]")
	runner.assert_true(not agent.stats.display_name.is_empty(), "setup assigns non-empty display_name")

	# Stat formula checks
	var human_day_speed := agent.stats.get_move_speed(false, 1.0)
	runner.assert_eq(human_day_speed, 38.0 + 20.0 * agent.stats.fitness, "human move speed matches formula")
	runner.assert_eq(agent.stats.get_sight_radius(false), 150.0, "human day sight radius is 150.0")
	runner.assert_eq(agent.stats.get_sight_radius(true), 150.0 * 0.85, "human night sight radius is 127.5")
	runner.assert_eq(agent.stats.get_hearing_multiplier(), 1.0, "human hearing multiplier is 1.0")

	var res := agent.apply_bite_or_damage(35.0, true, 1.0, rng)
	runner.assert_eq(res, &"alive", "non-lethal bite leaves armed human alive")
	runner.assert_eq(agent.stats.is_infected, true, "100% infection_chance infects bitten human")
	runner.assert_eq(infected_agents.size(), 1, "SimEvents.agent_infected emitted once on infection")

	# Second non-lethal bite should not emit agent_infected again
	var res_again := agent.apply_bite_or_damage(10.0, true, 1.0, rng)
	runner.assert_eq(res_again, &"alive", "second non-lethal bite leaves human alive")
	runner.assert_eq(infected_agents.size(), 1, "SimEvents.agent_infected emitted only once per agent")

	var res2 := agent.apply_bite_or_damage(100.0, true, 1.0, rng)
	runner.assert_eq(res2, &"converting", "infected lethal bite enters converting state")
	runner.assert_true(agent.stats.is_converting, "is_converting flag set")
	runner.assert_true(agent.stats.conversion_hours_left > 0.0, "conversion_hours_left initialized")

	var turned := agent.tick_conversion(2.0, AgentStats.Mutation.RUNNER, 1.0)
	runner.assert_true(turned, "conversion finishes after 2 sim hours")
	runner.assert_eq(agent.stats.role, AgentStats.Role.ZOMBIE, "converted agent becomes ZOMBIE")
	runner.assert_eq(agent.stats.mutation, AgentStats.Mutation.RUNNER, "converted zombie inherits active mutation")
	runner.assert_eq(converted_events.size(), 1, "SimEvents.agent_converted emitted on conversion")
	if converted_events.size() == 1:
		runner.assert_eq(converted_events[0].get("mutation"), AgentStats.Mutation.RUNNER, "agent_converted carries mutation")

	# Zombie mutation stats & visuals
	runner.assert_eq(agent.stats.get_move_speed(false, 1.0), 28.0 * 1.6, "RUNNER day speed is 1.6x zombie base")
	runner.assert_eq(agent.stats.get_move_speed(true, 1.0), 28.0 * 1.6 * 1.1, "night zombie speed adds 1.1x")

	agent.stats.apply_mutation(AgentStats.Mutation.STALKER, 1.0)
	runner.assert_eq(agent.stats.get_hearing_multiplier(), 1.7, "STALKER hearing multiplier is 1.7")
	runner.assert_eq(agent.stats.get_sight_radius(false), 122.4, "STALKER sight radius is 122.4")

	agent.stats.apply_mutation(AgentStats.Mutation.BRUTE, 1.0)
	runner.assert_eq(agent.stats.max_hp, 315.0, "BRUTE max_hp is 315.0")
	runner.assert_eq(agent.stats.hp, 315.0, "BRUTE hp resets to max_hp")
	runner.assert_eq(agent.stats.get_door_damage(), 18.0 * 2.5, "BRUTE door damage is 2.5x base")
	runner.assert_eq(agent.stats.get_move_speed(false, 1.0), 28.0 * 0.85, "BRUTE speed is 0.85x")

	agent.visual.refresh_appearance(agent.stats)
	runner.assert_eq(agent.visual.scale, Vector2(1.25, 1.25), "BRUTE scales pixel sprite to 1.25x")

	agent.stats.apply_mutation(AgentStats.Mutation.NORMAL, 1.0)
	agent.visual.refresh_appearance(agent.stats)
	runner.assert_eq(agent.visual.scale, Vector2.ONE, "non-BRUTE resets visual scale to 1.0")

	# Zombie lethal damage emits agent_died
	var z_kill := agent.apply_bite_or_damage(500.0, false, 0.0, rng)
	runner.assert_eq(z_kill, &"dead", "lethal damage to zombie returns dead")
	runner.assert_eq(died_events.size(), 1, "SimEvents.agent_died emitted on zombie kill")

	# Uninfected civilian killed permanently emits agent_died
	var civ := Agent.new()
	civ.setup(8, AgentStats.Role.CIVILIAN, rng)
	var civ_kill := civ.apply_bite_or_damage(200.0, false, 0.0, rng)
	runner.assert_eq(civ_kill, &"dead", "uninfected human lethal damage returns dead")
	runner.assert_eq(died_events.size(), 2, "SimEvents.agent_died emitted on uninfected human death")

	# Visual methods operate cleanly in tree
	runner.add_child(agent)
	agent.visual.update_animation(0.25, true, -1.0, false)
	agent.visual.flash_hit()
	agent.visual.show_shot_tracer(Vector2(50, 0))
	await runner.get_tree().process_frame
	agent.visual.update_animation(0.25, true, 1.0, true)

	SimEvents.agent_infected.disconnect(on_infected)
	SimEvents.agent_died.disconnect(on_died)
	SimEvents.agent_converted.disconnect(on_converted)

	agent.queue_free()
	civ.free()
	return true
