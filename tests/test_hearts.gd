extends RefCounted

## Character in daily life: who leads, who eats first, who resents it.

var _runner: Node = null
var _town: TownMap = null
var _rng := RandomNumberGenerator.new()
var _next_id: int = 0

var _life: TownLife = null
var _agents: Array[Agent] = []
var _day: float = 2.0
var _grid: SpatialGrid = null
var _sched: AIScheduler = null
var _supplies: SupplyManager = null


func run(runner: Node) -> bool:
	_runner = runner
	_rng.seed = 2468
	_town = TownMap.new()
	_town.generate_town(20261221)

	_test_conscience()
	_test_election()
	_test_replacement()
	_test_acting_leader()
	_test_rationing()
	_test_grievance()
	_test_standing()
	_test_admission()
	_test_outsiders_food()
	_test_help()
	_test_hard_feelings()
	_test_sightings()
	_test_exile()
	_test_friends()
	_test_overthrow()
	_test_clash()
	_test_temptation()
	_test_theft()
	_test_punishment()
	_test_night_work()
	_test_reasons()
	_test_histories()

	_end_scene()
	_town.free()
	return true


# --- scene helpers ---

func _new_scene() -> void:
	_end_scene()
	_life = TownLife.new()
	_life.setup(_town, _rng)
	_life.accident_chance = 0.0
	_life.score_noise = 0.0
	_day = 2.0 + 4.0 / 24.0
	_grid = SpatialGrid.new(64.0)
	_sched = AIScheduler.new()
	_supplies = SupplyManager.new()
	_runner.add_child(_supplies)


func _end_scene() -> void:
	for agent: Agent in _agents:
		if is_instance_valid(agent):
			if agent.current_building != null:
				(agent.current_building as BuildingZone).leave(agent)
			agent.free()
	_agents.clear()
	if _supplies != null:
		_supplies.free()
		_supplies = null


func _house(index: int = 0) -> BuildingZone:
	return _town.get_buildings_by_type(BuildingZone.BuildingType.HOUSE)[index]


func _resident(house: BuildingZone, standing: float = 10.0, conscience: float = 0.7) -> Agent:
	_next_id += 1
	var agent := Agent.new()
	agent.setup(_next_id, AgentStats.Role.CIVILIAN, _rng)
	agent.stats.trust = 0.5
	agent.stats.nerve = 0.6
	agent.stats.fitness = 0.5
	agent.stats.standing = standing
	agent.stats.conscience = conscience
	agent.position = house.get_outside_door_world_pos()
	_life.settle(agent, house)
	_agents.append(agent)
	_grid.insert(agent, agent.position)
	_sched.register_agent(agent)
	return agent


func _set_food(building: BuildingZone, amount: float) -> void:
	var household: Household = _life.household_of(building)
	_life.initial_food += amount - household.food
	household.food = amount


## One whole day in hour steps: everyone wakes once and the morning business is done once.
func _pass_days(days: int) -> void:
	for _i in range(days * 24):
		_day += 1.0 / 24.0
		_life.tick(_agents, _day, 1.0, _rng)


## Runs the town the way the main scene does, in 0.2 hour steps, until `until` holds.
func _run_hours(hours: float, until: Callable) -> bool:
	for _i in range(int(round(hours * 5.0))):
		_day += 0.2 / 24.0
		_life.tick(_agents, _day, 0.2, _rng)
		var hour: int = int(fmod(_day, 1.0) * 24.0 + 0.001) % 24
		var ctx := {
			"town": _town, "grid": _grid, "sound": null, "config": null,
			"is_night": DayNightCycle.is_night_hour(hour), "rng": _rng,
			"supplies": _supplies, "life": _life, "day_float": _day, "hour": hour,
		}
		for dead: Agent in _sched.step_simulation(0.2, 0.2, ctx):
			_life.forget(dead)
			_agents.erase(dead)
			dead.free()
		if until.call():
			return true
	return false


func _building(type: int) -> BuildingZone:
	return _town.get_buildings_by_type(type)[0]


## A newcomer with nowhere to live, standing where they are told.
func _stranger(pos: Vector2) -> Agent:
	_next_id += 1
	var agent := Agent.new()
	agent.setup(_next_id, AgentStats.Role.CIVILIAN, _rng)
	agent.stats.trust = 0.5
	agent.stats.fitness = 0.5
	agent.position = pos
	_agents.append(agent)
	_grid.insert(agent, pos)
	_sched.register_agent(agent)
	return agent


func _books_balance() -> bool:
	return absf(_life.initial_food + _life.farmed_food - _life.eaten_food - _life.lost_food - _life.total_food(_agents)) < 0.01


# --- tests ---

func _test_conscience() -> void:
	var first: Array[float] = []
	var second: Array[float] = []
	for pass_index in range(2):
		var rng := RandomNumberGenerator.new()
		rng.seed = 55
		for i in range(1000):
			var stats := AgentStats.new()
			stats.roll_from_rng(i, AgentStats.Role.CIVILIAN, rng)
			(first if pass_index == 0 else second).append(stats.conscience)
	_runner.assert_true(first.min() >= 0.2 and first.max() <= 1.0 and first.min() < 0.3 and first.max() > 0.9, "conscience is rolled")
	_runner.assert_true(first == second, "conscience is rolled: same seed, same people")


func _test_election() -> void:
	_new_scene()
	var house: BuildingZone = _house(0)
	var household: Household = _life.household_of(house)
	var best := _resident(house, 20.0)
	_resident(house, 12.0)
	_resident(house, 8.0)
	_runner.assert_true(Leadership.elect(household) == best, "most respected leads")
	_pass_days(1)
	_runner.assert_true(household.leader == best, "most respected leads: takes over in the morning")

	_new_scene()
	var lines: Array[String] = []
	_life.logged.connect(func(_key: String, text: String) -> void: lines.append(text))
	var first := _resident(house, 20.0)
	var second := _resident(house, 12.0)
	_resident(house, 8.0)
	_set_food(house, 500.0)
	_pass_days(1)
	_runner.assert_true(lines.filter(func(t: String) -> bool: return "頭目" in t).is_empty(), "the opening elections are not news")
	first.stats.hp = 0.0
	_life.forget(first)
	_pass_days(1)
	_runner.assert_true("%s當上了%s的頭目" % [second.stats.display_name, house.building_name] in lines, "a new leader is news")

	var alone := _resident(_house(1), 30.0)
	_runner.assert_true(Leadership.elect(_life.household_of(alone.home)) == null, "most respected leads: nobody leads only themself")


