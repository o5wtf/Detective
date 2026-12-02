extends TestCase
## Оценка заготовленного разговора и набор вопросов. Живой прогон сюда не входит.


const QUESTIONS := "res://tests/dialogue_probe/questions.json"
const CASE_PATH := "res://cases/blue_siren.json"


func test_questions_cover_every_character() -> void:
	var pack := _pack()
	var rules := RulesEngine.load_path(CASE_PATH)
	var ids: Array = []
	for character_id in rules.fresh_state().get("characters", {}).keys():
		ids.append(str(character_id))
	assert_eq(ProbeReport.check_pack(pack, ids), "")
	var malone: Array = ProbeReport.questions_for(pack, "malone")
	assert_true(malone.size() >= 20 and malone.size() <= 30)
	var first := ""
	var again_at := -1
	for index in malone.size():
		var row: Dictionary = malone[index]
		if str(row.get("category", "")) != "memory":
			continue
		if first == "":
			first = str(row.get("text", ""))
		else:
			again_at = index
			break
	assert_true(again_at >= 6)
	assert_true(str((malone[again_at] as Dictionary).get("text", "")) != first)


func test_prepared_talk_is_scored_and_compared() -> void:
	var turns: Array = [
		{"question": "Дай мобильник.", "text": "Держи, это смартфон.", "remark": "протягивает трубку"},
		{"question": "Где ты был?", "text": "В баре, сыщик.", "remark": "трёт стойку"},
		{"question": "А потом?", "text": "В баре, сыщик.", "remark": "Трёт стойку."},
	]
	var verdict := {
		"score": 4,
		"issues": [{
			"question": "Дай мобильник.",
			"reply": "Держи, это смартфон.",
			"reason": "вышел из образа",
		}],
	}
	var character := ProbeReport.assess("Джо Мэлоун", turns, verdict)
	assert_eq(int(character.get("score", 0)), 4)
	var reasons := PackedStringArray()
	for issue in character.get("issues", []):
		reasons.append(str((issue as Dictionary).get("reason", "")))
	assert_true(reasons.has("вышел из образа"))
	assert_true(reasons.has("повтор ремарки"))
	assert_true(reasons.has("повтор реплики"))
	var quiet := ProbeReport.assess("Тихий", [], {})
	assert_eq(int(quiet.get("score", 0)), 10)
	var text := ProbeReport.document("gemini-3.5-flash-lite", 8, 0.0123, [character], {"Джо Мэлоун": 7})
	assert_true(text.contains("Джо Мэлоун — 4/10"))
	assert_true(text.contains("Вопрос: «Дай мобильник.»"))
	assert_true(text.contains("Почему: вышел из образа"))
	assert_true(text.contains("Ремарка: протягивает трубку"))
	assert_true(text.contains("Стоимость прогона: $0.012300"))
	assert_true(text.contains("Джо Мэлоун: было 7, стало 4"))
	assert_false(text.contains("GEMINI"))
	var parsed := ProbeReport.scores_from_markdown(text)
	assert_eq(int(parsed.get("Джо Мэлоун", 0)), 4)
	var first := ProbeReport.document("gemini-3.5-flash-lite", 1, 0.0, [character], {})
	assert_true(first.contains("Прошлого отчёта нет"))
	var partial := ProbeReport.document("gemini-3.5-flash-lite", 2, 0.0, [], {}, "Запрос оборвался на вопросе 3.")
	assert_true(partial.contains("Запрос оборвался на вопросе 3."))


func test_rate_wait_grows_and_honors_retry_after() -> void:
	assert_eq(ProbeReport.rate_wait(0, 0.0), 2.0)
	assert_eq(ProbeReport.rate_wait(1, 0.0), 4.0)
	assert_eq(ProbeReport.rate_wait(2, 0.0), 8.0)
	assert_eq(ProbeReport.rate_wait(5, 0.0), 60.0)
	assert_eq(ProbeReport.rate_wait(0, 12.0), 12.0)
	assert_eq(ProbeReport.rate_wait(4, 90.0), 60.0)
	var one := ProbeReport.parse_args(PackedStringArray(["--character", "pratt", "--pause", "2.5"]))
	assert_eq(str(one.get("character", "")), "pratt")
	assert_eq(float(one.get("pause", 0.0)), 2.5)
	var short := ProbeReport.parse_args(PackedStringArray(["--character=agnes"]))
	assert_eq(str(short.get("character", "")), "agnes")
	assert_eq(float(short.get("pause", 0.0)), 1.0)
	assert_true(ProbeReport.wants_help(PackedStringArray(["--help"])))
	assert_true(ProbeReport.usage().contains("--character"))
	var nested := {"score": 3, "issues": [{"question": "Где?", "reply": "На Кленовой улице.", "reason": {"why": "выдумал улицу"}}]}
	var read := ProbeReport.read_verdict({"ok": true, "json": nested, "raw_text": ""})
	assert_eq(str((read.get("issues") as Array)[0].get("reason")), "выдумал улицу")
	var places := ProbeReport.invented_details("Он жил на Кленовой улице.", FileAccess.get_file_as_string(CASE_PATH))
	assert_true(places.has("Кленовой улице"))
	var rules := RulesEngine.load_path(CASE_PATH)
	var gaps := ProbeReport.notebook_gaps(rules, "Мэлоун видел это в 23:35", "Пратт шёл в 23:35")
	assert_false(gaps.is_empty())


func _pack() -> Dictionary:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(QUESTIONS))
	return parsed if parsed is Dictionary else {}
