extends TestCase
## Экран расследования, шаг 5а. Без сети и без ключа.

const PATH := "res://cases/blue_siren.json"
const MALONE := "Ну чё, коп"
const VIVIAN := "Детектив… Наконец-то кто-то трезвый."


func test_screen_opens_with_greeting() -> void:
	_begin()
	assert_true(Game.start_case(PATH))
	assert_false(Game.uses_stub())
	var screen := await _open()
	assert_true((screen.find_child("CaseTitle", true, false) as Label).text.contains("Синей сирены"))
	var header := (screen.find_child("HeaderLabel", true, false) as Label).text
	assert_true(header.contains("Джо Мэлоун"), header)
	assert_true(header.contains("злится"), header)
	assert_true(_feed(screen).contains(MALONE))
	var time_board := screen.find_child("TimeBoardButton", true, false) as Button
	assert_false(time_board.disabled)
	assert_eq(time_board.text, UiStrings.TIME_BOARD)
	assert_true(screen.find_child("AccuseButton", true, false) != null)
	assert_true(screen.find_child("MenuButton", true, false) != null)
	assert_true(screen.find_child("EvidenceTab", true, false) != null)
	assert_true(screen.find_child("NotebookTab", true, false) != null)
	assert_true(screen.find_child("QuestionField", true, false) != null)
	assert_true((screen.find_child("SendButton", true, false) as Button).disabled)
	assert_true((screen.find_child("SideBody", true, false) as Control).get_child_count() > 0)
	assert_false(bool(ProjectSettings.get_setting("application/config/quit_on_go_back")))
	screen.free()
	_end()


func test_switch_stub_reply_and_restored_feed() -> void:
	_begin()
	SettingsStore.save_value("llm", "provider", "mock")
	SettingsStore.save_value("llm", "developer", true)
	LLMConfig.invalidate_cache()
	LLM.reload_client()
	assert_false(Game.uses_stub())
	assert_true(Game.start_case(PATH))
	(LLM.client as MockLLMClient).enqueue(MockLLMClient.stub_result("Где ты был?"))
	var screen := await _open()
	var tension := screen.find_child("TensionLabel", true, false) as Label
	assert_true(tension != null and tension.visible)
	assert_true(tension.text.contains("напряжение 30"), tension.text)
	assert_true(tension.text.contains("насторожен"), tension.text)
	assert_true(tension.text.contains("55%"), tension.text)
	assert_eq(Game.log_lines("malone").size(), 1)
	(screen.find_child("Person_vivian", true, false) as Button).pressed.emit()
	await _frames(2)
	var header := (screen.find_child("HeaderLabel", true, false) as Label).text
	assert_true(header.contains("Вивиан"), header)
	assert_true(header.contains("холодна"), header)
	var feed := _feed(screen)
	assert_true(feed.contains(VIVIAN), feed)
	assert_false(feed.contains(MALONE))
	assert_false(_flag("vivian", "returned"))
	(screen.find_child("Person_malone", true, false) as Button).pressed.emit()
	await _frames(2)
	assert_true(_flag("malone", "returned"))
	assert_true(_feed(screen).contains(MALONE))
	var field := screen.find_child("QuestionField", true, false) as TextEdit
	field.text = "   "
	assert_false(screen._submit())
	assert_eq(Game.log_lines("malone").size(), 1)
	field.text = "Где ты был?"
	screen._sync_send()
	assert_false((screen.find_child("SendButton", true, false) as Button).disabled)
	(screen.find_child("SendButton", true, false) as Button).pressed.emit()
	await _frames(2)
	assert_false(_flag("malone", "returned"))
	var lines := Game.log_lines("malone")
	assert_eq(lines.size(), 3)
	assert_eq(str((lines[1] as Dictionary).get("kind")), "player")
	assert_eq(str((lines[1] as Dictionary).get("text")), "Где ты был?")
	assert_eq(str((lines[2] as Dictionary).get("text")), "[заглушка] Где ты был?")
	assert_true(_feed(screen).contains("[заглушка] Где ты был?"))
	assert_eq(field.text, "")
	assert_eq(Game.notebook_rows().size(), 0)
	var snapshot: Array = lines.duplicate(true)
	var vivian: Array = Game.log_lines("vivian").duplicate(true)
	screen.free()
	Game.clear_party()
	var opened: Dictionary = Game.open_case(PATH)
	assert_true(opened.get("ok"))
	assert_eq(Game.log_lines("malone"), snapshot)
	assert_eq(Game.log_lines("vivian"), vivian)
	var again := await _open()
	assert_eq(Game.log_lines("malone"), snapshot)
	var greetings := 0
	for entry in Game.log_lines("malone"):
		if str((entry as Dictionary).get("text", "")).contains(MALONE):
			greetings += 1
	assert_eq(greetings, 1)
	assert_true(_feed(again).contains("[заглушка] Где ты был?"))
	assert_eq(Game.log_lines("vivian").size(), 1)
	again.free()
	_end()


func test_escape_chain_stays_on_the_investigation() -> void:
	_begin()
	assert_true(Game.start_case(PATH))
	var tree := Engine.get_main_loop() as SceneTree
	var main := (load("res://src/main.tscn") as PackedScene).instantiate()
	tree.root.add_child(main)
	await tree.process_frame
	main._show_investigation()
	await _frames(2)
	var screen: Control = main._screen
	(screen.find_child("InfoButton", true, false) as Button).pressed.emit()
	var card := screen.find_child("CharacterCard", true, false) as Control
	assert_true(card.visible)
	assert_true(_blob(card).contains("сломанный нос"))
	assert_true(screen.consume_back())
	assert_false(card.visible)
	(screen.find_child("AccuseButton", true, false) as Button).pressed.emit()
	var accuse := screen.find_child("Accusation", true, false) as Control
	assert_true(accuse.visible)
	assert_true(_blob(accuse).contains(UiStrings.KILLER))
	assert_true(_blob(accuse).contains(UiStrings.SUBMIT_ACCUSATION))
	main.handle_back()
	assert_false(accuse.visible)
	assert_eq(main._place, "investigation")
	main.handle_back()
	assert_true((screen.find_child("GameMenu", true, false) as Control).visible)
	assert_eq(main._place, "investigation")
	main.handle_back()
	assert_false((screen.find_child("GameMenu", true, false) as Control).visible)
	screen._input(_key(KEY_UP, true))
	await _frames(2)
	assert_eq(Game.current_character_id(), "malone")
	screen._input(_key(KEY_DOWN, true))
	await _frames(2)
	assert_eq(Game.current_character_id(), "vivian")
	screen.set_anchors_preset(Control.PRESET_TOP_LEFT)
	screen.size = Vector2(800, 1280)
	screen._apply_layout()
	assert_false(screen._wide)
	screen._show_tab("evidence")
	var drawer := screen.find_child("Drawer", true, false) as Control
	assert_true(drawer.visible)
	assert_true(screen.consume_back())
	assert_false(drawer.visible)
	assert_eq(main._place, "investigation")
	main.free()
	_end()


