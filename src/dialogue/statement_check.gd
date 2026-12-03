class_name StatementCheck
extends RefCounted
## Проверка реплики: какие показания прозвучали. Текст записи пишет автор дела, не модель.


const CONTEXT_LIMIT := 6


static func request(rules: RulesEngine, case_data: Dictionary, state: Dictionary, character_id: String, reply: String, remark: String, player_text: String, model: String, only_ids: Array = []) -> Dictionary:
	var name := ActorPrompt.character_name(case_data, character_id)
	var pair := reply_pair(state, character_id, reply)
	var lines: PackedStringArray = []
	lines.append("Персонаж: %s" % name)
	lines.append("Реплика следователя: %s" % player_text.strip_edges())
	lines.append("Эта реплика персонажа: %s" % str(pair.get("current", "")))
	lines.append("Предыдущая реплика персонажа: %s" % str(pair.get("previous", "")))
	var aside := remark.strip_edges()
	if aside != "":
		lines.append("Ремарка: %s" % aside)
	lines.append("Недавний разговор, только чтобы понять «он» и «там». Засчитывать по нему нельзя:")
	for row in _context(state, character_id):
		lines.append(str(row))
	lines.append("Показания, которые можно засчитать. Это только то, что этому персонажу уже можно знать. Смотри только две реплики выше и пройди весь список, не останавливайся на первом. Если ничего не сказано прямо — пустой список. У показания короткая суть, не полный текст дела.")
	var cards := candidates(rules, state, character_id, only_ids)
	if cards.is_empty():
		lines.append("Новых показаний нет.")
	for card in cards:
		lines.append(_card_line(card))
	lines.append("Улики, которые персонаж может отдать, если в реплике согласился показать, отдать или принести:")
	var hold := _holdable(rules, state, character_id)
	if hold.is_empty():
		lines.append("Таких улик нет.")
	for item in hold:
		lines.append("- %s — %s" % [str(item.get("id", "")), str(item.get("title", ""))])
	lines.append("Ложь, которую он уже говорил и которую мог признать в этой реплике:")
	var lies := _open_lies(rules, state, character_id)
	if lies.is_empty():
		lines.append("Такой лжи нет.")
	for item in lies:
		lines.append("- %s — %s" % [str(item.get("id", "")), str(item.get("text", ""))])
	return {
		"system": PromptCopy.text("check_rules"),
		"user": "\n".join(lines),
		"schema": _schema(),
		"model": model,
		"model_role": "check",
		"timeout_s": 20.0,
		"no_transport_retry": true,
		"temperature": 0.0,
		"max_output_tokens": 2048,
	}


static func read(result: Dictionary) -> Dictionary:
	if not result.get("ok", false):
		return {}
	var body := ReplyCheck.read(result)
	if body.is_empty():
		return {}
	if not body.has("statements") and body.has("items"):
		body["statements"] = body.get("items")
	return body


