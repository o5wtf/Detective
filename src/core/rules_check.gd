class_name RulesCheck
extends RefCounted
## Сценарий самопроверки правил на «Синей сирене». Его же гоняет кнопка в «Служебном».

static var last_summary := ""

static var _cached: RulesEngine


static func run() -> Dictionary:
	var errors: Array = []
	var checks := 0
	if not engine().ok:
		errors.append({"name": "дело", "what": "«Синяя сирена» не открывается"})
		checks = 1
	else:
		checks += _one(errors, "книга, показанная Мэлоуну", shown_book())
		checks += _one(errors, "книга на словах", oral_require_show())
		checks += _one(errors, "алиби Вивиан", vivian_alibi())
		checks += _one(errors, "замок пальто Агнес", agnes_coat())
		checks += _one(errors, "песок Агнес", agnes_sand())
		checks += _one(errors, "опровергнутое показание", refuted_statement())
		checks += _one(errors, "каскад заранее", cascade_prepared())
		checks += _one(errors, "промежуточный слой", intermediate_silent())
		checks += _one(errors, "гроссбух за другой ложью", pratt_one_turn())
		checks += _one(errors, "картина Агнес", agnes_opening_picture())
		checks += _one(errors, "правда под слоем", truth_hidden())
		checks += _one(errors, "подробности скрытой правды", hidden_details())
		checks += _one(errors, "пометка о снятой лжи", break_notes())
		checks += _one(errors, "общая пометка по роду", gender_line())
		checks += _one(errors, "кандидаты судьи", judge_candidates())
		checks += _one(errors, "улики у хранителя", holder_evidence())
		checks += _one(errors, "блокнот", notebook_entries())
		checks += _one(errors, "несостыковки", inconsistency_pairs())
		checks += _one(errors, "обвинение", accusation_flags())
		checks += _one(errors, "проходимость", play_through())
	var lines: PackedStringArray = PackedStringArray()
	lines.append("Проверок: %d, ошибок: %d" % [checks, errors.size()])
	for err in errors:
		lines.append("%s — %s" % [str(err.get("name", "")), str(err.get("what", ""))])
	last_summary = "\n".join(lines)
	return {"checks": checks, "errors": errors, "summary": last_summary}


static func engine() -> RulesEngine:
	if _cached == null:
		_cached = RulesEngine.load_path()
	return _cached


static func shown_book() -> String:
	var rules := engine()
	var state := _with(rules, ["ev_cloakbook"], [])
	var turn := rules.apply(state, "malone", {"show": ["ev_cloakbook"]})
	if turn.get("removed_active") != ["malone_l_bar", "malone_l_slander"]:
		return "активные слои: %s" % [turn.get("removed_active")]
	if (turn.get("removed") as Array).has("malone_l_smoke"):
		return "нижний слой снялся без слов Агнес о возвращении"
	var progress: Dictionary = _progress(turn, "malone")
	var smoke: Array = progress.get("malone_l_smoke", [])
	if not smoke.has("evidence:ev_cloakbook"):
		return "ключ книги не сохранён слою про перекур"
	var world_ids := _ids(turn.get("world"))
	if not world_ids.has("malone_l_smoke"):
		return "после бара не открылась легенда про перекур"
	return ""


static func oral_require_show() -> String:
	var rules := engine()
	var closed := rules.apply(rules.fresh_state(), "malone", {"oral_evidence": ["ev_cloakbook"]})
	if not (closed.get("removed") as Array).is_empty() or not (closed.get("demand_show") as Array).is_empty():
		return "закрытая книга зачлась или потребовалась"
	var state := _with(rules, ["ev_cloakbook"], [])
	var turn := rules.apply(state, "malone", {"oral_evidence": ["ev_cloakbook"]})
	if not (turn.get("removed") as Array).is_empty():
		return "устная книга сняла слой: %s" % [turn.get("removed")]
	if turn.get("demand_show") != ["ev_cloakbook"]:
		return "нет сигнала показать книгу: %s" % [turn.get("demand_show")]
	var progress: Dictionary = _progress(turn, "malone")
	for layer_id in ["malone_l_bar", "malone_l_smoke", "malone_l_slander"]:
		if (progress.get(layer_id, []) as Array).has("evidence:ev_cloakbook"):
			return "устный ключ попал в %s" % layer_id
	var lines := _join(turn.get("turn_event"))
	if not lines.contains("Следователь упомянул улику „Гардеробная книга“ только на словах. Ты не веришь на слово: потребуй показать"):
		return "в событии хода нет «потребуй показать»"
	var vivian := _with(rules, ["ev_reel"], [])
	var spoken := rules.apply(vivian, "vivian", {"oral_evidence": ["ev_reel"]})
	var vivian_progress: Dictionary = _progress(spoken, "vivian")
	if not (vivian_progress.get("vivian_l_talk", []) as Array).has("evidence:ev_reel"):
		return "катушка на словах не зачлась слою без «показать»"
	if (vivian_progress.get("vivian_l_grief", []) as Array).has("evidence:ev_reel"):
		return "катушка на словах зачлась слою с «показать»"
	if spoken.get("demand_show") != ["ev_reel"]:
		return "Вивиан не просит показать катушку"
	if not (spoken.get("removed") as Array).is_empty():
		return "устная катушка сняла слой Вивиан"
	return ""


