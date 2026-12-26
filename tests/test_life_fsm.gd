extends RefCounted

## Survivors carrying out what they chose: sleeping, hauling, lodging, moving, and coping with interruptions.

var _runner: Node = null
var _town: TownMap = null
var _rng := RandomNumberGenerator.new()
var _next_id: int = 0

var _life: TownLife = null
var _grid: SpatialGrid = null
var _sched: AIScheduler = null
var _supplies: SupplyManager = null
var _agents: Array[Agent] = []
var _day: float = 2.0


func run(runner: Node) -> bool:
	_runner = runner
	_rng.seed = 8642
	_town = TownMap.new()
	_town.generate_town(20261221)

	_test_sleeping_at_home()
	_test_fetching()
	_test_fair_share()
	_test_lodging()
	_test_bad_news()
	_test_moving_in()
	_test_interruptions()
	_test_crate_first()
	_test_packing_to_move()

	_end_scene()
	_town.free()
	return true


# --- scene helpers ---

func _new_scene(day_float: float) -> void:
	_end_scene()
	_life = TownLife.new()
	_life.setup(_town, _rng)
	_life.accident_chance = 0.0
	_life.score_noise = 0.0
	_grid = SpatialGrid.new(64.0)
	_sched = AIScheduler.new()
	_supplies = SupplyManager.new()
	_runner.add_child(_supplies)
	_day = day_float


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


func _agent(pos: Vector2, role: int = AgentStats.Role.CIVILIAN) -> Agent:
	_next_id += 1
	var agent := Agent.new()
	agent.setup(_next_id, role, _rng)
	agent.stats.fitness = 0.5
	agent.stats.nerve = 0.6
	agent.position = pos
	_grid.insert(agent, pos)
	_sched.register_agent(agent)
	_agents.append(agent)
	return agent


func _resident(house: BuildingZone, pos: Vector2 = Vector2.INF) -> Agent:
	var agent := _agent(house.get_outside_door_world_pos() if pos == Vector2.INF else pos)
	agent.stats.conscience = 0.5
	_life.settle(agent, house)
	return agent


func _set_food(building: BuildingZone, amount: float) -> void:
	var household: Household = _life.household_of(building)
	_life.initial_food += amount - household.food
	household.food = amount


func _hour() -> int:
	return int(fmod(_day, 1.0) * 24.0 + 0.001) % 24


## Runs the town the way the main scene does, in 0.2 hour steps.
func _run_hours(hours: float, until: Callable = Callable()) -> bool:
	var steps: int = int(round(hours * 5.0))
	for _i in range(steps):
		_day += 0.2 / 24.0
		_life.tick(_agents, _day, 0.2, _rng)
		var ctx := {
			"town": _town, "grid": _grid, "sound": null, "config": null,
			"is_night": DayNightCycle.is_night_hour(_hour()), "rng": _rng,
			"supplies": _supplies, "life": _life, "day_float": _day, "hour": _hour(),
		}
		for dead: Agent in _sched.step_simulation(0.2, 0.2, ctx):
			_life.forget(dead)
			_agents.erase(dead)
			dead.free()
		if until.is_valid() and until.call():
			return true
	return false


func _house(index: int = 0) -> BuildingZone:
	return _town.get_buildings_by_type(BuildingZone.BuildingType.HOUSE)[index]


func _market() -> BuildingZone:
	return _town.get_buildings_by_type(BuildingZone.BuildingType.SUPERMARKET)[0]


func _farm() -> BuildingZone:
	return _town.get_buildings_by_type(BuildingZone.BuildingType.FARM)[0]


func _books_balance() -> bool:
	return absf(_life.initial_food + _life.farmed_food - _life.eaten_food - _life.lost_food - _life.total_food(_agents)) < 0.01


