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
	sim.set_view_floor(any_agent.floor_index)  # they may be upstairs, and clicks act on what is drawn
	var picked := sim.pick_agent_at_world_pos(any_agent.street_pos())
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

	_test_peaceful_start(runner, packed)
	_test_infected_start(runner, packed)
	_test_outbreak_in_a_peaceful_town(runner, packed)
	_test_town_life(runner, packed)
	await _test_town_cards(runner, packed)
	_test_regional_start(runner, packed)
	_test_world_outlives_outcome(runner, packed)
	_test_crates_in_main_scene(runner, packed)
	await _test_god_wiring(runner, packed)
	_test_feuds(runner, packed)
	await _test_why(runner, packed)
	_test_start_button(runner, packed)
	SimConfig.reset_to_defaults()
	return true


func _log_of(sim: MainSimulation) -> String:
	return sim.inspector_and_log._log_text.text


## One hour per step at 10x speed.
func _advance_hours(sim: MainSimulation, hours: int) -> void:
	for _i in range(hours):
		sim.step_frame(0.1)


func _test_peaceful_start(runner: Node, packed: PackedScene) -> void:
	SimConfig.reset_to_defaults()
	SimConfig.sim_speed = 10.0
	var sim: MainSimulation = packed.instantiate()
	runner.add_child(sim)
	runner.assert_eq(int(sim.get_population_counts()["zombies"]), 0, "default start is peaceful: no zombies")
	runner.assert_true(_log_of(sim).contains("對外道路全部中斷"), "default start is peaceful: the town is cut off")
	runner.assert_true(not _log_of(sim).contains("零號病人"), "default start is peaceful: no patient zero")
	_advance_hours(sim, 24 * 20)
	runner.assert_eq(sim.hud.get_outcome_text(), "", "default start is peaceful: no eradication banner")
	runner.assert_eq(sim.evolution_manager.unlocked_tier, 0, "default start is peaceful: no evolution")
	sim.free()


func _test_infected_start(runner: Node, packed: PackedScene) -> void:
	SimConfig.reset_to_defaults()
	SimConfig.initial_population = 60
	SimConfig.initial_infected = 1
	var sim: MainSimulation = packed.instantiate()
	runner.add_child(sim)
	runner.assert_true(_log_of(sim).contains("對外道路全部中斷"), "infected start still announces patient zero: cut off")
	runner.assert_true(_log_of(sim).contains("零號病人"), "infected start still announces patient zero")
	sim.step_frame(0.1)
	runner.assert_eq(sim.clock.outbreak_day, 1, "infected start still announces patient zero: outbreak day 1")
	sim.free()


func _test_outbreak_in_a_peaceful_town(runner: Node, packed: PackedScene) -> void:
	SimConfig.reset_to_defaults()
	SimConfig.initial_population = 60
	SimConfig.sim_speed = 10.0
	var sim: MainSimulation = packed.instantiate()
	runner.add_child(sim)
	_advance_hours(sim, 24 * 19)
	var victim: Agent = sim.agents[0]
	victim.apply_bite_or_damage(0.0, true, 1.0, null)
	_advance_hours(sim, 2)
	runner.assert_true(_log_of(sim).contains("爆發"), "infecting a peaceful town starts the outbreak")
	runner.assert_eq(sim.clock.get_outbreak_age(), 1, "infecting a peaceful town starts the outbreak: day 1")

	sim.evolution_manager.unlocked_tier = 2
	for a: Agent in sim.agents:
		if a.stats.role == AgentStats.Role.ZOMBIE or a.stats.is_infected or a.stats.is_converting:
			a.smite()
	_advance_hours(sim, 1)
	runner.assert_true(sim.hud.get_outcome_text().contains("疫情肅清"), "eradication resets evolution: banner")
	runner.assert_eq(sim.evolution_manager.unlocked_tier, 0, "eradication resets evolution")
	sim.free()


func _humans(sim: MainSimulation) -> Array[Agent]:
	var result: Array[Agent] = []
	for a: Agent in sim.agents:
		if a.stats.role != AgentStats.Role.ZOMBIE and a.stats.hp > 0.0 and not a.stats.is_converting:
			result.append(a)
	return result


func _fits_capacity(sim: MainSimulation) -> bool:
	for b: BuildingZone in sim.town_map.buildings:
		if sim.town_life.household_of(b).residents.size() > b.max_occupants:
			return false
	return true


