extends TestCase

const PATH := "res://cases/dead_air.json"
const BLUE := "res://cases/blue_siren.json"
const BLUE_HASH := "afa3b10f120bbf1561ad69c8d5fd7be5be6daf0629d428137ffe1478544a9430"


func test_document_and_testimony_both_reveal_the_method_and_leave_motive_separate() -> void:
	var data: Dictionary = CaseLoader.load_path(PATH).data
	var rules := RulesEngine.new(data)
	assert_true(rules.ok)
	for document in [true, false]:
		var state := rules.fresh_state()
		assert_eq(state.opened_evidence, ["ev_rundown", "ev_round"])
		assert_eq(rules.give(state, "boris", ["ev_recovered"]).rejected, ["ev_recovered"])
		var wrong_holder := rules.give(state, "vera", ["ev_dispatch"])
		assert_eq(wrong_holder.rejected, ["ev_dispatch"])
		var engineer := _checked(rules, state, "ilya", "i_loan", "ev_check")
		assert_eq(engineer.added, ["i_loan"])
		assert_eq(engineer.opened, ["ev_check"])
		state = engineer.state
		var with_relief := _checked(rules, state, "ilya", "i_relief")
		assert_eq(rules.apply(with_relief.state, "vera", {"retell": ["i_relief"]}).removed, ["v_cover"])
		if document:
			state = _checked(rules, state, "nina", "", "ev_dispatch").state
			var oral := rules.apply(state, "boris", {"oral_evidence": ["ev_dispatch", "ev_check"]})
			assert_eq(oral.removed, [])
			assert_true(oral.demand_show.has("ev_dispatch"))
			assert_true(oral.demand_show.has("ev_check"))
			state = rules.apply(state, "boris", {"show": ["ev_dispatch"]}).state
		else:
			assert_eq(rules.hear(state, "vera", ["v_sighting"]).rejected, ["v_sighting"])
			var found := rules.apply(state, "vera", {"show": ["ev_round"]})
			assert_eq(found.removed, ["v_cover"])
			state = _checked(rules, found.state, "vera", "v_sighting").state
			state = rules.apply(state, "boris", {"retell": ["v_sighting"]}).state
			assert_false(state.opened_evidence.has("ev_dispatch"))
		assert_true(rules.active_layers(state, "boris").has("b_delivery_cover"))
		state = rules.apply(state, "boris", {"retell": ["i_loan"]}).state
		var opened := rules.apply(state, "boris", {"show": ["ev_check"]})
		assert_eq(opened.removed, ["b_delivery_cover"])
		assert_eq(rules.active_layers(opened.state, "boris"), ["b_motive_cover"])
		var recovered := _checked(rules, opened.state, "boris", "b_moved", "ev_recovered")
		assert_eq(recovered.added, ["b_moved"])
		assert_eq(recovered.opened, ["ev_recovered"])

		state = _checked(rules, recovered.state, "vera", "v_content").state
		state = _checked(rules, state, "nina", "", "ev_payment").state
		var payment := rules.apply(state, "boris", {"show": ["ev_payment"]})
		assert_eq(payment.removed, [])
		var exposed := rules.apply(payment.state, "boris", {"retell": ["v_content"]})
		assert_eq(exposed.removed, ["b_motive_cover"])
		var heard := _checked(rules, exposed.state, "boris", "b_motive")
		assert_eq(heard.added, ["b_motive"])
		var unrelated := str(ActorPrompt.build(data, rules, heard.state, "ilya", "Что было на записи?", []).system)
		assert_false(unrelated.contains("Павел Ракитин"))
		assert_false(unrelated.contains("Я снял чёрную коробку"))
		var finale := rules.finale()
		var solved := rules.accuse(heard.state, "boris", finale.motive_options[1].text, finale.method_options[2].text)
		assert_true(solved.solved)


func test_pressure_and_guesses_without_proof_keep_secrets_out_of_actor_requests() -> void:
	var data: Dictionary = CaseLoader.load_path(PATH).data
	var rules := RulesEngine.new(data)
	var state := rules.fresh_state()
	var hidden := ["Павел Ракитин", "Я снял чёрную коробку", "Из коридора я видела", "Мастер-лента из футляра Р-4"]
	var before := int(state.characters.boris.tension)
	for tactic in ["accusation", "threat", "rudeness", "accusation", "threat", "rudeness"]:
		var action := {"show": ["ev_dispatch", "ev_recovered"], "retell": ["v_sighting"], "oral_statements": ["i_loan"]}
		var turn := rules.apply(state, "boris", action)
		assert_eq(turn.removed, [])
		state = turn.state
		var phase := Tension.opening(rules, data, state, "boris", action, turn)
		Tension.closing(data, state, "boris", {"marks_ok": true, "tactic": tactic, "impact": 3}, "Признавайтесь!", phase, {}, [])
	assert_true(int(state.characters.boris.tension) > before)
	assert_eq(rules.active_layers(state, "boris"), ["b_delivery_cover", "b_motive_cover"])
	assert_eq(state.opened_evidence, ["ev_rundown", "ev_round"])
	for character in ["vera", "ilya", "nina", "boris"]:
		var prompt := ActorPrompt.build(data, rules, state, character, "Что произошло?", [])
		for secret in hidden:
			assert_false(str(prompt.system).contains(secret), character + ": " + secret)
	assert_false(str(ActorPrompt.build(data, rules, state, "ilya", "Что было на записи?", []).system).contains("выездная запись «С воды» была отменена"))
	assert_true(InworldVoices.distinct(data.characters))