static func vivian_alibi() -> String:
	var up := _alibi("retell", "a_e_viv_up")
	if up != "":
		return up
	return _alibi("oral_statements", "a_e_viv_down")


static func agnes_coat() -> String:
	var rules := engine()
	var state := _with(rules, ["ev_pistol"], ["m_e_alone", "vivian_l_cigs"])
	var pistol := rules.apply(state, "agnes", {"show": ["ev_pistol"]})
	if (pistol.get("removed") as Array).has("agnes_l_coat") or (pistol.get("removed") as Array).has("agnes_l_blind"):
		return "одного кольта хватило"
	var words := rules.apply(pistol.get("state"), "agnes", {"retell": ["m_e_alone"]})
	if not (words.get("removed_active") as Array).has("agnes_l_blind"):
		return "слова Мэлоуна и кольт не сняли «не подглядывала»"
	if (words.get("removed") as Array).has("agnes_l_coat"):
		return "пальто снялось без лжи Вивиан о портсигаре"
	var coat := rules.apply(words.get("state"), "agnes", {"retell": ["vivian_l_cigs"]})
	if coat.get("removed_active") != ["agnes_l_coat"]:
		return "три ключа не сняли пальто: %s" % [coat.get("removed_active")]
	return ""


static func agnes_sand() -> String:
	var rules := engine()
	var state := _with(rules, [], ["p_f_gun"])
	var turn := rules.apply(state, "agnes", {"retell": ["p_f_gun"]})
	if turn.get("removed_active") != ["agnes_l_sand"]:
		return "слова Пратта о кольте не сняли песок: %s" % [turn.get("removed_active")]
	if not _feed_has(turn, "Улика раскрыла: Агнес показала, что блестит в пожарном ящике"):
		return "нет пометки про пожарный ящик"
	if not _ids(turn.get("world")).has("a_f_sand"):
		return "правда про песок не открылась"
	var event := _join(turn.get("turn_event"))
	if not event.contains("Ты скрывал то, что теперь известно") or not event.contains("не ври") or not event.contains("словах Сеймур Пратт"):
		return "скрывающая ложь не описана в событии хода"
	return ""


static func refuted_statement() -> String:
	var rules := engine()
	var state := _with(rules, ["ev_cloakbook"], ["malone_l_slander"])
	var broken := rules.apply(state, "malone", {"show": ["ev_cloakbook"]})
	if not (broken.get("removed") as Array).has("malone_l_slander"):
		return "клевета Мэлоуна не снялась"
	if not (broken.get("state") as Dictionary).get("heard_statements", []).has("malone_l_slander"):
		return "опровергнутая клевета пропала из блокнота"
	var pratt := rules.apply(broken.get("state"), "pratt", {"retell": ["malone_l_slander"]})
	if pratt.get("removed_active") != ["pratt_l_office"]:
		return "опровергнутые слова не открыли замок Пратта: %s" % [pratt.get("removed_active")]
	return ""


static func cascade_prepared() -> String:
	var turn := _smoke_cascade()
	if turn.is_empty():
		return "каскад не собрался"
	if turn.get("removed") != ["malone_l_bar", "malone_l_smoke", "malone_l_slander"]:
		return "порядок снятия: %s" % [turn.get("removed")]
	if turn.get("removed_active") != ["malone_l_bar", "malone_l_slander"]:
		return "активные в начале: %s" % [turn.get("removed_active")]
	if turn.get("cascade_only") != ["malone_l_smoke"]:
		return "промежуточный: %s" % [turn.get("cascade_only")]
	if not _source_ids(turn.get("world")).has("m_p_alley"):
		return "после каскада причал не открылся"
	return ""


static func intermediate_silent() -> String:
	var turn := _smoke_cascade()
	if turn.is_empty():
		return "каскад не собрался"
	var event := _join(turn.get("turn_event"))
	var feed := _join_feed(turn)
	if event.contains("вышел покурить") or feed.contains("причале"):
		return "промежуточный слой попал в событие хода или в ленту"
	if not event.contains("наливал, никуда не отлучался"):
		return "в событии нет легенды, которая была активна"
	if not feed.contains("Улика раскрыла: Мэлоун уходил из бара"):
		return "в ленте нет пометки про бар"
	if feed.contains("признал"):
		return "в ленте признание, хотя ложь не звучала"
	return ""


