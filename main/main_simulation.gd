class_name MainSimulation
extends Node2D

## Main simulation scene controller assembling world, sound, agents, AI, timeline, camera, and UI.

const PICK_RADIUS_SCREEN_PX: float = 14.0
const MIN_PICK_RADIUS_PX: float = 8.0
const CHART_SAMPLE_INTERVAL_HOURS: int = 4
## Stands for nowhere at all: where a click beyond the edge of the town lands.
const OFF_MAP := Vector2(-100000.0, -100000.0)

var town_map: TownMap = null
var spatial_grid: SpatialGrid = null
var sound_manager: SoundManager = null
var sound_wave_renderer: SoundWaveRenderer = null
var ai_scheduler: AIScheduler = null
var supply_manager: SupplyManager = null
var god_powers: GodPowers = null
var god_toolbar: GodToolbar = null
var god_cursor: GodCursor = null
var clock: SimulationClock = null
var day_night_cycle: DayNightCycle = null
var evolution_manager: EvolutionManager = null
var camera: ObserverCamera = null
var debug_overlay: DebugOverlay = null
var agents: Array[Agent] = []
var chart: PopulationChart = null
var hud: TopBarHUD = null
var param_drawer: ParamDrawer = null
var inspector_and_log: InspectorAndLog = null
var dead_count: int = 0
var town_life: TownLife = null
## Which floor of the town is on screen; 0 is the ground.
var view_floor: int = 0

var _agents_container: Node2D = null
var _ui_layer: CanvasLayer = null
var _ui_root: Control = null
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _next_agent_id: int = 1
var _tileset_texture: Texture2D = null
var _built: bool = false
var _signals_connected: bool = false


## Opened as the game itself it waits for the start button; inside another scene it runs at once.
var opens_with_start_screen: bool = false
var start_screen: StartScreen = null
var _played_map: int = 0


func _init() -> void:
	_build_subtree()


func _ready() -> void:
	_connect_signals()
	opens_with_start_screen = opens_with_start_screen or get_parent() == get_tree().root
	if opens_with_start_screen:
		_open_start_screen()
	else:
		start_new_simulation()


func _exit_tree() -> void:
	_disconnect_signals()


func _process(delta: float) -> void:
	if start_screen.visible:
		return
	step_frame(minf(delta, 0.1))
	_update_god_cursor()


func _unhandled_input(event: InputEvent) -> void:
	if start_screen.visible:
		return
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed:
			if god_toolbar.selected == GodPowers.Power.OBSERVE:
				observe_at(get_global_mouse_position())
			else:
				cast_at(get_global_mouse_position())
			_mark_input_handled()
	elif event is InputEventKey and event.is_pressed() and not event.is_echo():
		var keycode: Key = (event as InputEventKey).keycode
		if keycode == KEY_E or keycode == KEY_Q:
			set_view_floor(view_floor + (1 if keycode == KEY_E else -1))
			_mark_input_handled()
		elif keycode >= KEY_1 and keycode <= KEY_9:
			god_toolbar.select(keycode - KEY_1)
			_mark_input_handled()
		elif keycode == KEY_ESCAPE:
			god_toolbar.select(GodPowers.Power.OBSERVE)
			_mark_input_handled()


## Shows one floor of the whole town. Choosing by hand lets go of whoever the camera was following.
func set_view_floor(floor_index: int, by_player: bool = true) -> void:
	var wanted: int = clampi(floor_index, 0, UpperFloors.MAX_FLOORS - 1)
	if wanted == view_floor:
		return
	view_floor = wanted
	if by_player:
		camera.clear_follow()
	town_map.show_floor(wanted)
	supply_manager.refresh_view()
	sound_wave_renderer.view_floor = wanted
	debug_overlay.view_floor = wanted
	hud.floor_buttons.show_floor(wanted)
	for agent: Agent in agents:
		if is_instance_valid(agent) and agent.visual != null:
			town_map.apply_view(agent.visual, agent.floor_index, agent.position)


## Looks at whoever is there, or failing that at the building around that spot.
func observe_at(world_pos: Vector2) -> void:
	var agent: Agent = pick_agent_at_world_pos(world_pos)
	var bus := _get_sim_events()
	if bus != null:
		bus.agent_selected.emit(agent)
	if agent != null:
		return
	for building: BuildingZone in town_map.buildings:
		if building.world_rect.has_point(world_pos):
			inspector_and_log.inspect_building(building)
			return


