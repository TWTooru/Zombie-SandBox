class_name SurvivorFSM
extends RefCounted

## Finite state machine for civilian and armed human survivors.

const COMBAT_RANGE_PX: float = 140.0
const KITE_DISTANCE_PX: float = 48.0
const GROUP_COHESION_RADIUS_PX: float = 120.0
const FLEE_FALLBACK_DISTANCE_PX: float = 96.0
const FIRE_COOLDOWN_SEC: float = 1.1
const BULLET_DAMAGE: float = 26.0
## Some two in five lose their heads at the sight of a zombie; the rest keep thinking.
const PANIC_NERVE_THRESHOLD: float = 0.5
## How long the timid stand frozen when a zombie first scares them: from just under the threshold to the most timid.
const FREEZE_MIN_SEC: float = 1.0
const FREEZE_MAX_SEC: float = 4.0
const GROUP_TRUST_THRESHOLD: float = 0.6
const FETCH_RADIUS_PX: float = 240.0
const PICKUP_RADIUS_PX: float = 16.0
## A route may not pass this close to a zombie.
const ROUTE_BERTH_PX: float = 32.0
## Shelters tried, nearest first, before giving up on getting indoors.
const ROUTE_TRIES: int = 3
## Someone fleeing hears a zombie this close even through a wall or a door.
const HEARD_THROUGH_WALLS_PX: float = 48.0
## With no safe way out, routes are played out this far ahead, with every zombie giving chase.
const CHASE_SEC: float = 4.0
const CHASE_STEP_SEC: float = 0.25
## When every way ends in being caught, a first step that keeps this much distance counts too.
const BACK_OFF_PX: float = 40.0
const BACK_OFF_WEIGHT: float = 0.1
## What getting outdoors is worth, in pixels of distance kept.
const LEAVING_BONUS_PX: float = 40.0
## Even in a panic nobody sets off within about 70 degrees of a zombie this close.
const BOLT_AVOID_DOT: float = 0.3
const BOLT_AVOID_PX: float = 60.0
## Someone upstairs takes fright at a scream this close on their own floor, if a zombie is up there with them.
const SCREAM_PX: float = 220.0
## Far enough to take in the whole of any upstairs room.
const ROOM_PX: float = 640.0
## Two points on a path further apart than this, upstairs, are a flight of stairs.
const FLIGHT_PX: float = 150.0


## Evaluates and updates the survivor's AI state, combat actions, and target path.
static func decide(agent: Agent, ctx: Dictionary) -> void:
	if agent == null or not is_instance_valid(agent):
		return
	if agent.stats == null:
		return
	if agent.stats.role == AgentStats.Role.ZOMBIE or agent.stats.is_converting or agent.stats.hp <= 0.0 \
			or agent.is_climbing():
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
		if active_building.is_breached() and agent.floor_index == 0:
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
		if active_building != null and (z.current_building == active_building or active_building.contains(z.position)):
			zombie_inside_shelter = true

	if nearest_zombie == null and agent.floor_index > 0:
		for z: Agent in _zombies_after_a_scream(agent, town, grid, sound):
			threats.append(z)
			visible_zombies.append(z)
			var d_sq: float = agent.position.distance_squared_to(z.position)
			if d_sq < nearest_dist_sq:
				nearest_dist_sq = d_sq
				nearest_zombie = z
			zombie_inside_shelter = active_building != null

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
	# Someone making for the stairs sees it through, rather than turning back the moment it is out of sight.
	if agent.stats.state_name == &"FLEE_TO_SHELTER" and town != null and agent.path_index < agent.path.size() \
			and town.floor_of(agent.path[agent.path.size() - 1]) != agent.floor_index:
		return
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


