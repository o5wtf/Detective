class_name CaseRules
extends RefCounted
## Структура дела v2, DATA_MODEL §6.1. Тексты ошибок совпадают с tools/check_case_v2.py.

const EMOTIONS := ["calm", "neutral", "nervous", "scared", "sad", "angry", "controlled", "contemptuous", "confused", "guilty", "pleased"]
const STEPS := ["relaxed", "wary", "wound_up", "on_edge", "breakdown"]
const COMPOSURE := ["iron", "firm", "medium", "fragile"]
const OPENNESS := ["closed", "reserved", "ordinary", "talkative", "chatty"]
const OPENNESS_HINT := "Открытость задана не из списка. Замкнутый — о себе не говорит, отрезает. Сдержанный — коротко и неохотно, сам переводит тему. Обычный — по существу, без лишних подробностей. Разговорчивый — охотно, с историями, к делу сам не сворачивает. Болтливый — сам уходит в свои истории даже на вопросы о деле, коротко."

var issues: Array = []
var skipped := false
var data: Dictionary = {}
var ids := {}
var elem := {}
var statements := {}
var layers := {}
var chars := {}
var evidence := {}
var t1 := 0
var t2 := 0
var window_ok := false
var _rel_pending: Array = []
var _id_re := RegEx.new()
var _time_re := RegEx.new()
var _voice_re := RegEx.new()


func check(raw: Dictionary, file_id: String = "") -> Array:
	data = raw
	if not raw.has("schema_version"):
		skipped = true
		return issues
	_id_re.compile("^[a-z][a-z0-9_]*$")
	_time_re.compile("^(?:(\\d+) )?(\\d{2}):(\\d{2})$")
	_voice_re.compile("^[A-Za-z]{2,32}$")
	var version = raw.get("schema_version")
	if not _is_number(version) or not is_equal_approx(float(version), 2.0):
		_add("schema", "Дело", "Неизвестная версия формата дела")
	if raw.has("language") and raw.get("language") != "ru":
		_add("language", "Дело", "Язык «%s» игра не поддерживает. Сейчас можно только «ru»." % str(raw.get("language")))
	if _need_string(raw, "id", "Дело", "идентификатор") and not _id_ok(str(raw.get("id"))):
		_add("bad_id", "Дело", "Идентификатор «%s» записан неверно" % str(raw.get("id")))
	elif _need_present_string(raw, "id") and file_id != "" and str(raw.get("id")) != file_id and _id_ok(str(raw.get("id"))):
		_add("file_id", "Дело", "Имя файла не совпадает с идентификатором дела")
	_need_string(raw, "title", "Дело", "название")
	_need_string(raw, "briefing", "Дело", "брифинг")
	_need_string(raw, "atmosphere", "Дело", "атмосфера", true)
	if raw.has("world") and typeof(raw.get("world")) != TYPE_STRING:
		_add("world", "Дело", "Мир дела должен быть текстом")
	_investigator(raw.get("investigator"))
	_window(raw.get("time_window"), raw.has("time_window"))
	var characters = raw.get("characters", null)
	if not (characters is Array) or (characters as Array).is_empty():
		if not raw.has("characters"):
			_add("missing", "Дело", "Не заполнено обязательное поле «персонажи»")
		elif not (characters is Array):
			_add("bad_type", "Дело", "Поле «персонажи» другого типа")
		else:
			_add("characters", "Дело", "В деле нет персонажей")
		characters = []
	for ch in characters:
		if ch is Dictionary:
			_character(ch)
		else:
			_add("bad_type", "Дело", "Поле «персонажи» другого типа")
	for pending in _rel_pending:
		var where := str(pending[0])
		for row in pending[1]:
			if not (row is Dictionary):
				continue
			var other = (row as Dictionary).get("character_id")
			if chars.has(other):
				continue
			if _character_has_id(other):
				continue
			_add("relationships_missing", where, "В связях нет такого персонажа")
	var rows = raw.get("evidence", null)
	if not raw.has("evidence"):
		_add("missing", "Дело", "Не заполнено обязательное поле «улики»")
	elif not (rows is Array):
		_add("bad_type", "Дело", "Поле «улики» другого типа")
	else:
		_evidence_list(rows)
	_locks()
	_overlaps()
	if raw.has("conflicts") and not (raw.get("conflicts") is Array):
		_add("bad_type", "Дело", "Поле «конфликты» другого типа")
	elif raw.get("conflicts") is Array:
		_conflicts(raw.get("conflicts"))
	_finale(raw.get("finale"))
	_short_names(characters if characters is Array else [])
	if not raw.has("starting_character_id"):
		_add("missing", "Дело", "Не заполнено обязательное поле «с кем начать»")
	elif not chars.has(raw.get("starting_character_id")):
		_add("start_character", "Дело", "Стартовый персонаж не из дела")
	return issues


func _add(code: String, where: String, what: String) -> void:
	issues.append({"code": code, "where": where, "what": what})


func _is_number(value) -> bool:
	return (typeof(value) == TYPE_INT or typeof(value) == TYPE_FLOAT) and typeof(value) != TYPE_BOOL


func _id_ok(value: String) -> bool:
	return _id_re.search(value) != null


func _nonempty(value) -> bool:
	return typeof(value) == TYPE_STRING and str(value).strip_edges() != ""


func _need_present_string(obj: Dictionary, key: String) -> bool:
	return obj.has(key) and typeof(obj.get(key)) == TYPE_STRING


func _need_string(obj: Dictionary, key: String, where: String, label: String, allow_empty := false) -> bool:
	if not obj.has(key):
		_add("missing", where, "Не заполнено обязательное поле «%s»" % label)
		return false
	if typeof(obj.get(key)) != TYPE_STRING:
		_add("bad_type", where, "Поле «%s» другого типа" % label)
		return false
	if not allow_empty and str(obj.get(key)).strip_edges() == "":
		_add("empty", where, "Текст пустой")
		return false
	return true


func _reg(value, where: String) -> bool:
	if typeof(value) != TYPE_STRING or not _id_ok(str(value)):
		_add("bad_id", where, "Идентификатор «%s» записан неверно" % str(value))
		return false
	if ids.has(value):
		_add("dup_id", where, "Идентификатор «%s» повторяется" % str(value))
		return false
	ids[value] = true
	return true


