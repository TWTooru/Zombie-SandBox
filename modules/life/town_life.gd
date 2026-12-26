class_name TownLife
extends RefCounted

## Everyday life of the whole town: households, the daily meal, hunger, wounds, farm work, and repairs.
## The food books always balance: initial + farmed == eaten + lost + what is stored and carried.

signal logged(key: String, text: String)
signal shot_fired(shooter: Agent, target: Agent)

const EPSILON: float = 0.001

var town: TownMap = null
var initial_food: float = 0.0
var farmed_food: float = 0.0
var eaten_food: float = 0.0
var lost_food: float = 0.0
var accident_chance: float = LifeRules.ACCIDENT_CHANCE
var score_noise: float = LifeRules.SCORE_NOISE

## The day float of the latest tick.
var now: float = 0.0
## True once the opening friendships have been made.
var bonded: bool = false
var raid_board: RaidBoard = RaidBoard.new(self)
## Running totals for the whole-game record: thefts, overthrows, exiles.
var tally: Dictionary = {}

var _households: Dictionary = {}
var _starved_today: Dictionary = {}
var _roster: Array[Agent] = []
var _morning_day: int = -1
var _council_day: int = -1


## Stocks every building of a freshly generated town.
func setup(new_town: TownMap, rng: RandomNumberGenerator) -> void:
	reset()
	town = new_town
	for building: BuildingZone in town.buildings:
		var household := Household.new(building)
		household.food = LifeRules.starting_food(building, rng)
		initial_food += household.food
		_households[building.building_id] = household
	if not town.door_repaired.is_connected(_on_door_repaired):
		town.door_repaired.connect(_on_door_repaired)
	var bus := _get_sim_events()
	if bus != null and not bus.building_breached.is_connected(_on_building_breached):
		bus.building_breached.connect(_on_building_breached)


func reset() -> void:
	_households.clear()
	_starved_today.clear()
	_roster = []
	_morning_day = -1
	_council_day = -1
	now = 0.0
	bonded = false
	raid_board.reset()
	tally = {}
	initial_food = 0.0
	farmed_food = 0.0
	eaten_food = 0.0
	lost_food = 0.0


func count(what: StringName) -> void:
	tally[what] = int(tally.get(what, 0)) + 1


func household_of(building: BuildingZone) -> Household:
	if building == null:
		return null
	return _households.get(building.building_id, null)


## Makes the building the agent's home; false when every bed there is already somebody's.
func settle(agent: Agent, building: BuildingZone, why_left: StringName = &"moved") -> bool:
	var household: Household = household_of(building)
	if household == null:
		return false
	if agent.home == building:
		return true
	if household.residents.size() >= building.max_occupants:
		return false
	leave_home(agent, why_left)
	if agent.last_home_id >= 0 and agent.last_home_id != building.building_id:
		agent.stats.standing *= SocialRules.MOVED_STANDING
		Leadership.clear_grievance(agent)
	household.residents.append(agent)
	agent.home = building
	agent.home_since_day = now
	return true


func leave_home(agent: Agent, why: StringName = &"moved") -> void:
	var household: Household = household_of(agent.home)
	if household == null:
		return
	_remove_resident(household, agent, why)
	agent.last_home_id = agent.home.building_id
	agent.home = null
	agent.reasons = PackedStringArray()
	if household.residents.is_empty():
		logged.emit("moved|%d" % household.building.building_id, "%s的住戶全部搬走了" % household.building.building_name)


## Drops an agent who died or turned: their food goes to the pantry if they fell at home, otherwise it is lost.
func forget(agent: Agent) -> void:
	raid_board.forget(agent)
	var household: Household = household_of(agent.home)
	var carried: float = agent.stats.carried_food
	agent.stats.carried_food = 0.0
	if household != null and is_at_home(agent):
		household.food += carried
	else:
		lost_food += carried
	if household != null:
		_remove_resident(household, agent, &"killed_by_people" if agent.left_because == &"killed_by_people" else &"died")
		if household.residents.is_empty():
			logged.emit("moved|%d" % household.building.building_id, "%s沒有人住了" % household.building.building_name)
	agent.home = null


func is_at_home(agent: Agent) -> bool:
	return Household.is_home(agent)


