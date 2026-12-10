extends TestCase

const Work := preload("res://author/case_work.gd")
const EDITOR := preload("res://author/editor.tscn")
const SOURCE := "res://cases/blue_siren.json"
const HASH := "afa3b10f120bbf1561ad69c8d5fd7be5be6daf0629d428137ffe1478544a9430"
const LAYER := "malone_l_bar"
const BOOK := "ev_cloakbook"
const WITNESS := "a_e_mal_coat"
const PRIVATE_NOTE := "AUTHOR_PILOT_NOTE_007"


func test_no_op_and_editor_path_removal_preserve_other_data() -> void:
	var work := Work.new()
	assert_true(work.load_file(SOURCE))
	var same_id := "user://test_same_id.author.json"
	assert_true(work.save_author(same_id))
	assert_true(work.load_file(same_id))
	assert_eq(work.check().case_hash, HASH)
	assert_false(work.export_game("user://blue_siren.json"))
	DirAccess.remove_absolute(same_id)
	var editor := _open_editor()
	_press(editor, "CopyExample")
	var selected := _select(editor, LAYER)
	var old: Dictionary = selected.duplicate(true)
	assert_true(str(editor.work.raw.id).begins_with("pilot_"))
	_press(editor, "RemovePath1")
	var expected: Dictionary = old.duplicate(true)
	expected.lock.remove_at(1)
	assert_eq(selected, expected)
	var note := editor.find_child("AuthorNote", true, false) as TextEdit
	note.text = PRIVATE_NOTE
	if not editor.work.notes.has(LAYER):
		note.text_changed.emit()
	var path := "user://" + str(editor.work.raw.id) + ".json"
	var author_path := path.get_basename() + ".author.json"
	assert_true(editor.work.save_author(author_path))
	var reopened := Work.new()
	assert_true(reopened.load_file(author_path))
	assert_eq(reopened.notes.get(LAYER), PRIVATE_NOTE)
	assert_eq(reopened.raw, editor.work.raw)
	assert_true(reopened.export_game(path))
	assert_false(reopened.export_game(path), "не заменяет существующий экспорт")
	assert_false(FileAccess.get_file_as_string(path).contains(PRIVATE_NOTE))
	assert_true(CaseLoader.load_path(path).ok)
	DirAccess.remove_absolute(path)
	DirAccess.remove_absolute(author_path)
	editor.free()

	var source: Dictionary = CaseLoader.load_path(SOURCE).data
	var rules := RulesEngine.new(source)
	assert_true(_retell(rules).has(LAYER))
	assert_true(_show_book(rules).has(LAYER))
	assert_eq(CaseLoader.load_path(SOURCE).case_hash, HASH)


func test_format_error_and_unreachable_layer_are_different() -> void:
	var editor := _open_editor()
	_press(editor, "CopyExample")
	var row := _select(editor, LAYER)
	var reference := editor.find_child("ConditionId", true, false) as LineEdit
	reference.text = "unknown_book_for_test"
	reference.text_changed.emit(reference.text)
	var message := editor.find_child("Diagnostics", true, false) as RichTextLabel
	assert_true(message.text.contains("Ошибки формата"))
	assert_true(message.text.contains(LAYER))
	var path := "user://test_broken.author.json"
	assert_true(editor.work.save_author(path))
	assert_true(editor.work.load_file(path))
	assert_false(editor.work.export_game("user://" + str(editor.work.raw.id) + ".json"))
	DirAccess.remove_absolute(path)
	editor._reload_cards()
	row = _select(editor, LAYER)
	var malone: Dictionary = editor.work.raw.characters[0]
	malone.facts.append({"id": "pilot_gate_fact", "text": "Предмет доступен только после доказательства."})
	malone.layers.append({
		"id": "pilot_gate_layer", "target": {"type": "fact", "ids": ["pilot_gate_fact"]},
		"legend": {"hide": true}, "lie_motive": "Не хочет показывать вещь.",
		"lock": [[{"evidence": "pilot_gate_item", "require_show": true}]],
	})
	editor.work.raw.evidence.append({
		"id": "pilot_gate_item", "type": "item", "title": "Запертый предмет", "short_description": "Проверка.",
		"full_text": "Тестовая заведомо недостижимая улика.", "holder_fact": "pilot_gate_fact",
	})
	row.lock = [[{"evidence": "pilot_gate_item", "require_show": true}]]
	editor._refresh_diagnostics()
	assert_true(editor.work.check().ok, "структурно корректный циклический замок")
	assert_true(editor.work.check().play.stuck_layers.has(LAYER))
	message = editor.find_child("Diagnostics", true, false) as RichTextLabel
	assert_true(message.text.contains("Разоблачение недостижимо"))
	assert_false(message.text.contains("Ошибки формата"))
	editor.free()


