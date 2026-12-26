class_name RaidBoard
extends RefCounted

## Raids from the first call to the walk home: who is robbed, who goes, the meeting at the door,
## the fight or the handover, and what each side remembers.

enum Phase { GOING, WAITING, FIGHTING, RETURNING }


class Raid:
	var home: BuildingZone = null
	var target: BuildingZone = null
	var party: Array[Agent] = []
	## Those facing the party while a fight is on.
	var defenders: Array[Agent] = []
	var captain: Agent = null
	var phase: int = Phase.GOING
	var loot: float = 0.0
	var rounds: int = 0
	var called: float = 0.0
	var waiting_since: float = 0.0
	var next_round: float = 0.0
	var starting: Array[int] = [0, 0]
	var killed: int = 0
	var hurt: Dictionary = {}


var raids: Array[Raid] = []
## How many raids have ever set out, how many reached the other door, and how many of those cost a life.
var started: int = 0
var confronted: int = 0
var deadly: int = 0

var _life_ref: WeakRef = null


func _init(life: TownLife = null) -> void:
	_life_ref = weakref(life)


func reset() -> void:
	raids.clear()
	started = 0
	confronted = 0
	deadly = 0


## The building this household's leader decides to rob this morning, or null.
func considers(household: Household, day_float: float) -> BuildingZone:
	var life: TownLife = _life()
	var leader: Agent = household.acting_leader()
	var heads: int = household.residents.size()
	if leader == null or household.food / float(heads) >= SocialRules.RAID_BELOW_DAYS \
			or day_float - household.last_raid_day < SocialRules.RAID_EVERY_DAYS:
		return null

	var hunger: float = 0.0
	for resident: Agent in household.residents:
		hunger += resident.stats.hunger
	var urge: float = SocialRules.RAID_URGE_LACK * (1.0 - household.food / float(heads) / SocialRules.RAID_BELOW_DAYS) \
		+ SocialRules.RAID_URGE_HUNGER * (hunger / float(heads)) / LifeRules.WEAK \
		- (leader.stats.conscience - SocialRules.STEAL_CONSCIENCE_FLOOR)

	var willing: int = 0
	for resident: Agent in household.residents:
		if Household.is_home(resident) and will_join(resident):
			willing += 1
	willing = mini(willing, SocialRules.RAID_PARTY_MAX)

	var best: BuildingZone = null
	var best_value: float = -INF
	for building: BuildingZone in life.town.buildings:
		if building == household.building:
			continue
		var grudge: float = float(household.grudges.get(building.building_id, 0.0))
		if leader.stats.conscience >= SocialRules.RAID_CONSCIENCE and grudge < SocialRules.RAID_HATRED:
			continue
		if urge + grudge * SocialRules.RAID_URGE_GRUDGE <= 0.0:
			continue
		var known: Dictionary = _known(household, building, day_float)
		if known.is_empty() or float(known["food"]) < SocialRules.RAID_WORTH_FOOD or int(known["people"]) < 2 \
				or float(known["people"]) > SocialRules.RAID_ODDS * heads:
			continue
		var far: float = LifePlanner.trip_days(household.building.door_world_pos, building.door_world_pos, leader.stats)
		if far > SocialRules.RAID_TRIP_DAYS:
			continue
		var value: float = minf(LifeRules.CARRY_MAX * willing, float(known["food"])) \
			+ SocialRules.RAID_GRUDGE_WEIGHT * grudge - SocialRules.RAID_DISTANCE_WEIGHT * far
		if value > best_value:
			best_value = value
			best = building
	return best


## Each person answers for themself.
func will_join(agent: Agent) -> bool:
	var stats: AgentStats = agent.stats
	if stats.hp < SocialRules.RAIDER_HP or stats.hunger >= SocialRules.RAIDER_HUNGER_LIMIT or stats.nerve < SocialRules.RAIDER_NERVE:
		return false
	if stats.conscience >= SocialRules.REFUSE_CONSCIENCE:
		return false
	return stats.conscience < SocialRules.RELUCTANT_CONSCIENCE or stats.hunger >= LifeRules.WEAK


