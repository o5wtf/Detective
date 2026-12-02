class_name TurnSession
extends RefCounted
## Ход целиком, без судьи устных слов. Черновик применяет игра, только когда реплика готова.

const CEILING := 8
const DEADLINE_MS := 45000

var cancelled := false
var instant := false

var _requests := 0
var _ceiling := false
var _model := ""
var _started := 0


func _network_retries() -> int:
	return 2


func play(client: LLMClient, rules: RulesEngine, case_data: Dictionary, state: Dictionary, character_id: String, _action: Dictionary, player_text: String, turn: Dictionary) -> Dictionary:
	_requests = 0
	_ceiling = false
	_model = ""
	_started = Time.get_ticks_msec()
	var language := str(case_data.get("language", "ru"))
	var config := LLMConfig.load_settings()
	_model = config.actor_model
	var base: Array = []
	var outcome := await _actor(client, config, rules, case_data, state, character_id, player_text, turn, base)
	if not outcome.get("ok", false):
		return _finish(outcome)
	var data: Dictionary = outcome.get("data", {})
	var problem := ReplyCheck.hard_problem(data, language)
	if problem != "":
		var format_note: Array = base.duplicate()
		format_note.append(PromptCopy.text("format_retry"))
		outcome = await _actor(client, config, rules, case_data, state, character_id, player_text, turn, format_note)
		if not outcome.get("ok", false):
			return _finish(outcome)
		data = outcome.get("data", {})
		if ReplyCheck.hard_problem(data, language) != "":
			return _finish(_fail("bad_response", UiStrings.NO_ANSWER, true, false))
	var repeated := false
	if ReplyCheck.repeats(str(data.get("reply", "")), _spoken(state, character_id)):
		repeated = true
		var verbatim_note: Array = base.duplicate()
		verbatim_note.append(PromptCopy.text("verbatim_retry"))
		outcome = await _actor(client, config, rules, case_data, state, character_id, player_text, turn, verbatim_note)
		if not outcome.get("ok", false):
			return _finish(outcome)
		data = outcome.get("data", {})
		if ReplyCheck.hard_problem(data, language) != "":
			var verbatim_format: Array = verbatim_note.duplicate()
			verbatim_format.append(PromptCopy.text("format_retry"))
			outcome = await _actor(client, config, rules, case_data, state, character_id, player_text, turn, verbatim_format)
			if not outcome.get("ok", false):
				return _finish(outcome)
			data = outcome.get("data", {})
			if ReplyCheck.hard_problem(data, language) != "":
				return _finish(_fail("bad_response", UiStrings.NO_ANSWER, true, false))
	var card := _card(state, character_id)
	var allowed := ActorPrompt.allowed_emotions(ActorPrompt.step_of(int(card.get("tension", 10))))
	data = ReplyCheck.soften(data, allowed, str(card.get("emotion", "neutral")))
	var built := ActorPrompt.build(case_data, rules, state, character_id, player_text, _lines(turn), base)
	var suspicion := FactFilter.scan(str(data.get("reply", "")), str(data.get("remark", "")), str(built.get("seen", "")))
	var fact_check := false
	var fact_failed := false
	var invented := false
	if not suspicion.is_empty():
		fact_check = true
		var judged := await _judge(client, config, data, suspicion, str(built.get("judge_seen", "")))
		if cancelled:
			return _finish(_fail("cancelled", "", false, false))
		if not judged.get("ok", false):
			fact_failed = true
		elif judged.get("garbage", false):
			fact_failed = true
		elif not (judged.get("facts") as Array).is_empty():
			var facts: PackedStringArray = []
			for item in judged.get("facts"):
				facts.append(str(item))
			var forbid: Array = base.duplicate()
			forbid.append(PromptCopy.format("forbid", [", ".join(facts)]))
			outcome = await _actor(client, config, rules, case_data, state, character_id, player_text, turn, forbid)
			if not outcome.get("ok", false):
				return _finish(outcome)
			data = ReplyCheck.soften(outcome.get("data", {}), allowed, str(card.get("emotion", "neutral")))
			if ReplyCheck.hard_problem(data, language) != "":
				return _finish(_fail("bad_response", UiStrings.NO_ANSWER, true, false))
			var rebuilt := ActorPrompt.build(case_data, rules, state, character_id, player_text, _lines(turn), forbid)
			var still := FactFilter.scan(str(data.get("reply", "")), str(data.get("remark", "")), str(rebuilt.get("seen", "")))
			if not still.is_empty():
				invented = true
			repeated = true
	var ready := _ready(data, repeated, fact_check, fact_failed, invented)
	return _finish(ready)