## Uses the selected god power at world_pos; works whether or not the simulation is paused.
func cast_at(world_pos: Vector2) -> void:
	var power: int = god_toolbar.selected
	if power == GodPowers.Power.OBSERVE:
		return
	var time_text: String = clock.get_formatted_time()
	var result: Dictionary = god_powers.cast(power, spot_in_view(world_pos), get_pick_radius(), _get_sim_config(), time_text, _rng)
	_remove_dead(ai_scheduler.collect_dead(spatial_grid))
	if not String(result["text"]).is_empty():
		inspector_and_log.upsert_log(result["log_key"], "[%s] %s" % [time_text, result["text"]])
	_update_hud(get_population_counts(), DayNightCycle.is_night_hour(clock.current_hour))


## Where a click at world_pos lands on the floor being looked at: upstairs where that floor is there,
## otherwise in the street, and nowhere at all off the edge of the town.
func spot_in_view(world_pos: Vector2) -> Vector2:
	var town_size := Vector2(TownMap.MAP_WIDTH_TILES * TownMap.TILE_SIZE, TownMap.STREET_HEIGHT_PX)
	if not Rect2(Vector2.ZERO, town_size).has_point(world_pos):
		return OFF_MAP
	return town_map.place_at(world_pos, view_floor)


## What the selected power would act on at world_pos, placed where it is drawn.
func cursor_target(world_pos: Vector2) -> Dictionary:
	var spot: Vector2 = spot_in_view(world_pos)
	var target: Dictionary = god_powers.resolve_target(god_toolbar.selected, spot, get_pick_radius(), _get_sim_config())
	target["pos"] = world_pos if spot == OFF_MAP else town_map.street_pos(target["pos"])
	return target


## World-space click tolerance: a fixed size on screen, never tighter than half a sprite.
func get_pick_radius() -> float:
	return maxf(MIN_PICK_RADIUS_PX, PICK_RADIUS_SCREEN_PX / maxf(camera.zoom.x, 0.001))


func _update_god_cursor() -> void:
	var power: int = god_toolbar.selected
	var vp := get_viewport()
	if power == GodPowers.Power.OBSERVE or vp == null or vp.gui_get_hovered_control() != null:
		god_cursor.hide_target()
		return
	god_cursor.show_target(power, cursor_target(get_global_mouse_position()))


func _mark_input_handled() -> void:
	var vp := get_viewport()
	if vp != null:
		vp.set_input_as_handled()


func _spawn_survivor(world_pos: Vector2, role: int) -> Agent:
	var agent := _spawn_single_agent(_next_agent_id, role, world_pos, _get_sim_events())
	_next_agent_id += 1
	_register_indoor_spawn(agent, null)
	return agent


## Everyone still on the field: the living, the turning, and the dead who walk.
func _count_population() -> int:
	var counts: Dictionary = get_population_counts()
	return int(counts["humans"]) + int(counts["zombies"]) + int(counts["converting"])


func _remove_dead(dead_agents: Array[Agent]) -> void:
	for dead_agent: Agent in dead_agents:
		dead_count += 1
		agents.erase(dead_agent)
		if is_instance_valid(dead_agent):
			town_life.forget(dead_agent)
			if camera.followed_agent == dead_agent:
				camera.clear_follow()
			if debug_overlay.selected_agent == dead_agent:
				debug_overlay.selected_agent = null
			if dead_agent.get_parent() == _agents_container:
				_agents_container.remove_child(dead_agent)
			dead_agent.queue_free()
	inspector_and_log.refresh_inspected_agent()


func _update_hud(counts: Dictionary, is_night: bool) -> void:
	hud.update_status(
		clock.get_formatted_time(),
		is_night,
		int(counts["humans"]),
		int(counts["armed"]),
		int(counts["zombies"]),
		dead_count,
		_food_days(int(counts["humans"]))
	)


## Everything stored and carried, shared among the living.
func _food_days(humans: int) -> float:
	return town_life.total_food(agents) / float(humans) if humans > 0 else -1.0


