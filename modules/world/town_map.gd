class_name TownMap
extends Node2D

## Procedural town map generator owning TileMapLayer visuals, BuildingZones, and NavigationGrid.

const MAP_WIDTH_TILES: int = 88
const MAP_HEIGHT_TILES: int = 60
const TILE_SIZE: int = 16

const TILE_GRASS: int = 0
const TILE_ROAD: int = 1
const TILE_WALL: int = 2
const TILE_HOSPITAL_FLOOR: int = 3
const TILE_ARMORY_FLOOR: int = 4
const TILE_HOUSE_FLOOR: int = 5
const TILE_DOOR_CLOSED: int = 6
const TILE_DOOR_BROKEN: int = 7

const HORIZONTAL_ROADS: Array[Vector2i] = [
	Vector2i(2, 3),
	Vector2i(15, 16),
	Vector2i(28, 29),
	Vector2i(41, 42),
	Vector2i(55, 56),
]

const VERTICAL_ROADS: Array[Vector2i] = [
	Vector2i(2, 3),
	Vector2i(21, 22),
	Vector2i(42, 44),
	Vector2i(64, 65),
	Vector2i(84, 85),
]

const BLOCK_X_RANGES: Array[Vector2i] = [
	Vector2i(4, 20),
	Vector2i(23, 41),
	Vector2i(45, 63),
	Vector2i(66, 83),
]

const BLOCK_Y_RANGES: Array[Vector2i] = [
	Vector2i(4, 14),
	Vector2i(17, 27),
	Vector2i(30, 40),
	Vector2i(43, 54),
]

var buildings: Array[BuildingZone] = []
var nav_grid: NavigationGrid = NavigationGrid.new()
var tile_layer: TileMapLayer = null

var _atlas_cols: int = 8
var _open_walkable_tiles: Array[Vector2i] = []


## Returns true if any intact building encloses one world position without enclosing the other.
static func is_wall_occluded(pos_a: Vector2, pos_b: Vector2, town: TownMap) -> bool:
	if town == null:
		return false
	for b: BuildingZone in town.buildings:
		if b == null or b.is_breached():
			continue
		if b.world_rect.has_point(pos_a) != b.world_rect.has_point(pos_b):
			return true
	return false


## Generates the 88x60 town layout, buildings, navigation grids, and TileMapLayer visuals.
func generate_town(seed_value: int, tileset_texture: Texture2D = null) -> void:
	buildings.clear()
	_open_walkable_tiles.clear()
	nav_grid.setup(MAP_WIDTH_TILES, MAP_HEIGHT_TILES, TILE_SIZE)

	if tile_layer == null:
		tile_layer = TileMapLayer.new()
		tile_layer.name = "TileLayer"
		add_child(tile_layer)
	tile_layer.clear()

	var tex: Texture2D = tileset_texture if tileset_texture != null else _create_fallback_tileset_texture()
	_setup_tileset(tex)

	var tile_kinds: Array[int] = []
	tile_kinds.resize(MAP_WIDTH_TILES * MAP_HEIGHT_TILES)
	tile_kinds.fill(TILE_GRASS)

	# Paint perimeter walls
	for x in range(MAP_WIDTH_TILES):
		_mark_wall(tile_kinds, Vector2i(x, 0))
		_mark_wall(tile_kinds, Vector2i(x, MAP_HEIGHT_TILES - 1))
	for y in range(MAP_HEIGHT_TILES):
		_mark_wall(tile_kinds, Vector2i(0, y))
		_mark_wall(tile_kinds, Vector2i(MAP_WIDTH_TILES - 1, y))

	# Paint street grid
	for r in HORIZONTAL_ROADS:
		for y in range(r.x, r.y + 1):
			for x in range(2, MAP_WIDTH_TILES - 2):
				_mark_road(tile_kinds, Vector2i(x, y))
	for r in VERTICAL_ROADS:
		for x in range(r.x, r.y + 1):
			for y in range(2, MAP_HEIGHT_TILES - 3):
				_mark_road(tile_kinds, Vector2i(x, y))

	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value

	# Assign building types to the 4x4 grid of city blocks
	var hospital_col: int = rng.randi_range(1, 2)
	var hospital_row: int = 1
	var west_armory_row: int = rng.randi_range(1, 2)
	var east_armory_row: int = rng.randi_range(1, 2)

	var next_id: int = 1
	var house_num: int = 1
	for row in range(BLOCK_Y_RANGES.size()):
		for col in range(BLOCK_X_RANGES.size()):
			var bx_range := BLOCK_X_RANGES[col]
			var by_range := BLOCK_Y_RANGES[row]
			var block_w: int = bx_range.y - bx_range.x + 1
			var block_h: int = by_range.y - by_range.x + 1

			var btype: int = BuildingZone.BuildingType.HOUSE
			var bname: String = "House #%02d" % house_num
			var bw: int = rng.randi_range(7, mini(10, block_w - 2))
			var bh: int = rng.randi_range(5, mini(7, block_h - 2))
			var door_hp: float = 120.0
			var max_occ: int = 10

			if col == hospital_col and row == hospital_row:
				btype = BuildingZone.BuildingType.HOSPITAL
				bname = "Central Hospital"
				bw = mini(13, block_w - 2)
				bh = mini(8, block_h - 2)
				door_hp = 220.0
				max_occ = 30
			elif col == 0 and row == west_armory_row:
				btype = BuildingZone.BuildingType.ARMORY
				bname = "West Armory"
				bw = mini(9, block_w - 2)
				bh = mini(7, block_h - 2)
				door_hp = 260.0
				max_occ = 16
			elif col == 3 and row == east_armory_row:
				btype = BuildingZone.BuildingType.ARMORY
				bname = "East Armory"
				bw = mini(9, block_w - 2)
				bh = mini(7, block_h - 2)
				door_hp = 260.0
				max_occ = 16
			else:
				house_num += 1

			var x_slack: int = maxi(0, block_w - bw - 2)
			var bx: int = bx_range.x + 1 + (rng.randi_range(0, x_slack) if x_slack > 0 else 0)
			# Keep south wall aligned with the bottom of the block so door_tile + (0, 1) opens directly onto the street.
			var by: int = by_range.y - bh + 1
			var rect := Rect2i(bx, by, bw, bh)
			var building := _place_building(tile_kinds, next_id, bname, btype, rect, door_hp, max_occ, rng)
			buildings.append(building)
			next_id += 1

	# Commit tile visuals and collect open/road spawn tiles
	for y in range(MAP_HEIGHT_TILES):
		for x in range(MAP_WIDTH_TILES):
			var tile := Vector2i(x, y)
			var kind: int = tile_kinds[y * MAP_WIDTH_TILES + x]
			tile_layer.set_cell(tile, 0, _atlas_coords(kind))
			if kind == TILE_GRASS or kind == TILE_ROAD:
				_open_walkable_tiles.append(tile)


