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
	_test_route_around_walls()
	_test_no_step_back()
	_test_group()
	_test_cornered_indoors()
	_test_gap_in_the_ring()
	_test_hears_through_walls()
	_test_no_dithering()
	_test_shock()
	_test_blind_panic()
	_test_hopeless_backs_off()
	_test_crowded_waypoint()

	_town.free()
	return true


func _agent(role: int, pos: Vector2, grid: SpatialGrid) -> Agent:
	_next_id += 1
	var agent := Agent.new()
	agent.setup(_next_id, role, _rng)
	agent.stats.nerve = 0.9  # cool-headed unless a test says otherwise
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


## The straight line to a door can be clear while the walk around the walls goes right past a zombie.
func _test_route_around_walls() -> void:
	var found := false
	for house: BuildingZone in _town.get_buildings_by_type(BuildingZone.BuildingType.HOUSE):
		# Stand behind the house, so the way to its door leads around a corner.
		var back: Vector2 = house.world_rect.get_center() - Vector2(house.door_outward) * (house.world_rect.size * 0.5 + Vector2(24.0, 24.0))
		if _town.nav_grid.human_astar.is_point_solid(_town.nav_grid.world_to_tile(back)):
			continue
		# The same draw decide() will make, so this is the walk it would actually take.
		var saved_state: int = _rng.state
		var route: PackedVector2Array = _town.nav_grid.find_world_path(back, house.random_interior_world_pos(_rng, TownMap.TILE_SIZE), false)
		_rng.state = saved_state
		var grid := SpatialGrid.new(64.0)
		var me := _agent(AgentStats.Role.CIVILIAN, back, grid)
		saved_state = _rng.state
		route = _town.nav_grid.find_world_path(back, house.random_interior_world_pos(_rng, TownMap.TILE_SIZE), false)
		_rng.state = saved_state
		for point: Vector2 in route:
			var dist: float = back.distance_to(point)
			if dist < 70.0 or dist > 140.0 or TownMap.is_wall_occluded(back, point, _town):
				continue
			var before_zombie: int = _rng.state
			var zombie := _agent(AgentStats.Role.ZOMBIE, point, grid)
			_rng.state = before_zombie
			var straight_ok: bool = SurvivorFSM.is_door_reachable_first(me, house, [zombie] as Array[Agent], false, 1.0)
			if straight_ok and SurvivorFSM.find_safe_shelter(me, _town, grid, false) == house:
				found = true
				SurvivorFSM.decide(me, _ctx(grid))
				var closest := INF
				for step: Vector2 in me.path:
					closest = minf(closest, step.distance_to(point))
				_runner.assert_true(closest > 32.0, "a route past a zombie is not taken (came within %d)" % int(closest))
			grid.remove(zombie)
			zombie.free()
			if found:
				break
		me.free()
		if found:
			break
	_runner.assert_true(found, "a house exists whose way round passes a zombie")


## A new escape path must not begin by walking back to the middle of the tile, towards the zombie.
func _test_no_step_back() -> void:
	var spot: Vector2 = _town.nav_grid.tile_to_world(Vector2i(100, 47)) + Vector2(6.0, 0.0)
	var grid := SpatialGrid.new(64.0)
	var me := _agent(AgentStats.Role.CIVILIAN, spot, grid)
	var zombie := _agent(AgentStats.Role.ZOMBIE, spot + Vector2(-50.0, 0.0), grid)
	SurvivorFSM.decide(me, _ctx(grid))
	_runner.assert_true(me.path.size() > 0, "no step back: has a path")
	if me.path.size() > 0:
		_runner.assert_true(me.path[0].x >= spot.x, "no step back towards the zombie")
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


## How directly the next step heads at the zombie: 1 is straight at it.
func _heading_at(me: Agent, zombie: Agent) -> float:
	for i: int in range(me.path_index, me.path.size()):
		# The first point can be the spot they are standing on.
		if me.path[i].distance_to(me.position) > 2.0:
			return (me.path[i] - me.position).normalized().dot((zombie.position - me.position).normalized())
	return -1.0


## Someone deep in a room does not run for the door through the zombie standing in between.
func _test_cornered_indoors() -> void:
	var tried: int = 0
	for house: BuildingZone in _town.get_buildings_by_type(BuildingZone.BuildingType.HOUSE).slice(0, 12):
		house.door_hp = 0.0
		var inside_door: Vector2 = house.get_inside_door_world_pos()
		var spot: Vector2 = inside_door
		for tile: Vector2i in house.interior_tiles:
			var pos: Vector2 = _town.nav_grid.tile_to_world(tile)
			var inward: Vector2 = (pos - inside_door) * -Vector2(house.door_outward)
			if pos.distance_to(inside_door) < 72.0 and inward.x + inward.y >= 32.0 and pos.distance_to(inside_door) > spot.distance_to(inside_door):
				spot = pos
		if spot.distance_to(inside_door) >= 40.0:
			tried += 1
			var grid := SpatialGrid.new(64.0)
			var me := _agent(AgentStats.Role.CIVILIAN, spot, grid)
			var zombie := _agent(AgentStats.Role.ZOMBIE, spot.move_toward(inside_door, 26.0), grid)
			SurvivorFSM.decide(me, _ctx(grid))
			_runner.assert_true(not me.path.is_empty(), "cornered indoors: keeps moving")
			_runner.assert_true(_heading_at(me, zombie) <= 0.5, "cornered indoors: not into the zombie (%.2f)" % _heading_at(me, zombie))
			me.free()
			zombie.free()
		house.repair_door()
	_runner.assert_true(tried >= 3, "cornered indoors: found rooms to try")