func _test_replacement() -> void:
	for how: String in ["died", "turned", "moved"]:
		_new_scene()
		var house: BuildingZone = _house(0)
		var household: Household = _life.household_of(house)
		_set_food(house, 500.0)
		var boss := _resident(house, 20.0)
		var next := _resident(house, 12.0)
		var other := _resident(house, 8.0)
		_pass_days(1)
		other.stats.grievance = 40.0
		if how == "moved":
			_life.settle(boss, _house(1))
		else:
			if how == "died":
				boss.stats.hp = 0.0
			else:
				boss.stats.role = AgentStats.Role.ZOMBIE
			_life.forget(boss)
		_runner.assert_true(household.leader == null, "leader is replaced next morning: post is empty (%s)" % how)
		_pass_days(1)
		_runner.assert_true(household.leader == next, "leader is replaced next morning (%s)" % how)
		_runner.assert_true(other.stats.grievance == 0.0 and next.stats.grievance == 0.0, "leader is replaced next morning: old grudges drop (%s)" % how)

	_new_scene()
	var house: BuildingZone = _house(0)
	_set_food(house, 500.0)
	var boss := _resident(house, 20.0)
	var rival := _resident(house, 12.0)
	_pass_days(1)
	rival.stats.standing = 90.0
	_pass_days(3)
	_runner.assert_true(_life.household_of(house).leader == boss, "popularity alone changes nothing")


func _test_acting_leader() -> void:
	_new_scene()
	var house: BuildingZone = _house(0)
	var household: Household = _life.household_of(house)
	var boss := _resident(house, 20.0)
	var deputy := _resident(house, 12.0)
	_resident(house, 8.0)
	household.leader = boss
	_runner.assert_true(household.acting_leader() == boss, "someone acts for an absent leader: the leader when home")
	boss.position += Vector2(1000.0, 0.0)
	_runner.assert_true(household.acting_leader() == deputy, "someone acts for an absent leader")


func _test_rationing() -> void:
	_new_scene()
	var lead := _resident(_house(0), 20.0)
	for pair: Array in [[0.6, Leadership.Policy.SHARE], [0.59, Leadership.Policy.WORKERS], [0.4, Leadership.Policy.WORKERS], [0.39, Leadership.Policy.CRONIES]]:
		lead.stats.conscience = pair[0]
		_runner.assert_eq(Leadership.policy_of(lead), pair[1], "policy follows conscience (%.2f)" % pair[0])
	_runner.assert_eq(Leadership.policy_of(null), Leadership.Policy.SHARE, "policy follows conscience: no leader shares")

	for reverse: bool in [false, true]:
		var shares: Array[float] = _serve(0.8, 2.0, reverse)
		_runner.assert_true(shares == [0.5, 0.5, 0.5, 0.5], "shared short rations %s" % str(shares))
		shares = _serve(0.5, 3.0, reverse)
		_runner.assert_true(shares == [0.5, 1.0, 1.0, 0.5], "workers eat first %s" % str(shares))
		shares = _serve(0.3, 2.5, reverse)
		_runner.assert_true(shares == [1.0, 1.0, 0.25, 0.25], "cronies eat first %s" % str(shares))
		for conscience: float in [0.8, 0.5, 0.3]:
			shares = _serve(conscience, 10.0, reverse)
			_runner.assert_true(shares == [1.0, 1.0, 1.0, 1.0], "plenty means equal (%.1f)" % conscience)


## Four residents served from `food`: the leader, a friend of the leader, and two others.
## The friend and the first of the others did a day's work. Returns each share by resident.
func _serve(conscience: float, food: float, reverse: bool) -> Array[float]:
	_new_scene()
	var house: BuildingZone = _house(0)
	var household: Household = _life.household_of(house)
	var people: Array[Agent] = []
	for i in range(4):
		people.append(_resident(house, 20.0 - i, conscience if i == 0 else 0.7))
	household.leader = people[0]
	people[0].close_ids = [people[1].stats.agent_id]
	people[1].worked_today = true
	people[2].travelled = true
	_set_food(house, food)

	var order: Array[Agent] = people.duplicate()
	if reverse:
		order.reverse()
	var uneaten: Array[Agent] = order.duplicate()
	var shares: Array[float] = [0.0, 0.0, 0.0, 0.0]
	for agent: Agent in order:
		var share: float = Leadership.ration_for(household, agent, uneaten)
		shares[people.find(agent)] = share
		household.food -= share
		uneaten.erase(agent)
	return shares


func _test_grievance() -> void:
	_new_scene()
	var house: BuildingZone = _house(0)
	_set_food(house, 0.0)
	_resident(house, 20.0)
	var wary := _resident(house, 8.0)
	var loyal := _resident(house, 7.0)
	loyal.stats.trust = 1.0
	wary.stats.hunger = 2.5
	loyal.stats.hunger = 2.5
	_pass_days(1)
	_runner.assert_true(absf(wary.stats.grievance - 6.0) < 0.01, "grievance adds up: hungry (%.1f)" % wary.stats.grievance)
	_runner.assert_true(absf(loyal.stats.grievance - 3.0) < 0.01, "grievance adds up: trust softens it (%.1f)" % loyal.stats.grievance)
	_runner.assert_eq(wary.stats.grievance_reason, &"hungry", "grievance adds up: reason")
	wary.stats.hunger = 5.0
	_pass_days(1)
	_runner.assert_true(absf(wary.stats.grievance - 18.0) < 0.01, "grievance adds up: weak replaces hungry (%.1f)" % wary.stats.grievance)
	_set_food(house, 500.0)
	wary.stats.hunger = 0.0
	_pass_days(1)
	_runner.assert_true(absf(wary.stats.grievance - 13.0) < 0.01, "grievance adds up: a full day eases it (%.1f)" % wary.stats.grievance)
	_pass_days(5)
	_runner.assert_true(wary.stats.grievance == 0.0, "grievance adds up: never below zero")
	Leadership.add_grievance(wary, 500.0, &"exile")
	_runner.assert_true(wary.stats.grievance == 100.0, "grievance adds up: capped")

	_new_scene()
	_set_food(house, 2.5)
	var boss := _resident(house, 20.0, 0.3)
	var friend := _resident(house, 8.0)
	var outsider := _resident(house, 7.0)
	var other := _resident(house, 6.0)
	_life.household_of(house).leader = boss
	boss.close_ids = [friend.stats.agent_id]
	# Friendships already made, so none are dealt out this morning.
	_life.bonded = true
	_pass_days(1)
	_runner.assert_true(absf(outsider.stats.grievance - 10.0) < 0.01 and absf(other.stats.grievance - 10.0) < 0.01, "unfair share is remembered (%.1f)" % outsider.stats.grievance)
	_runner.assert_eq(outsider.stats.grievance_reason, &"unfair", "unfair share is remembered: reason")
	_runner.assert_true(friend.stats.grievance == 0.0 and boss.stats.grievance == 0.0, "unfair share is remembered: not by those favoured")
	_runner.assert_true(_books_balance(), "unfair share is remembered: books balance")

	_new_scene()
	for i in range(6):
		_resident(house, 10.0 + i)
	_set_food(house, 500.0)
	_pass_days(1)
	var sizes: Array[int] = []
	var mutual := true
	for agent: Agent in _agents:
		sizes.append(agent.close_ids.size())
		for id: int in agent.close_ids:
			mutual = mutual and agent.stats.agent_id in _life.agent_by_id(id).close_ids
	_runner.assert_true(sizes.max() <= 3 and sizes.max() >= 2 and mutual, "friends at the start are mutual and few %s" % str(sizes))


