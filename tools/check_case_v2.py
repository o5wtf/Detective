# Проверка дела v2 по DATA_MODEL_V2 §6.1 (структура) и §6.2 (проходимость).
# Тексты ошибок должны совпадать с загрузчиком игры (src/core/case_rules.gd).
# Запуск: python3 tools/check_case_v2.py cases/blue_siren.json
import hashlib, json, re, sys
from copy import deepcopy

ID_RE = re.compile(r"^[a-z][a-z0-9_]*$")
TIME_RE = re.compile(r"(?:(\d+) )?(\d{2}):(\d{2})")
VOICE_RE = re.compile(r"[A-Za-z]{2,32}")
CLOCK_IN_TEXT = re.compile(r"\d{1,2}:\d{2}")
EMOTIONS = {"calm", "neutral", "nervous", "scared", "sad", "angry", "controlled", "contemptuous", "confused", "guilty", "pleased"}
STEPS = ["relaxed", "wary", "wound_up", "on_edge", "breakdown"]
COMPOSURE = {"iron", "firm", "medium", "fragile"}
OPENNESS = {"closed", "reserved", "ordinary", "talkative", "chatty"}
OPENNESS_HINT = (
	"Открытость задана не из списка. Замкнутый — о себе не говорит, отрезает. "
	"Сдержанный — коротко и неохотно, сам переводит тему. "
	"Обычный — по существу, без лишних подробностей. "
	"Разговорчивый — охотно, с историями, к делу сам не сворачивает. "
	"Болтливый — сам уходит в свои истории даже на вопросы о деле, коротко."
)
ALLOWED = {
	"relaxed": ["calm", "neutral", "controlled", "contemptuous", "sad", "guilty", "pleased"],
	"wary": ["neutral", "controlled", "nervous", "calm", "contemptuous", "sad", "angry", "confused", "guilty", "pleased"],
	"wound_up": ["nervous", "controlled", "angry", "neutral", "contemptuous", "sad", "scared", "confused", "guilty", "pleased"],
	"on_edge": ["nervous", "angry", "scared", "controlled", "contemptuous", "sad", "confused", "guilty"],
	"breakdown": ["angry", "scared", "sad", "nervous", "controlled", "contemptuous", "confused", "guilty"],
}
TIME_KEYS = {"from", "to", "time", "start", "end"}


def is_str(value):
	return isinstance(value, str)


def nonempty(value):
	return is_str(value) and value.strip() != ""


class Check:
	def __init__(self):
		self.issues = []
		self.warns = []
		self.ids = {}
		self.elem = {}
		self.statements = {}
		self.statement_parts = {}
		self.layers = {}
		self.chars = {}
		self.evidence = {}
		self.t1 = None
		self.t2 = None
		self.window_ok = False
		self.data = {}

	def add(self, code, where, what):
		self.issues.append({"code": code, "where": where, "what": what})

	def warn(self, text):
		self.warns.append(text)

	def reg(self, value, where):
		if not is_str(value) or not ID_RE.match(value):
			self.add("bad_id", where, "Идентификатор «%s» записан неверно" % value)
			return False
		if value in self.ids:
			self.add("dup_id", where, "Идентификатор «%s» повторяется" % value)
			return False
		self.ids[value] = True
		return True

	def need_string(self, obj, key, where, label, allow_empty=False):
		if key not in obj:
			self.add("missing", where, "Не заполнено обязательное поле «%s»" % label)
			return False
		if not is_str(obj[key]):
			self.add("bad_type", where, "Поле «%s» другого типа" % label)
			return False
		if not allow_empty and obj[key].strip() == "":
			self.add("empty", where, "Текст пустой")
			return False
		return True

	def tmin(self, value, where):
		if not is_str(value) or not TIME_RE.fullmatch(value):
			self.add("bad_time", where, "Время должно быть «ЧЧ:ММ» или «день ЧЧ:ММ»")
			return None
		match = TIME_RE.fullmatch(value)
		day = int(match.group(1) or 1)
		hour, minute = int(match.group(2)), int(match.group(3))
		if day < 1 or hour > 23 or minute > 59:
			self.add("bad_time", where, "Время должно быть «ЧЧ:ММ» или «день ЧЧ:ММ»")
			return None
		return (day - 1) * 1440 + hour * 60 + minute


def person_where(ch):
	name = ch.get("name")
	if nonempty(name):
		return "Персонаж «%s»" % name.strip()
	return "Персонаж «%s»" % ch.get("id", "?")


def layer_where(ch, layer):
	return "%s, слой «%s»" % (person_where(ch), layer.get("id", "?"))


def evidence_where(ev):
	title = ev.get("title")
	if nonempty(title):
		return "Улика «%s»" % title.strip()
	return "Улика «%s»" % ev.get("id", "?")


def check_structure(data, file_id):
	ctx = Check()
	ctx.data = data
	if not isinstance(data, dict):
		ctx.add("unreadable", "Дело", "Файл не читается")
		return ctx
	if "schema_version" not in data:
		ctx.skipped = True
		return ctx
	ctx.skipped = False
	version = data.get("schema_version")
	if isinstance(version, bool) or not isinstance(version, (int, float)) or version != 2:
		ctx.add("schema", "Дело", "Неизвестная версия формата дела")
	if "language" in data and data.get("language") != "ru":
		ctx.add("language", "Дело", "Язык «%s» игра не поддерживает. Сейчас можно только «ru»." % data.get("language"))
	if not ctx.need_string(data, "id", "Дело", "идентификатор"):
		pass
	elif not ID_RE.match(data["id"]):
		ctx.add("bad_id", "Дело", "Идентификатор «%s» записан неверно" % data["id"])
	elif file_id and data["id"] != file_id:
		ctx.add("file_id", "Дело", "Имя файла не совпадает с идентификатором дела")
	ctx.need_string(data, "title", "Дело", "название")
	ctx.need_string(data, "briefing", "Дело", "брифинг")
	ctx.need_string(data, "atmosphere", "Дело", "атмосфера", allow_empty=True)
	if "world" in data and not is_str(data["world"]):
		ctx.add("world", "Дело", "Мир дела должен быть текстом")
	_investigator(ctx, data.get("investigator"))
	_window(ctx, data.get("time_window"))
	characters = data.get("characters")
	if not isinstance(characters, list) or len(characters) == 0:
		if "characters" not in data:
			ctx.add("missing", "Дело", "Не заполнено обязательное поле «персонажи»")
		elif not isinstance(characters, list):
			ctx.add("bad_type", "Дело", "Поле «персонажи» другого типа")
		else:
			ctx.add("characters", "Дело", "В деле нет персонажей")
		characters = []
	for ch in characters:
		if isinstance(ch, dict):
			_character(ctx, ch)
		else:
			ctx.add("bad_type", "Дело", "Поле «персонажи» другого типа")
	for where, rows in getattr(ctx, "_rel_pending", []):
		for row in rows if isinstance(rows, list) else []:
			if not isinstance(row, dict):
				continue
			other = row.get("character_id")
			if other in ctx.chars:
				continue
			# На себя уже отмечено отдельной ошибкой.
			if any(other == ch.get("id") for ch in ctx.data.get("characters", []) if isinstance(ch, dict)):
				continue
			ctx.add("relationships_missing", where, "В связях нет такого персонажа")
	evidence = data.get("evidence")
	if "evidence" not in data:
		ctx.add("missing", "Дело", "Не заполнено обязательное поле «улики»")
		evidence = []
	elif not isinstance(evidence, list):
		ctx.add("bad_type", "Дело", "Поле «улики» другого типа")
		evidence = []
	else:
		_evidence_list(ctx, evidence)
	_locks(ctx)
	_overlaps(ctx)
	_conflicts(ctx, data.get("conflicts", []) if "conflicts" in data else [])
	if "conflicts" in data and not isinstance(data["conflicts"], list):
		ctx.add("bad_type", "Дело", "Поле «конфликты» другого типа")
	_finale(ctx, data.get("finale"))
	_short_names(ctx, characters)
	if "starting_character_id" not in data:
		ctx.add("missing", "Дело", "Не заполнено обязательное поле «с кем начать»")
	elif data["starting_character_id"] not in ctx.chars:
		ctx.add("start_character", "Дело", "Стартовый персонаж не из дела")
	if not ctx.issues:
		_warnings(ctx, data)
	return ctx