## Calls a party together; null, with nobody changed, when fewer than three will go.
func muster(household: Household, target: BuildingZone, day_float: float) -> Raid:
	var life: TownLife = _life()
	var leader: Agent = household.acting_leader()
	if leader == null:
		return null
	var volunteers: Array[Agent] = []
	for resident: Agent in household.residents:
		if resident != leader and Household.is_living(resident) and Household.is_home(resident) and resident.raid == null and will_join(resident):
			volunteers.append(resident)
	volunteers.sort_custom(_bolder)

	# The leader has already decided; only their body and nerve can keep them home.
	var leads: bool = leader.stats.nerve >= SocialRules.CAPTAIN_NERVE and leader.stats.hp >= SocialRules.RAIDER_HP \
		and leader.stats.hunger < SocialRules.RAIDER_HUNGER_LIMIT and leader.raid == null
	if leads:
		volunteers.push_front(leader)
	var party: Array[Agent] = volunteers.slice(0, SocialRules.RAID_PARTY_MAX)
	if party.size() < SocialRules.RAID_PARTY_MIN:
		return null

	var raid := Raid.new()
	raid.home = household.building
	raid.target = target
	raid.party = party
	raid.captain = party[0]
	raid.called = day_float
	household.last_raid_day = day_float
	raids.append(raid)
	started += 1
	for member: Agent in party:
		var home: Household = life.household_of(member.home)
		home.incoming.erase(member.stats.agent_id)
		member.raid = raid
		member.task = LifePlanner.Task.RAID
		member.task_target = target
		member.hauling = false
		member.reasons = _why(household, member, leader, target)
	for resident: Agent in household.residents:
		if resident != leader and resident.stats.conscience >= SocialRules.UPRIGHT_CONSCIENCE:
			Leadership.add_grievance(resident, SocialRules.GRIEVANCE_RAID, &"raid")
	return raid


## The leader goes for what moved them; the others because they were asked and were willing.
func _why(household: Household, member: Agent, leader: Agent, target: BuildingZone) -> PackedStringArray:
	var heads: float = household.residents.size()
	var hunger: float = 0.0
	for resident: Agent in household.residents:
		hunger += resident.stats.hunger
	var facts: Dictionary = LifePlanner.facts(member, _life())
	facts["enemy"] = target.building_name
	var terms: Dictionary = {"low_conscience": SocialRules.RAID_CONSCIENCE - member.stats.conscience}
	if member == leader:
		terms["lack"] = SocialRules.RAID_URGE_LACK * maxf(0.0, 1.0 - household.food / heads / SocialRules.RAID_BELOW_DAYS)
		terms["household_hunger" if member.stats.hunger < 1.0 and hunger / heads >= LifeRules.HUNGRY else "hunger"] = \
			SocialRules.RAID_URGE_HUNGER * hunger / heads / LifeRules.WEAK
		terms["grudge"] = float(household.grudges.get(target.building_id, 0.0)) * SocialRules.RAID_URGE_GRUDGE
	else:
		# Being asked outweighs the rest.
		terms["called"] = 1.0
		terms["hunger"] = SocialRules.RAID_URGE_HUNGER * member.stats.hunger / LifeRules.WEAK
	return Reasons.explain(terms, facts)


## What the household's side of the fight is worth, helped by a door that still holds.
func defence(target: Household) -> float:
	var strength: float = Clash.power(_at_home(target))
	return strength if target.building.is_breached() else strength * SocialRules.DEFENCE_DOOR


func tick(day_float: float, rng: RandomNumberGenerator) -> void:
	for raid: Raid in raids.duplicate():
		for member: Agent in raid.party.duplicate():
			if not Household.is_living(member):
				forget(member)
		match raid.phase:
			Phase.GOING, Phase.WAITING:
				_gather(raid, day_float)
			Phase.FIGHTING:
				_fight(raid, day_float, rng)
		if raid.party.is_empty():
			_stand_down(raid)
			raids.erase(raid)


## Sends everybody back; the raid is over once they are home.
func disband(raid: Raid) -> void:
	_stand_down(raid)
	raid.phase = Phase.RETURNING


