class_name GodPowers
extends RefCounted

## The unlimited god powers: what each one would hit, what it does to the world, and how it is logged.
## Powers only change the world; how anyone reacts is left to the NPC rules.

enum Power {
	OBSERVE = 0,
	SOUND = 1,
	LIGHTNING = 2,
	WEAPON_DROP = 3,
	MEDICINE_DROP = 4,
	SEND_SURVIVORS = 5,
	INFECT = 6,
	REPAIR_DOOR = 7,
	BREAK_DOOR = 8,
}

const LIGHTNING_RADIUS_PX: float = 48.0
const SURVIVORS_PER_CAST: int = 10
const SURVIVOR_SPREAD_PX: float = 32.0
const MAX_POPULATION: int = 1000
const DOOR_PICK_PX: float = 24.0
const CRATE_MARK_RADIUS_PX: float = 8.0

var intervention_count: int = 0

var _town: TownMap = null
var _grid: SpatialGrid = null
var _sound: SoundManager = null
var _supplies: SupplyManager = null
var _spawn_survivor: Callable
var _count_population: Callable
var _log_time: String = ""
var _log_totals: Dictionary = {}


## spawn_survivor(world_pos: Vector2, role: int) -> Agent; count_population() -> int.
func setup(
	town: TownMap,
	grid: SpatialGrid,
	sound: SoundManager,
	supplies: SupplyManager,
	spawn_survivor: Callable,
	count_population: Callable
) -> void:
	_town = town
	_grid = grid
	_sound = sound
	_supplies = supplies
	_spawn_survivor = spawn_survivor
	_count_population = count_population


func reset() -> void:
	intervention_count = 0
	_log_time = ""
	_log_totals.clear()


## Describes what a cast at world_pos would act on. Shared by the cursor and cast() so they never disagree.
func resolve_target(power: int, world_pos: Vector2, pick_radius: float, cfg: SimConfigNode) -> Dictionary:
	var target := {"valid": false, "pos": world_pos, "radius": pick_radius, "agent": null, "building": null}
	match power:
		Power.SOUND:
			var noise_mult: float = cfg.noise_multiplier if cfg != null else 1.0
			target["radius"] = float(SoundManager.PRESETS[&"divine"]["base_radius"]) * noise_mult
			target["valid"] = _is_in_map(world_pos)
		Power.LIGHTNING:
			target["radius"] = LIGHTNING_RADIUS_PX
			target["valid"] = _is_in_map(world_pos)
		Power.WEAPON_DROP, Power.MEDICINE_DROP:
			target["radius"] = maxf(CRATE_MARK_RADIUS_PX, pick_radius)
			target["valid"] = _can_stand_at(world_pos)
		Power.SEND_SURVIVORS:
			target["radius"] = SURVIVOR_SPREAD_PX
			target["valid"] = _can_stand_at(world_pos) and int(_count_population.call()) < MAX_POPULATION
		Power.INFECT:
			var victim: Agent = _nearest_healthy_human(world_pos, pick_radius)
			if victim != null:
				target["agent"] = victim
				target["pos"] = victim.position
				target["valid"] = true
		Power.REPAIR_DOOR, Power.BREAK_DOOR:
			# Doors are in the street plan, whichever floor is being looked at.
			var building: BuildingZone = _nearest_door(_town.street_pos(world_pos), pick_radius, power == Power.REPAIR_DOOR)
			if building != null:
				target["building"] = building
				target["pos"] = building.door_world_pos
				target["valid"] = true
	return target


## Performs a power. Returns ok, log_key, and text (empty text means nothing to log).
func cast(
	power: int,
	world_pos: Vector2,
	pick_radius: float,
	cfg: SimConfigNode,
	time_text: String,
	rng: RandomNumberGenerator
) -> Dictionary:
	if time_text != _log_time:
		_log_time = time_text
		_log_totals.clear()

	var target: Dictionary = resolve_target(power, world_pos, pick_radius, cfg)
	if not target["valid"]:
		if power == Power.SEND_SURVIVORS and _can_stand_at(world_pos):
			return {"ok": false, "log_key": "%s|%d|full" % [time_text, power], "text": "人數已達上限 %d，沒有人能再加入" % MAX_POPULATION}
		return {"ok": false, "log_key": "", "text": ""}

	var pos: Vector2 = target["pos"]
	var noise_mult: float = cfg.noise_multiplier if cfg != null else 1.0
	var building: BuildingZone = target["building"]
	var place: String = building.building_name if building != null else _town.nearest_place_name(_town.street_pos(pos))
	var subject: String = place
	var amounts := {"humans": 0, "zombies": 0, "arrivals": 0}

	match power:
		Power.SOUND:
			_sound.emit_noise(pos, &"divine", noise_mult)
		Power.LIGHTNING:
			_strike(pos, noise_mult, amounts)
		Power.WEAPON_DROP:
			_supplies.add_drop(SupplyDrop.Kind.WEAPON, pos)
		Power.MEDICINE_DROP:
			_supplies.add_drop(SupplyDrop.Kind.MEDICINE, pos)
		Power.SEND_SURVIVORS:
			amounts["arrivals"] = _send_survivors(pos, cfg, rng)
		Power.INFECT:
			var victim: Agent = target["agent"]
			# A null rng makes the infection roll certain.
			victim.apply_bite_or_damage(0.0, true, 1.0, null)
			subject = str(victim.stats.agent_id)
			place = victim.stats.display_name
		Power.REPAIR_DOOR:
			_town.repair_building_door(building)
			push_off_door_tile(building)
		Power.BREAK_DOOR:
			_town.damage_building_door(building, building.door_hp, &"god")
			_sound.emit_noise(building.door_world_pos, &"breach", noise_mult)

	intervention_count += 1
	var key: String = "%s|%d|%s" % [time_text, power, subject]
	return {"ok": true, "log_key": key, "text": _log_text(power, key, place, amounts)}


