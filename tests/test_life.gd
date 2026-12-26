extends RefCounted

## Households, food, hunger, wounds, door repair, and how survivors weigh their options.

var _runner: Node = null
var _town: TownMap = null
var _rng := RandomNumberGenerator.new()
var _next_id: int = 0
var _agents: Array[Agent] = []


func run(runner: Node) -> bool:
	_runner = runner
	_rng.seed = 1357
	_town = TownMap.new()
	_town.generate_town(20261221)

	_test_homes_and_customs()
	_test_opening_stock()
	_test_eating()
	_test_starving_and_healing()
	_test_farm_and_doors()
	_test_books()
	_test_choosing_food()
	_test_choosing_other_tasks()
	_test_choosing_under_pressure()

	_free_agents()
	_town.free()
	return true


# --- helpers ---

func _life() -> TownLife:
	_free_agents()
	var life := TownLife.new()
	life.setup(_town, _rng)
	life.accident_chance = 0.0
	return life


func _free_agents() -> void:
	for agent: Agent in _agents:
		if is_instance_valid(agent):
			agent.free()
	_agents.clear()


func _agent(pos: Vector2 = Vector2.ZERO) -> Agent:
	_next_id += 1
	var agent := Agent.new()
	agent.setup(_next_id, AgentStats.Role.CIVILIAN, _rng)
	agent.position = pos
	_agents.append(agent)
	return agent


## A new resident standing inside their home.
func _resident(life: TownLife, building: BuildingZone) -> Agent:
	var agent := _agent(building.world_rect.get_center())
	# Fair-minded, so the household's rules are the middle ones.
	agent.stats.conscience = 0.5
	life.settle(agent, building)
	return agent


func _house(index: int = 0) -> BuildingZone:
	return _town.get_buildings_by_type(BuildingZone.BuildingType.HOUSE)[index]


func _of_type(btype: int) -> BuildingZone:
	return _town.get_buildings_by_type(btype)[0]


## Advances whole days from day_from (Day 1 00:00 is 1.0).
func _days(life: TownLife, day_from: float, count: int) -> float:
	var day: float = day_from
	for _i in range(count):
		day += 1.0
		life.tick(_agents, day, 24.0, _rng)
	return day


func _close(a: float, b: float) -> bool:
	return absf(a - b) < 0.01


# --- tests ---

func _test_homes_and_customs() -> void:
	var life := _life()
	var house: BuildingZone = _house(0)
	var a := _agent()
	_runner.assert_true(life.settle(a, house), "a survivor moves in")
	_runner.assert_eq(a.home, house, "home is remembered")
	var own: Household = life.household_of(house)
	_runner.assert_eq(TownCustoms.takeable(own, a), own.food, "own pantry is open")

	var neighbour: Household = life.household_of(_house(1))
	_resident(life, _house(1))
	_runner.assert_eq(TownCustoms.takeable(neighbour, a), 0.0, "neighbours' food is off limits")
	var vacant: Household = life.household_of(_house(2))
	_runner.assert_eq(TownCustoms.takeable(vacant, a), vacant.food, "an empty house is fair game")

	var market: BuildingZone = _of_type(BuildingZone.BuildingType.SUPERMARKET)
	for _i in range(10):
		_resident(life, market)
	_runner.assert_eq(TownCustoms.takeable(life.household_of(market), a), 2950.0, "the market keeps 5 days per resident")

	var farm: BuildingZone = _of_type(BuildingZone.BuildingType.FARM)
	_resident(life, farm)
	life.household_of(farm).food = 0.0
	_runner.assert_true(TownCustoms.accepts_newcomer(life.household_of(farm), a), "accepts newcomers: the farm wants hands")
	_runner.assert_true(TownCustoms.accepts_newcomer(vacant, a), "accepts newcomers: an empty house")
	neighbour.food = 9.0
	_runner.assert_true(not TownCustoms.accepts_newcomer(neighbour, a), "accepts newcomers: not below 5 days each")
	neighbour.food = 10.0
	_runner.assert_true(TownCustoms.accepts_newcomer(neighbour, a), "accepts newcomers: exactly 5 days each")
	var small: BuildingZone = _house(3)
	var capacity: int = small.max_occupants
	small.max_occupants = 1
	_resident(life, small)
	_runner.assert_true(not TownCustoms.accepts_newcomer(life.household_of(small), a), "accepts newcomers: not when full")
	_runner.assert_true(not life.settle(_agent(), small), "a full house takes nobody")
	_runner.assert_true(life.nearest_with_space(small.door_world_pos) != small, "a full house is not offered as a home")
	small.max_occupants = capacity

	life.leave_home(a)
	_runner.assert_eq(a.home, null, "leaving forgets the home")
	_runner.assert_true(not (a in own.residents), "leaving removes the resident")


