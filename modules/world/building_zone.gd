class_name BuildingZone
extends RefCounted

## Represents a town building shelter with a destructible door and occupant capacity.

enum BuildingType { HOSPITAL = 0, ARMORY = 1, HOUSE = 2 }

var building_id: int = 0
var building_name: String = ""
var building_type: int = BuildingType.HOUSE
var tile_rect: Rect2i = Rect2i()
var world_rect: Rect2 = Rect2()
var door_tile: Vector2i = Vector2i.ZERO
var door_world_pos: Vector2 = Vector2.ZERO
var door_hp: float = 120.0
var max_door_hp: float = 120.0
var max_occupants: int = 10
var occupants: Array[Node2D] = []


## Returns true once the building's door has been destroyed.
func is_breached() -> bool:
	return door_hp <= 0.0


func _prune_occupants() -> void:
	for i in range(occupants.size() - 1, -1, -1):
		if not is_instance_valid(occupants[i]):
			occupants.remove_at(i)


## Returns true if the building is intact and has room for another occupant.
func can_enter() -> bool:
	_prune_occupants()
	return not is_breached() and occupants.size() < max_occupants


## Registers an agent inside this building if capacity and door state allow.
func enter(agent: Node2D) -> bool:
	if agent == null or not is_instance_valid(agent):
		return false
	_prune_occupants()
	if agent in occupants:
		return true
	if is_breached() or occupants.size() >= max_occupants:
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


## Returns a random walkable interior world position inside the building walls.
func random_interior_world_pos(rng: RandomNumberGenerator, tile_size: int = 16) -> Vector2:
	var min_x: int = tile_rect.position.x + 1
	var max_x: int = maxi(min_x, tile_rect.end.x - 2)
	var min_y: int = tile_rect.position.y + 1
	var max_y: int = maxi(min_y, tile_rect.end.y - 2)
	var tx: int = rng.randi_range(min_x, max_x)
	var ty: int = rng.randi_range(min_y, max_y)
	return Vector2((float(tx) + 0.5) * float(tile_size), (float(ty) + 0.5) * float(tile_size))
