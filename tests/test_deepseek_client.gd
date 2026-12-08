extends TestCase


const SECRET := "unit-test-deepseek-key"


func test_body_disables_thinking_and_asks_for_json() -> void:
	var client := await _client()
	var transport: FakeTransport = client._transport
	transport.push(_ok("{\"reply\":\"да\"}"))
	var result: Dictionary = await client.generate(_request())
	assert_true(result["ok"])
	assert_eq(result["json"]["reply"], "да")
	var call: Dictionary = transport.seen[0]
	assert_true(str(call["url"]).contains("api.deepseek.com/chat/completions"))
	assert_false(str(call["url"]).contains("beta"))
	assert_false(str(call["url"]).contains(SECRET))
	var headers: Dictionary = call["headers"]
	assert_eq(headers["Authorization"], "Bearer %s" % SECRET)
	var body: Dictionary = JSON.parse_string(call["body"])
	assert_eq(body["thinking"]["type"], "disabled")
	assert_eq(body["response_format"]["type"], "json_object")
	assert_eq(body["temperature"], 1.0)
	assert_eq(body["max_tokens"], 600)
	assert_false(body.has("top_p"))
	assert_false(body.has("prefix"))
	var system := str(body["messages"][0]["content"])
	assert_true(system.to_lower().contains("json"))
	assert_true(system.contains("{"))
	assert_false(JSON.stringify(result).contains(SECRET))
	client.free()


func test_empty_content_retries_once() -> void:
	var client := await _client()
	var transport: FakeTransport = client._transport
	transport.push(_ok(""))
	transport.push(_ok("{\"reply\":\"после пустого\"}"))
	var result: Dictionary = await client.generate(_request())
	assert_true(result["ok"])
	assert_eq(result["json"]["reply"], "после пустого")
	assert_eq(transport.seen.size(), 2)
	client.free()


func test_balance_and_auth_do_not_retry() -> void:
	var client := await _client()
	var transport: FakeTransport = client._transport
	transport.push(_status(402, "{\"error\":{\"message\":\"insufficient balance\"}}"))
	var broke: Dictionary = await client.generate(_request())
	assert_false(broke["ok"])
	assert_eq(broke["error"], "balance")
	assert_eq(broke["message"], "На счёте DeepSeek нет средств")
	assert_eq(transport.seen.size(), 1)
	transport.push(_status(401, "{\"error\":{\"message\":\"bad key\"}}"))
	var denied: Dictionary = await client.generate(_request())
	assert_eq(denied["error"], "auth")
	assert_false(denied["message"].contains(SECRET))
	client.free()


func test_missing_key_does_not_touch_the_network() -> void:
	var client := await _client("")
	var transport: FakeTransport = client._transport
	var result: Dictionary = await client.generate(_request())
	assert_eq(result["error"], "auth")
	assert_eq(transport.calls, 0)
	client.free()


func test_stream_reads_openai_deltas_and_cache_usage() -> void:
	var client := await _client()
	var transport: FakeTransport = client._transport
	var sse := "data: {\"choices\":[{\"delta\":{\"content\":\"{\\\"reply\\\":\\\"да\\\"}\"}}]}\n\n: keep-alive\n\ndata: {\"choices\":[{\"finish_reason\":\"stop\"}],\"usage\":{\"prompt_tokens\":10,\"completion_tokens\":4,\"prompt_cache_hit_tokens\":7,\"prompt_cache_miss_tokens\":3}}\n\ndata: [DONE]\n"
	transport.push_stream(sse)
	var pieces: PackedStringArray = []
	var request := _request()
	request["stream"] = true
	request["on_delta"] = func(piece: String) -> void:
		pieces.append(piece)
	var result: Dictionary = await client.generate(request)
	assert_true(result["ok"])
	assert_eq(result["json"]["reply"], "да")
	assert_eq("".join(pieces), "{\"reply\":\"да\"}")
	assert_eq(int(result["usage"]["prompt_cache_hit_tokens"]), 7)
	assert_eq(int(result["usage"]["prompt_cache_miss_tokens"]), 3)
	var body: Dictionary = JSON.parse_string(transport.seen[0]["body"])
	assert_true(body["stream"])
	assert_true(body["stream_options"]["include_usage"])
	client.free()


