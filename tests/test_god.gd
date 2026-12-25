extends RefCounted

## God powers: targeting, effects, limits, counting, and log text, exercised without any UI.

const TIME: String = "Day 006 14:00"

var _runner: Node = null
var _town: TownMap = null
var _grid: SpatialGrid = null
var _sound: SoundManager = null
var _supplies: SupplyManager = null
var _god: GodPowers = null
var _cfg: SimConfigNode = null
var _rng := RandomNumberGenerator.new()
var _agents: Array[Agent] = []
var _origin: Vector2 = Vector2.ZERO
var _fake_population: int = -1


func run(runner: Node) -> bool:
	_runner = runner
	_rng.seed = 2026
	_town = TownMap.new()
	_town.generate_town(20261221)
	_origin = _town.nav_grid.tile_to_world(Vector2i(90, 47))

	_test_sound()
	_test_lightning()
	_test_crates()
	_test_crate_ring()
	_test_send_survivors()
	_test_infect()
	_test_doors()
	_test_log_and_count()

	_end_scene()
	_town.free()
	return true


func _new_scene() -> void:
	_end_scene()
	_grid = SpatialGrid.new(64.0)
	_sound = SoundManager.new()
	_supplies = SupplyManager.new()
	_cfg = SimConfigNode.new()
	_god = GodPowers.new()
	_god.setup(_town, _grid, _sound, _supplies, _spawn, _count)
	_fake_population = -1


func _end_scene() -> void:
	for agent: Agent in _agents:
		agent.free()
	_agents.clear()
	for node: Variant in [_sound, _supplies, _cfg]:
		if node != null:
			(node as Node).free()
	_sound = null
	_supplies = null
	_cfg = null


func _spawn(world_pos: Vector2, role: int) -> Agent:
	var agent := Agent.new()
	agent.setup(_agents.size() + 1, role, _rng)
	agent.position = world_pos
	_agents.append(agent)
	_grid.insert(agent, world_pos)
	return agent


func _count() -> int:
	if _fake_population >= 0:
		return _fake_population
	return _agents.size()


func _cast(power: int, world_pos: Vector2, time_text: String = TIME) -> Dictionary:
	return _god.cast(power, world_pos, 20.0, _cfg, time_text, _rng)


func _decide_ctx() -> Dictionary:
	return {"town": _town, "grid": _grid, "sound": _sound, "config": _cfg, "is_night": false, "rng": _rng}


func _test_sound() -> void:
	_new_scene()
	var zombie := _spawn(_origin + Vector2(600.0, 0.0), AgentStats.Role.ZOMBIE)
	_cast(GodPowers.Power.SOUND, _origin)
	ZombieFSM.decide(zombie, _decide_ctx())
	_runner.assert_eq(zombie.stats.state_name, &"INVESTIGATE_SOUND", "sound lures a distant zombie")
	_cfg.noise_multiplier = 2.0
	var target: Dictionary = _god.resolve_target(GodPowers.Power.SOUND, _origin, 20.0, _cfg)
	_runner.assert_eq(target["radius"], 1400.0, "sound ring shows the scaled radius")


func _test_lightning() -> void:
	_new_scene()
	var near_human := _spawn(_origin + Vector2(47.0, 0.0), AgentStats.Role.CIVILIAN)
	var near_zombie := _spawn(_origin + Vector2(-47.0, 0.0), AgentStats.Role.ZOMBIE)
	var far_human := _spawn(_origin + Vector2(49.0, 0.0), AgentStats.Role.CIVILIAN)
	var turning := _spawn(_origin, AgentStats.Role.CIVILIAN)
	turning.stats.is_infected = true
	turning.stats.is_converting = true
	turning.stats.hp = 0.0
	var causes: Array = []
	var on_death := func(_agent: Node2D, cause: StringName) -> void: causes.append(cause)
	SimEvents.agent_died.connect(on_death)
	var result: Dictionary = _cast(GodPowers.Power.LIGHTNING, _origin)
	SimEvents.agent_died.disconnect(on_death)
	_runner.assert_eq(near_human.stats.hp, 0.0, "lightning kills everyone in 48px: human")
	_runner.assert_eq(near_zombie.stats.hp, 0.0, "lightning kills everyone in 48px: zombie")
	_runner.assert_eq(far_human.stats.hp, far_human.stats.max_hp, "lightning spares whoever is at 49px")
	_runner.assert_eq(causes, [&"lightning", &"lightning", &"lightning"], "each victim dies of lightning")
	_runner.assert_true(String(result["text"]).contains("2 人、1 隻殭屍死亡"), "lightning log counts the dead")
	_runner.assert_eq(turning.stats.is_converting, false, "lightning stops conversion")
	_runner.assert_eq(turning.tick_conversion(5.0, AgentStats.Mutation.NORMAL, 1.0), false, "a struck body never rises")
	var sounds := _sound.get_active_sounds()
	_runner.assert_eq(sounds[0]["kind"] if not sounds.is_empty() else null, &"thunder", "lightning is followed by thunder")

	_new_scene()
	var house: BuildingZone = _town.get_buildings_by_type(BuildingZone.BuildingType.HOUSE)[0]
	var hp_before: float = house.door_hp
	_cast(GodPowers.Power.LIGHTNING, house.door_world_pos)
	_runner.assert_eq(house.door_hp, hp_before, "lightning leaves doors alone")

	_new_scene()
	for _i in range(50):
		_cast(GodPowers.Power.SOUND, _origin)
		_cast(GodPowers.Power.LIGHTNING, _origin)
	_runner.assert_eq(_sound.get_active_sounds().size(), 2, "repeated casts while paused do not pile up")


