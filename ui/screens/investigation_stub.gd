extends Control

signal menu_pressed


func _ready() -> void:
	UiWidgets.fill(self)
	var backdrop := ColorRect.new()
	backdrop.color = NoirTheme.INK
	UiWidgets.fill(backdrop)
	add_child(backdrop)
	var center := CenterContainer.new()
	UiWidgets.fill(center)
	add_child(center)
	var box := VBoxContainer.new()
	box.custom_minimum_size = Vector2(560, 0)
	box.add_theme_constant_override("separation", 16)
	center.add_child(box)
	var title := UiWidgets.label(Game.case_title, "CaseTitle")
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 32)
	title.add_theme_color_override("font_color", NoirTheme.GOLD)
	var serif := NoirTheme.serif()
	if serif != null:
		title.add_theme_font_override("font", serif)
	box.add_child(title)
	var note := UiWidgets.label(UiStrings.STUB_NOTE, "StubNote")
	note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	note.add_theme_color_override("font_color", NoirTheme.MUTED)
	box.add_child(note)
	var menu := UiWidgets.button(UiStrings.TO_MENU, "ToMenuButton")
	menu.custom_minimum_size = Vector2(280, 52)
	menu.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	menu.pressed.connect(func() -> void: menu_pressed.emit())
	box.add_child(menu)
