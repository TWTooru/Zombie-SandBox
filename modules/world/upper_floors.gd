class_name UpperFloors
extends RefCounted

## Lays the floors above the big buildings out as rooms of their own below the street map, too far from
## the street and from each other to see or reach across, and puts one staircase in each of those buildings.
## Draws no random numbers: the same map number is still the same town.

## Solid tiles between two rooms, and between a room and the street; more than anyone can see.
const GAP_TILES: int = 12
## Stairs stand at least this far from the inside of the front door.
const STAIR_DOOR_TILES: int = 6
## The tallest building footprint that can have floors, the prison's, and the rim below the rooms.
const EXTRA_ROWS: int = GAP_TILES + 22 + 1
const MAX_FLOORS: int = 3
const FLOORS_BY_NAME: Dictionary = {"中央醫院": 3, "市區警局": 2, "高牆監獄": 2, "大型量販超市": 2}


static func build(town: TownMap) -> void:
	var nav: NavigationGrid = town.nav_grid
	for y: int in range(TownMap.MAP_HEIGHT_TILES, nav.height):
		for x: int in range(nav.width):
			nav.set_wall(Vector2i(x, y), true)
	var next_x: int = 1
	for building: BuildingZone in town.buildings:
		var floors: int = FLOORS_BY_NAME.get(building.building_name, 1)
		building.floor_count = floors
		building.floor_rects = [building.world_rect]
		building.stairs.clear()
		building.beds = building.interior_tiles.duplicate()
		if floors == 1:
			continue
		var ground: Rect2i = building.tile_rect
		var stair: Vector2i = _stair_offset(nav, building)
		building.stairs.append(ground.position + stair)
		for f: int in range(1, floors):
			var room := Rect2i(Vector2i(next_x, TownMap.MAP_HEIGHT_TILES + GAP_TILES), ground.size)
			next_x = room.end.x + GAP_TILES
			assert(room.end.x < nav.width and room.end.y < nav.height, "no room left for an upper floor")
			# The same outer walls and pillars as the ground floor, without the door.
			for y: int in range(1, ground.size.y - 1):
				for x: int in range(1, ground.size.x - 1):
					var below: Vector2i = ground.position + Vector2i(x, y)
					nav.set_wall(room.position + Vector2i(x, y), nav.human_astar.is_point_solid(below))
			building.floor_rects.append(Rect2(Vector2(room.position * TownMap.TILE_SIZE), building.world_rect.size))
			building.stairs.append(room.position + stair)
		building.beds = _deal_beds(nav, building)


## Which tile of the room has the stairs: against a wall, clear of the door, and the furthest from it.
static func _stair_offset(nav: NavigationGrid, building: BuildingZone) -> Vector2i:
	var rect: Rect2i = building.tile_rect
	var inside: Vector2i = building.door_tile - building.door_outward
	var best := Vector2i(-1, -1)
	var best_dist: float = -1.0
	for y: int in range(rect.position.y + 1, rect.end.y - 1):
		for x: int in range(rect.position.x + 1, rect.end.x - 1):
			var tile := Vector2i(x, y)
			var at_wall: bool = x == rect.position.x + 1 or y == rect.position.y + 1 or x == rect.end.x - 2 or y == rect.end.y - 2
			if not at_wall or nav.human_astar.is_point_solid(tile):
				continue
			var dist: float = (tile - inside).length_squared()
			if dist >= STAIR_DOOR_TILES * STAIR_DOOR_TILES and dist > best_dist:
				best_dist = dist
				best = tile
	assert(best != Vector2i(-1, -1), "nowhere to put the stairs in " + building.building_name)
	return best - rect.position


## Every tile someone can sleep on, taking one from each floor in turn.
static func _deal_beds(nav: NavigationGrid, building: BuildingZone) -> Array[Vector2i]:
	var by_floor: Array = []
	var longest: int = 0
	for f: int in range(building.floor_count):
		var origin := Vector2i(building.floor_rects[f].position) / TownMap.TILE_SIZE
		var spots: Array[Vector2i] = []
		for tile: Vector2i in building.interior_tiles:
			var here: Vector2i = origin + tile - building.tile_rect.position
			if here != building.stairs[f] and not nav.human_astar.is_point_solid(here):
				spots.append(here)
		by_floor.append(spots)
		longest = maxi(longest, spots.size())
	var beds: Array[Vector2i] = []
	for i: int in range(longest):
		for spots: Array[Vector2i] in by_floor:
			if i < spots.size():
				beds.append(spots[i])
	return beds
