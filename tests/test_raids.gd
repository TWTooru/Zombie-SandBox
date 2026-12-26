extends RefCounted

## Strongholds going after each other's food.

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
var _home: Household = null
var _other: Household = null


func run(runner: Node) -> bool:
	_runner = runner
	_rng.seed = 1357
	_town = TownMap.new()
	_town.generate_town(20261221)

	_test_wanting_to_raid()
	_test_joining()
	_test_surrender()
	_test_battle()
	_test_interrupted()
	_test_gunshots()
	_test_late_captain()
	_test_how_fights_end()
	_test_no_bed_in_the_target()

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
	_life.bonded = true
	_day = 2.0 + 8.0 / 24.0
	_life.now = _day
	_grid = SpatialGrid.new(64.0)
	_sched = AIScheduler.new()
	_supplies = SupplyManager.new()
	_runner.add_child(_supplies)
	for building: BuildingZone in _town.buildings:
		building.door_hp = building.max_door_hp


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


func _near(from: BuildingZone) -> BuildingZone:
	var best: BuildingZone = null
	for house: BuildingZone in _town.get_buildings_by_type(BuildingZone.BuildingType.HOUSE):
		if house != from and (best == null or house.door_world_pos.distance_squared_to(from.door_world_pos) < best.door_world_pos.distance_squared_to(from.door_world_pos)):
			best = house
	return best


func _spawn(pos: Vector2, role: int = AgentStats.Role.CIVILIAN) -> Agent:
	_next_id += 1
	var agent := Agent.new()
	agent.setup(_next_id, role, _rng)
	agent.stats.fitness = 0.6
	agent.stats.nerve = 0.6
	agent.stats.skill = 0.6
	agent.stats.trust = 0.5
	agent.position = pos
	_agents.append(agent)
	_grid.insert(agent, pos)
	_sched.register_agent(agent)
	return agent


## A household of `count` at home, the first of them its leader, with this much food.
func _band(house: BuildingZone, count: int, conscience: float, food: float, role: int = AgentStats.Role.CIVILIAN) -> Household:
	var household: Household = _life.household_of(house)
	for i in range(count):
		var agent := _spawn(house.get_outside_door_world_pos(), role)
		agent.stats.standing = 20.0 - i
		agent.stats.conscience = conscience
		_life.settle(agent, house)
	if count > 0:
		household.leader = household.residents[0]
	_life.initial_food += food - household.food
	household.food = food
	return household


## A starving, unscrupulous band next door to a household they have seen with `seen_food` rations.
func _setup(count: int = 5, victims: int = 3, seen_food: float = 60.0, role: int = AgentStats.Role.CIVILIAN) -> void:
	_new_scene()
	_home = _band(_house(0), count, 0.3, float(count), role)
	_other = _band(_near(_house(0)), victims, 0.7, seen_food)
	_home.seen[_other.building.building_id] = {"food": seen_food, "people": victims, "day": _day}
	for resident: Agent in _home.residents:
		resident.stats.hunger = 3.0


## No meals: these scenes are about the fighting, not the pantry.
func _skip_meals() -> void:
	for agent: Agent in _agents:
		if is_instance_valid(agent):
			agent.next_wake = _day + 30.0


func _start_raid() -> RaidBoard.Raid:
	_skip_meals()
	var raid: RaidBoard.Raid = _life.raid_board.muster(_home, _other.building, _day)
	if raid != null:
		_calm(_home)
	return raid


## Once they have set out, keep thefts and expulsions at home from muddying the count.
func _calm(household: Household) -> void:
	for resident: Agent in household.residents:
		resident.stats.hunger = 0.0
		resident.stats.conscience = 0.9


func _run_hours(hours: float, until: Callable = Callable()) -> bool:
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
			_grid.remove(dead)
			_agents.erase(dead)
			dead.free()
		if until.is_valid() and until.call():
			return true
	return false


