class_name SocialRules
extends RefCounted

## Every tunable number about character and power. Spec sections 4-8.

# Standing
const STANDING_TRUST: float = 10.0
const STANDING_NERVE: float = 5.0
const STANDING_SKILL: float = 5.0
const STANDING_PER_RATION: float = 0.2
const STANDING_FARM_DAY: float = 1.0
const STANDING_PER_REPAIR_HP: float = 1.0 / 30.0
const MOVED_STANDING: float = 0.5

# How a leader shares short rations
const SHARE_CONSCIENCE: float = 0.6
const WORKERS_CONSCIENCE: float = 0.4

# Grievance against the leader
const GRIEVANCE_MAX: float = 100.0
const GRIEVANCE_HUNGRY: float = 6.0
const GRIEVANCE_WEAK: float = 12.0
const GRIEVANCE_UNFAIR: float = 10.0
const GRIEVANCE_FED: float = -5.0
## Grievances grow by (this - trust).
const GRIEVANCE_TRUST_BASE: float = 1.5

# Friends
const CLOSE_MAX: int = 3

# Grudges and favours between households
const GRUDGE_MAX: float = 100.0
## At or above this, nothing is given and nobody is let in.
const GRUDGE_BITTER: float = 30.0
const GRUDGE_DECAY: float = 1.0
const FAVOUR_DECAY: float = 0.5
const FAVOUR_HELPED: float = 30.0

# Letting newcomers in: days of food per head once they are in
const ADMIT_DAYS_KIND: float = 2.0
const ADMIT_DAYS_FAIR: float = 5.0
const ADMIT_DAYS_HARD: float = 8.0
const THIEF_FORGIVING_CONSCIENCE: float = 0.7
const FARM_PICKY_CONSCIENCE: float = 0.4
const FARM_PICKY_FITNESS: float = 0.5
const STRANGER_DAYS: float = 5.0
const GRIEVANCE_STRANGERS: float = 5.0

# Letting outsiders draw from a market or farm: rations kept back per resident
const GIVE_CONSCIENCE: float = 0.5
const KEEP_GENEROUS: float = 5.0
const KEEP_STINGY: float = 15.0

# Asking a neighbour for help
const ASK_BELOW_DAYS: float = 1.0
const ASK_TRIP_DAYS: float = 1.0
const ASK_LACK: float = 45.0
const ASK_HUNGER: float = 30.0
const ASK_TRUST: float = 10.0
const AID_MAX: float = 20.0
const AID_KEEP_DAYS: float = 5.0
const FAVOUR_OWED: float = 20.0

# Leaving a leader one cannot stand
const LEAVE_GRIEVANCE: float = 60.0
const MOVE_GRIEVANCE_WEIGHT: float = 0.3

## How long after a delivery a passer-by still catches sight of it.
const DELIVERY_SEEN_HOURS: float = 2.0

# Throwing people out
const EXILE_BELOW_DAYS: float = 3.0
const EXILE_CONSCIENCE: float = 0.4
const EXILE_EVERY_DAYS: float = 3.0
const EXILE_PARCEL: float = 3.0
const EXILE_NOTHING_CONSCIENCE: float = 0.3
const GRIEVANCE_EXILE: float = 40.0

# Overthrowing a leader
const OVERTHROW_GRIEVANCE: float = 70.0
const OVERTHROW_NERVE: float = 0.6
## Chance each morning is this times nerve.
const OVERTHROW_CHANCE: float = 0.3
const OVERTHROW_EVERY_DAYS: float = 5.0
const OVERTHROW_MIN_RESIDENTS: int = 3
const SUPPORT_GRIEVANCE: float = 50.0
const DECENT_CONSCIENCE: float = 0.5
const FOLLOWERS_MAX: int = 3
## A beaten side led by someone this bold fights anyway.
const STAND_NERVE: float = 0.7
const OVERTHROW_ROUNDS: int = 2

# Fighting
const POWER_GUN: float = 2.5
const HIT_BASE: float = 0.35
const HIT_SKILL: float = 0.3
const FIST_DAMAGE: float = 15.0
const GUN_DAMAGE: float = 40.0
const BOW_OUT_HP: float = 40.0

# Friendship by living together
const CLOSE_AFTER_DAYS: float = 5.0

# Stealing
const STEAL_HUNGER_BASE: float = 2.0
const STEAL_HUNGER_SLOPE: float = 10.0
const STEAL_CONSCIENCE_FLOOR: float = 0.2
const NEVER_STEAL_CONSCIENCE: float = 0.8
const STEAL_OWN_MAX: float = 2.0
const STEAL_MAX: float = 10.0
const STEAL_RANGE_PX: float = 480.0
const STEAL_HOUR: int = 18
const STEAL_SCORE_HUNGER: float = 40.0
const STEAL_SCORE_CONSCIENCE: float = 30.0
const CATCH_BASE: float = 0.1
const CATCH_PER_HOME: float = 0.08
const CATCH_SKILL: float = 0.3
const CATCH_MIN: float = 0.05
const CATCH_MAX: float = 0.9
const THIEF_BEATING: float = 25.0
const GRUDGE_THIEF: float = 20.0
const STANDING_CAUGHT: float = 20.0
const FORGIVE_CONSCIENCE: float = 0.6
const HALF_RATION_CONSCIENCE: float = 0.4
const HALF_RATION_DAYS: float = 3.0
const GRIEVANCE_LEADER_THEFT: float = 10.0

# Raiding
const RAID_BELOW_DAYS: float = 3.0
const RAID_EVERY_DAYS: float = 5.0
const RAID_CONSCIENCE: float = 0.7
const RAID_HATRED: float = 50.0
const RAID_URGE_LACK: float = 0.5
const RAID_URGE_HUNGER: float = 0.5
const RAID_URGE_GRUDGE: float = 1.0 / 200.0
const RAID_WORTH_FOOD: float = 10.0
const RAID_ODDS: float = 2.0
const RAID_TRIP_DAYS: float = 1.0
const RAID_GRUDGE_WEIGHT: float = 0.3
const RAID_DISTANCE_WEIGHT: float = 10.0
const RAID_PARTY_MIN: int = 3
const RAID_PARTY_MAX: int = 8
const RAIDER_HP: float = 60.0
const RAIDER_HUNGER_LIMIT: float = 8.0
const RAIDER_NERVE: float = 0.4
const REFUSE_CONSCIENCE: float = 0.7
const RELUCTANT_CONSCIENCE: float = 0.5
const CAPTAIN_NERVE: float = 0.5
const RALLY_PX: float = 48.0
const RALLY_WAIT_HOURS: float = 6.0
const RALLY_GIVE_UP_DAYS: float = 2.0
const SURRENDER_ODDS: float = 1.5
const SURRENDER_NERVE: float = 0.6
const SURRENDER_SHARE: float = 0.5
const DEFENCE_DOOR: float = 1.3
const RAID_ROUNDS: int = 6
const LOOT_SHARE: float = 0.7
const GRUDGE_ROBBED: float = 60.0
const GRUDGE_REPELLED: float = 30.0
const GRIEVANCE_RAID: float = 15.0
const UPRIGHT_CONSCIENCE: float = 0.6

## A household that opened with this many counts in the whole-game record.
const STRONGHOLD_OPENING: int = 5
