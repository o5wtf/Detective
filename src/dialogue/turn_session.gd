class_name TurnSession
extends RefCounted
## Ход целиком. Судья устных слов идёт рядом с актёром; черновик игра применяет, когда реплика готова.

const CEILING := 8
const DEADLINE_MS := 45000

var cancelled := false
var instant := false
var published := false
var on_reply: Callable = Callable()
var on_transcript: Callable = Callable()
var judge_client: LLMClient = null
var prepare: Callable = Callable()
var draft: Dictionary = {}
var turn: Dictionary = {}
var action: Dictionary = {}
var wav := PackedByteArray()
var wav_seconds := 0.0

var prompt_step := ""

var _requests := 0
var _ceiling := false
var _model := ""
var _started := 0
var _ready_at := -1
var _stop := {"stop": false, "user": false}
var _pressure := {}
var _journal := {}
var _case := {}
var _line := ""
var _rules: RulesEngine
var _character_id := ""
var _pristine: Dictionary = {}
var _base_action: Dictionary = {}
var _base_turn: Dictionary = {}
var _held: Dictionary = {}
var _reply_ready := false
var _use_audio := false
var _judge_called := false
var _judge_running := false
var _judge_failed := false
var _judge_error := ""
var _judge_named := 0
var _judge_start_ms := 0
var _judge_reply_ms := -1
var _judge_t0 := 0
var _judge_t1 := -1
var _judge_token := 0
var _judge_drop := {"drop": false, "stop": false}
var _judge_labels: Dictionary = {}
var _judge_request: Dictionary = {}
var _slow_judge := false
var _restart := false
var _repeat_reason := ""
var _actor_client: LLMClient
var _voice := false
var _hearing_open := false
var _unheard := false
var _said := ""
var _transcript := ""
var _line_sent := false
var _actor_heard := ""
var _actor_heard_closed := false
var _judge_heard := ""
var _judge_heard_closed := false
var _hearing_hint := ""
var _speech_end := 0.0
var _actor_first_ms := -1
var _actor_reply_ms := -1
var _models: Array = []


func _network_retries() -> int:
	return 2


func halt() -> void:
	cancelled = true
	_stop["stop"] = true
	_stop["user"] = true


func play(client: LLMClient, rules: RulesEngine, case_data: Dictionary, state: Dictionary, character_id: String, played_action: Dictionary, player_text: String, played_turn: Dictionary) -> Dictionary:
	_requests = 0
	_ceiling = false
	_model = ""
	_started = Time.get_ticks_msec()
	_speech_end = Time.get_unix_time_from_system()
	_actor_first_ms = -1
	_actor_reply_ms = -1
	_models = []
	_ready_at = -1
	published = false
	_stop = {"stop": false, "user": false}
	_journal = {}
	_case = case_data
	_line = player_text
	_rules = rules
	_character_id = character_id
	_actor_client = client
	_pristine = state.duplicate(true)
	_base_action = played_action.duplicate(true)
	_base_turn = played_turn.duplicate(true)
	draft = state
	turn = played_turn
	action = played_action.duplicate(true)
	_held = {}
	_reply_ready = false
	_use_audio = false
	_judge_called = false
	_judge_running = false
	_judge_failed = false
	_judge_error = ""
	_judge_named = 0
	_judge_start_ms = 0
	_judge_reply_ms = -1
	_judge_t0 = 0
	_judge_t1 = -1
	_judge_token += 1
	_judge_drop = {"drop": false, "stop": false}
	_judge_labels = {}
	_judge_request = {}
	_slow_judge = false
	_restart = false
	_repeat_reason = ""
	_voice = not wav.is_empty()
	_hearing_open = _voice
	_unheard = false
	_said = player_text
	_transcript = ""
	_line_sent = false
	_actor_heard = ""
	_actor_heard_closed = false
	_judge_heard = ""
	_judge_heard_closed = false
	_hearing_hint = ""
	if _voice:
		_hearing_hint = SttHint.build(_case, _pristine, character_id, _hint_line(_pristine, character_id))
	var config := LLMConfig.load_settings()
	_model = config.actor_model
	_open_phase()
	var audio := _voice
	if player_text.strip_edges() != "" or audio:
		var candidates: Array = rules.candidates(state, character_id)
		if not candidates.is_empty():
			if audio and not _judge_hears():
				_slow_judge = true
			else:
				_kick_judge(player_text, candidates, config, audio)
	var outcome: Dictionary = {}
	for _pass in 2:
		if _unheard:
			return _finish(_fail("unheard", UiStrings.MIC_MISSED, false, false))
		if _restart:
			# Судья успел снять ложь до запроса актёра: первый запрос уходит текстом.
			_prepare_retry()
			audio = false
		_use_audio = audio and _repeat_reason == "" and _hearing_open
		if _judge_failed and not _restart:
			return _finish(_fail("judge", UiStrings.NO_ANSWER, true, false))
		outcome = await _drive(client, config, rules, case_data, character_id, _said)
		if _unheard or str(outcome.get("error", "")) == "unheard":
			return _finish(_fail("unheard", UiStrings.MIC_MISSED, false, false))
		if cancelled or (bool(outcome.get("cancelled", false)) and not _restart):
			return _finish(outcome if str(outcome.get("error", "")) != "" else _fail("cancelled", "", false, false))
		if _slow_judge and not _judge_called and outcome.get("ok", false) and not _restart:
			var heard := _polish(str((outcome.get("data", {}) as Dictionary).get("heard", "")))
			var candidates_now: Array = rules.candidates(_pristine, character_id)
			_hearing_open = false
			_slow_judge = false
			_kick_judge(heard if heard != "" else _said, candidates_now, config, false)
		if _judge_running:
			await _wait_judge()
		if _unheard or str(outcome.get("error", "")) == "unheard":
			return _finish(_fail("unheard", UiStrings.MIC_MISSED, false, false))
		if _judge_failed and not _restart:
			return _finish(_fail("judge", UiStrings.NO_ANSWER, true, false))
		_try_publish()
		if _restart:
			_prepare_retry()
			audio = false
			continue
		if not outcome.get("ok", false):
			return _finish(outcome)
		var data: Dictionary = outcome.get("data", {})
		var card := _card(draft, character_id)
		var allowed := ActorPrompt.allowed_emotions(prompt_step if prompt_step != "" else ActorPrompt.step_of(int(card.get("tension", 10))))
		data = ReplyCheck.soften(data, allowed, str(card.get("emotion", "neutral")))
		var verbatim: bool = bool(outcome.get("repeated", false))
		if verbatim and _repeat_reason == "":
			_repeat_reason = "verbatim"
		var already_shown := bool(outcome.get("shown", false)) or published
		if not already_shown and ReplyCheck.remark_repeats(str(data.get("remark", "")), ActorPrompt.recent_remarks(draft, character_id)):
			data["remark"] = ""
		return _accept(rules, draft, character_id, data, verbatim or _repeat_reason.begins_with("judge_"), bool(outcome.get("tail_lost", false)))
	return _finish(_fail("bad_response", UiStrings.NO_ANSWER, true, false))


