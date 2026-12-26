class_name SupplyManager
extends Node2D

## Owns every supply crate on the map: adding, capping, searching, and clearing them.

const MAX_DROPS: int = 40

var drops: Array[SupplyDrop] = []
## Given the town, crates upstairs are drawn in their building and only when that floor is looked at.
var town: TownMap = null


## Places a crate, evicting the oldest one past MAX_DROPS.
func add_drop(kind: int, world_pos: Vector2) -> SupplyDrop:
	var drop := SupplyDrop.new()
	drop.setup(kind)
	drop.position = world_pos
	if town != null:
		drop.floor_index = town.floor_of(world_pos)
		drop.draw_offset = town.street_pos(world_pos) - world_pos
		town.apply_view(drop, drop.floor_index, world_pos)
	add_child(drop)
	drops.append(drop)
	while drops.size() > MAX_DROPS:
		remove_drop(drops[0])
	return drop


## Returns the closest crate within radius that the agent has a use for, or null.
func nearest_useful(agent: Agent, radius: float) -> SupplyDrop:
	var best: SupplyDrop = null
	var best_dist_sq: float = radius * radius
	for drop: SupplyDrop in drops:
		# Only in the same room of the same floor: upstairs rooms are closer together than the search reaches.
		if drop.draw_offset != -agent.floor_offset or not drop.is_useful_for(agent.stats):
			continue
		var d_sq: float = agent.position.distance_squared_to(drop.position)
		if d_sq <= best_dist_sq:
			best_dist_sq = d_sq
			best = drop
	return best


## After the floor being looked at changes.
func refresh_view() -> void:
	for drop: SupplyDrop in drops:
		town.apply_view(drop, drop.floor_index, drop.position)


func remove_drop(drop: SupplyDrop) -> void:
	drops.erase(drop)
	if is_instance_valid(drop):
		if drop.get_parent() == self:
			remove_child(drop)
		drop.queue_free()


func clear() -> void:
	while not drops.is_empty():
		remove_drop(drops[drops.size() - 1])