def _investigator(ctx, inv):
	if not isinstance(inv, dict):
		ctx.add("investigator", "Следователь", "Нет следователя")
		return
	if inv.get("gender") not in ("male", "female"):
		ctx.add("investigator_gender", "Следователь", "Пол следователя должен быть «male» или «female»")
	if not nonempty(inv.get("description", "")):
		ctx.add("investigator_description", "Следователь", "Нет описания следователя")
	if "name" in inv and not is_str(inv["name"]):
		ctx.add("investigator_name", "Следователь", "Имя следователя должно быть строкой")


def _window(ctx, window):
	if not isinstance(window, dict):
		if window is None:
			ctx.add("missing", "Окно времени", "Не заполнено обязательное поле «окно времени»")
		else:
			ctx.add("bad_type", "Окно времени", "Поле «окно времени» другого типа")
		return
	start = ctx.tmin(window.get("start"), "Окно времени") if "start" in window else None
	end = ctx.tmin(window.get("end"), "Окно времени") if "end" in window else None
	if "start" not in window or "end" not in window:
		ctx.add("missing", "Окно времени", "Не заполнено обязательное поле «окно времени»")
		return
	if start is None or end is None:
		return
	if not start < end:
		ctx.add("window", "Окно времени", "Начало окна времени не раньше конца")
		return
	ctx.t1 = start
	ctx.t2 = end
	ctx.window_ok = True


def _character(ctx, ch):
	where = person_where(ch)
	if not ctx.reg(ch.get("id"), where):
		pass
	else:
		ctx.chars[ch["id"]] = ch
	ctx.need_string(ch, "name", where, "имя")
	where = person_where(ch)
	if ch.get("gender") not in ("male", "female"):
		ctx.add("gender", where, "Пол должен быть «male» или «female»")
	for key, label in (
		("role", "роль"),
		("biography", "биография"),
		("appearance", "внешность"),
		("behavior", "поведение"),
		("dialogue_goal", "цель в разговоре"),
		("attitude_to_investigator", "отношение к следователю"),
	):
		ctx.need_string(ch, key, where, label)
	ctx.need_string(ch, "greeting", where, "первая фраза", allow_empty=True)
	if ch.get("starting_emotion") not in EMOTIONS:
		ctx.add("emotion", where, "Нет такой эмоции")
	if ch.get("profanity") not in ("never", "sometimes", "often"):
		ctx.add("profanity", where, "Мат задан не из списка: никогда, иногда, часто")
	_name_forms(ctx, ch, where)
	_speech(ctx, ch, where)
	_temperament(ctx, ch, where)
	_openness(ctx, ch, where)
	_voice(ctx, ch, where)
	_relationships(ctx, ch, where)
	_stories(ctx, ch, where)
	_timeline(ctx, ch, where)
	for fact in ch.get("facts", []) if isinstance(ch.get("facts", []), list) else []:
		_fact(ctx, ch, fact, where)
	if "facts" in ch and not isinstance(ch["facts"], list):
		ctx.add("bad_type", where, "Поле «факты» другого типа")
	layers = ch.get("layers", [])
	if "layers" in ch and not isinstance(layers, list):
		ctx.add("bad_type", where, "Поле «слои» другого типа")
		layers = []
	_walk_layers(ctx, ch, layers if isinstance(layers, list) else [], None, None)


def _name_forms(ctx, ch, where):
	forms = ch.get("name_forms", {})
	if "name_forms" in ch and not isinstance(forms, dict):
		ctx.add("bad_type", where, "Поле «формы имени» другого типа")
		return
	if not isinstance(forms, dict):
		return
	for key in ("short", "gen", "dat"):
		if key in forms and not nonempty(forms[key]):
			ctx.add("name_form", where, "Форма имени пустая")


def _speech(ctx, ch, where):
	style = ch.get("speech_style")
	if not isinstance(style, dict):
		ctx.add("missing", where, "Не заполнено обязательное поле «манера речи»")
		return
	ctx.need_string(style, "description", where, "описание речи")
	lines = style.get("sample_lines", [])
	if "sample_lines" in style and not isinstance(lines, list):
		ctx.add("bad_type", where, "Поле «примеры реплик» другого типа")
		return
	if isinstance(lines, list):
		for line in lines:
			if not nonempty(line):
				ctx.add("empty", where, "Текст пустой")


def _temperament(ctx, ch, where):
	raw = ch.get("temperament", {})
	spot = "%s, типаж" % where
	if "temperament" in ch and not isinstance(raw, dict):
		ctx.add("bad_type", spot, "Поле «типаж» другого типа")
		return
	if not isinstance(raw, dict):
		raw = {}
	if "quiet_breakdown" in raw:
		ctx.add("quiet_breakdown", spot, "Поля тихого срыва больше нет: его пишут в признаках срыва")
	if raw.get("composure", "medium") not in COMPOSURE:
		ctx.add("composure", spot, "Самообладание задано не из списка")
	if raw.get("start", "relaxed") not in STEPS[:4]:
		ctx.add("temperament_start", spot, "Стартовое напряжение не может быть срывом")
	if raw.get("exposure", "breaks") not in ("breaks", "relieved"):
		ctx.add("exposure", spot, "Реакция на разоблачение задана не из списка")
	topics = raw.get("sore_topics", [])
	if not isinstance(topics, list):
		ctx.add("bad_type", spot, "Поле «больные темы» другого типа")
		topics = []
	for topic in topics:
		if not isinstance(topic, dict):
			ctx.add("bad_type", spot, "Поле «больные темы» другого типа")
			continue
		ctx.reg(topic.get("id"), spot)
		if not nonempty(topic.get("text", "")):
			ctx.add("sore_text", spot, "У больной темы пустой текст")
		if topic.get("strength") not in ("strong", "very_strong"):
			ctx.add("sore_strength", spot, "Сила больной темы задана не из списка")
	signs = raw.get("signs", {})
	if not isinstance(signs, dict):
		ctx.add("bad_type", spot, "Поле «признаки» другого типа")
		return
	for key, value in signs.items():
		if key not in STEPS:
			ctx.add("signs", spot, "Признак напряжения назван не ступенью")
		elif not nonempty(value):
			ctx.add("signs_empty", spot, "Признак напряжения пустой")


def _openness(ctx, ch, where):
	if "openness" in ch and ch.get("openness") not in OPENNESS:
		ctx.add("openness", where, OPENNESS_HINT)
	if "closed_topics" not in ch:
		return
	topics = ch.get("closed_topics")
	if not isinstance(topics, list):
		ctx.add("closed_topics", where, "Поле «закрытые темы» другого типа")
		return
	if len(topics) > 2:
		ctx.add("closed_topics", where, "Закрытых тем биографии не больше двух")
	for item in topics:
		if not nonempty(item):
			ctx.add("closed_topics", where, "Закрытая тема пустая")