func clock_minutes(value) -> Variant:
	if not _time_re.is_valid() and _time_re.compile("^(?:(\\d+) )?(\\d{2}):(\\d{2})$") != OK:
		return null
	if typeof(value) != TYPE_STRING:
		return null
	var found := _time_re.search(str(value))
	if found == null:
		return null
	var day_text := found.get_string(1)
	var day := 1 if day_text == "" else int(day_text)
	var hour := int(found.get_string(2))
	var minute := int(found.get_string(3))
	if day < 1 or hour > 23 or minute > 59:
		return null
	return (day - 1) * 1440 + hour * 60 + minute


func _tmin(value, where: String):
	if typeof(value) != TYPE_STRING:
		_add("bad_time", where, "Время должно быть «ЧЧ:ММ» или «день ЧЧ:ММ»")
		return null
	var found = clock_minutes(value)
	if found == null:
		_add("bad_time", where, "Время должно быть «ЧЧ:ММ» или «день ЧЧ:ММ»")
		return null
	return found


func _person(ch: Dictionary) -> String:
	if _nonempty(ch.get("name")):
		return "Персонаж «%s»" % str(ch.get("name")).strip_edges()
	return "Персонаж «%s»" % str(ch.get("id", "?"))


func _layer_where(ch: Dictionary, layer: Dictionary) -> String:
	return "%s, слой «%s»" % [_person(ch), str(layer.get("id", "?"))]


func _evidence_where(ev: Dictionary) -> String:
	if _nonempty(ev.get("title")):
		return "Улика «%s»" % str(ev.get("title")).strip_edges()
	return "Улика «%s»" % str(ev.get("id", "?"))


func _investigator(inv) -> void:
	if not (inv is Dictionary):
		_add("investigator", "Следователь", "Нет следователя")
		return
	var body := inv as Dictionary
	if body.get("gender") != "male" and body.get("gender") != "female":
		_add("investigator_gender", "Следователь", "Пол следователя должен быть «male» или «female»")
	if not _nonempty(body.get("description", "")):
		_add("investigator_description", "Следователь", "Нет описания следователя")
	if body.has("name") and typeof(body.get("name")) != TYPE_STRING:
		_add("investigator_name", "Следователь", "Имя следователя должно быть строкой")


func _window(window, present: bool) -> void:
	if not (window is Dictionary):
		if not present:
			_add("missing", "Окно времени", "Не заполнено обязательное поле «окно времени»")
		else:
			_add("bad_type", "Окно времени", "Поле «окно времени» другого типа")
		return
	var body := window as Dictionary
	if not body.has("start") or not body.has("end"):
		_add("missing", "Окно времени", "Не заполнено обязательное поле «окно времени»")
		return
	var start = _tmin(body.get("start"), "Окно времени")
	var end = _tmin(body.get("end"), "Окно времени")
	if start == null or end == null:
		return
	if not (int(start) < int(end)):
		_add("window", "Окно времени", "Начало окна времени не раньше конца")
		return
	t1 = int(start)
	t2 = int(end)
	window_ok = true


func _character(ch: Dictionary) -> void:
	var where := _person(ch)
	if _reg(ch.get("id"), where):
		chars[ch.get("id")] = ch
	_need_string(ch, "name", where, "имя")
	where = _person(ch)
	if ch.get("gender") != "male" and ch.get("gender") != "female":
		_add("gender", where, "Пол должен быть «male» или «female»")
	for pair in [["role", "роль"], ["biography", "биография"], ["appearance", "внешность"], ["behavior", "поведение"], ["dialogue_goal", "цель в разговоре"], ["attitude_to_investigator", "отношение к следователю"]]:
		_need_string(ch, pair[0], where, pair[1])
	_need_string(ch, "greeting", where, "первая фраза", true)
	if not EMOTIONS.has(str(ch.get("starting_emotion", ""))):
		_add("emotion", where, "Нет такой эмоции")
	var profanity := str(ch.get("profanity", ""))
	if profanity != "never" and profanity != "sometimes" and profanity != "often":
		_add("profanity", where, "Мат задан не из списка: никогда, иногда, часто")
	_name_forms(ch, where)
	_speech(ch, where)
	_temperament(ch, where)
	_openness(ch, where)
	_voice(ch, where)
	_relationships(ch, where)
	_stories(ch, where)
	_timeline(ch, where)
	if ch.has("facts") and not (ch.get("facts") is Array):
		_add("bad_type", where, "Поле «факты» другого типа")
	elif ch.get("facts") is Array:
		for fact in ch.get("facts"):
			_fact(ch, fact, where)
	var layer_rows = ch.get("layers", [])
	if ch.has("layers") and not (layer_rows is Array):
		_add("bad_type", where, "Поле «слои» другого типа")
	else:
		_walk_layers(ch, layer_rows if layer_rows is Array else [], "", {}, false)


func _name_forms(ch: Dictionary, where: String) -> void:
	if not ch.has("name_forms"):
		return
	var forms = ch.get("name_forms")
	if not (forms is Dictionary):
		_add("bad_type", where, "Поле «формы имени» другого типа")
		return
	for key in ["short", "gen", "dat"]:
		if (forms as Dictionary).has(key) and not _nonempty((forms as Dictionary).get(key)):
			_add("name_form", where, "Форма имени пустая")


func _speech(ch: Dictionary, where: String) -> void:
	var style = ch.get("speech_style")
	if not (style is Dictionary):
		_add("missing", where, "Не заполнено обязательное поле «манера речи»")
		return
	var body := style as Dictionary
	_need_string(body, "description", where, "описание речи")
	if body.has("sample_lines") and not (body.get("sample_lines") is Array):
		_add("bad_type", where, "Поле «примеры реплик» другого типа")
		return
	if body.get("sample_lines") is Array:
		for line in body.get("sample_lines"):
			if not _nonempty(line):
				_add("empty", where, "Текст пустой")


