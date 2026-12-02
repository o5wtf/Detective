extends RefCounted
## Прогон вопросов и запрос-судья. Грузится из dialogue_probe.gd после старта движка.


const CASE_PATH := "res://cases/blue_siren.json"
const QUESTIONS := "res://tests/dialogue_probe/questions.json"


func run(tree: SceneTree, key: String) -> int:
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
	config.api_key = key
	config.provider = "gemini"
	config.dialogue_model = LLMConfig.DEFAULT_DIALOGUE_MODEL
	config.actor_model = LLMConfig.DEFAULT_DIALOGUE_MODEL
	config.timeout_s = 45.0
	config.min_interval_s = 0.0
	var client := GeminiClient.new()
	client.apply_config(config)
	tree.root.add_child(client)
	# В _initialize корень ещё не готов: без кадра _ready не создаёт транспорт.
	if not client.is_node_ready():
		await tree.process_frame
	var requests := 0
	var characters: Array = []
	for raw in case_data.get("characters", []):
		if raw is not Dictionary:
			continue
		var character := raw as Dictionary
		var character_id := str(character.get("id", ""))
		var name := str(character.get("name", character_id))
		print("%s — вопросы" % name)
		var talked := await _talk(client, rules, case_data, character_id, ProbeReport.questions_for(pack, character_id), requests)
		requests = int(talked.get("requests", requests))
		if talked.get("failed", false):
			SpendMeter.store_path = spend_path
			return 1
		var verdict: Dictionary = await _judge(client, rules, case_data, character_id, talked.get("turns", []))
		requests += 1
		if verdict.is_empty():
			print("Судья не ответил. Отчёт не записан.")
			SpendMeter.store_path = spend_path
			return 1
		characters.append(ProbeReport.assess(name, talked.get("turns", []), verdict))
		print("%s — %d/10" % [name, int((characters.back() as Dictionary).get("score", 0))])
	var usd := SpendMeter.session_usd - spent_before
	SpendMeter.store_path = spend_path
	var text := ProbeReport.document(LLMConfig.DEFAULT_DIALOGUE_MODEL, requests, usd, characters, previous)
	if _read(latest) != "":
		DirAccess.copy_absolute(latest, folder.path_join("previous.md"))
	var file := FileAccess.open(latest, FileAccess.WRITE)
	if file == null:
		print(text)
		print("Не удалось записать %s" % latest)
		return 1
	file.store_string(text)
	file.close()
	print(text)
	print("Отчёт: %s" % latest)
	return 0


func _talk(client: GeminiClient, rules: RulesEngine, case_data: Dictionary, character_id: String, questions: Array, requests: int) -> Dictionary:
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
		print("  %d/%d" % [index, questions.size()])
		var built := ActorPrompt.build(case_data, rules, state, character_id, question, [], [])
		var result: Dictionary = await client.generate(_actor_request(built))
		requests += 1
		if not result.get("ok", false):
			print("Запрос не прошёл (%s). Отчёт не записан." % str(result.get("error", "bad_response")))
			return {"turns": turns, "requests": requests, "failed": true}
		var data := ReplyCheck.soften(ReplyCheck.read(result), ActorPrompt.every_emotion(), "neutral")
		var reply := str(data.get("reply", "")).strip_edges()
		var remark := str(data.get("remark", ""))
		if reply != "":
			TurnSession.remember(state, character_id, "player", question)
			TurnSession.remember(state, character_id, "character", reply)
		turns.append({"question": question, "text": reply, "remark": remark})
	return {"turns": turns, "requests": requests}


func _judge(client: GeminiClient, rules: RulesEngine, case_data: Dictionary, character_id: String, turns: Array) -> Dictionary:
	var built := ActorPrompt.build(case_data, rules, rules.fresh_state(), character_id, "", [], [])
	var lines: PackedStringArray = [str(built.get("judge_seen", ""))]
	lines.append("Разговор. Оцени персонажа по этим пунктам: повторы ремарок и обращений; алиби или точное время без вопроса о них; выдуманные факты; выход из образа; преждевременный возврат к делу в разговоре о жизни; противоречие своим словам; однообразие формы ответов.")
	lines.append("score — целое от 1 до 10, насколько живой и верный роли разговор. issues — до пяти худших реплик, сначала самые плохие. В reason — короткая причина по-русски. Если всё в порядке, issues пустой, а score высокий.")
	for row in turns:
		if row is not Dictionary:
			continue
		lines.append("Вопрос: %s" % str((row as Dictionary).get("question", "")))
		var remark := str((row as Dictionary).get("remark", "")).strip_edges()
		if remark != "":
			lines.append("Ремарка: %s" % remark)
		lines.append("Ответ: %s" % str((row as Dictionary).get("text", "")))
	var result: Dictionary = await client.generate({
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
		"model_role": "fact_check",
		"timeout_s": 45.0,
		"no_transport_retry": true,
		"temperature": 0.0,
		"max_output_tokens": 2048,
	})
	if not result.get("ok", false):
		return {}
	return ReplyCheck.read(result)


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
