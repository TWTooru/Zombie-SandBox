class_name TownMap
extends Node2D

## Procedural 264x180 regional map generator owning TileMapLayer visuals, BuildingZones, landmarks, and NavigationGrid.

const MAP_WIDTH_TILES: int = 264
const MAP_HEIGHT_TILES: int = 180
const TILE_SIZE: int = 16

const TILE_GRASS: int = 0
const TILE_ROAD: int = 1
const TILE_WALL: int = 2
const TILE_HOSPITAL_FLOOR: int = 3
const TILE_ARMORY_FLOOR: int = 4
const TILE_HOUSE_FLOOR: int = 5
const TILE_DOOR_CLOSED: int = 6
const TILE_DOOR_BROKEN: int = 7
const TILE_WATER: int = 8
const TILE_BRIDGE: int = 9
const TILE_SUPERMARKET_FLOOR: int = 10
const TILE_PRISON_WALL: int = 11
const TILE_PRISON_FLOOR: int = 12
const TILE_TRANSIT_FLOOR: int = 13
const TILE_FARM_FLOOR: int = 14
const TILE_FARMLAND: int = 15

const TILE_STAIRS_UP: int = 16
const TILE_STAIRS_DOWN: int = 17

const ATLAS_TILE_COUNT: int = 18
## How the rest of the town looks while an upper floor is being looked at.
const DIMMED := Color(0.5, 0.5, 0.58)
## Everything from here down is upstairs rooms, not street.
const STREET_HEIGHT_PX: float = float(MAP_HEIGHT_TILES * TILE_SIZE)

const HORIZONTAL_ROADS: Array[Vector2i] = [
	Vector2i(2, 3),
	Vector2i(46, 49),
	Vector2i(88, 90),
	Vector2i(128, 131),
	Vector2i(175, 176),
]

const VERTICAL_ROADS: Array[Vector2i] = [
	Vector2i(2, 3),
	Vector2i(40, 42),
	Vector2i(78, 81),
	Vector2i(118, 121),
	Vector2i(156, 158),
	Vector2i(188, 190),
]

const BLOCK_X_RANGES: Array[Vector2i] = [
	Vector2i(4, 39),
	Vector2i(43, 77),
	Vector2i(82, 117),
	Vector2i(122, 155),
	Vector2i(159, 187),
]

const BLOCK_Y_RANGES: Array[Vector2i] = [
	Vector2i(4, 45),
	Vector2i(50, 87),
	Vector2i(91, 127),
	Vector2i(132, 174),
]

const WEST_SHORE_ROAD_MAX_X: int = 190
const WEST_SHORE_ROAD_MAX_Y: int = 176
const BRIDGE_X_START: int = 188
const BRIDGE_X_END: int = 216
const NORTH_BRIDGE_Y: Vector2i = Vector2i(46, 49)
const SOUTH_BRIDGE_Y: Vector2i = Vector2i(128, 131)
const RURAL_ROAD_X: Vector2i = Vector2i(215, 216)
const RURAL_ROAD_Y: Vector2i = Vector2i(24, 156)

signal door_repaired(building: BuildingZone)

var buildings: Array[BuildingZone] = []
var farmland_rect: Rect2i = Rect2i()
var landmarks: Array[Dictionary] = []
var nav_grid: NavigationGrid = NavigationGrid.new()
var tile_layer: TileMapLayer = null
## Drawn over the buildings: [0] the stairs on the ground floor, [f] the whole of floor f.
var floor_layers: Array[TileMapLayer] = []
## Which floor is being looked at; 0 is the ground.
var view_floor: int = 0
var _tall_buildings: Array[BuildingZone] = []

var _atlas_cols: int = ATLAS_TILE_COUNT
var _atlas_tile_count: int = ATLAS_TILE_COUNT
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


## Generates the 264x180 regional layout with river, dual bridges, spacious strongholds, east-shore farm, and navigation grids.
func generate_town(seed_value: int, tileset_texture: Texture2D = null) -> void:
	buildings.clear()
	landmarks.clear()
	_open_walkable_tiles.clear()
	nav_grid.setup(MAP_WIDTH_TILES, MAP_HEIGHT_TILES + UpperFloors.EXTRA_ROWS, TILE_SIZE)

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

	_paint_perimeter_walls(tile_kinds)
	_paint_west_shore_roads(tile_kinds)

	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value

	# Paint winding river and east-shore rural spine road, then carve bridges across both main arteries.
	var river_phase: float = rng.randf_range(0.0, TAU)
	_paint_river(tile_kinds, river_phase)
	_paint_road_rect(tile_kinds, RURAL_ROAD_X.x, RURAL_ROAD_Y.x, RURAL_ROAD_X.y, RURAL_ROAD_Y.y)
	_paint_bridge(tile_kinds, BRIDGE_X_START, NORTH_BRIDGE_Y.x, BRIDGE_X_END, NORTH_BRIDGE_Y.y)
	_paint_bridge(tile_kinds, BRIDGE_X_START, SOUTH_BRIDGE_Y.x, BRIDGE_X_END, SOUTH_BRIDGE_Y.y)

	var next_id: int = 1
	var house_num: int = 1

	var placed_counts := _populate_west_shore(tile_kinds, rng, next_id, house_num)
	next_id = placed_counts.x
	house_num = placed_counts.y

	_populate_east_shore(tile_kinds, rng, next_id, house_num)
	_populate_landmarks(river_phase)
	UpperFloors.build(self)

	# Commit tile visuals and collect outdoor walkable spawn tiles.
	for y in range(MAP_HEIGHT_TILES):
		var row_offset: int = y * MAP_WIDTH_TILES
		for x in range(MAP_WIDTH_TILES):
			var tile := Vector2i(x, y)
			var kind: int = tile_kinds[row_offset + x]
			tile_layer.set_cell(tile, 0, _atlas_coords(kind))
			if kind == TILE_GRASS or kind == TILE_ROAD or kind == TILE_BRIDGE or kind == TILE_FARMLAND:
				_open_walkable_tiles.append(tile)
	_paint_floors()


