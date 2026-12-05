extends Control

signal back_pressed
signal start_pressed
signal return_pressed

var case_path := "res://cases/blue_siren.json"
var from_case := false

var _columns: Container
var _left: Control
var _right: Control
var _card: Control
var _card_title: Label
var _card_kind: Label
var _card_text: Label
var _wide := true


func _ready() -> void:
	UiWidgets.fill(self)
	var loaded := CaseLoader.load_path(case_path)
	var data: Dictionary = loaded.get("data", {}) if loaded.get("data") is Dictionary else {}
	var backdrop := ColorRect.new()
	backdrop.color = NoirTheme.INK
	UiWidgets.fill(backdrop)
	add_child(backdrop)
	var margin := MarginContainer.new()
	UiWidgets.fill(margin)
	margin.add_theme_constant_override("margin_left", 36)
	margin.add_theme_constant_override("margin_right", 36)
	margin.add_theme_constant_override("margin_top", 24)
	margin.add_theme_constant_override("margin_bottom", 24)
	add_child(margin)
	var page := VBoxContainer.new()
	page.add_theme_constant_override("separation", 14)
	margin.add_child(page)
	var back := UiWidgets.button(UiStrings.BACK, "BackButton")
	back.custom_minimum_size = Vector2(160, 48)
	back.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	back.pressed.connect(func() -> void: back_pressed.emit())
	page.add_child(back)
	_columns = HBoxContainer.new()
	_columns.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_columns.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_columns.add_theme_constant_override("separation", 22)
	page.add_child(_columns)
	_left = _scroll(_briefing_column(data))
	_right = _scroll(_side_column(data))
	_columns.add_child(_left)
	_columns.add_child(_right)
	var start := UiWidgets.button(UiStrings.RETURN_CASE if from_case else UiStrings.START, "ReturnButton" if from_case else "StartButton")
	start.custom_minimum_size = Vector2(280, 52)
	start.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_gold(start)
	start.pressed.connect(func() -> void:
		if from_case:
			return_pressed.emit()
		else:
			start_pressed.emit()
	)
	page.add_child(start)
	_build_card()
	resized.connect(_apply_columns)
	_apply_columns()


func consume_back() -> bool:
	if _card != null and _card.visible:
		_card.visible = false
		return true
	return false


func _briefing_column(data: Dictionary) -> Control:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 14)
	var title := UiWidgets.label(str(data.get("title", "")), "CaseTitle")
	title.add_theme_font_size_override("font_size", 32)
	title.add_theme_color_override("font_color", NoirTheme.PAPER)
	var serif := NoirTheme.serif()
	if serif != null:
		title.add_theme_font_override("font", serif)
	box.add_child(title)
	var text := UiWidgets.label(str(data.get("briefing", "")), "BriefingText")
	box.add_child(text)
	return box


func _side_column(data: Dictionary) -> Control:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 14)
	box.add_child(_side_card(_evidence_block(data)))
	box.add_child(_side_card(_people_block(data)))
	return box


func _evidence_block(data: Dictionary) -> VBoxContainer:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	box.add_child(_heading(UiStrings.STARTING_EVIDENCE, "EvidenceHeading"))
	for ev in data.get("evidence", []):
		if not (ev is Dictionary):
			continue
		var body := ev as Dictionary
		if body.has("holder_fact") and body.get("holder_fact") != null:
			continue
		var type_name := str(body.get("type", ""))
		var title := "%s  %s" % [UiStrings.evidence_mark(type_name), str(body.get("title", ""))]
		var short := str(body.get("short_description", "")).strip_edges()
		if short != "":
			title = "%s\n%s" % [title, short]
		var button := UiWidgets.button(title, "Evidence_%s" % str(body.get("id", "ev")))
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		UiWidgets.fit_text_height(button)
		button.pressed.connect(_show_evidence.bind(body))
		box.add_child(button)
	return box


func _people_block(data: Dictionary) -> VBoxContainer:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	box.add_child(_heading(UiStrings.PARTICIPANTS, "PeopleHeading"))
	for ch in data.get("characters", []):
		if not (ch is Dictionary):
			continue
		var person := ch as Dictionary
		var line := UiWidgets.label(UiStrings.person_line(str(person.get("name", "")), str(person.get("role", ""))), "Person_%s" % str(person.get("id", "person")))
		box.add_child(line)
	return box


