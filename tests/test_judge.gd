extends TestCase
## Шаг 8: судья устных слов. Сеть подменена, запросов наружу нет.

const PATH := "res://cases/blue_siren.json"

var _log := ""


func test_limit_grows_with_the_recording() -> void:
	assert_eq(Judge.limit_s(0.0), 3.0)
	assert_true(absf(Judge.limit_s(10.0) - 4.0) < 0.001)


func test_judge_credits_a_key_and_does_not_remove_the_layer() -> void:
	_begin()
	var rules := RulesEngine.load_path(PATH)
	var heard := rules.record_statement(rules.fresh_state(), "agnes", "a_e_mal_back", "Мэлоун вернулся мокрый до нитки и что-то нёс", "вернулся мокрый до нитки")
	assert_true(heard.get("added"), str(heard.get("reason")))
	var state: Dictionary = heard.get("state")
	var turn := rules.apply(state, "malone", {})
	var label := _label(rules, state, "malone", "a_e_mal_back")
	assert_true(label != "", "нет кандидата")
	var judge := MockLLMClient.new()
	judge.enqueue({"ok": true, "json": {"named": [label]}, "raw_text": "", "error": ""})
	var actor := MockLLMClient.new()
	actor.enqueue(_reply("Я за стойкой был, коп."))
	var session := TurnSession.new()
	session.instant = true
	session.judge_client = judge
	var result: Dictionary = await session.play(actor, rules, _case(), state, "malone", {}, "Он вернулся мокрый.", turn)
	assert_true(result.get("ok"))
	assert_eq(actor.calls.size(), 1)
	assert_eq(judge.calls.size(), 1)
	assert_eq(int(result.get("requests")), 2)
	assert_true(str(result.get("reply")).contains("стойкой"))
	var removed: Array = _card(session.draft, "malone").get("removed_layers")
	assert_false(removed.has("malone_l_bar"))
	assert_false(removed.has("malone_l_smoke"))
	var progress: Dictionary = _card(session.draft, "malone").get("lock_progress", {})
	var keys: Array = progress.get("malone_l_smoke", [])
	assert_true(keys.has("statement:a_e_mal_back"), str(keys))
	assert_true(TurnLog.last_ready_line().contains("ждали судью: 0,0 с"))
	var row := _last_row()
	assert_eq(row.get("judge"), true)
	assert_eq(int(row.get("judge_named")), 1)
	assert_eq(str(row.get("judge_error")), "")
	actor.free()
	judge.free()
	_end()


func test_words_that_remove_a_lie_make_the_actor_answer_again() -> void:
	_begin()
	var rules := RulesEngine.load_path(PATH)
	var state := _heard(rules, "a_e_viv_up")
	var turn := rules.apply(state, "vivian", {})
	var label := _label(rules, state, "vivian", "a_e_viv_up")
	assert_eq(label, "c1")
	var judge := YieldClient.new()
	judge.enqueue({"ok": true, "json": {"named": [label]}, "raw_text": "", "error": ""})
	var actor := MockLLMClient.new()
	actor.enqueue(_reply("Весь антракт переодевалась, одна."))
	actor.enqueue(_reply("Ладно. Я поднималась к нему."))
	var session := TurnSession.new()
	session.instant = true
	session.judge_client = judge
	var result: Dictionary = await session.play(actor, rules, _case(), state, "vivian", {}, "Агнес видела, как вы в антракте поднялись к мужу.", turn)
	assert_true(result.get("ok"))
	assert_eq(actor.calls.size(), 2)
	assert_eq(judge.calls.size(), 1)
	assert_eq(int(result.get("requests")), 3)
	assert_true(str(result.get("reply")).contains("поднималась"))
	assert_false(str(actor.calls[0].get("system", "")).contains("не ври об этом"))
	assert_true(str(actor.calls[1].get("system", "")).contains("не ври об этом"))
	assert_true((_card(session.draft, "vivian").get("removed_layers") as Array).has("vivian_l_dressing"))
	var feed := ""
	for row in session.turn.get("feed", []):
		if row is Dictionary:
			feed += str((row as Dictionary).get("text", ""))
	assert_true(feed.contains("Улика раскрыла: Вивиан в антракте поднималась к мужу"), feed)
	assert_false(feed.contains("признала"))
	var logged := _last_row()
	assert_eq(str(logged.get("repeat_reason")), "judge_layer")
	assert_eq(logged.get("actor_repeat"), true)
	actor.free()
	judge.free()
	_end()