func test_content_filter_retries_once() -> void:
	var client := await _client()
	var transport: FakeTransport = client._transport
	transport.push(_choice("stop", "", "content_filter"))
	transport.push(_ok("{\"reply\":\"Я не стану об этом говорить.\"}"))
	var result: Dictionary = await client.generate(_request())
	assert_true(result["ok"])
	assert_eq(transport.seen.size(), 2)
	client.free()


func _client(key: String = SECRET) -> DeepSeekClient:
	var config := LLMConfig.new()
	config.deepseek_key = key
	config.actor_model = "deepseek-flash"
	config.timeout_s = 30.0
	var client := DeepSeekClient.new()
	client.apply_config(config)
	client._instant_wait = true
	var transport := FakeTransport.new()
	client.set_transport(transport)
	(Engine.get_main_loop() as SceneTree).root.add_child(client)
	return client


func _request() -> Dictionary:
	return {
		"system": "система",
		"user": "вопрос",
		"schema": {"type": "object", "properties": {"reply": {"type": "string"}}, "required": ["reply"]},
		"temperature": 1.0,
		"max_output_tokens": 600,
	}


func _ok(content: String) -> Dictionary:
	return _choice("stop", content, "stop")


func _choice(finish: String, content: String, reason: String) -> Dictionary:
	var payload := {
		"choices": [{
			"message": {"role": "assistant", "content": content},
			"finish_reason": reason if reason != "" else finish,
		}],
		"usage": {"prompt_tokens": 3, "completion_tokens": 2, "prompt_cache_hit_tokens": 0, "prompt_cache_miss_tokens": 3},
	}
	return {"ok": true, "status": 200, "body": JSON.stringify(payload), "headers": {}, "error": ""}


func _status(code: int, body: String) -> Dictionary:
	return {"ok": true, "status": code, "body": body, "headers": {}, "error": ""}


class FakeTransport:
	extends RefCounted

	var scripted: Array = []
	var seen: Array = []
	var calls: int = 0

	func push(outcome: Dictionary) -> void:
		scripted.append(outcome)

	func push_stream(sse: String) -> void:
		scripted.append({"ok": true, "status": 200, "body": sse, "headers": {}, "error": "", "stream": true})

	func request(url: String, headers: Dictionary, body: String, timeout_s: float, _byte_mark: String = "") -> Dictionary:
		return _take(url, headers, body, timeout_s, Callable())

	func stream_request(url: String, headers: Dictionary, body: String, timeout_s: float, on_chunk: Callable, _stop: Dictionary) -> Dictionary:
		return _take(url, headers, body, timeout_s, on_chunk)

	func _take(url: String, headers: Dictionary, body: String, timeout_s: float, on_chunk: Callable) -> Dictionary:
		calls += 1
		seen.append({"url": url, "headers": headers, "body": body, "timeout": timeout_s})
		if scripted.is_empty():
			return {"ok": false, "status": 0, "body": "", "headers": {}, "error": "offline"}
		var outcome: Dictionary = scripted.pop_front()
		if on_chunk.is_valid() and bool(outcome.get("stream", false)):
			on_chunk.call((str(outcome.get("body", ""))).to_utf8_buffer())
		return outcome


