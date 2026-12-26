class_name AIScheduler
extends RefCounted

## Staggered 6-bucket AI scheduler driving SurvivorFSM/ZombieFSM decisions and sub-stepped movement.

const BUCKET_COUNT: int = 6
const DECISION_INTERVAL_SIM_SEC: float = 0.2
## Someone running for their life with a cool head looks around this many times as often as everyone else.
const FLEEING_LOOKS: int = 3
## ...as long as a zombie is this close. One further off cannot reach them before their next ordinary turn.
const FLEEING_ALERT_PX: float = 80.0
const MAX_STEP_PX: float = 8.0
const WAYPOINT_REACH_PX: float = 1.5
const SEPARATION_RADIUS_PX: float = 10.0
const ARMORY_RELOAD_PER_HOUR: float = 2.0
## Going one floor up or down, at 1x speed.
const STAIR_SECONDS: float = 1.5

var _agents: Array[Agent] = []
var _buckets: Array[Array] = []
var _agent_bucket: Dictionary = {}
var _next_bucket: int = 0
var _current_bucket: int = 0
var _decision_accum: float = 0.0


func _init() -> void:
	_init_buckets()


func _init_buckets() -> void:
	_buckets.clear()
	for _i: int in range(BUCKET_COUNT):
		var bucket: Array[Agent] = []
		_buckets.append(bucket)


## Registers an agent into one of the 6 staggered decision buckets.
func register_agent(agent: Agent) -> void:
	if agent == null or not is_instance_valid(agent):
		return
	var id: int = agent.get_instance_id()
	if _agent_bucket.has(id):
		return
	var bucket_idx: int = _next_bucket
	_next_bucket = (_next_bucket + 1) % BUCKET_COUNT
	(_buckets[bucket_idx] as Array[Agent]).append(agent)
	_agent_bucket[id] = bucket_idx
	_agents.append(agent)


## Unregisters an agent from the scheduler and its decision bucket.
func unregister_agent(agent: Agent) -> void:
	if agent == null:
		return
	var id: int = agent.get_instance_id()
	if _agent_bucket.has(id):
		var bucket_idx: int = int(_agent_bucket[id])
		if bucket_idx >= 0 and bucket_idx < _buckets.size():
			(_buckets[bucket_idx] as Array[Agent]).erase(agent)
		_agent_bucket.erase(id)
	_agents.erase(agent)


## Clears all registered agents and resets scheduler buckets and timers.
func clear() -> void:
	_agents.clear()
	_agent_bucket.clear()
	_init_buckets()
	_next_bucket = 0
	_current_bucket = 0
	_decision_accum = 0.0


