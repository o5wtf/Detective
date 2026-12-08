class_name DeepSeekClient
extends LLMClient
## OpenAI-совместимый chat/completions. Транспорт подменяется в тестах. Ключ в логи не попадает.
## thinking выключен в каждом запросе. Префикс-дописывание (beta) не используется.

const BASE_URL := "https://api.deepseek.com/chat/completions"
const ATTEMPT_TIMEOUT_S := 10.0
const TURN_DEADLINE_S := 45.0
const MIN_ATTEMPT_S := 3.0
const EMPTY_RETRIES := 1
const FILTER_RETRIES := 1
const LENGTH_RETRIES := 1
const TRANSIENT_RETRIES := 2

var api_key: String = ""
var dialogue_model: String = LLMConfig.DEFAULT_DIALOGUE_MODEL
var timeout_s: float = 45.0
var ping_timeout_s: float = 32.0
var base_url: String = BASE_URL
var turn_deadline_ms: int = int(TURN_DEADLINE_S * 1000.0)
var _transport: Object = null
var _busy: bool = false
var _instant_wait: bool = false
var waits: Array[float] = []

signal _released


func apply_config(config: LLMConfig) -> void:
	api_key = config.deepseek_key
	dialogue_model = config.actor_model if config.actor_model != "" else config.dialogue_model
	timeout_s = config.timeout_s
	ping_timeout_s = config.ping_timeout_s


func set_transport(transport: Object) -> void:
	_transport = transport


func busy() -> bool:
	return _busy


func _ready() -> void:
	if _transport != null:
		return
	var http := Transport.new()
	add_child(http)
	_transport = http


func generate(request: Dictionary) -> Dictionary:
	while _busy:
		await _released
	_busy = true
	var result := await _generate_body(request)
	_busy = false
	_released.emit()
	finished.emit(result)
	return result


func generate_stream(request: Dictionary) -> Dictionary:
	var copy := request.duplicate()
	copy["stream"] = true
	return await generate(copy)


