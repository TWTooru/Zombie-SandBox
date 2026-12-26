class_name SpatialGrid
extends RefCounted

## 2D spatial hash grid for fast O(1) neighborhood queries without heavy physics bodies.

var cell_size: float = 64.0
var _cells: Dictionary = {}
var _agent_cell: Dictionary = {}
var _agent_pos: Dictionary = {}
## The zombies again, in buckets of their own, so looking for them does not walk past everyone else.
var _zombie_cells: Dictionary = {}
var _zombie_cell: Dictionary = {}


func _init(cell_size_px: float = 64.0) -> void:
	cell_size = maxf(cell_size_px, 1.0)


func _world_to_cell(world_pos: Vector2) -> Vector2i:
	return Vector2i(int(floor(world_pos.x / cell_size)), int(floor(world_pos.y / cell_size)))


## Inserts an agent into the grid at the specified world position.
func insert(agent: Node2D, world_pos: Vector2) -> void:
	if agent == null or not is_instance_valid(agent):
		return
	var id: int = agent.get_instance_id()
	if _agent_cell.has(id):
		move(agent, world_pos)
		return
	var cell := _world_to_cell(world_pos)
	if not _cells.has(cell):
		_cells[cell] = {}
	(_cells[cell] as Dictionary)[id] = agent
	_agent_cell[id] = cell
	_agent_pos[id] = world_pos
	_index_zombie(agent, id, cell)


## Updates an agent's tracked position and migrates its bucket if it crossed a cell boundary.
func move(agent: Node2D, new_world_pos: Vector2) -> void:
	if agent == null or not is_instance_valid(agent):
		return
	var id: int = agent.get_instance_id()
	if not _agent_cell.has(id):
		insert(agent, new_world_pos)
		return
	var old_cell: Vector2i = _agent_cell[id]
	var new_cell := _world_to_cell(new_world_pos)
	_agent_pos[id] = new_world_pos
	_index_zombie(agent, id, new_cell)
	if old_cell == new_cell:
		return
	if _cells.has(old_cell):
		var old_bucket: Dictionary = _cells[old_cell]
		old_bucket.erase(id)
		if old_bucket.is_empty():
			_cells.erase(old_cell)
	if not _cells.has(new_cell):
		_cells[new_cell] = {}
	(_cells[new_cell] as Dictionary)[id] = agent
	_agent_cell[id] = new_cell


## Removes an agent from the grid.
func remove(agent: Node2D) -> void:
	if agent == null:
		return
	var id: int = agent.get_instance_id()
	if _agent_cell.has(id):
		var cell: Vector2i = _agent_cell[id]
		if _cells.has(cell):
			var bucket: Dictionary = _cells[cell]
			bucket.erase(id)
			if bucket.is_empty():
				_cells.erase(cell)
		_agent_cell.erase(id)
	_agent_pos.erase(id)
	_unindex_zombie(id)


## Keeps the zombie buckets in step. Nobody stops being a zombie, so only zombies are ever listed.
func _index_zombie(agent: Node2D, id: int, cell: Vector2i) -> void:
	if _zombie_cell.get(id) == cell:
		return
	var stats_obj: Variant = agent.get("stats")
	if stats_obj == null or stats_obj.get("role") != AgentStats.Role.ZOMBIE:
		return
	_unindex_zombie(id)
	if not _zombie_cells.has(cell):
		_zombie_cells[cell] = {}
	(_zombie_cells[cell] as Dictionary)[id] = agent
	_zombie_cell[id] = cell


func _unindex_zombie(id: int) -> void:
	if not _zombie_cell.has(id):
		return
	var cell: Vector2i = _zombie_cell[id]
	var bucket: Dictionary = _zombie_cells[cell]
	bucket.erase(id)
	if bucket.is_empty():
		_zombie_cells.erase(cell)
	_zombie_cell.erase(id)


## Clears all tracked agents and cells.
func clear() -> void:
	_cells.clear()
	_agent_cell.clear()
	_agent_pos.clear()
	_zombie_cells.clear()
	_zombie_cell.clear()


## Returns all valid agents within `radius` pixels of `world_pos`, optionally filtered by `stats.role`.
func query_radius(world_pos: Vector2, radius: float, role_filter: int = -1) -> Array[Node2D]:
	var result: Array[Node2D] = []
	if radius < 0.0:
		return result
	var r_sq := radius * radius
	var min_cell := _world_to_cell(world_pos - Vector2(radius, radius))
	var max_cell := _world_to_cell(world_pos + Vector2(radius, radius))
	var cells: Dictionary = _cells
	if role_filter == AgentStats.Role.ZOMBIE:
		cells = _zombie_cells
		role_filter = -1
		if cells.is_empty():
			return result
	for cx in range(min_cell.x, max_cell.x + 1):
		for cy in range(min_cell.y, max_cell.y + 1):
			var cell := Vector2i(cx, cy)
			if not cells.has(cell):
				continue
			# The hot path of every step: nothing is allocated, and the far ones are dropped first.
			var bucket: Dictionary = cells[cell]
			var stale_ids: Variant = null
			for id: int in bucket:
				if (_agent_pos[id] as Vector2).distance_squared_to(world_pos) > r_sq:
					continue
				var a: Variant = bucket[id]
				if not is_instance_valid(a):
					if stale_ids == null:
						stale_ids = []
					(stale_ids as Array).append(id)
					continue
				if role_filter >= 0:
					var stats_obj: Variant = (a as Node2D).get("stats")
					if stats_obj == null or stats_obj.get("role") != role_filter:
						continue
				result.append(a)
			if stale_ids != null:
				# Forget them from both sets of buckets; this one is empty or already without them after.
				for stale_id: int in stale_ids as Array:
					_forget(stale_id)
	return result


func _forget(id: int) -> void:
	if _agent_cell.has(id):
		var cell: Vector2i = _agent_cell[id]
		if _cells.has(cell):
			var bucket: Dictionary = _cells[cell]
			bucket.erase(id)
			if bucket.is_empty():
				_cells.erase(cell)
		_agent_cell.erase(id)
	_agent_pos.erase(id)
	_unindex_zombie(id)
