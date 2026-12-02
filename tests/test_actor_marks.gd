extends TestCase
## Шаг 7а: отметки актёра, забытое согласие, служебная запись в блокнот. Без сети.

const PATH := "res://cases/blue_siren.json"


func test_voiced_mark_fills_the_notebook_and_rejects_the_rest() -> void:
	var rules := RulesEngine.load_path(PATH)
	var state := rules.fresh_state()
	var element_id := str(rules.visible_statement_ids(state, "malone")[0])
	var label := _label(rules, state, "malone", element_id)
	assert_true(label != "")
	var heard := ActorMarks.apply(rules, state, "malone", {"voiced": [label], "gives_evidence": [], "reply": "Скажу как было.", "remark": ""})
	assert_true((heard.get("added") as Array).has(element_id))
	assert_true(_ids(rules.notebook(state)).has(element_id))
	var again := ActorMarks.apply(rules, state, "malone", {"voiced": [label], "gives_evidence": [], "reply": "Ещё раз то же.", "remark": ""})
	assert_eq((again.get("added") as Array).size(), 0)
	var fresh := rules.fresh_state()
	var before := fresh.duplicate(true)
	# У «Синей сирены» скрывающие легенды снимаемые и без метки.
	# Неснимаемая скрывающая (AI_PROTOCOL §2.2, §5.2) получает метку — её voiced отбрасывается.
	var coat: Dictionary = rules._rules.layers["agnes_l_coat"]
	var legend: Dictionary = coat["L"]
	legend["lock"] = null
	var hidden := _hidden_label(rules, fresh, "agnes")
	assert_true(hidden != "")
	var rejected := ActorMarks.apply(rules, fresh, "agnes", {
		"voiced": ["s99", "m_e_alone", hidden],
		"gives_evidence": [],
		"reply": "Я признаюсь в том, чего в деле нет, на Кленовой улице.",
		"remark": "",
	})
	assert_eq(fresh.get("heard_statements"), before.get("heard_statements"))
	assert_eq(fresh.get("opened_evidence"), before.get("opened_evidence"))
	var reasons := _reasons(rejected.get("rejected"))
	assert_true(reasons.has("нет в картине"))
	assert_true(reasons.has("скрытая легенда"))
	assert_false(_ids(rules.notebook(fresh)).has("a_f_coat"))


func test_keeper_gives_an_open_fact_and_not_one_under_a_lie() -> void:
	var rules := RulesEngine.load_path(PATH)
	var covered := rules.fresh_state()
	assert_eq(_label(rules, covered, "agnes", "a_f_coat"), "")
	var denied := ActorMarks.apply(rules, covered, "agnes", {
		"voiced": [],
		"gives_evidence": ["a_f_coat"],
		"reply": "Пальто не отдам.",
		"remark": "",
	})
	assert_false((covered.get("opened_evidence") as Array).has("ev_reel"))
	assert_eq((denied.get("opened") as Array).size(), 0)
	assert_true(_reasons(denied.get("rejected")).has("нет в картине"))
	var people: Dictionary = covered.get("characters")
	var card: Dictionary = people.get("agnes")
	var removed: Array = card.get("removed_layers")
	removed.append("agnes_l_coat")
	card["removed_layers"] = removed
	people["agnes"] = card
	covered["characters"] = people
	var coat := _label(rules, covered, "agnes", "a_f_coat")
	assert_true(coat != "")
	var opened := ActorMarks.apply(rules, covered, "agnes", {
		"voiced": [],
		"gives_evidence": [coat],
		"reply": "Держите пальто.",
		"remark": "",
	})
	assert_true((opened.get("opened") as Array).has("ev_reel"))
	var book_state := rules.fresh_state()
	var book := _label(rules, book_state, "agnes", "a_f_book")
	assert_true(book != "")
	var given := ActorMarks.apply(rules, book_state, "agnes", {
		"voiced": [book],
		"gives_evidence": [book],
		"reply": "На, читай, только не слюнявь.",
		"remark": "вытаскивает тетрадь",
	})
	assert_true((given.get("opened") as Array).has("ev_cloakbook"))
	assert_true((given.get("added") as Array).has("a_f_book"))
	var note := ""
	for row in given.get("feed"):
		if row is Dictionary:
			note = str((row as Dictionary).get("text", ""))
	assert_eq(note, "Новая улика от Агнес: Гардеробная книга")


