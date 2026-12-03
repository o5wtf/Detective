extends TestCase
## Сохранение партии v2. Без сети и без ключа.

const PATH := "res://cases/blue_siren.json"


func test_roundtrip_keeps_the_party() -> void:
	_begin()
	var rules := RulesEngine.load_path(PATH)
	var state := _sample(rules)
	assert_true(SaveState.write_state("blue_siren", _hash(), state))
	var loaded := SaveState.read("blue_siren")
	assert_true(loaded.get("ok"))
	assert_false(loaded.get("from_backup"))
	assert_eq(rules.normalize(loaded.get("state")), rules.normalize(state))
	_end()


func test_screen_names_the_reason() -> void:
	_begin()
	var hash := _hash()
	var state := RulesEngine.load_path(PATH).fresh_state()
	_write_raw(JSON.stringify({
		"save_version": SaveState.SAVE_VERSION,
		"case_id": "blue_siren",
		"case_hash": "другой",
		"state": state,
	}))
	assert_eq(SaveState.problem(SaveState.read("blue_siren"), "blue_siren", hash), "hash")
	await _reason_is("hash", UiStrings.SAVE_CASE_CHANGED, true)
	_write_raw(JSON.stringify({"save_version": 9, "case_id": "blue_siren", "case_hash": hash, "state": {}}))
	assert_eq(str(SaveState.read("blue_siren").get("reason")), "version")
	await _reason_is("version", UiStrings.SAVE_OTHER_GAME, false)
	_write_raw(JSON.stringify({"format": 1, "case_id": "blue_siren", "case_version_hash": hash, "state": {"pressure": 1}}))
	assert_eq(str(SaveState.read("blue_siren").get("reason")), "version")
	await _reason_is("version", UiStrings.SAVE_OTHER_GAME, false)
	_write_raw("обрезано")
	assert_eq(str(SaveState.read("blue_siren").get("reason")), "corrupt")
	await _reason_is("corrupt", UiStrings.SAVE_FILE_BROKEN, false)
	_write_raw(JSON.stringify({
		"save_version": SaveState.SAVE_VERSION,
		"case_id": "other",
		"case_hash": hash,
		"state": state,
	}))
	assert_eq(SaveState.problem(SaveState.read("blue_siren"), "blue_siren", hash), "case")
	_end()


func test_old_save_fills_defaults_and_drops_intensity() -> void:
	_begin()
	var rules := RulesEngine.load_path(PATH)
	_write_raw(JSON.stringify({
		"save_version": SaveState.SAVE_VERSION,
		"case_id": "blue_siren",
		"case_hash": _hash(),
		"state": {
			"characters": {
				"malone": {
					"removed_layers": ["malone_l_bar"],
					"lock_progress": {},
					"intensity": 7,
				},
			},
		},
	}))
	var loaded := SaveState.read("blue_siren")
	assert_true(loaded.get("ok"))
	var back: Dictionary = rules.normalize(loaded.get("state"))
	var malone: Dictionary = (back.get("characters") as Dictionary).get("malone")
	assert_eq(malone.get("removed_layers"), ["malone_l_bar"])
	assert_eq(int(malone.get("tension")), 30)
	assert_eq(int(malone.get("composure")), 55)
	assert_eq(str(malone.get("emotion")), "angry")
	assert_eq(str(malone.get("shown_step")), "wary")
	assert_eq(back.get("board_order"), [])
	assert_eq(str(back.get("current_character_id")), "malone")
	assert_false(JSON.stringify(back).contains("intensity"))
	assert_true(SaveState.write_state("blue_siren", _hash(), back))
	assert_false(FileAccess.get_file_as_string(SaveState.slot_path("blue_siren")).contains("intensity"))
	_end()


