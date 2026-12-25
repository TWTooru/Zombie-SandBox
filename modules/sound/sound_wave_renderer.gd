class_name SoundWaveRenderer
extends Node2D

## Renders expanding concentric wave rings for active sounds from a SoundManager.

const RING_POINTS: int = 48
const RING_WIDTH: float = 2.0

var sound_manager: SoundManager = null
var enabled: bool = true:
	set(value):
		if enabled != value:
			enabled = value
			queue_redraw()


func _process(_delta: float) -> void:
	if enabled and sound_manager != null:
		queue_redraw()


func _draw() -> void:
	if not enabled or sound_manager == null:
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
		var pos: Vector2 = to_local(sound.get("pos", Vector2.ZERO))
		var kind: StringName = sound.get("kind", &"footsteps")
		var color: Color = _color_for_kind(kind, alpha)
		draw_arc(pos, current_radius, 0.0, TAU, RING_POINTS, color, RING_WIDTH, true)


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
