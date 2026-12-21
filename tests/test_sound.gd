extends RefCounted


func run(runner: Node) -> bool:
	var sm := SoundManager.new()

	var emitted: Array[Dictionary] = []
	var on_sound := func(world_pos: Vector2, radius: float, intensity: float, kind: StringName) -> void:
		emitted.append({
			"pos": world_pos,
			"radius": radius,
			"intensity": intensity,
			"kind": kind,
		})
	SimEvents.sound_emitted.connect(on_sound)

	var footsteps := sm.emit_noise(Vector2(100, 100), &"footsteps", 1.0)
	var gunshot := sm.emit_noise(Vector2(300, 100), &"gunshot", 1.0)

	runner.assert_eq(footsteps.get("radius"), 100.0, "footsteps base radius is 100.0")
	runner.assert_eq(gunshot.get("radius"), 460.0, "gunshot base radius is 460.0")
	runner.assert_eq(emitted.size(), 2, "SimEvents.sound_emitted fired for each noise")
	if emitted.size() == 2:
		runner.assert_eq(emitted[1].get("kind"), &"gunshot", "SimEvents signal passes kind")
		runner.assert_eq(emitted[1].get("radius"), 460.0, "SimEvents signal passes scaled radius")
		runner.assert_eq(emitted[1].get("intensity"), 1.0, "SimEvents signal passes intensity")

	var heard := sm.get_strongest_audible_sound(Vector2(130, 100), 1.0)
	runner.assert_eq(heard.get("kind"), &"gunshot", "gunshot at 170px outweighs footsteps at 30px")
	runner.assert_eq(heard.get("pos"), Vector2(300, 100), "strongest sound returns gunshot position")
	runner.assert_true(float(heard.get("score", 0.0)) > 0.0, "strongest sound returns positive score")

	var stalker_heard := sm.get_strongest_audible_sound(Vector2(900, 100), 1.7)
	runner.assert_eq(stalker_heard.get("kind"), &"gunshot", "1.7x stalker hearing reaches 600px gunshot")
	var normal_unheard := sm.get_strongest_audible_sound(Vector2(900, 100), 1.0)
	runner.assert_true(normal_unheard.is_empty(), "1.0x hearing ignores out-of-range 600px gunshot")

	var scaled_breach := sm.emit_noise(Vector2(0, 0), &"breach", 1.5)
	runner.assert_eq(scaled_breach.get("radius"), 330.0, "noise_mult scales preset radius")
	var scaled_heard := sm.get_strongest_audible_sound(Vector2(-300, 0), 1.0)
	runner.assert_eq(scaled_heard.get("kind"), &"breach", "scaled breach reaches 300px")

	sm.tick(1.5)
	runner.assert_eq(sm.get_active_sounds().size(), 2, "footsteps (1.4s) expired while gunshot (2.5s) and breach (2.0s) remain")

	var decayed_heard := sm.get_strongest_audible_sound(Vector2(-300, 0), 1.0)
	runner.assert_true(float(decayed_heard.get("score", 0.0)) < float(scaled_heard.get("score", 0.0)), "sound score decays over elapsed time")

	sm.tick(1.5)
	runner.assert_eq(sm.get_active_sounds().size(), 0, "sounds decay and expire after duration")

	var scream := sm.emit_noise(Vector2(50, 50), &"scream", 1.0)
	runner.assert_eq(scream.get("radius"), 220.0, "scream base radius is 220.0")
	runner.assert_eq(sm.get_active_sounds().size(), 1, "scream sound added")
	sm.clear()
	runner.assert_eq(sm.get_active_sounds().size(), 0, "sound reset clears active waves immediately")

	var renderer := SoundWaveRenderer.new()
	runner.assert_true(renderer.enabled, "SoundWaveRenderer enabled defaults to true")
	runner.assert_eq(renderer.sound_manager, null, "SoundWaveRenderer sound_manager defaults to null")
	renderer.sound_manager = sm
	sm.emit_noise(Vector2(120, 120), &"gunshot", 1.0)
	sm.emit_noise(Vector2(150, 120), &"breach", 1.0)
	sm.emit_noise(Vector2(180, 120), &"footsteps", 1.0)
	runner.add_child(renderer)
	await runner.get_tree().process_frame
	renderer.enabled = false
	await runner.get_tree().process_frame
	renderer.sound_manager = null
	renderer.enabled = true
	await runner.get_tree().process_frame
	renderer.queue_free()

	SimEvents.sound_emitted.disconnect(on_sound)
	sm.free()
	return true
