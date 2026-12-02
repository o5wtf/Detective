extends TestCase
## Шаг 6а: промпт, сессия на заглушке клиента, фильтр фактов, журнал. Без сети.

const PATH := "res://cases/blue_siren.json"

var _config := ""
var _env := ""
var _log := ""


func test_catalog_names_the_dialogue_model() -> void:
	var row := ModelCatalog.find("gemini-3.5-flash-lite")
	assert_eq(str(row.get("provider", "")), "gemini")
	assert_true(ModelCatalog.supports("gemini-3.5-flash-lite", "json_schema"))
	assert_true(ModelCatalog.supports("gemini-3.5-flash-lite", "audio_in"))
	assert_true(ModelCatalog.supports("gemini-3.5-flash-lite", "stream"))
	assert_true(ModelCatalog.roles_of("gemini-3.5-flash-lite").has("actor"))
	assert_eq(ModelCatalog.provider_of("нет-такой"), "")


func test_prompt_stable_prefix_and_no_hidden_truth() -> void:
	var rules := RulesEngine.load_path(PATH)
	var case_data := _case()
	var state := rules.fresh_state()
	TurnSession.remember(state, "malone", "character", "Уникальная старая реплика про причал")
	var first := ActorPrompt.build(case_data, rules, state, "malone", "Что ты делал вечером?", [], [])
	var second := ActorPrompt.build(case_data, rules, state, "malone", "Совсем другой вопрос", [], [])
	assert_eq(first.get("stable"), second.get("stable"))
	var stable := str(first.get("stable", ""))
	var system := str(first.get("system", ""))
	assert_true(system.begins_with(stable))
	assert_true(stable.contains("Порт-Мерси"))
	assert_true(stable.contains("проданный бой"))
	assert_false(stable.contains("Уникальная старая реплика"))
	assert_true(system.contains("Уникальная старая реплика"))
	assert_false(system.contains("m_s_fight"))
	assert_false(stable.contains("Что ты делал вечером?"))
	var opened := state.duplicate(true)
	var characters: Dictionary = opened.get("characters")
	var card: Dictionary = characters.get("malone")
	var removed: Array = card.get("removed_layers")
	removed.append(_layer_ids(_layers(case_data, "malone"))[0])
	card["removed_layers"] = removed
	characters["malone"] = card
	opened["characters"] = characters
	var third := ActorPrompt.build(case_data, rules, opened, "malone", "Что ты делал вечером?", [], [])
	assert_eq(first.get("stable"), third.get("stable"))
	var ids := _forbidden_ids(case_data)
	for character in case_data.get("characters", []):
		if not (character is Dictionary):
			continue
		var character_id := str((character as Dictionary).get("id", ""))
		for subset in _subsets(_layer_ids(_layers(case_data, character_id))):
			var draft := rules.fresh_state()
			var people: Dictionary = draft.get("characters")
			var body: Dictionary = people.get(character_id)
			body["removed_layers"] = subset
			people[character_id] = body
			draft["characters"] = people
			var built := ActorPrompt.build(case_data, rules, draft, character_id, "Вопрос", [], [])
			if not _clean(str(built.get("system", "")), case_data, character, rules, draft, ids):
				return


func test_reply_checks_and_fact_words() -> void:
	assert_true(ReplyCheck.wrong_language("Hello there, how are you doing today?", "ru"))
	assert_false(ReplyCheck.wrong_language("Ну чё, коп, я был в баре.", "ru"))
	assert_true(ReplyCheck.service_marks("Это ТВОЯ ВЕРСИЯ, понял?"))
	assert_true(ReplyCheck.service_marks("Смотри s1 и всё"))
	assert_false(ReplyCheck.service_marks("Я был в баре и наливал."))
	var seen := "Ковальски Порт-Мерси Вивиан 21:00"
	assert_eq(FactFilter.scan("Хозяин был жмот, а Ковальски это помнит.", "", seen).size(), 0)
	assert_true(FactFilter.scan("Я видел Зорбана у причала.", "", seen).has("Зорбана"))
	assert_true(FactFilter.scan("Я ушёл в 04:44 и всё.", "", seen).has("04:44"))
	assert_eq(FactFilter.scan("Зорбан пришёл утром.", "", seen).size(), 0)


