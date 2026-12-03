extends TestCase
## Проверка реплики вместо отметок актёра. Без сети.


const PATH := "res://cases/blue_siren.json"


func test_actor_marks_do_not_fill_the_notebook() -> void:
	var rules := RulesEngine.load_path(PATH)
	var state := rules.fresh_state()
	var before: Array = state.get("heard_statements")
	ActorMarks.apply(rules, state, "malone", {
		"voiced": ["s1"],
		"gives_evidence": ["s2"],
		"reply": "Я всё расскажу.",
		"remark": "",
	})
	assert_eq(state.get("heard_statements"), before)
	assert_eq((state.get("opened_evidence") as Array).has("ev_cloakbook"), false)


func test_checker_opens_holder_evidence_and_not_a_hidden_one() -> void:
	var rules := RulesEngine.load_path(PATH)
	var covered := rules.fresh_state()
	var denied := StatementCheck.apply(rules, covered, "agnes", "Пальто не отдам.", {
		"statements": [],
		"handover": ["ev_reel"],
		"consent": [],
		"confessed": [],
	})
	assert_eq((denied.get("opened") as Array).size(), 0)
	assert_false((covered.get("opened_evidence") as Array).has("ev_reel"))
	var book := rules.fresh_state()
	var given := StatementCheck.apply(rules, book, "agnes", "На, читай книгу.", {
		"statements": [{"id": "a_f_book", "core": "full", "parts": [], "quote": "читай книгу", "time_said": "", "fuzzy": false, "fuzzy_phrase": "", "approx_center": ""}],
		"handover": [],
		"consent": ["ev_cloakbook"],
		"confessed": [],
	})
	assert_true((given.get("opened") as Array).has("ev_cloakbook"))
	assert_true((given.get("added") as Array).has("a_f_book"))
	var note := ""
	for row in given.get("feed"):
		if row is Dictionary:
			note = str((row as Dictionary).get("text", ""))
	assert_eq(note, "Новая улика от Агнес: Гардеробная книга")


func test_prompt_does_not_ask_to_repeat_a_forgotten_consent() -> void:
	var rules := RulesEngine.load_path(PATH)
	var case_data := _case()
	var state := rules.fresh_state()
	var turn := rules.apply(state, "agnes", {})
	var built := ActorPrompt.build(case_data, rules, state, "agnes", "Ну так отдашь?", turn.get("turn_event", []), [])
	assert_false(str(built.get("system", "")).contains("отдать „Гардеробная книга“"))
	assert_false(str(built.get("schema", {})).contains("gives_evidence"))
	assert_false(str(built.get("schema", {})).contains("voiced"))


func test_reply_text_stays_out_of_the_turn_log() -> void:
	var saved := TurnLog.path
	TurnLog.path = "user://logs/marks_test.log"
	if FileAccess.file_exists(TurnLog.path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(TurnLog.path))
	var rules := RulesEngine.load_path(PATH)
	var case_data := _case()
	var state := rules.fresh_state()
	var turn := rules.apply(state, "malone", {})
	var client := MockLLMClient.new()
	client.enqueue({
		"ok": true,
		"json": {
			"tactic": "question",
			"impact": 0,
			"emotion": "angry",
			"reply": "Я был в баре и никуда не ходил.",
			"remark": "",
		},
		"raw_text": "",
		"error": "",
	})
	var session := TurnSession.new()
	session.instant = true
	var result: Dictionary = await session.play(client, rules, case_data, state, "malone", {}, "Где ты был?", turn)
	assert_true(result.get("ok"))
	var text := FileAccess.get_file_as_string(TurnLog.path)
	assert_false(text.contains("никуда не ходил"))
	assert_false(text.contains("нет в картине"))
	client.free()
	TurnLog.path = saved


func test_service_does_not_fill_the_notebook() -> void:
	var config_path := SettingsStore.PATH
	var previous := FileAccess.get_file_as_string(config_path) if FileAccess.file_exists(config_path) else ""
	Game.cancel_turn()
	Game.clear_party()
	SaveState.discard("blue_siren")
	assert_true(Game.start_case(PATH))
	var message := Game.dev_record_statements()
	assert_eq(message, UiStrings.RECORD_DISABLED)
	assert_eq(Game.notebook_rows().size(), 0)
	var root := (Engine.get_main_loop() as SceneTree).root
	var screen: Node = load("res://ui/screens/service.tscn").instantiate()
	root.add_child(screen)
	await (Engine.get_main_loop() as SceneTree).process_frame
	assert_true(screen.find_child("RecordStatementsButton", true, false) == null)
	assert_true(screen.find_child("PartEditorButton", true, false) != null)
	assert_true((screen.find_child("CheckSpendLabel", true, false) as Label).text.begins_with("Проверка:"))
	screen.free()
	Game.clear_party()
	SaveState.discard("blue_siren")
	SettingsStore.invalidate_cache()
	if previous == "":
		if FileAccess.file_exists(config_path):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(config_path))
	else:
		var file := FileAccess.open(config_path, FileAccess.WRITE)
		file.store_string(previous)
		file.close()
	SettingsStore.invalidate_cache()


func _case() -> Dictionary:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(PATH))
	return parsed if parsed is Dictionary else {}