func _fit(screen: Control, width: float, height: float) -> void:
	var window := screen.get_window()
	if window != null:
		window.size = Vector2i(int(width), int(height))
	screen.set_anchors_preset(Control.PRESET_TOP_LEFT)
	screen.position = Vector2.ZERO
	screen.size = Vector2(width, height)
	screen._apply_layout()


func _open() -> Control:
	var tree := Engine.get_main_loop() as SceneTree
	var screen := (load("res://ui/screens/investigation.tscn") as PackedScene).instantiate()
	tree.root.add_child(screen)
	await _frames(2)
	return screen


func _frames(count: int) -> void:
	var tree := Engine.get_main_loop() as SceneTree
	for _i in count:
		await tree.process_frame


func _feed(screen: Node) -> String:
	return _blob(screen.find_child("Feed", true, false))


func _blob(node: Node) -> String:
	var text := ""
	if node is RichTextLabel:
		text += (node as RichTextLabel).text
	elif node is Label or node is Button:
		text += str((node as Control).get("text"))
	for child in node.get_children():
		text += _blob(child)
	return text


func _flag(character_id: String, key: String) -> bool:
	var characters: Dictionary = Game.party_state().get("characters", {})
	var card: Dictionary = characters.get(character_id, {})
	return card.get(key) == true


func _key(code: Key, ctrl: bool) -> InputEventKey:
	var event := InputEventKey.new()
	event.pressed = true
	event.keycode = code
	event.physical_keycode = code
	event.ctrl_pressed = ctrl
	return event


func _developer() -> void:
	SettingsStore.save_value("llm", "developer", true)
	LLMConfig.invalidate_cache()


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


func test_present_evidence_updates_feed_and_badges() -> void:
	_begin()
	_developer()
	SettingsStore.save_value("llm", "provider", "mock")
	LLMConfig.invalidate_cache()
	LLM.reload_client()
	assert_true(Game.start_case(PATH))
	Game.dev_open_all_evidence()
	assert_true(Game.evidence_badges().has("ev_cloakbook"))
	(LLM.client as MockLLMClient).enqueue(MockLLMClient.stub_result("Книга моя."))
	assert_true(Game.present_evidence("ev_cloakbook"))
	await _frames(4)
	var feed := Game.log_lines("malone")
	var texts: Array = []
	for entry in feed:
		if entry is Dictionary:
			texts.append(str((entry as Dictionary).get("text", "")))
	assert_true(texts.has("Вы показали: Гардеробная книга"))
	assert_true(texts.has("Улика раскрыла: Мэлоун уходил из бара"))
	assert_false(texts.has("Мэлоун признал, что уходил из бара"))
	var screen := await _open()
	(screen.find_child("EvidenceTab", true, false) as Button).pressed.emit()
	await _frames(2)
	assert_true(_blob(screen).contains("Гардеробная книга"))
	Game.mark_evidence_seen("ev_cloakbook")
	(screen.find_child("Evidence_ev_cloakbook", true, false) as Button).pressed.emit()
	await _frames(2)
	assert_false(Game.evidence_badges().has("ev_cloakbook"))
	screen.free()
	_end()


func test_developer_mode_does_not_dump_the_notebook() -> void:
	_begin()
	_developer()
	assert_false(Game.uses_stub())
	assert_true(Game.start_case(PATH))
	var before := Game.notebook_rows().size()
	assert_true(Game.submit_line("Что ты знаешь?"))
	assert_eq(Game.notebook_rows().size(), before)
	assert_eq(Game.notebook_badges().size(), 0)
	_end()


func test_side_tabs_show_cards_and_notes_at_tablet_size() -> void:
	_begin()
	_developer()
	assert_true(Game.start_case(PATH))
	Game.dev_open_all_evidence()
	var screen := await _open()
	screen.set_anchors_preset(Control.PRESET_FULL_RECT)
	screen.size = Vector2(1280, 800)
	screen._apply_layout()
	await _frames(3)
	var scroll := screen.find_child("SideBody", true, false) as ScrollContainer
	assert_true(scroll != null)
	assert_true(scroll.size.x > 200.0, str(scroll.size))
	assert_true(scroll.size.y > 80.0, str(scroll.size))
	var card := screen.find_child("Evidence_ev_cloakbook", true, false) as Button
	assert_true(card != null)
	assert_true(card.visible)
	assert_true(card.size.x > 80.0, str(card.size))
	assert_true(card.size.y > 20.0, str(card.size))
	Game.apply_statement_check("malone", "Я стоял за стойкой и никуда не отлучался.", {
		"statements": [{"id": "malone_l_bar", "spoken": true, "quote": "стоял за стойкой"}],
		"handover": [],
		"consent": [],
		"confessed": [],
	})
	screen._show_tab("notebook")
	await _frames(3)
	var note := _find_prefix(screen, "Note_")
	assert_true(note != null)
	assert_true(note.size.x > 40.0, str(note.size))
	assert_true(note.size.y > 8.0, str(note.size))
	screen.free()
	_end()


