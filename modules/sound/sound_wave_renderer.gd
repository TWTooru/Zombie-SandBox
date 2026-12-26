class_name SoundWaveRenderer
extends Node2D

## Renders expanding concentric wave rings for active sounds from a SoundManager.

const RING_POINTS: int = 48
const RING_WIDTH: float = 2.0
const BOLT_SECONDS: float = 0.35
const OTHER_FLOOR_ALPHA: float = 0.4
const BOLT_POINTS: PackedVector2Array = [
	Vector2(10, -112), Vector2(-4, -80), Vector2(8, -72), Vector2(-8, -40), Vector2(4, -34), Vector2(0, 0),
]

var sound_manager: SoundManager = null
## Waves from other floors are drawn faint.
var view_floor: int = 0
var enabled: bool = true:
	set(value):
		if enabled != value:
			enabled = value
			queue_redraw()


func _process(_delta: float) -> void:
	if sound_manager != null:
		queue_redraw()


func _draw() -> void:
	if sound_manager == null:
		return

	# The bolt is the strike itself, so it shows even with sound waves switched off.
	for sound: Dictionary in sound_manager.get_active_sounds():
		if sound.get("kind") == &"thunder" and float(sound.get("elapsed", 0.0)) < BOLT_SECONDS:
			_draw_bolt(to_local(sound.get("street", sound.get("pos", Vector2.ZERO))))
	if not enabled:
		return

	for sound: Dictionary in sound_manager.get_active_sounds():
		var max_radius: float = float(sound.get("radius", 0.0))
		if max_radius <= 0.0:
			continue

		var duration: float = maxf(float(sound.get("duration", 1.0)), 0.001)
		var elapsed: float = clampf(float(sound.get("elapsed", 0.0)), 0.0, duration)
		var progress: float = clampf(elapsed / duration, 0.0, 1.0)
		var alpha: float = clampf(1.0 - progress, 0.0, 1.0)
		var current_radius: float = maxf(2.0, max_radius * progress)
		var pos: Vector2 = to_local(sound.get("street", sound.get("pos", Vector2.ZERO)))
		if int(sound.get("floor", 0)) != view_floor:
			alpha *= OTHER_FLOOR_ALPHA
		var kind: StringName = sound.get("kind", &"footsteps")
		var color: Color = _color_for_kind(kind, alpha)
		draw_arc(pos, current_radius, 0.0, TAU, RING_POINTS, color, RING_WIDTH, true)


func _draw_bolt(strike: Vector2) -> void:
	draw_set_transform(strike)
	draw_polyline(BOLT_POINTS, Color(1.0, 0.92, 0.4, 0.85), 6.0)
	draw_polyline(BOLT_POINTS, Color(1.0, 1.0, 0.95), 2.0)
	draw_set_transform(Vector2.ZERO)


func _color_for_kind(kind: StringName, alpha: float) -> Color:
	match kind:
		&"gunshot":
			return Color(1.0, 0.65, 0.15, alpha)
		&"breach", &"scream":
			return Color(0.95, 0.25, 0.25, alpha)
		&"divine":
			return Color(0.55, 0.82, 1.0, alpha)
		&"thunder":
			return Color(1.0, 0.96, 0.55, alpha)
		_:
			return Color(0.9, 0.9, 0.9, alpha * 0.5)