## Upstairs rooms are drawn where their building stands, one layer a floor.
func _paint_floors() -> void:
	if floor_layers.is_empty():
		for i: int in range(UpperFloors.MAX_FLOORS):
			var layer := TileMapLayer.new()
			layer.name = "FloorLayer%d" % i
			add_child(layer)
			floor_layers.append(layer)
	for layer: TileMapLayer in floor_layers:
		layer.clear()
		layer.tile_set = tile_layer.tile_set
	_tall_buildings.clear()
	for building: BuildingZone in buildings:
		if building.floor_count == 1:
			continue
		_tall_buildings.append(building)
		var wall: Vector2i = tile_layer.get_cell_atlas_coords(building.tile_rect.position)
		var ground: Vector2i = _atlas_coords(_floor_tile_for_type(building.building_type))
		for f: int in range(building.floor_count):
			var stair_kind: int = TILE_STAIRS_UP if f < building.floor_count - 1 else TILE_STAIRS_DOWN
			var stair: Vector2i = building.stairs[0]
			floor_layers[f].set_cell(stair, 0, _atlas_coords(stair_kind))
			if f == 0:
				continue
			var room := Vector2i(building.floor_rects[f].position) / TILE_SIZE
			for y: int in range(building.tile_rect.size.y):
				for x: int in range(building.tile_rect.size.x):
					var tile: Vector2i = building.tile_rect.position + Vector2i(x, y)
					if tile == stair:
						continue
					var solid: bool = nav_grid.human_astar.is_point_solid(room + Vector2i(x, y))
					floor_layers[f].set_cell(tile, 0, wall if solid else ground)
	show_floor(view_floor)


## Draws the floor being looked at over its buildings and dims everything else.
func show_floor(floor_index: int) -> void:
	view_floor = floor_index
	var rest: Color = DIMMED if floor_index > 0 else Color.WHITE
	if tile_layer != null:
		tile_layer.modulate = rest
	for i: int in range(floor_layers.size()):
		floor_layers[i].visible = i == 0 or i == floor_index
		floor_layers[i].modulate = rest if i == 0 else Color.WHITE


## Whether something at `pos` on floor `floor_index` is on screen: the floor looked at, and the ground
## wherever that floor does not lie over it.
func is_seen(floor_index: int, pos: Vector2) -> bool:
	if floor_index == view_floor:
		return true
	if floor_index > 0:
		return false
	var over: BuildingZone = tall_building_at(pos)
	return over == null or over.floor_count <= view_floor


## Shows, dims, or hides something accordingly.
func apply_view(item: CanvasItem, floor_index: int, pos: Vector2) -> void:
	item.visible = is_seen(floor_index, pos)
	item.modulate = Color.WHITE if floor_index == view_floor else DIMMED


## The building with upper floors standing at this street spot, or null.
func tall_building_at(street: Vector2) -> BuildingZone:
	for building: BuildingZone in _tall_buildings:
		if building.world_rect.has_point(street):
			return building
	return null


func _paint_perimeter_walls(tile_kinds: Array[int]) -> void:
	for x in range(MAP_WIDTH_TILES):
		_mark_wall(tile_kinds, Vector2i(x, 0))
		_mark_wall(tile_kinds, Vector2i(x, MAP_HEIGHT_TILES - 1))
	for y in range(MAP_HEIGHT_TILES):
		_mark_wall(tile_kinds, Vector2i(0, y))
		_mark_wall(tile_kinds, Vector2i(MAP_WIDTH_TILES - 1, y))


func _paint_west_shore_roads(tile_kinds: Array[int]) -> void:
	for r: Vector2i in HORIZONTAL_ROADS:
		_paint_road_rect(tile_kinds, 2, r.x, WEST_SHORE_ROAD_MAX_X, r.y)
	for r: Vector2i in VERTICAL_ROADS:
		_paint_road_rect(tile_kinds, r.x, 2, r.y, WEST_SHORE_ROAD_MAX_Y)


func _paint_road_rect(tile_kinds: Array[int], x0: int, y0: int, x1: int, y1: int) -> void:
	var min_x: int = maxi(1, x0)
	var max_x: int = mini(MAP_WIDTH_TILES - 2, x1)
	var min_y: int = maxi(1, y0)
	var max_y: int = mini(MAP_HEIGHT_TILES - 2, y1)
	for y in range(min_y, max_y + 1):
		for x in range(min_x, max_x + 1):
			_mark_road(tile_kinds, Vector2i(x, y))


func _river_center_x(y: int, phase: float) -> int:
	return 200 + roundi(sin(float(y) * 0.055 + phase) * 3.5)


func _paint_river(tile_kinds: Array[int], phase: float) -> void:
	for y in range(1, MAP_HEIGHT_TILES - 1):
		var cx: int = _river_center_x(y, phase)
		for x in range(cx - 2, cx + 4):
			_mark_water(tile_kinds, Vector2i(x, y))


func _paint_bridge(tile_kinds: Array[int], x0: int, y0: int, x1: int, y1: int) -> void:
	for y in range(y0, y1 + 1):
		for x in range(x0, x1 + 1):
			var tile := Vector2i(x, y)
			tile_kinds[tile.y * MAP_WIDTH_TILES + tile.x] = TILE_BRIDGE
			nav_grid.set_road(tile)