func _temperament(ch: Dictionary, where: String) -> void:
	var spot := "%s, типаж" % where
	if ch.has("temperament") and not (ch.get("temperament") is Dictionary):
		_add("bad_type", spot, "Поле «типаж» другого типа")
		return
	var raw: Dictionary = ch.get("temperament", {}) if ch.get("temperament") is Dictionary else {}
	if raw.has("quiet_breakdown"):
		_add("quiet_breakdown", spot, "Поля тихого срыва больше нет: его пишут в признаках срыва")
	if not COMPOSURE.has(str(raw.get("composure", "medium"))):
		_add("composure", spot, "Самообладание задано не из списка")
	var start := str(raw.get("start", "relaxed"))
	if start != "relaxed" and start != "wary" and start != "wound_up" and start != "on_edge":
		_add("temperament_start", spot, "Стартовое напряжение не может быть срывом")
	var exposure := str(raw.get("exposure", "breaks"))
	if exposure != "breaks" and exposure != "relieved":
		_add("exposure", spot, "Реакция на разоблачение задана не из списка")
	var topics = raw.get("sore_topics", [])
	if raw.has("sore_topics") and not (topics is Array):
		_add("bad_type", spot, "Поле «больные темы» другого типа")
	elif topics is Array:
		for topic in topics:
			if not (topic is Dictionary):
				_add("bad_type", spot, "Поле «больные темы» другого типа")
				continue
			var card := topic as Dictionary
			_reg(card.get("id"), spot)
			if not _nonempty(card.get("text", "")):
				_add("sore_text", spot, "У больной темы пустой текст")
			var strength := str(card.get("strength", ""))
			if strength != "strong" and strength != "very_strong":
				_add("sore_strength", spot, "Сила больной темы задана не из списка")
	var signs = raw.get("signs", {})
	if raw.has("signs") and not (signs is Dictionary):
		_add("bad_type", spot, "Поле «признаки» другого типа")
		return
	if signs is Dictionary:
		for key in (signs as Dictionary).keys():
			var value = (signs as Dictionary)[key]
			if not STEPS.has(str(key)):
				_add("signs", spot, "Признак напряжения назван не ступенью")
			elif not _nonempty(value):
				_add("signs_empty", spot, "Признак напряжения пустой")


func _openness(ch: Dictionary, where: String) -> void:
	if ch.has("openness") and not OPENNESS.has(str(ch.get("openness", ""))):
		_add("openness", where, OPENNESS_HINT)
	if not ch.has("closed_topics"):
		return
	var topics = ch.get("closed_topics")
	if not (topics is Array):
		_add("closed_topics", where, "Поле «закрытые темы» другого типа")
		return
	if (topics as Array).size() > 2:
		_add("closed_topics", where, "Закрытых тем биографии не больше двух")
	for item in topics:
		if not _nonempty(item):
			_add("closed_topics", where, "Закрытая тема пустая")


func _voice(ch: Dictionary, where: String) -> void:
	var voice = ch.get("voice")
	if not (voice is Dictionary):
		_add("missing", where, "Не заполнено обязательное поле «голос»")
		return
	var body := voice as Dictionary
	if body.has("tts_voice") and typeof(body.get("tts_voice")) != TYPE_STRING:
		_add("bad_type", where, "Поле «голос» другого типа")
	else:
		var heard := str(body.get("tts_voice", ""))
		if heard != "" and _voice_re.search(heard) == null:
			_add("tts_voice", where, "Имя голоса должно быть латиницей, от 2 до 32 букв")
	_need_string(body, "voice_style", where, "стиль голоса")
	if body.has("filler_lines") and not (body.get("filler_lines") is Array):
		_add("bad_type", where, "Поле «междометия» другого типа")
	elif body.get("filler_lines") is Array:
		for line in body.get("filler_lines"):
			if not _nonempty(line):
				_add("empty", where, "Текст пустой")


func _relationships(ch: Dictionary, where: String) -> void:
	if ch.has("relationships") and not (ch.get("relationships") is Array):
		_add("bad_type", where, "Поле «связи» другого типа")
		return
	var rows: Array = ch.get("relationships", []) if ch.get("relationships") is Array else []
	var seen: Array = []
	var own = ch.get("id")
	for row in rows:
		if not (row is Dictionary):
			_add("bad_type", where, "Поле «связи» другого типа")
			continue
		var card := row as Dictionary
		var other = card.get("character_id")
		if other == own:
			_add("relationships", where, "Связь указывает на самого персонажа")
		elif seen.has(other):
			_add("relationships_dup", where, "Связь с одним персонажем указана дважды")
		else:
			seen.append(other)
		if not _nonempty(card.get("text", "")):
			_add("empty", where, "Текст пустой")
	_rel_pending.append([where, rows])


func _stories(ch: Dictionary, where: String) -> void:
	if ch.has("stories") and not (ch.get("stories") is Array):
		_add("bad_type", where, "Поле «истории» другого типа")
		return
	var rows: Array = ch.get("stories", []) if ch.get("stories") is Array else []
	for row in rows:
		if not (row is Dictionary):
			_add("story_type", where, "История записана не карточкой")
			continue
		var card := row as Dictionary
		_reg(card.get("id"), where)
		if not _nonempty(card.get("topic", "")) or not _nonempty(card.get("text", "")):
			_add("story", where, "У истории пустая тема или текст")


func _timeline(ch: Dictionary, where: String) -> void:
	if ch.has("timeline") and not (ch.get("timeline") is Array):
		_add("bad_type", where, "Поле «таймлайн» другого типа")
		return
	var rows: Array = ch.get("timeline", []) if ch.get("timeline") is Array else []
	var prev_end = null
	for place in rows:
		if not (place is Dictionary):
			_add("bad_type", where, "Поле «таймлайн» другого типа")
			continue
		var body := place as Dictionary
		var label := str(body.get("place")).strip_edges() if _nonempty(body.get("place", "")) else str(body.get("id", "?"))
		var spot := "%s, «%s»" % [where, label]
		_reg(body.get("id"), spot)
		_need_string(body, "place", spot, "место")
		if not body.has("from") or not body.has("to"):
			_add("missing", spot, "Не заполнено обязательное поле «время»")
			continue
		var start = _tmin(body.get("from"), spot)
		var end = _tmin(body.get("to"), spot)
		if start == null or end == null:
			continue
		if not (int(start) < int(end)):
			_add("time_order", spot, "Начало отрезка не раньше конца")
			continue
		if window_ok and not (t1 <= int(start) and int(end) <= t2):
			_add("time_outside", spot, "Время вне окна дела")
		if prev_end != null and int(start) < int(prev_end):
			_add("overlap", spot, "Отрезки пересекаются")
		prev_end = int(end)
		_optional_text(body, spot)
		elem[body.get("id")] = {"kind": "place", "char": ch.get("id"), "f": int(start), "t": int(end)}
		_finish_statement(body.get("id"), {"char": ch.get("id"), "kind": "place", "from": int(start), "to": int(end), "text": body.get("place"), "notebook": body.get("notebook_important", true)}, body, spot)
		_activities(ch, body, spot, int(start), int(end))