func test_import_rejects_bad_input_and_never_overwrites_ids_or_saves() -> void:
	var before := TestCaseImport.list_cases().size()
	var path := "user://pilot_invalid_source.json"
	for broken in ["{", "{}", '{"schema_version": 1}', FileAccess.get_file_as_string(SOURCE).replace('"blue_siren"', '"../blue_siren"')]:
		_write(path, broken)
		assert_false(Game.import_draft(path).get("ok", false))
	_write(path, "x".repeat(TestCaseImport.MAX_BYTES + 1))
	assert_false(Game.import_draft(path).get("ok", false))
	DirAccess.remove_absolute(path)
	assert_true(Game.import_draft("").is_empty())
	assert_eq(TestCaseImport.list_cases().size(), before)
	var first := Game.import_draft(SOURCE)
	assert_true(first.ok)
	assert_true(SaveState.write_state(first.id, str(CaseLoader.load_path(first.path).case_hash), RulesEngine.load_path(first.path).fresh_state()))
	var disk := FileAccess.get_file_as_bytes(first.path)
	var saved := FileAccess.get_file_as_bytes(SaveState.slot_path(first.id))
	var change: Dictionary = CaseLoader.load_path(first.path).data
	change.title = "Изменённая копия"
	_write(path, JSON.stringify(change))
	var second := Game.import_draft(path)
	assert_true(second.ok and second.id != first.id and second.id != "blue_siren")
	assert_false(SaveState.has_save(second.id))
	assert_eq(FileAccess.get_file_as_bytes(first.path), disk)
	assert_eq(FileAccess.get_file_as_bytes(SaveState.slot_path(first.id)), saved)
	assert_eq(CaseLoader.load_path(SOURCE).case_hash, HASH)
	DirAccess.remove_absolute(path)
	_remove_import(first)
	_remove_import(second)