## The living agent with this id, or null.
func agent_by_id(id: int) -> Agent:
	for agent: Agent in _roster:
		if is_instance_valid(agent) and agent.stats.agent_id == id and _is_living(agent):
			return agent
	return null


## A newcomer at the door: lets them in if the household's rules allow.
func admit(agent: Agent, building: BuildingZone) -> bool:
	var household: Household = household_of(building)
	if household == null or not TownCustoms.accepts_newcomer(household, agent):
		return false
	var fed_up: bool = agent.home != null and agent.stats.grievance >= SocialRules.LEAVE_GRIEVANCE
	var old_hands: Array[Agent] = household.residents.duplicate()
	var strained: bool = household.food / float(old_hands.size() + 1) < SocialRules.STRANGER_DAYS
	if not settle(agent, building, &"grievance" if fed_up else &"moved"):
		return false
	agent.left_because = &"grievance" if fed_up else &""
	if strained and household.leader != null:
		for resident: Agent in old_hands:
			if resident != household.leader:
				Leadership.add_grievance(resident, SocialRules.GRIEVANCE_STRANGERS, &"strangers")
	return true


func nearest_with_space(pos: Vector2) -> BuildingZone:
	var best: BuildingZone = null
	var best_dist: float = INF
	for building: BuildingZone in town.buildings:
		if household_of(building).residents.size() >= building.max_occupants:
			continue
		var dist: float = building.door_world_pos.distance_squared_to(pos)
		if dist < best_dist:
			best_dist = dist
			best = building
	return best


## Rations taken out of a pantry into somebody's pack; returns what was actually there.
func take_food(household: Household, agent: Agent, amount: float) -> float:
	var taken: float = clampf(amount, 0.0, household.food)
	var before: float = household.food
	household.food -= taken
	agent.stats.carried_food += taken
	_note_if_emptied(household, before)
	return taken


func store_food(household: Household, agent: Agent) -> void:
	if agent.home == household.building:
		agent.stats.standing += SocialRules.STANDING_PER_RATION * agent.stats.carried_food
	household.food += agent.stats.carried_food
	agent.stats.carried_food = 0.0


## News goes both ways between a resident and the household; only call this when they are home.
func share_news(agent: Agent) -> void:
	var household: Household = household_of(agent.home)
	if household == null:
		return
	for building_id: int in agent.known_empty:
		household.known_empty[building_id] = maxf(agent.known_empty[building_id], household.known_empty.get(building_id, 0.0))
	agent.known_empty.merge(household.known_empty, true)
	household.known_places.merge(agent.known_places, true)
	agent.known_places.merge(household.known_places)
	_merge_sightings(household.seen, agent.seen)
	_merge_sightings(agent.seen, household.seen)


func _merge_sightings(into: Dictionary, from: Dictionary) -> void:
	for building_id: int in from:
		if not into.has(building_id) or float(into[building_id]["day"]) < float(from[building_id]["day"]):
			into[building_id] = from[building_id]


func total_food(agents: Array[Agent]) -> float:
	var total: float = 0.0
	for household: Household in _households.values():
		total += household.food
	for agent: Agent in agents:
		if is_instance_valid(agent) and agent.stats.role != AgentStats.Role.ZOMBIE:
			total += agent.stats.carried_food
	return total


## Advances work in progress by `hours` and serves every wake-up that has come due by `day_float`.
## Each day opens with filling empty posts and, once everyone is up, closes the morning's business.
func tick(agents: Array[Agent], day_float: float, hours: float, rng: RandomNumberGenerator) -> void:
	_roster = agents
	now = day_float
	var due: Array[Agent] = []
	var start: float = day_float - hours / 24.0
	var risen_day: int = int(floor(day_float - LifeRules.WAKE_TO / 24.0))
	if _council_day < 0:
		_council_day = int(floor(start - LifeRules.WAKE_TO / 24.0))
	for agent: Agent in agents:
		if not _is_living(agent):
			continue
		_work(agent, hours)
		if agent.next_wake <= 0.0:
			agent.next_wake = _first_wake(agent, start)
		if agent.next_wake <= day_float:
			due.append(agent)

	# One calendar day at a time, so a long step shares food the same way many short ones do.
	while true:
		due.sort_custom(_wakes_before)
		var day: int = int(floor(due[0].next_wake)) if not due.is_empty() else -1
		if day >= 0 and day <= _council_day + 1:
			_open_morning(day, rng)
			var later: Array[Agent] = []
			for agent: Agent in due:
				if int(floor(agent.next_wake)) == day and _is_living(agent):
					_wake(agent, agents, day, rng)
					agent.next_wake += 1.0
				if _is_living(agent) and agent.next_wake <= day_float:
					later.append(agent)
			due = later
		if _council_day < risen_day and (due.is_empty() or int(floor(due[0].next_wake)) > _council_day + 1):
			_council_day += 1
			_council(_council_day, rng)
		elif due.is_empty() or int(floor(due[0].next_wake)) > _council_day + 1:
			break
	raid_board.tick(day_float, rng)


