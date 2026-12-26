class_name FloorButtons
extends HBoxContainer

## One button per floor; the whole town is looked at one floor at a time.

signal floor_chosen(floor_index: int)

var _buttons: Array[Button] = []


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_theme_constant_override("separation", 4)
	for i: int in range(UpperFloors.MAX_FLOORS):
		var btn := Button.new()
		btn.text = "%d樓" % (i + 1)
		btn.tooltip_text = "E 上一層，Q 下一層"
		btn.toggle_mode = true
		btn.focus_mode = Control.FOCUS_NONE
		btn.pressed.connect(_on_pressed.bind(i))
		add_child(btn)
		_buttons.append(btn)
	show_floor(0)


func button(floor_index: int) -> Button:
	return _buttons[floor_index]


func pressed_floor() -> int:
	for i: int in range(_buttons.size()):
		if _buttons[i].button_pressed:
			return i
	return -1


func show_floor(floor_index: int) -> void:
	for i: int in range(_buttons.size()):
		_buttons[i].set_pressed_no_signal(i == floor_index)


func _on_pressed(floor_index: int) -> void:
	show_floor(floor_index)  # pressing the current floor again leaves it pressed
	floor_chosen.emit(floor_index)
