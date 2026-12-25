class_name ParamDrawer
extends PanelContainer

## Collapsible left-side parameter drawer directly bound to SimConfig startup and live parameters.

var _root_vbox: VBoxContainer = null
var _toggle_button: Button = null
var _body_scroll: ScrollContainer = null
var _controls_box: VBoxContainer = null

var _pop_slider: HSlider = null
var _pop_value: Label = null
var _inf_slider: HSlider = null
var _inf_value: Label = null
var _spawn_option: OptionButton = null
var _armed_slider: HSlider = null
var _armed_value: Label = null

var _infect_chance_slider: HSlider = null
var _infect_chance_value: Label = null
var _noise_slider: HSlider = null
var _noise_value: Label = null
var _accuracy_slider: HSlider = null
var _accuracy_value: Label = null
var _zspeed_slider: HSlider = null
var _zspeed_value: Label = null
var _evo_slider: HSlider = null
var _evo_value: Label = null

var _sound_waves_check: CheckBox = null
var _infinite_ammo_check: CheckBox = null

var _is_syncing: bool = false
var _collapsed: bool = false
var _built: bool = false


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	_build_layout()


func _ready() -> void:
	sync_from_config()


func _build_layout() -> void:
	if _built:
		return
	_built = true

	_root_vbox = VBoxContainer.new()
	_root_vbox.name = "RootVBox"
	_root_vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root_vbox.add_theme_constant_override("separation", 6)
	add_child(_root_vbox)

	_toggle_button = Button.new()
	_toggle_button.name = "CollapseToggle"
	_toggle_button.text = "參數面板"
	_toggle_button.focus_mode = Control.FOCUS_NONE
	_toggle_button.pressed.connect(_on_toggle_pressed)
	_root_vbox.add_child(_toggle_button)

	_body_scroll = ScrollContainer.new()
	_body_scroll.name = "ParamScroll"
	_body_scroll.custom_minimum_size = Vector2(256.0, 420.0)
	_body_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_body_scroll.mouse_filter = Control.MOUSE_FILTER_STOP
	_root_vbox.add_child(_body_scroll)

	_controls_box = VBoxContainer.new()
	_controls_box.name = "ControlsBox"
	_controls_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_controls_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_controls_box.add_theme_constant_override("separation", 6)
	_body_scroll.add_child(_controls_box)

	_add_section_header("【開局設定 (重開生效)】")

	var pop_pair := _add_slider_row("初始人口", 50.0, 1000.0, 10.0, _on_pop_changed)
	_pop_slider = pop_pair[0] as HSlider
	_pop_value = pop_pair[1] as Label

	var inf_pair := _add_slider_row("初始感染數", 1.0, 10.0, 1.0, _on_inf_changed)
	_inf_slider = inf_pair[0] as HSlider
	_inf_value = inf_pair[1] as Label

	var spawn_row := HBoxContainer.new()
	spawn_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var spawn_lbl := Label.new()
	spawn_lbl.text = "零號病人起點"
	spawn_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	spawn_row.add_child(spawn_lbl)
	_spawn_option = OptionButton.new()
	_spawn_option.add_item("中央醫院", SimConfigNode.SpawnMode.HOSPITAL)
	_spawn_option.add_item("隨機地點", SimConfigNode.SpawnMode.RANDOM)
	_spawn_option.add_item("公車總站", SimConfigNode.SpawnMode.TRANSIT_HUB)
	_spawn_option.focus_mode = Control.FOCUS_NONE
	_spawn_option.item_selected.connect(_on_spawn_mode_selected)
	spawn_row.add_child(_spawn_option)
	_controls_box.add_child(spawn_row)

	var armed_pair := _add_slider_row("武裝比例", 0.0, 0.5, 0.01, _on_armed_changed)
	_armed_slider = armed_pair[0] as HSlider
	_armed_value = armed_pair[1] as Label

	_add_section_header("【即時動態參數】")

	var ic_pair := _add_slider_row("感染機率", 0.0, 1.0, 0.01, _on_infection_chance_changed)
	_infect_chance_slider = ic_pair[0] as HSlider
	_infect_chance_value = ic_pair[1] as Label

	var noise_pair := _add_slider_row("噪音倍率", 0.1, 5.0, 0.1, _on_noise_changed)
	_noise_slider = noise_pair[0] as HSlider
	_noise_value = noise_pair[1] as Label

	var acc_pair := _add_slider_row("武器命中率", 0.1, 5.0, 0.1, _on_accuracy_changed)
	_accuracy_slider = acc_pair[0] as HSlider
	_accuracy_value = acc_pair[1] as Label

	var zspd_pair := _add_slider_row("殭屍速度", 0.1, 5.0, 0.1, _on_zspeed_changed)
	_zspeed_slider = zspd_pair[0] as HSlider
	_zspeed_value = zspd_pair[1] as Label

	var evo_pair := _add_slider_row("進化速度", 0.1, 5.0, 0.1, _on_evo_changed)
	_evo_slider = evo_pair[0] as HSlider
	_evo_value = evo_pair[1] as Label

	_sound_waves_check = CheckBox.new()
	_sound_waves_check.text = "顯示音波"
	_sound_waves_check.focus_mode = Control.FOCUS_NONE
	_sound_waves_check.toggled.connect(_on_show_sound_waves_toggled)
	_controls_box.add_child(_sound_waves_check)

	_infinite_ammo_check = CheckBox.new()
	_infinite_ammo_check.text = "無限彈藥"
	_infinite_ammo_check.focus_mode = Control.FOCUS_NONE
	_infinite_ammo_check.toggled.connect(_on_infinite_ammo_toggled)
	_controls_box.add_child(_infinite_ammo_check)

	var btn_row := HBoxContainer.new()
	btn_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	btn_row.add_theme_constant_override("separation", 6)
	_controls_box.add_child(btn_row)

	var apply_btn := Button.new()
	apply_btn.text = "套用並重開"
	apply_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	apply_btn.focus_mode = Control.FOCUS_NONE
	apply_btn.pressed.connect(_on_apply_reset_pressed)
	btn_row.add_child(apply_btn)

	var defaults_btn := Button.new()
	defaults_btn.text = "恢復預設"
	defaults_btn.focus_mode = Control.FOCUS_NONE
	defaults_btn.pressed.connect(_on_restore_defaults_pressed)
	btn_row.add_child(defaults_btn)

	sync_from_config()