func _prepare_retry() -> void:
	_restart = false
	_held = {}
	_reply_ready = false
	published = false
	_hearing_open = false
	_stop = {"stop": false, "user": false}
	if _transcript != "":
		_said = _transcript
	_open_phase()


func _open_phase() -> void:
	_pressure = Tension.opening(_rules, _case, draft, _character_id, action, turn)
	prompt_step = str(_pressure.get("prompt_step", ""))


func _judge_limit_s() -> float:
	return Judge.limit_s(wav_seconds)


func _judge_hears() -> bool:
	return ModelCatalog.supports(LLMConfig.load_settings().judge_model, "audio_in")


func _kick_judge(player_text: String, candidates: Array, config: LLMConfig, with_audio: bool) -> void:
	if candidates.is_empty() or _judge_called:
		return
	var hears := with_audio and _judge_hears()
	var limit := _judge_limit_s()
	var hint := _hearing_hint if hears else ""
	var language := str(_case.get("language", "ru"))
	_judge_request = Judge.request(candidates, player_text, config.judge_model, wav if hears else PackedByteArray(), hears, limit, hint, language)
	_judge_labels = _judge_request.get("labels", {})
	_judge_request.erase("labels")
	_judge_drop = {"drop": false, "stop": false}
	_judge_request["stop"] = _judge_drop
	_judge_called = true
	_judge_running = true
	_judge_failed = false
	_judge_t0 = Time.get_ticks_msec()
	_judge_start_ms = 0 if instant else Time.get_ticks_msec() - _started
	_arm_limit()
	_judge_body()


func _arm_limit() -> void:
	if instant:
		return
	var token := _judge_token
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null:
		return
	await tree.create_timer(_judge_limit_s()).timeout
	if token != _judge_token or not _judge_running:
		return
	_abort_judge("timeout")