## The zombies on this upstairs floor, if someone nearby on it has just screamed; otherwise none.
static func _zombies_after_a_scream(agent: Agent, town: TownMap, grid: SpatialGrid, sound: SoundManager) -> Array[Agent]:
	var result: Array[Agent] = []
	if town == null or grid == null or sound == null:
		return result
	var building: BuildingZone = _building_at(town, agent.position, null)
	if building == null:
		return result
	var screamed: bool = sound.get_active_sounds().any(func(noise: Dictionary) -> bool:
		return noise["kind"] == &"scream" and agent.position.distance_to(noise["pos"]) <= SCREAM_PX \
			and building.floor_at(noise["pos"]) == agent.floor_index)
	if not screamed:
		return result
	for node: Node2D in grid.query_radius(agent.position, ROOM_PX, AgentStats.Role.ZOMBIE):
		if _is_living_zombie(node) and building.floor_at(node.position) == agent.floor_index:
			result.append(node as Agent)
	return result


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
		var path: PackedVector2Array = town.find_path(agent.position, drop.position, false)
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
	return _find_safe_shelter_from_zombies(agent.street_pos(), town, visible_zombies, excluded_building)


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
	var from: Vector2 = agent.street_pos()
	var to_door: Vector2 = building.door_world_pos - from
	var door_dist: float = to_door.length()
	var own_time: float = door_dist / maxf(agent.stats.get_move_speed(is_night, 1.0), 0.001)
	for z: Agent in zombies:
		if not _is_living_zombie(z):
			continue
		var zombie_speed: float = maxf(z.stats.get_move_speed(is_night, zombie_speed_mult), 0.001)
		if z.street_pos().distance_to(building.door_world_pos) / zombie_speed <= own_time:
			return false
		var to_zombie: Vector2 = z.street_pos() - from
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
	# Asked for every building on every door search, so the street case is answered without a call.
	var tall: bool = building.floor_count > 1
	for z: Agent in visible_zombies:
		if not _is_living_zombie(z):
			continue
		if z.current_building == building or building.world_rect.has_point(z.position) or (tall and building.contains(z.position)):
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
	var panics: bool = is_panicky(agent)
	if prev_state != &"FLEE_TO_SHELTER" and panics:
		agent.frozen_for = lerpf(FREEZE_MAX_SEC, FREEZE_MIN_SEC, inverse_lerp(0.2, PANIC_NERVE_THRESHOLD, agent.stats.nerve))
		if sound != null:
			sound.emit_noise(agent.position, &"scream", noise_mult)
	if agent.frozen_for > 0.0:
		agent.target_building = null
		agent.path = PackedVector2Array()
		agent.path_index = 0
		return

	if town == null:
		agent.target_building = null
		return

	# Upstairs with nothing in sight any more: stay up here.
	if agent.floor_index > 0 and threats.is_empty():
		var here: BuildingZone = _building_at(town, agent.position, excluded_building)
		if here != null and here.enter(agent, true):
			agent.current_building = here
			agent.target_building = null
			agent.stats.state_name = &"SHELTERED"
			agent.path = PackedVector2Array()
			agent.path_index = 0
			return

	# Only a cool head listens for what is behind the wall.
	if not panics:
		threats = threats.duplicate()
		for z: Agent in visible_zombies:
			if not z in threats and agent.position.distance_to(z.position) <= HEARD_THROUGH_WALLS_PX:
				threats.append(z)

	# Upstairs with a zombie on the same floor: further up, or down, or round the room.
	if agent.floor_index > 0:
		var room_above: BuildingZone = _building_at(town, agent.position, excluded_building)
		if room_above != null:
			_flee_upstairs(agent, town, room_above, threats, rng, is_night, zombie_speed_mult)
			return

	# Someone already past a door is safest staying in, whatever stands outside it.
	var rejected: Array[BuildingZone] = []
	var door_filter := func(b: BuildingZone) -> bool:
		if b in rejected:
			return false
		return b.contains(agent.position) or is_door_reachable_first(agent, b, threats, is_night, zombie_speed_mult)

	# Every way to another building starts at this door: when it is blocked there is no point looking for one.
	var room: BuildingZone = _building_at(town, agent.position, excluded_building)
	var trapped: bool = (
		room != null
		and (room == excluded_building or not room.can_enter() or _building_contains_zombie(room, visible_zombies))
		and not is_route_safe(agent, _way_out(agent, town, room), 0, threats, is_night, zombie_speed_mult)
	)
	for _attempt: int in range(0 if trapped else ROUTE_TRIES):
		var shelter: BuildingZone = _find_safe_shelter_from_zombies(agent.street_pos(), town, visible_zombies, excluded_building, door_filter)
		if shelter == null:
			break
		var past_door: bool = (
			shelter.contains(agent.position)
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
		if agent.path_index < agent.path.size() and shelter.contains(agent.path[agent.path.size() - 1]) \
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


## Up if the stairs can be reached, down if not up, and failing both, round the room.
static func _flee_upstairs(
	agent: Agent,
	town: TownMap,
	building: BuildingZone,
	threats: Array[Agent],
	rng: RandomNumberGenerator,
	is_night: bool,
	zombie_speed_mult: float
) -> void:
	agent.target_building = null
	var panics: bool = is_panicky(agent)
	var ways: Array[PackedVector2Array] = []
	for step: int in [1, -1]:
		var way: PackedVector2Array = stairs_way(agent, town, building, step)
		if way.is_empty():
			continue
		if not panics:
			if _keeps_to_stairs(agent, building, way, threats, is_night, zombie_speed_mult):
				return
			if is_route_safe(agent, way, 0, threats, is_night, zombie_speed_mult):
				agent.path = way
				agent.path_index = 0
				return
		ways.append(way)
	var exit_pos: Vector2 = town.nav_grid.tile_to_world(building.get_outside_door_tile())
	ways.append_array(_ways_by_corners(agent, town, building, exit_pos, false))
	if ways.is_empty():
		return
	agent.path = _bolt(agent, ways, threats, rng) if panics \
		else _best_escape(agent, ways, threats, is_night, zombie_speed_mult)
	agent.path_index = 0


## True when they are already on a safe way to the same stairs, so it is not worked out afresh.
static func _keeps_to_stairs(
	agent: Agent,
	building: BuildingZone,
	way: PackedVector2Array,
	threats: Array[Agent],
	is_night: bool,
	zombie_speed_mult: float
) -> bool:
	return agent.path_index < agent.path.size() \
		and building.floor_at(agent.path[agent.path.size() - 1]) == building.floor_at(way[way.size() - 1]) \
		and building.floor_at(way[way.size() - 1]) != agent.floor_index \
		and agent.path[agent.path.size() - 1] == way[way.size() - 1] \
		and is_route_safe(agent, agent.path, agent.path_index, threats, is_night, zombie_speed_mult)


## The way to the stairs and one flight up (`step` 1) or down (-1); empty where there is no such floor.
static func stairs_way(agent: Agent, town: TownMap, building: BuildingZone, step: int) -> PackedVector2Array:
	var floor_index: int = agent.floor_index + step
	if building.floor_count == 1 or floor_index < 0 or floor_index >= building.floor_count:
		return PackedVector2Array()
	return town.find_path(agent.position, town.nav_grid.tile_to_world(building.stairs[floor_index]), false)


static func _is_flight(from: Vector2, to: Vector2) -> bool:
	return (from.y >= TownMap.STREET_HEIGHT_PX or to.y >= TownMap.STREET_HEIGHT_PX) \
		and from.distance_squared_to(to) > FLIGHT_PX * FLIGHT_PX


## A path that does not start by going back to the middle of the tile the runner is already on.
static func _escape_path(town: TownMap, from: Vector2, to: Vector2) -> PackedVector2Array:
	var path: PackedVector2Array = town.find_path(from, to, false)
	# (Not when the next point is a flight up or down: then the first one is the foot of the stairs.)
	if path.size() >= 2 and town.floor_of(path[1]) == town.floor_of(path[0]) and (path[0] - from).dot(path[1] - path[0]) < 0.0:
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
		# Only as far as the foot of the stairs: what waits on the next floor cannot be seen from here.
		if _is_flight(previous, point):
			return true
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
	var inside_building: BuildingZone = _building_at(town, agent.position, excluded_building)
	if inside_building != null:
		var exit_pos: Vector2 = town.nav_grid.tile_to_world(inside_building.get_outside_door_tile())
		var exit_path: PackedVector2Array = _way_out(agent, town, inside_building)
		if not is_route_safe(agent, exit_path, 0, threats, is_night, zombie_speed_mult):
			var ways: Array[PackedVector2Array] = [exit_path]
			var panics: bool = is_panicky(agent)
			# No way out: the stairs, if they can be got to. The panic-stricken may or may not think of them.
			var up: PackedVector2Array = stairs_way(agent, town, inside_building, 1)
			if not up.is_empty():
				if panics:
					ways.append(up)
				elif _keeps_to_stairs(agent, inside_building, up, threats, is_night, zombie_speed_mult):
					return
				elif is_route_safe(agent, up, 0, threats, is_night, zombie_speed_mult):
					agent.path = up
					agent.path_index = 0
					return
			ways.append_array(_ways_by_corners(agent, town, inside_building, exit_pos, not panics))
			if panics:
				exit_path = _bolt(agent, ways, threats, rng)
			else:
				exit_path = _best_escape(agent, ways, threats, is_night, zombie_speed_mult, LEAVING_BONUS_PX)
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
		# Cornered: no way is clear, so take whichever keeps the most distance from all of them.
		var ways: Array[PackedVector2Array] = _ways_outdoors(agent, town, base_dir)
		if not ways.is_empty():
			agent.path = _bolt(agent, ways, threats, rng) if is_panicky(agent) \
				else _best_escape(agent, ways, threats, is_night, zombie_speed_mult)
			agent.path_index = 0
			return

	if agent.path.is_empty() or agent.path_index >= agent.path.size():
		var r: RandomNumberGenerator = rng if rng != null else RandomNumberGenerator.new()
		var open_dest: Vector2 = town.random_road_or_open_pos(r)
		var open_path: PackedVector2Array = town.find_path(agent.position, open_dest, false)
		if not open_path.is_empty():
			agent.path = open_path
			agent.path_index = 0


## The building this spot is in, trying `likely` first; null outdoors.
static func _building_at(town: TownMap, pos: Vector2, likely: BuildingZone) -> BuildingZone:
	if likely != null and likely.contains(pos):
		return likely
	var street: bool = pos.y < TownMap.STREET_HEIGHT_PX
	for b: BuildingZone in town.buildings:
		if b != null and (b.world_rect.has_point(pos) if street else b.contains(pos)):
			return b
	return null


## From where they stand to the street outside the door.
static func _way_out(agent: Agent, town: TownMap, building: BuildingZone) -> PackedVector2Array:
	var exit_pos: Vector2 = town.nav_grid.tile_to_world(building.get_outside_door_tile())
	var path: PackedVector2Array = town.find_path(agent.position, exit_pos, false)
	return path if not path.is_empty() else PackedVector2Array([building.door_world_pos, exit_pos])


## Ways to each corner of the room, and from there on out of the door unless they mean to cower there.
static func _ways_by_corners(agent: Agent, town: TownMap, building: BuildingZone, exit_pos: Vector2, on_to_exit: bool) -> Array[PackedVector2Array]:
	if building.room_spots.is_empty():
		var room: Rect2 = building.world_rect.grow(-1.5 * TownMap.TILE_SIZE)
		for corner: Vector2 in [Vector2(0, 0), Vector2(1, 0), Vector2(0, 1), Vector2(1, 1)]:
			var spot: Vector2 = room.position + room.size * corner
			building.room_spots.append(spot)
			building.room_exits.append(town.find_path(spot, exit_pos, false))
	var ways: Array[PackedVector2Array] = []
	# Upstairs rooms are laid out like the ground floor; the ways on to the door are only kept for that one.
	var shift := Vector2.ZERO
	if agent.floor_index > 0:
		shift = building.floor_rects[agent.floor_index].position - building.world_rect.position
	for i: int in range(building.room_spots.size()):
		var spot: Vector2 = building.room_spots[i] + shift
		if spot.distance_to(agent.position) <= TownMap.TILE_SIZE:
			continue
		var way: PackedVector2Array = _direct_way(town, agent.position, spot)
		if not way.is_empty():
			if on_to_exit and agent.floor_index == 0:
				way.append_array(building.room_exits[i])
			ways.append(way)
	return ways


## Straight there when nothing is in the way, since the path finder drifts towards roads; otherwise around it.
static func _direct_way(town: TownMap, from: Vector2, to: Vector2) -> PackedVector2Array:
	var steps: int = maxi(1, ceili(from.distance_to(to) / float(TownMap.TILE_SIZE)))
	var line := PackedVector2Array()
	for i: int in range(1, steps * 2 + 1):
		var point: Vector2 = from.lerp(to, i / float(steps * 2))
		if town.nav_grid.human_astar.is_point_solid(town.nav_grid.world_to_tile(point)):
			return _escape_path(town, from, to)
		if i % 2 == 0:
			line.append(point)
	return line


## Routes in eight directions, long and short.
static func _ways_outdoors(agent: Agent, town: TownMap, base_dir: Vector2) -> Array[PackedVector2Array]:
	var ways: Array[PackedVector2Array] = []
	for reach: float in [FLEE_FALLBACK_DISTANCE_PX, FLEE_FALLBACK_DISTANCE_PX * 0.5]:
		for i: int in range(8):
			var dest: Vector2 = town.nav_grid.clamp_to_walkable(agent.position + base_dir.rotated(i * PI * 0.25) * reach, agent.position, false)
			if dest.distance_squared_to(agent.position) <= 4.0:
				continue
			var way: PackedVector2Array = _direct_way(town, agent.position, dest)
			if not way.is_empty():
				ways.append(way)
	return ways


## The timid lose their heads: they freeze, then bolt without weighing the ways out.
static func is_panicky(agent: Agent) -> bool:
	return agent.stats.nerve < PANIC_NERVE_THRESHOLD


## Any way at all that does not start at a zombie close by, or failing that, at the nearest one.
static func _bolt(agent: Agent, ways: Array[PackedVector2Array], threats: Array[Agent], rng: RandomNumberGenerator) -> PackedVector2Array:
	var close: Array[Vector2] = []
	var nearest := Vector2.INF
	for z: Agent in threats:
		var to_zombie: Vector2 = z.position - agent.position
		if nearest == Vector2.INF or to_zombie.length_squared() < nearest.length_squared():
			nearest = to_zombie
		if to_zombie.length() <= BOLT_AVOID_PX:
			close.append(to_zombie.normalized())
	var open: Array[PackedVector2Array] = []
	var fair: Array[PackedVector2Array] = []
	for way: PackedVector2Array in ways:
		var step := Vector2.ZERO
		for point: Vector2 in way:
			step = point - agent.position
			# The first point can be the spot they are standing on.
			if step.length() > 2.0:
				break
		step = step.normalized()
		if nearest != Vector2.INF and step.dot(nearest.normalized()) > BOLT_AVOID_DOT:
			continue
		fair.append(way)
		if close.all(func(direction: Vector2) -> bool: return step.dot(direction) <= BOLT_AVOID_DOT):
			open.append(way)
	var choices: Array[PackedVector2Array] = open if not open.is_empty() else (fair if not fair.is_empty() else ways)
	return choices[rng.randi_range(0, choices.size() - 1) if rng != null else 0]


## The route that keeps the zombies furthest off while they give chase; if none of them gets away,
## the one on which they are caught last.
static func _best_escape(
	agent: Agent,
	ways: Array[PackedVector2Array],
	threats: Array[Agent],
	is_night: bool,
	zombie_speed_mult: float,
	finish_bonus: float = 0.0
) -> PackedVector2Array:
	var spots := PackedVector2Array()
	var strides := PackedFloat32Array()
	for z: Agent in threats:
		if _is_living_zombie(z):
			spots.append(z.position)
			strides.append(z.stats.get_move_speed(is_night, zombie_speed_mult) * CHASE_STEP_SEC)
	var own_stride: float = agent.stats.get_move_speed(is_night, 1.0) * CHASE_STEP_SEC
	var best := PackedVector2Array()
	var best_score: float = -INF
	for way: PackedVector2Array in ways:
		var score: float = _play_out(agent.position, own_stride, way, spots.duplicate(), strides, finish_bonus)
		if score > best_score:
			best_score = score
			best = way
	return best


## Runs one route against the chase. Escapes score the distance kept, captures below zero, the later the better.
static func _play_out(
	pos: Vector2,
	own_stride: float,
	way: PackedVector2Array,
	chasers: PackedVector2Array,
	strides: PackedFloat32Array,
	finish_bonus: float
) -> float:
	var index: int = 0
	var closest: float = INF
	var gap: float = INF
	var first_gap: float = 0.0
	var steps: int = roundi(CHASE_SEC / CHASE_STEP_SEC)
	var on_stairs: float = 0.0
	for step: int in range(steps):
		var left: float = own_stride
		while index < way.size() and left > 0.0 and not _is_flight(pos, way[index]):
			var dist: float = pos.distance_to(way[index])
			pos = pos.move_toward(way[index], left)
			left -= dist
			if left >= 0.0:
				index += 1
		gap = INF
		for j: int in range(chasers.size()):
			chasers[j] = chasers[j].move_toward(pos, strides[j])
			gap = minf(gap, chasers[j].distance_to(pos))
		if step == 0:
			first_gap = minf(gap, BACK_OFF_PX)
		# Standing at the foot of the stairs: not caught by the time they are up means away.
		if index < way.size() and _is_flight(pos, way[index]) and gap > ZombieFSM.BITE_RANGE_PX:
			on_stairs += CHASE_STEP_SEC
			if on_stairs >= AIScheduler.STAIR_SECONDS:
				return minf(closest, gap) + 0.25 * gap + finish_bonus
		if gap <= ZombieFSM.BITE_RANGE_PX:
			# Already within reach at the start: what counts is getting clear, not that first moment.
			if step > 1:
				return float(step - steps) - 1.0 - BACK_OFF_WEIGHT * (BACK_OFF_PX - first_gap)
			continue
		closest = minf(closest, gap)
	return minf(closest, gap) + 0.25 * gap + (finish_bonus if index >= way.size() else 0.0)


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
			var ally_path: PackedVector2Array = town.find_path(agent.position, best_ally.position, false)
			if not ally_path.is_empty():
				agent.path = ally_path
				agent.path_index = 0
				return

	var r: RandomNumberGenerator = rng if rng != null else RandomNumberGenerator.new()
	var dest: Vector2 = town.random_nearby_walkable_pos(agent.position, 512.0 if r.randf() < 0.85 else 1100.0, r)
	var roam_path: PackedVector2Array = town.find_path(agent.position, dest, false)
	if not roam_path.is_empty():
		agent.path = roam_path
		agent.path_index = 0