func _build_subtree() -> void:
	if _built:
		return
	_built = true

	spatial_grid = SpatialGrid.new(64.0)
	ai_scheduler = AIScheduler.new()
	clock = SimulationClock.new()
	evolution_manager = EvolutionManager.new()

	town_map = TownMap.new()
	town_map.name = "TownMap"
	town_map.z_index = 0
	add_child(town_map)

	town_life = TownLife.new()
	town_life.logged.connect(_on_life_logged)
	town_life.shot_fired.connect(_on_raid_shot)

	sound_manager = SoundManager.new()
	sound_manager.name = "SoundManager"
	sound_manager.town = town_map
	add_child(sound_manager)

	sound_wave_renderer = SoundWaveRenderer.new()
	sound_wave_renderer.name = "SoundWaveRenderer"
	sound_wave_renderer.z_index = 5
	sound_wave_renderer.sound_manager = sound_manager
	add_child(sound_wave_renderer)

	supply_manager = SupplyManager.new()
	supply_manager.name = "SupplyManager"
	supply_manager.z_index = 3
	supply_manager.town = town_map
	add_child(supply_manager)

	god_cursor = GodCursor.new()
	god_cursor.name = "GodCursor"
	god_cursor.z_index = 15
	add_child(god_cursor)

	_agents_container = Node2D.new()
	_agents_container.name = "AgentsContainer"
	_agents_container.z_index = 10
	add_child(_agents_container)

	debug_overlay = DebugOverlay.new()
	debug_overlay.name = "DebugOverlay"
	debug_overlay.town_map = town_map
	add_child(debug_overlay)

	day_night_cycle = DayNightCycle.new()
	day_night_cycle.name = "DayNightCycle"
	add_child(day_night_cycle)

	var map_bounds := Rect2(
		0.0,
		0.0,
		float(TownMap.MAP_WIDTH_TILES * TownMap.TILE_SIZE),
		float(TownMap.MAP_HEIGHT_TILES * TownMap.TILE_SIZE)
	)
	camera = ObserverCamera.new()
	camera.name = "ObserverCamera"
	camera.world_bounds = map_bounds
	camera.position = map_bounds.size * 0.5
	camera.set_zoom_level(0.34)
	add_child(camera)

	_ui_layer = CanvasLayer.new()
	_ui_layer.name = "UILayer"
	_ui_layer.layer = 1
	add_child(_ui_layer)

	_ui_root = Control.new()
	_ui_root.name = "UIRoot"
	_ui_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_ui_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ui_root.theme = UIThemeBuilder.build_dark_theme()
	_ui_layer.add_child(_ui_root)

	hud = TopBarHUD.new()
	hud.name = "TopBarHUD"
	hud.set_anchors_preset(Control.PRESET_TOP_WIDE)
	hud.offset_left = 8.0
	hud.offset_top = 8.0
	hud.offset_right = -8.0
	hud.offset_bottom = 50.0
	_ui_root.add_child(hud)
	hud.floor_buttons.floor_chosen.connect(set_view_floor)

	param_drawer = ParamDrawer.new()
	param_drawer.name = "ParamDrawer"
	param_drawer.set_anchors_preset(Control.PRESET_TOP_LEFT)
	param_drawer.offset_left = 8.0
	param_drawer.offset_top = 56.0
	_ui_root.add_child(param_drawer)

	var right_sidebar := VBoxContainer.new()
	right_sidebar.name = "RightSidebar"
	right_sidebar.anchor_left = 1.0
	right_sidebar.anchor_top = 0.0
	right_sidebar.anchor_right = 1.0
	right_sidebar.anchor_bottom = 1.0
	right_sidebar.offset_left = -278.0
	right_sidebar.offset_top = 56.0
	right_sidebar.offset_right = -8.0
	right_sidebar.offset_bottom = -8.0
	right_sidebar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	right_sidebar.add_theme_constant_override("separation", 8)
	_ui_root.add_child(right_sidebar)

	chart = PopulationChart.new()
	chart.name = "PopulationChart"
	right_sidebar.add_child(chart)

	inspector_and_log = InspectorAndLog.new()
	inspector_and_log.name = "InspectorAndLog"
	inspector_and_log.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right_sidebar.add_child(inspector_and_log)
	inspector_and_log.life = town_life
	inspector_and_log.agents = agents

	god_toolbar = GodToolbar.new()
	god_toolbar.name = "GodToolbar"
	god_toolbar.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	god_toolbar.grow_horizontal = Control.GROW_DIRECTION_BOTH
	god_toolbar.grow_vertical = Control.GROW_DIRECTION_BEGIN
	god_toolbar.offset_top = -8.0
	god_toolbar.offset_bottom = -8.0
	_ui_root.add_child(god_toolbar)

	# The outcome banner hangs below the top bar, over the side panels; keep its close button reachable.
	_ui_root.move_child(hud, -1)

	start_screen = StartScreen.new()
	start_screen.name = "StartScreen"
	start_screen.start_requested.connect(_on_start_requested)
	start_screen.hide()
	_ui_root.add_child(start_screen)

	god_powers = GodPowers.new()
	god_powers.setup(town_map, spatial_grid, sound_manager, supply_manager, _spawn_survivor, _count_population)
	town_map.door_repaired.connect(god_powers.push_off_door_tile)


## Everything else on screen steps aside until the start button is pressed.
func _open_start_screen() -> void:
	for control: Control in _ui_root.get_children():
		control.hide()
	god_cursor.hide_target()
	start_screen.open(_played_map)


