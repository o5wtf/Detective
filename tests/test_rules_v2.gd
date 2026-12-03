extends TestCase
## Засчитывание, каскад и картина мира на «Синей сирене». Без сети.


func test_shown_book_removes_bar_and_slander_only() -> void:
	var rules := RulesEngine.load_path()
	var state := rules.fresh_state()
	(state.get("opened_evidence") as Array).append("ev_cloakbook")
	var turn := rules.apply(state, "malone", {"show": ["ev_cloakbook"]})
	assert_eq(turn.get("removed_active"), ["malone_l_bar", "malone_l_slander"])
	assert_false((turn.get("removed") as Array).has("malone_l_smoke"))
	var progress: Dictionary = ((turn.get("state") as Dictionary).get("characters") as Dictionary).get("malone").get("lock_progress")
	assert_true((progress.get("malone_l_smoke") as Array).has("evidence:ev_cloakbook"))
	assert_true(turn.get("needs_actor_repeat"))


func test_oral_book_demands_a_show() -> void:
	var rules := RulesEngine.load_path()
	var state := rules.fresh_state()
	(state.get("opened_evidence") as Array).append("ev_cloakbook")
	var turn := rules.apply(state, "malone", {"oral_evidence": ["ev_cloakbook"]})
	assert_eq(turn.get("removed"), [])
	assert_eq(turn.get("demand_show"), ["ev_cloakbook"])
	var event := _lines(turn.get("turn_event"))
	assert_true(event.contains("потребуй показать"))
	assert_false(event.contains("опровергнута"))


func test_either_agnes_testimony_breaks_the_alibi() -> void:
	for statement_id in ["a_e_viv_up", "a_e_viv_down"]:
		var rules := RulesEngine.load_path()
		var state := rules.fresh_state()
		(state.get("heard_statements") as Array).append(statement_id)
		var turn := rules.apply(state, "vivian", {"retell": [statement_id]})
		assert_eq(turn.get("removed_active"), ["vivian_l_dressing"], statement_id)
		var active: Array = turn.get("active_layers")
		assert_true(active.has("vivian_l_talk"))
		assert_true(active.has("vivian_l_alive"))
		assert_false(active.has("vivian_l_dressing"))


func test_coat_lock_waits_for_three_keys() -> void:
	var rules := RulesEngine.load_path()
	var state := rules.fresh_state()
	(state.get("opened_evidence") as Array).append("ev_pistol")
	(state.get("heard_statements") as Array).append("m_e_alone")
	(state.get("heard_statements") as Array).append("vivian_l_cigs")
	var pistol := rules.apply(state, "agnes", {"show": ["ev_pistol"]})
	assert_false((pistol.get("removed") as Array).has("agnes_l_coat"))
	var words := rules.apply(pistol.get("state"), "agnes", {"retell": ["m_e_alone"]})
	assert_true((words.get("removed_active") as Array).has("agnes_l_blind"))
	assert_false((words.get("removed") as Array).has("agnes_l_coat"))
	var coat := rules.apply(words.get("state"), "agnes", {"retell": ["vivian_l_cigs"]})
	assert_eq(coat.get("removed_active"), ["agnes_l_coat"])


func test_pratt_gun_opens_the_sand_and_a_refuted_line_still_counts() -> void:
	var rules := RulesEngine.load_path()
	var sand_state := rules.fresh_state()
	(sand_state.get("heard_statements") as Array).append("p_f_gun")
	var sand := rules.apply(sand_state, "agnes", {"retell": ["p_f_gun"]})
	assert_eq(sand.get("removed_active"), ["agnes_l_sand"])
	var malone := rules.fresh_state()
	(malone.get("opened_evidence") as Array).append("ev_cloakbook")
	(malone.get("heard_statements") as Array).append("malone_l_slander")
	var broken := rules.apply(malone, "malone", {"show": ["ev_cloakbook"]})
	assert_true((broken.get("removed") as Array).has("malone_l_slander"))
	var pratt := rules.apply(broken.get("state"), "pratt", {"retell": ["malone_l_slander"]})
	assert_eq(pratt.get("removed_active"), ["pratt_l_office"])