## Drops someone who died, turned, was thrown out, or got home.
func forget(agent: Agent) -> void:
	var raid: Raid = agent.raid
	if raid == null:
		return
	agent.raid = null
	raid.defenders.erase(agent)
	if agent in raid.party:
		raid.party.erase(agent)
		if raid.phase == Phase.FIGHTING:
			# The fight goes on under whoever is left.
			if raid.party.is_empty():
				_break_off(raid)
			elif agent == raid.captain:
				raid.captain = raid.party[0]
		elif agent == raid.captain and raid.phase != Phase.RETURNING:
			disband(raid)


func _gather(raid: Raid, day_float: float) -> void:
	var rally: Vector2 = _life().town.nav_grid.tile_to_world(raid.target.get_outside_door_tile())
	var arrived: Array[Agent] = []
	for member: Agent in raid.party:
		if member.current_building == null and member.position.distance_to(rally) <= SocialRules.RALLY_PX:
			arrived.append(member)
	if raid.phase == Phase.GOING:
		if arrived.is_empty():
			if day_float - raid.called > SocialRules.RALLY_GIVE_UP_DAYS:
				disband(raid)
			return
		raid.phase = Phase.WAITING
		raid.waiting_since = day_float
	if arrived.size() < raid.party.size() and day_float - raid.waiting_since < SocialRules.RALLY_WAIT_HOURS / 24.0:
		return
	if arrived.size() < SocialRules.RAID_PARTY_MIN:
		disband(raid)
		return
	_confront(raid, arrived, day_float)


## At the door: help themselves, be handed half, or fight for it.
func _confront(raid: Raid, arrived: Array[Agent], day_float: float) -> void:
	var life: TownLife = _life()
	var target: Household = life.household_of(raid.target)
	confronted += 1
	for member: Agent in arrived:
		member.seen[raid.target.building_id] = {"food": target.food, "people": target.residents.size(), "day": day_float}
	var defenders: Array[Agent] = _at_home(target)
	if defenders.is_empty():
		_plunder(raid, arrived, 1.0 if target.residents.is_empty() else SocialRules.LOOT_SHARE)
		return
	var leader: Agent = target.acting_leader() if target.residents.size() > 1 else target.residents[0]
	if Clash.power(arrived) >= SocialRules.SURRENDER_ODDS * defence(target) \
			and (leader == null or leader.stats.nerve < SocialRules.SURRENDER_NERVE):
		_plunder(raid, arrived, SocialRules.SURRENDER_SHARE)
		return

	# Whoever is at the door leads them; a leader still on the road would break the party up.
	if not raid.captain in arrived:
		raid.captain = arrived[0]
	raid.phase = Phase.FIGHTING
	raid.defenders = defenders
	raid.starting = [arrived.size(), defenders.size()]
	raid.rounds = 0
	raid.next_round = day_float + 1.0 / 24.0
	# Latecomers go home; only those at the door fight.
	for member: Agent in raid.party.duplicate():
		if not member in arrived:
			forget(member)
			member.task = -1
			member.task_target = null
	for fighter: Agent in arrived + defenders:
		fighter.raid = raid
		fighter.stats.state_name = &"FIGHT"
		fighter.path = PackedVector2Array()
		fighter.path_index = 0
	# Those upstairs come down to just inside the door; the first round is an hour off.
	var town: TownMap = _life().town
	for defender: Agent in defenders:
		if defender.floor_index > 0:
			defender.path = town.find_path(defender.position, raid.target.get_inside_door_world_pos(), false)


func _fight(raid: Raid, day_float: float, rng: RandomNumberGenerator) -> void:
	var life: TownLife = _life()
	for fighter: Agent in raid.party + raid.defenders:
		# Anyone who has stopped fighting has seen something worse.
		if Household.is_living(fighter) and fighter.stats.state_name != &"FIGHT":
			_break_off(raid)
			return
	if day_float < raid.next_round - TownLife.EPSILON:
		return
	raid.next_round += 1.0 / 24.0
	raid.rounds += 1
	var result: Dictionary = Clash.fight_round(raid.party, raid.defenders, rng)
	for shot: Dictionary in result["shots"]:
		life.shot_fired.emit(shot["from"], shot["to"])
	for target: Agent in result["hurt"]:
		raid.hurt[target.stats.agent_id] = true
	if raid.killed == 0 and not result["killed"].is_empty():
		deadly += 1
	raid.killed += result["killed"].size()

	var target: Household = life.household_of(raid.target)
	if Clash.is_beaten(raid.defenders, raid.starting[1]):
		_plunder(raid, raid.party, SocialRules.LOOT_SHARE)
	elif Clash.is_beaten(raid.party, raid.starting[0]) or raid.rounds >= SocialRules.RAID_ROUNDS:
		target.add_grudge(raid.home.building_id, SocialRules.GRUDGE_REPELLED)
		_log(raid, "%s想搶%s，被打退了" % [raid.home.building_name, raid.target.building_name])
		disband(raid)


