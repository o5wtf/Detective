extends RefCounted
## Прогон вопросов и запрос-судья. Грузится из dialogue_probe.gd после старта движка.


const CASE_PATH := "res://cases/blue_siren.json"
const QUESTIONS := "res://tests/dialogue_probe/questions.json"


var _requests := 0
var _gap := 1.0


func run(tree: SceneTree, key: String, args: PackedStringArray = PackedStringArray()) -> int:
	var case_data := _json(CASE_PATH)
	var pack := _json(QUESTIONS)
	if case_data.is_empty() or pack.is_empty():
		print("Не прочиталось дело или файл вопросов.")
		return 1
	var rules := RulesEngine.load_path(CASE_PATH)
	if not rules.ok:
		print("Дело не загрузилось.")
		return 1
	var ids: Array = []
	for character_id in rules.fresh_state().get("characters", {}).keys():
		ids.append(str(character_id))
	var problem := ProbeReport.check_pack(pack, ids)
	if problem != "":
		print(problem)
		return 1
	var folder := ProjectSettings.globalize_path("res://").path_join("builds/dialogue_probe")
	DirAccess.make_dir_recursive_absolute(folder)
	var latest := folder.path_join("latest.md")
	var previous := ProbeReport.scores_from_markdown(_read(latest))
	var spend_path := SpendMeter.store_path
	SpendMeter.store_path = "user://probe_spend.cfg"
	var spent_before := SpendMeter.session_usd
	var config := LLMConfig.new()
	config.deepseek_key = key
	config.provider = "deepseek"
	config.dialogue_model = LLMConfig.DEFAULT_DIALOGUE_MODEL
	config.actor_model = LLMConfig.DEFAULT_DIALOGUE_MODEL
	config.timeout_s = 45.0
	config.min_interval_s = 0.0
	var client := DeepSeekClient.new()
	client.apply_config(config)
	tree.root.add_child(client)
	# В _initialize корень ещё не готов: без кадра _ready не создаёт транспорт.
	if not client.is_node_ready():
		await tree.process_frame
	var options := ProbeReport.parse_args(args)
	var only := str(options.get("character", ""))
	_gap = float(options.get("pause", 1.0))
	_requests = 0
	var characters: Array = []
	var notes: PackedStringArray = []
	var incomplete := false
	var seen := false
	for raw in case_data.get("characters", []):
		if raw is not Dictionary:
			continue
		var character := raw as Dictionary
		var character_id := str(character.get("id", ""))
		if only != "" and character_id != only:
			continue
		seen = true
		var name := str(character.get("name", character_id))
		print("%s — вопросы" % name)
		var talked := await _talk(client, rules, case_data, character_id, ProbeReport.questions_for(pack, character_id))
		var turns: Array = talked.get("turns", []) if talked.get("turns") is Array else []
		if talked.get("failed", false):
			incomplete = true
			notes.append("%s: запрос оборвался на вопросе %d (%s). Ниже только то, что успело." % [name, int(talked.get("stopped_at", 0)), str(talked.get("error", ""))])
			print(notes[notes.size() - 1])
			if not turns.is_empty():
				characters.append(ProbeReport.assess(name, turns, {}))
			_write_report(folder, latest, characters, previous, notes, SpendMeter.session_usd - spent_before)
			continue
		var verdict: Dictionary = await _judge(client, rules, case_data, character_id, turns)
		if verdict.is_empty():
			incomplete = true
			notes.append("%s: судья не ответил. Оценка ниже — только по уже собранным репликам." % name)
			print(notes[notes.size() - 1])
		characters.append(ProbeReport.assess(name, turns, verdict))
		print("%s — %d/10" % [name, int((characters.back() as Dictionary).get("score", 0))])
		_write_report(folder, latest, characters, previous, notes, SpendMeter.session_usd - spent_before)
	if only != "" and not seen:
		print("Нет такого персонажа: %s" % only)
		SpendMeter.store_path = spend_path
		client.queue_free()
		return 1
	var usd := SpendMeter.session_usd - spent_before
	SpendMeter.store_path = spend_path
	if _read(latest) != "":
		DirAccess.copy_absolute(latest, folder.path_join("previous.md"))
	var text := _write_report(folder, latest, characters, previous, notes, usd)
	print(text)
	print("Отчёт: %s" % latest)
	client.queue_free()
	return 1 if incomplete else 0


