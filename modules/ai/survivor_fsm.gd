class_name SurvivorFSM
extends RefCounted

## Finite state machine for civilian and armed human survivors.

const COMBAT_RANGE_PX: float = 140.0
const KITE_DISTANCE_PX: float = 48.0
const GROUP_COHESION_RADIUS_PX: float = 120.0
const FLEE_FALLBACK_DISTANCE_PX: float = 96.0
const FIRE_COOLDOWN_SEC: float = 1.1
const BULLET_DAMAGE: float = 26.0
const PANIC_NERVE_THRESHOLD: float = 0.45
const GROUP_TRUST_THRESHOLD: float = 0.6
const FETCH_RADIUS_PX: float = 240.0
const PICKUP_RADIUS_PX: float = 16.0
## A route may not pass this close to a zombie.
const ROUTE_BERTH_PX: float = 32.0
## Shelters tried, nearest first, before giving up on getting indoors.
const ROUTE_TRIES: int = 3


## Evaluates and updates the survivor's AI state, combat actions, and target path.
static func decide(agent: Agent, ctx: Dictionary) -> void:
	if agent == null or not is_instance_valid(agent):
		return
	if agent.stats == null:
		return
	if agent.stats.role == AgentStats.Role.ZOMBIE or agent.stats.is_converting or agent.stats.hp <= 0.0:
		return

	_decide_survivor(agent, ctx)
	if agent.stats.state_name != &"FETCH_SUPPLY":
		agent.target_drop = null