## Advances cooldowns, conversion timers, staggered FSM decisions, and sub-stepped movement; returns dead agents.
func step_simulation(sim_seconds_delta: float, sim_hours_delta: float, ctx: Dictionary) -> Array[Agent]:
	var dead_agents: Array[Agent] = []
	var town: TownMap = ctx.get("town", null) as TownMap
	var grid: SpatialGrid = ctx.get("grid", null) as SpatialGrid
	var cfg: SimConfigNode = ctx.get("config", null) as SimConfigNode

	var is_night: bool = bool(ctx.get("is_night", false))
	var active_mutation: int = int(ctx.get("active_mutation", AgentStats.Mutation.NORMAL))
	var long_term_scale: float = float(ctx.get("long_term_scale", 1.0))
	var zombie_speed_mult: float = cfg.zombie_speed_multiplier if cfg != null else 1.0
	var infinite_ammo: bool = cfg.infinite_ammo if cfg != null else false

	var dt_sec: float = maxf(sim_seconds_delta, 0.0)
	var dt_hours: float = maxf(sim_hours_delta, 0.0)

	_collect_dead_and_prune(dead_agents, grid)

	# 1. Tick cooldowns, infection conversion timers, and armory reloading
	for agent: Agent in _agents:
		if not is_instance_valid(agent) or agent.stats == null:
			continue
		if agent.attack_cooldown > 0.0:
			agent.attack_cooldown = maxf(0.0, agent.attack_cooldown - dt_sec)
		agent.prey_lost += dt_sec
		if agent.frozen_for > 0.0:
			agent.frozen_for = maxf(0.0, agent.frozen_for - dt_sec)

		var converted: bool = agent.tick_conversion(dt_hours, active_mutation, long_term_scale)
		if converted:
			if grid != null:
				grid.move(agent, agent.position)
			agent.target_building = null
			if agent.current_building != null and is_instance_valid(agent.current_building) and agent.current_building is BuildingZone:
				(agent.current_building as BuildingZone).leave(agent)
				agent.current_building = null

		_tick_armory_reload(agent, dt_hours, infinite_ammo)

	# 2. Staggered bucket FSM decisions
	_decision_accum += dt_sec
	while _decision_accum + 1e-6 >= DECISION_INTERVAL_SIM_SEC:
		_decision_accum = maxf(0.0, _decision_accum - DECISION_INTERVAL_SIM_SEC)
		_process_bucket(_current_bucket, ctx)
		for i: int in range(1, FLEEING_LOOKS):
			_look_again((_current_bucket + i * BUCKET_COUNT / FLEEING_LOOKS) % BUCKET_COUNT, ctx)
		_current_bucket = (_current_bucket + 1) % BUCKET_COUNT

	# 3. Sub-stepped movement for living, non-converting agents
	for agent: Agent in _agents:
		if not is_instance_valid(agent) or agent.stats == null:
			continue
		if agent.stats.hp <= 0.0 or agent.stats.is_converting:
			continue
		# (The hot loop reads climb_left itself rather than pay for a call per agent per frame.)
		if agent.climb_left > 0.0:
			_climb(agent, dt_sec, town, grid)
			continue
		if agent.stats.state_name == &"SHELTERED" or agent.stats.state_name == &"BITE_INFECT" or agent.stats.state_name == &"ATTACK_DOOR":
			continue
		# (Someone fighting has no path, unless they are still on their way down to the fight.)
		if agent.path.is_empty() or agent.path_index >= agent.path.size():
			continue

		var speed: float = agent.stats.get_move_speed(is_night, zombie_speed_mult)
		var total_dist: float = speed * dt_sec
		if total_dist <= 0.0:
			continue

		_move_agent_substepped(agent, total_dist, town, grid)

	# 4. Collect any agents killed during this simulation step
	_collect_dead_and_prune(dead_agents, grid)
	return dead_agents


## Unregisters and returns everyone who has died, for deaths that happen outside a simulation step.
func collect_dead(grid: SpatialGrid) -> Array[Agent]:
	var dead_agents: Array[Agent] = []
	_collect_dead_and_prune(dead_agents, grid)
	return dead_agents


func _collect_dead_and_prune(dead_agents: Array[Agent], grid: SpatialGrid) -> void:
	for i: int in range(_agents.size() - 1, -1, -1):
		var agent: Agent = _agents[i]
		if agent == null or not is_instance_valid(agent):
			_prune_invalid_at(i)
			continue
		if agent.stats == null:
			continue
		if agent.stats.hp <= 0.0 and not agent.stats.is_converting:
			if agent.current_building != null and is_instance_valid(agent.current_building) and agent.current_building is BuildingZone:
				(agent.current_building as BuildingZone).leave(agent)
			agent.current_building = null
			agent.target_building = null
			if grid != null:
				grid.remove(agent)
			unregister_agent(agent)
			if not (agent in dead_agents):
				dead_agents.append(agent)


func _prune_invalid_at(agent_idx: int) -> void:
	_agents.remove_at(agent_idx)
	for b_idx: int in range(_buckets.size()):
		var bucket: Array[Agent] = _buckets[b_idx]
		for j: int in range(bucket.size() - 1, -1, -1):
			if not is_instance_valid(bucket[j]):
				bucket.remove_at(j)
	var valid_ids: Dictionary = {}
	for a: Agent in _agents:
		if is_instance_valid(a):
			valid_ids[a.get_instance_id()] = true
	for id_key: Variant in _agent_bucket.keys():
		if not valid_ids.has(id_key):
			_agent_bucket.erase(id_key)


