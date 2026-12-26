class_name LifeFSM
extends RefCounted

## Carries out what LifePlanner chose: walking there, loading and unloading, sleeping, working, moving house.
## SurvivorFSM calls act() only when there is no zombie to deal with and no crate to fetch.

const ARRIVE_PX: float = 20.0
const DANGER_PX: float = 150.0
const FIELD_REACH_PX: float = 160.0
const WANDER_LEASH_PX: float = LifeRules.NEAR_PX


static func act(agent: Agent, ctx: Dictionary) -> void:
	var life: TownLife = ctx["life"]
	var town: TownMap = ctx["town"]
	var rng: RandomNumberGenerator = ctx["rng"]
	var day_float: float = ctx["day_float"]
	var hour: int = ctx["hour"]

	# Nothing but a greater danger pulls anyone out of a fight.
	if agent.raid != null and agent.stats.state_name == &"FIGHT":
		return

	if agent.home != null and life.is_at_home(agent):
		life.share_news(agent)
	var grid: SpatialGrid = ctx.get("grid", null)
	var house := agent.current_building as BuildingZone
	# Anyone standing about upstairs is indoors, and counts as such.
	if house == null and agent.floor_index > 0:
		house = _step_indoors(agent, town)
	if house == null:
		_notice_places(agent, town, life, day_float)

	var danger: bool = is_besieged(agent, grid)
	if danger and not _is_desperate(agent, life):
		_stop(agent, &"SHELTERED")
		return

	var night: bool = hour >= SocialRules.STEAL_HOUR or float(hour) < life.wake_hour(agent)
	if night:
		_consider_theft(agent, life, town, day_float, rng, danger)

	if is_bedtime(agent, life, hour) and agent.task != LifePlanner.Task.STEAL:
		# A raiding party sleeps by the door it is waiting at.
		if _waiting_to_raid(agent, town):
			agent.lodging = null
			_stop(agent, &"CAMP")
			return
		_bed_down(agent, life, town, day_float, grid)
		return
	agent.lodging = null

	var today: int = int(floor(day_float))
	var evening: bool = hour >= LifeRules.HOME_HOUR
	var routine: bool = agent.task in [LifePlanner.Task.WANDER, LifePlanner.Task.FARM, LifePlanner.Task.REPAIR, LifePlanner.Task.REST]
	if agent.task >= 0 and not _still_possible(agent, life):
		_finish(agent, life)
	if not evening and (agent.task < 0 or (routine and agent.decided_day != today)):
		_decide(agent, life, town, day_float, rng, danger)

	if evening and not _is_travelling(agent):
		_go_home(agent, life, town, day_float, grid)
		return
	match agent.task:
		LifePlanner.Task.FETCH_FOOD, LifePlanner.Task.ASK_HELP:
			_fetch(agent, life, town, day_float)
		LifePlanner.Task.FARM:
			_farm(agent, town, rng)
		LifePlanner.Task.REPAIR:
			_repair(agent, life, town)
		LifePlanner.Task.REST:
			_rest(agent, life, town, grid)
		LifePlanner.Task.MOVE:
			_move_house(agent, life, town, day_float)
		LifePlanner.Task.STEAL:
			_steal(agent, life, town, day_float, rng)
		LifePlanner.Task.RAID:
			_raid(agent, life, town)
		_:
			_wander(agent, town, rng)


## Asleep from 21:00 until this agent's own wake-up hour.
static func is_bedtime(agent: Agent, life: TownLife, hour: int) -> bool:
	return hour >= LifeRules.CAMP_HOUR or float(hour) < life.wake_hour(agent)


## Errands that are finished on the road, however late it gets.
static func _is_travelling(agent: Agent) -> bool:
	if agent.task in [LifePlanner.Task.FETCH_FOOD, LifePlanner.Task.ASK_HELP, LifePlanner.Task.MOVE, LifePlanner.Task.STEAL, LifePlanner.Task.RAID]:
		return true
	return agent.task == LifePlanner.Task.REST and agent.task_target != agent.home and agent.current_building != agent.task_target


