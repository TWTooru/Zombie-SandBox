class_name LifePlanner
extends RefCounted

## Scores the things a survivor could do next, from their own needs, character, and knowledge.
## It only chooses; LifeFSM carries the choice out.

enum Task { WANDER, FETCH_FOOD, FARM, REPAIR, REST, MOVE, ASK_HELP, STEAL, RAID }

const DETOUR: float = 1.25
const WALKING_HOURS_PER_DAY: float = 16.0
## A vacant house is believed to hold about one packful.
const VACANT_GUESS: float = LifeRules.CARRY_MAX


## Returns {"task", "target" (may be null), "scores": Task -> score, "targets": Task -> target}.
static func choose(
	agent: Agent,
	life: TownLife,
	town: TownMap,
	day_float: float,
	rng: RandomNumberGenerator,
	danger_outside: bool
) -> Dictionary:
	var home: Household = life.household_of(agent.home)
	if home != null and life.is_at_home(agent):
		life.share_news(agent)

	var scores: Dictionary = {Task.WANDER: LifeRules.WANDER_SCORE}
	var targets: Dictionary = {Task.WANDER: null}
	var hungry: float = clampf(agent.stats.hunger / LifeRules.WEAK, 0.0, 1.0)
	var wounded: bool = agent.stats.hp < LifeRules.WOUNDED_HP
	var starving: bool = agent.stats.hunger >= LifeRules.HUNGRY
	var pantry_empty: bool = home == null or home.food < 1.0

	if home != null:
		var residents: int = maxi(home.residents.size(), 1)
		var on_the_way: float = home.incoming_total() - float(home.incoming.get(agent.stats.agent_id, 0.0))
		var stock: float = home.food + on_the_way
		var needed: float = LifeRules.TARGET_DAYS * residents - stock
		if needed > TownLife.EPSILON and (not wounded or pantry_empty) and (not danger_outside or (pantry_empty and starving)):
			var store: BuildingZone = best_supply(agent, life, town, day_float)
			if store != null:
				var lack: float = clampf(1.0 - stock / residents / LifeRules.TARGET_DAYS, 0.0, 1.0)
				scores[Task.FETCH_FOOD] = LifeRules.FETCH_LACK * lack + LifeRules.FETCH_HUNGER * hungry \
					+ LifeRules.FETCH_NERVE * agent.stats.nerve - _penalty(agent, store)
				targets[Task.FETCH_FOOD] = store

		var house: BuildingZone = home.building
		if not danger_outside:
			if house.building_type == BuildingZone.BuildingType.FARM and not wounded and agent.stats.hunger < LifeRules.STARVING:
				scores[Task.FARM] = LifeRules.FARM_SCORE + LifeRules.FARM_FITNESS * agent.stats.fitness
				targets[Task.FARM] = house
			if house.door_hp < house.max_door_hp and _menders(home, agent) < LifeRules.MAX_MENDERS:
				scores[Task.REPAIR] = LifeRules.BREACHED_SCORE if house.is_breached() else \
					LifeRules.DAMAGED_SCORE * (1.0 - house.door_hp / house.max_door_hp) + LifeRules.DAMAGED_SKILL * agent.stats.skill
				targets[Task.REPAIR] = house

		if (wounded or agent.stats.hunger >= LifeRules.WEAK) and not pantry_empty:
			scores[Task.REST] = LifeRules.REST_WOUNDED_SCORE if wounded else LifeRules.REST_WEAK_SCORE
			targets[Task.REST] = _resting_place(agent, town, house)

	# Nothing left and nowhere to get more: a neighbour might spare some.
	if home != null and not scores.has(Task.FETCH_FOOD) and (not danger_outside or starving):
		var heads: int = maxi(home.residents.size(), 1)
		var days: float = (home.food + home.incoming_total()) / heads
		if days < SocialRules.ASK_BELOW_DAYS:
			var neighbour: BuildingZone = best_neighbour(agent, town, day_float)
			if neighbour != null:
				scores[Task.ASK_HELP] = SocialRules.ASK_LACK * clampf(1.0 - days / LifeRules.TARGET_DAYS, 0.0, 1.0) \
					+ SocialRules.ASK_HUNGER * hungry + SocialRules.ASK_TRUST * agent.stats.trust - _penalty(agent, neighbour)
				targets[Task.ASK_HELP] = neighbour

	var fed_up: bool = home != null and agent.stats.grievance >= SocialRules.LEAVE_GRIEVANCE
	var can_move: bool = home == null or fed_up or (pantry_empty and not scores.has(Task.FETCH_FOOD))
	if can_move and (not danger_outside or starving):
		var new_home: BuildingZone = best_new_home(agent, life, town, day_float)
		if new_home != null:
			scores[Task.MOVE] = LifeRules.HOMELESS_SCORE if home == null else \
				LifeRules.MOVE_HUNGER * hungry + LifeRules.MOVE_TRUST * agent.stats.trust \
				+ SocialRules.MOVE_GRIEVANCE_WEIGHT * agent.stats.grievance - _penalty(agent, new_home)
			targets[Task.MOVE] = new_home

	if int(fmod(day_float, 1.0) * 24.0 + 0.001) >= SocialRules.STEAL_HOUR and Thievery.tempted(agent) and not danger_outside:
		var mark: BuildingZone = best_mark(agent, life, town, day_float)
		if mark != null:
			scores[Task.STEAL] = SocialRules.STEAL_SCORE_HUNGER * hungry \
				+ SocialRules.STEAL_SCORE_CONSCIENCE * (1.0 - agent.stats.conscience) - _penalty(agent, mark)
			targets[Task.STEAL] = mark

	var best: int = Task.WANDER
	var best_score: float = -INF
	for task: int in scores:
		var total: float = scores[task] + (rng.randf() * life.score_noise if life.score_noise > 0.0 else 0.0)
		if total > best_score:
			best_score = total
			best = task
	return {"task": best, "target": targets[best], "scores": scores, "targets": targets}