func _judge_body() -> void:
	var client: LLMClient = judge_client if judge_client != null else _actor_client
	var result := await _with_network(client, _judge_request, _judge_drop, false)
	if bool(_judge_drop.get("drop", false)) or cancelled:
		_judge_running = false
		return
	var parsed := Judge.read(result, _judge_labels)
	if not parsed.get("ok", false):
		var error := str(result.get("error", ""))
		if error == "ceiling" or error == "cancelled" or _network(error) or error == "blocked" or _is_auth(error):
			_abort_judge(error if error != "" else "bad_response")
			return
		if bool(_judge_drop.get("drop", false)):
			_judge_running = false
			return
		result = await _ask(client, _judge_request, false)
		if bool(_judge_drop.get("drop", false)) or cancelled:
			_judge_running = false
			return
		parsed = Judge.read(result, _judge_labels)
		if not parsed.get("ok", false):
			_abort_judge("garbage")
			return
	if bool(_judge_drop.get("drop", false)):
		_judge_running = false
		return
	_apply_verdict(parsed)


func _apply_verdict(parsed: Dictionary) -> void:
	_judge_t1 = Time.get_ticks_msec()
	_judge_reply_ms = 0 if instant else Time.get_ticks_msec() - _started
	var named: Array = parsed.get("named", [])
	_judge_named = named.size()
	_note_judge_heard(str(parsed.get("heard", "")))
	if _unheard:
		_judge_running = false
		return
	var oral := Judge.action_of(named)
	var credited: bool = not (oral.get("oral_evidence") as Array).is_empty() or not (oral.get("oral_statements") as Array).is_empty()
	if credited:
		var produced := _credit(oral)
		var reason := _repeat_reason_for(produced.get("turn", {}))
		draft = produced.get("draft", draft)
		turn = produced.get("turn", turn)
		action = produced.get("action", action)
		if reason != "":
			_repeat_reason = reason
			_restart = true
			_stop["stop"] = true
			_held = {}
			_reply_ready = false
			_judge_running = false
			return
		var kept := prompt_step
		_open_phase()
		_pressure["prompt_step"] = kept
		prompt_step = kept
	_judge_running = false
	_try_publish()


func _credit(oral: Dictionary) -> Dictionary:
	if prepare.is_valid():
		var produced: Variant = prepare.call(oral)
		if produced is Dictionary:
			return produced
	var merged := _base_action.duplicate(true)
	_merge_ids(merged, "oral_evidence", oral.get("oral_evidence"))
	_merge_ids(merged, "oral_statements", oral.get("oral_statements"))
	var next := _rules.apply(_pristine.duplicate(true), _character_id, merged)
	var next_state: Dictionary = next.get("state", {})
	note_memory(next_state, _character_id, merged, next, _rules)
	return {"draft": next_state, "turn": next, "action": merged}


func _repeat_reason_for(next_turn: Dictionary) -> String:
	var had := {}
	for layer_id in _as_array(_base_turn.get("removed_active")):
		had[str(layer_id)] = true
	for layer_id in _as_array(next_turn.get("removed_active")):
		if not had.has(str(layer_id)):
			return "judge_layer"
	if not _as_array(next_turn.get("demand_show")).is_empty():
		return "judge_show"
	return ""


func _abort_judge(error: String) -> void:
	if _judge_failed:
		return
	_judge_failed = true
	_judge_error = error
	_judge_running = false
	_judge_drop["drop"] = true
	_judge_drop["stop"] = true
	_stop["stop"] = true
	_held = {}
	_reply_ready = false
	if _judge_t1 < 0:
		_judge_t1 = Time.get_ticks_msec()
	if _judge_reply_ms < 0:
		_judge_reply_ms = 0 if instant else Time.get_ticks_msec() - _started


func _wait_judge() -> void:
	var tree := Engine.get_main_loop() as SceneTree
	var limit_ms := int(round(_judge_limit_s() * 1000.0))
	while _judge_running and not cancelled and not _judge_failed:
		if not instant and Time.get_ticks_msec() - _judge_t0 >= limit_ms:
			_abort_judge("timeout")
			return
		if tree == null:
			return
		await tree.process_frame


func _try_publish() -> void:
	if _unheard or published or not _reply_ready or _judge_running or _slow_judge or _restart or _judge_failed or cancelled:
		return
	if _held.is_empty():
		return
	_reveal(_held)