static func _decide(agent: Agent, life: TownLife, town: TownMap, day_float: float, rng: RandomNumberGenerator, danger: bool) -> void:
	_finish(agent, life)
	var choice: Dictionary = LifePlanner.choose(agent, life, town, day_float, rng, danger)
	agent.task = choice["task"]
	agent.task_target = choice["target"]
	agent.reasons = Reasons.explain(choice["terms"][agent.task], LifePlanner.facts(agent, life))
	agent.decided_day = int(floor(day_float))
	if agent.task == LifePlanner.Task.FETCH_FOOD or agent.task == LifePlanner.Task.ASK_HELP:
		_pack_for_the_trip(agent, life)
	elif agent.task == LifePlanner.Task.MOVE or (agent.task == LifePlanner.Task.REST and agent.task_target != agent.home):
		_pack_for_the_trip(agent, life)


## Takes rations for the trip (there and back, or one way when moving), never more than this resident's share,
## and tells the family what is coming.
static func _pack_for_the_trip(agent: Agent, life: TownLife) -> void:
	var home: Household = life.household_of(agent.home)
	if home == null or agent.task_target == null:
		return
	var one_way: float = LifePlanner.trip_days(agent.street_pos(), agent.task_target.door_world_pos, agent.stats)
	var round_trip: float = 2.0 * one_way
	var days: float = one_way if agent.task == LifePlanner.Task.MOVE else round_trip
	if life.is_at_home(agent):
		var share: float = home.food / float(maxi(home.residents.size(), 1))
		var room: float = maxf(0.0, LifeRules.CARRY_MAX - agent.stats.carried_food)
		life.take_food(home, agent, minf(minf(ceilf(days), share), room))
	if agent.task == LifePlanner.Task.FETCH_FOOD:
		home.incoming[agent.stats.agent_id] = maxf(0.0, LifeRules.CARRY_MAX - round_trip)


static func _still_possible(agent: Agent, life: TownLife) -> bool:
	match agent.task:
		LifePlanner.Task.FETCH_FOOD, LifePlanner.Task.ASK_HELP:
			return agent.home != null and agent.task_target != null and agent.task_target != agent.home
		LifePlanner.Task.MOVE:
			return agent.task_target != null and agent.task_target != agent.home
		LifePlanner.Task.STEAL:
			return agent.task_target != null
		LifePlanner.Task.RAID:
			return agent.raid != null and agent.home != null
		LifePlanner.Task.FARM:
			return agent.home != null and agent.home.building_type == BuildingZone.BuildingType.FARM
		LifePlanner.Task.REPAIR:
			return agent.home != null and agent.home.door_hp < agent.home.max_door_hp
		LifePlanner.Task.REST:
			var hurt: bool = agent.stats.hp < LifeRules.WOUNDED_HP or agent.stats.hunger >= LifeRules.WEAK
			return hurt and agent.task_target != null and not agent.task_target.is_breached()
	return true


static func _finish(agent: Agent, life: TownLife) -> void:
	var home: Household = life.household_of(agent.home)
	if home != null:
		home.incoming.erase(agent.stats.agent_id)
	agent.task = -1
	agent.task_target = null
	agent.hauling = false
	agent.reasons = PackedStringArray()


