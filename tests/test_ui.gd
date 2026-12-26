extends RefCounted

## Unit tests for Module 7 UI components (UIThemeBuilder, TopBarHUD, ParamDrawer, PopulationChart, InspectorAndLog).


func run(runner: Node) -> bool:
	SimConfig.reset_to_defaults()

	var theme := UIThemeBuilder.build_dark_theme()
	runner.assert_true(theme != null, "dark theme builds cleanly")
	runner.assert_true(theme.default_font != null, "embedded Traditional Chinese font loads into Theme")

	var required_ui_sample := "白天夜晚暫停重開參數面板人口曲線圖事件日誌個體觀察卡武裝倖存者狂奔種重甲巨屍累積死亡剩餘：（）「」【】、，。！？％＋－×÷0123456789AZaz中央醫院公車總站市區警局南區軍械庫大型量販超市高牆監獄偏遠農場北側大橋南側大橋隨機地點"
	var all_chars_present := true
	for i: int in range(required_ui_sample.length()):
		var cp: int = required_ui_sample.unicode_at(i)
		if not theme.default_font.has_char(cp):
			all_chars_present = false
			break
	runner.assert_true(all_chars_present, "embedded font covers representative Traditional Chinese and UI punctuation glyphs")
	runner.assert_eq(_missing_font_chars(theme.default_font), "", "embedded font covers every non-ASCII char in main/ and modules/")

	var chart := PopulationChart.new()
	chart.record_sample(1.0, 249, 1)
	chart.record_sample(10.0, 120, 130)
	runner.assert_eq(chart.samples.size(), 2, "chart records population samples")
	chart.clear()
	runner.assert_eq(chart.samples.size(), 0, "chart clears on reset")

	var hud := TopBarHUD.new()
	runner.add_child(hud)
	runner.assert_eq(hud.mouse_filter, Control.MOUSE_FILTER_STOP, "TopBarHUD blocks click-through")
	hud.update_status("Day 015 08:00", false, 180, 25, 60, 10)
	hud.show_outcome_banner("人類撐過了 42 天")
	runner.assert_true(hud.get_outcome_text().contains("42"), "HUD displays outcome summary")
	hud.hide_outcome_banner()
	runner.assert_eq(hud.get_outcome_text(), "", "hide_outcome_banner clears outcome text")

	hud.theme = theme
	hud.update_status("Day 031 14:00", false, 1000, 500, 1000, 9999, 6.4)
	runner.assert_true(hud._counts_label.text.contains("存糧 6 天"), "HUD shows days of food")
	runner.assert_true(hud.get_combined_minimum_size().x <= 1264.0, "HUD shows days of food: the top row still fits (%d)" % hud.get_combined_minimum_size().x)
	hud.update_status("Day 031 14:00", false, 0, 0, 0, 0)
	runner.assert_true(not hud._counts_label.text.contains("存糧"), "HUD hides days of food when unknown")

	# Verify TopBarHUD speed & reset interactions with SimConfig / SimEvents
	var speed_events: Array[float] = []
	var reset_calls: Array[int] = []
	var speed_cb := func(mult: float) -> void: speed_events.append(mult)
	var reset_cb := func() -> void: reset_calls.append(1)
	SimEvents.speed_changed.connect(speed_cb)
	SimEvents.simulation_reset_requested.connect(reset_cb)

	hud.set_speed(5.0)
	runner.assert_eq(SimConfig.sim_speed, 5.0, "TopBarHUD updates SimConfig.sim_speed")
	runner.assert_eq(speed_events, [5.0], "TopBarHUD emits SimEvents.speed_changed")
	SimConfig.initial_population = 9999
	hud.trigger_reset()
	runner.assert_eq(SimConfig.initial_population, 1000, "TopBarHUD reset sanitizes SimConfig")
	runner.assert_eq(reset_calls.size(), 1, "TopBarHUD reset emits simulation_reset_requested")

	SimEvents.speed_changed.disconnect(speed_cb)
	SimEvents.simulation_reset_requested.disconnect(reset_cb)
	SimConfig.reset_to_defaults()

	# Verify ParamDrawer binds directly to SimConfig and toggles collapse cleanly
	var drawer := ParamDrawer.new()
	runner.add_child(drawer)
	runner.assert_eq(drawer.mouse_filter, Control.MOUSE_FILTER_STOP, "ParamDrawer blocks click-through")
	drawer.set_collapsed(true)
	runner.assert_true(drawer.is_collapsed(), "ParamDrawer collapses")
	drawer.set_collapsed(false)
	runner.assert_true(not drawer.is_collapsed(), "ParamDrawer expands")

	drawer._pop_slider.value = 320.0
	runner.assert_eq(SimConfig.initial_population, 320, "ParamDrawer slider updates SimConfig.initial_population")
	drawer._inf_slider.value = 4.0
	runner.assert_eq(SimConfig.initial_infected, 4, "ParamDrawer slider updates SimConfig.initial_infected")
	drawer._armed_slider.value = 0.25
	runner.assert_true(is_equal_approx(SimConfig.armed_ratio, 0.25), "ParamDrawer slider updates SimConfig.armed_ratio")
	drawer._infect_chance_slider.value = 0.65
	runner.assert_true(is_equal_approx(SimConfig.infection_chance, 0.65), "ParamDrawer updates SimConfig.infection_chance")
	drawer._noise_slider.value = 2.0
	runner.assert_true(is_equal_approx(SimConfig.noise_multiplier, 2.0), "ParamDrawer updates SimConfig.noise_multiplier")
	drawer._accuracy_slider.value = 1.5
	runner.assert_true(is_equal_approx(SimConfig.weapon_accuracy_multiplier, 1.5), "ParamDrawer updates weapon_accuracy_multiplier")
	drawer._zspeed_slider.value = 1.8
	runner.assert_true(is_equal_approx(SimConfig.zombie_speed_multiplier, 1.8), "ParamDrawer updates zombie_speed_multiplier")
	drawer._evo_slider.value = 2.5
	runner.assert_true(is_equal_approx(SimConfig.evolution_rate, 2.5), "ParamDrawer updates evolution_rate")
	drawer._sound_waves_check.button_pressed = false
	runner.assert_eq(SimConfig.show_sound_waves, false, "ParamDrawer toggle updates show_sound_waves")
	drawer._infinite_ammo_check.button_pressed = true
	runner.assert_eq(SimConfig.infinite_ammo, true, "ParamDrawer toggle updates infinite_ammo")
	drawer._spawn_option.select(1)
	drawer._spawn_option.item_selected.emit(1)
	runner.assert_eq(SimConfig.patient_zero_spawn, SimConfigNode.SpawnMode.RANDOM, "ParamDrawer updates patient_zero_spawn")

	runner.assert_eq(drawer._pop_slider.max_value, 1000.0, "population slider goes up to 1000")
	drawer._pop_slider.value = 750.0
	runner.assert_eq(SimConfig.initial_population, 750, "ParamDrawer can request 750 people")
	var hub_index: int = drawer._spawn_option.get_item_index(SimConfigNode.SpawnMode.TRANSIT_HUB)
	runner.assert_true(hub_index >= 0, "spawn option offers the transit hub")
	if hub_index >= 0:
		drawer._spawn_option.select(hub_index)
		drawer._spawn_option.item_selected.emit(hub_index)
		runner.assert_eq(SimConfig.patient_zero_spawn, SimConfigNode.SpawnMode.TRANSIT_HUB, "ParamDrawer selects TRANSIT_HUB")
		drawer._spawn_option.select(0)
		drawer.sync_from_config()
		runner.assert_eq(drawer._spawn_option.get_selected_id(), SimConfigNode.SpawnMode.TRANSIT_HUB, "ParamDrawer syncs TRANSIT_HUB back")

	SimConfig.reset_to_defaults()
	drawer.sync_from_config()
	runner.assert_eq(int(drawer._pop_slider.value), SimConfigNode.DEFAULT_INITIAL_POPULATION, "ParamDrawer syncs back from SimConfig")

	# Restore defaults button resets sim_speed and emits SimEvents.speed_changed(1.0)
	SimConfig.sim_speed = 5.0
	var restore_speed_events: Array[float] = []
	var restore_speed_cb := func(mult: float) -> void: restore_speed_events.append(mult)
	SimEvents.speed_changed.connect(restore_speed_cb)
	drawer._on_restore_defaults_pressed()
	SimEvents.speed_changed.disconnect(restore_speed_cb)
	runner.assert_eq(SimConfig.sim_speed, 1.0, "ParamDrawer restore defaults resets sim_speed to 1.0")
	runner.assert_eq(restore_speed_events, [1.0], "ParamDrawer restore defaults emits speed_changed(1.0)")

	_test_start_screen(runner)

	# Verify InspectorAndLog and freed-agent safety
	var panel := InspectorAndLog.new()
	runner.add_child(panel)
	runner.assert_eq(panel.mouse_filter, Control.MOUSE_FILTER_IGNORE, "InspectorAndLog root VBox ignores empty gap clicks")
	var scared := Agent.new()
	scared.stats.state_name = &"FLEE_TO_SHELTER"
	runner.assert_eq(panel._format_action(scared, scared.stats), "逃往掩體", "someone running is shown running")
	scared.frozen_for = 1.0
	runner.assert_eq(panel._format_action(scared, scared.stats), "嚇得動不了", "someone frozen is shown frozen")
	scared.free()
	panel.append_log("[Day 1] 醫院出現零號病人")
	runner.assert_eq(panel.get_log_count(), 1, "event log records milestone")
	panel.clear_log()
	runner.assert_eq(panel.get_log_count(), 0, "event log clears on reset")

	var rng := RandomNumberGenerator.new()
	rng.seed = 17
	var ag := Agent.new()
	ag.setup(17, AgentStats.Role.ARMED, rng)
	var followed: Array[Node2D] = []
	var follow_cb := func(target: Node2D) -> void: followed.append(target)
	SimEvents.camera_follow_requested.connect(follow_cb)

	SimEvents.agent_selected.emit(ag)
	runner.assert_true(panel.get_inspector_title().contains("#017"), "inspector displays selected agent #017 via SimEvents.agent_selected")
	panel._follow_button.pressed.emit()
	runner.assert_eq(followed.size(), 1, "follow button emits camera_follow_requested")
	SimEvents.camera_follow_requested.disconnect(follow_cb)

	ag.free()
	panel.refresh_inspected_agent() # must not error after agent freed!
	runner.assert_true(not panel.get_inspector_title().contains("#017"), "inspector clears freed agent safely")

	panel.upsert_log("k", "a")
	panel.upsert_log("k", "b")
	runner.assert_eq(panel.get_log_count(), 1, "upsert_log rewrites the line with the same key")
	runner.assert_true(panel._log_text.text == "b", "upsert_log shows the newest wording")
	panel.append_log("c")
	panel.upsert_log("k", "d")
	runner.assert_eq(panel._log_text.text, "d\nc", "upsert_log rewrites in place among other lines")
	panel.clear_log()
	panel.upsert_log("k", "e")
	runner.assert_eq(panel.get_log_count(), 1, "clear_log forgets keys")

	_test_god_toolbar(runner, theme)

	chart.free()
	hud.free()
	drawer.free()
	panel.free()
	SimConfig.reset_to_defaults()
	return true


