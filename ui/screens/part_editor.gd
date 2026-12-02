class_name PartEditorScreen
extends Control
## Части показаний: добавить, переименовать, убрать, разбить текст. Черновик — в user://.


signal closed

var _data: Dictionary = {}
var _case_id := ""
var _rows: Array = []
var _index := 0
var _list: ItemList
var _core: TextEdit
var _parts: VBoxContainer
var _status: Label
var _part_id: LineEdit
var _part_name: LineEdit
var _part_type: LineEdit
var _part_value: LineEdit
var _lock_layer: LineEdit
var _lock_parts: LineEdit
var _reveal_layer: LineEdit
var _reveal_note: LineEdit
var _exact: CheckBox


func _ready() -> void:
	var loaded := CaseLoader.load_path(RulesEngine.CASE_PATH)
	_data = (loaded.get("data", {}) as Dictionary).duplicate(true) if loaded.get("data") is Dictionary else {}
	_case_id = str(_data.get("id", "blue_siren"))
	_rows = PartEditor.statements_of(_data)
	var backdrop := ColorRect.new()
	backdrop.color = NoirTheme.INK
	UiWidgets.fill(backdrop)
	add_child(backdrop)
	var margin := MarginContainer.new()
	UiWidgets.fill(margin)
	margin.add_theme_constant_override("margin_left", 28)
	margin.add_theme_constant_override("margin_right", 28)
	margin.add_theme_constant_override("margin_top", 20)
	margin.add_theme_constant_override("margin_bottom", 20)
	add_child(margin)
	var box := VBoxContainer.new()
	box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	box.add_theme_constant_override("separation", 8)
	margin.add_child(box)
	var title := UiWidgets.label("Части показаний", "PartTitle")
	title.add_theme_font_size_override("font_size", 28)
	title.add_theme_color_override("font_color", NoirTheme.GOLD)
	box.add_child(title)
	_list = ItemList.new()
	_list.name = "StatementList"
	_list.custom_minimum_size = Vector2(0, 160)
	_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	for row in _rows:
		if row is Dictionary:
			_list.add_item("%s — %s" % [str((row as Dictionary).get("id", "")), str((row as Dictionary).get("text", ""))])
	_list.item_selected.connect(_select)
	box.add_child(_list)
	_core = TextEdit.new()
	_core.name = "CoreText"
	_core.custom_minimum_size = Vector2(0, 72)
	_core.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	box.add_child(_core)
	_parts = VBoxContainer.new()
	_parts.name = "PartList"
	box.add_child(_parts)
	var add := HBoxContainer.new()
	add.add_theme_constant_override("separation", 6)
	_part_id = _field(add, "PartId", "id")
	_part_name = _field(add, "PartName", "имя")
	_part_type = _field(add, "PartType", "тип")
	_part_value = _field(add, "PartValue", "значение")
	box.add_child(add)
	box.add_child(_button("Добавить часть", "AddPartButton", _add_part))
	var lock := HBoxContainer.new()
	lock.add_theme_constant_override("separation", 6)
	_lock_layer = _field(lock, "LockLayer", "слой")
	_lock_parts = _field(lock, "LockParts", "нужные части через запятую")
	_exact = CheckBox.new()
	_exact.name = "ExactTime"
	_exact.text = "точное время"
	lock.add_child(_exact)
	box.add_child(lock)
	box.add_child(_button("Записать нужные части в замок", "SaveLockButton", _save_lock))
	var reveal := HBoxContainer.new()
	reveal.add_theme_constant_override("separation", 6)
	_reveal_layer = _field(reveal, "RevealLayer", "слой")
	_reveal_note = _field(reveal, "RevealNote", "улика раскрыла: правда, без «выдумал»")
	box.add_child(reveal)
	box.add_child(_button("Записать строку «улика раскрыла»", "SaveRevealButton", _save_reveal))
	var tools := HBoxContainer.new()
	tools.add_theme_constant_override("separation", 8)
	tools.add_child(_button("Разбить на части", "SplitButton", _split_local))
	tools.add_child(_button("Спросить помощника", "AssistButton", _ask_assistant))
	tools.add_child(_button("Сохранить черновик", "SaveDraftButton", _save_draft))
	tools.add_child(_button("Назад", "ClosePartsButton", func() -> void: closed.emit()))
	box.add_child(tools)
	_status = UiWidgets.label("", "PartStatus")
	box.add_child(_status)
	if _list.item_count > 0:
		_list.select(0)
		_select(0)


