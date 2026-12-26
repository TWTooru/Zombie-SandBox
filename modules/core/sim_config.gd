class_name SimConfigNode
extends Node

## Global simulation configuration autoload (`SimConfig`).

enum SpawnMode { HOSPITAL = 0, RANDOM = 1, TRANSIT_HUB = 2 }

const DEFAULT_INITIAL_POPULATION: int = 450
const DEFAULT_INITIAL_INFECTED: int = 0
const DEFAULT_ARMED_RATIO: float = 0.15
const DEFAULT_PATIENT_ZERO_SPAWN: int = SpawnMode.HOSPITAL
const DEFAULT_MAP_SEED: int = 20261221
const DEFAULT_SIM_SPEED: float = 1.0
const DEFAULT_INFECTION_CHANCE: float = 0.85
const DEFAULT_MULTIPLIER: float = 1.0
const DEFAULT_INFINITE_AMMO: bool = false
const DEFAULT_SHOW_SOUND_WAVES: bool = true
const DEFAULT_SHOW_DEBUG_OVERLAY: bool = true

# Startup parameters (applied on reset / world generation)
@export var initial_population: int = DEFAULT_INITIAL_POPULATION
@export var initial_infected: int = DEFAULT_INITIAL_INFECTED
@export var armed_ratio: float = DEFAULT_ARMED_RATIO
@export var patient_zero_spawn: int = DEFAULT_PATIENT_ZERO_SPAWN
@export var map_seed: int = DEFAULT_MAP_SEED

# Live simulation parameters (adjustable while running)
@export var sim_speed: float = DEFAULT_SIM_SPEED
@export var infection_chance: float = DEFAULT_INFECTION_CHANCE
@export var noise_multiplier: float = DEFAULT_MULTIPLIER
@export var weapon_accuracy_multiplier: float = DEFAULT_MULTIPLIER
@export var zombie_speed_multiplier: float = DEFAULT_MULTIPLIER
@export var evolution_rate: float = DEFAULT_MULTIPLIER
@export var infinite_ammo: bool = DEFAULT_INFINITE_AMMO
@export var show_sound_waves: bool = DEFAULT_SHOW_SOUND_WAVES
@export var show_debug_overlay: bool = DEFAULT_SHOW_DEBUG_OVERLAY


## Clamps all configuration values to valid simulation ranges.
func sanitize() -> void:
	initial_population = clampi(initial_population, 50, 1000)
	initial_infected = clampi(initial_infected, 0, initial_population)
	armed_ratio = clampf(armed_ratio, 0.0, 0.5)
	if patient_zero_spawn != SpawnMode.HOSPITAL and patient_zero_spawn != SpawnMode.RANDOM and patient_zero_spawn != SpawnMode.TRANSIT_HUB:
		patient_zero_spawn = SpawnMode.HOSPITAL
	infection_chance = clampf(infection_chance, 0.0, 1.0)
	noise_multiplier = clampf(noise_multiplier, 0.1, 5.0)
	weapon_accuracy_multiplier = clampf(weapon_accuracy_multiplier, 0.1, 5.0)
	zombie_speed_multiplier = clampf(zombie_speed_multiplier, 0.1, 5.0)
	evolution_rate = clampf(evolution_rate, 0.1, 5.0)
	sim_speed = clampf(sim_speed, 0.0, 10.0)


## Restores all startup and live parameters to their default values.
func reset_to_defaults() -> void:
	initial_population = DEFAULT_INITIAL_POPULATION
	initial_infected = DEFAULT_INITIAL_INFECTED
	armed_ratio = DEFAULT_ARMED_RATIO
	patient_zero_spawn = DEFAULT_PATIENT_ZERO_SPAWN
	map_seed = DEFAULT_MAP_SEED
	sim_speed = DEFAULT_SIM_SPEED
	infection_chance = DEFAULT_INFECTION_CHANCE
	noise_multiplier = DEFAULT_MULTIPLIER
	weapon_accuracy_multiplier = DEFAULT_MULTIPLIER
	zombie_speed_multiplier = DEFAULT_MULTIPLIER
	evolution_rate = DEFAULT_MULTIPLIER
	infinite_ammo = DEFAULT_INFINITE_AMMO
	show_sound_waves = DEFAULT_SHOW_SOUND_WAVES
	show_debug_overlay = DEFAULT_SHOW_DEBUG_OVERLAY
