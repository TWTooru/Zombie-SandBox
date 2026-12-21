class_name DayNightCycle
extends CanvasModulate

## Modulates world lighting between readable daylight and night tint based on simulation hour.

const DAY_COLOR := Color(1.0, 1.0, 1.0, 1.0)
const NIGHT_COLOR := Color(0.62, 0.68, 0.88, 1.0)


func _init() -> void:
	color = DAY_COLOR


## Returns true during night hours (18:00 through 05:59).
static func is_night_hour(hour: int) -> bool:
	return hour >= 18 or hour < 6


## Updates CanvasModulate color with smooth dawn (05:00-07:00) and dusk (17:00-19:00) transitions.
func update_for_time(hour: int, minute_frac: float = 0.0) -> void:
	var t_hour: float = float(posmod(hour, 24)) + clampf(minute_frac, 0.0, 1.0)
	if t_hour >= 7.0 and t_hour <= 17.0:
		color = DAY_COLOR
	elif t_hour > 17.0 and t_hour < 19.0:
		var weight: float = (t_hour - 17.0) * 0.5
		color = DAY_COLOR.lerp(NIGHT_COLOR, weight)
	elif t_hour > 5.0 and t_hour < 7.0:
		var weight: float = (t_hour - 5.0) * 0.5
		color = NIGHT_COLOR.lerp(DAY_COLOR, weight)
	else:
		color = NIGHT_COLOR
