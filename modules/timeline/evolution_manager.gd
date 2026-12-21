class_name EvolutionManager
extends RefCounted

## Manages 1,000-day zombie mutation tier unlocks and century-based long-term stat scaling.

const MUTATE_EXISTING_RATIO: float = 0.35

const TIER_DEFS: Array[Dictionary] = [
	{
		"tier": 1,
		"unlock_day": 15.0,
		"mutation": AgentStats.Mutation.RUNNER,
		"name": "狂奔變異 (Runner)",
		"description": "Zombies gain burst running speed (+60%).",
	},
	{
		"tier": 2,
		"unlock_day": 45.0,
		"mutation": AgentStats.Mutation.STALKER,
		"name": "感官強化 (Stalker)",
		"description": "Zombies gain enhanced sight and hearing (+70%).",
	},
	{
		"tier": 3,
		"unlock_day": 100.0,
		"mutation": AgentStats.Mutation.BRUTE,
		"name": "重甲巨屍 (Brute)",
		"description": "Armored brutes emerge with 3.5x HP and heavy door damage.",
	},
]

var unlocked_tier: int = 0
var active_mutation_pool: Array[int] = [AgentStats.Mutation.NORMAL]
var long_term_scale: float = 1.0


## Resets mutation unlocks and scaling back to Day 1 defaults.
func reset() -> void:
	unlocked_tier = 0
	active_mutation_pool = [AgentStats.Mutation.NORMAL]
	long_term_scale = 1.0


## Evaluates tier unlocks in strict 1 -> 2 -> 3 order and updates long-term scaling on day change.
func on_day_passed(day: int, evolution_rate: float, zombies: Array[Agent], rng: RandomNumberGenerator, events: Node = null) -> void:
	var clamped_day: int = maxi(day, 0)
	long_term_scale = 1.0 + 0.08 * floorf(float(clamped_day) / 100.0)
	var effective_day: float = float(clamped_day) * maxf(evolution_rate, 0.0)
	var bus: Node = _resolve_events(events)

	for tier_def: Dictionary in TIER_DEFS:
		var tier: int = int(tier_def["tier"])
		var unlock_day: float = float(tier_def["unlock_day"])
		if unlocked_tier < tier and effective_day >= unlock_day:
			unlocked_tier = tier
			_unlock_tier(
				tier,
				int(tier_def["mutation"]),
				String(tier_def["name"]),
				String(tier_def["description"]),
				zombies,
				rng,
				bus
			)


## Picks a mutation uniformly from active_mutation_pool for newly converted or spawned zombies.
func pick_mutation_for_new_zombie(rng: RandomNumberGenerator) -> int:
	if active_mutation_pool.is_empty():
		return AgentStats.Mutation.NORMAL
	var r: RandomNumberGenerator = rng if rng != null else RandomNumberGenerator.new()
	return active_mutation_pool[r.randi_range(0, active_mutation_pool.size() - 1)]


func _unlock_tier(
	tier: int,
	new_mutation: int,
	mutation_name: String,
	description: String,
	zombies: Array[Agent],
	rng: RandomNumberGenerator,
	bus: Node
) -> void:
	if not (new_mutation in active_mutation_pool):
		active_mutation_pool.append(new_mutation)

	var r: RandomNumberGenerator = rng if rng != null else RandomNumberGenerator.new()
	for z: Agent in zombies:
		if not is_instance_valid(z):
			continue
		if z.stats == null or z.stats.role != AgentStats.Role.ZOMBIE or z.stats.hp <= 0.0:
			continue
		if z.stats.mutation != AgentStats.Mutation.NORMAL:
			continue
		if r.randf() < MUTATE_EXISTING_RATIO:
			z.stats.apply_mutation(new_mutation, long_term_scale)
			if z.visual != null:
				z.visual.refresh_appearance(z.stats)

	if bus != null:
		bus.evolution_triggered.emit(tier, mutation_name, description)


func _resolve_events(events: Node) -> Node:
	if events != null:
		return events
	var main_loop: MainLoop = Engine.get_main_loop()
	if main_loop is SceneTree:
		return (main_loop as SceneTree).root.get_node_or_null(^"SimEvents")
	return null