func test_side_panel_stays_narrow_and_the_board_opens_beside_it() -> void:
	_begin()
	_developer()
	assert_true(Game.start_case(PATH))
	var long_pratt := "В 23:35 Пратт очень долго и осторожно поднимался по лестнице наверх, а потом остановился и прислушался к темноте в коридоре над гардеробом."
	var long_book := "Агнес ведёт гардеробную книгу и записывает, кто когда сдал и взял пальто, по номеркам, химическим карандашом."
	Game.apply_statement_check("agnes", long_pratt, {
		"statements": [{"id": "a_e_pratt_up", "spoken": true, "quote": "Пратт очень долго"}],
		"handover": [],
		"consent": [],
		"confessed": [],
	})
	Game.apply_statement_check("agnes", long_book, {
		"statements": [{"id": "a_f_book", "spoken": true, "quote": "гардеробную книгу"}],
		"handover": [],
		"consent": [],
		"confessed": [],
	})
	var screen := await _open()
	_fit(screen, 1280, 800)
	screen._show_tab("notebook")
	screen._offer_slot("a_e_pratt_up")
	screen._offer_slot("a_f_book")
	await _frames(2)
	var side := screen.find_child("SideColumn", true, false) as Control
	var chat := screen.find_child("ChatColumn", true, false) as Control
	var before := side.size.x
	for _i in 10:
		screen._fill_side()
		await _frames(1)
	assert_true(absf(side.size.x - 340.0) <= 2.0, str(side.size))
	assert_true(absf(side.size.x - before) <= 1.0, "панель выросла с %s до %s" % [before, side.size.x])
	assert_true(chat.size.x >= 450.0, str(chat.size))
	var left := screen.find_child("SlotLeft", true, false) as Button
	var right := screen.find_child("SlotRight", true, false) as Button
	assert_true(left.clip_text)
	assert_true(right.clip_text)
	assert_eq(int(left.text_overrun_behavior), int(TextServer.OVERRUN_TRIM_ELLIPSIS))
	assert_true(left.size.x < 200.0, str(left.size))
	var scroll := screen.find_child("SideBody", true, false) as ScrollContainer
	assert_true(scroll.resized.get_connections().is_empty(), "боковая панель не вешает follow_width")
	var probe := ScrollContainer.new()
	var inner := Control.new()
	screen.add_child(probe)
	probe.add_child(inner)
	UiWidgets.follow_width(probe, inner)
	UiWidgets.follow_width(probe, inner)
	assert_eq(probe.resized.get_connections().size(), 1)
	probe.free()
	_fit(screen, 1000, 700)
	screen._toggle_board()
	await _frames(3)
	var board := screen.find_child("TimeBoard", true, false) as Control
	assert_true(board.visible)
	assert_true(board.size.x >= 370.0, str(board.size))
	assert_true(absf(side.size.x - 340.0) <= 2.0, str(side.size))
	assert_true(board.custom_minimum_size.x >= 370.0)
	var untimed := screen.find_child("UntimedList", true, false) as VBoxContainer
	var texts: Array = []
	for child in untimed.get_children():
		var line := str(child.get("text"))
		assert_false(texts.has(line), line)
		texts.append(line)
	var layout := Game.time_board()
	var ids: Array = []
	for item in layout.get("untimed", []):
		if item is Dictionary:
			var id := str((item as Dictionary).get("id", ""))
			assert_false(ids.has(id), id)
			ids.append(id)
	assert_eq(ids, ["a_f_book"])
	assert_eq(texts.size(), 1)
	assert_false(str(texts[0]).contains("Агаес"))
	Game.apply_statement_check("agnes", long_book, {
		"statements": [
			{"id": "a_f_book", "spoken": true, "quote": "Агаес Агаес Агаес"},
			{"id": "a_e_bang", "core": "none", "quote": "сверху глухо бухнуло"},
		],
		"handover": [],
		"consent": [],
		"confessed": [],
	})
	var again := Game.time_board()
	var again_ids: Array = []
	for item in again.get("untimed", []):
		if item is Dictionary:
			again_ids.append(str((item as Dictionary).get("id", "")))
	assert_eq(again_ids, ["a_f_book"])
	screen.free()
	_end()


func test_escape_and_back_follow_the_menu_chain() -> void:
	_begin()
	assert_true(Game.start_case(PATH))
	var tree := Engine.get_main_loop() as SceneTree
	assert_false(tree.quit_on_go_back)
	assert_false(tree.auto_accept_quit)
	var main := (load("res://src/main.tscn") as PackedScene).instantiate()
	tree.root.add_child(main)
	await tree.process_frame
	main._show_investigation()
	await _frames(2)
	var screen: Control = main._screen
	main._route_back()
	main._route_back()
	var menu := screen.find_child("GameMenu", true, false) as Control
	assert_true(menu.visible)
	assert_eq(main._place, "investigation")
	main._back_at = 0
	main._input(_key(KEY_ESCAPE, false))
	assert_false(menu.visible)
	assert_eq(main._place, "investigation")
	main._back_at = 0
	main._input(_key(KEY_BACK, false))
	assert_true(menu.visible)
	main._back_at = 0
	main._notification(Node.NOTIFICATION_WM_GO_BACK_REQUEST)
	main._notification(Node.NOTIFICATION_WM_GO_BACK_REQUEST)
	assert_false(menu.visible)
	assert_eq(main._place, "investigation")
	assert_false(tree.quit_on_go_back)
	main.free()
	_end()


