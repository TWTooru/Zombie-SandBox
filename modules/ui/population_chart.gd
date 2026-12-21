class_name PopulationChart
extends Control

## Custom Control._draw() dual-line chart plotting human vs zombie population over days.

const HUMAN_COLOR: Color = Color(0.30, 0.86, 0.48, 0.95)
const ZOMBIE_COLOR: Color = Color(0.94, 0.30, 0.30, 0.95)
const BG_COLOR: Color = Color(0.05, 0.06, 0.09, 0.88)
const BORDER_COLOR: Color = Color(0.26, 0.33, 0.44, 0.85)
const GRID_COLOR: Color = Color(0.24, 0.29, 0.38, 0.40)
const TEXT_COLOR: Color = Color(0.86, 0.90, 0.95, 0.92)
const MAX_DRAW_POINTS: int = 400

var samples: Array[Dictionary] = []


func _init() -> void:
	custom_minimum_size = Vector2(250.0, 145.0)
	mouse_filter = Control.MOUSE_FILTER_STOP


## Records a population data point at the given fractional simulation day and triggers redraw.
func record_sample(day_float: float, humans: int, zombies: int) -> void:
	samples.append({
		"day": day_float,
		"humans": maxi(humans, 0),
		"zombies": maxi(zombies, 0),
	})
	queue_redraw()


## Clears all recorded population samples and refreshes the chart.
func clear() -> void:
	samples.clear()
	queue_redraw()


func _draw() -> void:
	var rect := Rect2(Vector2.ZERO, size)
	if rect.size.x < 16.0 or rect.size.y < 16.0:
		return

	draw_rect(rect, BG_COLOR, true)
	draw_rect(rect, BORDER_COLOR, false, 1.0)

	var plot_rect := Rect2(
		Vector2(10.0, 26.0),
		Vector2(maxf(rect.size.x - 20.0, 8.0), maxf(rect.size.y - 42.0, 8.0))
	)

	for i: int in range(1, 4):
		var y_line: float = plot_rect.position.y + plot_rect.size.y * (float(i) / 4.0)
		draw_line(
			Vector2(plot_rect.position.x, y_line),
			Vector2(plot_rect.end.x, y_line),
			GRID_COLOR,
			1.0
		)
	draw_rect(plot_rect, GRID_COLOR, false, 1.0)

	var font: Font = get_theme_font("font", "Label")
	var font_size: int = maxi(get_theme_font_size("font_size", "Label") - 1, 10)
	if font != null:
		draw_string(font, Vector2(10.0, 18.0), "📈 人口曲線圖", HORIZONTAL_ALIGNMENT_LEFT, -1.0, font_size, TEXT_COLOR)
		draw_string(font, Vector2(rect.size.x - 92.0, 18.0), "人類", HORIZONTAL_ALIGNMENT_LEFT, -1.0, font_size, HUMAN_COLOR)
		draw_string(font, Vector2(rect.size.x - 48.0, 18.0), "殭屍", HORIZONTAL_ALIGNMENT_LEFT, -1.0, font_size, ZOMBIE_COLOR)

	if samples.is_empty():
		return

	var min_day: float = float(samples[0]["day"])
	var max_day: float = float(samples[samples.size() - 1]["day"])
	var day_span: float = maxf(max_day - min_day, 1.0)

	var max_pop: int = 10
	for s: Dictionary in samples:
		max_pop = maxi(max_pop, maxi(int(s["humans"]), int(s["zombies"])))

	var human_pts := PackedVector2Array()
	var zombie_pts := PackedVector2Array()
	var stride: int = maxi(1, ceili(float(samples.size()) / float(MAX_DRAW_POINTS)))

	var idx: int = 0
	while idx < samples.size():
		_append_sample_points(samples[idx], min_day, day_span, max_pop, plot_rect, human_pts, zombie_pts)
		idx += stride
	if (samples.size() - 1) % stride != 0:
		_append_sample_points(samples[samples.size() - 1], min_day, day_span, max_pop, plot_rect, human_pts, zombie_pts)

	if human_pts.size() >= 2:
		draw_polyline(human_pts, HUMAN_COLOR, 2.0, true)
		draw_polyline(zombie_pts, ZOMBIE_COLOR, 2.0, true)
	elif human_pts.size() == 1:
		draw_circle(human_pts[0], 2.5, HUMAN_COLOR)
		draw_circle(zombie_pts[0], 2.5, ZOMBIE_COLOR)

	if font != null:
		var range_text: String = "D%.0f–D%.0f (Max %d)" % [min_day, max_day, max_pop]
		draw_string(
			font,
			Vector2(10.0, rect.size.y - 4.0),
			range_text,
			HORIZONTAL_ALIGNMENT_LEFT,
			-1.0,
			maxi(font_size - 1, 9),
			Color(0.68, 0.74, 0.82, 0.85)
		)


func _append_sample_points(
	sample: Dictionary,
	min_day: float,
	day_span: float,
	max_pop: int,
	plot_rect: Rect2,
	human_pts: PackedVector2Array,
	zombie_pts: PackedVector2Array
) -> void:
	var x_norm: float = clampf((float(sample["day"]) - min_day) / day_span, 0.0, 1.0)
	var x_px: float = plot_rect.position.x + x_norm * plot_rect.size.x
	var h_norm: float = clampf(float(sample["humans"]) / float(max_pop), 0.0, 1.0)
	var z_norm: float = clampf(float(sample["zombies"]) / float(max_pop), 0.0, 1.0)
	human_pts.append(Vector2(x_px, plot_rect.end.y - h_norm * plot_rect.size.y))
	zombie_pts.append(Vector2(x_px, plot_rect.end.y - z_norm * plot_rect.size.y))
