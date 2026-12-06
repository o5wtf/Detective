extends TestCase
## Шаг 14: все ключи config.cfg, границы, клавиша микрофона, ключ не попадает в журнал.


const CASE_PATH := "res://cases/blue_siren.json"

var _config := ""
var _env := ""
var _paid := ""
var _spend_path := ""


func test_all_config_keys_roundtrip() -> void:
	_begin()
	var marker := "cfg-%d" % Time.get_ticks_usec()
	var file := ConfigFile.new()
	file.set_value("llm", "provider", "gemini")
	file.set_value("llm", "deepseek_api_key", marker)
	file.set_value("llm", "actor_model", LLMConfig.DEFAULT_DIALOGUE_MODEL)
	file.set_value("llm", "judge_model", LLMConfig.DEFAULT_DIALOGUE_MODEL)
	file.set_value("llm", "summary_model", LLMConfig.DEFAULT_DIALOGUE_MODEL)
	file.set_value("llm", "stt_model", LLMConfig.DEFAULT_DIALOGUE_MODEL)
	file.set_value("llm", "editor_model", "legacy")
	file.set_value("llm", "developer", true)
	file.set_value("llm", "actor_stream", false)
	file.set_value("llm", "settings_version", LLMConfig.SETTINGS_VERSION)
	file.set_value("llm", "timing_debug", false)
	file.set_value("llm", "thinking_accepted", "%s|dialogue=LOW" % LLMConfig.DEFAULT_DIALOGUE_MODEL)
	file.set_value("voice", "enabled", false)
	file.set_value("voice", "fillers", false)
	file.set_value("voice", "on_tap", true)
	file.set_value("voice", "force_exhausted", true)
	file.set_value("voice", "tts_models", PackedStringArray(["gemini-3.8-flash-tts", "gemini-3.8-flash-lite-tts"]))
	file.set_value("voice", "tts_day", "2026-12-05")
	file.set_value("voice", "tts_count", {"gemini-3.8-flash-lite-tts": 3})
	file.set_value("voice", "tts_exhausted", {"gemini-3.8-flash-tts": 1})
	file.set_value("voice", "limit_note_day", "2026-12-04")
	file.set_value("mic", "enabled", false)
	file.set_value("mic", "mode", "hands_free")
	file.set_value("mic", "key", KEY_F1)
	file.set_value("mic", "pause_ms", 1200)
	file.set_value("mic", "merged", false)
	file.set_value("ui", "text_scale", 1.2)
	file.set_value("spend", "today_day", "2026-12-05")
	file.set_value("spend", "today_requests", 2)
	file.set_value("spend", "today_usd", 0.01)
	file.set_value("spend", "today_prompt_tokens", 11)
	file.set_value("spend", "today_output_tokens", 7)
	file.set_value("spend", "total_requests", 4)
	file.set_value("spend", "total_usd", 0.02)
	file.set_value("spend", "total_prompt_tokens", 21)
	file.set_value("spend", "total_output_tokens", 9)
	file.set_value("spend", "by_role", {
		"actor": {"usd": 0.02, "requests": 4, "prompt_tokens": 21, "output_tokens": 9},
	})
	file.set_value("spend", "fold_day", "2026-12-05")
	file.set_value("spend", "fold_requests", 1)
	file.set_value("spend", "fold_usd", 0.0)
	file.set_value("spend", "check_day", "2026-12-05")
	file.set_value("spend", "check_requests", 1)
	file.set_value("spend", "check_usd", 0.0)
	file.set_value("spend", "stt_usd", 0.0)
	file.set_value("game", "last_case_id", "blue_siren")
	SettingsStore.invalidate_cache()
	assert_eq(file.save(SettingsStore.PATH), OK)
	SettingsStore.invalidate_cache()
	var loaded := SettingsStore.load_current()
	assert_true(loaded.deepseek_key == marker, "ключ не прочитался")
	assert_eq(loaded.dialogue_model, LLMConfig.DEFAULT_DIALOGUE_MODEL)
	assert_false(loaded.voice_enabled)
	assert_false(loaded.fillers)
	assert_true(loaded.on_tap)
	assert_true(loaded.force_exhausted)
	assert_eq(loaded.tts_model, InworldTtsBackend.MODEL)
	assert_false(loaded.mic_enabled)
	assert_eq(loaded.mic_mode, "hands_free")
	assert_eq(loaded.mic_key, KEY_F1)
	assert_eq(loaded.mic_pause_ms, 1200)
	assert_false(loaded.mic_merged)
	assert_true(loaded.developer)
	assert_false(loaded.timing_debug)
	assert_true(absf(loaded.text_scale - 1.2) < 0.001)
	assert_false(SettingsStore.actor_streams())
	assert_eq(SettingsStore.last_case_id(), "blue_siren")
	var again := ConfigFile.new()
	assert_eq(again.load(SettingsStore.PATH), OK)
	for key in ["actor_model", "judge_model", "summary_model"]:
		assert_eq(str(again.get_value("llm", key)), LLMConfig.DEFAULT_DIALOGUE_MODEL)
	assert_eq(str(again.get_value("llm", "stt_model")), LLMConfig.DEFAULT_STT_MODEL)
	assert_false(again.has_section_key("llm", "editor_model"))
	assert_eq(int(again.get_value("llm", "settings_version")), LLMConfig.SETTINGS_VERSION)
	assert_true(str(again.get_value("llm", "deepseek_api_key")) == marker, "ключ не записался")
	assert_eq(int(again.get_value("mic", "key")), KEY_F1)
	assert_eq(str(again.get_value("voice", "tts_day")), "2026-12-05")
	assert_eq(str(again.get_value("voice", "limit_note_day")), "2026-12-04")
	var count: Variant = again.get_value("voice", "tts_count")
	assert_true(count is Dictionary)
	assert_eq(int((count as Dictionary).get("gemini-3.8-flash-lite-tts", 0)), 3)
	var spent: Variant = again.get_value("voice", "tts_exhausted")
	assert_true(spent is Dictionary)
	assert_eq(int((spent as Dictionary).get("gemini-3.8-flash-tts", 0)), 1)
	var roles: Variant = again.get_value("spend", "by_role")
	assert_true(roles is Dictionary)
	var actor: Variant = (roles as Dictionary).get("actor", {})
	assert_true(actor is Dictionary)
	assert_eq(int((actor as Dictionary).get("requests", 0)), 4)
	assert_eq(int((actor as Dictionary).get("prompt_tokens", 0)), 21)
	assert_eq(int((actor as Dictionary).get("output_tokens", 0)), 9)
	assert_eq(int(again.get_value("spend", "today_requests")), 2)
	assert_eq(int(again.get_value("spend", "today_prompt_tokens")), 11)
	assert_eq(int(again.get_value("spend", "today_output_tokens")), 7)
	assert_eq(int(again.get_value("spend", "total_requests")), 4)
	assert_eq(int(again.get_value("spend", "total_prompt_tokens")), 21)
	assert_eq(int(again.get_value("spend", "total_output_tokens")), 9)
	assert_true(absf(float(again.get_value("spend", "total_usd")) - 0.02) < 0.000001)
	assert_eq(int(again.get_value("spend", "fold_requests")), 1)
	assert_eq(int(again.get_value("spend", "check_requests")), 1)
	SettingsStore.save_value("mic", "pause_ms", 1500)
	assert_eq(SettingsStore.load_current().mic_pause_ms, 1500)
	SettingsStore.save_value("ui", "text_scale", 0.9)
	assert_true(absf(SettingsStore.load_current().text_scale - 0.9) < 0.001)
	_end()


