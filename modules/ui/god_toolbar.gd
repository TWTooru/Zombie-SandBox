class_name GodToolbar
extends PanelContainer

## Bottom-centre row of god powers; it only remembers and announces which one is selected.

signal power_selected(power: int)

## Indexed by GodPowers.Power; the number key of each is its index + 1.
const LABELS: Array[String] = ["觀察", "聲響", "落雷", "武器", "醫藥", "送人", "感染", "修門", "破門"]

var selected: int = GodPowers.Power.OBSERVE

var _buttons: Array[Button] = []


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", 4)
	add_child(row)
	for power: int in range(LABELS.size()):
		var button := Button.new()
		button.text = LABELS[power]
		button.tooltip_text = "快捷鍵 %d" % (power + 1)
		button.toggle_mode = true
		button.focus_mode = Control.FOCUS_NONE
		button.pressed.connect(select.bind(power))
		row.add_child(button)
		_buttons.append(button)
	_buttons[selected].set_pressed_no_signal(true)


func select(power: int) -> void:
	if power < 0 or power >= _buttons.size():
		return
	selected = power
	for i: int in range(_buttons.size()):
		_buttons[i].set_pressed_no_signal(i == power)
	power_selected.emit(power)