func test_version_three_restarts_an_old_notebook_and_keeps_board_order() -> void:
	_begin()
	var rules := RulesEngine.load_path(PATH)
	var hash := _hash()
	_write_raw(JSON.stringify({
		"save_version": 2,
		"case_id": "blue_siren",
		"case_hash": hash,
		"state": {
			"board_order": ["ev_program", "malone"],
			"heard_statements": ["a_e_bang"],
			"notebook": {"a_e_bang": {"core": "none", "parts": {}, "time_exact": false, "text": "Агаес Агаес Агаес"}},
			"characters": {"malone": {"tension": 77}},
		},
	}))
	assert_eq(str(SaveState.read("blue_siren").get("reason")), "version")
	SettingsStore.set_last_case_id("blue_siren")
	var opened := Game.open_case(PATH)
	assert_true(opened.get("ok"))
	assert_true(opened.get("restarted"))
	assert_eq(str(opened.get("warning")), UiStrings.SAVE_RESTARTED)
	var malone: Dictionary = (Game.party_state().get("characters") as Dictionary).get("malone")
	assert_eq(int(malone.get("tension")), 30)
	assert_eq(Game.party_state().get("heard_statements"), [])
	assert_eq(Game.notebook_rows().size(), 0)
	var fresh := rules.fresh_state()
	fresh["board_order"] = ["ev_program", "malone"]
	assert_true(SaveState.write_state("blue_siren", hash, fresh))
	var loaded := SaveState.read("blue_siren")
	assert_true(loaded.get("ok"))
	assert_eq(int((loaded.get("state") as Dictionary).get("save_version", -1)), -1)
	var back: Dictionary = rules.normalize(loaded.get("state"))
	assert_eq(back.get("board_order"), ["ev_program", "malone"])
	assert_eq(TimeBoard.row_ids(TimeBoard.build(rules, back)).slice(0, 2), ["ev_program", "ev_scene"])
	_write_raw(JSON.stringify({
		"save_version": 3,
		"case_id": "blue_siren",
		"case_hash": hash,
		"state": {"heard_statements": ["a_e_bang"], "notebook": {"a_e_bang": {"text": "старая запись"}}},
	}))
	assert_eq(str(SaveState.read("blue_siren").get("reason")), "version")
	var again := Game.open_case(PATH)
	assert_true(again.get("ok"))
	assert_true(again.get("restarted"))
	assert_eq(Game.party_state().get("heard_statements"), [])
	assert_eq(Game.notebook_rows().size(), 0)
	_end()


func test_old_version_starts_the_case_anew() -> void:
	_begin()
	var rules := RulesEngine.load_path(PATH)
	_write_raw(JSON.stringify({
		"save_version": 1,
		"case_id": "blue_siren",
		"case_hash": _hash(),
		"state": {
			"characters": {
				"malone": {"tension": 77, "removed_layers": ["malone_l_bar"]},
			},
		},
	}))
	assert_eq(str(SaveState.read("blue_siren").get("reason")), "version")
	SettingsStore.set_last_case_id("blue_siren")
	var info := Game.inspect("blue_siren", _hash())
	assert_eq(str(info.get("status")), "playing")
	var opened := Game.open_case(PATH)
	assert_true(opened.get("ok"))
	assert_true(opened.get("restarted"))
	assert_eq(str(opened.get("warning")), UiStrings.SAVE_RESTARTED)
	var malone: Dictionary = (Game.party_state().get("characters") as Dictionary).get("malone")
	assert_eq(int(malone.get("tension")), 30)
	assert_eq(malone.get("removed_layers"), [])
	var blob := JSON.stringify(malone.get("log"))
	assert_true(blob.contains(UiStrings.SAVE_RESTARTED))
	assert_true(SaveState.read("blue_siren").get("ok"))
	_end()


func test_backup_covers_a_broken_or_missing_file() -> void:
	_begin()
	var rules := RulesEngine.load_path(PATH)
	var hash := _hash()
	var first := rules.fresh_state()
	(first.get("characters") as Dictionary).get("malone")["tension"] = 11
	var second := rules.fresh_state()
	(second.get("characters") as Dictionary).get("malone")["tension"] = 22
	assert_true(SaveState.write_state("blue_siren", hash, first))
	assert_true(SaveState.write_state("blue_siren", hash, second))
	_write_raw("обрезано")
	var from_backup := SaveState.read("blue_siren")
	assert_true(from_backup.get("ok"))
	assert_true(from_backup.get("from_backup"))
	assert_eq(int(((rules.normalize(from_backup.get("state")).get("characters") as Dictionary).get("malone") as Dictionary).get("tension")), 11)
	SaveState.spoil("blue_siren", true)
	assert_eq(str(SaveState.read("blue_siren").get("reason")), "corrupt")
	assert_true(SaveState.write_state("blue_siren", hash, first))
	assert_true(SaveState.write_state("blue_siren", hash, second))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SaveState.slot_path("blue_siren")))
	var vanished := SaveState.read("blue_siren")
	assert_true(vanished.get("from_backup"))
	assert_eq(int(((rules.normalize(vanished.get("state")).get("characters") as Dictionary).get("malone") as Dictionary).get("tension")), 11)
	_end()


