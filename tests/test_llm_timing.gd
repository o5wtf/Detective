extends TestCase


func test_request_line_has_counters_and_no_secret() -> void:
	var secret := "unit-test-key"
	var line := LlmTiming.request_line({
		"model": "deepseek-flash",
		"thinking": "LOW",
		"http": 200,
		"response_ms": 900,
		"total_ms": 1900,
		"prompt_tokens": 120,
		"thought_tokens": 30,
		"output_tokens": 40,
		"finish": "STOP",
		"retry": "none",
	})
	assert_true(line.contains("model=deepseek-flash"))
	assert_true(line.contains("thinking=LOW"))
	assert_true(line.contains("http=200"))
	assert_true(line.contains("response_ms=900"))
	assert_true(line.contains("total_ms=1900"))
	assert_true(line.contains("prompt_tokens=120"))
	assert_true(line.contains("thought_tokens=30"))
	assert_true(line.contains("output_tokens=40"))
	assert_true(line.contains("finish=STOP"))
	assert_true(line.contains("retry=none"))
	assert_false(line.contains(secret))


func test_usage_and_turn_counters() -> void:
	var body := JSON.stringify({
		"usageMetadata": {
			"promptTokenCount": 11,
			"thoughtsTokenCount": 4,
			"candidatesTokenCount": 7,
		},
		"candidates": [{"finishReason": "STOP"}],
	})
	var usage := LlmTiming.usage_from_body(body)
	assert_eq(usage["prompt_tokens"], 11)
	assert_eq(usage["thought_tokens"], 4)
	assert_eq(usage["output_tokens"], 7)
	assert_eq(usage["finish"], "STOP")
	var tally := LlmTiming.empty_tally()
	LlmTiming.note_request(tally, "summary", "summary")
	LlmTiming.note_request(tally, "reply", "reply")
	LlmTiming.note_request(tally, "regen", "validation")
	assert_eq(tally["requests"], 3)
	assert_eq(tally["summary"], 1)
	assert_eq(tally["regen"], 1)
	var turn := LlmTiming.turn_line(1300, "deepseek-flash", tally)
	assert_true(turn.begins_with("llm timing ask_to_text_ms=1300"))
	assert_true(turn.contains("model=deepseek-flash"))
	assert_true(turn.contains("requests=3"))
	assert_true(turn.contains("summary=1"))
	assert_true(turn.contains("regen=1"))
	assert_true(turn.contains("reasons=validation"))
	assert_eq(LlmTiming.screen_line(1300, 1, "deepseek-flash"), "ход 1,3 с · 1 запр. · deepseek-flash")
	assert_eq(LlmTiming.median_int([100, 400, 200]), 200)
	assert_true(SettingsStore.new().timing_debug)
	assert_eq(LLMConfig.DEFAULT_DIALOGUE_MODEL, "deepseek-flash")
	assert_eq(LLMConfig.DIALOGUE_MODELS.size(), 1)
	assert_false(LLMConfig.is_dialogue_model("gemini-3.6-flash"))
	var blank := LLMConfig.from_sources("", "", "", false)
	assert_eq(blank.thinking_level, "MINIMAL")
	assert_true(blank.summary_after_reply)
	assert_true(blank.local_fixes)
	assert_true(absf(SpendMeter.cost_usd("deepseek-flash", 1000000, 0, 0) - 0.30) < 0.000001)
	assert_true(absf(SpendMeter.cost_usd("deepseek-flash", 0, 1000000, 0) - 1.20) < 0.000001)
	assert_eq(SpendMeter.cost_usd("gemini-3.1-flash-lite", 1000000, 0, 1000000), 0.0)
	assert_false(LLMConfig.is_dialogue_model("gemini-3.1-flash-lite"))
	assert_eq(SpendMeter.cost_usd("dialogue-model", 1000000, 0, 0), 0.0)
	var previous_spend_path := SpendMeter.store_path
	var spend_path := "user://spend-meter-test.cfg"
	if FileAccess.file_exists(spend_path):
		DirAccess.remove_absolute(spend_path)
	SpendMeter.store_path = spend_path
	var before_session := SpendMeter.session_usd
	SpendMeter.note("deepseek-flash", 1000000, 0, 0)
	assert_true(absf(SpendMeter.session_usd - before_session - 0.30) < 0.000001)
	assert_true(absf(SpendMeter.total_usd() - 0.30) < 0.000001)
	SpendMeter.session_usd = before_session
	DirAccess.remove_absolute(spend_path)
	SpendMeter.store_path = previous_spend_path
	_assert_flash_model_migrates()
	_assert_removed_dialogue_model_migrates()


