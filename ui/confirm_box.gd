class_name ConfirmBox
extends Control
## Окно подтверждения. Сначала в фокусе «Отмена»: случайный Enter ничего не удаляет.


signal decided(accepted: bool)

var _prompt: Label
var _cancel: Button
var _action: Button


func _ready() -> void:
	visible = false
	mouse_filter = Control.MOUSE_FILTER_STOP
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.55)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	UiWidgets.fill(dim)
	add_child(dim)
	var center := CenterContainer.new()
	UiWidgets.fill(center)
	add_child(center)
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(520, 0)
	center.add_child(panel)
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 20)
	margin.add_theme_constant_override("margin_right", 20)
	margin.add_theme_constant_override("margin_top", 16)
	margin.add_theme_constant_override("margin_bottom", 16)
	panel.add_child(margin)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 12)
	margin.add_child(box)
	_prompt = UiWidgets.label("", "ConfirmText")
	box.add_child(_prompt)
	_cancel = UiWidgets.button(UiStrings.CANCEL, "CancelButton")
	_cancel.pressed.connect(_choose.bind(false))
	box.add_child(_cancel)
	_action = UiWidgets.button("", "ConfirmButton")
	_action.pressed.connect(_choose.bind(true))
	box.add_child(_action)


func ask(prompt: String, action_text: String) -> void:
	_prompt.text = prompt
	_action.text = action_text
	visible = true
	_link_focus()
	_cancel.call_deferred("grab_focus")


func consume() -> bool:
	if not visible:
		return false
	_choose(false)
	return true


func _choose(accepted: bool) -> void:
	visible = false
	decided.emit(accepted)


func _link_focus() -> void:
	var cancel_path := _cancel.get_path()
	var action_path := _action.get_path()
	_cancel.focus_neighbor_top = action_path
	_cancel.focus_neighbor_bottom = action_path
	_cancel.focus_next = action_path
	_cancel.focus_previous = action_path
	_action.focus_neighbor_top = cancel_path
	_action.focus_neighbor_bottom = cancel_path
	_action.focus_next = cancel_path
	_action.focus_previous = cancel_path
