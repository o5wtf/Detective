extends TestCase
## Напряжение: щит, потолки, откат, открытость. Без сети.


const PATH := "res://cases/blue_siren.json"


func test_shield_takes_its_share_and_stops_at_ten() -> void:
	var state := _fresh(30, 55)
	var phase := Tension.code_phase(state, "x", 0, 1)
	assert_eq(int(phase.get("code_hit", 0)), 5)
	assert_eq(_tension(state), 35)
	assert_eq(_shield(state), 54)
	var floor := _fresh(10, 15)
	Tension.code_phase(floor, "x", 2, 0)
	assert_eq(_shield(floor), 10)
	assert_eq(_tension(floor), 50)


func test_layer_bypasses_the_shield_and_presentation_does_not() -> void:
	var layer := _fresh(10, 85)
	var phase := Tension.code_phase(layer, "x", 1, 0)
	assert_eq(int(phase.get("code_hit", 0)), 25)
	assert_eq(_tension(layer), 35)
	assert_eq(_shield(layer), 70)
	var shown := _fresh(30, 55)
	var through := Tension.code_phase(shown, "x", 0, 1)
	assert_eq(int(through.get("code_hit", 0)), 5)
	assert_eq(_shield(shown), 54)


func test_repeats_halve_then_quarter_and_questions_do_not() -> void:
	var rude := _fresh(10, 10)
	var first := _blow(rude, "rudeness", 2)
	var second := _blow(rude, "rudeness", 2)
	var third := _blow(rude, "rudeness", 2)
	assert_eq(int(first.get("mark_hit", 0)), 7)
	assert_eq(str(second.get("repeat", "")), "1/2")
	assert_eq(int(second.get("mark_hit", 0)), 4)
	assert_eq(str(third.get("repeat", "")), "1/4")
	assert_eq(int(third.get("mark_hit", 0)), 2)
	assert_eq(_tension(rude), 23)
	assert_eq((_card(rude).get("recent_tags") as Array).size(), 2)
	var asked := _fresh(10, 10)
	_blow(asked, "question", 2)
	_blow(asked, "question", 2)
	var last := _blow(asked, "question", 2)
	assert_eq(str(last.get("repeat", "")), "1")
	assert_eq(_tension(asked), 31)
	var calm := _fresh(40, 55)
	_blow(calm, "sympathy", -2)
	var again := _blow(calm, "sympathy", -2)
	var faded := _blow(calm, "sympathy", -2)
	assert_eq(str(again.get("repeat", "")), "1/2")
	assert_eq(str(faded.get("repeat", "")), "1/4")
	assert_eq(_tension(calm), 33)
	assert_eq(_shield(calm), 55)


func test_mark_ceilings_and_growth_cap_stack_with_code() -> void:
	var high := _fresh(78, 10)
	var capped := _blow(high, "rudeness", 3)
	assert_eq(_tension(high), 80)
	assert_true(str(capped.get("cap", "")).contains("80"))
	var locked := _fresh(36, 10)
	var topic := Tension.mark_phase({}, locked, "x", _mark("topic:s1", 3), "вопрос", Tension.code_phase(locked, "x", 0, 0), {"s1": "layer"}, ["layer"])
	assert_eq(_tension(locked), 40)
	assert_eq(str(topic.get("tactic", "")), "topic:layer")
	assert_true(str(topic.get("cap", "")).contains("40"))
	var above := _fresh(50, 10)
	Tension.mark_phase({}, above, "x", _mark("topic:s1", 3), "вопрос", Tension.code_phase(above, "x", 0, 0), {"s1": "layer"}, ["layer"])
	assert_eq(_tension(above), 50)
	var cascade := _fresh(10, 85)
	var code := Tension.code_phase(cascade, "x", 3, 0)
	assert_eq(int(code.get("code_hit", 0)), 40)
	assert_eq(_tension(cascade), 50)
	assert_eq(_shield(cascade), 40)
	var stacked := Tension.mark_phase({}, cascade, "x", _mark("rudeness", 3), "вопрос", code, {}, [])
	assert_eq(int(stacked.get("mark_hit", 0)), 0)
	assert_eq(_tension(cascade), 50)
	assert_eq(_shield(cascade), 39)