func _drive(client: LLMClient, config: LLMConfig, rules: RulesEngine, case_data: Dictionary, character_id: String, player_text: String) -> Dictionary:
	var language := str(case_data.get("language", "ru"))
	var base: Array = []
	var outcome := await _actor(client, config, rules, case_data, draft, character_id, player_text, turn, base)
	if _unheard:
		return {"ok": false, "error": "unheard", "data": {}}
	if _restart or _judge_failed or cancelled or str(outcome.get("error", "")) == "restart":
		return outcome
	if bool(outcome.get("shown", false)) or published:
		# Реплика уже на экране: повтор дословности смотрел бы на неё же.
		return {
			"ok": true,
			"data": outcome.get("data", {}),
			"shown": true,
			"tail_lost": bool(outcome.get("tail_lost", false)),
			"repeated": false,
		}
	if not outcome.get("ok", false):
		return outcome
	var data: Dictionary = outcome.get("data", {})
	if ReplyCheck.hard_problem(data, language) != "":
		var format_note: Array = base.duplicate()
		format_note.append(PromptCopy.text("format_retry"))
		outcome = await _actor(client, config, rules, case_data, draft, character_id, player_text, turn, format_note)
		if _unheard:
			return {"ok": false, "error": "unheard", "data": {}}
		if _restart or _judge_failed or cancelled or str(outcome.get("error", "")) == "restart":
			return outcome
		if not outcome.get("ok", false):
			return outcome
		data = outcome.get("data", {})
		if ReplyCheck.hard_problem(data, language) != "":
			return _fail("bad_response", UiStrings.NO_ANSWER, true, false)
	var repeated := false
	if ReplyCheck.repeats(str(data.get("reply", "")), _spoken(draft, character_id)):
		repeated = true
		var verbatim_note: Array = base.duplicate()
		verbatim_note.append(PromptCopy.text("verbatim_retry"))
		outcome = await _actor(client, config, rules, case_data, draft, character_id, player_text, turn, verbatim_note)
		if _unheard:
			return {"ok": false, "error": "unheard", "data": {}}
		if _restart or _judge_failed or cancelled or str(outcome.get("error", "")) == "restart":
			return outcome
		if not outcome.get("ok", false):
			return outcome
		data = outcome.get("data", {})
		if ReplyCheck.hard_problem(data, language) != "":
			var verbatim_format: Array = verbatim_note.duplicate()
			verbatim_format.append(PromptCopy.text("format_retry"))
			outcome = await _actor(client, config, rules, case_data, draft, character_id, player_text, turn, verbatim_format)
			if _unheard:
				return {"ok": false, "error": "unheard", "data": {}}
			if _restart or _judge_failed or cancelled or str(outcome.get("error", "")) == "restart":
				return outcome
			if not outcome.get("ok", false):
				return outcome
			data = outcome.get("data", {})
			if ReplyCheck.hard_problem(data, language) != "":
				return _fail("bad_response", UiStrings.NO_ANSWER, true, false)
	return {
		"ok": true,
		"data": data,
		"shown": bool(outcome.get("shown", false)) or published,
		"tail_lost": bool(outcome.get("tail_lost", false)),
		"repeated": repeated,
	}


static func note_memory(state: Dictionary, character_id: String, action: Dictionary, turn: Dictionary, rules: RulesEngine = null) -> void:
	var card := _card(state, character_id)
	if card.is_empty():
		return
	var memory: Dictionary = card.get("memory", {}) if card.get("memory") is Dictionary else {}
	var shown := _strings(memory.get("shown_evidence"))
	for evidence_id in _as_array(action.get("show")):
		_add(shown, str(evidence_id))
	var demand := {}
	for evidence_id in _as_array(turn.get("demand_show")):
		demand[str(evidence_id)] = true
	for evidence_id in _as_array(action.get("oral_evidence")):
		if not demand.has(str(evidence_id)):
			_add(shown, str(evidence_id))
	var retold := _strings(memory.get("retold_statements"))
	for statement_id in _as_array(action.get("retell")):
		_add(retold, str(statement_id))
	for statement_id in _as_array(action.get("oral_statements")):
		_add(retold, str(statement_id))
	var conflicts := _strings(memory.get("presented_conflicts"))
	for conflict_id in _as_array(action.get("inconsistency")):
		var id := str(conflict_id)
		_add(conflicts, id)
		if rules == null:
			continue
		for row in rules.conflicts():
			if not (row is Dictionary) or str((row as Dictionary).get("id", "")) != id:
				continue
			for side in [str((row as Dictionary).get("a", "")), str((row as Dictionary).get("b", ""))]:
				if rules.side_kind(side) == "evidence":
					_add(shown, side)
				elif rules.side_kind(side) == "statement":
					_add(retold, side)
	memory["shown_evidence"] = shown
	memory["retold_statements"] = retold
	memory["presented_conflicts"] = conflicts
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


static func remember(state: Dictionary, character_id: String, speaker: String, text: String, raw: String = "") -> void:
	var trimmed := text.strip_edges()
	if trimmed == "":
		return
	var card := _card(state, character_id)
	if card.is_empty():
		return
	var memory: Dictionary = card.get("memory", {}) if card.get("memory") is Dictionary else {}
	var recent := _as_array(memory.get("recent"))
	var waiting := _as_array(memory.get("unsummarized"))
	var row := {"speaker": speaker, "text": trimmed}
	if raw.strip_edges() != "":
		row["raw"] = raw.strip_edges()
	recent.append(row)
	while recent.size() > MemoryFold.RECENT_LIMIT:
		waiting.append(recent.pop_front())
	while waiting.size() > MemoryFold.DROP_AT:
		waiting.pop_front()
	memory["recent"] = recent
	memory["unsummarized"] = waiting
	card["memory"] = memory
	_put(state, character_id, card)