func _populate_west_shore(
	tile_kinds: Array[int],
	rng: RandomNumberGenerator,
	start_id: int,
	start_house_num: int
) -> Vector2i:
	var next_id: int = start_id
	var house_num: int = start_house_num

	var hospital_col: int = rng.randi_range(1, 2)
	var transit_col: int = 2 if hospital_col == 1 else 1
	var supermarket_row: int = rng.randi_range(2, 3)

	var assigned := {}
	assigned[Vector2i(0, 0)] = "prison"
	assigned[Vector2i(3, 0)] = "armory_city"
	assigned[Vector2i(hospital_col, 1)] = "hospital"
	assigned[Vector2i(transit_col, 1)] = "transit"
	assigned[Vector2i(0, supermarket_row)] = "supermarket"
	assigned[Vector2i(1, 2)] = "armory_south"

	for row in range(BLOCK_Y_RANGES.size()):
		for col in range(BLOCK_X_RANGES.size()):
			var bx_range: Vector2i = BLOCK_X_RANGES[col]
			var by_range: Vector2i = BLOCK_Y_RANGES[row]
			var block_key := Vector2i(col, row)

			if assigned.has(block_key):
				var kind_tag: String = assigned[block_key]
				var stronghold: BuildingZone = null
				match kind_tag:
					"prison":
						# Keep prison ending at y <= 25 so (x=25..39, y=28) remains open and walkable.
						var pw: int = 32
						var ph: int = 22
						var px: int = bx_range.x + rng.randi_range(1, 3)
						var py: int = by_range.x
						var prect := Rect2i(px, py, pw, ph)
						stronghold = _place_building(
							tile_kinds, next_id, "高牆監獄",
							BuildingZone.BuildingType.PRISON, prect, 780.0, 60, Vector2i(0, 1), rng
						)
						_paint_road_rect(tile_kinds, stronghold.door_tile.x, prect.end.y, stronghold.door_tile.x + 1, by_range.y)
					"armory_city":
						var aw: int = 20
						var ah: int = 14
						var ax: int = _centered_x_in_block(bx_range, aw, rng)
						var ay: int = by_range.y - ah + 1
						stronghold = _place_building(
							tile_kinds, next_id, "市區警局",
							BuildingZone.BuildingType.ARMORY, Rect2i(ax, ay, aw, ah), 360.0, 28, Vector2i(0, 1), rng
						)
					"armory_south":
						var aw2: int = 20
						var ah2: int = 14
						var ax2: int = _centered_x_in_block(bx_range, aw2, rng)
						var ay2: int = by_range.y - ah2 + 1
						stronghold = _place_building(
							tile_kinds, next_id, "南區軍械庫",
							BuildingZone.BuildingType.ARMORY, Rect2i(ax2, ay2, aw2, ah2), 360.0, 28, Vector2i(0, 1), rng
						)
					"hospital":
						var hw: int = 26
						var hh: int = 18
						var hx: int = _centered_x_in_block(bx_range, hw, rng)
						var hy: int = by_range.y - hh + 1
						stronghold = _place_building(
							tile_kinds, next_id, "中央醫院",
							BuildingZone.BuildingType.HOSPITAL, Rect2i(hx, hy, hw, hh), 320.0, 55, Vector2i(0, 1), rng
						)
					"transit":
						var tw: int = 24
						var th: int = 14
						var tx: int = _centered_x_in_block(bx_range, tw, rng)
						var ty: int = by_range.y - th + 1
						stronghold = _place_building(
							tile_kinds, next_id, "公車總站",
							BuildingZone.BuildingType.TRANSIT_HUB, Rect2i(tx, ty, tw, th), 200.0, 45, Vector2i(0, 1), rng
						)
					"supermarket":
						var sw: int = 30
						var sh: int = 20
						var sx: int = _centered_x_in_block(bx_range, sw, rng)
						var is_south_side: bool = row == 3
						var sy: int = by_range.x if is_south_side else (by_range.y - sh + 1)
						var outward: Vector2i = Vector2i(0, -1) if is_south_side else Vector2i(0, 1)
						stronghold = _place_building(
							tile_kinds, next_id, "大型量販超市",
							BuildingZone.BuildingType.SUPERMARKET, Rect2i(sx, sy, sw, sh), 420.0, 65, outward, rng
						)
				if stronghold != null:
					buildings.append(stronghold)
					next_id += 1
				continue

			# Residential blocks: keep (1,0) and (2,0) south-facing onto the 4-tile North Main Artery.
			var force_south_pair: bool = row == 0 and (col == 1 or col == 2)
			var block_counts := _populate_residential_block(
				tile_kinds, bx_range, by_range, force_south_pair, rng, next_id, house_num
			)
			next_id = block_counts.x
			house_num = block_counts.y

	return Vector2i(next_id, house_num)