def _voice(ctx, ch, where):
	voice = ch.get("voice")
	if not isinstance(voice, dict):
		ctx.add("missing", where, "Не заполнено обязательное поле «голос»")
		return
	heard = voice.get("tts_voice", "")
	if "tts_voice" in voice and not is_str(heard):
		ctx.add("bad_type", where, "Поле «голос» другого типа")
	elif is_str(heard) and heard != "" and not VOICE_RE.fullmatch(heard):
		ctx.add("tts_voice", where, "Имя голоса должно быть латиницей, от 2 до 32 букв")
	ctx.need_string(voice, "voice_style", where, "стиль голоса")
	fillers = voice.get("filler_lines", [])
	if "filler_lines" in voice and not isinstance(fillers, list):
		ctx.add("bad_type", where, "Поле «междометия» другого типа")
	elif isinstance(fillers, list):
		for line in fillers:
			if not nonempty(line):
				ctx.add("empty", where, "Текст пустой")


def _relationships(ctx, ch, where):
	rows = ch.get("relationships", [])
	if "relationships" in ch and not isinstance(rows, list):
		ctx.add("bad_type", where, "Поле «связи» другого типа")
		return
	if not isinstance(rows, list):
		return
	seen = []
	own = ch.get("id")
	for row in rows:
		if not isinstance(row, dict):
			ctx.add("bad_type", where, "Поле «связи» другого типа")
			continue
		other = row.get("character_id")
		if other == own:
			ctx.add("relationships", where, "Связь указывает на самого персонажа")
		elif other in seen:
			ctx.add("relationships_dup", where, "Связь с одним персонажем указана дважды")
		else:
			seen.append(other)
		if not nonempty(row.get("text", "")):
			ctx.add("empty", where, "Текст пустой")
	ctx._rel_pending = getattr(ctx, "_rel_pending", [])
	ctx._rel_pending.append((where, rows))


def _stories(ctx, ch, where):
	rows = ch.get("stories", [])
	if "stories" in ch and not isinstance(rows, list):
		ctx.add("bad_type", where, "Поле «истории» другого типа")
		return
	if not isinstance(rows, list):
		return
	for row in rows:
		if not isinstance(row, dict):
			ctx.add("story_type", where, "История записана не карточкой")
			continue
		ctx.reg(row.get("id"), where)
		if not nonempty(row.get("topic", "")) or not nonempty(row.get("text", "")):
			ctx.add("story", where, "У истории пустая тема или текст")


def _timeline(ctx, ch, where):
	rows = ch.get("timeline", [])
	if "timeline" in ch and not isinstance(rows, list):
		ctx.add("bad_type", where, "Поле «таймлайн» другого типа")
		return
	if not isinstance(rows, list):
		return
	prev_end = None
	for place in rows:
		if not isinstance(place, dict):
			ctx.add("bad_type", where, "Поле «таймлайн» другого типа")
			continue
		spot = "%s, «%s»" % (where, place.get("place") if nonempty(place.get("place", "")) else place.get("id", "?"))
		ctx.reg(place.get("id"), spot)
		ctx.need_string(place, "place", spot, "место")
		start = ctx.tmin(place.get("from"), spot) if "from" in place else None
		end = ctx.tmin(place.get("to"), spot) if "to" in place else None
		if "from" not in place or "to" not in place:
			ctx.add("missing", spot, "Не заполнено обязательное поле «время»")
			continue
		if start is None or end is None:
			continue
		if not start < end:
			ctx.add("time_order", spot, "Начало отрезка не раньше конца")
			continue
		if ctx.window_ok and not (ctx.t1 <= start and end <= ctx.t2):
			ctx.add("time_outside", spot, "Время вне окна дела")
		if prev_end is not None and start < prev_end:
			ctx.add("overlap", spot, "Отрезки пересекаются")
		prev_end = end
		_optional_text(ctx, place, spot)
		ctx.elem[place.get("id")] = {"kind": "place", "char": ch.get("id"), "f": start, "t": end}
		ctx.statements[place.get("id")] = (ch.get("id"), "place", start, end, place.get("place"), place.get("notebook_important", True))
		_attach_parts(ctx, place, place.get("id"), spot)
		_activities(ctx, ch, place, spot, start, end)


def _activities(ctx, ch, place, where, place_from, place_to):
	rows = place.get("activities", [])
	if "activities" in place and not isinstance(rows, list):
		ctx.add("bad_type", where, "Поле «что делал» другого типа")
		return
	if not isinstance(rows, list):
		return
	prev_end = None
	for act in rows:
		if not isinstance(act, dict):
			ctx.add("bad_type", where, "Поле «что делал» другого типа")
			continue
		spot = "%s, «%s»" % (person_where(ch), act.get("text") if nonempty(act.get("text", "")) else act.get("id", "?"))
		ctx.reg(act.get("id"), spot)
		ctx.need_string(act, "text", spot, "текст")
		start = ctx.tmin(act.get("from"), spot) if "from" in act else None
		end = ctx.tmin(act.get("to"), spot) if "to" in act else None
		if "from" not in act or "to" not in act:
			ctx.add("missing", spot, "Не заполнено обязательное поле «время»")
			continue
		if start is None or end is None:
			continue
		if not start < end:
			ctx.add("time_order", spot, "Начало отрезка не раньше конца")
			continue
		if not (place_from <= start and end <= place_to):
			ctx.add("activity_outside", spot, "«Что делал» выходит за своё «где был»")
		if ctx.window_ok and not (ctx.t1 <= start and end <= ctx.t2):
			ctx.add("time_outside", spot, "Время вне окна дела")
		if prev_end is not None and start < prev_end:
			ctx.add("overlap", spot, "Отрезки пересекаются")
		prev_end = end
		_optional_text(ctx, act, spot)
		ctx.elem[act.get("id")] = {"kind": "activity", "char": ch.get("id"), "f": start, "t": end, "place": place.get("id")}
		ctx.statements[act.get("id")] = (ch.get("id"), "activity", start, end, act.get("text"), act.get("notebook_important", True))
		_attach_parts(ctx, act, act.get("id"), spot)
		_events(ctx, ch, act, spot, start, end, place.get("id"))


def _events(ctx, ch, act, where, act_from, act_to, place_id):
	rows = act.get("events", [])
	if "events" in act and not isinstance(rows, list):
		ctx.add("bad_type", where, "Поле «события» другого типа")
		return
	if not isinstance(rows, list):
		return
	prev = None
	for event in rows:
		if not isinstance(event, dict):
			ctx.add("bad_type", where, "Поле «события» другого типа")
			continue
		spot = "%s, «%s»" % (person_where(ch), event.get("text") if nonempty(event.get("text", "")) else event.get("id", "?"))
		ctx.reg(event.get("id"), spot)
		ctx.need_string(event, "text", spot, "текст")
		if "time" not in event:
			ctx.add("missing", spot, "Не заполнено обязательное поле «время»")
			continue
		when = ctx.tmin(event.get("time"), spot)
		if when is None:
			continue
		if not (act_from <= when <= act_to):
			ctx.add("event_time", spot, "Событие вне своего «что делал»")
		if prev is not None and when < prev:
			ctx.add("event_order", spot, "События идут не по времени")
		prev = when
		_optional_text(ctx, event, spot)
		ctx.elem[event.get("id")] = {"kind": "event", "char": ch.get("id"), "f": when, "t": when, "place": place_id, "act": act.get("id")}
		ctx.statements[event.get("id")] = (ch.get("id"), "event", when, when, event.get("text"), event.get("notebook_important", True))
		_attach_parts(ctx, event, event.get("id"), spot)


