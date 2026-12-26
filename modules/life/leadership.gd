class_name Leadership
extends RefCounted

## Everything a stronghold's leader decides, and how its people feel about it.

enum Policy { SHARE, WORKERS, CRONIES }


static func policy_of(leader: Agent) -> int:
	if leader == null or leader.stats.conscience >= SocialRules.SHARE_CONSCIENCE:
		return Policy.SHARE
	return Policy.WORKERS if leader.stats.conscience >= SocialRules.WORKERS_CONSCIENCE else Policy.CRONIES


## The most respected resident; nobody leads a household of one.
static func elect(household: Household) -> Agent:
	if household.residents.size() < 2:
		return null
	var best: Agent = null
	for resident: Agent in household.residents:
		if not Household.is_living(resident):
			continue
		if best == null or resident.stats.standing > best.stats.standing \
				or (resident.stats.standing == best.stats.standing and resident.stats.agent_id < best.stats.agent_id):
			best = resident
	return best


## What `agent` gets at this meal. `uneaten` are the residents at home who have not eaten today.
static func ration_for(household: Household, agent: Agent, uneaten: Array[Agent]) -> float:
	var share: float = _share_of(household, agent, uneaten)
	return share * 0.5 if agent.half_rations_until > agent.next_wake else share


static func _share_of(household: Household, agent: Agent, uneaten: Array[Agent]) -> float:
	var leader: Agent = household.acting_leader()
	var policy: int = policy_of(leader)
	var first: int = 0
	var favoured: bool = false
	for resident: Agent in uneaten:
		if _comes_first(resident, policy, leader):
			first += 1
			favoured = favoured or resident == agent
	if favoured:
		return minf(1.0, household.food / float(first))
	var others: int = maxi(uneaten.size() - first, 1)
	return minf(1.0, maxf(0.0, household.food - first) / float(others))


## Rations a household hands somebody who comes asking; 0 is a refusal.
static func aid_for(giver: Household, asker: Agent) -> float:
	var host: Agent = giver.host()
	if host == null or giver.grudge_against(asker) >= SocialRules.GRUDGE_BITTER:
		return 0.0
	var spare: float = giver.food - SocialRules.AID_KEEP_DAYS * giver.residents.size()
	var owes: bool = asker.home != null and float(giver.favours.get(asker.home.building_id, 0.0)) >= SocialRules.FAVOUR_OWED
	if host.stats.conscience < SocialRules.GIVE_CONSCIENCE and not owes:
		return 0.0
	return clampf(spare, 0.0, SocialRules.AID_MAX)


## Puts someone out of the house for good, with a small parcel if the leader has any heart.
static func exile(household: Household, agent: Agent, life: TownLife) -> void:
	var keeper: Agent = household.keeper()
	for resident: Agent in household.residents:
		if resident != agent and agent.stats.agent_id in resident.close_ids:
			add_grievance(resident, SocialRules.GRIEVANCE_EXILE, &"exile")
	if keeper != null and keeper.stats.conscience >= SocialRules.EXILE_NOTHING_CONSCIENCE:
		life.take_food(household, agent, SocialRules.EXILE_PARCEL)
	household.banned[agent.stats.agent_id] = true
	life.count(&"exile")
	_send_away(household, agent, life, &"exiled")
	life.logged.emit("", "%s把%s趕走了" % [household.building.building_name, agent.stats.display_name])


## What a household does with one of its own caught at the pantry: &"forgiven", &"half_rations" or &"exiled".
static func punish_thief(household: Household, thief: Agent, life: TownLife) -> StringName:
	var keeper: Agent = household.keeper()
	if thief == keeper:
		for resident: Agent in household.residents:
			if resident != thief and Household.is_living(resident) and Household.is_home(resident):
				add_grievance(resident, SocialRules.GRIEVANCE_LEADER_THEFT, &"unfair")
		return &"forgiven"
	var times: int = int(household.known_thieves.get(thief.stats.agent_id, 0)) + 1
	household.known_thieves[thief.stats.agent_id] = times
	var harsh: int = 2
	if keeper == null or keeper.stats.conscience >= SocialRules.FORGIVE_CONSCIENCE:
		harsh = 0
	elif keeper.stats.conscience >= SocialRules.HALF_RATION_CONSCIENCE:
		harsh = 1
	if times > 1:
		harsh += 1
	if harsh >= 2:
		exile(household, thief, life)
		return &"exiled"
	if harsh == 1:
		thief.half_rations_until = life.now + SocialRules.HALF_RATION_DAYS
		return &"half_rations"
	return &"forgiven"


## A hard leader short of food throws out the least respected resident who is not one of their own.
static func try_exile_for_food(household: Household, life: TownLife, day_float: float) -> Agent:
	var leader: Agent = household.acting_leader()
	if leader == null or leader.stats.conscience >= SocialRules.EXILE_CONSCIENCE \
			or day_float - household.exiled_day < SocialRules.EXILE_EVERY_DAYS - TownLife.EPSILON \
			or household.food / float(household.residents.size()) >= SocialRules.EXILE_BELOW_DAYS:
		return null
	var least: Agent = null
	for resident: Agent in household.residents:
		if resident == leader or not Household.is_living(resident) or not Household.is_home(resident) \
				or resident.stats.agent_id in leader.close_ids:
			continue
		if least == null or resident.stats.standing < least.stats.standing:
			least = resident
	if least == null:
		return null
	household.exiled_day = day_float
	exile(household, least, life)
	return least