func _activities(ch: Dictionary, place: Dictionary, where: String, place_from: int, place_to: int) -> void:
	if place.has("activities") and not (place.get("activities") is Array):
		_add("bad_type", where, "Поле «что делал» другого типа")
		return
	var rows: Array = place.get("activities", []) if place.get("activities") is Array else []
	var prev_end = null
	for act in rows:
		if not (act is Dictionary):
			_add("bad_type", where, "Поле «что делал» другого типа")
			continue
		var body := act as Dictionary
		var label := str(body.get("text")).strip_edges() if _nonempty(body.get("text", "")) else str(body.get("id", "?"))
		var spot := "%s, «%s»" % [_person(ch), label]
		_reg(body.get("id"), spot)
		_need_string(body, "text", spot, "текст")
		if not body.has("from") or not body.has("to"):
			_add("missing", spot, "Не заполнено обязательное поле «время»")
			continue
		var start = _tmin(body.get("from"), spot)
		var end = _tmin(body.get("to"), spot)
		if start == null or end == null:
			continue
		if not (int(start) < int(end)):
			_add("time_order", spot, "Начало отрезка не раньше конца")
			continue
		if not (place_from <= int(start) and int(end) <= place_to):
			_add("activity_outside", spot, "«Что делал» выходит за своё «где был»")
		if window_ok and not (t1 <= int(start) and int(end) <= t2):
			_add("time_outside", spot, "Время вне окна дела")
		if prev_end != null and int(start) < int(prev_end):
			_add("overlap", spot, "Отрезки пересекаются")
		prev_end = int(end)
		_optional_text(body, spot)
		elem[body.get("id")] = {"kind": "activity", "char": ch.get("id"), "f": int(start), "t": int(end), "place": place.get("id")}
		_finish_statement(body.get("id"), {"char": ch.get("id"), "kind": "activity", "from": int(start), "to": int(end), "text": body.get("text"), "notebook": body.get("notebook_important", true)}, body, spot)
		_events(ch, body, spot, int(start), int(end), place.get("id"))


func _events(ch: Dictionary, act: Dictionary, where: String, act_from: int, act_to: int, place_id) -> void:
	if act.has("events") and not (act.get("events") is Array):
		_add("bad_type", where, "Поле «события» другого типа")
		return
	var rows: Array = act.get("events", []) if act.get("events") is Array else []
	var prev = null
	for event in rows:
		if not (event is Dictionary):
			_add("bad_type", where, "Поле «события» другого типа")
			continue
		var body := event as Dictionary
		var label := str(body.get("text")).strip_edges() if _nonempty(body.get("text", "")) else str(body.get("id", "?"))
		var spot := "%s, «%s»" % [_person(ch), label]
		_reg(body.get("id"), spot)
		_need_string(body, "text", spot, "текст")
		if not body.has("time"):
			_add("missing", spot, "Не заполнено обязательное поле «время»")
			continue
		var when = _tmin(body.get("time"), spot)
		if when == null:
			continue
		if not (act_from <= int(when) and int(when) <= act_to):
			_add("event_time", spot, "Событие вне своего «что делал»")
		if prev != null and int(when) < int(prev):
			_add("event_order", spot, "События идут не по времени")
		prev = int(when)
		_optional_text(body, spot)
		elem[body.get("id")] = {"kind": "event", "char": ch.get("id"), "f": int(when), "t": int(when), "place": place_id, "act": act.get("id")}
		_finish_statement(body.get("id"), {"char": ch.get("id"), "kind": "event", "from": int(when), "to": int(when), "text": body.get("text"), "notebook": body.get("notebook_important", true)}, body, spot)


func _fact(ch: Dictionary, fact, where: String) -> void:
	if not (fact is Dictionary):
		_add("bad_type", where, "Поле «факты» другого типа")
		return
	var body := fact as Dictionary
	var label := str(body.get("text")).strip_edges() if _nonempty(body.get("text", "")) else str(body.get("id", "?"))
	var spot := "%s, «%s»" % [where, label]
	_reg(body.get("id"), spot)
	_need_string(body, "text", spot, "текст")
	_optional_text(body, spot)
	elem[body.get("id")] = {"kind": "fact", "char": ch.get("id")}
	_finish_statement(body.get("id"), {"char": ch.get("id"), "kind": "fact", "from": null, "to": null, "text": body.get("text"), "notebook": body.get("notebook_important", true)}, body, spot)


func _optional_text(obj: Dictionary, where: String) -> void:
	if obj.has("details") and typeof(obj.get("details")) != TYPE_STRING:
		_add("bad_type", where, "Поле «подробности» другого типа")
	if obj.has("notebook_important") and typeof(obj.get("notebook_important")) != TYPE_BOOL:
		_add("bad_type", where, "Поле «важность для блокнота» другого типа")
	if obj.has("note"):
		if typeof(obj.get("note")) != TYPE_STRING:
			_add("bad_type", where, "Поле «заметка» другого типа")
		elif str(obj.get("note")).strip_edges() == "":
			_add("note", where, "Заметка пустая")


func _walk_layers(ch: Dictionary, rows: Array, parent: String, parent_cov: Dictionary, has_parent: bool) -> void:
	for layer in rows:
		if not (layer is Dictionary):
			_add("bad_type", _person(ch), "Поле «слои» другого типа")
			continue
		var body := layer as Dictionary
		var where := _layer_where(ch, body)
		_reg(body.get("id"), where)
		_need_string(body, "lie_motive", where, "мотив лжи")
		if body.has("break_note") and not _nonempty(body.get("break_note", "")):
			_add("break_note", where, "Пометка о снятой лжи пустая")
		if body.has("reveal_note") and not _nonempty(body.get("reveal_note", "")):
			_add("reveal_note", where, "Пометка «улика раскрыла» пустая")
		var target_result := _target(ch, body, where)
		var target_ok: bool = target_result[0]
		var cov: Dictionary = target_result[1]
		if has_parent and target_ok and not _subset(cov, parent_cov):
			_add("coverage", where, "Охват подслоя выходит за слой выше")
		var target = body.get("target") if body.get("target") is Dictionary else {}
		var kind := str((target as Dictionary).get("type", ""))
		if kind == "event" or kind == "fact" or kind == "activity" or kind == "place":
			_legend(body, where)
		if target_ok:
			_inner(ch, body, where, cov)
			layers[body.get("id")] = {"char": ch.get("id"), "parent": parent, "cov": cov, "L": body}
			var legend = body.get("legend")
			if not (legend is Dictionary and (legend as Dictionary).get("hide") == true):
				var legend_text = (legend as Dictionary).get("text") if legend is Dictionary else ""
				var legend_body: Dictionary = legend if legend is Dictionary else {}
				_finish_statement(body.get("id"), {"char": ch.get("id"), "kind": "legend", "from": null, "to": null, "text": legend_text, "notebook": true, "layer": true}, legend_body, where)
		var subs_now = body.get("sub_layers", [])
		if body.get("lock", []) == null and subs_now is Array and not (subs_now as Array).is_empty():
			_add("null_sublayers", where, "Под слоем, который нельзя снять, не бывает слоёв")
		var subs = body.get("sub_layers", [])
		if body.has("sub_layers") and not (subs is Array):
			_add("bad_type", where, "Поле «подслои» другого типа")
		else:
			_walk_layers(ch, subs if subs is Array else [], str(body.get("id", "")), cov if target_ok else {}, target_ok)


