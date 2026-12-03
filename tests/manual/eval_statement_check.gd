extends RefCounted
## Набор проверки реплик на живой модели.
## Без GEMINI_API_KEY печатает, что ключа нет, и выходит с кодом 0. Ключ в вывод не попадает.
## Запуск: godot --headless --path . -s res://tools/eval_statement_check.gd


func run(tree: SceneTree) -> int:
	var env_key := OS.get_environment("GEMINI_API_KEY")
	if not LLMConfig.live_smoke_enabled(env_key):
		print("Ключа GEMINI_API_KEY нет. Набор не запущен.")
		print("Запуск: godot --headless --path . -s res://tools/eval_statement_check.gd")
		return 0
	return await _run(tree, env_key.strip_edges())


func _run(tree: SceneTree, api_key: String) -> int:
	var samples := _samples()
	if samples.is_empty():
		print("FAIL нет файла набора")
		return 1
	var loaded := CaseLoader.load_path("res://cases/blue_siren.json")
	if loaded.get("ok") != true:
		print("FAIL дело не читается")
		return 1
	var rules := RulesEngine.load_path()
	var config := LLMConfig.new()
	config.api_key = api_key
	config.provider = "gemini"
	config.timeout_s = 40.0
	config.min_interval_s = 0.0
	var client := GeminiClient.new()
	client.apply_config(config)
	tree.root.add_child(client)
	await tree.process_frame
	var buckets := {"clock": [0, 0], "forget": [0, 0], "rest": [0, 0]}
	for sample in samples:
		if sample is not Dictionary:
			continue
		var card := sample as Dictionary
		var group := str(card.get("group", "rest"))
		if not buckets.has(group):
			group = "rest"
		var pair: Array = buckets[group]
		pair[1] = int(pair[1]) + 1
		var ok := await _one(client, rules, loaded.get("data", {}), card)
		if ok:
			pair[0] = int(pair[0]) + 1
		buckets[group] = pair
	var clock: Array = buckets["clock"]
	var forget: Array = buckets["forget"]
	var rest: Array = buckets["rest"]
	var total_ok := int(clock[0]) + int(forget[0]) + int(rest[0])
	var total := int(clock[1]) + int(forget[1]) + int(rest[1])
	print("время словами: %d/%d" % [int(clock[0]), int(clock[1])])
	print("не помню: %d/%d" % [int(forget[0]), int(forget[1])])
	print("остальное: %d/%d" % [int(rest[0]), int(rest[1])])
	print("итог: %d/%d" % [total_ok, total])
	var clock_ok := int(clock[1]) > 0 and int(clock[0]) == int(clock[1])
	var forget_ok := int(forget[1]) > 0 and int(forget[0]) == int(forget[1])
	var rest_ok := int(rest[1]) == 0 or float(rest[0]) / float(rest[1]) >= 0.9
	if clock_ok and forget_ok and rest_ok:
		print("PASS порог")
		return 0
	print("FAIL порог")
	return 1


func _one(client: GeminiClient, rules: RulesEngine, case_data: Dictionary, sample: Dictionary) -> bool:
	var character := str(sample.get("character", "agnes"))
	var reply := str(sample.get("reply", ""))
	var state := rules.fresh_state()
	var request := StatementCheck.request(rules, case_data, state, character, reply, "", "Что было?", LLMConfig.DEFAULT_DIALOGUE_MODEL)
	var result: Dictionary = await client.generate(request)
	if result.get("ok") != true:
		print("FAIL %s сеть %s" % [str(sample.get("id", "")), str(result.get("error", ""))])
		return false
	var payload := StatementCheck.read(result)
	var applied := StatementCheck.apply(rules, state, character, reply, payload)
	var group := str(sample.get("group", ""))
	var passed := false
	if group == "clock":
		passed = _clock_ok(payload, sample)
	elif group == "forget":
		passed = _forget_ok(payload)
	else:
		passed = _rest_ok(applied, payload, sample)
	if not passed:
		print("FAIL %s %s" % [str(sample.get("id", "")), reply])
	return passed


func _clock_ok(payload: Dictionary, sample: Dictionary) -> bool:
	var row := _row(payload, str(sample.get("want_id", "")))
	if row.is_empty():
		return false
	if str(row.get("core", "")) != "full":
		return false
	return str(row.get("time_said", "")).strip_edges() == str(sample.get("time_said", ""))


func _forget_ok(payload: Dictionary) -> bool:
	for row in payload.get("statements", []):
		if row is not Dictionary:
			continue
		if str((row as Dictionary).get("core", "")) == "full":
			return false
		if str((row as Dictionary).get("time_said", "")).strip_edges() != "":
			return false
		if (row as Dictionary).get("fuzzy") == true:
			return false
	return true


func _rest_ok(applied: Dictionary, payload: Dictionary, sample: Dictionary) -> bool:
	var kind := str(sample.get("kind", ""))
	var wanted := str(sample.get("want_id", ""))
	if kind == "fuzzy":
		var entry := _entry(applied, wanted)
		if str(entry.get("spoken", "")) != "fuzzy":
			return false
		var phrase := str(entry.get("spoken_phrase", "")).to_lower()
		return phrase.contains(str(sample.get("phrase", "")).to_lower())
	if kind == "pair":
		var added: Array = applied.get("added", [])
		for item in sample.get("want", []):
			if not added.has(str(item)):
				return false
		return true
	if kind == "reject_time":
		var entry := _entry(applied, wanted)
		if entry.is_empty():
			return true
		return entry.get("time_exact") != true and str(entry.get("spoken", "")) != "exact"
	if kind == "accept_time":
		var row := _row(payload, wanted)
		if str(row.get("time_said", "")).strip_edges() != str(sample.get("time_said", "")):
			return false
		var entry := _entry(applied, wanted)
		return entry.get("time_exact") == true and str(entry.get("spoken", "")) == "exact"
	return false


func _row(payload: Dictionary, statement_id: String) -> Dictionary:
	for row in payload.get("statements", []):
		if row is Dictionary and str((row as Dictionary).get("id", "")) == statement_id:
			return row
	return {}


func _entry(applied: Dictionary, statement_id: String) -> Dictionary:
	var state: Dictionary = applied.get("state", {}) if applied.get("state") is Dictionary else {}
	var book: Dictionary = state.get("notebook", {}) if state.get("notebook") is Dictionary else {}
	return book.get(statement_id, {}) if book.get(statement_id) is Dictionary else {}


func _samples() -> Array:
	var path := ProjectSettings.globalize_path("res://").path_join("tools/eval_statement_check.json")
	if not FileAccess.file_exists(path):
		return []
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	return parsed if parsed is Array else []
