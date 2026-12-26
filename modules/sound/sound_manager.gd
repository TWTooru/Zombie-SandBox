class_name SoundManager
extends Node

## Manages acoustic propagation, active sound decay, and listener scoring.

## Presets that a player can spam while paused; a repeat this close refreshes the old wave instead.
const REFRESHED_KINDS: Array[StringName] = [&"divine", &"thunder"]
const REFRESH_RADIUS_PX: float = 32.0

const PRESETS: Dictionary = {
	&"divine": {
		"base_radius": 700.0,
		"intensity": 1.5,
		"duration": 2.5,
	},
	&"thunder": {
		"base_radius": 460.0,
		"intensity": 1.0,
		"duration": 2.5,
	},
	&"gunshot": {
		"base_radius": 460.0,
		"intensity": 1.0,
		"duration": 2.5,
	},
	&"breach": {
		"base_radius": 220.0,
		"intensity": 0.7,
		"duration": 2.0,
	},
	&"scream": {
		"base_radius": 220.0,
		"intensity": 0.6,
		"duration": 1.8,
	},
	&"footsteps": {
		"base_radius": 100.0,
		"intensity": 0.3,
		"duration": 1.4,
	},
}

## Each floor between a sound and its listener counts as this much more distance.
const FLOOR_PX: float = 120.0

## Given the town, sounds are judged by where they are in the street plan and how many floors away.
var town: TownMap = null

var _active_sounds: Array[Dictionary] = []


## Emits a sound wave at world_pos for the given preset kind and noise multiplier.
func emit_noise(world_pos: Vector2, kind: StringName, noise_mult: float = 1.0) -> Dictionary:
	var preset: Dictionary = PRESETS.get(kind, PRESETS[&"footsteps"])
	var radius: float = float(preset["base_radius"]) * maxf(noise_mult, 0.0)
	var intensity: float = float(preset["intensity"])
	var duration: float = float(preset["duration"])

	var entry: Dictionary = _find_refreshable(world_pos, kind)
	if entry.is_empty():
		_active_sounds.append(entry)
	entry["pos"] = world_pos
	entry["street"] = town.street_pos(world_pos) if town != null else world_pos
	entry["floor"] = town.floor_of(world_pos) if town != null else 0
	entry["radius"] = radius
	entry["intensity"] = intensity
	entry["duration"] = duration
	entry["elapsed"] = 0.0
	entry["kind"] = kind

	var main_loop: MainLoop = Engine.get_main_loop()
	if main_loop is SceneTree:
		var bus := (main_loop as SceneTree).root.get_node_or_null(^"SimEvents") as SimEventsBus
		if bus != null:
			bus.sound_emitted.emit(world_pos, radius, intensity, kind)

	return entry


func _find_refreshable(world_pos: Vector2, kind: StringName) -> Dictionary:
	if kind in REFRESHED_KINDS:
		for sound: Dictionary in _active_sounds:
			if sound["kind"] == kind and world_pos.distance_to(sound["pos"]) <= REFRESH_RADIUS_PX:
				return sound
	return {}


## Advances all active sound waves by sim_seconds_delta and removes expired sounds.
func tick(sim_seconds_delta: float) -> void:
	if sim_seconds_delta <= 0.0:
		return

	var remaining: Array[Dictionary] = []
	for sound: Dictionary in _active_sounds:
		var elapsed: float = float(sound["elapsed"]) + sim_seconds_delta
		var duration: float = float(sound["duration"])
		if elapsed < duration:
			sound["elapsed"] = elapsed
			remaining.append(sound)
	_active_sounds = remaining


## Returns the strongest audible sound for listener_pos, or {} if none is in range.
func get_strongest_audible_sound(listener_pos: Vector2, hearing_mult: float = 1.0) -> Dictionary:
	var effective_hearing: float = maxf(hearing_mult, 0.0)
	if effective_hearing <= 0.0 or _active_sounds.is_empty():
		return {}

	var best: Dictionary = {}
	var best_score: float = -1.0
	var ear: Vector2 = listener_pos
	var ear_floor: int = 0
	if town != null and listener_pos.y >= TownMap.STREET_HEIGHT_PX:
		ear = town.street_pos(listener_pos)
		ear_floor = town.floor_of(listener_pos)

	for sound: Dictionary in _active_sounds:
		var max_dist: float = float(sound["radius"]) * effective_hearing
		if max_dist <= 0.0:
			continue

		var duration: float = float(sound["duration"])
		var elapsed: float = float(sound["elapsed"])
		if duration <= 0.0 or elapsed >= duration:
			continue

		var dist: float = ear.distance_to(sound["street"])
		if dist > max_dist:
			continue
		var floor_at: int = sound["floor"]
		if floor_at != ear_floor:
			dist += FLOOR_PX * absi(ear_floor - floor_at)
			if dist > max_dist:
				continue

		var intensity: float = float(sound["intensity"])
		var score: float = intensity * (1.0 - elapsed / duration) * (1.0 - dist / max_dist)
		if score > best_score:
			best_score = score
			best = {
				"pos": sound["pos"],
				"score": score,
				"kind": sound["kind"],
			}

	return best


## Returns a shallow copy of the currently active sound wave dictionaries.
func get_active_sounds() -> Array[Dictionary]:
	return _active_sounds.duplicate()


## Immediately clears all active sound waves.
func clear() -> void:
	_active_sounds.clear()