func _on_start_requested(map_number: int) -> void:
	var cfg := _get_sim_config()
	if cfg != null:
		cfg.map_seed = map_number
	_played_map = map_number
	for control: Control in _ui_root.get_children():
		control.show()
	start_screen.hide()
	start_new_simulation()
	inspector_and_log.append_log("[%s] 地圖編號 %d" % [clock.get_formatted_time(), map_number])


## Resets all subsystems, regenerates the town, and spawns a fresh population from SimConfig.
func start_new_simulation() -> void:
	var cfg := _get_sim_config()
	if cfg != null:
		cfg.sanitize()
	var seed_val: int = cfg.map_seed if cfg != null else SimConfigNode.DEFAULT_MAP_SEED
	_rng.seed = seed_val

	_clear_all_agents()
	spatial_grid.clear()
	ai_scheduler.clear()
	sound_manager.clear()
	supply_manager.clear()
	god_powers.reset()
	god_toolbar.select(GodPowers.Power.OBSERVE)
	god_cursor.hide_target()
	_next_agent_id = 1
	clock.reset()
	evolution_manager.reset()
	dead_count = 0

	chart.clear()
	inspector_and_log.clear_log()
	inspector_and_log.inspect_agent(null)
	hud.hide_outcome_banner()
	camera.clear_follow()
	set_view_floor(0, false)
	debug_overlay.selected_agent = null
	debug_overlay.set_upstairs({})

	if _tileset_texture == null:
		_tileset_texture = PixelArtGenerator.create_town_tileset_texture()
	town_map.generate_town(seed_val, _tileset_texture)
	debug_overlay.town_map = town_map

	var map_bounds := Rect2(
		0.0,
		0.0,
		float(TownMap.MAP_WIDTH_TILES * TownMap.TILE_SIZE),
		float(TownMap.MAP_HEIGHT_TILES * TownMap.TILE_SIZE)
	)
	camera.world_bounds = map_bounds

	_spawn_initial_population(cfg)
	town_life.setup(town_map, _rng)
	_assign_homes()

	var is_night: bool = DayNightCycle.is_night_hour(clock.current_hour)
	debug_overlay.is_night = is_night
	day_night_cycle.update_for_time(clock.current_hour, 0.0)
	if cfg != null:
		sound_wave_renderer.enabled = cfg.show_sound_waves
		debug_overlay.show_overlay = cfg.show_debug_overlay
	if param_drawer != null:
		param_drawer.sync_from_config()

	var origin_name := "隨機街區"
	if cfg == null or cfg.patient_zero_spawn == SimConfigNode.SpawnMode.HOSPITAL:
		origin_name = "中央醫院"
	elif cfg.patient_zero_spawn == SimConfigNode.SpawnMode.TRANSIT_HUB:
		origin_name = "公車總站"
	inspector_and_log.append_log("[Day 1 02:00] 對外道路全部中斷，不再有物資送進小鎮")
	if cfg != null and cfg.initial_infected > 0:
		inspector_and_log.append_log("[Day 1 02:00] 爆發開始：%s出現零號病人！" % origin_name)
	var counts: Dictionary = get_population_counts()
	chart.record_sample(clock.get_day_float(), int(counts["humans"]), int(counts["zombies"]))
	hud.update_status(
		clock.get_formatted_time(),
		is_night,
		int(counts["humans"]),
		int(counts["armed"]),
		int(counts["zombies"]),
		dead_count,
		_food_days(int(counts["humans"]))
	)


