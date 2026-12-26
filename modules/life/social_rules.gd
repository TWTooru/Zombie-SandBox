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