static func apply(rules: RulesEngine, state: Dictionary, character_id: String, reply: String, payload: Dictionary) -> Dictionary:
	var working := state.duplicate(true)
	var added: Array = []
	var rejected: Array = []
	var verdicts: Array = []
	var allowed := {}
	for card in candidates(rules, working, character_id, []):
		allowed[str(card.get("id", ""))] = card
	var blob := heard_blob(working, character_id, reply)
	for row in _rows(payload.get("statements")):
		var id := str(row.get("id", "")).strip_edges()
		var quote := str(row.get("quote", "")).strip_edges()
		var time_said := str(row.get("time_said", "")).strip_edges()
		var verdict := {
			"id": id,
			"quote": quote,
			"time_said": time_said,
			"fuzzy": row.get("fuzzy") == true,
			"fuzzy_phrase": str(row.get("fuzzy_phrase", "")).strip_edges(),
			"approx_center": str(row.get("approx_center", "")).strip_edges(),
			"accepted": false,
			"reason": "",
		}
		if not allowed.has(id):
			verdict["reason"] = "нет в картине"
			verdicts.append(verdict)
			rejected.append({"id": id, "reason": "нет в картине"})
			continue
		var heard := _heard(quote, time_said, row)
		verdict["time_said"] = str(heard.get("time_said", ""))
		verdict["fuzzy"] = heard.get("fuzzy") == true
		var coverages := {}
		var part_quotes := {}
		for part in _rows(row.get("parts")):
			var part_id := str(part.get("id", "")).strip_edges()
			if part_id == "":
				continue
			coverages[part_id] = _coverage(part.get("coverage", part.get("spoken", "")))
			part_quotes[part_id] = str(part.get("quote", "")).strip_edges()
		heard["part_quotes"] = part_quotes
		var recorded := rules.record_statement(working, character_id, id, _coverage(row.get("core", "")), coverages, blob, heard)
		if recorded.get("added") == true:
			working = recorded.get("state", working)
			added.append(id)
			verdict["accepted"] = true
			verdict["reason"] = str(recorded.get("reason", ""))
		else:
			verdict["reason"] = str(recorded.get("reason", "пусто"))
			if verdict["reason"] != "не сказано" and verdict["reason"] != "суть неполная":
				rejected.append({"id": id, "reason": verdict["reason"]})
		verdicts.append(verdict)
	var opened: Array = []
	var feed: Array = []
	var hold := {}
	for item in _holdable(rules, working, character_id):
		hold[str(item.get("id", ""))] = true
	var evidence_ids: Array = []
	for raw in _strings(payload.get("handover")) + _strings(payload.get("consent")):
		var evidence_id := str(raw).strip_edges()
		if evidence_id == "" or evidence_ids.has(evidence_id):
			continue
		if not hold.has(evidence_id):
			rejected.append({"id": evidence_id, "reason": "улику нельзя отдать"})
			continue
		evidence_ids.append(evidence_id)
	if not evidence_ids.is_empty():
		var given := rules.give(working, character_id, evidence_ids)
		working = given.get("state", working)
		opened = given.get("opened", [])
		for evidence_id in given.get("rejected", []):
			rejected.append({"id": str(evidence_id), "reason": "улика не открылась"})
		feed.append_array(given.get("feed", []))
	var lies := {}
	for item in _open_lies(rules, working, character_id):
		lies[str(item.get("id", ""))] = true
	var confessed: Array = []
	for raw in _strings(payload.get("confessed")):
		var layer_id := str(raw).strip_edges()
		if lies.has(layer_id):
			confessed.append(layer_id)
		elif layer_id != "":
			rejected.append({"id": layer_id, "reason": "эту ложь он не говорил"})
	if not confessed.is_empty():
		var told := rules.confess(working, character_id, confessed)
		working = told.get("state", working)
		feed.append_array(told.get("feed", []))
	for key in ["heard_statements", "notebook", "player_notes", "opened_evidence", "characters", "badges"]:
		if working.has(key):
			state[key] = working[key]
	return {
		"state": state,
		"added": added,
		"opened": opened,
		"feed": feed,
		"rejected": rejected,
		"verdicts": verdicts,
	}


static func candidates(rules: RulesEngine, state: Dictionary, character_id: String, only_ids: Array) -> Array:
	var limit := {}
	for item in only_ids:
		var id := str(item).strip_edges()
		if id != "":
			limit[id] = true
	var book: Dictionary = state.get("notebook", {}) if state.get("notebook") is Dictionary else {}
	var found: Array = []
	for statement_id in rules.visible_statement_ids(state, character_id):
		var id := str(statement_id)
		if not limit.is_empty() and not limit.has(id):
			continue
		if _complete(rules, book, id):
			continue
		found.append(_candidate(rules, id))
	return found


static func similar(rules: RulesEngine, state: Dictionary, character_id: String, note: String) -> Array:
	var left := _words(note)
	if left.is_empty():
		return []
	var book: Dictionary = state.get("notebook", {}) if state.get("notebook") is Dictionary else {}
	var found: Array = []
	for card in candidates(rules, state, character_id, []):
		var id := str(card.get("id", ""))
		var entry: Dictionary = book.get(id, {}) if book.get(id) is Dictionary else {}
		if str(entry.get("core", "")) == "full":
			continue
		var blob := "%s %s" % [str(card.get("text", "")), _part_blob(card)]
		var right := _words(blob)
		if _jaccard(left, right) >= 0.34 or _distinctive(note, card):
			found.append(id)
	return found