func _fresh_sim(runner: Node, packed: PackedScene, population: int = 450) -> MainSimulation:
	SimConfig.reset_to_defaults()
	SimConfig.initial_population = population
	SimConfig.sim_speed = 10.0
	var sim: MainSimulation = packed.instantiate()
	runner.add_child(sim)
	return sim


func _test_town_life(runner: Node, packed: PackedScene) -> void:
	var sim := _fresh_sim(runner, packed)
	var all_housed := true
	for a: Agent in _humans(sim):
		all_housed = all_housed and a.home != null
	runner.assert_true(all_housed, "everyone starts with a home")
	runner.assert_true(_fits_capacity(sim), "everyone starts with a home: no house over capacity")

	_advance_hours(sim, 45)  # Day 2 23:00
	var indoors := 0
	var settled := 0
	for a: Agent in _humans(sim):
		if a.stats.state_name in [&"TRAVEL", &"HAUL", &"CAMP"]:
			continue
		settled += 1
		if a.current_building != null:
			indoors += 1
	runner.assert_true(settled > 100 and float(indoors) / float(settled) >= 0.9, "night empties the streets (%d/%d)" % [indoors, settled])

	var crowded: Household = null
	for b: BuildingZone in sim.town_map.buildings:
		var household: Household = sim.town_life.household_of(b)
		if crowded == null or household.residents.size() > crowded.residents.size():
			crowded = household
	var victim: Agent = crowded.residents[0]
	victim.apply_bite_or_damage(0.0, true, 1.0, null)
	_advance_hours(sim, 12)
	var clean := true
	for a: Agent in crowded.residents:
		clean = clean and is_instance_valid(a) and a.stats.role != AgentStats.Role.ZOMBIE and a.stats.hp > 0.0
	runner.assert_true(clean, "infecting a full house is safe")
	sim.free()

	sim = _fresh_sim(runner, packed, 1000)
	var camped := false
	for _i in range(5):
		_advance_hours(sim, 22)
		for a: Agent in sim.agents:
			camped = camped or a.stats.state_name == &"CAMP"
		_advance_hours(sim, 2)
		for a: Agent in sim.agents:
			camped = camped or a.stats.state_name == &"CAMP"
	runner.assert_true(camped, "a thousand people is safe: some sleep rough")
	runner.assert_true(_fits_capacity(sim), "a thousand people is safe: no house over capacity")
	sim.free()

	sim = _fresh_sim(runner, packed, 120)
	var before: Array[Agent] = sim.agents.duplicate()
	sim.god_toolbar.select(GodPowers.Power.SEND_SURVIVORS)
	sim.cast_at(_empty_spot(sim))
	_advance_hours(sim, 240)
	var newcomers_housed := 0
	for a: Agent in sim.agents:
		if not (a in before) and a.home != null:
			newcomers_housed += 1
	runner.assert_true(newcomers_housed >= 8, "sent survivors find homes (%d)" % newcomers_housed)
	sim.free()

	sim = _fresh_sim(runner, packed)
	_advance_hours(sim, 24 * 4)
	sim.start_new_simulation()
	var residents := 0
	var pending := 0
	var stored := 0.0
	for b: BuildingZone in sim.town_map.buildings:
		var household: Household = sim.town_life.household_of(b)
		residents += household.residents.size()
		pending += household.incoming.size()
		stored += household.food
	runner.assert_eq(residents, int(sim.get_population_counts()["humans"]), "restart mid-journey is safe: residents")
	runner.assert_true(_humans(sim).all(func(a: Agent) -> bool: return a.home_since_day == 0.0), "restart mid-journey is safe: the calendar starts again")
	runner.assert_eq(pending, 0, "restart mid-journey is safe: nothing on the way")
	runner.assert_true(absf(stored - sim.town_life.initial_food) < 0.01, "restart mid-journey is safe: fresh stores")
	_advance_hours(sim, 48)
	sim.free()

	var stories: Array = []
	for run in range(2):
		sim = _fresh_sim(runner, packed, 200)
		# The second telling is a restart of a game already under way.
		if run == 1:
			_advance_hours(sim, 24 * 8)
			sim.start_new_simulation()
		_advance_hours(sim, 24 * 15)
		var ties := 0
		var since := 0.0
		for a: Agent in _humans(sim):
			ties += a.close_ids.size()
			since += a.home_since_day
		stories.append([sim.get_population_counts()["humans"], sim.town_life.total_food(sim.agents), sim.dead_count, ties, since])
		sim.free()
	runner.assert_eq(stories[0], stories[1], "same seed, same story")


func _building_named(sim: MainSimulation, building_name: String) -> BuildingZone:
	for b: BuildingZone in sim.town_map.buildings:
		if b.building_name == building_name:
			return b
	return null