static func _fetch(agent: Agent, life: TownLife, town: TownMap, day_float: float) -> void:
	var home: Household = life.household_of(agent.home)
	if not agent.hauling:
		var target: BuildingZone = agent.task_target
		var asking: bool = agent.task == LifePlanner.Task.ASK_HELP
		if not _at_door(agent, town, target):
			_walk_to(agent, town, _door_front(town, target), &"ASK_HELP" if asking else &"TRAVEL")
			return
		agent.travelled = true
		var store: Household = life.household_of(target)
		var from_neighbour: bool = asking and not store.residents.is_empty()
		var allowed: float = Leadership.aid_for(store, agent) if from_neighbour else TownCustoms.takeable(store, agent)
		_look_inside(agent, store, day_float)
		if allowed < 1.0:
			agent.known_empty[target.building_id] = day_float
		else:
			var got: float = life.take_food(store, agent, minf(allowed, maxf(0.0, LifeRules.CARRY_MAX - agent.stats.carried_food)))
			if from_neighbour and got > 0.0:
				home.add_favour(target.building_id, SocialRules.FAVOUR_HELPED)
				life.logged.emit("aid|%d|%d|%d" % [target.building_id, agent.home.building_id, int(day_float)], \
					"%s分了 %d 份糧給%s" % [target.building_name, int(got), agent.home.building_name])
		agent.hauling = true
		home.incoming[agent.stats.agent_id] = agent.stats.carried_food

	if not _at_door(agent, town, agent.home):
		_walk_to(agent, town, _door_front(town, agent.home), &"HAUL" if agent.stats.carried_food > 0 else &"GO_HOME")
		return
	if agent.stats.carried_food > 0.0:
		home.delivered_at = day_float
	life.store_food(home, agent)
	life.share_news(agent)
	_finish(agent, life)
	_stop(agent, &"IDLE_WANDER")


## Once an evening, somebody hungry and unscrupulous enough may set out for a pantry.
static func _consider_theft(agent: Agent, life: TownLife, town: TownMap, day_float: float, rng: RandomNumberGenerator, danger: bool) -> void:
	# One night runs from 18:00 to the next morning.
	var night: int = int(floor(day_float - 0.5))
	if agent.stolen_day == night or _is_travelling(agent) or not Thievery.tempted(agent):
		return
	var choice: Dictionary = LifePlanner.choose(agent, life, town, day_float, rng, danger)
	if not choice["scores"].has(LifePlanner.Task.STEAL):
		return
	agent.stolen_day = night
	_finish(agent, life)
	agent.task = LifePlanner.Task.STEAL
	agent.task_target = choice["targets"][LifePlanner.Task.STEAL]
	agent.reasons = Reasons.explain(choice["terms"][LifePlanner.Task.STEAL], LifePlanner.facts(agent, life))


static func _steal(agent: Agent, life: TownLife, town: TownMap, day_float: float, rng: RandomNumberGenerator) -> void:
	if not agent.hauling:
		var target: BuildingZone = agent.task_target
		var own: bool = target == agent.home
		if not (_at_door(agent, town, target) or (own and agent.current_building == target and agent.floor_index == 0)):
			_walk_to(agent, town, _door_front(town, target), &"STEAL")
			return
		var household: Household = life.household_of(target)
		_look_inside(agent, household, day_float)
		agent.stats.state_name = &"STEAL"
		Thievery.steal(agent, household, life, rng)
		if own or agent.home == null:
			_finish(agent, life)
			return
		agent.hauling = true

	if agent.home == null:
		_finish(agent, life)
		return
	if not _at_door(agent, town, agent.home):
		_walk_to(agent, town, _door_front(town, agent.home), &"GO_HOME")
		return
	var home: Household = life.household_of(agent.home)
	life.store_food(home, agent)
	_finish(agent, life)


## Out to the meeting at the door, and back home with whatever was taken.
static func _raid(agent: Agent, life: TownLife, town: TownMap) -> void:
	var raid: RaidBoard.Raid = agent.raid
	if raid.phase != RaidBoard.Phase.RETURNING:
		if _waiting_to_raid(agent, town):
			_stop(agent, &"RAID")
		else:
			_walk_to(agent, town, _door_front(town, raid.target), &"RAID")
		return
	if not _at_door(agent, town, agent.home):
		_walk_to(agent, town, _door_front(town, agent.home), &"RAID")
		return
	var home: Household = life.household_of(agent.home)
	life.store_food(home, agent)
	life.share_news(agent)
	life.raid_board.forget(agent)
	_finish(agent, life)
	_stop(agent, &"IDLE_WANDER")