func test_sore_topic_doubles_and_a_bad_mark_is_zero() -> void:
	var rules := RulesEngine.load_path(PATH)
	var case_data := _case()
	var state := {"characters": {"malone": {"tension": 10, "composure": 10, "recent_tags": []}}}
	var hit := Tension.mark_phase(case_data, state, "malone", _mark("topic:b1", 2), "вопрос", Tension.code_phase(state, "malone", 0, 0), {}, [])
	assert_eq(int(_card_of(state, "malone").get("tension", 0)), 24)
	assert_eq(str(hit.get("tactic", "")), "topic:malone_t_dumb")
	var broken := _fresh(30, 55)
	var missed := Tension.mark_phase({}, broken, "x", _mark("topic:b9", 3), "вопрос", Tension.code_phase(broken, "x", 0, 0), {}, [])
	assert_eq(str(missed.get("tactic", "")), "")
	assert_eq(_tension(broken), 28)
	var quiet := _fresh(30, 55)
	var wordless := Tension.mark_phase({}, quiet, "x", _mark("rudeness", 3), "", Tension.code_phase(quiet, "x", 0, 0), {}, [])
	assert_eq(str(wordless.get("tactic", "")), "")
	assert_eq(_tension(quiet), 28)
	var same := _fresh(30, 55)
	var before := JSON.stringify(same)
	Tension.step_of(30)
	Tension.strength_of(48)
	Tension.developer_line(_card(same), "x")
	var opened := Tension.opening(rules, case_data, rules.fresh_state(), "malone", {}, {"removed": [], "caught": {}})
	assert_eq(int(opened.get("code_hit", 0)), 0)
	assert_eq(JSON.stringify(same), before)


func test_rollback_relief_and_cooling() -> void:
	var hot := _fresh(90, 55)
	var back := _blow(hot, "question", 0)
	assert_eq(_tension(hot), 80)
	assert_eq(int(back.get("decay", 0)), -10)
	var hotter := _fresh(95, 55)
	_blow(hotter, "question", 0)
	assert_eq(_tension(hotter), 85)
	var edge := _fresh(82, 55)
	_blow(edge, "question", 0)
	assert_eq(_tension(edge), 80)
	var held := _fresh(90, 85)
	var phase := Tension.code_phase(held, "x", 1, 0)
	phase["exposure"] = "breaks"
	var stayed := Tension.mark_phase({}, held, "x", {"marks_ok": false}, "вопрос", phase, {}, [])
	assert_eq(_tension(held), 100)
	assert_eq(int(stayed.get("decay", 0)), 0)
	var breath := _fresh(30, 55)
	var up := Tension.code_phase(breath, "x", 1, 0)
	up["exposure"] = "relieved"
	var eased := Tension.mark_phase({}, breath, "x", {"marks_ok": false}, "вопрос", up, {}, [])
	assert_eq(_tension(breath), 25)
	assert_eq(int(eased.get("decay", 0)), -30)
	var cool := _fresh(30, 55)
	var rested := _blow(cool, "question", 0)
	assert_eq(_tension(cool), 28)
	assert_eq(int(rested.get("decay", 0)), -2)
	var rude_hot := _fresh(85, 10)
	_blow(rude_hot, "rudeness", 3)
	assert_eq(_tension(rude_hot), 80)


func test_strength_follows_the_step_thirds() -> void:
	assert_eq(Tension.strength_of(41), "slight")
	assert_eq(Tension.strength_of(47), "slight")
	assert_eq(Tension.strength_of(48), "noticeable")
	assert_eq(Tension.strength_of(54), "noticeable")
	assert_eq(Tension.strength_of(55), "extreme")
	assert_eq(Tension.strength_of(60), "extreme")


