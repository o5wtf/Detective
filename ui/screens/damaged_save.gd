extends Control

signal menu_pressed
signal restarted
signal force_pressed

var case_path := ""
var reason := "corrupt"
var snapshot_slot := 0

var _confirm: ConfirmBox


func _ready() -> void:
	UiWidgets.fill(self)
	var backdrop := ColorRect.new()
	backdrop.color = NoirTheme.INK
	UiWidgets.fill(backdrop)
	add_child(backdrop)
	var center := CenterContainer.new()
	UiWidgets.fill(center)
	add_child(center)
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(640, 0)
	center.add_child(panel)
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 24)
	margin.add_theme_constant_override("margin_right", 24)
	margin.add_theme_constant_override("margin_top", 20)
	margin.add_theme_constant_override("margin_bottom", 20)
	panel.add_child(margin)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 14)
	margin.add_child(box)
	var title := UiWidgets.label(UiStrings.DAMAGED_TITLE, "TitleLabel")
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 28)
	title.add_theme_color_override("font_color", NoirTheme.PAPER)
	var serif := NoirTheme.serif()
	if serif != null:
		title.add_theme_font_override("font", serif)
	box.add_child(title)
	var line := UiWidgets.label(UiStrings.save_problem(reason), "ReasonLabel")
	line.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(line)
	var restart := UiWidgets.button(UiStrings.RESTART, "RestartButton")
	restart.pressed.connect(_ask_restart)
	box.add_child(restart)
	var menu := UiWidgets.button(UiStrings.TO_MAIN_MENU, "MenuButton")
	menu.pressed.connect(func() -> void: menu_pressed.emit())
	box.add_child(menu)
	if reason == "hash" and SettingsStore.load_current().developer:
		var force := UiWidgets.button(UiStrings.LOAD_ANYWAY, "ForceLoadButton")
		force.pressed.connect(func() -> void: force_pressed.emit())
		box.add_child(force)
	_confirm = ConfirmBox.new()
	_confirm.name = "RestartConfirm"
	UiWidgets.fill(_confirm)
	add_child(_confirm)
	_confirm.decided.connect(_on_restart)


func consume_back() -> bool:
	return _confirm != null and _confirm.consume()


func _ask_restart() -> void:
	_confirm.ask(UiStrings.RESTART_CONFIRM, UiStrings.RESTART)


func _on_restart(accepted: bool) -> void:
	if not accepted:
		return
	var data: Dictionary = CaseLoader.load_path(case_path).get("data", {})
	Game.restart_case(str(data.get("id", "")))
	restarted.emit()