static func commit_shown(state: Dictionary, character_id: String, emotion: String, shown_step: String = "") -> void:
	var card := _card(state, character_id)
	if card.is_empty():
		return
	if shown_step != "":
		card["shown_step"] = shown_step
	if emotion != "":
		card["emotion"] = emotion
	card["returned"] = false
	_put(state, character_id, card)


func _actor(client: LLMClient, config: LLMConfig, rules: RulesEngine, case_data: Dictionary, state: Dictionary, character_id: String, player_text: String, turn: Dictionary, extra: Array) -> Dictionary:
	var hint := _hearing_hint if _use_audio else ""
	var built := ActorPrompt.build(case_data, rules, state, character_id, player_text, _lines(turn), extra, hint)
	var language := str(case_data.get("language", "ru"))
	var card := _card(state, character_id)
	var allowed := ActorPrompt.allowed_emotions(prompt_step if prompt_step != "" else ActorPrompt.step_of(int(card.get("tension", 10))))
	var previous := str(card.get("emotion", "neutral"))
	var spoken := _spoken(state, character_id)
	var gestures := ActorPrompt.recent_remarks(state, character_id)
	_actor_first_ms = -1
	_actor_reply_ms = -1
	var reader := ReplyStream.new()
	var box := {"shown": false}
	var streaming := _streams(client)
	var deepseek := config.provider == "deepseek"
	var request := {
		"system": built.get("system", ""),
		"user": built.get("user", ""),
		"messages": built.get("messages", []),
		"schema": _schema_for(built.get("schema", {})),
		"model": config.actor_model,
		"model_role": "actor",
		"timeout_s": 10.0,
		"no_transport_retry": true,
		"temperature": 1.0 if deepseek else 0.9,
		"max_output_tokens": 600 if deepseek else LLMConfig.REPLY_MAX_OUTPUT_TOKENS,
	}
	if _use_audio and not wav.is_empty():
		request["wav"] = wav
		var heard_language := str(case_data.get("language", "ru"))
		request["system"] = "%s\n\n%s" % [str(request.get("system", "")), GameLanguage.text_in(heard_language, "heard_prompt")]
	if _unheard:
		return {"ok": false, "error": "unheard", "data": {}}
	if streaming:
		_stop = {"stop": false, "user": false}
		request["stream"] = true
		request["stop"] = _stop
		request["on_reset"] = func() -> void:
			reader.reset()
			_actor_heard_closed = false
		request["on_delta"] = func(piece: String) -> void:
			_note_actor_byte()
			reader.push_text(piece)
			if reader.closed("reply"):
				_note_reply_closed()
			_take_stream_heard(reader)
			if _unheard or _restart or box["shown"] or bool(_stop.get("stop", false)):
				return
			if not reader.closed("reply"):
				return
			var partial := ReplyCheck.soften(reader.fields(), allowed, previous)
			if ReplyCheck.hard_problem(partial, language) != "":
				_stop["stop"] = true
				return
			if ReplyCheck.repeats(str(partial.get("reply", "")), spoken):
				_stop["stop"] = true
				return
			if reader.closed("remark") and ReplyCheck.remark_repeats(str(partial.get("remark", "")), gestures):
				partial["remark"] = ""
			_hold_or_show(partial, box)
	var result := await _with_network(client, request)
	if cancelled or bool(_stop.get("user", false)):
		return _fail("cancelled", "", false, false)
	if _use_audio and not _actor_heard_closed and reader.closed("heard"):
		_remember_actor_heard(str(reader.fields().get("heard", "")))
	if _unheard:
		return {"ok": false, "error": "unheard", "data": {}}
	if _restart:
		return {"ok": false, "error": "restart", "data": {}}
	if reader.closed("reply"):
		_note_reply_closed()
		var data := ReplyCheck.soften(reader.fields(), allowed, previous)
		var lost := not reader.complete() or reader.broken()
		if box["shown"] or published:
			if ReplyCheck.remark_repeats(str(data.get("remark", "")), gestures):
				data["remark"] = ""
			data["_raw"] = reader.model_text()
			return {"ok": true, "data": data, "shown": true, "tail_lost": lost}
		if str(result.get("error", "")) == "blocked":
			return _fail("blocked", _notice("blocked"), false, false)
		if str(result.get("error", "")) == "content_filter":
			return _content_fallback(previous)
		data["_raw"] = reader.model_text()
		return {"ok": true, "data": data, "shown": false, "tail_lost": lost}
	var error := str(result.get("error", ""))
	if not result.get("ok", false):
		if error == "content_filter":
			return _content_fallback(previous)
		if error == "bad_response" or error == "truncated":
			return {"ok": true, "data": {}}
		return _fail(error, _notice(error), _can_retry(error), _is_auth(error))
	if _use_audio and not _actor_heard_closed:
		_remember_actor_heard(str(ReplyCheck.read(result).get("heard", "")))
	if _unheard:
		return {"ok": false, "error": "unheard", "data": {}}
	if _restart:
		return {"ok": false, "error": "restart", "data": {}}
	var whole := ReplyCheck.read(result)
	if str(whole.get("reply", "")).strip_edges() != "":
		_note_reply_closed()
	whole["_raw"] = str(result.get("raw_text", ""))
	return {"ok": true, "data": whole, "tail_lost": bool(result.get("tail_lost", false))}