static func _decide_survivor(agent: Agent, ctx: Dictionary) -> void:
	var town: TownMap = ctx.get("town", null) as TownMap
	var grid: SpatialGrid = ctx.get("grid", null) as SpatialGrid
	var sound: SoundManager = ctx.get("sound", null) as SoundManager
	var cfg: SimConfigNode = ctx.get("config", null) as SimConfigNode
	var is_night: bool = bool(ctx.get("is_night", false))
	var rng: RandomNumberGenerator = ctx.get("rng", null) as RandomNumberGenerator

	var life: TownLife = ctx.get("life", null) as TownLife
	var infinite_ammo: bool = cfg.infinite_ammo if cfg != null else false
	var noise_mult: float = cfg.noise_multiplier if cfg != null else 1.0
	var acc_mult: float = cfg.weapon_accuracy_multiplier if cfg != null else 1.0

	var sight_radius: float = agent.stats.get_sight_radius(is_night)
	var speed_mult: float = cfg.zombie_speed_multiplier if cfg != null else 1.0
	var visible_zombies: Array[Agent] = _query_visible_zombies(agent.position, sight_radius, grid)
	var threats: Array[Agent] = []  # visible zombies with no wall in between
	var nearest_zombie: Agent = null
	var nearest_dist_sq: float = INF
	var zombies_within_48: int = 0
	var zombies_within_140: int = 0
	var zombie_inside_shelter: bool = false

	var active_building: BuildingZone = null
	if agent.current_building != null and is_instance_valid(agent.current_building) and agent.current_building is BuildingZone:
		active_building = agent.current_building as BuildingZone
		if active_building.is_breached():
			active_building.leave(agent)
			agent.current_building = null
			agent.target_building = null
			agent.path = PackedVector2Array()
			agent.path_index = 0
			active_building = null

	for z: Agent in visible_zombies:
		if TownMap.is_wall_occluded(agent.position, z.position, town):
			continue
		threats.append(z)
		var d_sq: float = agent.position.distance_squared_to(z.position)
		if d_sq < nearest_dist_sq:
			nearest_dist_sq = d_sq
			nearest_zombie = z
		if d_sq <= KITE_DISTANCE_PX * KITE_DISTANCE_PX:
			zombies_within_48 += 1
		if d_sq <= COMBAT_RANGE_PX * COMBAT_RANGE_PX:
			zombies_within_140 += 1
		if active_building != null and (z.current_building == active_building or active_building.world_rect.has_point(z.position)):
			zombie_inside_shelter = true

	# Someone trading blows neither reloads nor goes after a crate; only zombies break that off.
	var fighting: bool = life != null and agent.raid != null and agent.stats.state_name == &"FIGHT"

	var evacuated_building: BuildingZone = null
	if active_building != null:
		if zombie_inside_shelter:
			active_building.leave(agent)
			agent.current_building = null
			agent.target_building = null
			agent.path = PackedVector2Array()
			agent.path_index = 0
			evacuated_building = active_building
			active_building = null
		else:
			var reloading_in_armory: bool = (
				not fighting
				and active_building.can_replenish_ammo()
				and agent.stats.role == AgentStats.Role.ARMED
				and not infinite_ammo
				and agent.stats.ammo < agent.stats.max_ammo
			)
			if reloading_in_armory or (is_night and life == null) or nearest_zombie != null:
				agent.target_building = null
				agent.stats.state_name = &"SHELTERED"
				agent.path = PackedVector2Array()
				agent.path_index = 0
				return
			if life == null:
				# Daytime and safe outside: exit shelter to roam
				active_building.leave(agent)
				agent.current_building = null
				agent.target_building = null
				agent.stats.state_name = &"IDLE_WANDER"
				agent.path = PackedVector2Array()
				agent.path_index = 0

	if nearest_zombie != null:
		var has_usable_ammo: bool = agent.stats.ammo > 0 or infinite_ammo
		var max_close_zombies: int = int(1.0 + agent.stats.nerve * 3.0)
		var can_engage: bool = (
			agent.stats.role == AgentStats.Role.ARMED
			and has_usable_ammo
			and zombies_within_140 > 0
			and zombies_within_48 <= max_close_zombies
		)
		if can_engage:
			_engage_combat(agent, nearest_zombie, nearest_dist_sq, town, sound, rng, infinite_ammo, noise_mult, acc_mult, is_night, speed_mult)
			return
		_flee_to_shelter(agent, town, sound, rng, noise_mult, threats, visible_zombies, evacuated_building, is_night, speed_mult)
		return

	# No visible zombie threat
	if is_night and agent.stats.state_name == &"FLEE_TO_SHELTER":
		_flee_to_shelter(agent, town, sound, rng, noise_mult, threats, visible_zombies, evacuated_building, is_night, speed_mult)
		return

	var was_fetching: bool = agent.stats.state_name == &"FETCH_SUPPLY"
	var asleep: bool = life != null and LifeFSM.is_bedtime(agent, life, int(ctx.get("hour", 12)))
	if not fighting and not (asleep and agent.current_building != null) and _fetch_supplies(agent, town, ctx.get("supplies", null) as SupplyManager):
		var inside := agent.current_building as BuildingZone
		if inside != null:
			inside.leave(agent)
			agent.current_building = null
		return

	if life != null:
		LifeFSM.act(agent, ctx)
		return

	agent.target_building = null
	agent.stats.state_name = &"IDLE_WANDER"
	if was_fetching:
		agent.path = PackedVector2Array()
		agent.path_index = 0
	if agent.path.is_empty() or agent.path_index >= agent.path.size():
		_pick_wander_path(agent, town, grid, rng)


## Walks to (or uses) a nearby crate the survivor has a use for; false when there is none to go after.
static func _fetch_supplies(agent: Agent, town: TownMap, supplies: SupplyManager) -> bool:
	if supplies == null:
		return false
	# A crate can be emptied, evicted, or cleared at any time, so check before touching it.
	var drop: SupplyDrop = null
	if is_instance_valid(agent.target_drop):
		if agent.target_drop in supplies.drops and agent.target_drop.is_useful_for(agent.stats):
			drop = agent.target_drop
	if drop == null:
		drop = supplies.nearest_useful(agent, FETCH_RADIUS_PX)
	if drop == null:
		return false

	if agent.position.distance_to(drop.position) <= PICKUP_RADIUS_PX:
		drop.use_by(agent)
		if drop.uses_left <= 0:
			supplies.remove_drop(drop)
		agent.path = PackedVector2Array()
		agent.path_index = 0
		agent.stats.state_name = &"IDLE_WANDER"
		return true

	var same_target: bool = is_instance_valid(agent.target_drop) and agent.target_drop == drop
	var need_path: bool = (
		not same_target
		or agent.stats.state_name != &"FETCH_SUPPLY"
		or agent.path.is_empty()
		or agent.path_index >= agent.path.size()
	)
	if need_path:
		if town == null:
			return false
		var path: PackedVector2Array = town.nav_grid.find_world_path(agent.position, drop.position, false)
		if path.is_empty():
			return false
		agent.path = path
		agent.path_index = 0

	agent.target_building = null
	agent.target_drop = drop
	agent.stats.state_name = &"FETCH_SUPPLY"
	return true


