class_name Household
extends RefCounted

## One building as a home: its pantry, who lives there, food already on the way, and door repairs.

var building: BuildingZone = null
var food: float = 0.0
var residents: Array[Agent] = []
## agent_id -> rations that resident has set out to bring home.
var incoming: Dictionary = {}
var repair_progress: float = 0.0
## What has been brought back to this home, in the same form as each resident's knowledge.
var known_empty: Dictionary = {}
var known_places: Dictionary = {}
var leader: Agent = null
## agent_id -> rations each resident was served from the pantry at today's meal.
var served: Dictionary = {}


func _init(zone: BuildingZone = null) -> void:
	building = zone


func incoming_total() -> float:
	var total: float = 0.0
	for amount: float in incoming.values():
		total += amount
	return total


## Days the household can eat, counting what is on the way; endless when nobody lives here.
func days_of_food() -> float:
	if residents.is_empty():
		return INF
	return (food + incoming_total()) / float(residents.size())


static func is_living(agent: Agent) -> bool:
	return is_instance_valid(agent) and agent.stats.role != AgentStats.Role.ZOMBIE \
		and not agent.stats.is_converting and agent.stats.hp > 0.0


## Inside the home, or close enough to its door to eat from the pantry.
static func is_home(agent: Agent) -> bool:
	if agent.home == null:
		return false
	return agent.home.world_rect.has_point(agent.position) \
		or agent.position.distance_to(agent.home.door_world_pos) <= LifeRules.NEAR_PX


## Who speaks for the household right now: the leader if home, else the most respected who is.
func acting_leader() -> Agent:
	if leader != null and is_instance_valid(leader) and is_living(leader) and leader.home == building and is_home(leader):
		return leader
	if residents.size() < 2:
		return null
	var best: Agent = null
	for resident: Agent in residents:
		if is_living(resident) and is_home(resident) and (best == null or resident.stats.standing > best.stats.standing):
			best = resident
	return best


## Beds left for people who do not live here.
func guest_space() -> int:
	var guests: int = 0
	for occupant: Node2D in building.occupants:
		var agent := occupant as Agent
		if agent != null and is_instance_valid(agent) and agent.home != building:
			guests += 1
	return maxi(0, building.max_occupants - residents.size() - guests)
