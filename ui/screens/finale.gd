extends Control

signal menu_pressed
signal restarted

var case_path := ""

var _text: Label
var _confirm: ConfirmBox
var _split: Container
var _picture: Control
var _copy: VBoxContainer
var _wide := true


func _ready() -> void:
	UiWidgets.fill(self)
	var backdrop := ColorRect.new()
	backdrop.color = NoirTheme.INK
	UiWidgets.fill(backdrop)
	add_child(backdrop)
	var margin := MarginContainer.new()
	UiWidgets.fill(margin)
	margin.add_theme_constant_override("margin_left", 36)
	margin.add_theme_constant_override("margin_right", 36)
	margin.add_theme_constant_override("margin_top", 28)
	margin.add_theme_constant_override("margin_bottom", 28)
	add_child(margin)
	_split = HBoxContainer.new()
	_split.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_split.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_split.add_theme_constant_override("separation", 28)
	margin.add_child(_split)
	_picture = Picture.new()
	_picture.name = "FinalePicture"
	_picture.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_picture.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_picture.size_flags_stretch_ratio = 4.0
	_picture.custom_minimum_size = Vector2(360, 0)
	_split.add_child(_picture)
	_copy = VBoxContainer.new()
	_copy.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_copy.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_copy.size_flags_stretch_ratio = 5.0
	_copy.add_theme_constant_override("separation", 14)
	_split.add_child(_copy)
	var loaded := CaseLoader.load_path(case_path)
	var data: Dictionary = loaded.get("data", {}) if loaded.get("data") is Dictionary else {}
	var finale: Dictionary = data.get("finale", {}) if data.get("finale") is Dictionary else {}
	var subtitle := UiWidgets.label(str(data.get("title", "")), "FinaleCase")
	subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	subtitle.add_theme_color_override("font_color", NoirTheme.MUTED)
	_copy.add_child(subtitle)
	var title := UiWidgets.label(UiStrings.VICTORY, "TitleLabel")
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 42)
	title.add_theme_color_override("font_color", NoirTheme.GOLD)
	var serif := NoirTheme.serif()
	if serif != null:
		title.add_theme_font_override("font", serif)
	_copy.add_child(title)
	var rule := CenterContainer.new()
	var line := ColorRect.new()
	line.custom_minimum_size = Vector2(220, 2)
	line.color = NoirTheme.GOLD
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rule.add_child(line)
	_copy.add_child(rule)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_copy.add_child(scroll)
	_text = UiWidgets.label(str(finale.get("final_text", "")), "FinalText")
	scroll.add_child(_text)
	UiWidgets.follow_width(scroll, _text)
	var actions := HFlowContainer.new()
	actions.alignment = FlowContainer.ALIGNMENT_CENTER
	actions.add_theme_constant_override("h_separation", 16)
	actions.add_theme_constant_override("v_separation", 10)
	var menu := UiWidgets.button(UiStrings.TO_MAIN_MENU, "MenuButton")
	menu.custom_minimum_size = Vector2(240, 48)
	_gold(menu)
	menu.pressed.connect(func() -> void: menu_pressed.emit())
	actions.add_child(menu)
	var restart := UiWidgets.button(UiStrings.RESTART, "RestartButton")
	restart.custom_minimum_size = Vector2(240, 48)
	_outline(restart)
	restart.pressed.connect(_ask_restart)
	actions.add_child(restart)
	_copy.add_child(actions)
	_confirm = ConfirmBox.new()
	_confirm.name = "RestartConfirm"
	UiWidgets.fill(_confirm)
	add_child(_confirm)
	_confirm.decided.connect(_on_restart)
	resized.connect(_layout)


func consume_back() -> bool:
	return _confirm != null and _confirm.consume()


