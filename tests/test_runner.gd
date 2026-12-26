extends Node

## Headless test runner for GDScript test suites.

const SUITES: Array[String] = [
	"res://tests/test_core.gd",
	"res://tests/test_world.gd",
	"res://tests/test_floors.gd",
	"res://tests/test_sound.gd",
	"res://tests/test_agents.gd",
	"res://tests/test_ai.gd",
	"res://tests/test_flee.gd",
	"res://tests/test_timeline.gd",
	"res://tests/test_camera.gd",
	"res://tests/test_ui.gd",
	"res://tests/test_life.gd",
	"res://tests/test_life_fsm.gd",
	"res://tests/test_hearts.gd",
	"res://tests/test_raids.gd",
	"res://tests/test_supplies.gd",
	"res://tests/test_god.gd",
	"res://tests/test_integration.gd",
]

var passed: int = 0
var failed: int = 0


func _ready() -> void:
	_run_all.call_deferred()


func _run_all() -> void:
	await get_tree().process_frame
	for suite_path: String in SUITES:
		var script: GDScript = load(suite_path) as GDScript
		if script == null or not script.can_instantiate():
			failed += 1
			push_error("FAIL %s: failed to load or instantiate suite script" % suite_path)
			continue
		var suite: Variant = script.new()
		if suite == null or not suite.has_method("run"):
			failed += 1
			push_error("FAIL %s: suite missing run(runner) method" % suite_path)
			continue
		var result: Variant = await suite.run(self)
		if result != true:
			failed += 1
			push_error("FAIL %s: suite did not return true (runtime error?)" % suite_path)
		if suite is Node:
			(suite as Node).free()

	print("Results: %d passed, %d failed" % [passed, failed])
	get_tree().quit(1 if failed > 0 else 0)


func assert_eq(actual: Variant, expected: Variant, label: String) -> void:
	if actual == expected:
		passed += 1
	else:
		failed += 1
		push_error("FAIL %s: expected %s, got %s" % [label, str(expected), str(actual)])


func assert_true(cond: Variant, label: String) -> void:
	if bool(cond):
		passed += 1
	else:
		failed += 1
		push_error("FAIL %s: expected true, got %s" % [label, str(cond)])