func _over() -> bool:
	if not _life.raid_board.raids.is_empty():
		return false
	for agent: Agent in _agents:
		if agent.raid != null:
			return false
	return true


## What the household has in the pantry and in its residents' packs.
func _held(household: Household) -> float:
	var total: float = household.food
	for resident: Agent in household.residents:
		total += resident.stats.carried_food
	return total


func _books_balance() -> bool:
	return absf(_life.initial_food + _life.farmed_food - _life.eaten_food - _life.lost_food - _life.total_food(_agents)) < 0.01


# --- tests ---

func _test_wanting_to_raid() -> void:
	_setup()
	_runner.assert_true(_life.raid_board.considers(_home, _day) == _other.building, "raids need want, nerve, and knowledge")

	_setup()
	_home.food = 15.0
	_runner.assert_true(_life.raid_board.considers(_home, _day) == null, "raids need want: enough to eat")
	_setup()
	_home.leader.stats.conscience = 0.7
	_runner.assert_true(_life.raid_board.considers(_home, _day) == null, "raids need nerve: a good leader will not")
	_setup()
	_home.seen.clear()
	_runner.assert_true(_life.raid_board.considers(_home, _day) == null, "raids need knowledge: never seen")
	_setup(2, 5)
	_runner.assert_true(_life.raid_board.considers(_home, _day) == null, "raids need knowledge: too many of them")
	_setup()
	_home.last_raid_day = _day - 4.0
	_runner.assert_true(_life.raid_board.considers(_home, _day) == null, "raids need want: not again so soon")
	_setup()
	_home.leader.position += Vector2(1000.0, 0.0)
	for i in range(1, 5):
		_home.residents[i].position += Vector2(1000.0, 0.0)
	_runner.assert_true(_life.raid_board.considers(_home, _day) == null, "raids are planned at home")

	_setup()
	_home.food = 0.0
	_home.leader.stats.conscience = 0.75
	for resident: Agent in _home.residents:
		resident.stats.hunger = 5.0
	_runner.assert_true(_life.raid_board.considers(_home, _day) == null, "old hatred overrides conscience: not without hatred")
	_home.add_grudge(_other.building.building_id, 60.0)
	_runner.assert_true(_life.raid_board.considers(_home, _day) == _other.building, "old hatred overrides conscience")

	_setup()
	var market: BuildingZone = _town.get_buildings_by_type(BuildingZone.BuildingType.SUPERMARKET)[0]
	_band(market, 2, 0.7, 3000.0)
	_home.seen.clear()
	_home.food = 0.0
	_home.leader.stats.conscience = 0.2
	_runner.assert_true(_life.raid_board.considers(_home, _day) == null or _life.raid_board.considers(_home, _day) == market, "everyone knows the market has food")