func _test_town_cards(runner: Node, packed: PackedScene) -> void:
	SimConfig.reset_to_defaults()
	SimConfig.sim_speed = 0.0
	var sim: MainSimulation = packed.instantiate()
	runner.add_child(sim)
	sim.step_frame(0.1)
	var panel: InspectorAndLog = sim.inspector_and_log
	runner.assert_true(sim.hud._counts_label.text.contains("存糧"), "the HUD reports the town's food")

	var house: BuildingZone = _building_named(sim, "民宅 07")
	var market: BuildingZone = sim.town_map.get_buildings_by_type(BuildingZone.BuildingType.SUPERMARKET)[0]
	var person: Agent = null
	for a: Agent in _humans(sim):
		if a.home != house and a.current_building == null:
			person = a
			break
	sim.town_life.leave_home(sim.town_life.household_of(house).residents[0])
	sim.town_life.settle(person, house)
	person.task = LifePlanner.Task.FETCH_FOOD
	person.task_target = market
	person.stats.state_name = &"TRAVEL"
	person.stats.carried_food = 12.0
	person.stats.hunger = 2.0
	panel.inspect_agent(person)
	var card: String = panel._inspector_details.text
	runner.assert_true(card.contains("出門搬糧 → " + market.building_name), "agent card shows errand and home: errand")
	runner.assert_true(card.contains("家：民宅 07"), "agent card shows errand and home: home")
	runner.assert_true(card.contains("背著 12 份"), "agent card shows errand and home: pack")
	runner.assert_true(card.contains("挨餓（2）"), "agent card shows errand and home: hunger")
	person.stats.hunger = 9.0
	panel.refresh_inspected_agent()
	runner.assert_true(panel._inspector_details.text.contains("快餓死（9）"), "agent card shows errand and home: starving")

	var household: Household = sim.town_life.household_of(house)
	household.food = 21.0
	house.max_door_hp = 200.0
	house.door_hp = 180.0
	var expected_home: int = 0
	for a: Agent in household.residents:
		if sim.town_life.is_at_home(a):
			expected_home += 1
	panel.inspect_building(house)
	card = panel._inspector_details.text
	runner.assert_eq(panel.get_inspector_title(), "民宅 07", "building card shows the pantry: name")
	runner.assert_true(card.contains("住戶 %d / %d（在家 %d）" % [household.residents.size(), house.max_occupants, expected_home]), "building card shows the pantry: residents")
	runner.assert_true(card.contains("存糧 21 份（約 %.1f 天）" % (21.0 / household.residents.size())), "building card shows the pantry: food")
	runner.assert_true(card.contains("大門 180 / 200"), "building card shows the pantry: door")
	household.food = 40.0
	sim.step_frame(0.1)
	runner.assert_true(panel._inspector_details.text.contains("存糧 40 份"), "card follows the pantry live")

	var floor_spot: Vector2 = Vector2.INF
	for tile: Vector2i in house.interior_tiles:
		var spot: Vector2 = sim.town_map.nav_grid.tile_to_world(tile)
		if sim.spatial_grid.query_radius(spot, sim.get_pick_radius()).is_empty():
			floor_spot = spot
			break
	sim.camera.set_zoom_level(2.0)
	sim.observe_at(floor_spot)
	runner.assert_eq(panel.get_inspector_title(), "民宅 07", "clicking a building inspects it")
	sim.observe_at(person.position)
	runner.assert_true(panel.get_inspector_title().begins_with("#"), "clicking a building inspects it: people come first")
	sim.observe_at(_empty_spot(sim))
	runner.assert_eq(panel.get_inspector_title(), "尚未選取個體", "clicking a building inspects it: open ground clears")

	panel.inspect_building(house)
	sim.start_new_simulation()
	runner.assert_eq(panel.get_inspector_title(), "尚未選取個體", "restart clears the building card")

	var tallest: Agent = _humans(sim)[0]
	tallest.arm()
	panel.inspect_agent(tallest)
	await runner.get_tree().process_frame
	await runner.get_tree().process_frame
	runner.assert_true(panel.get_parent().get_combined_minimum_size().y <= 720.0 - 64.0, "the sidebar still fits the window")
	sim.free()


