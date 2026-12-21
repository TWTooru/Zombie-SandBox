class_name DebugOverlay
extends Node2D

## Visual debug overlay rendering selected agent selection/path/ranges and damaged door HP bars.

const SELECTION_RADIUS: float = 10.0
const DOOR_BAR_WIDTH: float = 20.0
const DOOR_BAR_HEIGHT: float = 3.0
const DOOR_BAR_OFFSET: Vector2 = Vector2(-10.0, -12.0)

var selected_agent: Node2D = null:
	set(value):
		var normalized: Node2D = value if (value != null and is_instance_valid(value)) else null
		if selected_agent == normalized:
			return
		selected_agent = normalized
		queue_redraw()

var town_map: TownMap = null
var is_night: bool = false
var _had_damaged_doors: bool = false
var show_overlay: bool = true:
	set(value):
		if show_overlay != value:
			show_overlay = value
			queue_redraw()


func _init() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	z_index = 20


func _ready() -> void:
	var bus := _get_sim_events()
	if bus != null and not bus.agent_selected.is_connected(_on_agent_selected):
		bus.agent_selected.connect(_on_agent_selected)


func _process(_delta: float) -> void:
	if selected_agent != null and not is_instance_valid(selected_agent):
		selected_agent = null
	if not show_overlay:
		return
	var has_damaged_doors: bool = not get_damaged_doors().is_empty()
	if selected_agent != null or has_damaged_doors or _had_damaged_doors:
		_had_damaged_doors = has_damaged_doors
		queue_redraw()


## Returns all unbreached BuildingZones with damaged doors (0 < door_hp < max_door_hp).
func get_damaged_doors() -> Array[BuildingZone]:
	var damaged: Array[BuildingZone] = []
	if town_map == null:
		return damaged
	for b: BuildingZone in town_map.buildings:
		if b == null or b.is_breached() or b.max_door_hp <= 0.0:
			continue
		if b.door_hp < b.max_door_hp:
			damaged.append(b)
	return damaged


func _draw() -> void:
	if not show_overlay:
		return
	_draw_damaged_doors()
	_draw_selected_agent()


func _draw_damaged_doors() -> void:
	for b: BuildingZone in get_damaged_doors():
		var ratio: float = clampf(b.door_hp / b.max_door_hp, 0.0, 1.0)
		var origin: Vector2 = to_local(b.door_world_pos) + DOOR_BAR_OFFSET
		var bg_rect := Rect2(origin - Vector2(1.0, 1.0), Vector2(DOOR_BAR_WIDTH + 2.0, DOOR_BAR_HEIGHT + 2.0))
		draw_rect(bg_rect, Color(0.08, 0.08, 0.1, 0.85))
		var fill_color: Color = Color(0.95, 0.25, 0.2, 0.95).lerp(Color(0.95, 0.8, 0.2, 0.95), ratio)
		draw_rect(Rect2(origin, Vector2(DOOR_BAR_WIDTH * ratio, DOOR_BAR_HEIGHT)), fill_color)


func _draw_selected_agent() -> void:
	if selected_agent == null:
		return
	if not is_instance_valid(selected_agent):
		selected_agent = null
		return

	var agent_pos: Vector2 = to_local(selected_agent.position)
	draw_arc(agent_pos, SELECTION_RADIUS, 0.0, TAU, 32, Color(0.25, 0.95, 1.0, 0.95), 1.5, true)

	if selected_agent is Agent:
		var agent := selected_agent as Agent
		if agent.path.size() > 0 and agent.path_index < agent.path.size():
			var pts := PackedVector2Array()
			pts.append(agent_pos)
			for idx: int in range(maxi(0, agent.path_index), agent.path.size()):
				var wp_local: Vector2 = to_local(agent.path[idx])
				pts.append(wp_local)
				draw_circle(wp_local, 2.0, Color(0.35, 0.9, 1.0, 0.85))
			if pts.size() >= 2:
				draw_polyline(pts, Color(0.35, 0.9, 1.0, 0.75), 1.5, true)

		if agent.stats != null:
			var sight_radius: float = agent.stats.get_sight_radius(is_night)
			if sight_radius > 0.0:
				draw_arc(agent_pos, sight_radius, 0.0, TAU, 64, Color(0.4, 0.85, 1.0, 0.35), 1.0, true)
			if agent.stats.role == AgentStats.Role.ARMED:
				draw_arc(agent_pos, SurvivorFSM.COMBAT_RANGE_PX, 0.0, TAU, 64, Color(1.0, 0.65, 0.2, 0.35), 1.0, true)


func _on_agent_selected(agent: Node2D) -> void:
	selected_agent = agent


func _get_sim_events() -> SimEventsBus:
	var main_loop: MainLoop = Engine.get_main_loop()
	if main_loop is SceneTree:
		return (main_loop as SceneTree).root.get_node_or_null(^"SimEvents") as SimEventsBus
	return null
