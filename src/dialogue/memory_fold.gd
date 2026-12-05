class_name MemoryFold
extends RefCounted
## Сжатие памяти диалога (AI_PROTOCOL §3.4). Запрос собирается здесь, сеть — у партии.

const RECENT_LIMIT := 4
const FOLD_AT := 40
const DROP_AT := 80
const SUMMARY_LIMIT := 1500


static func due(state: Dictionary, character_id: String) -> bool:
	return waiting(state, character_id).size() >= FOLD_AT


static func too_long(summary: String) -> bool:
	return summary.length() > SUMMARY_LIMIT


static func waiting(state: Dictionary, character_id: String) -> Array:
	var memory := _memory(state, character_id)
	var rows: Array = memory.get("unsummarized", []) if memory.get("unsummarized") is Array else []
	return rows.duplicate(true)


static func request(case_data: Dictionary, rules: RulesEngine, state: Dictionary, character_id: String, model: String, lines: Array) -> Dictionary:
	var name := ActorPrompt.character_name(case_data, character_id)
	var memory := _memory(state, character_id)
	var previous := str(memory.get("summary", "")).strip_edges()
	if previous == "":
		previous = PromptCopy.text("fold_empty")
	var world := "\n".join(ActorPrompt.world_brief(rules, state, character_id))
	if world == "":
		world = "—"
	var spoken: PackedStringArray = []
	for row in lines:
		if row is Dictionary:
			spoken.append(_line(name, row))
	return _call(model, PromptCopy.format("fold_user", [name, world, previous, "\n".join(spoken)]), false)


static func shorten_request(summary: String, model: String) -> Dictionary:
	return _call(model, PromptCopy.format("fold_shorten", [SUMMARY_LIMIT, summary]), true)


static func read_summary(result: Dictionary) -> String:
	if not result.get("ok", false):
		return ""
	var body := ReplyCheck.read(result)
	return str(body.get("summary", "")).strip_edges()


## Убирает из текущего списка только реплики снимка. Новые, пришедшие пока шёл запрос, остаются.
## Если самые старые уже вытеснены пределом DROP_AT, совпадает хвост снимка.
static func drop_taken(current: Array, snapshot: Array) -> Array:
	var cut := 0
	while cut <= snapshot.size():
		var remain := snapshot.size() - cut
		if remain <= current.size() and _prefix_matches(current, snapshot, cut, remain):
			return _tail(current, remain)
		cut += 1
	return _tail(current, 0)


static func land(state: Dictionary, character_id: String, snapshot: Array, summary: String) -> void:
	var text := summary.strip_edges()
	if text == "":
		return
	var characters: Dictionary = state.get("characters", {}) if state.get("characters") is Dictionary else {}
	var card: Dictionary = characters.get(character_id, {}) if characters.get(character_id) is Dictionary else {}
	if card.is_empty():
		return
	var memory: Dictionary = card.get("memory", {}) if card.get("memory") is Dictionary else {}
	var current: Array = memory.get("unsummarized", []) if memory.get("unsummarized") is Array else []
	memory["summary"] = text
	memory["unsummarized"] = drop_taken(current, snapshot)
	card["memory"] = memory
	characters[character_id] = card
	state["characters"] = characters


static func _call(model: String, user: String, shorten: bool) -> Dictionary:
	return {
		"system": PromptCopy.format("fold_rules", [SUMMARY_LIMIT]),
		"user": user,
		"schema": {
			"type": "object",
			"properties": {"summary": {"type": "string"}},
			"required": ["summary"],
		},
		"model": model,
		"model_role": "summary",
		"timeout_s": 10.0,
		"no_transport_retry": true,
		"temperature": 0.3 if not shorten else 0.2,
		"max_output_tokens": 768 if shorten else 1024,
	}


static func _line(name: String, row: Dictionary) -> String:
	var text := str(row.get("text", "")).strip_edges()
	if str(row.get("speaker", "")) == "player":
		return "Следователь: %s" % text
	return "%s: %s" % [name, text]


static func _prefix_matches(current: Array, snapshot: Array, cut: int, remain: int) -> bool:
	for index in remain:
		if not _same(current[index], snapshot[cut + index]):
			return false
	return true


static func _same(left: Variant, right: Variant) -> bool:
	if not (left is Dictionary) or not (right is Dictionary):
		return false
	return str((left as Dictionary).get("speaker", "")) == str((right as Dictionary).get("speaker", "")) and str((left as Dictionary).get("text", "")) == str((right as Dictionary).get("text", ""))


static func _tail(current: Array, remain: int) -> Array:
	var kept: Array = []
	for index in range(remain, current.size()):
		var row: Variant = current[index]
		kept.append((row as Dictionary).duplicate(true) if row is Dictionary else row)
	return kept


static func _memory(state: Dictionary, character_id: String) -> Dictionary:
	var characters: Dictionary = state.get("characters", {}) if state.get("characters") is Dictionary else {}
	var card: Dictionary = characters.get(character_id, {}) if characters.get(character_id) is Dictionary else {}
	var memory: Variant = card.get("memory", {})
	return memory if memory is Dictionary else {}
