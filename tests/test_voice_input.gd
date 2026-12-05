extends TestCase
## Шаг 10а: «нажми и говори». Сеть подменена, запросов наружу нет.

const PATH := "res://cases/blue_siren.json"
const PHRASE := "res://tests/fixtures/voice_phrase.wav"
const SHORT := "res://tests/fixtures/voice_short.wav"
const SILENCE := "res://tests/fixtures/voice_silence.wav"
const JUDGE_LINE := "Агнес видела, как вы в антракте поднялись"
const ACTOR_LINE := "вы были наверху в гримёрке"

var _config := ""
var _env := ""
var _log := ""


func test_short_recording_and_silence_make_no_requests() -> void:
	var sent: Array[String] = []
	var hints: Array[String] = []
	var talk := PushToTalk.new()
	talk.enabled = true
	talk.screen_active = true
	talk.submit = func(text: String) -> void:
		sent.append(text)
	talk.hint_changed.connect(func(text: String) -> void:
		hints.append(text)
	)
	(Engine.get_main_loop() as SceneTree).root.add_child(talk)
	assert_true(talk.press())
	talk.push_pcm(_pcm(SHORT))
	var tapped: Dictionary = await talk.release(false)
	assert_eq(str(tapped.get("action", "")), "discard")
	assert_eq(str(tapped.get("reason", "")), "tap")
	assert_true(talk.press())
	talk.push_pcm(_pcm(SILENCE))
	var quiet: Dictionary = await talk.release(false)
	assert_eq(str(quiet.get("action", "")), "discard")
	assert_eq(str(quiet.get("reason", "")), "quiet")
	assert_eq(sent.size(), 0)
	assert_true(hints.has(UiStrings.MIC_TAP))
	assert_true(hints.has(UiStrings.MIC_QUIET))
	talk.free()


func test_judge_transcript_wins_in_the_feed_and_memory() -> void:
	_begin()
	SettingsStore.save_value("llm", "provider", "mock")
	SettingsStore.save_value("llm", "actor_model", "gemini-3.5-flash-lite")
	SettingsStore.save_value("llm", "judge_model", "gemini-3.5-flash-lite")
	SettingsStore.save_value("mic", "merged", true)
	LLMConfig.invalidate_cache()
	LLM.reload_client()
	var client := LLM.client as MockLLMClient
	client.enqueue({
		"ok": true,
		"json": {"heard": JUDGE_LINE, "named": []},
		"raw_text": "",
		"error": "",
	})
	client.enqueue({
		"ok": true,
		"json": {
			"heard": ACTOR_LINE,
			"tactic": "question",
			"impact": 0,
			"emotion": "angry",
			"reply": "Я в гримёрке сидела.",
			"remark": "",
		},
		"raw_text": "",
		"error": "",
	})
	assert_true(Game.start_case(PATH))
	(Game._party.get("heard_statements") as Array).append("a_e_viv_up")
	assert_true(Game.select_character("vivian"))
	assert_true(Game.submit_voice(_wav(PHRASE)))
	var tree := Engine.get_main_loop() as SceneTree
	for _wait in 30:
		if not Game.is_busy:
			break
		await tree.process_frame
	assert_false(Game.is_busy)
	assert_eq(client.calls.size(), 2)
	assert_eq(str(client.calls[0].get("model_role", "")), "judge")
	assert_eq(str(client.calls[1].get("model_role", "")), "actor")
	var player := ""
	for entry in Game.log_lines("vivian"):
		if entry is Dictionary and str((entry as Dictionary).get("kind", "")) == "player":
			player = str((entry as Dictionary).get("text", ""))
	assert_true(player.begins_with("🎤 "))
	assert_true(player.contains(JUDGE_LINE), player)
	assert_false(player.contains(ACTOR_LINE))
	var spoken := ""
	for row in _recent("vivian"):
		if row is Dictionary and str((row as Dictionary).get("speaker", "")) == "player":
			spoken = str((row as Dictionary).get("text", ""))
	assert_eq(spoken, JUDGE_LINE)
	_end()


