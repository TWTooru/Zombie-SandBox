extends RefCounted


func run(runner: Node) -> bool:
	var bus := SimEventsBus.new()
	var clock := SimulationClock.new()
	var days_emitted: Array[int] = []
	var hours_emitted: Array[Array] = []
	var ended_events: Array[Array] = []
	bus.day_passed.connect(func(d: int) -> void: days_emitted.append(d))
	bus.hour_passed.connect(func(d: int, h: int) -> void: hours_emitted.append([d, h]))
	bus.simulation_ended.connect(func(o: StringName, s: String) -> void: ended_events.append([o, s]))

	# Initial state
	runner.assert_eq(clock.current_day, 1, "initial day is 1")
	runner.assert_eq(clock.current_hour, 2, "initial hour is 2")
	runner.assert_eq(clock.get_formatted_time(), "Day 001 02:00", "initial formatted time is Day 001 02:00")
	runner.assert_true(absf(clock.get_day_float() - (1.0 + 2.0 / 24.0)) < 0.001, "initial day float matches Day 1 02:00")

	# Review Focus #1: Paused clock emits nothing
	var paused_delta := clock.advance(5.0, 0.0, bus)
	runner.assert_eq(paused_delta, 0.0, "paused clock advances 0 hours")
	runner.assert_eq(days_emitted.size(), 0, "paused clock emits no day_passed")
	runner.assert_eq(hours_emitted.size(), 0, "paused clock emits no hour_passed")

	# Review Focus #2: Large multi-day delta steps sequentially without skipping days or evolutions
	var evo := EvolutionManager.new()
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var z := Agent.new()
	z.setup(1, AgentStats.Role.ZOMBIE, rng)
	var zombies: Array[Agent] = [z]
	var unlocked_tiers: Array[int] = []
	bus.evolution_triggered.connect(func(tier: int, _n: String, _d: String) -> void: unlocked_tiers.append(tier))
	bus.day_passed.connect(func(d: int) -> void: evo.on_day_passed(d, 1.0, zombies, rng, bus))

	var advanced := clock.advance(24.0 * 11.0, 10.0, bus) # 2640 sim hours = 110 days in one giant jump!
	runner.assert_eq(advanced, 2640.0, "advance returns sim_hours_delta")
	runner.assert_eq(clock.current_day, 111, "110 days from Day 1 reaches Day 111")
	runner.assert_eq(clock.current_hour, 2, "110 full days preserves hour 2")
	runner.assert_eq(days_emitted.size(), 110, "every crossed day emitted sequentially")
	runner.assert_eq(hours_emitted.size(), 2640, "every crossed hour emitted sequentially")
	runner.assert_eq(unlocked_tiers, [1, 2, 3], "all 3 evolution tiers (Day 15, 45, 100) unlocked in order")
	runner.assert_eq(
		evo.active_mutation_pool,
		[AgentStats.Mutation.NORMAL, AgentStats.Mutation.RUNNER, AgentStats.Mutation.STALKER, AgentStats.Mutation.BRUTE],
		"evolution pool includes all unlocked mutations"
	)
	runner.assert_true(absf(evo.long_term_scale - 1.08) < 0.001, "Day 100+ grants 1.08 long-term stat scaling")

	# End conditions (converting agents delay termination)
	var still_running := clock.check_end_condition(0, 10, 1, bus)
	runner.assert_eq(still_running, &"", "converting human prevents premature zombies_win")
	runner.assert_eq(clock.ended, false, "clock remains active while converting > 0")

	var outcome := clock.check_end_condition(0, 10, 0, bus)
	runner.assert_eq(outcome, &"zombies_win", "0 humans triggers zombies_win outcome")
	runner.assert_eq(clock.ended, true, "ended flag set after zombies_win")
	runner.assert_eq(ended_events.size(), 1, "simulation_ended emitted once")
	runner.assert_eq(clock.advance(1.0, 5.0, bus), 5.0, "world keeps running after an outcome")
	runner.assert_eq(clock.check_end_condition(0, 10, 0, bus), &"", "same outcome is not announced twice")
	runner.assert_eq(clock.check_end_condition(5, 10, 0, bus), &"", "both sides present re-arms the outcome")
	runner.assert_eq(clock.ended, false, "outcome is re-armed")
	runner.assert_eq(clock.check_end_condition(0, 10, 0, bus), &"zombies_win", "outcome is announced again")

	# Humans win path on fresh reset
	clock.reset()
	runner.assert_eq(clock.current_day, 1, "reset restores day 1")
	runner.assert_eq(clock.current_hour, 2, "reset restores hour 2")
	runner.assert_eq(clock.ended, false, "reset clears ended")
	runner.assert_eq(clock.check_end_condition(5, 0, 0, bus), &"", "peace is not an eradication")
	runner.assert_eq(clock.get_outbreak_age(), 0, "no outbreak yet")
	runner.assert_true(clock.note_outbreak(), "first zombie starts the outbreak")
	runner.assert_true(not clock.note_outbreak(), "an ongoing outbreak is not announced again")
	runner.assert_eq(clock.get_outbreak_age(), 1, "outbreak day counts as day 1")
	runner.assert_eq(clock.check_end_condition(5, 0, 1, bus), &"", "a bitten survivor delays humans_win")
	runner.assert_eq(clock.check_end_condition(5, 0, 0, bus), &"humans_win", "outbreak ends with humans_win")
	runner.assert_eq(clock.get_outbreak_age(), 0, "eradication clears the outbreak")
	runner.assert_eq(clock.check_end_condition(0, 0, 0, bus), &"", "humans gone re-arms the outcome")
	runner.assert_eq(clock.check_end_condition(0, 0, 0, bus), &"town_dead", "an empty town without zombies has its own outcome")
	clock.reset()
	clock.note_outbreak()
	runner.assert_eq(clock.check_end_condition(0, 0, 0, bus), &"town_dead", "nobody left and no zombies left")
	runner.assert_eq(clock.get_outbreak_age(), 0, "a dead town has no outbreak")

	# DayNightCycle checks
	runner.assert_true(DayNightCycle.is_night_hour(18), "hour 18 is night")
	runner.assert_true(DayNightCycle.is_night_hour(23), "hour 23 is night")
	runner.assert_true(DayNightCycle.is_night_hour(0), "hour 0 is night")
	runner.assert_true(DayNightCycle.is_night_hour(5), "hour 5 is night")
	runner.assert_true(not DayNightCycle.is_night_hour(6), "hour 6 is day")
	runner.assert_true(not DayNightCycle.is_night_hour(12), "hour 12 is day")
	runner.assert_true(not DayNightCycle.is_night_hour(17), "hour 17 is day")

	var dnc := DayNightCycle.new()
	dnc.update_for_time(12, 0.0)
	runner.assert_eq(dnc.color, Color(1.0, 1.0, 1.0, 1.0), "midday color is full white")
	dnc.update_for_time(0, 0.0)
	runner.assert_eq(dnc.color, Color(0.62, 0.68, 0.88, 1.0), "midnight color matches readable blue tint")
	dnc.free()

	# EvolutionManager: ~35% mutation of living NORMAL zombies, freed-agent safety, and evolution_rate scaling
	evo.reset()
	runner.assert_eq(evo.unlocked_tier, 0, "evo reset clears unlocked_tier")
	runner.assert_eq(evo.active_mutation_pool, [AgentStats.Mutation.NORMAL], "evo reset restores base pool")
	runner.assert_eq(evo.long_term_scale, 1.0, "evo reset restores long_term_scale")

	var crowd: Array[Agent] = []
	for i in range(40):
		var za := Agent.new()
		za.setup(100 + i, AgentStats.Role.ZOMBIE, rng)
		crowd.append(za)
	var freed_z := Agent.new()
	freed_z.setup(999, AgentStats.Role.ZOMBIE, rng)
	crowd.append(freed_z)
	freed_z.free()

	evo.on_day_passed(8, 2.0, crowd, rng, bus) # effective_day = 16.0 >= 15.0 -> Tier 1
	runner.assert_eq(evo.unlocked_tier, 1, "evolution_rate=2.0 unlocks Tier 1 on Day 8")
	var mutated_runners: int = 0
	for za: Agent in crowd:
		if is_instance_valid(za) and za.stats.mutation == AgentStats.Mutation.RUNNER:
			mutated_runners += 1
	runner.assert_true(mutated_runners >= 6 and mutated_runners <= 24, "about 35% of living NORMAL zombies mutated to RUNNER")

	var picked := evo.pick_mutation_for_new_zombie(rng)
	runner.assert_true(picked in evo.active_mutation_pool, "pick_mutation_for_new_zombie draws from active_mutation_pool")

	# SimEvents autoload fallback when events == null
	var autoload_hours: Array[int] = []
	var autoload_handler := func(_d: int, h: int) -> void: autoload_hours.append(h)
	SimEvents.hour_passed.connect(autoload_handler)
	clock.reset()
	clock.advance(2.0, 1.0)
	SimEvents.hour_passed.disconnect(autoload_handler)
	runner.assert_eq(autoload_hours, [3, 4], "SimulationClock falls back to SimEvents autoload when events is null")

	for za: Agent in crowd:
		if is_instance_valid(za):
			za.free()
	z.free()
	bus.free()
	return true
