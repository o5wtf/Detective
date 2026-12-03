extends TestCase
## Показания с частями, блокнот и подача улики. Проверка подменена, сети нет.

const PATH := "res://cases/blue_siren.json"


func test_core_without_the_needed_part_does_not_open_the_layer() -> void:
	var rules := RulesEngine.load_path(PATH)
	var state := rules.fresh_state()
	var recorded := rules.record_statement(state, "agnes", "a_e_pratt_up", "full", {}, "Пратт шёл наверх", _say("Пратт шёл наверх"))
	assert_true(recorded.get("added"))
	var turn := rules.apply(recorded.get("state"), "pratt", {"retell": ["a_e_pratt_up"]})
	assert_false((turn.get("removed") as Array).has("pratt_l_office"))


func test_a_part_stays_on_its_own_statement() -> void:
	var rules := RulesEngine.load_path(PATH)
	var state := rules.fresh_state()
	var recorded := rules.record_statement(state, "agnes", "a_e_pratt_up", "full", {"item": "full", "time": "full"}, "Пратт шёл наверх в 23:35", _say("Пратт шёл наверх", "23:35"))
	var book: Dictionary = (recorded.get("state") as Dictionary).get("notebook")
	var entry: Dictionary = book.get("a_e_pratt_up")
	assert_eq(str((entry.get("parts") as Dictionary).get("time")), "full")
	assert_false((entry.get("parts") as Dictionary).has("item"))
	assert_false(book.has("v_f_pratt"))
	var other := rules.record_statement(recorded.get("state"), "vivian", "v_f_pratt", "none", {"time": "full"}, "в 23:35", _say("в 23:35", "23:35"))
	assert_false(other.get("added"))
	assert_false(((other.get("state") as Dictionary).get("notebook") as Dictionary).has("v_f_pratt"))


func test_exact_time_flag_marks_a_vague_clock_until_the_number_is_said() -> void:
	var rules := RulesEngine.load_path(PATH)
	var state := rules.fresh_state()
	var vague := rules.record_statement(state, "agnes", "a_e_pratt_up", "full", {"time": "full"}, "около полуночи Пратт шёл наверх", _say("около полуночи", "", true, "около полуночи", "00:00"))
	var entry: Dictionary = ((vague.get("state") as Dictionary).get("notebook") as Dictionary).get("a_e_pratt_up")
	assert_false(entry.get("time_exact"))
	assert_eq(_mark(rules, vague.get("state"), "a_e_pratt_up"), RulesEngine.MARK_VAGUE)
	assert_true(_format_times(entry).contains("около полуночи"))
	var sharp := rules.record_statement(vague.get("state"), "agnes", "a_e_pratt_up", "full", {"time": "full"}, "это было в 23:35", _say("это было в 23:35", "23:35"))
	var later: Dictionary = ((sharp.get("state") as Dictionary).get("notebook") as Dictionary).get("a_e_pratt_up")
	assert_true(later.get("time_exact"))
	assert_eq(_mark(rules, sharp.get("state"), "a_e_pratt_up"), "")
	assert_true(_format_times(later).contains("23:35"))
	assert_true(_format_times(later).contains("около полуночи"))


func test_vague_time_opens_a_lock_that_does_not_demand_exact() -> void:
	var rules := RulesEngine.load_path(PATH)
	var state := rules.fresh_state()
	var vague := rules.record_statement(state, "agnes", "a_e_pratt_up", "full", {"time": "full"}, "около полуночи Пратт шёл наверх", _say("около полуночи", "", true, "около полуночи", "00:00"))
	var turn := rules.apply(vague.get("state"), "pratt", {"retell": ["a_e_pratt_up"]})
	assert_true((turn.get("removed") as Array).has("pratt_l_office"))


func test_unspoken_lie_is_revealed_without_a_confession() -> void:
	var rules := RulesEngine.load_path(PATH)
	var state := rules.fresh_state()
	(state.get("opened_evidence") as Array).append("ev_cloakbook")
	var turn := rules.apply(state, "malone", {"show": ["ev_cloakbook"]})
	var feed := _feed(turn)
	assert_true(feed.contains("Улика раскрыла: Мэлоун уходил из бара"))
	assert_false(feed.contains("признал"))
	var event := " ".join(_strings(turn.get("turn_event")))
	assert_false(event.contains("тебя поймали"))
	assert_true(event.contains("не ври"))


func test_spoken_lie_and_confession_use_the_admission_line() -> void:
	var rules := RulesEngine.load_path(PATH)
	var state := rules.fresh_state()
	(state.get("opened_evidence") as Array).append("ev_cloakbook")
	(state.get("heard_statements") as Array).append("malone_l_bar")
	var turn := rules.apply(state, "malone", {"show": ["ev_cloakbook"]})
	var feed := _feed(turn)
	assert_false(feed.contains("Мэлоун признал, что уходил из бара"))
	var told := rules.confess(turn.get("state"), "malone", ["malone_l_bar"])
	var lines := _feed_rows(told.get("feed"))
	assert_true(lines.has("Мэлоун признал, что уходил из бара"))
	var rows := rules.notebook(turn.get("state"))
	var crossed := false
	for row in rows:
		if row is Dictionary and str((row as Dictionary).get("id")) == "malone_l_bar":
			crossed = (row as Dictionary).get("refuted") == true
	assert_true(crossed)


