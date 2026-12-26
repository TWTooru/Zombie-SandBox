class_name Agent
extends Node2D

## Simulation agent entity combining AgentStats, AgentVisual, pathing state, and damage/conversion lifecycle.

const DEFAULT_CONVERSION_HOURS: float = 1.5

var stats: AgentStats = AgentStats.new()
var visual: AgentVisual = null
var path: PackedVector2Array = PackedVector2Array()
var path_index: int = 0
## The floor they are on, and how far that floor's room is from their building in the street plan.
var floor_index: int = 0
var floor_offset: Vector2 = Vector2.ZERO
## Seconds still to go on a flight of stairs, and where it comes out.
var climb_left: float = 0.0
var climb_to: Vector2 = Vector2.ZERO
## Whom a zombie last saw, and how many seconds ago.
var prey: Agent = null
var prey_lost: float = 0.0
## Seconds left of standing there in shock.
var frozen_for: float = 0.0
var current_building: RefCounted = null
var target_building: BuildingZone = null
var target_drop: SupplyDrop = null
var home: BuildingZone = null
## Day float of the next wake-up; 0 until everyday life first sees this agent.
var next_wake: float = 0.0
var ate_day: int = -1
var worked_today: bool = false
var farmed_today: bool = false
var travelled: bool = false
## Up to three people this one would stand by.
var close_ids: Array[int] = []
var last_home_id: int = -1
var home_since_day: float = 0.0
## Grievance reason -> how much of it that reason has caused.
var grievances: Dictionary = {}
## building_id -> {food, people, day}: what they have seen with their own eyes or been told at home.
var seen: Dictionary = {}
## Why they no longer live where they did: &"grievance", &"exiled", &"killed_by_people" or &"".
var left_because: StringName = &""
## Rations eaten at the last meal; the night they last went thieving; on short rations until when.
var meal: float = 0.0
var stolen_day: int = -1
var half_rations_until: float = 0.0
## The raid this one is part of, on either side; null otherwise. (RaidBoard.Raid)
var raid: RefCounted = null
## Why they are doing what they are doing, strongest first.
var reasons: PackedStringArray = PackedStringArray()
## The errand in hand (LifePlanner.Task, -1 for none) and where it leads.
var task: int = -1
var task_target: BuildingZone = null
## What this survivor knows: building_id -> day found empty, day turned away, and whether it looked vacant.
var known_empty: Dictionary = {}
var refused: Dictionary = {}
var known_places: Dictionary = {}
var decided_day: int = -1
## Fetching: true on the way back.
var hauling: bool = false
var lodging: BuildingZone = null
var life_spot: Vector2 = Vector2.ZERO
var attack_cooldown: float = 0.0
var reload_accum: float = 0.0
var cached_goal_tile: Vector2i = Vector2i(-1, -1)
var cached_goal_state: StringName = &""


func _init() -> void:
	stats = AgentStats.new()
	visual = AgentVisual.new()
	visual.name = "Visual"
	add_child(visual)


## Initializes agent stats and refreshes pixel-art visual appearance.
func setup(id: int, initial_role: int, rng: RandomNumberGenerator) -> void:
	stats.roll_from_rng(id, initial_role, rng)
	path = PackedVector2Array()
	path_index = 0
	floor_index = 0
	floor_offset = Vector2.ZERO
	climb_left = 0.0
	climb_to = Vector2.ZERO
	prey = null
	prey_lost = 0.0
	frozen_for = 0.0
	current_building = null
	target_building = null
	target_drop = null
	home = null
	next_wake = 0.0
	ate_day = -1
	worked_today = false
	farmed_today = false
	travelled = false
	close_ids = []
	last_home_id = -1
	home_since_day = 0.0
	grievances = {}
	seen = {}
	left_because = &""
	meal = 0.0
	stolen_day = -1
	half_rations_until = 0.0
	raid = null
	reasons = PackedStringArray()
	task = -1
	task_target = null
	known_empty = {}
	refused = {}
	known_places = {}
	decided_day = -1
	hauling = false
	lodging = null
	life_spot = Vector2.ZERO
	attack_cooldown = 0.0
	reload_accum = 0.0
	cached_goal_tile = Vector2i(-1, -1)
	cached_goal_state = &""
	if visual != null:
		visual.refresh_appearance(stats)


