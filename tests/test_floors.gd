extends RefCounted

## Upper floors: rooms of their own beside the street map, joined by stairs, and kept apart.

const FIRST_SEED: int = 20261221
const SEEDS: int = 24
## Street tiles, doors, and buildings of the 24 maps as they were before there were any upper floors.
const LAYOUT_HASHES: Array[int] = [
	3225582144, 278855913, 3462545350, 2515872403, 1870555144, 1407157007, 2345146231, 2238609859,
	1033400221, 4156136922, 695583056, 1256080241, 3431273369, 2037787199, 1022412300, 336394340,
	2123600892, 697618214, 1770576266, 16589520, 240062122, 2639490270, 4013103334, 3751813939,
]
const FLOORS: Dictionary = {"中央醫院": 3, "市區警局": 2, "高牆監獄": 2, "大型量販超市": 2}
const STREET_HEIGHT_PX: float = float(TownMap.MAP_HEIGHT_TILES * TownMap.TILE_SIZE)

var _runner: Node = null
var _town: TownMap = null


func run(runner: Node) -> bool:
	_runner = runner
	_town = TownMap.new()
	runner.add_child(_town)

	_test_maps()
	_town.generate_town(FIRST_SEED)
	_test_coordinates()
	_test_paths()
	_test_climbing()
	_test_floors_apart()
	_test_sound_between_floors()
	_test_climber_fates()
	_test_zombies_follow()
	_test_zombies_hear_upstairs()
	_test_zombies_wander_upstairs()
	_test_shut_in_zombies()
	_test_flee_to_stairs()
	_test_flee_between_floors()
	_test_upstairs_calm()
	_test_sleeping_upstairs()
	_test_upstairs_is_home()
	_test_distances_from_street()
	_test_hiding_upstairs()
	_test_defenders_come_down()
	_test_floor_layers()
	_test_floor_view()
	_test_floor_controls()
	_test_floor_follow()
	_test_upstairs_nameplate()
	_test_picking_upstairs()
	_test_powers_upstairs()
	_test_clicks_where_there_is_nothing()
	_test_crates_stay_on_their_floor()

	_town.free()
	return true


func _named(building_name: String) -> BuildingZone:
	for building: BuildingZone in _town.buildings:
		if building.building_name == building_name:
			return building
	return null


func _centre(tile: Vector2i) -> Vector2:
	return _town.nav_grid.tile_to_world(tile)


func _layout_hash() -> int:
	var seen: Array = []
	for y: int in range(TownMap.MAP_HEIGHT_TILES):
		for x: int in range(TownMap.MAP_WIDTH_TILES):
			var tile := Vector2i(x, y)
			seen.append(_town.tile_layer.get_cell_atlas_coords(tile).x)
			seen.append(int(_town.nav_grid.human_astar.is_point_solid(tile)) + 2 * int(_town.nav_grid.zombie_astar.is_point_solid(tile)))
	for b: BuildingZone in _town.buildings:
		seen.append_array([b.building_name, b.tile_rect, b.door_tile, b.door_hp, b.max_occupants])
	return seen.hash()


## Walkable tiles reached from `start` without leaving the walls of `rect`.
func _reach(rect: Rect2i, start: Vector2i) -> Dictionary:
	var seen: Dictionary = {start: true}
	var queue: Array[Vector2i] = [start]
	while not queue.is_empty():
		var tile: Vector2i = queue.pop_back()
		for step: Vector2i in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
			var next: Vector2i = tile + step
			if seen.has(next) or not rect.has_point(next) or _town.nav_grid.human_astar.is_point_solid(next):
				continue
			seen[next] = true
			queue.append(next)
	return seen


func _walkable(rect: Rect2i) -> int:
	var count: int = 0
	for y: int in range(rect.position.y, rect.end.y):
		for x: int in range(rect.position.x, rect.end.x):
			count += int(not _town.nav_grid.human_astar.is_point_solid(Vector2i(x, y)))
	return count


func _tiles_of(rect: Rect2) -> Rect2i:
	return Rect2i(Vector2i(rect.position) / TownMap.TILE_SIZE, Vector2i(rect.size) / TownMap.TILE_SIZE)


static func _rect_gap(a: Rect2, b: Rect2) -> float:
	var x: float = maxf(0.0, maxf(b.position.x - a.end.x, a.position.x - b.end.x))
	var y: float = maxf(0.0, maxf(b.position.y - a.end.y, a.position.y - b.end.y))
	return Vector2(x, y).length()


func _test_maps() -> void:
	var same_layout: int = 0
	var right_floors: int = 0
	var good_stairs: int = 0
	var reachable: int = 0
	var apart: int = 0
	var beds: int = 0
	var tall: int = 0
	for i: int in range(SEEDS):
		_town.generate_town(FIRST_SEED + i)
		same_layout += int(_layout_hash() == LAYOUT_HASHES[i])
		var floors_ok: bool = true
		var stairs_ok: bool = true
		var reach_ok: bool = true
		var beds_ok: bool = true
		var rooms: Array[Rect2] = []
		for b: BuildingZone in _town.buildings:
			var count: int = FLOORS.get(b.building_name, 1)
			floors_ok = floors_ok and b.floor_count == count and b.floor_rects.size() == count \
				and b.floor_rects[0] == b.world_rect and b.stairs.size() == (count if count > 1 else 0)
			if count == 1:
				beds_ok = beds_ok and b.beds == b.interior_tiles
				continue
			tall += 1
			if b.floor_rects.size() != count or b.stairs.size() != count:
				stairs_ok = false
				continue
			var ground: Rect2i = _tiles_of(b.floor_rects[0])
			var stair: Vector2i = b.stairs[0] - ground.position
			var inside: Vector2i = b.door_tile - b.door_outward
			stairs_ok = stairs_ok and (b.stairs[0] - inside).length() >= 6.0 \
				and (stair.x == 1 or stair.y == 1 or stair.x == ground.size.x - 2 or stair.y == ground.size.y - 2)
			reach_ok = reach_ok and _reach(ground, b.stairs[0]).has(inside)
			var spots: int = 0
			for f: int in range(count):
				var rect: Rect2i = _tiles_of(b.floor_rects[f])
				stairs_ok = stairs_ok and rect.size == ground.size and b.stairs[f] - rect.position == stair \
					and not _town.nav_grid.human_astar.is_point_solid(b.stairs[f]) \
					and not _town.nav_grid.zombie_astar.is_point_solid(b.stairs[f])
				# The doorway of the ground floor is not part of the room.
				var room: Rect2i = rect.grow(-1)
				var reached: Dictionary = _reach(room, b.stairs[f])
				reach_ok = reach_ok and reached.size() == _walkable(room)
				spots += reached.size() - 1
				if f > 0:
					rooms.append(b.floor_rects[f])
					# Upstairs has no door: nothing on the rim can be walked on.
					reach_ok = reach_ok and _walkable(rect) == _walkable(room)
			var per_floor := PackedInt32Array()
			per_floor.resize(count)
			for bed: Vector2i in b.beds.slice(0, count * 10):
				var on: int = b.floor_at(_centre(bed))
				if on >= 0:
					per_floor[on] += 1
			beds_ok = beds_ok and b.beds.size() == spots and per_floor == _filled(count, 10)
		var apart_ok: bool = rooms.size() == 5
		var street := Rect2(0.0, 0.0, float(TownMap.MAP_WIDTH_TILES * TownMap.TILE_SIZE), STREET_HEIGHT_PX)
		for one: int in range(rooms.size()):
			apart_ok = apart_ok and _rect_gap(rooms[one], street) > 150.0 \
				and rooms[one].end.x <= street.end.x and rooms[one].end.y <= float(_town.nav_grid.height * TownMap.TILE_SIZE)
			for other: int in range(one + 1, rooms.size()):
				apart_ok = apart_ok and _rect_gap(rooms[one], rooms[other]) > 150.0
		right_floors += int(floors_ok)
		good_stairs += int(stairs_ok)
		reachable += int(reach_ok)
		apart += int(apart_ok)
		beds += int(beds_ok)
	_runner.assert_eq(same_layout, SEEDS, "the street, its doors, and its buildings are as before on every map")
	_runner.assert_eq(right_floors, SEEDS, "the hospital has three floors, three other big buildings two, the rest one")
	_runner.assert_eq(tall, 4 * SEEDS, "four buildings on every map have stairs")
	_runner.assert_eq(good_stairs, SEEDS, "stairs stand against the wall, away from the door, in the same spot on every floor")
	_runner.assert_eq(reachable, SEEDS, "every floor can be walked from its stairs, and the ground floor reaches the door")
	_runner.assert_eq(apart, SEEDS, "upstairs rooms are too far from the street and each other to see across")
	_runner.assert_eq(beds, SEEDS, "beds are dealt out floor by floor")


static func _filled(size: int, value: int) -> PackedInt32Array:
	var out := PackedInt32Array()
	out.resize(size)
	out.fill(value)
	return out


