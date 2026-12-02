class_name StatementCheck
extends RefCounted
## Проверка реплики: ядро и части показаний, улика, признание. Сеть запускает партия, не ход.


const CONTEXT_LIMIT := 6
const HOUR_WORDS := {
	"час": [1, 13],
	"первого": [1, 13],
	"два": [2, 14],
	"двух": [2, 14],
	"три": [3, 15],
	"трех": [3, 15],
	"трёх": [3, 15],
	"четыре": [4, 16],
	"четырех": [4, 16],
	"четырёх": [4, 16],
	"пять": [5, 17],
	"пяти": [5, 17],
	"шесть": [6, 18],
	"шести": [6, 18],
	"семь": [7, 19],
	"семи": [7, 19],
	"восемь": [8, 20],
	"восьми": [8, 20],
	"девять": [9, 21],
	"девяти": [9, 21],
	"десять": [10, 22],
	"десяти": [10, 22],
	"одиннадцать": [11, 23],
	"одиннадцати": [11, 23],
	"двенадцать": [0, 12],
	"двенадцати": [0, 12],
}


static func request(rules: RulesEngine, case_data: Dictionary, state: Dictionary, character_id: String, reply: String, remark: String, player_text: String, model: String, only_ids: Array = []) -> Dictionary:
	var name := ActorPrompt.character_name(case_data, character_id)
	var lines: PackedStringArray = []
	lines.append("Персонаж: %s" % name)
	lines.append("Реплика следователя: %s" % player_text.strip_edges())
	lines.append("Реплика персонажа: %s" % reply.strip_edges())
	var aside := remark.strip_edges()
	if aside != "":
		lines.append("Ремарка: %s" % aside)
	lines.append("Недавний разговор:")
	for row in _context(state, character_id):
		lines.append(str(row))
	lines.append("Показания, которые можно засчитать. Отмечай только то, что сказано в ЭТОЙ реплике, и только у своего показания.")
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
	var allowed := {}
	for card in candidates(rules, working, character_id, []):
		allowed[str(card.get("id", ""))] = card
	for row in _rows(payload.get("statements")):
		var id := str(row.get("id", "")).strip_edges()
		if not allowed.has(id):
			rejected.append({"id": id, "reason": "нет в картине"})
			continue
		var coverages := {}
		for part in _rows(row.get("parts")):
			coverages[str(part.get("id", "")).strip_edges()] = _coverage(part.get("coverage", part.get("spoken", "")))
		var entry := sanitize(rules, str(row.get("entry", "")), reply)
		var recorded := rules.record_statement(working, character_id, id, _coverage(row.get("core", "")), coverages, entry, reply)
		if recorded.get("added") == true:
			working = recorded.get("state", working)
			added.append(id)
		else:
			rejected.append({"id": id, "reason": str(recorded.get("reason", "пусто"))})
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


static func sanitize(rules: RulesEngine, entry: String, reply: String) -> String:
	var text := entry.strip_edges()
	if text == "":
		return ""
	var clock := RegEx.new()
	clock.compile("(\\d{1,2})[:.](\\d{2})")
	var from := 0
	var cuts: Array = []
	while true:
		var hit := clock.search(text, from)
		if hit == null:
			break
		var mark := hit.get_string()
		if not _clock_allowed(mark, int(hit.get_string(1)), reply):
			cuts.append(mark)
		from = hit.get_end()
	for mark in cuts:
		text = text.replace(str(mark), "")
	var names: Array = []
	for name in rules.known_names():
		names.append(name)
	names.sort_custom(func(a, b): return str(a).length() > str(b).length())
	for name in names:
		var word := str(name).strip_edges()
		if word.length() < 3:
			continue
		if text.to_lower().contains(word.to_lower()) and not _name_allowed(rules, word, reply):
			text = _drop_word(text, word)
	return _spaces(text)


static func audit(rules: RulesEngine, entry: String, reply: String) -> PackedStringArray:
	var problems := PackedStringArray()
	var clean := sanitize(rules, entry, reply)
	if _spaces(entry).to_lower() != clean.to_lower() and entry.strip_edges() != "":
		problems.append("в записи есть имя или время, которого нет в реплике")
	return problems