func test_empty_heard_without_a_judge_cancels_the_stream() -> void:
	_begin()
	var rules := RulesEngine.load_path(PATH)
	var state := rules.fresh_state()
	assert_true(rules.candidates(state, "agnes").is_empty())
	var client := HearingClient.new()
	client.mode = "empty"
	(Engine.get_main_loop() as SceneTree).root.add_child(client)
	var session := TurnSession.new()
	session.instant = true
	session.wav = _wav(PHRASE)
	session.wav_seconds = 1.0
	var result: Dictionary = await session.play(client, rules, _case(), state, "agnes", {}, "", rules.apply(state, "agnes", {}))
	assert_false(result.get("ok", false))
	assert_true(str(result.get("notice", "")).contains("Не расслышал"))
	assert_false(result.get("retry", false))
	assert_true(client.stop_seen)
	assert_eq(client.actor_rounds, 1)
	assert_eq(client.calls.size(), 1)
	client.free()
	_end()


func test_empty_judge_transcript_asks_to_repeat() -> void:
	_begin()
	var rules := RulesEngine.load_path(PATH)
	var state := rules.fresh_state()
	(state.get("heard_statements") as Array).append("a_e_viv_up")
	var client := HearingClient.new()
	client.mode = "judge_empty"
	(Engine.get_main_loop() as SceneTree).root.add_child(client)
	var session := TurnSession.new()
	session.instant = true
	session.judge_client = client
	session.wav = _wav(PHRASE)
	session.wav_seconds = 1.0
	var turn := rules.apply(state, "vivian", {})
	var result: Dictionary = await session.play(client, rules, _case(), state, "vivian", {}, "", turn)
	assert_false(result.get("ok", false))
	assert_true(str(result.get("notice", "")).contains("Не расслышал"))
	assert_false(result.get("retry", false))
	assert_true(client.stop_seen)
	assert_eq(str(result.get("reply", "")), "")
	assert_false((_card(session.draft, "vivian").get("removed_layers") as Array).has("vivian_l_dressing"))
	client.free()
	_end()


func test_empty_actor_heard_retries_with_the_judge_text() -> void:
	_begin()
	var rules := RulesEngine.load_path(PATH)
	var state := rules.fresh_state()
	(state.get("heard_statements") as Array).append("a_e_viv_up")
	var client := HearingClient.new()
	client.mode = "retry"
	(Engine.get_main_loop() as SceneTree).root.add_child(client)
	var session := TurnSession.new()
	session.instant = true
	session.judge_client = client
	session.wav = _wav(PHRASE)
	session.wav_seconds = 1.0
	var turn := rules.apply(state, "vivian", {})
	var result: Dictionary = await session.play(client, rules, _case(), state, "vivian", {}, "", turn)
	assert_true(result.get("ok", false), str(result))
	assert_eq(client.actor_rounds, 2)
	assert_true(client.calls.size() >= 3)
	var again: Dictionary = client.calls[client.calls.size() - 1]
	assert_eq(str(again.get("role", "")), "actor")
	assert_eq(int(again.get("wav", 0)), 0)
	assert_false(again.get("heard", false))
	assert_true(str(again.get("system", "")).contains(JUDGE_LINE))
	assert_true(str(result.get("reply", "")).contains("поднималась"))
	assert_eq(str(result.get("transcript", "")), JUDGE_LINE)
	client.free()
	_end()


func test_microphone_button_space_and_service_toggle() -> void:
	_begin()
	var tree := Engine.get_main_loop() as SceneTree
	SettingsStore.save_value("mic", "enabled", true)
	SettingsStore.set_mic_key(KEY_SPACE)
	var screen := (load("res://ui/screens/investigation.tscn") as PackedScene).instantiate()
	tree.root.add_child(screen)
	await tree.process_frame
	await tree.process_frame
	var button := screen.find_child("MicButton", true, false) as Button
	var level := screen.find_child("MicLevel", true, false) as ProgressBar
	assert_true(button != null, "кнопка микрофона")
	assert_true(level != null, "индикатор")
	assert_false(level.visible)
	var field := screen.find_child("QuestionField", true, false) as TextEdit
	field.grab_focus()
	await tree.process_frame
	assert_true(screen._space_starts_mic(), "пробел в пустом поле: busy=%s visible=%s text='%s'" % [Game.is_busy, screen.is_visible_in_tree(), field.text])
	field.text = "уже есть текст"
	assert_false(screen._space_starts_mic())
	field.text = ""
	SettingsStore.save_value("mic", "enabled", false)
	assert_false(screen._space_starts_mic())
	SettingsStore.save_value("mic", "enabled", true)
	var talk := screen.find_child("PushToTalk", true, false) as PushToTalk
	talk.enabled = true
	talk.screen_active = true
	talk.character_busy = false
	assert_true(talk.press(), "запись")
	screen._paint_mic()
	assert_true(level.visible, "индикатор во время записи")
	assert_eq(button.get_theme_color("font_color"), NoirTheme.GOLD)
	talk.cancel()
	screen._paint_mic()
	assert_false(level.visible)
	screen.free()
	var service := (load("res://ui/screens/settings.tscn") as PackedScene).instantiate()
	tree.root.add_child(service)
	await tree.process_frame
	var toggle := service.find_child("MicEnabledButton", true, false) as CheckButton
	assert_true(toggle != null, "выключатель")
	assert_eq(toggle.text, UiStrings.MIC_ENABLED)
	toggle.button_pressed = false
	assert_false(SettingsStore.load_current().mic_enabled)
	toggle.button_pressed = true
	assert_true(SettingsStore.load_current().mic_enabled, "микрофон снова включён, кнопка %s" % toggle.button_pressed)
	service.free()
	_end()


