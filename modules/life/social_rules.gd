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
const LEAVE_GRIEVANCE: float = 80.0
const MOVE_GRIEVANCE_WEIGHT: float = 0.3

## How long after a delivery a passer-by still catches sight of it.
const DELIVERY_SEEN_HOURS: float = 2.0
