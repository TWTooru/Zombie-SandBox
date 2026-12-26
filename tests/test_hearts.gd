extends RefCounted

## Character in daily life: who leads, who eats first, who resents it.

var _runner: Node = null
var _town: TownMap = null
var _rng := RandomNumberGenerator.new()
var _next_id: int = 0

var _life: TownLife = null
var _agents: Array[Agent] = []
var _day: float = 2.0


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


func _end_scene() -> void:
	for agent: Agent in _agents:
		if is_instance_valid(agent):
			agent.free()
	_agents.clear()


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
