class_name LifeRules
extends RefCounted

## Every tunable number of everyday life. Food is counted in rations: one person for one day.

const TARGET_DAYS: float = 10.0
const FARM_FOOD_PER_HOUR: float = 0.5
const CARRY_MAX: float = 30.0
const RESERVE_PER_RESIDENT: float = 5.0

const HUNGRY: float = 2.0
const WEAK: float = 5.0
const STARVING: float = 8.0
const STARVE_DAMAGE: float = 12.0

const WOUNDED_HP: float = 60.0
const SLOW_FACTOR: float = 0.7
const HEAL_PER_DAY: float = 8.0
const HOSPITAL_HEAL_PER_DAY: float = 25.0
const ACCIDENT_CHANCE: float = 0.01
const ACCIDENT_DAMAGE: float = 40.0
const REPAIR_PER_HOUR: float = 30.0

const WAKE_FROM: float = 5.0
const WAKE_TO: float = 7.0
const HOME_HOUR: int = 18
const CAMP_HOUR: int = 21
const NEAR_PX: float = 240.0
## Idling stays this close to the home door, so the walk back fits in an evening.
const WANDER_PX: float = 120.0
const FORGET_DAYS: float = 10.0

# Opening stock
const HOUSE_FOOD_MIN: int = 60
const HOUSE_FOOD_MAX: int = 200
const MARKET_FOOD: float = 3000.0
const FARM_FOOD: float = 400.0
const LANDMARK_FOOD: float = 200.0


static func starting_food(building: BuildingZone, rng: RandomNumberGenerator) -> float:
	match building.building_type:
		BuildingZone.BuildingType.HOUSE:
			return float(rng.randi_range(HOUSE_FOOD_MIN, HOUSE_FOOD_MAX))
		BuildingZone.BuildingType.SUPERMARKET:
			return MARKET_FOOD
		BuildingZone.BuildingType.FARM:
			return FARM_FOOD
	return LANDMARK_FOOD

# Weighing what to do next
const SCORE_NOISE: float = 10.0
const WANDER_SCORE: float = 10.0
const FETCH_LACK: float = 40.0
const FETCH_HUNGER: float = 30.0
const FETCH_NERVE: float = 15.0
const TRIP_DAY_PENALTY: float = 5.0
const FARM_SCORE: float = 45.0
const FARM_FITNESS: float = 15.0
const BREACHED_SCORE: float = 70.0
const DAMAGED_SCORE: float = 20.0
const DAMAGED_SKILL: float = 10.0
const MAX_MENDERS: int = 3
const REST_WOUNDED_SCORE: float = 60.0
const REST_WEAK_SCORE: float = 35.0
const HOMELESS_SCORE: float = 80.0
const MOVE_HUNGER: float = 50.0
const MOVE_TRUST: float = 20.0