static func pratt_one_turn() -> String:
	var rules := engine()
	var heard := _with(rules, [], ["v_f_pratt"])
	var only_words := rules.apply(heard, "pratt", {"retell": ["v_f_pratt"]})
	if not (only_words.get("removed_active") as Array).has("pratt_l_ledger"):
		return "слова Вивиан не сняли растрату"
	if (only_words.get("removed") as Array).has("pratt_l_report"):
		return "отчёт снялся без гроссбуха"
	var both := _with(rules, ["ev_ledger"], ["v_f_pratt"])
	var turn := rules.apply(both, "pratt", {"show": ["ev_ledger"], "retell": ["v_f_pratt"]})
	if not (turn.get("removed") as Array).has("pratt_l_ledger"):
		return "растрата не снялась"
	if (turn.get("removed") as Array).has("pratt_l_report"):
		return "отчёт и растрата снялись в один ход"
	var progress: Dictionary = _progress(turn, "pratt")
	if not (progress.get("pratt_l_report", []) as Array).has("evidence:ev_ledger"):
		return "ключ гроссбуха не сохранён слою под другой ложью"
	return ""


static func agnes_opening_picture() -> String:
	var picture: Array = engine().world(engine().fresh_state(), "agnes")
	var ids := _ids(picture)
	var expected := ["a_p_cloak", "agnes_l_blind", "a_e_bang", "a_e_mal_coat", "a_e_mal_leave", "a_e_pratt_up", "a_e_pratt_down", "a_e_pratt_lock", "a_e_mal_back", "a_e_mal_box", "a_f_book", "agnes_l_wallet", "agnes_l_coat", "agnes_l_sand"]
	if ids != expected:
		return "порядок картины: %s" % [ids]
	var hidden := {}
	for item in picture:
		if not (item is Dictionary):
			continue
		var body := item as Dictionary
		if str(body.get("role")) == "hidden":
			hidden[str(body.get("id"))] = true
			if str(body.get("text")) != "" or str(body.get("details")) != "":
				return "скрывающая легенда называет, что скрыто"
		if str(body.get("id")) == "a_f_book":
			var holder = body.get("holder")
			if not (holder is Dictionary) or str((holder as Dictionary).get("id")) != "ev_cloakbook" or (holder as Dictionary).get("opened") == true:
				return "гардеробная книга не помечена как улика у Агнес"
		if str(body.get("id")) == "agnes_l_wallet" and body.get("unremovable") != true:
			return "ложь про бумажник можно снять"
		if str(body.get("id")) == "agnes_l_blind" and (str(body.get("lie_motive")) == "" or str(body.get("weak_spots")) == ""):
			return "у легенды Агнес нет мотива или слабого места"
	if not hidden.has("agnes_l_coat") or not hidden.has("agnes_l_sand"):
		return "скрывающие легенды Агнес не в конце картины"
	var blob := _blob(picture)
	if blob.contains("Шла быстро, подобрав подол") or blob.contains("Нащупала, когда поправляла пальто"):
		return "в картину попали подробности скрытой правды"
	return ""


static func truth_hidden() -> String:
	return _scan_pictures(false)


static func hidden_details() -> String:
	return _scan_pictures(true)


static func break_notes() -> String:
	var rules := engine()
	var turn := rules.apply(_with(rules, ["ev_cloakbook"], []), "malone", {"show": ["ev_cloakbook"]})
	var texts := _feed_texts(turn)
	var expected := [
		"Вы показали: Гардеробная книга",
		"Улика раскрыла: Мэлоун уходил из бара",
		"Улика раскрыла: Мэлоун сам ссорился с хозяином",
	]
	if texts != expected:
		return "лента: %s" % [texts]
	var event := _join(turn.get("turn_event"))
	if not event.begins_with("Следователь показывает тебе улику „Гардеробная книга“:"):
		return "событие хода не начинается с показанной книги"
	if not event.contains("№1, Мэлоун"):
		return "в событии нет текста книги"
	if not event.contains("наливал, никуда не отлучался") or not event.contains("не ври") or event.contains("тебя поймали"):
		return "нет строки про снятую легенду бара"
	return ""


static func gender_line() -> String:
	var data: Dictionary = CaseLoader.load_path(RulesEngine.CASE_PATH).get("data", {})
	var male := _without_notes(data, ["malone_l_bar", "malone_l_slander"])
	var rules := RulesEngine.new(male)
	if not rules.ok:
		return "дело без пометок не открылось"
	var turn := rules.apply(_with(rules, ["ev_cloakbook"], []), "malone", {"show": ["ev_cloakbook"]})
	if _count_feed(turn, "Мэлоун изменил показания") != 1:
		return "у Мэлоуна не одна строка «изменил показания»: %s" % [_feed_texts(turn)]
	if _feed_has(turn, "Мэлоун признал, что уходил из бара"):
		return "осталась авторская пометка, хотя её стёрли"
	var mixed := RulesEngine.new(_without_notes(data, ["malone_l_bar"]))
	var half := mixed.apply(_with(mixed, ["ev_cloakbook"], []), "malone", {"show": ["ev_cloakbook"]})
	if _count_feed(half, "Мэлоун изменил показания") != 1 or not _feed_has(half, "Улика раскрыла: Мэлоун сам ссорился с хозяином"):
		return "своя пометка и общая строка не сошлись"
	var female := RulesEngine.new(_without_notes(data, ["vivian_l_grief", "vivian_l_cigs"]))
	var vivian := female.apply(_with(female, ["ev_reel"], []), "vivian", {"show": ["ev_reel"]})
	if _count_feed(vivian, "Вивиан изменила показания") != 1:
		return "у Вивиан не одна строка «изменила показания»: %s" % [_feed_texts(vivian)]
	return ""