func _streams(client: LLMClient) -> bool:
	return SettingsStore.actor_streams() and client != null and client.has_method("generate_stream")


func _reveal(partial: Dictionary) -> void:
	published = true
	partial["strength"] = str(_pressure.get("strength", ""))
	_stamp(partial)
	if on_reply.is_valid():
		on_reply.call(partial)


func _mark_ready() -> void:
	if _ready_at < 0:
		_ready_at = Time.get_ticks_msec()


func _seconds() -> float:
	if instant:
		return 0.0
	_mark_ready()
	return (_ready_at - _started) / 1000.0


func _schema_for(schema: Variant) -> Dictionary:
	var copy: Dictionary = (schema as Dictionary).duplicate(true) if schema is Dictionary else {}
	if not _use_audio or wav.is_empty():
		return copy
	var properties: Dictionary = copy.get("properties", {}) if copy.get("properties") is Dictionary else {}
	properties["heard"] = {"type": "string"}
	copy["properties"] = properties
	var required: Array = _as_array(copy.get("required"))
	required.insert(0, "heard")
	copy["required"] = required
	var order: Array = _as_array(copy.get("propertyOrdering"))
	order.insert(0, "heard")
	copy["propertyOrdering"] = order
	return copy


func _hold_or_show(partial: Dictionary, box: Dictionary) -> void:
	if _unheard or _restart or _judge_failed or cancelled:
		_stop["stop"] = true
		return
	_held = partial.duplicate(true)
	_reply_ready = true
	if _use_audio and not _actor_heard_closed:
		return
	if _judge_running or _slow_judge:
		return
	box["shown"] = true
	_reveal(partial)


func _with_network(client: LLMClient, request: Dictionary, drop: Dictionary = {}, remember_model: bool = true) -> Dictionary:
	var used := 0
	while true:
		if cancelled or bool(drop.get("drop", false)):
			return {"ok": false, "error": "cancelled", "json": {}}
		if _expired():
			return {"ok": false, "error": "timeout", "json": {}}
		var result := await _ask(client, request, remember_model)
		var error := str(result.get("error", ""))
		if result.get("ok", false) or not _network(error):
			return result
		if used >= _network_retries():
			return result
		await _pause(used)
		used += 1
	return {"ok": false, "error": "bad_response", "json": {}}


func _ask(client: LLMClient, request: Dictionary, remember_model: bool = true) -> Dictionary:
	if cancelled:
		return {"ok": false, "error": "cancelled", "json": {}}
	if _requests >= CEILING:
		_ceiling = true
		return {"ok": false, "error": "ceiling", "json": {}}
	_requests += 1
	if client == null:
		return {"ok": false, "error": "offline", "json": {}}
	var result: Dictionary
	if bool(request.get("stream", false)) and client.has_method("generate_stream"):
		result = await client.generate_stream(request)
	else:
		result = await client.generate(request)
	var model := str(result.get("model", "")).strip_edges()
	if remember_model and model != "":
		_model = model
	_remember_model(request, result)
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


func _accept(rules: RulesEngine, state: Dictionary, character_id: String, data: Dictionary, repeated: bool, tail_lost: bool) -> Dictionary:
	var body: Dictionary = data if data is Dictionary else {}
	var labels := ActorPrompt.label_map(rules, state, character_id)
	_journal = Tension.closing(_case, state, character_id, body, _line, _pressure, labels, rules.unremovable_layer_ids(character_id))
	var ready := _ready(body, repeated, tail_lost)
	ready["prompt_step"] = prompt_step
	ready["voiced"] = _mark_list(body.get("voiced"))
	ready["gives_evidence"] = _mark_list(body.get("gives_evidence"))
	if tail_lost:
		ready["rejected_marks"] = []
	else:
		var preview := ActorMarks.apply(rules, state.duplicate(true), character_id, body)
		ready["rejected_marks"] = preview.get("rejected", [])
	return _finish(ready)


