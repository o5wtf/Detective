class_name SttHint
extends RefCounted
## Слова, которые игрок уже видит. Закрытые улики и скрытые тексты сюда не входят.
## Язык формулировки — язык дела (ARCHITECTURE §8).


const BRIEFING_LIMIT := 400
const LINE_LIMIT := 200
const LIST_LIMIT := 900


static func for_turn(_backend: String, case_data, state, agent_id: String, last_line: String) -> String:
	return build(case_data, state, agent_id, last_line)


static func build(case_data, state, _agent_id: String, last_line: String) -> String:
	if case_data == null:
		return ""
	var words: PackedStringArray = PackedStringArray()
	var seen := {}
	for person in people(case_data):
		_add(words, seen, item_text(person, "name"))
	_add(words, seen, field(case_data, "title"))
	_add(words, seen, _clip(field(case_data, "briefing"), BRIEFING_LIMIT))
	for evidence in evidence_rows(case_data):
		var evidence_id := item_text(evidence, "id")
		if not evidence_open(state, evidence_id):
			continue
		_add(words, seen, item_text(evidence, "title"))
		_add(words, seen, _kind(item_text(evidence, "type")))
	_add(words, seen, _clip(last_line, LINE_LIMIT))
	if words.is_empty():
		return ""
	var listed := ", ".join(words)
	if listed.length() > LIST_LIMIT:
		listed = listed.substr(0, LIST_LIMIT)
		var comma := listed.rfind(", ")
		if comma > 0:
			listed = listed.substr(0, comma)
	return GameLanguage.text_in(field(case_data, "language"), "stt_hint") + listed


static func people(case_data) -> Array:
	if case_data is Dictionary:
		var rows = (case_data as Dictionary).get("characters", [])
		return rows if rows is Array else []
	var legacy = case_data.agents
	return legacy if legacy is Array else []


static func evidence_rows(case_data) -> Array:
	if case_data is Dictionary:
		var rows = (case_data as Dictionary).get("evidence", [])
		return rows if rows is Array else []
	var legacy = case_data.evidence
	return legacy if legacy is Array else []


static func evidence_open(state, evidence_id: String) -> bool:
	if state == null or evidence_id == "":
		return false
	if state is Dictionary:
		var opened = (state as Dictionary).get("opened_evidence", [])
		return opened is Array and (opened as Array).has(evidence_id)
	var legacy = state.unlocked_evidence
	return legacy is Array and (legacy as Array).has(evidence_id)


static func field(case_data, key: String) -> String:
	if case_data is Dictionary:
		return str((case_data as Dictionary).get(key, ""))
	match key:
		"title":
			return str(case_data.title)
		"briefing":
			return str(case_data.briefing)
		"language":
			return "ru"
		_:
			return ""


static func item_text(item, key: String) -> String:
	if item is Dictionary:
		return str((item as Dictionary).get(key, ""))
	match key:
		"name":
			return str(item.name)
		"title":
			return str(item.title)
		"id":
			return str(item.id)
		"type":
			return str(item.type)
		_:
			return ""


static func _add(words: PackedStringArray, seen: Dictionary, raw: String) -> void:
	var text := raw.strip_edges()
	if text == "":
		return
	var key := text.to_lower()
	if seen.has(key):
		return
	seen[key] = true
	words.append(text)


static func _clip(raw: String, limit: int) -> String:
	var text := raw.strip_edges()
	if text.length() <= limit:
		return text
	return text.substr(0, limit).strip_edges()


static func _kind(type_name: String) -> String:
	match type_name:
		"place", "scene", "location":
			return "место"
		"object", "item":
			return "предмет"
		"document":
			return "документ"
		_:
			return ""
