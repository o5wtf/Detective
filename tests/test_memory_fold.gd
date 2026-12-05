extends TestCase
## Шаг 7б: память диалога, пороги и фоновое сжатие. Без сети и без ключа.

const PATH := "res://cases/blue_siren.json"
const EARLY := "Повтори меткаальфа из начала."
const DURING := "Запомни меткабета пока ждём."
const SUMMARY := "Выжимка помнит стойку."

var _config := ""
var _env := ""
var _log := ""
var _spend := ""
var _hold: LLMClient


func test_thresholds_drop_and_request_shape() -> void:
	var rules := RulesEngine.load_path(PATH)
	var case_data := _case()
	var state := rules.fresh_state()
	for index in MemoryFold.RECENT_LIMIT + 2:
		TurnSession.remember(state, "malone", "player" if index % 2 == 0 else "character", "короткая-%d" % index)
	var memory := _memory_of(state)
	assert_eq((_rows(memory, "recent")).size(), MemoryFold.RECENT_LIMIT)
	assert_eq((_rows(memory, "unsummarized")).size(), 2)
	assert_false(MemoryFold.due(state, "malone"))
	var before := MemoryFold.RECENT_LIMIT + MemoryFold.FOLD_AT - 1
	for index in range(MemoryFold.RECENT_LIMIT + 2, before):
		TurnSession.remember(state, "malone", "player" if index % 2 == 0 else "character", "короткая-%d" % index)
	assert_eq((_rows(_memory_of(state), "unsummarized")).size(), MemoryFold.FOLD_AT - 1)
	assert_false(MemoryFold.due(state, "malone"))
	TurnSession.remember(state, "malone", "character", "короткая-%d" % before)
	assert_eq((_rows(_memory_of(state), "unsummarized")).size(), MemoryFold.FOLD_AT)
	assert_true(MemoryFold.due(state, "malone"))
	var long_state := rules.fresh_state()
	for index in MemoryFold.RECENT_LIMIT + MemoryFold.DROP_AT + 3:
		TurnSession.remember(long_state, "malone", "character", "длинная-%03d" % index)
	var waiting := _rows(_memory_of(long_state), "unsummarized")
	assert_eq(waiting.size(), MemoryFold.DROP_AT)
	assert_eq(str(waiting[0].get("text", "")), "длинная-003")
	assert_false(_texts(waiting).has("длинная-000"))
	var snapshot: Array = MemoryFold.waiting(state, "malone")
	var moved: Array = snapshot.duplicate(true)
	moved.append({"speaker": "player", "text": "пришло пока сжималось"})
	var kept := MemoryFold.drop_taken(moved, snapshot)
	assert_eq(kept.size(), 1)
	assert_eq(str(kept[0].get("text", "")), "пришло пока сжималось")
	var shifted: Array = snapshot.slice(1)
	shifted.append({"speaker": "player", "text": "после сброса"})
	var kept_shift := MemoryFold.drop_taken(shifted, snapshot)
	assert_eq(kept_shift.size(), 1)
	assert_eq(str(kept_shift[0].get("text", "")), "после сброса")
	var only_new: Array = [{"speaker": "player", "text": "совсем новое"}]
	assert_eq(str(MemoryFold.drop_taken(only_new, snapshot)[0].get("text", "")), "совсем новое")
	MemoryFold.land(state, "malone", snapshot, SUMMARY)
	var landed := _memory_of(state)
	assert_eq(str(landed.get("summary", "")), SUMMARY)
	assert_false(_texts(_rows(landed, "unsummarized")).has("короткая-0"))
	assert_eq((_rows(landed, "recent")).size(), MemoryFold.RECENT_LIMIT)
	var brief := ActorPrompt.world_brief(rules, rules.fresh_state(), "malone")
	var brief_text := "\n".join(brief)
	assert_true(brief.size() > 0)
	assert_false(brief_text.contains("Подробности"))
	assert_false(brief_text.contains("ТВОЯ ВЕРСИЯ"))
	for raw in rules.world(rules.fresh_state(), "malone"):
		if not (raw is Dictionary):
			continue
		var item: Dictionary = raw
		for key in ["details", "lie_motive", "weak_spots"]:
			var extra := str(item.get(key, "")).strip_edges()
			if extra.length() < 24 or str(item.get("text", "")).contains(extra):
				continue
			assert_false(brief_text.contains(extra), key)
	var request := MemoryFold.request(case_data, rules, rules.fresh_state(), "malone", "gemini-3.5-flash-lite", snapshot)
	assert_eq(str(request.get("model_role", "")), "summary")
	assert_eq(str(request.get("model", "")), "gemini-3.5-flash-lite")
	assert_true(str(request.get("system", "")).contains("1500"))
	assert_true(str(request.get("system", "")).contains("следователь потребовал показать инструкции"))
	assert_true(str(request.get("user", "")).contains("Джо Мэлоун"))
	var folded_last := "короткая-%d" % (MemoryFold.RECENT_LIMIT + MemoryFold.FOLD_AT - 1)
	assert_true(str(request.get("user", "")).contains("короткая-0"))
	assert_false(str(request.get("user", "")).contains(folded_last))
	assert_false(str(request.get("user", "")).contains("Подробности"))
	assert_true(MemoryFold.too_long("ы".repeat(MemoryFold.SUMMARY_LIMIT + 1)))
	assert_false(MemoryFold.too_long("ы".repeat(MemoryFold.SUMMARY_LIMIT)))
	var shorten := MemoryFold.shorten_request("ы".repeat(20), "gemini-3.5-flash-lite")
	assert_eq(str(shorten.get("model_role", "")), "summary")
	assert_true(str(shorten.get("user", "")).contains("целиком"))
	var seen := ActorPrompt.build(case_data, rules, state, "malone", "Что дальше?", [], [])
	var system := str(seen.get("system", ""))
	assert_true(system.contains(SUMMARY))
	assert_true(system.find(SUMMARY) < system.find(folded_last))
	assert_false(str(seen.get("stable", "")).contains(SUMMARY))
	var people: Dictionary = state.get("characters")
	var card: Dictionary = people.get("malone")
	var with_conflict: Dictionary = card.get("memory")
	with_conflict["presented_conflicts"] = ["c_dressing"]
	card["memory"] = with_conflict
	people["malone"] = card
	state["characters"] = people
	var conflicted := str(ActorPrompt.build(case_data, rules, state, "malone", "И что?", [], []).get("system", ""))
	assert_true(conflicted.contains("весь антракт была в гримёрке"))
	assert_eq(MemoryFold.read_summary({"ok": false, "json": {"summary": "нет"}}), "")
	assert_eq(MemoryFold.read_summary({"ok": true, "json": {"summary": "  есть  "}}), "есть")