## One bold, fed-up resident may stand against the leader. Returns &"", &"won" or &"lost".
static func try_overthrow(household: Household, life: TownLife, day_float: float, rng: RandomNumberGenerator) -> StringName:
	var leader: Agent = household.leader
	if household.residents.size() < SocialRules.OVERTHROW_MIN_RESIDENTS or leader == null or not is_instance_valid(leader) \
			or not Household.is_living(leader) or not Household.is_home(leader) \
			or day_float - household.overthrow_day < SocialRules.OVERTHROW_EVERY_DAYS - TownLife.EPSILON:
		return &""

	var voters: Array[Agent] = []
	var supporters: Array[Agent] = []
	var ringleader: Agent = null
	for resident: Agent in household.residents:
		if resident == leader or not Household.is_living(resident) or not Household.is_home(resident):
			continue
		voters.append(resident)
		if resident.stats.grievance >= SocialRules.SUPPORT_GRIEVANCE:
			supporters.append(resident)
		if ringleader == null and resident.stats.grievance >= SocialRules.OVERTHROW_GRIEVANCE \
				and resident.stats.nerve >= SocialRules.OVERTHROW_NERVE \
				and rng.randf() < resident.stats.nerve * SocialRules.OVERTHROW_CHANCE:
			ringleader = resident
	if ringleader == null:
		return &""

	household.overthrow_day = day_float
	life.count(&"rising")
	var won: bool = supporters.size() * 2 > voters.size()
	var loyal: Array[Agent] = [leader]
	for resident: Agent in voters:
		if not resident in supporters:
			loyal.append(resident)
	var losers: Array[Agent] = loyal if won else supporters
	var captain: Agent = leader if won else ringleader
	if captain.stats.nerve >= SocialRules.STAND_NERVE:
		_scuffle(household, losers, supporters if won else loyal, life, rng)

	var name: String = household.building.building_name
	if won:
		var heir: Agent = null
		for resident: Agent in supporters:
			if Household.is_living(resident) and (heir == null or resident.stats.standing > heir.stats.standing):
				heir = resident
		if heir == null:
			return &"lost"
		life.count(&"overthrow")
		household.leader = heir
		for resident: Agent in household.residents:
			clear_grievance(resident)
		life.logged.emit("", "%s的住戶推翻了%s，改由%s當頭目" % [name, leader.stats.display_name, heir.stats.display_name])
		if Household.is_living(leader) and heir.stats.conscience < SocialRules.DECENT_CONSCIENCE:
			exile(household, leader, life)
		return &"won"

	life.logged.emit("", "%s的%s想拉下頭目，沒有成功" % [name, ringleader.stats.display_name])
	if not Household.is_living(ringleader):
		return &"lost"
	if leader.stats.conscience < SocialRules.DECENT_CONSCIENCE:
		exile(household, ringleader, life)
		return &"lost"
	var followers: Array[Agent] = []
	for resident: Agent in supporters:
		if resident != ringleader and Household.is_living(resident):
			followers.append(resident)
	followers.sort_custom(func(a: Agent, b: Agent) -> bool: return a.stats.grievance > b.stats.grievance)
	followers = followers.slice(0, SocialRules.FOLLOWERS_MAX)
	followers.push_front(ringleader)
	for resident: Agent in followers:
		_send_away(household, resident, life, &"grievance")
	life.logged.emit("", "%s帶著 %d 人離開了%s" % [ringleader.stats.display_name, followers.size() - 1, name])
	return &"lost"


static func _scuffle(household: Household, one: Array[Agent], other: Array[Agent], life: TownLife, rng: RandomNumberGenerator) -> void:
	var sizes: Array[int] = [one.size(), other.size()]
	var dead: int = 0
	for _i in range(SocialRules.OVERTHROW_ROUNDS):
		var result: Dictionary = Clash.fight_round(one, other, rng)
		dead += result["killed"].size()
		for shot: Dictionary in result["shots"]:
			life.shot_fired.emit(shot["from"], shot["to"])
		if Clash.is_beaten(one, sizes[0]) or Clash.is_beaten(other, sizes[1]):
			break
	if dead > 0:
		life.logged.emit("", "%s的人自己打了起來，死了 %d 人" % [household.building.building_name, dead])


static func _send_away(household: Household, agent: Agent, life: TownLife, why: StringName) -> void:
	life.raid_board.forget(agent)
	if agent.current_building == household.building:
		household.building.leave(agent)
		agent.current_building = null
	agent.refused[household.building.building_id] = life.now
	life.leave_home(agent, why)
	agent.left_because = why
	agent.task = -1
	agent.task_target = null
	agent.hauling = false
	agent.lodging = null
	agent.reasons = PackedStringArray()


static func add_grievance(agent: Agent, amount: float, reason: StringName) -> void:
	var stats: AgentStats = agent.stats
	if amount > 0.0:
		amount *= SocialRules.GRIEVANCE_TRUST_BASE - stats.trust
		agent.grievances[reason] = float(agent.grievances.get(reason, 0.0)) + amount
	stats.grievance = clampf(stats.grievance + amount, 0.0, SocialRules.GRIEVANCE_MAX)
	if stats.grievance <= 0.0:
		clear_grievance(agent)
		return
	var worst: float = 0.0
	for key: StringName in agent.grievances:
		if agent.grievances[key] > worst:
			worst = agent.grievances[key]
			stats.grievance_reason = key


static func clear_grievance(agent: Agent) -> void:
	agent.stats.grievance = 0.0
	agent.stats.grievance_reason = &""
	agent.grievances.clear()


static func _comes_first(resident: Agent, policy: int, leader: Agent) -> bool:
	match policy:
		Policy.WORKERS:
			return resident.worked_today or resident.travelled
		Policy.CRONIES:
			return resident == leader or resident.stats.agent_id in leader.close_ids
	return false