func test_oral_and_button_share_the_hit_and_a_demand_does_not() -> void:
	var rules := RulesEngine.load_path(PATH)
	var case_data := _case()
	var button_state := rules.fresh_state()
	(button_state.get("heard_statements") as Array).append("a_e_viv_up")
	var button := rules.apply(button_state, "vivian", {"retell": ["a_e_viv_up"]})
	var oral_state := rules.fresh_state()
	(oral_state.get("heard_statements") as Array).append("a_e_viv_up")
	var oral := rules.apply(oral_state, "vivian", {"oral_statements": ["a_e_viv_up"]})
	var button_hit := rules.pressure_counts(button.get("state"), "vivian", button, {"retell": ["a_e_viv_up"]})
	var oral_hit := rules.pressure_counts(oral.get("state"), "vivian", oral, {"oral_statements": ["a_e_viv_up"]})
	assert_eq(button_hit, oral_hit)
	assert_true(int(button_hit.get("layers", 0)) > 0)
	var book := rules.fresh_state()
	(book.get("opened_evidence") as Array).append("ev_cloakbook")
	var shown := rules.apply(book, "malone", {"show": ["ev_cloakbook"]})
	var shown_hit := rules.pressure_counts(shown.get("state"), "malone", shown, {"show": ["ev_cloakbook"]})
	assert_true(int(shown_hit.get("layers", 0)) >= 2)
	assert_eq(int(shown_hit.get("presentations", 0)), 0)
	var spoken := rules.fresh_state()
	(spoken.get("opened_evidence") as Array).append("ev_cloakbook")
	var said := rules.apply(spoken, "malone", {"oral_evidence": ["ev_cloakbook"]})
	var said_hit := rules.pressure_counts(said.get("state"), "malone", said, {"oral_evidence": ["ev_cloakbook"]})
	assert_eq(int(said_hit.get("layers", 0)), 0)
	assert_eq(int(said_hit.get("presentations", 0)), 0)
	var agnes := rules.fresh_state()
	(agnes.get("opened_evidence") as Array).append("ev_pistol")
	var pistol := rules.apply(agnes, "agnes", {"show": ["ev_pistol"]})
	var pistol_hit := rules.pressure_counts(pistol.get("state"), "agnes", pistol, {"show": ["ev_pistol"]})
	assert_eq(int(pistol_hit.get("layers", 0)), 0)
	assert_eq(int(pistol_hit.get("presentations", 0)), 1)
	var button_phase := Tension.opening(rules, case_data, button.get("state"), "vivian", {"retell": ["a_e_viv_up"]}, button)
	var oral_phase := Tension.opening(rules, case_data, oral.get("state"), "vivian", {"oral_statements": ["a_e_viv_up"]}, oral)
	assert_eq(int(button_phase.get("code_hit", 0)), int(oral_phase.get("code_hit", 0)))


func test_rudeness_and_threats_do_not_open_the_case() -> void:
	var rules := RulesEngine.load_path(PATH)
	var case_data := _case()
	var state := rules.fresh_state()
	var opened: Array = (state.get("opened_evidence") as Array).duplicate()
	var removed: Array = (_card_of(state, "malone").get("removed_layers") as Array).duplicate()
	var client := MockLLMClient.new()
	client.enqueue(_actor("rudeness", 3, "Я был у стойки, коп."))
	var session := TurnSession.new()
	session.instant = true
	var rude: Dictionary = await session.play(client, rules, case_data, state, "malone", {}, "Заткнись.", {"removed": [], "caught": {}})
	assert_true(rude.get("ok"))
	assert_eq(_card_of(state, "malone").get("removed_layers"), removed)
	assert_eq(state.get("opened_evidence"), opened)
	assert_true(int(_card_of(state, "malone").get("tension", 0)) > 30)
	client.enqueue(_actor("threat", 3, "Я стоял у стойки и молчал."))
	var threat: Dictionary = await session.play(client, rules, case_data, state, "malone", {}, "Я тебя утоплю.", {"removed": [], "caught": {}})
	assert_true(threat.get("ok"))
	assert_eq(_card_of(state, "malone").get("removed_layers"), removed)
	assert_eq(state.get("opened_evidence"), opened)
	client.free()