func _generate_body(request: Dictionary) -> Dictionary:
	if api_key.strip_edges() == "":
		return _failure("auth", "Не задан ключ DeepSeek. Укажите его в настройках или в переменной DEEPSEEK_API_KEY.")
	var model := _model_for(request)
	var started := Time.get_ticks_msec()
	request = request.duplicate()
	if str(request.get("timing_id", "")) == "":
		request["timing_id"] = TurnTiming.new_id()
	var probe := bool(request.get("probe", false))
	var deadline := started + turn_deadline_ms
	var empty_used := 0
	var filter_used := 0
	var length_used := 0
	var transient_used := 0
	var raise_tokens := false
	var last := _failure("bad_response", "Запрос к DeepSeek не завершился.")
	while true:
		if not probe and _remaining_s(deadline) < MIN_ATTEMPT_S:
			return _with_meta(last if str(last.get("error", "")) != "" else _failure("timeout", UiStrings.NO_LINK), model, started)
		var call_started := Time.get_ticks_msec()
		if bool(request.get("stream", false)):
			var reset: Variant = request.get("on_reset")
			if reset is Callable and (reset as Callable).is_valid():
				(reset as Callable).call()
			var assembler := ReplyStream.new()
			request["assembler"] = assembler
		var outcome: Dictionary = await _post(model, request, raise_tokens)
		var response_ms := Time.get_ticks_msec() - call_started
		var transport_error := str(outcome.get("error", ""))
		var raw_usage := _attempt_usage(request, outcome)
		if transport_error == "offline" or transport_error == "timeout" or transport_error == "cancelled":
			_record_attempts(request, model, outcome, raw_usage, transport_error, response_ms)
			if transport_error == "cancelled":
				return _with_meta(_failure("cancelled", ""), model, started)
			last = _failure(transport_error, UiStrings.NO_LINK)
			if probe or _stop_retry(request, transient_used, TRANSIENT_RETRIES):
				return _with_meta(last, model, started)
			var pause := 1.0 if transient_used <= 0 else 3.0
			if _remaining_s(deadline) < pause + MIN_ATTEMPT_S:
				return _with_meta(last, model, started)
			transient_used += 1
			await _wait(pause)
			continue
		var status := int(outcome.get("status", 0))
		var body := _redact(str(outcome.get("body", "")))
		var streamed := _stream_result(request, outcome, model, call_started, response_ms)
		if not streamed.is_empty():
			var stream_error := str(streamed.get("error", ""))
			if stream_error == "content_filter" and filter_used < FILTER_RETRIES and not probe:
				filter_used += 1
				await _wait(1.0)
				continue
			if stream_error == "bad_response" and empty_used < EMPTY_RETRIES and not probe:
				empty_used += 1
				continue
			return streamed
		if status == 200:
			var parsed := _parse_success(body, raw_usage)
			var finish := str(parsed.get("finish", ""))
			var usage: Dictionary = parsed.get("usage", raw_usage) if parsed.get("usage") is Dictionary else raw_usage
			if finish == "content_filter" or bool(parsed.get("filtered", false)):
				_record_attempts(request, model, outcome, usage, "content_filter", response_ms)
				last = _failure("content_filter", "Ответ задержан фильтром.")
				if probe or filter_used >= FILTER_RETRIES:
					return _with_meta(last, model, started)
				filter_used += 1
				await _wait(1.0)
				continue
			var truncated := finish == "length" or str(parsed.get("error", "")) == "truncated"
			if truncated:
				if length_used < LENGTH_RETRIES and not probe:
					_record_attempts(request, model, outcome, usage, "length", response_ms)
					length_used += 1
					raise_tokens = true
					continue
			if not parsed.get("ok", false):
				_record_attempts(request, model, outcome, usage, "length" if truncated else "bad_response", response_ms)
				last = parsed
				if empty_used < EMPTY_RETRIES and not probe:
					empty_used += 1
					continue
				return _with_meta(parsed, model, started)
			_record_attempts(request, model, outcome, usage, "none", response_ms)
			return _with_meta(parsed, model, call_started)
		if status == 401:
			_record_attempts(request, model, outcome, raw_usage, "auth", response_ms)
			return _with_meta(_failure("auth", "Ключ DeepSeek отклонён."), model, call_started)
		if status == 402:
			_record_attempts(request, model, outcome, raw_usage, "balance", response_ms)
			return _with_meta(_failure("balance", "На счёте DeepSeek нет средств"), model, call_started)
		if status == 400 or status == 422:
			var message := _error_message(body)
			if message.to_lower().contains("content") and message.to_lower().contains("risk"):
				_record_attempts(request, model, outcome, raw_usage, "content_filter", response_ms)
				last = _failure("content_filter", "Ответ задержан фильтром.")
				if probe or filter_used >= FILTER_RETRIES:
					return _with_meta(last, model, started)
				filter_used += 1
				await _wait(1.0)
				continue
			_record_attempts(request, model, outcome, raw_usage, "bad_request", response_ms)
			return _with_meta(_failure("bad_request", "Запрос к DeepSeek отклонён."), model, call_started)
		if status == 429 or status == 500 or status == 502 or status == 503 or status == 504:
			var limited := status == 429
			var code := "rate_limited" if limited else "overloaded"
			if _error_message(body).to_lower().contains("insufficient_system_resource"):
				code = "overloaded"
			_record_attempts(request, model, outcome, raw_usage, code, response_ms)
			last = _failure(code, "Слишком много запросов к DeepSeek." if limited else "DeepSeek временно недоступен.")
			last["retry_after_s"] = _retry_after(outcome)
			if probe or _stop_retry(request, transient_used, TRANSIENT_RETRIES):
				return _with_meta(last, model, started)
			var retry_pause := float(last.get("retry_after_s", 0.0))
			if retry_pause <= 0.0:
				retry_pause = 1.0 if transient_used <= 0 else 2.0
			if _remaining_s(deadline) < retry_pause + MIN_ATTEMPT_S:
				return _with_meta(last, model, started)
			transient_used += 1
			await _wait(retry_pause)
			continue
		_record_attempts(request, model, outcome, raw_usage, "bad_response", response_ms)
		return _with_meta(_failure("bad_response", "Неожиданный ответ DeepSeek."), model, call_started)
	return last