func _test_standing() -> void:
	_new_scene()
	var farm: BuildingZone = _town.get_buildings_by_type(BuildingZone.BuildingType.FARM)[0]
	var hauler := _resident(farm)
	hauler.stats.carried_food = 30.0
	_life.initial_food += 30.0
	_life.store_food(_life.household_of(farm), hauler)
	_runner.assert_true(absf(hauler.stats.standing - 16.0) < 0.01, "respect for work: hauling (%.2f)" % hauler.stats.standing)

	var farmer := _resident(farm)
	farmer.stats.state_name = &"WORK_FARM"
	_pass_days(1)
	_runner.assert_true(absf(farmer.stats.standing - 11.0) < 0.01, "respect for work: a day in the fields (%.2f)" % farmer.stats.standing)

	_new_scene()
	var house: BuildingZone = _house(0)
	_set_food(house, 500.0)
	var mender := _resident(house)
	house.door_hp = house.max_door_hp - 60.0
	mender.stats.state_name = &"REPAIR_DOOR"
	for _i in range(3):
		_day += 1.0 / 24.0
		_life.tick(_agents, _day, 1.0, _rng)
	_runner.assert_true(absf(mender.stats.standing - 12.0) < 0.01, "respect for work: mending (%.2f)" % mender.stats.standing)
	_life.settle(mender, _house(1))
	_runner.assert_true(absf(mender.stats.standing - 6.0) < 0.01, "respect for work: a newcomer starts lower (%.2f)" % mender.stats.standing)
	house.door_hp = house.max_door_hp


## A house of `count` whose leader has this conscience, everyone at home, with `food` in the pantry.
func _household(house: BuildingZone, count: int, conscience: float, food: float) -> Household:
	var household: Household = _life.household_of(house)
	for i in range(count):
		_resident(house, 20.0 - i, conscience)
	household.leader = household.residents[0]
	_set_food(house, food)
	return household


func _test_admission() -> void:
	var house: BuildingZone = _house(0)
	# [food per head once the newcomer is in, leader's conscience, welcome]
	for row: Array in [[3.0, 0.7, true], [3.0, 0.5, false], [7.0, 0.5, true], [7.0, 0.3, false], [9.0, 0.3, true]]:
		_new_scene()
		var household: Household = _household(house, 4, row[1], row[0] * 5.0)
		var guest := _stranger(house.door_world_pos)
		_runner.assert_eq(TownCustoms.accepts_newcomer(household, guest), row[2], "leader sets the admission bar (%.0f days, %.1f)" % [row[0], row[1]])

	_new_scene()
	var household: Household = _household(house, 4, 0.6, 500.0)
	var guest := _stranger(house.door_world_pos)
	guest.last_home_id = _house(1).building_id
	household.add_grudge(_house(1).building_id, 30.0)
	_runner.assert_true(not TownCustoms.accepts_newcomer(household, guest), "old scores close the door: grudge")
	household.grudges.clear()
	household.banned[guest.stats.agent_id] = true
	_runner.assert_true(not TownCustoms.accepts_newcomer(household, guest), "old scores close the door: thrown out before")
	household.banned.clear()
	household.known_thieves[guest.stats.agent_id] = 1
	_runner.assert_true(not TownCustoms.accepts_newcomer(household, guest), "old scores close the door: a known thief")
	household.leader.stats.conscience = 0.7
	_runner.assert_true(TownCustoms.accepts_newcomer(household, guest), "old scores close the door: the kindest forgive")
	for resident: Agent in household.residents:
		resident.position += Vector2(1000.0, 0.0)
	_runner.assert_true(not TownCustoms.accepts_newcomer(household, guest), "nobody home to let them in")

	var farm: BuildingZone = _building(BuildingZone.BuildingType.FARM)
	_new_scene()
	household = _household(farm, 3, 0.5, 0.0)
	guest = _stranger(farm.door_world_pos)
	guest.stats.fitness = 0.4
	_runner.assert_true(TownCustoms.accepts_newcomer(household, guest), "farm wants hands")
	household.leader.stats.conscience = 0.3
	_runner.assert_true(not TownCustoms.accepts_newcomer(household, guest), "farm wants hands: a hard leader wants strong ones")
	guest.stats.fitness = 0.5
	_runner.assert_true(TownCustoms.accepts_newcomer(household, guest), "farm wants hands: strong enough")

	_new_scene()
	household = _household(house, 4, 0.7, 20.0)
	var old_hand: Agent = household.residents[1]
	guest = _stranger(house.door_world_pos)
	_runner.assert_true(_life.admit(guest, house), "strangers cost goodwill: admitted")
	_runner.assert_true(absf(old_hand.stats.grievance - 5.0) < 0.01, "strangers cost goodwill (%.1f)" % old_hand.stats.grievance)
	_runner.assert_eq(old_hand.stats.grievance_reason, &"strangers", "strangers cost goodwill: reason")
	_runner.assert_true(guest.stats.grievance == 0.0 and household.leader.stats.grievance == 0.0, "strangers cost goodwill: not to the newcomer or the leader")


