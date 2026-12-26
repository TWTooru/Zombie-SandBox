class_name AgentVisual
extends Node2D

## Pixel-art visual component for an Agent: walk-cycle Sprite2D, hit flash, and shot tracers.

const WALK_FRAME_SECONDS: float = 0.18
const HIT_FLASH_SECONDS: float = 0.14
const TRACER_DURATION_SECONDS: float = 0.08

var sprite: Sprite2D = null

var _frames: Array[ImageTexture] = []
var _anim_time: float = 0.0
var _pulse_time: float = 0.0
var _frame_idx: int = 0
var _flash_timer: float = 0.0
var _tracer_timer: float = 0.0
var _tracer_end_local: Vector2 = Vector2.ZERO
var _carrying: bool = false
var _raiding: bool = false


func _init() -> void:
	sprite = Sprite2D.new()
	sprite.name = "Sprite"
	sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	sprite.centered = true
	add_child(sprite)


## Updates cached sprite frames and visual scale from AgentStats.
func refresh_appearance(stats: AgentStats) -> void:
	if stats == null or sprite == null:
		return
	_frames = PixelArtGenerator.get_character_frames(stats.role, stats.mutation)
	if not _frames.is_empty():
		var idx: int = clampi(_frame_idx, 0, _frames.size() - 1)
		sprite.texture = _frames[idx]
	if stats.mutation == AgentStats.Mutation.BRUTE:
		scale = Vector2(1.25, 1.25)
	else:
		scale = Vector2.ONE


## A small sack on the back while hauling food.
func set_carrying(carrying: bool) -> void:
	if carrying == _carrying:
		return
	_carrying = carrying
	queue_redraw()


## A small red mark overhead on anyone out raiding or fighting.
func set_raiding(raiding: bool) -> void:
	if raiding == _raiding:
		return
	_raiding = raiding
	queue_redraw()


func is_raiding() -> bool:
	return _raiding


## Advances walk-cycle animation, facing flip, hit flash, converting tint, and tracer fade.
func update_animation(real_delta: float, is_moving: bool, facing_x: float, is_converting: bool) -> void:
	if sprite == null:
		return
	var dt: float = maxf(real_delta, 0.0)
	_pulse_time += dt

	if absf(facing_x) > 0.01:
		var flip: bool = facing_x < 0.0
		if flip != sprite.flip_h:
			sprite.flip_h = flip
			queue_redraw()

	if is_moving and _frames.size() >= 2:
		_anim_time += dt
		_frame_idx = int(_anim_time / WALK_FRAME_SECONDS) % _frames.size()
		sprite.texture = _frames[_frame_idx]
		sprite.position.y = -1.0 if _frame_idx == 1 else 0.0
	else:
		_anim_time = 0.0
		_frame_idx = 0
		if not _frames.is_empty():
			sprite.texture = _frames[0]
		sprite.position.y = 0.0

	if _flash_timer > 0.0:
		_flash_timer = maxf(_flash_timer - dt, 0.0)
	if _flash_timer > 0.0:
		sprite.modulate = Color(1.8, 0.35, 0.35, 1.0)
	elif is_converting:
		var t: float = 0.5 + 0.5 * sin(_pulse_time * 8.0)
		sprite.modulate = Color(0.75, 1.0, 0.45, 1.0).lerp(Color(1.0, 0.85, 0.3, 1.0), t)
	else:
		sprite.modulate = Color.WHITE

	if _tracer_timer > 0.0:
		_tracer_timer = maxf(_tracer_timer - dt, 0.0)
		queue_redraw()


## Triggers a brief red-white hit flash on the character sprite.
func flash_hit() -> void:
	_flash_timer = HIT_FLASH_SECONDS
	if sprite != null:
		sprite.modulate = Color(1.8, 0.35, 0.35, 1.0)


## Draws a brief crisp bullet tracer from the agent toward to_global_pos.
func show_shot_tracer(to_global_pos: Vector2) -> void:
	# Measured from the shooter, so it points the right way however far up they are drawn.
	var shooter := get_parent() as Node2D
	_tracer_end_local = to_global_pos - (shooter.position if shooter != null else position)
	_tracer_timer = TRACER_DURATION_SECONDS
	queue_redraw()


func _draw() -> void:
	if _raiding:
		draw_rect(Rect2(-1.5, -12.0, 3.0, 3.0), Color(0.93, 0.22, 0.18))
	if _carrying:
		var behind: float = 3.0 if sprite.flip_h else -7.0
		draw_rect(Rect2(behind, -3.0, 4.0, 4.0), Color(0.55, 0.38, 0.20))
	if _tracer_timer > 0.0:
		var alpha: float = clampf(_tracer_timer / TRACER_DURATION_SECONDS, 0.0, 1.0)
		draw_line(Vector2(0.0, -1.0), _tracer_end_local, Color(1.0, 0.92, 0.45, alpha), 1.5, false)
