extends TestCase
## Шаг 10б: имена из открытых данных, отдельное распознавание, защита от эха.

const PATH := "res://cases/blue_siren.json"
const PHRASE := "res://tests/fixtures/voice_phrase.wav"
const CLOSED := ["Катушка", "Гардеробная", "гроссбух", "Кольт"]

var _config := ""
var _env := ""
var _log := ""
var _speaking := false


func test_open_names_are_corrected_and_closed_titles_stay_out() -> void:
	var case_data := _case()
	var state := RulesEngine.load_path(PATH).fresh_state()
	var hint := SttHint.build(case_data, state, "vivian", "")
	var prefix := GameLanguage.text_in(str(case_data.get("language", "")), "stt_hint")
	assert_true(hint.begins_with(prefix), hint)
	assert_true(hint.contains("Вивиан Лэйн"))
	assert_true(hint.contains("Мэлоун"))
	assert_true(hint.contains("Вэйл"))
	for title in CLOSED:
		assert_false(hint.contains(title), "в подсказке закрытое: %s" % title)
	var foreign := SttHint.build({"language": "xx", "title": "Дело", "characters": [{"name": "Анна"}]}, {}, "", "")
	assert_true(foreign.begins_with(GameLanguage.text("stt_hint")))
	assert_eq(SttNameCorrect.correct("где мэлаун и вивиен", case_data, state), "где Мэлоун и Вивиан")
	assert_eq(SttNameCorrect.correct("это Вэйл", case_data, state), "это Вэйл")
	assert_eq(SttNameCorrect.correct("видел гросбух", case_data, state), "видел гросбух")
	var opened := state.duplicate(true)
	var ids: Array = opened.get("opened_evidence", [])
	ids.append("ev_reel")
	ids.append("ev_ledger")
	opened["opened_evidence"] = ids
	var later := SttHint.build(case_data, opened, "vivian", "")
	assert_true(later.contains("Катушка"))
	assert_true(later.contains("гроссбух"))
	assert_eq(SttNameCorrect.correct("видел гросбух", case_data, opened), "видел гроссбух")