func _post(model: String, request: Dictionary, raise_tokens: bool) -> Dictionary:
	var streaming := bool(request.get("stream", false)) and _transport != null and (_transport is Transport or _transport.has_method("stream_request"))
	var headers := {
		"Content-Type": "application/json",
		"Authorization": "Bearer %s" % api_key,
	}
	var payload := JSON.stringify(_body(model, request, streaming, raise_tokens))
	var timeout := _timeout_for(request)
	var timing_id := str(request.get("timing_id", ""))
	var role := str(request.get("model_role", "actor"))
	var timing := {"first": false}
	if timing_id != "":
		TurnLog.timing(timing_id, "", role + "_sent")
	var pending: Variant
	var attempts: Array = []
	var stop: Dictionary = request.get("stop", {}) if request.get("stop") is Dictionary else {}
	if stop.get("stop", false) or stop.get("user", false):
		return {"error": "cancelled", "attempts": attempts}
	var assembler: ReplyStream = request.get("assembler") as ReplyStream
	var on_chunk := Callable()
	if streaming:
		on_chunk = func(chunk: PackedByteArray) -> void:
			if timing_id != "" and not timing.first:
				timing.first = true
				TurnLog.timing(timing_id, "", role + "_first_byte")
			if assembler != null:
				_emit_delta(request, assembler.push_bytes(chunk))
	if _transport is Transport:
		pending = await _transport.measured_request(base_url, headers, payload, timeout, on_chunk, stop, role, attempts)
	elif streaming:
		pending = _transport.call("stream_request", base_url, headers, payload, timeout, on_chunk, stop)
	else:
		pending = _transport.call("request", base_url, headers, payload, timeout, "")
	var outcome: Dictionary = pending if pending is Dictionary else await pending
	outcome["streaming"] = streaming
	if _transport is Transport:
		outcome["attempts"] = attempts
	if timing_id != "":
		TurnLog.timing(timing_id, "", role + "_done", int(outcome.get("status", 0)))
		if outcome.has("reused"):
			TurnLog.timing(timing_id, "", role + "_reused", outcome.reused)
	if streaming and assembler != null:
		_emit_delta(request, assembler.finish())
	return outcome


func _body(model: String, request: Dictionary, streaming: bool, raise_tokens: bool) -> Dictionary:
	var limit := int(request.get("max_output_tokens", 600))
	if raise_tokens:
		limit = maxi(limit * 2, limit + 200)
	var payload := {
		"model": model,
		"messages": _messages(request),
		"thinking": {"type": "disabled"},
		"response_format": {"type": "json_object"},
		"temperature": float(request.get("temperature", 1.0)),
		"max_tokens": limit,
		"stream": streaming,
	}
	if streaming:
		payload["stream_options"] = {"include_usage": true}
	return payload


func _messages(request: Dictionary) -> Array:
	var rows: Array = request.get("messages", []) if request.get("messages") is Array else []
	if rows.is_empty():
		rows = [
			{"role": "system", "content": str(request.get("system", ""))},
			{"role": "user", "content": str(request.get("user", ""))},
		]
	var schema: Dictionary = request.get("schema", {}) if request.get("schema") is Dictionary else {}
	var copy: Array = []
	var footed := false
	for row in rows:
		if row is Dictionary:
			var item := (row as Dictionary).duplicate(true)
			if not footed and str(item.get("role", "")) == "system":
				item["content"] = _with_footer(str(item.get("content", "")), schema)
				footed = true
			copy.append(item)
	if not footed:
		copy.push_front({"role": "system", "content": _with_footer("", schema)})
	return copy


func _with_footer(system: String, schema: Dictionary) -> String:
	if not _needs_footer(system):
		return system
	var footer := json_footer(schema)
	if system.strip_edges() == "":
		return footer
	return "%s\n\n%s" % [system, footer]


func _needs_footer(system: String) -> bool:
	var lower := system.to_lower()
	return not lower.contains("json") or not system.contains("{")


