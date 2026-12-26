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
## building_id -> how bitter this household is about that one, and how much it owes it.
var grudges: Dictionary = {}
var favours: Dictionary = {}
## agent_id -> true for people thrown out; agent_id -> times caught stealing here.
var banned: Dictionary = {}
var known_thieves: Dictionary = {}
## building_id -> {food, people, day}: what residents have seen elsewhere.
var seen: Dictionary = {}
## When food was last carried in through this door.
var delivered_at: float = -1.0
var exiled_day: float = -INF
var overthrow_day: float = -INF
var last_raid_day: float = -INF
## Residents at the first morning, and why those who left did: reason -> count.
var opening: int = 0
var departures: Dictionary = {}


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


## Inside the home on any floor, or close enough to its door to eat from the pantry.
static func is_home(agent: Agent) -> bool:
	if agent.home == null:
		return false
	return agent.home.contains(agent.position) \
		or agent.street_pos().distance_to(agent.home.door_world_pos) <= LifeRules.NEAR_PX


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


## For the whole-game record: a sizeable household that lasted (&"stood"), one brought down
## from within (&"collapsed"), or neither (&"").
func outcome() -> StringName:
	if opening < SocialRules.STRONGHOLD_OPENING:
		return &""
	var living: int = 0
	for resident: Agent in residents:
		if is_living(resident):
			living += 1
	if living >= 2:
		return &"stood"
	if living > 0:
		return &""
	var lost: int = 0
	var strife: int = 0
	for why: StringName in departures:
		lost += departures[why]
		if why == &"exiled" or why == &"grievance" or why == &"killed_by_people":
			strife += departures[why]
	return &"collapsed" if lost > 0 and strife * 2 >= lost else &""


## Whose rules the household lives by, home or not.
func keeper() -> Agent:
	if leader != null and is_instance_valid(leader) and is_living(leader) and leader.home == building:
		return leader
	if residents.size() == 1:
		return residents[0]
	return Leadership.elect(self)


## Who is there to answer the door, or null.
func host() -> Agent:
	if residents.size() == 1:
		return residents[0] if is_home(residents[0]) else null
	return acting_leader()


func grudge_against(agent: Agent) -> float:
	var from: int = agent.home.building_id if agent.home != null else agent.last_home_id
	return float(grudges.get(from, 0.0))


func add_grudge(building_id: int, amount: float) -> void:
	grudges[building_id] = minf(SocialRules.GRUDGE_MAX, float(grudges.get(building_id, 0.0)) + amount)


func add_favour(building_id: int, amount: float) -> void:
	favours[building_id] = minf(SocialRules.GRUDGE_MAX, float(favours.get(building_id, 0.0)) + amount)


## Rations somebody here believes are stored there; 0 once the news is stale.
func believed_food(building_id: int, day_float: float) -> float:
	var sighting: Dictionary = seen.get(building_id, {})
	if sighting.is_empty() or day_float - float(sighting["day"]) > LifeRules.FORGET_DAYS:
		return 0.0
	return sighting["food"]


## Beds left for people who do not live here.
func guest_space() -> int:
	var guests: int = 0
	for occupant: Node2D in building.occupants:
		var agent := occupant as Agent
		if agent != null and is_instance_valid(agent) and agent.home != building:
			guests += 1
	return maxi(0, building.max_occupants - residents.size() - guests)
