extends RefCounted


func run(runner: Node) -> bool:
	var cfg := SimConfigNode.new()
	runner.assert_eq(cfg.initial_population, 450, "default population is 450")
	runner.assert_eq(cfg.initial_infected, 0, "the town starts without zombies")
	runner.assert_eq(cfg.armed_ratio, 0.15, "default armed_ratio is 0.15")
	runner.assert_eq(cfg.patient_zero_spawn, SimConfigNode.SpawnMode.HOSPITAL, "default patient_zero_spawn is HOSPITAL")
	runner.assert_eq(cfg.map_seed, 20261221, "default map_seed is 20261221")
	runner.assert_eq(cfg.sim_speed, 1.0, "default sim_speed is 1.0")
	runner.assert_eq(cfg.infection_chance, 0.85, "default infection_chance is 0.85")
	runner.assert_eq(cfg.noise_multiplier, 1.0, "default noise_multiplier is 1.0")
	runner.assert_eq(cfg.weapon_accuracy_multiplier, 1.0, "default weapon_accuracy_multiplier is 1.0")
	runner.assert_eq(cfg.zombie_speed_multiplier, 1.0, "default zombie_speed_multiplier is 1.0")
	runner.assert_eq(cfg.evolution_rate, 1.0, "default evolution_rate is 1.0")
	runner.assert_eq(cfg.infinite_ammo, false, "default infinite_ammo is false")
	runner.assert_eq(cfg.show_sound_waves, true, "default show_sound_waves is true")
	runner.assert_eq(cfg.show_debug_overlay, true, "default show_debug_overlay is true")

	cfg.initial_population = 1500
	cfg.initial_infected = 1200
	cfg.armed_ratio = 0.9
	cfg.infection_chance = -0.5
	cfg.noise_multiplier = 9.0
	cfg.weapon_accuracy_multiplier = 0.01
	cfg.zombie_speed_multiplier = 10.0
	cfg.evolution_rate = -1.0
	cfg.sim_speed = 25.0
	cfg.patient_zero_spawn = 99
	cfg.sanitize()
	runner.assert_eq(cfg.initial_population, 1000, "population clamped to 1000")
	runner.assert_eq(cfg.initial_infected, 1000, "infected clamped to population")
	runner.assert_eq(cfg.armed_ratio, 0.5, "armed_ratio clamped to 0.5")
	runner.assert_eq(cfg.infection_chance, 0.0, "infection_chance clamped to 0.0")
	runner.assert_eq(cfg.noise_multiplier, 5.0, "noise_multiplier clamped to 5.0")
	runner.assert_eq(cfg.weapon_accuracy_multiplier, 0.1, "weapon_accuracy_multiplier clamped to 0.1")
	runner.assert_eq(cfg.zombie_speed_multiplier, 5.0, "zombie_speed_multiplier clamped to 5.0")
	runner.assert_eq(cfg.evolution_rate, 0.1, "evolution_rate clamped to 0.1")
	runner.assert_eq(cfg.sim_speed, 10.0, "sim_speed clamped to 10.0")
	runner.assert_eq(cfg.patient_zero_spawn, SimConfigNode.SpawnMode.HOSPITAL, "invalid patient_zero_spawn clamped/reset to valid enum")

	cfg.patient_zero_spawn = SimConfigNode.SpawnMode.TRANSIT_HUB
	cfg.sanitize()
	runner.assert_eq(cfg.patient_zero_spawn, SimConfigNode.SpawnMode.TRANSIT_HUB, "sanitize preserves TRANSIT_HUB spawn mode")

	cfg.initial_population = 10
	cfg.initial_infected = 0
	cfg.armed_ratio = -0.2
	cfg.infection_chance = 2.0
	cfg.sim_speed = -2.0
	cfg.sanitize()
	runner.assert_eq(cfg.initial_population, 50, "population clamped to 50")
	runner.assert_eq(cfg.initial_infected, 0, "no zombies is a valid start")
	cfg.initial_infected = -3
	cfg.sanitize()
	runner.assert_eq(cfg.initial_infected, 0, "negative infected clamped to 0")
	runner.assert_eq(cfg.armed_ratio, 0.0, "armed_ratio clamped to 0.0")
	runner.assert_eq(cfg.infection_chance, 1.0, "infection_chance clamped to 1.0")
	runner.assert_eq(cfg.sim_speed, 0.0, "sim_speed clamped to 0.0")

	cfg.infinite_ammo = true
	cfg.show_sound_waves = false
	cfg.show_debug_overlay = false
	cfg.map_seed = 42
	cfg.patient_zero_spawn = SimConfigNode.SpawnMode.RANDOM
	cfg.reset_to_defaults()
	runner.assert_eq(cfg.initial_population, 450, "reset restores population")
	runner.assert_eq(cfg.initial_infected, 0, "reset restores initial_infected")
	runner.assert_eq(cfg.armed_ratio, 0.15, "reset restores armed_ratio")
	runner.assert_eq(cfg.patient_zero_spawn, SimConfigNode.SpawnMode.HOSPITAL, "reset restores patient_zero_spawn")
	runner.assert_eq(cfg.map_seed, 20261221, "reset restores map_seed")
	runner.assert_eq(cfg.sim_speed, 1.0, "reset restores sim_speed")
	runner.assert_eq(cfg.infection_chance, 0.85, "reset restores infection_chance")
	runner.assert_eq(cfg.infinite_ammo, false, "reset restores infinite_ammo")
	runner.assert_eq(cfg.show_sound_waves, true, "reset restores show_sound_waves")
	runner.assert_eq(cfg.show_debug_overlay, true, "reset restores show_debug_overlay")

	runner.assert_true(SimConfig != null, "SimConfig autoload is registered")
	runner.assert_true(SimEvents != null, "SimEvents autoload is registered")

	var received: Array = []
	SimEvents.speed_changed.connect(func(mult: float) -> void: received.append(mult), CONNECT_ONE_SHOT)
	SimEvents.speed_changed.emit(5.0)
	runner.assert_eq(received.size(), 1, "SimEvents autoload emits speed_changed")
	runner.assert_eq(received[0], 5.0, "SimEvents speed_changed payload matches")

	var expected_signals: Array[String] = [
		"simulation_reset_requested",
		"speed_changed",
		"sound_emitted",
		"agent_spawned",
		"agent_infected",
		"agent_died",
		"agent_converted",
		"building_breached",
		"hour_passed",
		"day_passed",
		"evolution_triggered",
		"agent_selected",
		"camera_follow_requested",
		"simulation_ended",
	]
	for sig_name: String in expected_signals:
		runner.assert_true(SimEvents.has_signal(sig_name), "SimEvents has signal " + sig_name)

	cfg.free()
	return true