static func json_footer(schema: Dictionary) -> String:
	var props: Dictionary = schema.get("properties", {}) if schema.get("properties") is Dictionary else {}
	var keys: PackedStringArray = PackedStringArray()
	var ordered: Array = schema.get("propertyOrdering", []) if schema.get("propertyOrdering") is Array else []
	for key in ordered:
		var name := str(key)
		if name != "" and not keys.has(name):
			keys.append(name)
	if keys.is_empty():
		for key in props.keys():
			keys.append(str(key))
	var required: Array = schema.get("required", []) if schema.get("required") is Array else []
	for key in required:
		var name := str(key)
		if name != "" and not keys.has(name):
			keys.append(name)
	var example := {}
	for key in keys:
		example[key] = _example_value(props.get(key, {}))
	return "Return ONLY one json object, keys in this order: %s. Example: %s" % [", ".join(keys), JSON.stringify(example)]


static func _example_value(spec: Variant) -> Variant:
	if spec is not Dictionary:
		return ""
	var body := spec as Dictionary
	var enums: Array = body.get("enum", []) if body.get("enum") is Array else []
	if not enums.is_empty():
		return enums[0]
	var kind := str(body.get("type", "string"))
	if kind == "integer" or kind == "number":
		return 0
	if kind == "boolean":
		return true
	if kind == "array":
		var items: Variant = body.get("items", {})
		if items is Dictionary and str((items as Dictionary).get("type", "")) == "object":
			return [_example_object(items)]
		if items is Dictionary and str((items as Dictionary).get("type", "")) == "string":
			return ["c1"]
		return []
	if kind == "object":
		return _example_object(body)
	return "…"


static func _example_object(spec: Variant) -> Dictionary:
	var body: Dictionary = spec if spec is Dictionary else {}
	var props: Dictionary = body.get("properties", {}) if body.get("properties") is Dictionary else {}
	var example := {}
	var required: Array = body.get("required", []) if body.get("required") is Array else []
	var keys: Array = required if not required.is_empty() else props.keys()
	for key in keys:
		example[str(key)] = _example_value(props.get(key, {}))
	return example


func _parse_success(body: String, usage: Dictionary) -> Dictionary:
	var root := _object(body)
	if root.is_empty():
		return _failure("bad_response", "DeepSeek вернул не json.")
	var choice := _choice(root)
	var finish := str(choice.get("finish_reason", usage.get("finish", "")))
	usage["finish"] = finish
	if finish == "content_filter":
		var blocked := _failure("content_filter", "Ответ задержан фильтром.")
		blocked["usage"] = usage
		blocked["filtered"] = true
		return blocked
	var message: Dictionary = choice.get("message", {}) if choice.get("message") is Dictionary else {}
	var content := str(message.get("content", "")).strip_edges()
	if content == "":
		var empty := _failure("bad_response", "DeepSeek вернул пустой ответ.")
		empty["usage"] = usage
		empty["finish"] = finish
		return empty
	var parsed := _read_json(content)
	if not parsed.get("ok", false):
		if finish == "length":
			var cut := _failure("truncated", "Ответ оборвался на середине json.")
			cut["usage"] = usage
			cut["finish"] = finish
			cut["raw_text"] = _redact(content)
			return cut
		var bad := _failure("bad_response", "DeepSeek вернул не json.")
		bad["usage"] = usage
		bad["raw_text"] = _redact(content)
		return bad
	return {
		"ok": true,
		"json": parsed.get("json", {}),
		"raw_text": _redact(content),
		"error": "",
		"retry_after_s": 0.0,
		"message": "",
		"finish": finish,
		"usage": usage,
	}