func _water_pos() -> Vector2:
	for x in range(TownMap.BRIDGE_X_START, TownMap.BRIDGE_X_END):
		var tile := Vector2i(x, 65)
		if _town.nav_grid.human_astar.is_point_solid(tile):
			return _town.nav_grid.tile_to_world(tile)
	return Vector2.ZERO


func _test_crates() -> void:
	_new_scene()
	for bad: Vector2 in [_water_pos(), _town.nav_grid.tile_to_world(Vector2i.ZERO), Vector2(-500.0, -500.0)]:
		for power: int in [GodPowers.Power.WEAPON_DROP, GodPowers.Power.MEDICINE_DROP, GodPowers.Power.SEND_SURVIVORS]:
			var result: Dictionary = _cast(power, bad)
			_runner.assert_eq(result["ok"], false, "crates need walkable ground: %d at %s" % [power, str(bad)])
	_runner.assert_eq(_supplies.drops.size(), 0, "no crate lands on bad ground")
	_runner.assert_eq(_agents.size(), 0, "nobody arrives on bad ground")
	_runner.assert_eq(_god.intervention_count, 0, "rejected casts are not counted")

	_cast(GodPowers.Power.WEAPON_DROP, _origin)
	_cast(GodPowers.Power.MEDICINE_DROP, _origin)
	_runner.assert_eq(_supplies.drops.size(), 2, "both crate powers drop a crate")
	if _supplies.drops.size() == 2:
		_runner.assert_eq(_supplies.drops[0].kind, SupplyDrop.Kind.WEAPON, "weapon power drops weapons")
		_runner.assert_eq(_supplies.drops[1].kind, SupplyDrop.Kind.MEDICINE, "medicine power drops medicine")


func _test_crate_ring() -> void:
	_new_scene()
	_runner.assert_eq(_god.resolve_target(GodPowers.Power.WEAPON_DROP, _origin, 41.0, _cfg)["radius"], 41.0, "crate ring stays visible when zoomed out")
	_runner.assert_eq(_god.resolve_target(GodPowers.Power.MEDICINE_DROP, _origin, 4.0, _cfg)["radius"], 8.0, "crate ring never shrinks inside the crate")


func _test_send_survivors() -> void:
	_new_scene()
	_cfg.armed_ratio = 0.0
	_cast(GodPowers.Power.SEND_SURVIVORS, _origin)
	_runner.assert_eq(_agents.size(), 10, "sends ten survivors")
	var all_civilians := true
	var all_close := true
	for agent: Agent in _agents:
		all_civilians = all_civilians and agent.stats.role == AgentStats.Role.CIVILIAN
		all_close = all_close and agent.position.distance_to(_origin) <= 32.0
	_runner.assert_true(all_civilians, "armed_ratio 0 sends only civilians")
	_runner.assert_true(all_close, "arrivals stay within 32px")

	_new_scene()
	_fake_population = 995
	_cast(GodPowers.Power.SEND_SURVIVORS, _origin)
	_runner.assert_eq(_agents.size(), 5, "sending stops at 1000: only 5 join at 995")
	_fake_population = 1000
	var full: Dictionary = _cast(GodPowers.Power.SEND_SURVIVORS, _origin)
	_runner.assert_eq(full["ok"], false, "sending stops at 1000: nobody joins when full")
	_runner.assert_eq(full["text"], "人數已達上限 1000，沒有人能再加入", "the log says why")
	_runner.assert_eq(_god.resolve_target(GodPowers.Power.SEND_SURVIVORS, _origin, 20.0, _cfg)["valid"], false, "ring is grey when full")


