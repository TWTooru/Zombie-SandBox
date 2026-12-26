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