func test_editor_copy_is_selectable_and_book_breaks_alibi_in_game() -> void:
	begin_async()
	var editor := _open_editor()
	_press(editor, "CopyExample")
	_select(editor, LAYER)
	_press(editor, "RemovePath1")
	editor.work.notes[LAYER] = PRIVATE_NOTE
	var path := "user://" + str(editor.work.raw.id) + ".json"
	assert_true(editor.work.export_game(path))
	editor.free()
	var rules := RulesEngine.load_path(path)
	assert_false(_retell(rules).has(LAYER))
	assert_true(_show_book(rules).has(LAYER))

	var config := FileAccess.get_file_as_string(SettingsStore.PATH) if FileAccess.file_exists(SettingsStore.PATH) else ""
	var blue_path := SaveState.slot_path("blue_siren")
	var made_blue := not SaveState.has_save("blue_siren")
	if made_blue:
		assert_true(SaveState.write_state("blue_siren", HASH, RulesEngine.load_path(SOURCE).fresh_state()))
	var blue_before := FileAccess.get_file_as_bytes(blue_path)
	Game.clear_party()
	SettingsStore.save_value("llm", "provider", "mock")
	SettingsStore.save_value("voice", "enabled", false)
	SettingsStore.save_value("mic", "enabled", false)
	LLM.reload_client()
	Speaker.apply_settings()
	var tree := Engine.get_main_loop() as SceneTree
	var main := (load("res://src/main.tscn") as PackedScene).instantiate()
	tree.root.add_child(main)
	await tree.process_frame
	_press(main._screen, "CasePickButton")
	var picker: Control = main._screen
	var imports_before := TestCaseImport.list_cases().size()
	picker._native_selection(false, PackedStringArray(), 0)
	assert_eq(TestCaseImport.list_cases().size(), imports_before)
	_press(picker, "ImportDraftButton")
	picker._import_dialog.canceled.emit()
	assert_false(picker._import_button.disabled)
	picker._import_dialog.hide()
	_press(picker, "ImportDraftButton")
	picker._import_dialog.file_selected.emit(path)
	var imported: Dictionary = {}
	for row in TestCaseImport.list_cases():
		if str(row.title).contains(str(CaseLoader.load_path(path).data.title)):
			imported = row
	assert_false(imported.is_empty())
	assert_false(SaveState.has_save(imported.id))
	_press(picker, "Case_" + str(imported.id))
	_press(main._screen, "StartButton")
	assert_eq(Game.case_id, imported.id)
	assert_eq(main._place, "investigation")

	_press(main._screen, "Person_agnes")
	var client := LLM.client as MockLLMClient
	var checker := Game._checker_client() as MockLLMClient
	client.enqueue({"ok": true, "json": {"reply": "Вот гардеробная книга. Могу показать запись.", "remark": ""}})
	checker.enqueue({"ok": true, "json": {"statements": [], "handover": [BOOK], "confessed": []}})
	var field := main._screen.find_child("QuestionField", true, false) as TextEdit
	field.text = "Покажите гардеробную книгу."
	_press(main._screen, "SendButton")
	await _frames(4)
	assert_true(Game.party_state().opened_evidence.has(BOOK))
	_press(main._screen, "Person_malone")
	assert_false(Game.party_state().characters.malone.removed_layers.has(LAYER))
	client.enqueue({"ok": true, "json": {"reply": "Ладно, я тогда отлучился.", "remark": ""}})
	checker.enqueue({"ok": true, "json": {"statements": [], "handover": [], "confessed": []}})
	_press(main._screen, "PresentEvidenceButton")
	_press(main._screen, "Pick_" + BOOK)
	await _frames(4)
	assert_true(Game.party_state().characters.malone.removed_layers.has(LAYER))
	assert_eq(client.calls.size(), 2)
	assert_false(JSON.stringify(client.calls).contains(PRIVATE_NOTE))
	assert_false(JSON.stringify(Game.party_state()).contains(PRIVATE_NOTE))
	assert_eq(FileAccess.get_file_as_bytes(blue_path), blue_before)
	assert_eq(CaseLoader.load_path(SOURCE).case_hash, HASH)
	main.show_menu()
	_press(main._screen, "ContinueButton")
	assert_eq(main._place, "investigation")
	assert_eq(Game.case_id, imported.id)
	assert_true(Game.party_state().characters.malone.removed_layers.has(LAYER))
	main.free()
	Game.clear_party()
	if made_blue:
		SaveState.discard("blue_siren")
	_remove_import(imported)
	DirAccess.remove_absolute(path)
	if config.is_empty():
		DirAccess.remove_absolute(SettingsStore.PATH)
	else:
		_write(SettingsStore.PATH, config)
	SettingsStore.invalidate_cache()
	LLMConfig.invalidate_cache()
	LLM.reload_client()
	Speaker.apply_settings()
	end_async()


func test_player_preview_launches_fresh_processes_from_current_draft() -> void:
	var editor := _open_editor()
	var original_path := SaveState.slot_path("blue_siren")
	var original_save := FileAccess.get_file_as_bytes(original_path) if FileAccess.file_exists(original_path) else PackedByteArray()
	var source_bytes := FileAccess.get_file_as_bytes(SOURCE)
	_press(editor, "CopyExample")
	var layer := _select(editor, LAYER)
	_press(editor, "RemovePath1")
	editor.work.notes[LAYER] = PRIVATE_NOTE
	_press(editor, "PlayerPreview")
	var first := await _preview_profile(editor)
	assert_false(first.is_empty(), "первый процесс открыл экран допроса и сохранил партию")
	var first_save := _check_preview(first, editor.work.raw, layer)
	if not first_save.is_empty():
		_write(first_save, "test progress from the first window")
	editor.work.raw.title = "Несохранённая правка перед повтором"
	_press(editor, "PlayerPreview")
	var second := await _preview_profile(editor)
	assert_false(second.is_empty(), "второй процесс открыл экран допроса и сохранил партию")
	assert_true(first.get("profile", "") != second.get("profile", ""), "у каждого окна отдельный профиль")
	_check_preview(second, editor.work.raw, layer)
	if not first_save.is_empty():
		assert_eq(FileAccess.get_file_as_string(first_save), "test progress from the first window")
	var running: int = editor._previews.size()
	layer.lock = [[{"evidence": "missing_book_test", "require_show": true}]]
	_press(editor, "PlayerPreview")
	assert_eq(editor._previews.size(), running, "сломанный файл не запускает процесс")
	assert_eq(editor.work.notes[LAYER], PRIVATE_NOTE)
	assert_eq(FileAccess.get_file_as_bytes(SOURCE), source_bytes)
	assert_eq(FileAccess.get_file_as_bytes(original_path) if FileAccess.file_exists(original_path) else PackedByteArray(), original_save)
	for run in editor._previews:
		OS.kill(run.pid)
	var tree := Engine.get_main_loop() as SceneTree
	for _attempt in 20:
		if editor._previews.is_empty():
			break
		await tree.create_timer(0.05).timeout
	assert_true(editor._previews.is_empty(), "закрытые дочерние процессы убраны")
	for profile in [first, second]:
		if not profile.is_empty():
			assert_false(DirAccess.dir_exists_absolute(profile.profile))
			assert_false(DirAccess.dir_exists_absolute(profile.root))
	editor.free()