## Walking time from `from` to `to`, in days.
static func trip_days(from: Vector2, to: Vector2, stats: AgentStats) -> float:
	return from.distance_to(to) * DETOUR / (maxf(stats.get_move_speed(false, 1.0), 1.0) * WALKING_HOURS_PER_DAY)


## Where this survivor would go for food: the best of what they know about, or null.
static func best_supply(agent: Agent, life: TownLife, town: TownMap, day_float: float) -> BuildingZone:
	var best: BuildingZone = null
	var best_value: float = -INF
	for building: BuildingZone in town.buildings:
		if building == agent.home or _recent(agent.known_empty, building.building_id, day_float):
			continue
		var believed: float = 0.0
		if building.building_type == BuildingZone.BuildingType.SUPERMARKET:
			believed = LifeRules.MARKET_FOOD
		elif building.building_type == BuildingZone.BuildingType.FARM:
			believed = LifeRules.FARM_FOOD
		elif bool(agent.known_places.get(building.building_id, false)):
			believed = VACANT_GUESS
		if believed <= 0.0:
			continue
		var value: float = minf(LifeRules.CARRY_MAX, believed) - _penalty(agent, building)
		if value > best_value:
			best_value = value
			best = building
	return best


## The nearest home seen lived in, within a day's walk, that has not just turned them away.
static func best_neighbour(agent: Agent, town: TownMap, day_float: float) -> BuildingZone:
	var best: BuildingZone = null
	var best_dist: float = INF
	for building: BuildingZone in town.buildings:
		if building == agent.home or not agent.known_places.has(building.building_id) or bool(agent.known_places[building.building_id]) \
				or _recent(agent.known_empty, building.building_id, day_float) \
				or trip_days(agent.position, building.door_world_pos, agent.stats) > SocialRules.ASK_TRIP_DAYS:
			continue
		var dist: float = agent.position.distance_squared_to(building.door_world_pos)
		if dist < best_dist:
			best_dist = dist
			best = building
	return best


## Whose pantry to raid tonight: their own if they went short today, else the nearest lived-in home they know.
static func best_mark(agent: Agent, life: TownLife, town: TownMap, day_float: float) -> BuildingZone:
	var home: Household = life.household_of(agent.home)
	if home != null and life.is_at_home(agent) and agent.meal < 1.0 - TownLife.EPSILON and home.food >= 1.0:
		return home.building
	var best: BuildingZone = null
	var best_dist: float = SocialRules.STEAL_RANGE_PX * SocialRules.STEAL_RANGE_PX
	for building: BuildingZone in town.buildings:
		if building == agent.home or not agent.known_places.has(building.building_id) or bool(agent.known_places[building.building_id]):
			continue
		var last: Dictionary = agent.seen.get(building.building_id, {})
		if not last.is_empty() and float(last["food"]) < 1.0 and day_float - float(last["day"]) < LifeRules.FORGET_DAYS:
			continue
		var dist: float = agent.position.distance_squared_to(building.door_world_pos)
		if dist <= best_dist:
			best_dist = dist
			best = building
	return best


## The farm first, then empty buildings seen, then other homes seen; the nearest within each.
static func best_new_home(agent: Agent, life: TownLife, town: TownMap, day_float: float) -> BuildingZone:
	var best: BuildingZone = null
	var best_rank: int = 3
	var best_dist: float = INF
	for building: BuildingZone in town.buildings:
		if building == agent.home or _recent(agent.refused, building.building_id, day_float):
			continue
		var rank: int = 0
		if building.building_type != BuildingZone.BuildingType.FARM:
			if not agent.known_places.has(building.building_id):
				continue
			rank = 1 if bool(agent.known_places[building.building_id]) else 2
		var dist: float = agent.position.distance_squared_to(building.door_world_pos)
		if rank < best_rank or (rank == best_rank and dist < best_dist):
			best_rank = rank
			best_dist = dist
			best = building
	return best


static func _recent(record: Dictionary, building_id: int, day_float: float) -> bool:
	return record.has(building_id) and day_float - float(record[building_id]) < LifeRules.FORGET_DAYS


static func _penalty(agent: Agent, building: BuildingZone) -> float:
	return LifeRules.TRIP_DAY_PENALTY * trip_days(agent.position, building.door_world_pos, agent.stats)


static func _menders(home: Household, agent: Agent) -> int:
	var count: int = 0
	for resident: Agent in home.residents:
		if resident != agent and is_instance_valid(resident) and resident.task == Task.REPAIR:
			count += 1
	return count


## A hospital with a spare bed within a day's walk, else home.
static func _resting_place(agent: Agent, town: TownMap, house: BuildingZone) -> BuildingZone:
	if house.building_type == BuildingZone.BuildingType.HOSPITAL:
		return house
	for hospital: BuildingZone in town.get_buildings_by_type(BuildingZone.BuildingType.HOSPITAL):
		if not hospital.is_breached() and hospital.can_enter() \
				and trip_days(agent.position, hospital.door_world_pos, agent.stats) <= 1.0:
			return hospital
	return house