static func judge_candidates() -> String:
	var rules := engine()
	if not rules.candidates(rules.fresh_state(), "agnes").is_empty():
		return "у Агнес в начале есть кандидаты, хотя игроку нечего назвать"
	var ready := _with(rules, ["ev_pistol"], ["m_e_alone"])
	var rows: Array = rules.candidates(ready, "agnes")
	if rows.size() != 2:
		return "кандидаты Агнес: %s" % [_candidate_ids(rows)]
	var pistol: Dictionary = rows[0]
	var words: Dictionary = rows[1]
	if str(pistol.get("id")) != "ev_pistol" or pistol.get("require_show") != true:
		return "кольт не кандидат или без «показать»"
	if str(words.get("id")) != "m_e_alone" or not str(words.get("text")).begins_with("00:42:"):
		return "нет слов Мэлоуна о 00:42"
	if not str(words.get("speaker")).contains("Мэлоун"):
		return "у показания не назван Мэлоун"
	var told := rules.apply(ready, "agnes", {"retell": ["m_e_alone"]})
	var left := _candidate_ids(rules.candidates(told.get("state"), "agnes"))
	if left.has("m_e_alone") or not left.has("ev_pistol"):
		return "после пересказа кандидаты: %s" % [left]
	var malone := _with(rules, ["ev_cloakbook"], [])
	var before := _candidate_ids(rules.candidates(malone, "malone"))
	if before != ["ev_cloakbook"]:
		return "у Мэлоуна с книгой кандидаты: %s" % [before]
	var spoken := rules.apply(malone, "malone", {"oral_evidence": ["ev_cloakbook"]})
	if _candidate_ids(rules.candidates(spoken.get("state"), "malone")) != ["ev_cloakbook"]:
		return "после слов книга перестала быть кандидатом"
	var shown := rules.apply(malone, "malone", {"show": ["ev_cloakbook"]})
	if (rules.candidates(shown.get("state"), "malone") as Array).has("ev_cloakbook") or _candidate_ids(rules.candidates(shown.get("state"), "malone")).has("ev_cloakbook"):
		return "показанная книга всё ещё кандидат"
	return ""


static func holder_evidence() -> String:
	var rules := engine()
	var state := rules.fresh_state()
	var opened: Array = state.get("opened_evidence", [])
	for evidence_id in ["ev_scene", "ev_autopsy", "ev_program"]:
		if not opened.has(evidence_id):
			return "стартовая улика закрыта: %s" % evidence_id
	for evidence_id in ["ev_pistol", "ev_cloakbook", "ev_reel", "ev_policy", "ev_ledger"]:
		if opened.has(evidence_id):
			return "улика хранителя открыта сразу: %s" % evidence_id
	var early := rules.give(state, "agnes", ["ev_reel", "ev_pistol"])
	if not (early.get("opened") as Array).is_empty():
		return "улика открылась, пока факт закрыт: %s" % [early.get("opened")]
	var heard := rules.hear(state, "pratt", ["p_f_gun"])
	if heard.get("added") != ["p_f_gun"]:
		return "Пратт не записал слова о кольте: %s" % [heard.get("added")]
	var sand := rules.apply(heard.get("state"), "agnes", {"retell": ["p_f_gun"]})
	if sand.get("removed_active") != ["agnes_l_sand"]:
		return "песок не снялся: %s" % [sand.get("removed_active")]
	if ((sand.get("state") as Dictionary).get("opened_evidence") as Array).has("ev_pistol"):
		return "снятие слоя открыло кольт"
	var stranger := rules.give(sand.get("state"), "malone", ["ev_pistol"])
	if not (stranger.get("opened") as Array).is_empty():
		return "кольт открыл не хранитель"
	var pistol := rules.give(sand.get("state"), "agnes", ["ev_pistol"])
	if pistol.get("opened") != ["ev_pistol"]:
		return "кольт не открылся при открытом факте: %s" % [pistol.get("opened")]
	if _feed_texts(pistol) != ["Новая улика от Агнес: Кольт из пожарного ящика"]:
		return "лента кольта: %s" % [_feed_texts(pistol)]
	var repeat_pistol := rules.give(pistol.get("state"), "agnes", ["ev_pistol"])
	if not (repeat_pistol.get("opened") as Array).is_empty():
		return "кольт открылся второй раз"
	var too_soon := rules.give(pistol.get("state"), "agnes", ["ev_reel"])
	if not (too_soon.get("opened") as Array).is_empty():
		return "катушка открылась до снятия пальто"
	var ready: Dictionary = pistol.get("state")
	for statement_id in ["m_e_alone", "vivian_l_cigs"]:
		if not (ready.get("heard_statements") as Array).has(statement_id):
			(ready.get("heard_statements") as Array).append(statement_id)
	var coat := rules.apply(ready, "agnes", {"show": ["ev_pistol"], "retell": ["m_e_alone", "vivian_l_cigs"]})
	if not (coat.get("removed") as Array).has("agnes_l_coat"):
		return "пальто не снялось: %s" % [coat.get("removed")]
	if ((coat.get("state") as Dictionary).get("opened_evidence") as Array).has("ev_reel"):
		return "снятие пальто открыло катушку"
	var reel := rules.give(coat.get("state"), "agnes", ["ev_reel"])
	if reel.get("opened") != ["ev_reel"]:
		return "катушка не открылась: %s" % [reel.get("opened")]
	if _feed_texts(reel) != ["Новая улика от Агнес: Катушка из пальто Вивиан"]:
		return "лента катушки: %s" % [_feed_texts(reel)]
	return ""