func _test_joining() -> void:
	_new_scene()
	var agent := _spawn(_house(0).get_outside_door_world_pos())
	# [conscience, hunger, nerve, hp, joins]
	for row: Array in [[0.7, 6.0, 0.6, 100.0, false], [0.6, 4.0, 0.6, 100.0, false], [0.6, 5.0, 0.6, 100.0, true],
			[0.4, 0.0, 0.6, 100.0, true], [0.4, 0.0, 0.39, 100.0, false], [0.4, 0.0, 0.6, 59.0, false], [0.4, 8.0, 0.6, 100.0, false]]:
		agent.stats.conscience = row[0]
		agent.stats.hunger = row[1]
		agent.stats.nerve = row[2]
		agent.stats.hp = row[3]
		_runner.assert_eq(_life.raid_board.will_join(agent), row[4], "people may refuse %s" % str(row))

	_setup()
	for i in range(2, 5):
		_home.residents[i].stats.conscience = 0.9
	var tasks: Array = _home.residents.map(func(a: Agent) -> int: return a.task)
	_runner.assert_true(_start_raid() == null, "too few, no raid")
	_runner.assert_true(_home.residents.all(func(a: Agent) -> bool: return a.raid == null) and tasks == _home.residents.map(func(a: Agent) -> int: return a.task), "too few, no raid: nobody changed")

	_setup(12, 8)
	_home.leader.stats.nerve = 0.5
	var raid: RaidBoard.Raid = _start_raid()
	_runner.assert_eq(raid.party.size(), 8, "a party is at most eight")
	_runner.assert_true(raid.captain == _home.leader, "a bold leader goes in person")
	_setup()
	_home.leader.stats.nerve = 0.45
	_home.residents[3].stats.nerve = 0.95
	raid = _start_raid()
	_runner.assert_true(raid.captain == _home.residents[3] and not _home.leader in raid.party, "a timid one sends the boldest")

	_setup()
	_home.residents[1].stats.conscience = 0.65
	_home.residents[1].stats.hunger = 0.0
	_start_raid()
	_runner.assert_true(absf(_home.residents[1].stats.grievance - 15.0) < 0.01, "leader's raid costs him (%.1f)" % _home.residents[1].stats.grievance)
	_runner.assert_eq(_home.residents[1].stats.grievance_reason, &"raid", "leader's raid costs him: reason")
	_runner.assert_true(_home.residents[2].stats.grievance == 0.0, "leader's raid costs him: only with the upright")


func _test_surrender() -> void:
	_setup(8, 3, 60.0)
	_other.leader.stats.nerve = 0.5
	_start_raid()
	var ended := _run_hours(60.0, _over)
	_runner.assert_true(ended, "weak victims pay up: the raid ends")
	_runner.assert_true(absf(_other.food - 30.0) < 0.01, "weak victims pay up: half handed over (%.1f)" % _other.food)
	_runner.assert_true(_agents.all(func(a: Agent) -> bool: return a.stats.hp == 100.0), "weak victims pay up: nobody hurt")
	# Some may already have packed for another trip.
	var held: float = _held(_home)
	_runner.assert_true(absf(held - 38.0) < 0.01, "raid moves food: carried home (%.1f)" % held)
	_runner.assert_true(float(_other.grudges.get(_home.building.building_id, 0.0)) >= 58.0, "raid moves food: they remember")
	_runner.assert_true(_books_balance(), "raid moves food: books balance")


func _test_battle() -> void:
	# Guns against fists, and a leader too proud to hand anything over.
	_setup(6, 3, 60.0, AgentStats.Role.ARMED)
	_other.leader.stats.nerve = 0.9
	_start_raid()
	var fought := _run_hours(60.0, func() -> bool: return _agents.any(func(a: Agent) -> bool: return a.stats.state_name == &"FIGHT"))
	_runner.assert_true(fought, "raiders and defenders square off")
	var ended := _run_hours(60.0, _over)
	_runner.assert_true(ended, "raid moves food: it ends")
	_runner.assert_true(_other.food < 60.0 and _other.food >= 18.0 - 0.01, "raid moves food: no more than seven tenths (%.1f)" % _other.food)
	_runner.assert_true(absf((_held(_home) - 6.0) - (60.0 - _other.food)) < 0.01, "raid moves food: the same amount arrives (%.1f)" % _held(_home))
	_runner.assert_true(_books_balance(), "raid moves food: books balance after a fight")

	_setup(3, 8, 60.0)
	_home.seen[_other.building.building_id]["people"] = 3
	for resident: Agent in _other.residents:
		resident.stats.role = AgentStats.Role.ARMED
		resident.stats.ammo = 24
	_start_raid()
	ended = _run_hours(60.0, _over)
	_runner.assert_true(ended, "defenders can hold")
	_runner.assert_true(_other.food == 60.0, "defenders can hold: nothing taken (%.1f)" % _other.food)
	var grudge: float = _other.grudges.get(_home.building.building_id, 0.0)
	_runner.assert_true(grudge >= 28.0 and grudge <= 30.0, "defenders can hold: still a grudge (%.1f)" % grudge)
	_runner.assert_true(_books_balance(), "defenders can hold: books balance")

	_setup()
	var party: Array[Agent] = _other.residents.duplicate()
	var whole: float = _life.raid_board.defence(_other)
	_other.building.door_hp = 0.0
	_runner.assert_true(absf(_life.raid_board.defence(_other) * 1.3 - whole) < 0.001, "a broken door helps raiders")
	_other.building.door_hp = _other.building.max_door_hp


