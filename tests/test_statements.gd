extends TestCase
## Показание — одна фраза и необязательное время. Проверка подменена, сети нет.

const PATH := "res://cases/blue_siren.json"
const ASIDE := ["m_a_phone", "m_p_guard", "p_p_hall", "v_a_after", "v_p_hall1", "v_p_hall2"]


func test_blue_siren_loads_and_counts_statements() -> void:
	var rules := RulesEngine.load_path(PATH)
	assert_true(rules.ok, "дело не открылось")
	var catalog: Dictionary = rules.statement_catalog()
	assert_eq(catalog.get("total"), 82)
	assert_eq(catalog.get("truth"), 65)
	assert_eq(catalog.get("lies"), 17)
	assert_eq(catalog.get("notebook"), 76)
	assert_eq(catalog.get("aside"), ASIDE)
	assert_eq(rules.statement_time_kind("m_e_pillow"), "none")
	assert_eq(rules.statement_time_kind("m_f_no_shout"), "none")
	assert_eq(rules.statement_time_kind("a_f_sand"), "none")
	assert_eq(rules.statement_time_kind("a_e_pratt_up"), "moment")
	assert_eq(rules.statement_time_kind("m_p_bar"), "interval")
	assert_eq(rules.statement_time_kind("vivian_l_dressing"), "interval")
	assert_true(rules.notebook_card("v_p_upstairs"))
	assert_false(rules.notebook_card("m_a_phone"))
	assert_eq(RulesCheck.play_through(), "")


func test_lock_opens_without_a_named_hour() -> void:
	var rules := RulesEngine.load_path(PATH)
	var recorded := rules.record_statement(rules.fresh_state(), "agnes", "a_e_pratt_up", "около полуночи Пратт шёл по лестнице наверх", "Пратт шёл по лестнице")
	assert_true(recorded.get("added"), str(recorded.get("reason")))
	var entry: Dictionary = ((recorded.get("state") as Dictionary).get("notebook") as Dictionary).get("a_e_pratt_up")
	assert_false(entry.get("said_from"))
	assert_true(str(entry.get("text")).contains("шёл по лестнице наверх"))
	var turn := rules.apply(recorded.get("state"), "pratt", {"retell": ["a_e_pratt_up"]})
	assert_true((turn.get("removed") as Array).has("pratt_l_office"))
	var later := rules.record_statement(recorded.get("state"), "agnes", "a_e_pratt_up", "В 23:35 видела, как Пратт шёл по лестнице наверх", "шёл по лестнице наверх")
	assert_false(later.get("added"))
	var timed: Dictionary = ((later.get("state") as Dictionary).get("notebook") as Dictionary).get("a_e_pratt_up")
	assert_true(timed.get("said_from"))


func test_imprecise_time_stays_in_the_phrase() -> void:
	var rules := RulesEngine.load_path(PATH)
	var reply := "В половине двенадцатого слышал, как Пратт визжал на хозяина наверху, а потом сбежал"
	var recorded := rules.record_statement(rules.fresh_state(), "malone", "malone_l_slander", reply, "Пратт визжал на хозяина")
	assert_true(recorded.get("added"), str(recorded.get("reason")))
	var entry: Dictionary = ((recorded.get("state") as Dictionary).get("notebook") as Dictionary).get("malone_l_slander")
	assert_false(entry.get("said_from"))
	assert_false(entry.has("from_at"))
	assert_true(str(entry.get("text")).contains("половине двенадцатого"))
	assert_eq(SpokenTime.named_clocks(reply), [11 * 60 + 30])
	assert_eq(SpokenTime.named_clocks("около полуночи и ближе к часу"), [0])
	assert_eq(SpokenTime.read_spoken("полвторого").get("clock"), "01:30")
	assert_eq(SpokenTime.read_spoken("около трёх").get("clock"), "03:00")