## At the other door and not yet on the way home.
static func _waiting_to_raid(agent: Agent, town: TownMap) -> bool:
	var raid := agent.raid as RaidBoard.Raid
	return raid != null and raid.phase != RaidBoard.Phase.RETURNING and agent.current_building == null \
		and agent.position.distance_to(_door_front(town, raid.target)) <= SocialRules.RALLY_PX


static func _farm(agent: Agent, town: TownMap, rng: RandomNumberGenerator) -> void:
	var fields := Rect2(Vector2(town.farmland_rect.position) * TownMap.TILE_SIZE, Vector2(town.farmland_rect.size) * TownMap.TILE_SIZE)
	if agent.life_spot == Vector2.ZERO or not fields.has_point(agent.life_spot):
		agent.life_spot = _field_spot(agent.home, town, fields, rng)
	var working: bool = agent.current_building == null and fields.has_point(agent.position)
	_walk_to(agent, town, agent.life_spot, &"WORK_FARM" if working else &"TRAVEL")


## A patch of farmland close enough to the farmhouse to walk back by nightfall.
static func _field_spot(farm: BuildingZone, town: TownMap, fields: Rect2, rng: RandomNumberGenerator) -> Vector2:
	for _attempt in range(8):
		var spot: Vector2 = town.random_nearby_walkable_pos(farm.door_world_pos, FIELD_REACH_PX, rng)
		if fields.has_point(spot):
			return spot
	return _door_front(town, farm)


static func _repair(agent: Agent, life: TownLife, town: TownMap) -> void:
	if not _at_door(agent, town, agent.home):
		_walk_to(agent, town, _door_front(town, agent.home), &"TRAVEL")
		return
	_stop(agent, &"REPAIR_DOOR")


static func _rest(agent: Agent, life: TownLife, town: TownMap, grid: SpatialGrid) -> void:
	var place: BuildingZone = agent.task_target
	if place != agent.home and agent.current_building != place and life.household_of(place).guest_space() <= 0:
		_finish(agent, life)
		return
	if not _enter(agent, place, town, &"REST", grid):
		_finish(agent, life)


static func _move_house(agent: Agent, life: TownLife, town: TownMap, day_float: float) -> void:
	var target: BuildingZone = agent.task_target
	if not _at_door(agent, town, target):
		_walk_to(agent, town, _door_front(town, target), &"TRAVEL")
		return
	var household: Household = life.household_of(target)
	_look_inside(agent, household, day_float)
	if life.admit(agent, target):
		life.share_news(agent)
	else:
		agent.refused[target.building_id] = day_float
	_finish(agent, life)
	_stop(agent, &"IDLE_WANDER")


static func _wander(agent: Agent, town: TownMap, rng: RandomNumberGenerator) -> void:
	var home: BuildingZone = agent.home
	if home != null and agent.street_pos().distance_to(home.door_world_pos) > WANDER_LEASH_PX:
		_walk_to(agent, town, _door_front(town, home), &"GO_HOME")
		return
	if agent.stats.state_name == &"IDLE_WANDER" and agent.current_building == null and agent.path_index < agent.path.size():
		return
	var around: Vector2 = home.door_world_pos if home != null else agent.street_pos()
	_walk_to(agent, town, town.random_nearby_walkable_pos(around, LifeRules.WANDER_PX, rng), &"IDLE_WANDER")


static func _go_home(agent: Agent, life: TownLife, town: TownMap, day_float: float, grid: SpatialGrid) -> void:
	var home: BuildingZone = agent.home
	if home == null or not _may_use(agent, home) or not _enter(agent, home, town, &"SLEEP", grid):
		_bed_down(agent, life, town, day_float, grid)