static func denial_lines(state: Dictionary, character_id: String, player_text: String) -> PackedStringArray:
	var lines := PackedStringArray()
	var notes = state.get("player_notes", [])
	if notes is not Array:
		return lines
	var left := _words(player_text)
	for row in notes:
		if not (row is Dictionary):
			continue
		if str((row as Dictionary).get("character_id", "")) != character_id:
			continue
		var text := str((row as Dictionary).get("text", "")).strip_edges()
		if text == "" or _jaccard(left, _words(text)) < 0.34:
			continue
		lines.append("Игрок опирается на свою запись, которой нет в деле: «%s». Не подтверждай эти слова. Отрицай или отмахнись." % text)
	return lines


## Журнал проверки больше не разбирает текст записи: его пишет автор дела.
static func audit(_rules: RulesEngine, _entry: String, _reply: String) -> PackedStringArray:
	return PackedStringArray()


static func retryable(error: String) -> bool:
	return error == "offline" or error == "timeout" or error == "rate_limited" or error == "overloaded" or error == "unavailable" or error == "server"


static func reply_pair(state: Dictionary, character_id: String, current: String) -> Dictionary:
	var logged: Array = []
	var characters: Dictionary = state.get("characters", {}) if state.get("characters") is Dictionary else {}
	var card: Dictionary = characters.get(character_id, {}) if characters.get(character_id) is Dictionary else {}
	var log: Array = card.get("log", []) if card.get("log") is Array else []
	for entry in log:
		if not (entry is Dictionary):
			continue
		if str((entry as Dictionary).get("kind", "")) != "reply":
			continue
		var text := str((entry as Dictionary).get("text", "")).strip_edges()
		if text != "":
			logged.append(text)
	var now := current.strip_edges()
	var previous := ""
	if not logged.is_empty() and str(logged[logged.size() - 1]) == now:
		if logged.size() >= 2:
			previous = str(logged[logged.size() - 2])
	elif not logged.is_empty():
		previous = str(logged[logged.size() - 1])
	if previous == "":
		previous = "её ещё не было"
	if now == "":
		now = "её ещё не было"
	return {"current": now, "previous": previous}


static func heard_blob(state: Dictionary, character_id: String, current: String) -> String:
	var pair := reply_pair(state, character_id, current)
	var parts: PackedStringArray = []
	var previous := str(pair.get("previous", ""))
	var now := str(pair.get("current", ""))
	if previous != "" and previous != "её ещё не было":
		parts.append(previous)
	if now != "" and now != "её ещё не было":
		parts.append(now)
	var extra := current.strip_edges()
	if extra != "" and extra != now and not parts.has(extra):
		parts.append(extra)
	return "\n".join(parts)


static func _candidate(rules: RulesEngine, statement_id: String) -> Dictionary:
	var parts: Array = []
	for part in rules.statement_parts(statement_id):
		if part is Dictionary:
			parts.append({
				"id": str((part as Dictionary).get("id", "")),
				"name": str((part as Dictionary).get("name", "")),
				"type": str((part as Dictionary).get("type", "")),
				"value": str((part as Dictionary).get("value", "")),
			})
	return {
		"id": statement_id,
		"text": rules.statement_quote(statement_id),
		"essence": rules.statement_essence(statement_id),
		"parts": parts,
	}


static func _card_line(card: Dictionary) -> String:
	var essence := str(card.get("essence", "")).strip_edges()
	if essence == "":
		essence = str(card.get("text", "")).strip_edges()
	var bits: PackedStringArray = ["- %s — %s" % [str(card.get("id", "")), essence]]
	var parts: PackedStringArray = []
	for part in card.get("parts", []):
		if part is Dictionary:
			parts.append("%s (%s, %s)" % [str((part as Dictionary).get("id", "")), str((part as Dictionary).get("name", "")), str((part as Dictionary).get("type", ""))])
	if not parts.is_empty():
		bits.append("  части: %s" % ", ".join(parts))
	return "\n".join(bits)