## Advances simulation clock, sound decay, AI scheduling, agent animations, and UI by real_delta seconds.
func step_frame(real_delta: float) -> void:
	var cfg := _get_sim_config()
	var sim_speed: float = cfg.sim_speed if cfg != null else 1.0
	if cfg != null:
		sound_wave_renderer.enabled = cfg.show_sound_waves
		debug_overlay.show_overlay = cfg.show_debug_overlay

	var bus := _get_sim_events()
	var sim_hours_delta: float = clock.advance(real_delta, sim_speed, bus)
	var is_night: bool = DayNightCycle.is_night_hour(clock.current_hour)

	if sim_hours_delta > 0.0:
		var sim_seconds_delta: float = maxf(real_delta, 0.0) * maxf(sim_speed, 0.0)
		sound_manager.tick(sim_seconds_delta)
		debug_overlay.is_night = is_night
		day_night_cycle.update_for_time(clock.current_hour, clock.accum_hours)

		var day_float: float = clock.get_day_float()
		town_life.tick(agents, day_float, sim_hours_delta, _rng)
		var ctx: Dictionary = {
			"town": town_map,
			"grid": spatial_grid,
			"sound": sound_manager,
			"config": cfg,
			"is_night": is_night,
			"rng": _rng,
			"active_mutation": evolution_manager.pick_mutation_for_new_zombie(_rng),
			"long_term_scale": evolution_manager.long_term_scale,
			"supplies": supply_manager,
			"life": town_life,
			"day_float": day_float,
			"hour": clock.current_hour,
		}
		_remove_dead(ai_scheduler.step_simulation(sim_seconds_delta, sim_hours_delta, ctx))

	# The view goes up and down stairs with whoever is being followed.
	if camera.followed_agent != null and is_instance_valid(camera.followed_agent):
		var followed := camera.followed_agent as Agent
		if followed != null:
			set_view_floor(followed.floor_index, false)

	var is_sim_running: bool = sim_speed > 0.0
	_update_agent_visuals(real_delta, is_sim_running)

	var counts: Dictionary = get_population_counts()
	if int(counts["zombies"]) > 0 and clock.note_outbreak():
		inspector_and_log.append_log("[%s] 爆發：第一隻殭屍出現在%s附近" % [clock.get_formatted_time(), _first_zombie_place()])
	var outcome: StringName = clock.check_end_condition(
		int(counts["humans"]),
		int(counts["zombies"]),
		int(counts["converting"]) + int(counts["infected"]),
		bus
	)
	if outcome != &"":
		var summary := ""
		if outcome == &"zombies_win":
			summary = "第 %d 天全鎮淪陷！所有人類皆已陣亡或轉化（累積死亡 %d）" % [clock.current_day, dead_count]
		elif outcome == &"town_dead":
			summary = "第 %d 天，小鎮裡已經沒有人了（累積死亡 %d）" % [clock.current_day, dead_count]
			evolution_manager.reset()
		else:
			evolution_manager.reset()
			summary = "第 %d 天疫情肅清！剩餘 %d 名倖存者守住城鎮（累積死亡 %d）" % [clock.current_day, int(counts["humans"]), dead_count]
		if god_powers.intervention_count == 0:
			summary += " 你從未出手"
		else:
			summary += " 你出手 %d 次" % god_powers.intervention_count
		hud.show_outcome_banner(summary)
		inspector_and_log.append_log("[%s] %s" % [clock.get_formatted_time(), summary])

	_update_hud(counts, is_night)
	inspector_and_log.refresh_inspected_agent()


func _first_zombie_place() -> String:
	for agent: Agent in agents:
		if is_instance_valid(agent) and agent.stats.role == AgentStats.Role.ZOMBIE and agent.stats.hp > 0.0:
			return town_map.nearest_place_name(agent.street_pos())
	return ""


## Returns live counts: humans, armed, zombies, dead, converting, and infected (bitten but still on their feet).
func get_population_counts() -> Dictionary:
	var humans: int = 0
	var armed: int = 0
	var zombies: int = 0
	var converting: int = 0
	var infected: int = 0

	for agent: Agent in agents:
		if not is_instance_valid(agent) or agent.is_queued_for_deletion() or agent.stats == null:
			continue
		if agent.stats.role == AgentStats.Role.ZOMBIE:
			if agent.stats.hp > 0.0:
				zombies += 1
		elif agent.stats.is_converting:
			converting += 1
		elif agent.stats.hp > 0.0:
			humans += 1
			if agent.stats.is_infected:
				infected += 1
			if agent.stats.role == AgentStats.Role.ARMED:
				armed += 1

	return {
		"humans": humans,
		"armed": armed,
		"zombies": zombies,
		"dead": dead_count,
		"converting": converting,
		"infected": infected,
	}


## Returns the nearest living/converting Agent within click pick radius of world_pos, or null.
func pick_agent_at_world_pos(world_pos: Vector2) -> Agent:
	if spatial_grid == null:
		return null
	var radius: float = get_pick_radius()
	var spot: Vector2 = spot_in_view(world_pos)
	var candidates: Array[Node2D] = spatial_grid.query_radius(spot, radius, -1)
	var best: Agent = null
	var best_dist_sq: float = radius * radius
	for node: Node2D in candidates:
		if node == null or not is_instance_valid(node) or node.is_queued_for_deletion() or not (node is Agent):
			continue
		var a := node as Agent
		if a.stats == null or (a.stats.hp <= 0.0 and not a.stats.is_converting):
			continue
		if not town_map.is_seen(a.floor_index, a.position):
			continue
		var d_sq: float = a.position.distance_squared_to(spot)
		if d_sq <= best_dist_sq:
			best_dist_sq = d_sq
			best = a
	return best


func _clear_all_agents() -> void:
	for agent: Agent in agents:
		if is_instance_valid(agent):
			if agent.current_building != null and is_instance_valid(agent.current_building) and agent.current_building is BuildingZone:
				(agent.current_building as BuildingZone).leave(agent)
			agent.current_building = null
			if agent.get_parent() == _agents_container:
				_agents_container.remove_child(agent)
			agent.queue_free()
	agents.clear()


