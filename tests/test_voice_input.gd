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


func test_raw_audio_cannot_start_a_dialogue_turn() -> void:
	_begin()
	assert_true(Game.start_case(PATH))
	var before := Game.log_lines().duplicate(true)
	assert_false(Game.submit_voice(_wav(PHRASE)))
	assert_eq(Game.log_lines(), before)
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