func _target(ch: Dictionary, layer: Dictionary, where: String) -> Array:
	var target = layer.get("target")
	if not (target is Dictionary):
		_add("target_type", where, "Цель слоя задана неверно")
		return [false, {}]
	var body := target as Dictionary
	var kind := str(body.get("type", ""))
	var id_list = body.get("ids")
	if (kind != "event" and kind != "fact" and kind != "activity" and kind != "place") or not (id_list is Array) or (id_list as Array).is_empty():
		_add("target_type", where, "Цель слоя задана неверно")
		return [false, {}]
	var ids := id_list as Array
	if (kind == "event" or kind == "fact") and ids.size() != 1:
		_add("target_count", where, "У события или факта в цели должен быть один идентификатор")
		return [false, {}]
	var resolved: Array = []
	var ok := true
	for item in ids:
		var found = elem.get(item)
		if not (found is Dictionary) or (found as Dictionary).get("char") != ch.get("id"):
			_add("target_owner", where, "Цель ссылается не на своего персонажа")
			ok = false
			continue
		if str((found as Dictionary).get("kind")) != kind:
			_add("target_kind", where, "Цель ссылается не на тот вид записи")
			ok = false
			continue
		resolved.append(found)
	if not ok or resolved.size() != ids.size():
		return [false, {}]
	if kind == "activity":
		var places := {}
		for item in resolved:
			places[(item as Dictionary).get("place")] = true
		if places.size() != 1:
			_add("target_place", where, "Отрезки «что делал» из разных мест")
			return [false, {}]
	if kind == "activity" or kind == "place":
		var order := _ordered_ids(ch, kind, resolved[0])
		var indexes: Array = []
		for item in ids:
			var at := order.find(item)
			if at < 0:
				_add("target_span", where, "Отрезки в цели не соседние")
				return [false, {}]
			indexes.append(at)
		var sorted_indexes := indexes.duplicate()
		sorted_indexes.sort()
		if indexes != sorted_indexes or indexes.size() != _unique_count(indexes):
			_add("target_order", where, "Отрезки в цели идут не по порядку")
			return [false, {}]
		if int(indexes[indexes.size() - 1]) - int(indexes[0]) + 1 != indexes.size():
			_add("target_span", where, "Отрезки в цели не соседние")
			return [false, {}]
	var cov := {}
	for item in ids:
		cov[item] = true
		for other in elem.keys():
			var found: Dictionary = elem[other]
			if found.get("char") != ch.get("id"):
				continue
			if kind == "place" and found.get("place") == item:
				cov[other] = true
			if kind == "activity" and found.get("act") == item:
				cov[other] = true
	return [true, cov]


func _ordered_ids(ch: Dictionary, kind: String, sample: Dictionary) -> Array:
	var order: Array = []
	var body: Dictionary = chars.get(ch.get("id"), {})
	for place in body.get("timeline", []):
		if not (place is Dictionary):
			continue
		var card := place as Dictionary
		if kind == "place":
			order.append(card.get("id"))
		elif sample.get("place") == card.get("id"):
			for act in card.get("activities", []):
				if act is Dictionary:
					order.append((act as Dictionary).get("id"))
	return order


func _legend(layer: Dictionary, where: String) -> void:
	var legend = layer.get("legend")
	var target = layer.get("target") if layer.get("target") is Dictionary else {}
	var kind := str((target as Dictionary).get("type", ""))
	if not (legend is Dictionary):
		_add("legend_form", where, "Легенда записана не по правилам")
		return
	var body := legend as Dictionary
	var hide := false
	if body.get("hide") == true:
		hide = true
	var has_text := body.has("text")
	if kind == "event" or kind == "fact":
		if has_text == hide:
			_add("legend_form", where, "Легенда записана не по правилам")
	elif kind == "activity":
		if not has_text or hide:
			_add("legend_form", where, "Легенда записана не по правилам")
	elif not has_text or not body.has("place") or hide:
		_add("legend_form", where, "Легенда записана не по правилам")
	if has_text and not _nonempty(body.get("text", "")):
		_add("empty", where, "Текст пустой")
	if body.has("place") and not _nonempty(body.get("place", "")):
		_add("empty", where, "Текст пустой")
	if body.has("details") and typeof(body.get("details")) != TYPE_STRING:
		_add("bad_type", where, "Поле «подробности» другого типа")
	if body.has("note"):
		if typeof(body.get("note")) != TYPE_STRING:
			_add("bad_type", where, "Поле «заметка» другого типа")
		elif str(body.get("note")).strip_edges() == "":
			_add("note", where, "Заметка пустая")
	if body.has("weak_spots") and typeof(body.get("weak_spots")) != TYPE_STRING:
		_add("bad_type", where, "Поле «слабые места» другого типа")
	if layer.has("events_default") and str(layer.get("events_default")) != "hide" and str(layer.get("events_default")) != "keep":
		_add("events_default", where, "Для событий внутри нужно «hide» или «keep»")