func _populate_residential_block(
	tile_kinds: Array[int],
	bx_range: Vector2i,
	by_range: Vector2i,
	force_south_pair: bool,
	rng: RandomNumberGenerator,
	start_id: int,
	start_house_num: int
) -> Vector2i:
	var next_id: int = start_id
	var house_num: int = start_house_num
	var block_w: int = bx_range.y - bx_range.x + 1

	if force_south_pair:
		var wa: int = rng.randi_range(13, 15)
		var ha: int = rng.randi_range(10, 13)
		var wb: int = rng.randi_range(13, 15)
		var hb: int = rng.randi_range(10, 13)
		var ax: int = bx_range.x + 1
		var bx: int = bx_range.y - wb
		var rect_a := Rect2i(ax, by_range.y - ha + 1, wa, ha)
		var rect_b := Rect2i(bx, by_range.y - hb + 1, wb, hb)
		buildings.append(_place_house(tile_kinds, next_id, house_num, rect_a, Vector2i(0, 1), rng))
		next_id += 1
		house_num += 1
		buildings.append(_place_house(tile_kinds, next_id, house_num, rect_b, Vector2i(0, 1), rng))
		next_id += 1
		house_num += 1
		return Vector2i(next_id, house_num)

	var place_two: bool = rng.randf() < 0.85
	if place_two:
		var side_by_side: bool = block_w >= 34 and rng.randf() < 0.45
		if side_by_side:
			var wa2: int = rng.randi_range(13, 15)
			var ha2: int = rng.randi_range(10, 13)
			var wb2: int = rng.randi_range(13, 15)
			var hb2: int = rng.randi_range(10, 13)
			var rect_left := Rect2i(bx_range.x, by_range.y - ha2 + 1, wa2, ha2)
			var rect_right := Rect2i(bx_range.y - wb2 + 1, by_range.x, wb2, hb2)
			buildings.append(_place_house(tile_kinds, next_id, house_num, rect_left, Vector2i(-1, 0), rng))
			next_id += 1
			house_num += 1
			buildings.append(_place_house(tile_kinds, next_id, house_num, rect_right, Vector2i(1, 0), rng))
			next_id += 1
			house_num += 1
		else:
			var wn: int = rng.randi_range(13, 18)
			var hn: int = rng.randi_range(10, 13)
			var ws: int = rng.randi_range(13, 18)
			var hs: int = rng.randi_range(10, 13)
			var xn: int = _centered_x_in_block(bx_range, wn, rng)
			var xs: int = _centered_x_in_block(bx_range, ws, rng)
			var rect_n := Rect2i(xn, by_range.x, wn, hn)
			var rect_s := Rect2i(xs, by_range.y - hs + 1, ws, hs)
			buildings.append(_place_house(tile_kinds, next_id, house_num, rect_n, Vector2i(0, -1), rng))
			next_id += 1
			house_num += 1
			buildings.append(_place_house(tile_kinds, next_id, house_num, rect_s, Vector2i(0, 1), rng))
			next_id += 1
			house_num += 1
	else:
		var w1: int = rng.randi_range(15, 18)
		var h1: int = rng.randi_range(11, 14)
		var dir_choice: int = rng.randi_range(0, 3)
		var outward := Vector2i(0, 1)
		var rx: int = _centered_x_in_block(bx_range, w1, rng)
		var ry: int = by_range.y - h1 + 1
		match dir_choice:
			0:
				outward = Vector2i(0, 1)
				ry = by_range.y - h1 + 1
			1:
				outward = Vector2i(0, -1)
				ry = by_range.x
			2:
				outward = Vector2i(-1, 0)
				rx = bx_range.x
				ry = _centered_y_in_block(by_range, h1, rng)
			_:
				outward = Vector2i(1, 0)
				rx = bx_range.y - w1 + 1
				ry = _centered_y_in_block(by_range, h1, rng)
		buildings.append(_place_house(tile_kinds, next_id, house_num, Rect2i(rx, ry, w1, h1), outward, rng))
		next_id += 1
		house_num += 1

	return Vector2i(next_id, house_num)


func _place_house(
	tile_kinds: Array[int],
	building_id: int,
	house_num: int,
	rect: Rect2i,
	door_outward: Vector2i,
	rng: RandomNumberGenerator
) -> BuildingZone:
	var door_hp: float = float(rng.randi_range(160, 220))
	var max_occ: int = rng.randi_range(16, 26)
	return _place_building(
		tile_kinds, building_id, "民宅 %02d" % house_num,
		BuildingZone.BuildingType.HOUSE, rect, door_hp, max_occ, door_outward, rng
	)


func _populate_east_shore(
	tile_kinds: Array[int],
	rng: RandomNumberGenerator,
	start_id: int,
	start_house_num: int
) -> Vector2i:
	var next_id: int = start_id
	var house_num: int = start_house_num
	var farm_in_north: bool = rng.randi_range(0, 1) == 0

	var farm_rect := Rect2i(226, 22 if farm_in_north else 136, 26, 18)
	farmland_rect = Rect2i(221, 14 if farm_in_north else 126, 38, 42)
	_paint_farmland_on_grass(tile_kinds, farmland_rect)
	var farm := _place_building(
		tile_kinds, next_id, "偏遠農場",
		BuildingZone.BuildingType.FARM, farm_rect, 200.0, 40, Vector2i(0, 1), rng
	)
	_paint_road_rect(tile_kinds, RURAL_ROAD_X.y + 1, farm_rect.end.y, farm_rect.end.x + 1, farm_rect.end.y + 1)
	buildings.append(farm)
	next_id += 1

	var house_slots: Array[Vector2i] = [Vector2i(224, 62), Vector2i(228, 90), Vector2i(224, 114), Vector2i(226, 138)]
	if not farm_in_north:
		house_slots = [Vector2i(224, 24), Vector2i(226, 62), Vector2i(228, 90), Vector2i(224, 114)]
	for slot: Vector2i in house_slots:
		var hw: int = rng.randi_range(14, 16)
		var hh: int = rng.randi_range(11, 12)
		var rect := Rect2i(slot.x, slot.y, hw, hh)
		var rural_house := _place_building(
			tile_kinds, next_id, "民宅 %02d" % house_num,
			BuildingZone.BuildingType.HOUSE, rect,
			float(rng.randi_range(160, 220)), rng.randi_range(16, 24), Vector2i(0, 1), rng
		)
		_paint_road_rect(tile_kinds, RURAL_ROAD_X.y + 1, rect.end.y, rect.end.x + 1, rect.end.y + 1)
		buildings.append(rural_house)
		next_id += 1
		house_num += 1

	return Vector2i(next_id, house_num)