func _test_god_toolbar(runner: Node, theme: Theme) -> void:
	var toolbar := GodToolbar.new()
	toolbar.theme = theme
	runner.add_child(toolbar)
	var labels: Array[String] = []
	for node: Node in toolbar.find_children("*", "Button", true, false):
		labels.append((node as Button).text)
	runner.assert_eq(labels, ["觀察", "聲響", "落雷", "武器", "醫藥", "送人", "感染", "修門", "破門"] as Array[String], "toolbar has the nine tools in key order")
	runner.assert_eq(toolbar.selected, GodPowers.Power.OBSERVE, "toolbar starts on observe")
	runner.assert_eq(toolbar.mouse_filter, Control.MOUSE_FILTER_STOP, "GodToolbar blocks click-through")
	runner.assert_true(toolbar.get_combined_minimum_size().x <= 700.0, "toolbar fits between the side panels")

	var picks: Array[int] = []
	toolbar.power_selected.connect(func(power: int) -> void: picks.append(power))
	var lightning := toolbar.find_children("*", "Button", true, false)[GodPowers.Power.LIGHTNING] as Button
	lightning.pressed.emit()
	runner.assert_eq(toolbar.selected, GodPowers.Power.LIGHTNING, "clicking a button selects its tool")
	runner.assert_eq(picks, [GodPowers.Power.LIGHTNING] as Array[int], "selection is announced")
	runner.assert_true(lightning.button_pressed, "the selected tool stays pressed")
	toolbar.free()

	var cursor := GodCursor.new()
	runner.add_child(cursor)
	runner.assert_true(not cursor.visible, "cursor starts hidden")
	cursor.show_target(GodPowers.Power.LIGHTNING, {"valid": true, "pos": Vector2(40, 40), "radius": 48.0, "agent": null, "building": null})
	runner.assert_true(cursor.visible, "cursor shows a target")
	cursor.hide_target()
	runner.assert_true(not cursor.visible, "cursor hides")
	cursor.free()


