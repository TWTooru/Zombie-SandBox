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