func test_twelve_hour_clock_lands_inside_the_case_window() -> void:
	var rules := RulesEngine.load_path(PATH)
	assert_eq(SpokenTime.place(11 * 60 + 20, 23 * 60 + 20, 21 * 60, 1440 + 90), 23 * 60 + 20)
	var reply := "Мэлоун-то? Он в одиннадцать двадцать брал свой плащ, номерок первый, и вышел чёрным ходом"
	var recorded := rules.record_statement(rules.fresh_state(), "agnes", "a_e_mal_coat", reply, "брал свой плащ, номерок первый")
	assert_true(recorded.get("added"), str(recorded.get("reason")))
	var entry: Dictionary = ((recorded.get("state") as Dictionary).get("notebook") as Dictionary).get("a_e_mal_coat")
	assert_true(entry.get("said_from"))
	assert_eq(int(entry.get("from_at", -1)), 23 * 60 + 20)
	assert_false(str(entry.get("text")).contains("11:20"), str(entry.get("text")))
	var rows: Array = rules.notebook(recorded.get("state"))
	assert_eq(rows.size(), 1)
	assert_eq(str((rows[0] as Dictionary).get("text")), "23:20 — Мэлоун взял свой плащ, номерок первый, и вышел чёрным ходом.")


func test_morning_clock_stays_in_a_morning_window() -> void:
	var morning := 9 * 60 + 15
	assert_eq(SpokenTime.place(morning, morning, 6 * 60, 12 * 60), morning)
	assert_eq(SpokenTime.place(morning, 9 * 60, 6 * 60, 12 * 60), morning)
	assert_eq(SpokenTime.place(morning, morning, 0, 1440), morning)
	assert_eq(SpokenTime.place(23 * 60 + 20, 23 * 60 + 20, 21 * 60, 1440 + 90), 23 * 60 + 20)


func test_interval_counts_each_end_and_a_conflict_waits() -> void:
	var rules := RulesEngine.load_path(PATH)
	var start_only := "С 21:00 стоял за стойкой бара и наливал гостям"
	var first := rules.record_statement(rules.fresh_state(), "malone", "m_p_bar", start_only, "стоял за стойкой бара")
	assert_true(first.get("added"), str(first.get("reason")))
	var early: Dictionary = ((first.get("state") as Dictionary).get("notebook") as Dictionary).get("m_p_bar")
	assert_true(early.get("said_from"))
	assert_false(early.get("said_to"))
	assert_true(StatementCheck.candidates(rules, first.get("state"), "malone", ["m_p_bar"]).size() > 0)
	var both_words := "С 21:00 до 23:20 стоял за стойкой бара и наливал гостям"
	var second := rules.record_statement(first.get("state"), "malone", "m_p_bar", both_words, "стоял за стойкой бара")
	var done: Dictionary = ((second.get("state") as Dictionary).get("notebook") as Dictionary).get("m_p_bar")
	assert_true(done.get("said_from") and done.get("said_to"))
	var state := rules.fresh_state()
	state["heard_statements"] = ["pratt_l_office", "a_e_pratt_up"]
	state["notebook"] = {
		"pratt_l_office": {"text": "наверх не поднимался", "said_from": true, "said_to": true, "from_at": 23 * 60 + 35, "to_at": 1440 + 40},
		"a_e_pratt_up": {"text": "шёл наверх", "said_from": false, "said_to": false},
	}
	var waiting := rules.assemble(state, "pratt_l_office", "a_e_pratt_up")
	assert_eq(str(waiting.get("status")), "none")
	((state.get("notebook") as Dictionary).get("a_e_pratt_up") as Dictionary)["said_from"] = true
	((state.get("notebook") as Dictionary).get("a_e_pratt_up") as Dictionary)["from_at"] = 23 * 60 + 35
	var built := rules.assemble(state, "pratt_l_office", "a_e_pratt_up")
	assert_eq(str(built.get("status")), "assembled")


