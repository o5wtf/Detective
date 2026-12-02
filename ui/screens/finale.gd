extends Control

signal menu_pressed
signal restarted

var case_path := ""

var _text: Label
var _confirm: ConfirmBox


func _ready() -> void:
	UiWidgets.fill(self)
	var loaded := CaseLoader.load_path(case_path)
	var data: Dictionary = loaded.get("data", {}) if loaded.get("data") is Dictionary else {}
	var finale: Dictionary = data.get("finale", {}) if data.get("finale") is Dictionary else {}
	var backdrop := ColorRect.new()
	backdrop.color = NoirTheme.INK
	UiWidgets.fill(backdrop)
	add_child(backdrop)
	var margin := MarginContainer.new()
	UiWidgets.fill(margin)
	margin.add_theme_constant_override("margin_left", 48)
	margin.add_theme_constant_override("margin_right", 48)
	margin.add_theme_constant_override("margin_top", 28)
	margin.add_theme_constant_override("margin_bottom", 28)
	add_child(margin)
	var page := VBoxContainer.new()
	page.add_theme_constant_override("separation", 14)
	margin.add_child(page)
	var title := UiWidgets.label(UiStrings.VICTORY, "TitleLabel")
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 36)
	title.add_theme_color_override("font_color", NoirTheme.GOLD)
	var serif := NoirTheme.serif()
	if serif != null:
		title.add_theme_font_override("font", serif)
	page.add_child(title)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	page.add_child(scroll)
	_text = UiWidgets.label(str(finale.get("final_text", "")), "FinalText")
	scroll.add_child(_text)
	UiWidgets.follow_width(scroll, _text)
	var menu := UiWidgets.button(UiStrings.TO_MAIN_MENU, "MenuButton")
	menu.custom_minimum_size = Vector2(280, 48)
	menu.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	menu.pressed.connect(func() -> void: menu_pressed.emit())
	page.add_child(menu)
	var restart := UiWidgets.button(UiStrings.RESTART, "RestartButton")
	restart.custom_minimum_size = Vector2(280, 48)
	restart.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	restart.pressed.connect(_ask_restart)
	page.add_child(restart)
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