## Returns the nearest enterable BuildingZone without any visible living zombie inside, or null if none exists.
static func find_safe_shelter(
	agent: Agent,
	town: TownMap,
	grid: SpatialGrid,
	is_night: bool,
	excluded_building: BuildingZone = null
) -> BuildingZone:
	if agent == null or not is_instance_valid(agent) or agent.stats == null or town == null:
		return null
	var sight_radius: float = agent.stats.get_sight_radius(is_night)
	var visible_zombies: Array[Agent] = _query_visible_zombies(agent.position, sight_radius, grid)
	return _find_safe_shelter_from_zombies(agent.position, town, visible_zombies, excluded_building)


static func _query_visible_zombies(pos: Vector2, sight_radius: float, grid: SpatialGrid) -> Array[Agent]:
	var result: Array[Agent] = []
	if grid == null:
		return result
	var candidates: Array[Node2D] = grid.query_radius(pos, sight_radius, AgentStats.Role.ZOMBIE)
	for node: Node2D in candidates:
		if _is_living_zombie(node):
			result.append(node as Agent)
	return result


## True when the survivor gets to the door before every zombie and does not walk past one on the way.
## `zombies` are the ones the survivor can see with no wall in between.
static func is_door_reachable_first(
	agent: Agent,
	building: BuildingZone,
	zombies: Array[Agent],
	is_night: bool,
	zombie_speed_mult: float
) -> bool:
	var to_door: Vector2 = building.door_world_pos - agent.position
	var door_dist: float = to_door.length()
	var own_time: float = door_dist / maxf(agent.stats.get_move_speed(is_night, 1.0), 0.001)
	for z: Agent in zombies:
		if not _is_living_zombie(z):
			continue
		var zombie_speed: float = maxf(z.stats.get_move_speed(is_night, zombie_speed_mult), 0.001)
		if z.position.distance_to(building.door_world_pos) / zombie_speed <= own_time:
			return false
		var to_zombie: Vector2 = z.position - agent.position
		if to_zombie.length() < door_dist and to_door.normalized().dot(to_zombie.normalized()) > 0.5:
			return false
	return true


## `door_filter`, when given, rejects buildings the survivor cannot safely run to.
static func _find_safe_shelter_from_zombies(
	world_pos: Vector2,
	town: TownMap,
	visible_zombies: Array[Agent],
	excluded_building: BuildingZone = null,
	door_filter: Callable = Callable()
) -> BuildingZone:
	if town == null:
		return null
	var best_enterable: BuildingZone = null
	var best_dist_sq: float = INF
	for b: BuildingZone in town.buildings:
		if b == null or b == excluded_building:
			continue
		# Distance first: the safety checks below cost far more than this.
		var d_sq: float = b.door_world_pos.distance_squared_to(world_pos)
		if d_sq >= best_dist_sq or not b.can_enter():
			continue
		if _building_contains_zombie(b, visible_zombies):
			continue
		if door_filter.is_valid() and not door_filter.call(b):
			continue
		best_dist_sq = d_sq
		best_enterable = b
	return best_enterable


static func _building_contains_zombie(building: BuildingZone, visible_zombies: Array[Agent]) -> bool:
	for z: Agent in visible_zombies:
		if not _is_living_zombie(z):
			continue
		if z.current_building == building or building.world_rect.has_point(z.position):
			return true
	return false