## A tile with nothing solid within `reach` tiles of it.
func _open_ground(reach: int) -> Vector2i:
	for x: int in range(20, 240, 3):
		for y: int in range(20, 160, 3):
			var clear := true
			for dx: int in range(-reach, reach + 1):
				for dy: int in range(-reach, reach + 1):
					clear = clear and not _town.nav_grid.human_astar.is_point_solid(Vector2i(x + dx, y + dy))
			if clear:
				return Vector2i(x, y)
	_runner.assert_true(false, "open ground exists")
	return Vector2i(90, 47)


## Nearly surrounded in the open: out through the gap, whichever way it lies.
func _test_gap_in_the_ring() -> void:
	for b: BuildingZone in _town.buildings:
		b.door_hp = 0.0
	var spot: Vector2 = _town.nav_grid.tile_to_world(_open_ground(7))
	for turn: int in range(4):
		var grid := SpatialGrid.new(64.0)
		var me := _agent(AgentStats.Role.CIVILIAN, spot, grid)
		var gap: Vector2 = Vector2.RIGHT.rotated(turn * PI * 0.5)
		var ring: Array[Agent] = []
		for i: int in range(1, 8):
			if i != 1 and i != 7:
				ring.append(_agent(AgentStats.Role.ZOMBIE, spot + gap.rotated(i * PI * 0.25) * 30.0, grid))
		SurvivorFSM.decide(me, _ctx(grid))
		_runner.assert_true(not me.path.is_empty(), "gap in the ring: has a path")
		for zombie: Agent in ring:
			_runner.assert_true(_heading_at(me, zombie) <= 0.5, "gap in the ring: not into a zombie (%.2f)" % _heading_at(me, zombie))
			zombie.free()
		me.free()
	for b: BuildingZone in _town.buildings:
		b.repair_door()


## Chased out of a room, nobody runs into the zombie they can hear scratching right outside the door.
func _test_hears_through_walls() -> void:
	var house: BuildingZone = _house_with_clear_approach()
	var outward := Vector2(house.door_outward)
	var inside_door: Vector2 = house.get_inside_door_world_pos()
	for outside: bool in [false, true]:
		var grid := SpatialGrid.new(64.0)
		var me := _agent(AgentStats.Role.CIVILIAN, inside_door, grid)
		var chaser := _agent(AgentStats.Role.ZOMBIE, inside_door - outward * 60.0, grid)
		var lurker: Agent = null
		if outside:
			lurker = _agent(AgentStats.Role.ZOMBIE, house.get_outside_door_world_pos(), grid)
			_runner.assert_true(TownMap.is_wall_occluded(me.position, lurker.position, _town), "hears: the wall hides the one outside")
		SurvivorFSM.decide(me, _ctx(grid))
		var toward_door: float = (me.path[mini(1, me.path.size() - 1)] - me.position).dot(outward) if not me.path.is_empty() else 0.0
		_runner.assert_eq(toward_door > 0.0, not outside, "hears: leaves only when the way out is quiet (outside: %s)" % outside)
		for agent: Agent in [me, chaser, lurker]:
			if agent != null:
				agent.free()


## With zombies closing in evenly from both sides, a choice once made is kept.
func _test_no_dithering() -> void:
	for b: BuildingZone in _town.buildings:
		b.door_hp = 0.0
	var spot: Vector2 = _town.nav_grid.tile_to_world(_open_ground(7))
	var grid := SpatialGrid.new(64.0)
	var me := _agent(AgentStats.Role.CIVILIAN, spot, grid)
	me.stats.fitness = 0.5
	var pack: Array[Agent] = []
	for offset: Vector2 in [Vector2(-34, 0), Vector2(34, 0), Vector2(-30, -20), Vector2(30, 20)]:
		pack.append(_agent(AgentStats.Role.ZOMBIE, spot + offset, grid))
	var sched := AIScheduler.new()
	sched.register_agent(me)
	var turns: int = 0
	var heading := Vector2.ZERO
	for _i: int in range(12):
		var before: Vector2 = me.position
		sched.step_simulation(0.2, 0.0, _ctx(grid))
		var moved: Vector2 = me.position - before
		if moved.length() > 1.0:
			if heading != Vector2.ZERO and moved.normalized().dot(heading) < 0.0:
				turns += 1
			heading = moved.normalized()
		for zombie: Agent in pack:
			zombie.position = zombie.position.move_toward(me.position, 5.6)
			grid.move(zombie, zombie.position)
	_runner.assert_true(heading != Vector2.ZERO, "no dithering: they ran")
	_runner.assert_eq(turns, 0, "no dithering: never doubled back")
	me.free()
	for zombie: Agent in pack:
		zombie.free()
	for b: BuildingZone in _town.buildings:
		b.repair_door()