func _test_outsiders_food() -> void:
	var market: BuildingZone = _building(BuildingZone.BuildingType.SUPERMARKET)
	_new_scene()
	var outsider := _stranger(market.door_world_pos)
	outsider.last_home_id = _house(1).building_id
	_set_food(market, 3000.0)
	var household: Household = _life.household_of(market)
	_runner.assert_eq(TownCustoms.takeable(household, outsider), 3000.0, "market owner may hoard: nobody owns it")
	household = _household(market, 10, 0.5, 3000.0)
	_runner.assert_eq(TownCustoms.takeable(household, outsider), 2950.0, "market owner may hoard: a fair one keeps five each")
	household.leader.stats.conscience = 0.4
	_runner.assert_eq(TownCustoms.takeable(household, outsider), 2850.0, "market owner may hoard: a hard one keeps fifteen")
	household.leader.position += Vector2(1000.0, 0.0)
	_runner.assert_eq(TownCustoms.takeable(household, outsider), 2850.0, "market owner may hoard: the rule holds while away")
	household.add_grudge(_house(1).building_id, 30.0)
	_runner.assert_eq(TownCustoms.takeable(household, outsider), 0.0, "market owner may hoard: nothing for enemies")

	# Bitten and down, but not yet risen: they still live here, and nobody is left to keep anything back.
	for type: int in [BuildingZone.BuildingType.SUPERMARKET, BuildingZone.BuildingType.FARM]:
		_new_scene()
		var fallen: Household = _household(_building(type), 3, 0.7, 500.0)
		outsider = _stranger(fallen.building.door_world_pos)
		for resident: Agent in fallen.residents:
			resident.stats.is_converting = true
		_runner.assert_eq(TownCustoms.takeable(fallen, outsider), 500.0, "everyone there is turning: the stores are open")


func _test_help() -> void:
	var giver_house: BuildingZone = _house(0)
	var poor_house: BuildingZone = _house(1)
	# [food per head, conscience, owes the asker, rations given]
	for row: Array in [[8.0, 0.6, 0.0, 20.0], [6.0, 0.6, 0.0, 10.0], [8.0, 0.4, 0.0, 0.0], [8.0, 0.4, 20.0, 20.0], [4.0, 0.9, 0.0, 0.0]]:
		_new_scene()
		var giver: Household = _household(giver_house, 10, row[1], row[0] * 10.0)
		var asker := _resident(poor_house)
		giver.add_favour(poor_house.building_id, row[2])
		_runner.assert_eq(Leadership.aid_for(giver, asker), row[3], "kind neighbour gives (%.0f days, %.1f, owes %.0f)" % [row[0], row[1], row[2]])
		giver.add_grudge(poor_house.building_id, 30.0)
		_runner.assert_eq(Leadership.aid_for(giver, asker), 0.0, "kind neighbour gives nothing to enemies")

	for refused: bool in [false, true]:
		_new_scene()
		var near: BuildingZone = _nearest_house(poor_house)
		var giver: Household = _household(near, 4, 0.3 if refused else 0.9, 80.0)
		var asker := _resident(poor_house)
		asker.stats.nerve = 0.9
		_set_food(poor_house, 0.0)
		asker.known_places[near.building_id] = false
		for empty: int in [BuildingZone.BuildingType.SUPERMARKET, BuildingZone.BuildingType.FARM]:
			for place: BuildingZone in _town.get_buildings_by_type(empty):
				asker.known_empty[place.building_id] = _day
		_day = 2.0 + 8.0 / 24.0
		var choice: Dictionary = LifePlanner.choose(asker, _life, _town, _day, _rng, false)
		_runner.assert_true(choice["task"] == LifePlanner.Task.ASK_HELP and choice["target"] == near, "help is asked in person: chosen")
		var told: Array[String] = []
		_life.logged.connect(func(_key: String, text: String) -> void: told.append(text))
		var asked := _run_hours(30.0, func() -> bool: return asker.known_empty.has(near.building_id) if refused \
			else _life.household_of(poor_house).food > 0.0)
		_runner.assert_true(asked, "help is asked in person: they went and came back (refused %s)" % refused)
		if refused:
			_runner.assert_eq(giver.food, 80.0 - giver.served.size(), "refusal is remembered: nothing given")
			var again: Dictionary = LifePlanner.choose(asker, _life, _town, _day + 5.0, _rng, false)
			_runner.assert_true(not again["scores"].has(LifePlanner.Task.ASK_HELP), "refusal is remembered: not asked again soon")
		else:
			# Allow for a morning or two of fading on the way home.
			var owed: float = _life.household_of(poor_house).favours.get(near.building_id, 0.0)
			_runner.assert_true(owed >= 29.0 and owed <= 30.0, "help is asked in person: a favour is owed (%.1f)" % owed)
		_runner.assert_eq(told.filter(func(t: String) -> bool: return "分了" in t).size(), 0 if refused else 1, "log tells the story: a neighbour helped (refused %s)" % refused)
		_runner.assert_true(_books_balance(), "help is asked in person: books balance")


func _nearest_house(from: BuildingZone) -> BuildingZone:
	var best: BuildingZone = null
	for house: BuildingZone in _town.get_buildings_by_type(BuildingZone.BuildingType.HOUSE):
		if house != from and (best == null or house.door_world_pos.distance_squared_to(from.door_world_pos) < best.door_world_pos.distance_squared_to(from.door_world_pos)):
			best = house
	return best


func _test_hard_feelings() -> void:
	_new_scene()
	var house: BuildingZone = _house(0)
	var household: Household = _household(house, 3, 0.7, 500.0)
	_pass_days(1)
	household.grudges.clear()
	household.favours.clear()
	household.add_grudge(_house(1).building_id, 60.0)
	household.add_favour(_house(2).building_id, 30.0)
	_pass_days(10)
	_runner.assert_true(absf(household.grudges[_house(1).building_id] - 50.0) < 0.01, "hard feelings fade: grudge")
	_runner.assert_true(absf(household.favours[_house(2).building_id] - 25.0) < 0.01, "hard feelings fade: favour")
	household.add_grudge(_house(1).building_id, 500.0)
	_runner.assert_eq(household.grudges[_house(1).building_id], 100.0, "hard feelings fade: capped")
	for resident: Agent in household.residents.duplicate():
		_life.leave_home(resident)
	_runner.assert_true(household.grudges.is_empty() and household.favours.is_empty(), "hard feelings fade: an empty house forgets")