def _fact(ctx, ch, fact, where):
	if not isinstance(fact, dict):
		ctx.add("bad_type", where, "Поле «факты» другого типа")
		return
	spot = "%s, «%s»" % (where, fact.get("text").strip() if nonempty(fact.get("text", "")) else fact.get("id", "?"))
	ctx.reg(fact.get("id"), spot)
	ctx.need_string(fact, "text", spot, "текст")
	_optional_text(ctx, fact, spot)
	ctx.elem[fact.get("id")] = {"kind": "fact", "char": ch.get("id")}
	ctx.statements[fact.get("id")] = (ch.get("id"), "fact", None, None, fact.get("text"), fact.get("notebook_important", True))
	_attach_parts(ctx, fact, fact.get("id"), spot)


def _optional_text(ctx, obj, where):
	if "details" in obj and not is_str(obj["details"]):
		ctx.add("bad_type", where, "Поле «подробности» другого типа")
	if "notebook_important" in obj and not isinstance(obj["notebook_important"], bool):
		ctx.add("bad_type", where, "Поле «важность для блокнота» другого типа")
	if "note" in obj:
		if not is_str(obj.get("note")):
			ctx.add("bad_type", where, "Поле «заметка» другого типа")
		elif obj.get("note").strip() == "":
			ctx.add("note", where, "Заметка пустая")


def _walk_layers(ctx, ch, layers, parent, parent_cov):
	if not isinstance(layers, list):
		return
	for layer in layers:
		if not isinstance(layer, dict):
			ctx.add("bad_type", person_where(ch), "Поле «слои» другого типа")
			continue
		where = layer_where(ch, layer)
		ctx.reg(layer.get("id"), where)
		ctx.need_string(layer, "lie_motive", where, "мотив лжи")
		if "break_note" in layer and not nonempty(layer.get("break_note", "")):
			ctx.add("break_note", where, "Пометка о снятой лжи пустая")
		if "reveal_note" in layer and not nonempty(layer.get("reveal_note", "")):
			ctx.add("reveal_note", where, "Пометка «улика раскрыла» пустая")
		target_ok, cov = _target(ctx, ch, layer, where)
		if parent_cov is not None and target_ok and not cov <= parent_cov:
			ctx.add("coverage", where, "Охват подслоя выходит за слой выше")
		target = layer.get("target") if isinstance(layer.get("target"), dict) else {}
		if target.get("type") in ("event", "fact", "activity", "place"):
			_legend(ctx, layer, where)
		if target_ok:
			_inner(ctx, ch, layer, where, cov)
			ctx.layers[layer.get("id")] = {
				"char": ch.get("id"),
				"parent": parent,
				"cov": cov,
				"lock": layer.get("lock", []),
				"L": layer,
			}
			if not (isinstance(layer.get("legend"), dict) and layer["legend"].get("hide") is True):
				ctx.statements[layer.get("id")] = (ch.get("id"), "legend", None, None, layer.get("legend", {}).get("text"), True)
				_attach_parts(ctx, layer.get("legend") if isinstance(layer.get("legend"), dict) else {}, layer.get("id"), where)
		if layer.get("lock", []) is None and layer.get("sub_layers"):
			ctx.add("null_sublayers", where, "Под слоем, который нельзя снять, не бывает слоёв")
		subs = layer.get("sub_layers", [])
		if "sub_layers" in layer and not isinstance(subs, list):
			ctx.add("bad_type", where, "Поле «подслои» другого типа")
			subs = []
		_walk_layers(ctx, ch, subs if isinstance(subs, list) else [], layer.get("id"), cov if target_ok else None)


def _target(ctx, ch, layer, where):
	target = layer.get("target")
	if not isinstance(target, dict):
		ctx.add("target_type", where, "Цель слоя задана неверно")
		return False, set()
	kind = target.get("type")
	ids = target.get("ids")
	if kind not in ("event", "fact", "activity", "place") or not isinstance(ids, list) or len(ids) == 0:
		ctx.add("target_type", where, "Цель слоя задана неверно")
		return False, set()
	if kind in ("event", "fact") and len(ids) != 1:
		ctx.add("target_count", where, "У события или факта в цели должен быть один идентификатор")
		return False, set()
	resolved = []
	ok = True
	for item in ids:
		found = ctx.elem.get(item)
		if not found or found.get("char") != ch.get("id"):
			ctx.add("target_owner", where, "Цель ссылается не на своего персонажа")
			ok = False
			continue
		if found.get("kind") != kind:
			ctx.add("target_kind", where, "Цель ссылается не на тот вид записи")
			ok = False
			continue
		resolved.append(found)
	if not ok or len(resolved) != len(ids):
		return False, set()
	if kind == "activity":
		places = {item.get("place") for item in resolved}
		if len(places) != 1:
			ctx.add("target_place", where, "Отрезки «что делал» из разных мест")
			return False, set()
	if kind in ("activity", "place"):
		order = _ordered_ids(ctx, ch, kind, resolved[0])
		indexes = []
		for item in ids:
			if item not in order:
				ctx.add("target_span", where, "Отрезки в цели не соседние")
				return False, set()
			indexes.append(order.index(item))
		if indexes != sorted(indexes) or len(indexes) != len(set(indexes)):
			ctx.add("target_order", where, "Отрезки в цели идут не по порядку")
			return False, set()
		if indexes[-1] - indexes[0] + 1 != len(indexes):
			ctx.add("target_span", where, "Отрезки в цели не соседние")
			return False, set()
	cov = set()
	for item in ids:
		cov.add(item)
		for other, found in ctx.elem.items():
			if found.get("char") != ch.get("id"):
				continue
			if kind == "place" and found.get("place") == item:
				cov.add(other)
			if kind == "activity" and found.get("act") == item:
				cov.add(other)
	return True, cov


def _ordered_ids(ctx, ch, kind, sample):
	order = []
	for ch_id, body in ctx.chars.items():
		if ch_id != ch.get("id"):
			continue
		for place in body.get("timeline", []):
			if not isinstance(place, dict):
				continue
			if kind == "place":
				order.append(place.get("id"))
			elif sample.get("place") == place.get("id"):
				for act in place.get("activities", []):
					if isinstance(act, dict):
						order.append(act.get("id"))
	return order


def _legend(ctx, layer, where):
	legend = layer.get("legend")
	target = layer.get("target") if isinstance(layer.get("target"), dict) else {}
	kind = target.get("type")
	if not isinstance(legend, dict) or kind not in ("event", "fact", "activity", "place"):
		ctx.add("legend_form", where, "Легенда записана не по правилам")
		return
	hide = legend.get("hide") is True
	has_text = "text" in legend
	if kind in ("event", "fact"):
		if has_text == hide:
			ctx.add("legend_form", where, "Легенда записана не по правилам")
	elif kind == "activity":
		if not has_text or hide:
			ctx.add("legend_form", where, "Легенда записана не по правилам")
	elif not has_text or "place" not in legend or hide:
		ctx.add("legend_form", where, "Легенда записана не по правилам")
	if has_text and not nonempty(legend.get("text", "")):
		ctx.add("empty", where, "Текст пустой")
	if "place" in legend and not nonempty(legend.get("place", "")):
		ctx.add("empty", where, "Текст пустой")
	if "details" in legend and not is_str(legend["details"]):
		ctx.add("bad_type", where, "Поле «подробности» другого типа")
	if "note" in legend:
		if not is_str(legend.get("note")):
			ctx.add("bad_type", where, "Поле «заметка» другого типа")
		elif legend.get("note").strip() == "":
			ctx.add("note", where, "Заметка пустая")
	if "weak_spots" in legend and not is_str(legend["weak_spots"]):
		ctx.add("bad_type", where, "Поле «слабые места» другого типа")
	if "events_default" in layer and layer["events_default"] not in ("hide", "keep"):
		ctx.add("events_default", where, "Для событий внутри нужно «hide» или «keep»")