static func notebook_entries() -> String:
	var rules := engine()
	var state := rules.fresh_state()
	if not _ids(rules.world(state, "malone")).has("m_p_phone"):
		return "место у телефона не в картине Мэлоуна"
	var quiet := rules.hear(state, "malone", ["m_p_phone"])
	var quiet_heard: Array = (quiet.get("state") as Dictionary).get("heard_statements", [])
	if not (quiet.get("added") as Array).is_empty() or not quiet_heard.is_empty():
		return "неважное место попало в блокнот"
	var covered := rules.hear(state, "agnes", ["a_f_coat"])
	if not (covered.get("added") as Array).is_empty():
		return "закрытый факт про пальто записался"
	var legend := rules.hear(state, "malone", ["malone_l_bar"])
	if legend.get("added") != ["malone_l_bar"]:
		return "легенда бара не записалась: %s" % [legend.get("added")]
	var twice := rules.hear(legend.get("state"), "malone", ["malone_l_bar"])
	if not (twice.get("added") as Array).is_empty():
		return "легенда записалась второй раз"
	if (twice.get("state") as Dictionary).get("heard_statements") != ["malone_l_bar"]:
		return "повтор изменил блокнот"
	var book := rules.give(twice.get("state"), "agnes", ["ev_cloakbook"])
	if book.get("opened") != ["ev_cloakbook"]:
		return "книга не открылась: %s" % [book.get("opened")]
	var broken := rules.apply(book.get("state"), "malone", {"show": ["ev_cloakbook"]})
	if not (broken.get("removed") as Array).has("malone_l_bar"):
		return "легенда бара не снялась"
	if (broken.get("state") as Dictionary).get("heard_statements") != ["malone_l_bar"]:
		return "запись пропала после снятия: %s" % [(broken.get("state") as Dictionary).get("heard_statements")]
	var rows: Array = rules.notebook(broken.get("state"))
	if rows.size() != 1 or (rows[0] as Dictionary).get("refuted") != true or str((rows[0] as Dictionary).get("mark")) != RulesEngine.MARK_REFUTED:
		return "снятая легенда не помечена «опровергнуто»: %s" % [rows]
	var fact := rules.hear(broken.get("state"), "agnes", ["a_f_book"])
	if fact.get("added") != ["a_f_book"]:
		return "открытый факт Агнес не записался: %s" % [fact.get("added")]
	var notes: Array = rules.notebook(fact.get("state"))
	if notes.size() != 2:
		return "записи не копятся: %s" % [_ids(notes)]
	if str((notes[0] as Dictionary).get("mark")) != RulesEngine.MARK_REFUTED:
		return "пометка стёрлась"
	if (notes[1] as Dictionary).get("refuted") == true:
		return "правда помечена опровергнутой"
	var data: Dictionary = CaseLoader.load_path(RulesEngine.CASE_PATH).get("data", {}).duplicate(true)
	if not _flag_notebook(data, "m_e_alone", false):
		return "не нашёл показание m_e_alone"
	var custom := RulesEngine.new(data)
	if not custom.ok:
		return "дело с выключенной важностью не открылось"
	var forced := custom.hear(custom.fresh_state(), "malone", ["m_e_alone"])
	if forced.get("added") != ["m_e_alone"]:
		return "показание из замка не стало важным: %s" % [forced.get("added")]
	return ""