func test_pillow_is_a_fact_without_time() -> void:
	var rules := RulesEngine.load_path(PATH)
	var reply := "Когда я вошёл, на полу лежала подушка с дыркой"
	var recorded := rules.record_statement(rules.fresh_state(), "malone", "m_e_pillow", reply, "лежала подушка с дыркой")
	assert_true(recorded.get("added"), str(recorded.get("reason")))
	var rows: Array = rules.notebook(recorded.get("state"))
	assert_eq(rows.size(), 1)
	assert_eq(str((rows[0] as Dictionary).get("text")), "Когда я вошёл, на полу лежала подушка с дыркой.")


func test_checker_wants_spoken_and_a_quote() -> void:
	var rules := RulesEngine.load_path(PATH)
	var schema: Dictionary = StatementCheck.request(rules, {}, rules.fresh_state(), "agnes", "", "", "Что было?", "gemini-3.5-flash-lite").get("schema", {})
	var item: Dictionary = ((schema.get("properties") as Dictionary).get("statements") as Dictionary).get("items")
	var required: Array = item.get("required", [])
	assert_false(required.has("spoken"))
	assert_true(required.has("quote"))
	assert_false(required.has("core"))
	assert_false(required.has("fuzzy"))
	var reply := "В 23:35 видела, как Пратт шёл по лестнице наверх"
	var applied := StatementCheck.apply(rules, rules.fresh_state(), "agnes", reply, {
		"statements": [{"id": "a_e_pratt_up", "spoken": true, "quote": "Пратт шёл по лестнице"}],
		"handover": [],
		"consent": [],
		"confessed": [],
	})
	assert_eq(applied.get("added"), ["a_e_pratt_up"])
	var silent := StatementCheck.apply(rules, rules.fresh_state(), "agnes", reply, {
		"statements": [{"id": "a_e_pratt_up", "spoken": false, "quote": "Пратт шёл по лестнице"}],
		"handover": [],
		"consent": [],
		"confessed": [],
	})
	assert_eq(silent.get("added"), [])


func test_editor_edits_the_phrase_and_the_time() -> void:
	var data := _case()
	assert_eq(PartEditor.set_phrase(data, "a_e_pratt_up", "Пратт шёл по лестнице наверх"), "")
	assert_eq(PartEditor.set_time(data, "a_e_pratt_up", "23:40", ""), "")
	assert_eq(str(_find_id(data, "a_e_pratt_up").get("time")), "23:40")
	assert_eq(PartEditor.set_phrase(data, "m_e_pillow", ""), "пустая фраза")
	assert_eq(PartEditor.set_time(data, "m_e_pillow", "", ""), "")
	assert_false(_find_id(data, "m_e_pillow").has("time"))
	assert_eq(PartEditor.set_reveal_note(data, "нет", "правда"), "нет такого слоя")
	assert_eq(PartEditor.set_reveal_note(data, "malone_l_bar", "  "), "пустая пометка")
	assert_eq(PartEditor.set_reveal_note(data, "malone_l_bar", "Мэлоун уходил из бара"), "")
	var saved := PartEditor.save_draft("probe_phrase", data)
	assert_true(saved != "")
	assert_true(FileAccess.file_exists(saved))
	_find_id(data, "a_e_pratt_up")["parts"] = [{"id": "time", "name": "время", "type": "time", "value": "23:35"}]
	var broken := CaseLoader.load_data(data, "blue_siren")
	assert_false(broken.get("ok"))
	assert_true(JSON.stringify(broken.get("errors")).contains("больше нет частей"))


func test_unspoken_lie_is_revealed_without_a_confession() -> void:
	var rules := RulesEngine.load_path(PATH)
	var state := rules.fresh_state()
	(state.get("opened_evidence") as Array).append("ev_cloakbook")
	var turn := rules.apply(state, "malone", {"show": ["ev_cloakbook"]})
	var feed := _feed(turn)
	assert_true(feed.contains("Улика раскрыла: Мэлоун уходил из бара"))
	assert_false(feed.contains("признал"))