def _inner(ctx, ch, layer, where, cov):
	target = layer.get("target") if isinstance(layer.get("target"), dict) else {}
	kind = target.get("type")
	rows = layer.get("inner_events", [])
	if kind not in ("activity", "place"):
		if rows:
			ctx.add("inner_wrong", where, "Решение по событиям внутри бывает только у места и занятия")
		return
	if "inner_events" in layer and not isinstance(rows, list):
		ctx.add("bad_type", where, "Поле «события внутри» другого типа")
		return
	if not isinstance(rows, list):
		return
	seen = set()
	for row in rows:
		if not isinstance(row, dict):
			ctx.add("inner_form", where, "У события внутри должно быть ровно одно: оставить, скрыть или заменить")
			continue
		event_id = row.get("event_id")
		found = ctx.elem.get(event_id)
		if event_id not in cov or not found or found.get("kind") != "event":
			ctx.add("inner_outside", where, "Событие внутри не из охвата слоя")
			continue
		if event_id in seen:
			ctx.add("inner_dup", where, "Событие внутри указано дважды")
		seen.add(event_id)
		picked = [key for key in ("keep", "hide", "text") if key in row]
		if len(picked) != 1:
			ctx.add("inner_form", where, "У события внутри должно быть ровно одно: оставить, скрыть или заменить")
			continue
		if "keep" in row and row["keep"] is not True:
			ctx.add("inner_form", where, "У события внутри должно быть ровно одно: оставить, скрыть или заменить")
		if "hide" in row and row["hide"] is not True:
			ctx.add("inner_form", where, "У события внутри должно быть ровно одно: оставить, скрыть или заменить")
		if "text" in row:
			if not nonempty(row.get("text", "")):
				ctx.add("empty", where, "Текст пустой")
			else:
				sid = "%s/%s" % (layer.get("id"), event_id)
				ctx.statements[sid] = (ch.get("id"), "event", found.get("f"), found.get("t"), row.get("text"), True)
				_attach_parts(ctx, row, sid, where)
			if "details" in row and not is_str(row["details"]):
				ctx.add("bad_type", where, "Поле «подробности» другого типа")


def _locks(ctx):
	for layer_id, layer in ctx.layers.items():
		ch = ctx.chars.get(layer["char"], {})
		body = layer["L"]
		where = layer_where(ch, body)
		lock = body.get("lock", [])
		if lock is None:
			continue
		if not isinstance(lock, list) or len(lock) == 0:
			ctx.add("empty_lock", where, "В замке нет ни одного способа")
			continue
		shows = {}
		for way in lock:
			if not isinstance(way, list) or len(way) == 0:
				ctx.add("empty_way", where, "В способе замка нет условий")
				continue
			for cond in way:
				if not isinstance(cond, dict):
					ctx.add("lock_shape", where, "Условие замка должно быть уликой или показанием")
					continue
				has_ev = "evidence" in cond
				has_st = "statement" in cond
				if has_ev == has_st:
					ctx.add("lock_shape", where, "Условие замка должно быть уликой или показанием")
					continue
				if "require_show" in cond and not has_ev:
					ctx.add("require_show_kind", where, "«Показать» бывает только у улики")
				if has_ev:
					if cond["evidence"] not in ctx.evidence:
						ctx.add("lock_evidence", where, "В замке нет такой улики")
					flag = cond.get("require_show", False)
					if not isinstance(flag, bool):
						ctx.add("bad_type", where, "Поле «показать» другого типа")
					elif shows.setdefault(cond["evidence"], flag) != flag:
						ctx.add("require_show", where, "У одной улики в замке по-разному стоит «показать»")
				else:
					_lock_statement(ctx, layer, cond.get("statement"), where)
					_lock_parts(ctx, cond, cond.get("statement"), where)


def _lock_statement(ctx, layer, statement, where):
	if statement in ctx.statements:
		if ctx.statements[statement][0] == layer["char"]:
			ctx.add("lock_own", where, "Показание в замке — слова того же персонажа")
		return
	hidden = ctx.layers.get(statement)
	if hidden and isinstance(hidden["L"].get("legend"), dict) and hidden["L"]["legend"].get("hide") is True:
		ctx.add("lock_hidden", where, "Показание в замке — скрывающая легенда, её нельзя произнести")
		return
	# Скрывающая легенда не попадает в таблицу слоёв, если цель слоя была отвергнута.
	# Ищем её по исходному делу.
	if _is_hidden_layer(ctx.data, statement):
		ctx.add("lock_hidden", where, "Показание в замке — скрывающая легенда, её нельзя произнести")
		return
	ctx.add("lock_missing", where, "В замке нет такого показания")


def _is_hidden_layer(data, layer_id):
	def walk(layers):
		for layer in layers if isinstance(layers, list) else []:
			if isinstance(layer, dict) and layer.get("id") == layer_id:
				legend = layer.get("legend")
				return isinstance(legend, dict) and legend.get("hide") is True
			found = walk(layer.get("sub_layers", []) if isinstance(layer, dict) else [])
			if found:
				return True
		return False
	for ch in data.get("characters", []) if isinstance(data.get("characters"), list) else []:
		if isinstance(ch, dict) and walk(ch.get("layers", [])):
			return True
	return False


def _overlaps(ctx):
	ids = list(ctx.layers)
	for index, left in enumerate(ids):
		for right in ids[index + 1:]:
			a = ctx.layers[left]
			b = ctx.layers[right]
			if a["char"] != b["char"] or not (a["cov"] & b["cov"]):
				continue
			if left in _ancestors(ctx, right) or right in _ancestors(ctx, left):
				continue
			ctx.add("layer_overlap", "Слои «%s» и «%s»" % (left, right), "Слои пересекаются, хотя не вложены друг в друга")


def _ancestors(ctx, layer_id):
	found = []
	parent = ctx.layers[layer_id]["parent"]
	while parent:
		found.append(parent)
		parent = ctx.layers.get(parent, {}).get("parent")
	return found


def _evidence_list(ctx, rows):
	holders = []
	starting = False
	for ev in rows:
		if not isinstance(ev, dict):
			ctx.add("bad_type", "Дело", "Поле «улики» другого типа")
			continue
		where = evidence_where(ev)
		if ctx.reg(ev.get("id"), where):
			ctx.evidence[ev.get("id")] = ev
		ctx.need_string(ev, "title", where, "название")
		ctx.need_string(ev, "short_description", where, "краткое описание")
		ctx.need_string(ev, "full_text", where, "полный текст")
		if ev.get("type") not in ("document", "item", "place"):
			ctx.add("evidence_type", where, "Тип улики должен быть документ, предмет или место")
		if "open_condition" in ev:
			ctx.add("open_condition", where, "Поле «когда открыть» отложено и в деле не пишется")
		holder = ev.get("holder_fact")
		if holder not in (None,):
			found = ctx.elem.get(holder)
			if not found or found.get("kind") != "fact":
				ctx.add("holder_fact", where, "Улика ссылается не на факт")
			else:
				holders.append(holder)
		else:
			starting = True
		_marks(ctx, ev, where)
	if len(holders) != len(set(holders)):
		ctx.add("shared_holder", "Дело", "Две улики ссылаются на один факт")
	if rows and not starting:
		ctx.add("no_starting", "Дело", "Нет стартовой улики")