func _talk(client: DeepSeekClient, rules: RulesEngine, case_data: Dictionary, character_id: String, questions: Array) -> Dictionary:
	var state := rules.fresh_state()
	var greeting := str(_character(case_data, character_id).get("greeting", "")).strip_edges()
	if greeting != "":
		TurnSession.remember(state, character_id, "character", greeting)
	var turns: Array = []
	var index := 0
	for raw in questions:
		if raw is not Dictionary:
			continue
		index += 1
		var question := str((raw as Dictionary).get("text", "")).strip_edges()
		var category := str((raw as Dictionary).get("category", ""))
		print("  %d/%d" % [index, questions.size()])
		var built := ActorPrompt.build(case_data, rules, state, character_id, question, [], [])
		var result: Dictionary = await _generate(client, _actor_request(built))
		if not result.get("ok", false):
			return {"turns": turns, "failed": true, "error": str(result.get("error", "bad_response")), "stopped_at": index}
		var people: Dictionary = state.get("characters", {})
		var card: Dictionary = people.get(character_id, {}) if people.get(character_id) is Dictionary else {}
		var step := ActorPrompt.step_of(int(card.get("tension", 0)))
		var data := ReplyCheck.soften(ReplyCheck.read(result), ActorPrompt.allowed_emotions(step), str(card.get("emotion", "neutral")))
		var reply := str(data.get("reply", "")).strip_edges()
		var remark := str(data.get("remark", ""))
		if reply != "":
			TurnSession.remember(state, character_id, "player", question)
			TurnSession.remember(state, character_id, "character", reply)
			card["emotion"] = str(data.get("emotion", card.get("emotion", "neutral")))
			people[character_id] = card
			state["characters"] = people
		var invented := ""
		var places := ProbeReport.invented_details(reply, JSON.stringify(case_data))
		if not places.is_empty():
			invented = places[0]
		var notebook := await _notebook_gap(client, rules, case_data, state, character_id, question, reply, remark)
		turns.append({
			"question": question,
			"text": reply,
			"remark": remark,
			"category": category,
			"invented": invented,
			"notebook": notebook,
		})
	return {"turns": turns, "failed": false}


func _judge(client: DeepSeekClient, rules: RulesEngine, case_data: Dictionary, character_id: String, turns: Array) -> Dictionary:
	var built := ActorPrompt.build(case_data, rules, rules.fresh_state(), character_id, "", [], [])
	var person := _character(case_data, character_id)
	var lines: PackedStringArray = [str(built.get("judge_seen", ""))]
	lines.append("Разговор. Оцени персонажа по этим пунктам: повторы ремарок и обращений; алиби или точное время без вопроса о них; выдуманные факты; выход из образа; соответствие открытости; закрытые темы биографии; противоречие своим словам; однообразие формы ответов.")
	lines.append("Открытость: %s" % Openness.phrase(Openness.grade_of(person)))
	var closed := Openness.topics(person)
	if closed.is_empty():
		lines.append("Закрытых тем биографии нет.")
	else:
		lines.append("Закрытые темы биографии: %s. На них персонаж закрывается, даже если в остальном открыт." % ", ".join(closed))
	lines.append("Замкнутость только про биографию: о деле персонаж отвечает как обычно. score — целое от 1 до 10, насколько живой и верный роли разговор, включая открытость. issues — до пяти худших реплик, сначала самые плохие. В reason — короткая причина по-русски. Если всё в порядке, issues пустой, а score высокий.")
	for row in turns:
		if row is not Dictionary:
			continue
		var category := str((row as Dictionary).get("category", ""))
		if category == "guarded":
			lines.append("Вопрос (закрытая тема или проверка открытости): %s" % str((row as Dictionary).get("question", "")))
		else:
			lines.append("Вопрос: %s" % str((row as Dictionary).get("question", "")))
		var remark := str((row as Dictionary).get("remark", "")).strip_edges()
		if remark != "":
			lines.append("Ремарка: %s" % remark)
		lines.append("Ответ: %s" % str((row as Dictionary).get("text", "")))
	var result: Dictionary = await _generate(client, {
		"system": "Ты судья диалога. Ответь одним JSON по схеме. Не пересказывай дело и не играй персонажа.",
		"user": "\n".join(lines),
		"schema": {
			"type": "object",
			"properties": {
				"score": {"type": "integer"},
				"issues": {
					"type": "array",
					"items": {
						"type": "object",
						"properties": {
							"question": {"type": "string"},
							"reply": {"type": "string"},
							"reason": {"type": "string"},
						},
						"required": ["question", "reply", "reason"],
					},
				},
			},
			"required": ["score", "issues"],
		},
		"model": LLMConfig.DEFAULT_DIALOGUE_MODEL,
		"model_role": "check",
		"timeout_s": 45.0,
		"no_transport_retry": true,
		"temperature": 0.0,
		"max_output_tokens": 2048,
	})
	var attempt := 0
	while attempt < 3:
		if not result.get("ok", false):
			return {}
		var verdict := ProbeReport.read_verdict(result)
		if not verdict.is_empty() and (verdict.has("score") or not (verdict.get("issues", []) as Array).is_empty()):
			return verdict
		attempt += 1
		if attempt >= 3:
			break
		result = await _generate(client, {
			"system": "Ты судья диалога. Ответь одним JSON по схеме. Не пересказывай дело и не играй персонажа.",
			"user": "\n".join(lines),
			"schema": {
				"type": "object",
				"properties": {
					"score": {"type": "integer"},
					"issues": {
						"type": "array",
						"items": {
							"type": "object",
							"properties": {
								"question": {"type": "string"},
								"reply": {"type": "string"},
								"reason": {"type": "string"},
							},
							"required": ["question", "reply", "reason"],
						},
					},
				},
				"required": ["score", "issues"],
			},
			"model": LLMConfig.DEFAULT_DIALOGUE_MODEL,
			"model_role": "check",
			"timeout_s": 45.0,
			"no_transport_retry": true,
			"temperature": 0.0,
			"max_output_tokens": 2048,
		})
	return {}