func _paint_farmland_on_grass(tile_kinds: Array[int], rect: Rect2i) -> void:
	var min_x: int = maxi(1, rect.position.x)
	var max_x: int = mini(MAP_WIDTH_TILES - 2, rect.end.x - 1)
	var min_y: int = maxi(1, rect.position.y)
	var max_y: int = mini(MAP_HEIGHT_TILES - 2, rect.end.y - 1)
	for y in range(min_y, max_y + 1):
		var row_offset: int = y * MAP_WIDTH_TILES
		for x in range(min_x, max_x + 1):
			if tile_kinds[row_offset + x] == TILE_GRASS:
				tile_kinds[row_offset + x] = TILE_FARMLAND


func _populate_landmarks(river_phase: float) -> void:
	for b: BuildingZone in buildings:
		if not b.is_major_landmark():
			continue
		landmarks.append({
			"name": b.building_name,
			"pos": b.world_rect.position + Vector2(b.world_rect.size.x * 0.5, -10.0),
			"kind": _landmark_kind_for_type(b.building_type),
		})
	var north_mid_y: int = int((NORTH_BRIDGE_Y.x + NORTH_BRIDGE_Y.y) / 2)
	var south_mid_y: int = int((SOUTH_BRIDGE_Y.x + SOUTH_BRIDGE_Y.y) / 2)
	landmarks.append({
		"name": "北側大橋",
		"pos": Vector2((float(_river_center_x(north_mid_y, river_phase)) + 0.5) * float(TILE_SIZE), float(north_mid_y + 1) * float(TILE_SIZE)),
		"kind": &"bridge",
	})
	landmarks.append({
		"name": "南側大橋",
		"pos": Vector2((float(_river_center_x(south_mid_y, river_phase)) + 0.5) * float(TILE_SIZE), float(south_mid_y + 1) * float(TILE_SIZE)),
		"kind": &"bridge",
	})


func _landmark_kind_for_type(btype: int) -> StringName:
	match btype:
		BuildingZone.BuildingType.HOSPITAL:
			return &"hospital"
		BuildingZone.BuildingType.ARMORY:
			return &"armory"
		BuildingZone.BuildingType.TRANSIT_HUB:
			return &"transit_hub"
		BuildingZone.BuildingType.SUPERMARKET:
			return &"supermarket"
		BuildingZone.BuildingType.PRISON:
			return &"prison"
		BuildingZone.BuildingType.FARM:
			return &"farm"
		_:
			return &"house"


func _centered_x_in_block(bx_range: Vector2i, width_tiles: int, rng: RandomNumberGenerator) -> int:
	var block_w: int = bx_range.y - bx_range.x + 1
	var slack: int = maxi(0, block_w - width_tiles - 2)
	return bx_range.x + 1 + (rng.randi_range(0, slack) if slack > 0 else 0)


func _centered_y_in_block(by_range: Vector2i, height_tiles: int, rng: RandomNumberGenerator) -> int:
	var block_h: int = by_range.y - by_range.x + 1
	var slack: int = maxi(0, block_h - height_tiles - 2)
	return by_range.x + 1 + (rng.randi_range(0, slack) if slack > 0 else 0)


func _place_building(
	tile_kinds: Array[int],
	building_id: int,
	building_name: String,
	btype: int,
	rect: Rect2i,
	door_hp: float,
	max_occupants: int,
	door_outward: Vector2i,
	rng: RandomNumberGenerator
) -> BuildingZone:
	var is_prison: bool = btype == BuildingZone.BuildingType.PRISON
	var wall_tile: int = TILE_PRISON_WALL if is_prison else TILE_WALL
	var floor_tile: int = _floor_tile_for_type(btype)

	for y in range(rect.position.y, rect.end.y):
		for x in range(rect.position.x, rect.end.x):
			var tile := Vector2i(x, y)
			var is_border: bool = (
				x == rect.position.x
				or x == rect.end.x - 1
				or y == rect.position.y
				or y == rect.end.y - 1
			)
			if is_border:
				_mark_wall_tile(tile_kinds, tile, wall_tile)
			else:
				tile_kinds[y * MAP_WIDTH_TILES + x] = floor_tile
				nav_grid.set_wall(tile, false)

	var door_tile := _choose_door_tile(rect, door_outward, rng)
	tile_kinds[door_tile.y * MAP_WIDTH_TILES + door_tile.x] = TILE_DOOR_CLOSED
	nav_grid.set_door(door_tile, true)

	var door_inside: Vector2i = door_tile - door_outward
	if rect.size.x >= 16 and rect.size.y >= 16:
		for py in range(rect.position.y + 3, rect.end.y - 3, 5):
			for px in range(rect.position.x + 3, rect.end.x - 3, 5):
				if maxi(absi(px - door_inside.x), absi(py - door_inside.y)) <= 2:
					continue
				_mark_wall_tile(tile_kinds, Vector2i(px, py), wall_tile)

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
	zone.door_outward = door_outward
	zone.door_hp = door_hp
	zone.max_door_hp = door_hp
	zone.max_occupants = max_occupants
	zone.interior_tiles = _collect_reachable_interior_tiles(rect, door_inside)
	return zone


func _floor_tile_for_type(btype: int) -> int:
	match btype:
		BuildingZone.BuildingType.HOSPITAL:
			return TILE_HOSPITAL_FLOOR
		BuildingZone.BuildingType.ARMORY:
			return TILE_ARMORY_FLOOR
		BuildingZone.BuildingType.SUPERMARKET:
			return TILE_SUPERMARKET_FLOOR
		BuildingZone.BuildingType.PRISON:
			return TILE_PRISON_FLOOR
		BuildingZone.BuildingType.TRANSIT_HUB:
			return TILE_TRANSIT_FLOOR
		BuildingZone.BuildingType.FARM:
			return TILE_FARM_FLOOR
		_:
			return TILE_HOUSE_FLOOR