def _marks(ctx, ev, where):
	rows = ev.get("time_marks", [])
	if "time_marks" in ev and not isinstance(rows, list):
		ctx.add("bad_type", where, "Поле «отметки времени» другого типа")
		return
	if not isinstance(rows, list):
		return
	for mark in rows:
		spot = "%s, отметка" % where
		if not isinstance(mark, dict):
			ctx.add("mark_shape", spot, "У отметки должно быть либо время, либо начало и конец")
			continue
		if not nonempty(mark.get("label", "")):
			ctx.add("mark_label", spot, "У отметки времени пустая подпись")
		has_time = "time" in mark
		has_range = "from" in mark or "to" in mark
		if has_time == has_range or (has_range and ("from" not in mark or "to" not in mark)):
			ctx.add("mark_shape", spot, "У отметки должно быть либо время, либо начало и конец")
			continue
		if has_time:
			when = ctx.tmin(mark.get("time"), spot)
			if when is None or not ctx.window_ok:
				continue
			if not (ctx.t1 <= when <= ctx.t2):
				_mark_outside(ctx, mark.get("time"), when, spot)
			continue
		start = ctx.tmin(mark.get("from"), spot)
		end = ctx.tmin(mark.get("to"), spot)
		if start is None or end is None or not ctx.window_ok:
			continue
		if start > end:
			ctx.add("mark_order", spot, "Начало отметки позже конца")
			continue
		if not (ctx.t1 <= start and end <= ctx.t2):
			raw = mark.get("from") if start < ctx.t1 else mark.get("to")
			_mark_outside(ctx, raw, start if start < ctx.t1 else end, spot)


def _mark_outside(ctx, raw, minute, where):
	if is_str(raw) and TIME_RE.fullmatch(raw) and " " not in raw:
		day2 = minute + 1440
		if ctx.t1 <= day2 <= ctx.t2:
			ctx.add("mark_midnight", where, "Время после полуночи без номера дня. Нужно «2 00:30», а не «00:30»")
			return
	ctx.add("mark_outside", where, "Отметка времени вне окна дела")


def _conflicts(ctx, rows):
	if not isinstance(rows, list):
		return
	pairs = set()
	for row in rows:
		if not isinstance(row, dict):
			ctx.add("bad_type", "Дело", "Поле «конфликты» другого типа")
			continue
		where = "Конфликт «%s»" % row.get("id", "?")
		ctx.reg(row.get("id"), where)
		ctx.need_string(row, "description", where, "пояснение")
		kinds = []
		broken = False
		for side in (row.get("a"), row.get("b")):
			if side in ctx.statements:
				kinds.append(("s", ctx.statements[side][0]))
			elif side in ctx.evidence:
				kinds.append(("e", None))
			else:
				ctx.add("conflict_side", where, "Сторона конфликта не показание и не улика")
				broken = True
		if broken or len(kinds) != 2:
			continue
		if all(kind == "e" for kind, _owner in kinds):
			ctx.add("conflict_statement", where, "В конфликте нет показания")
		if all(kind == "s" for kind, _owner in kinds) and kinds[0][1] == kinds[1][1]:
			ctx.add("conflict_same", where, "Два показания конфликта — одного персонажа")
		pair = frozenset((row.get("a"), row.get("b")))
		if pair in pairs:
			ctx.add("dup_conflict", where, "Такая пара конфликта уже есть")
		pairs.add(pair)
		_side_parts(ctx, row, "a", where)
		_side_parts(ctx, row, "b", where)


def _attach_parts(ctx, source, statement_id, where):
	if not isinstance(source, dict) or "parts" not in source:
		return
	rows = source.get("parts")
	if not isinstance(rows, list):
		ctx.add("bad_type", where, "Поле «части» другого типа")
		return
	seen = set()
	clean = []
	for row in rows:
		if not isinstance(row, dict):
			ctx.add("bad_type", where, "Часть показания другого типа")
			continue
		part_id = str(row.get("id", "")).strip()
		if not part_id or ID_RE.match(part_id) is None:
			ctx.add("bad_id", where, "Идентификатор части «%s» записан неверно" % part_id)
			continue
		if part_id in seen:
			ctx.add("dup_id", where, "Часть «%s» указана дважды" % part_id)
			continue
		seen.add(part_id)
		name = str(row.get("name", "")).strip()
		if not name:
			ctx.add("empty", where, "У части показания пустое имя")
		part_type = str(row.get("type", "text")).strip() or "text"
		value = row.get("value", "")
		if not isinstance(value, str):
			ctx.add("bad_type", where, "Значение части показания другого типа")
			continue
		if part_type == "time" and value.strip():
			ctx.tmin(value, where)
		part_note = ""
		if "note" in row:
			if not is_str(row.get("note")):
				ctx.add("bad_type", where, "Поле «вставка» другого типа")
				continue
			part_note = row.get("note").strip()
			if part_note == "" and part_type != "time":
				ctx.add("note", where, "Вставка части пустая")
		packed = {"id": part_id, "type": part_type, "value": value.strip()}
		if part_note:
			packed["note"] = part_note
		clean.append(packed)
	_note_against_parts(ctx, source, clean, where)
	ctx.statement_parts[statement_id] = clean


def _note_fold(text):
	return " ".join(str(text).lower().replace("ё", "е").split())


def _note_has(hay, needle):
	piece = _note_fold(needle)
	if len(piece) < 2:
		return False
	return piece in _note_fold(hay)


def _note_against_parts(ctx, source, parts, where):
	note = source.get("note") if isinstance(source, dict) and is_str(source.get("note", "")) else ""
	for part in parts:
		if _note_has(note, part.get("value", "")):
			ctx.add("note_part", where, "Заметка содержит значение части")
			break
	for part in parts:
		if part.get("type") == "time" and str(part.get("note", "")).strip():
			ctx.add("note_part", where, "У части «время» вставка не пишется: час подставится сам")
			break
	for part in parts:
		if part.get("type") == "time":
			continue
		insert = str(part.get("note", "")).strip()
		if not insert:
			continue
		if _note_has(note, insert):
			ctx.add("note_part", where, "Заметка повторяет вставку")
			return
		for other in parts:
			if other is part:
				continue
			if _note_has(insert, other.get("value", "")):
				ctx.add("note_part", where, "Вставка повторяет значение другой части")
				return


def _lock_parts(ctx, card, statement, where):
	known = {row["id"]: row["type"] for row in ctx.statement_parts.get(statement, [])}
	if "parts" in card:
		rows = card.get("parts")
		if not isinstance(rows, list):
			ctx.add("bad_type", where, "Поле «нужные части» другого типа")
		else:
			for part_id in rows:
				if not isinstance(part_id, str) or not part_id.strip():
					ctx.add("bad_type", where, "Идентификатор нужной части другого типа")
				elif statement in ctx.statements and part_id not in known:
					ctx.add("lock_part", where, "В замке нет такой части показания: %s" % part_id)
	if "exact_time" in card:
		if not isinstance(card.get("exact_time"), bool):
			ctx.add("bad_type", where, "Поле «точное время» другого типа")
		elif card.get("exact_time") is True and "time" not in known.values():
			ctx.add("exact_time", where, "Точное время запрошено, а у показания нет части «время»")