func test_failure_returns_the_line_and_blocked_has_no_retry() -> void:
	_begin()
	SettingsStore.save_value("llm", "provider", "mock")
	SettingsStore.save_value("llm", "developer", false)
	LLMConfig.invalidate_cache()
	LLM.reload_client()
	assert_true(Game.start_case(PATH))
	assert_false(Game.uses_stub())
	var screen := await _open()
	var before: Array = Game.log_lines("malone").duplicate(true)
	var field := screen.find_child("QuestionField", true, false) as TextEdit
	field.text = "Где ты был?"
	assert_true(screen._submit())
	assert_eq(field.text, "Где ты был?")
	assert_eq(Game.log_lines("malone"), before)
	assert_false(Game.is_busy)
	assert_true(str(Game.pending.get("notice", "")).contains("Не удалось"))
	assert_true(Game.pending.get("retry") == true)
	assert_true(screen.find_child("RetryTurnButton", true, false) != null)
	screen.free()
	Game.clear_party()
	SaveState.discard("blue_siren")
	LLM.reload_client()
	var blocked := LLM.client as MockLLMClient
	blocked.enqueue({"ok": false, "error": "blocked", "json": {}, "raw_text": ""})
	assert_true(Game.start_case(PATH))
	var again := await _open()
	var line := again.find_child("QuestionField", true, false) as TextEdit
	line.text = "Где ты был?"
	assert_true(again._submit())
	assert_eq(line.text, "Где ты был?")
	assert_true(str(Game.pending.get("notice", "")).contains("переформулировать"))
	assert_false(Game.pending.get("retry") == true)
	assert_true(again.find_child("RetryTurnButton", true, false) == null)
	assert_eq(blocked.calls.size(), 1)
	again.free()
	_end()


func test_missing_key_offers_settings_and_sends_nothing() -> void:
	_begin()
	SettingsStore.save_value("llm", "provider", "gemini")
	SettingsStore.save_value("llm", "api_key", "")
	SettingsStore.save_value("llm", "developer", false)
	LLMConfig.invalidate_cache()
	assert_true(Game.start_case(PATH))
	var screen := await _open()
	var before := Game.log_lines("malone").size()
	var field := screen.find_child("QuestionField", true, false) as TextEdit
	field.text = "Где ты был?"
	assert_true(screen._submit())
	assert_eq(field.text, "Где ты был?")
	assert_eq(Game.log_lines("malone").size(), before)
	assert_true(str(Game.pending.get("notice", "")).contains("ключ"))
	assert_true(Game.pending.get("settings") == true)
	assert_false(Game.pending.get("retry") == true)
	assert_true(screen.find_child("TurnSettingsButton", true, false) != null)
	assert_true(screen.find_child("RetryTurnButton", true, false) == null)
	screen.free()
	_end()


func test_session_retries_ceiling_and_fact_check() -> void:
	_begin()
	var rules := RulesEngine.load_path(PATH)
	var case_data := _case()
	var state := rules.fresh_state()
	var turn := rules.apply(state, "malone", {})
	var offline := {"ok": false, "error": "offline", "json": {}, "raw_text": ""}
	var client := MockLLMClient.new()
	client.enqueue(offline)
	client.enqueue(offline)
	client.enqueue(_reply("Бармен я. Никуда не ходил."))
	var session := TurnSession.new()
	session.instant = true
	var result: Dictionary = await session.play(client, rules, case_data, state, "malone", {}, "Где ты был?", turn)
	assert_true(result.get("ok"))
	assert_eq(client.calls.size(), 3)
	assert_true(str(result.get("reply", "")).contains("Бармен"))
	client.free()
	var hungry := HungrySession.new()
	hungry.instant = true
	var storm := MockLLMClient.new()
	for _i in 20:
		storm.enqueue(offline)
	var capped: Dictionary = await hungry.play(storm, rules, case_data, state, "malone", {}, "Где ты был?", turn)
	assert_false(capped.get("ok"))
	assert_true(capped.get("ceiling"))
	assert_eq(storm.calls.size(), TurnSession.CEILING)
	storm.free()
	var facts := MockLLMClient.new()
	facts.enqueue(_reply("Я видел Зорбана у причала."))
	facts.enqueue({"ok": true, "json": {"new_facts": ["Зорбан"]}, "raw_text": "", "error": ""})
	facts.enqueue(_reply("Не помню точно, ничего такого."))
	var memory_state := rules.fresh_state()
	var people: Dictionary = memory_state.get("characters")
	var card: Dictionary = people.get("malone")
	var memory: Dictionary = card.get("memory")
	memory["summary"] = "СЕКРЕТНАЯВЫЖИМКА"
	card["memory"] = memory
	people["malone"] = card
	memory_state["characters"] = people
	var checked := TurnSession.new()
	checked.instant = true
	var filtered: Dictionary = await checked.play(facts, rules, case_data, memory_state, "malone", {}, "Кого видел?", turn)
	assert_true(filtered.get("ok"))
	assert_eq(facts.calls.size(), 3)
	assert_true(str(filtered.get("reply", "")).contains("Не помню"))
	assert_true(filtered.get("fact_check"))
	assert_false(str(facts.calls[1].get("user", "")).contains("СЕКРЕТНАЯВЫЖИМКА"))
	assert_true(str(facts.calls[0].get("system", "")).contains("СЕКРЕТНАЯВЫЖИМКА"))
	assert_true(str(facts.calls[2].get("system", "")).contains("Не называй"))
	facts.free()
	var known := MockLLMClient.new()
	known.enqueue(_reply("Хозяин был жмот, а Ковальски это помнит."))
	var plain := TurnSession.new()
	plain.instant = true
	var clean: Dictionary = await plain.play(known, rules, case_data, state, "malone", {}, "Расскажи про бокс", turn)
	assert_true(clean.get("ok"))
	assert_eq(known.calls.size(), 1)
	assert_false(clean.get("fact_check"))
	known.free()
	var echo := MockLLMClient.new()
	var greeting := "Ну чё, коп. Я его и нашёл. Дверь вынес плечом — и вот."
	rules.append_log(state, "malone", {"kind": "reply", "text": greeting})
	echo.enqueue(_reply(greeting))
	echo.enqueue(_reply("Бармен я, и всё тут."))
	var repeat := TurnSession.new()
	repeat.instant = true
	var varied: Dictionary = await repeat.play(echo, rules, case_data, state, "malone", {}, "Ну?", turn)
	assert_true(varied.get("ok"))
	assert_eq(echo.calls.size(), 2)
	assert_true(str(varied.get("reply", "")).contains("Бармен"))
	assert_true(str(echo.calls[1].get("system", "")).contains("другими словами"))
	echo.free()
	_end()