func _test_interrupted() -> void:
	for how: String in ["struck down", "turned"]:
		_setup()
		var raid: RaidBoard.Raid = _start_raid()
		var captain: Agent = raid.captain
		_run_hours(1.0)
		if how == "turned":
			captain.stats.role = AgentStats.Role.ZOMBIE
			_life.forget(captain)
			_grid.remove(captain)
			_agents.erase(captain)
			captain.free()
		else:
			captain.smite()
		_runner.assert_true(_run_hours(60.0, _over), "captain dies on the way (%s): the party goes home" % how)
		_runner.assert_true(_other.food == 60.0, "captain dies on the way (%s): nothing taken" % how)
		_life.tick(_agents, floor(_day) + 1.0 + 8.0 / 24.0, 1.0, _rng)
		_runner.assert_true(_home.leader != null and Household.is_living(_home.leader), "captain dies on the way (%s): a new leader" % how)
		_runner.assert_true(_books_balance(), "captain dies on the way (%s): books balance" % how)

	_setup()
	_start_raid()
	for resident: Agent in _other.residents.duplicate():
		resident.smite()
	_runner.assert_true(_run_hours(60.0, _over), "nobody home: the raid ends")
	_runner.assert_true(_other.food < 60.0 and _home.food > 5.0 and _books_balance(), "nobody home: helps themselves (%.1f)" % _other.food)

	_setup()
	_start_raid()
	_life.initial_food -= _other.food
	_other.food = 0.0
	_runner.assert_true(_run_hours(60.0, _over), "nobody home: a bare pantry ends it")
	_runner.assert_true(float(_home.seen[_other.building.building_id]["food"]) == 0.0 and _books_balance(), "nobody home: remembers it is bare")

	_setup(5, 5, 60.0)
	_other.seen[_home.building.building_id] = {"food": 60.0, "people": 5, "day": _day}
	_life.initial_food += 55.0
	_home.food += 55.0
	for resident: Agent in _other.residents:
		resident.stats.conscience = 0.3
	_start_raid()
	_runner.assert_true(_life.raid_board.muster(_other, _home.building, _day) != null, "mutual raids: both set out")
	_calm(_other)
	_runner.assert_true(_run_hours(480.0, _over), "mutual raids both end")
	_runner.assert_true(_books_balance(), "mutual raids both end: books balance")

	_setup(6, 3, 60.0)
	_other.leader.stats.nerve = 0.9
	_start_raid()
	_run_hours(60.0, func() -> bool: return _agents.any(func(a: Agent) -> bool: return a.stats.state_name == &"FIGHT"))
	var zombie := _spawn(_other.building.get_outside_door_world_pos() + Vector2(0.0, 40.0), AgentStats.Role.ZOMBIE)
	var broke_up := _run_hours(6.0, func() -> bool: return _agents.all(func(a: Agent) -> bool: return a.stats.state_name != &"FIGHT"))
	_runner.assert_true(broke_up, "zombies break up the fight")
	for agent: Agent in _agents.duplicate():
		if agent.stats.role == AgentStats.Role.ZOMBIE:
			_grid.remove(agent)
			_agents.erase(agent)
			agent.free()
	_runner.assert_true(_run_hours(80.0, _over), "zombies break up the fight: then everyone goes home")


