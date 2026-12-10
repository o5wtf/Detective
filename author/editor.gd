extends Control

const Work := preload("res://author/case_work.gd")
const PlayerLaunch := preload("res://author/player_launch.gd")
const SOURCE := "res://cases/blue_siren.json"

var work := Work.new()
var _cards: Array = []
var _selected := -1
var _list: ItemList
var _chain: VBoxContainer
var _properties: VBoxContainer
var _message: Label
var _document: Label
var _diagnostics: RichTextLabel
var _known: Label
var _file: FileDialog
var _file_task := ""
var _previews: Array[Dictionary] = []
var _preview_button: Button


func _ready() -> void:
	get_window().title = "Detective · Редактор дел"
	var page := VBoxContainer.new()
	page.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	page.offset_left = 16
	page.offset_top = 12
	page.offset_right = -16
	page.offset_bottom = -12
	page.add_theme_constant_override("separation", 10)
	add_child(page)

	var toolbar := HBoxContainer.new()
	page.add_child(toolbar)
	_button(toolbar, "Копия «Синей сирены»", _new_example, "CopyExample")
	_button(toolbar, "Открыть…", _choose.bind("open"), "OpenWork")
	_button(toolbar, "Сохранить черновик…", _choose.bind("save"), "SaveWork")
	_button(toolbar, "Экспортировать для игры…", _choose.bind("export"), "ExportGame")
	_preview_button = _button(toolbar, "Как видит игрок", _preview, "PlayerPreview")
	_preview_button.disabled = true
	_document = _label(page, "", 20)

	var columns := HBoxContainer.new()
	columns.size_flags_vertical = Control.SIZE_EXPAND_FILL
	columns.add_theme_constant_override("separation", 14)
	page.add_child(columns)
	var left := _column(columns, "Утверждения и легенды", 0.95)
	_list = ItemList.new()
	_list.name = "Cards"
	_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_list.item_selected.connect(_select)
	left.add_child(_list)
	_chain = _scroll_column(columns, "Что известно → что проверить → что откроется", 1.55)
	_properties = _scroll_column(columns, "Свойства карточки", 1.25)
	_message = _label(page, "Откройте дело v2 или сделайте копию примера.")
	_file = FileDialog.new()
	_file.access = FileDialog.ACCESS_FILESYSTEM
	_file.file_selected.connect(_file_selected)
	add_child(_file)
	set_process(false)
	_show_card()


func _preview() -> void:
	var run := PlayerLaunch.start(work, DisplayServer.get_name() == "headless")
	if run.has("error"):
		_message.text = str(run.error)
		return
	_previews.append(run)
	set_process(true)
	_message.text = "Запускаю отдельное окно игры."


func _process(_delta: float) -> void:
	for index in range(_previews.size() - 1, -1, -1):
		var run := _previews[index]
		if not OS.is_process_running(run.pid):
			if not run.get("ready", false):
				_message.text = "Просмотр не открылся. Проверьте импорт ресурсов Godot."
			PlayerLaunch.dispose(run)
			_previews.remove_at(index)
		elif not run.get("ready", false) and FileAccess.file_exists(str(run.root).path_join("preview.cfg")):
			var receipt := ConfigFile.new()
			if receipt.load(str(run.root).path_join("preview.cfg")) == OK and receipt.get_value("preview", "ready", false):
				run["ready"] = true
				_message.text = "Просмотр открыт в отдельном окне с чистым прогрессом."
	if _previews.is_empty():
		set_process(false)


func _new_example() -> void:
	load_source(SOURCE)


func load_source(path: String) -> bool:
	if not work.load_file(path):
		_message.text = "Не удалось открыть игровой JSON v2 или авторский черновик."
		return false
	if not path.ends_with(".author.json"):
		work.make_copy()
	_message.text = ""
	_reload_cards()
	return true


func _choose(task: String) -> void:
	if task != "open" and work.raw.is_empty():
		return
	_file_task = task
	_file.title = {"open": "Открыть дело", "save": "Сохранить авторский черновик", "export": "Экспорт для игры"}[task]
	_file.file_mode = FileDialog.FILE_MODE_OPEN_FILE if task == "open" else FileDialog.FILE_MODE_SAVE_FILE
	_file.filters = PackedStringArray(["*.author.json;Авторский черновик"] if task == "save" else ["*.json;JSON"])
	_file.current_file = "" if task == "open" else str(work.raw.get("id", "draft")) + (".author.json" if task == "save" else ".json")
	_file.popup_centered_ratio(0.75)


