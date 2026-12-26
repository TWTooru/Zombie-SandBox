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


## Beds left for people who do not live here.
func guest_space() -> int:
	var guests: int = 0
	for occupant: Node2D in building.occupants:
		var agent := occupant as Agent
		if agent != null and is_instance_valid(agent) and agent.home != building:
			guests += 1
	return maxi(0, building.max_occupants - residents.size() - guests)