func test_empty_or_unknown_falls_back_to_default() -> void:
	_begin()
	var file := ConfigFile.new()
	file.set_value("llm", "settings_version", LLMConfig.SETTINGS_VERSION)
	file.set_value("llm", "deepseek_api_key", "   ")
	file.set_value("llm", "actor_model", "no-such-model")
	file.set_value("llm", "judge_model", "")
	file.set_value("llm", "summary_model", "also-unknown")
	file.set_value("llm", "stt_model", "???")
	file.set_value("llm", "editor_model", "not-an-editor")
	file.set_value("llm", "developer", "yes")
	file.set_value("llm", "actor_stream", "no")
	file.set_value("llm", "timing_debug", 1)
	file.set_value("voice", "enabled", "on")
	file.set_value("voice", "fillers", "")
	file.set_value("voice", "on_tap", "true")
	file.set_value("voice", "force_exhausted", "1")
	file.set_value("voice", "tts_models", PackedStringArray(["not-a-voice"]))
	file.set_value("mic", "enabled", "false")
	file.set_value("mic", "mode", "loud")
	file.set_value("mic", "key", KEY_A)
	file.set_value("mic", "pause_ms", "нет")
	file.set_value("mic", "merged", "yes")
	file.set_value("ui", "text_scale", "нет")
	SettingsStore.invalidate_cache()
	assert_eq(file.save(SettingsStore.PATH), OK)
	SettingsStore.invalidate_cache()
	var loaded := SettingsStore.load_current()
	assert_eq(loaded.deepseek_key, "")
	assert_eq(loaded.dialogue_model, LLMConfig.DEFAULT_DIALOGUE_MODEL)
	assert_true(loaded.voice_enabled)
	assert_true(loaded.fillers)
	assert_false(loaded.on_tap)
	assert_false(loaded.force_exhausted)
	assert_eq(loaded.tts_model, SettingsStore.TTS_MODELS[0])
	assert_true(loaded.mic_enabled)
	assert_eq(loaded.mic_mode, "push_to_talk")
	assert_eq(loaded.mic_key, KEY_SPACE)
	assert_eq(loaded.mic_pause_ms, 700)
	assert_false(loaded.mic_merged)
	assert_false(loaded.developer)
	assert_true(loaded.timing_debug)
	assert_true(absf(loaded.text_scale - 1.0) < 0.001)
	assert_true(SettingsStore.actor_streams())
	var again := ConfigFile.new()
	assert_eq(again.load(SettingsStore.PATH), OK)
	assert_eq(str(again.get_value("llm", "actor_model")), LLMConfig.DEFAULT_DIALOGUE_MODEL)
	assert_false(again.has_section_key("llm", "editor_model"))
	_end()