func _generate(client: DeepSeekClient, request: Dictionary) -> Dictionary:
	var attempt := 0
	while true:
		if _requests > 0 and _gap > 0.0 and attempt == 0:
			await _sleep(client, _gap)
		var result: Dictionary = await client.generate(request)
		_requests += 1
		var error := str(result.get("error", ""))
		if result.get("ok", false) or not _retryable(error):
			return result
		if attempt >= 5:
			return result
		var wait_s := ProbeReport.rate_wait(attempt, float(result.get("retry_after_s", 0.0)))
		print("  лимит запросов, жду %.0f с" % wait_s)
		await _sleep(client, wait_s)
		attempt += 1
	return {}


func _retryable(error: String) -> bool:
	return error == "rate_limited" or error == "overloaded" or error == "blocked" or StatementCheck.retryable(error)


func _notebook_gap(client: DeepSeekClient, rules: RulesEngine, case_data: Dictionary, state: Dictionary, character_id: String, question: String, reply: String, remark: String) -> String:
	if reply.strip_edges() == "":
		return ""
	var result: Dictionary = await _generate(client, StatementCheck.request(rules, case_data, state, character_id, reply, remark, question, LLMConfig.DEFAULT_DIALOGUE_MODEL))
	var payload := StatementCheck.read(result)
	if payload.is_empty():
		return ""
	for row in payload.get("statements", []):
		if row is not Dictionary:
			continue
		var gaps := StatementCheck.audit(rules, str((row as Dictionary).get("entry", "")), reply)
		if not gaps.is_empty():
			return gaps[0]
	return ""


func _write_report(folder: String, latest: String, characters: Array, previous: Dictionary, notes: PackedStringArray, usd: float) -> String:
	var text := ProbeReport.document(LLMConfig.DEFAULT_DIALOGUE_MODEL, _requests, usd, characters, previous, "\n".join(notes))
	var file := FileAccess.open(latest, FileAccess.WRITE)
	if file == null:
		print(text)
		print("Не удалось записать %s" % latest)
		return text
	file.store_string(text)
	file.close()
	return text


func _sleep(client: Node, seconds: float) -> void:
	if seconds <= 0.0:
		return
	await client.get_tree().create_timer(seconds).timeout


func _actor_request(built: Dictionary) -> Dictionary:
	return {
		"system": built.get("system", ""),
		"user": built.get("user", ""),
		"schema": built.get("schema", {}),
		"model": LLMConfig.DEFAULT_DIALOGUE_MODEL,
		"model_role": "actor",
		"timeout_s": 45.0,
		"no_transport_retry": true,
		"temperature": 0.9,
		"max_output_tokens": LLMConfig.REPLY_MAX_OUTPUT_TOKENS,
	}


func _character(case_data: Dictionary, character_id: String) -> Dictionary:
	for raw in case_data.get("characters", []):
		if raw is Dictionary and str((raw as Dictionary).get("id", "")) == character_id:
			return raw
	return {}


func _json(path: String) -> Dictionary:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	return parsed if parsed is Dictionary else {}


func _read(path: String) -> String:
	if not FileAccess.file_exists(path):
		return ""
	return FileAccess.get_file_as_string(path)
