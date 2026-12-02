extends Control

signal back_pressed
signal briefing_requested(path: String)
signal continue_requested(path: String)
signal finale_requested(path: String)
signal damaged_requested(path: String, reason: String)

var _list: VBoxContainer
var _issues: CaseIssues
var _confirm: ConfirmBox
var _restart_path := ""
var _restart_id := ""


func _ready() -> void:
	UiWidgets.fill(self)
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
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 14)
	margin.add_child(box)
	var back := UiWidgets.button(UiStrings.BACK, "BackButton")
	back.custom_minimum_size = Vector2(160, 48)
	back.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	back.pressed.connect(func() -> void: back_pressed.emit())
	box.add_child(back)
	var title := UiWidgets.label(UiStrings.CASE_PICK, "TitleLabel")
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 36)
	title.add_theme_color_override("font_color", NoirTheme.GOLD)
	var serif := NoirTheme.serif()
	if serif != null:
		title.add_theme_font_override("font", serif)
	box.add_child(title)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	box.add_child(scroll)
	_list = VBoxContainer.new()
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list.add_theme_constant_override("separation", 10)
	scroll.add_child(_list)
	for item in CaseLoader.list_builtin():
		_add_card(item)
	_issues = CaseIssues.new()
	_issues.name = "CaseIssues"
	UiWidgets.fill(_issues)
	add_child(_issues)
	_confirm = ConfirmBox.new()
	_confirm.name = "RestartConfirm"
	UiWidgets.fill(_confirm)
	add_child(_confirm)
	_confirm.decided.connect(_on_restart)


func consume_back() -> bool:
	if _confirm != null and _confirm.consume():
		return true
	return _issues != null and _issues.consume()


func _add_card(item: Dictionary) -> void:
	var case_id := str(item.get("id", "case"))
	var ok := bool(item.get("ok", false))
	var info := {}
	if ok:
		info = Game.inspect(case_id, str(item.get("case_hash", "")))
		if str(info.get("status")) == "playing":
			_add_playing(item)
			return
	var card := Button.new()
	card.name = "Case_%s" % case_id
	card.alignment = HORIZONTAL_ALIGNMENT_LEFT
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.custom_minimum_size = Vector2(0, 76)
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_theme_constant_override("separation", 12)
	card.add_child(row)
	var words := VBoxContainer.new()
	words.mouse_filter = Control.MOUSE_FILTER_IGNORE
	words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(words)
	words.add_child(_heading(str(item.get("title", case_id))))
	var status := UiWidgets.label("", "StatusLabel")
	status.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if ok:
		status.text = UiStrings.case_status(str(info.get("status", "new")))
		status.add_theme_color_override("font_color", NoirTheme.MUTED)
	else:
		status.text = "⚠ %s" % UiStrings.CASE_BROKEN_HINT
		status.add_theme_color_override("font_color", NoirTheme.GOLD)
	words.add_child(status)
	card.pressed.connect(_open.bind(item, info))
	_list.add_child(card)


func _add_playing(item: Dictionary) -> void:
	var case_id := str(item.get("id", "case"))
	var card := PanelContainer.new()
	card.name = "Case_%s" % case_id
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 12)
	margin.add_theme_constant_override("margin_right", 12)
	margin.add_theme_constant_override("margin_top", 10)
	margin.add_theme_constant_override("margin_bottom", 10)
	card.add_child(margin)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	margin.add_child(box)
	box.add_child(_heading(str(item.get("title", case_id))))
	var status := UiWidgets.label(UiStrings.CASE_PLAYING, "StatusLabel")
	status.add_theme_color_override("font_color", NoirTheme.MUTED)
	box.add_child(status)
	var buttons := HBoxContainer.new()
	buttons.add_theme_constant_override("separation", 10)
	box.add_child(buttons)
	var resume := UiWidgets.button(UiStrings.CONTINUE, "ResumeButton")
	resume.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	resume.pressed.connect(func() -> void: continue_requested.emit(str(item.get("path", ""))))
	buttons.add_child(resume)
	var restart := UiWidgets.button(UiStrings.RESTART, "RestartButton")
	restart.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	restart.pressed.connect(_ask_restart.bind(item))
	buttons.add_child(restart)
	_list.add_child(card)


func _heading(text: String) -> Label:
	var heading := UiWidgets.label(text, "CaseTitle")
	heading.mouse_filter = Control.MOUSE_FILTER_IGNORE
	heading.add_theme_font_size_override("font_size", 20)
	var serif := NoirTheme.serif()
	if serif != null:
		heading.add_theme_font_override("font", serif)
	return heading


func _open(item: Dictionary, info: Dictionary) -> void:
	if not bool(item.get("ok", false)):
		_issues.open(item.get("errors", []))
		return
	var path := str(item.get("path", ""))
	match str(info.get("status", "new")):
		"solved":
			finale_requested.emit(path)
		"blocked":
			damaged_requested.emit(path, str(info.get("reason", "corrupt")))
		_:
			briefing_requested.emit(path)


func _ask_restart(item: Dictionary) -> void:
	_restart_path = str(item.get("path", ""))
	_restart_id = str(item.get("id", ""))
	_confirm.ask(UiStrings.RESTART_CONFIRM, UiStrings.RESTART)


func _on_restart(accepted: bool) -> void:
	if not accepted:
		return
	Game.restart_case(_restart_id)
	briefing_requested.emit(_restart_path)