## Empty posts are filled before anyone eats.
func _open_morning(day: int, rng: RandomNumberGenerator) -> void:
	if day <= _morning_day:
		return
	var opening: bool = _morning_day < 0
	_morning_day = day
	if not bonded:
		bonded = true
		_make_friends(rng)
	_tend_friendships(rng)
	for household: Household in _households.values():
		if opening:
			household.opening = household.residents.size()
		household.served.clear()
		var current: Agent = household.leader
		if current != null and household.residents.size() >= 2:
			continue
		var chosen: Agent = Leadership.elect(household)
		if chosen == current:
			continue
		household.leader = chosen
		for resident: Agent in household.residents:
			Leadership.clear_grievance(resident)
		if chosen != null and not opening:
			logged.emit("leader|%d" % household.building.building_id, "%s當上了%s的頭目" % [chosen.stats.display_name, household.building.building_name])


## Once everyone has woken: old feelings fade, and who was given less than their housemates is noted.
func _council(day: int, rng: RandomNumberGenerator) -> void:
	var morning: float = day + LifeRules.WAKE_TO / 24.0
	_open_morning(day, rng)
	for household: Household in _households.values():
		_fade(household.grudges, SocialRules.GRUDGE_DECAY)
		_fade(household.favours, SocialRules.FAVOUR_DECAY)
		if household.leader == null:
			continue
		var most: float = 0.0
		for share: float in household.served.values():
			most = maxf(most, share)
		for resident: Agent in household.residents:
			if resident != household.leader and _is_living(resident) and household.served.has(resident.stats.agent_id) \
					and household.served[resident.stats.agent_id] < most - EPSILON:
				Leadership.add_grievance(resident, SocialRules.GRIEVANCE_UNFAIR, &"unfair")
		Leadership.try_overthrow(household, self, morning, rng)
		Leadership.try_exile_for_food(household, self, morning)
		var mark: BuildingZone = raid_board.considers(household, morning)
		if mark != null:
			var raid: RaidBoard.Raid = raid_board.muster(household, mark, morning)
			if raid != null:
				_pair_up(raid.party, rng)


func _fade(feelings: Dictionary, amount: float) -> void:
	for key: int in feelings.keys():
		feelings[key] -= amount
		if feelings[key] <= 0.0:
			feelings.erase(key)


## The dead and the turned are no longer anyone's friend; long-time housemates take their place.
func _tend_friendships(rng: RandomNumberGenerator) -> void:
	var living: Dictionary = {}
	for agent: Agent in _roster:
		if is_instance_valid(agent) and _is_living(agent):
			living[agent.stats.agent_id] = agent
	for agent: Agent in living.values():
		for i in range(agent.close_ids.size() - 1, -1, -1):
			if not living.has(agent.close_ids[i]):
				agent.close_ids.remove_at(i)
	for household: Household in _households.values():
		var settled: Array[Agent] = []
		for resident: Agent in household.residents:
			if _is_living(resident) and now - resident.home_since_day >= SocialRules.CLOSE_AFTER_DAYS:
				settled.append(resident)
		_pair_up(settled, rng)


## Each resident picks up to three of the people they live with.
func _make_friends(rng: RandomNumberGenerator) -> void:
	for household: Household in _households.values():
		_pair_up(household.residents, rng)