## Sleeps where they are, at home if it is near, as somebody's guest if not, or out in the open.
static func _bed_down(agent: Agent, life: TownLife, town: TownMap, day_float: float, grid: SpatialGrid) -> void:
	var here := agent.current_building as BuildingZone
	if here != null:
		# Indoors already: stay put, unless their bed is on another floor and the way there is quiet.
		if here.floor_count > 1 and agent.floor_index != here.floor_at(_bunk(agent, here)) and not is_besieged(agent, grid) \
				and _may_use(agent, here):
			_enter(agent, here, town, &"SLEEP", grid)
		else:
			_stop(agent, &"SLEEP")
		return
	if agent.lodging == null and agent.stats.state_name == &"CAMP":
		_stop(agent, &"CAMP")
		return
	if agent.lodging == null or not _can_lodge(agent, life, agent.lodging):
		agent.lodging = _find_lodging(agent, life, town)
	if agent.lodging == null or not _enter(agent, agent.lodging, town, &"SLEEP", grid):
		agent.lodging = null
		_stop(agent, &"CAMP")
	elif agent.current_building == agent.lodging and agent.lodging != agent.home:
		_look_inside(agent, life.household_of(agent.lodging), day_float)


static func _can_lodge(agent: Agent, life: TownLife, building: BuildingZone) -> bool:
	if not _may_use(agent, building) or not building.can_enter(building.floor_at(_bunk(agent, building)) > 0):
		return false
	if agent.raid != null and building == (agent.raid as RaidBoard.Raid).target:
		return false
	var household: Household = life.household_of(building)
	if household.banned.has(agent.stats.agent_id):
		return false
	return building == agent.home or household.guest_space() > 0


static func _find_lodging(agent: Agent, life: TownLife, town: TownMap) -> BuildingZone:
	var home: BuildingZone = agent.home
	if home != null and (home.contains(agent.position) or agent.street_pos().distance_to(home.door_world_pos) <= LifeRules.NEAR_PX):
		if _can_lodge(agent, life, home):
			return home
	var best: BuildingZone = null
	var best_dist: float = LifeRules.NEAR_PX * LifeRules.NEAR_PX
	for building: BuildingZone in town.buildings:
		var dist: float = building.door_world_pos.distance_squared_to(agent.street_pos())
		if dist <= best_dist and _can_lodge(agent, life, building):
			best_dist = dist
			best = building
	return best


## A broken door leaves the floors above fit to use, not the ground floor.
static func _may_use(agent: Agent, building: BuildingZone) -> bool:
	return not building.is_breached() or building.floor_at(_bunk(agent, building)) > 0


## Walks in through the door and to their floor; true while on the way or once there, false when there
## is no getting in. Past the door they count as indoors, stairs still to climb or not.
static func _enter(agent: Agent, building: BuildingZone, town: TownMap, state: StringName, grid: SpatialGrid) -> bool:
	var bunk: Vector2 = _bunk(agent, building)
	var bunk_floor: int = building.floor_at(bunk)
	var indoors: bool = agent.current_building == building
	if not indoors:
		if not _may_use(agent, building):
			return false
		# (On the ground floor of a broken building nobody counts as sheltered, only as passing through.)
		var past_door: bool = building.contains(agent.position) \
			and town.nav_grid.world_to_tile(agent.position) != building.door_tile
		if past_door and (not building.is_breached() or agent.floor_index > 0):
			if not building.enter(agent, agent.floor_index > 0):
				return false
			agent.current_building = building
			indoors = true
	# With zombies about, whatever floor they are on already will do.
	if indoors and (agent.floor_index == bunk_floor or is_besieged(agent, grid)):
		_stop(agent, state)
		return true
	var walking: StringName = &"GO_HOME" if building == agent.home else &"TRAVEL"
	_walk_to(agent, town, bunk, walking, building)
	return true


## Each survivor has their own spot inside, so sleepers do not pile up on one tile.
static func _bunk(agent: Agent, building: BuildingZone) -> Vector2:
	if building.beds.is_empty():
		return building.world_rect.get_center()
	var tile: Vector2i = building.beds[(agent.stats.agent_id * 7) % building.beds.size()]
	return (Vector2(tile) + Vector2(0.5, 0.5)) * float(TownMap.TILE_SIZE)