func test_notebook_shows_a_retell_a_pair_and_a_new_mark() -> void:
	_begin()
	SettingsStore.save_value("llm", "provider", "mock")
	SettingsStore.save_value("llm", "developer", true)
	LLMConfig.invalidate_cache()
	LLM.reload_client()
	assert_true(Game.start_case(PATH))
	Game.dev_open_all_evidence()
	Game.apply_statement_check("agnes", "В 23:35 Пратт на цыпочках поднялся наверх.", {
		"statements": [{"id": "a_e_pratt_up", "spoken": true, "quote": "Пратт на цыпочках"}],
		"handover": [],
		"consent": [],
		"confessed": [],
	})
	Game.apply_statement_check("malone", "С 23:20 до 00:35 я стоял за стойкой и никуда не отлучался.", {
		"statements": [{"id": "malone_l_bar", "spoken": true, "quote": "стоял за стойкой"}],
		"handover": [],
		"consent": [],
		"confessed": [],
	})
	assert_true(Game.notebook_badges().has("a_e_pratt_up"), "значок до экрана")
	var screen := await _open()
	screen.size = Vector2(1280, 800)
	screen._apply_layout()
	assert_true(screen.find_child("RecordNoteButton", true, false) == null, "кнопка записи")
	(LLM.client as MockLLMClient).enqueue(MockLLMClient.stub_result("Кто был наверху?"))
	var field := screen.find_child("QuestionField", true, false) as TextEdit
	field.text = "Кто был наверху?"
	assert_true(screen._submit(), "ход")
	await _frames(2)
	assert_true(Game.notebook_badges().has("a_e_pratt_up"), "значок после хода")
	screen._show_tab("notebook")
	await _frames(3)
	var note := _find_prefix(screen, "Note_a_e_pratt_up")
	assert_true(note != null, "запись")
	assert_false(_blob(note).contains("есть новое"), _blob(note))
	assert_true(_blob(note).contains("новое"), _blob(note))
	var retell := screen.find_child("Retell_a_e_pratt_up", true, false) as Button
	assert_true(retell != null, "пересказ")
	assert_true(retell.text.contains("Пересказать"), retell.text)
	assert_true(screen.find_child("Retell_malone_l_bar", true, false) == null, "свой пересказ")
	(screen.find_child("PresentStatementButton", true, false) as Button).pressed.emit()
	await _frames(2)
	var picker := screen.find_child("StatementPicker", true, false) as Control
	assert_true(picker.visible, "список показаний")
	field.text = "а это вместе"
	screen._open_statement_picker()
	var banner := picker.find_child("WithText", true, false) as Label
	assert_true(banner.visible, "плашка")
	assert_true(banner.text.contains("а это вместе"), banner.text)
	screen.consume_back()
	assert_false(picker.visible)
	screen._offer_slot("malone_l_bar")
	screen._offer_slot("ev_cloakbook")
	var check := screen.find_child("CheckPairButton", true, false) as Button
	assert_false(check.disabled)
	check.pressed.emit()
	await _frames(2)
	var message := screen.find_child("PairMessage", true, false) as Label
	assert_true(message.text.contains("плащ"), message.text)
	assert_true(screen.find_child("PresentConflict_c_malone_bar", true, false) != null, "предъявить")
	screen._offer_slot("ev_cloakbook")
	screen._slot_right = "ev_pistol"
	screen._fill_side()
	await _frames(1)
	assert_true((screen.find_child("CheckPairButton", true, false) as Button).disabled, "две улики")
	screen._slot_left = "malone_l_bar"
	screen._slot_right = "ev_cloakbook"
	screen._check_pair()
	await _frames(1)
	assert_true((screen.find_child("PairMessage", true, false) as Label).text.contains("уже собрана"), (screen.find_child("PairMessage", true, false) as Label).text)
	(LLM.client as MockLLMClient).enqueue(MockLLMClient.stub_result("И что дальше?"))
	field.text = "И что дальше?"
	assert_true(screen._submit(), "второй ход")
	await _frames(2)
	assert_false(Game.notebook_badges().has("a_e_pratt_up"), "значок погас")
	(screen.find_child("PresentInconsistencyButton", true, false) as Button).pressed.emit()
	await _frames(1)
	assert_true((screen.find_child("InconsistencyPicker", true, false) as Control).visible, "список несостыковок")
	screen.consume_back()
	screen.free()
	_end()


func _find_prefix(node: Node, prefix: String) -> Control:
	if node is Control and str(node.name).begins_with(prefix):
		return node
	for child in node.get_children():
		var found := _find_prefix(child, prefix)
		if found != null:
			return found
	return null


var _config := ""