func test_log_keeps_the_last_300_and_snapshot_roundtrips() -> void:
	_begin()
	var rules := RulesEngine.load_path(PATH)
	var state := rules.fresh_state()
	for index in 301:
		rules.append_log(state, "malone", {"kind": "notice", "text": str(index)})
	var log: Array = ((state.get("characters") as Dictionary).get("malone") as Dictionary).get("log")
	assert_eq(log.size(), 300)
	assert_eq(str((log[0] as Dictionary).get("text")), "1")
	assert_eq(str((log[299] as Dictionary).get("text")), "300")
	assert_true(SaveState.write_state("blue_siren", _hash(), state))
	assert_true(SaveState.save_snapshot("blue_siren", 1))
	(state.get("characters") as Dictionary).get("malone")["tension"] = 77
	assert_true(SaveState.write_state("blue_siren", _hash(), state))
	var shot := SaveState.read_snapshot("blue_siren", 1)
	assert_true(shot.get("ok"))
	var restored: Dictionary = rules.normalize(shot.get("state"))
	var restored_log: Array = ((restored.get("characters") as Dictionary).get("malone") as Dictionary).get("log")
	assert_eq(restored_log.size(), 300)
	assert_eq(str((restored_log[0] as Dictionary).get("text")), "1")
	assert_eq(Game.load_snapshot(1).get("ok"), true)
	assert_eq(rules.normalize(Game.party_state()), restored)
	_end()


func test_save_file_has_no_api_key() -> void:
	_begin()
	var secret := "roundtrip-secret-key"
	SettingsStore.save_values("mock", secret, "gemini-3.5-flash-lite", 1.0)
	var rules := RulesEngine.load_path(PATH)
	var state := rules.fresh_state()
	state["api_key"] = secret
	((state.get("characters") as Dictionary).get("malone") as Dictionary)["log"] = [{
		"kind": "notice",
		"text": "до %s после" % secret,
	}]
	assert_true(SaveState.write_state("blue_siren", _hash(), state))
	var text := FileAccess.get_file_as_string(SaveState.slot_path("blue_siren"))
	assert_false(text.contains(secret))
	assert_false(text.contains("api_key"))
	_end()


func test_changed_case_drops_unknown_ids_and_keeps_tension() -> void:
	_begin()
	var rules := RulesEngine.load_path(PATH)
	var state := rules.fresh_state()
	(state.get("opened_evidence") as Array).append("ev_gone")
	(state.get("heard_statements") as Array).append("nope")
	(state.get("inconsistencies") as Array).append("nope")
	state["board_order"] = ["ghost", "malone"]
	var malone: Dictionary = (state.get("characters") as Dictionary).get("malone")
	malone["tension"] = 42
	malone["composure"] = 55
	malone["removed_layers"] = ["no_such_layer"]
	malone["lock_progress"] = {"malone_l_bar": ["evidence:ev_cloakbook", "evidence:ev_gone"]}
	malone["intensity"] = 9
	var reconciled := rules.reconcile(state)
	var card: Dictionary = (reconciled.get("characters") as Dictionary).get("malone")
	assert_false((reconciled.get("opened_evidence") as Array).has("ev_gone"))
	assert_false((reconciled.get("heard_statements") as Array).has("nope"))
	assert_eq(reconciled.get("board_order"), ["malone"])
	assert_eq(int(card.get("tension")), 42)
	assert_eq(int(card.get("composure")), 55)
	assert_false(JSON.stringify(reconciled).contains("intensity"))
	assert_true((card.get("removed_layers") as Array).has("malone_l_bar"))
	assert_false((card.get("removed_layers") as Array).has("no_such_layer"))
	_end()


func test_pause_saves_only_when_the_party_changed() -> void:
	_begin()
	assert_true(Game.start_case(PATH))
	var path := SaveState.slot_path("blue_siren")
	var before := FileAccess.get_file_as_string(path)
	Game.remember_line("метка-а")
	assert_eq(FileAccess.get_file_as_string(path), before)
	Game._notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	var paused := FileAccess.get_file_as_string(path)
	assert_true(paused.contains("метка-а"))
	Game._notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	assert_eq(FileAccess.get_file_as_string(path), paused)
	Game.remember_line("метка-б")
	Game._notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	assert_true(FileAccess.get_file_as_string(path).contains("метка-б"))
	Game.remember_line("метка-в")
	Game._notification(Node.NOTIFICATION_WM_CLOSE_REQUEST)
	assert_true(FileAccess.get_file_as_string(path).contains("метка-в"))
	_end()