func _spawn_initial_population(cfg: SimConfigNode) -> void:
	var total_pop: int = cfg.initial_population if cfg != null else SimConfigNode.DEFAULT_INITIAL_POPULATION
	var infected_count: int = mini(cfg.initial_infected if cfg != null else SimConfigNode.DEFAULT_INITIAL_INFECTED, total_pop)
	var spawn_mode: int = cfg.patient_zero_spawn if cfg != null else SimConfigNode.DEFAULT_PATIENT_ZERO_SPAWN
	var armed_ratio: float = cfg.armed_ratio if cfg != null else SimConfigNode.DEFAULT_ARMED_RATIO

	var survivor_count: int = maxi(0, total_pop - infected_count)
	var armed_count: int = clampi(roundi(float(survivor_count) * armed_ratio), 0, survivor_count)
	var civilian_count: int = survivor_count - armed_count

	var hospitals := town_map.get_buildings_by_type(BuildingZone.BuildingType.HOSPITAL)
	var hubs := town_map.get_buildings_by_type(BuildingZone.BuildingType.TRANSIT_HUB)
	var markets := town_map.get_buildings_by_type(BuildingZone.BuildingType.SUPERMARKET)
	var farms := town_map.get_buildings_by_type(BuildingZone.BuildingType.FARM)
	var strongholds := town_map.get_buildings_by_type(BuildingZone.BuildingType.ARMORY)
	strongholds.append_array(town_map.get_buildings_by_type(BuildingZone.BuildingType.PRISON))

	# Houses east of the river are the rural district around the farm.
	var city_houses: Array[BuildingZone] = []
	var rural_houses: Array[BuildingZone] = []
	for house: BuildingZone in town_map.get_buildings_by_type(BuildingZone.BuildingType.HOUSE):
		if house.tile_rect.position.x > TownMap.BRIDGE_X_END:
			rural_houses.append(house)
		else:
			city_houses.append(house)

	var bus := _get_sim_events()
	var outbreak: Array[BuildingZone] = []
	if spawn_mode == SimConfigNode.SpawnMode.HOSPITAL:
		outbreak = hospitals
	elif spawn_mode == SimConfigNode.SpawnMode.TRANSIT_HUB:
		outbreak = hubs

	for i: int in range(infected_count):
		var spawn_pos: Vector2
		if not outbreak.is_empty():
			spawn_pos = outbreak[i % outbreak.size()].random_interior_world_pos(_rng, TownMap.TILE_SIZE)
		else:
			spawn_pos = town_map.random_road_or_open_pos(_rng)
		_spawn_single_agent(_next_agent_id, AgentStats.Role.ZOMBIE, spawn_pos, bus)
		_next_agent_id += 1

	for i: int in range(armed_count):
		var spawn_pos: Vector2
		var spawn_building: BuildingZone = null
		var roll: float = _rng.randf()
		if roll < 0.60 and not strongholds.is_empty():
			var base: BuildingZone = strongholds[i % strongholds.size()]
			if _rng.randf() < 0.6:
				spawn_building = base
				spawn_pos = base.random_interior_world_pos(_rng, TownMap.TILE_SIZE)
			else:
				spawn_pos = _street_pos_outside(base)
		elif roll < 0.80 and not (hubs.is_empty() or markets.is_empty()):
			spawn_pos = _street_pos_outside(hubs[0] if _rng.randf() < 0.5 else markets[0])
		else:
			spawn_pos = town_map.random_road_or_open_pos(_rng)
		var armed_agent := _spawn_single_agent(_next_agent_id, AgentStats.Role.ARMED, spawn_pos, bus)
		_register_indoor_spawn(armed_agent, spawn_building)
		_next_agent_id += 1

	# Cumulative shares of the civilian population; the remainder starts outdoors.
	var shares: Array = [
		[0.18, hospitals],
		[0.28, hubs],
		[0.40, markets],
		[0.46, farms],
		[0.52, rural_houses],
		[0.82, city_houses],
	]
	for i: int in range(civilian_count):
		var roll: float = _rng.randf()
		var spawn_building: BuildingZone = null
		for share: Array in shares:
			var candidates: Array[BuildingZone] = share[1]
			if roll < float(share[0]) and not candidates.is_empty():
				spawn_building = candidates[_rng.randi_range(0, candidates.size() - 1)]
				break
		var spawn_pos: Vector2 = (
			spawn_building.random_interior_world_pos(_rng, TownMap.TILE_SIZE)
			if spawn_building != null
			else town_map.random_road_or_open_pos(_rng)
		)
		var civ_agent := _spawn_single_agent(_next_agent_id, AgentStats.Role.CIVILIAN, spawn_pos, bus)
		_register_indoor_spawn(civ_agent, spawn_building)
		_next_agent_id += 1


