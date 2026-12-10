extends Control

signal back_pressed
signal briefing_requested(path: String)
signal continue_requested(path: String)
signal finale_requested(path: String)
signal damaged_requested(path: String, reason: String)

var _list: VBoxContainer
var _import_button: Button
var _import_dialog: FileDialog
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
	title.add_theme_color_override("font_color", NoirTheme.PAPER)
	var serif := NoirTheme.serif()
	if serif != null:
		title.add_theme_font_override("font", serif)
	box.add_child(title)
	_import_button = UiWidgets.button("Импорт черновика", "ImportDraftButton")
	_import_button.pressed.connect(_pick_draft)
	box.add_child(_import_button)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	box.add_child(scroll)
	_list = VBoxContainer.new()
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list.add_theme_constant_override("separation", 10)
	scroll.add_child(_list)
	UiWidgets.follow_width(scroll, _list)
	_refresh_cases()
	_issues = CaseIssues.new()
	_issues.name = "CaseIssues"
	UiWidgets.fill(_issues)
	add_child(_issues)
	_confirm = ConfirmBox.new()
	_confirm.name = "RestartConfirm"
	UiWidgets.fill(_confirm)
	add_child(_confirm)
	_confirm.decided.connect(_on_restart)


func _refresh_cases() -> void:
	for child in _list.get_children():
		_list.remove_child(child)
		child.queue_free()
	for item in Game.case_list():
		_add_card(item)


func _pick_draft() -> void:
	_import_button.disabled = true
	var filters := PackedStringArray(["*.json;Дело Detective;application/json"])
	if OS.get_name() == "Android":
		var error := DisplayServer.file_dialog_show("Импорт черновика", "", "", false,
			DisplayServer.FILE_DIALOG_MODE_OPEN_FILE, filters, _native_selection, get_window().get_window_id())
		if error != OK:
			_import_button.disabled = false
			_issues.open([{"where": "Импорт черновика", "what": "Системный выбор файла недоступен."}])
		return
	if _import_dialog == null:
		_import_dialog = FileDialog.new()
		_import_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
		_import_dialog.access = FileDialog.ACCESS_FILESYSTEM
		_import_dialog.filters = filters
		_import_dialog.file_selected.connect(_import_selection)
		_import_dialog.canceled.connect(_import_selection.bind(""))
		add_child(_import_dialog)
	_import_dialog.popup_centered_ratio(0.7)


func _native_selection(accepted: bool, paths: PackedStringArray, _filter: int) -> void:
	if not accepted:
		_import_selection("")
	elif paths.size() == 1 and paths[0].begins_with("content://"):
		_import_selection(paths[0])
	else:
		_import_button.disabled = false
		_issues.open([{"where": "Импорт черновика", "what": "Системный выбор не вернул локальный документ."}])


func _import_selection(path: String) -> void:
	_import_button.disabled = false
	if path.is_empty():
		return
	var result := Game.import_draft(path)
	if not result.get("ok"):
		_issues.open(result.get("errors", []))
		return
	_refresh_cases()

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
	card.clip_contents = true
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.custom_minimum_size = Vector2(0, 76)
	var row := _row()
	_mount(card, row)
	row.add_child(_heading(str(item.get("title", case_id))))
	if ok:
		row.add_child(_pill(UiStrings.case_status(str(info.get("status", "new"))), false))
	else:
		var hint := _plain("⚠ %s" % UiStrings.CASE_BROKEN_HINT, "StatusLabel")
		hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		hint.add_theme_color_override("font_color", NoirTheme.GOLD)
		row.add_child(hint)
	card.pressed.connect(_open.bind(item, info))
	_list.add_child(card)


func _add_playing(item: Dictionary) -> void:
	var case_id := str(item.get("id", "case"))
	var line := HBoxContainer.new()
	line.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	line.add_theme_constant_override("separation", 12)
	var card := PanelContainer.new()
	card.name = "Case_%s" % case_id
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.custom_minimum_size = Vector2(0, 76)
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 12)
	margin.add_theme_constant_override("margin_right", 12)
	margin.add_theme_constant_override("margin_top", 10)
	margin.add_theme_constant_override("margin_bottom", 10)
	card.add_child(margin)
	var row := _row()
	margin.add_child(row)
	row.add_child(_heading(str(item.get("title", case_id))))
	row.add_child(_pill(UiStrings.CASE_PLAYING, true))
	line.add_child(card)
	var buttons := VBoxContainer.new()
	buttons.add_theme_constant_override("separation", 8)
	var resume := UiWidgets.button(UiStrings.CONTINUE, "ResumeButton")
	resume.custom_minimum_size = Vector2(200, 48)
	_gold(resume)
	resume.pressed.connect(func() -> void: continue_requested.emit(str(item.get("path", ""))))
	buttons.add_child(resume)
	var restart := UiWidgets.button(UiStrings.RESTART, "RestartButton")
	restart.custom_minimum_size = Vector2(200, 48)
	restart.pressed.connect(_ask_restart.bind(item))
	buttons.add_child(restart)
	line.add_child(buttons)
	_list.add_child(line)


func _row() -> HBoxContainer:
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 16)
	return row


## Кнопка сама детей не раскладывает: без якорей подпись с переносом
## получает нулевую ширину и рисуется столбиком за краем панели.
func _mount(host: Control, child: Control) -> void:
	child.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	child.offset_left = 16
	child.offset_top = 8
	child.offset_right = -16
	child.offset_bottom = -8
	child.mouse_filter = Control.MOUSE_FILTER_IGNORE
	host.add_child(child)


func _heading(text: String) -> Label:
	var heading := _plain(text, "CaseTitle")
	heading.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	heading.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	heading.add_theme_font_size_override("font_size", 22)
	heading.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	var serif := NoirTheme.serif()
	if serif != null:
		heading.add_theme_font_override("font", serif)
	return heading


func _plain(text: String, node_name: String) -> Label:
	var label := Label.new()
	label.name = node_name
	label.text = text
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.autowrap_mode = TextServer.AUTOWRAP_OFF
	label.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return label


func _pill(text: String, accent: bool) -> Control:
	var pill := PanelContainer.new()
	pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pill.size_flags_horizontal = Control.SIZE_SHRINK_END
	pill.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var style := StyleBoxFlat.new()
	style.bg_color = NoirTheme.GOLD if accent else Color("3a342c")
	style.set_corner_radius_all(14)
	style.content_margin_left = 14
	style.content_margin_right = 14
	style.content_margin_top = 6
	style.content_margin_bottom = 6
	pill.add_theme_stylebox_override("panel", style)
	var label := _plain(text, "StatusLabel")
	label.add_theme_color_override("font_color", NoirTheme.INK if accent else NoirTheme.PAPER)
	pill.add_child(label)
	return pill


func _gold(button: Button) -> void:
	var box := StyleBoxFlat.new()
	box.bg_color = NoirTheme.GOLD
	box.set_corner_radius_all(6)
	box.content_margin_left = 14
	box.content_margin_right = 14
	box.content_margin_top = 8
	box.content_margin_bottom = 8
	button.add_theme_stylebox_override("normal", box)
	button.add_theme_stylebox_override("hover", box)
	button.add_theme_stylebox_override("pressed", box)
	button.add_theme_color_override("font_color", NoirTheme.INK)
	button.add_theme_color_override("font_hover_color", NoirTheme.INK)
	button.add_theme_color_override("font_pressed_color", NoirTheme.INK)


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
