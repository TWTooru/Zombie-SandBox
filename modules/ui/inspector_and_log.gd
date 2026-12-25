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
}

const MUTATION_LABELS: Dictionary = {
	AgentStats.Mutation.NORMAL: "普通",
	AgentStats.Mutation.RUNNER: "狂奔種 (Runner)",
	AgentStats.Mutation.STALKER: "追蹤者 (Stalker)",
	AgentStats.Mutation.BRUTE: "重甲巨屍 (Brute)",
}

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

	var card_header := Label.new()
	card_header.text = "【個體觀察卡】"
	card_header.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card_header.modulate = Color(0.75, 0.86, 1.0, 1.0)
	header_hbox.add_child(card_header)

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
	if agent == null or not is_instance_valid(agent) or agent.is_queued_for_deletion():
		_inspected_agent = null
		_show_empty_inspector()
		return
	_inspected_agent = agent
	refresh_inspected_agent()


## Refreshes the inspector display for the currently selected agent, clearing safely if freed.
func refresh_inspected_agent() -> void:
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
	_inspector_title.text = "#%03d %s" % [stats.agent_id, stats.display_name]

	var role_str: String = _format_role(stats)
	var state_str: String = STATE_LABELS.get(stats.state_name, String(stats.state_name))
	var lines: PackedStringArray = PackedStringArray([
		"角色: %s | 狀態: %s" % [role_str, state_str],
		"生命: %.0f / %.0f | 擊殺: %d | 存活: %d 天" % [stats.hp, stats.max_hp, stats.kills, stats.days_survived],
	])
	if stats.role == AgentStats.Role.ARMED:
		lines.append("彈藥: %d / %d" % [stats.ammo, stats.max_ammo])
	lines.append("體能:%.2f 膽量:%.2f 技巧:%.2f 信任:%.2f" % [
		stats.fitness,
		stats.nerve,
		stats.skill,
		stats.trust,
	])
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


func _show_empty_inspector() -> void:
	_follow_button.disabled = true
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
