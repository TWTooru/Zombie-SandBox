class_name InspectorAndLog
extends VBoxContainer

## Right-side inspector card for a selected Agent and scrolling milestone event log.

const MAX_LOG_ENTRIES: int = 200

const STATE_LABELS: Dictionary = {
	&"IDLE_WANDER": "巡邏活動",
	&"FLEE_TO_SHELTER": "逃往掩體",
	&"SHELTERED": "室內避難",
	&"ENGAGE_COMBAT": "開槍反擊",
	&"ROAM": "遊蕩",
	&"INVESTIGATE_SOUND": "循聲移動",
	&"CHASE_PREY": "追擊活人",
	&"ATTACK_DOOR": "破門攻擊",
	&"BITE_INFECT": "近戰撕咬",
	&"CONVERTING": "倒地轉化",
	&"FETCH_SUPPLY": "拿取補給",
	&"SLEEP": "睡覺",
	&"CAMP": "露宿",
	&"GO_HOME": "回家",
	&"ASK_HELP": "去求助",
	&"STEAL": "摸黑偷糧",
	&"RAID": "結隊搶糧",
	&"FIGHT": "打鬥",
	&"TRAVEL": "趕路",
	&"HAUL": "帶糧回家",
	&"WORK_FARM": "耕作",
	&"REPAIR_DOOR": "修門",
	&"REST": "休養",
}

const TASK_LABELS: Dictionary = {
	LifePlanner.Task.WANDER: "在附近活動",
	LifePlanner.Task.FETCH_FOOD: "出門搬糧",
	LifePlanner.Task.FARM: "耕作",
	LifePlanner.Task.REPAIR: "修門",
	LifePlanner.Task.REST: "休養",
	LifePlanner.Task.MOVE: "搬家",
	LifePlanner.Task.ASK_HELP: "向鄰居求助",
	LifePlanner.Task.STEAL: "偷糧",
	LifePlanner.Task.RAID: "去搶糧",
}

## States that say more than the errand in hand.
const PRESSING_STATES: Array[StringName] = [
	&"FLEE_TO_SHELTER", &"SHELTERED", &"ENGAGE_COMBAT", &"FETCH_SUPPLY", &"SLEEP", &"CAMP", &"HAUL", &"CONVERTING", &"RAID", &"FIGHT",
]

const MUTATION_LABELS: Dictionary = {
	AgentStats.Mutation.NORMAL: "普通",
	AgentStats.Mutation.RUNNER: "狂奔種 (Runner)",
	AgentStats.Mutation.STALKER: "追蹤者 (Stalker)",
	AgentStats.Mutation.BRUTE: "重甲巨屍 (Brute)",
}

## States in which the errand's reasons are beside the point.
const UNMOTIVATED_STATES: Array[StringName] = [
	&"FLEE_TO_SHELTER", &"SHELTERED", &"ENGAGE_COMBAT", &"FETCH_SUPPLY", &"SLEEP", &"CAMP", &"CONVERTING",
]

const POLICY_LABELS: Dictionary = {
	Leadership.Policy.SHARE: "平分",
	Leadership.Policy.WORKERS: "幹活的先吃",
	Leadership.Policy.CRONIES: "自己人先吃",
}

const GRIEVANCE_LABELS: Dictionary = {
	&"hungry": "吃不飽",
	&"unfair": "分糧不公",
	&"exile": "朋友被趕走",
	&"strangers": "收留外人",
	&"raid": "不願去搶",
}

var life: TownLife = null
## Everyone on the field, for counting who is on which floor.
var agents: Array[Agent] = []

var _inspector_header: Label = null
var _inspected_building: BuildingZone = null
var _inspector_panel: PanelContainer = null
var _inspector_title: Label = null
var _inspector_details: Label = null
var _follow_button: Button = null

var _log_panel: PanelContainer = null
var _log_text: RichTextLabel = null

var _inspected_agent: Node2D = null
var _log_entries: Array[String] = []
var _log_keys: Array[String] = []
var _built: bool = false


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_theme_constant_override("separation", 8)
	_build_layout()


func _ready() -> void:
	var bus := _get_sim_events()
	if bus != null and not bus.agent_selected.is_connected(inspect_agent):
		bus.agent_selected.connect(inspect_agent)