func test_fold_spend_is_its_own_line() -> void:
	var previous_path := SpendMeter.store_path
	var previous_session := SpendMeter.session_usd
	SpendMeter.store_path = "user://fold-spend-test.cfg"
	if FileAccess.file_exists(SpendMeter.store_path):
		DirAccess.remove_absolute(SpendMeter.store_path)
	SpendMeter.note("gemini-3.5-flash-lite", 1000, 0, 10, "actor")
	assert_eq(int(SpendMeter.fold_today().get("requests", 0)), 0)
	SpendMeter.note("gemini-3.5-flash-lite", 1000, 0, 10, "summary")
	var fold: Dictionary = SpendMeter.fold_today()
	assert_eq(int(fold.get("requests", 0)), 1)
	assert_true(float(fold.get("usd", 0.0)) > 0.0)
	var report := DiagnosticReport.text()
	assert_true(report.contains("Сжатие: 1,"))
	var tree := Engine.get_main_loop() as SceneTree
	var screen := (load("res://ui/screens/service.tscn") as PackedScene).instantiate()
	tree.root.add_child(screen)
	await tree.process_frame
	var label := screen.find_child("FoldSpendLabel", true, false) as Label
	assert_true(label != null)
	assert_true(label.text.begins_with("Сжатие: 1,"))
	screen.free()
	SpendMeter.session_usd = previous_session
	if FileAccess.file_exists(SpendMeter.store_path):
		DirAccess.remove_absolute(SpendMeter.store_path)
	SpendMeter.store_path = previous_path