func _test_sightings() -> void:
	_new_scene()
	var house: BuildingZone = _house(0)
	var other: BuildingZone = _nearest_house(house)
	var porter := _resident(house)
	var mate := _resident(house)
	var watcher := _resident(other)
	_runner.assert_eq(_life.household_of(other).believed_food(house.building_id, _day), 0.0, "sightings come from people: never seen")
	_day = 2.0 + 9.0 / 24.0
	porter.stats.carried_food = 12.0
	_life.initial_food += 12.0
	porter.task = LifePlanner.Task.FETCH_FOOD
	porter.task_target = _building(BuildingZone.BuildingType.SUPERMARKET)
	porter.hauling = true
	porter.decided_day = 2
	watcher.position = house.door_world_pos
	_run_hours(2.0, func() -> bool: return watcher.seen.has(house.building_id))
	_runner.assert_true(watcher.seen.has(house.building_id), "sightings come from people: a passer-by saw food carried in")
	watcher.position = other.door_world_pos
	_life.share_news(watcher)
	_runner.assert_eq(_life.household_of(other).believed_food(house.building_id, _day), 30.0, "sightings come from people: and told the household")
	_runner.assert_eq(_life.household_of(other).believed_food(house.building_id, _day + 11.0), 0.0, "sightings come from people: old news lapses")
	_runner.assert_true(not mate.seen.has(house.building_id), "sightings come from people: nobody spies on their own home")


func _test_exile() -> void:
	var house: BuildingZone = _house(0)
	_new_scene()
	var household: Household = _household(house, 5, 0.3, 7.5)
	var boss: Agent = household.leader
	var friend: Agent = household.residents[4]
	var spare: Agent = household.residents[3]
	var pal: Agent = household.residents[2]
	boss.close_ids = [friend.stats.agent_id]
	spare.close_ids = [pal.stats.agent_id]
	pal.close_ids = [spare.stats.agent_id]
	household.incoming[spare.stats.agent_id] = 30.0
	var out: Agent = Leadership.try_exile_for_food(household, _life, _day)
	_runner.assert_true(out == spare, "lean times, hard leader: the least respected outsider goes")
	_runner.assert_true(out.home == null and out.stats.carried_food == 3.0, "exile leaves with little (%.1f)" % out.stats.carried_food)
	_runner.assert_true(household.banned.has(out.stats.agent_id) and not household.incoming.has(out.stats.agent_id), "exile leaves with little: barred, nothing on the way")
	_runner.assert_true(out.left_because == &"exiled" and out.refused.has(house.building_id), "exile leaves with little: remembers why")
	_runner.assert_true(absf(pal.stats.grievance - 40.0) < 0.01, "exile leaves with little: friends resent it (%.1f)" % pal.stats.grievance)
	_runner.assert_eq(pal.stats.grievance_reason, &"exile", "exile leaves with little: reason")
	_runner.assert_true(Leadership.try_exile_for_food(household, _life, _day + 2.0) == null, "lean times, hard leader: not again within three days")
	_runner.assert_true(Leadership.try_exile_for_food(household, _life, _day + 3.0) != null, "lean times, hard leader: again after three days")
	_runner.assert_true(_books_balance(), "exile leaves with little: books balance")

	_new_scene()
	household = _household(house, 5, 0.29, 7.5)
	out = Leadership.try_exile_for_food(household, _life, _day)
	_runner.assert_eq(out.stats.carried_food, 0.0, "exile leaves with little: the meanest give nothing")

	_new_scene()
	household = _household(house, 5, 0.5, 7.5)
	_runner.assert_true(Leadership.try_exile_for_food(household, _life, _day) == null, "lean times, hard leader: a fair one keeps everyone")
	household.leader.stats.conscience = 0.3
	household.food = 5.0 * SocialRules.EXILE_BELOW_DAYS
	_runner.assert_true(Leadership.try_exile_for_food(household, _life, _day) == null, "lean times, hard leader: not while there is food")

	_new_scene()
	household = _household(house, 4, 0.3, 4.0)
	household.residents[3].position += Vector2(1000.0, 0.0)
	var next_in_line: Agent = household.residents[2]
	_runner.assert_true(Leadership.try_exile_for_food(household, _life, _day) == next_in_line, "only those at home are exiled")
	_new_scene()
	household = _household(house, 3, 0.3, 3.0)
	for i in range(1, 3):
		household.residents[i].position += Vector2(1000.0, 0.0)
	_runner.assert_true(Leadership.try_exile_for_food(household, _life, _day) == null, "only those at home are exiled: nobody to throw out")

	_new_scene()
	var door: BuildingZone = _house(0)
	var family: Household = _household(door, 4, 0.2, 4.0)
	var evicted: Agent = family.residents[3]
	evicted.position = door.world_rect.get_center()
	door.enter(evicted)
	evicted.current_building = door
	Leadership.exile(family, evicted, _life)
	_runner.assert_true(evicted.current_building == null and not evicted in door.occupants, "thrown out: out of the house at once")
	_runner.assert_true(not LifeFSM._can_lodge(evicted, _life, door), "thrown out: no bed there afterwards")


func _test_friends() -> void:
	var house: BuildingZone = _house(0)
	_new_scene()
	_set_food(house, 500.0)
	var a := _resident(house, 20.0)
	var b := _resident(house, 12.0)
	_pass_days(1)
	var c := _resident(house, 8.0)
	var d := _resident(house, 7.0)
	_runner.assert_true(b.stats.agent_id in a.close_ids, "stale friends are dropped: friends to begin with")
	b.stats.hp = 0.0
	_pass_days(1)
	_runner.assert_true(not (b.stats.agent_id in a.close_ids), "stale friends are dropped: the dead")
	_runner.assert_true(not (c.stats.agent_id in a.close_ids), "stale friends are dropped: newcomers wait")
	_pass_days(5)
	_runner.assert_true(c.stats.agent_id in a.close_ids and a.stats.agent_id in c.close_ids, "stale friends are dropped: housemates fill the gap")
	d.stats.role = AgentStats.Role.ZOMBIE
	_pass_days(1)
	_runner.assert_true(not (d.stats.agent_id in a.close_ids), "stale friends are dropped: the turned")