static func note_memory(state: Dictionary, character_id: String, action: Dictionary, turn: Dictionary) -> void:
	var card := _card(state, character_id)
	if card.is_empty():
		return
	var memory: Dictionary = card.get("memory", {}) if card.get("memory") is Dictionary else {}
	var shown := _strings(memory.get("shown_evidence"))
	for evidence_id in _as_array(action.get("show")):
		_add(shown, str(evidence_id))
	memory["shown_evidence"] = shown
	var retold := _strings(memory.get("retold_statements"))
	for statement_id in _as_array(action.get("retell")):
		_add(retold, str(statement_id))
	memory["retold_statements"] = retold
	var refuted := _as_array(memory.get("refuted_legends"))
	var have := {}
	for row in refuted:
		if row is Dictionary:
			have[str((row as Dictionary).get("layer_id", ""))] = true
	for row in _as_array(turn.get("refuted_legends")):
		if not (row is Dictionary):
			continue
		var layer_id := str((row as Dictionary).get("layer_id", ""))
		if layer_id == "" or have.has(layer_id):
			continue
		refuted.append((row as Dictionary).duplicate(true))
		have[layer_id] = true
	memory["refuted_legends"] = refuted
	card["memory"] = memory
	_put(state, character_id, card)


static func remember(state: Dictionary, character_id: String, speaker: String, text: String) -> void:
	var trimmed := text.strip_edges()
	if trimmed == "":
		return
	var card := _card(state, character_id)
	if card.is_empty():
		return
	var memory: Dictionary = card.get("memory", {}) if card.get("memory") is Dictionary else {}
	var recent := _as_array(memory.get("recent"))
	var waiting := _as_array(memory.get("unsummarized"))
	recent.append({"speaker": speaker, "text": trimmed})
	while recent.size() > 4:
		waiting.append(recent.pop_front())
	while waiting.size() > 36:
		waiting.pop_front()
	memory["recent"] = recent
	memory["unsummarized"] = waiting
	card["memory"] = memory
	_put(state, character_id, card)


static func commit_shown(state: Dictionary, character_id: String, emotion: String) -> void:
	var card := _card(state, character_id)
	if card.is_empty():
		return
	card["shown_step"] = ActorPrompt.step_of(int(card.get("tension", 10)))
	if emotion != "":
		card["emotion"] = emotion
	card["returned"] = false
	_put(state, character_id, card)


func _actor(client: LLMClient, config: LLMConfig, rules: RulesEngine, case_data: Dictionary, state: Dictionary, character_id: String, player_text: String, turn: Dictionary, extra: Array) -> Dictionary:
	var built := ActorPrompt.build(case_data, rules, state, character_id, player_text, _lines(turn), extra)
	var request := {
		"system": built.get("system", ""),
		"user": built.get("user", ""),
		"schema": built.get("schema", {}),
		"model": config.actor_model,
		"model_role": "actor",
		"timeout_s": 10.0,
		"no_transport_retry": true,
		"temperature": 0.9,
		"max_output_tokens": LLMConfig.REPLY_MAX_OUTPUT_TOKENS,
	}
	var result := await _with_network(client, request)
	var error := str(result.get("error", ""))
	if cancelled or error == "cancelled":
		return _fail("cancelled", "", false, false)
	if not result.get("ok", false):
		if error == "bad_response" or error == "truncated":
			return {"ok": true, "data": {}}
		return _fail(error, _notice(error), _can_retry(error), _is_auth(error))
	return {"ok": true, "data": ReplyCheck.read(result)}


