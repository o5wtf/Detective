extends RefCounted
## Сценарии экрана допроса через реальный сериализатор с подменой транспорта.

const CASE := "res://cases/blue_siren.json"
const SCENARIOS := ["no_candidates", "judge_rejects_match", "judge_invalid", "judge_layer", "judge_show", "verbatim", "long_memory", "voice_final"]


class Wire:
	extends RefCounted

	var role: String
	var scenario: String
	var warm: bool
	var calls: Array = []
	var tree: SceneTree
	var label := ""
	var sent_ms := -1
	var finished_ms := -1

	func request(_url: String, _headers: Dictionary, body: String, _timeout: float, _mark := "") -> Dictionary:
		return await _reply(body)

	func stream_request(_url: String, _headers: Dictionary, body: String, _timeout: float, chunk: Callable, _stop: Dictionary) -> Dictionary:
		return await _reply(body, chunk)

	func _reply(body: String, chunk: Callable = Callable()) -> Dictionary:
		if sent_ms < 0:
			sent_ms = Time.get_ticks_msec()
		var count := calls.size() + 1
		var answer := _answer(count)
		var hit := (100 if role == "actor" else 70) if warm else 0
		var usage := {"prompt_tokens": 100, "completion_tokens": 20, "prompt_cache_hit_tokens": hit, "prompt_cache_miss_tokens": 100 - hit}
		var parsed: Dictionary = JSON.parse_string(body)
		var messages: Array = parsed.messages
		var sizes: Array = messages.map(func(row: Dictionary) -> int: return str(row.content).to_utf8_buffer().size())
		var user := str(messages.back().content)
		var duplicates := 0
		if role == "check":
			for prefix in ["Реплика следователя: ", "Эта реплика персонажа: "]:
				for line in user.split("\n"):
					if line.begins_with(prefix) and line.length() > prefix.length():
						var fragment := line.trim_prefix(prefix)
						if user.count(fragment) > 1:
							duplicates += fragment.to_utf8_buffer().size()
		calls.append({"sha256": body.sha256_text(), "message_bytes": sizes, "body_bytes": body.to_utf8_buffer().size(),
			"system_sha256": str(messages.front().content).sha256_text(), "usage": usage, "duplicate_check_bytes": duplicates})
		# Судья возвращается позже отправки актёра. Реальное ожидание поставщика не моделируется.
		if role == "judge":
			await tree.process_frame
		finished_ms = Time.get_ticks_msec()
		if chunk.is_valid():
			var response := {"choices": [{"delta": {"content": JSON.stringify(answer)}, "finish_reason": "stop"}], "usage": usage}
			var sse := "data: %s\n\ndata: [DONE]\n\n" % JSON.stringify(response)
			chunk.call(sse.to_utf8_buffer())
			return {"status": 200, "body": sse, "error": ""}
		var response := {"choices": [{"message": {"content": JSON.stringify(answer)}, "finish_reason": "stop"}], "usage": usage}
		return {"status": 200, "body": JSON.stringify(response), "error": ""}

	func _answer(count: int) -> Dictionary:
		match role:
			"judge":
				if scenario == "judge_invalid":
					return {"named": ["c999"]}
				if scenario in ["judge_layer", "judge_show"]:
					return {"named": [label]}
				return {"named": []}
			"summary":
				return {"summary": "Короткая сводка синтетической серии."}
			"check":
				return {"statements": [], "evidence": [], "lies": []}
		var answer := "Я в тот вечер стоял у двери."
		if count > 1:
			answer = "Хорошо. Я готов рассказать подробнее."
		return {"reply": answer, "remark": "", "emotion": "neutral", "tactic": "question", "impact": 0}


func run(tree: SceneTree, args: PackedStringArray) -> int:
	if args.size() != 3 or args[1] not in SCENARIOS or args[2] not in ["cold", "warm"]:
		return 2
	# Пускать пробу только в отдельном профиле, который создаёт оболочка.
	var profile := ProjectSettings.globalize_path("user://")
	if not profile.begins_with("/tmp/detective-deepseek-probe-"):
		push_error("Use tools/deepseek_stage_probe.py to create a temporary game profile.")
		return 2
	SettingsStore.save_value("llm", "provider", "deepseek")
	SettingsStore.save_value("llm", "deepseek_api_key", "offline-fixture")
	SettingsStore.save_value("mic", "enabled", false)
	SettingsStore.save_value("voice", "enabled", false)
	SettingsStore.save_value("llm", "actor_stream", true)
	HttpSession.maker = func(_host: String) -> Object: return ClosedLink.new()
	var screen := (load("res://ui/screens/investigation.tscn") as PackedScene).instantiate()
	tree.root.add_child(screen)
	await tree.process_frame
	var report := await _scenario(tree, screen, args[1], args[2] == "warm")
	var output := FileAccess.open(args[0], FileAccess.WRITE)
	if output == null:
		return 1
	output.store_string(JSON.stringify(report))
	output.close()
	HttpSession.reset()
	HttpSession.maker = Callable()
	Game.clear_party()
	screen.queue_free()
	await tree.create_timer(Judge.LIMIT_S + 0.1).timeout
	return 0


