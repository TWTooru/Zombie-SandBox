extends RefCounted


func run(runner: Node) -> bool:
	var cam := ObserverCamera.new()
	runner.assert_true(is_equal_approx(ObserverCamera.MIN_ZOOM, 0.20), "camera can zoom out to 0.20x")
	runner.assert_eq(cam.world_bounds, Rect2(0.0, 0.0, 4224.0, 2880.0), "camera defaults to the regional map bounds")
	cam.set_zoom_level(99.0)
	runner.assert_true(is_equal_approx(cam.zoom.x, ObserverCamera.MAX_ZOOM), "camera clamps max zoom")
	cam.set_zoom_level(0.05)
	runner.assert_true(is_equal_approx(cam.zoom.x, ObserverCamera.MIN_ZOOM), "camera clamps min zoom")

	# Follow target tracking
	var target := Node2D.new()
	target.position = Vector2(512, 384)
	cam.follow_agent(target)
	cam.step_camera(0.1)
	runner.assert_eq(cam.position, Vector2(512, 384), "camera tracks followed agent")

	# Review Focus #3: Freed followed agent safely unlocks without script error
	target.free()
	cam.step_camera(0.1)
	runner.assert_eq(cam.followed_agent, null, "camera unlocks cleanly when followed agent is freed")

	# Manual keyboard pan also works while simulation is paused and clears follow
	var prev_speed: float = SimConfig.sim_speed
	SimConfig.sim_speed = 0.0
	var target2 := Node2D.new()
	target2.position = Vector2(300, 300)
	cam.follow_agent(target2)
	cam.step_camera(0.1)
	cam.set_zoom_level(1.0)
	cam.step_camera(0.1, Vector2.RIGHT)
	runner.assert_eq(cam.followed_agent, null, "manual keyboard pan breaks follow lock")
	runner.assert_true(cam.position.x > 300.0, "manual keyboard pan moves camera right even when paused")
	SimConfig.sim_speed = prev_speed

	# Mouse screen-delta pan breaks follow lock and scales with zoom
	cam.follow_agent(target2)
	cam.step_camera(0.1)
	cam.set_zoom_level(2.0)
	cam.pan_by_screen_delta(Vector2(40.0, -20.0))
	runner.assert_eq(cam.followed_agent, null, "screen delta pan breaks follow lock")
	runner.assert_eq(cam.position, Vector2(320.0, 290.0), "screen delta pan moves by screen_delta / zoom")

	# clear_follow releases followed agent explicitly
	cam.follow_agent(target2)
	cam.clear_follow()
	runner.assert_eq(cam.followed_agent, null, "clear_follow releases followed agent")

	# World bounds clamping
	cam.world_bounds = Rect2(0.0, 0.0, 4224.0, 2880.0)
	cam.pan_by_screen_delta(Vector2(10000.0, 10000.0))
	runner.assert_eq(cam.position, Vector2(4224.0, 2880.0), "camera clamps to world_bounds max")
	cam.pan_by_screen_delta(Vector2(-10000.0, -10000.0))
	runner.assert_eq(cam.position, Vector2(0.0, 0.0), "camera clamps to world_bounds min")

	# SimEvents integration when in tree
	runner.add_child(cam)
	await runner.get_tree().process_frame
	SimEvents.camera_follow_requested.emit(target2)
	runner.assert_eq(cam.followed_agent, target2, "ObserverCamera responds to SimEvents.camera_follow_requested")
	cam.step_camera(0.1)
	runner.assert_eq(cam.position, target2.position, "ObserverCamera tracks target requested via SimEvents")

	# Mouse wheel zoom and right-mouse drag via _unhandled_input
	cam.set_zoom_level(1.0)
	var wheel_up := InputEventMouseButton.new()
	wheel_up.button_index = MOUSE_BUTTON_WHEEL_UP
	wheel_up.pressed = true
	cam._unhandled_input(wheel_up)
	runner.assert_true(cam.zoom.x > 1.0, "mouse wheel up zooms in")

	var wheel_down := InputEventMouseButton.new()
	wheel_down.button_index = MOUSE_BUTTON_WHEEL_DOWN
	wheel_down.pressed = true
	cam._unhandled_input(wheel_down)
	runner.assert_true(is_equal_approx(cam.zoom.x, 1.0), "mouse wheel down zooms back out")

	var rmb_down := InputEventMouseButton.new()
	rmb_down.button_index = MOUSE_BUTTON_RIGHT
	rmb_down.pressed = true
	Input.parse_input_event(rmb_down)
	Input.flush_buffered_events()
	var drag := InputEventMouseMotion.new()
	drag.relative = Vector2(-25.0, 15.0)
	cam._unhandled_input(drag)
	runner.assert_eq(cam.followed_agent, null, "right-mouse drag breaks follow lock")
	runner.assert_eq(cam.position, Vector2(325.0, 285.0), "right-mouse drag pans camera")
	var rmb_up := InputEventMouseButton.new()
	rmb_up.button_index = MOUSE_BUTTON_RIGHT
	rmb_up.pressed = false
	Input.parse_input_event(rmb_up)
	Input.flush_buffered_events()
	runner.assert_eq(cam._is_dragging, false, "releasing RMB clears _is_dragging")

	# Stuck _is_dragging clears on mouse motion when neither RMB nor MMB is pressed
	var pos_before_stuck: Vector2 = cam.position
	cam._is_dragging = true
	var stuck_motion := InputEventMouseMotion.new()
	stuck_motion.relative = Vector2(-50.0, 20.0)
	cam._unhandled_input(stuck_motion)
	runner.assert_eq(cam._is_dragging, false, "stuck _is_dragging clears on motion without drag button held")
	runner.assert_eq(cam.position, pos_before_stuck, "stuck motion does not pan camera once cleared")

	# DebugOverlay safely guards freed selected_agent and draws damaged BuildingZone doors
	var town := TownMap.new()
	town.generate_town(20261221)
	var rng := RandomNumberGenerator.new()
	rng.seed = 42
	var agent := Agent.new()
	agent.setup(1, AgentStats.Role.ARMED, rng)
	agent.position = Vector2(200.0, 200.0)
	agent.path = PackedVector2Array([Vector2(220.0, 200.0), Vector2(260.0, 240.0)])
	agent.path_index = 0

	if town.buildings.size() >= 2:
		town.buildings[0].door_hp = town.buildings[0].max_door_hp * 0.5
		town.buildings[1].door_hp = 0.0

	var overlay := DebugOverlay.new()
	overlay.town_map = town
	overlay.show_overlay = true
	runner.add_child(overlay)
	await runner.get_tree().process_frame

	SimEvents.agent_selected.emit(agent)
	runner.assert_eq(overlay.selected_agent, agent, "DebugOverlay responds to SimEvents.agent_selected")
	overlay.queue_redraw()
	await runner.get_tree().process_frame

	var damaged: Array[BuildingZone] = overlay.get_damaged_doors()
	runner.assert_true(town.buildings[0] in damaged, "overlay detects unbreached damaged door")
	runner.assert_true(not (town.buildings[1] in damaged), "overlay excludes breached door")

	# Free selected_agent while DebugOverlay is active in tree
	agent.free()
	overlay.queue_redraw()
	await runner.get_tree().process_frame
	runner.assert_eq(overlay.selected_agent, null, "DebugOverlay clears freed selected_agent safely")

	overlay.town_map = null
	overlay.queue_redraw()
	await runner.get_tree().process_frame

	overlay.show_overlay = false
	overlay.queue_redraw()
	await runner.get_tree().process_frame

	overlay.queue_free()
	cam.queue_free()
	await runner.get_tree().process_frame
	town.free()
	target2.free()
	return true