func _tick_armory_reload(agent: Agent, dt_hours: float, infinite_ammo: bool) -> void:
	if infinite_ammo or agent.stats.role != AgentStats.Role.ARMED or agent.stats.is_converting or agent.stats.hp <= 0.0:
		agent.reload_accum = 0.0
		return
	if agent.current_building == null or not is_instance_valid(agent.current_building) or not (agent.current_building is BuildingZone):
		agent.reload_accum = 0.0
		return
	var building: BuildingZone = agent.current_building as BuildingZone
	if building.is_breached() or not building.can_replenish_ammo():
		agent.reload_accum = 0.0
		return
	if agent.stats.ammo >= agent.stats.max_ammo:
		agent.reload_accum = 0.0
		return

	agent.reload_accum += dt_hours * ARMORY_RELOAD_PER_HOUR
	var gained: int = int(floor(agent.reload_accum))
	if gained > 0:
		agent.reload_accum -= float(gained)
		agent.stats.ammo = mini(agent.stats.max_ammo, agent.stats.ammo + gained)


func _process_bucket(bucket_idx: int, ctx: Dictionary) -> void:
	var bucket: Array[Agent] = (_buckets[bucket_idx] as Array[Agent]).duplicate()
	for agent: Agent in bucket:
		if not is_instance_valid(agent) or agent.stats == null:
			continue
		if agent.stats.hp <= 0.0 or agent.stats.is_converting:
			continue
		if agent.stats.role == AgentStats.Role.ZOMBIE:
			ZombieFSM.decide(agent, ctx)
		else:
			SurvivorFSM.decide(agent, ctx)


## The extra turns of those in this bucket who are running for their lives.
func _look_again(bucket_idx: int, ctx: Dictionary) -> void:
	var running: Array[Agent] = []
	for agent: Variant in _buckets[bucket_idx]:
		if is_instance_valid(agent) and (agent as Agent).stats.state_name == &"FLEE_TO_SHELTER" \
				and not SurvivorFSM.is_panicky(agent):
			running.append(agent)
	for agent: Agent in running:
		if agent.stats.hp > 0.0 and not agent.stats.is_converting and _must_look_again(agent, ctx):
			SurvivorFSM.decide(agent, ctx)


## Someone fleeing with a zombie close by, whose way ahead is used up or no longer clear.
func _must_look_again(agent: Agent, ctx: Dictionary) -> bool:
	var grid: SpatialGrid = ctx.get("grid", null) as SpatialGrid
	if grid == null:
		return false
	var near: Array[Agent] = []
	near.assign(grid.query_radius(agent.position, FLEEING_ALERT_PX, AgentStats.Role.ZOMBIE))
	if near.is_empty():
		return false
	if agent.path_index >= agent.path.size():
		return true
	var cfg: SimConfigNode = ctx.get("config", null) as SimConfigNode
	return not SurvivorFSM.is_route_safe(agent, agent.path, agent.path_index, near, bool(ctx.get("is_night", false)), \
		cfg.zombie_speed_multiplier if cfg != null else 1.0)


## Time on the stairs; at the end of it they are on the next floor, past that point of their path.
func _climb(agent: Agent, dt_sec: float, town: TownMap, grid: SpatialGrid) -> void:
	agent.climb_left = maxf(0.0, agent.climb_left - dt_sec)
	if agent.is_climbing() or town == null:
		return
	town.put_agent(agent, agent.climb_to)
	if grid != null:
		grid.move(agent, agent.position)
	if agent.path_index < agent.path.size() and agent.path[agent.path_index] == agent.climb_to:
		agent.path_index += 1
	# Fled upstairs and got there: that will do.
	if agent.stats.state_name == &"FLEE_TO_SHELTER" and agent.floor_index > 0 and agent.path_index >= agent.path.size() \
			and agent.stats.role != AgentStats.Role.ZOMBIE:
		for building: BuildingZone in town.buildings:
			if building.floor_count > 1 and building.contains(agent.position) and building.enter(agent, true):
				agent.current_building = building
				agent.target_building = null
				agent.stats.state_name = &"SHELTERED"
				agent.path = PackedVector2Array()
				agent.path_index = 0
				break