func _test_opening_stock() -> void:
	var seeded := RandomNumberGenerator.new()
	seeded.seed = 99
	var life := TownLife.new()
	life.setup(_town, seeded)
	var houses_in_range := true
	var first: Array[float] = []
	for b: BuildingZone in _town.buildings:
		var food: float = life.household_of(b).food
		first.append(food)
		match b.building_type:
			BuildingZone.BuildingType.HOUSE:
				houses_in_range = houses_in_range and food >= 60.0 and food <= 200.0
			BuildingZone.BuildingType.SUPERMARKET:
				_runner.assert_eq(food, 3000.0, "opening stock: market")
			BuildingZone.BuildingType.FARM:
				_runner.assert_eq(food, 400.0, "opening stock: farm")
			_:
				_runner.assert_eq(food, 200.0, "opening stock: stronghold")
	_runner.assert_true(houses_in_range, "opening stock: houses hold 60-200")
	_runner.assert_true(_close(life.total_food([] as Array[Agent]), life.initial_food), "opening stock: the books start balanced")
	seeded.seed = 99
	life.setup(_town, seeded)
	var second: Array[float] = []
	for b: BuildingZone in _town.buildings:
		second.append(life.household_of(b).food)
	_runner.assert_eq(second, first, "opening stock: same seed, same pantries")


func _test_eating() -> void:
	var life := _life()
	var house: BuildingZone = _house(0)
	var a := _resident(life, house)
	a.stats.hunger = 1.0
	life.household_of(house).food = 10.0
	_days(life, 1.0, 1)
	_runner.assert_true(_close(life.household_of(house).food, 9.0), "eats one ration at wake-up: pantry")
	_runner.assert_eq(a.stats.hunger, 0.0, "eats one ration at wake-up: hunger eases")

	for reversed: bool in [false, true]:
		life = _life()
		for _i in range(4):
			_resident(life, house)
		if reversed:
			_agents.reverse()
		life.household_of(house).food = 2.0
		_days(life, 1.0, 1)
		var even := true
		for agent: Agent in _agents:
			even = even and _close(agent.stats.hunger, 0.5)
		_runner.assert_true(even, "short rations are shared evenly (reversed %s)" % reversed)
		_runner.assert_true(_close(life.household_of(house).food, 0.0), "short rations are shared evenly: nothing left")

	life = _life()
	a = _resident(life, house)
	life.household_of(house).food = 10.0
	a.position = house.door_world_pos + Vector2(1000.0, 0.0)
	a.stats.carried_food = 3.0
	_days(life, 1.0, 1)
	_runner.assert_true(_close(a.stats.carried_food, 2.0), "traveller eats from the pack")
	_runner.assert_eq(life.household_of(house).food, 10.0, "traveller eats from the pack: not from home")


