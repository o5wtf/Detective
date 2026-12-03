extends TestCase
## Доска времени на «Синей сирене»: расклад без экрана и экран в центре.

const PATH := "res://cases/blue_siren.json"

var _config := ""


func test_blue_siren_layout_crosses_midnight() -> void:
	var rules := RulesEngine.load_path()
	var state := _picture(rules)
	var layout := TimeBoard.build(rules, state)
	assert_eq(layout.get("start"), 21 * 60)
	assert_eq(layout.get("end"), 1440 + 90)
	assert_false(bool(layout.get("long")))
	assert_eq(layout.get("midnights"), [1440])
	var malone := _row(layout, "malone")
	var legend := _card(malone, "place", "malone_l_bar")
	assert_eq(int(legend.get("from")), 23 * 60 + 20)
	assert_eq(int(legend.get("to")), 1440 + 35)
	assert_true(legend.get("refuted"))
	assert_eq(str(legend.get("label")), "за стойкой бара")
	var alley := _lane_of(malone, "place", "m_p_alley")
	var lie := _lane_of(malone, "place", "malone_l_bar")
	assert_true(alley >= 0 and lie > alley, "новая версия сверху, опровергнутая ниже")
	var tape := _card(_row(layout, "vivian"), "event", "vivian_l_alive/v_e_tape")
	assert_eq(int(tape.get("from")), 23 * 60 + 10)
	assert_eq(int(tape.get("to")), 23 * 60 + 10)
	assert_true(str(tape.get("label")).contains("магнитофон"))
	var book := _row(layout, "ev_cloakbook")
	assert_eq(str(book.get("kind")), "evidence")
	var coat := _card(book, "mark", "ev_cloakbook#0")
	var collar := _card(book, "mark", "ev_cloakbook#1")
	assert_eq(str(coat.get("label")), "№1: плащ Мэлоуна")
	assert_eq(int(coat.get("from")), 23 * 60 + 20)
	assert_eq(int(coat.get("to")), 23 * 60 + 50)
	assert_eq(str(collar.get("label")), "№7: пальто Вивиан")
	assert_eq(int(collar.get("from")), 1440 + 46)
	assert_eq(int(collar.get("to")), 1440 + 48)
	var autopsy := _card(_row(layout, "ev_autopsy"), "mark", "ev_autopsy#0")
	assert_eq(str(autopsy.get("label")), "время смерти по заключению врача")
	assert_eq(int(autopsy.get("from")), 22 * 60 + 30)
	assert_eq(int(autopsy.get("to")), 1440 + 30)
	var events := TimeBoard.cards_of((_tracks(malone).get("event") as Array))
	var crowded := TimeBoard.clusters(events, 2.0)
	assert_eq(crowded.size(), 1)
	assert_eq(int((crowded[0] as Dictionary).get("count")), 3)
	assert_true((crowded[0] as Dictionary).get("circle"))
	assert_eq(TimeBoard.clusters(events, 0.0).size(), 3)
	var scale := TimeBoard.ticks(int(layout.get("start")), int(layout.get("end")), 1.5, 56.0)
	assert_eq(int(scale.get("step")), 60)
	assert_true((scale.get("midnights") as Array).has(1440))
	assert_true((scale.get("marks") as Array).has(1440))
	var days := TimeBoard.ticks(0, 3000, 0.2, 56.0)
	assert_true((days.get("days") as Array).size() >= 3)
	var threat := false
	for item in layout.get("untimed", []):
		if item is Dictionary and str((item as Dictionary).get("id")) == "malone_l_threat":
			threat = true
			assert_true(str((item as Dictionary).get("text")).contains("тёрок"))
	assert_true(threat)
	assert_eq(_lane_of(malone, "place", "malone_l_threat"), -1)