## Whoever starts indoors lives there; everyone else takes the nearest building with a free bed.
func _assign_homes() -> void:
	for agent: Agent in agents:
		if agent.stats.role != AgentStats.Role.ZOMBIE and agent.current_building != null:
			town_life.settle(agent, agent.current_building as BuildingZone)
	for agent: Agent in agents:
		if agent.stats.role != AgentStats.Role.ZOMBIE and agent.home == null:
			var building: BuildingZone = town_life.nearest_with_space(agent.street_pos())
			if building != null:
				town_life.settle(agent, building)


## A walkable spot on the street just outside a building's door.
func _street_pos_outside(building: BuildingZone) -> Vector2:
	var door_front: Vector2 = building.get_outside_door_world_pos(TownMap.TILE_SIZE)
	var along_wall := Vector2(building.door_outward).orthogonal()
	var spot: Vector2 = door_front + along_wall * _rng.randf_range(-24.0, 24.0)
	return town_map.nav_grid.clamp_to_walkable(spot, door_front, false)


func _register_indoor_spawn(agent: Agent, building_hint: BuildingZone) -> void:
	if agent == null or agent.stats == null or agent.stats.role == AgentStats.Role.ZOMBIE:
		return
	var building: BuildingZone = building_hint
	if building == null and town_map != null:
		for b: BuildingZone in town_map.buildings:
			if b != null and b.contains(agent.position):
				building = b
				break
	if building != null and building.contains(agent.position) and building.enter(agent, agent.floor_index > 0):
		agent.current_building = building
		agent.stats.state_name = &"SHELTERED"


func _spawn_single_agent(agent_id: int, role: int, world_pos: Vector2, bus: SimEventsBus) -> Agent:
	var agent := Agent.new()
	agent.setup(agent_id, role, _rng)
	town_map.put_agent(agent, world_pos)
	_agents_container.add_child(agent)
	agents.append(agent)
	spatial_grid.insert(agent, world_pos)
	ai_scheduler.register_agent(agent)
	if bus != null:
		bus.agent_spawned.emit(agent)
	return agent


func _update_agent_visuals(real_delta: float, is_sim_running: bool) -> void:
	var upstairs: Dictionary = {}
	for agent: Agent in agents:
		if not is_instance_valid(agent) or agent.is_queued_for_deletion():
			continue
		if agent.visual == null or agent.stats == null:
			continue
		# Upstairs rooms are never drawn where they are: everyone shows in their building.
		if agent.visual.position != -agent.floor_offset:
			agent.visual.position = -agent.floor_offset
		town_map.apply_view(agent.visual, agent.floor_index, agent.position)
		if agent.floor_index > 0:
			var home_of: BuildingZone = town_map.tall_building_at(agent.street_pos())
			if home_of != null:
				var counts: Vector2i = upstairs.get(home_of.building_name, Vector2i.ZERO)
				if agent.stats.role == AgentStats.Role.ZOMBIE:
					counts.y += 1
				else:
					counts.x += 1
				upstairs[home_of.building_name] = counts
		var is_moving: bool = false
		var facing_x: float = 0.0
		if is_sim_running and not agent.stats.is_converting and agent.stats.hp > 0.0:
			var stationary: bool = (
				agent.stats.state_name == &"SHELTERED"
				or agent.stats.state_name == &"BITE_INFECT"
				or agent.stats.state_name == &"ATTACK_DOOR"
				or (agent.stats.state_name == &"FIGHT" and agent.path_index >= agent.path.size())
			)
			if not stationary and agent.path_index < agent.path.size():
				is_moving = true
				facing_x = agent.path[agent.path_index].x - agent.position.x
		agent.visual.set_carrying(agent.stats.role != AgentStats.Role.ZOMBIE and agent.stats.carried_food >= 1.0)
		# Only raids and their defenders ever need the mark, so the rest skip the work.
		if agent.raid != null or agent.visual.is_raiding():
			agent.visual.set_raiding(agent.raid != null and agent.stats.role != AgentStats.Role.ZOMBIE
				and (agent.stats.state_name == &"RAID" or agent.stats.state_name == &"FIGHT"))
		agent.visual.update_animation(real_delta, is_moving, facing_x, agent.stats.is_converting)
	debug_overlay.set_upstairs(upstairs)