static func _is_living_zombie(node: Node2D) -> bool:
	if node == null or not is_instance_valid(node) or not (node is Agent):
		return false
	var a: Agent = node as Agent
	if a.stats == null:
		return false
	return a.stats.role == AgentStats.Role.ZOMBIE and not a.stats.is_converting and a.stats.hp > 0.0


static func _engage_combat(
	agent: Agent,
	target: Agent,
	target_dist_sq: float,
	town: TownMap,
	sound: SoundManager,
	rng: RandomNumberGenerator,
	infinite_ammo: bool,
	noise_mult: float,
	acc_mult: float,
	is_night: bool,
	zombie_speed_mult: float
) -> void:
	if not _is_living_zombie(target):
		return
	var has_usable_ammo: bool = agent.stats.ammo > 0 or infinite_ammo
	if not has_usable_ammo:
		var only: Array[Agent] = [target]
		_flee_to_shelter(agent, town, sound, rng, noise_mult, only, only, null, is_night, zombie_speed_mult)
		return

	agent.target_building = null
	agent.stats.state_name = &"ENGAGE_COMBAT"

	if agent.attack_cooldown <= 0.0:
		agent.attack_cooldown = FIRE_COOLDOWN_SEC
		if not infinite_ammo:
			agent.stats.ammo = maxi(0, agent.stats.ammo - 1)
		if sound != null:
			sound.emit_noise(agent.position, &"gunshot", noise_mult)
		if agent.visual != null:
			agent.visual.show_shot_tracer(target.position)

		var hit_chance: float = clampf(
			(0.38 + 0.5 * agent.stats.skill) * acc_mult * (0.85 if is_night else 1.0),
			0.05,
			0.98
		)
		var roll: float = rng.randf() if rng != null else 0.5
		if roll < hit_chance:
			var outcome: StringName = target.apply_bite_or_damage(BULLET_DAMAGE, false, 0.0, rng)
			if outcome == &"dead":
				agent.stats.kills += 1

	if target_dist_sq < KITE_DISTANCE_PX * KITE_DISTANCE_PX:
		var away: Vector2 = agent.position - target.position
		var away_dir: Vector2 = away.normalized() if away.length_squared() > 0.001 else Vector2.RIGHT
		var kite_dest: Vector2 = agent.position + away_dir * KITE_DISTANCE_PX
		if town != null and town.nav_grid != null:
			kite_dest = town.nav_grid.clamp_to_walkable(kite_dest, agent.position, false)
		agent.path = PackedVector2Array([kite_dest])
		agent.path_index = 0
	else:
		agent.path = PackedVector2Array()
		agent.path_index = 0


static func _flee_to_shelter(
	agent: Agent,
	town: TownMap,
	sound: SoundManager,
	rng: RandomNumberGenerator,
	noise_mult: float,
	threats: Array[Agent],
	visible_zombies: Array[Agent],
	excluded_building: BuildingZone,
	is_night: bool,
	zombie_speed_mult: float
) -> void:
	var prev_state: StringName = agent.stats.state_name
	agent.stats.state_name = &"FLEE_TO_SHELTER"
	if prev_state != &"FLEE_TO_SHELTER" and agent.stats.nerve < PANIC_NERVE_THRESHOLD and sound != null:
		sound.emit_noise(agent.position, &"scream", noise_mult)

	if town == null:
		agent.target_building = null
		return

	# Someone already past a door is safest staying in, whatever stands outside it.
	var rejected: Array[BuildingZone] = []
	var door_filter := func(b: BuildingZone) -> bool:
		if b in rejected:
			return false
		return b.world_rect.has_point(agent.position) or is_door_reachable_first(agent, b, threats, is_night, zombie_speed_mult)

	for _attempt: int in range(ROUTE_TRIES):
		var shelter: BuildingZone = _find_safe_shelter_from_zombies(agent.position, town, visible_zombies, excluded_building, door_filter)
		if shelter == null:
			break
		var past_door: bool = (
			shelter.world_rect.has_point(agent.position)
			and town.nav_grid.world_to_tile(agent.position) != shelter.door_tile
		)
		if past_door and shelter.enter(agent):
			agent.current_building = shelter
			agent.target_building = null
			agent.stats.state_name = &"SHELTERED"
			agent.path = PackedVector2Array()
			agent.path_index = 0
			return

		# Keep to the path already chosen while it still leads there safely.
		if agent.path_index < agent.path.size() and shelter.world_rect.has_point(agent.path[agent.path.size() - 1]) \
				and is_route_safe(agent, agent.path, agent.path_index, threats, is_night, zombie_speed_mult):
			agent.target_building = shelter
			return

		var interior_pos: Vector2 = (
			shelter.random_interior_world_pos(rng, TownMap.TILE_SIZE)
			if rng != null
			else shelter.door_world_pos
		)
		var computed: PackedVector2Array = _escape_path(town, agent.position, interior_pos)
		if computed.is_empty():
			computed = PackedVector2Array([shelter.door_world_pos, interior_pos])
		if past_door or is_route_safe(agent, computed, 0, threats, is_night, zombie_speed_mult):
			agent.target_building = shelter
			agent.path = computed
			agent.path_index = 0
			return
		rejected.append(shelter)

	agent.target_building = null
	_flee_outdoors_away_from_threat(agent, town, threats, excluded_building, rng, is_night, zombie_speed_mult)


