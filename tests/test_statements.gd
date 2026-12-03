extends TestCase
## Показания с частями, блокнот и подача улики. Проверка подменена, сети нет.

const PATH := "res://cases/blue_siren.json"


func test_core_without_the_needed_part_does_not_open_the_layer() -> void:
	var rules := RulesEngine.load_path(PATH)
	var state := rules.fresh_state()
	var recorded := rules.record_statement(state, "agnes", "a_e_pratt_up", "full", {}, "Пратт шёл наверх", "Пратт шёл наверх")
	assert_true(recorded.get("added"))
	var turn := rules.apply(recorded.get("state"), "pratt", {"retell": ["a_e_pratt_up"]})
	assert_false((turn.get("removed") as Array).has("pratt_l_office"))


func test_a_part_stays_on_its_own_statement() -> void:
	var rules := RulesEngine.load_path(PATH)
	var state := rules.fresh_state()
	var recorded := rules.record_statement(state, "agnes", "a_e_pratt_up", "full", {"item": "full", "time": "full"}, "Пратт шёл наверх в 23:35", "Пратт шёл наверх в 23:35")
	var book: Dictionary = (recorded.get("state") as Dictionary).get("notebook")
	var entry: Dictionary = book.get("a_e_pratt_up")
	assert_eq(str((entry.get("parts") as Dictionary).get("time")), "full")
	assert_false((entry.get("parts") as Dictionary).has("item"))
	assert_false(book.has("v_f_pratt"))
	var other := rules.record_statement(recorded.get("state"), "vivian", "v_f_pratt", "none", {"time": "full"}, "", "в 23:35")
	assert_false(other.get("added"))
	assert_false(((other.get("state") as Dictionary).get("notebook") as Dictionary).has("v_f_pratt"))


func test_exact_time_flag_marks_a_vague_clock_until_the_number_is_said() -> void:
	var rules := RulesEngine.load_path(PATH)
	var state := rules.fresh_state()
	var vague := rules.record_statement(state, "agnes", "a_e_pratt_up", "full", {"time": "full"}, "около полуночи Пратт шёл наверх", "около полуночи Пратт шёл наверх")
	var entry: Dictionary = ((vague.get("state") as Dictionary).get("notebook") as Dictionary).get("a_e_pratt_up")
	assert_false(entry.get("time_exact"))
	assert_eq(_mark(rules, vague.get("state"), "a_e_pratt_up"), RulesEngine.MARK_VAGUE)
	var sharp := rules.record_statement(vague.get("state"), "agnes", "a_e_pratt_up", "full", {"time": "full"}, "это было в 23:35", "это было в 23:35")
	var later: Dictionary = ((sharp.get("state") as Dictionary).get("notebook") as Dictionary).get("a_e_pratt_up")
	assert_true(later.get("time_exact"))
	assert_eq(_mark(rules, sharp.get("state"), "a_e_pratt_up"), "")
	assert_eq(str(later.get("text")), "это было в 23:35")
	assert_false(str(later.get("text")).contains("около полуночи"))