func _assert_flash_model_migrates() -> void:
	var path := "user://config.cfg"
	var previous := FileAccess.get_file_as_string(path) if FileAccess.file_exists(path) else ""
	var file := ConfigFile.new()
	file.parse(previous)
	file.set_value("llm", "dialogue_model", "gemini-3.5-flash")
	file.set_value("llm", "deepseek_api_key", "migrate-key")
	file.set_value("llm", "settings_version", 1)
	for pair in [["voice", "enabled"], ["voice", "engine"], ["voice", "intonation"], ["mic", "enabled"], ["mic", "mode"], ["mic", "stt"], ["mic", "stt_offline"]]:
		if file.has_section_key(pair[0], pair[1]):
			file.erase_section_key(pair[0], pair[1])
	file.save(path)
	var loaded := SettingsStore.load_current()
	assert_eq(loaded.dialogue_model, "deepseek-flash")
	assert_eq(loaded.deepseek_key, "migrate-key")
	var check := ConfigFile.new()
	assert_eq(check.load(path), OK)
	assert_eq(int(check.get_value("llm", "settings_version", 0)), LLMConfig.SETTINGS_VERSION)
	assert_false(bool(check.get_value("voice", "enabled", true)))
	assert_eq(str(check.get_value("voice", "engine", "")), "inworld")
	assert_false(check.has_section_key("voice", "intonation"))
	assert_false(bool(check.get_value("mic", "enabled", true)))
	assert_eq(str(check.get_value("mic", "mode", "")), "push_to_talk")
	assert_false(check.has_section_key("mic", "stt"))
	assert_false(check.has_section_key("mic", "stt_offline"))
	assert_false(bool(check.get_value("mic", "merged", true)))
	assert_eq(str(check.get_value("llm", "actor_model", "")), "deepseek-flash")
	assert_eq(str(check.get_value("llm", "stt_model", "")), "inworld/inworld-stt-1")
	assert_false(check.has_section_key("llm", "dialogue_model"))
	if previous == "":
		DirAccess.remove_absolute(path)
	else:
		var restore := FileAccess.open(path, FileAccess.WRITE)
		restore.store_string(previous)
		restore.close()
	LLMConfig.invalidate_cache()
	SettingsStore.invalidate_cache()


func _assert_removed_dialogue_model_migrates() -> void:
	var path := "user://config.cfg"
	var previous := FileAccess.get_file_as_string(path) if FileAccess.file_exists(path) else ""
	var file := ConfigFile.new()
	file.parse(previous)
	file.set_value("llm", "dialogue_model", "gemini-3.6-flash")
	file.set_value("llm", "summary_model", "gemini-3.6-flash")
	file.set_value("llm", "deepseek_api_key", "migrate-36")
	file.set_value("llm", "settings_version", LLMConfig.SETTINGS_VERSION)
	file.save(path)
	LLMConfig.invalidate_cache()
	SettingsStore.invalidate_cache()
	var loaded := SettingsStore.load_current()
	assert_eq(loaded.dialogue_model, LLMConfig.DEFAULT_DIALOGUE_MODEL)
	assert_eq(loaded.deepseek_key, "migrate-36")
	var check := ConfigFile.new()
	assert_eq(check.load(path), OK)
	assert_eq(str(check.get_value("llm", "actor_model", "")), LLMConfig.DEFAULT_DIALOGUE_MODEL)
	assert_eq(str(check.get_value("llm", "summary_model", "")), LLMConfig.DEFAULT_DIALOGUE_MODEL)
	assert_false(str(check.get_value("llm", "dialogue_model", "")).contains("3.6"))
	if previous == "":
		DirAccess.remove_absolute(path)
	else:
		var restore := FileAccess.open(path, FileAccess.WRITE)
		restore.store_string(previous)
		restore.close()
	LLMConfig.invalidate_cache()
	SettingsStore.invalidate_cache()


func test_common_us_key_ignores_legacy_eu_and_prefers_explicit_us_env() -> void:
	var eu := "[llm]\ninworld_api_key=\"old-eu\"\n"
	var env := {"INWORLD_US_API_KEY": "", "INWORLD_STT_API_KEY": "", "INWORLD_API_KEY": "old-eu"}
	assert_eq(LLMConfig.from_sources(eu, "", "", false, env).inworld_key, "")
	env.INWORLD_STT_API_KEY = "previous-us"
	assert_eq(LLMConfig.from_sources(eu, "", "", false, env).inworld_key, "previous-us")
	env.INWORLD_US_API_KEY = "current-us"
	assert_eq(LLMConfig.from_sources(eu, "", "", false, env).inworld_key, "current-us")


