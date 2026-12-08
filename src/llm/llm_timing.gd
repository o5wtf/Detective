class_name LlmTiming
extends RefCounted
## Строки журнала хода. Без ключа и без текста промпта.


static func request_line(fields: Dictionary) -> String:
	return "llm request model=%s thinking=%s http=%d response_ms=%d total_ms=%d prompt_tokens=%d thought_tokens=%d output_tokens=%d cache_hit=%d cache_miss=%d finish=%s retry=%s" % [
		str(fields.get("model", "")),
		str(fields.get("thinking", "off")),
		int(fields.get("http", 0)),
		int(fields.get("response_ms", 0)),
		int(fields.get("total_ms", 0)),
		int(fields.get("prompt_tokens", 0)),
		int(fields.get("thought_tokens", 0)),
		int(fields.get("output_tokens", 0)),
		int(fields.get("cache_hit", fields.get("prompt_cache_hit_tokens", 0))),
		int(fields.get("cache_miss", fields.get("prompt_cache_miss_tokens", 0))),
		str(fields.get("finish", "")),
		str(fields.get("retry", "none")),
	]


static func turn_line(ms: int, model: String, tally: Dictionary) -> String:
	return "llm timing ask_to_text_ms=%d model=%s requests=%d summary=%d regen=%d reasons=%s merged=%s fallback=%s" % [
		ms,
		model,
		int(tally.get("requests", 0)),
		int(tally.get("summary", 0)),
		int(tally.get("regen", 0)),
		reasons_text(tally),
		str(tally.get("merged", "no")),
		str(tally.get("fallback", "keyboard")),
	]


static func screen_line(ms: int, requests: int, model: String) -> String:
	var tenths := int(round(float(maxi(ms, 0)) / 100.0))
	var whole := int(tenths / 10)
	var frac := tenths % 10
	return "ход %d,%d с · %d запр. · %s" % [whole, frac, requests, model]


static func empty_tally() -> Dictionary:
	return {"requests": 0, "summary": 0, "regen": 0, "reasons": PackedStringArray()}


static func note_request(tally: Dictionary, kind: String, reason: String) -> void:
	tally["requests"] = int(tally.get("requests", 0)) + 1
	if kind == "summary":
		tally["summary"] = int(tally.get("summary", 0)) + 1
	elif kind == "regen":
		tally["regen"] = int(tally.get("regen", 0)) + 1
		var reasons: PackedStringArray = tally.get("reasons", PackedStringArray())
		reasons.append(reason)
		tally["reasons"] = reasons


static func reasons_text(tally: Dictionary) -> String:
	var reasons: PackedStringArray = tally.get("reasons", PackedStringArray())
	if reasons.is_empty():
		return "none"
	return ",".join(reasons)


static func median_int(values: Array) -> int:
	if values.is_empty():
		return 0
	var copy: Array = values.duplicate()
	copy.sort()
	var mid := int(copy.size() / 2)
	if copy.size() % 2 == 1:
		return int(copy[mid])
	return int((int(copy[mid - 1]) + int(copy[mid])) / 2.0)


static func usage_from_body(body: String) -> Dictionary:
	var usage := {"prompt_tokens": 0, "thought_tokens": 0, "output_tokens": 0, "finish": ""}
	var trimmed := body.strip_edges()
	if not trimmed.begins_with("{"):
		return usage
	var parsed: Variant = JSON.parse_string(trimmed)
	if parsed is not Dictionary:
		return usage
	var root := parsed as Dictionary
	var meta: Variant = root.get("usageMetadata", {})
	if meta is Dictionary:
		var counts := meta as Dictionary
		usage["prompt_tokens"] = int(counts.get("promptTokenCount", 0))
		usage["thought_tokens"] = int(counts.get("thoughtsTokenCount", 0))
		usage["output_tokens"] = int(counts.get("candidatesTokenCount", 0))
	var candidates: Variant = root.get("candidates", [])
	if candidates is Array and not (candidates as Array).is_empty() and (candidates as Array)[0] is Dictionary:
		usage["finish"] = str(((candidates as Array)[0] as Dictionary).get("finishReason", ""))
	return usage


static func usage_from_openai(body: String) -> Dictionary:
	var usage := {"finish": ""}
	var parser := JSON.new()
	if parser.parse(body) != OK or parser.data is not Dictionary:
		return usage
	var root: Dictionary = parser.data
	if root.get("usage") is Dictionary:
		usage = openai_counts(root.usage)
		usage["finish"] = ""
	var choices: Variant = root.get("choices", [])
	if choices is Array and not (choices as Array).is_empty() and (choices as Array)[0] is Dictionary:
		usage["finish"] = str(((choices as Array)[0] as Dictionary).get("finish_reason", ""))
	return usage


static func openai_counts(raw: Dictionary) -> Dictionary:
	var counts := {}
	for key in ["prompt_tokens", "prompt_cache_hit_tokens", "prompt_cache_miss_tokens", "completion_tokens"]:
		var value: Variant = raw.get(key)
		if (value is int or value is float) and value >= 0 and float(value) == floorf(float(value)):
			counts["output_tokens" if key == "completion_tokens" else key] = int(value)
	return counts


## Оценка отделена от исходных счётчиков и никогда не подставляет prompt вместо явного нуля.
static func price_basis(usage: Dictionary) -> Dictionary:
	if not usage.has("output_tokens"):
		return {"kind": "unknown"}
	var prompt := int(usage.get("prompt_tokens", -1))
	var hit := int(usage.get("prompt_cache_hit_tokens", -1))
	var miss := int(usage.get("prompt_cache_miss_tokens", -1))
	var kind := "reported"
	if hit < 0 or miss < 0:
		if prompt < 0:
			return {"kind": "unknown"}
		if hit < 0 and miss < 0:
			kind = "estimated_all_miss"
			hit = 0
			miss = prompt
		else:
			kind = "derived"
			hit = prompt - miss if hit < 0 else hit
			miss = prompt - hit if miss < 0 else miss
	if hit < 0 or miss < 0 or (prompt >= 0 and prompt != hit + miss):
		return {"kind": "unknown"}
	return {"kind": kind, "hit": hit, "miss": miss, "output": int(usage.output_tokens)}