func _place_building(
	tile_kinds: Array[int],
	building_id: int,
	building_name: String,
	btype: int,
	rect: Rect2i,
	door_hp: float,
	max_occupants: int,
	rng: RandomNumberGenerator
) -> BuildingZone:
	var floor_tile: int = TILE_HOUSE_FLOOR
	if btype == BuildingZone.BuildingType.HOSPITAL:
		floor_tile = TILE_HOSPITAL_FLOOR
	elif btype == BuildingZone.BuildingType.ARMORY:
		floor_tile = TILE_ARMORY_FLOOR

	for y in range(rect.position.y, rect.end.y):
		for x in range(rect.position.x, rect.end.x):
			var tile := Vector2i(x, y)
			var is_border := (
				x == rect.position.x
				or x == rect.end.x - 1
				or y == rect.position.y
				or y == rect.end.y - 1
			)
			if is_border:
				_mark_wall(tile_kinds, tile)
			else:
				tile_kinds[y * MAP_WIDTH_TILES + x] = floor_tile
				nav_grid.set_wall(tile, false)

	var door_x: int = clampi(
		rect.position.x + int(rect.size.x / 2) + rng.randi_range(-1, 1),
		rect.position.x + 1,
		rect.end.x - 2
	)
	var door_tile := Vector2i(door_x, rect.end.y - 1)
	tile_kinds[door_tile.y * MAP_WIDTH_TILES + door_tile.x] = TILE_DOOR_CLOSED
	nav_grid.set_door(door_tile, true)

	var zone := BuildingZone.new()
	zone.building_id = building_id
	zone.building_name = building_name
	zone.building_type = btype
	zone.tile_rect = rect
	zone.world_rect = Rect2(
		Vector2(rect.position) * float(TILE_SIZE),
		Vector2(rect.size) * float(TILE_SIZE)
	)
	zone.door_tile = door_tile
	zone.door_world_pos = nav_grid.tile_to_world(door_tile)
	zone.door_hp = door_hp
	zone.max_door_hp = door_hp
	zone.max_occupants = max_occupants
	return zone


func _mark_wall(tile_kinds: Array[int], tile: Vector2i) -> void:
	tile_kinds[tile.y * MAP_WIDTH_TILES + tile.x] = TILE_WALL
	nav_grid.set_wall(tile, true)


func _mark_road(tile_kinds: Array[int], tile: Vector2i) -> void:
	tile_kinds[tile.y * MAP_WIDTH_TILES + tile.x] = TILE_ROAD
	nav_grid.set_road(tile)


