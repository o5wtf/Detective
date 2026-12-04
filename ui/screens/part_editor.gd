class_name PartEditorScreen
extends Control
## Фраза и время показания. Черновик — в user://.


signal closed

var _data: Dictionary = {}
var _case_id := ""
var _rows: Array = []
var _index := 0
var _list: ItemList
var _phrase: TextEdit
var _from: LineEdit
var _to: LineEdit
var _status: Label
var _reveal_layer: LineEdit
var _reveal_note: LineEdit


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
	var title := UiWidgets.label("Показания", "PartTitle")
	title.add_theme_font_size_override("font_size", 28)
	title.add_theme_color_override("font_color", NoirTheme.GOLD)
	box.add_child(title)
	_list = ItemList.new()
	_list.name = "StatementList"
	_list.custom_minimum_size = Vector2(0, 160)
	_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	for row in _rows:
		if row is Dictionary:
			_list.add_item(_caption(row))
	_list.item_selected.connect(_select)
	box.add_child(_list)
	_phrase = TextEdit.new()
	_phrase.name = "PhraseText"
	_phrase.custom_minimum_size = Vector2(0, 72)
	_phrase.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	box.add_child(_phrase)
	var times := HBoxContainer.new()
	times.add_theme_constant_override("separation", 6)
	_from = _field(times, "TimeFrom", "с или момент")
	_to = _field(times, "TimeTo", "по, если промежуток")
	box.add_child(times)
	box.add_child(_button("Записать фразу и время", "SavePhraseButton", _save_phrase))
	var reveal := HBoxContainer.new()
	reveal.add_theme_constant_override("separation", 6)
	_reveal_layer = _field(reveal, "RevealLayer", "слой")
	_reveal_note = _field(reveal, "RevealNote", "улика раскрыла: правда, без «выдумал»")
	box.add_child(reveal)
	box.add_child(_button("Записать строку «улика раскрыла»", "SaveRevealButton", _save_reveal))
	var tools := HBoxContainer.new()
	tools.add_theme_constant_override("separation", 8)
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
	_phrase.text = str(row.get("text", ""))
	_from.text = str(row.get("from", ""))
	_to.text = str(row.get("to", ""))


func _save_phrase() -> void:
	var id := _current_id()
	var phrase_error := PartEditor.set_phrase(_data, id, _phrase.text)
	if phrase_error != "":
		_status.text = phrase_error
		return
	var time_error := PartEditor.set_time(_data, id, _from.text, _to.text)
	_status.text = time_error if time_error != "" else "Фраза и время записаны."
	_reload(id)


func _save_reveal() -> void:
	var error := PartEditor.set_reveal_note(_data, _reveal_layer.text.strip_edges(), _reveal_note.text)
	_status.text = error if error != "" else "Строка «улика раскрыла» записана."


func _save_draft() -> void:
	var path := PartEditor.save_draft(_case_id, _data)
	_status.text = "Черновик сохранён." if path != "" else "Черновик не сохранился."


func _reload(statement_id: String) -> void:
	_rows = PartEditor.statements_of(_data)
	_list.clear()
	var pick := 0
	for index in _rows.size():
		var row: Dictionary = _rows[index]
		_list.add_item(_caption(row))
		if str(row.get("id", "")) == statement_id:
			pick = index
	if _list.item_count > 0:
		_list.select(pick)
		_select(pick)


func _caption(row: Dictionary) -> String:
	var when := str(row.get("from", ""))
	var finish := str(row.get("to", ""))
	if finish != "" and finish != when:
		when = "%s–%s" % [when, finish]
	if when == "":
		return "%s — %s" % [str(row.get("id", "")), str(row.get("text", ""))]
	return "%s · %s — %s" % [str(row.get("id", "")), when, str(row.get("text", ""))]


func _current_id() -> String:
	if _index < 0 or _index >= _rows.size():
		return ""
	return str((_rows[_index] as Dictionary).get("id", ""))


func _field(parent: HBoxContainer, node_name: String, placeholder: String) -> LineEdit:
	var field := LineEdit.new()
	field.name = node_name
	field.placeholder_text = placeholder
	field.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(field)
	return field


func _button(caption: String, node_name: String, call: Callable) -> Button:
	var button := UiWidgets.button(caption, node_name)
	button.pressed.connect(call)
	return button