func test_vague_time_opens_a_lock_that_does_not_demand_exact() -> void:
	var rules := RulesEngine.load_path(PATH)
	var state := rules.fresh_state()
	var vague := rules.record_statement(state, "agnes", "a_e_pratt_up", "full", {"time": "full"}, "около полуночи Пратт шёл наверх", "около полуночи Пратт шёл наверх")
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
	var partial := rules.record_statement(state, "agnes", "a_e_pratt_up", "partial", {"time": "full"}, "около полуночи", "около полуночи")
	var early := rules.apply(partial.get("state"), "pratt", {"retell": ["a_e_pratt_up"]})
	assert_false((early.get("removed") as Array).has("pratt_l_office"))
	var full := rules.record_statement(partial.get("state"), "agnes", "a_e_pratt_up", "full", {"time": "full"}, "Пратт шёл наверх", "около полуночи Пратт шёл наверх")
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
	var wrong := rules.record_statement(state, "agnes", "a_e_pratt_up", "full", {"time": "full", "source": "full"}, "Пратт шёл наверх в 22:10", "Пратт шёл наверх в 22:10")
	var entry: Dictionary = ((wrong.get("state") as Dictionary).get("notebook") as Dictionary).get("a_e_pratt_up")
	assert_eq(str((entry.get("parts") as Dictionary).get("time", "none")), "none")
	assert_false(entry.get("time_exact"))
	var clean := StatementCheck.sanitize(rules, "Мэлоун видел Пратта в 23:35", "Пратт шёл в 23:35")
	assert_false(clean.contains("Мэлоун"))
	assert_true(clean.contains("23:35"))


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
	var first := rules.record_statement(state, "agnes", "a_e_pratt_up", "full", {}, "Пратт следом на цыпочках перья распускал", "Пратт следом на цыпочках перья распускал")
	var second := rules.record_statement(first.get("state"), "agnes", "a_e_pratt_up", "full", {}, "Пратт поднялся наверх следом за Мэлоуном", "Пратт поднялся наверх следом за Мэлоуном")
	var text := str((((second.get("state") as Dictionary).get("notebook") as Dictionary).get("a_e_pratt_up") as Dictionary).get("text"))
	assert_eq(text, "Пратт поднялся наверх следом за Мэлоуном")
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
	var direct := rules.record_statement(state, "agnes", "a_e_pratt_up", "none", {"time": "full"}, "Пратт шёл наверх", "Пратт шёл наверх")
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
			rows.append({"id": id, "core": "full", "parts": [{"id": "time", "coverage": "full"}], "entry": "Агаес Агаес Агаес"})
		else:
			rows.append({"id": id, "core": "none", "parts": [], "entry": "Агаес Агаес Агаес"})
	var junk := StatementCheck.apply(rules, state, "agnes", reply, {
		"statements": rows,
		"handover": [],
		"consent": [],
		"confessed": [],
	})
	var heard: Array = (junk.get("state") as Dictionary).get("heard_statements")
	assert_eq(heard, ["a_e_pratt_up"])
	var notes: Array = rules.notebook((junk.get("state") as Dictionary))
	assert_eq(notes.size(), 1)
	var junk_text := str((notes[0] as Dictionary).get("text", ""))
	assert_false(junk_text.contains("Агаес"), junk_text)
	assert_true(junk_text.contains("Пратт"), junk_text)
	var quote := rules.statement_quote("a_e_pratt_up")
	var copied := StatementCheck.apply(rules, rules.fresh_state(), "agnes", reply, {
		"statements": [{"id": "a_e_pratt_up", "core": "full", "parts": [], "entry": quote}],
		"handover": [],
		"consent": [],
		"confessed": [],
	})
	var copy_text := ""
	for row in rules.notebook(copied.get("state")):
		if row is Dictionary and str((row as Dictionary).get("id")) == "a_e_pratt_up":
			copy_text = str((row as Dictionary).get("text", ""))
	assert_false(copy_text == quote, copy_text)
	assert_false(copy_text.contains("шёл наверх"), copy_text)
	var kept := rules.record_statement((junk.get("state") as Dictionary), "agnes", "a_e_pratt_up", "full", {}, "Агаес Агаес Агаес", reply)
	var kept_text := str((((kept.get("state") as Dictionary).get("notebook") as Dictionary).get("a_e_pratt_up") as Dictionary).get("text"))
	assert_eq(kept_text, junk_text)
	var good := rules.record_statement(rules.fresh_state(), "agnes", "a_e_pratt_up", "full", {}, "Пратт поднялся наверх около 23:35", reply)
	assert_eq(str((((good.get("state") as Dictionary).get("notebook") as Dictionary).get("a_e_pratt_up") as Dictionary).get("text")), "Пратт поднялся наверх около 23:35")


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
	assert_true(required.has("id"))
	assert_true(required.has("core"))
	assert_eq(rules.statement_essence("a_e_bang"), "сверху глухо бухнуло")


func test_a_detective_note_may_use_the_case_name_and_a_spelled_hour() -> void:
	var rules := RulesEngine.load_path(PATH)
	var clean := StatementCheck.sanitize(rules, "Около 23:00 Мэлоун вышел на улицу", "Бармен Джо в одиннадцать с хвостом намылился под дождь")
	assert_true(clean.contains("Мэлоун"), clean)
	assert_true(clean.contains("23:00"), clean)
	var vague := StatementCheck.sanitize(rules, "Около 00:00 Мэлоун вышел", "это было около полуночи")
	assert_false(vague.contains("00:00"), vague)
	var alien := StatementCheck.sanitize(rules, "Мэлоун видел Пратта в 23:35", "Пратт шёл в 23:35")
	assert_false(alien.contains("Мэлоун"))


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


func test_editor_writes_a_reveal_note() -> void:
	var data := _case()
	assert_eq(PartEditor.set_reveal_note(data, "нет", "правда"), "нет такого слоя")
	assert_eq(PartEditor.set_reveal_note(data, "malone_l_bar", "  "), "пустая пометка")
	assert_eq(PartEditor.set_reveal_note(data, "malone_l_bar", "Мэлоун уходил из бара"), "")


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
