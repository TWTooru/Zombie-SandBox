class_name UIThemeBuilder
extends RefCounted

## Builds the shared dark semi-transparent observer HUD Theme with the embedded Traditional Chinese font.

const FONT_PATH: String = "res://assets/fonts/ui_tc.ttf"
const DEFAULT_FONT_SIZE: int = 13


## Creates and returns a dark HUD Theme using the embedded CJK font resource.
static func build_dark_theme() -> Theme:
	var theme := Theme.new()
	var font := ResourceLoader.load(FONT_PATH) as Font
	if font != null:
		theme.default_font = font
	theme.default_font_size = DEFAULT_FONT_SIZE

	var panel_box := _make_stylebox(
		Color(0.08, 0.10, 0.14, 0.86),
		Color(0.26, 0.33, 0.44, 0.85),
		1,
		6,
		Vector2(8.0, 6.0)
	)
	theme.set_stylebox("panel", "PanelContainer", panel_box)
	theme.set_stylebox("panel", "Panel", panel_box)

	var btn_normal := _make_stylebox(
		Color(0.15, 0.19, 0.26, 0.92),
		Color(0.32, 0.40, 0.52, 0.85),
		1,
		4,
		Vector2(8.0, 4.0)
	)
	var btn_hover := _make_stylebox(
		Color(0.22, 0.28, 0.38, 0.95),
		Color(0.45, 0.58, 0.76, 0.95),
		1,
		4,
		Vector2(8.0, 4.0)
	)
	var btn_pressed := _make_stylebox(
		Color(0.20, 0.44, 0.34, 0.98),
		Color(0.42, 0.82, 0.62, 1.0),
		1,
		4,
		Vector2(8.0, 4.0)
	)
	var btn_disabled := _make_stylebox(
		Color(0.11, 0.13, 0.17, 0.60),
		Color(0.22, 0.25, 0.31, 0.50),
		1,
		4,
		Vector2(8.0, 4.0)
	)

	for ctrl_type: String in ["Button", "OptionButton", "CheckBox"]:
		theme.set_stylebox("normal", ctrl_type, btn_normal)
		theme.set_stylebox("hover", ctrl_type, btn_hover)
		theme.set_stylebox("pressed", ctrl_type, btn_pressed)
		theme.set_stylebox("focus", ctrl_type, btn_hover)
		theme.set_stylebox("disabled", ctrl_type, btn_disabled)
		theme.set_color("font_color", ctrl_type, Color(0.93, 0.95, 0.98, 1.0))
		theme.set_color("font_hover_color", ctrl_type, Color(1.0, 1.0, 1.0, 1.0))
		theme.set_color("font_pressed_color", ctrl_type, Color(0.96, 1.0, 0.97, 1.0))

	theme.set_color("font_color", "Label", Color(0.92, 0.94, 0.97, 1.0))
	theme.set_color("default_color", "RichTextLabel", Color(0.88, 0.91, 0.95, 1.0))
	var log_bg := _make_stylebox(
		Color(0.05, 0.06, 0.09, 0.72),
		Color(0.20, 0.25, 0.34, 0.70),
		1,
		4,
		Vector2(6.0, 4.0)
	)
	theme.set_stylebox("normal", "RichTextLabel", log_bg)
	return theme


static func _make_stylebox(
	bg_color: Color,
	border_color: Color,
	border_width: int,
	corner_radius: int,
	content_margin: Vector2
) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = bg_color
	box.border_color = border_color
	box.set_border_width_all(border_width)
	box.set_corner_radius_all(corner_radius)
	box.content_margin_left = content_margin.x
	box.content_margin_right = content_margin.x
	box.content_margin_top = content_margin.y
	box.content_margin_bottom = content_margin.y
	return box