func _test_coordinates() -> void:
	var hospital: BuildingZone = _named("中央醫院")
	var spot: Vector2 = _centre(hospital.tile_rect.position + Vector2i(4, 4))
	var top: Vector2 = _town.place_at(spot, 2)
	_runner.assert_true(top != spot and hospital.floor_at(top) == 2, "a spot on the third floor is in the hospital's third room")
	_runner.assert_eq(_town.street_pos(top), spot, "upstairs and back gives the same street spot")
	_runner.assert_eq(_town.floor_of(top), 2, "the floor of an upstairs spot")
	_runner.assert_eq(_town.floor_of(spot), 0, "the street is the ground floor")
	_runner.assert_eq(_town.street_pos(spot), spot, "a street spot is its own street spot")
	_runner.assert_true(hospital.contains(top) and hospital.contains(spot), "the hospital contains spots on any of its floors")
	var outside: Vector2 = hospital.get_outside_door_world_pos()
	_runner.assert_true(not hospital.contains(outside) and hospital.floor_at(outside) == -1, "the pavement is not inside")
	_runner.assert_eq(_town.place_at(outside, 1), outside, "there is no floor above the pavement")
	var house: BuildingZone = _town.get_buildings_by_type(BuildingZone.BuildingType.HOUSE)[0]
	_runner.assert_eq(_town.place_at(house.world_rect.get_center(), 1), house.world_rect.get_center(), "houses have no floor above")
	_runner.assert_eq(_town.place_at(spot, 0), spot, "floor zero is the street itself")

	var agent := Agent.new()
	_town.put_agent(agent, top)
	_runner.assert_eq([agent.position, agent.floor_index, agent.street_pos()], [top, 2, spot], "putting someone upstairs sets floor and offset")
	agent.position += Vector2(16, 0)
	_runner.assert_eq(agent.street_pos(), spot + Vector2(16, 0), "the offset follows as they walk about upstairs")
	_town.put_agent(agent, spot)
	_runner.assert_eq([agent.floor_index, agent.street_pos()], [0, spot], "back on the street there is no offset")
	_town.put_agent(agent, top)
	agent.setup(9, AgentStats.Role.CIVILIAN, RandomNumberGenerator.new())
	_runner.assert_eq([agent.floor_index, agent.floor_offset], [0, Vector2.ZERO], "setting someone up again forgets the floor")
	agent.free()


## The floor changes along a path, each as [index, from floor, to floor].
func _climbs(path: PackedVector2Array) -> Array:
	var out: Array = []
	for i: int in range(1, path.size()):
		if _town.floor_of(path[i]) != _town.floor_of(path[i - 1]):
			out.append([i, _town.floor_of(path[i - 1]), _town.floor_of(path[i])])
	return out


func _on_stairs(path: PackedVector2Array) -> bool:
	for climb: Array in _climbs(path):
		var i: int = climb[0]
		for point: Vector2 in [path[i - 1], path[i]]:
			var found: bool = false
			for b: BuildingZone in _town.buildings:
				found = found or _town.nav_grid.world_to_tile(point) in b.stairs
			if not found:
				return false
	return true


func _test_paths() -> void:
	var hospital: BuildingZone = _named("中央醫院")
	var police: BuildingZone = _named("市區警局")
	var outside: Vector2 = hospital.get_outside_door_world_pos()
	var bed: Vector2 = _town.place_at(_centre(hospital.tile_rect.position + Vector2i(4, 4)), 2)

	var up: PackedVector2Array = _town.find_path(outside, bed, false)
	_runner.assert_eq(_climbs(up).map(func(c: Array) -> Array: return [c[1], c[2]]), [[0, 1], [1, 2]], "street to the third floor climbs twice")
	_runner.assert_true(_on_stairs(up), "every change of floor is from stairs to stairs")
	_runner.assert_true(not up.is_empty() and up[up.size() - 1] == bed, "the path ends where it was asked to")
	var down: PackedVector2Array = _town.find_path(bed, outside, false)
	_runner.assert_eq(_climbs(down).map(func(c: Array) -> Array: return [c[1], c[2]]), [[2, 1], [1, 0]], "the way down climbs twice too")
	_runner.assert_eq(_town.find_path(outside, bed, true).size(), 0, "a locked front door keeps zombies from the stairs")

	var cell: Vector2 = _town.place_at(_centre(police.tile_rect.position + Vector2i(3, 3)), 1)
	var across: PackedVector2Array = _town.find_path(bed, cell, false)
	_runner.assert_eq(_climbs(across).map(func(c: Array) -> Array: return [c[1], c[2]]), [[2, 1], [1, 0], [0, 1]], "from one building's top floor to another's goes by the street")
	_runner.assert_true(_on_stairs(across), "and by both sets of stairs")

	var ground: Vector2 = _centre(hospital.tile_rect.position + Vector2i(5, 3))
	_runner.assert_eq(_town.find_path(outside, ground, false), _town.nav_grid.find_world_path(outside, ground, false), "on one floor the path is the plain one")
	var other: Vector2 = bed + Vector2(48, 32)
	_runner.assert_eq(_town.find_path(bed, other, false), _town.nav_grid.find_world_path(bed, other, false), "across one upstairs room too")
	var middle: Vector2 = _town.place_at(ground, 1)
	_runner.assert_eq(_climbs(_town.find_path(bed, middle, false)).map(func(c: Array) -> Array: return [c[1], c[2]]), [[2, 1]], "between two upper floors of a building only one flight")

	_town.damage_building_door(hospital, hospital.door_hp)
	_runner.assert_eq(_climbs(_town.find_path(outside, bed, true)).size(), 2, "once the door is down zombies can go up")
	_town.repair_building_door(hospital)


## A scheduler, grid, and context around the town, with a fresh crowd each time.
func _world() -> Dictionary:
	var grid := SpatialGrid.new(64.0)
	var sound := SoundManager.new()
	sound.town = _town
	var rng := RandomNumberGenerator.new()
	rng.seed = 4242
	return {"town": _town, "grid": grid, "sound": sound, "config": null, "is_night": false, "rng": rng,
		"sched": AIScheduler.new(), "agents": [] as Array[Agent]}


func _add(ctx: Dictionary, role: int, pos: Vector2, nerve: float = 0.9) -> Agent:
	var agent := Agent.new()
	agent.setup(ctx["agents"].size() + 1, role, ctx["rng"])
	agent.stats.nerve = nerve
	_town.put_agent(agent, pos)
	ctx["grid"].insert(agent, pos)
	ctx["sched"].register_agent(agent)
	ctx["agents"].append(agent)
	return agent


func _end(ctx: Dictionary) -> void:
	for agent: Agent in ctx["agents"]:
		agent.free()
	ctx["sound"].free()


func _run_for(ctx: Dictionary, seconds: float, step: float = 0.1) -> void:
	for _i: int in range(roundi(seconds / step)):
		ctx["sound"].tick(step)
		ctx["sched"].step_simulation(step, 0.0, ctx)


## Puts someone on the hospital's ground-floor stairs with a path to a spot two floors up.
func _climber(ctx: Dictionary) -> Agent:
	var hospital: BuildingZone = _named("中央醫院")
	var agent: Agent = _add(ctx, AgentStats.Role.CIVILIAN, _centre(hospital.stairs[0]))
	var bed: Vector2 = _town.place_at(_centre(hospital.tile_rect.position + Vector2i(7, 7)), 2)
	agent.path = _town.find_path(agent.position, bed, false)
	agent.path_index = 0
	agent.stats.state_name = &"TRAVEL"
	return agent


func _test_climbing() -> void:
	var hospital: BuildingZone = _named("中央醫院")
	var ctx: Dictionary = _world()
	var agent: Agent = _climber(ctx)
	var path: PackedVector2Array = agent.path.duplicate()
	_run_for(ctx, 0.1)
	_runner.assert_true(agent.is_climbing(), "reaching the stairs on the way up starts the climb")
	_run_for(ctx, 1.3)
	_runner.assert_eq([agent.floor_index, agent.position], [0, _centre(hospital.stairs[0])], "1.4 seconds in, still on the floor they left")
	_runner.assert_eq([agent.path, agent.stats.state_name], [path, &"TRAVEL"], "nothing is decided half way up")
	_run_for(ctx, 0.2)
	_runner.assert_eq(agent.floor_index, 1, "1.6 seconds in, one floor up")
	_runner.assert_eq(agent.street_pos(), _centre(hospital.stairs[0]), "and above where they started")
	_runner.assert_eq(ctx["grid"].query_radius(agent.position, 1.0).size(), 1, "the grid knows where they came out")

	# A path to another floor from nowhere near the stairs is not a flight of stairs.
	var lost: Agent = _add(ctx, AgentStats.Role.CIVILIAN, _centre(hospital.tile_rect.position + Vector2i(12, 8)))
	lost.path = PackedVector2Array([_town.place_at(lost.position, 1)])
	lost.path_index = 0
	lost.stats.state_name = &"TRAVEL"
	ctx["sched"]._move_agent_substepped(lost, 8.0, _town, ctx["grid"])
	_runner.assert_true(not lost.is_climbing() and lost.floor_index == 0, "nobody rises through the ceiling")
	_end(ctx)