static func retryable(error: String) -> bool:
	return error == "offline" or error == "timeout" or error == "rate_limited" or error == "overloaded" or error == "unavailable" or error == "server"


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
	return {"id": statement_id, "text": rules.statement_quote(statement_id), "parts": parts}


static func _card_line(card: Dictionary) -> String:
	var bits: PackedStringArray = ["- %s. Ядро: %s" % [str(card.get("id", "")), str(card.get("text", ""))]]
	for part in card.get("parts", []):
		if part is Dictionary:
			bits.append("  часть %s (%s, %s): %s" % [str((part as Dictionary).get("id", "")), str((part as Dictionary).get("name", "")), str((part as Dictionary).get("type", "")), str((part as Dictionary).get("value", ""))])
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
								},
								"required": ["id", "coverage"],
							},
						},
						"entry": {"type": "string"},
					},
					"required": ["id", "core", "parts", "entry"],
				},
			},
			"handover": {"type": "array", "items": {"type": "string"}},
			"consent": {"type": "array", "items": {"type": "string"}},
			"confessed": {"type": "array", "items": {"type": "string"}},
		},
		"required": ["statements", "handover", "consent", "confessed"],
	}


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


static func _clock_allowed(mark: String, hour: int, reply: String) -> bool:
	if reply.contains(mark):
		return true
	var wanted := hour % 24
	for spelled in _spelled_hours(reply):
		if int(spelled) == wanted:
			return true
	return false


static func _spelled_hours(reply: String) -> Array:
	var found: Array = []
	var words := _letter_words(reply.to_lower())
	for word in words:
		if HOUR_WORDS.has(word):
			for hour in HOUR_WORDS[word]:
				found.append(int(hour))
	return found


static func _letter_words(text: String) -> Array:
	var found: Array = []
	var current := ""
	for index in text.length() + 1:
		var ch := "" if index == text.length() else text.substr(index, 1)
		if ch != "" and ch.to_lower() != ch.to_upper():
			current += ch
		elif current != "":
			found.append(current)
			current = ""
	return found


static func _name_allowed(rules: RulesEngine, name: String, reply: String) -> bool:
	if _has_word(reply, name) or reply.to_lower().contains(name.to_lower()):
		return true
	var needle := name.to_lower()
	for group in rules.alias_groups():
		if not (group is Array):
			continue
		var mine := false
		for alias in group:
			var word := str(alias).to_lower()
			if word == needle or word.contains(needle):
				mine = true
				break
		if not mine:
			continue
		for alias in group:
			if _has_word(reply, str(alias)):
				return true
	return false


static func _has_word(text: String, word: String) -> bool:
	var needle := word.strip_edges().to_lower()
	if needle == "":
		return false
	var lower := text.to_lower()
	var from := 0
	while true:
		var at := lower.find(needle, from)
		if at < 0:
			return false
		var before_ok := at == 0 or not _is_letter(lower.substr(at - 1, 1))
		var after := at + needle.length()
		var after_ok := after >= lower.length() or not _is_letter(lower.substr(after, 1))
		if before_ok and after_ok:
			return true
		from = at + needle.length()
	return false


static func _is_letter(ch: String) -> bool:
	return ch != "" and ch.to_lower() != ch.to_upper()


static func _drop_word(text: String, word: String) -> String:
	var pattern := RegEx.new()
	var escaped := word.replace("\\", "\\\\")
	if pattern.compile("(?i)%s" % escaped) != OK:
		return text
	return pattern.sub(text, "", true)


static func _spaces(text: String) -> String:
	var out := ""
	var spaced := false
	for index in text.length():
		var ch := text.substr(index, 1)
		if ch == " " or ch == "\n" or ch == "\t" or ch == "\r":
			if not spaced and out != "":
				out += " "
			spaced = true
		else:
			spaced = false
			out += ch
	return out.strip_edges().trim_prefix(",").trim_prefix(".").strip_edges()