func test_retell_needs_the_parts_the_lock_asks_for() -> void:
	var rules := RulesEngine.load_path(PATH)
	var state := rules.fresh_state()
	var partial := rules.record_statement(state, "agnes", "a_e_pratt_up", "partial", {"time": "full"}, "около полуночи", _say("около полуночи", "", true, "около полуночи", "00:00"))
	assert_false(partial.get("added"))
	assert_eq(str(partial.get("reason")), "суть неполная")
	var early := rules.apply(partial.get("state"), "pratt", {"retell": ["a_e_pratt_up"]})
	assert_false((early.get("removed") as Array).has("pratt_l_office"))
	var full := rules.record_statement(state, "agnes", "a_e_pratt_up", "full", {"time": "full"}, "около полуночи Пратт шёл наверх", _say("Пратт шёл наверх", "", true, "около полуночи", "00:00"))
	var turn := rules.apply(full.get("state"), "pratt", {"retell": ["a_e_pratt_up"]})
	assert_true((turn.get("removed") as Array).has("pratt_l_office"))


func test_manual_note_matches_or_stays_the_players() -> void:
	var rules := RulesEngine.load_path(PATH)
	var state := rules.fresh_state()
	var hit: Array = StatementCheck.similar(rules, state, "agnes", "Пратт в 23:35 шёл наверх")
	assert_true(hit.has("a_e_pratt_up"))
	var miss: Array = StatementCheck.similar(rules, state, "agnes", "сегодня хорошая погода у моря")
	assert_true(miss.is_empty())
	state = rules.add_player_note(state, "agnes", "сегодня хорошая погода у моря", "погода")
	var turn := rules.apply(state, "pratt", {"retell": ["a_e_pratt_up"]})
	assert_false((turn.get("removed") as Array).has("pratt_l_office"))
	var marked := false
	for row in rules.notebook(state):
		if row is Dictionary and (row as Dictionary).get("player_note") == true:
			marked = str((row as Dictionary).get("mark")) == RulesEngine.MARK_NOTE
	assert_true(marked)
	var denial := StatementCheck.denial_lines(state, "agnes", "сегодня хорошая погода у моря")
	assert_true(denial.size() > 0)
	assert_true(str(denial[0]).contains("Не подтверждай"))


func test_developer_mode_does_not_use_the_stub() -> void:
	var path := SettingsStore.PATH
	var previous := FileAccess.get_file_as_string(path) if FileAccess.file_exists(path) else ""
	SettingsStore.save_value("llm", "developer", true)
	LLMConfig.invalidate_cache()
	assert_false(Game.uses_stub())
	SettingsStore.invalidate_cache()
	if previous == "":
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	else:
		var file := FileAccess.open(path, FileAccess.WRITE)
		file.store_string(previous)
		file.close()
	SettingsStore.invalidate_cache()


func test_wrong_numeric_time_does_not_count_and_hearsay_is_labeled() -> void:
	var rules := RulesEngine.load_path(PATH)
	var state := rules.fresh_state()
	var wrong := rules.record_statement(state, "agnes", "a_e_pratt_up", "full", {"time": "full", "source": "full"}, "Пратт шёл наверх в 22:10", _say("Пратт шёл наверх", "22:10"))
	var entry: Dictionary = ((wrong.get("state") as Dictionary).get("notebook") as Dictionary).get("a_e_pratt_up")
	assert_eq(str((entry.get("parts") as Dictionary).get("time", "none")), "full")
	assert_false(entry.get("time_exact"))
	assert_eq(str(wrong.get("reason")), "")
	assert_true(_format_times(entry).contains("22:10"))
	assert_false(str(entry.get("text", "")).contains("в 23:35"))
	var source: Dictionary = ((entry.get("parts") as Dictionary))
	assert_eq(str(source.get("source", "none")), "none")
	assert_false(str(entry.get("text", "")).contains("своими глазами"))


func test_editor_splits_a_statement_and_keeps_lock_parts() -> void:
	var data := _case()
	var draft := PartEditor.split_local("В 23:35 видела, как Пратт нёс гроссбух")
	assert_true(str(draft.get("core", "")).contains("Пратт"))
	assert_false(str(draft.get("core", "")).contains("23:35"))
	var error := PartEditor.apply_split(data, "a_e_pratt_up", draft)
	assert_eq(error, "")
	assert_eq(PartEditor.add_part(data, "a_e_pratt_up", "extra", "запах", "detail", "табак"), "")
	assert_eq(PartEditor.rename_part(data, "a_e_pratt_up", "extra", "запах табака"), "")
	assert_eq(PartEditor.remove_part(data, "a_e_pratt_up", "extra"), "")
	assert_eq(PartEditor.set_lock_parts(data, "pratt_l_office", "a_e_pratt_up", ["time"], true), "")
	var saved := PartEditor.save_draft("probe_parts", data)
	assert_true(saved != "")
	assert_true(FileAccess.file_exists(saved))