## Default view, outbreak locations, and how the starting population spreads over the region.
func _test_regional_start(runner: Node, packed: PackedScene) -> void:
	SimConfig.reset_to_defaults()
	var sim: MainSimulation = packed.instantiate()
	runner.add_child(sim)
	runner.assert_true(is_equal_approx(sim.camera.zoom.x, 0.34), "opens zoomed out to 0.34x")
	runner.assert_eq(sim.camera.world_bounds, Rect2(0.0, 0.0, 4224.0, 2880.0), "camera covers the regional map")
	# Controls later in the tree are drawn and clicked first, so the HUD's banner must come after the side panels.
	runner.assert_true(sim.hud.get_index() > sim.chart.get_parent().get_index(), "outcome banner is above the right sidebar")
	runner.assert_true(sim.hud.get_index() > sim.param_drawer.get_index(), "outcome banner is above the parameter drawer")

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


func _paused_sim(runner: Node, packed: PackedScene) -> MainSimulation:
	SimConfig.reset_to_defaults()
	SimConfig.initial_population = 60
	SimConfig.sim_speed = 0.0
	var sim: MainSimulation = packed.instantiate()
	runner.add_child(sim)
	return sim


## A street position with nobody inside a strike radius.
func _empty_spot(sim: MainSimulation) -> Vector2:
	for x in range(84, 180):
		var spot: Vector2 = sim.town_map.nav_grid.tile_to_world(Vector2i(x, 47))
		if sim.spatial_grid.query_radius(spot, 80.0).is_empty():
			return spot
	return Vector2.ZERO


func _isolated_civilian(sim: MainSimulation) -> Agent:
	var spot: Vector2 = _empty_spot(sim)
	for a: Agent in sim.agents:
		if a.stats.role == AgentStats.Role.CIVILIAN and a.current_building == null:
			a.position = spot
			sim.spatial_grid.move(a, spot)
			return a
	return null


func _key(sim: MainSimulation, keycode: Key, echo: bool = false) -> void:
	var event := InputEventKey.new()
	event.keycode = keycode
	event.pressed = true
	event.echo = echo
	sim._unhandled_input(event)


func _kill_humans(sim: MainSimulation) -> void:
	for a: Agent in sim.agents:
		if a.stats.role != AgentStats.Role.ZOMBIE:
			a.stats.hp = 0.0
	sim.step_frame(0.1)