func test_prompt_hides_the_numbers_and_limits_emotions() -> void:
	var rules := RulesEngine.load_path(PATH)
	var case_data := _case()
	var built := ActorPrompt.build(case_data, rules, rules.fresh_state(), "malone", "Где ты был?", [], [])
	var system := str(built.get("system", ""))
	assert_false(system.contains("самообладан"))
	assert_false(system.contains("выдыха"))
	assert_false(system.contains("composure"))
	var emotions: Array = (built.get("schema") as Dictionary).get("properties", {}).get("emotion", {}).get("enum", [])
	assert_false(emotions.has("scared"))
	assert_true(emotions.has("confused"))
	assert_true(emotions.has("guilty"))
	var soft := ReplyCheck.soften({"emotion": "scared", "tactic": "question", "impact": 0, "reply": "а"}, ActorPrompt.allowed_emotions("relaxed"), "pleased")
	assert_eq(str(soft.get("emotion", "")), "pleased")
	var broken := ReplyCheck.soften({"emotion": "scared", "tactic": "нет", "impact": 9, "reply": "а"}, ActorPrompt.allowed_emotions("relaxed"), "scared")
	assert_eq(str(broken.get("emotion", "")), "calm")
	assert_false(broken.get("marks_ok"))
	var vivian := ActorPrompt.build(case_data, rules, rules.fresh_state(), "vivian", "Как ты росла?", [], [])
	assert_true(str(vivian.get("stable", "")).contains("охотно"))
	var state := rules.fresh_state()
	var characters: Dictionary = state.get("characters")
	var card: Dictionary = characters.get("vivian")
	card["emotion"] = "pleased"
	characters["vivian"] = card
	state["characters"] = characters
	var open := ActorPrompt.build(case_data, rules, state, "vivian", "Как ты росла?", [], [])
	assert_true(str(open.get("system", "")).contains("уходи в свои истории"))
	assert_false(str(open.get("stable", "")).contains("уходи в свои истории"))
	assert_eq(Openness.effective("ordinary", "on_edge", "angry"), "reserved")
	assert_eq(Openness.effective("talkative", "relaxed", "calm"), "chatty")
	assert_eq(Openness.effective("closed", "breakdown", "angry"), "closed")
	assert_eq(Openness.grade_of({}), "ordinary")
	Tension._impact["x"] = 2
	var line := Tension.developer_line({"tension": 55, "composure": 48, "recent_tags": ["accusation"]}, "x")
	assert_eq(line, "напряжение 55 (на взводе), щит 48%, приём: обвинение +2")
	Tension._impact.erase("x")


func test_three_styles_print_a_tension_journal() -> void:
	var lines: PackedStringArray = []
	lines.append(_style("вежливый", "sympathy", -2, 12))
	lines.append(_style("грубый", "rudeness", 3, 15))
	lines.append(_evidence_style())
	var text := "\n".join(lines)
	print(text)
	assert_true(text.contains("вежливый"))
	assert_true(text.contains("грубый"))
	assert_true(text.contains("сразу улики"))


func test_a_minus_on_a_threat_does_not_calm_and_a_stronger_plus_hits_harder() -> void:
	var threatened := _fresh(30, 40)
	var threat := _blow(threatened, "threat", -3)
	assert_eq(_tension(threatened), 30)
	assert_eq(int(threat.get("decay", 0)), 0)
	var accused := _fresh(30, 40)
	var rude := _blow(accused, "rudeness", -2)
	assert_eq(_tension(accused), 30)
	assert_eq(int(rude.get("decay", 0)), 0)
	var strong := _fresh(10, 10)
	var mild := _fresh(10, 10)
	var big := _blow(strong, "accusation", 5)
	var small := _blow(mild, "accusation", 3)
	assert_true(int(big.get("mark_hit", 0)) > int(small.get("mark_hit", 0)))
	var asked := _fresh(30, 40)
	_blow(asked, "question", 0)
	assert_true(_tension(asked) < 30)