func test_named_evidence_that_must_be_shown_asks_for_it() -> void:
	_begin()
	var rules := RulesEngine.load_path(PATH)
	var state := rules.fresh_state()
	(state.get("opened_evidence") as Array).append("ev_cloakbook")
	var turn := rules.apply(state, "malone", {})
	var label := _label(rules, state, "malone", "ev_cloakbook")
	assert_true(label != "")
	var judge := YieldClient.new()
	judge.enqueue({"ok": true, "json": {"named": [label]}, "raw_text": "", "error": ""})
	var actor := MockLLMClient.new()
	actor.enqueue(_reply("Какая ещё книга."))
	actor.enqueue(_reply("Покажи книгу, тогда поговорим."))
	var session := TurnSession.new()
	session.instant = true
	session.judge_client = judge
	var result: Dictionary = await session.play(actor, rules, _case(), state, "malone", {}, "По гардеробной книге твой плащ выдали в 23:20.", turn)
	assert_true(result.get("ok"))
	assert_eq(actor.calls.size(), 2)
	assert_true(str(actor.calls[1].get("system", "")).contains("потребуй показать"))
	assert_false((_card(session.draft, "malone").get("removed_layers") as Array).has("malone_l_bar"))
	assert_false((_card(session.draft, "malone").get("removed_layers") as Array).has("malone_l_slander"))
	assert_eq(str(_last_row().get("repeat_reason")), "judge_show")
	assert_true(str(result.get("reply")).contains("книгу"))
	actor.free()
	judge.free()
	_end()


func test_judge_network_failure_rolls_the_turn_back() -> void:
	_begin()
	var rules := RulesEngine.load_path(PATH)
	var state := _with_back(rules)
	var removed: Array = (_card(state, "malone").get("removed_layers") as Array).duplicate()
	var turn := rules.apply(state, "malone", {})
	var judge := MockLLMClient.new()
	var offline := {"ok": false, "error": "offline", "json": {}, "raw_text": ""}
	judge.enqueue(offline)
	judge.enqueue(offline)
	judge.enqueue(offline)
	var actor := MockLLMClient.new()
	actor.enqueue(_reply("Я был у стойки."))
	var session := TurnSession.new()
	session.instant = true
	session.judge_client = judge
	var result: Dictionary = await session.play(actor, rules, _case(), state, "malone", {}, "Он вернулся мокрый.", turn)
	assert_false(result.get("ok"))
	assert_true(result.get("retry"))
	assert_eq(str(result.get("notice")), UiStrings.NO_ANSWER)
	assert_eq(actor.calls.size(), 0)
	assert_eq(judge.calls.size(), 3)
	assert_false(session.published)
	assert_eq(_card(session.draft, "malone").get("removed_layers"), removed)
	assert_eq(str(_last_row().get("judge_error")), "offline")
	actor.free()
	judge.free()
	_end()


func test_judge_limit_rolls_the_turn_back() -> void:
	_begin()
	var rules := RulesEngine.load_path(PATH)
	var state := _with_back(rules)
	var turn := rules.apply(state, "malone", {})
	var judge := SlowClient.new()
	var actor := MockLLMClient.new()
	actor.enqueue(_reply("Я был у стойки."))
	var session := ShortSession.new()
	session.instant = false
	session.judge_client = judge
	var result: Dictionary = await session.play(actor, rules, _case(), state, "malone", {}, "Он вернулся мокрый.", turn)
	assert_false(result.get("ok"))
	assert_true(result.get("retry"))
	assert_eq(str(result.get("error")), "judge")
	assert_false(session.published)
	assert_eq(str(_last_row().get("judge_error")), "timeout")
	var tree := Engine.get_main_loop() as SceneTree
	await tree.process_frame
	actor.free()
	judge.free()
	_end()