func _test_floors_apart() -> void:
	var hospital: BuildingZone = _named("中央醫院")
	var street: Vector2 = _centre(hospital.tile_rect.position + Vector2i(7, 7))
	var ctx: Dictionary = _world()
	var upstairs: Agent = _add(ctx, AgentStats.Role.ARMED, _town.place_at(street, 1))
	var below: Agent = _add(ctx, AgentStats.Role.ZOMBIE, street)
	_runner.assert_eq(ctx["sched"]._compute_separation(upstairs, ctx["grid"]), Vector2.ZERO, "people on different floors do not jostle")
	var hp: float = upstairs.stats.hp
	var ammo: int = upstairs.stats.ammo
	var shots: int = 0
	var chased: bool = false
	for _i: int in range(100):
		_run_for(ctx, 0.1)
		chased = chased or below.stats.state_name in [&"CHASE_PREY", &"BITE_INFECT"]
		shots += int(upstairs.stats.state_name == &"ENGAGE_COMBAT")
		if upstairs.floor_index != 1:
			_town.put_agent(upstairs, _town.place_at(street, 1))
	_runner.assert_eq([upstairs.stats.hp, upstairs.stats.ammo, shots, chased], [hp, ammo, 0, false], "ten seconds a floor apart: no bites, no shots, no chase")

	var ground_person: Agent = _add(ctx, AgentStats.Role.CIVILIAN, street)
	_town.put_agent(upstairs, _town.place_at(street, 1))
	ctx["grid"].move(upstairs, upstairs.position)
	_town.put_agent(below, street)
	ctx["grid"].move(below, below.position)
	var powers := GodPowers.new()
	powers.setup(_town, ctx["grid"], ctx["sound"], SupplyManager.new(), Callable(), Callable())
	powers.cast(GodPowers.Power.LIGHTNING, upstairs.position, 8.0, null, "t", ctx["rng"])
	_runner.assert_true(upstairs.stats.hp <= 0.0 and below.stats.hp > 0.0 and ground_person.stats.hp > 0.0, "lightning strikes one floor only")
	_end(ctx)


func _test_sound_between_floors() -> void:
	var hospital: BuildingZone = _named("中央醫院")
	var street: Vector2 = _centre(hospital.tile_rect.position + Vector2i(7, 7))
	var upstairs: Vector2 = _town.place_at(street, 1)
	var sound := SoundManager.new()
	sound.town = _town
	for case: Array in [[330.0, true], [345.0, false]]:
		sound.clear()
		sound.emit_noise(street + Vector2(case[0], 0), &"gunshot")
		_runner.assert_eq(not sound.get_strongest_audible_sound(upstairs).is_empty(), case[1], "a shot %d px off, one floor down" % case[0])
	sound.clear()
	sound.emit_noise(upstairs, &"gunshot")
	var heard: Dictionary = sound.get_strongest_audible_sound(street + Vector2(330, 0))
	_runner.assert_eq(heard.get("pos"), upstairs, "a shot upstairs is heard in the street, and says where it was")
	_runner.assert_true(sound.get_strongest_audible_sound(street + Vector2(345, 0)).is_empty(), "but not as far")
	for case: Array in [[210.0, true], [230.0, false]]:
		sound.clear()
		sound.emit_noise(street + Vector2(case[0], 0), &"gunshot")
		_runner.assert_eq(not sound.get_strongest_audible_sound(_town.place_at(street, 2)).is_empty(), case[1], "a shot %d px off, two floors down" % case[0])
	sound.free()


## Whatever happens to someone on the stairs, they neither arrive later nor stay half way.
func _test_climber_fates() -> void:
	var fates: Dictionary = {
		"dies": func(agent: Agent) -> void: agent.apply_bite_or_damage(1000.0, false, 0.0, null),
		"is bitten to death and turns": func(agent: Agent) -> void:
			agent.apply_bite_or_damage(1000.0, true, 1.0, null)
			agent.tick_conversion(5.0, AgentStats.Mutation.NORMAL, 1.0),
		"is bitten to death": func(agent: Agent) -> void: agent.apply_bite_or_damage(1000.0, true, 1.0, null),
		"is struck": func(agent: Agent) -> void: agent.smite(),
		"is set up anew": func(agent: Agent) -> void: agent.setup(1, AgentStats.Role.CIVILIAN, RandomNumberGenerator.new()),
	}
	for fate: String in fates:
		var ctx: Dictionary = _world()
		var agent: Agent = _climber(ctx)
		_run_for(ctx, 0.5)
		var climbing: bool = agent.is_climbing()
		(fates[fate] as Callable).call(agent)
		var stopped: bool = not agent.is_climbing()
		var spot: Vector2 = agent.position
		ctx["sched"].step_simulation(0.0, 0.0, ctx)
		_runner.assert_true(climbing and stopped, "someone who %s on the stairs stops climbing" % fate)
		if agent.stats.hp > 0.0 and not agent.stats.is_converting:
			_runner.assert_eq(ctx["grid"].query_radius(spot, 1.0).size(), 1, "and is where the grid says after someone %s" % fate)
		elif not agent.stats.is_converting:
			_runner.assert_eq(ctx["grid"].query_radius(spot, 4.0).size(), 0, "and is cleared away after someone %s" % fate)
		if agent.stats.state_name == &"CONVERTING" or agent.stats.hp <= 0.0:
			_run_for(ctx, 3.0)
			_runner.assert_eq([agent.floor_index, agent.position], [0, spot], "and never arrives upstairs after someone %s" % fate)
		_end(ctx)


## A tile of the hospital's ground floor, counted from its top-left corner.
func _hospital_spot(tile: Vector2i) -> Vector2:
	return _centre(_named("中央醫院").tile_rect.position + tile)


## A zombie inside the broken hospital that has just seen someone at the foot of the stairs.
func _chaser(ctx: Dictionary) -> Array[Agent]:
	var hospital: BuildingZone = _named("中央醫院")
	_town.damage_building_door(hospital, hospital.door_hp)
	var stair: Vector2 = _centre(hospital.stairs[0])
	var prey: Agent = _add(ctx, AgentStats.Role.CIVILIAN, stair)
	# The person is moved by hand in these tests.
	ctx["sched"].unregister_agent(prey)
	var toward: Vector2 = (hospital.world_rect.get_center() - stair).normalized()
	var zombie: Agent = _add(ctx, AgentStats.Role.ZOMBIE, _town.nav_grid.tile_to_world(_town.nav_grid.world_to_tile(stair + toward * 56.0)))
	ZombieFSM.decide(zombie, ctx)
	_runner.assert_eq([zombie.stats.state_name, zombie.prey], [&"CHASE_PREY", prey], "the zombie goes after whoever it sees")
	return [zombie, prey]


func _move_to(ctx: Dictionary, agent: Agent, pos: Vector2) -> void:
	_town.put_agent(agent, pos)
	ctx["grid"].move(agent, pos)


func _test_zombies_follow() -> void:
	var hospital: BuildingZone = _named("中央醫院")
	var ctx: Dictionary = _world()
	var pair: Array[Agent] = _chaser(ctx)
	var zombie: Agent = pair[0]
	var prey: Agent = pair[1]
	_move_to(ctx, prey, _centre(hospital.stairs[1]))
	var seconds: float = 0.0
	while zombie.floor_index != 1 and seconds < 10.0:
		_run_for(ctx, 0.1)
		seconds += 0.1
	_runner.assert_eq(zombie.floor_index, 1, "a zombie follows its prey up the stairs within ten seconds")
	_end(ctx)

	ctx = _world()
	pair = _chaser(ctx)
	zombie = pair[0]
	prey = pair[1]
	_move_to(ctx, prey, _town.place_at(_hospital_spot(Vector2i(12, 9)), 1))
	# Out of sight for good: the zombie only knows where they went.
	ctx["grid"].remove(prey)
	_run_for(ctx, 12.0)
	_runner.assert_eq([zombie.floor_index, zombie.stats.state_name], [1, &"ROAM"], "up there with nobody in sight it just wanders")
	_end(ctx)

	ctx = _world()
	pair = _chaser(ctx)
	zombie = pair[0]
	prey = pair[1]
	ctx["grid"].remove(prey)
	_move_to(ctx, prey, _hospital_spot(Vector2i(22, 14)))
	ctx["grid"].remove(prey)
	zombie.path = PackedVector2Array()
	ZombieFSM.decide(zombie, ctx)
	_runner.assert_eq(zombie.stats.state_name, &"ROAM", "prey that only left its sight is not tracked")

	_move_to(ctx, prey, _town.place_at(_hospital_spot(Vector2i(12, 9)), 1))
	ctx["grid"].remove(prey)
	zombie.prey = prey
	zombie.prey_lost = ZombieFSM.PREY_MEMORY_SEC + 0.1
	zombie.path = PackedVector2Array()
	ZombieFSM.decide(zombie, ctx)
	_runner.assert_eq(zombie.stats.state_name, &"ROAM", "and after a while it forgets who went upstairs")
	zombie.prey = prey
	zombie.prey_lost = 1.0
	prey.stats.role = AgentStats.Role.ZOMBIE
	zombie.path = PackedVector2Array()
	ZombieFSM.decide(zombie, ctx)
	_runner.assert_eq(zombie.stats.state_name, &"ROAM", "nobody follows another zombie")
	_end(ctx)
	_town.repair_building_door(hospital)