## Puts someone who is upstairs and not yet counted as indoors into that building.
static func _step_indoors(agent: Agent, town: TownMap) -> BuildingZone:
	for building: BuildingZone in town.buildings:
		if building.floor_count > 1 and building.contains(agent.position):
			if not building.enter(agent, true):
				return null
			agent.current_building = building
			return building
	return null


## Zombies at the front door, or on any floor between them and it.
static func is_besieged(agent: Agent, grid: SpatialGrid) -> bool:
	var house := agent.current_building as BuildingZone
	if house == null or grid == null:
		return false
	if _zombie_at_door(house, grid):
		return true
	for f: int in range(agent.floor_index):
		var room: Rect2 = house.floor_rects[f]
		for node: Node2D in grid.query_radius(room.get_center(), room.size.length() * 0.5, AgentStats.Role.ZOMBIE):
			var zombie := node as Agent
			if zombie != null and zombie.stats.hp > 0.0 and not zombie.stats.is_converting and house.floor_at(zombie.position) == f:
				return true
	return false


## Setting off somewhere takes them out of the building they were in, unless it is where they are going.
static func _walk_to(agent: Agent, town: TownMap, goal: Vector2, state: StringName, staying_in: BuildingZone = null) -> void:
	var building := agent.current_building as BuildingZone
	if building != null and building != staying_in:
		building.leave(agent)
		agent.current_building = null
	agent.target_building = null
	agent.stats.state_name = state
	if not agent.path.is_empty() and agent.path_index < agent.path.size() and agent.path[agent.path.size() - 1].distance_to(goal) <= 1.0:
		return
	agent.path = town.find_path(agent.position, goal, false)
	agent.path_index = 0


static func _stop(agent: Agent, state: StringName) -> void:
	agent.target_building = null
	agent.stats.state_name = state
	agent.path = PackedVector2Array()
	agent.path_index = 0


static func _door_front(town: TownMap, building: BuildingZone) -> Vector2:
	return town.nav_grid.tile_to_world(building.get_outside_door_tile())


static func _at_door(agent: Agent, town: TownMap, building: BuildingZone) -> bool:
	return agent.current_building == null and agent.position.distance_to(_door_front(town, building)) <= ARRIVE_PX


## Walls do not hide what is standing right at the door from the people inside.
static func _zombie_at_door(building: BuildingZone, grid: SpatialGrid) -> bool:
	if grid == null:
		return false
	for node: Node2D in grid.query_radius(building.door_world_pos, DANGER_PX, AgentStats.Role.ZOMBIE):
		var zombie := node as Agent
		if zombie != null and zombie.stats.hp > 0.0 and not zombie.stats.is_converting:
			return true
	return false


## Hungry with nothing in the house: worth slipping out even with zombies about.
static func _is_desperate(agent: Agent, life: TownLife) -> bool:
	if agent.stats.hunger < LifeRules.HUNGRY:
		return false
	var home: Household = life.household_of(agent.home)
	return home == null or home.food < 1.0


## Buildings passed on the way: whether anyone seemed to live there, and food being carried in.
static func _notice_places(agent: Agent, town: TownMap, life: TownLife, day_float: float) -> void:
	for building: BuildingZone in town.buildings:
		if building.door_world_pos.distance_squared_to(agent.street_pos()) > LifeRules.NEAR_PX * LifeRules.NEAR_PX:
			continue
		var household: Household = life.household_of(building)
		agent.known_places[building.building_id] = household.residents.is_empty()
		if building != agent.home and household.delivered_at >= 0.0 \
				and day_float - household.delivered_at <= SocialRules.DELIVERY_SEEN_HOURS / 24.0:
			agent.seen[building.building_id] = {"food": LifeRules.CARRY_MAX, "people": household.residents.size(), "day": day_float}


## What someone standing at or inside a building can see of its stores.
static func _look_inside(agent: Agent, household: Household, day_float: float) -> void:
	if household.building != agent.home:
		agent.seen[household.building.building_id] = {"food": household.food, "people": household.residents.size(), "day": day_float}