func _test_god_wiring(runner: Node, packed: PackedScene) -> void:
	# lightning works while paused, and smiting the watched agent is safe
	var sim := _paused_sim(runner, packed)
	var victim: Agent = _isolated_civilian(sim)
	SimEvents.agent_selected.emit(victim)
	sim.camera.follow_agent(victim)
	sim.god_toolbar.select(GodPowers.Power.LIGHTNING)
	sim.cast_at(victim.position)
	runner.assert_true(not (victim in sim.agents), "lightning works while paused: the body is gone")
	runner.assert_eq(sim.dead_count, 1, "lightning works while paused: the death is counted")
	runner.assert_true(sim.hud._counts_label.text.contains("死亡: 1"), "lightning works while paused: the HUD updates")
	await runner.get_tree().process_frame
	sim.step_frame(0.1)
	runner.assert_eq(sim.inspector_and_log.get_inspector_title(), "尚未選取個體", "smiting the watched agent is safe: card cleared")
	runner.assert_true(sim.camera.followed_agent == null, "smiting the watched agent is safe: camera released")
	runner.assert_true(sim.inspector_and_log._log_text.text.contains("神蹟：落雷擊中"), "the cast is written to the log")
	var lines: int = sim.inspector_and_log.get_log_count()
	sim.cast_at(_empty_spot(sim))
	sim.cast_at(_empty_spot(sim))
	runner.assert_eq(sim.inspector_and_log.get_log_count(), lines, "repeat casts share one log line")
	runner.assert_true(sim.inspector_and_log._log_text.text.contains("（3 次）"), "the shared line shows all three casts")

	# observe mode only inspects
	sim.god_toolbar.select(GodPowers.Power.OBSERVE)
	var before: int = sim.agents.size()
	var casts: int = sim.god_powers.intervention_count
	sim.cast_at(sim.agents[0].position)
	runner.assert_eq(sim.agents.size(), before, "observe mode only inspects: nobody changes")
	runner.assert_eq(sim.god_powers.intervention_count, casts, "observe mode only inspects: nothing counted")

	# number keys and Esc switch tools
	_key(sim, KEY_3)
	runner.assert_eq(sim.god_toolbar.selected, GodPowers.Power.LIGHTNING, "key 3 selects lightning")
	_key(sim, KEY_9, true)
	runner.assert_eq(sim.god_toolbar.selected, GodPowers.Power.LIGHTNING, "held keys do not repeat")
	sim._process(0.0)
	runner.assert_true(sim.god_cursor.visible, "cursor follows an armed tool")
	_key(sim, KEY_ESCAPE)
	runner.assert_eq(sim.god_toolbar.selected, GodPowers.Power.OBSERVE, "Esc returns to observe")
	sim._process(0.0)
	runner.assert_true(not sim.god_cursor.visible, "cursor hides in observe mode")

	# pick radius is 14 screen px
	sim.camera.set_zoom_level(0.2)
	runner.assert_true(is_equal_approx(sim.get_pick_radius(), 70.0), "pick radius is 14 screen px at 0.20x")
	var lone: Agent = _isolated_civilian(sim)
	runner.assert_eq(sim.pick_agent_at_world_pos(lone.position + Vector2(50.0, 0.0)), lone, "observe picking widens when zoomed out")
	sim.camera.set_zoom_level(3.2)
	runner.assert_true(is_equal_approx(sim.get_pick_radius(), 8.0), "pick radius never drops below half a sprite")

	# sent survivors shelter indoors
	var house: BuildingZone = sim.town_map.get_buildings_by_type(BuildingZone.BuildingType.HOUSE)[0]
	house.max_occupants = house.occupants.size() + 3
	var existing: Array[Agent] = sim.agents.duplicate()
	var highest_id: int = 0
	for a: Agent in existing:
		highest_id = maxi(highest_id, a.stats.agent_id)
	sim.god_toolbar.select(GodPowers.Power.SEND_SURVIVORS)
	sim.cast_at(house.world_rect.get_center())
	var sheltered := 0
	var newcomers := 0
	var ids_are_new := true
	for a: Agent in sim.agents:
		if a in existing:
			continue
		newcomers += 1
		ids_are_new = ids_are_new and a.stats.agent_id > highest_id
		if a.stats.state_name == &"SHELTERED" and a.current_building == house:
			sheltered += 1
	runner.assert_eq(newcomers, 10, "ten survivors arrive")
	runner.assert_true(ids_are_new, "newcomers get fresh ids")
	runner.assert_eq(sheltered, 3, "sent survivors shelter indoors up to capacity")
	runner.assert_eq(house.occupants.size(), house.max_occupants, "the building is not overfilled")

	# reset clears god state
	sim.god_toolbar.select(GodPowers.Power.WEAPON_DROP)
	sim.cast_at(_empty_spot(sim))
	sim.god_toolbar.select(GodPowers.Power.LIGHTNING)
	sim.start_new_simulation()
	runner.assert_eq(sim.supply_manager.drops.size(), 0, "reset clears god state: crates")
	runner.assert_eq(sim.god_powers.intervention_count, 0, "reset clears god state: count")
	runner.assert_eq(sim.god_toolbar.selected, GodPowers.Power.OBSERVE, "reset clears god state: tool")
	sim.free()

	# outcome reports interventions, and returns after a revival
	sim = _paused_sim(runner, packed)
	_kill_humans(sim)
	runner.assert_true(sim.hud.get_outcome_text().contains("你從未出手"), "outcome says when the player never acted")
	sim.hud.hide_outcome_banner()
	sim.god_toolbar.select(GodPowers.Power.SEND_SURVIVORS)
	sim.cast_at(_empty_spot(sim))
	sim.god_toolbar.select(GodPowers.Power.SOUND)
	sim.cast_at(_empty_spot(sim))
	sim.step_frame(0.1)
	_kill_humans(sim)
	runner.assert_true(sim.hud.get_outcome_text().contains("你出手 2 次"), "revival after extinction: the banner returns with the count")
	sim.free()


