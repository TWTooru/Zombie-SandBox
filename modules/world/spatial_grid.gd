class_name SpatialGrid
extends RefCounted

## 2D spatial hash grid for fast O(1) neighborhood queries without heavy physics bodies.

var cell_size: float = 64.0
var _cells: Dictionary = {}
var _agent_cell: Dictionary = {}
var _agent_pos: Dictionary = {}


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


## Clears all tracked agents and cells.
func clear() -> void:
	_cells.clear()
	_agent_cell.clear()
	_agent_pos.clear()


## Returns all valid agents within `radius` pixels of `world_pos`, optionally filtered by `stats.role`.
func query_radius(world_pos: Vector2, radius: float, role_filter: int = -1) -> Array[Node2D]:
	var result: Array[Node2D] = []
	if radius < 0.0:
		return result
	var r_sq := radius * radius
	var min_cell := _world_to_cell(world_pos - Vector2(radius, radius))
	var max_cell := _world_to_cell(world_pos + Vector2(radius, radius))
	for cx in range(min_cell.x, max_cell.x + 1):
		for cy in range(min_cell.y, max_cell.y + 1):
			var cell := Vector2i(cx, cy)
			if not _cells.has(cell):
				continue
			# The hot path of every step: nothing is allocated, and the far ones are dropped first.
			var bucket: Dictionary = _cells[cell]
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
				for stale_id: int in stale_ids as Array:
					bucket.erase(stale_id)
					_agent_cell.erase(stale_id)
					_agent_pos.erase(stale_id)
				if bucket.is_empty():
					_cells.erase(cell)
	return result