static func inconsistency_pairs() -> String:
	var rules := engine()
	var rows: Array = rules.conflicts()
	if rows.size() != 12:
		return "в деле не 12 конфликтов: %d" % rows.size()
	var bare := rules.assemble(rules.fresh_state(), "vivian_l_dressing", "a_e_viv_up")
	if bare.get("status") != "none" or str(bare.get("message")) != RulesEngine.NOT_FOUND:
		return "несостыковка собралась без записей: %s" % [bare.get("status")]
	var bare_list: Array = (bare.get("state") as Dictionary).get("inconsistencies", [])
	if not bare_list.is_empty():
		return "пустая пара изменила список"
	var state := rules.fresh_state()
	for row in rows:
		for side in [str((row as Dictionary).get("a", "")), str((row as Dictionary).get("b", ""))]:
			_keep_side(state, rules, side)
	if not (state.get("heard_statements") as Array).has("a_f_book"):
		(state.get("heard_statements") as Array).append("a_f_book")
	if not (state.get("heard_statements") as Array).has("p_f_gun"):
		(state.get("heard_statements") as Array).append("p_f_gun")
	var foreign := rules.assemble(state, "a_f_book", "ev_scene")
	if foreign.get("status") != "none" or str(foreign.get("message")) != RulesEngine.NOT_FOUND:
		return "чужая пара улики собралась: %s" % [foreign.get("message")]
	var other := rules.assemble(foreign.get("state"), "a_f_book", "p_f_gun")
	var other_list: Array = (other.get("state") as Dictionary).get("inconsistencies", [])
	if other.get("status") != "none" or not other_list.is_empty():
		return "чужая пара показаний собралась"
	var current: Dictionary = other.get("state")
	var built: Array = []
	for row in rows:
		var body := row as Dictionary
		var turn := rules.assemble(current, str(body.get("a", "")), str(body.get("b", "")))
		if turn.get("status") != "assembled" or str(turn.get("id")) != str(body.get("id")):
			return "не собралась %s: %s" % [body.get("id"), turn.get("status")]
		current = turn.get("state")
		built.append(str(body.get("id")))
	if (current.get("inconsistencies") as Array) != built:
		return "порядок несостыковок: %s" % [current.get("inconsistencies")]
	var first := rows[0] as Dictionary
	var again := rules.assemble(current, str(first.get("b", "")), str(first.get("a", "")))
	if again.get("status") != "already" or str(again.get("message")) != RulesEngine.ALREADY_FOUND:
		return "повтор: %s / %s" % [again.get("status"), again.get("message")]
	if (again.get("state") as Dictionary).get("inconsistencies") != built:
		return "повтор дописал список"
	return ""


static func accusation_flags() -> String:
	var rules := engine()
	var card := rules.finale()
	var killer := str(card.get("killer_id", ""))
	var motives := _right_and_wrong(card.get("motive_options"))
	var methods := _right_and_wrong(card.get("method_options"))
	if killer == "" or str(motives[0]) == "" or str(motives[1]) == "" or str(methods[0]) == "" or str(methods[1]) == "":
		return "в финале не хватает верного и неверного пункта"
	var other := "malone" if killer != "malone" else "vivian"
	var wrong := rules.accuse(rules.fresh_state(), other, str(motives[1]), str(methods[1]))
	if _flag(wrong, "killer_found") or _flag(wrong, "motive_found") or _flag(wrong, "method_found"):
		return "неверная попытка что-то закрепила"
	var killer_only := rules.accuse(wrong.get("state"), killer, str(motives[1]), str(methods[1]))
	if not _flag(killer_only, "killer_found") or _flag(killer_only, "motive_found") or _flag(killer_only, "method_found"):
		return "убийца не закрепился один"
	var with_motive := rules.accuse(killer_only.get("state"), other, str(motives[0]), str(methods[1]))
	if not _flag(with_motive, "killer_found") or not _flag(with_motive, "motive_found") or _flag(with_motive, "method_found"):
		return "мотив не закрепился или сбросил убийцу"
	var back := rules.accuse(with_motive.get("state"), other, str(motives[1]), str(methods[1]))
	if not _flag(back, "killer_found") or not _flag(back, "motive_found") or _flag(back, "method_found"):
		return "неверная попытка сняла верный пункт"
	var solved := rules.accuse(back.get("state"), other, str(motives[1]), str(methods[0]))
	if solved.get("solved") != true or not _flag(solved, "method_found"):
		return "дело не раскрыто, когда верны все три"
	var after := rules.accuse(solved.get("state"), other, str(motives[1]), str(methods[1]))
	if after.get("solved") != true or not _flag(after, "killer_found") or not _flag(after, "motive_found") or not _flag(after, "method_found"):
		return "после победы пункт снялся"
	return ""


static func play_through() -> String:
	var report := engine().playable()
	if report.get("ok") == true:
		return ""
	return "не снялись слои %s; улики %s; показания %s" % [report.get("stuck_layers"), report.get("stuck_evidence"), report.get("stuck_statements")]


## Середина сценария шагов 3а–3б: алиби Вивиан и книга Мэлоуна. Обвинения нет.
static func play_midpoint() -> Dictionary:
	var rules := engine()
	var state := _with(rules, ["ev_cloakbook"], ["a_e_viv_up"])
	var alibi := rules.apply(state, "vivian", {"retell": ["a_e_viv_up"]})
	var book := rules.apply(alibi.get("state"), "malone", {"show": ["ev_cloakbook"]})
	var done: Dictionary = book.get("state")
	done["current_character_id"] = "malone"
	return done