func test_text_scale_and_pause_stay_in_bounds() -> void:
	assert_true(absf(SettingsStore.scale_of("") - 1.0) < 0.001)
	assert_true(absf(SettingsStore.scale_of("нет") - 1.0) < 0.001)
	assert_true(absf(SettingsStore.scale_of(2.0) - 1.4) < 0.001)
	assert_true(absf(SettingsStore.scale_of(0.1) - 0.85) < 0.001)
	assert_true(absf(SettingsStore.scale_of("1,15") - 1.15) < 0.001)
	assert_eq(SettingsStore.pause_of(""), 700)
	assert_eq(SettingsStore.pause_of("нет"), 700)
	assert_eq(SettingsStore.pause_of(10), 400)
	assert_eq(SettingsStore.pause_of(9000), 2000)
	_begin()
	SettingsStore.save_value("ui", "text_scale", 9.0)
	assert_true(absf(SettingsStore.load_current().text_scale - 1.4) < 0.001)
	SettingsStore.save_value("ui", "text_scale", 0.1)
	assert_true(absf(SettingsStore.load_current().text_scale - 0.85) < 0.001)
	SettingsStore.save_value("mic", "pause_ms", 10)
	assert_eq(SettingsStore.load_current().mic_pause_ms, 400)
	SettingsStore.save_value("mic", "pause_ms", 9000)
	assert_eq(SettingsStore.load_current().mic_pause_ms, 2000)
	_end()