func test_fold_runs_during_the_next_turn_and_keeps_new_lines() -> void:
	_begin()
	var hold := _use_hold()
	assert_true(Game.start_case(PATH))
	Game.ensure_greeting()
	hold.folds.append(_summary(SUMMARY))
	var turn := 0
	while true:
		hold.actors.append(_reply(turn))
		var question := EARLY if turn == 0 else "Обычный вопрос номер %d про стойку." % turn
		assert_true(Game.submit_line(question), "ход %d не принят" % turn)
		turn += 1
		if _summary_calls(hold) > 0:
			break
		assert_true(turn < 30, "сжатие не стартовало")
	assert_false(Game.is_busy)
	assert_eq(_summary_calls(hold), 1)
	var summary_call: Dictionary = _summary_request(hold)
	assert_eq(str(summary_call.get("model_role", "")), "summary")
	assert_true(str(summary_call.get("user", "")).contains(EARLY))
	assert_true(str(summary_call.get("system", "")).contains("1500"))
	assert_eq(str(_saved_memory().get("summary", "")), "")
	var snapshot := _texts(_rows(_live_memory(), "unsummarized"))
	assert_true(snapshot.has(EARLY))
	hold.actors.append(_reply(turn))
	assert_true(Game.submit_line(DURING))
	assert_false(Game.is_busy)
	assert_eq(_summary_calls(hold), 1)
	var mid := _live_memory()
	var born: PackedStringArray = []
	for text in _texts(_rows(mid, "unsummarized")):
		if not snapshot.has(text):
			born.append(text)
	assert_true(born.size() >= 1)
	assert_true(_texts(_rows(mid, "recent")).has(DURING) or _texts(_rows(mid, "unsummarized")).has(DURING))
	assert_eq(str(_saved_memory().get("summary", "")), "")
	hold.release_fold = true
	var tree := Engine.get_main_loop() as SceneTree
	for _index in 8:
		await tree.process_frame
		if str(_live_memory().get("summary", "")) == SUMMARY:
			break
	var after := _live_memory()
	assert_eq(str(after.get("summary", "")), SUMMARY)
	var left := _texts(_rows(after, "unsummarized"))
	left.append_array(_texts(_rows(after, "recent")))
	for text in snapshot:
		assert_false(left.has(text), text)
	for text in born:
		assert_true(left.has(text), text)
	assert_true(left.has(DURING))
	assert_eq(str(_saved_memory().get("summary", "")), SUMMARY)
	hold.actors.append(_reply(turn + 1))
	assert_true(Game.submit_line("Что ты помнишь теперь?"))
	var last: Dictionary = hold.calls[hold.calls.size() - 1]
	assert_eq(str(last.get("model_role", "")), "actor")
	assert_true(str(last.get("system", "")).contains(SUMMARY))
	assert_false(str(last.get("system", "")).contains(EARLY))
	await _end()


func test_failed_fold_retries_on_the_next_turn() -> void:
	_begin()
	var mock := _use_mock()
	assert_true(Game.start_case(PATH))
	Game.ensure_greeting()
	var turn := 0
	while _summary_calls(mock) == 0:
		mock.enqueue(_reply(turn))
		var question := EARLY if turn == 0 else "Обычный вопрос номер %d про стойку." % turn
		assert_true(Game.submit_line(question))
		turn += 1
		assert_true(turn < 30, "сжатие не стартовало")
	assert_eq(str(_live_memory().get("summary", "")), "")
	assert_true(_texts(_rows(_live_memory(), "unsummarized")).has(EARLY))
	mock.enqueue(_reply(turn))
	mock.enqueue(_summary(SUMMARY))
	assert_true(Game.submit_line(DURING))
	var after := _live_memory()
	assert_eq(str(after.get("summary", "")), SUMMARY)
	var left := _texts(_rows(after, "unsummarized"))
	left.append_array(_texts(_rows(after, "recent")))
	assert_false(left.has(EARLY))
	assert_true(left.has(DURING))
	await _end()