func _test_gunshots() -> void:
	_setup(6, 3, 60.0, AgentStats.Role.ARMED)
	_other.leader.stats.nerve = 0.9
	var shots: Array = []
	_life.shot_fired.connect(func(from: Agent, to: Agent) -> void: shots.append([from, to]))
	var raid: RaidBoard.Raid = _start_raid()
	var ammo_before := 0
	for a: Agent in raid.party:
		ammo_before += a.stats.ammo
	_run_hours(60.0, func() -> bool: return not shots.is_empty())
	var ammo_after := 0
	for a: Agent in raid.party:
		ammo_after += a.stats.ammo
	_runner.assert_true(not shots.is_empty() and ammo_after < ammo_before, "gunshots carry: a shot uses a bullet")


func _rally(raid: RaidBoard.Raid) -> Vector2:
	return _town.nav_grid.tile_to_world(raid.target.get_outside_door_tile())


func _place(agent: Agent, pos: Vector2) -> void:
	agent.position = pos
	_grid.move(agent, pos)
	agent.path = PackedVector2Array()
	agent.path_index = 0


## Everyone but `missing` is put at the other door, and the wait runs out.
func _meet(raid: RaidBoard.Raid, missing: Agent = null) -> void:
	for member: Agent in raid.party:
		_place(member, _rally(raid) + (Vector2(1500.0, 0.0) if member == missing else Vector2.ZERO))
	_life.raid_board.tick(_day, _rng)
	if raid.phase == RaidBoard.Phase.WAITING:
		_day += (SocialRules.RALLY_WAIT_HOURS + 1.0) / 24.0
		_life.now = _day
		_life.raid_board.tick(_day, _rng)


## The log lines that name both sides of a raid.
func _results(lines: Array[String], raid_home: BuildingZone, raid_target: BuildingZone) -> Array:
	return lines.filter(func(text: String) -> bool:
		return text.contains(raid_home.building_name) and text.contains(raid_target.building_name))


func _listen() -> Array[String]:
	var lines: Array[String] = []
	_life.logged.connect(func(_key: String, text: String) -> void: lines.append(text))
	return lines


func _nobody_fighting() -> bool:
	return _agents.all(func(a: Agent) -> bool: return a.stats.state_name != &"FIGHT")


func _test_late_captain() -> void:
	_setup(6, 3, 60.0)
	_other.leader.stats.nerve = 0.9
	var raid: RaidBoard.Raid = _start_raid()
	var captain: Agent = raid.captain
	_meet(raid, captain)
	_runner.assert_eq(raid.phase, RaidBoard.Phase.FIGHTING, "late captain: the others still fight")
	_runner.assert_true(raid.captain != captain and raid.captain in raid.party, "late captain: someone at the door takes charge")
	_runner.assert_true(_run_hours(80.0, _over), "late captain: the raid ends")
	_runner.assert_true(_nobody_fighting(), "late captain: nobody is left squaring off")
	_runner.assert_true(_books_balance(), "late captain: books balance")