static func _complete(rules: RulesEngine, book: Dictionary, statement_id: String) -> bool:
	var entry = book.get(statement_id, {})
	if entry is not Dictionary:
		return false
	if str((entry as Dictionary).get("core", "")) != "full":
		return false
	var parts: Dictionary = (entry as Dictionary).get("parts", {}) if (entry as Dictionary).get("parts") is Dictionary else {}
	for part in rules.statement_parts(statement_id):
		if part is Dictionary and str(parts.get(str((part as Dictionary).get("id", "")), "none")) != "full":
			return false
	if rules.case_clock_of(statement_id) >= 0 and (entry as Dictionary).get("time_exact") != true and str((entry as Dictionary).get("spoken", "none")) != "fuzzy":
		var times = (entry as Dictionary).get("times", [])
		if not (times is Array) or (times as Array).is_empty():
			return false
	return true


static func _holdable(rules: RulesEngine, state: Dictionary, character_id: String) -> Array:
	var found: Array = []
	var seen := {}
	for raw in rules.world(state, character_id):
		if not (raw is Dictionary):
			continue
		var item := raw as Dictionary
		if str(item.get("role", "")) != "truth" or str(item.get("kind", "")) != "fact":
			continue
		var holder = item.get("holder")
		if holder is not Dictionary or (holder as Dictionary).get("opened") == true:
			continue
		var evidence_id := str((holder as Dictionary).get("id", ""))
		if evidence_id == "" or seen.has(evidence_id):
			continue
		seen[evidence_id] = true
		found.append({"id": evidence_id, "title": str((holder as Dictionary).get("title", ""))})
	return found


static func _open_lies(rules: RulesEngine, state: Dictionary, character_id: String) -> Array:
	var found: Array = []
	var characters: Dictionary = state.get("characters", {}) if state.get("characters") is Dictionary else {}
	var card: Dictionary = characters.get(character_id, {}) if characters.get(character_id) is Dictionary else {}
	var removed: Array = card.get("removed_layers", []) if card.get("removed_layers") is Array else []
	var done: Array = card.get("confessed", []) if card.get("confessed") is Array else []
	for layer_id in removed:
		var id := str(layer_id)
		if done.has(id) or not rules.lie_spoken(state, id):
			continue
		var body := rules.layer_body(id)
		var legend: Dictionary = body.get("legend", {}) if body.get("legend") is Dictionary else {}
		found.append({"id": id, "text": str(legend.get("text", ""))})
	return found


static func _context(state: Dictionary, character_id: String) -> PackedStringArray:
	var lines := PackedStringArray()
	var characters: Dictionary = state.get("characters", {}) if state.get("characters") is Dictionary else {}
	var card: Dictionary = characters.get(character_id, {}) if characters.get(character_id) is Dictionary else {}
	var log: Array = card.get("log", []) if card.get("log") is Array else []
	var picked: Array = []
	for entry in log:
		if not (entry is Dictionary):
			continue
		var kind := str((entry as Dictionary).get("kind", ""))
		if kind != "player" and kind != "reply":
			continue
		var text := str((entry as Dictionary).get("text", "")).strip_edges()
		if text == "":
			continue
		var who := "Следователь" if kind == "player" else "Персонаж"
		picked.append("%s: %s" % [who, text])
	var start := maxi(picked.size() - CONTEXT_LIMIT, 0)
	for index in range(start, picked.size()):
		lines.append(str(picked[index]))
	if lines.is_empty():
		lines.append("Разговора ещё не было.")
	return lines


