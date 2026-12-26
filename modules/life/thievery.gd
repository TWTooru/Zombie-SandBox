class_name Thievery
extends RefCounted

## Who is tempted to steal, whether they are seen, and what comes of it.


## The better the conscience, the hungrier one has to be; the best never do it.
static func tempted(agent: Agent) -> bool:
	var conscience: float = agent.stats.conscience
	if conscience >= SocialRules.NEVER_STEAL_CONSCIENCE:
		return false
	var needed: float = SocialRules.STEAL_HUNGER_BASE + (conscience - SocialRules.STEAL_CONSCIENCE_FLOOR) * SocialRules.STEAL_HUNGER_SLOPE
	return agent.stats.hunger >= needed - TownLife.EPSILON


static func catch_chance(people_home: int, skill: float) -> float:
	return clampf(SocialRules.CATCH_BASE + SocialRules.CATCH_PER_HOME * people_home - SocialRules.CATCH_SKILL * skill,
		SocialRules.CATCH_MIN, SocialRules.CATCH_MAX)


## One attempt at the pantry. Returns &"empty", &"unseen" or &"caught".
static func steal(agent: Agent, target: Household, life: TownLife, rng: RandomNumberGenerator) -> StringName:
	var own: bool = agent.home == target.building
	var most: float = SocialRules.STEAL_OWN_MAX if own else SocialRules.STEAL_MAX
	var amount: float = minf(minf(most, target.food), maxf(0.0, LifeRules.CARRY_MAX - agent.stats.carried_food))
	if amount < 1.0:
		return &"empty"

	life.count(&"theft")
	var watching: int = 0
	for resident: Agent in target.residents:
		if resident != agent and Household.is_living(resident) and Household.is_home(resident):
			watching += 1
	if rng.randf() < catch_chance(watching, agent.stats.skill):
		_caught(agent, target, life, own)
		return &"caught"

	life.take_food(target, agent, amount)
	life.eat_from_pack(agent)
	life.logged.emit("", "%s夜裡少了 %d 份糧" % [target.building.building_name, int(amount)])
	return &"unseen"


static func _caught(agent: Agent, target: Household, life: TownLife, own: bool) -> void:
	agent.stats.standing = maxf(0.0, agent.stats.standing - SocialRules.STANDING_CAUGHT)
	life.logged.emit("", "%s偷糧被%s抓到" % [agent.stats.display_name, target.building.building_name])
	if own:
		Leadership.punish_thief(target, agent, life)
		return
	target.known_thieves[agent.stats.agent_id] = int(target.known_thieves.get(agent.stats.agent_id, 0)) + 1
	# A beating, never a killing.
	agent.stats.hp = maxf(1.0, agent.stats.hp - SocialRules.THIEF_BEATING)
	var mine: Household = life.household_of(agent.home)
	if mine != null:
		target.add_grudge(mine.building.building_id, SocialRules.GRUDGE_THIEF)
		mine.add_grudge(target.building.building_id, SocialRules.GRUDGE_THIEF)