func test_a_new_entry_replaces_the_old_note() -> void:
	var rules := RulesEngine.load_path(PATH)
	var state := rules.fresh_state()
	var first := rules.record_statement(state, "agnes", "a_e_pratt_up", "full", {}, "Пратт шёл наверх", _say("Пратт шёл наверх"))
	var heard := _say("видела сама")
	heard["part_quotes"] = {"source": "видела сама"}
	var second := rules.record_statement(first.get("state"), "agnes", "a_e_pratt_up", "full", {"source": "full"}, "Пратт шёл наверх, видела сама", heard)
	var text := str((((second.get("state") as Dictionary).get("notebook") as Dictionary).get("a_e_pratt_up") as Dictionary).get("text"))
	assert_true(text.contains("Пратт шёл наверх"), text)
	assert_true(text.contains("своими глазами"), text)
	assert_false(text.contains("перья"))


func test_none_rows_do_not_fill_the_notebook_or_the_board() -> void:
	var rules := RulesEngine.load_path(PATH)
	var state := rules.fresh_state()
	var rows: Array = []
	for card in StatementCheck.candidates(rules, state, "agnes", []):
		rows.append({
			"id": str(card.get("id", "")),
			"core": "none",
			"parts": [],
			"entry": "Сверху глухо бухнуло. Пратт спустился белый как мел.",
		})
	assert_true(rows.size() > 1, "у Агнес есть показания")
	var applied := StatementCheck.apply(rules, state, "agnes", "Сегодня просто дождь и больше ничего.", {
		"statements": rows,
		"handover": [],
		"consent": [],
		"confessed": [],
	})
	var next: Dictionary = applied.get("state")
	assert_eq(next.get("heard_statements"), [])
	assert_eq(next.get("notebook"), {})
	assert_eq(rules.notebook(next).size(), 0)
	var board := TimeBoard.build(rules, next)
	assert_eq(board.get("untimed"), [])
	for row in board.get("rows", []):
		if row is Dictionary:
			assert_false(str((row as Dictionary).get("kind", "")) == "character")
	var direct := rules.record_statement(state, "agnes", "a_e_pratt_up", "none", {"time": "full"}, "Пратт шёл наверх", _say("Пратт шёл наверх", "23:35"))
	assert_false(direct.get("added"))
	assert_eq((direct.get("state") as Dictionary).get("heard_statements"), [])


func test_one_voiced_statement_rejects_junk_and_a_case_copy() -> void:
	var rules := RulesEngine.load_path(PATH)
	var state := rules.fresh_state()
	var reply := "В 23:35 Пратт на цыпочках поднялся наверх."
	var rows: Array = []
	for card in StatementCheck.candidates(rules, state, "agnes", []):
		var id := str(card.get("id", ""))
		if id == "a_e_pratt_up":
			rows.append({"id": id, "core": "full", "parts": [{"id": "time", "coverage": "full"}], "quote": "Агаес Агаес Агаес", "time_said": "23:35", "fuzzy": false, "fuzzy_phrase": "", "approx_center": ""})
		else:
			rows.append({"id": id, "core": "none", "parts": [], "quote": "Агаес Агаес Агаес", "time_said": "", "fuzzy": false, "fuzzy_phrase": "", "approx_center": ""})
	var junk := StatementCheck.apply(rules, state, "agnes", reply, {
		"statements": rows,
		"handover": [],
		"consent": [],
		"confessed": [],
	})
	assert_eq((junk.get("added") as Array), [])
	assert_eq((junk.get("state") as Dictionary).get("heard_statements"), [])
	var quoted := StatementCheck.apply(rules, state, "agnes", reply, {
		"statements": [{"id": "a_e_pratt_up", "core": "full", "parts": [{"id": "time", "coverage": "full"}], "quote": "Пратт на цыпочках", "time_said": "23:35", "fuzzy": false, "fuzzy_phrase": "", "approx_center": ""}],
		"handover": [],
		"consent": [],
		"confessed": [],
	})
	var heard: Array = (quoted.get("state") as Dictionary).get("heard_statements")
	assert_eq(heard, ["a_e_pratt_up"])
	var notes: Array = rules.notebook((quoted.get("state") as Dictionary))
	assert_eq(notes.size(), 1)
	var junk_text := str((notes[0] as Dictionary).get("text", ""))
	assert_false(junk_text.contains("Агаес"), junk_text)
	assert_true(junk_text.contains("Пратт шёл наверх"), junk_text)
	assert_false(junk_text.contains("в 23:35"), junk_text)
	var timed: Dictionary = ((quoted.get("state") as Dictionary).get("notebook") as Dictionary).get("a_e_pratt_up")
	assert_true(_format_times(timed).contains("23:35"))
	var quote := rules.statement_quote("a_e_pratt_up")
	var copied := StatementCheck.apply(rules, rules.fresh_state(), "agnes", reply, {
		"statements": [{"id": "a_e_pratt_up", "core": "full", "parts": [], "quote": quote, "time_said": "23:35", "fuzzy": false, "fuzzy_phrase": "", "approx_center": ""}],
		"handover": [],
		"consent": [],
		"confessed": [],
	})
	assert_eq((copied.get("added") as Array), [])
	var kept := rules.record_statement((quoted.get("state") as Dictionary), "agnes", "a_e_pratt_up", "full", {}, reply, _say("Агаес"))
	assert_false(kept.get("added"))
	var kept_text := str((((quoted.get("state") as Dictionary).get("notebook") as Dictionary).get("a_e_pratt_up") as Dictionary).get("text"))
	assert_eq(kept_text, junk_text)