func _select(index: int) -> void:
	_index = index
	if index < 0 or index >= _rows.size():
		return
	var row: Dictionary = _rows[index]
	_core.text = str(row.get("text", ""))
	_fill_parts(row.get("parts", []))


func _fill_parts(parts) -> void:
	for child in _parts.get_children():
		child.queue_free()
	if parts is not Array:
		return
	for part in parts:
		if not (part is Dictionary):
			continue
		var body: Dictionary = part
		var line := HBoxContainer.new()
		var label := Label.new()
		label.text = "%s · %s · %s: %s" % [str(body.get("id", "")), str(body.get("name", "")), str(body.get("type", "")), str(body.get("value", ""))]
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		line.add_child(label)
		var rename := Button.new()
		rename.text = "Имя"
		rename.pressed.connect(_rename.bind(str(body.get("id", ""))))
		line.add_child(rename)
		var remove := Button.new()
		remove.text = "Убрать"
		remove.pressed.connect(_remove.bind(str(body.get("id", ""))))
		line.add_child(remove)
		_parts.add_child(line)


func _add_part() -> void:
	var id := _current_id()
	var error := PartEditor.add_part(_data, id, _part_id.text, _part_name.text, _part_type.text, _part_value.text)
	_status.text = error if error != "" else "Часть добавлена. Поправьте, если имя не то."
	_reload(id)


func _rename(part_id: String) -> void:
	var id := _current_id()
	var error := PartEditor.rename_part(_data, id, part_id, _part_name.text if _part_name.text.strip_edges() != "" else part_id)
	_status.text = error if error != "" else "Имя части изменено."
	_reload(id)


func _remove(part_id: String) -> void:
	var id := _current_id()
	var error := PartEditor.remove_part(_data, id, part_id)
	_status.text = error if error != "" else "Часть убрана."
	_reload(id)


func _save_lock() -> void:
	var parts: Array = []
	for raw in _lock_parts.text.split(",", false):
		var piece := str(raw).strip_edges()
		if piece != "":
			parts.append(piece)
	var error := PartEditor.set_lock_parts(_data, _lock_layer.text.strip_edges(), _current_id(), parts, _exact.button_pressed)
	_status.text = error if error != "" else "Замок записан."


func _save_reveal() -> void:
	var error := PartEditor.set_reveal_note(_data, _reveal_layer.text.strip_edges(), _reveal_note.text)
	_status.text = error if error != "" else "Строка «улика раскрыла» записана."


func _split_local() -> void:
	var id := _current_id()
	var draft := PartEditor.split_local(_core.text)
	var error := PartEditor.apply_split(_data, id, draft)
	_status.text = error if error != "" else "Черновое разбиение. Поправьте ядро и части."
	_reload(id)


func _ask_assistant() -> void:
	var settings := LLMConfig.load_settings()
	if settings.provider != "mock" and settings.api_key.strip_edges() == "":
		_status.text = "Нет ключа: разбиение останется черновым, его можно поправить вручную."
		_split_local()
		return
	var id := _current_id()
	var request := PartEditor.assistant_request(_core.text, settings.actor_model)
	var result: Dictionary = await LLM.client.generate(request)
	var body := ReplyCheck.read(result)
	if body.is_empty():
		_status.text = "Помощник не ответил. Осталось черновое разбиение."
		_split_local()
		return
	var error := PartEditor.apply_split(_data, id, body)
	_status.text = error if error != "" else "Помощник разбил текст. Поправьте, если ядро не то."
	_reload(id)


func _save_draft() -> void:
	var path := PartEditor.save_draft(_case_id, _data)
	_status.text = "Черновик сохранён." if path != "" else "Черновик не сохранился."


func _reload(statement_id: String) -> void:
	_rows = PartEditor.statements_of(_data)
	_list.clear()
	var pick := 0
	for index in _rows.size():
		var row: Dictionary = _rows[index]
		_list.add_item("%s — %s" % [str(row.get("id", "")), str(row.get("text", ""))])
		if str(row.get("id", "")) == statement_id:
			pick = index
	if _list.item_count > 0:
		_list.select(pick)
		_select(pick)


func _current_id() -> String:
	if _index < 0 or _index >= _rows.size():
		return ""
	return str((_rows[_index] as Dictionary).get("id", ""))


func _field(host: Node, node_name: String, hint: String) -> LineEdit:
	var field := LineEdit.new()
	field.name = node_name
	field.placeholder_text = hint
	field.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	host.add_child(field)
	return field


func _button(text: String, node_name: String, handler: Callable) -> Button:
	var button := UiWidgets.button(text, node_name)
	button.pressed.connect(handler)
	return button
