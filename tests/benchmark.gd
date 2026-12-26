extends Node

## Headless frame-cost benchmark: 450 agents at 10x speed, 600 frames of MainSimulation.step_frame.

const FRAMES: int = 600


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	SimConfig.reset_to_defaults()
	SimConfig.initial_infected = 1
	SimConfig.sim_speed = 10.0
	var packed: PackedScene = load("res://main/main_simulation.tscn")
	var sim: MainSimulation = packed.instantiate()
	add_child(sim)
	sim.set_process(false)

	var samples: Array[float] = []
	var total_ms: float = 0.0
	for _i in range(FRAMES):
		var started: int = Time.get_ticks_usec()
		sim.step_frame(1.0 / 60.0)
		var ms: float = float(Time.get_ticks_usec() - started) / 1000.0
		samples.append(ms)
		total_ms += ms
	samples.sort()
	print("avg_ms=%.3f p95_ms=%.3f" % [total_ms / float(FRAMES), samples[int(FRAMES * 0.95) - 1]])
	get_tree().quit()