func test_checker_sees_a_short_essence_and_entry_is_optional() -> void:
	var rules := RulesEngine.load_path(PATH)
	var state := rules.fresh_state()
	var request := StatementCheck.request(rules, {}, state, "agnes", "Что-нибудь про лестницу.", "", "Что было наверху?", "gemini-3.5-flash-lite")
	var user := str(request.get("user", ""))
	assert_true(user.contains("пустой список"), user)
	assert_true(user.contains("a_e_pratt_up"))
	assert_true(user.contains(rules.statement_essence("a_e_pratt_up")))
	assert_false(user.contains("на цыпочках по лестнице"), user)
	assert_false(user.contains("решила, что гром"), user)
	assert_false(user.contains("стёкла задрожали"), user)
	assert_false(user.contains("23:05: сверху"), user)
	assert_true(str(PromptCopy.text("check_rules")).contains("пустой массив"))
	var item: Dictionary = ((request.get("schema") as Dictionary).get("properties") as Dictionary).get("statements")
	var required: Array = ((item.get("items") as Dictionary).get("required") as Array)
	assert_false(required.has("entry"))
	assert_true(required.has("quote"))
	var part_item: Dictionary = ((((item.get("items") as Dictionary).get("properties") as Dictionary).get("parts") as Dictionary).get("items") as Dictionary)
	var part_required: Array = part_item.get("required", [])
	assert_true(part_required.has("quote"))
	assert_true(str(PromptCopy.text("check_rules")).contains("своя quote"))
	assert_true(required.has("time_said"))
	assert_true(required.has("fuzzy"))
	assert_true(required.has("id"))
	assert_true(required.has("core"))
	assert_eq(rules.statement_essence("a_e_bang"), "сверху глухо бухнуло")


func test_spoken_clock_matches_on_a_circle_and_a_quote_must_be_in_the_reply() -> void:
	assert_true(SpokenTime.matches(SpokenTime.parse_clock("01:30"), SpokenTime.parse_clock("13:30"), false, SpokenTime.EXACT_MINUTES))
	assert_false(SpokenTime.matches(SpokenTime.parse_clock("01:00"), SpokenTime.parse_clock("13:00"), true, SpokenTime.EXACT_MINUTES))
	assert_true(SpokenTime.day_marked("в час ночи"))
	assert_true(SpokenTime.matches(SpokenTime.parse_clock("23:40"), SpokenTime.parse_clock("23:35"), true, SpokenTime.EXACT_MINUTES))
	assert_false(SpokenTime.matches(SpokenTime.parse_clock("23:41"), SpokenTime.parse_clock("23:35"), true, SpokenTime.EXACT_MINUTES))
	assert_true(SpokenTime.matches(SpokenTime.parse_clock("00:00"), SpokenTime.parse_clock("23:35"), true, SpokenTime.FUZZY_MINUTES))
	assert_false(SpokenTime.matches(SpokenTime.parse_clock("00:00"), SpokenTime.parse_clock("22:40"), true, SpokenTime.FUZZY_MINUTES))
	assert_true(SpokenTime.contains_quote("Пратт шёл наверх", "  Пратт  шёл\nнаверх "))
	assert_true(SpokenTime.contains_quote("ещё", "Ещё"))
	assert_false(SpokenTime.contains_quote("", "Пратт шёл наверх"))
	assert_false(SpokenTime.contains_quote("Агаес", "Пратт шёл наверх"))


func test_presenting_an_inconsistency_counts_as_showing_the_evidence() -> void:
	var rules := RulesEngine.load_path(PATH)
	var state := rules.fresh_state()
	(state.get("opened_evidence") as Array).append("ev_cloakbook")
	var heard := rules.hear(state, "malone", ["malone_l_bar"])
	state = heard.get("state")
	var oral := rules.apply(state, "malone", {"oral_evidence": ["ev_cloakbook"]})
	assert_false((oral.get("removed") as Array).has("malone_l_bar"))
	var built := rules.assemble(state, "malone_l_bar", "ev_cloakbook")
	assert_eq(str(built.get("status")), "assembled")
	var shown := rules.apply(built.get("state"), "malone", {"inconsistency": ["c_malone_bar"]})
	assert_true((shown.get("removed") as Array).has("malone_l_bar"))
	assert_true(_feed(shown).contains("Вы предъявили несостыковку"))
	assert_true(_feed(shown).contains("Мэлоун сам ссорился с хозяином"))
	assert_false(_feed(shown).contains("выдумал"))
	assert_false(_feed(shown).contains("признал"))


func test_a_quote_from_the_previous_reply_still_counts() -> void:
	var rules := RulesEngine.load_path(PATH)
	var state := rules.fresh_state()
	rules.append_log(state, "agnes", {"kind": "reply", "text": "Пратт шёл наверх"})
	rules.append_log(state, "agnes", {"kind": "reply", "text": "Больше ничего."})
	var blob := StatementCheck.heard_blob(state, "agnes", "Больше ничего.")
	var recorded := rules.record_statement(state, "agnes", "a_e_pratt_up", "full", {}, blob, _say("Пратт шёл наверх"))
	assert_true(recorded.get("added"))
	assert_true(str((((recorded.get("state") as Dictionary).get("notebook") as Dictionary).get("a_e_pratt_up") as Dictionary).get("text")).contains("Пратт шёл наверх"))