## A road spot with no building within 300px, for staging travellers.
func _test_packing_to_move() -> void:
	_new_scene(2.0 + 8.0 / 24.0)
	var from: BuildingZone = _house(0)
	var mover := _resident(from)
	_resident(from)
	_set_food(from, 100.0)
	mover.stats.grievance = 100.0
	mover.stats.trust = 1.0  # sure enough of strangers to think moving worth the walk
	_run_hours(1.4)
	_runner.assert_eq(mover.task, LifePlanner.Task.MOVE, "a mover packs for the road: sets out")
	_runner.assert_true(mover.stats.carried_food >= 0.5, "a mover packs for the road (%.1f)" % mover.stats.carried_food)
	_runner.assert_true(mover.stats.carried_food <= 50.0 and _life.household_of(from).food < 100.0, "a mover packs for the road: no more than a share")


func _lonely_road() -> Vector2:
	for y in range(20, 170, 2):
		for x in range(20, 180, 2):
			var tile := Vector2i(x, y)
			if _town.nav_grid.human_astar.is_point_solid(tile):
				continue
			var spot: Vector2 = _town.nav_grid.tile_to_world(tile)
			var alone := true
			for b: BuildingZone in _town.buildings:
				alone = alone and b.door_world_pos.distance_to(spot) > 300.0 and not b.world_rect.has_point(spot)
			if alone:
				return spot
	return Vector2.INF


func _nearest_house_to(pos: Vector2) -> BuildingZone:
	var best: BuildingZone = null
	for b: BuildingZone in _town.get_buildings_by_type(BuildingZone.BuildingType.HOUSE):
		if best == null or b.door_world_pos.distance_to(pos) < best.door_world_pos.distance_to(pos):
			best = b
	return best


func _farthest_house_from(pos: Vector2) -> BuildingZone:
	var best: BuildingZone = null
	for b: BuildingZone in _town.get_buildings_by_type(BuildingZone.BuildingType.HOUSE):
		if best == null or b.door_world_pos.distance_to(pos) > best.door_world_pos.distance_to(pos):
			best = b
	return best


# --- tests ---

func _test_sleeping_at_home() -> void:
	_new_scene(2.0 + 18.0 / 24.0)
	var house: BuildingZone = _house(0)
	var spot: Vector2 = _town.random_nearby_walkable_pos(house.door_world_pos, 200.0, _rng)
	var sleeper := _resident(house, spot)
	_set_food(house, 100.0)
	_run_hours(5.0)
	_runner.assert_eq(sleeper.current_building, house, "sleeps at home at night: indoors")
	_runner.assert_eq(sleeper.stats.state_name, &"SLEEP", "sleeps at home at night: asleep")
	_run_hours(8.5)
	_runner.assert_true(sleeper.stats.state_name != &"SLEEP", "sleeps at home at night: up by 07:30")


func _test_fetching() -> void:
	_new_scene(2.0 + 8.0 / 24.0)
	var house: BuildingZone = _house(0)
	var porter := _resident(house)
	_set_food(house, 0.0)
	var household: Household = _life.household_of(house)
	_run_hours(3.0)
	_runner.assert_eq(porter.task, LifePlanner.Task.FETCH_FOOD, "fetches food: sets out")
	_runner.assert_true(household.incoming.has(porter.stats.agent_id), "fetches food: the household knows food is coming")
	var brought := _run_hours(240.0, func() -> bool: return household.food > 1.0)
	_runner.assert_true(brought, "fetches food and brings it home")
	_runner.assert_true(household.incoming.is_empty(), "fetches food: nothing left on the way")
	_runner.assert_true(_books_balance(), "fetches food: the books balance")


func _test_fair_share() -> void:
	_new_scene(2.0 + 8.0 / 24.0)
	var house: BuildingZone = _house(0)
	var family: Array[Agent] = []
	for _i in range(4):
		family.append(_resident(house))
	_set_food(house, 8.0)
	var first: Array[Agent] = []
	_run_hours(3.0, func() -> bool:
		for agent: Agent in family:
			if agent.task == LifePlanner.Task.FETCH_FOOD:
				first.append(agent)
		return not first.is_empty())
	_runner.assert_true(not first.is_empty(), "leaves with a fair share only: someone sets out")
	if not first.is_empty():
		_runner.assert_true(first[0].stats.carried_food <= 2.0 + 0.001, "leaves with a fair share only")


