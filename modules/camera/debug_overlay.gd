class_name DebugOverlay
extends Node2D

## Visual debug overlay rendering selected agent selection/path/ranges and damaged door HP bars.

const SELECTION_RADIUS: float = 10.0
const DOOR_BAR_WIDTH: float = 20.0
const DOOR_BAR_HEIGHT: float = 3.0
const DOOR_BAR_OFFSET: Vector2 = Vector2(-10.0, -12.0)
const LANDMARK_FONT_SIZE: int = 13
const LANDMARK_PADDING: Vector2 = Vector2(5.0, 2.0)

var selected_agent: Node2D = null:
	set(value):
		var normalized: Node2D = value if (value != null and is_instance_valid(value)) else null
		if selected_agent == normalized:
			return
		selected_agent = normalized
		queue_redraw()

var town_map: TownMap = null
## The floor being looked at: only the ground floor's nameplates say who is upstairs.
var view_floor: int = 0:
	set(value):
		if view_floor != value:
			view_floor = value
			queue_redraw()
var _upstairs: Dictionary = {}
var is_night: bool = false
var _had_damaged_doors: bool = false
var _label_font: Font = null
var _label_scale: float = 1.0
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
	var label_scale: float = _current_label_scale()
	if not is_equal_approx(label_scale, _label_scale):
		_label_scale = label_scale
		queue_redraw()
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


## Building name to (people, zombies) on the floors above it.
func set_upstairs(counts: Dictionary) -> void:
	if counts != _upstairs:
		_upstairs = counts
		queue_redraw()


## The second line of a building's nameplate, or "" when there is nothing to say.
func upstairs_note(building_name: String) -> String:
	if view_floor != 0 or not _upstairs.has(building_name):
		return ""
	var counts: Vector2i = _upstairs[building_name]
	var note: String = "樓上 %d 人" % counts.x
	if counts.y > 0:
		note += "・殭屍 %d" % counts.y
	return note


func _draw() -> void:
	if not show_overlay:
		return
	_draw_damaged_doors()
	_draw_selected_agent()
	_draw_landmarks()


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

	# Nothing to mark while they are on a floor that is not being looked at.
	var body := selected_agent as Agent
	if body != null and body.visual != null and not body.visual.visible:
		return
	var agent_pos: Vector2 = to_local(body.street_pos() if body != null else selected_agent.position)
	draw_arc(agent_pos, SELECTION_RADIUS, 0.0, TAU, 32, Color(0.25, 0.95, 1.0, 0.95), 1.5, true)

	if selected_agent is Agent:
		var agent := selected_agent as Agent
		if agent.path.size() > 0 and agent.path_index < agent.path.size():
			var pts := PackedVector2Array()
			pts.append(agent_pos)
			for idx: int in range(maxi(0, agent.path_index), agent.path.size()):
				var wp_local: Vector2 = to_local(town_map.street_pos(agent.path[idx]) if town_map != null else agent.path[idx])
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


## Nameplates counter-scale the camera zoom so they stay readable from far out.
func _current_label_scale() -> float:
	var cam: Camera2D = get_viewport().get_camera_2d() if is_inside_tree() else null
	if cam == null:
		return 1.0
	return clampf(1.0 / maxf(cam.zoom.x, 0.001), 0.65, 5.0)


func _draw_landmarks() -> void:
	if town_map == null:
		return
	if _label_font == null:
		_label_font = ResourceLoader.load(UIThemeBuilder.FONT_PATH) as Font
		if _label_font == null:
			_label_font = ThemeDB.fallback_font
	var inv_scale: float = _current_label_scale()
	var line_height: float = _label_font.get_height(LANDMARK_FONT_SIZE)
	for landmark: Dictionary in town_map.landmarks:
		var lines: Array[String] = [landmark["name"]]
		var note: String = upstairs_note(landmark["name"])
		if not note.is_empty():
			lines.append(note)
		var widths: Array[float] = []
		var width: float = 0.0
		for line: String in lines:
			widths.append(_label_font.get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, LANDMARK_FONT_SIZE).x)
			width = maxf(width, widths.back())
		var size := Vector2(width, line_height * lines.size())
		var box := Rect2(Vector2(-width * 0.5, -size.y) - LANDMARK_PADDING, size + LANDMARK_PADDING * 2.0)
		draw_set_transform(to_local(landmark["pos"]), 0.0, Vector2(inv_scale, inv_scale))
		draw_rect(box, Color(0.06, 0.08, 0.11, 0.82))
		for i: int in range(lines.size()):
			var baseline := Vector2(-widths[i] * 0.5, -size.y + line_height * i + _label_font.get_ascent(LANDMARK_FONT_SIZE))
			draw_string(_label_font, baseline, lines[i], HORIZONTAL_ALIGNMENT_LEFT, -1, LANDMARK_FONT_SIZE, Color(0.95, 0.96, 1.0))
	draw_set_transform_matrix(Transform2D.IDENTITY)


func _on_agent_selected(agent: Node2D) -> void:
	selected_agent = agent


func _get_sim_events() -> SimEventsBus:
	var main_loop: MainLoop = Engine.get_main_loop()
	if main_loop is SceneTree:
		return (main_loop as SceneTree).root.get_node_or_null(^"SimEvents") as SimEventsBus
	return null