def _side_parts(ctx, body, letter, where):
	parts_key = "%s_parts" % letter
	exact_key = "%s_exact_time" % letter
	if parts_key not in body and exact_key not in body:
		return
	side = body.get(letter)
	if side not in ctx.statements:
		ctx.add("conflict_part", where, "Части конфликта бывают только у показания")
		return
	card = {}
	if parts_key in body:
		card["parts"] = body.get(parts_key)
	if exact_key in body:
		card["exact_time"] = body.get(exact_key)
	_lock_parts(ctx, card, side, where)


def _finale(ctx, finale):
	if not isinstance(finale, dict):
		ctx.add("missing", "Финал", "Не заполнено обязательное поле «финал»")
		return
	if finale.get("killer_id") not in ctx.chars:
		ctx.add("killer", "Финал", "Убийца — не персонаж дела")
	ctx.need_string(finale, "final_text", "Финал", "текст финала")
	for key, label in (("motive_options", "мотивы"), ("method_options", "способ")):
		options = finale.get(key)
		if not isinstance(options, list):
			ctx.add("missing", "Финал", "Не заполнено обязательное поле «%s»" % label)
			continue
		if len(options) < 2:
			ctx.add("finale_count", "Финал", "В мотивах и в способе нужно хотя бы два варианта")
			continue
		correct = 0
		for option in options:
			if not isinstance(option, dict) or not nonempty(option.get("text", "")):
				ctx.add("empty", "Финал", "Текст пустой")
				continue
			if option.get("correct", False) is True:
				correct += 1
			elif "correct" in option and not isinstance(option["correct"], bool):
				ctx.add("bad_type", "Финал", "Поле «верный» другого типа")
		if correct != 1:
			ctx.add("finale_correct", "Финал", "Среди вариантов должен быть один верный")


def _short_names(ctx, characters):
	shorts = []
	for ch in characters:
		if not isinstance(ch, dict):
			continue
		forms = ch.get("name_forms") if isinstance(ch.get("name_forms"), dict) else {}
		short = forms.get("short")
		if nonempty(short):
			shorts.append(short.strip())
		elif nonempty(ch.get("name", "")):
			shorts.append(ch["name"].strip())
	if len(shorts) != len(set(shorts)):
		ctx.add("short_names", "Дело", "Короткие имена персонажей совпадают")


def _warnings(ctx, data):
	if not str(data.get("world", "")).strip():
		ctx.warn("нет world: фона мира для разговоров не о деле (DATA_MODEL §2.1)")
	for ch in data.get("characters", []):
		if not isinstance(ch, dict):
			continue
		stories = ch.get("stories", [])
		if not stories:
			ctx.warn("%s: нет stories для разговоров не о деле (DATA_MODEL §2.2)" % ch.get("id"))
		total = 0
		for story in stories if isinstance(stories, list) else []:
			if isinstance(story, dict):
				total += len(str(story.get("text", "")))
				if CLOCK_IN_TEXT.search(str(story.get("text", ""))):
					ctx.warn("%s: время в истории — истории не должны задевать вечер дела" % story.get("id"))
		if isinstance(stories, list) and (len(stories) > 8 or total > 2000):
			ctx.warn("%s: историй больше 8 или длиннее 2000 символов — промпт растёт" % ch.get("id"))
		temper = ch.get("temperament") if isinstance(ch.get("temperament"), dict) else {}
		topics = temper.get("sore_topics", [])
		if isinstance(topics, list) and len(topics) > 4:
			ctx.warn("%s больше четырёх больных тем" % ch.get("id"))
		start = temper.get("start", "relaxed")
		if ch.get("starting_emotion") not in ALLOWED.get(start, []):
			ctx.warn("%s starting_emotion %s недопустима на ступени %s" % (ch.get("id"), ch.get("starting_emotion"), start))
		if not nonempty(ch.get("greeting", "")):
			ctx.warn("%s: нет первой фразы" % ch.get("id"))
	for ev in data.get("evidence", []) if isinstance(data.get("evidence"), list) else []:
		if isinstance(ev, dict) and CLOCK_IN_TEXT.search(str(ev.get("full_text", ""))) and not ev.get("time_marks"):
			ctx.warn("%s: время в тексте, но нет time_marks" % ev.get("id"))
	used = set()
	for layer in ctx.layers.values():
		lock = layer["lock"]
		if not lock:
			continue
		for way in lock:
			if not isinstance(way, list):
				continue
			for cond in way:
				if isinstance(cond, dict) and cond.get("evidence"):
					used.add(cond["evidence"])
	for row in data.get("conflicts", []) if isinstance(data.get("conflicts"), list) else []:
		if isinstance(row, dict):
			used.add(row.get("a"))
			used.add(row.get("b"))
	for ev in data.get("evidence", []) if isinstance(data.get("evidence"), list) else []:
		if isinstance(ev, dict) and ev.get("holder_fact") and ev.get("id") not in used:
			ctx.warn("%s: открываемая улика не используется в замках/конфликтах" % ev.get("id"))


def check_play(ctx):
	issues = []
	removed = set()

	def active(layer_id):
		if layer_id in removed:
			return False
		parent = ctx.layers[layer_id]["parent"]
		while parent:
			if parent not in removed:
				return False
			parent = ctx.layers[parent]["parent"]
		return True

	def visible():
		vis = set()
		for statement in ctx.statements:
			if statement in ctx.layers:
				if active(statement):
					vis.add(statement)
				continue
			if "/" in statement:
				layer_id = statement.split("/")[0]
				if active(layer_id):
					vis.add(statement)
				continue
			covering = [layer_id for layer_id, layer in ctx.layers.items() if statement in layer["cov"] and layer_id not in removed]
			if not covering:
				vis.add(statement)
				continue
			top = [layer_id for layer_id in covering if active(layer_id)]
			if not top:
				continue
			body = ctx.layers[top[0]]["L"]
			found = ctx.elem.get(statement, {})
			if found.get("kind") == "event" and body.get("target", {}).get("type") in ("activity", "place"):
				inner = {row.get("event_id"): row for row in body.get("inner_events", []) if isinstance(row, dict)}
				if statement in inner and inner[statement].get("keep"):
					vis.add(statement)
				elif statement not in inner and body.get("events_default", "hide") == "keep":
					vis.add(statement)
		return vis

	heard = set()
	opened = {ev["id"] for ev in ctx.data.get("evidence", []) if isinstance(ev, dict) and not ev.get("holder_fact")}
	for _step in range(100):
		changed = False
		now = visible()
		fresh = now - heard
		if fresh:
			heard |= fresh
			changed = True
		for ev in ctx.data.get("evidence", []):
			if not isinstance(ev, dict) or ev.get("id") in opened:
				continue
			if ev.get("holder_fact") and ev["holder_fact"] in now:
				opened.add(ev["id"])
				changed = True
		keys = {"evidence:%s" % ev for ev in opened} | {"statement:%s" % item for item in heard}
		for layer_id, layer in ctx.layers.items():
			if layer_id in removed or layer["lock"] is None or not active(layer_id):
				continue
			for way in layer["lock"]:
				need = set()
				for cond in way:
					if "evidence" in cond:
						need.add("evidence:" + cond["evidence"])
					else:
						need.add("statement:" + cond["statement"])
				if need <= keys:
					removed.add(layer_id)
					changed = True
					break
		if not changed:
			break
	for layer_id, layer in ctx.layers.items():
		if layer["lock"] is not None and layer_id not in removed:
			issues.append({"code": "unreachable_lock", "where": layer_id, "what": "замок недостижим: %s" % layer_id})
	for ev in ctx.data.get("evidence", []):
		if isinstance(ev, dict) and ev.get("id") not in opened:
			issues.append({"code": "unreachable_evidence", "where": ev.get("id"), "what": "улика недостижима: %s" % ev.get("id")})
	for row in ctx.data.get("conflicts", []) if isinstance(ctx.data.get("conflicts"), list) else []:
		if not isinstance(row, dict):
			continue
		for side in (row.get("a"), row.get("b")):
			if side in ctx.statements and side not in heard:
				issues.append({"code": "unreachable_statement", "where": side, "what": "показание из конфликта недоступно: %s" % side})
	return issues