func _choose_door_tile(rect: Rect2i, door_outward: Vector2i, rng: RandomNumberGenerator) -> Vector2i:
	if door_outward == Vector2i(0, -1):
		var nx: int = clampi(rect.position.x + int(rect.size.x / 2) + rng.randi_range(-1, 1), rect.position.x + 1, rect.end.x - 2)
		return Vector2i(nx, rect.position.y)
	if door_outward == Vector2i(-1, 0):
		var wy: int = clampi(rect.position.y + int(rect.size.y / 2) + rng.randi_range(-1, 1), rect.position.y + 1, rect.end.y - 2)
		return Vector2i(rect.position.x, wy)
	if door_outward == Vector2i(1, 0):
		var ey: int = clampi(rect.position.y + int(rect.size.y / 2) + rng.randi_range(-1, 1), rect.position.y + 1, rect.end.y - 2)
		return Vector2i(rect.end.x - 1, ey)
	var sx: int = clampi(rect.position.x + int(rect.size.x / 2) + rng.randi_range(-1, 1), rect.position.x + 1, rect.end.x - 2)
	return Vector2i(sx, rect.end.y - 1)


func _collect_reachable_interior_tiles(rect: Rect2i, door_inside: Vector2i) -> Array[Vector2i]:
	var interior: Array[Vector2i] = []
	if nav_grid.human_astar.is_point_solid(door_inside):
		return interior
	var visited: Dictionary = {door_inside: true}
	var queue: Array[Vector2i] = [door_inside]
	var head: int = 0
	var dirs: Array[Vector2i] = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
	while head < queue.size():
		var cur: Vector2i = queue[head]
		head += 1
		interior.append(cur)
		for dir: Vector2i in dirs:
			var nxt: Vector2i = cur + dir
			if nxt.x <= rect.position.x or nxt.x >= rect.end.x - 1 or nxt.y <= rect.position.y or nxt.y >= rect.end.y - 1:
				continue
			if visited.has(nxt) or nav_grid.human_astar.is_point_solid(nxt):
				continue
			visited[nxt] = true
			queue.append(nxt)
	return interior


func _mark_wall(tile_kinds: Array[int], tile: Vector2i) -> void:
	_mark_wall_tile(tile_kinds, tile, TILE_WALL)


func _mark_wall_tile(tile_kinds: Array[int], tile: Vector2i, tile_kind: int) -> void:
	tile_kinds[tile.y * MAP_WIDTH_TILES + tile.x] = tile_kind
	nav_grid.set_wall(tile, true)


func _mark_water(tile_kinds: Array[int], tile: Vector2i) -> void:
	tile_kinds[tile.y * MAP_WIDTH_TILES + tile.x] = TILE_WATER
	nav_grid.set_wall(tile, true)


func _mark_road(tile_kinds: Array[int], tile: Vector2i) -> void:
	tile_kinds[tile.y * MAP_WIDTH_TILES + tile.x] = TILE_ROAD
	nav_grid.set_road(tile)


func _setup_tileset(tex: Texture2D) -> void:
	_atlas_tile_count = maxi(1, int(tex.get_width() / TILE_SIZE))
	_atlas_cols = _atlas_tile_count
	var ts := TileSet.new()
	ts.tile_size = Vector2i(TILE_SIZE, TILE_SIZE)
	var atlas := TileSetAtlasSource.new()
	atlas.texture = tex
	atlas.texture_region_size = Vector2i(TILE_SIZE, TILE_SIZE)
	var create_count: int = mini(ATLAS_TILE_COUNT, _atlas_tile_count)
	for idx in range(create_count):
		atlas.create_tile(Vector2i(idx % _atlas_cols, int(idx / _atlas_cols)))
	ts.add_source(atlas, 0)
	tile_layer.tile_set = ts


func _atlas_coords(tile_index: int) -> Vector2i:
	var idx: int = tile_index
	if idx >= _atlas_tile_count:
		match idx:
			TILE_WATER, TILE_FARMLAND:
				idx = TILE_GRASS
			TILE_BRIDGE:
				idx = TILE_ROAD
			TILE_PRISON_WALL:
				idx = TILE_WALL
			TILE_SUPERMARKET_FLOOR, TILE_TRANSIT_FLOOR:
				idx = TILE_HOSPITAL_FLOOR
			TILE_PRISON_FLOOR:
				idx = TILE_ARMORY_FLOOR
			TILE_FARM_FLOOR:
				idx = TILE_HOUSE_FLOOR
			TILE_STAIRS_UP, TILE_STAIRS_DOWN:
				idx = TILE_HOSPITAL_FLOOR
			_:
				idx = TILE_GRASS
	idx = clampi(idx, 0, _atlas_tile_count - 1)
	return Vector2i(idx % _atlas_cols, int(idx / _atlas_cols))