func test_prepared_lock_falls_in_the_same_turn_and_stays_out_of_the_feed() -> void:
	var rules := RulesEngine.load_path()
	var state := rules.fresh_state()
	(state.get("opened_evidence") as Array).append("ev_cloakbook")
	(state.get("heard_statements") as Array).append("a_e_mal_back")
	var stored := rules.apply(state, "malone", {"retell": ["a_e_mal_back"]})
	assert_eq(stored.get("removed"), [])
	var turn := rules.apply(stored.get("state"), "malone", {"show": ["ev_cloakbook"]})
	assert_eq(turn.get("removed"), ["malone_l_bar", "malone_l_smoke", "malone_l_slander"])
	assert_eq(turn.get("cascade_only"), ["malone_l_smoke"])
	var event := _lines(turn.get("turn_event"))
	assert_false(event.contains("вышел покурить"))
	var feed := ""
	for row in turn.get("feed"):
		feed += str((row as Dictionary).get("text", ""))
	assert_false(feed.contains("причале"))
	assert_true(feed.contains("Улика раскрыла: Мэлоун уходил из бара"))
	assert_false(feed.contains("признал"))


func test_ledger_and_the_report_do_not_fall_together() -> void:
	var rules := RulesEngine.load_path()
	var state := rules.fresh_state()
	(state.get("opened_evidence") as Array).append("ev_ledger")
	(state.get("heard_statements") as Array).append("v_f_pratt")
	var turn := rules.apply(state, "pratt", {"show": ["ev_ledger"], "retell": ["v_f_pratt"]})
	assert_true((turn.get("removed") as Array).has("pratt_l_ledger"))
	assert_false((turn.get("removed") as Array).has("pratt_l_report"))
	var progress: Dictionary = ((turn.get("state") as Dictionary).get("characters") as Dictionary).get("pratt").get("lock_progress")
	assert_true((progress.get("pratt_l_report") as Array).has("evidence:ev_ledger"))


func test_agnes_picture_matches_the_opening_and_hides_covered_truth() -> void:
	var rules := RulesEngine.load_path()
	var picture: Array = rules.world(rules.fresh_state(), "agnes")
	var ids: Array = []
	for item in picture:
		ids.append(str((item as Dictionary).get("id")))
	assert_eq(ids, ["a_p_cloak", "agnes_l_blind", "a_e_bang", "a_e_mal_coat", "a_e_mal_leave", "a_e_pratt_up", "a_e_pratt_down", "a_e_pratt_lock", "a_e_mal_back", "a_e_mal_box", "a_f_book", "agnes_l_wallet", "agnes_l_coat", "agnes_l_sand"])
	var blob := ""
	for item in picture:
		blob += str((item as Dictionary).get("details", ""))
	assert_false(blob.contains("Шла быстро, подобрав подол"))
	assert_false(blob.contains("Нащупала, когда поправляла пальто"))


func test_holder_evidence_opens_only_with_the_fact() -> void:
	assert_eq(RulesCheck.holder_evidence(), "")


func test_notebook_keeps_one_line_and_marks_a_fallen_legend() -> void:
	assert_eq(RulesCheck.notebook_entries(), "")


func test_all_twelve_conflicts_assemble_once() -> void:
	assert_eq(RulesCheck.inconsistency_pairs(), "")


func test_correct_accusation_sticks() -> void:
	assert_eq(RulesCheck.accusation_flags(), "")


func test_every_lock_is_reachable() -> void:
	assert_eq(RulesCheck.play_through(), "")


func test_self_check_passes_and_the_service_button_reports_it() -> void:
	var report := RulesCheck.run()
	for err in report.get("errors", []):
		fail("%s — %s" % [err.get("name", ""), err.get("what", "")])
	assert_eq(int(report.get("checks", 0)), 20)
	assert_true(str(report.get("summary", "")).begins_with("Проверок: 20, ошибок: 0"))
	var root := (Engine.get_main_loop() as SceneTree).root
	var screen: Node = load("res://ui/screens/service.tscn").instantiate()
	root.add_child(screen)
	await (Engine.get_main_loop() as SceneTree).process_frame
	(screen.find_child("CheckRulesButton", true, false) as Button).pressed.emit()
	var status := screen.find_child("CheckStatus", true, false) as Label
	assert_true(status.text.begins_with("Проверок: 20, ошибок: 0"))
	screen.free()


func _lines(rows) -> String:
	var packed := PackedStringArray()
	if rows is Array:
		for row in rows:
			packed.append(str(row))
	return "\n".join(packed)
