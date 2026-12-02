class_name ActorMarks
extends RefCounted
## Проверка отметок voiced и gives_evidence (AI_PROTOCOL §5.2) и забытое согласие (§4.5).
## Меняет переданное состояние: блокнот, улики, pending_gives. Реплику не трогает.


static func apply(rules: RulesEngine, state: Dictionary, character_id: String, data: Dictionary) -> Dictionary:
	var labels := ActorPrompt.label_map(rules, state, character_id)
	var by_id := {}
	for raw in rules.world(state, character_id):
		if raw is Dictionary:
			by_id[str((raw as Dictionary).get("id", ""))] = raw
	var important := {}
	for statement_id in rules.visible_statement_ids(state, character_id):
		important[str(statement_id)] = true
	var voiced_ids: Array = []
	var evidence_ids: Array = []
	var accepted_gives: Array = []
	var rejected: Array = []
	var seen_voice := {}
	for label in _labels(data.get("voiced")):
		if seen_voice.has(label):
			continue
		seen_voice[label] = true
		var id := str(labels.get(label, ""))
		if id == "":
			_reject(rejected, label, "voiced", "нет в картине")
			continue
		var item: Dictionary = by_id.get(id, {})
		if str(item.get("role", "")) == "hidden":
			_reject(rejected, label, "voiced", "скрытая легенда")
			continue
		if important.has(id):
			voiced_ids.append(id)
		else:
			_reject(rejected, label, "voiced", "не важно для блокнота")
	var seen_give := {}
	for label in _labels(data.get("gives_evidence")):
		if seen_give.has(label):
			continue
		seen_give[label] = true
		var id := str(labels.get(label, ""))
		if id == "":
			_reject(rejected, label, "gives_evidence", "нет в картине")
			continue
		var item: Dictionary = by_id.get(id, {})
		if str(item.get("role", "")) != "truth" or str(item.get("kind", "")) != "fact":
			_reject(rejected, label, "gives_evidence", "не факт")
			continue
		var holder = item.get("holder")
		if holder is not Dictionary or str((holder as Dictionary).get("id", "")) == "":
			_reject(rejected, label, "gives_evidence", "нет улики")
			continue
		if (holder as Dictionary).get("opened") == true:
			_reject(rejected, label, "gives_evidence", "уже у следователя")
			continue
		evidence_ids.append(str((holder as Dictionary).get("id", "")))
		accepted_gives.append(label)
	var working: Dictionary = state.duplicate(true)
	var heard := rules.hear(working, character_id, voiced_ids)
	working = heard.get("state", working)
	var given := rules.give(working, character_id, evidence_ids)
	working = given.get("state", working)
	var pending: Array = []
	if accepted_gives.is_empty():
		pending = _consent(rules, working, character_id, str(data.get("reply", "")), str(data.get("remark", "")))
	_set_pending(working, character_id, pending)
	for key in ["heard_statements", "opened_evidence", "characters"]:
		if working.has(key):
			state[key] = working[key]
	return {
		"added": heard.get("added", []),
		"opened": given.get("opened", []),
		"rejected": rejected,
		"feed": given.get("feed", []),
		"pending": pending,
	}


static func _consent(rules: RulesEngine, state: Dictionary, character_id: String, reply: String, remark: String) -> Array:
	var blob := "%s %s" % [reply, remark]
	var found: Array = []
	for raw in rules.world(state, character_id):
		if not (raw is Dictionary):
			continue
		var item := raw as Dictionary
		if str(item.get("role", "")) != "truth" or str(item.get("kind", "")) != "fact":
			continue
		var holder = item.get("holder")
		if holder is not Dictionary:
			continue
		if (holder as Dictionary).get("opened") == true:
			continue
		var evidence_id := str((holder as Dictionary).get("id", ""))
		if evidence_id == "" or found.has(evidence_id):
			continue
		var title := str((holder as Dictionary).get("title", ""))
		var fact := str(item.get("text", ""))
		if mentions(blob, title) or mentions(blob, fact):
			found.append(evidence_id)
	return found


static func mentions(blob: String, source: String) -> bool:
	var hay := blob.to_lower()
	for word in _words(source.to_lower()):
		if word.length() < 4:
			continue
		var stem_len := 4 if word.length() < 6 else 5
		if hay.contains(word.substr(0, stem_len)):
			return true
	return false


static func _words(text: String) -> PackedStringArray:
	var found := PackedStringArray()
	var current := ""
	for index in text.length() + 1:
		var ch := "" if index == text.length() else text.substr(index, 1)
		var letter := ch != "" and ch.to_lower() != ch.to_upper()
		if letter:
			current += ch
		elif current != "":
			found.append(current)
			current = ""
	return found


static func _set_pending(state: Dictionary, character_id: String, pending: Array) -> void:
	var characters: Dictionary = state.get("characters", {}) if state.get("characters") is Dictionary else {}
	var card = characters.get(character_id, {})
	if card is not Dictionary:
		return
	(card as Dictionary)["pending_gives"] = pending.duplicate()
	characters[character_id] = card
	state["characters"] = characters


static func _labels(value: Variant) -> Array:
	var found: Array = []
	if value is Array:
		for item in value:
			var label := str(item).strip_edges()
			if label.length() > 40:
				label = label.substr(0, 40)
			if label != "":
				found.append(label)
	return found


static func _reject(rejected: Array, label: String, field: String, reason: String) -> void:
	rejected.append({"mark": label, "field": field, "reason": reason})