func test_inworld_microphone_paths_retry_and_disclosed_vocabulary() -> void:
	begin_async()
	_begin()
	SettingsStore.save_value("llm", "provider", "mock")
	SettingsStore.save_value("llm", "stt_model", "whisper-large-v3-turbo")
	SettingsStore.save_value("mic", "merged", false)
	SettingsStore.save_value("mic", "enabled", true)
	SettingsStore.save_value("mic", "mode", "push_to_talk")
	SettingsStore.save_value("voice", "engine", "inworld")
	SettingsStore.save_value("voice", "on_tap", true)
	LLM.reload_client()
	var client := LLM.client as MockLLMClient
	assert_true(Game.start_case(PATH))
	var screen := await _open()
	var stt := screen.find_child("CloudStt", true, false) as InworldStt
	assert_true(stt != null)
	assert_eq(LLMConfig.load_settings().stt_model, InworldStt.MODEL)
	var http := preload("res://tests/test_inworld_stt.gd").Transport.new()
	stt.transport = http
	stt.api_key = str(Time.get_ticks_usec())
	var microphone := FixtureMic.new()
	var capture := screen.find_child("MicCapture", true, false) as MicInput
	capture.server = microphone
	var button := screen.find_child("MicButton", true, false) as Button
	var retry := screen.find_child("RetrySttButton", true, false) as Button
	var before := Game.log_lines("malone").size()
	http.response = {"status": 0, "error": "timeout"}
	button.button_down.emit()
	microphone.queue_frames(8000, 0.25)
	screen._pump_mic(0.02)
	button.button_up.emit()
	await (Engine.get_main_loop() as SceneTree).create_timer(0.45).timeout
	assert_true(retry.visible)
	assert_eq(client.calls.size(), 0)
	assert_eq(Game.log_lines("malone").size(), before)
	var first: Dictionary = JSON.parse_string(http.payload)
	assert_eq(first.transcribeConfig.language, "ru")
	var prompts: Array = first.transcribeConfig.prompts
	assert_eq(prompts, ["Джо Мэлоун", "Вивиан Лэйн", "Сеймур Пратт", "Агнес Макбрайд", "Осмотр кабинета Вэйла", "Заключение врача", "Программа вечера"])
	client.enqueue(MockLLMClient.stub_result("где Мэлоун"))
	http.response = {"status": 200, "body": '{"transcription":{"transcript":"где мэлаун"}}'}
	retry.pressed.emit()
	await _frames(3)
	assert_false(retry.visible)
	assert_eq(http.calls, 2)
	assert_eq(JSON.parse_string(http.payload).audioData, first.audioData)
	assert_true(_feed(screen).contains("🎤 где Мэлоун"))
	var after_spoken := client.calls.size()
	http.before_response = func() -> void: screen._notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	button.button_down.emit()
	microphone.queue_frames(8000, 0.25)
	screen._pump_mic(0.02)
	await screen._release_limited()
	assert_eq(client.calls.size(), after_spoken)
	http.before_response = Callable()
	screen._notification(Node.NOTIFICATION_APPLICATION_FOCUS_IN)
	before = Game.log_lines("malone").size()

	SettingsStore.save_value("mic", "mode", "hands_free")
	Game._party.opened_evidence.append("ev_ledger")
	Game.case_data.language = "en"
	http.response.body = '{"transcription":{"transcript":"[music]"}}'
	microphone.queue_frames(8000, 0.25)
	screen._pump_mic(0.02)
	microphone.queue_frames(32000, 0.0)
	screen._pump_mic(0.02)
	var second: Dictionary = JSON.parse_string(http.payload)
	assert_eq(http.calls, 4)
	assert_eq(second.transcribeConfig.language, "en")
	assert_eq(second.transcribeConfig.prompts, prompts + ["Настоящий гроссбух"])
	assert_eq(client.calls.size(), after_spoken)
	assert_eq(Game.log_lines("malone").size(), before)
	http.response = {"status": 500}
	microphone.queue_frames(8000, 0.25)
	screen._pump_mic(0.02)
	microphone.queue_frames(32000, 0.0)
	screen._pump_mic(0.02)
	assert_true(retry.visible)
	assert_eq(client.calls.size(), after_spoken)
	var failed_audio: Dictionary = JSON.parse_string(http.payload).audioData
	http.response = {"status": 200, "body": '{"transcription":{"transcript":"Кто здесь?"}}'}
	client.enqueue(MockLLMClient.stub_result("Кто здесь?"))
	retry.pressed.emit()
	await _frames(3)
	assert_eq(JSON.parse_string(http.payload).audioData, failed_audio)
	assert_true(_feed(screen).contains("🎤 Кто здесь?"))
	screen.free()
	SettingsStore.save_value("voice", "engine", "gemini")
	var gemini := SttFactory.create()
	assert_true(gemini is InworldStt)
	gemini.free()
	_end()
	LLM.reload_client()
	end_async()


class FixtureMic:
	extends RefCounted
	var frames := PackedVector2Array()

	func activate() -> int:
		return OK

	func frames_available() -> int:
		return frames.size()

	func mix_rate() -> int:
		return VoiceAudio.UPLOAD_RATE

	func pull_frames(_count: int) -> PackedVector2Array:
		var chunk := frames
		frames = PackedVector2Array()
		return chunk

	func queue_frames(count: int, level: float) -> void:
		frames.resize(count)
		frames.fill(Vector2(level, level))


func test_keyboard_turn_and_npc_voice_after_stt_failure() -> void:
	begin_async()
	_begin()
	SettingsStore.save_value("llm", "provider", "mock")
	SettingsStore.save_value("voice", "engine", "inworld")
	SettingsStore.save_value("voice", "enabled", true)
	SettingsStore.save_value("voice", "on_tap", true)
	LLM.reload_client()
	var old_cache := TtsCache.root_path
	TtsCache.root_path = "user://test-inworld-keyboard-voice"
	TtsCache.erase_all()
	var old_voice := Speaker.backend
	var old_enabled := Speaker.enabled
	Speaker.stop_and_clear(false)
	Speaker.remove_child(old_voice)
	var tts := InworldTtsBackend.new()
	var marker := str(Time.get_ticks_usec()).sha256_text()
	SettingsStore.save_value("llm", "inworld_us_api_key", marker)
	var audio := preload("res://tests/test_inworld_tts.gd")._Script.new()
	audio.body = '{"result":{"audioContent":"AwA="}}'
	tts.transport = audio
	Speaker.use_backend(tts)
	Speaker.set_enabled(true)
	assert_true(Game.start_case(PATH))
	var screen := await _open()
	var stt := screen.find_child("CloudStt", true, false) as InworldStt
	var http := preload("res://tests/test_inworld_stt.gd").Transport.new()
	http.response = {"status": 403}
	stt.transport = http
	var talk := screen.find_child("PushToTalk", true, false) as PushToTalk
	talk.screen_active = true
	talk.enabled = true
	assert_true(talk.press())
	talk.push_pcm(VoiceAudio.tone(8000, 5000))
	await talk.release(true)
	assert_eq((LLM.client as MockLLMClient).calls.size(), 0)
	var question := "Когда вы пришли?"
	(LLM.client as MockLLMClient).enqueue(MockLLMClient.stub_result(question))
	var field := screen.find_child("QuestionField", true, false) as ChatInput
	field.text = question
	field.gui_input.emit(_key(KEY_ENTER, false))
	await _frames(3)
	assert_true(_feed(screen).contains("[заглушка] " + question))
	assert_eq(field.text, "")
	assert_eq(http.calls, 1)
	var buttons := screen.find_children("VoiceButton*", "Button", true, false)
	assert_false(buttons.is_empty())
	(buttons.back() as Button).pressed.emit()
	await _frames(2)
	assert_eq(audio.calls.back(), InworldTtsBackend.URL)
	assert_true(http.headers.has("Authorization: Basic " + marker))
	assert_true(audio.headers.has("Authorization: Basic " + marker))
	var character := Game._character_dict(Game.current_character_id())
	assert_eq(JSON.parse_string(audio.body_sent).voiceId, Game._speech_voice(character))
	assert_true(str(JSON.parse_string(audio.body_sent).text).contains(question))
	screen.free()
	Speaker.stop_and_clear(false)
	Speaker.use_backend(old_voice)
	Speaker.set_enabled(old_enabled)
	TtsCache.erase_all()
	TtsCache.root_path = old_cache
	_end()
	LLM.reload_client()
	end_async()