## Loads up as much as the share and their backs allow, then heads home.
func _plunder(raid: Raid, takers: Array[Agent], share: float) -> void:
	var life: TownLife = _life()
	var target: Household = life.household_of(raid.target)
	var remaining: float = target.food * share
	var taken: float = 0.0
	for member: Agent in takers:
		if not Household.is_living(member):
			continue
		var room: float = maxf(0.0, LifeRules.CARRY_MAX - member.stats.carried_food)
		var got: float = life.take_food(target, member, minf(room, remaining))
		remaining -= got
		taken += got
		member.seen[raid.target.building_id] = {"food": target.food, "people": target.residents.size(), "day": life.now}
	raid.loot = taken
	if taken > 0.0:
		if not target.residents.is_empty():
			target.add_grudge(raid.home.building_id, SocialRules.GRUDGE_ROBBED)
		_log(raid, "%s搶了%s，搶走 %d 份糧" % [raid.home.building_name, raid.target.building_name, int(taken)])
	else:
		# Coming to blows is not forgotten just because the shelves were bare.
		if raid.phase == Phase.FIGHTING and not target.residents.is_empty():
			target.add_grudge(raid.home.building_id, SocialRules.GRUDGE_REPELLED)
		_log(raid, "%s到了%s，什麼也沒搶到" % [raid.home.building_name, raid.target.building_name])
	disband(raid)


## A fight that ends with no winner.
func _break_off(raid: Raid) -> void:
	_log(raid, "%s和%s打到一半就散了" % [raid.home.building_name, raid.target.building_name])
	disband(raid)


func _log(raid: Raid, text: String) -> void:
	var cost: String = ""
	if raid.killed > 0 or not raid.hurt.is_empty():
		cost = "，死 %d 傷 %d" % [raid.killed, maxi(raid.hurt.size() - raid.killed, 0)]
	_life().logged.emit("", text + cost)


## Releases the defenders and stops anyone still squaring off.
func _stand_down(raid: Raid) -> void:
	for defender: Agent in raid.defenders:
		if is_instance_valid(defender):
			defender.raid = null
			if defender.stats.state_name == &"FIGHT":
				defender.stats.state_name = &"IDLE_WANDER"
	raid.defenders = []
	for member: Agent in raid.party:
		if is_instance_valid(member) and member.stats.state_name == &"FIGHT":
			member.stats.state_name = &"IDLE_WANDER"


## Residents at home and able to stand up for the house; guests stay out of it.
func _at_home(household: Household) -> Array[Agent]:
	var there: Array[Agent] = []
	for resident: Agent in household.residents:
		if Household.is_living(resident) and Household.is_home(resident) and resident.raid == null or \
				(Household.is_living(resident) and resident.raid != null and resident in resident.raid.defenders):
			there.append(resident)
	return there


## What the household believes is stored there. Everyone knows the market and the farm have food.
func _known(household: Household, building: BuildingZone, day_float: float) -> Dictionary:
	var sighting: Dictionary = household.seen.get(building.building_id, {})
	if not sighting.is_empty() and day_float - float(sighting["day"]) <= LifeRules.FORGET_DAYS:
		return sighting
	if building.building_type == BuildingZone.BuildingType.SUPERMARKET:
		return {"food": LifeRules.MARKET_FOOD, "people": building.max_occupants / 2}
	if building.building_type == BuildingZone.BuildingType.FARM:
		return {"food": LifeRules.FARM_FOOD, "people": building.max_occupants / 2}
	return {}


func _bolder(a: Agent, b: Agent) -> bool:
	if a.stats.nerve == b.stats.nerve:
		return a.stats.agent_id < b.stats.agent_id
	return a.stats.nerve > b.stats.nerve


func _life() -> TownLife:
	return _life_ref.get_ref() as TownLife