func _ready(data: Dictionary, repeated: bool, tail_lost: bool = false) -> Dictionary:
	return _stamp(_judge_fields({
		"ok": true,
		"reply": str(data.get("reply", "")),
		"remark": ReplyCheck.shown_remark(str(data.get("remark", ""))),
		"emotion": str(data.get("emotion", "")),
		"raw": str(data.get("_raw", "")),
		"strength": str(_pressure.get("strength", "")),
		"notice": "",
		"retry": false,
		"settings": false,
		"error": "",
		"cancelled": false,
		"requests": _requests,
		"retries": maxi(_requests - 1, 0),
		"ceiling": _ceiling,
		"actor_repeat": repeated,
		"model": _model,
		"reply_ready_s": _seconds(),
		"tail_lost": tail_lost,
		"shown": published,
	}))


func _stamp(row: Dictionary) -> Dictionary:
	if not _voice:
		return row
	row["voice"] = true
	row["transcript"] = _transcript
	row["player_line"] = UiStrings.mic_line(_transcript)
	return row


func _take_stream_heard(reader: ReplyStream) -> void:
	if not _use_audio or _actor_heard_closed or not reader.closed("heard"):
		return
	_remember_actor_heard(str(reader.fields().get("heard", "")))


func _remember_actor_heard(raw: String) -> void:
	if not _hearing_open or _actor_heard_closed:
		return
	_actor_heard_closed = true
	_actor_heard = _polish(raw)
	_reconcile_hearing()


func _note_judge_heard(raw: String) -> void:
	_judge_heard_closed = true
	_judge_heard = _polish(raw)
	if _hearing_open:
		_reconcile_hearing()


func _reconcile_hearing() -> void:
	if not _hearing_open or _unheard:
		return
	var judge_audio := _judge_called and not _slow_judge
	if judge_audio:
		if not _judge_heard_closed:
			return
		if SpeechJunk.is_junk(_judge_heard):
			_drop_unheard()
			return
		_offer_line(_judge_heard)
		if _actor_heard_closed and SpeechJunk.is_junk(_actor_heard):
			_restart_for_heard()
		else:
			_try_publish()
		return
	if not _actor_heard_closed:
		return
	if SpeechJunk.is_junk(_actor_heard):
		_drop_unheard()
		return
	_offer_line(_actor_heard)
	_try_publish()


func _polish(raw: String) -> String:
	return SttNameCorrect.correct(raw.strip_edges(), _case, _pristine)


func _hint_line(state: Dictionary, character_id: String) -> String:
	var lines := ActorPrompt.own_lines(state, character_id, 1)
	if lines.is_empty():
		return ""
	return str(lines[lines.size() - 1])


func _offer_line(words: String) -> void:
	var clean := words.strip_edges()
	if clean == "" or _line_sent or SpeechJunk.is_junk(clean):
		return
	_line_sent = true
	_transcript = clean
	if on_transcript.is_valid():
		on_transcript.call(clean)


func _restart_for_heard() -> void:
	if _repeat_reason == "":
		_repeat_reason = "heard"
	_restart = true
	_stop["stop"] = true
	_held = {}
	_reply_ready = false
	_hearing_open = false


func _drop_unheard() -> void:
	if _unheard:
		return
	_unheard = true
	_hearing_open = false
	_restart = false
	_held = {}
	_reply_ready = false
	_stop["stop"] = true
	if _judge_running and not _judge_failed:
		_judge_drop["drop"] = true
		_judge_drop["stop"] = true
		_judge_running = false


func _judge_fields(row: Dictionary) -> Dictionary:
	if not _judge_called:
		return row
	row["judge"] = true
	row["judge_start_ms"] = _judge_start_ms
	if _judge_reply_ms >= 0:
		row["judge_reply_ms"] = _judge_reply_ms
	row["judge_wait_s"] = _judge_wait_s()
	row["judge_error"] = _judge_error
	row["judge_named"] = _judge_named
	if _repeat_reason != "":
		row["repeat_reason"] = _repeat_reason
	return row


func _judge_wait_s() -> float:
	if instant:
		return 0.0
	var finish := _judge_t1 if _judge_t1 >= 0 else Time.get_ticks_msec()
	return maxf(finish - _judge_t0, 0) / 1000.0


func _content_fallback(previous: String) -> Dictionary:
	var emotion := previous.strip_edges()
	if emotion == "":
		emotion = "neutral"
	return {
		"ok": true,
		"data": {
			"tactic": "question",
			"impact": 0,
			"emotion": emotion,
			"nuance": "",
			"sound": "",
			"reply": "Я не стану об этом говорить.",
			"remark": "",
		},
		"shown": false,
		"tail_lost": false,
	}