func _layout() -> void:
	var wide := size.x < 2.0 or size.x >= 1000.0
	if wide == _wide and _picture.get_parent() == _split:
		_picture.custom_minimum_size = Vector2(360, 0) if wide else Vector2(0, 220)
		return
	_wide = wide
	var next: Container
	if wide:
		next = HBoxContainer.new()
	else:
		next = VBoxContainer.new()
	next.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	next.size_flags_vertical = Control.SIZE_EXPAND_FILL
	next.add_theme_constant_override("separation", 28)
	var parent := _split.get_parent()
	parent.add_child(next)
	parent.move_child(next, _split.get_index())
	_picture.reparent(next)
	_copy.reparent(next)
	_split.queue_free()
	_split = next
	_picture.custom_minimum_size = Vector2(360, 0) if wide else Vector2(0, 220)
	_picture.size_flags_vertical = Control.SIZE_EXPAND_FILL if wide else Control.SIZE_SHRINK_BEGIN
	_picture.size_flags_stretch_ratio = 4.0 if wide else 1.0


func _ask_restart() -> void:
	_confirm.ask(UiStrings.RESTART_CONFIRM, UiStrings.RESTART)


func _on_restart(accepted: bool) -> void:
	if not accepted:
		return
	var data: Dictionary = CaseLoader.load_path(case_path).get("data", {})
	Game.restart_case(str(data.get("id", "")))
	restarted.emit()


func _gold(button: Button) -> void:
	var box := StyleBoxFlat.new()
	box.bg_color = NoirTheme.GOLD
	box.set_corner_radius_all(6)
	box.content_margin_left = 16
	box.content_margin_right = 16
	box.content_margin_top = 8
	box.content_margin_bottom = 8
	button.add_theme_stylebox_override("normal", box)
	button.add_theme_stylebox_override("hover", box)
	button.add_theme_stylebox_override("pressed", box)
	button.add_theme_stylebox_override("focus", box)
	button.add_theme_color_override("font_color", NoirTheme.INK)
	button.add_theme_color_override("font_hover_color", NoirTheme.INK)
	button.add_theme_color_override("font_pressed_color", NoirTheme.INK)
	button.add_theme_color_override("font_focus_color", NoirTheme.INK)


func _outline(button: Button) -> void:
	var box := StyleBoxFlat.new()
	box.bg_color = Color("1a1814")
	box.border_color = NoirTheme.GOLD
	box.set_border_width_all(1)
	box.set_corner_radius_all(6)
	box.content_margin_left = 16
	box.content_margin_right = 16
	box.content_margin_top = 8
	box.content_margin_bottom = 8
	button.add_theme_stylebox_override("normal", box)
	button.add_theme_stylebox_override("hover", box)
	button.add_theme_stylebox_override("pressed", box)
	button.add_theme_stylebox_override("focus", box)
	button.add_theme_color_override("font_color", NoirTheme.PAPER)
	button.add_theme_color_override("font_hover_color", NoirTheme.PAPER)
	button.add_theme_color_override("font_pressed_color", NoirTheme.GOLD)


## Картинка финала появится в шаге 16.1. Пока — тёмный набросок на её месте.
class Picture extends Control:
	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		draw_rect(Rect2(Vector2.ZERO, size), Color("1a1612"))
		var shelf := Color("2a241c")
		var x := 16.0
		var top := 16.0
		var desk := size.y * 0.62
		while x < size.x - 20.0:
			draw_rect(Rect2(x, top, 26, maxf(desk - top - 8.0, 0.0)), shelf)
			var y := top + 14.0
			while y < desk - 10.0:
				draw_line(Vector2(x + 2, y), Vector2(x + 24, y), Color("4a4034"), 1.0)
				y += 20.0
			x += 34.0
		draw_rect(Rect2(0, desk, size.x, size.y - desk), Color("2c2418"))
		var lamp := Vector2(size.x * 0.34, desk - 8.0)
		draw_circle(lamp, 48, Color(0.77, 0.65, 0.45, 0.16))
		draw_circle(lamp, 16, NoirTheme.GOLD)
		draw_line(lamp, lamp + Vector2(0, 28), Color("8a7048"), 3.0)
		draw_rect(Rect2(size.x * 0.5, desk + 22, 72, 46), Color("d9cbb3"))
		draw_rect(Rect2(size.x * 0.66, desk + 30, 52, 38), Color("cbbfa6"))