func test_streaming_stt_submits_only_final_in_both_modes_and_recovers_after_disconnect() -> void:
	begin_async()
	_begin()
	SettingsStore.save_value("llm", "provider", "mock")
	SettingsStore.save_value("mic", "enabled", true)
	SettingsStore.save_value("mic", "mode", "push_to_talk")
	SettingsStore.save_value("voice", "on_tap", true)
	LLM.reload_client()
	var client := LLM.client as MockLLMClient
	assert_true(Game.start_case(PATH))
	var screen := await _open()
	var stt := screen.find_child("CloudStt", true, false) as InworldStt
	var http := preload("res://tests/test_inworld_stt.gd").Transport.new()
	var socket_script := preload("res://tests/test_inworld_stt_stream.gd")
	var sockets: Array = []
	stt.transport = http
	stt.api_key = "fixture-shared"
	stt.socket_factory = func() -> Object:
		var socket = socket_script.Socket.new()
		sockets.append(socket)
		return socket
	var talk := screen.find_child("PushToTalk", true, false) as PushToTalk
	talk.enabled = true
	talk.screen_active = true
	var before := Game.log_lines("malone").size()
	var accepted_turns := func() -> int:
		return Game.log_lines("malone").filter(func(row: Dictionary) -> bool: return row.kind == "player").size()
	var first_turn := int(accepted_turns.call())
	var pcm := VoiceAudio.tone(8000, 5000)
	assert_true(talk.press())
	talk.push_pcm(pcm)
	assert_eq(sockets.size(), 1)
	assert_false(sockets[0].chunks.is_empty())
	var config: Dictionary = sockets[0].messages.front().transcribeConfig
	assert_eq(config.inworldSttV1Config.vadThreshold, 0.0)
	assert_eq(config.language, "ru")
	assert_false(config.prompts.has("Настоящий гроссбух"))
	sockets[0].enqueue_transcript("Ложный промежуточный текст", false)
	await _frames(2)
	assert_eq(Game.log_lines("malone").size(), before)
	client.enqueue(MockLLMClient.stub_result("Где Мэлоун?"))
	await talk.release(true)
	assert_true(_feed(screen).contains("🎤 Где Мэлоун?"), "финал кнопки с исправленным именем")
	assert_eq(accepted_turns.call(), first_turn + 1)
	assert_eq(http.calls, 0)
	var events: Array = TurnLog._timing_rows().filter(func(row: Dictionary) -> bool: return row.turn_id == talk.timing_id)
	var names: Array = events.map(func(row: Dictionary) -> String: return row.event)
	assert_true(names.has("stt_ws_first_audio"))
	assert_true(names.has("stt_ws_partial"))
	assert_true(names.has("stt_ws_final"))
	assert_true(names.find("stt_ws_first_audio") < names.find("mic_release"))
	assert_true(names.find("stt_ws_final") < names.find("turn_start"))
	assert_false(JSON.stringify(events).contains("Ложный промежуточный текст"))
	before = Game.log_lines("malone").size()
	await talk.release(true)
	await talk.retry()
	assert_eq(Game.log_lines("malone").size(), before)
	assert_eq(http.calls, 0)

	SettingsStore.save_value("mic", "mode", "hands_free")
	screen._pump_mic(0.02)
	var hands := screen.find_child("HandsFreeListen", true, false) as HandsFreeListen
	hands.push_pcm(pcm)
	assert_eq(sockets.size(), 2)
	assert_false(sockets[1].chunks.is_empty())
	sockets[1].enqueue_transcript("Старый текст", true)
	sockets[1].state = WebSocketPeer.STATE_CLOSED
	await _frames(2)
	client.enqueue(MockLLMClient.stub_result("А где Вивиан?"))
	http.response = {"status": 200, "body": '{"transcription":{"transcript":"А где Вивиан?"}}'}
	hands.push_pcm(VoiceAudio.tone(12000, 0))
	await _frames(3)
	assert_eq(http.calls, 1)
	assert_true(_feed(screen).contains("🎤 А где Вивиан?"), "финал из WAV POST после обрыва")
	assert_false(_feed(screen).contains("Старый текст"))
	assert_eq(accepted_turns.call(), first_turn + 2, "две сетевые попытки STT дали один ход")
	before = Game.log_lines("malone").size()
	hands.push_pcm(pcm)
	assert_eq(sockets.size(), 3)
	sockets[2].finalize = false
	hands.push_pcm(VoiceAudio.tone(12000, 0))
	screen._notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	assert_true(sockets[2].closed)
	sockets[2].enqueue_transcript("Поздний ответ", true)
	await _frames(2)
	assert_eq(Game.log_lines("malone").size(), before)
	assert_eq(http.calls, 1)
	screen._notification(Node.NOTIFICATION_APPLICATION_FOCUS_IN)
	screen._pump_mic(0.02)
	hands.push_pcm(pcm)
	assert_eq(sockets.size(), 4)
	sockets[3].transcript = "Кто здесь?"
	client.enqueue(MockLLMClient.stub_result("Кто здесь?"))
	hands.push_pcm(VoiceAudio.tone(12000, 0))
	await _frames(3)
	assert_true(_feed(screen).contains("🎤 Кто здесь?"), "новый WebSocket после отмены")
	assert_eq(http.calls, 1)

	hands.push_pcm(pcm)
	assert_eq(sockets.size(), 5)
	screen._on_mic_playback(true)
	assert_true(sockets[4].closed)
	hands.push_pcm(pcm)
	hands.push_pcm(VoiceAudio.tone(12000, 0))
	screen._on_mic_playback(false)
	assert_true(screen._mic_echo())
	assert_eq(sockets.size(), 5)
	assert_eq(http.calls, 1)
	assert_eq(accepted_turns.call(), first_turn + 3)

	SettingsStore.save_value("mic", "mode", "push_to_talk")
	screen._pump_mic(0.02)
	assert_true(talk.press())
	talk.push_pcm(pcm)
	assert_eq(sockets.size(), 6)
	screen._notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	assert_true(sockets[5].closed)
	sockets[5].enqueue_transcript("Поздний ответ кнопки", true)
	screen._notification(Node.NOTIFICATION_APPLICATION_RESUMED)
	screen._pump_mic(0.02)
	await talk.release(true)
	assert_eq(accepted_turns.call(), first_turn + 3)
	assert_eq(http.calls, 1)
	assert_true(talk.press())
	talk.push_pcm(pcm)
	assert_eq(sockets.size(), 7)
	sockets[6].transcript = "Где остальные?"
	client.enqueue(MockLLMClient.stub_result("Где остальные?"))
	await talk.release(true)
	assert_true(_feed(screen).contains("🎤 Где остальные?"), "новый ход кнопкой после возврата")
	assert_eq(accepted_turns.call(), first_turn + 4)
	assert_eq(http.calls, 1)
	screen.free()
	_end()
	LLM.reload_client()
	end_async()