## A path that does not start by going back to the middle of the tile the runner is already on.
static func _escape_path(town: TownMap, from: Vector2, to: Vector2) -> PackedVector2Array:
	var path: PackedVector2Array = town.nav_grid.find_world_path(from, to, false)
	if path.size() >= 2 and (path[0] - from).dot(path[1] - path[0]) < 0.0:
		path.remove_at(0)
	return path


## False when some zombie could meet the walker on the way, or the way passes right by one.
static func is_route_safe(
	agent: Agent,
	path: PackedVector2Array,
	from_index: int,
	threats: Array[Agent],
	is_night: bool,
	zombie_speed_mult: float
) -> bool:
	if threats.is_empty():
		return true
	# Read each zombie once; the walk below visits them at every step.
	var spots := PackedVector2Array()
	var speeds := PackedFloat32Array()
	var own_gaps := PackedFloat32Array()
	for z: Agent in threats:
		if not _is_living_zombie(z):
			continue
		spots.append(z.position)
		speeds.append(maxf(z.stats.get_move_speed(is_night, zombie_speed_mult), 0.001))
		own_gaps.append(z.position.distance_to(agent.position))
	var own_speed: float = maxf(agent.stats.get_move_speed(is_night, 1.0), 0.001)
	var walked: float = 0.0
	var previous: Vector2 = agent.position
	for i: int in range(from_index, path.size()):
		var point: Vector2 = path[i]
		walked += previous.distance_to(point)
		previous = point
		var own_time: float = walked / own_speed
		for j: int in range(spots.size()):
			var gap: float = spots[j].distance_to(point)
			if gap < ROUTE_BERTH_PX and gap < own_gaps[j]:
				return false
			if gap / speeds[j] <= own_time:
				return false
	return true