func _file_selected(path: String) -> void:
	match _file_task:
		"open": load_source(path)
		"save":
			_message.text = "Черновик сохранён." if work.save_author(path) else "Не удалось сохранить .author.json."
		"export":
			if work.export_game(path):
				_message.text = "Игровой JSON экспортирован. Выберите его в игре через «Импорт черновика»."
			else:
				_message.text = "Экспорт не выполнен. Исправьте ошибки формата и выберите свободное имя %s.json." % str(work.raw.get("id", ""))
			_refresh_diagnostics()


func _reload_cards() -> void:
	_document.text = "%s   ·   %s" % [work.raw.get("title", ""), work.raw.get("id", "")]
	_cards = work.cards()
	_preview_button.disabled = false
	_list.clear()
	for card in _cards:
		var caption := _card_caption(card)
		_list.add_item(caption)
		_list.set_item_tooltip(_list.item_count - 1, caption + "\n" + str(card.id))
	_selected = 0 if not _cards.is_empty() else -1
	if _selected >= 0:
		_list.select(_selected)
	_show_card()


func _select(index: int) -> void:
	_selected = index
	_show_card()


func _show_card() -> void:
	_clear(_chain)
	_clear(_properties)
	_diagnostics = null
	_known = null
	if _selected < 0:
		_label(_chain, "Выберите карточку дела.")
		return
	var card: Dictionary = _cards[_selected]
	var row: Dictionary = card.row
	_label(_properties, "%s · %s" % [card.person, card.id], 17)
	var text_owner: Dictionary = _text_owner(card)
	if text_owner.get("hide") != true:
		var field := TextEdit.new()
		field.name = "CardText"
		field.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
		field.custom_minimum_size.y = 105
		field.text = str(text_owner.get("text", text_owner.get("place", "")))
		field.text_changed.connect(func() -> void:
			text_owner["text"] = field.text
			if _known != null:
				_known.text = "Известно игроку   ·   " + field.text
			_list.set_item_text(_selected, _card_caption(card))
			_refresh_diagnostics())
		_properties.add_child(field)
	else:
		_label(_properties, "Скрывающая легенда без текста.")
	_label(_properties, "Откуда игрок догадается это проверить?")
	var note := TextEdit.new()
	note.name = "AuthorNote"
	note.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	note.custom_minimum_size.y = 95
	note.text = str(work.notes.get(card.id, ""))
	note.text_changed.connect(func() -> void: work.notes[card.id] = note.text)
	_properties.add_child(note)
	_diagnostics = RichTextLabel.new()
	_diagnostics.name = "Diagnostics"
	_diagnostics.fit_content = true
	_diagnostics.scroll_active = false
	_properties.add_child(_diagnostics)
	if card.layer:
		_show_layer(row)
	else:
		_known = _label(_chain, "Известно игроку   ·   " + _text_of(card), 17)
		_label(_chain, "Факт может стать ключом после проверки реплики и записи в блокнот.")
	_refresh_diagnostics()


func _show_layer(row: Dictionary) -> void:
	_known = _label(_chain, "Известно игроку   ·   " + _text_of(_cards[_selected]), 17)
	_label(_chain, "Что проверить", 17)
	var lock: Variant = row.get("lock")
	if lock is Array:
		for index in lock.size():
			if lock[index] is Array:
				_show_way(lock, index)
	else:
		_label(_chain, "Неснимаемый слой. Условий нет.")
	_button(_chain, "+ Альтернативный путь", func() -> void:
		if row.get("lock") is not Array:
			row["lock"] = []
		row.lock.append([{"evidence": "", "require_show": true}])
		_show_card())
	_label(_chain, "Что откроется", 17)
	_label(_chain, str(row.get("reveal_note", row.get("break_note", ""))))
	var target: Variant = row.get("target")
	var ids: Variant = target.get("ids") if target is Dictionary else []
	for item in _cards:
		if ids is Array and ids.has(item.id):
			_label(_chain, "• " + _text_of(item))
	for sub in work.rows(row.get("sub_layers")):
		if sub is Dictionary:
			_label(_chain, "Следующий слой · " + str(sub.get("id", "?")))


func _show_way(lock: Array, index: int) -> void:
	var way: Array = lock[index]
	var card := PanelContainer.new()
	card.add_theme_stylebox_override("panel", _panel())
	_chain.add_child(card)
	var body := VBoxContainer.new()
	card.add_child(body)
	var header := HBoxContainer.new()
	body.add_child(header)
	_label(header, "Путь %d · все условия" % (index + 1))
	_button(header, "Удалить путь", func() -> void:
		lock.remove_at(index)
		_show_card(), "RemovePath%d" % index)
	for condition_index in way.size():
		if way[condition_index] is Dictionary:
			_show_condition(body, way, condition_index)
	_button(body, "+ Условие", func() -> void:
		way.append({"evidence": "", "require_show": true})
		_show_card())