func test_letter_key_rejected_and_f1_accepted() -> void:
	assert_false(MicKey.allowed_code(KEY_A))
	assert_false(MicKey.allowed_code(KEY_ESCAPE))
	assert_false(MicKey.allowed_code(KEY_ENTER))
	assert_false(MicKey.allowed_code(KEY_TAB))
	assert_false(MicKey.allowed_code(KEY_BACKSPACE))
	assert_false(MicKey.allowed_code(KEY_UP))
	assert_true(MicKey.allowed_code(KEY_F1))
	assert_true(MicKey.allowed_code(KEY_SPACE))
	var press := InputEventKey.new()
	press.pressed = true
	press.keycode = KEY_A
	press.unicode = KEY_A
	assert_false(MicKey.accepted(press))
	press.keycode = KEY_ESCAPE
	press.unicode = 0
	assert_false(MicKey.accepted(press))
	press.keycode = KEY_F1
	assert_true(MicKey.accepted(press))
	press.echo = true
	assert_false(MicKey.accepted(press))
	press.echo = false
	press.keycode = KEY_SPACE
	press.unicode = KEY_SPACE
	assert_true(MicKey.accepted(press))
	_begin()
	assert_true(SettingsStore.set_mic_key(KEY_F1))
	assert_eq(SettingsStore.mic_key_code(), KEY_F1)
	assert_false(SettingsStore.set_mic_key(KEY_A))
	assert_false(SettingsStore.set_mic_key(KEY_ESCAPE))
	assert_eq(SettingsStore.mic_key_code(), KEY_F1)
	SettingsStore.save_value("mic", "key", KEY_A)
	assert_eq(SettingsStore.mic_key_code(), KEY_F1)
	SettingsStore.save_value("mic", "key", KEY_ESCAPE)
	assert_eq(SettingsStore.mic_key_code(), KEY_F1)
	assert_eq(SettingsStore.key_of(KEY_A), KEY_SPACE)
	assert_eq(SettingsStore.key_of(KEY_F1), KEY_F1)
	assert_eq(SettingsStore.key_of(""), KEY_SPACE)
	_end()


func test_api_key_stays_out_of_logs() -> void:
	_begin()
	var marker := "sk-log-%d" % Time.get_ticks_usec()
	var paid := "sk-paid-%d" % Time.get_ticks_usec()
	SettingsStore.save_value("llm", "deepseek_api_key", marker)
	OS.set_environment("GEMINI_API_KEY_PAID", paid)
	ErrorLog.write_line("проверка %s и %s" % [marker, paid])
	var log := ErrorLog.read_text()
	assert_false(log.contains(marker), "ключ попал в журнал ошибок")
	assert_false(log.contains(paid), "платный ключ попал в журнал ошибок")
	assert_true(log.contains("[redacted]"))
	var report := DiagnosticReport.text()
	assert_false(report.contains(marker), "ключ попал в отчёт")
	assert_false(report.contains(paid), "платный ключ попал в отчёт")
	_end()


func test_model_change_does_not_touch_the_save() -> void:
	_begin()
	var case_data: Dictionary = CaseLoader.load_path(CASE_PATH)
	var hash := str(case_data.get("case_hash", ""))
	var state := RulesEngine.load_path(CASE_PATH).fresh_state()
	assert_true(SaveState.write_state("blue_siren", hash, state))
	var before := FileAccess.get_file_as_string(SaveState.slot_path("blue_siren"))
	var file := ConfigFile.new()
	file.load(SettingsStore.PATH)
	file.set_value("llm", "settings_version", LLMConfig.SETTINGS_VERSION)
	file.set_value("llm", "actor_model", "not-a-model")
	file.save(SettingsStore.PATH)
	SettingsStore.invalidate_cache()
	var loaded := LLMConfig.load_settings()
	assert_eq(loaded.actor_model, LLMConfig.DEFAULT_DIALOGUE_MODEL)
	var after := FileAccess.get_file_as_string(SaveState.slot_path("blue_siren"))
	assert_eq(before, after)
	SaveState.discard("blue_siren")
	_end()