func test_fast_voice_corrects_heard_before_the_feed() -> void:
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
		"json": {"heard": "где мэлаун", "named": []},
		"raw_text": "",
		"error": "",
	})
	client.enqueue({
		"ok": true,
		"json": {
			"heard": "где вивиен",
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
	await _until_idle()
	assert_false(Game.is_busy)
	assert_eq(client.calls.size(), 2)
	var judge: Dictionary = client.calls[0]
	var actor: Dictionary = client.calls[1]
	var hint := _block(str(judge.get("user", "")), GameLanguage.text("stt_hint"))
	assert_true(hint.contains("Мэлоун"), hint)
	assert_true(hint.contains("Вэйл"))
	for title in CLOSED:
		assert_false(hint.contains(title), hint)
	var actor_hint := _block(str(actor.get("system", "")), GameLanguage.text("stt_hint"))
	assert_eq(actor_hint, hint)
	assert_true(str(actor.get("system", "")).contains(GameLanguage.text("heard_prompt")))
	var player := ""
	for entry in Game.log_lines("vivian"):
		if entry is Dictionary and str((entry as Dictionary).get("kind", "")) == "player":
			player = str((entry as Dictionary).get("text", ""))
	assert_true(player.contains("Мэлоун"), player)
	assert_false(player.contains("мэлаун"))
	assert_false(player.contains("вивиен"))
	_end()


func test_fast_mode_off_uses_separate_recognition() -> void:
	_begin()
	assert_false(SettingsStore.fast_voice_on(false, "gemini-3.5-flash-lite"))
	assert_false(SettingsStore.fast_voice_on(true, "gemini-4-hydrogen"))
	assert_true(SettingsStore.fast_voice_on(true, "gemini-3.5-flash-lite"))
	SettingsStore.save_value("mic", "merged", false)
	LLMConfig.invalidate_cache()
	assert_false(SettingsStore.wants_fast_voice())
	var cloud := GeminiStt.new()
	GeminiStt.arm(cloud, "Вивиан Лэйн", "ru")
	assert_eq(cloud.model, LLMConfig.load_settings().stt_model)
	assert_eq(cloud.prompt_language, "ru")
	assert_eq(cloud.hint, "Вивиан Лэйн")
	var heard := ScriptStt.new()
	var sent: Array[String] = []
	var talk := PushToTalk.new()
	talk.stt = heard
	talk.enabled = true
	talk.screen_active = true
	var case_data := _case()
	var state := RulesEngine.load_path(PATH).fresh_state()
	talk.correct_names = func(text: String) -> String:
		return SttNameCorrect.correct(text, case_data, state)
	talk.submit = func(text: String) -> void:
		sent.append(text)
	(Engine.get_main_loop() as SceneTree).root.add_child(talk)
	assert_true(talk.press())
	talk.push_pcm(_pcm(PHRASE))
	var decision: Dictionary = await talk.release(false)
	assert_eq(str(decision.get("action", "")), "send")
	assert_eq(heard.calls, 1)
	assert_eq(talk.pending_wav.size(), 0)
	assert_eq(sent.size(), 1)
	assert_eq(sent[0], "где Мэлоун")
	talk.free()
	SettingsStore.save_value("llm", "provider", "mock")
	LLMConfig.invalidate_cache()
	LLM.reload_client()
	var client := LLM.client as MockLLMClient
	client.enqueue(MockLLMClient.stub_result("Где вы были?"))
	assert_true(Game.start_case(PATH))
	assert_true(Game.submit_spoken("Где вы были?"))
	await _until_idle()
	assert_false(Game.is_busy)
	var request: Dictionary = client.calls[0]
	assert_false(request.has("wav"))
	assert_false(str(request.get("system", "")).contains(GameLanguage.text("stt_hint")))
	var line := ""
	for entry in Game.log_lines(Game.current_character_id()):
		if entry is Dictionary and str((entry as Dictionary).get("kind", "")) == "player":
			line = str((entry as Dictionary).get("text", ""))
	assert_true(line.begins_with("🎤 "), line)
	assert_true(line.contains("Где вы были?"))
	_end()


func test_echo_guard_ignores_input_while_a_line_plays() -> void:
	_begin()
	SettingsStore.save_value("mic", "enabled", true)
	SettingsStore.save_value("mic", "mode", "hands_free")
	_speaking = Speaker.speaking
	Speaker.speaking = true
	var tree := Engine.get_main_loop() as SceneTree
	var screen := (load("res://ui/screens/investigation.tscn") as PackedScene).instantiate()
	tree.root.add_child(screen)
	await tree.process_frame
	var guard := QuietStt.new()
	screen._hands.stt = guard
	screen._talk.stt = guard
	await tree.process_frame
	var hands := screen._hands as HandsFreeListen
	assert_true(hands.echo)
	assert_true(hands.enabled)
	assert_true(hands.screen_active)
	assert_eq(hands.label(), UiStrings.MIC_HF_CHARACTER)
	assert_false(screen._space_starts_mic())
	var state := screen.find_child("MicState", true, false) as Label
	assert_eq(state.text, UiStrings.MIC_HF_CHARACTER)
	hands.push_pcm(_tone(800, 5000))
	hands.push_pcm(_tone(800, 0))
	await tree.process_frame
	assert_false(_has(hands.vad, "vad end"))
	assert_eq(guard.calls, 0)
	assert_eq(hands.pending_wav.size(), 0)
	Speaker.speaking = false
	screen._pump_mic(0.016)
	assert_false(hands.echo)
	assert_eq(hands.label(), UiStrings.MIC_HF_LISTEN)
	screen.free()
	_end()


func test_service_toggles_mode_fast_voice_and_pause() -> void:
	_begin()
	var tree := Engine.get_main_loop() as SceneTree
	var service := (load("res://ui/screens/settings.tscn") as PackedScene).instantiate()
	tree.root.add_child(service)
	await tree.process_frame
	var mode := service.find_child("MicModeButton", true, false) as Button
	var fast := service.find_child("FastVoiceButton", true, false)
	var pause := service.find_child("PauseSlider", true, false) as HSlider
	var pause_label := service.find_child("PauseValue", true, false) as Label
	assert_true(mode != null)
	assert_true(fast == null)
	assert_true(pause != null)
	assert_eq(mode.text, UiStrings.mic_mode_label("push_to_talk"))
	mode.pressed.emit()
	assert_eq(SettingsStore.load_current().mic_mode, "hands_free")
	assert_eq(mode.text, UiStrings.mic_mode_label("hands_free"))
	assert_false(SettingsStore.wants_fast_voice())
	pause.value = 900
	assert_eq(SettingsStore.load_current().mic_pause_ms, 900)
	assert_eq(pause_label.text, UiStrings.mic_pause_label(900))
	service.free()
	_end()


func _block(text: String, marker: String) -> String:
	var at := text.find(marker)
	if at < 0:
		return ""
	var end := text.find("\n\n", at)
	if end < 0:
		return text.substr(at)
	return text.substr(at, end - at)


func _pcm(path: String) -> PackedByteArray:
	var wav := _wav(path)
	if wav.size() <= 44:
		return PackedByteArray()
	return wav.slice(44)


func _wav(path: String) -> PackedByteArray:
	return FileAccess.get_file_as_bytes(path)


func _tone(ms: int, amp: int) -> PackedByteArray:
	var samples := int(PhraseVad.RATE * ms / 1000.0)
	var out := PackedByteArray()
	out.resize(samples * 2)
	for index in samples:
		var value := amp
		if value < 0:
			value += 65536
		out[index * 2] = value & 255
		out[index * 2 + 1] = (value >> 8) & 255
	return out


func _has(vad: PhraseVad, fragment: String) -> bool:
	for line in vad.events:
		if str(line).contains(fragment):
			return true
	return false


func _until_idle() -> void:
	var tree := Engine.get_main_loop() as SceneTree
	for _wait in 40:
		if not Game.is_busy:
			return
		await tree.process_frame


func _case() -> Dictionary:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(PATH))
	return parsed if parsed is Dictionary else {}


func _begin() -> void:
	_log = TurnLog.path
	TurnLog.path = "user://logs/voice_names_test.log"
	if FileAccess.file_exists(TurnLog.path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(TurnLog.path))
	_env = OS.get_environment("GEMINI_API_KEY")
	OS.set_environment("GEMINI_API_KEY", "")
	OS.set_environment("GEMINI_API_KEY_PAID", "")
	LLMConfig.invalidate_cache()
	var path := SettingsStore.PATH
	_config = FileAccess.get_file_as_string(path) if FileAccess.file_exists(path) else ""
	Game.cancel_turn()
	Game.pending = {}
	Game.is_busy = false
	Game.clear_party()
	SaveState.discard("blue_siren")


func _end() -> void:
	Speaker.speaking = _speaking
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


class ScriptStt extends SttBackend:
	var calls := 0

	func transcribe(_wav: PackedByteArray) -> Dictionary:
		calls += 1
		await (Engine.get_main_loop() as SceneTree).process_frame
		return {"ok": true, "text": "где мэлаун", "error": "", "usage": {}}


class QuietStt extends SttBackend:
	var calls := 0

	func transcribe(_wav: PackedByteArray) -> Dictionary:
		calls += 1
		return {"ok": false, "text": "", "error": "offline", "usage": {}}