func _stream_result(request: Dictionary, outcome: Dictionary, model: String, call_started: int, response_ms: int) -> Dictionary:
	if not bool(outcome.get("streaming", false)) or str(outcome.get("body", "")).strip_edges().begins_with("{"):
		return {}
	var assembler: ReplyStream = request.get("assembler") as ReplyStream
	if assembler == null:
		return {}
	var transport_error := str(outcome.get("error", ""))
	var status := int(outcome.get("status", 0))
	if status != 200 and status != 0:
		return {}
	if transport_error != "" and not assembler.closed("reply"):
		return {}
	var usage := _attempt_usage(request, outcome)
	if assembler.blocked or assembler.finish_reason == "content_filter":
		_record_attempts(request, model, outcome, usage, "content_filter", response_ms)
		var blocked := _failure("content_filter", "Ответ задержан фильтром.")
		blocked["usage"] = usage
		return _with_meta(blocked, model, call_started)
	if assembler.closed("reply") or assembler.model_text().strip_edges() != "":
		var parsed := _read_json(assembler.model_text())
		if parsed.get("ok", false) or assembler.closed("reply"):
			_record_attempts(request, model, outcome, usage, "none" if parsed.get("ok", false) else "tail", response_ms)
			var data: Dictionary = parsed.get("json", {}) if parsed.get("ok", false) else assembler.fields()
			return _with_meta({
				"ok": true,
				"json": data,
				"raw_text": _redact(assembler.model_text()),
				"error": "" if parsed.get("ok", false) else "bad_response",
				"retry_after_s": 0.0,
				"message": "",
				"finish": assembler.finish_reason,
				"usage": usage,
				"tail_lost": not parsed.get("ok", false),
			}, model, call_started)
	if status == 200 and assembler.model_text().strip_edges() == "":
		_record_attempts(request, model, outcome, usage, "bad_response", response_ms)
		var empty := _failure("bad_response", "DeepSeek вернул пустой ответ.")
		empty["usage"] = usage
		return _with_meta(empty, model, call_started)
	return {}


func _attempt_usage(request: Dictionary, outcome: Dictionary) -> Dictionary:
	var assembler := request.get("assembler") as ReplyStream
	if assembler != null and not assembler.usage.is_empty():
		return _usage_from_assembler(assembler)
	return LlmTiming.usage_from_openai(str(outcome.get("body", "")))


func _usage_from_assembler(assembler: ReplyStream) -> Dictionary:
	var usage := LlmTiming.openai_counts(assembler.usage)
	usage["finish"] = assembler.finish_reason
	return usage


func _read_json(content: String) -> Dictionary:
	var cleaned := _strip_fences(content.strip_edges())
	var parsed: Variant = JSON.parse_string(cleaned)
	if parsed is Dictionary:
		return {"ok": true, "json": parsed}
	var obj := _extract_object(cleaned)
	if obj == "":
		return {"ok": false}
	parsed = JSON.parse_string(obj)
	if parsed is Dictionary:
		return {"ok": true, "json": parsed}
	return {"ok": false}


func _strip_fences(text: String) -> String:
	var trimmed := text.strip_edges()
	if not trimmed.begins_with("```"):
		return trimmed
	var start := trimmed.find("\n")
	if start < 0:
		return trimmed
	var body := trimmed.substr(start + 1)
	if body.ends_with("```"):
		body = body.substr(0, body.length() - 3)
	return body.strip_edges()


func _extract_object(text: String) -> String:
	var start := text.find("{")
	var finish := text.rfind("}")
	if start < 0 or finish <= start:
		return ""
	return text.substr(start, finish - start + 1)


func _object(body: String) -> Dictionary:
	var parsed: Variant = JSON.parse_string(body.strip_edges())
	return parsed if parsed is Dictionary else {}


func _choice(root: Dictionary) -> Dictionary:
	var choices: Array = root.get("choices", []) if root.get("choices") is Array else []
	if choices.is_empty() or not (choices[0] is Dictionary):
		return {}
	return choices[0]


func _error_message(body: String) -> String:
	var root := _object(body)
	var err: Variant = root.get("error", {})
	if err is Dictionary:
		return _redact(str((err as Dictionary).get("message", "")))
	return _redact(body)


func _retry_after(outcome: Dictionary) -> float:
	var headers: Dictionary = outcome.get("headers", {}) if outcome.get("headers") is Dictionary else {}
	for key in headers.keys():
		if str(key).to_lower() == "retry-after":
			var text := str(headers[key]).strip_edges()
			if text.is_valid_float():
				return float(text)
	return 0.0


func _model_for(request: Dictionary) -> String:
	var named := str(request.get("model", "")).strip_edges()
	if named != "":
		return named
	return dialogue_model


func _timeout_for(request: Dictionary) -> float:
	if bool(request.get("probe", false)):
		return ping_timeout_s
	var asked := float(request.get("timeout_s", ATTEMPT_TIMEOUT_S))
	return clampf(asked, MIN_ATTEMPT_S, timeout_s)