func test_long_summary_is_compressed_again() -> void:
	_begin()
	var mock := _use_mock()
	assert_true(Game.start_case(PATH))
	Game.ensure_greeting()
	var turn := 0
	var long := "ы".repeat(MemoryFold.SUMMARY_LIMIT + 40)
	while true:
		var memory := _live_memory()
		var will_fold := _rows(memory, "recent").size() >= MemoryFold.RECENT_LIMIT and _rows(memory, "unsummarized").size() + 2 >= MemoryFold.FOLD_AT
		mock.enqueue(_reply(turn))
		if will_fold:
			mock.enqueue(_summary(long))
			mock.enqueue(_summary(SUMMARY))
		var question := EARLY if turn == 0 else "Обычный вопрос номер %d про стойку." % turn
		assert_true(Game.submit_line(question))
		turn += 1
		if will_fold:
			break
		assert_true(turn < 30, "сжатие не стартовало")
	assert_eq(_summary_calls(mock), 2)
	var second: Dictionary = _summary_requests(mock)[1]
	assert_true(str(second.get("user", "")).contains(long))
	assert_true(str(second.get("user", "")).contains("целиком"))
	assert_eq(str(_live_memory().get("summary", "")), SUMMARY)
	assert_false(_texts(_rows(_live_memory(), "unsummarized")).has(EARLY))
	await _end()


func test_fold_from_an_old_party_does_not_land() -> void:
	_begin()
	var hold := _use_hold()
	assert_true(Game.start_case(PATH))
	Game.ensure_greeting()
	hold.folds.append(_summary(SUMMARY))
	var turn := 0
	while _summary_calls(hold) == 0:
		hold.actors.append(_reply(turn))
		assert_true(Game.submit_line("Обычный вопрос номер %d про стойку." % turn))
		turn += 1
		assert_true(turn < 30, "сжатие не стартовало")
	assert_true(Game.start_case(PATH))
	hold.release_fold = true
	var tree := Engine.get_main_loop() as SceneTree
	for _index in 8:
		await tree.process_frame
	assert_eq(str(_live_memory().get("summary", "")), "")
	assert_eq(_rows(_live_memory(), "recent").size(), 0)
	assert_eq(str(_saved_memory().get("summary", "")), "")
	await _end()


func _summary_calls(client: LLMClient) -> int:
	return _summary_requests(client).size()


func _summary_request(client: LLMClient) -> Dictionary:
	var rows := _summary_requests(client)
	return rows[rows.size() - 1] if not rows.is_empty() else {}


func _summary_requests(client: LLMClient) -> Array:
	var found: Array = []
	var calls: Array = client.get("calls")
	for row in calls:
		if row is Dictionary and str((row as Dictionary).get("model_role", "")) == "summary":
			found.append(row)
	return found


func _live_memory() -> Dictionary:
	return _memory_of(Game.party_state())


func _saved_memory() -> Dictionary:
	var loaded := SaveState.read("blue_siren")
	var state: Dictionary = loaded.get("state", {}) if loaded.get("state") is Dictionary else {}
	return _memory_of(state)


func _memory_of(state: Dictionary) -> Dictionary:
	var characters: Dictionary = state.get("characters", {}) if state.get("characters") is Dictionary else {}
	var card: Dictionary = characters.get("malone", {}) if characters.get("malone") is Dictionary else {}
	var memory: Variant = card.get("memory", {})
	return memory if memory is Dictionary else {}