func _test_how_fights_end() -> void:
	_setup(6, 3, 60.0)
	_other.leader.stats.nerve = 0.9
	var lines: Array[String] = _listen()
	var raid: RaidBoard.Raid = _start_raid()
	_meet(raid)
	var captain: Agent = raid.captain
	captain.smite()
	_run_hours(0.4)
	_runner.assert_true(raid.captain != captain and raid.phase == RaidBoard.Phase.FIGHTING, "captain falls mid-fight: another takes over")
	_run_hours(80.0, _over)
	_runner.assert_eq(_results(lines, _home.building, _other.building).size(), 1, "captain falls mid-fight: one result line %s" % str(lines))

	_setup(8, 3, 60.0)
	_other.leader.stats.nerve = 0.9
	for resident: Agent in _other.residents:
		resident.stats.hp = 45.0
		resident.stats.fitness = 0.2
	lines = _listen()
	raid = _start_raid()
	_life.initial_food -= _other.food
	_other.food = 0.0
	_meet(raid)
	_run_hours(80.0, _over)
	_runner.assert_eq(_results(lines, _home.building, _other.building).size(), 1, "fight over a bare pantry: one result line %s" % str(lines))
	var grudge: float = _other.grudges.get(_home.building.building_id, 0.0)
	_runner.assert_true(grudge >= 28.0, "fight over a bare pantry: they remember (%.1f)" % grudge)

	_setup(6, 3, 60.0)
	_other.leader.stats.nerve = 0.9
	lines = _listen()
	raid = _start_raid()
	_meet(raid)
	var zombie := _spawn(_other.building.get_outside_door_world_pos() + Vector2(0.0, 40.0), AgentStats.Role.ZOMBIE)
	_sched.unregister_agent(zombie)  # it stands still
	_run_hours(3.0, _nobody_fighting)
	_runner.assert_eq(_results(lines, _home.building, _other.building).size(), 1, "zombies break up a fight: the log says so %s" % str(lines))

	_test_armed_indoors()
	_test_crate_by_a_fight()


## Defenders inside an armoury do not stop to reload in the middle of a fight.
func _test_armed_indoors() -> void:
	_new_scene()
	var armoury: BuildingZone = _town.get_buildings_by_type(BuildingZone.BuildingType.ARMORY)[0]
	_home = _band(_near(armoury), 6, 0.3, 6.0)
	_other = _band(armoury, 3, 0.7, 60.0, AgentStats.Role.ARMED)
	_other.leader.stats.nerve = 0.9
	for resident: Agent in _other.residents:
		resident.stats.ammo = resident.stats.max_ammo - 1
		_place(resident, armoury.world_rect.get_center())
		armoury.enter(resident)
		resident.current_building = armoury
	var raid: RaidBoard.Raid = _life.raid_board.muster(_home, armoury, _day)
	_skip_meals()
	_calm(_home)
	_meet(raid)
	_runner.assert_eq(raid.phase, RaidBoard.Phase.FIGHTING, "fight at an armoury: it starts")
	_run_hours(0.4)
	_runner.assert_true(_other.residents.all(func(a: Agent) -> bool: return a.stats.state_name == &"FIGHT") and raid.phase == RaidBoard.Phase.FIGHTING,
		"fight at an armoury: defenders keep fighting (%s)" % str(_other.residents.map(func(a: Agent) -> StringName: return a.stats.state_name)))


## A crate within reach does not pull anyone out of a fight.
func _test_crate_by_a_fight() -> void:
	_setup(6, 3, 60.0)
	_other.leader.stats.nerve = 0.9
	var raid: RaidBoard.Raid = _start_raid()
	_meet(raid)
	_supplies.add_drop(SupplyDrop.Kind.WEAPON, _rally(raid) + Vector2(60.0, 0.0))
	_run_hours(0.4)
	_runner.assert_true(raid.phase == RaidBoard.Phase.FIGHTING and raid.party.all(func(a: Agent) -> bool: return a.stats.state_name == &"FIGHT"),
		"crate by a fight: nobody wanders off")


func _test_no_bed_in_the_target() -> void:
	_setup(5, 3, 60.0)
	var raid: RaidBoard.Raid = _start_raid()
	var captain: Agent = raid.captain
	var late: Agent = raid.party[1]
	_day = floor(_day) + 22.0 / 24.0
	raid.called = _day
	_place(captain, _rally(raid))
	_place(late, _rally(raid) + Vector2(SocialRules.RALLY_PX + 4.0, 0.0))
	_run_hours(2.0)
	_runner.assert_true(captain.current_building == null and captain.position.distance_to(_rally(raid)) <= SocialRules.RALLY_PX,
		"night at the door: the raiders wait outside (%s)" % captain.stats.state_name)
	_runner.assert_true(late.lodging != raid.target and late.current_building != raid.target, "night on the way: no bed in the house to be robbed")