func test_a_note_may_be_absent_and_must_not_repeat_a_part() -> void:
	var data := _case()
	assert_true(CaseLoader.load_data(data, "blue_siren").get("ok"))
	var event := _find_id(data, "a_e_pratt_up")
	event.erase("note")
	assert_true(CaseLoader.load_data(data, "blue_siren").get("ok"))
	event["note"] = "Пратт шёл наверх в 23:35"
	var bad := CaseLoader.load_data(data, "blue_siren")
	assert_false(bad.get("ok"))
	var blob := JSON.stringify(bad.get("errors"))
	assert_true(blob.contains("Заметка содержит значение части"), blob)
	event["note"] = "Пратт шёл наверх"
	var time_part := _find_id(event, "time")
	time_part["note"] = "в 23:35"
	var timed := CaseLoader.load_data(data, "blue_siren")
	assert_false(timed.get("ok"))
	assert_true(JSON.stringify(timed.get("errors")).contains("час подставится сам"))


const MINUTE_WORDS: PackedStringArray = [
	"одну минуту", "две минуты", "три минуты", "четыре минуты", "пять минут",
	"шесть минут", "семь минут", "восемь минут", "девять минут", "десять минут",
	"одиннадцать минут", "двенадцать минут", "тринадцать минут", "четырнадцать минут", "пятнадцать минут",
	"шестнадцать минут", "семнадцать минут", "восемнадцать минут", "девятнадцать минут", "двадцать минут",
	"двадцать одну минуту", "двадцать две минуты", "двадцать три минуты", "двадцать четыре минуты", "двадцать пять минут",
	"двадцать шесть минут", "двадцать семь минут", "двадцать восемь минут", "двадцать девять минут", "тридцать минут",
	"тридцать одну минуту", "тридцать две минуты", "тридцать три минуты", "тридцать четыре минуты", "тридцать пять минут",
	"тридцать шесть минут", "тридцать семь минут", "тридцать восемь минут", "тридцать девять минут", "сорок минут",
	"сорок одну минуту", "сорок две минуты", "сорок три минуты", "сорок четыре минуты", "сорок пять минут",
	"сорок шесть минут", "сорок семь минут", "сорок восемь минут", "сорок девять минут", "пятьдесят минут",
	"пятьдесят одну минуту", "пятьдесят две минуты", "пятьдесят три минуты", "пятьдесят четыре минуты", "пятьдесят пять минут",
	"пятьдесят шесть минут", "пятьдесят семь минут", "пятьдесят восемь минут", "пятьдесят девять минут",
]


func test_minute_words_agree_for_each_minute_of_the_hour() -> void:
	assert_eq(MINUTE_WORDS.size(), 59)
	for minute in range(1, 60):
		var words := str(MINUTE_WORDS[minute - 1])
		assert_eq(SpokenTime.hour_minutes_phrase(minute, "первого"), "%s первого" % words, "первого %d" % minute)
		assert_eq(SpokenTime.hour_minutes_phrase(minute, "второго"), "%s второго" % words, "второго %d" % minute)
		assert_eq(SpokenTime.phrase_for(minute), "%s первого" % words)
	assert_eq(SpokenTime.read_spoken("сорок одну минуту первого").get("clock"), "00:41")
	assert_eq(SpokenTime.read_spoken("сорок две минуты второго").get("clock"), "01:42")
	assert_eq(SpokenTime.read_spoken("двадцать одну минуту первого").get("clock"), "00:21")
	assert_eq(SpokenTime.read_spoken("одиннадцать минут первого").get("clock"), "00:11")
	assert_eq(SpokenTime.read_spoken("пять минут второго").get("clock"), "01:05")
	assert_eq(SpokenTime.read_spoken("одну минуту первого").get("clock"), "00:01")
	assert_eq(SpokenTime.read_spoken("три часа сорок одну минуту").get("clock"), "03:41")
	assert_eq(SpokenTime.read_spoken("три часа сорок минут").get("clock"), "03:40")


