class_name ZombieFSM
extends RefCounted

## Finite state machine for infected zombies: biting, chasing, door breaching, sound investigation, and roaming.

const BITE_RANGE_PX: float = 16.0
const DOOR_ATTACK_RANGE_PX: float = 24.0
const ATTACK_COOLDOWN_SEC: float = 0.9
const BITE_DAMAGE: float = 28.0
## How long after losing sight of someone a zombie will still go up or down stairs after them.
const PREY_MEMORY_SEC: float = 5.0
## One new aim in ten, for a zombie inside a tall building, is the next floor.
const WANDER_UPSTAIRS_CHANCE: float = 0.1


## Evaluates and updates the zombie's AI state, attacks, and navigation path.
static func decide(agent: Agent, ctx: Dictionary) -> void:
	if agent == null or not is_instance_valid(agent):
		return
	if agent.stats == null:
		return
	if agent.stats.role != AgentStats.Role.ZOMBIE or agent.stats.hp <= 0.0 or agent.is_climbing():
		return

	var town: TownMap = ctx.get("town", null) as TownMap
	var grid: SpatialGrid = ctx.get("grid", null) as SpatialGrid
	var sound: SoundManager = ctx.get("sound", null) as SoundManager
	var cfg: SimConfigNode = ctx.get("config", null) as SimConfigNode
	var is_night: bool = bool(ctx.get("is_night", false))
	var rng: RandomNumberGenerator = ctx.get("rng", null) as RandomNumberGenerator

	var infection_chance: float = cfg.infection_chance if cfg != null else 0.85
	var noise_mult: float = cfg.noise_multiplier if cfg != null else 1.0
	var sight_radius: float = agent.stats.get_sight_radius(is_night)
	var hearing_mult: float = agent.stats.get_hearing_multiplier()

	var nearest_human: Agent = null
	var nearest_dist_sq: float = INF

	if grid != null:
		var candidates: Array[Node2D] = grid.query_radius(agent.position, sight_radius, -1)
		for node: Node2D in candidates:
			if not _is_valid_living_human(node, agent):
				continue
			var h: Agent = node as Agent
			if TownMap.is_wall_occluded(agent.position, h.position, town):
				continue
			var d_sq: float = agent.position.distance_squared_to(h.position)
			if d_sq < nearest_dist_sq:
				nearest_dist_sq = d_sq
				nearest_human = h

	if nearest_human != null:
		agent.prey = nearest_human
		agent.prey_lost = 0.0

	# 1. Bite adjacent human within 16.0 px
	if nearest_human != null and nearest_dist_sq <= BITE_RANGE_PX * BITE_RANGE_PX:
		if _is_valid_living_human(nearest_human, agent):
			agent.stats.state_name = &"BITE_INFECT"
			agent.cached_goal_state = &""
			agent.cached_goal_tile = Vector2i(-1, -1)
			agent.path = PackedVector2Array()
			agent.path_index = 0
			if agent.attack_cooldown <= 0.0:
				agent.attack_cooldown = ATTACK_COOLDOWN_SEC
				nearest_human.apply_bite_or_damage(BITE_DAMAGE, true, infection_chance, rng)
			return

	# 2. Chase visible human within sight_radius
	if nearest_human != null and _is_valid_living_human(nearest_human, agent):
		agent.stats.state_name = &"CHASE_PREY"
		_path_to(agent, nearest_human.position, town)
		return

	# 2b. Whoever just got away up or down the stairs
	if _follow_prey(agent, town):
		return

	# 3. Attack adjacent unbroken door with occupants or blocked path
	var door_target: BuildingZone = _find_adjacent_door_target(agent, town)
	if door_target != null:
		agent.stats.state_name = &"ATTACK_DOOR"
		agent.cached_goal_state = &""
		agent.cached_goal_tile = Vector2i(-1, -1)
		agent.path = PackedVector2Array()
		agent.path_index = 0
		if agent.attack_cooldown <= 0.0:
			agent.attack_cooldown = ATTACK_COOLDOWN_SEC
			var door_dmg: float = agent.stats.get_door_damage()
			var breached: bool = town.damage_building_door(door_target, door_dmg)
			if breached and sound != null:
				sound.emit_noise(door_target.door_world_pos, &"breach", noise_mult)
		return

	# 4. Investigate strongest audible sound
	if sound != null:
		var heard: Dictionary = sound.get_strongest_audible_sound(agent.position, hearing_mult)
		if not heard.is_empty():
			agent.stats.state_name = &"INVESTIGATE_SOUND"
			var sound_pos: Vector2 = heard["pos"]
			_path_to_sound(agent, sound_pos, town)
			return

	# 5. Roam
	agent.stats.state_name = &"ROAM"
	agent.cached_goal_state = &""
	agent.cached_goal_tile = Vector2i(-1, -1)
	if agent.path.is_empty() or agent.path_index >= agent.path.size():
		if town != null:
			var r: RandomNumberGenerator = rng if rng != null else RandomNumberGenerator.new()
			_path_to_cached(agent, _roam_aim(agent, town, r), town, &"")


## Heads for the stairs when the one they were after is on another floor of the same building.
static func _follow_prey(agent: Agent, town: TownMap) -> bool:
	# (A freed one cannot even be put in a typed variable, so look before taking it.)
	if town == null or not is_instance_valid(agent.prey) or agent.prey_lost >= PREY_MEMORY_SEC:
		return false
	var prey: Agent = agent.prey
	if prey.floor_index == agent.floor_index or not _is_valid_living_human(prey, agent):
		return false
	for b: BuildingZone in town.buildings:
		if b.floor_count > 1 and b.contains(agent.position) and b.contains(prey.position):
			agent.stats.state_name = &"CHASE_PREY"
			_path_to(agent, town.nav_grid.tile_to_world(b.stairs[prey.floor_index]), town)
			return true
	return false