func _pair_up(people: Array[Agent], rng: RandomNumberGenerator) -> void:
	for resident: Agent in people:
		if resident.close_ids.size() >= SocialRules.CLOSE_MAX:
			continue
		var others: Array[Agent] = []
		for other: Agent in people:
			if other != resident and other.close_ids.size() < SocialRules.CLOSE_MAX and not other.stats.agent_id in resident.close_ids:
				others.append(other)
		while resident.close_ids.size() < SocialRules.CLOSE_MAX and not others.is_empty():
			var friend: Agent = others.pop_at(rng.randi_range(0, others.size() - 1))
			resident.close_ids.append(friend.stats.agent_id)
			friend.close_ids.append(resident.stats.agent_id)


func wake_hour(agent: Agent) -> float:
	return LifeRules.WAKE_FROM + fmod(agent.stats.agent_id * 0.618034, 1.0) * (LifeRules.WAKE_TO - LifeRules.WAKE_FROM)


func _first_wake(agent: Agent, start: float) -> float:
	var wake: float = floor(start) + wake_hour(agent) / 24.0
	return wake if wake >= start else wake + 1.0


func _wakes_before(a: Agent, b: Agent) -> bool:
	if a.next_wake == b.next_wake:
		return a.stats.agent_id < b.stats.agent_id
	return a.next_wake < b.next_wake


func _is_living(agent: Agent) -> bool:
	return Household.is_living(agent)


## Yesterday's accident, then breakfast, then what a full or empty stomach does to the body.
func _wake(agent: Agent, agents: Array[Agent], day: int, rng: RandomNumberGenerator) -> void:
	if agent.worked_today and rng.randf() < accident_chance:
		agent.stats.hp = maxf(1.0, agent.stats.hp - LifeRules.ACCIDENT_DAMAGE)

	# Yesterday's work still counts while breakfast is being shared out.
	var got: float = _eat(agent, day)
	agent.worked_today = false
	agent.travelled = false
	if agent.farmed_today:
		agent.stats.standing += SocialRules.STANDING_FARM_DAY
		agent.farmed_today = false
	var missed: float = 1.0 - got
	if missed > EPSILON:
		agent.stats.hunger += missed
	else:
		agent.stats.hunger = maxf(0.0, agent.stats.hunger - 1.0)

	_resent(agent, missed)

	if agent.stats.hunger >= LifeRules.STARVING:
		var place: String = _place_of(agent)
		if agent.apply_bite_or_damage(LifeRules.STARVE_DAMAGE, false, 0.0, rng, &"starved") == &"dead":
			_log_starvation(place, day)
	elif agent.stats.hunger < LifeRules.HUNGRY and agent.stats.hp < agent.stats.max_hp:
		var rate: float = LifeRules.HOSPITAL_HEAL_PER_DAY if _in_hospital(agent) else LifeRules.HEAL_PER_DAY
		agent.stats.hp = minf(agent.stats.max_hp, agent.stats.hp + rate)


## One ration: from the home pantry when at home, topped up from the pack. Returns how much was eaten.
func _eat(agent: Agent, day: int) -> float:
	var got: float = 0.0
	var household: Household = household_of(agent.home)
	if household != null and is_at_home(agent):
		var before: float = household.food
		got = minf(_ration(household, agent, day), household.food)
		household.served[agent.stats.agent_id] = got
		household.food -= got
		_note_if_emptied(household, before)
	agent.ate_day = day
	var from_pack: float = minf(1.0 - got, agent.stats.carried_food)
	agent.stats.carried_food -= from_pack
	got += from_pack
	eaten_food += got
	agent.meal = got
	return got


## Food eaten outside mealtimes, up to what today's meal was short of.
func eat_from_pack(agent: Agent) -> void:
	var bite: float = clampf(1.0 - agent.meal, 0.0, agent.stats.carried_food)
	agent.stats.carried_food -= bite
	eaten_food += bite
	agent.meal += bite
	agent.stats.hunger = maxf(0.0, agent.stats.hunger - bite)


## A full ration while there is enough; otherwise as the leader sees fit.
func _ration(household: Household, agent: Agent, day: int) -> float:
	var uneaten: Array[Agent] = []
	for resident: Agent in household.residents:
		if _is_living(resident) and (resident == agent or (resident.ate_day != day and is_at_home(resident))):
			uneaten.append(resident)
	return Leadership.ration_for(household, agent, uneaten)