func _preview_profile(editor: Control) -> Dictionary:
	if editor._previews.is_empty():
		return {}
	var run: Dictionary = editor._previews.back()
	var tree := Engine.get_main_loop() as SceneTree
	for _attempt in 300:
		if not OS.is_process_running(run.pid):
			break
		if run.get("ready", false):
			var receipt := ConfigFile.new()
			if receipt.load(str(run.root).path_join("preview.cfg")) == OK:
				return {"profile": receipt.get_value("preview", "profile_path", ""), "root": run.root}
		await tree.create_timer(0.05).timeout
	return {}


func _check_preview(run: Dictionary, raw: Dictionary, layer: Dictionary) -> String:
	if run.is_empty():
		return ""
	var id := TestCaseImport.PREFIX + str(run.profile).get_file()
	var path := str(run.profile).path_join("imported_cases").path_join(id + ".json")
	var expected := raw.duplicate(true)
	expected.id = id
	var checked := CaseLoader.load_path(path)
	assert_true(checked.ok)
	assert_eq(checked.get("case_hash"), CaseLoader.load_data(expected).case_hash)
	assert_false(FileAccess.get_file_as_string(path).contains(PRIVATE_NOTE))
	var save := str(run.profile).path_join(SaveState.slot_path(id).trim_prefix("user://"))
	var state: Variant = JSON.parse_string(FileAccess.get_file_as_string(save))
	assert_true(state is Dictionary, "штатная игра записала сохранение")
	if state is Dictionary:
		assert_eq(state.case_hash, checked.get("case_hash"))
		var fresh := RulesEngine.load_path(path).fresh_state()
		var party: Dictionary = state.state
		assert_eq(party.current_character_id, fresh.current_character_id)
		assert_eq(party.opened_evidence, fresh.opened_evidence)
		assert_eq(party.heard_statements, [])
		assert_eq(party.notebook, {})
		assert_eq(party.player_notes, [])
		assert_false(party.characters.malone.removed_layers.has(layer.id))
	return save


func _retell(rules: RulesEngine) -> Array:
	var heard := rules.hear(rules.fresh_state(), "agnes", [WITNESS])
	assert_eq(heard.added, [WITNESS])
	return rules.apply(heard.state, "malone", {"retell": [WITNESS]}).removed


func _show_book(rules: RulesEngine) -> Array:
	var received := rules.give(rules.fresh_state(), "agnes", [BOOK])
	assert_eq(received.opened, [BOOK])
	assert_false(rules.apply(received.state, "malone", {}).removed.has(LAYER))
	var verbal := rules.apply(received.state, "malone", {"oral_evidence": [BOOK]})
	assert_false(verbal.removed.has(LAYER))
	assert_true(verbal.demand_show.has(BOOK))
	return rules.apply(received.state, "malone", {"show": [BOOK]}).removed


func _open_editor() -> Control:
	var editor := EDITOR.instantiate() as Control
	(Engine.get_main_loop() as SceneTree).root.add_child(editor)
	return editor


func _select(editor: Control, id: String) -> Dictionary:
	var list := editor.find_child("Cards", true, false) as ItemList
	for index in editor._cards.size():
		var card: Dictionary = editor._cards[index]
		if card.id == id:
			list.select(index)
			list.item_selected.emit(index)
			return card.row
	fail(id)
	return {}


func _remove_import(entry: Dictionary) -> void:
	SaveState.discard(str(entry.id))
	DirAccess.remove_absolute(str(entry.path))


func _write(path: String, value: String) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(value)
	file.close()


func _press(screen: Node, name: String) -> void:
	var button := screen.find_child(name, true, false) as Button
	assert_true(button != null, name)
	if button != null:
		button.pressed.emit()


func _frames(count: int) -> void:
	for _index in count:
		await (Engine.get_main_loop() as SceneTree).process_frame