func _pcm(path: String) -> PackedByteArray:
	var wav := _wav(path)
	if wav.size() <= 44:
		return PackedByteArray()
	return wav.slice(44)


func _wav(path: String) -> PackedByteArray:
	return FileAccess.get_file_as_bytes(path)


func _recent(character_id: String) -> Array:
	var characters: Dictionary = Game._party.get("characters", {})
	var card: Dictionary = characters.get(character_id, {})
	var memory: Dictionary = card.get("memory", {})
	var recent: Variant = memory.get("recent", [])
	return recent if recent is Array else []


func _card(state: Dictionary, character_id: String) -> Dictionary:
	var people: Dictionary = state.get("characters", {})
	var card: Variant = people.get(character_id, {})
	return card if card is Dictionary else {}


func _case() -> Dictionary:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(PATH))
	return parsed if parsed is Dictionary else {}


func _begin() -> void:
	_log = TurnLog.path
	TurnLog.path = "user://logs/voice_input_test.log"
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
	SettingsStore.save_value("llm", "actor_model", "gemini-3.5-flash-lite")
	SettingsStore.save_value("llm", "judge_model", "gemini-3.5-flash-lite")
	SettingsStore.save_value("llm", "actor_stream", true)
	LLMConfig.invalidate_cache()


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


class HearingClient extends LLMClient:
	var mode := ""
	var calls: Array = []
	var actor_rounds := 0
	var stop_seen := false

	func generate(request: Dictionary) -> Dictionary:
		calls.append(_note(request))
		if mode == "judge_empty":
			await (Engine.get_main_loop() as SceneTree).process_frame
			return {"ok": true, "json": {"heard": "", "named": []}, "raw_text": "", "error": ""}
		if mode == "retry":
			await (Engine.get_main_loop() as SceneTree).process_frame
			return {"ok": true, "json": {"heard": JUDGE_LINE, "named": []}, "raw_text": "", "error": ""}
		return {"ok": true, "json": {"heard": JUDGE_LINE, "named": []}, "raw_text": "", "error": ""}

	func generate_stream(request: Dictionary) -> Dictionary:
		actor_rounds += 1
		calls.append(_note(request))
		var stop: Dictionary = request.get("stop", {}) if request.get("stop") is Dictionary else {}
		var callback: Callable = request.get("on_delta", Callable())
		if actor_rounds >= 2:
			if callback.is_valid():
				callback.call("{\"tactic\":\"question\",\"impact\":0,\"emotion\":\"angry\",\"reply\":\"Да, поднималась.\",\"remark\":\"\"}")
			return {"ok": true, "json": {}, "raw_text": "", "error": ""}
		if callback.is_valid():
			callback.call("{\"heard\":\"\"")
		if mode == "empty":
			stop_seen = bool(stop.get("stop", false))
			return {"ok": false, "json": {}, "raw_text": "", "error": "cancelled"}
		var tree := Engine.get_main_loop() as SceneTree
		for _wait in 8:
			if bool(stop.get("stop", false)):
				break
			await tree.process_frame
		stop_seen = bool(stop.get("stop", false))
		return {"ok": false, "json": {}, "raw_text": "", "error": "cancelled"}

	func _note(request: Dictionary) -> Dictionary:
		var wav: Variant = request.get("wav", PackedByteArray())
		var size := 0
		if wav is PackedByteArray:
			size = (wav as PackedByteArray).size()
		var schema: Dictionary = request.get("schema", {}) if request.get("schema") is Dictionary else {}
		var props: Dictionary = schema.get("properties", {}) if schema.get("properties") is Dictionary else {}
		return {
			"role": str(request.get("model_role", "")),
			"system": str(request.get("system", "")),
			"wav": size,
			"heard": props.has("heard"),
		}