func _side_card(inner: Control) -> PanelContainer:
	var panel := PanelContainer.new()
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 14)
	margin.add_theme_constant_override("margin_right", 14)
	margin.add_theme_constant_override("margin_top", 12)
	margin.add_theme_constant_override("margin_bottom", 12)
	panel.add_child(margin)
	margin.add_child(inner)
	return panel


func _heading(text: String, node_name: String) -> Label:
	var label := UiWidgets.label(text, node_name)
	label.add_theme_color_override("font_color", NoirTheme.PAPER)
	label.add_theme_font_size_override("font_size", 18)
	return label


func _scroll(content: Control) -> ScrollContainer:
	var scroll := UiWidgets.scrolling(content)
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_stretch_ratio = 1.2
	return scroll


func _build_card() -> void:
	_card = PanelContainer.new()
	_card.name = "EvidenceCard"
	_card.visible = false
	_card.mouse_filter = Control.MOUSE_FILTER_STOP
	UiWidgets.fill(_card)
	add_child(_card)
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.45)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	UiWidgets.fill(dim)
	_card.add_child(dim)
	var center := CenterContainer.new()
	UiWidgets.fill(center)
	_card.add_child(center)
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(560, 0)
	center.add_child(panel)
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 20)
	margin.add_theme_constant_override("margin_right", 20)
	margin.add_theme_constant_override("margin_top", 16)
	margin.add_theme_constant_override("margin_bottom", 16)
	panel.add_child(margin)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	margin.add_child(box)
	_card_kind = UiWidgets.label("", "CardKind")
	_card_kind.add_theme_color_override("font_color", NoirTheme.MUTED)
	box.add_child(_card_kind)
	_card_title = UiWidgets.label("", "CardTitle")
	_card_title.add_theme_font_size_override("font_size", 24)
	_card_title.add_theme_color_override("font_color", NoirTheme.GOLD)
	box.add_child(_card_title)
	_card_text = UiWidgets.label("", "CardText")
	box.add_child(_card_text)
	var close := UiWidgets.button(UiStrings.CLOSE, "CardClose")
	close.pressed.connect(func() -> void: _card.visible = false)
	box.add_child(close)


func _show_evidence(ev: Dictionary) -> void:
	_card_kind.text = UiStrings.evidence_kind(str(ev.get("type", "")))
	_card_title.text = str(ev.get("title", ""))
	_card_text.text = str(ev.get("full_text", ""))
	_card.visible = true


func _apply_columns() -> void:
	var wide := UiLayout.mode_for_size(size) == "wide" or size.x < 2.0
	if wide == _wide and _columns != null:
		return
	_wide = wide
	var parent := _columns.get_parent()
	var index := _columns.get_index()
	_columns.remove_child(_left)
	_columns.remove_child(_right)
	var next: Container = HBoxContainer.new() if wide else VBoxContainer.new()
	next.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	next.size_flags_vertical = Control.SIZE_EXPAND_FILL
	next.add_theme_constant_override("separation", 22)
	parent.add_child(next)
	parent.move_child(next, index)
	_columns.queue_free()
	_columns = next
	_columns.add_child(_left)
	_columns.add_child(_right)


func _gold(button: Button) -> void:
	var box := StyleBoxFlat.new()
	box.bg_color = NoirTheme.GOLD
	box.set_corner_radius_all(6)
	box.content_margin_left = 18
	box.content_margin_right = 18
	box.content_margin_top = 10
	box.content_margin_bottom = 10
	button.add_theme_stylebox_override("normal", box)
	button.add_theme_stylebox_override("hover", box)
	button.add_theme_stylebox_override("pressed", box)
	button.add_theme_stylebox_override("focus", box)
	button.add_theme_color_override("font_color", NoirTheme.INK)
	button.add_theme_color_override("font_hover_color", NoirTheme.INK)
	button.add_theme_color_override("font_pressed_color", NoirTheme.INK)