static func _schema() -> Dictionary:
	var coverage := {"type": "string", "enum": ["none", "partial", "full"]}
	return {
		"type": "object",
		"properties": {
			"statements": {
				"type": "array",
				"items": {
					"type": "object",
					"properties": {
						"id": {"type": "string"},
						"core": coverage,
						"parts": {
							"type": "array",
							"items": {
								"type": "object",
								"properties": {
									"id": {"type": "string"},
									"coverage": coverage,
									"quote": {"type": "string"},
								},
								"required": ["id", "coverage", "quote"],
							},
						},
						"quote": {"type": "string"},
						"time_said": {"type": "string"},
						"fuzzy": {"type": "boolean"},
						"fuzzy_phrase": {"type": "string"},
						"approx_center": {"type": "string"},
					},
					"required": ["id", "core", "parts", "quote", "time_said", "fuzzy", "fuzzy_phrase", "approx_center"],
				},
			},
			"handover": {"type": "array", "items": {"type": "string"}},
			"consent": {"type": "array", "items": {"type": "string"}},
			"confessed": {"type": "array", "items": {"type": "string"}},
		},
		"required": ["statements", "handover", "consent", "confessed"],
	}


static func _heard(quote: String, time_said: String, row: Dictionary) -> Dictionary:
	var heard := {
		"quote": quote,
		"time_said": time_said,
		"fuzzy": row.get("fuzzy") == true,
		"fuzzy_phrase": str(row.get("fuzzy_phrase", "")).strip_edges(),
		"approx_center": str(row.get("approx_center", "")).strip_edges(),
	}
	var parsed := SpokenTime.read_spoken(quote)
	var kind := str(parsed.get("kind", "none"))
	if kind == "exact":
		heard["time_said"] = str(parsed.get("clock", ""))
		heard["fuzzy"] = false
		heard["fuzzy_phrase"] = ""
		heard["approx_center"] = ""
	elif kind == "vague":
		heard["time_said"] = ""
		heard["fuzzy"] = true
		heard["fuzzy_phrase"] = str(parsed.get("phrase", ""))
		heard["approx_center"] = str(parsed.get("center", ""))
	elif kind == "interval":
		heard["time_said"] = ""
		heard["fuzzy"] = false
		heard["interval"] = true
		heard["time_from"] = str(parsed.get("from", ""))
		heard["time_to"] = str(parsed.get("to", ""))
		heard["fuzzy_phrase"] = str(parsed.get("phrase", ""))
	return heard


static func _coverage(value) -> String:
	var text := str(value).strip_edges().to_lower()
	if text == "full" or text == "partial" or text == "none":
		return text
	if text == "yes" or text == "да" or text == "true":
		return "full"
	return "none"


static func _rows(value) -> Array:
	return value if value is Array else []


static func _strings(value) -> Array:
	var found: Array = []
	if value is Array:
		for item in value:
			found.append(str(item))
	elif str(value).strip_edges() != "":
		found.append(str(value))
	return found


static func _part_blob(card: Dictionary) -> String:
	var bits: PackedStringArray = []
	for part in card.get("parts", []):
		if part is Dictionary:
			bits.append(str((part as Dictionary).get("value", "")))
			bits.append(str((part as Dictionary).get("name", "")))
	return " ".join(bits)


static func _distinctive(note: String, card: Dictionary) -> bool:
	var hay := note.to_lower()
	var core := _words(str(card.get("text", "")))
	var shared := false
	for word in _words(note):
		if core.has(word):
			shared = true
			break
	if not shared:
		return false
	for part in card.get("parts", []):
		if not (part is Dictionary):
			continue
		var value := str((part as Dictionary).get("value", "")).strip_edges().to_lower()
		if value.length() >= 4 and hay.contains(value):
			return true
	return false


static func _words(text: String) -> Dictionary:
	var found := {}
	var current := ""
	var lower := text.to_lower()
	for index in lower.length() + 1:
		var ch := "" if index == lower.length() else lower.substr(index, 1)
		if ch != "" and ch.to_lower() != ch.to_upper():
			current += ch
		elif current != "":
			if current.length() >= 4:
				found[current] = true
			current = ""
	return found


static func _jaccard(left: Dictionary, right: Dictionary) -> float:
	if left.is_empty() or right.is_empty():
		return 0.0
	var shared := 0
	for word in left.keys():
		if right.has(word):
			shared += 1
	var total := left.size() + right.size() - shared
	if total <= 0:
		return 0.0
	return float(shared) / float(total)
