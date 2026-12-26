class_name SimulationClock
extends RefCounted

## Tracks simulation calendar time (Day 1 02:00 start), step-by-step hour/day events, and end conditions.
## `ended` means the current outcome has already been announced; it never stops the clock.
## `outbreak_day` is the day the running outbreak started, or 0 while the town has no zombies.

var current_day: int = 1
var current_hour: int = 2
var accum_hours: float = 0.0
var ended: bool = false
var logged_milestones: Dictionary = {}
var outbreak_day: int = 0

var _last_outcome: StringName = &""


## Resets the clock back to Day 1, 02:00 and clears end state.
func reset() -> void:
	current_day = 1
	current_hour = 2
	accum_hours = 0.0
	ended = false
	logged_milestones.clear()
	outbreak_day = 0
	_last_outcome = &""


## Marks the start of an outbreak; true only when there was none before.
func note_outbreak() -> bool:
	if outbreak_day > 0:
		return false
	outbreak_day = current_day
	return true


## Days since the running outbreak began, counting its first day as 1; 0 without one.
func get_outbreak_age() -> int:
	return current_day - outbreak_day + 1 if outbreak_day > 0 else 0


## Advances simulation time sequentially by whole hours and returns simulated hours elapsed.
func advance(real_delta: float, sim_speed: float, events: Node = null) -> float:
	if sim_speed <= 0.0 or real_delta <= 0.0:
		return 0.0

	var sim_hours: float = real_delta * sim_speed
	accum_hours += sim_hours
	var bus: Node = _resolve_events(events)

	while accum_hours >= 1.0:
		accum_hours -= 1.0
		current_hour += 1
		if current_hour >= 24:
			current_hour = 0
			current_day += 1
			if bus != null:
				bus.day_passed.emit(current_day)
		if bus != null:
			bus.hour_passed.emit(current_day, current_hour)

	return sim_hours


## Returns continuous day count including fractional hours elapsed today.
func get_day_float() -> float:
	return float(current_day) + (float(current_hour) + accum_hours) / 24.0


## Returns formatted clock display string (e.g. "Day 001 02:00").
func get_formatted_time() -> String:
	return "Day %03d %02d:00" % [current_day, current_hour]


## Emits simulation_ended once per outcome. The world keeps running; the check re-arms when things change back.
## `converting_count` covers everyone who was bitten and has not risen yet.
func check_end_condition(human_count: int, zombie_count: int, converting_count: int, events: Node = null) -> StringName:
	if ended:
		var changed_back: bool = human_count > 0
		if _last_outcome == &"humans_win":
			changed_back = zombie_count > 0 or human_count == 0
		if changed_back:
			ended = false
		return &""

	if converting_count > 0:
		return &""
	if human_count == 0:
		if zombie_count > 0:
			return _announce(&"zombies_win", "All survivors fell on Day %d." % current_day, events)
		outbreak_day = 0
		return _announce(&"town_dead", "Nobody is left in town on Day %d." % current_day, events)
	if zombie_count == 0 and outbreak_day > 0:
		outbreak_day = 0
		return _announce(&"humans_win", "All zombies were eliminated on Day %d." % current_day, events)
	return &""


func _announce(outcome: StringName, summary: String, events: Node) -> StringName:
	ended = true
	_last_outcome = outcome
	var bus: Node = _resolve_events(events)
	if bus != null:
		bus.simulation_ended.emit(outcome, summary)
	return outcome


func _resolve_events(events: Node) -> Node:
	if events != null:
		return events
	var main_loop: MainLoop = Engine.get_main_loop()
	if main_loop is SceneTree:
		return (main_loop as SceneTree).root.get_node_or_null(^"SimEvents")
	return null