func test_deepseek_spend_updates_old_config_and_rolls_over_day() -> void:
	var old_path := SpendMeter.store_path
	var old_now := SpendMeter.now_override
	var old_session := SpendMeter.session_usd
	SpendMeter.store_path = "user://deepseek-legacy-spend-test.cfg"
	SpendMeter.now_override = 1781000000
	var config := ConfigFile.new()
	config.set_value("mic", "enabled", true)
	config.set_value("spend", "today_day", PacificTime.local_day(SpendMeter.now_override))
	config.set_value("spend", "today_requests", 2)
	config.set_value("spend", "total_requests", 5)
	config.set_value("spend", "today_prompt_tokens", 200)
	config.set_value("spend", "total_prompt_tokens", 500)
	config.set_value("spend", "today_output_tokens", 20)
	config.set_value("spend", "total_output_tokens", 50)
	config.set_value("spend", "today_usd", 0.25)
	config.set_value("spend", "total_usd", 0.75)
	config.set_value("spend", "role_actor_usd", 0.20)
	config.set_value("spend", "role_actor_requests", 4)
	config.set_value("spend", "by_role", {
		"actor": {"requests": 4, "usd": 0.20, "prompt_tokens": 400, "output_tokens": 40, "legacy": "preserve"},
		"check": {"requests": 1},
	})
	assert_eq(config.save(SpendMeter.store_path), OK)

	var hit_cost := 100 * 0.006 / 1000000.0
	SpendMeter.note_deepseek("deepseek-flash", 0, 100, 0, "actor")
	assert_eq(SpendMeter.today().requests, 3)
	assert_eq(SpendMeter.today().prompt_tokens, 300)
	assert_eq(SpendMeter.today().output_tokens, 20)
	assert_true(absf(SpendMeter.today().usd - 0.25 - hit_cost) < 1e-10)
	assert_eq(SpendMeter.totals().prompt_tokens, 600)
	assert_true(absf(SpendMeter.total_usd() - 0.75 - hit_cost) < 1e-10)

	SpendMeter.now_override += 86400
	var judge_cost := (30 * 0.30 + 70 * 0.006 + 10 * 1.20) / 1000000.0
	SpendMeter.note_deepseek("deepseek-flash", 30, 70, 10, "judge")
	assert_eq(SpendMeter.today().requests, 1)
	assert_eq(SpendMeter.today().prompt_tokens, 100)
	assert_eq(SpendMeter.today().output_tokens, 10)
	assert_true(absf(SpendMeter.today().usd - judge_cost) < 1e-10)
	assert_eq(SpendMeter.totals().requests, 7)
	assert_eq(SpendMeter.totals().prompt_tokens, 700)
	assert_eq(SpendMeter.totals().output_tokens, 60)
	assert_true(absf(SpendMeter.total_usd() - 0.75 - hit_cost - judge_cost) < 1e-10)
	assert_true(absf(SpendMeter.session_usd - old_session - hit_cost - judge_cost) < 1e-10)

	var roles := SpendMeter.roles()
	assert_eq(roles.actor.requests, 5)
	assert_eq(roles.actor.prompt_tokens, 500)
	assert_eq(roles.actor.output_tokens, 40)
	assert_true(absf(roles.actor.usd - 0.20 - hit_cost) < 1e-10)
	assert_eq(roles.actor.legacy, "preserve")
	assert_eq(roles.check, {"requests": 1})
	assert_eq(roles.judge.requests, 1)
	assert_eq(roles.judge.prompt_tokens, 100)
	assert_eq(roles.judge.output_tokens, 10)
	assert_true(absf(roles.judge.usd - judge_cost) < 1e-10)
	assert_eq(config.load(SpendMeter.store_path), OK)
	assert_eq(config.get_value("mic", "enabled"), true)
	assert_eq(config.get_value("spend", "today_day"), PacificTime.local_day(SpendMeter.now_override))
	assert_eq(config.get_value("spend", "role_actor_requests"), 5)
	assert_eq(config.get_value("spend", "role_judge_requests"), 1)
	assert_eq(config.get_value("spend", "role_actor_usd"), 0.20)

	DirAccess.remove_absolute(SpendMeter.store_path)
	SpendMeter.store_path = old_path
	SpendMeter.now_override = old_now
	SpendMeter.session_usd = old_session