func test_case_time_is_a_ready_phrase() -> void:
	assert_eq(SpokenTime.phrase_for(1480), "сорок минут первого")
	assert_eq(SpokenTime.read_spoken("без десяти час ночи").get("clock"), "00:50")
	assert_eq(SpokenTime.read_spoken("четверть второго").get("clock"), "01:15")
	assert_eq(SpokenTime.read_spoken("сорок минут первого").get("clock"), "00:40")
	assert_eq(SpokenTime.read_spoken("тридцать пять минут двенадцатого").get("clock"), "23:35")
	assert_eq(SpokenTime.read_spoken("с девяти до 23:30").get("from"), "21:00")
	assert_eq(SpokenTime.read_spoken("с девяти до 23:30").get("to"), "23:30")
	assert_eq(SpokenTime.read_spoken("полвторого").get("clock"), "01:30")
	assert_eq(SpokenTime.read_spoken("половина второго").get("clock"), "01:30")
	var rules := RulesEngine.load_path(PATH)
	var prompt := ActorPrompt.build(_case(), rules, rules.fresh_state(), "malone", "Который был час?", [], [])
	var system := str(prompt.get("system", ""))
	assert_true(system.contains("время словами:"))
	assert_true(system.contains("Не говори «без десяти»"))
	assert_false(system.contains("части:"))


func test_minute_words_agree_for_each_minute_of_the_hour() -> void:
	assert_eq(MINUTE_WORDS.size(), 59)
	for minute in range(1, 60):
		var words := str(MINUTE_WORDS[minute - 1])
		assert_eq(SpokenTime.hour_minutes_phrase(minute, "первого"), "%s первого" % words)
		assert_eq(SpokenTime.read_spoken("%s первого" % words).get("clock"), "%02d:%02d" % [0, minute])


func test_said_hour_prefixes_the_notebook_and_an_unsaid_hour_does_not() -> void:
	var rules := RulesEngine.load_path(PATH)
	var line := "Слышь, я уже говорил, около двенадцати сорока ночи выломал эту чертову дверь и нашел шефа в кресле."
	var recorded := rules.record_statement(rules.fresh_state(), "malone", "m_e_break", line, "выломал эту чертову дверь")
	assert_true(recorded.get("added"), str(recorded.get("reason")))
	var entry: Dictionary = ((recorded.get("state") as Dictionary).get("notebook") as Dictionary).get("m_e_break")
	assert_true(entry.get("said_from"))
	assert_eq(posmod(int(entry.get("from_at", -1)), 1440), 40)
	var rows: Array = rules.notebook(recorded.get("state"))
	assert_eq(str((rows[0] as Dictionary).get("text")), "00:40 — Выбил дверь кабинета и нашёл Вэйла мёртвым в кресле: на груди кровь.")
	var quiet := rules.record_statement(rules.fresh_state(), "malone", "m_e_break", "Я выломал эту чертову дверь и нашёл шефа.", "выломал эту чертову дверь")
	var plain: Dictionary = ((quiet.get("state") as Dictionary).get("notebook") as Dictionary).get("m_e_break")
	assert_false(plain.get("said_from"))
	assert_eq(str(plain.get("text")), "Выбил дверь кабинета и нашёл Вэйла мёртвым в кресле: на груди кровь.")
	assert_false(str(plain.get("text")).contains("00:40"))
	var board := TimeBoard.build(rules, quiet.get("state"))
	var untimed: Array = board.get("untimed", [])
	assert_true(untimed.size() > 0)
	assert_eq(SpokenTime.read_spoken("в двенадцать сорок").get("clock"), "00:40")
	assert_eq(SpokenTime.read_spoken("около двенадцати сорока ночи").get("clock"), "00:40")
	assert_eq(SpokenTime.read_spoken("без двадцати час").get("clock"), "00:40")
	assert_eq(SpokenTime.read_spoken("в половине первого").get("clock"), "00:30")
	assert_eq(SpokenTime.read_spoken("час ночи").get("clock"), "01:00")
	assert_eq(SpokenTime.read_spoken("пять минут первого").get("clock"), "00:05")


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


func _feed(turn: Dictionary) -> String:
	var lines: PackedStringArray = []
	for row in turn.get("feed", []):
		if row is Dictionary:
			lines.append(str((row as Dictionary).get("text", "")))
	return " ".join(lines)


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