## Hunger is held against whoever is in charge; a full belly is slowly forgiven.
func _resent(agent: Agent, missed: float) -> void:
	var household: Household = household_of(agent.home)
	if household == null or household.leader == null or household.leader == agent:
		return
	if agent.stats.hunger >= LifeRules.WEAK:
		Leadership.add_grievance(agent, SocialRules.GRIEVANCE_WEAK, &"hungry")
	elif agent.stats.hunger >= LifeRules.HUNGRY:
		Leadership.add_grievance(agent, SocialRules.GRIEVANCE_HUNGRY, &"hungry")
	elif missed <= EPSILON:
		Leadership.add_grievance(agent, SocialRules.GRIEVANCE_FED, &"")


func _work(agent: Agent, hours: float) -> void:
	var state: StringName = agent.stats.state_name
	if state != &"WORK_FARM" and state != &"REPAIR_DOOR":
		return
	var household: Household = household_of(agent.home)
	if household == null:
		return
	var effort: float = hours * (0.5 if agent.stats.hunger >= LifeRules.WEAK else 1.0)
	var building: BuildingZone = household.building
	if state == &"WORK_FARM":
		if building.building_type != BuildingZone.BuildingType.FARM:
			return
		household.food += effort * LifeRules.FARM_FOOD_PER_HOUR
		farmed_food += effort * LifeRules.FARM_FOOD_PER_HOUR
		agent.worked_today = true
		agent.farmed_today = true
		return

	if building.door_hp >= building.max_door_hp:
		return
	agent.worked_today = true
	var mended: float = minf(effort * LifeRules.REPAIR_PER_HOUR, building.max_door_hp - (household.repair_progress if building.is_breached() else building.door_hp))
	agent.stats.standing += SocialRules.STANDING_PER_REPAIR_HP * maxf(mended, 0.0)
	if building.is_breached():
		household.repair_progress += effort * LifeRules.REPAIR_PER_HOUR
		if household.repair_progress >= building.max_door_hp - EPSILON:
			town.repair_building_door(building)
			_log_repaired(building)
	else:
		building.door_hp = minf(building.max_door_hp, building.door_hp + effort * LifeRules.REPAIR_PER_HOUR)
		if building.door_hp >= building.max_door_hp:
			_log_repaired(building)


func _in_hospital(agent: Agent) -> bool:
	var building := agent.current_building as BuildingZone
	if building == null and is_at_home(agent):
		building = agent.home
	return building != null and building.building_type == BuildingZone.BuildingType.HOSPITAL


func _place_of(agent: Agent) -> String:
	if is_at_home(agent):
		return agent.home.building_name
	return town.nearest_place_name(agent.street_pos())


func _remove_resident(household: Household, agent: Agent, why: StringName) -> void:
	if agent in household.residents:
		household.departures[why] = int(household.departures.get(why, 0)) + 1
	household.residents.erase(agent)
	household.incoming.erase(agent.stats.agent_id)
	household.served.erase(agent.stats.agent_id)
	if household.leader == agent:
		household.leader = null
	if household.residents.is_empty():
		household.grudges.clear()
		household.favours.clear()


func _note_if_emptied(household: Household, food_before: float) -> void:
	if food_before > EPSILON and household.food <= EPSILON:
		logged.emit("empty|%d" % household.building.building_id, "%s的存糧見底了" % household.building.building_name)


## Deaths at one place on one day share a line.
func _log_starvation(place: String, day: int) -> void:
	var key: String = "starved|%s|%d" % [place, day]
	_starved_today[key] = int(_starved_today.get(key, 0)) + 1
	logged.emit(key, "%s有 %d 人餓死" % [place, _starved_today[key]])


func _log_repaired(building: BuildingZone) -> void:
	logged.emit("", "%s的大門修好了" % building.building_name)


func _on_door_repaired(building: BuildingZone) -> void:
	var household: Household = household_of(building)
	if household != null:
		household.repair_progress = 0.0


func _on_building_breached(building_id: int, _building_name: String, _cause: StringName) -> void:
	var household: Household = _households.get(building_id, null)
	if household != null:
		household.repair_progress = 0.0


func _get_sim_events() -> SimEventsBus:
	var main_loop: MainLoop = Engine.get_main_loop()
	if main_loop is SceneTree:
		return (main_loop as SceneTree).root.get_node_or_null(^"SimEvents") as SimEventsBus
	return null
