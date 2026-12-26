extends RefCounted

## Supply crates: who wants them, what they do, and how survivors go and fetch them.

var _runner: Node = null
var _town: TownMap = null
var _origin: Vector2 = Vector2.ZERO
var _rng := RandomNumberGenerator.new()
var _next_id: int = 0


func run(runner: Node) -> bool:
	_runner = runner
	_rng.seed = 4242
	_town = TownMap.new()
	_town.generate_town(20261221)
	_origin = _town.nav_grid.tile_to_world(Vector2i(90, 47))

	_test_usefulness_and_effects()
	_test_fetching()
	await _test_crate_vanishing()
	_test_crate_cap()

	_town.free()
	return true


func _agent(role: int, nerve: float = 0.5) -> Agent:
	_next_id += 1
	var agent := Agent.new()
	agent.setup(_next_id, role, _rng)
	agent.stats.nerve = nerve
	return agent


## A road scene with one survivor at the origin and a crate offset_px to its right.
func _scene(survivor: Agent, kind: int, offset_px: float) -> Dictionary:
	var grid := SpatialGrid.new(64.0)
	var sched := AIScheduler.new()
	var supplies := SupplyManager.new()
	_runner.add_child(supplies)
	survivor.position = _origin
	grid.insert(survivor, survivor.position)
	sched.register_agent(survivor)
	var drop: SupplyDrop = supplies.add_drop(kind, _origin + Vector2(offset_px, 0.0))
	var ctx := {
		"town": _town,
		"grid": grid,
		"sound": null,
		"config": null,
		"is_night": false,
		"rng": _rng,
		"supplies": supplies,
	}
	return {"grid": grid, "sched": sched, "supplies": supplies, "drop": drop, "ctx": ctx}


func _step(scene: Dictionary) -> void:
	(scene["sched"] as AIScheduler).step_simulation(0.2, 0.0, scene["ctx"])


func _test_usefulness_and_effects() -> void:
	var weapon := SupplyDrop.new()
	weapon.setup(SupplyDrop.Kind.WEAPON)
	var medicine := SupplyDrop.new()
	medicine.setup(SupplyDrop.Kind.MEDICINE)

	var brave := _agent(AgentStats.Role.CIVILIAN, 0.5)
	var timid := _agent(AgentStats.Role.CIVILIAN, 0.49)
	var full_guard := _agent(AgentStats.Role.ARMED)
	var wounded := _agent(AgentStats.Role.CIVILIAN)
	wounded.stats.hp = 40.0
	var healthy := _agent(AgentStats.Role.CIVILIAN)

	_runner.assert_true(weapon.is_useful_for(brave.stats), "nerve 0.5 civilian wants a weapon")
	_runner.assert_true(not weapon.is_useful_for(timid.stats), "nerve 0.49 civilian does not")
	_runner.assert_true(not weapon.is_useful_for(full_guard.stats), "full-ammo guard does not")
	_runner.assert_true(medicine.is_useful_for(wounded.stats), "wounded survivor wants medicine")
	_runner.assert_true(not medicine.is_useful_for(healthy.stats), "healthy survivor does not")

	full_guard.stats.ammo = 3
	_runner.assert_true(weapon.use_by(full_guard), "low-ammo guard restocks")
	_runner.assert_eq(full_guard.stats.ammo, full_guard.stats.max_ammo, "restocking fills the magazine")

	_runner.assert_true(weapon.use_by(brave), "civilian takes a weapon")
	_runner.assert_eq(brave.stats.role, AgentStats.Role.ARMED, "civilian becomes armed")
	_runner.assert_eq(brave.stats.ammo, 24, "newly armed civilian has full ammo")

	var infected := _agent(AgentStats.Role.CIVILIAN)
	infected.stats.hp = 30.0
	infected.stats.is_infected = true
	medicine.use_by(infected)
	_runner.assert_eq(infected.stats.hp, infected.stats.max_hp, "medicine restores hp")
	_runner.assert_eq(infected.stats.is_infected, true, "medicine never cures a bite")

	for node: Node in [weapon, medicine, brave, timid, full_guard, wounded, healthy, infected]:
		node.free()


