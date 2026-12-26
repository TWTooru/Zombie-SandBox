class_name TopBarHUD
extends PanelContainer

## Top HUD bar displaying simulation clock, population counts, speed controls, reset, and outcome banner.

const SPEED_STEPS: Array[Dictionary] = [
	{"speed": 0.0, "label": "暫停"},
	{"speed": 1.0, "label": "1x"},
	{"speed": 2.0, "label": "2x"},
	{"speed": 5.0, "label": "5x"},
	{"speed": 10.0, "label": "10x"},
]

var _root_vbox: VBoxContainer = null
var _top_hbox: HBoxContainer = null
var _time_label: Label = null
var _counts_label: Label = null
var _spacer: Control = null
var floor_buttons: FloorButtons = null
var _speed_buttons: Dictionary = {}
var _reset_button: Button = null
var _outcome_banner: PanelContainer = null
var _outcome_label: Label = null
var _outcome_close_button: Button = null
var _built: bool = false


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	_build_layout()


func _ready() -> void:
	var cfg := _get_sim_config()
	if cfg != null:
		_refresh_speed_buttons(cfg.sim_speed)
	var bus := _get_sim_events()
	if bus != null and not bus.speed_changed.is_connected(_on_external_speed_changed):
		bus.speed_changed.connect(_on_external_speed_changed)


func _build_layout() -> void:
	if _built:
		return
	_built = true

	_root_vbox = VBoxContainer.new()
	_root_vbox.name = "RootVBox"
	_root_vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root_vbox.add_theme_constant_override("separation", 6)
	add_child(_root_vbox)

	_top_hbox = HBoxContainer.new()
	_top_hbox.name = "TopRow"
	_top_hbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_top_hbox.add_theme_constant_override("separation", 10)
	_root_vbox.add_child(_top_hbox)

	_time_label = Label.new()
	_time_label.name = "TimeLabel"
	_time_label.text = "[Day 001 02:00 白天]"
	_top_hbox.add_child(_time_label)

	_counts_label = Label.new()
	_counts_label.name = "CountsLabel"
	_counts_label.text = "人類: 0 (武裝: 0) | 殭屍: 0 | 死亡: 0"
	_top_hbox.add_child(_counts_label)

	_spacer = Control.new()
	_spacer.name = "Spacer"
	_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_top_hbox.add_child(_spacer)

	floor_buttons = FloorButtons.new()
	floor_buttons.name = "FloorButtons"
	_top_hbox.add_child(floor_buttons)

	var speed_box := HBoxContainer.new()
	speed_box.name = "SpeedButtons"
	speed_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	speed_box.add_theme_constant_override("separation", 4)
	_top_hbox.add_child(speed_box)

	for entry: Dictionary in SPEED_STEPS:
		var spd: float = float(entry["speed"])
		var btn := Button.new()
		btn.text = String(entry["label"])
		btn.toggle_mode = true
		btn.focus_mode = Control.FOCUS_NONE
		btn.pressed.connect(_on_speed_button_pressed.bind(spd))
		speed_box.add_child(btn)
		_speed_buttons[spd] = btn

	_reset_button = Button.new()
	_reset_button.name = "ResetButton"
	_reset_button.text = "重開"
	_reset_button.focus_mode = Control.FOCUS_NONE
	_reset_button.pressed.connect(trigger_reset)
	_top_hbox.add_child(_reset_button)

	_outcome_banner = PanelContainer.new()
	_outcome_banner.name = "OutcomeBanner"
	_outcome_banner.visible = false
	_outcome_banner.mouse_filter = Control.MOUSE_FILTER_STOP
	_root_vbox.add_child(_outcome_banner)

	var banner_hbox := HBoxContainer.new()
	banner_hbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	banner_hbox.add_theme_constant_override("separation", 10)
	_outcome_banner.add_child(banner_hbox)

	_outcome_label = Label.new()
	_outcome_label.name = "OutcomeLabel"
	_outcome_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_outcome_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_outcome_label.modulate = Color(1.0, 0.90, 0.45, 1.0)
	banner_hbox.add_child(_outcome_label)

	_outcome_close_button = Button.new()
	_outcome_close_button.text = "×"
	_outcome_close_button.focus_mode = Control.FOCUS_NONE
	_outcome_close_button.pressed.connect(hide_outcome_banner)
	banner_hbox.add_child(_outcome_close_button)

	_refresh_speed_buttons(1.0)


## Updates the clock, day/night icon, and live population breakdown labels.
func update_status(
	time_text: String,
	is_night: bool,
	total_humans: int,
	armed_count: int,
	zombie_count: int,
	dead_count: int,
	food_days: float = -1.0
) -> void:
	var weather_icon: String = "夜晚" if is_night else "白天"
	_time_label.text = "[%s %s]" % [time_text, weather_icon]
	_counts_label.text = "人類: %d (武裝: %d) | 殭屍: %d | 死亡: %d" % [
		total_humans,
		armed_count,
		zombie_count,
		dead_count,
	]
	if food_days >= 0.0:
		_counts_label.text += " | 存糧 %d 天" % int(food_days)


## Displays the simulation end outcome summary banner.
func show_outcome_banner(summary: String) -> void:
	_outcome_label.text = summary
	_outcome_banner.visible = true


## Hides and clears the simulation outcome banner.
func hide_outcome_banner() -> void:
	_outcome_label.text = ""
	_outcome_banner.visible = false


## Returns the currently displayed outcome summary text (empty string when hidden).
func get_outcome_text() -> String:
	if _outcome_banner == null or not _outcome_banner.visible:
		return ""
	return _outcome_label.text


## Sets simulation speed on SimConfig, updates button state, and emits SimEvents.speed_changed.
func set_speed(multiplier: float) -> void:
	var cfg := _get_sim_config()
	if cfg != null:
		cfg.sim_speed = multiplier
		cfg.sanitize()
		multiplier = cfg.sim_speed
	_refresh_speed_buttons(multiplier)
	var bus := _get_sim_events()
	if bus != null:
		bus.speed_changed.emit(multiplier)


## Sanitizes SimConfig and emits SimEvents.simulation_reset_requested.
func trigger_reset() -> void:
	var cfg := _get_sim_config()
	if cfg != null:
		cfg.sanitize()
	var bus := _get_sim_events()
	if bus != null:
		bus.simulation_reset_requested.emit()


func _on_speed_button_pressed(multiplier: float) -> void:
	set_speed(multiplier)


func _on_external_speed_changed(multiplier: float) -> void:
	_refresh_speed_buttons(multiplier)


func _refresh_speed_buttons(active_speed: float) -> void:
	for spd: float in _speed_buttons.keys():
		var btn := _speed_buttons[spd] as Button
		if btn != null:
			btn.set_pressed_no_signal(is_equal_approx(spd, active_speed))


func _get_sim_config() -> SimConfigNode:
	var main_loop: MainLoop = Engine.get_main_loop()
	if main_loop is SceneTree:
		return (main_loop as SceneTree).root.get_node_or_null(^"SimConfig") as SimConfigNode
	return null


func _get_sim_events() -> SimEventsBus:
	var main_loop: MainLoop = Engine.get_main_loop()
	if main_loop is SceneTree:
		return (main_loop as SceneTree).root.get_node_or_null(^"SimEvents") as SimEventsBus
	return null