func test_forgotten_consent_reminds_once_and_then_clears() -> void:
	var rules := RulesEngine.load_path(PATH)
	var case_data := _case()
	var state := rules.fresh_state()
	var pending := ActorMarks.apply(rules, state, "agnes", {
		"voiced": [],
		"gives_evidence": [],
		"reply": "Вот, держите книгу.",
		"remark": "",
	})
	assert_false((state.get("opened_evidence") as Array).has("ev_cloakbook"))
	assert_eq(pending.get("pending"), ["ev_cloakbook"])
	var turn := rules.apply(state, "agnes", {})
	var built := ActorPrompt.build(case_data, rules, state, "agnes", "Ну так отдашь?", turn.get("turn_event", []), [])
	assert_true(str(built.get("system", "")).contains("отдать „Гардеробная книга“"))
	var book := _label(rules, state, "agnes", "a_f_book")
	var gave := ActorMarks.apply(rules, state, "agnes", {
		"voiced": [],
		"gives_evidence": [book],
		"reply": "Ладно, забирай.",
		"remark": "",
	})
	assert_true((gave.get("opened") as Array).has("ev_cloakbook"))
	assert_eq(gave.get("pending"), [])
	var quiet := rules.fresh_state()
	ActorMarks.apply(rules, quiet, "agnes", {
		"voiced": [],
		"gives_evidence": [],
		"reply": "Вот, держите книгу.",
		"remark": "",
	})
	var skipped := ActorMarks.apply(rules, quiet, "agnes", {
		"voiced": [],
		"gives_evidence": [],
		"reply": "Я просто вяжу.",
		"remark": "щурится",
	})
	assert_eq(skipped.get("pending"), [])
	assert_false((quiet.get("opened_evidence") as Array).has("ev_cloakbook"))


func test_rejected_marks_go_to_the_log_without_the_reply() -> void:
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
			"voiced": ["s99"],
			"gives_evidence": [],
		},
		"raw_text": "",
		"error": "",
	})
	var session := TurnSession.new()
	session.instant = true
	var result: Dictionary = await session.play(client, rules, case_data, state, "malone", {}, "Где ты был?", turn)
	assert_true(result.get("ok"))
	assert_eq(client.calls.size(), 1)
	var text := FileAccess.get_file_as_string(TurnLog.path)
	assert_true(text.contains("нет в картине"))
	assert_true(text.contains("s99"))
	assert_false(text.contains("никуда не ходил"))
	client.free()
	TurnLog.path = saved


func test_service_records_important_statements_without_a_model() -> void:
	var config_path := SettingsStore.PATH
	var previous := FileAccess.get_file_as_string(config_path) if FileAccess.file_exists(config_path) else ""
	Game.cancel_turn()
	Game.clear_party()
	SaveState.discard("blue_siren")
	assert_true(Game.start_case(PATH))
	var first := Game.dev_record_statements()
	assert_true(first.contains("записано"))
	assert_true(Game.notebook_rows().size() > 0)
	assert_true(Game.notebook_badges().size() > 0)
	var second := Game.dev_record_statements()
	assert_eq(second, UiStrings.statements_recorded(0))
	Game.clear_party()
	SaveState.discard("blue_siren")
	if previous == "":
		if FileAccess.file_exists(config_path):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(config_path))
	else:
		var file := FileAccess.open(config_path, FileAccess.WRITE)
		file.store_string(previous)
		file.close()
	SettingsStore.invalidate_cache()


func _label(rules: RulesEngine, state: Dictionary, character_id: String, element_id: String) -> String:
	var labels := ActorPrompt.label_map(rules, state, character_id)
	for key in labels.keys():
		if str(labels[key]) == element_id:
			return str(key)
	return ""


func _hidden_label(rules: RulesEngine, state: Dictionary, character_id: String) -> String:
	var labels := ActorPrompt.label_map(rules, state, character_id)
	var hidden := {}
	for raw in rules.world(state, character_id):
		if raw is Dictionary and str((raw as Dictionary).get("role", "")) == "hidden":
			hidden[str((raw as Dictionary).get("id", ""))] = true
	for key in labels.keys():
		if hidden.has(str(labels[key])):
			return str(key)
	return ""


func _ids(rows: Array) -> Array:
	var found: Array = []
	for row in rows:
		if row is Dictionary:
			found.append(str((row as Dictionary).get("id", "")))
	return found


func _reasons(rows: Variant) -> PackedStringArray:
	var found := PackedStringArray()
	if rows is Array:
		for row in rows:
			if row is Dictionary:
				found.append(str((row as Dictionary).get("reason", "")))
	return found


func _case() -> Dictionary:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(PATH))
	return parsed if parsed is Dictionary else {}