def with_defaults(data):
	data = deepcopy(data)
	if not isinstance(data, dict):
		return data
	data.setdefault("language", "ru")
	data.setdefault("world", "")
	data.setdefault("conflicts", [])
	inv = data.get("investigator")
	if isinstance(inv, dict):
		inv.setdefault("name", "")
	for ch in data.get("characters") or []:
		if isinstance(ch, dict):
			_char_defaults(ch)
	for ev in data.get("evidence") or []:
		if isinstance(ev, dict):
			ev.setdefault("holder_fact", None)
			ev.setdefault("time_marks", [])
	finale = data.get("finale")
	if isinstance(finale, dict):
		for key in ("motive_options", "method_options"):
			for option in finale.get(key) or []:
				if isinstance(option, dict):
					option.setdefault("correct", False)
	return data


def _char_defaults(ch):
	ch.setdefault("name_forms", {})
	ch.setdefault("relationships", [])
	ch.setdefault("stories", [])
	ch.setdefault("timeline", [])
	ch.setdefault("facts", [])
	ch.setdefault("layers", [])
	ch.setdefault("openness", "ordinary")
	ch.setdefault("closed_topics", [])
	temper = ch.get("temperament")
	if not isinstance(temper, dict):
		temper = {}
		ch["temperament"] = temper
	temper.setdefault("composure", "medium")
	temper.setdefault("start", "relaxed")
	temper.setdefault("sore_topics", [])
	temper.setdefault("exposure", "breaks")
	temper.setdefault("signs", {})
	style = ch.get("speech_style")
	if isinstance(style, dict):
		style.setdefault("sample_lines", [])
	voice = ch.get("voice")
	if isinstance(voice, dict):
		voice.setdefault("tts_voice", "")
		voice.setdefault("filler_lines", [])
	for place in ch.get("timeline") or []:
		if not isinstance(place, dict):
			continue
		place.setdefault("details", "")
		place.setdefault("notebook_important", True)
		place.setdefault("activities", [])
		for act in place["activities"]:
			if not isinstance(act, dict):
				continue
			act.setdefault("details", "")
			act.setdefault("notebook_important", True)
			act.setdefault("events", [])
			for event in act["events"]:
				if isinstance(event, dict):
					event.setdefault("details", "")
					event.setdefault("notebook_important", True)
	for fact in ch.get("facts") or []:
		if isinstance(fact, dict):
			fact.setdefault("details", "")
			fact.setdefault("notebook_important", True)
	for layer in ch.get("layers") or []:
		_layer_defaults(layer)


def _layer_defaults(layer):
	if not isinstance(layer, dict):
		return
	target = layer.get("target") if isinstance(layer.get("target"), dict) else {}
	if target.get("type") in ("activity", "place"):
		layer.setdefault("events_default", "hide")
		layer.setdefault("inner_events", [])
	layer.setdefault("sub_layers", [])
	legend = layer.get("legend")
	if isinstance(legend, dict):
		legend.setdefault("details", "")
		legend.setdefault("weak_spots", "")
		for row in layer.get("inner_events") or []:
			if isinstance(row, dict) and "text" in row:
				row.setdefault("details", "")
	for sub in layer.get("sub_layers") or []:
		_layer_defaults(sub)


def normalize_times(value):
	if isinstance(value, dict):
		for key in list(value):
			item = value[key]
			if key in TIME_KEYS and isinstance(item, str):
				value[key] = _norm_time(item)
			else:
				normalize_times(item)
	elif isinstance(value, list):
		for item in value:
			normalize_times(item)


def _norm_time(value):
	match = TIME_RE.fullmatch(value)
	if not match:
		return value
	day = int(match.group(1) or 1)
	clock = "%s:%s" % (match.group(2), match.group(3))
	if day == 1:
		return clock
	return "%d %s" % (day, clock)


def canonical(value):
	if value is None:
		return "null"
	if value is True:
		return "true"
	if value is False:
		return "false"
	if isinstance(value, int) and not isinstance(value, bool):
		return str(value)
	if isinstance(value, float):
		if value.is_integer():
			return str(int(value))
		return json.dumps(value)
	if isinstance(value, str):
		return json.dumps(value, ensure_ascii=False)
	if isinstance(value, list):
		return "[" + ",".join(canonical(item) for item in value) + "]"
	if isinstance(value, dict):
		keys = sorted(value)
		return "{" + ",".join(canonical(key) + ":" + canonical(value[key]) for key in keys) + "}"
	return json.dumps(value, ensure_ascii=False)


def case_hash(data):
	body = with_defaults(data)
	normalize_times(body)
	raw = canonical(body).encode("utf-8")
	return hashlib.sha256(raw).hexdigest()


def report(path):
	print("FILE %s" % path)
	try:
		with open(path, encoding="utf-8") as handle:
			data = json.load(handle)
	except Exception:
		print("STRUCT 1")
		print("unreadable\tДело\tФайл не читается")
		print("PLAY 0")
		print("WARN 0")
		print("HASH")
		return False
	if not isinstance(data, dict):
		print("STRUCT 1")
		print("unreadable\tДело\tФайл не читается")
		print("PLAY 0")
		print("WARN 0")
		print("HASH")
		return False
	file_id = path.replace("\\", "/").rsplit("/", 1)[-1]
	if file_id.endswith(".json"):
		file_id = file_id[:-5]
	ctx = check_structure(data, file_id)
	if getattr(ctx, "skipped", False):
		print("SKIP")
		print("STRUCT 0")
		print("PLAY 0")
		print("WARN 0")
		print("HASH")
		return True
	print("STRUCT %d" % len(ctx.issues))
	for issue in ctx.issues:
		print("%s\t%s\t%s" % (issue["code"], issue["where"], issue["what"]))
	play = check_play(ctx) if not ctx.issues else []
	print("PLAY %d" % len(play))
	for issue in play:
		print("%s\t%s\t%s" % (issue["code"], issue["where"], issue["what"]))
	print("WARN %d" % len(ctx.warns))
	for text in ctx.warns:
		print("- %s" % text)
	print("HASH %s" % case_hash(data))
	return not ctx.issues and not play


def main():
	paths = sys.argv[1:]
	if not paths:
		print("укажите файл дела")
		return 2
	ok = True
	for path in paths:
		if not report(path):
			ok = False
	return 0 if ok else 1


if __name__ == "__main__":
	sys.exit(main())