func test_turn_log_has_no_key_and_no_text() -> void:
	_begin()
	TurnLog.write({
		"t": 1,
		"model": "gemini-3.5-flash-lite",
		"role": "actor",
		"reply": "секретная реплика",
		"api_key": "SECRETKEY",
		"player": "Где ты был?",
		"error": "",
		"requests": 1,
		"reply_ready_s": 1.2,
	})
	var text := FileAccess.get_file_as_string(TurnLog.path)
	assert_false(text.contains("секретная реплика"))
	assert_false(text.contains("SECRETKEY"))
	assert_false(text.contains("Где ты был?"))
	assert_true(text.contains("gemini-3.5-flash-lite"))
	assert_eq(TurnLog.last_ready_line(), "реплика готова через 1,2 с")
	_end()


func _clean(prompt: String, case_data: Dictionary, character: Dictionary, rules: RulesEngine, state: Dictionary, ids: PackedStringArray) -> bool:
	var character_id := str(character.get("id", ""))
	for bad in ids:
		if bad != "" and prompt.contains(bad):
			fail("%s содержит id %s" % [character_id, bad])
			return false
	if prompt.contains("require_show") or prompt.contains("relieved"):
		fail("%s содержит служебное поле" % character_id)
		return false
	var visible := _visible(case_data, character, rules, state)
	for text in _long_strings(character):
		if text.length() < 24 or visible.contains(text):
			continue
		if prompt.contains(text):
			fail("%s содержит скрытое: %s" % [character_id, text.substr(0, 48)])
			return false
	for other in case_data.get("characters", []):
		if not (other is Dictionary) or str((other as Dictionary).get("id", "")) == character_id:
			continue
		for text in _long_strings(other):
			if text.length() < 40 or visible.contains(text):
				continue
			if prompt.contains(text):
				fail("%s содержит чужое: %s" % [character_id, text.substr(0, 48)])
				return false
	return true


func _visible(case_data: Dictionary, character: Dictionary, rules: RulesEngine, state: Dictionary) -> String:
	var parts: PackedStringArray = []
	for key in ["briefing", "atmosphere", "world"]:
		parts.append(str(case_data.get(key, "")))
	var investigator: Dictionary = case_data.get("investigator", {}) if case_data.get("investigator") is Dictionary else {}
	parts.append(str(investigator.get("description", "")))
	for key in ["name", "role", "biography", "appearance", "behavior", "dialogue_goal", "attitude_to_investigator", "greeting"]:
		parts.append(str(character.get(key, "")))
	var speech: Dictionary = character.get("speech_style", {}) if character.get("speech_style") is Dictionary else {}
	parts.append(str(speech.get("description", "")))
	for sample in _array(speech.get("sample_lines")):
		parts.append(str(sample))
	for story in _array(character.get("stories")):
		if story is Dictionary:
			parts.append(str((story as Dictionary).get("topic", "")))
			parts.append(str((story as Dictionary).get("text", "")))
	for row in _array(character.get("relationships")):
		if row is Dictionary:
			parts.append(str((row as Dictionary).get("text", "")))
	var temper: Dictionary = character.get("temperament", {}) if character.get("temperament") is Dictionary else {}
	for topic in _array(temper.get("sore_topics")):
		if topic is Dictionary:
			parts.append(str((topic as Dictionary).get("text", "")))
	var signs: Dictionary = temper.get("signs", {}) if temper.get("signs") is Dictionary else {}
	for step in signs.keys():
		parts.append(str(signs[step]))
	for item in rules.world(state, str(character.get("id", ""))):
		if item is Dictionary:
			for key in ["text", "details", "place", "lie_motive", "weak_spots"]:
				parts.append(str((item as Dictionary).get(key, "")))
	return "\n".join(parts)