func test_main_menu_opens_both_cases_and_keeps_blue_siren_save_separate() -> void:
	var cfg := SettingsStore.PATH
	var previous := FileAccess.get_file_as_string(cfg) if FileAccess.file_exists(cfg) else ""
	Game.clear_party()
	for id in ["blue_siren", "dead_air"]:
		SaveState.discard(id)
	SettingsStore.save_value("voice", "enabled", false)
	SettingsStore.save_value("mic", "enabled", false)
	SettingsStore.save_value("llm", "provider", "mock")
	LLM.reload_client()
	Speaker.apply_settings()
	var tree := Engine.get_main_loop() as SceneTree
	var main := (load("res://src/main.tscn") as PackedScene).instantiate()
	tree.root.add_child(main)
	await _frames(2)
	_press(main._screen, "CasePickButton")
	_press(main._screen, "Case_blue_siren")
	assert_eq(main._place, "briefing")
	_press(main._screen, "StartButton")
	assert_eq(main._place, "investigation")
	assert_eq(Game.case_hash, BLUE_HASH)
	assert_true(Game.select_character("vivian"))
	var blue_save := FileAccess.get_file_as_bytes(SaveState.slot_path("blue_siren"))
	assert_false(blue_save.is_empty())
	_press(main._screen, "AccuseButton")
	assert_eq((main._screen.find_child("KillerHeading", true, false) as Label).text, UiStrings.KILLER)
	main.show_menu()

	_press(main._screen, "CasePickButton")
	_press(main._screen, "Case_dead_air")
	assert_eq(main._place, "briefing")
	assert_eq((main._screen.find_child("CaseTitle", true, false) as Label).text, "Мёртвый эфир")
	_press(main._screen, "StartButton")
	assert_eq(main._place, "investigation")
	assert_eq(Game.case_id, "dead_air")
	assert_eq(Game.current_character_id(), "vera")
	assert_eq(Game.party_state().opened_evidence, ["ev_rundown", "ev_round"])
	_press(main._screen, "Person_nina")
	assert_eq(Game.current_character_id(), "nina")
	var clerk := LLM.client as MockLLMClient
	var check := Game._checker_client() as MockLLMClient
	var checks_before := check.calls.size()
	clerk.enqueue({"ok": true, "json": {"reply": "Вот журнал стойки возврата, возьмите.", "remark": ""}})
	check.enqueue({"ok": true, "json": {"statements": [], "handover": ["ev_dispatch"], "consent": [], "confessed": []}})
	var question := main._screen.find_child("QuestionField", true, false) as TextEdit
	question.text = "Покажите журнал стойки возврата."
	_press(main._screen, "SendButton")
	await _frames(4)
	assert_eq(clerk.calls.size(), 1, "одна новая реплика актёра")
	assert_eq(check.calls.size() - checks_before, 1, "одна новая проверка реплики")
	assert_true(Game.party_state().opened_evidence.has("ev_dispatch"))
	assert_true(SaveState.read("dead_air").state.opened_evidence.has("ev_dispatch"))
	assert_eq(SaveState.read("dead_air").state.current_character_id, "nina")
	assert_eq(FileAccess.get_file_as_bytes(SaveState.slot_path("blue_siren")), blue_save)

	_press(main._screen, "AccuseButton")
	assert_eq((main._screen.find_child("KillerHeading", true, false) as Label).text, "Кто забрал ленту")
	_press(main._screen, "Option_killer_boris")
	_press(main._screen, "Option_motive_1")
	_press(main._screen, "Option_method_2")
	_press(main._screen, "SubmitAccusation")
	await _frames(2)
	assert_eq(main._place, "finale")
	assert_true((main._screen.find_child("FinalText", true, false) as Label).text.contains("ленту вернули целой"))
	assert_eq(FileAccess.get_file_as_bytes(SaveState.slot_path("blue_siren")), blue_save)
	main.show_menu()
	_press(main._screen, "CasePickButton")
	var blue_card := main._screen.find_child("Case_blue_siren", true, false) as Control
	_press(blue_card.get_parent(), "ResumeButton")
	assert_eq(main._place, "investigation")
	assert_eq(Game.current_character_id(), "vivian")
	assert_eq(Game.case_hash, BLUE_HASH)
	assert_eq(Game.inspect("dead_air", str(CaseLoader.load_path(PATH).case_hash)).status, "solved")
	main.free()
	Game.clear_party()
	for id in ["blue_siren", "dead_air"]:
		SaveState.discard(id)
	if previous.is_empty():
		DirAccess.remove_absolute(cfg)
	else:
		var file := FileAccess.open(cfg, FileAccess.WRITE)
		file.store_string(previous)
		file.close()
	SettingsStore.invalidate_cache()
	LLMConfig.invalidate_cache()
	LLM.reload_client()
	Speaker.apply_settings()


func _checked(rules: RulesEngine, state: Dictionary, who: String, statement: String, item := "") -> Dictionary:
	var line := rules.statement_essence(statement) if statement != "" else "Вот документ, возьмите."
	var statements := [{"id": statement, "spoken": true, "quote": line}] if statement != "" else []
	return StatementCheck.apply(rules, state, who, line, {"statements": statements, "handover": [item] if item != "" else []})


func _press(screen: Node, name: String) -> void:
	var button := screen.find_child(name, true, false) as Button
	assert_true(button != null, name)
	if button != null:
		button.pressed.emit()


func _frames(count: int) -> void:
	for _index in count:
		await (Engine.get_main_loop() as SceneTree).process_frame
