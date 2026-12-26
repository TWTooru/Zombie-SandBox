extends Node

## Headless whole-game run with nobody intervening; prints one "SURVEY {json}" line.
## Usage: godot --headless --path . res://tests/survey.tscn -- --seed=1 --days=100 --infected=0

const STEP_SECONDS: float = 1.0 / 60.0

var _sim: MainSimulation = null
var _deaths: Dictionary = {}
var _first_starved: int = 0
var _converted: int = 0
var _flee_bites: int = 0
var _flee_bites_toward: int = 0


func _ready() -> void:
	_run.call_deferred()


func _args() -> Dictionary:
	var result := {"seed": SimConfigNode.DEFAULT_MAP_SEED, "days": 100, "infected": 0}
	for arg: String in OS.get_cmdline_user_args():
		var parts: PackedStringArray = arg.trim_prefix("--").split("=")
		if parts.size() == 2 and result.has(parts[0]):
			result[parts[0]] = int(parts[1])
	return result


func _run() -> void:
	var args: Dictionary = _args()
	SimConfig.reset_to_defaults()
	SimConfig.map_seed = args["seed"]
	SimConfig.initial_infected = args["infected"]
	SimConfig.sim_speed = 10.0
	SimEvents.agent_died.connect(_on_died)
	SimEvents.agent_converted.connect(func(_a: Node2D, _m: int) -> void: _converted += 1)
	SimEvents.agent_infected.connect(_on_infected)
	_sim = (load("res://main/main_simulation.tscn") as PackedScene).instantiate()
	add_child(_sim)
	_sim.set_process(false)

	var humans: Array[int] = []
	var zombies: Array[int] = []
	var food: Array[int] = []
	var extinct_day: int = 0
	var day: int = 0
	while _sim.clock.current_day <= int(args["days"]):
		if _sim.clock.current_day != day:
			day = _sim.clock.current_day
			var counts: Dictionary = _sim.get_population_counts()
			humans.append(int(counts["humans"]))
			zombies.append(int(counts["zombies"]))
			food.append(int(_sim.town_life.total_food(_sim.agents)))
			if extinct_day == 0 and int(counts["humans"]) == 0 and int(counts["converting"]) == 0:
				extinct_day = day
		_sim.step_frame(STEP_SECONDS)

	print("SURVEY " + JSON.stringify({
		"seed": args["seed"],
		"humans": humans,
		"zombies": zombies,
		"food": food,
		"extinct_day": extinct_day,
		"first_starved": _first_starved,
		"deaths": _deaths,
		"converted": _converted,
		"flee_bites": _flee_bites,
		"flee_bites_toward": _flee_bites_toward,
		"raids_called": _sim.town_life.raid_board.started,
		"raids": _sim.town_life.raid_board.confronted,
		"raids_deadly": _sim.town_life.raid_board.deadly,
		"thefts": int(_sim.town_life.tally.get(&"theft", 0)),
		"risings": int(_sim.town_life.tally.get(&"rising", 0)),
		"overthrows": int(_sim.town_life.tally.get(&"overthrow", 0)),
		"exiles": int(_sim.town_life.tally.get(&"exile", 0)),
		"stood": _outcomes(&"stood"),
		"collapsed": _outcomes(&"collapsed"),
	}))
	get_tree().quit()


func _outcomes(wanted: StringName) -> int:
	var total: int = 0
	for building: BuildingZone in _sim.town_map.buildings:
		if _sim.town_life.household_of(building).outcome() == wanted:
			total += 1
	return total


func _on_died(agent: Node2D, cause: StringName) -> void:
	if (agent as Agent).stats.role == AgentStats.Role.ZOMBIE:
		return
	_deaths[cause] = int(_deaths.get(cause, 0)) + 1
	if cause == &"starved" and _first_starved == 0:
		_first_starved = _sim.clock.current_day


## Was the victim fleeing, and were they heading at whoever bit them?
func _on_infected(node: Node2D) -> void:
	var victim := node as Agent
	if victim == null or victim.stats.state_name != &"FLEE_TO_SHELTER":
		return
	var biter: Node2D = null
	var best: float = INF
	for zombie: Node2D in _sim.spatial_grid.query_radius(victim.position, 48.0, AgentStats.Role.ZOMBIE):
		var dist: float = zombie.position.distance_squared_to(victim.position)
		if dist < best:
			best = dist
			biter = zombie
	if biter == null:
		return
	_flee_bites += 1
	if victim.path_index < victim.path.size():
		var heading: Vector2 = (victim.path[victim.path_index] - victim.position).normalized()
		if heading.dot((biter.position - victim.position).normalized()) > 0.3:
			_flee_bites_toward += 1