## A leader and `voters` others at home; the first `angry` of them are fed up, the first is bold enough to lead.
func _unrest(voters: int, angry: int, leader_conscience: float) -> Household:
	_new_scene()
	var house: BuildingZone = _house(0)
	var household: Household = _household(house, voters + 1, leader_conscience, 500.0)
	household.leader.stats.nerve = 0.5
	for i in range(1, voters + 1):
		var resident: Agent = household.residents[i]
		resident.stats.nerve = 0.65 if i == 1 else 0.5
		resident.stats.grievance = 75.0 if i == 1 else (55.0 if i <= angry else 10.0)
	return household


## Calls for an overthrow morning after morning until somebody stands up.
func _rise(household: Household) -> StringName:
	for i in range(200):
		var result: StringName = Leadership.try_overthrow(household, _life, _day + i * 6.0, _rng)
		if result != &"":
			return result
	return &""


func _test_overthrow() -> void:
	for conscience: float in [0.6, 0.4]:
		var household: Household = _unrest(5, 3, 0.7)
		var old: Agent = household.leader
		var heir: Agent = household.residents[2]
		heir.stats.standing = 40.0
		heir.stats.conscience = conscience
		var bystander: Agent = household.residents[5]
		bystander.stats.standing = 90.0
		_runner.assert_eq(_rise(household), &"won", "majority topples the leader (%.1f)" % conscience)
		_runner.assert_true(household.leader == heir, "majority topples the leader: the most respected supporter takes over")
		_runner.assert_eq(old.home != null, conscience >= 0.5, "majority topples the leader: the old one stays only under a decent heir")
		_runner.assert_true(household.residents[1].stats.grievance == 0.0, "majority topples the leader: grudges drop")

	var household: Household = _unrest(5, 2, 0.4)
	var ringleader: Agent = household.residents[1]
	var boss: Agent = household.leader
	_runner.assert_eq(_rise(household), &"lost", "minority fails")
	_runner.assert_true(ringleader.home == null and household.banned.has(ringleader.stats.agent_id), "minority fails: a hard leader throws out the ringleader")
	_runner.assert_true(household.leader == boss, "minority fails: the leader stays")

	household = _unrest(11, 5, 0.6)
	ringleader = household.residents[1]
	_runner.assert_eq(_rise(household), &"lost", "minority fails under a decent leader")
	_runner.assert_true(ringleader.home == null and not household.banned.has(ringleader.stats.agent_id), "minority fails: the ringleader walks out")
	_runner.assert_eq(household.residents.size(), 12 - 4, "minority fails: at most three follow")
	_runner.assert_eq(ringleader.left_because, &"grievance", "minority fails: left over a grievance")

	household = _unrest(5, 5, 0.7)
	household.residents[1].stats.grievance = 69.0
	_runner.assert_eq(_rise(household), &"", "calm people do not revolt: not angry enough")
	household = _unrest(5, 5, 0.7)
	household.residents[1].stats.nerve = 0.59
	_runner.assert_eq(_rise(household), &"", "calm people do not revolt: not bold enough")
	household = _unrest(5, 2, 0.6)
	household.residents[2].stats.nerve = 0.9
	household.residents[2].stats.grievance = 90.0
	_runner.assert_eq(_rise(household), &"lost", "calm people do not revolt: one attempt")
	var day: float = household.overthrow_day
	var again := false
	for i in range(40):
		household.residents[1].stats.grievance = 90.0
		household.residents[1].stats.nerve = 1.0
		again = again or Leadership.try_overthrow(household, _life, day + 4.0, _rng) != &""
	_runner.assert_true(not again, "calm people do not revolt: not twice in five days")


func _fighter(role: int = AgentStats.Role.CIVILIAN) -> Agent:
	_next_id += 1
	var agent := Agent.new()
	agent.setup(_next_id, role, _rng)
	agent.stats.fitness = 0.6
	agent.stats.nerve = 0.6
	agent.stats.skill = 0.6
	_agents.append(agent)
	return agent


func _brawl(mine: Array[Agent], theirs: Array[Agent], rng: RandomNumberGenerator) -> Array[Agent]:
	var killed: Array[Agent] = []
	for _i in range(20):
		var result: Dictionary = Clash.fight_round(mine, theirs, rng)
		killed.append_array(result["killed"])
		if Clash.is_beaten(mine, mine.size()) or Clash.is_beaten(theirs, theirs.size()):
			break
	return killed


func _test_clash() -> void:
	_new_scene()
	var one := _fighter()
	_runner.assert_true(absf(Clash.power([one] as Array[Agent]) - 0.6) < 0.001, "power counts guns and wounds: whole")
	one.stats.hp = 50.0
	_runner.assert_true(absf(Clash.power([one] as Array[Agent]) - 0.3) < 0.001, "power counts guns and wounds: hurt")
	var gunner := _fighter(AgentStats.Role.ARMED)
	_runner.assert_true(absf(Clash.power([gunner] as Array[Agent]) - 1.5) < 0.001, "power counts guns and wounds: armed")
	gunner.stats.ammo = 0
	_runner.assert_true(absf(Clash.power([gunner] as Array[Agent]) - 0.6) < 0.001, "power counts guns and wounds: empty gun")

	var rng := RandomNumberGenerator.new()
	var dead := 0
	var shot_dead := 0
	var causes_ok := true
	for seed_value in range(200):
		rng.seed = seed_value
		_new_scene()
		var mine: Array[Agent] = [_fighter(), _fighter(), _fighter()]
		var theirs: Array[Agent] = [_fighter(), _fighter(), _fighter()]
		dead += _brawl(mine, theirs, rng).size()
		_new_scene()
		var gang: Array[Agent] = []
		for i in range(6):
			gang.append(_fighter(AgentStats.Role.ARMED))
		var victim: Array[Agent] = [_fighter()]
		var killed: Array[Agent] = _brawl(gang, victim, rng)
		shot_dead += killed.size()
		for body: Agent in killed:
			causes_ok = causes_ok and body.left_because == &"killed_by_people" and body.stats.kills == 0
	_runner.assert_eq(dead, 0, "healthy fists do not kill")
	_runner.assert_true(shot_dead > 0 and causes_ok, "guns can kill (%d)" % shot_dead)

	_new_scene()
	var four: Array[Agent] = [_fighter(), _fighter(), _fighter(), _fighter()]
	four[0].stats.hp = 40.0
	four[1].stats.hp = 10.0
	_runner.assert_true(not Clash.is_beaten(four, 4), "beaten at half: two of four still stand firm")
	four[2].stats.hp = 30.0
	_runner.assert_true(Clash.is_beaten(four, 4), "beaten at half: three of four down")