func _test_fetching() -> void:
	# fetches and uses a nearby crate
	var brave := _agent(AgentStats.Role.CIVILIAN, 0.9)
	var scene := _scene(brave, SupplyDrop.Kind.WEAPON, 100.0)
	var drop: SupplyDrop = scene["drop"]
	var was_fetching := false
	for _i in range(60):
		_step(scene)
		was_fetching = was_fetching or brave.stats.state_name == &"FETCH_SUPPLY"
		if brave.stats.role == AgentStats.Role.ARMED:
			break
	_runner.assert_true(was_fetching, "fetches and uses a nearby crate: walks in FETCH_SUPPLY")
	_runner.assert_eq(brave.stats.role, AgentStats.Role.ARMED, "fetches and uses a nearby crate: becomes armed")
	_runner.assert_eq(drop.uses_left, 4, "fetches and uses a nearby crate: one use spent")
	_free_scene(scene, [brave])

	# ignores crates beyond 240px
	var far := _agent(AgentStats.Role.CIVILIAN, 0.9)
	scene = _scene(far, SupplyDrop.Kind.WEAPON, 260.0)
	for _i in range(6):
		_step(scene)
	_runner.assert_true(far.stats.state_name != &"FETCH_SUPPLY", "ignores crates beyond 240px")
	_free_scene(scene, [far])

	# danger overrides crates
	var scared := _agent(AgentStats.Role.CIVILIAN, 0.9)
	scene = _scene(scared, SupplyDrop.Kind.WEAPON, 100.0)
	var zombie := _agent(AgentStats.Role.ZOMBIE)
	zombie.position = _origin + Vector2(-60.0, 0.0)
	(scene["grid"] as SpatialGrid).insert(zombie, zombie.position)
	SurvivorFSM.decide(scared, scene["ctx"])
	_runner.assert_eq(scared.stats.state_name, &"FLEE_TO_SHELTER", "danger overrides crates")
	_free_scene(scene, [scared, zombie])

	# empty crate disappears
	var patient := _agent(AgentStats.Role.CIVILIAN)
	scene = _scene(patient, SupplyDrop.Kind.MEDICINE, 0.0)
	var supplies: SupplyManager = scene["supplies"]
	for _i in range(SupplyDrop.USES):
		patient.stats.hp = 10.0
		SurvivorFSM.decide(patient, scene["ctx"])
	_runner.assert_eq(supplies.drops.size(), 0, "empty crate disappears")
	_free_scene(scene, [patient])


func _test_crate_vanishing() -> void:
	var walker := _agent(AgentStats.Role.CIVILIAN, 0.9)
	var scene := _scene(walker, SupplyDrop.Kind.WEAPON, 200.0)
	_step(scene)
	_runner.assert_eq(walker.stats.state_name, &"FETCH_SUPPLY", "crate vanishing mid-walk is safe: was walking to it")
	(scene["supplies"] as SupplyManager).clear()
	await _runner.get_tree().process_frame
	for _i in range(10):
		_step(scene)
	_runner.assert_true(walker.stats.state_name != &"FETCH_SUPPLY", "crate vanishing mid-walk is safe")
	_runner.assert_true(walker.target_drop == null, "vanished crate is forgotten")
	_free_scene(scene, [walker])


func _test_crate_cap() -> void:
	var supplies := SupplyManager.new()
	_runner.add_child(supplies)
	var first: SupplyDrop = supplies.add_drop(SupplyDrop.Kind.WEAPON, _origin)
	for i in range(SupplyManager.MAX_DROPS):
		supplies.add_drop(SupplyDrop.Kind.MEDICINE, _origin + Vector2(i, 0))
	_runner.assert_eq(supplies.drops.size(), 40, "41st crate evicts the oldest")
	_runner.assert_true(not (first in supplies.drops), "the evicted crate is the first one")
	supplies.free()


func _free_scene(scene: Dictionary, agents: Array) -> void:
	(scene["supplies"] as SupplyManager).free()
	for agent: Agent in agents:
		agent.free()