func test_json_and_sse_meter_explicit_zero_missing_usage_and_one_record_per_request() -> void:
	var old_path := TurnLog.path
	var old_spend := SpendMeter.store_path
	var old_usd := SpendMeter.session_usd
	TurnLog.path = "user://deepseek-meter-test.log"
	SpendMeter.store_path = "user://deepseek-meter-spend.cfg"
	DirAccess.remove_absolute(TurnLog._timing_path())
	DirAccess.remove_absolute(SpendMeter.store_path)
	var client := await _client()
	var transport: FakeTransport = client._transport
	var expected := [
		{"prompt_tokens": 100, "prompt_cache_hit_tokens": 100, "prompt_cache_miss_tokens": 0, "completion_tokens": 20},
		{"prompt_tokens": 100, "prompt_cache_hit_tokens": 70, "prompt_cache_miss_tokens": 30, "completion_tokens": 20},
		{"prompt_tokens": 100, "completion_tokens": 20},
	]
	var usd := 0.0
	for mode in ["json", "sse"]:
		for usage in expected:
			var msg := {"usage": usage, "choices": [{"finish_reason": "stop"}]}
			var request := _request()
			request["timing_id"] = "meter-" + mode
			request["model_role"] = "actor" if mode == "sse" else "summary"
			if mode == "sse":
				msg.choices[0]["delta"] = {"content": '{"reply":"секретный ответ для теста"}'}
				transport.push_stream("data: %s\n\ndata: [DONE]\n\n" % JSON.stringify(msg))
			else:
				msg.choices[0]["message"] = {"content": '{"reply":"секретный ответ для теста"}'}
				transport.push(_status(200, JSON.stringify(msg)))
			var result := await client.generate_stream(request) if mode == "sse" else await client.generate(request)
			assert_true(result.ok)
			assert_eq(result.usage.has("prompt_cache_miss_tokens"), usage.has("prompt_cache_miss_tokens"))
			if usage.has("prompt_cache_miss_tokens"):
				assert_eq(result.usage.prompt_cache_miss_tokens, usage.prompt_cache_miss_tokens)
			var hit := int(usage.get("prompt_cache_hit_tokens", 0))
			usd += (hit * 0.006 + (100 - hit) * 0.3 + 20 * 1.2) / 1000000.0
		transport.push({"status": 0, "error": "cancelled"})
		var failed := _request()
		failed["timing_id"] = "meter-" + mode
		failed["no_transport_retry"] = true
		if mode == "sse":
			await client.generate_stream(failed)
		else:
			await client.generate(failed)
	var before := transport.calls
	for flag in ["stop", "user"]:
		var cancelled := _request()
		var turn_id := "pre-cancel-" + str(flag)
		cancelled["stop"] = {flag: true}
		cancelled["timing_id"] = turn_id
		await client.generate_stream(cancelled)
		var timing := TurnLog._rows_in(TurnLog._timing_path()).filter(
			func(row: Dictionary) -> bool: return row.turn_id == turn_id)
		assert_eq(timing.map(func(row: Dictionary) -> String: return row.event), ["llm_attempt"])
		assert_false(timing[0].value.sent)
		assert_eq(timing[0].value.price_basis, "unknown")
	assert_eq(transport.calls, before)
	var fallback := _request()
	transport.push(_ok('{"reply":"да"}'))
	assert_true((await client.generate_stream(fallback)).ok)
	usd += (3 * 0.3 + 2 * 1.2) / 1000000.0
	var events := TurnLog._rows_in(TurnLog._timing_path()).filter(func(row: Dictionary) -> bool: return row.event == "llm_attempt")
	assert_eq(events.size(), 11)
	assert_eq(events.filter(func(row: Dictionary) -> bool: return row.value.sent).size(), 9)
	assert_eq(events.filter(func(row: Dictionary) -> bool: return row.value.price_basis == "unknown").size(), 4)
	assert_eq(events.filter(func(row: Dictionary) -> bool: return row.value.price_basis == "estimated_all_miss").size(), 2)
	assert_false(JSON.stringify(events).contains("секретный ответ"))
	assert_false(JSON.stringify(events).contains(SECRET))
	assert_eq(SpendMeter.today().prompt_tokens, 603)
	assert_true(is_equal_approx(SpendMeter.session_usd - old_usd, usd))
	client.free()
	DirAccess.remove_absolute(TurnLog._timing_path())
	DirAccess.remove_absolute(SpendMeter.store_path)
	TurnLog.path = old_path
	SpendMeter.store_path = old_spend
	SpendMeter.session_usd = old_usd