func _test_temptation() -> void:
	_new_scene()
	var thief := _fighter()
	# [conscience, hunger, tempted]
	for row: Array in [[0.2, 1.9, false], [0.2, 2.0, true], [0.5, 4.9, false], [0.5, 5.0, true], [0.8, 12.0, false]]:
		thief.stats.conscience = row[0]
		thief.stats.hunger = row[1]
		_runner.assert_eq(Thievery.tempted(thief), row[2], "temptation follows conscience (%.1f, %.1f)" % [row[0], row[1]])
	_runner.assert_true(absf(Thievery.catch_chance(5, 0.5) - 0.35) < 0.001, "catch chance: a watched house")
	_runner.assert_true(absf(Thievery.catch_chance(0, 1.0) - 0.05) < 0.001, "catch chance: never impossible")
	_runner.assert_true(absf(Thievery.catch_chance(20, 0.2) - 0.9) < 0.001, "catch chance: never certain")


## A thief from one house works another until the dice give `wanted`; returns [thief, own, target].
func _burgle(wanted: StringName, hp: float = 100.0) -> Array:
	for _i in range(400):
		_new_scene()
		var own: Household = _household(_house(1), 3, 0.7, 0.0)
		var target: Household = _household(_house(0), 3, 0.7, 40.0)
		var thief: Agent = own.residents[2]
		thief.stats.hp = hp
		thief.stats.skill = 0.6
		thief.meal = 0.0
		thief.stats.hunger = 5.0
		if Thievery.steal(thief, target, _life, _rng) == wanted:
			return [thief, own, target]
	return []


func _test_theft() -> void:
	var run: Array = _burgle(&"unseen")
	var thief: Agent = run[0]
	var own: Household = run[1]
	var target: Household = run[2]
	_runner.assert_eq(target.food, 30.0, "unseen theft has no culprit: ten rations gone")
	_runner.assert_true(thief.stats.carried_food == 9.0 and absf(thief.stats.hunger - 4.0) < 0.001, "unseen theft: eats one and keeps the rest")
	_runner.assert_true(target.grudges.is_empty() and own.grudges.is_empty() and target.known_thieves.is_empty(), "unseen theft has no culprit: no grudge")
	_runner.assert_true(absf(thief.stats.standing - 18.0) < 0.001, "unseen theft has no culprit: good name intact")
	_runner.assert_true(_books_balance(), "books balance after theft: unseen")

	run = _burgle(&"caught")
	thief = run[0]
	own = run[1]
	target = run[2]
	_runner.assert_eq(target.food, 40.0, "caught next door: the food stays")
	_runner.assert_eq(thief.stats.hp, 75.0, "caught next door: beaten")
	_runner.assert_eq(float(target.grudges[own.building.building_id]), 20.0, "caught next door: they hold it against his house")
	_runner.assert_eq(float(own.grudges[target.building.building_id]), 20.0, "caught next door: and his house holds the beating")
	_runner.assert_true(absf(thief.stats.standing - 0.0) < 0.001, "caught next door: shamed (%.1f)" % thief.stats.standing)
	_runner.assert_eq(int(target.known_thieves[thief.stats.agent_id]), 1, "caught next door: remembered")
	_runner.assert_true(_books_balance(), "books balance after theft: caught")
	_runner.assert_eq((_burgle(&"caught", 10.0)[0] as Agent).stats.hp, 1.0, "caught next door: never killed")

	_new_scene()
	var empty: Household = _household(_house(0), 3, 0.7, 0.0)
	var drifter := _stranger(_house(0).door_world_pos)
	_runner.assert_eq(Thievery.steal(drifter, empty, _life, _rng), &"empty", "nothing to steal")


func _test_punishment() -> void:
	# [leader's conscience, first offence, second offence]
	for row: Array in [[0.7, &"forgiven", &"half_rations"], [0.5, &"half_rations", &"exiled"], [0.3, &"exiled", &"exiled"]]:
		_new_scene()
		var household: Household = _household(_house(0), 4, row[0], 40.0)
		var thief: Agent = household.residents[3]
		_runner.assert_eq(Leadership.punish_thief(household, thief, _life), row[1], "caught at home (%.1f)" % row[0])
		if row[1] != &"exiled":
			_runner.assert_eq(Leadership.punish_thief(household, thief, _life), row[2], "caught at home again (%.1f)" % row[0])
		_runner.assert_true(_books_balance(), "books balance after theft: punished (%.1f)" % row[0])

	_new_scene()
	var household: Household = _household(_house(0), 4, 0.5, 40.0)
	var thief: Agent = household.residents[3]
	_life.now = _day
	Leadership.punish_thief(household, thief, _life)
	thief.next_wake = _day + 1.0
	_runner.assert_eq(Leadership.ration_for(household, thief, household.residents.duplicate()), 0.5, "half rations bite")
	thief.next_wake = _day + 3.5
	_runner.assert_eq(Leadership.ration_for(household, thief, household.residents.duplicate()), 1.0, "half rations end after three days")

	_new_scene()
	household = _household(_house(0), 3, 0.3, 40.0)
	Leadership.punish_thief(household, household.leader, _life)
	_runner.assert_true(household.leader.home != null and household.residents[1].stats.grievance > 0.0, "a thieving leader is only resented")