func test_case_time_is_a_ready_phrase() -> void:
	assert_eq(SpokenTime.phrase_for(1480), "сорок минут первого")
	assert_eq(SpokenTime.phrase_for(21 * 60 + 40), "девять сорок вечера")
	assert_eq(SpokenTime.phrase_for(1 * 60 + 10), "час десять ночи")
	assert_eq(SpokenTime.phrase_for(3 * 60 + 5), "три ноль пять ночи")
	assert_eq(SpokenTime.span_phrase(21 * 60, 23 * 60 + 20), "с девяти вечера до одиннадцати двадцати вечера")
	assert_eq(SpokenTime.read_spoken("полвторого").get("clock"), "01:30")
	assert_eq(SpokenTime.read_spoken("без десяти час ночи").get("clock"), "00:50")
	assert_eq(SpokenTime.read_spoken("без двадцати три").get("clock"), "02:40")
	assert_eq(SpokenTime.read_spoken("четверть второго").get("clock"), "01:15")
	assert_eq(SpokenTime.read_spoken("половина второго").get("clock"), "01:30")
	assert_eq(SpokenTime.read_spoken("сорок минут первого").get("clock"), "00:40")
	assert_eq(SpokenTime.read_spoken("час десять ночи").get("clock"), "01:10")
	assert_eq(SpokenTime.read_spoken("три ноль пять").get("clock"), "03:05")
	assert_eq(SpokenTime.read_spoken("три сорок").get("clock"), "03:40")
	assert_eq(SpokenTime.read_spoken("три часа сорок минут").get("clock"), "03:40")
	assert_eq(SpokenTime.read_spoken("ровно в три").get("clock"), "03:00")
	assert_eq(SpokenTime.read_spoken("двенадцать сорок ночи").get("clock"), "00:40")
	assert_eq(SpokenTime.read_spoken("тридцать пять минут двенадцатого").get("clock"), "23:35")
	assert_eq(SpokenTime.read_spoken("около трёх").get("kind"), "vague")
	assert_eq(SpokenTime.read_spoken("около трёх").get("center"), "03:00")
	assert_eq(SpokenTime.read_spoken("ближе к полуночи").get("center"), "00:00")
	assert_eq(SpokenTime.read_spoken("с девяти до 23:30").get("from"), "21:00")
	assert_eq(SpokenTime.read_spoken("с девяти до 23:30").get("to"), "23:30")
	assert_eq(SpokenTime.read_spoken("с девяти вечера до часу ночи").get("from"), "21:00")
	assert_eq(SpokenTime.read_spoken("с девяти вечера до часу ночи").get("to"), "01:00")
	var rules := RulesEngine.load_path(PATH)
	var prompt := ActorPrompt.build(_case(), rules, rules.fresh_state(), "malone", "Который был час?", [], [])
	var system := str(prompt.get("system", ""))
	assert_true(system.contains("время словами:"))
	assert_true(system.contains("«сорок минут первого»"))
	assert_true(system.contains("Не говори «без десяти»"))
	assert_true(system.contains("никогда не произноси в реплике"))
	assert_false(_fused_hint(system, "говори:", "где был:"))
	assert_false(_fused_hint(system, "говори:", "что делал:"))
	assert_false(_fused_hint(system, "говори:", "событие:"))
	assert_false(_fused_hint(system, "время словами:", "где был:"))
	assert_false(_fused_hint(system, "время словами:", "что делал:"))
	assert_false(_fused_hint(system, "время словами:", "событие:"))


func test_forbidden_time_still_counts() -> void:
	var rules := RulesEngine.load_path(PATH)
	var state := rules.fresh_state()
	var reply := "Пратт шёл наверх ровно в полвторого."
	var applied := StatementCheck.apply(rules, state, "agnes", reply, {
		"statements": [{
			"id": "a_e_pratt_up",
			"core": "full",
			"quote": "ровно в полвторого",
			"time_said": "",
		}],
	})
	assert_true((applied.get("added") as Array).has("a_e_pratt_up"))
	var verdicts: Array = applied.get("verdicts", [])
	var verdict: Dictionary = verdicts[0]
	assert_eq(str(verdict.get("time_said", "")), "01:30")
	var book: Dictionary = (applied.get("state") as Dictionary).get("notebook")
	var entry: Dictionary = book.get("a_e_pratt_up", {})
	assert_true(_format_times(entry).contains("01:30"))
	assert_false(entry.get("time_exact"))
	assert_false(str(entry.get("text", "")).contains("в 23:35"))


func test_an_optional_part_needs_its_own_quote() -> void:
	var rules := RulesEngine.load_path(PATH)
	var state := rules.fresh_state()
	var reply := "Сначала Пратт шёл наверх. Затем Пратт спустился белый как мел и заперся в конторе."
	var bare := StatementCheck.apply(rules, state, "agnes", reply, {
		"statements": [{
			"id": "a_e_pratt_up",
			"core": "full",
			"parts": [{"id": "source", "coverage": "full"}],
			"quote": "Пратт шёл наверх",
			"time_said": "",
			"fuzzy": false,
			"fuzzy_phrase": "",
			"approx_center": "",
		}],
	})
	var bare_entry: Dictionary = ((bare.get("state") as Dictionary).get("notebook") as Dictionary).get("a_e_pratt_up")
	assert_false(str(bare_entry.get("text", "")).contains("своими глазами"))
	assert_eq(str((bare_entry.get("parts") as Dictionary).get("source", "none")), "none")
	assert_true(_detail_empty(rules, bare.get("state"), "a_e_pratt_up", "источник"))
	var foreign := StatementCheck.apply(rules, state, "agnes", reply, {
		"statements": [{
			"id": "a_e_pratt_up",
			"core": "full",
			"parts": [{"id": "source", "coverage": "full", "quote": "видела сама"}],
			"quote": "Пратт шёл наверх",
			"time_said": "",
			"fuzzy": false,
			"fuzzy_phrase": "",
			"approx_center": "",
		}],
	})
	var foreign_entry: Dictionary = ((foreign.get("state") as Dictionary).get("notebook") as Dictionary).get("a_e_pratt_up")
	assert_false(str(foreign_entry.get("text", "")).contains("своими глазами"))
	assert_eq(str((foreign_entry.get("parts") as Dictionary).get("source", "none")), "none")
	assert_true(_detail_empty(rules, foreign.get("state"), "a_e_pratt_up", "источник"))
	var said_reply := "Пратт шёл наверх, видела сама."
	var said := StatementCheck.apply(rules, state, "agnes", said_reply, {
		"statements": [{
			"id": "a_e_pratt_up",
			"core": "full",
			"parts": [{"id": "source", "coverage": "full", "quote": "видела сама"}],
			"quote": "Пратт шёл наверх",
			"time_said": "",
			"fuzzy": false,
			"fuzzy_phrase": "",
			"approx_center": "",
		}],
	})
	var said_entry: Dictionary = ((said.get("state") as Dictionary).get("notebook") as Dictionary).get("a_e_pratt_up")
	assert_true(str(said_entry.get("text", "")).contains("своими глазами"))
	assert_eq(str((said_entry.get("parts") as Dictionary).get("source", "none")), "full")
	assert_false(_detail_empty(rules, said.get("state"), "a_e_pratt_up", "источник"))


