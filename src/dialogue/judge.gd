class_name Judge
extends RefCounted
## Судья устных слов (AI_PROTOCOL §4.4). Решение засчитывает код, не модель.


const LIMIT_S := 3.0
const PER_RECORD_S := 0.1


static func limit_s(record_seconds: float) -> float:
	var extra := PER_RECORD_S * maxf(record_seconds, 0.0)
	return LIMIT_S + extra


static func labels_for(candidates: Array) -> Dictionary:
	var labels := {}
	var index := 1
	for raw in candidates:
		if not (raw is Dictionary):
			continue
		labels["c%d" % index] = (raw as Dictionary).duplicate(true)
		index += 1
	return labels


static func request(candidates: Array, player_text: String, model: String, wav: PackedByteArray, hears: bool, timeout_s: float, hearing_hint: String = "", language: String = "") -> Dictionary:
	var labels := labels_for(candidates)
	var lines: PackedStringArray = [PromptCopy.text("oral_points")]
	for label in labels.keys():
		lines.append(_point(label, labels[label]))
	var blocks: PackedStringArray = []
	var said := player_text.strip_edges()
	if said != "":
		blocks.append(PromptCopy.format("oral_line", [said]))
	var hint := hearing_hint.strip_edges()
	if hint != "":
		blocks.append(hint)
	if hears and not wav.is_empty():
		blocks.append(GameLanguage.text_in(language, "heard_prompt"))
	blocks.append("\n".join(lines))
	var properties := {
		"named": {"type": "array", "items": {"type": "string"}},
	}
	var required: Array = ["named"]
	var order: Array = ["named"]
	if hears and not wav.is_empty():
		properties["heard"] = {"type": "string"}
		required = ["heard", "named"]
		order = ["heard", "named"]
	var body := {
		"system": PromptCopy.text("oral_role"),
		"user": "\n\n".join(blocks),
		"schema": {
			"type": "object",
			"properties": properties,
			"required": required,
			"propertyOrdering": order,
		},
		"model": model,
		"model_role": "judge",
		"temperature": 0.0,
		"timeout_s": timeout_s,
		"max_output_tokens": 1024,
		"no_transport_retry": true,
		"labels": labels,
	}
	if hears and not wav.is_empty():
		body["wav"] = wav
	return body


static func read(result: Dictionary, labels: Dictionary) -> Dictionary:
	var body: Dictionary = ReplyCheck.read(result)
	if body.is_empty() or not result.get("ok", false):
		return {"ok": false, "named": [], "heard": ""}
	if not body.has("named") or not (body.get("named") is Array):
		return {"ok": false, "named": [], "heard": ""}
	var named: Array = []
	var seen := {}
	for raw in body.get("named"):
		if not (raw is String):
			return {"ok": false, "named": [], "heard": ""}
		var label := str(raw).strip_edges()
		if label == "" or seen.has(label) or not labels.has(label):
			continue
		seen[label] = true
		named.append(labels[label])
	return {"ok": true, "named": named, "heard": str(body.get("heard", ""))}


static func action_of(named: Array) -> Dictionary:
	var evidence: Array = []
	var statements: Array = []
	for raw in named:
		if not (raw is Dictionary):
			continue
		var item := raw as Dictionary
		var id := str(item.get("id", ""))
		if id == "":
			continue
		if str(item.get("kind", "")) == "evidence":
			if not evidence.has(id):
				evidence.append(id)
		elif str(item.get("kind", "")) == "statement":
			if not statements.has(id):
				statements.append(id)
	return {"oral_evidence": evidence, "oral_statements": statements}


static func _point(label: String, item: Dictionary) -> String:
	if str(item.get("kind", "")) == "evidence":
		var title := str(item.get("title", "")).strip_edges()
		var text := str(item.get("text", "")).strip_edges()
		if text == "":
			return "%s. улика „%s“" % [label, title]
		return "%s. улика „%s“ — %s" % [label, title, text]
	var speaker := str(item.get("speaker", "")).strip_edges()
	var phrase := str(item.get("text", "")).strip_edges()
	if speaker == "":
		return "%s. слова: «%s»" % [label, phrase]
	return "%s. слова %s: «%s»" % [label, speaker, phrase]
