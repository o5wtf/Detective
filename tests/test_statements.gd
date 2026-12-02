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
	assert_true(str(later.get("text")).contains("около полуночи"))
	assert_true(str(later.get("text")).contains("23:35"))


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