func test_two_statements_in_one_reply_are_both_recorded() -> void:
	var rules := RulesEngine.load_path(PATH)
	var state := rules.fresh_state()
	var reply := "Сначала Пратт шёл наверх. Затем Пратт спустился белый как мел и заперся в конторе."
	var applied := StatementCheck.apply(rules, state, "agnes", reply, {
		"statements": [
			{"id": "a_e_pratt_up", "core": "full", "parts": [], "quote": "Пратт шёл наверх", "time_said": "", "fuzzy": false, "fuzzy_phrase": "", "approx_center": ""},
			{"id": "a_e_pratt_down", "core": "full", "parts": [], "quote": "спустился белый как мел", "time_said": "", "fuzzy": false, "fuzzy_phrase": "", "approx_center": ""},
			{"id": "a_e_pratt_lock", "core": "full", "parts": [], "quote": "заперся в конторе", "time_said": "", "fuzzy": false, "fuzzy_phrase": "", "approx_center": ""},
		],
	})
	var heard: Array = (applied.get("state") as Dictionary).get("heard_statements")
	assert_true(heard.has("a_e_pratt_up"))
	assert_true(heard.has("a_e_pratt_down"))
	assert_true(heard.has("a_e_pratt_lock"))


func test_a_short_quote_does_not_record_the_lie() -> void:
	var rules := RulesEngine.load_path(PATH)
	var state := rules.fresh_state()
	var applied := StatementCheck.apply(rules, state, "pratt", "Я был наверху у двери.", {
		"statements": [{
			"id": "pratt_l_office",
			"core": "full",
			"parts": [],
			"quote": "наверх",
			"time_said": "",
			"fuzzy": false,
			"fuzzy_phrase": "",
			"approx_center": "",
		}],
	})
	assert_false(((applied.get("state") as Dictionary).get("heard_statements") as Array).has("pratt_l_office"))
	assert_eq(rules.statement_essence("m_p_bar"), "стоял за стойкой бара")
	assert_eq(rules.statement_essence("pratt_l_office"), "наверх не поднимался")


func test_a_rejected_time_stays_open_for_the_next_reply() -> void:
	var rules := RulesEngine.load_path(PATH)
	var state := rules.fresh_state()
	var first := StatementCheck.apply(rules, state, "agnes", "Пратт шёл наверх ровно в полвторого.", {
		"statements": [{
			"id": "a_e_pratt_up",
			"core": "full",
			"parts": [],
			"quote": "ровно в полвторого",
			"time_said": "",
			"fuzzy": false,
			"fuzzy_phrase": "",
			"approx_center": "",
		}],
	})
	var ids: Array = []
	for card in StatementCheck.candidates(rules, first.get("state"), "agnes", []):
		ids.append(str(card.get("id", "")))
	assert_true(ids.has("a_e_pratt_up"))


func test_notebook_time_line_shows_digits_and_keeps_the_words() -> void:
	var rules := RulesEngine.load_path(PATH)
	var span_words := "с одиннадцати двадцати вечера до двенадцати тридцати пяти ночи"
	var span := rules.record_statement(rules.fresh_state(), "agnes", "a_e_pratt_up", "full", {"time": "full"}, span_words, _say(span_words))
	assert_true(span.get("added"), str(span.get("reason")))
	var span_state: Dictionary = span.get("state")
	assert_eq(_time_line(rules, span_state, "a_e_pratt_up"), "23:20–00:35")
	var span_entry: Dictionary = (span_state.get("notebook") as Dictionary).get("a_e_pratt_up")
	assert_eq(str((span_entry.get("times") as Array)[0].get("phrase")), span_words)
	assert_eq(str(rules.board_statement(span_state, "a_e_pratt_up").get("time_label")), "23:20–00:35")
	var forty := "сорок минут первого"
	var exact := rules.record_statement(rules.fresh_state(), "malone", "m_a_door", "full", {}, forty, _say(forty))
	assert_true(exact.get("added"), str(exact.get("reason")))
	assert_eq(_time_line(rules, exact.get("state"), "m_a_door"), "00:40")
	var exact_entry: Dictionary = ((exact.get("state") as Dictionary).get("notebook") as Dictionary).get("m_a_door")
	assert_eq(str((exact_entry.get("times") as Array)[0].get("phrase")), forty)
	var vague_words := "около полуночи"
	var vague := rules.record_statement(rules.fresh_state(), "agnes", "a_e_pratt_up", "full", {"time": "full"}, "около полуночи Пратт шёл наверх", _say(vague_words, "", true, vague_words, "00:00"))
	assert_true(vague.get("added"), str(vague.get("reason")))
	assert_eq(_time_line(rules, vague.get("state"), "a_e_pratt_up"), vague_words)
	var late_words := "без десяти час"
	var late := rules.record_statement(rules.fresh_state(), "agnes", "a_e_pratt_up", "full", {"time": "full"}, "Пратт шёл наверх без десяти час", _say(late_words))
	assert_true(late.get("added"), str(late.get("reason")))
	assert_eq(_time_line(rules, late.get("state"), "a_e_pratt_up"), "00:50")
	var first := rules.record_statement(rules.fresh_state(), "malone", "m_e_break", "full", {}, forty, _say(forty))
	var both := rules.record_statement(first.get("state"), "malone", "m_e_break", "full", {}, late_words, _say(late_words))
	assert_eq(_time_line(rules, both.get("state"), "m_e_break"), "00:40; 00:50")