func _test_infect() -> void:
	_new_scene()
	var zombie := _spawn(_origin + Vector2(2.0, 0.0), AgentStats.Role.ZOMBIE)
	var sick := _spawn(_origin + Vector2(4.0, 0.0), AgentStats.Role.CIVILIAN)
	sick.stats.is_infected = true
	var healthy := _spawn(_origin + Vector2(8.0, 0.0), AgentStats.Role.CIVILIAN)
	var result: Dictionary = _cast(GodPowers.Power.INFECT, _origin)
	_runner.assert_eq(healthy.stats.is_infected, true, "infect picks the nearest healthy human")
	_runner.assert_eq(healthy.stats.hp, healthy.stats.max_hp, "infection does no damage")
	_runner.assert_eq(zombie.stats.is_infected, false, "zombies are not infection targets")
	_runner.assert_true(String(result["text"]).contains(healthy.stats.display_name), "infection log names the victim")
	_runner.assert_eq(_cast(GodPowers.Power.INFECT, _origin)["ok"], false, "nobody left to infect here")


func _test_doors() -> void:
	_new_scene()
	var house: BuildingZone = _town.get_buildings_by_type(BuildingZone.BuildingType.HOUSE)[1]
	var door: Vector2 = house.door_world_pos
	_runner.assert_eq(_cast(GodPowers.Power.REPAIR_DOOR, door)["ok"], false, "repair ignores intact doors")

	var causes: Array = []
	var on_breach := func(_bid: int, _bname: String, cause: StringName) -> void: causes.append(cause)
	SimEvents.building_breached.connect(on_breach)
	var broke: Dictionary = _cast(GodPowers.Power.BREAK_DOOR, door)
	SimEvents.building_breached.disconnect(on_breach)
	_runner.assert_eq(broke["ok"], true, "break destroys an intact door")
	_runner.assert_eq(causes, [&"god"], "break reports god as the cause")
	var sounds := _sound.get_active_sounds()
	_runner.assert_eq(sounds[0]["kind"] if not sounds.is_empty() else null, &"breach", "breaking a door makes a breach sound")
	_runner.assert_eq(_cast(GodPowers.Power.BREAK_DOOR, door)["ok"], false, "break ignores broken doors")

	var zombie := _spawn(door, AgentStats.Role.ZOMBIE)
	zombie.path = PackedVector2Array([door + Vector2(0.0, 64.0)])
	var turning := _spawn(door, AgentStats.Role.CIVILIAN)
	turning.stats.is_converting = true
	turning.stats.hp = 0.0
	_runner.assert_eq(_cast(GodPowers.Power.REPAIR_DOOR, door)["ok"], true, "repair closes a broken door")
	var outside: Vector2i = house.get_outside_door_tile()
	_runner.assert_eq(_town.nav_grid.world_to_tile(zombie.position), outside, "repair pushes a zombie off the door tile")
	_runner.assert_true(zombie.path.is_empty(), "the pushed zombie forgets its path")
	_runner.assert_eq(_town.nav_grid.world_to_tile(turning.position), outside, "a body about to turn is pushed out too")
	_runner.assert_true(zombie in _grid.query_radius(_town.nav_grid.tile_to_world(outside), 4.0), "the grid follows the push")


func _test_log_and_count() -> void:
	_new_scene()
	_spawn(_origin, AgentStats.Role.CIVILIAN)
	var first: Dictionary = _cast(GodPowers.Power.LIGHTNING, _origin)
	_spawn(_origin, AgentStats.Role.ZOMBIE)
	var second: Dictionary = _cast(GodPowers.Power.LIGHTNING, _origin)
	_runner.assert_eq(second["log_key"], first["log_key"], "same place and hour share one log line")
	_runner.assert_true(String(second["text"]).contains("1 人、1 隻殭屍死亡"), "the shared line adds up the dead")
	_runner.assert_true(String(second["text"]).ends_with("（2 次）"), "the shared line counts the casts")
	var later: Dictionary = _cast(GodPowers.Power.LIGHTNING, _origin, "Day 006 15:00")
	_runner.assert_true(later["log_key"] != first["log_key"], "a new hour starts a new line")
	_runner.assert_true(not String(later["text"]).contains("次）"), "the new line starts from one")

	_new_scene()
	_cast(GodPowers.Power.SOUND, _origin)
	_cast(GodPowers.Power.WEAPON_DROP, _origin)
	_cast(GodPowers.Power.LIGHTNING, _origin)
	_cast(GodPowers.Power.INFECT, _origin)
	_cast(GodPowers.Power.OBSERVE, _origin)
	_runner.assert_eq(_god.intervention_count, 3, "only effective casts are counted")
	_god.reset()
	_runner.assert_eq(_god.intervention_count, 0, "reset zeroes the count")