func _test_zombies_hear_upstairs() -> void:
	var hospital: BuildingZone = _named("中央醫院")
	var outside: Vector2 = hospital.get_outside_door_world_pos()
	var shot: Vector2 = _town.place_at(_hospital_spot(Vector2i(12, 9)), 1)
	for broken: bool in [true, false]:
		if broken:
			_town.damage_building_door(hospital, hospital.door_hp)
		var ctx: Dictionary = _world()
		var zombie: Agent = _add(ctx, AgentStats.Role.ZOMBIE, outside)
		var hp: float = hospital.door_hp
		var went_up: bool = false
		for _i: int in range(20):
			ctx["sound"].emit_noise(shot, &"gunshot")
			_run_for(ctx, 1.0)
			went_up = went_up or zombie.floor_index > 0
		if broken:
			_runner.assert_true(went_up, "a shot upstairs draws a zombie up through a broken door")
		else:
			_runner.assert_true(not went_up and hospital.door_hp < hp, "with the door shut it sets about the door first")
		_end(ctx)
		_town.repair_building_door(hospital)


func _test_zombies_wander_upstairs() -> void:
	var hospital: BuildingZone = _named("中央醫院")
	var ctx: Dictionary = _world()
	var zombie: Agent = _add(ctx, AgentStats.Role.ZOMBIE, _hospital_spot(Vector2i(12, 9)))
	var up: int = 0
	for _i: int in range(200):
		zombie.path = PackedVector2Array()
		zombie.path_index = 0
		ZombieFSM.decide(zombie, ctx)
		up += int(not zombie.path.is_empty() and _town.floor_of(zombie.path[zombie.path.size() - 1]) > 0)
	_runner.assert_true(up >= 10 and up <= 30, "one new aim in ten indoors is up the stairs (got %d in 200)" % up)

	_move_to(ctx, zombie, _town.place_at(_hospital_spot(Vector2i(12, 9)), 1))
	var stayed: int = 0
	for _i: int in range(200):
		zombie.path = PackedVector2Array()
		zombie.path_index = 0
		ZombieFSM.decide(zombie, ctx)
		var end: Vector2 = zombie.path[zombie.path.size() - 1] if not zombie.path.is_empty() else zombie.position
		stayed += int(_town.floor_of(end) == 1 and hospital.contains(end))
	_runner.assert_true(stayed >= 170 and stayed < 200, "upstairs it mostly wanders its own floor (got %d in 200)" % stayed)
	_end(ctx)


## Zombies upstairs behind a sound front door can come down, but only get out by breaking it.
func _test_shut_in_zombies() -> void:
	var hospital: BuildingZone = _named("中央醫院")
	_town.repair_building_door(hospital)
	var ctx: Dictionary = _world()
	for i: int in range(3):
		_add(ctx, AgentStats.Role.ZOMBIE, _town.place_at(_hospital_spot(Vector2i(10 + i, 9)), 1))
	var noise: Vector2 = hospital.get_outside_door_world_pos() + Vector2(hospital.door_outward) * 64.0
	var escaped: bool = false
	var hit: bool = false
	for _i: int in range(300):
		if _i % 10 == 0:
			ctx["sound"].emit_noise(noise, &"gunshot")
		_run_for(ctx, 0.1)
		if hospital.is_breached():
			break
		hit = hit or hospital.door_hp < hospital.max_door_hp
		for zombie: Agent in ctx["agents"]:
			escaped = escaped or not hospital.contains(zombie.position)
	_runner.assert_true(hit, "shut-in zombies come downstairs and set about the front door")
	_runner.assert_true(not escaped, "and none of them gets through it while it holds")
	_end(ctx)
	_town.repair_building_door(hospital)


## The same world with everyday life switched on, so people sleep, eat, and decide things.
func _town_world(hour: int = 10) -> Dictionary:
	var ctx: Dictionary = _world()
	var life := TownLife.new()
	life.setup(_town, ctx["rng"])
	life.accident_chance = 0.0
	life.score_noise = 0.0
	ctx["life"] = life
	ctx["hour"] = hour
	ctx["day_float"] = 2.0 + hour / 24.0
	return ctx


func _end_town(ctx: Dictionary) -> void:
	for agent: Agent in ctx["agents"]:
		if agent.current_building != null:
			(agent.current_building as BuildingZone).leave(agent)
	_end(ctx)
	for building: BuildingZone in _town.buildings:
		building.occupants.clear()
		_town.repair_building_door(building)


## A spot on floor `f` of a building, by tiles from its top-left corner.
func _spot(building: BuildingZone, tile: Vector2i, f: int = 0) -> Vector2:
	return _town.place_at(_centre(building.tile_rect.position + tile), f)


func _stair_of(building: BuildingZone, f: int = 0) -> Vector2:
	return _centre(building.stairs[f])


