class_name SupplyDrop
extends Node2D

## One supply crate on the ground: what it holds, who has a use for it, and what using it does.

enum Kind { WEAPON = 0, MEDICINE = 1 }

const USES: int = 5
const BRAVE_NERVE: float = 0.5
const BOX_SIZE: Vector2 = Vector2(12.0, 10.0)

var kind: int = Kind.WEAPON
var uses_left: int = USES
## Which floor it lies on, and how far from there it is drawn: upstairs crates show in their building.
var floor_index: int = 0
var draw_offset: Vector2 = Vector2.ZERO


## Refills the crate as the given kind.
func setup(new_kind: int) -> void:
	kind = new_kind
	uses_left = USES
	queue_redraw()


## True when a living survivor would gain something from this crate.
func is_useful_for(stats: AgentStats) -> bool:
	if uses_left <= 0 or stats == null or stats.role == AgentStats.Role.ZOMBIE:
		return false
	if stats.is_converting or stats.hp <= 0.0:
		return false
	if kind == Kind.MEDICINE:
		return stats.hp < stats.max_hp
	if stats.role == AgentStats.Role.ARMED:
		return stats.ammo < stats.max_ammo
	return stats.nerve >= BRAVE_NERVE


## Spends one use on agent; returns false when the agent has no use for it.
func use_by(agent: Agent) -> bool:
	if agent == null or not is_useful_for(agent.stats):
		return false
	if kind == Kind.MEDICINE:
		agent.stats.hp = agent.stats.max_hp
	else:
		agent.arm()
	uses_left -= 1
	return true


func _draw() -> void:
	draw_set_transform(draw_offset)
	var box := Rect2(-BOX_SIZE * 0.5, BOX_SIZE)
	if kind == Kind.MEDICINE:
		draw_rect(box, Color(0.95, 0.96, 0.97))
		draw_rect(Rect2(-1.5, -3.5, 3.0, 7.0), Color(0.86, 0.16, 0.18))
		draw_rect(Rect2(-3.5, -1.5, 7.0, 3.0), Color(0.86, 0.16, 0.18))
	else:
		draw_rect(box, Color(0.55, 0.38, 0.20))
		draw_rect(Rect2(-6.0, -1.5, 12.0, 3.0), Color(1.0, 0.58, 0.12))
	draw_rect(box, Color(0.10, 0.08, 0.06), false, 1.0)