func _judge(client: LLMClient, config: LLMConfig, data: Dictionary, suspicion: PackedStringArray, known: String) -> Dictionary:
	var words := ", ".join(suspicion)
	var user := "\n".join(PackedStringArray([
		PromptCopy.text("judge_task"),
		PromptCopy.format("judge_reply", [str(data.get("reply", ""))]),
		PromptCopy.format("judge_words", [words]),
		PromptCopy.format("judge_known", [known]),
	]))
	var request := {
		"system": PromptCopy.text("judge_task"),
		"user": user,
		"schema": {
			"type": "object",
			"properties": {"new_facts": {"type": "array", "items": {"type": "string"}}},
			"required": ["new_facts"],
		},
		"model": config.judge_model,
		"model_role": "fact_check",
		"timeout_s": 10.0,
		"no_transport_retry": true,
		"temperature": 0.0,
		"max_output_tokens": 1024,
	}
	var result := await _with_network(client, request)
	if cancelled:
		return {"ok": false}
	if not result.get("ok", false):
		return {"ok": false}
	var body := ReplyCheck.read(result)
	var facts = body.get("new_facts", null)
	if facts == null or not (facts is Array):
		return {"ok": true, "garbage": true, "facts": []}
	return {"ok": true, "garbage": false, "facts": facts}


func _with_network(client: LLMClient, request: Dictionary) -> Dictionary:
	var used := 0
	while true:
		if cancelled:
			return {"ok": false, "error": "cancelled", "json": {}}
		if _expired():
			return {"ok": false, "error": "timeout", "json": {}}
		var result := await _ask(client, request)
		var error := str(result.get("error", ""))
		if result.get("ok", false) or not _network(error):
			return result
		if used >= _network_retries():
			return result
		await _pause(used)
		used += 1
	return {"ok": false, "error": "bad_response", "json": {}}


func _ask(client: LLMClient, request: Dictionary) -> Dictionary:
	if cancelled:
		return {"ok": false, "error": "cancelled", "json": {}}
	if _requests >= CEILING:
		_ceiling = true
		return {"ok": false, "error": "ceiling", "json": {}}
	_requests += 1
	if client == null:
		return {"ok": false, "error": "offline", "json": {}}
	var result: Dictionary = await client.generate(request)
	var model := str(result.get("model", "")).strip_edges()
	if model != "":
		_model = model
	return result


func _pause(used: int) -> void:
	if instant or cancelled:
		return
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null:
		return
	await tree.create_timer(1.0 if used <= 0 else 3.0).timeout


func _expired() -> bool:
	if instant:
		return false
	return Time.get_ticks_msec() - _started >= DEADLINE_MS


func _ready(data: Dictionary, repeated: bool, fact_check: bool, fact_failed: bool, invented: bool) -> Dictionary:
	var seconds := 0.0 if instant else (Time.get_ticks_msec() - _started) / 1000.0
	return {
		"ok": true,
		"reply": str(data.get("reply", "")),
		"remark": str(data.get("remark", "")),
		"emotion": str(data.get("emotion", "")),
		"notice": "",
		"retry": false,
		"settings": false,
		"error": "",
		"cancelled": false,
		"requests": _requests,
		"retries": maxi(_requests - 1, 0),
		"ceiling": _ceiling,
		"fact_check": fact_check,
		"fact_check_failed": fact_failed,
		"actor_repeat": repeated,
		"invented": invented,
		"model": _model,
		"reply_ready_s": seconds,
	}