## Raids inside the real scene: restarting, a struck leader, and the same story twice.
func _test_feuds(runner: Node, packed: PackedScene) -> void:
	var sim := _fresh_sim(runner, packed)
	_advance_hours(sim, 24 * 3)
	var home: Household = null
	var target: BuildingZone = null
	for b: BuildingZone in sim.town_map.get_buildings_by_type(BuildingZone.BuildingType.HOUSE):
		var household: Household = sim.town_life.household_of(b)
		if household.residents.size() >= 5:
			home = household
			break
	for b: BuildingZone in sim.town_map.get_buildings_by_type(BuildingZone.BuildingType.HOUSE):
		if b != home.building and sim.town_life.household_of(b).residents.size() >= 2:
			target = b
			break
	for resident: Agent in home.residents:
		resident.stats.conscience = 0.3
		resident.stats.nerve = 0.8
	runner.assert_true(sim.town_life.raid_board.muster(home, target, sim.clock.get_day_float()) != null, "restart mid-raid is safe: a raid is on")
	_advance_hours(sim, 1)
	sim.start_new_simulation()
	runner.assert_true(sim.town_life.raid_board.raids.is_empty() and _humans(sim).all(func(a: Agent) -> bool: return a.raid == null), "restart mid-raid is safe")
	_advance_hours(sim, 48)

	var boss: Agent = null
	for b: BuildingZone in sim.town_map.get_buildings_by_type(BuildingZone.BuildingType.HOUSE):
		var household: Household = sim.town_life.household_of(b)
		if household.leader != null and household.residents.size() >= 3:
			home = household
			boss = household.leader
			break
	boss.stats.hp = 100.0
	sim.god_toolbar.select(GodPowers.Power.LIGHTNING)
	sim.cast_at(boss.position)
	_advance_hours(sim, 26)
	runner.assert_true(home.leader != boss, "striking a leader changes the leader")
	sim.free()

	var stories: Array = []
	for _run in range(2):
		sim = _fresh_sim(runner, packed, 200)
		var deaths: Dictionary = {}
		var bus: Node = runner.get_tree().root.get_node(^"SimEvents")
		var count := func(_agent: Node2D, cause: StringName) -> void: deaths[cause] = int(deaths.get(cause, 0)) + 1
		bus.agent_died.connect(count)
		_advance_hours(sim, 24 * 40)
		stories.append([sim.get_population_counts()["humans"], sim.town_life.total_food(sim.agents), deaths, sim.town_life.raid_board.started])
		bus.agent_died.disconnect(count)
		sim.free()
	runner.assert_eq(stories[0], stories[1], "same seed, same feuds (%s)" % str(stories[0]))


