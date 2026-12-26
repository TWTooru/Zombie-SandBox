class_name TownCustoms
extends RefCounted

## Who may take whose food and who gets to move in.


## Rations `agent` may carry away from this household.
static func takeable(household: Household, agent: Agent) -> float:
	var building: BuildingZone = household.building
	if (agent != null and agent.home == building) or household.residents.is_empty():
		return household.food
	if building.building_type == BuildingZone.BuildingType.SUPERMARKET or building.building_type == BuildingZone.BuildingType.FARM:
		return maxf(0.0, household.food - LifeRules.RESERVE_PER_RESIDENT * household.residents.size())
	return 0.0


static func accepts_newcomer(household: Household, _agent: Agent) -> bool:
	var residents: int = household.residents.size()
	if residents >= household.building.max_occupants:
		return false
	if residents == 0 or household.building.building_type == BuildingZone.BuildingType.FARM:
		return true
	return household.food / float(residents + 1) >= LifeRules.RESERVE_PER_RESIDENT