func _long_strings(node: Variant) -> PackedStringArray:
	var found := PackedStringArray()
	_collect_strings(node, found)
	return found


func _collect_strings(node: Variant, found: PackedStringArray) -> void:
	if node is Dictionary:
		for key in (node as Dictionary).keys():
			var value: Variant = (node as Dictionary)[key]
			if (str(key) == "text" or str(key) == "details" or str(key) == "place" or str(key) == "biography") and value is String:
				found.append(str(value))
			else:
				_collect_strings(value, found)
	elif node is Array:
		for item in node:
			_collect_strings(item, found)


func _forbidden_ids(case_data: Dictionary) -> PackedStringArray:
	var ids := PackedStringArray()
	for evidence in _array(case_data.get("evidence")):
		if evidence is Dictionary:
			ids.append(str((evidence as Dictionary).get("id", "")))
	for character in _array(case_data.get("characters")):
		if not (character is Dictionary):
			continue
		for story in _array((character as Dictionary).get("stories")):
			if story is Dictionary:
				ids.append(str((story as Dictionary).get("id", "")))
		_collect_ids(_array((character as Dictionary).get("layers")), ids)
	return ids


func _collect_ids(layers: Array, ids: PackedStringArray) -> void:
	for layer in layers:
		if not (layer is Dictionary):
			continue
		ids.append(str((layer as Dictionary).get("id", "")))
		_collect_ids(_array((layer as Dictionary).get("sub_layers")), ids)


func _layer_ids(layers: Array) -> Array:
	var ids: Array = []
	_collect_layer_list(layers, ids)
	return ids


func _collect_layer_list(layers: Array, ids: Array) -> void:
	for layer in layers:
		if layer is Dictionary:
			ids.append(str((layer as Dictionary).get("id", "")))
			_collect_layer_list(_array((layer as Dictionary).get("sub_layers")), ids)


func _layers(case_data: Dictionary, character_id: String) -> Array:
	for character in _array(case_data.get("characters")):
		if character is Dictionary and str((character as Dictionary).get("id", "")) == character_id:
			return _array((character as Dictionary).get("layers"))
	return []


func _subsets(ids: Array) -> Array:
	var sets: Array = [[]]
	for id in ids:
		var extra: Array = []
		for item in sets:
			var copy: Array = (item as Array).duplicate()
			copy.append(id)
			extra.append(copy)
		sets.append_array(extra)
	return sets


func _reply(text: String) -> Dictionary:
	return {
		"ok": true,
		"json": {
			"tactic": "question",
			"impact": 0,
			"emotion": "angry",
			"reply": text,
			"remark": "",
			"voiced": [],
			"gives_evidence": [],
		},
		"raw_text": text,
		"error": "",
	}


func _case() -> Dictionary:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(PATH))
	return parsed if parsed is Dictionary else {}


func _array(value: Variant) -> Array:
	return value if value is Array else []


func _open() -> Control:
	var tree := Engine.get_main_loop() as SceneTree
	var screen := (load("res://ui/screens/investigation.tscn") as PackedScene).instantiate()
	tree.root.add_child(screen)
	await tree.process_frame
	await tree.process_frame
	return screen


func _begin() -> void:
	_log = TurnLog.path
	TurnLog.path = "user://logs/turns_test.log"
	if FileAccess.file_exists(TurnLog.path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(TurnLog.path))
	_env = OS.get_environment("GEMINI_API_KEY")
	OS.set_environment("GEMINI_API_KEY", "")
	LLMConfig.invalidate_cache()
	var path := SettingsStore.PATH
	_config = FileAccess.get_file_as_string(path) if FileAccess.file_exists(path) else ""
	Game.cancel_turn()
	Game.pending = {}
	Game.is_busy = false
	Game.clear_party()
	SaveState.discard("blue_siren")


func _end() -> void:
	Game.cancel_turn()
	Game.pending = {}
	Game.is_busy = false
	Game.clear_party()
	SaveState.discard("blue_siren")
	TurnLog.path = _log
	OS.set_environment("GEMINI_API_KEY", _env)
	LLMConfig.invalidate_cache()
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
	LLM.reload_client()


class HungrySession extends TurnSession:
	func _network_retries() -> int:
		return 30