## Collapses or expands the parameter drawer body.
func set_collapsed(collapsed: bool) -> void:
	_collapsed = collapsed
	if _body_scroll != null:
		_body_scroll.visible = not collapsed
	reset_size()


## Returns whether the parameter drawer body is currently collapsed.
func is_collapsed() -> bool:
	return _collapsed


## Refreshes all slider, option, and toggle widgets from the active SimConfig autoload.
func sync_from_config() -> void:
	var cfg := _get_sim_config()
	if cfg == null:
		return
	_is_syncing = true
	_pop_slider.value = float(cfg.initial_population)
	_pop_value.text = "%d" % cfg.initial_population

	_inf_slider.value = float(cfg.initial_infected)
	_inf_value.text = "%d" % cfg.initial_infected

	_spawn_option.select(_spawn_option.get_item_index(cfg.patient_zero_spawn))

	_armed_slider.value = cfg.armed_ratio
	_armed_value.text = "%d%%" % roundi(cfg.armed_ratio * 100.0)

	_infect_chance_slider.value = cfg.infection_chance
	_infect_chance_value.text = "%d%%" % roundi(cfg.infection_chance * 100.0)

	_noise_slider.value = cfg.noise_multiplier
	_noise_value.text = "%.1fx" % cfg.noise_multiplier

	_accuracy_slider.value = cfg.weapon_accuracy_multiplier
	_accuracy_value.text = "%.1fx" % cfg.weapon_accuracy_multiplier

	_zspeed_slider.value = cfg.zombie_speed_multiplier
	_zspeed_value.text = "%.1fx" % cfg.zombie_speed_multiplier

	_evo_slider.value = cfg.evolution_rate
	_evo_value.text = "%.1fx" % cfg.evolution_rate

	_sound_waves_check.button_pressed = cfg.show_sound_waves
	_infinite_ammo_check.button_pressed = cfg.infinite_ammo
	_is_syncing = false


func _add_section_header(title: String) -> void:
	var lbl := Label.new()
	lbl.text = title
	lbl.modulate = Color(0.75, 0.86, 1.0, 1.0)
	_controls_box.add_child(lbl)