func test_spend_counts_requests_tokens_and_dollars_by_role() -> void:
	_begin()
	SpendMeter.store_path = "user://spend_roles_test.cfg"
	if FileAccess.file_exists(SpendMeter.store_path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(SpendMeter.store_path))
	SpendMeter.note("deepseek-flash", 1000000, 100, 50, "actor")
	SpendMeter.note_audio_seconds(InworldStt.MODEL, 2.0)
	var roles := SpendMeter.roles()
	var actor: Dictionary = roles.get("actor", {})
	assert_eq(int(actor.get("requests", 0)), 1)
	assert_eq(int(actor.get("prompt_tokens", 0)), 1000000)
	assert_eq(int(actor.get("output_tokens", 0)), 150)
	var expected := (1000000.0 * 0.30 + 150.0 * 1.20) / 1000000.0
	assert_true(absf(float(actor.get("usd", 0.0)) - expected) < 0.000001, "оценка актёра")
	var stt: Dictionary = roles.get("stt", {})
	assert_eq(int(stt.get("requests", 0)), 1)
	assert_true(float(stt.get("usd", 0)) > 0)
	var today := SpendMeter.today()
	assert_eq(int(today.get("requests", 0)), 2)
	assert_true(int(today.get("prompt_tokens", 0)) >= 1000000)
	var totals := SpendMeter.totals()
	assert_eq(int(totals.get("requests", 0)), 2)
	assert_true(float(totals.get("usd", 0.0)) > 0.0)
	_end()


func test_settings_screen_applies_key_scale_and_shows_secret_only_on_demand() -> void:
	_begin()
	var marker := "sk-show-%d" % Time.get_ticks_usec()
	SettingsStore.save_value("llm", "deepseek_api_key", marker)
	SettingsStore.save_value("llm", "developer", false)
	var tree := Engine.get_main_loop() as SceneTree
	var screen: Node = load("res://ui/screens/settings.tscn").instantiate()
	tree.root.add_child(screen)
	await tree.process_frame
	await tree.process_frame
	assert_true(screen.find_child("GameModelLabel", true, false) != null)
	assert_true(str((screen.find_child("GameModelLabel", true, false) as Label).text).contains(LLMConfig.DEFAULT_DIALOGUE_MODEL))
	assert_eq(screen.find_child("ModelField", true, false), null)
	assert_eq(screen.find_child("EditorModel", true, false), null)
	var pickers := 0
	for node in screen.find_children("*", "OptionButton", true, false):
		pickers += 1
	assert_eq(pickers, 0)
	var field := screen.find_child("DeepSeekKeyField", true, false) as LineEdit
	assert_true(field.secret)
	assert_eq(field.text, "")
	var show := screen.find_child("ShowDeepSeekKeyButton", true, false) as Button
	show.pressed.emit()
	assert_false(field.secret)
	assert_true(field.text == marker, "показать не подставило ключ")
	var log_after := ErrorLog.read_text()
	assert_false(log_after.contains(marker), "показать записало ключ в журнал")
	var scale := screen.find_child("ScaleSlider", true, false) as HSlider
	scale.value = 1.4
	assert_true(absf(SettingsStore.load_current().text_scale - 1.4) < 0.001)
	scale.value = 0.85
	assert_true(absf(SettingsStore.load_current().text_scale - 0.85) < 0.001)
	var capture := screen.find_child("MicKeyButton", true, false) as Button
	capture.pressed.emit()
	var letter := InputEventKey.new()
	letter.pressed = true
	letter.keycode = KEY_A
	letter.unicode = KEY_A
	screen._input(letter)
	assert_eq(SettingsStore.mic_key_code(), KEY_SPACE)
	assert_eq((screen.find_child("StatusLabel", true, false) as Label).text, UiStrings.MIC_KEY_REJECTED)
	var escape := InputEventKey.new()
	escape.pressed = true
	escape.keycode = KEY_ESCAPE
	screen._input(escape)
	assert_false(screen.consume_back())
	assert_eq(SettingsStore.mic_key_code(), KEY_SPACE)
	var f1 := InputEventKey.new()
	f1.pressed = true
	f1.keycode = KEY_F1
	screen._input(f1)
	assert_eq(SettingsStore.mic_key_code(), KEY_F1)
	var judge := screen.find_child("JudgeModelLabel", true, false) as Label
	assert_true(judge != null)
	assert_true(judge.text.contains(LLMConfig.DEFAULT_DIALOGUE_MODEL))
	screen.free()
	_end()