func test_continue_statuses_backup_and_snapshot() -> void:
	_begin()
	var root := (Engine.get_main_loop() as SceneTree).root
	assert_true(Game.start_case(PATH))
	assert_eq(SettingsStore.last_case_id(), "blue_siren")
	var menu := (load("res://ui/screens/main_menu.tscn") as PackedScene).instantiate()
	root.add_child(menu)
	await (Engine.get_main_loop() as SceneTree).process_frame
	var cont := menu.find_child("ContinueButton", true, false) as Button
	var pick := menu.find_child("CasePickButton", true, false) as Button
	assert_true(cont != null)
	assert_true(cont.get_index() < pick.get_index())
	menu.free()
	var picker := (load("res://ui/screens/case_picker.tscn") as PackedScene).instantiate()
	root.add_child(picker)
	await (Engine.get_main_loop() as SceneTree).process_frame
	assert_eq((picker.find_child("StatusLabel", true, false) as Label).text, UiStrings.CASE_PLAYING)
	assert_true(picker.find_child("ResumeButton", true, false) != null)
	assert_true(picker.find_child("RestartButton", true, false) != null)
	(picker.find_child("RestartButton", true, false) as Button).pressed.emit()
	await (Engine.get_main_loop() as SceneTree).process_frame
	var confirm := picker.find_child("RestartConfirm", true, false) as Control
	assert_true(confirm.visible)
	assert_eq((confirm.find_child("ConfirmText", true, false) as Label).text, UiStrings.RESTART_CONFIRM)
	var cancel := confirm.find_child("CancelButton", true, false) as Button
	var action := confirm.find_child("ConfirmButton", true, false) as Button
	assert_true(cancel.get_index() < action.get_index())
	await (Engine.get_main_loop() as SceneTree).process_frame
	assert_eq((Engine.get_main_loop() as SceneTree).root.gui_get_focus_owner(), cancel)
	assert_true(picker.consume_back())
	assert_false(confirm.visible)
	picker.free()
	assert_eq(Game.play_midpoint(), UiStrings.MIDPOINT_DONE)
	var midpoint := Game.party_state()
	assert_true((((midpoint.get("characters") as Dictionary).get("malone") as Dictionary).get("removed_layers") as Array).has("malone_l_bar"))
	assert_false((midpoint.get("accusation") as Dictionary).get("killer_found"))
	assert_eq(Game.save_snapshot(1), UiStrings.snapshot_saved(1))
	assert_eq(Game.spoil_save(false), UiStrings.SPOIL_DONE)
	var opened := Game.open_case(PATH)
	assert_true(opened.get("ok"))
	assert_true(opened.get("from_backup"))
	var noted: Array = ((Game.party_state().get("characters") as Dictionary).get("malone") as Dictionary).get("log")
	assert_eq(str((noted[noted.size() - 1] as Dictionary).get("text")), UiStrings.SAVE_BACKUP_NOTE)
	assert_false(SaveState.read("blue_siren").get("from_backup"))
	Game.restart_case("blue_siren")
	assert_false(SaveState.has_save("blue_siren"))
	assert_true(SaveState.snapshot_exists("blue_siren", 1))
	assert_false(Game.continue_available())
	assert_eq(Game.load_snapshot(1).get("ok"), true)
	assert_eq(RulesEngine.load_path(PATH).normalize(Game.party_state()), RulesEngine.load_path(PATH).normalize(midpoint))
	var again := (load("res://ui/screens/case_picker.tscn") as PackedScene).instantiate()
	root.add_child(again)
	await (Engine.get_main_loop() as SceneTree).process_frame
	assert_eq((again.find_child("StatusLabel", true, false) as Label).text, UiStrings.CASE_PLAYING)
	again.free()
	Game.spoil_save(true)
	var broken := Game.open_case(PATH)
	assert_false(broken.get("ok"))
	assert_eq(str(broken.get("reason")), "corrupt")
	_end()


