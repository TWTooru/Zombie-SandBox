class_name BuildingZone
extends RefCounted

## Represents a town building shelter with a destructible door and occupant capacity.

enum BuildingType {
	HOSPITAL = 0,
	ARMORY = 1,
	HOUSE = 2,
	TRANSIT_HUB = 3,
	SUPERMARKET = 4,
	PRISON = 5,
	FARM = 6,
}

var building_id: int = 0
var building_name: String = ""
var building_type: int = BuildingType.HOUSE
var tile_rect: Rect2i = Rect2i()
var world_rect: Rect2 = Rect2()
var door_tile: Vector2i = Vector2i.ZERO
var door_world_pos: Vector2 = Vector2.ZERO
var door_outward: Vector2i = Vector2i(0, 1)
var interior_tiles: Array[Vector2i] = []
## Floors counting the ground floor. floor_rects[0] is world_rect; the others are rooms below the street map.
var floor_count: int = 1
var floor_rects: Array[Rect2] = []
## The stair tile of each floor, none in a one-floor building; beds take the floors in turn.
var stairs: Array[Vector2i] = []
var beds: Array[Vector2i] = []
var door_hp: float = 120.0
var max_door_hp: float = 120.0
var max_occupants: int = 10
var occupants: Array[Node2D] = []
## Corners of the room, and the way from each to the street; worked out when first needed.
var room_spots := PackedVector2Array()
var room_exits: Array[PackedVector2Array] = []


## True for a spot on any floor of this building.
func contains(pos: Vector2) -> bool:
	if world_rect.has_point(pos):
		return true
	# Upstairs rooms are all below the street map; anywhere else there is nothing more to check.
	return floor_count > 1 and pos.y >= TownMap.STREET_HEIGHT_PX and floor_at(pos) >= 0


## Which floor of this building the spot is on, or -1 if it is not in the building.
func floor_at(pos: Vector2) -> int:
	if world_rect.has_point(pos):
		return 0
	for f: int in range(1, floor_rects.size()):
		if floor_rects[f].has_point(pos):
			return f
	return -1


## Returns true once the building's door has been destroyed.
func is_breached() -> bool:
	return door_hp <= 0.0


func _prune_occupants() -> void:
	for i in range(occupants.size() - 1, -1, -1):
		if not is_instance_valid(occupants[i]):
			occupants.remove_at(i)


## Returns true if the building has room for another occupant. A broken front door rules out the ground
## floor, not the floors above it.
func can_enter(upstairs: bool = false) -> bool:
	_prune_occupants()
	return (upstairs or not is_breached()) and occupants.size() < max_occupants


## Registers an agent inside this building if capacity and door state allow.
func enter(agent: Node2D, upstairs: bool = false) -> bool:
	if agent == null or not is_instance_valid(agent):
		return false
	_prune_occupants()
	if agent in occupants:
		return true
	if (is_breached() and not upstairs) or occupants.size() >= max_occupants:
		return false
	occupants.append(agent)
	return true


## Unregisters an agent from this building's occupant list.
func leave(agent: Node2D) -> void:
	if agent != null:
		occupants.erase(agent)
	_prune_occupants()


## Applies damage to the door; returns true only on the hit that breaches it.
func damage_door(amount: float) -> bool:
	if is_breached() or amount <= 0.0:
		return false
	door_hp = maxf(0.0, door_hp - amount)
	return is_breached()


## Restores the door to full strength, closing a breach.
func repair_door() -> void:
	door_hp = max_door_hp


## Returns the tile immediately outside the door based on door_outward.
func get_outside_door_tile() -> Vector2i:
	return door_tile + door_outward


## Returns the world-space center of the tile immediately outside the door.
func get_outside_door_world_pos(tile_size: int = 16) -> Vector2:
	return _tile_center(get_outside_door_tile(), tile_size)


## Returns the world-space center of the tile immediately inside the door.
func get_inside_door_world_pos(tile_size: int = 16) -> Vector2:
	return _tile_center(door_tile - door_outward, tile_size)


## Returns true if this building stocks ammunition for replenishment.
func can_replenish_ammo() -> bool:
	return building_type == BuildingType.ARMORY or building_type == BuildingType.PRISON


## Returns true if this building is a major stronghold landmark rather than a house.
func is_major_landmark() -> bool:
	return building_type != BuildingType.HOUSE


## Returns a random walkable interior world position inside the building walls.
func random_interior_world_pos(rng: RandomNumberGenerator, tile_size: int = 16) -> Vector2:
	if not interior_tiles.is_empty():
		var tile: Vector2i = interior_tiles[rng.randi_range(0, interior_tiles.size() - 1)]
		return _tile_center(tile, tile_size)
	var min_x: int = tile_rect.position.x + 1
	var max_x: int = maxi(min_x, tile_rect.end.x - 2)
	var min_y: int = tile_rect.position.y + 1
	var max_y: int = maxi(min_y, tile_rect.end.y - 2)
	var tx: int = rng.randi_range(min_x, max_x)
	var ty: int = rng.randi_range(min_y, max_y)
	return _tile_center(Vector2i(tx, ty), tile_size)


func _tile_center(tile: Vector2i, tile_size: int) -> Vector2:
	return (Vector2(tile) + Vector2(0.5, 0.5)) * float(tile_size)