func _test_starving_and_healing() -> void:
	var life := _life()
	var causes: Array[StringName] = []
	var on_died := func(_agent_node: Node2D, cause: StringName) -> void: causes.append(cause)
	SimEvents.agent_died.connect(on_died)
	var a := _agent()
	var day: float = _days(life, 1.0, 15)
	_runner.assert_true(a.stats.hp > 0.0, "starves in about 16 days: still alive after 15")
	_days(life, day, 1)
	_runner.assert_eq(a.stats.hp, 0.0, "starves in about 16 days: dead on day 16")
	_runner.assert_eq(causes, [&"starved"] as Array[StringName], "starves in about 16 days: cause")
	SimEvents.agent_died.disconnect(on_died)

	life = _life()
	var bitten := _agent()
	bitten.stats.is_infected = true
	bitten.stats.hp = 5.0
	bitten.stats.hunger = 9.0
	_days(life, 1.0, 1)
	_runner.assert_true(bitten.stats.is_converting, "starving bitten survivor turns")

	life = _life()
	var house: BuildingZone = _house(0)
	a = _resident(life, house)
	a.stats.hp = 50.0
	_days(life, 1.0, 1)
	_runner.assert_true(_close(a.stats.hp, 58.0), "fed wounds heal")

	life = _life()
	var hospital: BuildingZone = _of_type(BuildingZone.BuildingType.HOSPITAL)
	a = _resident(life, hospital)
	a.stats.hp = 50.0
	_days(life, 1.0, 1)
	_runner.assert_true(_close(a.stats.hp, 75.0), "fed wounds heal faster in hospital")

	life = _life()
	a = _agent()
	a.stats.hp = 50.0
	a.stats.hunger = 2.0
	_days(life, 1.0, 1)
	_runner.assert_true(a.stats.hp <= 50.0, "the hungry do not heal")

	life = _life()
	life.accident_chance = 1.0
	a = _resident(life, house)
	a.stats.hp = 10.0
	a.stats.hunger = 3.0
	life.household_of(house).food = 0.0
	a.worked_today = true
	_days(life, 1.0, 1)
	_runner.assert_eq(a.stats.hp, 1.0, "accidents never kill")
	_runner.assert_true(not a.worked_today, "a new day clears the work flag")

	a = _agent()
	var base: float = a.stats.get_move_speed(false, 1.0)
	a.stats.hunger = 5.0
	_runner.assert_true(_close(a.stats.get_move_speed(false, 1.0), base * 0.7), "weak walk slower")
	a.stats.hunger = 0.0
	a.stats.hp = 59.0
	_runner.assert_true(_close(a.stats.get_move_speed(false, 1.0), base * 0.7), "wounded walk slower")
	a.stats.hunger = 8.0
	_runner.assert_true(_close(a.stats.get_move_speed(false, 1.0), base * 0.7), "weak and wounded do not stack")


func _test_farm_and_doors() -> void:
	var life := _life()
	var farm: BuildingZone = _of_type(BuildingZone.BuildingType.FARM)
	var farmer := _resident(life, farm)
	var pantry: Household = life.household_of(farm)
	farmer.stats.state_name = &"WORK_FARM"
	var before: float = pantry.food
	for _i in range(12):
		life.tick(_agents, 1.5, 1.0, _rng)
	_runner.assert_true(_close(pantry.food - before + life.eaten_food, 6.0), "farm work feeds the farm")
	_runner.assert_true(farmer.worked_today, "farm work counts as work")
	farmer.stats.hunger = 5.0
	before = life.farmed_food
	for _i in range(12):
		life.tick(_agents, 1.5, 1.0, _rng)
	_runner.assert_true(_close(life.farmed_food - before, 3.0), "weak farmers grow half")

	life = _life()
	var house: BuildingZone = _house(0)
	var max_hp: float = house.max_door_hp
	house.max_door_hp = 180.0
	house.door_hp = 180.0
	_town.damage_building_door(house, 180.0)
	var mender := _resident(life, house)
	mender.position = house.get_outside_door_world_pos()
	mender.stats.state_name = &"REPAIR_DOOR"
	for _i in range(5):
		life.tick(_agents, 1.5, 1.0, _rng)
	_runner.assert_true(house.is_breached(), "breached door needs a full repair: not after 5 hours")
	life.tick(_agents, 1.5, 1.0, _rng)
	_runner.assert_eq(house.door_hp, house.max_door_hp, "breached door needs a full repair: closed after 6")
	_runner.assert_true(_town.nav_grid.zombie_astar.is_point_solid(house.door_tile), "a repaired door stops zombies again")

	house.door_hp = 100.0
	life.tick(_agents, 1.5, 1.0, _rng)
	_runner.assert_true(_close(house.door_hp, 130.0), "a damaged door is patched directly")

	_town.damage_building_door(house, house.door_hp)
	for _i in range(3):
		life.tick(_agents, 1.5, 1.0, _rng)
	_runner.assert_true(life.household_of(house).repair_progress > 0.0, "repair progress builds up")
	_town.repair_building_door(house)
	_runner.assert_eq(life.household_of(house).repair_progress, 0.0, "god resets repair progress: repair")
	life.household_of(house).repair_progress = 90.0
	_town.damage_building_door(house, house.door_hp, &"god")
	_runner.assert_eq(life.household_of(house).repair_progress, 0.0, "god resets repair progress: break")
	_town.repair_building_door(house)
	house.max_door_hp = max_hp
	house.door_hp = max_hp


