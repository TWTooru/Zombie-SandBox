class_name ObserverCamera
extends Camera2D

## Free-roaming observer camera with zoom clamping, bounds clamping, and safe agent follow.

const MIN_ZOOM: float = 0.20
const MAX_ZOOM: float = 3.2
const PAN_SPEED: float = 720.0
const ZOOM_STEP_FACTOR: float = 1.15

var followed_agent: Node2D = null
var world_bounds: Rect2 = Rect2(0.0, 0.0, 4224.0, 2880.0)

var _is_dragging: bool = false


func _init() -> void:
	# Keep camera responsive even when simulation or SceneTree is paused.
	process_mode = Node.PROCESS_MODE_ALWAYS
	enabled = true


func _ready() -> void:
	var bus := _get_sim_events()
	if bus != null and not bus.camera_follow_requested.is_connected(follow_agent):
		bus.camera_follow_requested.connect(follow_agent)


func _process(delta: float) -> void:
	step_camera(delta, _read_keyboard_direction())


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP and mb.pressed:
			set_zoom_level(zoom.x * ZOOM_STEP_FACTOR)
			_mark_input_handled()
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and mb.pressed:
			set_zoom_level(zoom.x / ZOOM_STEP_FACTOR)
			_mark_input_handled()
		elif mb.button_index == MOUSE_BUTTON_RIGHT or mb.button_index == MOUSE_BUTTON_MIDDLE:
			_is_dragging = mb.pressed or _has_drag_button_pressed()
			_mark_input_handled()
	elif event is InputEventMouseMotion:
		var motion := event as InputEventMouseMotion
		if _is_dragging:
			if not _has_drag_button_pressed():
				_is_dragging = false
				return
			# Grab-and-drag: dragging the mouse right pulls the world right (moves camera left).
			pan_by_screen_delta(-motion.relative)
			_mark_input_handled()


## Clamps camera zoom uniformly within [MIN_ZOOM, MAX_ZOOM].
func set_zoom_level(new_zoom: float) -> void:
	var clamped: float = clampf(new_zoom, MIN_ZOOM, MAX_ZOOM)
	zoom = Vector2(clamped, clamped)


## Pans camera by a screen-space pixel delta, breaking any follow lock and clamping to world_bounds.
func pan_by_screen_delta(screen_delta: Vector2) -> void:
	clear_follow()
	var safe_zoom := Vector2(maxf(zoom.x, 0.001), maxf(zoom.y, 0.001))
	position = _clamp_to_bounds(position + screen_delta / safe_zoom)


## Locks camera follow onto a valid agent node (or clears follow if invalid).
func follow_agent(agent: Node2D) -> void:
	if agent == null or not is_instance_valid(agent):
		clear_follow()
		return
	followed_agent = agent


## Releases the current follow target.
func clear_follow() -> void:
	followed_agent = null


## Advances camera motion using real_delta; manual keyboard pan breaks follow lock.
func step_camera(real_delta: float, key_dir: Vector2 = Vector2.ZERO) -> void:
	if key_dir.length_squared() > 0.0:
		clear_follow()
		var dt: float = maxf(real_delta, 0.0)
		var safe_zoom: float = maxf(zoom.x, 0.001)
		position += key_dir.normalized() * (PAN_SPEED / safe_zoom) * dt
	elif followed_agent != null:
		if not is_instance_valid(followed_agent):
			clear_follow()
		else:
			var agent := followed_agent as Agent
			position = agent.street_pos() if agent != null else followed_agent.position

	position = _clamp_to_bounds(position)


func _read_keyboard_direction() -> Vector2:
	var dir := Vector2.ZERO
	if Input.is_action_pressed(&"ui_left") or Input.is_key_pressed(KEY_A):
		dir.x -= 1.0
	if Input.is_action_pressed(&"ui_right") or Input.is_key_pressed(KEY_D):
		dir.x += 1.0
	if Input.is_action_pressed(&"ui_up") or Input.is_key_pressed(KEY_W):
		dir.y -= 1.0
	if Input.is_action_pressed(&"ui_down") or Input.is_key_pressed(KEY_S):
		dir.y += 1.0
	return dir


func _clamp_to_bounds(pos: Vector2) -> Vector2:
	if world_bounds.size.x <= 0.0 or world_bounds.size.y <= 0.0:
		return pos
	return Vector2(
		clampf(pos.x, world_bounds.position.x, world_bounds.end.x),
		clampf(pos.y, world_bounds.position.y, world_bounds.end.y)
	)


func _has_drag_button_pressed() -> bool:
	return Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT) or Input.is_mouse_button_pressed(MOUSE_BUTTON_MIDDLE)


func _mark_input_handled() -> void:
	var vp := get_viewport()
	if vp != null:
		vp.set_input_as_handled()


func _get_sim_events() -> SimEventsBus:
	var main_loop: MainLoop = Engine.get_main_loop()
	if main_loop is SceneTree:
		return (main_loop as SceneTree).root.get_node_or_null(^"SimEvents") as SimEventsBus
	return null
