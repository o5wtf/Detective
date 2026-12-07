extends TestCase


func test_old_config_keeps_the_key_and_drops_removed_fields() -> void:
	var path := "user://config.cfg"
	var previous := FileAccess.get_file_as_string(path) if FileAccess.file_exists(path) else ""
	var file := ConfigFile.new()
	file.set_value("llm", "settings_version", 4)
	file.set_value("llm", "deepseek_api_key", "  kept-key  ")
	file.set_value("llm", "dialogue_model", "gemini-3.5-flash-lite")
	file.set_value("voice", "chirp_key", "old-chirp")
	file.set_value("voice", "engine", "system")
	file.set_value("voice", "intonation", true)
	file.set_value("voice", "tts_auto", false)
	file.set_value("mic", "stt", "parakeet")
	file.set_value("dialogue", "profanity", true)
	file.save(path)
	SettingsStore.invalidate_cache()
	var loaded := SettingsStore.load_current()
	assert_eq(loaded.deepseek_key, "kept-key")
	assert_eq(loaded.dialogue_model, "deepseek-flash")
	assert_false(loaded.voice_enabled)
	assert_false(loaded.mic_enabled)
	assert_false(loaded.mic_merged)
	var check := ConfigFile.new()
	assert_eq(check.load(path), OK)
	assert_eq(str(check.get_value("llm", "deepseek_api_key", "")), "  kept-key  ")
	assert_false(check.has_section_key("voice", "chirp_key"))
	assert_false(check.has_section_key("mic", "stt"))
	assert_eq(str(check.get_value("voice", "engine", "")), "inworld")
	assert_false(check.has_section_key("dialogue", "profanity"))
	assert_false(bool(check.get_value("mic", "merged", true)))
	assert_eq(str(check.get_value("llm", "actor_model", "")), "deepseek-flash")
	assert_eq(str(check.get_value("llm", "judge_model", "")), "deepseek-flash")
	assert_eq(str(check.get_value("llm", "stt_model", "")), "inworld/inworld-stt-1")
	assert_eq(int(check.get_value("llm", "settings_version", 0)), LLMConfig.SETTINGS_VERSION)
	_restore(path, previous)


func test_version_line_names_the_step() -> void:
	var line := BuildInfo.version_line()
	assert_true(line.contains("v2"))
	assert_true(line.contains("шаг 16"))
	assert_false(line.contains("api_key"))


func test_report_copies_errors_and_hides_the_key() -> void:
	var previous_spend := SpendMeter.store_path
	SpendMeter.store_path = "user://v2-frame-spend.cfg"
	if FileAccess.file_exists(SpendMeter.store_path):
		DirAccess.remove_absolute(SpendMeter.store_path)
	var path := "user://config.cfg"
	var previous := FileAccess.get_file_as_string(path) if FileAccess.file_exists(path) else ""
	SettingsStore.save_values("gemini", "frame-secret-key", "gemini-3.5-flash-lite", 1.0)
	var turn := "user://logs/turns.log"
	DirAccess.make_dir_recursive_absolute("user://logs")
	var turn_file := FileAccess.open(turn, FileAccess.WRITE)
	turn_file.store_line("turn stt=gemini stt_ms=12 frame-secret-key")
	turn_file.close()
	ErrorLog.write_line("сбой frame-secret-key в ходе")
	SpendMeter.note("gemini-3.5-flash-lite", 10, 0, 1)
	var report := DiagnosticReport.text()
	assert_true(report.contains("шаг 16"))
	assert_true(report.contains("сбой"))
	assert_true(report.contains("stt=gemini"))
	assert_false(report.contains("frame-secret-key"))
	assert_true(report.contains("[redacted]"))
	assert_true(report.contains("Запросов сегодня:"))
	DisplayServer.clipboard_set("")
	DiagnosticReport.copy_to_clipboard()
	SpendMeter.store_path = previous_spend
	_restore(path, previous)


func test_error_log_rotates_past_one_megabyte() -> void:
	var previous_max := ErrorLog.max_bytes
	ErrorLog.max_bytes = 32
	if FileAccess.file_exists(ErrorLog.PATH):
		DirAccess.remove_absolute(ErrorLog.PATH)
	if FileAccess.file_exists(ErrorLog.OLD_PATH):
		DirAccess.remove_absolute(ErrorLog.OLD_PATH)
	ErrorLog.write_line("первая запись журнала ошибок")
	ErrorLog.write_line("вторая запись уже длиннее предела и должна уехать в старый файл")
	assert_true(FileAccess.file_exists(ErrorLog.OLD_PATH))
	var fresh := FileAccess.get_file_as_string(ErrorLog.PATH)
	assert_true(fresh.contains("вторая"))
	assert_false(fresh.contains("первая"))
	var old := FileAccess.get_file_as_string(ErrorLog.OLD_PATH)
	assert_true(old.contains("первая"))
	ErrorLog.max_bytes = previous_max


func test_network_timeouts_stay_on_the_v1_budget() -> void:
	assert_eq(DeepSeekClient.ATTEMPT_TIMEOUT_S, 10.0)
	assert_eq(DeepSeekClient.TURN_DEADLINE_S, 45.0)
	var client := DeepSeekClient.new()
	assert_eq(client.timeout_s, 45.0)
	assert_eq(client.ping_timeout_s, 32.0)
	assert_eq(client.turn_deadline_ms, 45000)
	client.free()


func _restore(path: String, previous: String) -> void:
	if previous == "":
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(path)
	else:
		var restore := FileAccess.open(path, FileAccess.WRITE)
		restore.store_string(previous)
		restore.close()
	SettingsStore.invalidate_cache()