## The cards and the log say who is doing what, and why.
func _test_why(runner: Node, packed: PackedScene) -> void:
	SimConfig.reset_to_defaults()
	SimConfig.sim_speed = 0.0
	var sim: MainSimulation = packed.instantiate()
	runner.add_child(sim)
	sim.step_frame(0.1)
	var panel: InspectorAndLog = sim.inspector_and_log
	var life: TownLife = sim.town_life
	var house: BuildingZone = _building_named(sim, "民宅 07")
	var target: BuildingZone = _building_named(sim, "民宅 12")
	var farm: BuildingZone = sim.town_map.get_buildings_by_type(BuildingZone.BuildingType.FARM)[0]
	var home: Household = life.household_of(house)
	for resident: Agent in home.residents.duplicate():
		life.leave_home(resident)

	var people: Array[Agent] = []
	for a: Agent in _humans(sim):
		if people.size() < 14 and a.home != house and a.home != target:
			a.position = house.get_outside_door_world_pos()
			sim.spatial_grid.move(a, a.position)
			a.current_building = null
			life.settle(a, house)
			a.stats.conscience = 0.3 if people.size() < 5 else 0.9
			a.stats.nerve = 0.6
			a.stats.hp = 100.0
			a.stats.hunger = 0.0
			a.stats.trust = 0.5
			a.task = -1
			people.append(a)
	var boss: Agent = people[0]
	boss.stats.display_name = "Maya Chen"
	home.leader = boss
	home.food = 14.0
	home.grudges[target.building_id] = 60.0
	home.favours[farm.building_id] = 30.0
	var raid: RaidBoard.Raid = life.raid_board.muster(home, target, sim.clock.get_day_float())
	runner.assert_true(raid != null and raid.party.size() == 5, "leader card: a party of five")
	for i in range(1, 14):
		people[i].stats.grievance = 62.0 if i <= 9 else 10.0
	people[13].stats.conscience = 0.35
	people[13].stats.grievance = 62.0
	people[13].stats.grievance_reason = &"unfair"
	people[9].stats.grievance = 10.0

	panel.inspect_agent(boss)
	var card: String = panel._inspector_details.text
	for part: String in ["民宅 07 的頭目", "帶 4 人去搶 民宅 12", "家裡只剩 1 天的糧", "良心低", "和民宅 12 有仇", "良心:0.30", "住戶不滿 9 / 13 人"]:
		runner.assert_true(card.contains(part), "leader card: %s\n%s" % [part, card])
	panel.inspect_agent(people[13])
	card = panel._inspector_details.text
	for part: String in ["對頭目不滿 62", "分糧不公", "良心:0.35"]:
		runner.assert_true(card.contains(part), "resident card shows the grudge: %s\n%s" % [part, card])
	await runner.get_tree().process_frame
	await runner.get_tree().process_frame
	runner.assert_eq(panel._inspector_details.get_line_count(), card.split("\n").size(), "cards fit the panel: no line of a resident's card wraps")

	panel.inspect_building(house)
	card = panel._inspector_details.text
	for part: String in ["頭目 Maya Chen｜自己人先吃", "對頭目不滿 9 / 13 人", "和民宅 12 有仇", "欠%s人情" % farm.building_name]:
		runner.assert_true(card.contains(part), "building card shows politics: %s\n%s" % [part, card])
	var lonely: BuildingZone = _building_named(sim, "民宅 03")
	for resident: Agent in life.household_of(lonely).residents.duplicate().slice(1):
		life.leave_home(resident)
	life.household_of(lonely).leader = null
	panel.inspect_building(lonely)
	runner.assert_true(panel._inspector_details.text.contains("沒有頭目"), "building card shows politics: nobody in charge")

	sim.step_frame(0.1)
	panel.inspect_agent(boss)
	await runner.get_tree().process_frame
	await runner.get_tree().process_frame
	runner.assert_true(panel.get_parent().get_combined_minimum_size().y <= 720.0 - 64.0, "cards fit the panel")
	runner.assert_true(panel._log_text.size.y >= 130.0, "cards fit the panel: the log keeps its room (%.0f)" % panel._log_text.size.y)

	# Paused, so nobody has set off yet; put the captain on the road by hand.
	boss.stats.state_name = &"RAID"
	sim.step_frame(0.0)
	runner.assert_true(boss.visual._raiding and not people[13].visual._raiding, "raiders carry a red mark")

	# The card follows the person through every change.
	life.raid_board.disband(raid)
	life.raid_board.forget(boss)
	boss.task = -1
	boss.reasons = PackedStringArray(["膽子大"])
	boss.task = LifePlanner.Task.WANDER
	boss.stats.state_name = &"IDLE_WANDER"
	panel.inspect_agent(boss)
	runner.assert_true(panel._inspector_details.text.contains("為什麼：膽子大"), "card survives changes: a reason shown")
	life.settle(boss, lonely)
	sim.step_frame(0.0)
	card = panel._inspector_details.text
	runner.assert_true(card.contains("家：民宅 03") and not card.contains("為什麼") and not card.contains("的頭目"), "card survives changes: moved\n%s" % card)
	life.household_of(lonely).leader = boss
	sim.step_frame(0.0)
	runner.assert_true(panel._inspector_details.text.contains("民宅 03 的頭目"), "card survives changes: now in charge")
	boss.stats.is_infected = true
	boss.stats.conversion_hours_left = 0.0
	boss.reasons = PackedStringArray(["膽子大"])
	boss.task = LifePlanner.Task.FETCH_FOOD
	boss.task_target = farm
	boss.tick_conversion(0.1, AgentStats.Mutation.NORMAL, 1.0)
	sim.step_frame(0.0)
	card = panel._inspector_details.text
	runner.assert_true(not card.contains("為什麼") and not card.contains("家："), "card survives changes: turned\n%s" % card)
	runner.assert_true(not card.contains("出門搬糧"), "card survives changes: a zombie runs no errands\n%s" % card)
	_test_story_lines(runner, sim)
	sim.free()