func test_said_time_is_not_the_window_start() -> void:
	var rules := RulesEngine.load_path(PATH)
	var state := rules.fresh_state()
	var recorded := rules.record_statement(state, "malone", "m_a_door", "full", {}, "стучал в дверь в сорок минут первого", _say("стучал в дверь", "00:40"))
	var entry: Dictionary = ((recorded.get("state") as Dictionary).get("notebook") as Dictionary).get("m_a_door")
	assert_eq(str((entry.get("times") as Array)[0].get("clock")), "00:40")
	assert_false(str(entry.get("text", "")).contains("00:35"))
	var card := rules.board_statement(recorded.get("state"), "m_a_door")
	assert_eq(int(card.get("from")), 1440 + 40)
	var reply := "Я был там с девяти вечера до 23:30."
	var span := StatementCheck.apply(rules, rules.fresh_state(), "pratt", reply, {
		"statements": [{
			"id": "p_a_books",
			"core": "full",
			"parts": [],
			"quote": "с девяти вечера до 23:30",
			"time_said": "",
			"fuzzy": false,
			"fuzzy_phrase": "",
			"approx_center": "",
		}],
	})
	var books: Dictionary = ((span.get("state") as Dictionary).get("notebook") as Dictionary).get("p_a_books")
	var first: Dictionary = (books.get("times") as Array)[0]
	assert_eq(str(first.get("kind")), "interval")
	assert_eq(str(first.get("from")), "21:00")
	assert_eq(str(first.get("to")), "23:30")


func test_editor_writes_a_reveal_note() -> void:
	var data := _case()
	assert_eq(PartEditor.set_reveal_note(data, "нет", "правда"), "нет такого слоя")
	assert_eq(PartEditor.set_reveal_note(data, "malone_l_bar", "  "), "пустая пометка")
	assert_eq(PartEditor.set_reveal_note(data, "malone_l_bar", "Мэлоун уходил из бара"), "")


func _fused_hint(text: String, left: String, right: String) -> bool:
	for line in text.split("\n"):
		var at := str(line).find(left)
		if at >= 0 and str(line).find(right, at + left.length()) >= 0:
			return true
	return false


func _time_line(rules: RulesEngine, state: Dictionary, statement_id: String) -> String:
	for row in rules.notebook(state):
		if not (row is Dictionary) or str((row as Dictionary).get("id", "")) != statement_id:
			continue
		for line in (row as Dictionary).get("details", []):
			if line is Dictionary and str((line as Dictionary).get("name", "")) == "Время":
				return str((line as Dictionary).get("text", ""))
	return ""


func _detail_empty(rules: RulesEngine, state: Dictionary, statement_id: String, part_name: String) -> bool:
	for row in rules.notebook(state):
		if not (row is Dictionary) or str((row as Dictionary).get("id", "")) != statement_id:
			continue
		for line in (row as Dictionary).get("details", []):
			if line is Dictionary and str((line as Dictionary).get("name", "")) == part_name:
				return (line as Dictionary).get("empty") == true
	return true


func _format_times(entry: Dictionary) -> String:
	var bits: PackedStringArray = []
	for item in entry.get("times", []):
		if item is Dictionary:
			bits.append(str((item as Dictionary).get("phrase", "")))
			bits.append(str((item as Dictionary).get("clock", "")))
	return " ".join(bits)


func _say(quote: String, time_said: String = "", fuzzy: bool = false, phrase: String = "", center: String = "") -> Dictionary:
	return {
		"quote": quote,
		"time_said": time_said,
		"fuzzy": fuzzy,
		"fuzzy_phrase": phrase,
		"approx_center": center,
	}


func _mark(rules: RulesEngine, state: Dictionary, statement_id: String) -> String:
	for row in rules.notebook(state):
		if row is Dictionary and str((row as Dictionary).get("id")) == statement_id:
			return str((row as Dictionary).get("mark", ""))
	return ""


func _feed(turn: Dictionary) -> String:
	return " ".join(_feed_rows(turn.get("feed")))


func _feed_rows(rows) -> PackedStringArray:
	var lines := PackedStringArray()
	if rows is Array:
		for row in rows:
			if row is Dictionary:
				lines.append(str((row as Dictionary).get("text", "")))
	return lines


func _strings(rows) -> PackedStringArray:
	var lines := PackedStringArray()
	if rows is Array:
		for row in rows:
			lines.append(str(row))
	return lines


func _case() -> Dictionary:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(PATH))
	return parsed if parsed is Dictionary else {}


func _find_id(node, wanted: String) -> Dictionary:
	if node is Dictionary:
		if str((node as Dictionary).get("id", "")) == wanted:
			return node
		for key in (node as Dictionary).keys():
			var found := _find_id((node as Dictionary)[key], wanted)
			if not found.is_empty():
				return found
	elif node is Array:
		for item in node:
			var found := _find_id(item, wanted)
			if not found.is_empty():
				return found
	return {}
