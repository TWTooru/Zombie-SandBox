extends RefCounted

## Fleeing survivors only run for doors they can reach before the zombies, and away from all of them.

var _runner: Node = null
var _town: TownMap = null
var _rng := RandomNumberGenerator.new()
var _next_id: int = 0


func run(runner: Node) -> bool:
	_runner = runner
	_rng.seed = 909
	_town = TownMap.new()
	_town.generate_town(20261221)

	_test_door_choice()
	_test_group()
	_test_crowded_waypoint()

	_town.free()
	return true


func _agent(role: int, pos: Vector2, grid: SpatialGrid) -> Agent:
	_next_id += 1
	var agent := Agent.new()
	agent.setup(_next_id, role, _rng)
	agent.position = pos
	grid.insert(agent, pos)
	return agent


func _ctx(grid: SpatialGrid) -> Dictionary:
	return {"town": _town, "grid": grid, "sound": null, "config": null, "is_night": false, "rng": _rng}


## A house whose door is the closest shelter for someone standing 100px straight out from it.
func _house_with_clear_approach() -> BuildingZone:
	for house: BuildingZone in _town.get_buildings_by_type(BuildingZone.BuildingType.HOUSE):
		var spot: Vector2 = house.get_outside_door_world_pos() + Vector2(house.door_outward) * 100.0
		if _town.nav_grid.human_astar.is_point_solid(_town.nav_grid.world_to_tile(spot)):
			continue
		var grid := SpatialGrid.new(64.0)
		var probe := _agent(AgentStats.Role.CIVILIAN, spot, grid)
		var found: BuildingZone = SurvivorFSM.find_safe_shelter(probe, _town, grid, false)
		var indoors := false
		for b: BuildingZone in _town.buildings:
			indoors = indoors or b.world_rect.has_point(spot)
		probe.free()
		if found == house and not indoors:
			return house
	return null


func _test_door_choice() -> void:
	var house: BuildingZone = _house_with_clear_approach()
	_runner.assert_true(house != null, "a house with a clear approach exists")
	if house == null:
		return
	var outward := Vector2(house.door_outward)
	var me_pos: Vector2 = house.get_outside_door_world_pos() + outward * 100.0
	var cases: Array = [
		["zombie at the door rules it out", house.get_outside_door_world_pos(), false],
		["zombie on the way rules it out", me_pos - outward * 40.0, false],
		["zombie behind does not matter", me_pos + outward * 60.0, true],
	]
	for case: Array in cases:
		var label: String = case[0]
		var grid := SpatialGrid.new(64.0)
		var me := _agent(AgentStats.Role.CIVILIAN, me_pos, grid)
		var zombie := _agent(AgentStats.Role.ZOMBIE, case[1], grid)
		var reachable: bool = SurvivorFSM.is_door_reachable_first(me, house, [zombie] as Array[Agent], false, 1.0)
		_runner.assert_eq(reachable, case[2], label)
		SurvivorFSM.decide(me, _ctx(grid))
		_runner.assert_eq(me.stats.state_name, &"FLEE_TO_SHELTER", label + ": flees")
		_runner.assert_eq(me.target_building == house, case[2], label + ": shelter choice")
		me.free()
		zombie.free()


func _test_group() -> void:
	for b: BuildingZone in _town.buildings:
		b.door_hp = 0.0
	var grid := SpatialGrid.new(64.0)
	var spot: Vector2 = _town.nav_grid.tile_to_world(Vector2i(90, 47))
	var me := _agent(AgentStats.Role.CIVILIAN, spot, grid)
	var left := _agent(AgentStats.Role.ZOMBIE, spot + Vector2(-40.0, 0.0), grid)
	var above := _agent(AgentStats.Role.ZOMBIE, spot + Vector2(0.0, -50.0), grid)
	SurvivorFSM.decide(me, _ctx(grid))
	_runner.assert_true(not me.path.is_empty(), "flees from the whole group: has a path")
	if not me.path.is_empty():
		var end: Vector2 = me.path[me.path.size() - 1]
		_runner.assert_true(end.distance_to(left.position) > spot.distance_to(left.position), "flees from the whole group: away from the left one")
		_runner.assert_true(end.distance_to(above.position) > spot.distance_to(above.position), "flees from the whole group: away from the upper one")
	for agent: Agent in [me, left, above]:
		agent.free()
	for b: BuildingZone in _town.buildings:
		b.repair_door()


## Being jostled must not leave someone circling a waypoint they have walked to.
func _test_crowded_waypoint() -> void:
	var grid := SpatialGrid.new(64.0)
	var sched := AIScheduler.new()
	var corner: Vector2 = _town.nav_grid.tile_to_world(Vector2i(90, 47))
	var walker := _agent(AgentStats.Role.CIVILIAN, corner - Vector2(4.0, 0.0), grid)
	var bystander := _agent(AgentStats.Role.CIVILIAN, corner + Vector2(3.0, 2.0), grid)
	walker.stats.fitness = 0.5  # 48px a second: 4.8px in one sub-step
	sched.register_agent(walker)
	walker.path = PackedVector2Array([corner, corner + Vector2(0.0, -48.0)])
	sched.step_simulation(0.1, 0.0, {"town": _town, "grid": grid, "rng": _rng})
	_runner.assert_eq(walker.path_index, 1, "a jostled walker still passes the waypoint")
	walker.free()
	bystander.free()