static func _alibi(field: String, statement_id: String) -> String:
	var rules := engine()
	var action := {}
	action[field] = [statement_id]
	var turn := rules.apply(_with(rules, [], [statement_id]), "vivian", action)
	if turn.get("removed_active") != ["vivian_l_dressing"]:
		return "%s не сняло алиби: %s" % [statement_id, turn.get("removed_active")]
	var active: Array = turn.get("active_layers", [])
	if not active.has("vivian_l_talk") or not active.has("vivian_l_alive"):
		return "под алиби не открылись две легенды"
	if active.has("vivian_l_dressing"):
		return "алиби осталось активным"
	if not _feed_has(turn, "Улика раскрыла: Вивиан в антракте поднималась к мужу"):
		return "нет пометки про антракт"
	var event := _join(turn.get("turn_event"))
	if not event.contains("весь антракт переодевалась ко второму отделению, одна") or not event.contains("не ври"):
		return "в событии хода нет снятого алиби"
	if field == "retell":
		var expected := "Вы пересказали слова Агнес: „22:48: видела, как Вивиан в антракте, прямо в концертном платье, поднялась по лестнице наверх, к мужу“"
		if not _feed_has(turn, expected):
			return "в ленте нет пересказа"
	elif _feed_has(turn, "пересказали"):
		return "устные слова записались в ленту как кнопка"
	return ""


static func _smoke_cascade() -> Dictionary:
	var rules := engine()
	var state := _with(rules, ["ev_cloakbook"], ["a_e_mal_back"])
	var first := rules.apply(state, "malone", {"retell": ["a_e_mal_back"]})
	if not (first.get("removed") as Array).is_empty() or first.get("needs_actor_repeat") == true:
		return {}
	var progress: Dictionary = _progress(first, "malone")
	if not (progress.get("malone_l_smoke", []) as Array).has("statement:a_e_mal_back"):
		return {}
	return rules.apply(first.get("state"), "malone", {"show": ["ev_cloakbook"]})


static func _scan_pictures(details_only: bool) -> String:
	var rules := engine()
	for character_id in ["malone", "vivian", "pratt", "agnes"]:
		var layers: Array = rules.layer_ids(character_id)
		var masks := 1 << layers.size()
		for mask in masks:
			var state := rules.fresh_state()
			var removed: Array = []
			for index in layers.size():
				if (mask & (1 << index)) != 0:
					removed.append(layers[index])
			(state.get("characters") as Dictionary)[character_id]["removed_layers"] = removed
			var picture: Array = rules.world(state, character_id)
			var problem := _picture_problem(rules, state, character_id, picture, details_only)
			if problem != "":
				return "%s, снято %s: %s" % [character_id, removed, problem]
	return ""


static func _picture_problem(rules: RulesEngine, state: Dictionary, character_id: String, picture: Array, details_only: bool) -> String:
	var shown := {}
	var blob := _blob(picture)
	for item in picture:
		if item is Dictionary and str((item as Dictionary).get("source_id", "")) != "":
			shown[str((item as Dictionary).get("source_id"))] = item
	for element_id in rules.element_ids(character_id):
		var visible := _should_show(rules, state, character_id, str(element_id))
		var details := rules.element_details(str(element_id))
		if details_only:
			if details == "":
				continue
			if visible:
				var item = shown.get(element_id)
				if not (item is Dictionary) or str((item as Dictionary).get("details", "")) != details:
					return "нет подробностей %s" % element_id
			elif blob.contains(details):
				return "подробности скрытой правды %s" % element_id
		elif visible and not shown.has(element_id):
			return "не видна правда %s" % element_id
		elif not visible and shown.has(element_id):
			return "видна правда под слоем %s" % element_id
	return ""


static func _should_show(rules: RulesEngine, state: Dictionary, character_id: String, element_id: String) -> bool:
	var cover := ""
	for layer_id in rules.active_layers(state, character_id):
		if rules.covers(str(layer_id), element_id):
			cover = str(layer_id)
			break
	if cover == "":
		return true
	if rules.element_kind(element_id) != "event":
		return false
	var body := rules.layer_body(cover)
	var target = body.get("target", {})
	var kind := ""
	if target is Dictionary:
		kind = str((target as Dictionary).get("type", ""))
	if kind != "activity" and kind != "place":
		return false
	return _event_kept(body, element_id)


static func _event_kept(body: Dictionary, event_id: String) -> bool:
	var rows = body.get("inner_events", [])
	if rows is Array:
		for row in rows:
			if row is Dictionary and str((row as Dictionary).get("event_id", "")) == event_id:
				return (row as Dictionary).get("keep") == true
	return str(body.get("events_default", "hide")) == "keep"


static func _without_notes(data: Dictionary, layer_ids: Array) -> Dictionary:
	var copy: Dictionary = data.duplicate(true)
	for character in copy.get("characters", []):
		if character is Dictionary:
			_strip_notes((character as Dictionary).get("layers"), layer_ids)
	return copy