static func _flee_outdoors_away_from_threat(
	agent: Agent,
	town: TownMap,
	threats: Array[Agent],
	excluded_building: BuildingZone,
	rng: RandomNumberGenerator,
	is_night: bool = false,
	zombie_speed_mult: float = 1.0
) -> void:
	if town == null:
		return

	# If still inside any building (e.g. just-evacuated shelter), exit to the street outside its door first.
	var inside_building: BuildingZone = null
	if excluded_building != null and excluded_building.world_rect.has_point(agent.position):
		inside_building = excluded_building
	else:
		for b: BuildingZone in town.buildings:
			if b != null and b.world_rect.has_point(agent.position):
				inside_building = b
				break

	if inside_building != null:
		var exit_pos: Vector2 = town.nav_grid.tile_to_world(inside_building.get_outside_door_tile())
		var exit_path: PackedVector2Array = town.nav_grid.find_world_path(agent.position, exit_pos, false)
		if exit_path.is_empty():
			exit_path = PackedVector2Array([inside_building.door_world_pos, exit_pos])
		agent.path = exit_path
		agent.path_index = 0
		return

	# Every visible zombie pushes away, the closer the harder.
	var repel := Vector2.ZERO
	var nearest: Agent = null
	for z: Agent in threats:
		if not is_instance_valid(z):
			continue
		var away: Vector2 = agent.position - z.position
		repel += away.normalized() / maxf(away.length(), 1.0)
		if nearest == null or away.length_squared() < agent.position.distance_squared_to(nearest.position):
			nearest = z

	if nearest != null:
		var base_dir: Vector2 = repel.normalized() if repel.length_squared() > 0.000001 else Vector2.RIGHT
		var candidate_dirs: Array[Vector2] = [
			base_dir,
			base_dir.rotated(PI * 0.5),
			base_dir.rotated(-PI * 0.5),
			-base_dir,
		]
		var gap: float = agent.position.distance_to(nearest.position)
		var fallback := PackedVector2Array()
		for dir: Vector2 in candidate_dirs:
			var dest: Vector2 = town.nav_grid.clamp_to_walkable(
				agent.position + dir * FLEE_FALLBACK_DISTANCE_PX,
				agent.position,
				false
			)
			if dest.distance_squared_to(agent.position) > 4.0 and dest.distance_to(nearest.position) >= gap:
				var computed: PackedVector2Array = _escape_path(town, agent.position, dest)
				if computed.is_empty():
					computed = PackedVector2Array([dest])
				if is_route_safe(agent, computed, 0, threats, is_night, zombie_speed_mult):
					agent.path = computed
					agent.path_index = 0
					return
				if fallback.is_empty():
					fallback = computed
		# Cornered: run the best direction even though the way is not clear.
		if not fallback.is_empty():
			agent.path = fallback
			agent.path_index = 0
			return

	if agent.path.is_empty() or agent.path_index >= agent.path.size():
		var r: RandomNumberGenerator = rng if rng != null else RandomNumberGenerator.new()
		var open_dest: Vector2 = town.random_road_or_open_pos(r)
		var open_path: PackedVector2Array = town.nav_grid.find_world_path(agent.position, open_dest, false)
		if not open_path.is_empty():
			agent.path = open_path
			agent.path_index = 0


static func _pick_wander_path(
	agent: Agent,
	town: TownMap,
	grid: SpatialGrid,
	rng: RandomNumberGenerator
) -> void:
	if town == null:
		return

	if agent.stats.trust >= GROUP_TRUST_THRESHOLD and grid != null:
		var neighbors: Array[Node2D] = grid.query_radius(agent.position, GROUP_COHESION_RADIUS_PX, -1)
		var best_ally: Agent = null
		var best_dist_sq: float = INF
		for node: Node2D in neighbors:
			if node == null or not is_instance_valid(node) or node == agent or not (node is Agent):
				continue
			var ally: Agent = node as Agent
			if ally.stats == null or ally.stats.role == AgentStats.Role.ZOMBIE or ally.stats.is_converting or ally.stats.hp <= 0.0:
				continue
			if ally.current_building != null:
				continue
			var d_sq: float = agent.position.distance_squared_to(ally.position)
			if d_sq > 24.0 * 24.0 and d_sq < best_dist_sq:
				best_dist_sq = d_sq
				best_ally = ally
		if best_ally != null:
			var ally_path: PackedVector2Array = town.nav_grid.find_world_path(agent.position, best_ally.position, false)
			if not ally_path.is_empty():
				agent.path = ally_path
				agent.path_index = 0
				return

	var r: RandomNumberGenerator = rng if rng != null else RandomNumberGenerator.new()
	var dest: Vector2 = town.random_nearby_walkable_pos(agent.position, 512.0 if r.randf() < 0.85 else 1100.0, r)
	var roam_path: PackedVector2Array = town.nav_grid.find_world_path(agent.position, dest, false)
	if not roam_path.is_empty():
		agent.path = roam_path
		agent.path_index = 0