func test_http_voice_drop_after_first_sound_releases_screen_and_allows_manual_replay() -> void:
	await _check_http_voice_drop(false)


func test_chunked_voice_delivers_full_pcm_and_rejects_a_truncated_stream() -> void:
	await _check_http_voice_drop(true)


func _check_http_voice_drop(chunked: bool) -> void:
	begin_async()
	_begin()
	var old_cache := TtsCache.root_path
	var old_pins := TtsCache._pins.duplicate()
	var old_history := InworldTtsBackend.previous_lines
	var old_spend := SpendMeter.store_path
	var old_voice := Speaker.backend
	var old_enabled := Speaker.enabled
	var old_error := Speaker.last_error
	var old_session := SpendMeter.session_usd
	TtsCache.root_path = "user://test-loopback-tts-cache"
	TtsCache.erase_all()
	SpendMeter.store_path = "user://test-loopback-tts-cfg"
	DirAccess.remove_absolute(SpendMeter.store_path)
	InworldTtsBackend.previous_lines = {}
	SettingsStore.save_value("llm", "provider", "mock")
	SettingsStore.save_value("llm", "inworld_us_api_key", "offline-loopback")
	SettingsStore.save_value("voice", "enabled", true)
	SettingsStore.save_value("voice", "on_tap", true)
	SettingsStore.save_value("mic", "enabled", false)
	LLM.reload_client()
	var loopback := preload("res://tests/manual/tts_loopback.gd")
	var wire := loopback.new()
	wire.chunked = chunked
	var root := (Engine.get_main_loop() as SceneTree).root
	root.add_child(wire)
	assert_eq(wire.open(), OK)
	var tts := loopback.Backend.new()
	tts.url = wire.url()
	tts.headless_playback = true
	Speaker.stop_and_clear()
	Speaker.remove_child(old_voice)
	Speaker.use_backend(tts)
	Speaker.set_enabled(true)
	var finished_ids: Array[String] = []
	tts.finished.connect(func(id: String) -> void: finished_ids.append(id))

	assert_true(Game.start_case(PATH))
	var screen := await _open()
	var prompt := "Где вы были перед закрытием?"
	var client := LLM.client as MockLLMClient
	client.enqueue(MockLLMClient.stub_result(prompt))
	var field := screen.find_child("QuestionField", true, false) as ChatInput
	field.text = prompt
	field.gui_input.emit(_key(KEY_ENTER, false))
	await _frames(3)
	assert_true(_feed(screen).contains("[заглушка] " + prompt))
	var party_after_turn := Game._party.duplicate(true)
	_last_voice_button(screen).pressed.emit()
	assert_true(await _await_voice(func() -> bool: return tts.speaking() and tts._audio_started and wire.requests.size() == 1))
	var first_id := Speaker.playing_id()
	assert_false(first_id.is_empty())
	assert_eq(_last_voice_button(screen).text, UiStrings.VOICE_STOP_MARK)
	Speaker._notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	assert_true(tts._player.stream_paused)
	Speaker._notification(Node.NOTIFICATION_APPLICATION_RESUMED)
	assert_false(tts._player.stream_paused)
	wire.drop()
	assert_true(await _await_voice(func() -> bool: return Speaker.playing_id() == ""))
	assert_eq(Speaker.last_error, "bad_response")
	assert_eq(Speaker.retry_line.get("id", ""), first_id)
	assert_true(finished_ids.is_empty(), "обрыв после PCM не является завершением")
	assert_eq(_last_voice_button(screen).text, UiStrings.VOICE_PLAY)
	assert_false(_last_voice_button(screen).disabled)
	assert_false(tts.speaking())
	assert_false(tts._player.playing)
	assert_true(tts._pending.is_empty())
	assert_eq(wire.requests.size(), 1, "без автоматической повторной отправки")
	assert_eq(SpendMeter.chars_today(), 0, "частичный PCM не считается готовым")
	var payload: Dictionary = wire.requests.front()
	var done_style := str(Speaker.retry_line.get("style", Game.speech_style))
	var spoken := SpeechText.clean("[заглушка] " + prompt)
	assert_false(Speaker.has_cache(spoken, payload.voiceId, done_style))

	_last_voice_button(screen).pressed.emit()
	assert_true(await _await_voice(func() -> bool: return tts.speaking() and tts._audio_started and wire.requests.size() == 2))
	assert_eq(wire.requests[1], payload)
	wire.complete()
	assert_true(await _await_voice(func() -> bool: return Speaker.playing_id() == ""))
	assert_eq(finished_ids, [first_id])
	assert_eq(Speaker.last_error, "")
	var retry_key := InworldTtsBackend._cache_key(spoken, payload.voiceId, done_style)
	assert_true(TtsCache.read(retry_key) == VoiceAudio.tone(2400, 1002) + VoiceAudio.tone(2400, 3002))
	assert_eq(SpendMeter.chars_today(), str(payload.text).length())
	assert_eq(Game._party, party_after_turn)
	assert_eq(client.calls.size(), 1)

	for _index in 12:
		_last_voice_button(screen).pressed.emit()
		assert_true(tts.speaking(), "старт из кэша")
		await _frames(2)
		assert_eq(_last_voice_button(screen).text, UiStrings.VOICE_STOP_MARK)
		_last_voice_button(screen).pressed.emit()
		assert_false(tts.speaking(), "остановка из кэша")
		await _frames(2)
		assert_eq(_last_voice_button(screen).text, UiStrings.VOICE_PLAY)
		assert_true(tts._pending.is_empty())
	assert_eq(wire.requests.size(), 2, "повторы из кэша")
	assert_eq(tts.get_child_count(), 1, "один проигрыватель в серии")

	# Переключение после PCM, с активным HTTP нового блока и новым голосом.
	var new_prompt := "Кого вы видели в зале?"
	client.enqueue(MockLLMClient.stub_result(new_prompt))
	field = screen.find_child("QuestionField", true, false) as ChatInput
	field.text = new_prompt
	field.gui_input.emit(_key(KEY_ENTER, false))
	await _frames(3)
	var stopped_line: Dictionary = Game.log_lines("malone").back()
	_last_voice_button(screen).pressed.emit()
	assert_true(await _await_voice(func() -> bool: return tts.speaking() and tts._audio_started and wire.requests.size() == 3))
	(screen.find_child("Person_vivian", true, false) as Button).pressed.emit()
	assert_eq(Game.current_character_id(), "vivian")
	assert_false(tts.speaking())
	assert_true(tts._pending.is_empty())
	assert_true(await _await_voice(func() -> bool: return wire.clients.is_empty()))
	_last_voice_button(screen).pressed.emit()
	assert_true(await _await_voice(func() -> bool: return tts.speaking() and tts._audio_started and wire.requests.size() == 4))
	assert_true(wire.requests[3].voiceId != payload.voiceId)
	wire.complete()
	assert_true(await _await_voice(func() -> bool: return Speaker.playing_id() == ""))
	assert_eq(finished_ids.size(), 2)
	assert_eq(wire.requests.size(), 4)
	assert_false(Speaker.has_cache(stopped_line.text, payload.voiceId, stopped_line.speech))
	var greeting: Dictionary = Game.log_lines("vivian").back()
	var next_key := InworldTtsBackend._cache_key(SpeechText.clean(greeting.text), wire.requests[3].voiceId, greeting.speech)
	assert_true(TtsCache.read(next_key) == VoiceAudio.tone(2400, 1004) + VoiceAudio.tone(2400, 3004))
	assert_eq(SpendMeter.chars_today(), str(payload.text).length() + str(wire.requests[3].text).length())
	assert_eq(client.calls.size(), 2)
	assert_true(Speaker.queue.pending.is_empty())

	await _frames(2)
	screen.free()
	Speaker.stop_and_clear()
	Speaker.use_backend(old_voice)
	Speaker.set_enabled(old_enabled)
	Speaker.last_error = old_error
	wire.free()
	TtsCache.erase_all()
	DirAccess.remove_absolute(TtsCache.root_path)
	TtsCache.root_path = old_cache
	TtsCache._pins = old_pins
	DirAccess.remove_absolute(SpendMeter.store_path)
	SpendMeter.store_path = old_spend
	SpendMeter.session_usd = old_session
	InworldTtsBackend.previous_lines = old_history
	_end()
	LLM.reload_client()
	end_async()