func _test_lodging() -> void:
	var road: Vector2 = _lonely_road()
	_new_scene(2.0 + 21.0 / 24.0)
	var home: BuildingZone = _farthest_house_from(road)
	_runner.assert_true(road != Vector2.INF, "a lonely stretch of road exists")
	var host: BuildingZone = _nearest_house_to(home.door_world_pos + Vector2(0.0, 600.0))
	if host == home:
		host = _house(1)
	var traveller := _resident(home, host.get_outside_door_world_pos())
	traveller.task = LifePlanner.Task.FETCH_FOOD
	traveller.task_target = _market()
	var host_food: float = _life.household_of(host).food
	_run_hours(6.0)
	var lodged := traveller.current_building as BuildingZone
	_runner.assert_true(lodged != null and lodged != home, "traveller sleeps as a guest")
	if lodged != null:
		_runner.assert_eq(traveller.stats.state_name, &"SLEEP", "traveller sleeps as a guest: asleep")
		_runner.assert_eq(_life.household_of(host).food, host_food, "traveller sleeps as a guest: host pantry untouched")

	_new_scene(2.0 + 21.0 / 24.0)
	home = _farthest_house_from(road)
	traveller = _resident(home, road)
	traveller.task = LifePlanner.Task.FETCH_FOOD
	traveller.task_target = _market()
	_run_hours(4.0)
	_runner.assert_eq(traveller.stats.state_name, &"CAMP", "traveller sleeps rough with nowhere near")

	_new_scene(2.0 + 21.0 / 24.0)
	host = _house(0)
	var capacity: int = host.max_occupants
	host.max_occupants = 5
	for _i in range(5):
		_resident(host, road)
	home = _farthest_house_from(host.door_world_pos)
	traveller = _resident(home, host.get_outside_door_world_pos())
	traveller.task = LifePlanner.Task.FETCH_FOOD
	traveller.task_target = _market()
	_run_hours(5.0)
	_runner.assert_true(traveller.current_building != host, "guests never take a resident's bed")
	host.max_occupants = capacity


func _test_bad_news() -> void:
	_new_scene(2.0 + 8.0 / 24.0)
	var house: BuildingZone = _house(0)
	var porter := _resident(house)
	porter.stats.nerve = 1.0
	var mate := _resident(house)
	mate.stats.hp = 30.0
	_set_food(house, 2.0)
	_set_food(_market(), 0.0)
	porter.known_empty[_farm().building_id] = _day
	var household: Household = _life.household_of(house)
	var id: int = _market().building_id
	var found := _run_hours(200.0, func() -> bool: return porter.known_empty.has(id))
	_runner.assert_true(found, "empty-handed trip is remembered: found out")
	_runner.assert_eq(porter.stats.state_name, &"GO_HOME", "empty-handed trip is not shown as hauling food")
	_runner.assert_true(not household.known_empty.has(id), "news travels only with people: home does not know yet")
	_runner.assert_true(not mate.known_empty.has(id), "news travels only with people: nor does the housemate")
	var told := _run_hours(200.0, func() -> bool: return household.known_empty.has(id))
	_runner.assert_true(told, "empty-handed trip is remembered: the household hears")
	_life.share_news(mate)
	_runner.assert_true(mate.known_empty.has(id), "empty-handed trip is remembered: housemates skip it too")
	_runner.assert_true(LifePlanner.best_supply(porter, _life, _town, _day) != _market(), "empty-handed trip is remembered: not retried")


func _test_moving_in() -> void:
	_new_scene(2.0 + 8.0 / 24.0)
	var from: BuildingZone = _house(0)
	var to: BuildingZone = _house(1)
	var mover := _resident(from)
	mover.task = LifePlanner.Task.MOVE
	mover.task_target = to
	var moved := _run_hours(100.0, func() -> bool: return mover.home == to)
	_runner.assert_true(moved, "moves into an empty house")
	_runner.assert_true(not (mover in _life.household_of(from).residents), "moves into an empty house: left the old one")

	_new_scene(2.0 + 8.0 / 24.0)
	var capacity: int = to.max_occupants
	mover = _resident(from)
	mover.task = LifePlanner.Task.MOVE
	mover.task_target = to
	_run_hours(1.4)
	to.max_occupants = 1
	_resident(to)
	_run_hours(100.0, func() -> bool: return mover.refused.has(to.building_id))
	_runner.assert_true(mover.refused.has(to.building_id), "moving in is decided at the door: turned away")
	_runner.assert_eq(mover.home, from, "moving in is decided at the door: keeps the old home")
	to.max_occupants = capacity