func _build_layout() -> void:
	if _built:
		return
	_built = true

	_inspector_panel = PanelContainer.new()
	_inspector_panel.name = "InspectorPanel"
	_inspector_panel.custom_minimum_size = Vector2(250.0, 145.0)
	_inspector_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_inspector_panel)

	var insp_vbox := VBoxContainer.new()
	insp_vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	insp_vbox.add_theme_constant_override("separation", 4)
	_inspector_panel.add_child(insp_vbox)

	var header_hbox := HBoxContainer.new()
	header_hbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	insp_vbox.add_child(header_hbox)

	_inspector_header = Label.new()
	_inspector_header.text = "【個體觀察卡】"
	_inspector_header.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_inspector_header.modulate = Color(0.75, 0.86, 1.0, 1.0)
	header_hbox.add_child(_inspector_header)

	_follow_button = Button.new()
	_follow_button.name = "FollowButton"
	_follow_button.text = "跟隨鏡頭"
	_follow_button.focus_mode = Control.FOCUS_NONE
	_follow_button.disabled = true
	_follow_button.pressed.connect(_on_follow_pressed)
	header_hbox.add_child(_follow_button)

	_inspector_title = Label.new()
	_inspector_title.name = "InspectorTitle"
	insp_vbox.add_child(_inspector_title)

	_inspector_details = Label.new()
	_inspector_details.name = "InspectorDetails"
	_inspector_details.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	insp_vbox.add_child(_inspector_details)

	_log_panel = PanelContainer.new()
	_log_panel.name = "LogPanel"
	_log_panel.custom_minimum_size = Vector2(250.0, 175.0)
	_log_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_log_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_log_panel)

	var log_vbox := VBoxContainer.new()
	log_vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	log_vbox.add_theme_constant_override("separation", 4)
	_log_panel.add_child(log_vbox)

	var log_header := Label.new()
	log_header.text = "事件日誌"
	log_header.modulate = Color(0.95, 0.86, 0.62, 1.0)
	log_vbox.add_child(log_header)

	_log_text = RichTextLabel.new()
	_log_text.name = "EventLogText"
	_log_text.bbcode_enabled = false
	_log_text.scroll_following = true
	_log_text.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_log_text.custom_minimum_size = Vector2(230.0, 130.0)
	_log_text.mouse_filter = Control.MOUSE_FILTER_STOP
	log_vbox.add_child(_log_text)

	_show_empty_inspector()


## Selects an agent node for live inspection and updates the inspector card.
func inspect_agent(agent: Node2D) -> void:
	_inspected_building = null
	if agent == null or not is_instance_valid(agent) or agent.is_queued_for_deletion():
		_inspected_agent = null
		_show_empty_inspector()
		return
	_inspected_agent = agent
	refresh_inspected_agent()


## Shows the building card: who lives there, what is in the pantry, how the door is holding.
func inspect_building(building: BuildingZone) -> void:
	_inspected_agent = null
	_inspected_building = building
	refresh_inspected_agent()


## Refreshes whichever card is showing, clearing safely if its subject is gone.
func refresh_inspected_agent() -> void:
	if _inspected_building != null:
		_show_building()
		return
	if _inspected_agent == null or not is_instance_valid(_inspected_agent) or _inspected_agent.is_queued_for_deletion():
		_inspected_agent = null
		_show_empty_inspector()
		return

	var stats := _inspected_agent.get("stats") as AgentStats
	if stats == null:
		_inspected_agent = null
		_show_empty_inspector()
		return

	_follow_button.disabled = false
	_inspector_header.text = "【個體觀察卡】"
	_inspector_title.text = "#%03d %s" % [stats.agent_id, stats.display_name]

	var agent := _inspected_agent as Agent
	var is_human: bool = stats.role != AgentStats.Role.ZOMBIE
	var household: Household = null
	if is_human and agent != null and agent.home != null and life != null:
		household = life.household_of(agent.home)
	var leads: bool = household != null and household.leader == agent

	var lines := PackedStringArray()
	lines.append(_format_role(stats) + ("｜%s的頭目" % Reasons.spaced(agent.home.building_name) if leads else ""))
	var upstairs: String = "（%d 樓）" % (agent.floor_index + 1) if agent != null and agent.floor_index > 0 else ""
	lines.append("正在：" + _format_action(agent, stats) + upstairs)
	if is_human and agent != null and agent.task >= 0 and not agent.reasons.is_empty() and not stats.state_name in UNMOTIVATED_STATES:
		lines.append("為什麼：" + "、".join(agent.reasons))
	var health: String = "生命 %.0f / %.0f" % [stats.hp, stats.max_hp]
	if is_human:
		health += "｜" + _format_hunger(stats.hunger)
	lines.append(health)
	if is_human:
		var home: String = agent.home.building_name if agent != null and agent.home != null else "無"
		lines.append("家：%s｜背著 %d 份" % [home, int(stats.carried_food)])
		if leads:
			lines.append("住戶不滿 %d / %d 人" % [_unhappy(household), household.residents.size() - 1])
		elif household != null and household.leader != null and stats.grievance >= 1.0:
			lines.append("對頭目不滿 %d（%s）" % [int(stats.grievance), GRIEVANCE_LABELS.get(stats.grievance_reason, "其他")])
	var record: String = "擊殺 %d｜存活 %d 天" % [stats.kills, stats.days_survived]
	if stats.role == AgentStats.Role.ARMED:
		record += "｜彈藥 %d / %d" % [stats.ammo, stats.max_ammo]
	lines.append(record)
	lines.append("體能:%.2f 膽量:%.2f 技巧:%.2f" % [stats.fitness, stats.nerve, stats.skill])
	var character: String = "信任:%.2f" % stats.trust
	if is_human:
		character += " 良心:%.2f" % stats.conscience
	lines.append(character)
	_inspector_details.text = "\n".join(lines)


