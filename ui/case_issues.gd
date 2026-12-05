class_name CaseIssues
extends Control
## Окно «Дело не открывается»: где и что. Кнопки редактора нет (UI_V2 §11.2).


var _rows: VBoxContainer
var _note: Label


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
	panel.custom_minimum_size = Vector2(640, 0)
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
	var title := UiWidgets.label(UiStrings.CASE_WONT_OPEN, "TitleLabel")
	title.add_theme_font_size_override("font_size", 26)
	title.add_theme_color_override("font_color", NoirTheme.PAPER)
	var serif := NoirTheme.serif()
	if serif != null:
		title.add_theme_font_override("font", serif)
	box.add_child(title)
	_note = UiWidgets.label("", "NoteLabel")
	_note.add_theme_color_override("font_color", NoirTheme.MUTED)
	_note.visible = false
	box.add_child(_note)
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 16)
	var where_head := UiWidgets.label(UiStrings.WHERE, "WhereHeader")
	where_head.add_theme_color_override("font_color", NoirTheme.MUTED)
	where_head.custom_minimum_size = Vector2(220, 0)
	header.add_child(where_head)
	var what_head := UiWidgets.label(UiStrings.WHAT, "WhatHeader")
	what_head.add_theme_color_override("font_color", NoirTheme.MUTED)
	header.add_child(what_head)
	box.add_child(header)
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(0, 280)
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	box.add_child(scroll)
	_rows = VBoxContainer.new()
	_rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_rows.add_theme_constant_override("separation", 8)
	scroll.add_child(_rows)
	UiWidgets.follow_width(scroll, _rows)
	var close := UiWidgets.button(UiStrings.CLOSE, "CloseButton")
	close.pressed.connect(hide_issues)
	box.add_child(close)


func open(rows: Array, note: String = "") -> void:
	visible = true
	_note.text = note
	_note.visible = note.strip_edges() != ""
	for child in _rows.get_children():
		child.free()
	for row in rows:
		if not (row is Dictionary):
			continue
		var line := HBoxContainer.new()
		line.add_theme_constant_override("separation", 16)
		line.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var where := UiWidgets.label(str((row as Dictionary).get("where", "")))
		where.custom_minimum_size = Vector2(220, 0)
		where.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		line.add_child(where)
		var what := UiWidgets.label(str((row as Dictionary).get("what", "")))
		what.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		line.add_child(what)
		_rows.add_child(line)


func hide_issues() -> void:
	visible = false


func consume() -> bool:
	if not visible:
		return false
	visible = false
	return true