func _fail(error: String, notice: String, retry: bool, settings: bool) -> Dictionary:
	return _judge_fields({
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
		"actor_repeat": _repeat_reason.begins_with("judge_"),
		"model": _model,
	})


func _finish(result: Dictionary) -> Dictionary:
	var row := {
		"t": Time.get_unix_time_from_system(),
		"model": str(result.get("model", _model)),
		"role": "actor",
		"requests": int(result.get("requests", _requests)),
		"retries": int(result.get("retries", 0)),
		"ceiling": result.get("ceiling", false) == true,
		"error": str(result.get("error", "")),
		"actor_repeat": result.get("actor_repeat", false) == true,
	}
	if result.get("ok", false):
		row["reply_ready_s"] = float(result.get("reply_ready_s", 0.0))
	for key in ["judge", "judge_start_ms", "judge_reply_ms", "judge_wait_s", "judge_error", "judge_named", "repeat_reason"]:
		if result.has(key):
			row[key] = result[key]
	if result.has("rejected_marks"):
		row["rejected_marks"] = result.get("rejected_marks")
	for key in ["character", "tension_before", "tension_after", "step_before", "step_after", "shield_before", "shield_after", "tactic", "impact", "code_hit", "mark_hit", "repeat", "cap", "decay", "strength"]:
		if _journal.has(key):
			row[key] = _journal[key]
	if result.get("ok", false):
		row["emotion"] = str(result.get("emotion", ""))
	row["speech_end"] = _speech_end
	row["input"] = _input_kind()
	if _voice:
		row["audio_s"] = snappedf(wav_seconds, 0.01)
	if _actor_first_ms >= 0:
		row["actor_first_byte_ms"] = _actor_first_ms
	if _actor_reply_ms >= 0:
		row["actor_reply_ms"] = _actor_reply_ms
	row["transcript_mismatch"] = _transcripts_differ()
	if not _models.is_empty():
		row["models"] = _models
		for entry in _models:
			if entry is Dictionary and str((entry as Dictionary).get("role", "")) == "actor":
				for key in ["prompt_cache_hit_tokens", "prompt_cache_miss_tokens"]:
					if (entry as Dictionary).has(key):
						row[key] = (entry as Dictionary)[key]
	TurnLog.write(row)
	return result


func _note_actor_byte() -> void:
	if _actor_first_ms >= 0:
		return
	_actor_first_ms = 0 if instant else maxi(Time.get_ticks_msec() - _started, 0)


func _note_reply_closed() -> void:
	_note_actor_byte()
	if _actor_reply_ms >= 0:
		return
	_actor_reply_ms = 0 if instant else maxi(Time.get_ticks_msec() - _started, 0)


func _remember_model(request: Dictionary, result: Dictionary) -> void:
	var role := str(request.get("model_role", "")).strip_edges()
	var model := str(result.get("model", "")).strip_edges()
	if model == "":
		model = str(request.get("model", "")).strip_edges()
	if role == "" or model == "":
		return
	var entry := {"role": role, "model": model}
	var usage: Dictionary = result.get("usage", {}) if result.get("usage") is Dictionary else {}
	for key in ["prompt_cache_hit_tokens", "prompt_cache_miss_tokens"]:
		if usage.has(key):
			entry[key] = int(usage[key])
	_models.append(entry)


func _input_kind() -> String:
	if not _voice:
		return "text"
	if wav_seconds > TurnLog.LONG_S:
		return "long"
	return "voice"


func _transcripts_differ() -> bool:
	if not _actor_heard_closed or not _judge_heard_closed:
		return false
	var left := _flat_heard(_actor_heard)
	var right := _flat_heard(_judge_heard)
	if left == "" or right == "":
		return false
	return left != right


func _flat_heard(text: String) -> String:
	return " ".join(text.strip_edges().to_lower().split(" ", false))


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


static func _mark_list(value: Variant) -> Array:
	var found: Array = []
	if value is Array:
		for item in value:
			found.append(str(item))
	return found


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


static func _merge_ids(action: Dictionary, key: String, extra: Variant) -> void:
	var rows: Array = _as_array(action.get(key))
	for item in _as_array(extra):
		var id := str(item)
		if id != "" and not rows.has(id):
			rows.append(id)
	if not rows.is_empty():
		action[key] = rows


static func _add(rows: Array, item: String) -> void:
	if item != "" and not rows.has(item):
		rows.append(item)


static func _as_array(value: Variant) -> Array:
	return (value as Array).duplicate() if value is Array else []
