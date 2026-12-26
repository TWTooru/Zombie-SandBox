class_name TownCustoms
extends RefCounted

## Who may take whose food and who gets to move in.


## Rations `agent` may carry away from this household.
static func takeable(household: Household, agent: Agent) -> float:
	var building: BuildingZone = household.building
	if (agent != null and agent.home == building) or household.residents.is_empty():
		return household.food
	if building.building_type != BuildingZone.BuildingType.SUPERMARKET and building.building_type != BuildingZone.BuildingType.FARM:
		return 0.0
	if agent != null and household.grudge_against(agent) >= SocialRules.GRUDGE_BITTER:
		return 0.0
	var keeper: Agent = household.keeper()
	# Everyone who lives here has been bitten and is turning: nobody is left to keep anything back.
	if keeper == null:
		return household.food
	var keep: float = SocialRules.KEEP_GENEROUS if keeper.stats.conscience >= SocialRules.GIVE_CONSCIENCE else SocialRules.KEEP_STINGY
	return maxf(0.0, household.food - keep * household.residents.size())


static func accepts_newcomer(household: Household, agent: Agent) -> bool:
	var residents: int = household.residents.size()
	if residents >= household.building.max_occupants:
		return false
	if residents == 0:
		return true
	var host: Agent = household.host()
	if host == null or household.grudge_against(agent) >= SocialRules.GRUDGE_BITTER or household.banned.has(agent.stats.agent_id):
		return false
	var conscience: float = host.stats.conscience
	if household.known_thieves.has(agent.stats.agent_id) and conscience < SocialRules.THIEF_FORGIVING_CONSCIENCE:
		return false
	if household.building.building_type == BuildingZone.BuildingType.FARM:
		return conscience >= SocialRules.FARM_PICKY_CONSCIENCE or agent.stats.fitness >= SocialRules.FARM_PICKY_FITNESS
	var needed: float = SocialRules.ADMIT_DAYS_HARD
	if conscience >= SocialRules.SHARE_CONSCIENCE:
		needed = SocialRules.ADMIT_DAYS_KIND
	elif conscience >= SocialRules.WORKERS_CONSCIENCE:
		needed = SocialRules.ADMIT_DAYS_FAIR
	return household.food / float(residents + 1) >= needed