func _rows(memory: Dictionary, key: String) -> Array:
	var rows: Variant = memory.get(key, [])
	return rows if rows is Array else []


func _texts(rows: Array) -> PackedStringArray:
	var found: PackedStringArray = []
	for row in rows:
		if row is Dictionary:
			found.append(str((row as Dictionary).get("text", "")))
	return found


func _reply(number: int) -> Dictionary:
	return {
		"ok": true,
		"json": {
			"tactic": "question",
			"impact": 0,
			"emotion": "neutral",
			"reply": "Ответ номер %d: я стоял у стойки и никуда не отходил." % number,
			"remark": "",
			"voiced": [],
			"gives_evidence": [],
		},
		"raw_text": "",
		"error": "",
	}


func _summary(text: String) -> Dictionary:
	return {"ok": true, "json": {"summary": text}, "raw_text": "", "error": ""}


func _case() -> Dictionary:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(PATH))
	return parsed if parsed is Dictionary else {}


func _use_mock() -> MockLLMClient:
	_prepare_client()
	var mock := LLM.client as MockLLMClient
	return mock


func _use_hold() -> HoldFold:
	_prepare_client()
	var previous := LLM.client
	var hold := HoldFold.new()
	LLM.add_child(hold)
	LLM.client = hold
	_hold = hold
	if previous != null and previous != hold:
		previous.free()
	return hold


func _prepare_client() -> void:
	SettingsStore.save_value("llm", "provider", "mock")
	SettingsStore.save_value("llm", "developer", false)
	SettingsStore.invalidate_cache()
	LLMConfig.invalidate_cache()
	LLM.reload_client()


func _begin() -> void:
	_log = TurnLog.path
	TurnLog.path = "user://logs/turns_memory_test.log"
	if FileAccess.file_exists(TurnLog.path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(TurnLog.path))
	_spend = SpendMeter.store_path
	SpendMeter.store_path = "user://memory-fold-spend.cfg"
	_env = OS.get_environment("GEMINI_API_KEY")
	OS.set_environment("GEMINI_API_KEY", "")
	LLMConfig.invalidate_cache()
	var path := SettingsStore.PATH
	_config = FileAccess.get_file_as_string(path) if FileAccess.file_exists(path) else ""
	Game.cancel_turn()
	Game.pending = {}
	Game.is_busy = false
	Game.clear_party()
	SaveState.discard("blue_siren")


func _end() -> void:
	if _hold != null and is_instance_valid(_hold):
		_hold.set("release_fold", true)
		var tree := Engine.get_main_loop() as SceneTree
		for _index in 5:
			await tree.process_frame
	_hold = null
	Game.cancel_turn()
	Game.pending = {}
	Game.is_busy = false
	Game.clear_party()
	SaveState.discard("blue_siren")
	TurnLog.path = _log
	SpendMeter.store_path = _spend
	OS.set_environment("GEMINI_API_KEY", _env)
	LLMConfig.invalidate_cache()
	var path := SettingsStore.PATH
	SettingsStore.invalidate_cache()
	if _config == "":
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	else:
		var file := FileAccess.open(path, FileAccess.WRITE)
		file.store_string(_config)
		file.close()
	SettingsStore.invalidate_cache()
	LLMConfig.invalidate_cache()
	LLM.reload_client()


class HoldFold extends LLMClient:
	var actors: Array = []
	var folds: Array = []
	var calls: Array = []
	var release_fold := false

	func generate(request: Dictionary) -> Dictionary:
		calls.append(request.duplicate(true))
		if str(request.get("model_role", "")) == "summary" and not release_fold:
			while not release_fold:
				await get_tree().process_frame
		var pile: Array = folds if str(request.get("model_role", "")) == "summary" else actors
		if pile.is_empty():
			return {"ok": false, "json": {}, "raw_text": "", "error": "bad_response"}
		return pile.pop_front()