func _last_voice_button(screen: Control) -> Button:
	return screen.find_children("VoiceButton*", "Button", true, false).back() as Button


func _await_voice(condition: Callable) -> bool:
	var tree := Engine.get_main_loop() as SceneTree
	var until := Time.get_ticks_msec() + 2500
	while not condition.call() and Time.get_ticks_msec() < until:
		await tree.process_frame
	return condition.call()


## Ручная проба. Оба запроса наблюдаются до завершения любого из ответов.
func probe_tts_prefetch_overlap() -> void:
	begin_async()
	_begin()
	var old_cache := TtsCache.root_path
	var old_voice := Speaker.backend
	var old_enabled := Speaker.enabled
	TtsCache.root_path = "user://overlap-cache"
	TtsCache.erase_all()
	SettingsStore.save_value("voice", "enabled", true)
	SettingsStore.save_value("voice", "on_tap", false)
	SettingsStore.save_value("mic", "enabled", false)
	var fixture := preload("res://tests/manual/tts_loopback.gd")
	var wire := fixture.new()
	var root := (Engine.get_main_loop() as SceneTree).root
	root.add_child(wire)
	assert_eq(wire.open(), OK)
	var tts := fixture.Backend.new()
	tts.url = wire.url()
	tts.api_key = "offline-loopback"
	tts.headless_playback = true
	Speaker.stop_and_clear()
	Speaker.remove_child(old_voice)
	Speaker.use_backend(tts)
	Speaker.set_enabled(true)

	assert_true(Game.start_case(PATH))
	var screen := await _open()
	assert_true(await _await_voice(func() -> bool: return wire.requests.size() == 1))
	assert_eq(wire.clients.size(), 1)
	assert_true(Speaker._prefetch_busy)
	var greeting: Dictionary = Game.log_lines(Game.current_character_id()).back()
	var voice := Game._speech_voice(Game._character_dict(Game.current_character_id()))
	assert_false(Speaker.has_cache(greeting.text, voice, greeting.speech))
	_last_voice_button(screen).pressed.emit()
	assert_true(await _await_voice(func() -> bool: return wire.requests.size() >= 2 or tts.speaking()))
	var matching := wire.requests.filter(func(body: Dictionary) -> bool: return body == wire.requests.front())
	print("TTS prefetch overlap: HTTP requests=%d matching payloads=%d open connections=%d" %
		[wire.requests.size(), matching.size(), wire.clients.size()])
	assert_eq(wire.requests.front().voiceId, voice)
	assert_eq(wire.requests.front().text, InworldSteering.spoken_text(SpeechText.clean(greeting.text), greeting.speech))
	assert_eq(matching.size(), wire.requests.size())
	assert_eq(wire.clients.size(), wire.requests.size())

	Speaker.stop_and_clear()
	wire.drop()
	wire.drop()
	await _frames(3)
	screen.free()
	Speaker.use_backend(old_voice)
	Speaker.set_enabled(old_enabled)
	wire.free()
	TtsCache.erase_all()
	TtsCache.root_path = old_cache
	_end()
	end_async()