func test_time_part_stays_off_the_clock_until_spoken() -> void:
	var rules := RulesEngine.load_path()
	var state := rules.fresh_state()
	state["heard_statements"] = ["a_e_pratt_up"]
	assert_eq(_lane_of(_row(TimeBoard.build(rules, state), "agnes"), "event", "a_e_pratt_up"), -1)
	state["notebook"] = {
		"a_e_pratt_up": {"core": "full", "parts": {"time": "none"}, "time_exact": false, "text": "Агнес видела Пратта на лестнице"},
	}
	var hidden := TimeBoard.build(rules, state)
	assert_eq(_lane_of(_row(hidden, "agnes"), "event", "a_e_pratt_up"), -1)
	var quiet := false
	for item in hidden.get("untimed", []):
		if item is Dictionary and str((item as Dictionary).get("id")) == "a_e_pratt_up":
			quiet = true
			assert_true(str((item as Dictionary).get("text")).contains("лестнице"))
	assert_true(quiet)
	(state.get("notebook") as Dictionary)["a_e_pratt_up"] = {
		"core": "full", "parts": {"time": "full"}, "time_exact": false, "text": "Пратт шёл наверх",
		"times": [{"kind": "vague", "phrase": "около половины двенадцатого", "at": 23 * 60 + 35}],
	}
	var vague := _card(_row(TimeBoard.build(rules, state), "agnes"), "event", "a_e_pratt_up")
	assert_eq(int(vague.get("from")), 23 * 60 + 35 - 40)
	assert_true(bool(vague.get("vague")))
	assert_eq(str(vague.get("body")), "Пратт шёл наверх")
	((state.get("notebook") as Dictionary).get("a_e_pratt_up") as Dictionary)["time_exact"] = true
	var exact := _card(_row(TimeBoard.build(rules, state), "agnes"), "event", "a_e_pratt_up")
	assert_true(bool(exact.get("vague")))
	state["notebook"] = {
		"a_e_pratt_up": {
			"core": "full", "parts": {"time": "full"}, "time_exact": true, "text": "Пратт шёл наверх, в 23:35",
			"spoken": "exact", "spoken_at": 23 * 60 + 33,
		},
	}
	var said := _card(_row(TimeBoard.build(rules, state), "agnes"), "event", "a_e_pratt_up")
	assert_eq(int(said.get("from")), 23 * 60 + 33)
	assert_true(said.get("point"))
	state["notebook"] = {
		"a_e_pratt_up": {
			"core": "full", "parts": {"time": "full"}, "time_exact": false, "text": "Пратт шёл наверх, время: „около полуночи“",
			"spoken": "fuzzy", "spoken_at": 1440, "spoken_phrase": "около полуночи",
		},
	}
	var band := _card(_row(TimeBoard.build(rules, state), "agnes"), "event", "a_e_pratt_up")
	assert_eq(int(band.get("from")), 1440 - 40)
	assert_eq(int(band.get("to")), 1440 + 40)
	assert_true(band.get("fuzzy"))
	assert_false(band.get("point"))
	var quiet_state := rules.fresh_state()
	rules.append_log(quiet_state, "agnes", {"kind": "reply", "text": "Я ничего не скажу."})
	var names := TimeBoard.row_ids(TimeBoard.build(rules, quiet_state))
	assert_true(names.has("agnes"))
	var bar := rules.fresh_state()
	bar["heard_statements"] = ["m_p_bar"]
	bar["notebook"] = {"m_p_bar": {"core": "full", "parts": {}, "time_exact": false, "text": "за стойкой", "spoken": "none"}}
	assert_eq(_lane_of(_row(TimeBoard.build(rules, bar), "malone"), "place", "m_p_bar"), -1)
	var named := false
	for item in TimeBoard.build(rules, bar).get("untimed", []):
		if item is Dictionary and str((item as Dictionary).get("id")) == "m_p_bar":
			named = true
	assert_true(named)


func test_saved_order_keeps_later_rows_at_the_end() -> void:
	var rules := RulesEngine.load_path()
	var raw := rules.fresh_state()
	raw.erase("board_order")
	var fresh := rules.normalize(raw)
	assert_eq(fresh.get("board_order"), [])
	assert_eq(TimeBoard.row_ids(TimeBoard.build(rules, fresh)), ["ev_scene", "ev_autopsy", "ev_program"])
	var state := rules.fresh_state()
	state["heard_statements"] = ["v_p_stage2", "m_p_bar"]
	state["notebook"] = {
		"v_p_stage2": {"core": "full", "text": "пела", "times": [{"kind": "interval", "phrase": "с девяти", "from_at": 23 * 60 + 15, "to_at": 1440 + 30}]},
		"m_p_bar": {"core": "full", "text": "за стойкой", "times": [{"kind": "interval", "phrase": "с девяти", "from_at": 21 * 60, "to_at": 23 * 60 + 20}]},
	}
	state["board_order"] = []
	assert_eq(TimeBoard.row_ids(TimeBoard.build(rules, state)).slice(0, 2), ["malone", "vivian"])
	state["board_order"] = ["ev_autopsy"]
	(state.get("opened_evidence") as Array).append("ev_cloakbook")
	assert_eq(TimeBoard.row_ids(TimeBoard.build(rules, state)), [
		"ev_autopsy", "vivian", "malone", "ev_scene", "ev_program", "ev_cloakbook",
	])
	state["board_order"] = ["ghost", "ev_program"]
	var only := rules.fresh_state()
	only["board_order"] = ["ghost", "ev_program"]
	assert_eq(TimeBoard.row_ids(TimeBoard.build(rules, only)), ["ev_program", "ev_scene", "ev_autopsy"])


