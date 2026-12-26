class_name Clash
extends RefCounted

## A fight between two groups, one exchange of blows at a time. Knows nothing about raids or food.


## Each fighter's courage and strength, worn down by wounds and doubled and more by a loaded gun.
static func power(side: Array[Agent]) -> float:
	var total: float = 0.0
	for agent: Agent in side:
		if not Household.is_living(agent):
			continue
		var worth: float = (agent.stats.fitness + agent.stats.nerve) * 0.5 * agent.stats.hp / agent.stats.max_hp
		total += worth * (SocialRules.POWER_GUN if _has_shot(agent) else 1.0)
	return total


## Everyone still standing strikes at once. Returns {"hurt", "killed", "shots": [{"from", "to"}]}.
static func fight_round(attackers: Array[Agent], defenders: Array[Agent], rng: RandomNumberGenerator) -> Dictionary:
	var first: Array[Agent] = _standing(attackers)
	var second: Array[Agent] = _standing(defenders)
	var damage: Dictionary = {}
	var shots: Array[Dictionary] = []
	_strike(first, second, damage, shots, rng)
	_strike(second, first, damage, shots, rng)

	var hurt: Array[Agent] = []
	var killed: Array[Agent] = []
	for target: Agent in damage:
		hurt.append(target)
		if target.apply_bite_or_damage(damage[target], false, 0.0, rng, &"killed_by_people") != &"alive":
			target.left_because = &"killed_by_people"
			killed.append(target)
	return {"hurt": hurt, "killed": killed, "shots": shots}


## A side gives up once more than half of those who started are out of it.
static func is_beaten(side: Array[Agent], starting: int) -> bool:
	return (starting - _standing(side).size()) * 2 > starting


static func _standing(side: Array[Agent]) -> Array[Agent]:
	var up: Array[Agent] = []
	for agent: Agent in side:
		if Household.is_living(agent) and agent.stats.hp > SocialRules.BOW_OUT_HP:
			up.append(agent)
	return up


static func _strike(side: Array[Agent], enemies: Array[Agent], damage: Dictionary, shots: Array[Dictionary], rng: RandomNumberGenerator) -> void:
	if enemies.is_empty():
		return
	for agent: Agent in side:
		var target: Agent = enemies[rng.randi_range(0, enemies.size() - 1)]
		var blow: float = SocialRules.FIST_DAMAGE
		if _has_shot(agent):
			agent.stats.ammo -= 1
			blow = SocialRules.GUN_DAMAGE
			shots.append({"from": agent, "to": target})
		if rng.randf() < SocialRules.HIT_BASE + SocialRules.HIT_SKILL * agent.stats.skill:
			damage[target] = float(damage.get(target, 0.0)) + blow


static func _has_shot(agent: Agent) -> bool:
	return agent.stats.role == AgentStats.Role.ARMED and agent.stats.ammo > 0
