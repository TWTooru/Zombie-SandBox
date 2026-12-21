class_name NavigationGrid
extends RefCounted

## Dual-AStarGrid2D navigation grid distinguishing human-passable doors from zombie-locked doors.

var width: int = 0
var height: int = 0
var tile_size: int = 16
var human_astar: AStarGrid2D = AStarGrid2D.new()
var zombie_astar: AStarGrid2D = AStarGrid2D.new()


## Initializes both AStarGrid2D grids to the specified tile dimensions.
func setup(width_tiles: int, height_tiles: int, tile_size_px: int = 16) -> void:
	width = maxi(width_tiles, 1)
	height = maxi(height_tiles, 1)
	tile_size = maxi(tile_size_px, 1)
	_configure_grid(human_astar)
	_configure_grid(zombie_astar)


func _configure_grid(astar: AStarGrid2D) -> void:
	astar.region = Rect2i(0, 0, width, height)
	astar.cell_size = Vector2(float(tile_size), float(tile_size))
	astar.offset = Vector2(float(tile_size) * 0.5, float(tile_size) * 0.5)
	astar.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
	astar.default_compute_heuristic = AStarGrid2D.HEURISTIC_OCTILE
	astar.default_estimate_heuristic = AStarGrid2D.HEURISTIC_OCTILE
	astar.update()


func _in_bounds(tile: Vector2i) -> bool:
	return tile.x >= 0 and tile.x < width and tile.y >= 0 and tile.y < height


## Marks a tile as solid wall or walkable ground for both humans and zombies.
func set_wall(tile: Vector2i, solid: bool) -> void:
	if not _in_bounds(tile):
		return
	human_astar.set_point_solid(tile, solid)
	zombie_astar.set_point_solid(tile, solid)


## Marks a tile as road with a lower traversal cost (weight 0.75).
func set_road(tile: Vector2i) -> void:
	if not _in_bounds(tile):
		return
	human_astar.set_point_solid(tile, false)
	zombie_astar.set_point_solid(tile, false)
	human_astar.set_point_weight_scale(tile, 0.75)
	zombie_astar.set_point_weight_scale(tile, 0.75)


## Marks a door tile: always passable for humans (weight 1.2), solid for zombies while locked.
func set_door(tile: Vector2i, locked: bool) -> void:
	if not _in_bounds(tile):
		return
	human_astar.set_point_solid(tile, false)
	human_astar.set_point_weight_scale(tile, 1.2)
	zombie_astar.set_point_solid(tile, locked)
	zombie_astar.set_point_weight_scale(tile, 1.2)


## Converts a world pixel position to clamped grid tile coordinates.
func world_to_tile(world_pos: Vector2) -> Vector2i:
	if width <= 0 or height <= 0:
		return Vector2i.ZERO
	var tx: int = clampi(int(floor(world_pos.x / float(tile_size))), 0, width - 1)
	var ty: int = clampi(int(floor(world_pos.y / float(tile_size))), 0, height - 1)
	return Vector2i(tx, ty)


## Converts grid tile coordinates to the center pixel position in world space.
func tile_to_world(tile: Vector2i) -> Vector2:
	return Vector2((float(tile.x) + 0.5) * float(tile_size), (float(tile.y) + 0.5) * float(tile_size))


## Computes a world-space path between two points using the role-appropriate A* grid.
func find_world_path(from_world: Vector2, to_world: Vector2, is_zombie: bool) -> PackedVector2Array:
	if width <= 0 or height <= 0:
		return PackedVector2Array()
	var astar: AStarGrid2D = zombie_astar if is_zombie else human_astar
	var from_tile := world_to_tile(from_world)
	var to_tile := world_to_tile(to_world)
	if astar.is_point_solid(from_tile) or astar.is_point_solid(to_tile):
		return PackedVector2Array()
	return astar.get_point_path(from_tile, to_tile)


## Clamps movement to map bounds and blocks tunneling into solid walls or locked doors.
func clamp_to_walkable(target_world: Vector2, prev_world: Vector2, is_zombie: bool) -> Vector2:
	if width <= 0 or height <= 0:
		return prev_world
	var half := float(tile_size) * 0.5
	var clamped := Vector2(
		clampf(target_world.x, half, float(width * tile_size) - half),
		clampf(target_world.y, half, float(height * tile_size) - half)
	)
	var tile := world_to_tile(clamped)
	var astar: AStarGrid2D = zombie_astar if is_zombie else human_astar
	if astar.is_point_solid(tile):
		return prev_world
	return clamped