func _setup_tileset(tex: Texture2D) -> void:
	_atlas_cols = maxi(1, int(tex.get_width() / TILE_SIZE))
	var ts := TileSet.new()
	ts.tile_size = Vector2i(TILE_SIZE, TILE_SIZE)
	var atlas := TileSetAtlasSource.new()
	atlas.texture = tex
	atlas.texture_region_size = Vector2i(TILE_SIZE, TILE_SIZE)
	for idx in range(8):
		atlas.create_tile(_atlas_coords(idx))
	ts.add_source(atlas, 0)
	tile_layer.tile_set = ts


func _atlas_coords(tile_index: int) -> Vector2i:
	return Vector2i(tile_index % _atlas_cols, int(tile_index / _atlas_cols))


func _create_fallback_tileset_texture() -> ImageTexture:
	var img := Image.create(TILE_SIZE * 8, TILE_SIZE, false, Image.FORMAT_RGBA8)
	var base_colors: Array[Color] = [
		Color(0.18, 0.30, 0.20), # 0: grass
		Color(0.21, 0.22, 0.26), # 1: road
		Color(0.37, 0.33, 0.31), # 2: wall
		Color(0.72, 0.79, 0.83), # 3: hospital floor
		Color(0.32, 0.35, 0.32), # 4: armory floor
		Color(0.48, 0.35, 0.24), # 5: house floor
		Color(0.65, 0.45, 0.24), # 6: closed door
		Color(0.27, 0.20, 0.16), # 7: broken door
	]
	for idx in range(8):
		var ox: int = idx * TILE_SIZE
		var base: Color = base_colors[idx]
		for py in range(TILE_SIZE):
			for px in range(TILE_SIZE):
				var col: Color = base
				if idx == TILE_GRASS and ((px * 7 + py * 13) % 11 == 0):
					col = base.darkened(0.15)
				elif idx == TILE_ROAD and (py == 7 or py == 8) and (px % 4 < 2):
					col = base.lightened(0.14)
				elif idx == TILE_WALL and (py % 4 == 0 or (px + (py / 4) * 4) % 8 == 0):
					col = base.darkened(0.25)
				elif (idx == TILE_HOSPITAL_FLOOR or idx == TILE_ARMORY_FLOOR) and (px == 0 or py == 0):
					col = base.darkened(0.10)
				elif idx == TILE_HOUSE_FLOOR and (py % 4 == 0):
					col = base.darkened(0.14)
				elif idx == TILE_DOOR_CLOSED and (px == 0 or px == 15 or py == 0 or py == 15):
					col = base.darkened(0.35)
				elif idx == TILE_DOOR_BROKEN and ((px + py) % 3 == 0):
					col = base.lightened(0.20)
				img.set_pixel(ox + px, py, col)
	return ImageTexture.create_from_image(img)


## Returns the nearest enterable shelter, falling back to nearest intact or any building.
func get_nearest_shelter(world_pos: Vector2) -> BuildingZone:
	var best_enterable: BuildingZone = null
	var best_enterable_dist: float = INF
	var best_intact: BuildingZone = null
	var best_intact_dist: float = INF
	var best_any: BuildingZone = null
	var best_any_dist: float = INF

	for b in buildings:
		var d: float = b.door_world_pos.distance_squared_to(world_pos)
		if b.can_enter() and d < best_enterable_dist:
			best_enterable_dist = d
			best_enterable = b
		if not b.is_breached() and d < best_intact_dist:
			best_intact_dist = d
			best_intact = b
		if d < best_any_dist:
			best_any_dist = d
			best_any = b

	if best_enterable != null:
		return best_enterable
	if best_intact != null:
		return best_intact
	return best_any


## Returns all buildings matching the specified BuildingZone.BuildingType.
func get_buildings_by_type(btype: int) -> Array[BuildingZone]:
	var out: Array[BuildingZone] = []
	for b in buildings:
		if b.building_type == btype:
			out.append(b)
	return out


## Damages a building's door; unlocks zombie pathing and emits SimEvents.building_breached on breach.
func damage_building_door(building: BuildingZone, amount: float) -> bool:
	if building == null:
		return false
	var just_breached: bool = building.damage_door(amount)
	if just_breached:
		nav_grid.set_door(building.door_tile, false)
		if tile_layer != null:
			tile_layer.set_cell(building.door_tile, 0, _atlas_coords(TILE_DOOR_BROKEN))
		if SimEvents != null:
			SimEvents.building_breached.emit(building.building_id, building.building_name)
	return just_breached


## Returns a random walkable road or open grass world position.
func random_road_or_open_pos(rng: RandomNumberGenerator) -> Vector2:
	if _open_walkable_tiles.is_empty():
		return Vector2(float(MAP_WIDTH_TILES * TILE_SIZE) * 0.5, float(MAP_HEIGHT_TILES * TILE_SIZE) * 0.5)
	var idx: int = rng.randi_range(0, _open_walkable_tiles.size() - 1)
	return nav_grid.tile_to_world(_open_walkable_tiles[idx])