func _test_books() -> void:
	var life := _life()
	var farm: BuildingZone = _of_type(BuildingZone.BuildingType.FARM)
	for i in range(14):
		var person := _resident(life, farm if i < 4 else _house(i % 3))
		if i < 4:
			person.stats.state_name = &"WORK_FARM"
	for i in range(6):
		var drifter := _agent(Vector2(64.0, 64.0))
		drifter.stats.carried_food = float(i)
		life.initial_food += float(i)
	var day: float = 1.0
	var deaths := 0
	for _i in range(30):
		day = _days(life, day, 1)
		for i in range(_agents.size() - 1, -1, -1):
			if _agents[i].stats.hp <= 0.0:
				life.forget(_agents[i])
				_agents[i].free()
				_agents.remove_at(i)
				deaths += 1
	# A drifter struck down with food on them: it is lost, not duplicated.
	var victim := _agent(Vector2(64.0, 64.0))
	victim.stats.carried_food = 7.0
	life.initial_food += 7.0
	life.forget(victim)
	_runner.assert_true(deaths > 0, "food books balance: someone starved along the way")
	_runner.assert_true(life.lost_food >= 7.0, "food books balance: food on a distant body is lost")
	_runner.assert_true(
		_close(life.initial_food + life.farmed_food, life.eaten_food + life.lost_food + life.total_food(_agents)),
		"food books balance")


# --- choosing ---

func _planning() -> TownLife:
	var life := _life()
	life.score_noise = 0.0
	return life


func _choose(life: TownLife, agent: Agent, day: float = 10.0, danger: bool = false) -> Dictionary:
	return LifePlanner.choose(agent, life, _town, day, _rng, danger)


func _market() -> BuildingZone:
	return _of_type(BuildingZone.BuildingType.SUPERMARKET)


func _farm() -> BuildingZone:
	return _of_type(BuildingZone.BuildingType.FARM)


## Residents of one house with `days` of food each.
func _family(life: TownLife, house: BuildingZone, count: int, days: float) -> Array[Agent]:
	var family: Array[Agent] = []
	for _i in range(count):
		family.append(_resident(life, house))
	life.household_of(house).food = days * count
	return family


func _test_choosing_food() -> void:
	var life := _planning()
	var house: BuildingZone = _house(0)
	var family := _family(life, house, 4, 12.0)
	_runner.assert_eq(_choose(life, family[0])["task"], LifePlanner.Task.WANDER, "full pantry stays home")

	life.household_of(house).food = 8.0
	var choice: Dictionary = _choose(life, family[0])
	_runner.assert_eq(choice["task"], LifePlanner.Task.FETCH_FOOD, "short pantry sends someone")
	_runner.assert_true(choice["target"] == _market() or choice["target"] == _farm(), "short pantry sends someone: to a known store")
	_runner.assert_true(choice["scores"].has(LifePlanner.Task.WANDER), "the scores are reported")

	life.household_of(house).incoming[family[1].stats.agent_id] = 30.0
	life.household_of(house).incoming[family[2].stats.agent_id] = 2.0
	_runner.assert_true(_choose(life, family[0])["task"] != LifePlanner.Task.FETCH_FOOD, "enough people already out")
	life.household_of(house).incoming.clear()

	family[0].known_empty[_market().building_id] = 10.0
	family[0].known_empty[_farm().building_id] = 10.0
	_runner.assert_true(_choose(life, family[0], 19.0)["task"] != LifePlanner.Task.FETCH_FOOD, "known empty place is skipped for 10 days")
	_runner.assert_eq(_choose(life, family[0], 21.0)["task"], LifePlanner.Task.FETCH_FOOD, "known empty place is tried again after 10 days")

	life = _planning()
	family = _family(life, house, 4, 2.0)
	life.household_of(_market()).food = 0.0
	life.household_of(_farm()).food = 500.0
	family[0].position = _market().door_world_pos
	_runner.assert_eq(_choose(life, family[0])["target"], _market(), "does not know a far empty market")

	life = _planning()
	family = _family(life, house, 4, 0.0)
	family[0].known_empty[_market().building_id] = 10.0
	family[0].known_empty[_farm().building_id] = 10.0
	var vacant: BuildingZone = _house(1)
	_runner.assert_true(_choose(life, family[0])["task"] != LifePlanner.Task.FETCH_FOOD, "vacant house must be seen first: unseen")
	family[0].known_places[vacant.building_id] = true
	choice = _choose(life, family[0])
	_runner.assert_eq(choice["task"], LifePlanner.Task.FETCH_FOOD, "vacant house must be seen first: seen")
	_runner.assert_eq(choice["target"], vacant, "vacant house must be seen first: target")

	life = _planning()
	family = _family(life, house, 4, 2.0)
	family[0].stats.nerve = 1.0
	family[1].stats.nerve = 0.2
	family[1].stats.fitness = family[0].stats.fitness
	var bold: float = _choose(life, family[0])["scores"][LifePlanner.Task.FETCH_FOOD]
	var meek: float = _choose(life, family[1])["scores"][LifePlanner.Task.FETCH_FOOD]
	_runner.assert_true(bold > meek, "brave go further")