## Appends a timestamped milestone or event string to the scrolling event log.
func append_log(entry: String) -> void:
	_add_entry("", entry)


## Rewrites the line previously logged under key, or appends one when there is none.
func upsert_log(key: String, entry: String) -> void:
	var index: int = _log_keys.rfind(key)
	if index < 0 or entry.is_empty():
		_add_entry(key, entry)
		return
	_log_entries[index] = entry
	_log_text.text = "\n".join(_log_entries)


func _add_entry(key: String, entry: String) -> void:
	if entry.is_empty():
		return
	_log_entries.append(entry)
	_log_keys.append(key)
	while _log_entries.size() > MAX_LOG_ENTRIES:
		_log_entries.remove_at(0)
		_log_keys.remove_at(0)
	_log_text.text = "\n".join(_log_entries)


## Clears all entries from the event log.
func clear_log() -> void:
	_log_entries.clear()
	_log_keys.clear()
	_log_text.text = ""


## Returns the current number of stored event log entries.
func get_log_count() -> int:
	return _log_entries.size()


## Returns the current title string displayed in the inspector card.
func get_inspector_title() -> String:
	if _inspector_title == null:
		return ""
	return _inspector_title.text


func _show_building() -> void:
	var household: Household = life.household_of(_inspected_building) if life != null else null
	if household == null or household.building != _inspected_building:
		_inspected_building = null
		_show_empty_inspector()
		return
	var building: BuildingZone = _inspected_building
	_follow_button.disabled = true
	_inspector_header.text = "【建築觀察卡】"
	_inspector_title.text = building.building_name

	var residents: int = household.residents.size()
	var at_home: int = 0
	for resident: Agent in household.residents:
		if is_instance_valid(resident) and life.is_at_home(resident):
			at_home += 1
	var pantry: String = "存糧 %d 份" % int(household.food)
	if residents > 0:
		pantry += "（約 %.1f 天）" % (household.food / residents)
	var lines := PackedStringArray()
	if residents > 0:
		var leader: Agent = household.leader
		if leader != null and is_instance_valid(leader):
			lines.append("頭目 %s｜%s" % [leader.stats.display_name, POLICY_LABELS[Leadership.policy_of(leader)]])
		else:
			lines.append("沒有頭目")
	lines.append("住戶 %d / %d（在家 %d）" % [residents, building.max_occupants, at_home])
	lines.append(pantry)
	if building.floor_count > 1:
		lines.append(_floor_counts(building))
	lines.append("大門 %.0f / %.0f" % [building.door_hp, building.max_door_hp])
	if household.leader != null:
		lines.append("對頭目不滿 %d / %d 人" % [_unhappy(household), residents - 1])
	var feelings := PackedStringArray()
	for other: String in _names_of(household.grudges, SocialRules.GRUDGE_BITTER):
		feelings.append("和%s有仇" % Reasons.spaced(other))
	for other: String in _names_of(household.favours, SocialRules.FAVOUR_OWED):
		feelings.append("欠%s人情" % Reasons.spaced(other))
	if not feelings.is_empty():
		lines.append("｜".join(feelings))
	_inspector_details.text = "\n".join(lines)