func _add_slider_row(
	label_text: String,
	min_val: float,
	max_val: float,
	step_val: float,
	callback: Callable
) -> Array:
	var wrapper := VBoxContainer.new()
	wrapper.mouse_filter = Control.MOUSE_FILTER_IGNORE
	wrapper.add_theme_constant_override("separation", 2)

	var top := HBoxContainer.new()
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var lbl := Label.new()
	lbl.text = label_text
	lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(lbl)

	var val_lbl := Label.new()
	val_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	top.add_child(val_lbl)
	wrapper.add_child(top)

	var slider := HSlider.new()
	slider.min_value = min_val
	slider.max_value = max_val
	slider.step = step_val
	slider.focus_mode = Control.FOCUS_NONE
	slider.value_changed.connect(callback)
	wrapper.add_child(slider)

	_controls_box.add_child(wrapper)
	return [slider, val_lbl]


func _on_toggle_pressed() -> void:
	set_collapsed(not _collapsed)


func _on_pop_changed(val: float) -> void:
	var rounded: int = roundi(val)
	_pop_value.text = "%d" % rounded
	if _is_syncing:
		return
	var cfg := _get_sim_config()
	if cfg != null:
		cfg.initial_population = rounded


func _on_inf_changed(val: float) -> void:
	var rounded: int = roundi(val)
	_inf_value.text = "%d" % rounded
	if _is_syncing:
		return
	var cfg := _get_sim_config()
	if cfg != null:
		cfg.initial_infected = rounded


func _on_spawn_mode_selected(index: int) -> void:
	if _is_syncing:
		return
	var cfg := _get_sim_config()
	if cfg != null:
		cfg.patient_zero_spawn = _spawn_option.get_item_id(index)


func _on_armed_changed(val: float) -> void:
	_armed_value.text = "%d%%" % roundi(val * 100.0)
	if _is_syncing:
		return
	var cfg := _get_sim_config()
	if cfg != null:
		cfg.armed_ratio = val


func _on_infection_chance_changed(val: float) -> void:
	_infect_chance_value.text = "%d%%" % roundi(val * 100.0)
	if _is_syncing:
		return
	var cfg := _get_sim_config()
	if cfg != null:
		cfg.infection_chance = val


func _on_noise_changed(val: float) -> void:
	_noise_value.text = "%.1fx" % val
	if _is_syncing:
		return
	var cfg := _get_sim_config()
	if cfg != null:
		cfg.noise_multiplier = val


func _on_accuracy_changed(val: float) -> void:
	_accuracy_value.text = "%.1fx" % val
	if _is_syncing:
		return
	var cfg := _get_sim_config()
	if cfg != null:
		cfg.weapon_accuracy_multiplier = val


func _on_zspeed_changed(val: float) -> void:
	_zspeed_value.text = "%.1fx" % val
	if _is_syncing:
		return
	var cfg := _get_sim_config()
	if cfg != null:
		cfg.zombie_speed_multiplier = val


func _on_evo_changed(val: float) -> void:
	_evo_value.text = "%.1fx" % val
	if _is_syncing:
		return
	var cfg := _get_sim_config()
	if cfg != null:
		cfg.evolution_rate = val


func _on_show_sound_waves_toggled(pressed: bool) -> void:
	if _is_syncing:
		return
	var cfg := _get_sim_config()
	if cfg != null:
		cfg.show_sound_waves = pressed


func _on_infinite_ammo_toggled(pressed: bool) -> void:
	if _is_syncing:
		return
	var cfg := _get_sim_config()
	if cfg != null:
		cfg.infinite_ammo = pressed


func _on_apply_reset_pressed() -> void:
	var cfg := _get_sim_config()
	if cfg != null:
		cfg.sanitize()
		sync_from_config()
	var bus := _get_sim_events()
	if bus != null:
		bus.simulation_reset_requested.emit()


func _on_restore_defaults_pressed() -> void:
	var cfg := _get_sim_config()
	if cfg != null:
		cfg.reset_to_defaults()
		sync_from_config()
		var bus := _get_sim_events()
		if bus != null:
			bus.speed_changed.emit(cfg.sim_speed)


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