func _inner(ch: Dictionary, layer: Dictionary, where: String, cov: Dictionary) -> void:
	var target = layer.get("target") if layer.get("target") is Dictionary else {}
	var kind := str((target as Dictionary).get("type", ""))
	var rows = layer.get("inner_events", [])
	if kind != "activity" and kind != "place":
		if rows is Array and not (rows as Array).is_empty():
			_add("inner_wrong", where, "Решение по событиям внутри бывает только у места и занятия")
		return
	if layer.has("inner_events") and not (rows is Array):
		_add("bad_type", where, "Поле «события внутри» другого типа")
		return
	if not (rows is Array):
		return
	var seen := {}
	for row in rows:
		if not (row is Dictionary):
			_add("inner_form", where, "У события внутри должно быть ровно одно: оставить, скрыть или заменить")
			continue
		var card := row as Dictionary
		var event_id = card.get("event_id")
		var found = elem.get(event_id)
		if not cov.has(event_id) or not (found is Dictionary) or str((found as Dictionary).get("kind")) != "event":
			_add("inner_outside", where, "Событие внутри не из охвата слоя")
			continue
		if seen.has(event_id):
			_add("inner_dup", where, "Событие внутри указано дважды")
		seen[event_id] = true
		var picked := 0
		for key in ["keep", "hide", "text"]:
			if card.has(key):
				picked += 1
		if picked != 1:
			_add("inner_form", where, "У события внутри должно быть ровно одно: оставить, скрыть или заменить")
			continue
		if card.has("keep") and card.get("keep") != true:
			_add("inner_form", where, "У события внутри должно быть ровно одно: оставить, скрыть или заменить")
		if card.has("hide") and card.get("hide") != true:
			_add("inner_form", where, "У события внутри должно быть ровно одно: оставить, скрыть или заменить")
		if card.has("text"):
			if not _nonempty(card.get("text", "")):
				_add("empty", where, "Текст пустой")
			else:
				_finish_statement("%s/%s" % [str(layer.get("id")), str(event_id)], {
					"char": ch.get("id"),
					"kind": "event",
					"from": (found as Dictionary).get("f"),
					"to": (found as Dictionary).get("t"),
					"text": card.get("text"),
					"notebook": true,
					"layer": layer.get("id"),
					"substitution": true,
				}, card, where)
			if card.has("details") and typeof(card.get("details")) != TYPE_STRING:
				_add("bad_type", where, "Поле «подробности» другого типа")


func _locks() -> void:
	for layer_id in layers.keys():
		var layer: Dictionary = layers[layer_id]
		var ch: Dictionary = chars.get(layer.get("char"), {})
		var body: Dictionary = layer.get("L", {})
		var where := _layer_where(ch, body)
		var lock = body.get("lock", [])
		if lock == null:
			continue
		if not (lock is Array) or (lock as Array).is_empty():
			_add("empty_lock", where, "В замке нет ни одного способа")
			continue
		var shows := {}
		for way in lock:
			if not (way is Array) or (way as Array).is_empty():
				_add("empty_way", where, "В способе замка нет условий")
				continue
			for cond in way:
				if not (cond is Dictionary):
					_add("lock_shape", where, "Условие замка должно быть уликой или показанием")
					continue
				var card := cond as Dictionary
				var has_ev := card.has("evidence")
				var has_st := card.has("statement")
				if has_ev == has_st:
					_add("lock_shape", where, "Условие замка должно быть уликой или показанием")
					continue
				if card.has("require_show") and not has_ev:
					_add("require_show_kind", where, "«Показать» бывает только у улики")
				if has_ev:
					if not evidence.has(card.get("evidence")):
						_add("lock_evidence", where, "В замке нет такой улики")
					var flag = card.get("require_show", false)
					if card.has("require_show") and typeof(flag) != TYPE_BOOL:
						_add("bad_type", where, "Поле «показать» другого типа")
					elif shows.has(card.get("evidence")) and shows[card.get("evidence")] != flag:
						_add("require_show", where, "У одной улики в замке по-разному стоит «показать»")
					else:
						shows[card.get("evidence")] = flag
				else:
					_lock_statement(layer, card.get("statement"), where)
					_lock_parts(card, card.get("statement"), where)


func _finish_statement(statement_id, row: Dictionary, source: Dictionary, where: String) -> void:
	if typeof(source.get("note", "")) == TYPE_STRING:
		var note := str(source.get("note", "")).strip_edges()
		if note != "":
			row["note"] = note
	if typeof(source.get("short", "")) == TYPE_STRING:
		var short := str(source.get("short", "")).strip_edges()
		if short != "":
			row["short"] = short
	statements[statement_id] = row
	_attach_parts(source, statement_id, where)


func _attach_parts(source: Dictionary, statement_id, where: String) -> void:
	if not source.has("parts"):
		return
	var rows = source.get("parts")
	if not (rows is Array):
		_add("bad_type", where, "Поле «части» другого типа")
		return
	var seen := {}
	var clean: Array = []
	for row in rows:
		if not (row is Dictionary):
			_add("bad_type", where, "Часть показания другого типа")
			continue
		var part := row as Dictionary
		var part_id := str(part.get("id", "")).strip_edges()
		if part_id == "" or not _id_ok(part_id):
			_add("bad_id", where, "Идентификатор части «%s» записан неверно" % part_id)
			continue
		if seen.has(part_id):
			_add("dup_id", where, "Часть «%s» указана дважды" % part_id)
			continue
		seen[part_id] = true
		var name := str(part.get("name", "")).strip_edges()
		if name == "":
			_add("empty", where, "У части показания пустое имя")
		var part_type := str(part.get("type", "text")).strip_edges()
		if part_type == "":
			part_type = "text"
		if typeof(part.get("value", "")) != TYPE_STRING:
			_add("bad_type", where, "Значение части показания другого типа")
			continue
		var value := str(part.get("value", "")).strip_edges()
		if part_type == "time" and value != "":
			_tmin(value, where)
		var part_note := ""
		if part.has("note"):
			if typeof(part.get("note")) != TYPE_STRING:
				_add("bad_type", where, "Поле «вставка» другого типа")
				continue
			part_note = str(part.get("note")).strip_edges()
			if part_note == "" and part_type != "time":
				_add("note", where, "Вставка части пустая")
		var packed := {"id": part_id, "name": name, "type": part_type, "value": value}
		if part_note != "":
			packed["note"] = part_note
		clean.append(packed)
	_note_against_parts(source, clean, where)
	if statements.has(statement_id):
		statements[statement_id]["parts"] = clean