## Returns every non-ASCII char used by any .gd under main/ and modules/ that the font cannot draw.
func _missing_font_chars(font: Font) -> String:
	var missing: Dictionary = {}
	var pending: Array[String] = ["res://main", "res://modules"]
	while not pending.is_empty():
		var dir_path: String = pending.pop_back()
		for sub: String in DirAccess.get_directories_at(dir_path):
			pending.append(dir_path.path_join(sub))
		for file_name: String in DirAccess.get_files_at(dir_path):
			if not file_name.ends_with(".gd"):
				continue
			var text := FileAccess.get_file_as_string(dir_path.path_join(file_name))
			for i: int in range(text.length()):
				var cp := text.unicode_at(i)
				if cp >= 0x80 and not font.has_char(cp):
					missing[String.chr(cp)] = true
	return "".join(PackedStringArray(missing.keys()))


func _test_start_screen(runner: Node) -> void:
	SimConfig.reset_to_defaults()
	var screen := StartScreen.new()
	runner.add_child(screen)
	var maps: Array[int] = []
	screen.start_requested.connect(func(map_number: int) -> void: maps.append(map_number))

	screen.open(0)
	for _i: int in range(5):
		screen.press_start()
	var distinct: Dictionary = {}
	for map_number: int in maps:
		distinct[map_number] = true
		runner.assert_true(map_number >= 1 and map_number <= StartScreen.MAX_MAP_NUMBER, "start screen: a random map number in range")
	runner.assert_true(distinct.size() >= 4, "start screen: every start draws a new map")

	screen.map_edit.text = " 777 "
	screen.press_start()
	runner.assert_eq(maps[-1], 777, "start screen: a typed number is used as is")
	screen.map_edit.text = "abc"
	screen.press_start()
	runner.assert_true(maps[-1] >= 1, "start screen: anything that is no number counts as empty")

	screen.population_slider.value = 200.0
	screen.infected_slider.value = 3.0
	screen.armed_slider.value = 0.3
	runner.assert_eq(SimConfig.initial_population, 200, "start screen: sets the population")
	runner.assert_eq(SimConfig.initial_infected, 3, "start screen: sets the infected")
	runner.assert_true(is_equal_approx(SimConfig.armed_ratio, 0.3), "start screen: sets the armed share")

	screen.open(4321)
	runner.assert_true(screen.last_map_label.visible and "4321" in screen.last_map_label.text, "start screen: tells which map was just played")
	runner.assert_eq(screen.map_edit.text, "", "start screen: draws a new map unless told otherwise")
	screen.free()
	SimConfig.reset_to_defaults()