func _test_night_work() -> void:
	var house: BuildingZone = _house(1)
	var near: BuildingZone = _nearest_house(house)
	for conscience: float in [0.3, 0.8]:
		_new_scene()
		var target: Household = _household(near, 3, 0.3, 200.0)
		var thief := _resident(house, 10.0, conscience)
		thief.stats.hunger = 4.0
		_set_food(house, 0.0)
		for type: int in [BuildingZone.BuildingType.SUPERMARKET, BuildingZone.BuildingType.FARM]:
			for place: BuildingZone in _town.get_buildings_by_type(type):
				thief.known_empty[place.building_id] = _day
		_day = 2.0 + 14.0 / 24.0
		thief.next_wake = _day + 5.0
		for resident: Agent in target.residents:
			resident.next_wake = _day + 5.0

		var unseen: Dictionary = LifePlanner.choose(thief, _life, _town, 2.0 + 19.0 / 24.0, _rng, false)
		_runner.assert_true(not unseen["scores"].has(LifePlanner.Task.STEAL), "thief's target must be seen")
		thief.known_places[near.building_id] = false
		var noon: Dictionary = LifePlanner.choose(thief, _life, _town, 2.0 + 12.0 / 24.0, _rng, false)
		_runner.assert_true(not noon["scores"].has(LifePlanner.Task.STEAL), "steals only at night: not by day")

		# Every honest road has already been tried: nowhere left to fetch from, ask at, or move to.
		for building: BuildingZone in _town.buildings:
			thief.known_empty[building.building_id] = _day
			thief.refused[building.building_id] = _day

		var states: Array[StringName] = []
		var early := {"theft": false}
		var home_again := _run_hours(40.0, func() -> bool:
			states.append(thief.stats.state_name)
			var clock: float = fmod(_day, 1.0) * 24.0
			if thief.stats.state_name == &"STEAL" and clock > 9.0 and clock < 18.0:
				early["theft"] = true
			return &"STEAL" in states and thief.task == -1 and thief.position.distance_to(house.door_world_pos) <= 40.0)
		if conscience >= 0.8:
			_runner.assert_true(not (&"STEAL" in states) and target.food == 200.0, "honest people starve honestly")
		else:
			_runner.assert_true(&"STEAL" in states and not early["theft"], "steals only at night")
			_runner.assert_true(home_again, "steals only at night: then home again")
		_runner.assert_true(_books_balance(), "books balance after theft: night %.1f" % conscience)


func _test_reasons() -> void:
	var seen_tasks: Dictionary = {}
	var house: BuildingZone = _house(1)
	var near: BuildingZone = _nearest_house(house)
	var farm: BuildingZone = _building(BuildingZone.BuildingType.FARM)
	# [home, food, hunger, hp, door, conscience, grievance, hour]
	for row: Array in [[house, 0.0, 4.0, 100.0, 200.0, 0.3, 0.0, 12.0], [house, 500.0, 6.0, 50.0, 100.0, 0.7, 90.0, 12.0],
			[farm, 3.0, 0.0, 100.0, 0.0, 0.5, 0.0, 9.0], [null, 0.0, 3.0, 100.0, 200.0, 0.5, 0.0, 12.0], [house, 0.0, 9.0, 100.0, 200.0, 0.2, 0.0, 20.0]]:
		_new_scene()
		var home: BuildingZone = row[0]
		var agent: Agent = _resident(home, 10.0, row[5]) if home != null else _stranger(house.door_world_pos)
		if home != null:
			_set_food(home, row[1])
			home.door_hp = minf(row[4], home.max_door_hp)
		agent.stats.hunger = row[2]
		agent.stats.hp = row[3]
		agent.stats.grievance = row[6]
		_household(near, 3, 0.7, 100.0)
		agent.known_places[near.building_id] = false
		var choice: Dictionary = LifePlanner.choose(agent, _life, _town, 2.0 + row[7] / 24.0, _rng, false)
		for task: int in choice["scores"]:
			seen_tasks[task] = true
			var total := 0.0
			for part: float in choice["terms"][task].values():
				total += part
			_runner.assert_true(absf(total - choice["scores"][task]) < 0.001, "terms add up to the score (task %d, %.2f vs %.2f)" % [task, total, choice["scores"][task]])
		if home != null:
			home.door_hp = home.max_door_hp
	_runner.assert_true(seen_tasks.size() >= 7, "terms add up to the score: most options covered (%d)" % seen_tasks.size())

	var facts := {"days": 1.2, "hunger": 4.0, "conscience": 0.3, "nerve": 0.9, "trust": 0.2, "fitness": 0.5, "skill": 0.5, "enemy": "民宅 12"}
	var why: PackedStringArray = Reasons.explain({"lack": 20.0, "hunger": 30.0, "nerve": 5.0, "distance": -40.0, "idle": 1.0}, facts)
	_runner.assert_eq(why[0], "餓了 4 天", "top reasons come first")
	_runner.assert_true(why == PackedStringArray(["餓了 4 天", "家裡只剩 1 天的糧", "膽子大"]), "top reasons come first: three at most, only what pushes %s" % str(why))
	facts["conscience"] = 0.5
	_runner.assert_true(Reasons.explain({"low_conscience": 50.0}, facts).is_empty(), "top reasons come first: an ordinary conscience is no reason")


## What became of a stronghold, from three made-up pasts.
func _test_histories() -> void:
	var house: BuildingZone = _house(0)
	_new_scene()
	var household: Household = _household(house, 6, 0.3, 500.0)
	_pass_days(1)
	_runner.assert_eq(household.opening, 6, "histories: how many it started with")
	_runner.assert_eq(household.outcome(), &"stood", "histories: still standing")

	_new_scene()
	household = _household(house, 6, 0.7, 0.0)
	_pass_days(1)
	for resident: Agent in household.residents.duplicate():
		resident.stats.hp = 0.0
		_life.forget(resident)
	_runner.assert_eq(int(household.departures[&"died"]), 6, "histories: starved out")
	_runner.assert_eq(household.outcome(), &"", "histories: hunger is not infighting")

	_new_scene()
	household = _household(house, 6, 0.3, 500.0)
	_pass_days(1)
	Leadership.exile(household, household.residents[5], _life)
	Leadership.exile(household, household.residents[4], _life)
	var fallen: Agent = household.residents[3]
	fallen.left_because = &"killed_by_people"
	fallen.stats.hp = 0.0
	_life.forget(fallen)
	_life.leave_home(household.residents[2])
	for resident: Agent in household.residents.duplicate():
		resident.stats.hp = 0.0
		_life.forget(resident)
	_runner.assert_eq(int(household.departures[&"exiled"]), 2, "histories: thrown out")
	_runner.assert_eq(int(household.departures[&"killed_by_people"]), 1, "histories: killed")
	_runner.assert_eq(household.outcome(), &"collapsed", "histories: brought down from within")

	_new_scene()
	household = _household(house, 4, 0.7, 500.0)
	_pass_days(1)
	_runner.assert_eq(household.outcome(), &"", "histories: a small household is not counted")