func _log_text(power: int, key: String, place: String, amounts: Dictionary) -> String:
	var total: Dictionary = _log_totals.get(key, {"casts": 0, "humans": 0, "zombies": 0, "arrivals": 0})
	total["casts"] += 1
	for field: String in amounts:
		total[field] += amounts[field]
	_log_totals[key] = total

	var text: String = ""
	match power:
		Power.SOUND:
			text = "神蹟：在%s附近發出巨響" % place
		Power.LIGHTNING:
			text = "神蹟：落雷擊中%s附近，%d 人、%d 隻殭屍死亡" % [place, total["humans"], total["zombies"]]
		Power.WEAPON_DROP:
			text = "神蹟：武器箱落在%s附近" % place
		Power.MEDICINE_DROP:
			text = "神蹟：醫藥箱落在%s附近" % place
		Power.SEND_SURVIVORS:
			text = "神蹟：%d 名倖存者抵達%s附近" % [total["arrivals"], place]
		Power.INFECT:
			text = "神蹟：%s 遭到感染" % place
		Power.REPAIR_DOOR:
			text = "神蹟：%s的大門被修復" % place
		Power.BREAK_DOOR:
			text = "神蹟：%s的大門被破壞" % place
	if total["casts"] > 1:
		text += "（%d 次）" % total["casts"]
	return text


## Kills everyone in the strike radius, including bodies that were about to turn.
func _strike(pos: Vector2, noise_mult: float, amounts: Dictionary) -> void:
	for node: Node2D in _grid.query_radius(pos, LIGHTNING_RADIUS_PX, -1):
		var agent := node as Agent
		if agent == null or agent.stats == null or (agent.stats.hp <= 0.0 and not agent.stats.is_converting):
			continue
		amounts["zombies" if agent.stats.role == AgentStats.Role.ZOMBIE else "humans"] += 1
		agent.smite()
	_sound.emit_noise(pos, &"thunder", noise_mult)


func _send_survivors(pos: Vector2, cfg: SimConfigNode, rng: RandomNumberGenerator) -> int:
	var armed_ratio: float = cfg.armed_ratio if cfg != null else SimConfigNode.DEFAULT_ARMED_RATIO
	var arrivals: int = mini(SURVIVORS_PER_CAST, MAX_POPULATION - int(_count_population.call()))
	for _i in range(arrivals):
		var offset := Vector2.from_angle(rng.randf_range(0.0, TAU)) * sqrt(rng.randf()) * SURVIVOR_SPREAD_PX
		var spot: Vector2 = _town.nav_grid.clamp_to_walkable(pos + offset, pos, false)
		var role: int = AgentStats.Role.ARMED if rng.randf() < armed_ratio else AgentStats.Role.CIVILIAN
		_spawn_survivor.call(spot, role)
	return arrivals


## A repaired door is solid to zombies, so anyone who is or is about to become one must not stand in it.
func push_off_door_tile(building: BuildingZone) -> void:
	var outside: Vector2 = _town.nav_grid.tile_to_world(building.get_outside_door_tile())
	for node: Node2D in _grid.query_radius(building.door_world_pos, float(TownMap.TILE_SIZE), -1):
		var agent := node as Agent
		if agent == null or agent.stats == null:
			continue
		if agent.stats.role != AgentStats.Role.ZOMBIE and not agent.stats.is_converting:
			continue
		if _town.nav_grid.world_to_tile(agent.position) != building.door_tile:
			continue
		agent.position = outside
		agent.path = PackedVector2Array()
		agent.path_index = 0
		_grid.move(agent, outside)


func _nearest_healthy_human(world_pos: Vector2, radius: float) -> Agent:
	var best: Agent = null
	var best_dist_sq: float = INF
	for node: Node2D in _grid.query_radius(world_pos, radius, -1):
		var agent := node as Agent
		if agent == null or agent.stats == null or agent.stats.role == AgentStats.Role.ZOMBIE:
			continue
		if agent.stats.hp <= 0.0 or agent.stats.is_converting or agent.stats.is_infected:
			continue
		if not _town.is_seen(agent.floor_index, agent.position):
			continue
		var d_sq: float = agent.position.distance_squared_to(world_pos)
		if d_sq < best_dist_sq:
			best_dist_sq = d_sq
			best = agent
	return best


## Nearest door a repair (damaged) or a break (still standing) would actually change.
func _nearest_door(world_pos: Vector2, pick_radius: float, for_repair: bool) -> BuildingZone:
	var reach: float = maxf(DOOR_PICK_PX, pick_radius)
	var best: BuildingZone = null
	var best_dist_sq: float = reach * reach
	for b: BuildingZone in _town.buildings:
		var usable: bool = b.door_hp < b.max_door_hp if for_repair else not b.is_breached()
		if not usable:
			continue
		var d_sq: float = b.door_world_pos.distance_squared_to(world_pos)
		if d_sq <= best_dist_sq:
			best_dist_sq = d_sq
			best = b
	return best


func _is_in_map(world_pos: Vector2) -> bool:
	var size := Vector2(_town.nav_grid.width, _town.nav_grid.height) * float(_town.nav_grid.tile_size)
	return Rect2(Vector2.ZERO, size).has_point(world_pos)


## Bounds are checked first: world_to_tile() would clamp an outside point back onto the map edge.
func _can_stand_at(world_pos: Vector2) -> bool:
	return _is_in_map(world_pos) and not _town.nav_grid.human_astar.is_point_solid(_town.nav_grid.world_to_tile(world_pos))