## How many living people are on each floor, residents or not.
func _floor_counts(building: BuildingZone) -> String:
	var counts := PackedInt32Array()
	counts.resize(building.floor_count)
	for agent: Agent in agents:
		if not is_instance_valid(agent) or agent.stats.role == AgentStats.Role.ZOMBIE or agent.stats.hp <= 0.0:
			continue
		var f: int = building.floor_at(agent.position)
		if f >= 0:
			counts[f] += 1
	var parts := PackedStringArray()
	for f: int in range(counts.size()):
		parts.append("%d 樓 %d 人" % [f + 1, counts[f]])
	return "・".join(parts)


## Residents fed up enough to back somebody against the leader.
func _unhappy(household: Household) -> int:
	var count: int = 0
	for resident: Agent in household.residents:
		if resident != household.leader and is_instance_valid(resident) and resident.stats.grievance >= SocialRules.SUPPORT_GRIEVANCE:
			count += 1
	return count


## The two strongest feelings at or above `floor_value`, as building names.
func _names_of(feelings: Dictionary, floor_value: float) -> PackedStringArray:
	var ids: Array = feelings.keys().filter(func(id: int) -> bool: return feelings[id] >= floor_value)
	ids.sort_custom(func(a: int, b: int) -> bool: return feelings[a] > feelings[b])
	var names := PackedStringArray()
	for id: int in ids.slice(0, 2):
		for building: BuildingZone in life.town.buildings:
			if building.building_id == id:
				names.append(building.building_name)
	return names


func _format_action(agent: Agent, stats: AgentStats) -> String:
	if agent != null and agent.raid != null and stats.role != AgentStats.Role.ZOMBIE:
		return _format_raid(agent, agent.raid as RaidBoard.Raid)
	if agent != null and agent.frozen_for > 0.0 and stats.state_name == &"FLEE_TO_SHELTER":
		return "嚇得動不了"
	var state: String = STATE_LABELS.get(stats.state_name, String(stats.state_name))
	if agent == null or not TASK_LABELS.has(agent.task) or stats.state_name in PRESSING_STATES:
		return state
	var text: String = TASK_LABELS[agent.task]
	var bound_elsewhere: bool = agent.task_target != null and agent.task_target != agent.home and agent.current_building != agent.task_target
	if bound_elsewhere:
		text += " → " + agent.task_target.building_name
	return text


func _format_raid(agent: Agent, raid: RaidBoard.Raid) -> String:
	if agent in raid.defenders:
		return "守住家門"
	var leading: bool = agent == raid.captain
	if raid.phase == RaidBoard.Phase.FIGHTING:
		return "和%s打起來" % Reasons.spaced(raid.target.building_name)
	if raid.phase == RaidBoard.Phase.RETURNING:
		return "帶 %d 人回家" % (raid.party.size() - 1) if leading else "搶完回家"
	if leading:
		return "帶 %d 人去搶 %s" % [raid.party.size() - 1, raid.target.building_name]
	return "跟著去搶 %s" % raid.target.building_name


func _format_hunger(hunger: float) -> String:
	if hunger >= LifeRules.STARVING:
		return "快餓死（%d）" % int(hunger)
	if hunger >= LifeRules.WEAK:
		return "虛弱（%d）" % int(hunger)
	if hunger >= LifeRules.HUNGRY:
		return "挨餓（%d）" % int(hunger)
	return "吃得飽"


func _show_empty_inspector() -> void:
	_follow_button.disabled = true
	_inspector_header.text = "【個體觀察卡】"
	_inspector_title.text = "尚未選取個體"
	_inspector_details.text = "點擊場上像素小人以檢視狀態"


func _format_role(stats: AgentStats) -> String:
	if stats.role == AgentStats.Role.ZOMBIE:
		var mut_str: String = MUTATION_LABELS.get(stats.mutation, "普通")
		return "殭屍 (%s)" % mut_str
	var base: String = "武裝倖存者" if stats.role == AgentStats.Role.ARMED else "平民"
	if stats.is_converting:
		return "%s (轉化中)" % base
	if stats.is_infected:
		return "%s (已感染)" % base
	return base


func _on_follow_pressed() -> void:
	if _inspected_agent == null or not is_instance_valid(_inspected_agent) or _inspected_agent.is_queued_for_deletion():
		_inspected_agent = null
		_show_empty_inspector()
		return
	var bus := _get_sim_events()
	if bus != null:
		bus.camera_follow_requested.emit(_inspected_agent)


func _get_sim_events() -> SimEventsBus:
	var main_loop: MainLoop = Engine.get_main_loop()
	if main_loop is SceneTree:
		return (main_loop as SceneTree).root.get_node_or_null(^"SimEvents") as SimEventsBus
	return null