func _show_condition(body: VBoxContainer, way: Array, index: int) -> void:
	var condition: Dictionary = way[index]
	var row := HBoxContainer.new()
	body.add_child(row)
	var kind := OptionButton.new()
	kind.add_item("Улика найдена · можно назвать")
	kind.add_item("Улика предъявлена")
	kind.add_item("Показание пересказано")
	kind.select(2 if condition.has("statement") else (1 if condition.get("require_show", false) else 0))
	row.add_child(kind)
	var reference := LineEdit.new()
	reference.name = "ConditionId"
	reference.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	reference.placeholder_text = "ID"
	reference.text = str(condition.get("statement", condition.get("evidence", "")))
	row.add_child(reference)
	var caption := _label(body, _condition_caption(condition))
	kind.item_selected.connect(func(choice: int) -> void:
		condition.erase("statement" if choice < 2 else "evidence")
		if choice < 2:
			condition["evidence"] = reference.text
			condition["require_show"] = choice == 1
		else:
			condition.erase("require_show")
			condition["statement"] = reference.text
		caption.text = _condition_caption(condition)
		_refresh_diagnostics())
	reference.text_changed.connect(func(value: String) -> void:
		condition["statement" if kind.selected == 2 else "evidence"] = value
		caption.text = _condition_caption(condition)
		_refresh_diagnostics())
	_button(row, "×", func() -> void:
		way.remove_at(index)
		_show_card())


func _text_owner(card: Dictionary) -> Dictionary:
	var owner: Variant = card.row.get("legend") if card.layer else card.row
	return owner if owner is Dictionary else {}


func _text_of(card: Dictionary) -> String:
	var owner := _text_owner(card)
	return str(owner.get("text", owner.get("place", "Факт скрыт")))


func _card_caption(card: Dictionary) -> String:
	return "%s · %s · %s" % [card.person, "Ложь" if card.layer else "Факт", _text_of(card)]


func _condition_caption(condition: Dictionary) -> String:
	var id := str(condition.get("statement", condition.get("evidence", "")))
	if condition.has("statement"):
		for card in _cards:
			if card.id == id:
				return "%s · %s" % [card.person, _text_of(card)]
	else:
		for ev in work.rows(work.raw.get("evidence")):
			if ev is Dictionary and ev.get("id") == id:
				return str(ev.get("title", id))
	return "Ссылка · " + id


func _refresh_diagnostics() -> void:
	if _diagnostics == null:
		return
	var verdict := work.check()
	var lines := PackedStringArray()
	for error in verdict.get("errors", []):
		lines.append("%s · %s" % [error.get("where"), error.get("what")])
	if not verdict.get("ok"):
		_diagnostics.text = "Ошибки формата\n" + "\n".join(lines) if not lines.is_empty() else "Нужна схема v2."
		return
	var play: Dictionary = verdict.play
	var current: Dictionary = _cards[_selected]
	lines.append("Формат v2 корректен.")
	if current.layer and current.row.get("lock") == null:
		lines.append("Этот слой намеренно неснимаем.")
	elif play.stuck_layers.has(current.id):
		lines.append("Разоблачение недостижимо по условиям дела.")
	if not play.ok:
		lines.append("Статически недостижимы: " + ", ".join(play.stuck_layers + play.stuck_evidence + play.stuck_statements))
	_diagnostics.text = "\n".join(lines)


func _column(host: Container, title: String, share: float) -> VBoxContainer:
	var box := VBoxContainer.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.size_flags_stretch_ratio = share
	host.add_child(box)
	_label(box, title, 18)
	return box


func _scroll_column(host: Container, title: String, share: float) -> VBoxContainer:
	var column := _column(host, title, share)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(scroll)
	var box := VBoxContainer.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(box)
	return box


func _label(host: Node, caption: String, size := 14) -> Label:
	var label := Label.new()
	label.text = caption
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_font_size_override("font_size", size)
	host.add_child(label)
	return label


func _button(host: Node, caption: String, action: Callable, id := "") -> Button:
	var button := Button.new()
	if id != "":
		button.name = id
	button.text = caption
	button.pressed.connect(action)
	host.add_child(button)
	return button


func _panel() -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = Color("282b34")
	box.set_content_margin_all(10)
	box.set_corner_radius_all(6)
	return box


func _clear(host: Node) -> void:
	for child in host.get_children():
		host.remove_child(child)
		child.queue_free()