func _fail(error: String, notice: String, retry: bool, settings: bool) -> Dictionary:
	return {
		"ok": false,
		"reply": "",
		"remark": "",
		"emotion": "",
		"notice": notice,
		"retry": retry,
		"settings": settings,
		"error": error,
		"cancelled": error == "cancelled",
		"requests": _requests,
		"retries": maxi(_requests - 1, 0),
		"ceiling": _ceiling or error == "ceiling",
		"fact_check": false,
		"fact_check_failed": false,
		"actor_repeat": false,
		"invented": false,
		"model": _model,
	}


func _finish(result: Dictionary) -> Dictionary:
	var row := {
		"t": Time.get_unix_time_from_system(),
		"model": str(result.get("model", _model)),
		"role": "actor",
		"requests": int(result.get("requests", _requests)),
		"retries": int(result.get("retries", 0)),
		"ceiling": result.get("ceiling", false) == true,
		"error": str(result.get("error", "")),
		"fact_check": result.get("fact_check", false) == true,
		"actor_repeat": result.get("actor_repeat", false) == true,
		"invented": result.get("invented", false) == true,
		"fact_check_failed": result.get("fact_check_failed", false) == true,
	}
	if result.get("ok", false):
		row["reply_ready_s"] = float(result.get("reply_ready_s", 0.0))
	TurnLog.write(row)
	return result


func _notice(error: String) -> String:
	if error == "cancelled" or error == "":
		return ""
	if error == "blocked":
		return UiStrings.REPHRASE_TURN
	if _is_auth(error):
		return UiStrings.NEED_KEY_SETTINGS
	if _network(error):
		return UiStrings.NO_SERVICE
	return UiStrings.NO_ANSWER


func _can_retry(error: String) -> bool:
	return error != "blocked" and error != "cancelled" and not _is_auth(error)


func _is_auth(error: String) -> bool:
	return error == "auth"


func _network(error: String) -> bool:
	return error == "offline" or error == "timeout" or error == "rate_limited" or error == "overloaded" or error == "server"


func _spoken(state: Dictionary, character_id: String) -> PackedStringArray:
	var found: PackedStringArray = []
	var seen := {}
	var card := _card(state, character_id)
	for entry in _as_array(card.get("log")):
		if entry is Dictionary and str((entry as Dictionary).get("kind", "")) == "reply":
			_keep(found, seen, str((entry as Dictionary).get("text", "")))
	var memory: Dictionary = card.get("memory", {}) if card.get("memory") is Dictionary else {}
	for key in ["unsummarized", "recent"]:
		for row in _as_array(memory.get(key)):
			if row is Dictionary and str((row as Dictionary).get("speaker", "")) == "character":
				_keep(found, seen, str((row as Dictionary).get("text", "")))
	return found


static func _keep(found: PackedStringArray, seen: Dictionary, text: String) -> void:
	var trimmed := text.strip_edges()
	if trimmed == "" or seen.has(trimmed):
		return
	seen[trimmed] = true
	found.append(trimmed)


static func _lines(turn: Dictionary) -> Array:
	var lines = turn.get("turn_event", [])
	return lines if lines is Array else []


static func _card(state: Dictionary, character_id: String) -> Dictionary:
	var characters: Dictionary = state.get("characters", {}) if state.get("characters") is Dictionary else {}
	var card = characters.get(character_id, {})
	return card if card is Dictionary else {}


static func _put(state: Dictionary, character_id: String, card: Dictionary) -> void:
	var characters: Dictionary = state.get("characters", {}) if state.get("characters") is Dictionary else {}
	characters[character_id] = card
	state["characters"] = characters


static func _strings(value: Variant) -> Array:
	var found: Array = []
	if value is Array:
		for item in value:
			found.append(str(item))
	return found


static func _add(rows: Array, item: String) -> void:
	if item != "" and not rows.has(item):
		rows.append(item)


static func _as_array(value: Variant) -> Array:
	return (value as Array).duplicate() if value is Array else []