func _move_agent_substepped(agent: Agent, total_dist: float, town: TownMap, grid: SpatialGrid) -> void:
	var is_zombie: bool = agent.stats.role == AgentStats.Role.ZOMBIE
	var steps: int = maxi(1, ceili(total_dist / MAX_STEP_PX))
	var step_budget: float = total_dist / float(steps)
	var sep_vec: Vector2 = _compute_separation(agent, grid)

	for _step: int in range(steps):
		while agent.path_index < agent.path.size() and agent.position.distance_to(agent.path[agent.path_index]) <= WAYPOINT_REACH_PX:
			agent.path_index += 1
		if agent.path_index >= agent.path.size():
			break

		var wp: Vector2 = agent.path[agent.path_index]
		# Upstairs is all below the street map, so someone walking the street skips the question.
		if town != null and (agent.floor_index > 0 or wp.y >= TownMap.STREET_HEIGHT_PX) \
				and town.floor_of(wp) != agent.floor_index and town.is_stair_flight(agent.position, wp):
			agent.climb_left = STAIR_SECONDS
			agent.climb_to = wp
			break
		var to_wp: Vector2 = wp - agent.position
		var dist: float = to_wp.length()
		if dist <= 0.001:
			agent.path_index += 1
			continue

		var move_dir: Vector2 = to_wp / dist
		var step_len: float = minf(step_budget, dist)
		var step_delta: Vector2 = move_dir * step_len + sep_vec * minf(step_budget * 0.25, 1.5)
		if step_delta.length() > MAX_STEP_PX:
			step_delta = step_delta.normalized() * MAX_STEP_PX

		var target_pos: Vector2 = agent.position + step_delta
		if town != null and town.nav_grid != null:
			var clamped: Vector2 = town.nav_grid.clamp_to_walkable(target_pos, agent.position, is_zombie)
			if clamped == agent.position:
				var slide_x: Vector2 = town.nav_grid.clamp_to_walkable(Vector2(target_pos.x, agent.position.y), agent.position, is_zombie)
				if slide_x != agent.position:
					clamped = slide_x
				else:
					clamped = town.nav_grid.clamp_to_walkable(Vector2(agent.position.x, target_pos.y), agent.position, is_zombie)
			target_pos = clamped
		agent.position = target_pos
		# Walked up to the waypoint: count it even if jostling left them a pixel short.
		if step_len >= dist:
			agent.path_index += 1

	if grid != null:
		grid.move(agent, agent.position)

	if not is_zombie and agent.stats.state_name == &"FLEE_TO_SHELTER" and town != null:
		var shelter: BuildingZone = agent.target_building
		if shelter != null and is_instance_valid(shelter) and not shelter.is_breached() and shelter.can_enter():
			var targeting_shelter: bool = (
				not agent.path.is_empty()
				and shelter.floor_at(agent.path[agent.path.size() - 1]) == agent.floor_index
			)
			var past_door: bool = (
				shelter.contains(agent.position)
				and town.nav_grid.world_to_tile(agent.position) != shelter.door_tile
			)
			if targeting_shelter and past_door and shelter.enter(agent):
				agent.current_building = shelter
				agent.target_building = null
				agent.stats.state_name = &"SHELTERED"
				agent.path = PackedVector2Array()
				agent.path_index = 0
		else:
			agent.target_building = null


func _compute_separation(agent: Agent, grid: SpatialGrid) -> Vector2:
	if grid == null:
		return Vector2.ZERO
	var neighbors: Array[Node2D] = grid.query_radius(agent.position, SEPARATION_RADIUS_PX, -1)
	var push: Vector2 = Vector2.ZERO
	for node: Node2D in neighbors:
		if node == null or not is_instance_valid(node) or node == agent or not (node is Agent):
			continue
		var other: Agent = node as Agent
		if other.stats == null or other.stats.hp <= 0.0 or other.stats.is_converting:
			continue
		var diff: Vector2 = agent.position - other.position
		var d_sq: float = diff.length_squared()
		if d_sq > 0.0001:
			push += diff / maxf(sqrt(d_sq), 1.0)
	if push.length_squared() > 1.0:
		push = push.normalized()
	return push