static func _strip_notes(layers, layer_ids: Array) -> void:
	if not (layers is Array):
		return
	for layer in layers:
		if not (layer is Dictionary):
			continue
		var body := layer as Dictionary
		if layer_ids.has(body.get("id")):
			body.erase("break_note")
			body.erase("reveal_note")
		_strip_notes(body.get("sub_layers"), layer_ids)


static func _with(rules: RulesEngine, evidence_ids: Array, statement_ids: Array) -> Dictionary:
	var state := rules.fresh_state()
	for evidence_id in evidence_ids:
		if not (state.get("opened_evidence") as Array).has(evidence_id):
			(state.get("opened_evidence") as Array).append(evidence_id)
	for statement_id in statement_ids:
		if not (state.get("heard_statements") as Array).has(statement_id):
			(state.get("heard_statements") as Array).append(statement_id)
	return state


static func _progress(turn: Dictionary, character_id: String) -> Dictionary:
	var state: Dictionary = turn.get("state", {})
	var characters: Dictionary = state.get("characters", {})
	var card: Dictionary = characters.get(character_id, {})
	var progress = card.get("lock_progress", {})
	if progress is Dictionary:
		return progress
	return {}


static func _one(errors: Array, name: String, problem: String) -> int:
	if problem != "":
		errors.append({"name": name, "what": problem})
	return 1


static func _ids(picture) -> Array:
	var ids: Array = []
	if picture is Array:
		for item in picture:
			if item is Dictionary:
				ids.append(str((item as Dictionary).get("id", "")))
	return ids


static func _source_ids(picture) -> Array:
	var ids: Array = []
	if picture is Array:
		for item in picture:
			if item is Dictionary and str((item as Dictionary).get("source_id", "")) != "":
				ids.append(str((item as Dictionary).get("source_id")))
	return ids


static func _feed_texts(turn: Dictionary) -> Array:
	var texts: Array = []
	for row in turn.get("feed", []):
		if row is Dictionary:
			texts.append(str((row as Dictionary).get("text", "")))
	return texts


static func _feed_has(turn: Dictionary, text: String) -> bool:
	return _feed_texts(turn).has(text)


static func _count_feed(turn: Dictionary, text: String) -> int:
	var count := 0
	for line in _feed_texts(turn):
		if line == text:
			count += 1
	return count


static func _join_feed(turn: Dictionary) -> String:
	return _join(_feed_texts(turn))


static func _join(lines) -> String:
	if not (lines is Array):
		return ""
	var parts: PackedStringArray = PackedStringArray()
	for line in lines:
		parts.append(str(line))
	return "\n".join(parts)


static func _blob(picture: Array) -> String:
	var parts: PackedStringArray = PackedStringArray()
	for item in picture:
		if not (item is Dictionary):
			continue
		var body := item as Dictionary
		parts.append(str(body.get("text", "")))
		parts.append(str(body.get("place", "")))
		parts.append(str(body.get("details", "")))
		parts.append(str(body.get("lie_motive", "")))
		parts.append(str(body.get("weak_spots", "")))
	return "\n".join(parts)


static func _keep_side(state: Dictionary, rules: RulesEngine, id: String) -> void:
	if rules.side_kind(id) == "statement":
		if not (state.get("heard_statements") as Array).has(id):
			(state.get("heard_statements") as Array).append(id)
	elif rules.side_kind(id) == "evidence":
		if not (state.get("opened_evidence") as Array).has(id):
			(state.get("opened_evidence") as Array).append(id)


static func _right_and_wrong(options) -> Array:
	var right := ""
	var wrong := ""
	if options is Array:
		for option in options:
			if not (option is Dictionary):
				continue
			var text := str((option as Dictionary).get("text", ""))
			if (option as Dictionary).get("correct", false) == true and right == "":
				right = text
			elif wrong == "":
				wrong = text
	return [right, wrong]


static func _flag(turn: Dictionary, key: String) -> bool:
	var state: Dictionary = turn.get("state", {})
	var flags = state.get("accusation", {})
	if flags is Dictionary:
		return (flags as Dictionary).get(key, false) == true
	return false


static func _flag_notebook(data: Dictionary, element_id: String, value: bool) -> bool:
	var found := {"ok": false}
	for character in data.get("characters", []):
		if character is Dictionary:
			_flag_rows((character as Dictionary).get("timeline"), element_id, value, found)
			_flag_rows((character as Dictionary).get("facts"), element_id, value, found)
	return found.get("ok", false) == true


static func _flag_rows(rows, element_id: String, value: bool, found: Dictionary) -> void:
	if not (rows is Array):
		return
	for row in rows:
		if not (row is Dictionary):
			continue
		var body := row as Dictionary
		if str(body.get("id", "")) == element_id:
			body["notebook_important"] = value
			found["ok"] = true
		_flag_rows(body.get("activities"), element_id, value, found)
		_flag_rows(body.get("events"), element_id, value, found)


static func _candidate_ids(rows: Array) -> Array:
	var ids: Array = []
	for row in rows:
		if row is Dictionary:
			ids.append(str((row as Dictionary).get("id", "")))
	return ids