func _create_fallback_tileset_texture() -> ImageTexture:
	var img := Image.create(TILE_SIZE * ATLAS_TILE_COUNT, TILE_SIZE, false, Image.FORMAT_RGBA8)
	var base_colors: Array[Color] = [
		Color(0.18, 0.30, 0.20), # 0: grass
		Color(0.21, 0.22, 0.26), # 1: road
		Color(0.37, 0.33, 0.31), # 2: wall
		Color(0.72, 0.79, 0.83), # 3: hospital floor
		Color(0.32, 0.35, 0.32), # 4: armory floor
		Color(0.48, 0.35, 0.24), # 5: house floor
		Color(0.65, 0.45, 0.24), # 6: closed door
		Color(0.27, 0.20, 0.16), # 7: broken door
		Color(0.11, 0.28, 0.48), # 8: water
		Color(0.35, 0.37, 0.41), # 9: bridge
		Color(0.84, 0.87, 0.90), # 10: supermarket floor
		Color(0.22, 0.24, 0.27), # 11: prison wall
		Color(0.29, 0.31, 0.34), # 12: prison floor
		Color(0.42, 0.45, 0.50), # 13: transit floor
		Color(0.56, 0.38, 0.21), # 14: farm floor
		Color(0.31, 0.21, 0.13), # 15: farmland
		Color(0.80, 0.76, 0.62), # 16: stairs up
		Color(0.16, 0.14, 0.14), # 17: stairs down
	]
	for idx in range(ATLAS_TILE_COUNT):
		var ox: int = idx * TILE_SIZE
		var base: Color = base_colors[idx]
		for py in range(TILE_SIZE):
			for px in range(TILE_SIZE):
				var col: Color = base
				if idx == TILE_GRASS and ((px * 7 + py * 13) % 11 == 0):
					col = base.darkened(0.15)
				elif idx == TILE_ROAD and (py == 7 or py == 8) and (px % 4 < 2):
					col = base.lightened(0.14)
				elif (idx == TILE_WALL or idx == TILE_PRISON_WALL) and (py % 4 == 0 or (px + int(py / 4) * 4) % 8 == 0):
					col = base.darkened(0.25)
				elif idx == TILE_WATER and (py == 3 or py == 11) and (px % 6 < 2):
					col = base.lightened(0.22)
				elif idx == TILE_BRIDGE and (py == 0 or py == 15):
					col = base.darkened(0.35)
				elif idx == TILE_FARMLAND and py % 4 == 2 and px % 3 != 0:
					col = Color(0.25, 0.55, 0.22)
				elif (idx == TILE_HOSPITAL_FLOOR or idx == TILE_ARMORY_FLOOR or idx == TILE_SUPERMARKET_FLOOR or idx == TILE_TRANSIT_FLOOR or idx == TILE_PRISON_FLOOR) and (px == 0 or py == 0):
					col = base.darkened(0.10)
				elif (idx == TILE_HOUSE_FLOOR or idx == TILE_FARM_FLOOR) and (py % 4 == 0):
					col = base.darkened(0.14)
				elif idx == TILE_DOOR_CLOSED and (px == 0 or px == 15 or py == 0 or py == 15):
					col = base.darkened(0.35)
				elif idx == TILE_DOOR_BROKEN and ((px + py) % 3 == 0):
					col = base.lightened(0.20)
				elif (idx == TILE_STAIRS_UP or idx == TILE_STAIRS_DOWN) and py % 3 == 2:
					col = base.darkened(0.35)
				img.set_pixel(ox + px, py, col)
	return ImageTexture.create_from_image(img)


## Which floor a spot is on; 0 for anywhere on the street map.
func floor_of(pos: Vector2) -> int:
	var building: BuildingZone = _upstairs_building(pos)
	return building.floor_at(pos) if building != null else 0


## Where an upstairs spot is in the street plan: the same place in its building. Street spots are unchanged.
func street_pos(pos: Vector2) -> Vector2:
	var building: BuildingZone = _upstairs_building(pos)
	if building == null:
		return pos
	return pos - building.floor_rects[building.floor_at(pos)].position + building.world_rect.position


## The spot on the given floor above a street spot; unchanged where there is no such floor.
func place_at(street: Vector2, floor_index: int) -> Vector2:
	if floor_index <= 0:
		return street
	for b: BuildingZone in buildings:
		if floor_index < b.floor_count and b.world_rect.has_point(street):
			return street - b.world_rect.position + b.floor_rects[floor_index].position
	return street


## Puts someone somewhere, keeping their floor and their place in the street plan right.
func put_agent(agent: Agent, pos: Vector2) -> void:
	agent.position = pos
	agent.floor_index = floor_of(pos)
	agent.floor_offset = pos - street_pos(pos)


## True when walking from `from` to `to` means taking a flight of stairs: `to` is a staircase one floor
## up or down from the one being stood at.
func is_stair_flight(from: Vector2, to: Vector2) -> bool:
	var to_floor: int = floor_of(to)
	var goal: Vector2i = nav_grid.world_to_tile(to)
	for b: BuildingZone in buildings:
		if b.floor_count == 1 or to_floor >= b.floor_count or goal != b.stairs[to_floor]:
			continue
		for f: int in [to_floor - 1, to_floor + 1]:
			if f >= 0 and f < b.floor_count and from.distance_to(nav_grid.tile_to_world(b.stairs[f])) <= float(TILE_SIZE):
				return true
	return false


## A path that may go up and down stairs. Two points in a row that are a floor apart are a flight of stairs.
## On one floor it is the same path nav_grid gives.
func find_path(from: Vector2, to: Vector2, is_zombie: bool) -> PackedVector2Array:
	var from_up: BuildingZone = _upstairs_building(from)
	var to_up: BuildingZone = _upstairs_building(to)
	var from_floor: int = from_up.floor_at(from) if from_up != null else 0
	var to_floor: int = to_up.floor_at(to) if to_up != null else 0
	if from_up == to_up and from_floor == to_floor:
		return nav_grid.find_world_path(from, to, is_zombie)

	var path := PackedVector2Array()
	var at: Vector2 = from
	# Down first: all the way to the street, unless where they are going is in the same building.
	var low: int = to_floor if from_up == to_up else 0
	if from_up != null and low < from_floor:
		if not _add_flights(path, at, from_up, from_floor, low, is_zombie):
			return PackedVector2Array()
		from_floor = low
		at = path[path.size() - 1]
	# Then up, by way of the foot of their stairs unless already on a floor of that building.
	if to_up != null and (from_up != to_up or from_floor != to_floor):
		if not _add_flights(path, at, to_up, from_floor, to_floor, is_zombie):
			return PackedVector2Array()
		at = path[path.size() - 1]
	var last: PackedVector2Array = nav_grid.find_world_path(at, to, is_zombie)
	if last.is_empty():
		return PackedVector2Array()
	_join(path, last)
	return path