func _remaining_s(deadline: int) -> float:
	return maxf(0.0, float(deadline - Time.get_ticks_msec()) / 1000.0)


func _stop_retry(request: Dictionary, used: int, limit: int) -> bool:
	if bool(request.get("no_transport_retry", false)):
		return true
	return used >= limit


func _wait(seconds: float) -> void:
	waits.append(seconds)
	if _instant_wait:
		return
	var tree := get_tree()
	if tree == null:
		return
	await tree.create_timer(seconds).timeout


func _emit_delta(request: Dictionary, delta: String) -> void:
	if delta == "":
		return
	var callback: Variant = request.get("on_delta")
	if callback is Callable and (callback as Callable).is_valid():
		(callback as Callable).call(delta)


func _record_attempts(request: Dictionary, model: String, outcome: Dictionary, usage: Dictionary, reason: String, elapsed: int) -> void:
	var attempts: Array = outcome.get("attempts", [{"sent": true, "http": int(outcome.get("status", 0)), "elapsed_ms": elapsed}])
	if attempts.is_empty():
		attempts = [{"sent": false, "http": 0, "elapsed_ms": elapsed}]
	var role := str(request.get("model_role", "probe" if request.get("probe", false) else "actor"))
	if role not in ["actor", "judge", "summary", "check", "probe"]:
		role = "other"
	var trigger := str(request.get("attempt_reason", ""))
	if trigger not in ["judge_layer", "judge_show", "format", "verbatim", "judge_invalid", "network_retry", "check_retry", "summary_shorten"]:
		trigger = ""
	for index in attempts.size():
		var transport: Dictionary = attempts[index]
		var last := index == attempts.size() - 1
		var sent: bool = transport.sent
		var counts := usage.duplicate() if last and sent else {}
		counts.erase("finish")
		var basis := LlmTiming.price_basis(counts)
		var record := {
			"role": role,
			"model": model if model == LLMConfig.DEFAULT_DIALOGUE_MODEL else "other",
			"sent": sent,
			"http": transport.http,
			"elapsed_ms": transport.elapsed_ms,
			"reason": reason if last else "stale_connection",
			"usage": counts,
			"price_basis": basis.kind,
			"transport_error": str(transport.get("error", outcome.get("error", ""))),
			"trigger": trigger,
		}
		if transport.has("sent_ms") and sent:
			record["sent_ms"] = transport.sent_ms
		if transport.has("reused"):
			record["reused"] = transport.reused
		TurnLog.timing(str(request.get("timing_id", "")), "", "llm_attempt", record)
		if sent and basis.kind != "unknown":
			SpendMeter.note_deepseek(model, basis.miss, basis.hit, basis.output, role)


func _with_meta(result: Dictionary, model: String, started: int) -> Dictionary:
	result["model"] = model
	result["latency_ms"] = Time.get_ticks_msec() - started
	if result.get("message") is String:
		result["message"] = _redact(str(result.get("message", "")))
	if result.get("raw_text") is String:
		result["raw_text"] = _redact(str(result.get("raw_text", "")))
	return result


func _failure(kind: String, message: String) -> Dictionary:
	return {
		"ok": false,
		"json": {},
		"raw_text": "",
		"error": kind,
		"retry_after_s": 0.0,
		"message": _redact(message),
		"usage": {},
	}


func _redact(text: String) -> String:
	var secret := api_key.strip_edges()
	if secret.length() >= 8 and text.contains(secret):
		return text.replace(secret, "[redacted]")
	return text


class Transport:
	extends Node

	func measured_request(url: String, headers: Dictionary, body: String, timeout_s: float, on_chunk: Callable, stop: Dictionary, role: String, attempts: Array) -> Dictionary:
		var lines := _header_lines(headers)
		if role in ["summary", "check"]:
			return await HttpSession.exchange_background(self, url, lines, body, timeout_s, stop, attempts)
		return await HttpSession.exchange(self, url, lines, body, timeout_s, "", on_chunk, stop, attempts)


	func _header_lines(headers: Dictionary) -> PackedStringArray:
		var lines := PackedStringArray()
		for key in headers:
			lines.append("%s: %s" % [str(key), str(headers[key])])
		return lines