func test_garbage_twice_rolls_back_and_once_is_retried() -> void:
	_begin()
	var rules := RulesEngine.load_path(PATH)
	var state := _with_back(rules)
	var turn := rules.apply(state, "malone", {})
	var junk := {"ok": true, "json": {"named": 5}, "raw_text": "", "error": ""}
	var broken := MockLLMClient.new()
	broken.enqueue(junk)
	broken.enqueue({"ok": false, "error": "bad_response", "json": {}, "raw_text": ""})
	var actor := MockLLMClient.new()
	actor.enqueue(_reply("Я был у стойки."))
	var session := TurnSession.new()
	session.instant = true
	session.judge_client = broken
	var failed: Dictionary = await session.play(actor, rules, _case(), state, "malone", {}, "Он вернулся мокрый.", turn)
	assert_false(failed.get("ok"))
	assert_true(failed.get("retry"))
	assert_eq(broken.calls.size(), 2)
	assert_eq(actor.calls.size(), 0)
	assert_eq(str(_last_row().get("judge_error")), "garbage")
	broken.free()
	var again := MockLLMClient.new()
	again.enqueue(junk)
	again.enqueue({"ok": true, "json": {"named": []}, "raw_text": "", "error": ""})
	var speaker := MockLLMClient.new()
	speaker.enqueue(_reply("Я за стойкой стоял."))
	var second := TurnSession.new()
	second.instant = true
	second.judge_client = again
	var healed: Dictionary = await second.play(speaker, rules, _case(), state, "malone", {}, "Он вернулся мокрый.", turn)
	assert_true(healed.get("ok"))
	assert_eq(again.calls.size(), 2)
	assert_eq(speaker.calls.size(), 1)
	assert_true(str(healed.get("reply")).contains("стойкой"))
	actor.free()
	again.free()
	speaker.free()
	_end()


func test_model_without_audio_waits_for_the_actor_transcript() -> void:
	_begin()
	var rules := RulesEngine.load_path(PATH)
	var state := _heard(rules, "a_e_viv_up")
	var turn := rules.apply(state, "vivian", {})
	var client := MockLLMClient.new()
	var spoken := _reply("Я в гримёрке была.")
	(spoken.get("json") as Dictionary)["heard"] = "Вивиан в антракте поднималась наверх"
	client.enqueue(spoken)
	client.enqueue({"ok": true, "json": {"named": []}, "raw_text": "", "error": ""})
	var session := DeafSession.new()
	session.instant = true
	session.wav = PackedByteArray([1, 2, 3, 4])
	session.wav_seconds = 2.0
	var result: Dictionary = await session.play(client, rules, _case(), state, "vivian", {}, "ну", turn)
	assert_true(result.get("ok"), str(result.get("error")))
	assert_eq(client.calls.size(), 2)
	assert_eq(str(client.calls[0].get("model_role")), "actor")
	assert_eq((client.calls[0].get("wav") as PackedByteArray).size(), 4)
	assert_true(str(client.calls[0].get("schema", {})).contains("heard"))
	assert_eq(str(client.calls[1].get("model_role")), "judge")
	assert_true(str(client.calls[1].get("user", "")).contains("Вивиан в антракте поднималась наверх"))
	assert_false(client.calls[1].has("wav"))
	assert_eq((_card(session.draft, "vivian").get("removed_layers") as Array).has("vivian_l_dressing"), false)
	client.free()
	_end()