## Where they are in the street plan, whichever floor they are on: what distances across town are measured from.
func street_pos() -> Vector2:
	return position - floor_offset


## On the stairs: deciding nothing and going nowhere until they come out the other end.
func is_climbing() -> bool:
	return climb_left > 0.0


## Hands the survivor a loaded weapon; a civilian becomes an armed survivor.
func arm() -> void:
	if stats.role == AgentStats.Role.ZOMBIE:
		return
	stats.role = AgentStats.Role.ARMED
	stats.ammo = stats.max_ammo
	if visual != null:
		visual.refresh_appearance(stats)


## Kills outright: any infection ends with the body, so nothing rises.
func smite() -> void:
	if stats.hp <= 0.0 and not stats.is_converting:
		return
	stats.is_infected = false
	stats.is_converting = false
	stats.conversion_hours_left = 0.0
	stats.hp = 0.0
	climb_left = 0.0
	_emit_agent_died(&"lightning")


## Applies damage and optional zombie infection roll; returns &"alive", &"converting", or &"dead".
func apply_bite_or_damage(damage: float, from_zombie: bool, infection_chance: float, rng: RandomNumberGenerator, cause: StringName = &"killed") -> StringName:
	if stats.is_converting:
		return &"converting"

	stats.hp = maxf(stats.hp - maxf(damage, 0.0), 0.0)
	if visual != null:
		visual.flash_hit()

	if from_zombie and stats.role != AgentStats.Role.ZOMBIE and not stats.is_infected:
		var roll: float = rng.randf() if rng != null else 0.0
		if roll < clampf(infection_chance, 0.0, 1.0):
			stats.is_infected = true
			stats.conversion_hours_left = DEFAULT_CONVERSION_HOURS
			_emit_agent_infected()

	if stats.hp <= 0.0:
		climb_left = 0.0
		if stats.role == AgentStats.Role.ZOMBIE:
			_emit_agent_died(&"killed")
			return &"dead"
		if stats.is_infected:
			stats.is_converting = true
			if stats.conversion_hours_left <= 0.0:
				stats.conversion_hours_left = DEFAULT_CONVERSION_HOURS
			stats.state_name = &"CONVERTING"
			return &"converting"
		_emit_agent_died(cause)
		return &"dead"

	return &"alive"


## Advances infection/conversion timer by sim_hours_delta; returns true when agent turns into a zombie.
func tick_conversion(sim_hours_delta: float, spawn_mutation: int, long_term_scale: float) -> bool:
	if stats.role == AgentStats.Role.ZOMBIE:
		return false
	if not stats.is_infected and not stats.is_converting:
		return false

	stats.conversion_hours_left -= maxf(sim_hours_delta, 0.0)
	if stats.conversion_hours_left <= 0.0:
		stats.role = AgentStats.Role.ZOMBIE
		climb_left = 0.0
		prey = null
		stats.is_infected = false
		stats.is_converting = false
		stats.conversion_hours_left = 0.0
		stats.ammo = 0
		reasons = PackedStringArray()
		task = -1
		task_target = null
		hauling = false
		lodging = null
		stats.apply_mutation(spawn_mutation, long_term_scale)
		target_building = null
		target_drop = null
		cached_goal_tile = Vector2i(-1, -1)
		cached_goal_state = &""
		stats.state_name = &"IDLE_WANDER"
		if visual != null:
			visual.refresh_appearance(stats)
		_emit_agent_converted(spawn_mutation)
		return true
	return false


func _get_sim_events() -> SimEventsBus:
	var main_loop: MainLoop = Engine.get_main_loop()
	if main_loop is SceneTree:
		return (main_loop as SceneTree).root.get_node_or_null(^"SimEvents") as SimEventsBus
	return null


func _emit_agent_infected() -> void:
	var bus := _get_sim_events()
	if bus != null:
		bus.agent_infected.emit(self)


func _emit_agent_died(cause: StringName) -> void:
	var bus := _get_sim_events()
	if bus != null:
		bus.agent_died.emit(self, cause)


func _emit_agent_converted(new_mutation: int) -> void:
	var bus := _get_sim_events()
	if bus != null:
		bus.agent_converted.emit(self, new_mutation)