## Somewhere to shamble off to. Inside a tall building that is now and then the next floor, and upstairs
## it is otherwise somewhere else on the same floor.
static func _roam_aim(agent: Agent, town: TownMap, rng: RandomNumberGenerator) -> Vector2:
	for b: BuildingZone in town.buildings:
		if b.floor_count == 1 or not b.contains(agent.position):
			continue
		var floor_index: int = agent.floor_index
		if rng.randf() < WANDER_UPSTAIRS_CHANCE:
			var step: int = 1 if floor_index == 0 else -1
			if floor_index > 0 and floor_index < b.floor_count - 1 and rng.randf() < 0.5:
				step = 1
			return town.nav_grid.tile_to_world(b.stairs[floor_index + step])
		if floor_index > 0:
			var tile: Vector2i = b.interior_tiles[rng.randi_range(0, b.interior_tiles.size() - 1)]
			return town.place_at(town.nav_grid.tile_to_world(tile), floor_index)
		break
	return town.random_nearby_walkable_pos(agent.position, 512.0 if rng.randf() < 0.85 else 1100.0, rng)


static func _is_valid_living_human(node: Node2D, self_agent: Agent) -> bool:
	if node == null or not is_instance_valid(node) or node == self_agent or not (node is Agent):
		return false
	var a: Agent = node as Agent
	if a.stats == null:
		return false
	return a.stats.role != AgentStats.Role.ZOMBIE and not a.stats.is_converting and a.stats.hp > 0.0


static func _find_adjacent_door_target(agent: Agent, town: TownMap) -> BuildingZone:
	if town == null:
		return null
	var range_sq: float = DOOR_ATTACK_RANGE_PX * DOOR_ATTACK_RANGE_PX
	var path_end: Vector2 = agent.path[agent.path.size() - 1] if not agent.path.is_empty() else Vector2.INF
	for b: BuildingZone in town.buildings:
		if b.is_breached():
			continue
		if agent.position.distance_squared_to(b.door_world_pos) > range_sq:
			continue
		if _building_has_living_occupants(b):
			return b
		if b.world_rect.has_point(agent.position):
			return b
		if path_end != Vector2.INF and (b.contains(path_end) or path_end.distance_squared_to(b.door_world_pos) <= range_sq):
			return b
	return null


static func _building_has_living_occupants(building: BuildingZone) -> bool:
	for occ: Node2D in building.occupants:
		if occ == null or not is_instance_valid(occ) or not (occ is Agent):
			continue
		var a: Agent = occ as Agent
		if a.stats != null and a.stats.role != AgentStats.Role.ZOMBIE and not a.stats.is_converting and a.stats.hp > 0.0:
			return true
	return false


static func _path_to(agent: Agent, target_pos: Vector2, town: TownMap) -> void:
	_path_to_cached(agent, target_pos, town, &"CHASE_PREY")


static func _path_to_sound(agent: Agent, sound_pos: Vector2, town: TownMap) -> void:
	_path_to_cached(agent, sound_pos, town, &"INVESTIGATE_SOUND")


static func _path_to_cached(agent: Agent, target_pos: Vector2, town: TownMap, state_tag: StringName) -> void:
	if town == null or town.nav_grid == null:
		agent.path = PackedVector2Array([target_pos])
		agent.path_index = 0
		agent.cached_goal_tile = Vector2i(-1, -1)
		agent.cached_goal_state = &""
		return
	var goal_tile: Vector2i = town.nav_grid.world_to_tile(target_pos)
	if (
		state_tag != &""
		and agent.cached_goal_state == state_tag
		and not agent.path.is_empty()
		and agent.path_index < agent.path.size()
		and absi(goal_tile.x - agent.cached_goal_tile.x) + absi(goal_tile.y - agent.cached_goal_tile.y) <= 2
	):
		return
	var computed: PackedVector2Array = town.find_path(agent.position, target_pos, true)
	if computed.is_empty():
		computed = _fallback_door_path(agent.position, target_pos, town)
	if computed.is_empty():
		computed = PackedVector2Array([target_pos])
	agent.path = computed
	agent.path_index = 0
	if state_tag != &"":
		agent.cached_goal_tile = goal_tile
		agent.cached_goal_state = state_tag
	else:
		agent.cached_goal_tile = Vector2i(-1, -1)
		agent.cached_goal_state = &""


static func _fallback_door_path(from_pos: Vector2, target_pos: Vector2, town: TownMap) -> PackedVector2Array:
	# Getting out of the building they are shut in comes before getting into another.
	for b: BuildingZone in town.buildings:
		if b.is_breached():
			continue
		if b.contains(from_pos) and not b.contains(target_pos):
			var inside_door: Vector2 = b.get_inside_door_world_pos(TownMap.TILE_SIZE)
			var p_in: PackedVector2Array = town.find_path(from_pos, inside_door, true)
			return p_in if not p_in.is_empty() else PackedVector2Array([inside_door])
	for b: BuildingZone in town.buildings:
		if b.is_breached():
			continue
		if b.contains(target_pos) and not b.contains(from_pos):
			var outside_door: Vector2 = b.get_outside_door_world_pos(TownMap.TILE_SIZE)
			var p_out: PackedVector2Array = town.find_path(from_pos, outside_door, true)
			return p_out if not p_out.is_empty() else PackedVector2Array([outside_door])
	return PackedVector2Array()