func _scenario(tree: SceneTree, screen: Node, scenario: String, warm: bool) -> Dictionary:
	var before_spend := SpendMeter.totals()
	SaveState.discard("blue_siren")
	assert(Game.start_case(CASE))
	var who := "vivian" if scenario == "judge_layer" else "malone"
	assert(Game.select_character(who))
	if scenario in ["judge_layer", "judge_invalid", "judge_rejects_match"]:
		var heard: Array = Game._party.heard_statements
		heard.append("a_e_viv_up" if who == "vivian" else "a_e_mal_back")
	if scenario == "judge_show":
		Game._party.opened_evidence.append("ev_cloakbook")
	if scenario == "long_memory":
		for index in 45:
			TurnSession.remember(Game._party, who, "player" if index % 2 == 0 else "character", "Реплика длинного разговора %d." % index)
	if scenario == "verbatim":
		for index in 3:
			Game._rules.append_log(Game._party, who, {"kind": "reply", "text": "Я в тот вечер стоял у двери."})
	var clients := []
	var wires := {}
	for role in ["actor", "judge", "summary", "check"]:
		var wire := Wire.new()
		wire.role = role
		wire.scenario = scenario
		wire.warm = warm
		wire.tree = tree
		var candidates := Judge.labels_for(Game._rules.candidates(Game._party, who))
		for label in candidates:
			if str(candidates[label].id) in ["a_e_viv_up", "ev_cloakbook"]:
				wire.label = label
		var client := DeepSeekClient.new()
		client.apply_config(LLMConfig.load_settings())
		client.set_transport(wire)
		tree.root.add_child(client)
		clients.append(client)
		wires[role] = wire
	var original := LLM.client
	LLM.client = clients[0]
	Game._judge_node = clients[1]
	Game._summary_client = clients[2]
	Game._check_client = clients[3]
	screen._refresh(true)
	var initial_party: Dictionary = Game._party.duplicate(true)
	var question := "Кто был у двери?"
	if scenario == "judge_layer":
		question = "Агнес видела, как вы в антракте поднялись к мужу."
	if scenario == "judge_show":
		question = "По гардеробной книге твой плащ выдали в 23:20."
	if scenario == "voice_final":
		screen._on_mic_submit(question)
	else:
		(screen.find_child("QuestionField", true, false) as ChatInput).text = question
		assert(screen._submit())
	var deadline := Time.get_ticks_msec() + 3000
	while (Game.is_busy or Game._fold_busy) and Time.get_ticks_msec() < deadline:
		await tree.process_frame
	var row: Dictionary = TurnLog._rows_in(TurnLog.path).back()
	var rows := {}
	for role in wires:
		rows[role] = wires[role].calls
	var sent: int = wires["actor"].sent_ms
	var send_ready := -1
	for event in TurnLog._timing_rows():
		if event.get("turn_id") == row.get("turn_id") and event.get("event") == "reply_ready":
			send_ready = int(event.ms) - sent
			break
	var after_spend := SpendMeter.totals()
	var result := {"scenario": scenario, "warm_fixture": warm, "roles": rows,
		"judge": row.get("judge", false), "judge_error": row.get("judge_error", ""),
		"repeat_reason": row.get("repeat_reason", ""), "error": row.get("error", ""),
		"send_ready_ms": send_ready, "state_unchanged": Game._party == initial_party,
		"judge_overlap": bool(row.get("judge", false)) and sent < int(wires["judge"].finished_ms),
		"meter_prompt": int(after_spend.prompt_tokens) - int(before_spend.prompt_tokens),
		"meter_usd": float(after_spend.usd) - float(before_spend.usd)}
	LLM.client = original
	Game._judge_node = null
	Game._summary_client = null
	Game._check_client = null
	for client in clients:
		client.queue_free()
	for wire in wires.values():
		wire.tree = null
	await tree.process_frame
	await tree.process_frame
	return result



class ClosedLink:
	extends RefCounted

	func get_status() -> int:
		return HTTPClient.STATUS_DISCONNECTED

	func connect_to_host(_host: String, _port: int, _tls: TLSOptions) -> int:
		return ERR_UNAVAILABLE

	func close() -> void:
		pass