func _connect_signals() -> void:
	if _signals_connected:
		return
	var bus := _get_sim_events()
	if bus == null:
		return
	_signals_connected = true
	if not bus.hour_passed.is_connected(_on_hour_passed):
		bus.hour_passed.connect(_on_hour_passed)
	if not bus.day_passed.is_connected(_on_day_passed):
		bus.day_passed.connect(_on_day_passed)
	if not bus.building_breached.is_connected(_on_building_breached):
		bus.building_breached.connect(_on_building_breached)
	if not bus.agent_converted.is_connected(_on_agent_converted):
		bus.agent_converted.connect(_on_agent_converted)
	if not bus.evolution_triggered.is_connected(_on_evolution_triggered):
		bus.evolution_triggered.connect(_on_evolution_triggered)
	if not bus.simulation_reset_requested.is_connected(_on_simulation_reset_requested):
		bus.simulation_reset_requested.connect(_on_simulation_reset_requested)


func _disconnect_signals() -> void:
	if not _signals_connected:
		return
	_signals_connected = false
	var bus := _get_sim_events()
	if bus == null:
		return
	if bus.hour_passed.is_connected(_on_hour_passed):
		bus.hour_passed.disconnect(_on_hour_passed)
	if bus.day_passed.is_connected(_on_day_passed):
		bus.day_passed.disconnect(_on_day_passed)
	if bus.building_breached.is_connected(_on_building_breached):
		bus.building_breached.disconnect(_on_building_breached)
	if bus.agent_converted.is_connected(_on_agent_converted):
		bus.agent_converted.disconnect(_on_agent_converted)
	if bus.evolution_triggered.is_connected(_on_evolution_triggered):
		bus.evolution_triggered.disconnect(_on_evolution_triggered)
	if bus.simulation_reset_requested.is_connected(_on_simulation_reset_requested):
		bus.simulation_reset_requested.disconnect(_on_simulation_reset_requested)


func _on_hour_passed(day: int, hour: int) -> void:
	day_night_cycle.update_for_time(hour, clock.accum_hours)
	debug_overlay.is_night = DayNightCycle.is_night_hour(hour)
	if (day * 24 + hour) % CHART_SAMPLE_INTERVAL_HOURS == 0:
		var counts: Dictionary = get_population_counts()
		chart.record_sample(clock.get_day_float(), int(counts["humans"]), int(counts["zombies"]))


func _on_day_passed(day: int) -> void:
	var living_zombies: Array[Agent] = []
	for agent: Agent in agents:
		if not is_instance_valid(agent) or agent.is_queued_for_deletion() or agent.stats == null or agent.stats.hp <= 0.0:
			continue
		if agent.stats.role == AgentStats.Role.ZOMBIE:
			living_zombies.append(agent)
		elif not agent.stats.is_converting:
			agent.stats.days_survived += 1

	var cfg := _get_sim_config()
	var evo_rate: float = cfg.evolution_rate if cfg != null else 1.0
	var outbreak_age: int = clock.get_outbreak_age()
	if outbreak_age > 0:
		evolution_manager.on_day_passed(outbreak_age, evo_rate, living_zombies, _rng, _get_sim_events())

	if (day == 100 or day == 500 or day == 1000) and not clock.logged_milestones.has(day):
		clock.logged_milestones[day] = true
		var counts: Dictionary = get_population_counts()
		inspector_and_log.append_log("[Day %d] 里程碑達成！存活人類 %d | 殭屍 %d" % [day, int(counts["humans"]), int(counts["zombies"])])


func _on_building_breached(_building_id: int, building_name: String, cause: StringName) -> void:
	if cause == &"god":
		return
	inspector_and_log.append_log("[%s] %s 大門被殭屍攻破！" % [clock.get_formatted_time(), building_name])


func _on_evolution_triggered(tier: int, mutation_name: String, _description: String) -> void:
	inspector_and_log.append_log("[%s] 殭屍進化階段 %d：%s" % [clock.get_formatted_time(), tier, mutation_name])


## Keys repeat from day to day, so the day is added before lines are merged.
## Gunfire between survivors is heard like any other.
func _on_raid_shot(shooter: Agent, target: Agent) -> void:
	var cfg := _get_sim_config()
	sound_manager.emit_noise(shooter.position, &"gunshot", cfg.noise_multiplier if cfg != null else 1.0)
	if shooter.visual != null:
		shooter.visual.show_shot_tracer(target.position)


func _on_life_logged(key: String, text: String) -> void:
	var line: String = "[%s] %s" % [clock.get_formatted_time(), text]
	if key.is_empty():
		inspector_and_log.append_log(line)
	else:
		inspector_and_log.upsert_log("%s|%d" % [key, clock.current_day], line)


## The one who turned no longer lives anywhere.
func _on_agent_converted(agent: Node2D, _mutation: int) -> void:
	if agent in agents:
		town_life.forget(agent as Agent)


func _on_simulation_reset_requested() -> void:
	if opens_with_start_screen:
		_open_start_screen()
	else:
		start_new_simulation()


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
