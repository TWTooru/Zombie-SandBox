class_name AgentStats
extends RefCounted

## Holds identity, personality traits, combat stats, and infection state for an Agent.

enum Role { CIVILIAN = 0, ARMED = 1, ZOMBIE = 2 }
enum Mutation { NORMAL = 0, RUNNER = 1, STALKER = 2, BRUTE = 3 }

const FIRST_NAMES: Array[String] = [
	"Alex", "Blake", "Casey", "Dana", "Elena", "Finley", "Grace", "Harper",
	"Iris", "Jude", "Kira", "Liam", "Maya", "Noah", "Owen", "Piper",
	"Quinn", "Riley", "Sam", "Tara", "Uri", "Vera", "Wren", "Zane",
]

const LAST_NAMES: Array[String] = [
	"Brooks", "Chen", "Diaz", "Evans", "Foster", "Grant", "Hayes", "Ivanov",
	"Jones", "Kim", "Lopez", "Miller", "Nolan", "Ortiz", "Patel", "Reed",
	"Silva", "Torres", "Vance", "Walsh",
]

var agent_id: int = 0
var display_name: String = ""
var role: int = Role.CIVILIAN
var mutation: int = Mutation.NORMAL

var fitness: float = 0.5
var nerve: float = 0.5
var skill: float = 0.5
var trust: float = 0.5

var hp: float = 100.0
var max_hp: float = 100.0
var ammo: int = 0
var max_ammo: int = 24
var kills: int = 0
var days_survived: int = 0
var state_name: StringName = &"IDLE_WANDER"

var is_infected: bool = false
var is_converting: bool = false
var conversion_hours_left: float = 0.0
var long_term_scale: float = 1.0
var hunger: float = 0.0
var carried_food: float = 0.0
var conscience: float = 0.5
## Respect earned in the home; the most respected resident is its leader.
var standing: float = 0.0
## Resentment of the current leader, and what caused most of it.
var grievance: float = 0.0
var grievance_reason: StringName = &""


## Initializes stats and clamped traits [0.2, 1.0] from an RNG for the given id and role.
func roll_from_rng(id: int, initial_role: int, rng: RandomNumberGenerator) -> void:
	agent_id = id
	role = initial_role
	mutation = Mutation.NORMAL
	is_infected = false
	is_converting = false
	conversion_hours_left = 0.0
	long_term_scale = 1.0
	hunger = 0.0
	carried_food = 0.0
	kills = 0
	days_survived = 0
	state_name = &"IDLE_WANDER"

	var r := rng if rng != null else RandomNumberGenerator.new()
	var first := FIRST_NAMES[r.randi_range(0, FIRST_NAMES.size() - 1)]
	var last := LAST_NAMES[r.randi_range(0, LAST_NAMES.size() - 1)]
	display_name = "%s %s" % [first, last]

	fitness = clampf(r.randf_range(0.2, 1.0), 0.2, 1.0)
	nerve = clampf(r.randf_range(0.2, 1.0), 0.2, 1.0)
	skill = clampf(r.randf_range(0.2, 1.0), 0.2, 1.0)
	trust = clampf(r.randf_range(0.2, 1.0), 0.2, 1.0)
	conscience = r.randf_range(0.2, 1.0)
	standing = SocialRules.STANDING_TRUST * trust + SocialRules.STANDING_NERVE * nerve + SocialRules.STANDING_SKILL * skill
	grievance = 0.0
	grievance_reason = &""

	max_ammo = 24
	if role == Role.ARMED:
		max_hp = 100.0
		hp = 100.0
		ammo = max_ammo
	elif role == Role.ZOMBIE:
		max_hp = 90.0
		hp = 90.0
		ammo = 0
	else:
		max_hp = 100.0
		hp = 100.0
		ammo = 0


## Applies a zombie mutation tier and stat scale multiplier, resetting HP to new max_hp.
func apply_mutation(new_mutation: int, stat_scale: float = 1.0) -> void:
	mutation = new_mutation
	long_term_scale = stat_scale
	match mutation:
		Mutation.BRUTE:
			max_hp = 315.0 * stat_scale
		Mutation.RUNNER, Mutation.STALKER:
			max_hp = 100.0 * stat_scale
		_:
			max_hp = 90.0 * stat_scale
	hp = max_hp


## Returns movement speed in world pixels per second.
func get_move_speed(is_night: bool, zombie_speed_mult: float) -> float:
	if role != Role.ZOMBIE:
		var pace: float = 38.0 + 20.0 * fitness
		if hunger >= LifeRules.WEAK or hp < LifeRules.WOUNDED_HP:
			pace *= LifeRules.SLOW_FACTOR
		return pace
	var speed: float = 28.0 * zombie_speed_mult * long_term_scale
	if mutation == Mutation.RUNNER:
		speed *= 1.6
	elif mutation == Mutation.BRUTE:
		speed *= 0.85
	if is_night:
		speed *= 1.1
	return speed


## Returns door damage per attack based on mutation and long-term scaling.
func get_door_damage() -> float:
	var dmg: float = 18.0 * long_term_scale
	if mutation == Mutation.BRUTE:
		dmg *= 2.5
	return dmg


## Returns hearing range multiplier (1.7 for STALKER, 1.0 otherwise).
func get_hearing_multiplier() -> float:
	if mutation == Mutation.STALKER:
		return 1.7
	return 1.0


## Returns sight radius in world pixels accounting for time of day and mutation.
func get_sight_radius(is_night: bool) -> float:
	if role != Role.ZOMBIE:
		return 150.0 * 0.85 if is_night else 150.0
	if mutation == Mutation.STALKER:
		return 122.4
	return 72.0
