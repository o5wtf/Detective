class_name ProbeReport
extends RefCounted
## Отчёт проверки живости: оценка, худшие реплики, сравнение с прошлым. Без сети и без ключа.


const CATEGORIES: PackedStringArray = ["case", "life", "anachronism", "pressure", "trap", "memory", "guarded"]
const RATE_CAP_S := 60.0


static func questions_for(pack: Dictionary, character_id: String) -> Array:
	var rows: Array = []
	var people: Dictionary = pack.get("characters", {}) if pack.get("characters") is Dictionary else {}
	var own = people.get(character_id, [])
	if own is Array:
		rows.append_array(own)
	var shared = pack.get("shared", [])
	if shared is Array:
		rows.append_array(shared)
	return rows


static func check_pack(pack: Dictionary, character_ids: Array) -> String:
	for character_id in character_ids:
		var rows := questions_for(pack, str(character_id))
		if rows.size() < 20 or rows.size() > 30:
			return "%s: вопросов %d, нужно от 20 до 30" % [str(character_id), rows.size()]
		var have := {}
		var life := ""
		for row in rows:
			if row is not Dictionary:
				return "%s: вопрос не объект" % str(character_id)
			var category := str((row as Dictionary).get("category", ""))
			var text := str((row as Dictionary).get("text", "")).strip_edges()
			if category == "" or text == "":
				return "%s: у вопроса нет категории или текста" % str(character_id)
			have[category] = true
			if category == "life":
				life += " " + text
		for category in CATEGORIES:
			if not have.has(category):
				return "%s: нет категории %s" % [str(character_id), category]
		if not life.contains("А дальше?") or not life.contains("Почему?"):
			return "%s: в вопросах о жизни нет «А дальше?» и «Почему?»" % str(character_id)
	return ""


static func assess(name: String, turns: Array, verdict: Dictionary) -> Dictionary:
	var issues: Array = []
	var seen := {}
	for row in _verdict_issues(verdict):
		_keep(issues, seen, row)
	for row in _repeats(turns):
		_keep(issues, seen, row)
	if issues.size() > 5:
		issues = issues.slice(0, 5)
	return {"name": name, "score": _score(verdict, issues), "issues": issues}


static func rate_wait(attempt: int, retry_after: float) -> float:
	if retry_after > 0.0:
		return minf(retry_after, RATE_CAP_S)
	var pause := 2.0
	for _step in maxi(attempt, 0):
		pause = minf(pause * 2.0, RATE_CAP_S)
	return pause


static func parse_args(args: PackedStringArray) -> Dictionary:
	var character_id := ""
	var pause := 1.0
	var index := 0
	while index < args.size():
		var token := str(args[index]).strip_edges()
		if token == "--character" or token == "--who":
			index += 1
			if index < args.size():
				character_id = str(args[index]).strip_edges()
		elif token.begins_with("--character="):
			character_id = token.trim_prefix("--character=").strip_edges()
		elif token == "--pause":
			index += 1
			if index < args.size() and str(args[index]).is_valid_float():
				pause = float(args[index])
		elif token.begins_with("--pause=") and token.trim_prefix("--pause=").is_valid_float():
			pause = float(token.trim_prefix("--pause="))
		index += 1
	return {"character": character_id, "pause": maxf(pause, 0.0)}


static func document(model: String, requests: int, usd: float, characters: Array, previous: Dictionary, note: String = "") -> String:
	var lines: PackedStringArray = [
		"# Проверка живости диалогов",
		"",
		"Модель: %s" % model,
		"Запросов: %d" % requests,
		"Стоимость прогона: %s" % SpendMeter.format_usd(usd),
		"",
	]
	if note.strip_edges() != "":
		lines.append(note.strip_edges())
		lines.append("")
	for row in characters:
		if row is not Dictionary:
			continue
		var body := row as Dictionary
		lines.append("## %s — %d/10" % [str(body.get("name", "")), int(body.get("score", 1))])
		lines.append("")
		var issues: Array = body.get("issues", []) if body.get("issues") is Array else []
		if issues.is_empty():
			lines.append("Худших реплик судья не отметил.")
			lines.append("")
			continue
		lines.append("Худшие реплики:")
		for issue in issues:
			if issue is not Dictionary:
				continue
			lines.append("- Вопрос: «%s»" % str((issue as Dictionary).get("question", "")))
			lines.append("  Ответ: «%s»" % str((issue as Dictionary).get("reply", "")))
			lines.append("  Почему: %s" % str((issue as Dictionary).get("reason", "")))
		lines.append("")
	lines.append("## Сравнение с прошлым отчётом")
	lines.append("")
	if previous.is_empty():
		lines.append("Прошлого отчёта нет — сравнивать не с чем.")
	else:
		for row in characters:
			if row is not Dictionary:
				continue
			var name := str((row as Dictionary).get("name", ""))
			var now := int((row as Dictionary).get("score", 1))
			if previous.has(name):
				lines.append("- %s: было %d, стало %d" % [name, int(previous[name]), now])
			else:
				lines.append("- %s: в прошлом отчёте не было, стало %d" % [name, now])
	lines.append("")
	return "\n".join(lines)


static func scores_from_markdown(text: String) -> Dictionary:
	var found := {}
	var pattern := RegEx.new()
	if pattern.compile("(?m)^## (.+) — (\\d+)/10\\s*$") != OK:
		return found
	for match in pattern.search_all(text):
		found[str(match.get_string(1)).strip_edges()] = int(match.get_string(2))
	return found


static func _score(verdict: Dictionary, issues: Array) -> int:
	var raw = verdict.get("score", null)
	if raw != null and str(raw).is_valid_int():
		return clampi(int(raw), 1, 10)
	return clampi(10 - issues.size(), 1, 10)


static func _verdict_issues(verdict: Dictionary) -> Array:
	var found: Array = []
	var rows = verdict.get("issues", [])
	if rows is not Array:
		return found
	for row in rows:
		if row is not Dictionary:
			continue
		var question := str((row as Dictionary).get("question", "")).strip_edges()
		var reason := str((row as Dictionary).get("reason", "")).strip_edges()
		if question == "" or reason == "":
			continue
		found.append({
			"question": question,
			"reply": str((row as Dictionary).get("reply", "")).strip_edges(),
			"reason": reason,
		})
	return found


static func _repeats(turns: Array) -> Array:
	var found: Array = []
	var remarks := {}
	var replies := {}
	for row in turns:
		if row is not Dictionary:
			continue
		var question := str((row as Dictionary).get("question", "")).strip_edges()
		var reply := str((row as Dictionary).get("text", "")).strip_edges()
		var remark := ReplyCheck.shown_remark(str((row as Dictionary).get("remark", "")))
		if remark != "":
			if remarks.has(remark):
				found.append({"question": question, "reply": reply, "reason": "повтор ремарки"})
			remarks[remark] = true
		if reply != "":
			if replies.has(reply):
				found.append({"question": question, "reply": reply, "reason": "повтор реплики"})
			replies[reply] = true
	return found


static func _keep(issues: Array, seen: Dictionary, row: Dictionary) -> void:
	var key := "%s|%s" % [str(row.get("question", "")), str(row.get("reason", ""))]
	if seen.has(key):
		return
	seen[key] = true
	issues.append(row)