func _test_story_lines(runner: Node, sim: MainSimulation) -> void:
	var life: TownLife = sim.town_life
	var rng := RandomNumberGenerator.new()
	rng.seed = 9
	var lines: Array[String] = []
	life.logged.connect(func(_key: String, text: String) -> void: lines.append(text))
	var house: BuildingZone = null
	for b: BuildingZone in sim.town_map.get_buildings_by_type(BuildingZone.BuildingType.HOUSE):
		var household: Household = life.household_of(b)
		if household.residents.size() >= 5 and household.residents.all(func(a: Agent) -> bool: return a.stats.role != AgentStats.Role.ZOMBIE):
			house = b
			break
	var home: Household = life.household_of(house)
	for resident: Agent in home.residents:
		resident.position = house.get_outside_door_world_pos()
		resident.stats.grievance = 90.0
		resident.stats.nerve = 0.65
	home.leader = home.residents[0]
	home.leader.stats.conscience = 0.7
	for i in range(100):
		if Leadership.try_overthrow(home, life, 100.0 + i * 6.0, rng) != &"":
			break
	runner.assert_eq(lines.filter(func(t: String) -> bool: return "推翻" in t).size(), 1, "log tells the story: an overthrow")

	lines.clear()
	var outcast: Agent = home.residents[1]
	Leadership.exile(home, outcast, life)
	runner.assert_eq(lines.filter(func(t: String) -> bool: return "趕走了" in t).size(), 1, "log tells the story: an exile")

	home.food = 500.0
	var thief: Agent = outcast
	thief.stats.hunger = 9.0
	var caught := false
	var unseen := false
	for _i in range(300):
		lines.clear()
		thief.stats.carried_food = 0.0
		home.food = 500.0
		match Thievery.steal(thief, home, life, rng):
			&"unseen":
				unseen = lines.size() == 1 and not thief.stats.display_name in lines[0]
			&"caught":
				caught = lines.filter(func(t: String) -> bool: return "偷糧被" in t and thief.stats.display_name in t).size() == 1
		if caught and unseen:
			break
	runner.assert_true(caught, "log tells the story: a thief caught")
	runner.assert_true(unseen, "log tells the story: an unseen theft names nobody")

	var raiders: Household = null
	for b: BuildingZone in sim.town_map.get_buildings_by_type(BuildingZone.BuildingType.HOUSE):
		if b != house and life.household_of(b).residents.size() >= 5:
			raiders = life.household_of(b)
			break
	for resident: Agent in raiders.residents:
		resident.position = raiders.building.get_outside_door_world_pos()
		resident.stats.conscience = 0.3
		resident.stats.nerve = 0.8
		resident.stats.hp = 100.0
		resident.stats.hunger = 0.0
	for resident: Agent in home.residents:
		resident.position += Vector2(2000.0, 0.0)
	var raid: RaidBoard.Raid = life.raid_board.muster(raiders, house, 200.0)
	for member: Agent in raid.party:
		member.position = house.get_outside_door_world_pos()
		member.current_building = null
	lines.clear()
	life.raid_board.tick(200.0, rng)
	life.raid_board.tick(200.01, rng)
	runner.assert_eq(lines.filter(func(t: String) -> bool: return "搶" in t).size(), 1, "log tells the story: one line for one raid %s" % str(lines))


## Opened as the game itself, nothing runs until the start button is pressed, and each start is a new town.
func _test_start_button(runner: Node, packed: PackedScene) -> void:
	SimConfig.reset_to_defaults()
	SimConfig.initial_population = 60
	var sim: MainSimulation = packed.instantiate()
	sim.opens_with_start_screen = true
	runner.add_child(sim)
	sim.set_process(false)
	runner.assert_true(sim.start_screen.visible, "start button: the game opens on the start screen")
	runner.assert_eq(sim.agents.size(), 0, "start button: nobody is there yet")
	runner.assert_true(not sim.hud.visible and not sim.god_toolbar.visible, "start button: the rest of the controls wait")
	sim._process(0.1)
	runner.assert_eq(sim.clock.accum_hours, 0.0, "start button: time stands still")
	_key(sim, KEY_2)
	runner.assert_eq(sim.god_toolbar.selected, GodPowers.Power.OBSERVE, "start button: powers wait too")

	sim.start_screen.press_start()
	var first_map: int = SimConfig.map_seed
	var first_doors: Array[Vector2i] = _door_tiles(sim)
	runner.assert_true(not sim.start_screen.visible and sim.hud.visible and sim.god_toolbar.visible, "start button: hands over to the game")
	runner.assert_eq(sim.agents.size(), 60, "start button: the town is populated")
	runner.assert_true(("地圖編號 %d" % first_map) in _log_of(sim), "start button: the log names the map")
	sim._process(0.1)
	runner.assert_true(sim.clock.accum_hours > 0.0, "start button: time runs")

	SimEvents.simulation_reset_requested.emit()
	runner.assert_true(sim.start_screen.visible, "start button: restarting goes back to the start screen")
	runner.assert_true(str(first_map) in sim.start_screen.last_map_label.text, "start button: which remembers the last map")
	sim.start_screen.press_start()
	runner.assert_true(SimConfig.map_seed != first_map, "start button: another start, another map")
	runner.assert_true(_door_tiles(sim) != first_doors, "start button: and really another town")

	SimEvents.simulation_reset_requested.emit()
	sim.start_screen.map_edit.text = str(first_map)
	sim.start_screen.press_start()
	runner.assert_eq(_door_tiles(sim), first_doors, "start button: the number brings the same town back")
	sim.free()
	SimConfig.reset_to_defaults()


func _door_tiles(sim: MainSimulation) -> Array[Vector2i]:
	var tiles: Array[Vector2i] = []
	for building: BuildingZone in sim.town_map.buildings:
		tiles.append(building.door_tile)
	return tiles