## Заметка не содержит значений частей, вставки их не повторяют.
## Час подставляется сам, поэтому у части «время» своей вставки нет.
func _note_against_parts(source: Dictionary, parts: Array, where: String) -> void:
	var note := str(source.get("note", "")) if typeof(source.get("note", "")) == TYPE_STRING else ""
	for part in parts:
		if not (part is Dictionary):
			continue
		if _note_has(note, str((part as Dictionary).get("value", ""))):
			_add("note_part", where, "Заметка содержит значение части")
			break
	for part in parts:
		if not (part is Dictionary):
			continue
		var body := part as Dictionary
		if str(body.get("type", "")) == "time" and str(body.get("note", "")).strip_edges() != "":
			_add("note_part", where, "У части «время» вставка не пишется: час подставится сам")
			break
	for part in parts:
		if not (part is Dictionary):
			continue
		var piece := part as Dictionary
		if str(piece.get("type", "")) == "time":
			continue
		var insert := str(piece.get("note", "")).strip_edges()
		if insert == "":
			continue
		if _note_has(note, insert):
			_add("note_part", where, "Заметка повторяет вставку")
			return
		for other in parts:
			if not (other is Dictionary) or other == part:
				continue
			if _note_has(insert, str((other as Dictionary).get("value", ""))):
				_add("note_part", where, "Вставка повторяет значение другой части")
				return


func _note_has(hay: String, needle: String) -> bool:
	var piece := SpokenTime.normalize(needle)
	if piece.length() < 2:
		return false
	return SpokenTime.normalize(hay).contains(piece)


func _lock_parts(card: Dictionary, statement, where: String) -> void:
	var known := {}
	if statements.has(statement):
		for part in (statements[statement] as Dictionary).get("parts", []):
			if part is Dictionary:
				known[str((part as Dictionary).get("id", ""))] = str((part as Dictionary).get("type", ""))
	if card.has("parts"):
		var rows = card.get("parts")
		if not (rows is Array):
			_add("bad_type", where, "Поле «нужные части» другого типа")
		else:
			for part_id in rows:
				if typeof(part_id) != TYPE_STRING or str(part_id).strip_edges() == "":
					_add("bad_type", where, "Идентификатор нужной части другого типа")
					continue
				if statements.has(statement) and not known.has(str(part_id)):
					_add("lock_part", where, "В замке нет такой части показания: %s" % str(part_id))
	if card.has("exact_time"):
		if typeof(card.get("exact_time")) != TYPE_BOOL:
			_add("bad_type", where, "Поле «точное время» другого типа")
		elif card.get("exact_time") == true and not known.values().has("time"):
			_add("exact_time", where, "Точное время запрошено, а у показания нет части «время»")


func _side_parts(body: Dictionary, letter: String, where: String) -> void:
	var side = body.get(letter)
	var parts_key := "%s_parts" % letter
	var exact_key := "%s_exact_time" % letter
	if not body.has(parts_key) and not body.has(exact_key):
		return
	if not statements.has(side):
		if body.has(parts_key) or body.has(exact_key):
			_add("conflict_part", where, "Части конфликта бывают только у показания")
		return
	_lock_parts({
		"parts": body.get(parts_key, []),
		"exact_time": body.get(exact_key, false),
	}, side, where)


func _lock_statement(layer: Dictionary, statement, where: String) -> void:
	if statements.has(statement):
		var row: Dictionary = statements[statement]
		if row.get("char") == layer.get("char"):
			_add("lock_own", where, "Показание в замке — слова того же персонажа")
		return
	if _is_hidden_layer(statement):
		_add("lock_hidden", where, "Показание в замке — скрывающая легенда, её нельзя произнести")
		return
	_add("lock_missing", where, "В замке нет такого показания")


func _is_hidden_layer(layer_id) -> bool:
	for ch in data.get("characters", []):
		if ch is Dictionary and _hidden_in((ch as Dictionary).get("layers", []), layer_id):
			return true
	return false


func _hidden_in(rows, layer_id) -> bool:
	if not (rows is Array):
		return false
	for layer in rows:
		if not (layer is Dictionary):
			continue
		var body := layer as Dictionary
		if body.get("id") == layer_id:
			var legend = body.get("legend")
			return legend is Dictionary and (legend as Dictionary).get("hide") == true
		if _hidden_in(body.get("sub_layers", []), layer_id):
			return true
	return false


func _overlaps() -> void:
	var layer_ids: Array = layers.keys()
	for index in layer_ids.size():
		for right_index in range(index + 1, layer_ids.size()):
			var left = layer_ids[index]
			var right = layer_ids[right_index]
			var a: Dictionary = layers[left]
			var b: Dictionary = layers[right]
			if a.get("char") != b.get("char") or not _intersects(a.get("cov", {}), b.get("cov", {})):
				continue
			if _is_ancestor(right, left) or _is_ancestor(left, right):
				continue
			_add("layer_overlap", "Слои «%s» и «%s»" % [str(left), str(right)], "Слои пересекаются, хотя не вложены друг в друга")


func _is_ancestor(layer_id, maybe_parent) -> bool:
	var parent = (layers[layer_id] as Dictionary).get("parent")
	while parent != null and str(parent) != "":
		if parent == maybe_parent:
			return true
		if not layers.has(parent):
			return false
		parent = (layers[parent] as Dictionary).get("parent")
	return false


func _evidence_list(rows: Array) -> void:
	var holders: Array = []
	var starting := false
	for ev in rows:
		if not (ev is Dictionary):
			_add("bad_type", "Дело", "Поле «улики» другого типа")
			continue
		var body := ev as Dictionary
		var where := _evidence_where(body)
		if _reg(body.get("id"), where):
			evidence[body.get("id")] = body
		_need_string(body, "title", where, "название")
		_need_string(body, "short_description", where, "краткое описание")
		_need_string(body, "full_text", where, "полный текст")
		var ev_type := str(body.get("type", ""))
		if ev_type != "document" and ev_type != "item" and ev_type != "place":
			_add("evidence_type", where, "Тип улики должен быть документ, предмет или место")
		if body.has("open_condition"):
			_add("open_condition", where, "Поле «когда открыть» отложено и в деле не пишется")
		if body.has("holder_fact") and body.get("holder_fact") != null:
			var found = elem.get(body.get("holder_fact"))
			if not (found is Dictionary) or str((found as Dictionary).get("kind")) != "fact":
				_add("holder_fact", where, "Улика ссылается не на факт")
			else:
				holders.append(body.get("holder_fact"))
		else:
			starting = true
		_marks(body, where)
	if holders.size() != _unique_count(holders):
		_add("shared_holder", "Дело", "Две улики ссылаются на один факт")
	if not rows.is_empty() and not starting:
		_add("no_starting", "Дело", "Нет стартовой улики")