func test_actor_evidence_marks_do_not_open_anything() -> void:
	_begin()
	var rules := RulesEngine.load_path(PATH)
	var state := rules.fresh_state()
	var turn := rules.apply(state, "agnes", {})
	var client := MockLLMClient.new()
	var marked := _reply("Вот, держите книгу.")
	(marked.get("json") as Dictionary)["gives_evidence"] = ["ev_cloakbook"]
	client.enqueue(marked)
	var session := TurnSession.new()
	session.instant = true
	var result: Dictionary = await session.play(client, rules, _case(), state, "agnes", {}, "Отдай книгу.", turn)
	assert_true(result.get("ok"))
	assert_eq(client.calls.size(), 1)
	assert_false((state.get("opened_evidence") as Array).has("ev_cloakbook"))
	assert_eq(_card(state, "agnes").get("pending_gives"), [])
	var follow := rules.apply(state, "agnes", {})
	client.enqueue(_reply("Больше ничего не скажу."))
	var next: Dictionary = await session.play(client, rules, _case(), state, "agnes", {}, "Ну?", follow)
	assert_true(next.get("ok"))
	assert_eq(client.calls.size(), 2)
	assert_false(str(client.calls[1].get("system", "")).contains("Гардеробная книга"))
	assert_false((state.get("opened_evidence") as Array).has("ev_cloakbook"))
	assert_eq(_card(state, "agnes").get("pending_gives"), [])
	client.free()
	_end()


func _heard(rules: RulesEngine, statement_id: String) -> Dictionary:
	# Показание Агнес о Вивиан закрыто её ложью, пока слой не снят.
	# Для судьи достаточно, что оно уже в блокноте.
	var state := rules.fresh_state()
	(state.get("heard_statements") as Array).append(statement_id)
	return state


func _with_back(rules: RulesEngine) -> Dictionary:
	var heard := rules.record_statement(rules.fresh_state(), "agnes", "a_e_mal_back", "Мэлоун вернулся мокрый до нитки и что-то нёс", "вернулся мокрый до нитки")
	assert_true(heard.get("added"), str(heard.get("reason")))
	return heard.get("state")


func _label(rules: RulesEngine, state: Dictionary, character_id: String, item_id: String) -> String:
	var labels := Judge.labels_for(rules.candidates(state, character_id))
	for key in labels.keys():
		if str((labels[key] as Dictionary).get("id", "")) == item_id:
			return str(key)
	return ""


func _card(state: Dictionary, character_id: String) -> Dictionary:
	var people: Dictionary = state.get("characters", {})
	var card = people.get(character_id, {})
	return card if card is Dictionary else {}


func _reply(text: String) -> Dictionary:
	return {
		"ok": true,
		"json": {"tactic": "question", "impact": 0, "emotion": "angry", "reply": text, "remark": ""},
		"raw_text": text,
		"error": "",
	}


func _case() -> Dictionary:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(PATH))
	return parsed if parsed is Dictionary else {}


func _last_row() -> Dictionary:
	var lines := FileAccess.get_file_as_string(TurnLog.path).split("\n", false)
	if lines.is_empty():
		return {}
	var parsed: Variant = JSON.parse_string(str(lines[lines.size() - 1]))
	return parsed if parsed is Dictionary else {}


func _begin() -> void:
	_log = TurnLog.path
	TurnLog.path = "user://logs/judge_test.log"
	if FileAccess.file_exists(TurnLog.path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(TurnLog.path))


func _end() -> void:
	TurnLog.path = _log


class YieldClient extends LLMClient:
	var queue: Array = []
	var calls: Array = []

	func enqueue(result: Dictionary) -> void:
		queue.append(result.duplicate(true))

	func generate(request: Dictionary) -> Dictionary:
		calls.append(request.duplicate(true))
		await (Engine.get_main_loop() as SceneTree).process_frame
		if queue.is_empty():
			return {"ok": false, "json": {}, "raw_text": "", "error": "bad_response"}
		return queue.pop_front()


class SlowClient extends LLMClient:
	var calls: Array = []

	func generate(request: Dictionary) -> Dictionary:
		calls.append(request.duplicate(true))
		var stop: Dictionary = request.get("stop", {}) if request.get("stop") is Dictionary else {}
		var tree := Engine.get_main_loop() as SceneTree
		var until := Time.get_ticks_msec() + 2000
		while Time.get_ticks_msec() < until:
			if bool(stop.get("stop", false)):
				return {"ok": false, "json": {}, "raw_text": "", "error": "timeout"}
			await tree.process_frame
		return {"ok": true, "json": {"named": []}, "raw_text": "", "error": ""}


class ShortSession extends TurnSession:
	func _judge_limit_s() -> float:
		return 0.05


class DeafSession extends TurnSession:
	func _judge_hears() -> bool:
		return false