func test_f1_holds_the_microphone_and_space_does_not() -> void:
	_begin()
	SettingsStore.save_value("mic", "enabled", true)
	SettingsStore.save_value("mic", "mode", "push_to_talk")
	assert_true(SettingsStore.set_mic_key(KEY_F1))
	var tree := Engine.get_main_loop() as SceneTree
	var screen: Node = load("res://ui/screens/investigation.tscn").instantiate()
	tree.root.add_child(screen)
	await tree.process_frame
	await tree.process_frame
	assert_false(screen._space_starts_mic())
	var letter := InputEventKey.new()
	letter.pressed = true
	letter.keycode = KEY_A
	assert_false(screen._take_mic_key(letter))
	var escape := InputEventKey.new()
	escape.pressed = true
	escape.keycode = KEY_ESCAPE
	assert_false(screen._take_mic_key(escape))
	var f1 := InputEventKey.new()
	f1.pressed = true
	f1.keycode = KEY_F1
	assert_true(screen._take_mic_key(f1))
	assert_true(screen._space_down)
	screen._arm_token += 1
	screen._space_down = false
	screen.free()
	_end()


func test_legacy_region_and_provider_migration_is_idempotent() -> void:
	_begin()
	for old_us in ["", "old-us"]:
		var file := ConfigFile.new()
		file.set_value("llm", "settings_version", 16)
		file.set_value("llm", "provider", "gemini")
		file.set_value("llm", "inworld_api_key", "old-eu")
		file.set_value("llm", "inworld_stt_api_key", old_us)
		file.set_value("llm", "deepseek_api_key", "existing")
		file.set_value("llm", "editor_model", "retired")
		file.set_value("voice", "engine", "gemini")
		file.set_value("mic", "mode", "hands_free")
		file.set_value("mic", "pause_ms", 1200)
		file.set_value("mic", "merged", true)
		file.set_value("ui", "last_case_id", "saved-case")
		assert_eq(file.save(SettingsStore.PATH), OK)
		SettingsStore.invalidate_cache()
		var store := SettingsStore.load_current()
		assert_true(store.inworld_key == old_us)
		assert_true(store.deepseek_key == "existing")
		assert_eq(store.provider, "deepseek")
		assert_eq(store.voice_engine, "inworld")
		assert_eq(store.mic_mode, "hands_free")
		assert_eq(store.mic_pause_ms, 1200)
		assert_false(store.mic_merged)
		file.clear()
		file.load(SettingsStore.PATH)
		assert_eq(file.get_value("ui", "last_case_id"), "saved-case")
		assert_false(file.has_section_key("llm", "editor_model"))
		var digest := FileAccess.get_sha256(SettingsStore.PATH)
		SettingsStore.invalidate_cache()
		LLMConfig.invalidate_cache()
		assert_true(SettingsStore.load_current().inworld_key == old_us)
		assert_eq(FileAccess.get_sha256(SettingsStore.PATH), digest)
	_end()


func _begin() -> void:
	_env = OS.get_environment("GEMINI_API_KEY")
	_paid = OS.get_environment("GEMINI_API_KEY_PAID")
	OS.set_environment("GEMINI_API_KEY", "")
	OS.set_environment("GEMINI_API_KEY_PAID", "")
	_spend_path = SpendMeter.store_path
	var path := SettingsStore.PATH
	_config = FileAccess.get_file_as_string(path) if FileAccess.file_exists(path) else ""
	SettingsStore.invalidate_cache()
	LLMConfig.invalidate_cache()


func _end() -> void:
	SpendMeter.store_path = _spend_path if _spend_path != "" else "user://config.cfg"
	var scratch := "user://spend_roles_test.cfg"
	if FileAccess.file_exists(scratch):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(scratch))
	OS.set_environment("GEMINI_API_KEY", _env)
	OS.set_environment("GEMINI_API_KEY_PAID", _paid)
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
	SaveState.discard("blue_siren")