## Adds the way from `at` to the stairs on floor `a` and then flight by flight to floor `b`.
func _add_flights(path: PackedVector2Array, at: Vector2, building: BuildingZone, a: int, b: int, is_zombie: bool) -> bool:
	var leg: PackedVector2Array = nav_grid.find_world_path(at, nav_grid.tile_to_world(building.stairs[a]), is_zombie)
	if leg.is_empty():
		return false
	_join(path, leg)
	var step: int = signi(b - a)
	var f: int = a
	while f != b:
		f += step
		path.append(nav_grid.tile_to_world(building.stairs[f]))
	return true


## Appends a leg without repeating the point where it starts.
static func _join(path: PackedVector2Array, leg: PackedVector2Array) -> void:
	for i: int in range(leg.size()):
		if i == 0 and not path.is_empty() and leg[0] == path[path.size() - 1]:
			continue
		path.append(leg[i])


## The building whose upstairs room holds this spot, or null on the street map.
func _upstairs_building(pos: Vector2) -> BuildingZone:
	if pos.y < STREET_HEIGHT_PX:
		return null
	for b: BuildingZone in buildings:
		if b.floor_count > 1 and b.floor_at(pos) > 0:
			return b
	return null


## Returns the nearest enterable shelter, falling back to nearest intact or any building.
func get_nearest_shelter(world_pos: Vector2) -> BuildingZone:
	var best_enterable: BuildingZone = null
	var best_enterable_dist: float = INF
	var best_intact: BuildingZone = null
	var best_intact_dist: float = INF
	var best_any: BuildingZone = null
	var best_any_dist: float = INF

	for b: BuildingZone in buildings:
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
	for b: BuildingZone in buildings:
		if b.building_type == btype:
			out.append(b)
	return out


## Damages a building's door; unlocks zombie pathing and emits SimEvents.building_breached on breach.
func damage_building_door(building: BuildingZone, amount: float, cause: StringName = &"zombies") -> bool:
	if building == null:
		return false
	var just_breached: bool = building.damage_door(amount)
	if just_breached:
		nav_grid.set_door(building.door_tile, false)
		if tile_layer != null:
			tile_layer.set_cell(building.door_tile, 0, _atlas_coords(TILE_DOOR_BROKEN))
		if SimEvents != null:
			SimEvents.building_breached.emit(building.building_id, building.building_name, cause)
	return just_breached


## Restores a building's door and locks it against zombie pathing again.
func repair_building_door(building: BuildingZone) -> void:
	if building == null:
		return
	building.repair_door()
	nav_grid.set_door(building.door_tile, true)
	if tile_layer != null:
		tile_layer.set_cell(building.door_tile, 0, _atlas_coords(TILE_DOOR_CLOSED))
	door_repaired.emit(building)


## Returns the name of the building or bridge closest to world_pos.
func nearest_place_name(world_pos: Vector2) -> String:
	var best_name: String = ""
	var best_dist: float = INF
	for b: BuildingZone in buildings:
		var d: float = world_pos.distance_squared_to(world_pos.clamp(b.world_rect.position, b.world_rect.end))
		if d < best_dist:
			best_dist = d
			best_name = b.building_name
	for landmark: Dictionary in landmarks:
		if landmark["kind"] != &"bridge":
			continue
		var d: float = world_pos.distance_squared_to(landmark["pos"])
		if d < best_dist:
			best_dist = d
			best_name = landmark["name"]
	return best_name


## Returns a random walkable road or open grass/bridge/farmland world position.
func random_road_or_open_pos(rng: RandomNumberGenerator) -> Vector2:
	if _open_walkable_tiles.is_empty():
		return Vector2(float(MAP_WIDTH_TILES * TILE_SIZE) * 0.5, float(MAP_HEIGHT_TILES * TILE_SIZE) * 0.5)
	var idx: int = rng.randi_range(0, _open_walkable_tiles.size() - 1)
	return nav_grid.tile_to_world(_open_walkable_tiles[idx])


## Returns a random outdoor walkable world position within max_radius_px of origin_world.
func random_nearby_walkable_pos(origin_world: Vector2, max_radius_px: float, rng: RandomNumberGenerator) -> Vector2:
	if max_radius_px <= 0.0:
		return random_road_or_open_pos(rng)
	var origin_tile: Vector2i = nav_grid.world_to_tile(origin_world)
	var radius_tiles: float = max_radius_px / float(TILE_SIZE)
	var max_dist_px: float = max_radius_px + float(TILE_SIZE)
	for _attempt in range(16):
		var angle: float = rng.randf_range(0.0, TAU)
		var dist_tiles: float = sqrt(rng.randf()) * radius_tiles
		var cx: int = clampi(origin_tile.x + roundi(cos(angle) * dist_tiles), 1, MAP_WIDTH_TILES - 2)
		var cy: int = clampi(origin_tile.y + roundi(sin(angle) * dist_tiles), 1, MAP_HEIGHT_TILES - 2)
		var cand := Vector2i(cx, cy)
		if nav_grid.zombie_astar.is_point_solid(cand):
			continue
		if _is_tile_in_any_building(cand):
			continue
		var world_pos: Vector2 = nav_grid.tile_to_world(cand)
		if world_pos.distance_to(origin_world) <= max_dist_px:
			return world_pos
	return random_road_or_open_pos(rng)


func _is_tile_in_any_building(tile: Vector2i) -> bool:
	for b: BuildingZone in buildings:
		if b.tile_rect.has_point(tile):
			return true
	return false
