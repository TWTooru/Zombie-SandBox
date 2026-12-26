class_name StartScreen
extends Control

## What the game opens on: a few choices for the town and the button that brings it to life.

signal start_requested(map_number: int)

const MAX_MAP_NUMBER: int = 999999
const PANEL_WIDTH_PX: float = 380.0

var population_slider: HSlider = null
var infected_slider: HSlider = null
var armed_slider: HSlider = null
var map_edit: LineEdit = null
var last_map_label: Label = null
var start_button: Button = null

var _backdrop: ColorRect = null
var _rows: VBoxContainer = null


func _init() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP

	_backdrop = ColorRect.new()
	_backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_backdrop.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_backdrop)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)

	var panel := PanelContainer.new()
	panel.custom_minimum_size.x = PANEL_WIDTH_PX
	center.add_child(panel)
	var margin := MarginContainer.new()
	for side: String in ["margin_left", "margin_right", "margin_top", "margin_bottom"]:
		margin.add_theme_constant_override(side, 16)
	panel.add_child(margin)
	_rows = VBoxContainer.new()
	_rows.add_theme_constant_override("separation", 12)
	margin.add_child(_rows)

	var title := Label.new()
	title.text = "殭屍小鎮"
	title.add_theme_font_size_override("font_size", 30)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_rows.add_child(title)

	population_slider = _add_slider("人口", 50.0, 1000.0, 10.0,
		func(value: float) -> String: return "%d" % roundi(value),
		func(cfg: SimConfigNode, value: float) -> void: cfg.initial_population = roundi(value))
	infected_slider = _add_slider("一開始就感染的人數", 0.0, 10.0, 1.0,
		func(value: float) -> String: return "%d" % roundi(value),
		func(cfg: SimConfigNode, value: float) -> void: cfg.initial_infected = roundi(value))
	armed_slider = _add_slider("武裝比例", 0.0, 0.5, 0.01,
		func(value: float) -> String: return "%d%%" % roundi(value * 100.0),
		func(cfg: SimConfigNode, value: float) -> void: cfg.armed_ratio = value)

	var map_label := Label.new()
	map_label.text = "地圖編號"
	_rows.add_child(map_label)
	map_edit = LineEdit.new()
	map_edit.placeholder_text = "留空就隨機產生一座新的小鎮"
	map_edit.max_length = str(MAX_MAP_NUMBER).length()
	map_edit.text_submitted.connect(func(_text: String) -> void: press_start())
	_rows.add_child(map_edit)
	last_map_label = Label.new()
	last_map_label.modulate = Color(0.75, 0.86, 1.0, 1.0)
	_rows.add_child(last_map_label)

	start_button = Button.new()
	start_button.text = "開始"
	start_button.custom_minimum_size.y = 44.0
	start_button.add_theme_font_size_override("font_size", 20)
	start_button.pressed.connect(press_start)
	_rows.add_child(start_button)


## Shows the screen. `last_map` is the number of the town just played, 0 when there has been none.
func open(last_map: int) -> void:
	var cfg := _get_sim_config()
	if cfg != null:
		population_slider.value = cfg.initial_population
		infected_slider.value = cfg.initial_infected
		armed_slider.value = cfg.armed_ratio
	map_edit.text = ""
	last_map_label.visible = last_map > 0
	last_map_label.text = "上一局是 %d，輸入編號可以重玩同一座" % last_map
	# Nothing to see behind it the first time; afterwards the old town shows through.
	_backdrop.color = Color(0.03, 0.04, 0.06, 0.72 if last_map > 0 else 1.0)
	show()


func press_start() -> void:
	var wanted: String = map_edit.text.strip_edges()
	var number: int = int(wanted) if wanted.is_valid_int() else 0
	# Its own dice: the town's are seeded with this very number.
	start_requested.emit(number if number > 0 else randi_range(1, MAX_MAP_NUMBER))


func _add_slider(title: String, low: float, high: float, step: float, shown: Callable, apply: Callable) -> HSlider:
	var top := HBoxContainer.new()
	var name_label := Label.new()
	name_label.text = title
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(name_label)
	var value_label := Label.new()
	top.add_child(value_label)
	_rows.add_child(top)

	var slider := HSlider.new()
	slider.min_value = low
	slider.max_value = high
	slider.step = step
	slider.value_changed.connect(func(value: float) -> void:
		value_label.text = shown.call(value)
		var cfg := _get_sim_config()
		if cfg != null:
			apply.call(cfg, value))
	value_label.text = shown.call(slider.value)
	_rows.add_child(slider)
	return slider


func _get_sim_config() -> SimConfigNode:
	var main_loop: MainLoop = Engine.get_main_loop()
	if main_loop is SceneTree:
		return (main_loop as SceneTree).root.get_node_or_null(^"SimConfig") as SimConfigNode
	return null