## A walkable spot `px` from `from` towards `to`.
func _between(from: Vector2, to: Vector2, px: float) -> Vector2:
	var tile: Vector2i = _town.nav_grid.world_to_tile(from.move_toward(to, px))
	for step: Vector2i in [Vector2i.ZERO, Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
		if not _town.nav_grid.human_astar.is_point_solid(tile + step):
			return _centre(tile + step)
	return _centre(tile)


## A zombie that stays where it is put.
func _lurker(ctx: Dictionary, pos: Vector2) -> Agent:
	var zombie: Agent = _add(ctx, AgentStats.Role.ZOMBIE, pos)
	ctx["sched"].unregister_agent(zombie)
	return zombie


func _inside_door(building: BuildingZone) -> Vector2:
	return building.get_inside_door_world_pos()


func _goes_upstairs(path: PackedVector2Array) -> bool:
	for point: Vector2 in path:
		if _town.floor_of(point) > 0:
			return true
	return false


func _test_flee_to_stairs() -> void:
	for building_name: String in ["中央醫院", "市區警局"]:
		var building: BuildingZone = _named(building_name)
		var door: Vector2 = _inside_door(building)
		var middle: Vector2 = _between(door, _stair_of(building), 90.0)

		# Zombie in the doorway, stairs free.
		var ctx: Dictionary = _town_world()
		_town.damage_building_door(building, building.door_hp)
		var me: Agent = _add(ctx, AgentStats.Role.CIVILIAN, middle)
		_lurker(ctx, door)
		var seconds: float = 0.0
		while seconds < 20.0 and not (me.floor_index == 1 and me.stats.state_name == &"SHELTERED"):
			_run_for(ctx, 0.1)
			seconds += 0.1
		_runner.assert_eq([me.floor_index, me.stats.state_name, me.current_building], [1, &"SHELTERED", building],
			"%s: with the door blocked and the stairs free, a cool head goes up and stays" % building_name)
		_run_for(ctx, 3.0)
		_runner.assert_eq(me.floor_index, 1, "%s: and does not come down while the zombie is there" % building_name)
		_end_town(ctx)

		# Zombie between them and the stairs, door free: out they go.
		ctx = _town_world()
		_town.damage_building_door(building, building.door_hp)
		me = _add(ctx, AgentStats.Role.CIVILIAN, _between(door, _stair_of(building), 40.0))
		_lurker(ctx, _between(door, _stair_of(building), 110.0))
		var climbed: bool = false
		for _i: int in range(80):
			_run_for(ctx, 0.1)
			climbed = climbed or me.floor_index > 0
		_runner.assert_true(not climbed and not building.contains(me.position), "%s: with the door free they run outside" % building_name)
		_end_town(ctx)

		# Both blocked, from where both zombies can be seen.
		ctx = _town_world()
		_town.damage_building_door(building, building.door_hp)
		middle = _between(door, _stair_of(building), minf(145.0, door.distance_to(_stair_of(building)) * 0.47))
		me = _add(ctx, AgentStats.Role.CIVILIAN, middle)
		_lurker(ctx, door)
		_lurker(ctx, _between(_stair_of(building), middle, 24.0))
		SurvivorFSM.decide(me, ctx)
		_runner.assert_true(not me.path.is_empty() and not _goes_upstairs(me.path),
			"%s: with door and stairs both blocked they dodge about the room" % building_name)
		# The panic-stricken shun the nearest zombie, so leave only the one at the door for them.
		ctx["grid"].remove(ctx["agents"][2])
		var tried_stairs: int = 0
		for _i: int in range(40):
			var jumpy: Agent = _add(ctx, AgentStats.Role.CIVILIAN, middle, 0.3)
			jumpy.stats.state_name = &"FLEE_TO_SHELTER"  # over the first shock
			SurvivorFSM.decide(jumpy, ctx)
			tried_stairs += int(_goes_upstairs(jumpy.path))
		_runner.assert_true(tried_stairs > 0 and tried_stairs < 40, "%s: the panic-stricken sometimes bolt for the stairs (%d in 40)" % [building_name, tried_stairs])
		_end_town(ctx)


func _test_flee_between_floors() -> void:
	var hospital: BuildingZone = _named("中央醫院")
	for case: Array in [[1, 2, "a free third floor"], [2, 1, "the top floor, so down"]]:
		var from: int = case[0]
		var ctx: Dictionary = _town_world()
		var me_spot: Vector2 = _town.place_at(_between(_stair_of(hospital), hospital.world_rect.get_center(), 48.0), from)
		var me: Agent = _add(ctx, AgentStats.Role.CIVILIAN, me_spot)
		_lurker(ctx, _town.place_at(_between(_stair_of(hospital), hospital.world_rect.get_center(), 130.0), from))
		SurvivorFSM.decide(me, ctx)
		var end: Vector2 = me.path[me.path.size() - 1] if not me.path.is_empty() else me.position
		_runner.assert_eq(_town.floor_of(end), case[1], "a zombie on their floor: %s" % case[2])
		# (Once there they are free to go about again, so look the moment the floor changes.)
		for _i: int in range(80):
			if me.floor_index == from:
				_run_for(ctx, 0.1)
		_runner.assert_eq(me.floor_index, case[1], "and they get there (%s)" % case[2])
		_end_town(ctx)


## Who upstairs is afraid of what.
func _test_upstairs_calm() -> void:
	var hospital: BuildingZone = _named("中央醫院")
	var far_corner: Vector2 = _spot(hospital, Vector2i(24, 15), 1)
	var corner: Vector2 = _spot(hospital, Vector2i(2, 2), 1)
	var ctx: Dictionary = _town_world()
	var me: Agent = _add(ctx, AgentStats.Role.CIVILIAN, corner)
	hospital.enter(me, true)
	me.current_building = hospital
	me.stats.state_name = &"SHELTERED"

	_town.damage_building_door(hospital, hospital.door_hp)
	SurvivorFSM.decide(me, ctx)
	_runner.assert_true(me.stats.state_name != &"FLEE_TO_SHELTER" and me.floor_index == 1, "a broken front door does not stir anyone upstairs")

	var zombie: Agent = _lurker(ctx, far_corner)
	SurvivorFSM.decide(me, ctx)
	_runner.assert_true(me.stats.state_name != &"FLEE_TO_SHELTER", "nor does a zombie they cannot see on their own floor")
	ctx["sound"].emit_noise(corner + Vector2(40, 0), &"scream")
	SurvivorFSM.decide(me, ctx)
	_runner.assert_eq(me.stats.state_name, &"FLEE_TO_SHELTER", "until someone near them screams")

	ctx["sound"].clear()
	_move_to(ctx, zombie, _spot(hospital, Vector2i(2, 2)))
	hospital.enter(me, true)
	me.current_building = hospital
	me.stats.state_name = &"SHELTERED"
	me.path = PackedVector2Array()
	ctx["sound"].emit_noise(corner + Vector2(40, 0), &"scream")
	SurvivorFSM.decide(me, ctx)
	_runner.assert_true(me.stats.state_name != &"FLEE_TO_SHELTER", "a scream with no zombie on the floor is only noise")

	ctx["sound"].clear()
	_move_to(ctx, zombie, corner + Vector2(48, 0))
	SurvivorFSM.decide(me, ctx)
	_runner.assert_eq([me.stats.state_name, me.current_building], [&"FLEE_TO_SHELTER", null], "a zombie on their floor sends them running")
	_end_town(ctx)


func _test_sleeping_upstairs() -> void:
	var hospital: BuildingZone = _named("中央醫院")
	var ctx: Dictionary = _town_world(22)
	var life: TownLife = ctx["life"]
	for i: int in range(12):
		var resident: Agent = _add(ctx, AgentStats.Role.CIVILIAN, hospital.get_outside_door_world_pos() + Vector2(i % 4 * 6, 8))
		life.settle(resident, hospital)
	_run_for(ctx, 60.0)
	var floors: Array = [0, 0, 0]
	var asleep: int = 0
	for agent: Agent in ctx["agents"]:
		floors[agent.floor_index] += 1
		asleep += int(agent.stats.state_name == &"SLEEP" and agent.current_building == hospital)
	_runner.assert_eq([asleep, floors], [12, [4, 4, 4]], "at night they go to their own beds on all three floors")

	# The door goes: upstairs carries on sleeping, downstairs beds are no use.
	_town.damage_building_door(hospital, hospital.door_hp)
	var upstairs: int = 0
	var downstairs: int = 0
	for agent: Agent in ctx["agents"]:
		if agent.floor_index > 0:
			LifeFSM.act(agent, ctx)
			upstairs += int(agent.stats.state_name == &"SLEEP" and agent.current_building == hospital)
		else:
			hospital.leave(agent)
			agent.current_building = null
			agent.lodging = null
			LifeFSM.act(agent, ctx)
			downstairs += int(agent.current_building == hospital)
	_runner.assert_eq([upstairs, downstairs], [8, 0], "behind a broken door upstairs sleeps on and the ground floor does not")
	var late: Agent = _add(ctx, AgentStats.Role.CIVILIAN, hospital.get_outside_door_world_pos())
	while hospital.floor_at(_centre(hospital.beds[(late.stats.agent_id * 7) % hospital.beds.size()])) == 0:
		late.stats.agent_id += 1
	life.settle(late, hospital)
	_run_for(ctx, 40.0)
	_runner.assert_true(late.floor_index > 0 and late.current_building == hospital and late.stats.state_name == &"SLEEP",
		"and someone coming home late still goes up to bed")
	_end_town(ctx)


func _test_upstairs_is_home() -> void:
	var hospital: BuildingZone = _named("中央醫院")
	var ctx: Dictionary = _town_world(8)
	var life: TownLife = ctx["life"]
	var up: Agent = _add(ctx, AgentStats.Role.CIVILIAN, _spot(hospital, Vector2i(12, 9), 2))
	life.settle(up, hospital)
	_runner.assert_true(Household.is_home(up), "on any floor of their home someone is at home")
	up.stats.hunger = 1.0
	up.next_wake = 2.3
	life.household_of(hospital).food = 50.0
	life.tick(ctx["agents"], 2.4, 1.0, ctx["rng"])
	_runner.assert_true(up.ate_day == 2 and up.stats.hunger < 1.0 and life.household_of(hospital).food < 50.0, "and eats breakfast upstairs")
	var defence: float = life.raid_board.defence(life.household_of(hospital))
	_move_to(ctx, up, _spot(hospital, Vector2i(12, 9)))
	_runner.assert_eq(defence, life.raid_board.defence(life.household_of(hospital)), "and counts towards its defence")
	_runner.assert_true(defence > 0.0, "which is something")

	var house: BuildingZone = _town.get_buildings_by_type(BuildingZone.BuildingType.HOUSE)[0]
	for other: BuildingZone in _town.get_buildings_by_type(BuildingZone.BuildingType.HOUSE):
		if other.door_world_pos.distance_to(hospital.door_world_pos) > house.door_world_pos.distance_to(hospital.door_world_pos):
			house = other
	var away: Agent = _add(ctx, AgentStats.Role.CIVILIAN, _spot(hospital, Vector2i(12, 9), 1))
	life.settle(away, house)
	_runner.assert_true(not Household.is_home(away), "upstairs somewhere else is not at home")
	_end_town(ctx)


## Two places above one another are the same distance from everything across town.
func _test_distances_from_street() -> void:
	var hospital: BuildingZone = _named("中央醫院")
	var ctx: Dictionary = _town_world(19)
	var life: TownLife = ctx["life"]
	var me: Agent = _add(ctx, AgentStats.Role.CIVILIAN, _spot(hospital, Vector2i(12, 9)))
	life.settle(me, hospital)
	me.stats.hunger = 6.0
	me.stats.conscience = 0.1
	life.household_of(hospital).food = 0.0
	for building: BuildingZone in _town.buildings:
		me.known_places[building.building_id] = false
		me.seen[building.building_id] = {"food": 20.0, "people": 3, "day": 2.0}
	var below: Dictionary = LifePlanner.choose(me, life, _town, ctx["day_float"], ctx["rng"], false)
	_move_to(ctx, me, _spot(hospital, Vector2i(12, 9), 2))
	var above: Dictionary = LifePlanner.choose(me, life, _town, ctx["day_float"], ctx["rng"], false)
	_runner.assert_eq([above["scores"], above["targets"]], [below["scores"], below["targets"]], "upstairs they weigh the same errands the same way")
	_runner.assert_true(below["scores"].size() >= 3, "with several errands to weigh (%s)" % [below["scores"]])
	_runner.assert_eq(life.nearest_with_space(me.street_pos()), life.nearest_with_space(_spot(hospital, Vector2i(12, 9))), "and find the same neighbour")
	_end_town(ctx)


## Review focus 3: zombies downstairs, nobody comes down for no reason, but hunger will drive them out.
func _test_hiding_upstairs() -> void:
	var police: BuildingZone = _named("市區警局")
	var ctx: Dictionary = _town_world(10)
	var life: TownLife = ctx["life"]
	_town.damage_building_door(police, police.door_hp)
	var me: Agent = _add(ctx, AgentStats.Role.CIVILIAN, _spot(police, Vector2i(9, 6), 1))
	life.settle(me, police)
	life.household_of(police).food = 20.0
	_lurker(ctx, _spot(police, Vector2i(5, 5)))
	var flights: int = 0
	var was: int = me.floor_index
	for _i: int in range(600):
		_run_for(ctx, 0.1)
		flights += int(me.floor_index != was)
		was = me.floor_index
	_runner.assert_eq([flights, me.stats.state_name], [0, &"SHELTERED"], "with a zombie below they sit tight upstairs")
	_runner.assert_true(LifeFSM.is_besieged(me, ctx["grid"]), "which is to be besieged")

	me.stats.hunger = LifeRules.HUNGRY
	me.stats.carried_food = 0.0
	life.household_of(police).food = 0.0
	var seconds: float = 0.0
	while me.floor_index > 0 and seconds < 30.0:
		_run_for(ctx, 0.1)
		seconds += 0.1
	_runner.assert_eq(me.floor_index, 0, "but hunger with nothing in the house drives them down")
	_end_town(ctx)


func _test_defenders_come_down() -> void:
	var police: BuildingZone = _named("市區警局")
	var ctx: Dictionary = _town_world(12)
	var life: TownLife = ctx["life"]
	var guard: Agent = _add(ctx, AgentStats.Role.ARMED, _spot(police, Vector2i(9, 6), 1))
	life.settle(guard, police)
	guard.stats.nerve = 0.95
	police.enter(guard, true)
	guard.current_building = police
	var house: BuildingZone = _town.get_buildings_by_type(BuildingZone.BuildingType.HOUSE)[0]
	var raid := RaidBoard.Raid.new()
	raid.home = house
	raid.target = police
	for i: int in range(3):
		var raider: Agent = _add(ctx, AgentStats.Role.CIVILIAN, police.get_outside_door_world_pos() + Vector2(i * 4, 0))
		life.settle(raider, house)
		raider.raid = raid
		raid.party.append(raider)
	raid.captain = raid.party[0]
	life.raid_board.raids.append(raid)
	life.raid_board._confront(raid, raid.party.duplicate(), 2.5)
	_runner.assert_eq([raid.phase, guard.stats.state_name], [RaidBoard.Phase.FIGHTING, &"FIGHT"], "the guard upstairs joins the fight")
	_run_for(ctx, 20.0)
	_runner.assert_eq(guard.floor_index, 0, "and comes down")
	_runner.assert_true(guard.position.distance_to(_inside_door(police)) <= 20.0, "to the inside of the door")
	_end_town(ctx)


func _layer_cells(layer: TileMapLayer, building: BuildingZone) -> int:
	var count: int = 0
	for y: int in range(building.tile_rect.position.y, building.tile_rect.end.y):
		for x: int in range(building.tile_rect.position.x, building.tile_rect.end.x):
			if layer.get_cell_source_id(Vector2i(x, y)) != -1:
				count += 1
	return count


func _test_floor_layers() -> void:
	_town.generate_town(FIRST_SEED, PixelArtGenerator.create_town_tileset_texture())
	var hospital: BuildingZone = _named("中央醫院")
	var police: BuildingZone = _named("市區警局")
	_runner.assert_eq(_town.floor_layers.size(), 3, "one picture for the ground-floor stairs and one for each floor above")
	var stair_tile: Vector2i = hospital.stairs[0]
	for f: int in range(3):
		var art: int = _town.floor_layers[f].get_cell_atlas_coords(stair_tile).x
		_runner.assert_eq(art, TownMap.TILE_STAIRS_UP if f < 2 else TownMap.TILE_STAIRS_DOWN, "floor %d of the hospital shows where its stairs lead" % (f + 1))
	_runner.assert_eq(_town.floor_layers[1].get_cell_atlas_coords(police.stairs[0]).x, TownMap.TILE_STAIRS_DOWN, "from the police station's top floor the stairs only go down")
	var area: int = hospital.tile_rect.get_area()
	_runner.assert_eq(_layer_cells(_town.floor_layers[2], hospital), area, "the third floor covers the whole hospital")
	_runner.assert_eq(_layer_cells(_town.floor_layers[2], police), 0, "and nothing is drawn over a building without one")
	_runner.assert_true(_town.floor_layers[1].get_cell_atlas_coords(hospital.door_tile).x != TownMap.TILE_DOOR_CLOSED, "there is no door upstairs")

	_town.show_floor(0)
	_runner.assert_true(_town.floor_layers[0].visible and not _town.floor_layers[1].visible and not _town.floor_layers[2].visible, "floor 1: no upper floors drawn")
	_runner.assert_eq(_town.tile_layer.modulate, Color.WHITE, "floor 1: the town is lit")
	_town.show_floor(1)
	_runner.assert_true(_town.floor_layers[1].visible and not _town.floor_layers[2].visible, "floor 2: only the second floor is drawn")
	_runner.assert_true(_town.tile_layer.modulate.r < 0.8 and _town.floor_layers[0].modulate.r < 0.8, "floor 2: the street is dimmed")
	_runner.assert_eq(_town.floor_layers[1].modulate, Color.WHITE, "floor 2: the floor itself is lit")
	_town.show_floor(0)


## The game itself, paused and empty, on the first of the test maps.
func _paused_sim() -> MainSimulation:
	SimConfig.reset_to_defaults()
	SimConfig.map_seed = FIRST_SEED
	SimConfig.initial_population = 40
	SimConfig.initial_infected = 0
	SimConfig.sim_speed = 0.0
	var sim: MainSimulation = (load("res://main/main_simulation.tscn") as PackedScene).instantiate()
	_runner.add_child(sim)
	return sim


func _close_sim(sim: MainSimulation) -> void:
	sim.free()
	SimConfig.reset_to_defaults()


func _of(sim: MainSimulation, building_name: String) -> BuildingZone:
	for building: BuildingZone in sim.town_map.buildings:
		if building.building_name == building_name:
			return building
	return null


## Puts one of the spawned people on a given floor of a building, or out in the street for floor -1.
func _place(sim: MainSimulation, index: int, building: BuildingZone, f: int, tile: Vector2i) -> Agent:
	var agent: Agent = sim.agents[index]
	var street: Vector2 = sim.town_map.nav_grid.tile_to_world(building.tile_rect.position + tile)
	sim.town_map.put_agent(agent, sim.town_map.place_at(street, f))
	sim.spatial_grid.move(agent, agent.position)
	return agent


## Sends the whole starting population out of the way, so only those a test places are about.
func _clear_out(sim: MainSimulation) -> void:
	for agent: Agent in sim.agents:
		if agent.current_building != null:
			(agent.current_building as BuildingZone).leave(agent)
			agent.current_building = null
		var away: Vector2 = sim.town_map.nav_grid.tile_to_world(Vector2i(90 + agent.stats.agent_id % 40, 47))
		sim.town_map.put_agent(agent, away)
		sim.spatial_grid.move(agent, away)


func _key(sim: MainSimulation, keycode: Key) -> void:
	var event := InputEventKey.new()
	event.keycode = keycode
	event.pressed = true
	sim._unhandled_input(event)


func _drawn_at(agent: Agent) -> Vector2:
	return agent.position + agent.visual.position


func _test_floor_view() -> void:
	var sim := _paused_sim()
	var hospital: BuildingZone = _of(sim, "中央醫院")
	var police: BuildingZone = _of(sim, "市區警局")
	var second: Agent = _place(sim, 0, hospital, 1, Vector2i(3, 3))
	var third: Agent = _place(sim, 1, hospital, 2, Vector2i(4, 3))
	var below: Agent = _place(sim, 2, hospital, 0, Vector2i(5, 3))
	var other: Agent = _place(sim, 3, police, 0, Vector2i(3, 3))
	var street: Agent = sim.agents[4]
	var outside: Vector2 = hospital.door_world_pos + Vector2(hospital.door_outward) * 48.0
	sim.town_map.put_agent(street, outside)
	var drop_up: SupplyDrop = sim.supply_manager.add_drop(SupplyDrop.Kind.MEDICINE, second.position + Vector2(16.0, 0.0))

	sim.step_frame(0.05)
	_runner.assert_true(not second.visual.visible and not third.visual.visible and not drop_up.visible, "floor 1: what is upstairs is out of sight")
	_runner.assert_true(below.visual.visible and other.visual.visible and street.visual.visible, "floor 1: everyone on the ground shows")
	_runner.assert_eq(street.visual.modulate, Color.WHITE, "floor 1: and shows in full")

	sim.set_view_floor(1)
	_runner.assert_true(second.visual.visible and drop_up.visible, "floor 2: the second floor shows")
	_runner.assert_eq(_drawn_at(second), second.street_pos(), "drawn where their building stands")
	_runner.assert_eq(drop_up.position + drop_up.draw_offset, sim.town_map.street_pos(drop_up.position), "crates too")
	_runner.assert_true(not third.visual.visible, "floor 2: the third floor does not")
	_runner.assert_true(not below.visual.visible, "floor 2: nor anyone under a floor being shown")
	_runner.assert_true(street.visual.visible and street.visual.modulate.r < 0.8, "floor 2: the street shows, dimmed")

	sim.set_view_floor(2)
	_runner.assert_true(third.visual.visible and third.visual.modulate == Color.WHITE, "floor 3: the top floor of the hospital")
	_runner.assert_true(other.visual.visible and other.visual.modulate.r < 0.8, "floor 3: a building without one is dimmed, those inside still seen")
	_runner.assert_true(not second.visual.visible and not below.visual.visible and not drop_up.visible, "floor 3: nothing from under it")

	var late: SupplyDrop = sim.supply_manager.add_drop(SupplyDrop.Kind.WEAPON, street.position)
	_runner.assert_true(late.visible and late.modulate.r < 0.8, "a crate landing while upstairs is shown takes the view it lands in")

	# A shot upstairs is drawn between where the two of them appear.
	third.visual.show_shot_tracer(third.position + Vector2(32.0, 0.0))
	_runner.assert_eq(third.visual._tracer_end_local, Vector2(32.0, 0.0), "tracers upstairs point at their target")
	_close_sim(sim)


func _test_floor_controls() -> void:
	var sim := _paused_sim()
	var buttons: FloorButtons = sim.hud.floor_buttons
	_runner.assert_eq(sim.view_floor, 0, "starts on floor 1")
	_key(sim, KEY_E)
	_runner.assert_eq(sim.view_floor, 1, "E goes up")
	_runner.assert_eq(buttons.pressed_floor(), 1, "and the button follows")
	_key(sim, KEY_E)
	_key(sim, KEY_E)
	_runner.assert_eq(sim.view_floor, 2, "no higher than floor 3")
	_key(sim, KEY_Q)
	_runner.assert_eq(sim.view_floor, 1, "Q goes down")
	_key(sim, KEY_Q)
	_key(sim, KEY_Q)
	_runner.assert_eq(sim.view_floor, 0, "no lower than floor 1")
	buttons.button(2).pressed.emit()
	_runner.assert_eq(sim.view_floor, 2, "the buttons choose a floor")
	_runner.assert_true(sim.town_map.floor_layers[2].visible, "and the map changes with it")
	_key(sim, KEY_3)
	_runner.assert_eq(sim.god_toolbar.selected, GodPowers.Power.LIGHTNING, "number keys still pick powers")
	_runner.assert_eq(sim.view_floor, 2, "and leave the floor alone")
	var theme_font: Font = UIThemeBuilder.build_dark_theme().default_font
	_runner.assert_true(theme_font.has_char("樓".unicode_at(0)), "the font can say floor")

	sim.start_new_simulation()
	_runner.assert_eq(sim.view_floor, 0, "a restart goes back to floor 1")
	_runner.assert_eq(buttons.pressed_floor(), 0, "button and all")
	_runner.assert_true(not sim.town_map.floor_layers[2].visible, "map and all")
	_close_sim(sim)


func _test_floor_follow() -> void:
	var sim := _paused_sim()
	var hospital: BuildingZone = _of(sim, "中央醫院")
	var watched: Agent = _place(sim, 0, hospital, 0, Vector2i(3, 3))
	sim.camera.follow_agent(watched)
	sim.step_frame(0.05)
	_runner.assert_eq(sim.view_floor, 0, "following someone on the ground")
	_place(sim, 0, hospital, 2, Vector2i(3, 3))
	sim.step_frame(0.05)
	sim.camera.step_camera(0.05)
	_runner.assert_eq(sim.view_floor, 2, "the view goes upstairs with them")
	_runner.assert_eq(sim.camera.position, watched.street_pos(), "and the camera stays over their building")

	sim.set_view_floor(0)
	_runner.assert_true(sim.camera.followed_agent == null, "choosing a floor by hand stops following")
	sim.step_frame(0.05)
	_runner.assert_eq(sim.view_floor, 0, "and stays chosen")

	sim.camera.follow_agent(watched)
	sim.step_frame(0.05)
	watched.stats.hp = 0.0
	sim._remove_dead(sim.ai_scheduler.collect_dead(sim.spatial_grid))
	sim.step_frame(0.05)
	_runner.assert_eq(sim.view_floor, 2, "the followed one dies upstairs: the view stays there")
	_runner.assert_true(sim.camera.followed_agent == null, "nobody is followed")
	_key(sim, KEY_Q)
	_runner.assert_eq(sim.view_floor, 1, "and floors can still be changed")

	var again: Agent = _place(sim, 0, hospital, 2, Vector2i(3, 3))
	sim.camera.follow_agent(again)
	sim.step_frame(0.05)
	sim.start_new_simulation()
	sim.step_frame(0.05)
	_runner.assert_eq(sim.view_floor, 0, "restart while watching floor 3: back to floor 1")
	_runner.assert_true(sim.camera.followed_agent == null, "following no one")
	_close_sim(sim)


func _test_upstairs_nameplate() -> void:
	var sim := _paused_sim()
	var hospital: BuildingZone = _of(sim, "中央醫院")
	sim.step_frame(0.05)
	_runner.assert_eq(sim.debug_overlay.upstairs_note("中央醫院"), "", "nobody upstairs: just the name")
	for i: int in range(23):
		_place(sim, i, hospital, 1 + i % 2, Vector2i(2 + i % 8, 2 + i / 8))
	sim.step_frame(0.05)
	_runner.assert_eq(sim.debug_overlay.upstairs_note("中央醫院"), "樓上 23 人", "the plate counts the people upstairs")
	for i: int in range(23, 27):
		var zombie: Agent = _place(sim, i, hospital, 2, Vector2i(2 + i - 23, 6))
		zombie.stats.role = AgentStats.Role.ZOMBIE
	sim.step_frame(0.05)
	_runner.assert_eq(sim.debug_overlay.upstairs_note("中央醫院"), "樓上 23 人・殭屍 4", "and the zombies among them")
	sim.set_view_floor(1)
	_runner.assert_eq(sim.debug_overlay.upstairs_note("中央醫院"), "", "looking upstairs there is no need to say")
	_close_sim(sim)


func _street(sim: MainSimulation, building: BuildingZone, tile: Vector2i) -> Vector2:
	return sim.town_map.nav_grid.tile_to_world(building.tile_rect.position + tile)


func _strike_at(sim: MainSimulation, power: int, pos: Vector2) -> void:
	sim.god_toolbar.select(power)
	sim.cast_at(pos)


func _test_picking_upstairs() -> void:
	var sim := _paused_sim()
	var hospital: BuildingZone = _of(sim, "中央醫院")
	_clear_out(sim)
	var above: Agent = _place(sim, 0, hospital, 1, Vector2i(2, 2))
	var below: Agent = _place(sim, 1, hospital, 0, Vector2i(2, 2))
	var spot: Vector2 = _street(sim, hospital, Vector2i(2, 2))
	sim.camera.set_zoom_level(2.0)
	sim.step_frame(0.05)
	_runner.assert_eq(sim.pick_agent_at_world_pos(spot), below, "floor 1: a click picks the one on the ground")
	sim.set_view_floor(1)
	_runner.assert_eq(sim.pick_agent_at_world_pos(spot), above, "floor 2: the same click picks the one upstairs, not the one under them")
	sim.observe_at(spot)
	_runner.assert_true(sim.inspector_and_log.get_inspector_title().contains(above.stats.display_name), "and their card opens")
	_runner.assert_true(sim.inspector_and_log._inspector_details.text.contains("2 樓"), "which says they are on the second floor")
	sim.observe_at(_street(sim, hospital, Vector2i(8, 6)))
	_runner.assert_eq(sim.inspector_and_log.get_inspector_title(), "中央醫院", "a click on empty floor shows the building")
	_runner.assert_true(sim.inspector_and_log._inspector_details.text.contains("1 樓 1 人・2 樓 1 人・3 樓 0 人"), "with how many are on each floor: " + sim.inspector_and_log._inspector_details.text)

	sim.god_toolbar.select(GodPowers.Power.INFECT)
	var target: Dictionary = sim.cursor_target(spot)
	_runner.assert_eq(target["agent"], above, "the cursor marks the one upstairs")
	_runner.assert_eq(target["pos"], above.street_pos(), "where they are drawn")

	# Nobody upstairs near here, so whoever stands under the floor being shown cannot be clicked.
	var hidden: Agent = _place(sim, 2, hospital, 0, Vector2i(1, 8))
	sim.step_frame(0.05)
	_runner.assert_eq(sim.pick_agent_at_world_pos(_street(sim, hospital, Vector2i(1, 8))), null, "hidden under the floor: cannot be picked")
	_runner.assert_eq(sim.pick_agent_at_world_pos(Vector2(hospital.world_rect.position.x - 6.0, hidden.position.y)), null, "not even from just outside the wall")
	_close_sim(sim)


func _test_powers_upstairs() -> void:
	var sim := _paused_sim()
	_clear_out(sim)
	var hospital: BuildingZone = _of(sim, "中央醫院")
	var above: Agent = _place(sim, 0, hospital, 1, Vector2i(2, 2))
	var below: Agent = _place(sim, 1, hospital, 0, Vector2i(2, 2))
	var spot: Vector2 = _street(sim, hospital, Vector2i(2, 2))
	sim.set_view_floor(1)
	sim.step_frame(0.05)
	_strike_at(sim, GodPowers.Power.LIGHTNING, spot)
	_runner.assert_true(above.stats.hp <= 0.0, "lightning on floor 2 kills the one upstairs")
	_runner.assert_eq(below.stats.hp, below.stats.max_hp, "and spares the one under them")
	_runner.assert_true(sim.inspector_and_log._log_text.text.contains("落雷擊中中央醫院"), "the log names the building")

	var climber: Agent = _place(sim, 2, hospital, 1, Vector2i(6, 2))
	climber.stats.role = AgentStats.Role.CIVILIAN
	climber.stats.nerve = 0.9
	_strike_at(sim, GodPowers.Power.WEAPON_DROP, _street(sim, hospital, Vector2i(7, 2)))
	_runner.assert_eq(sim.supply_manager.drops.size(), 1, "a crate lands")
	var crate: SupplyDrop = sim.supply_manager.drops[0]
	_runner.assert_eq(crate.floor_index, 1, "on the second floor")
	_runner.assert_eq(sim.supply_manager.nearest_useful(climber, 200.0), crate, "for those up there to fetch")
	_runner.assert_eq(sim.supply_manager.nearest_useful(below, 200.0), null, "and not for those below")

	var before: int = sim.agents.size()
	_strike_at(sim, GodPowers.Power.SEND_SURVIVORS, _street(sim, hospital, Vector2i(8, 6)))
	var arrivals: Array = sim.agents.slice(before)
	_runner.assert_eq(arrivals.size(), GodPowers.SURVIVORS_PER_CAST, "survivors arrive")
	_runner.assert_true(arrivals.all(func(a: Agent) -> bool: return a.floor_index == 1 and hospital.contains(a.position)), "all on the second floor")
	_runner.assert_true(arrivals.all(func(a: Agent) -> bool: return a.current_building == hospital), "and inside")

	# Where there is no second floor, powers act on the street as they always did.
	var house: BuildingZone = sim.town_map.get_buildings_by_type(BuildingZone.BuildingType.HOUSE)[0]
	var indoors: Agent = _place(sim, 3, house, 0, Vector2i(2, 2))
	var passer: Agent = sim.agents[4]
	sim.town_map.put_agent(passer, sim.town_map.nav_grid.tile_to_world(Vector2i(90, 47)))
	sim.spatial_grid.move(passer, passer.position)
	_strike_at(sim, GodPowers.Power.LIGHTNING, indoors.position)
	_runner.assert_true(indoors.stats.hp <= 0.0, "in a house: the same as from floor 1")
	_strike_at(sim, GodPowers.Power.LIGHTNING, passer.position)
	_runner.assert_true(passer.stats.hp <= 0.0, "in the street: the same as from floor 1")

	_strike_at(sim, GodPowers.Power.BREAK_DOOR, hospital.door_world_pos)
	_runner.assert_true(hospital.is_breached(), "the door can be broken while looking upstairs")
	_strike_at(sim, GodPowers.Power.REPAIR_DOOR, hospital.door_world_pos)
	_runner.assert_true(not hospital.is_breached(), "and repaired")
	_close_sim(sim)


## Review focus 5: the police station has no third floor, a pillar holds nobody, and off the map is nowhere.
func _test_clicks_where_there_is_nothing() -> void:
	var sim := _paused_sim()
	_clear_out(sim)
	var hospital: BuildingZone = _of(sim, "中央醫院")
	var police: BuildingZone = _of(sim, "市區警局")
	var constable: Agent = _place(sim, 0, police, 0, Vector2i(2, 2))
	var third: Agent = _place(sim, 1, hospital, 2, Vector2i(2, 2))
	var constable_upstairs: Agent = _place(sim, 2, police, 1, Vector2i(2, 2))
	sim.camera.set_zoom_level(2.0)
	sim.set_view_floor(2)
	sim.step_frame(0.05)
	_runner.assert_eq(sim.pick_agent_at_world_pos(_street(sim, police, Vector2i(2, 2))), constable, "no third floor at the police station: the click reaches the ground")
	var pillar := Vector2i(-1, -1)
	for y: int in range(1, hospital.tile_rect.size.y - 1):
		for x: int in range(1, hospital.tile_rect.size.x - 1):
			if pillar.x < 0 and sim.town_map.nav_grid.human_astar.is_point_solid(hospital.tile_rect.position + Vector2i(x, y)):
				pillar = Vector2i(x, y)
	_runner.assert_true(pillar.x >= 0, "the hospital has a pillar to click on")
	sim.camera.set_zoom_level(3.2)
	sim.observe_at(_street(sim, hospital, pillar))
	_runner.assert_eq(sim.inspector_and_log.get_inspector_title(), "中央醫院", "a click on a pillar shows the building")
	var casts: int = sim.god_powers.intervention_count
	_strike_at(sim, GodPowers.Power.WEAPON_DROP, _street(sim, hospital, pillar))
	_runner.assert_eq(sim.god_powers.intervention_count, casts, "a crate cannot land on a pillar")

	# The raw place of the one upstairs is off the map as far as the player is concerned.
	for nowhere: Vector2 in [third.position, constable_upstairs.position, Vector2(-40.0, -40.0)]:
		_runner.assert_eq(sim.pick_agent_at_world_pos(nowhere), null, "off the map nobody is picked (%s)" % nowhere)
		sim.observe_at(nowhere)
		for power: int in [GodPowers.Power.LIGHTNING, GodPowers.Power.INFECT, GodPowers.Power.SOUND, GodPowers.Power.BREAK_DOOR]:
			_strike_at(sim, power, nowhere)
		sim.god_toolbar.select(GodPowers.Power.LIGHTNING)
		_runner.assert_true(not sim.cursor_target(nowhere)["valid"], "the cursor says so")
	_runner.assert_eq(sim.god_powers.intervention_count, casts, "and no power goes off")
	_runner.assert_true(third.stats.hp == third.stats.max_hp and not third.stats.is_infected, "nobody is harmed")
	_strike_at(sim, GodPowers.Power.LIGHTNING, _street(sim, police, Vector2i(2, 2)))
	_runner.assert_true(constable.stats.hp <= 0.0, "at the police station the power acts on floor 1")
	_runner.assert_eq(constable_upstairs.stats.hp, constable_upstairs.stats.max_hp, "not on the floor above it")
	_close_sim(sim)


## The crate search reaches further than the rooms upstairs are apart.
func _test_crates_stay_on_their_floor() -> void:
	var sim := _paused_sim()
	_clear_out(sim)
	var hospital: BuildingZone = _of(sim, "中央醫院")
	var edge: int = hospital.tile_rect.size.x - 2
	var seeker: Agent = _place(sim, 0, hospital, 1, Vector2i(edge, 5))
	seeker.stats.role = AgentStats.Role.CIVILIAN
	seeker.stats.nerve = 0.9
	var next_room: Vector2 = sim.town_map.place_at(_street(sim, hospital, Vector2i(1, 5)), 2)
	sim.supply_manager.add_drop(SupplyDrop.Kind.WEAPON, next_room)
	_runner.assert_true(seeker.position.distance_to(next_room) <= SurvivorFSM.FETCH_RADIUS_PX, "a crate on the next floor lies within reach as the crow flies")
	_runner.assert_eq(sim.supply_manager.nearest_useful(seeker, SurvivorFSM.FETCH_RADIUS_PX), null, "but through a ceiling nobody knows it is there")
	_close_sim(sim)
