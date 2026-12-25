class_name GodCursor
extends Node2D

## Draws the reach of the selected power and marks the person or door it would act on.

const VALID_COLOR := Color(1.0, 0.93, 0.55, 0.95)
const INVALID_COLOR := Color(0.62, 0.64, 0.68, 0.7)
const LINE_WIDTH_SCREEN_PX: float = 1.5
const MARK_RADIUS_SCREEN_PX: float = 7.0

var _target: Dictionary = {}


func _init() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	visible = false


## target is GodPowers.resolve_target()'s result.
func show_target(_power: int, target: Dictionary) -> void:
	_target = target
	visible = true
	queue_redraw()


func hide_target() -> void:
	visible = false


func _draw() -> void:
	if _target.is_empty():
		return
	var cam: Camera2D = get_viewport().get_camera_2d() if is_inside_tree() else null
	var zoom: float = maxf(cam.zoom.x, 0.001) if cam != null else 1.0
	var color: Color = VALID_COLOR if _target["valid"] else INVALID_COLOR
	var center: Vector2 = to_local(_target["pos"])
	draw_arc(center, _target["radius"], 0.0, TAU, 64, color, LINE_WIDTH_SCREEN_PX / zoom, true)
	if _target["agent"] != null or _target["building"] != null:
		draw_arc(center, maxf(8.0, MARK_RADIUS_SCREEN_PX / zoom), 0.0, TAU, 24, color, 2.0 * LINE_WIDTH_SCREEN_PX / zoom, true)