func _test_interruptions() -> void:
	_new_scene(2.0 + 8.0 / 24.0)
	var house: BuildingZone = _house(0)
	var porter := _resident(house)
	_set_food(house, 0.0)
	_run_hours(6.0)
	_runner.assert_eq(porter.stats.state_name, &"TRAVEL", "zombie interrupts: was travelling")
	var target: BuildingZone = porter.task_target
	porter.stats.carried_food = 4.0
	_life.initial_food += 4.0
	var zombie := _agent(porter.position + Vector2(60.0, 0.0), AgentStats.Role.ZOMBIE)
	_sched.unregister_agent(zombie)  # it stands still
	for _i in range(6):
		_run_hours(0.2)
		if porter.stats.state_name == &"FLEE_TO_SHELTER" or porter.stats.state_name == &"SHELTERED":
			break
	_runner.assert_true(porter.stats.state_name in [&"FLEE_TO_SHELTER", &"SHELTERED"], "zombie interrupts: flees")
	_runner.assert_true(porter.stats.carried_food >= 3.0, "zombie interrupts: keeps the food")
	_grid.remove(zombie)
	_agents.erase(zombie)
	zombie.free()
	_run_hours(4.0)
	_runner.assert_eq(porter.task, LifePlanner.Task.FETCH_FOOD, "zombie interrupts, then resumes: same errand")
	_runner.assert_eq(porter.task_target, target, "zombie interrupts, then resumes: same place")

	for turns: bool in [false, true]:
		_new_scene(2.0 + 8.0 / 24.0)
		porter = _resident(house)
		var mate := _resident(house)
		mate.stats.hp = 30.0
		_set_food(house, 4.0)
		var household: Household = _life.household_of(house)
		_run_hours(3.0)
		_runner.assert_true(household.incoming.has(porter.stats.agent_id), "dead carrier frees the errand: was on it")
		var id: int = porter.stats.agent_id
		if turns:
			porter.apply_bite_or_damage(0.0, true, 1.0, null)
			_run_hours(2.0)
			_runner.assert_eq(porter.stats.role, AgentStats.Role.ZOMBIE, "dead carrier frees the errand: turned")
			_life.forget(porter)
		else:
			porter.smite()
			_run_hours(0.2)
		_runner.assert_true(not household.incoming.has(id), "dead carrier frees the errand (turns %s)" % turns)
		mate.stats.hp = 100.0
		var choice: Dictionary = LifePlanner.choose(mate, _life, _town, _day, _rng, false)
		_runner.assert_eq(choice["task"], LifePlanner.Task.FETCH_FOOD, "dead carrier frees the errand: someone else goes")


func _test_crate_first() -> void:
	_new_scene(2.0 + 8.0 / 24.0)
	var house: BuildingZone = _house(0)
	var porter := _resident(house)
	porter.stats.nerve = 0.9
	_set_food(house, 0.0)
	var drop: SupplyDrop = _supplies.add_drop(SupplyDrop.Kind.WEAPON, porter.position + Vector2(48.0, 0.0))
	drop.position = _town.random_nearby_walkable_pos(porter.position, 120.0, _rng)
	# Far enough that it is still on the ground when we look.
	while drop.position.distance_to(porter.position) < 64.0:
		drop.position = _town.random_nearby_walkable_pos(porter.position, 120.0, _rng)
	_run_hours(1.4)
	_runner.assert_eq(porter.stats.state_name, &"FETCH_SUPPLY", "crate still comes first")
	_run_hours(8.0)
	_runner.assert_eq(porter.stats.role, AgentStats.Role.ARMED, "crate still comes first: picked up")
	_runner.assert_eq(porter.task, LifePlanner.Task.FETCH_FOOD, "crate still comes first: then back to the errand")