func _marks(ev: Dictionary, where: String) -> void:
	if ev.has("time_marks") and not (ev.get("time_marks") is Array):
		_add("bad_type", where, "Поле «отметки времени» другого типа")
		return
	var rows: Array = ev.get("time_marks", []) if ev.get("time_marks") is Array else []
	for mark in rows:
		var spot := "%s, отметка" % where
		if not (mark is Dictionary):
			_add("mark_shape", spot, "У отметки должно быть либо время, либо начало и конец")
			continue
		var body := mark as Dictionary
		if not _nonempty(body.get("label", "")):
			_add("mark_label", spot, "У отметки времени пустая подпись")
		var has_time := body.has("time")
		var has_range := body.has("from") or body.has("to")
		if has_time == has_range or (has_range and (not body.has("from") or not body.has("to"))):
			_add("mark_shape", spot, "У отметки должно быть либо время, либо начало и конец")
			continue
		if has_time:
			var when = _tmin(body.get("time"), spot)
			if when == null or not window_ok:
				continue
			if not (t1 <= int(when) and int(when) <= t2):
				_mark_outside(body.get("time"), int(when), spot)
			continue
		var start = _tmin(body.get("from"), spot)
		var end = _tmin(body.get("to"), spot)
		if start == null or end == null or not window_ok:
			continue
		if int(start) > int(end):
			_add("mark_order", spot, "Начало отметки позже конца")
			continue
		if not (t1 <= int(start) and int(end) <= t2):
			var raw = body.get("from") if int(start) < t1 else body.get("to")
			var minute := int(start) if int(start) < t1 else int(end)
			_mark_outside(raw, minute, spot)


func _mark_outside(raw, minute: int, where: String) -> void:
	if typeof(raw) == TYPE_STRING and _time_re.search(str(raw)) != null and not str(raw).contains(" "):
		var day2 := minute + 1440
		if t1 <= day2 and day2 <= t2:
			_add("mark_midnight", where, "Время после полуночи без номера дня. Нужно «2 00:30», а не «00:30»")
			return
	_add("mark_outside", where, "Отметка времени вне окна дела")


func _conflicts(rows: Array) -> void:
	var pairs: Array = []
	for row in rows:
		if not (row is Dictionary):
			_add("bad_type", "Дело", "Поле «конфликты» другого типа")
			continue
		var body := row as Dictionary
		var where := "Конфликт «%s»" % str(body.get("id", "?"))
		_reg(body.get("id"), where)
		_need_string(body, "description", where, "пояснение")
		var kinds: Array = []
		var broken := false
		for side in [body.get("a"), body.get("b")]:
			if statements.has(side):
				var known: Dictionary = statements[side]
				kinds.append(["s", known.get("char")])
			elif evidence.has(side):
				kinds.append(["e", null])
			else:
				_add("conflict_side", where, "Сторона конфликта не показание и не улика")
				broken = true
		if broken or kinds.size() != 2:
			continue
		if kinds[0][0] == "e" and kinds[1][0] == "e":
			_add("conflict_statement", where, "В конфликте нет показания")
		if kinds[0][0] == "s" and kinds[1][0] == "s" and kinds[0][1] == kinds[1][1]:
			_add("conflict_same", where, "Два показания конфликта — одного персонажа")
		var pair := [body.get("a"), body.get("b")]
		pair.sort()
		if _pair_seen(pairs, pair):
			_add("dup_conflict", where, "Такая пара конфликта уже есть")
		pairs.append(pair)
		_side_parts(body, "a", where)
		_side_parts(body, "b", where)


func _finale(finale) -> void:
	if not (finale is Dictionary):
		_add("missing", "Финал", "Не заполнено обязательное поле «финал»")
		return
	var body := finale as Dictionary
	if not chars.has(body.get("killer_id")):
		_add("killer", "Финал", "Убийца — не персонаж дела")
	_need_string(body, "final_text", "Финал", "текст финала")
	for pair in [["motive_options", "мотивы"], ["method_options", "способ"]]:
		var options = body.get(pair[0])
		if not (options is Array):
			_add("missing", "Финал", "Не заполнено обязательное поле «%s»" % pair[1])
			continue
		if (options as Array).size() < 2:
			_add("finale_count", "Финал", "В мотивах и в способе нужно хотя бы два варианта")
			continue
		var correct := 0
		for option in options:
			if not (option is Dictionary) or not _nonempty((option as Dictionary).get("text", "")):
				_add("empty", "Финал", "Текст пустой")
				continue
			var card := option as Dictionary
			if card.get("correct", false) == true:
				correct += 1
			elif card.has("correct") and typeof(card.get("correct")) != TYPE_BOOL:
				_add("bad_type", "Финал", "Поле «верный» другого типа")
		if correct != 1:
			_add("finale_correct", "Финал", "Среди вариантов должен быть один верный")


func _short_names(characters: Array) -> void:
	var shorts: Array = []
	for ch in characters:
		if not (ch is Dictionary):
			continue
		var body := ch as Dictionary
		var forms = body.get("name_forms") if body.get("name_forms") is Dictionary else {}
		var short = (forms as Dictionary).get("short")
		if _nonempty(short):
			shorts.append(str(short).strip_edges())
		elif _nonempty(body.get("name", "")):
			shorts.append(str(body.get("name")).strip_edges())
	if shorts.size() != _unique_count(shorts):
		_add("short_names", "Дело", "Короткие имена персонажей совпадают")


func _character_has_id(other) -> bool:
	for ch in data.get("characters", []):
		if ch is Dictionary and (ch as Dictionary).get("id") == other:
			return true
	return false


func _subset(inner: Dictionary, outer: Dictionary) -> bool:
	for key in inner.keys():
		if not outer.has(key):
			return false
	return true


func _intersects(left: Dictionary, right: Dictionary) -> bool:
	for key in left.keys():
		if right.has(key):
			return true
	return false


func _unique_count(values: Array) -> int:
	var seen := {}
	for value in values:
		seen[value] = true
	return seen.size()


func _pair_seen(pairs: Array, pair: Array) -> bool:
	for old in pairs:
		if old[0] == pair[0] and old[1] == pair[1]:
			return true
	return false