func test_screen_toggles_reorders_and_returns_to_the_question() -> void:
	_begin()
	_developer()
	assert_true(Game.start_case(PATH), "старт")
	var screen := await _open()
	var button := screen.find_child("TimeBoardButton", true, false) as Button
	button.pressed.emit()
	await _frames(2)
	assert_eq(button.text, UiStrings.TO_INTERROGATION)
	assert_false((screen.find_child("ChatColumn", true, false) as Control).visible)
	assert_true((screen.find_child("TimeBoard", true, false) as Control).visible, "доска")
	assert_true(screen.find_child("HideRefuted", true, false) != null, "скрыть")
	assert_true(screen.find_child("FitButton", true, false) != null, "вместить")
	var view := screen.find_child("TimeBoard", true, false) as TimeBoardView
	var before := view.pixels_per_minute()
	view.zoom_in()
	assert_true(view.pixels_per_minute() > before, "масштаб %s -> %s" % [before, view.pixels_per_minute()])
	(screen.find_child("FitButton", true, false) as Button).pressed.emit()
	assert_eq(view.pixels_per_minute(), before)
	view.move_row_id("ev_program", -1)
	await _frames(1)
	assert_eq(Game.party_state().get("board_order"), ["malone", "ev_scene", "ev_program", "ev_autopsy"])
	var field := screen.find_child("QuestionField", true, false) as TextEdit
	field.text = "не уходит"
	screen._present_evidence("ev_scene")
	await _frames(2)
	assert_eq(button.text, UiStrings.TIME_BOARD)
	assert_true((screen.find_child("ChatColumn", true, false) as Control).visible, "чат")
	assert_eq(field.text, "не уходит")
	var feed := _blob(screen.find_child("Feed", true, false))
	assert_false(feed.contains("не уходит"))
	assert_true(feed.contains(UiStrings.NEED_KEY_SETTINGS), feed)
	screen._input(_key(KEY_3, true))
	assert_true((screen.find_child("TimeBoard", true, false) as Control).visible, "доска снова")
	assert_true(screen.consume_back(), "назад")
	assert_false((screen.find_child("TimeBoard", true, false) as Control).visible)
	assert_eq(button.text, UiStrings.TIME_BOARD)
	screen.free()
	Game.clear_party()
	var opened := Game.open_case(PATH)
	assert_true(opened.get("ok"), str(opened.get("reason", "")))
	assert_eq(Game.party_state().get("board_order"), ["malone", "ev_scene", "ev_program", "ev_autopsy"])
	_end()


func _picture(rules: RulesEngine) -> Dictionary:
	var state := rules.fresh_state()
	state["heard_statements"] = [
		"malone_l_bar", "m_p_alley", "m_p_bar2", "m_e_break", "m_e_flap", "m_e_alone",
		"vivian_l_alive/v_e_tape", "malone_l_threat",
	]
	state["notebook"] = {
		"malone_l_bar": {"core": "full", "text": "наливал", "times": [{"kind": "interval", "phrase": "с половины двенадцатого", "from_at": 23 * 60 + 20, "to_at": 1440 + 35}]},
		"m_p_alley": {"core": "full", "text": "двор", "times": [{"kind": "interval", "phrase": "во дворе", "from_at": 23 * 60 + 20, "to_at": 23 * 60 + 50}]},
		"m_p_bar2": {"core": "full", "text": "стойка", "times": [{"kind": "interval", "phrase": "снова за стойкой", "from_at": 23 * 60 + 50, "to_at": 1440 + 35}]},
		"m_e_break": {"core": "full", "text": "выбил дверь", "times": [{"kind": "exact", "phrase": "сорок минут первого", "at": 1440 + 40}]},
		"m_e_flap": {"core": "full", "text": "лента", "times": [{"kind": "exact", "phrase": "00:41", "at": 1440 + 41}]},
		"m_e_alone": {"core": "full", "text": "одна", "times": [{"kind": "exact", "phrase": "00:42", "at": 1440 + 42}]},
		"vivian_l_alive/v_e_tape": {"core": "full", "text": "магнитофон", "times": [{"kind": "exact", "phrase": "23:10", "at": 23 * 60 + 10}]},
	}
	(state.get("opened_evidence") as Array).append("ev_cloakbook")
	var malone: Dictionary = (state.get("characters") as Dictionary).get("malone")
	(malone.get("removed_layers") as Array).append("malone_l_bar")
	return state


func _row(layout: Dictionary, id: String) -> Dictionary:
	for row in layout.get("rows", []):
		if row is Dictionary and str((row as Dictionary).get("id")) == id:
			return row
	return {}


func _tracks(row: Dictionary) -> Dictionary:
	return row.get("tracks", {}) if row.get("tracks") is Dictionary else {}


func _card(row: Dictionary, track: String, id: String) -> Dictionary:
	for card in TimeBoard.cards_of(_tracks(row).get(track, [])):
		if card is Dictionary and str((card as Dictionary).get("id")) == id:
			return card
	return {}


func _lane_of(row: Dictionary, track: String, id: String) -> int:
	var packed: Array = _tracks(row).get(track, []) if _tracks(row).get(track) is Array else []
	for index in packed.size():
		for card in packed[index]:
			if card is Dictionary and str((card as Dictionary).get("id")) == id:
				return index
	return -1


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


func _blob(node: Node) -> String:
	var text := ""
	if node is Label or node is Button or node is RichTextLabel:
		text += str(node.get("text"))
	for child in node.get_children():
		text += _blob(child)
	return text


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
	LLMConfig.invalidate_cache()


func _wipe() -> void:
	Game.cancel_turn()
	Game.pending = {}
	Game.is_busy = false
	Game.clear_party()
	SaveState.discard("blue_siren")