## The timid stand rooted for a moment, the more timid the longer; the bold run at once.
func _test_shock() -> void:
	var spot: Vector2 = _town.nav_grid.tile_to_world(_open_ground(7))
	var times: Array[float] = []
	for nerve: float in [0.2, 0.4, 0.55, 0.9]:
		var grid := SpatialGrid.new(64.0)
		var sched := AIScheduler.new()
		var me := _agent(AgentStats.Role.CIVILIAN, spot, grid)
		me.stats.nerve = nerve
		var zombie := _agent(AgentStats.Role.ZOMBIE, spot + Vector2(-70.0, 0.0), grid)
		sched.register_agent(me)
		var waited: float = 0.0
		while waited < 12.0 and me.position.distance_to(spot) < 4.0:
			sched.step_simulation(0.1, 0.0, _ctx(grid))
			waited += 0.1
		times.append(waited)
		_runner.assert_true(me.position.x > spot.x - 4.0, "shock: in the end they run, and not at it (nerve %.1f)" % nerve)
		me.free()
		zombie.free()
	_runner.assert_true(times[0] > times[1] + 0.3, "shock: the most timid are stuck longest (%s)" % [times])
	_runner.assert_true(times[1] > times[3] + 0.5, "shock: the timid are slower than the bold (%s)" % [times])
	_runner.assert_true(absf(times[2] - times[3]) < 0.25, "shock: ordinary people do not freeze (%s)" % [times])


## In a panic nobody weighs the ways out: they bolt somewhere, though never straight at the nearest one.
func _test_blind_panic() -> void:
	for b: BuildingZone in _town.buildings:
		b.door_hp = 0.0
	var spot: Vector2 = _town.nav_grid.tile_to_world(_open_ground(7))
	var ends: Dictionary = {}
	for _i: int in range(20):
		var grid := SpatialGrid.new(64.0)
		var me := _agent(AgentStats.Role.CIVILIAN, spot, grid)
		me.stats.nerve = 0.3
		me.stats.state_name = &"FLEE_TO_SHELTER"  # over the first shock
		var pack: Array[Agent] = []
		for offset: Vector2 in [Vector2(-24, 0), Vector2(30, 14), Vector2(0, -34), Vector2(4, 36)]:
			pack.append(_agent(AgentStats.Role.ZOMBIE, spot + offset, grid))
		SurvivorFSM.decide(me, _ctx(grid))
		_runner.assert_true(not me.path.is_empty(), "blind panic: runs")
		_runner.assert_true(_heading_at(me, pack[0]) <= 0.5, "blind panic: not into the nearest (%.2f)" % _heading_at(me, pack[0]))
		if not me.path.is_empty():
			ends[Vector2i(me.path[me.path.size() - 1])] = true
		me.free()
		for zombie: Agent in pack:
			zombie.free()
	# With one side open they do not run at the second nearest either.
	for _i: int in range(12):
		var grid := SpatialGrid.new(64.0)
		var me := _agent(AgentStats.Role.CIVILIAN, spot, grid)
		var pair: Array[Agent] = [
			_agent(AgentStats.Role.ZOMBIE, spot + Vector2(-24, 0), grid), _agent(AgentStats.Role.ZOMBIE, spot + Vector2(0, 28), grid)]
		var ways: Array[PackedVector2Array] = SurvivorFSM._ways_outdoors(me, _town, Vector2.RIGHT)
		me.path = SurvivorFSM._bolt(me, ways, pair, _rng)
		for zombie: Agent in pair:
			_runner.assert_true(_heading_at(me, zombie) <= 0.35, "blind panic: not into either of two (%.2f)" % _heading_at(me, zombie))
			zombie.free()
		me.free()
	_runner.assert_true(ends.size() >= 3, "blind panic: there is no telling where (%d ways)" % ends.size())
	for b: BuildingZone in _town.buildings:
		b.repair_door()


## With no way out at all they back off from the nearest zombie instead of walking into it.
func _test_hopeless_backs_off() -> void:
	var spot: Vector2 = _town.nav_grid.tile_to_world(_open_ground(7))
	for side: float in [1.0, -1.0]:
		var grid := SpatialGrid.new(64.0)
		var me := _agent(AgentStats.Role.CIVILIAN, spot, grid)
		me.stats.fitness = 0.5
		var near := _agent(AgentStats.Role.ZOMBIE, spot + Vector2(30.0 * side, 0.0), grid)
		var far := _agent(AgentStats.Role.ZOMBIE, spot - Vector2(44.0 * side, 0.0), grid)
		var into := PackedVector2Array([spot + Vector2(200.0 * side, 0.0)])
		var back := PackedVector2Array([spot - Vector2(200.0 * side, 0.0)])
		var chosen: PackedVector2Array = SurvivorFSM._best_escape(me, [into, back] as Array[PackedVector2Array], [near, far] as Array[Agent], false, 1.0)
		_runner.assert_eq(chosen, back, "hopeless: backs off from the nearest")
		for agent: Agent in [me, near, far]:
			agent.free()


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
