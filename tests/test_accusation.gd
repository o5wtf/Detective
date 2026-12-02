extends TestCase
## Обвинение и финал, шаг 13. Без сети.

const PATH := "res://cases/blue_siren.json"


func test_partial_attempt_locks_right_items_and_marks_wrong() -> void:
	_begin()
	assert_true(Game.start_case(PATH))
	var screen := await _open()
	assert_true(screen.find_child("RecordNoteButton", true, false) == null)
	var submit := screen.find_child("SubmitAccusation", true, false) as Button
	assert_true(submit.disabled)
	var card := _card()
	var killer := str(card.get("killer_id", ""))
	var other := _other_killer(killer)
	var motives: Array = card.get("motive_options", [])
	var methods: Array = card.get("method_options", [])
	var right_motive := _correct_index(motives)
	var wrong_motive := _wrong_index(motives)
	var right_method := _correct_index(methods)
	var wrong_method := _wrong_index(methods)
	_press(screen, "Option_killer_%s" % other)
	assert_true(submit.disabled)
	_press(screen, "Option_motive_%d" % right_motive)
	_press(screen, "Option_method_%d" % wrong_method)
	assert_false(submit.disabled)
	submit.pressed.emit()
	await _frames(2)
	assert_eq(_mark(screen, "Option_motive_%d" % right_motive), UiStrings.MARK_RIGHT)
	assert_eq(_mark(screen, "Option_killer_%s" % other), UiStrings.MARK_WRONG)
	assert_eq(_mark(screen, "Option_method_%d" % wrong_method), UiStrings.MARK_WRONG)
	assert_eq(_mark(screen, "Option_motive_%d" % wrong_motive), "")
	_press(screen, "Option_motive_%d" % wrong_motive)
	assert_eq(_mark(screen, "Option_motive_%d" % right_motive), UiStrings.MARK_RIGHT)
	assert_eq(_radio(screen, "Option_motive_%d" % right_motive), "●")
	assert_eq(_radio(screen, "Option_motive_%d" % wrong_motive), "○")
	submit.pressed.emit()
	await _frames(1)
	var flags: Dictionary = Game.party_state().get("accusation", {})
	assert_true(flags.get("motive_found") == true)
	assert_false(flags.get("killer_found") == true)
	assert_false(flags.get("method_found") == true)
	var saved: Dictionary = SaveState.read("blue_siren").get("state", {})
	var saved_flags: Dictionary = saved.get("accusation", {})
	assert_true(saved_flags.get("motive_found") == true)
	(screen.find_child("ReturnButton", true, false) as Button).pressed.emit()
	await _frames(1)
	assert_false((screen.find_child("Accusation", true, false) as Control).visible)
	assert_true(_feed(screen).contains("Ну чё, коп"))
	screen.free()
	Game.clear_party()
	var opened: Dictionary = Game.open_case(PATH)
	assert_true(opened.get("ok"))
	var again := await _open()
	(again.find_child("AccuseButton", true, false) as Button).pressed.emit()
	await _frames(1)
	assert_eq(_mark(again, "Option_motive_%d" % right_motive), UiStrings.MARK_RIGHT)
	assert_eq(_mark(again, "Option_killer_%s" % other), "")
	assert_eq(_mark(again, "Option_method_%d" % right_method), "")
	again.free()
	_end()