func _test_choosing_other_tasks() -> void:
	var life := _planning()
	var farmer: Agent = _family(life, _farm(), 1, 100.0)[0]
	_runner.assert_eq(_choose(life, farmer)["task"], LifePlanner.Task.FARM, "farm resident farms")
	var townsman: Agent = _family(life, _house(0), 1, 100.0)[0]
	_runner.assert_true(not _choose(life, townsman)["scores"].has(LifePlanner.Task.FARM), "farm resident farms: others never")

	var house: BuildingZone = _house(1)
	var family := _family(life, house, 5, 12.0)
	_town.damage_building_door(house, house.door_hp)
	_runner.assert_eq(_choose(life, family[0])["task"], LifePlanner.Task.REPAIR, "broken door comes first")
	for i in range(1, 4):
		family[i].task = LifePlanner.Task.REPAIR
	_runner.assert_true(_choose(life, family[0])["task"] != LifePlanner.Task.REPAIR, "broken door comes first: 3 menders are enough")
	_town.repair_building_door(house)

	life = _planning()
	var hospital: BuildingZone = _of_type(BuildingZone.BuildingType.HOSPITAL)
	var hurt: Agent = _family(life, _house(0), 1, 12.0)[0]
	hurt.stats.hp = 40.0
	hurt.position = hospital.door_world_pos + Vector2(100.0, 0.0)
	var choice: Dictionary = _choose(life, hurt)
	_runner.assert_eq(choice["task"], LifePlanner.Task.REST, "wounded rest")
	_runner.assert_eq(choice["target"], hospital, "wounded rest: in a nearby hospital")
	hurt.position = hospital.door_world_pos + Vector2(2000.0, 0.0)
	_runner.assert_eq(_choose(life, hurt)["target"], _house(0), "wounded rest: at home when the hospital is far")
	hurt.position = hospital.door_world_pos + Vector2(100.0, 0.0)
	hurt.stats.hunger = 4.0
	_runner.assert_eq(_choose(life, hurt)["target"], _house(0), "wounded rest: home to eat when hungry")
	hurt.stats.hunger = 0.0
	life.household_of(hospital).banned[hurt.stats.agent_id] = true
	_runner.assert_eq(_choose(life, hurt)["target"], _house(0), "wounded rest: not where they were thrown out")


func _test_choosing_under_pressure() -> void:
	var life := _planning()
	var house: BuildingZone = _house(0)
	var family := _family(life, house, 2, 0.0)
	family[0].known_empty[_market().building_id] = 10.0
	family[0].known_empty[_farm().building_id] = 10.0
	family[0].stats.hunger = 3.0
	var choice: Dictionary = _choose(life, family[0])
	_runner.assert_eq(choice["task"], LifePlanner.Task.MOVE, "nowhere to get food means moving")
	_runner.assert_eq(choice["target"], _farm(), "nowhere to get food means moving: to the farm")
	family[0].refused[_farm().building_id] = 10.0
	_runner.assert_true(_choose(life, family[0])["target"] != _farm(), "a refusal is not retried")

	var drifter := _agent(house.door_world_pos)
	_runner.assert_eq(_choose(life, drifter)["task"], LifePlanner.Task.MOVE, "homeless look for a home")

	life = _planning()
	family = _family(life, house, 2, 2.0)
	drifter = _agent(house.door_world_pos)
	var allowed: Array = [LifePlanner.Task.REST, LifePlanner.Task.WANDER]
	_runner.assert_true(_choose(life, family[0], 10.0, true)["task"] in allowed, "danger keeps the fed indoors")
	_runner.assert_true(_choose(life, drifter, 10.0, true)["task"] in allowed, "danger keeps the fed drifter put")
	life.household_of(house).food = 0.0
	family[0].stats.hunger = 3.0
	_runner.assert_eq(_choose(life, family[0], 10.0, true)["task"], LifePlanner.Task.FETCH_FOOD, "danger does not stop the starving")