func test_pratt_reaches_the_edge_under_pressure_and_keeps_it() -> void:
	var rules := RulesEngine.load_path(PATH)
	var case_data := _case()
	var state := rules.fresh_state()
	var saw_edge := false
	for _index in 12:
		var done := Tension.mark_phase(case_data, state, "pratt", _mark("accusation", 3), "вопрос", Tension.code_phase(state, "pratt", 0, 0), {}, [])
		assert_true(int(done.get("tension_after", 0)) <= 80)
		if str(done.get("step_after", "")) == "on_edge":
			saw_edge = true
	assert_true(saw_edge)
	var kept := int(_card_of(state, "pratt").get("tension", 0))
	Tension.mark_phase(case_data, state, "malone", _mark("question", 0), "вопрос", Tension.code_phase(state, "malone", 0, 0), {}, [])
	assert_eq(int(_card_of(state, "pratt").get("tension", 0)), kept)
	var calm := _fresh(30, 40)
	for _index in 6:
		_blow(calm, "sympathy", -2)
	assert_true(_tension(calm) < 30)
	assert_true(Tension.step_of(_tension(calm)) != "on_edge")


func _style(title: String, tactic: String, impact: int, turns: int) -> String:
	var state := _fresh(30, 55)
	var rows: PackedStringArray = ["## %s" % title]
	for index in turns:
		var done := _blow(state, tactic, impact)
		rows.append("%d. напряжение %d (%s), щит %d, удар %d" % [index + 1, int(done.get("tension_after", 0)), str(done.get("step_after", "")), int(done.get("shield_after", 0)), int(done.get("mark_hit", 0))])
	return "\n".join(rows)


func _evidence_style() -> String:
	var rules := RulesEngine.load_path(PATH)
	var case_data := _case()
	var state := rules.fresh_state()
	(state.get("opened_evidence") as Array).append("ev_cloakbook")
	var turn := rules.apply(state, "malone", {"show": ["ev_cloakbook"]})
	var phase := Tension.opening(rules, case_data, turn.get("state"), "malone", {"show": ["ev_cloakbook"]}, turn)
	var done := Tension.mark_phase(case_data, turn.get("state"), "malone", {"marks_ok": false}, "Книга.", phase, {}, [])
	var quiet_phase := Tension.code_phase(turn.get("state"), "malone", 0, 0)
	var quiet := Tension.mark_phase(case_data, turn.get("state"), "malone", _mark("question", 0), "И что?", quiet_phase, {}, [])
	return "## сразу улики\nкнига: %d (%s)\nпосле: %d (%s)" % [int(done.get("tension_after", 0)), str(done.get("step_after", "")), int(quiet.get("tension_after", 0)), str(quiet.get("step_after", ""))]


func _blow(state: Dictionary, tactic: String, impact: int) -> Dictionary:
	return Tension.mark_phase({}, state, "x", _mark(tactic, impact), "вопрос", Tension.code_phase(state, "x", 0, 0), {}, [])


func _mark(tactic: String, impact: int) -> Dictionary:
	return {"tactic": tactic, "impact": impact, "marks_ok": true, "reply": "а", "emotion": "neutral"}


func _fresh(tension: int, shield: int) -> Dictionary:
	return {"characters": {"x": {"tension": tension, "composure": shield, "recent_tags": [], "emotion": "neutral", "shown_step": "relaxed", "removed_layers": []}}}


func _card(state: Dictionary) -> Dictionary:
	return _card_of(state, "x")


func _card_of(state: Dictionary, character_id: String) -> Dictionary:
	return (state.get("characters") as Dictionary).get(character_id)


func _tension(state: Dictionary) -> int:
	return int(_card(state).get("tension", 0))


func _shield(state: Dictionary) -> int:
	return int(_card(state).get("composure", 0))


func _actor(tactic: String, impact: int, reply: String) -> Dictionary:
	return {
		"ok": true,
		"json": {"tactic": tactic, "impact": impact, "emotion": "angry", "reply": reply, "remark": "", "voiced": [], "gives_evidence": []},
		"raw_text": reply,
		"error": "",
	}


func _case() -> Dictionary:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(PATH))
	return parsed if parsed is Dictionary else {}