func test_all_three_right_marks_the_case_solved() -> void:
	_begin()
	assert_true(Game.start_case(PATH))
	var tree := Engine.get_main_loop() as SceneTree
	var main := (load("res://src/main.tscn") as PackedScene).instantiate()
	tree.root.add_child(main)
	await _frames(2)
	main._show_investigation()
	await _frames(2)
	var screen: Control = main._screen
	(screen.find_child("AccuseButton", true, false) as Button).pressed.emit()
	await _frames(1)
	var card := _card()
	var killer := str(card.get("killer_id", ""))
	_press(screen, "Option_killer_%s" % killer)
	_press(screen, "Option_motive_%d" % _correct_index(card.get("motive_options", [])))
	_press(screen, "Option_method_%d" % _correct_index(card.get("method_options", [])))
	(screen.find_child("SubmitAccusation", true, false) as Button).pressed.emit()
	await _frames(2)
	assert_eq(main._place, "finale")
	var finale: Control = main._screen
	assert_eq((finale.find_child("TitleLabel", true, false) as Label).text, UiStrings.VICTORY)
	assert_true((finale.find_child("FinalText", true, false) as Label).text.contains("Нэнси"))
	assert_true(finale.find_child("FinalePicture", true, false) != null)
	var item := Game.builtin("blue_siren")
	var info := Game.inspect("blue_siren", str(item.get("case_hash", "")))
	assert_eq(str(info.get("status")), "solved")
	assert_false(Game.continue_available())
	main.show_cases()
	await _frames(2)
	var picker: Control = main._screen
	assert_eq((picker.find_child("StatusLabel", true, false) as Label).text, UiStrings.CASE_SOLVED)
	(picker.find_child("Case_blue_siren", true, false) as Button).pressed.emit()
	await _frames(2)
	assert_eq(main._place, "finale")
	finale = main._screen
	(finale.find_child("RestartButton", true, false) as Button).pressed.emit()
	await _frames(1)
	var confirm := finale.find_child("RestartConfirm", true, false) as Control
	assert_true(confirm.visible)
	assert_eq((confirm.find_child("ConfirmText", true, false) as Label).text, UiStrings.RESTART_CONFIRM)
	var cancel := confirm.find_child("CancelButton", true, false) as Button
	await _frames(1)
	assert_eq(tree.root.gui_get_focus_owner(), cancel)
	assert_true(finale.consume_back())
	assert_false(confirm.visible)
	assert_true(SaveState.has_save("blue_siren"))
	(finale.find_child("RestartButton", true, false) as Button).pressed.emit()
	await _frames(1)
	confirm = finale.find_child("RestartConfirm", true, false)
	(confirm.find_child("ConfirmButton", true, false) as Button).pressed.emit()
	await _frames(2)
	assert_false(SaveState.has_save("blue_siren"))
	assert_eq(main._place, "briefing")
	main.show_cases()
	await _frames(2)
	assert_eq((main._screen.find_child("StatusLabel", true, false) as Label).text, UiStrings.CASE_NEW)
	main.free()
	_end()


func _card() -> Dictionary:
	return RulesEngine.load_path(PATH).finale()


func _correct_index(options: Array) -> int:
	var index := 0
	for option in options:
		if option is Dictionary and (option as Dictionary).get("correct") == true:
			return index
		index += 1
	return 0


func _wrong_index(options: Array) -> int:
	var index := 0
	for option in options:
		if option is Dictionary and (option as Dictionary).get("correct") != true:
			return index
		index += 1
	return 0


func _other_killer(killer: String) -> String:
	for person in Game.people():
		if str(person.get("id", "")) != killer:
			return str(person.get("id", ""))
	return ""


func _press(screen: Node, node_name: String) -> void:
	var button := screen.find_child(node_name, true, false) as Button
	assert_true(button != null, node_name)
	if button != null:
		button.pressed.emit()


func _mark(screen: Node, node_name: String) -> String:
	var row := screen.find_child(node_name, true, false) as Node
	if row == null:
		return ""
	var pill := row.get_node_or_null("Mark") as CanvasItem
	var label := row.get_node_or_null("Mark/MarkText") as Label
	if pill == null or label == null or not pill.visible:
		return ""
	return label.text


func _radio(screen: Node, node_name: String) -> String:
	var row := screen.find_child(node_name, true, false) as Node
	if row == null:
		return ""
	var radio := row.get_node_or_null("Radio") as Label
	return "" if radio == null else radio.text


func _open() -> Control:
	var tree := Engine.get_main_loop() as SceneTree
	var screen := (load("res://ui/screens/investigation.tscn") as PackedScene).instantiate()
	tree.root.add_child(screen)
	await _frames(2)
	(screen.find_child("AccuseButton", true, false) as Button).pressed.emit()
	await _frames(1)
	return screen


func _frames(count: int) -> void:
	var tree := Engine.get_main_loop() as SceneTree
	for _i in count:
		await tree.process_frame


func _feed(screen: Node) -> String:
	return _blob(screen.find_child("Feed", true, false))


func _blob(node: Node) -> String:
	var text := ""
	if node is Label or node is Button:
		text += str(node.get("text"))
	for child in node.get_children():
		text += _blob(child)
	return text


func _begin() -> void:
	_wipe()
	var path := SettingsStore.PATH
	_config = FileAccess.get_file_as_string(path) if FileAccess.file_exists(path) else ""


func _end() -> void:
	_wipe()
	var path := SettingsStore.PATH
	SettingsStore.invalidate_cache()
	if _config == "":
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	else:
		var file := FileAccess.open(path, FileAccess.WRITE)
		file.store_string(_config)
		file.close()
	SettingsStore.invalidate_cache()


func _wipe() -> void:
	Game.cancel_turn()
	Game.pending = {}
	Game.is_busy = false
	Game.clear_party()
	SaveState.discard("blue_siren")


var _config := ""