func test_solved_case_opens_the_finale_without_touching_last_case() -> void:
	_begin()
	var rules := RulesEngine.load_path(PATH)
	var state := rules.fresh_state()
	var flags: Dictionary = state.get("accusation")
	flags["killer_found"] = true
	flags["motive_found"] = true
	flags["method_found"] = true
	assert_true(SaveState.write_state("blue_siren", _hash(), state))
	SettingsStore.set_last_case_id("")
	assert_false(Game.continue_available())
	var root := (Engine.get_main_loop() as SceneTree).root
	var picker := (load("res://ui/screens/case_picker.tscn") as PackedScene).instantiate()
	root.add_child(picker)
	await (Engine.get_main_loop() as SceneTree).process_frame
	assert_eq((picker.find_child("StatusLabel", true, false) as Label).text, UiStrings.CASE_SOLVED)
	picker.free()
	var finale := (load("res://ui/screens/finale.tscn") as PackedScene).instantiate()
	finale.case_path = PATH
	root.add_child(finale)
	await (Engine.get_main_loop() as SceneTree).process_frame
	assert_true((finale.find_child("FinalText", true, false) as Label).text.contains("Нэнси"))
	assert_eq((finale.find_child("TitleLabel", true, false) as Label).text, UiStrings.VICTORY)
	assert_eq(SettingsStore.last_case_id(), "")
	finale.free()
	_end()


func test_investigation_replaces_the_stub() -> void:
	_begin()
	assert_true(Game.start_case(PATH))
	var root := (Engine.get_main_loop() as SceneTree).root
	var screen := (load("res://ui/screens/investigation.tscn") as PackedScene).instantiate()
	root.add_child(screen)
	await (Engine.get_main_loop() as SceneTree).process_frame
	await (Engine.get_main_loop() as SceneTree).process_frame
	assert_true((screen.find_child("CaseTitle", true, false) as Label).text.contains("Синей сирены"))
	assert_eq((screen.find_child("ToMenuButton", true, false) as Button).text, UiStrings.TO_MAIN_MENU)
	assert_true(screen.find_child("StubNote", true, false) == null)
	var time_board := screen.find_child("TimeBoardButton", true, false) as Button
	assert_false(time_board.disabled)
	assert_eq(time_board.text, UiStrings.TIME_BOARD)
	screen.free()
	_end()


func _reason_is(reason: String, text: String, with_force: bool) -> void:
	SettingsStore.save_value("llm", "developer", with_force)
	var root := (Engine.get_main_loop() as SceneTree).root
	var screen := (load("res://ui/screens/damaged_save.tscn") as PackedScene).instantiate()
	screen.reason = reason
	screen.case_path = PATH
	root.add_child(screen)
	await (Engine.get_main_loop() as SceneTree).process_frame
	assert_eq((screen.find_child("ReasonLabel", true, false) as Label).text, text)
	assert_eq((screen.find_child("TitleLabel", true, false) as Label).text, UiStrings.DAMAGED_TITLE)
	var force := screen.find_child("ForceLoadButton", true, false)
	if with_force:
		assert_true(force != null)
	else:
		assert_true(force == null)
	(screen.find_child("RestartButton", true, false) as Button).pressed.emit()
	await (Engine.get_main_loop() as SceneTree).process_frame
	var confirm := screen.find_child("RestartConfirm", true, false) as Control
	assert_true(confirm.visible)
	assert_eq((confirm.find_child("ConfirmText", true, false) as Label).text, UiStrings.RESTART_CONFIRM)
	await (Engine.get_main_loop() as SceneTree).process_frame
	var cancel := confirm.find_child("CancelButton", true, false) as Button
	assert_eq((Engine.get_main_loop() as SceneTree).root.gui_get_focus_owner(), cancel)
	assert_true(screen.consume_back())
	assert_false(confirm.visible)
	screen.free()


func _sample(rules: RulesEngine) -> Dictionary:
	var state := rules.fresh_state()
	state["board_order"] = ["malone", "ev_scene"]
	state["badges"] = {"evidence": ["ev_scene"], "notebook": ["a_e_viv_up"]}
	state["heard_statements"] = ["a_e_viv_up"]
	(state.get("accusation") as Dictionary)["killer_found"] = true
	var malone: Dictionary = (state.get("characters") as Dictionary).get("malone")
	malone["tension"] = 44
	malone["returned"] = true
	malone["pending_gives"] = ["ev_reel"]
	(malone.get("memory") as Dictionary)["summary"] = "коротко"
	malone["recent_tags"] = ["question"]
	malone["log"] = [{"kind": "notice", "text": "первая"}]
	return state


func _hash() -> String:
	return str(CaseLoader.load_path(PATH).get("case_hash", ""))


func _write_raw(text: String) -> void:
	DirAccess.make_dir_recursive_absolute(SaveState.DIR)
	var file := FileAccess.open(SaveState.slot_path("blue_siren"), FileAccess.WRITE)
	file.store_string(text)
	file.close()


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
	Game.clear_party()
	SaveState.discard("blue_siren")
	for slot in [1, 2, 3]:
		var path := SaveState.snapshot_path("blue_siren", slot)
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(path))


var _config := ""
