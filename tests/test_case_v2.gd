extends TestCase


func test_blue_siren_loads_and_matches_the_script() -> void:
	var loaded := CaseLoader.load_path("res://cases/blue_siren.json")
	assert_true(bool(loaded.get("ok")))
	assert_eq(loaded.get("errors"), [])
	var key := ProjectSettings.globalize_path("res://cases/blue_siren.json")
	var script := _run_script([key])
	assert_true(script["files"].has(key), script["text"])
	var file: Dictionary = script["files"][key]
	assert_eq(file.get("struct"), [])
	assert_eq(file.get("play"), 0)
	assert_false(bool(file.get("skip")))
	assert_eq(str(file.get("hash")), str(loaded.get("case_hash")))
	assert_eq(str(loaded.get("case_hash")).length(), 64)


func test_hash_ignores_defaults_and_the_first_day() -> void:
	var digest := CaseHash.of(CaseSamples.base())
	var marked := CaseSamples.base()
	_place(marked, "malone", "m_p_bar")["notebook_important"] = true
	assert_eq(CaseHash.of(marked), digest)
	var timed := CaseSamples.base()
	_place(timed, "malone", "m_p_bar")["from"] = "1 21:00"
	assert_eq(CaseHash.of(timed), digest)
	var titled := CaseSamples.base()
	titled["title"] = str(titled["title"]) + "!"
	assert_true(CaseHash.of(titled) != digest)


func test_statement_table_keeps_legends_and_notebook_flags() -> void:
	var loaded := CaseLoader.load_path("res://cases/blue_siren.json")
	var table: Dictionary = loaded.get("statements", {})
	var bar: Dictionary = table["m_p_bar"]
	assert_eq(bar.get("kind"), "place")
	assert_eq(bar.get("from_min"), 21 * 60)
	assert_eq(bar.get("to_min"), 23 * 60 + 20)
	var quarrel: Dictionary = table["malone_l_quarrel"]
	assert_eq(quarrel.get("kind"), "event")
	assert_eq(quarrel.get("source"), "legend")
	assert_eq(quarrel.get("from_min"), 21 * 60 + 40)
	assert_eq(quarrel.get("to_min"), 21 * 60 + 40)
	assert_false(table.has("pratt_l_ledger"))
	var tape: Dictionary = table["vivian_l_alive/v_e_tape"]
	assert_eq(tape.get("kind"), "event")
	assert_eq(tape.get("source"), "substitution")
	assert_true(str(tape.get("text")).contains("магнитофон"))
	assert_false(bool((table["m_a_phone"] as Dictionary).get("notebook")))


func test_versionless_file_is_skipped_by_both() -> void:
	var loaded := CaseLoader.load_data(CaseSamples.without_schema(), "blue_siren")
	assert_true(bool(loaded.get("skipped")))
	assert_eq(loaded.get("errors"), [])
	var path := _write_case(90, JSON.stringify(CaseSamples.without_schema()))
	var script := _run_script([path])
	var file: Dictionary = script["files"][path]
	assert_true(bool(file.get("skip")), script["text"])
	assert_eq(file.get("struct"), [])


func test_each_broken_case_is_one_error_and_matches_the_script() -> void:
	var samples: Array = CaseSamples.broken()
	var seen := {}
	var paths: PackedStringArray = []
	var expect := {}
	var index := 0
	for sample in samples:
		var code := str(sample.get("code"))
		assert_false(seen.has(code), code)
		seen[code] = true
		var loaded := CaseSamples.load_sample(sample)
		var lines: Array = []
		for err in loaded.get("errors", []):
			lines.append("%s\t%s\t%s" % [err.get("code"), err.get("where"), err.get("what")])
		assert_eq(lines.size(), 1, "%s -> %s" % [code, lines])
		if lines.size() == 1:
			assert_true(str(lines[0]).begins_with(code + "\t"), str(lines[0]))
		var text := str(sample.get("text")) if sample.has("text") else JSON.stringify(sample.get("data"))
		var path := _write_case(index, text)
		paths.append(path)
		expect[path] = lines
		index += 1
	var script := _run_script(paths)
	assert_eq(script.get("error"), "", str(script.get("text", "")))
	for path in expect.keys():
		assert_true(script["files"].has(path), path)
		var file: Dictionary = script["files"][path]
		assert_eq(file.get("struct"), expect[path], path.get_file())


func test_case_list_shows_both_builtin_cases() -> void:
	var root := (Engine.get_main_loop() as SceneTree).root
	var picker: Node = load("res://ui/screens/case_picker.tscn").instantiate()
	root.add_child(picker)
	await (Engine.get_main_loop() as SceneTree).process_frame
	var cards: Array = []
	_collect_named(picker, "Case_", cards)
	assert_eq(cards.size(), 2)
	var blue := picker.find_child("Case_blue_siren", true, false) as Control
	var radio := picker.find_child("Case_dead_air", true, false) as Control
	assert_eq((blue.find_child("StatusLabel", true, false) as Label).text, "не начато")
	assert_true((blue.find_child("CaseTitle", true, false) as Label).text.contains("Синей сирены"))
	assert_eq((radio.find_child("CaseTitle", true, false) as Label).text, "Мёртвый эфир")
	picker.call("_add_card", {
		"id": "broken_demo",
		"title": "Битое дело",
		"ok": false,
		"path": "",
		"errors": [{"code": "language", "where": "Дело", "what": "Язык «en» игра не поддерживает. Сейчас можно только «ru»."}],
	})
	var broken := picker.find_child("Case_broken_demo", true, false) as Button
	assert_true(broken != null)
	var hint := broken.find_child("StatusLabel", true, false) as Label
	assert_true(hint.text.contains("не открывается"))
	broken.pressed.emit()
	await (Engine.get_main_loop() as SceneTree).process_frame
	var window := picker.find_child("CaseIssues", true, false) as Control
	assert_true(window.visible)
	assert_eq((window.find_child("TitleLabel", true, false) as Label).text, "Дело не открывается")
	assert_true(_blob(window).contains("Где"))
	assert_true(_blob(window).contains("Что"))
	assert_true(_blob(window).contains("Закрыть"))
	assert_false(_blob(window).contains("редактор"))
	picker.free()


func test_briefing_opens_evidence_without_present() -> void:
	var root := (Engine.get_main_loop() as SceneTree).root
	var screen: Node = load("res://ui/screens/briefing.tscn").instantiate()
	root.add_child(screen)
	await (Engine.get_main_loop() as SceneTree).process_frame
	assert_true((screen.find_child("BriefingText", true, false) as Label).text.contains("Порт-Мерси"))
	for id in ["ev_scene", "ev_autopsy", "ev_program"]:
		assert_true(screen.find_child("Evidence_%s" % id, true, false) != null, id)
	assert_true(_blob(screen).contains("Джо Мэлоун — бармен и вышибала клуба"))
	assert_true(_blob(screen).contains("Вивиан Лэйн — певица клуба, вдова хозяина"))
	var start := screen.find_child("StartButton", true, false) as Button
	assert_true(start.visible)
	assert_eq(start.text, "Начать расследование")
	var config := "user://config.cfg"
	var before := FileAccess.get_file_as_string(config) if FileAccess.file_exists(config) else ""
	start.pressed.emit()
	var after := FileAccess.get_file_as_string(config) if FileAccess.file_exists(config) else ""
	assert_eq(after, before)
	assert_false(after.contains("last_case_id"))
	var evidence := screen.find_child("Evidence_ev_scene", true, false) as Button
	evidence.pressed.emit()
	await (Engine.get_main_loop() as SceneTree).process_frame
	var card := screen.find_child("EvidenceCard", true, false) as Control
	assert_true(card.visible)
	assert_true((card.find_child("CardText", true, false) as Label).text.contains("Кабинет на втором этаже"))
	assert_false(_blob(screen).contains("Предъявить"))
	assert_true(screen.consume_back())
	assert_false(card.visible)
	screen.free()


func test_service_checks_cases_and_broken_examples() -> void:
	var root := (Engine.get_main_loop() as SceneTree).root
	var screen: Node = load("res://ui/screens/service.tscn").instantiate()
	root.add_child(screen)
	await (Engine.get_main_loop() as SceneTree).process_frame
	(screen.find_child("CheckCasesButton", true, false) as Button).pressed.emit()
	var status := screen.find_child("CheckStatus", true, false) as Label
	assert_eq(status.text, "Все дела в порядке")
	(screen.find_child("CheckBrokenButton", true, false) as Button).pressed.emit()
	await (Engine.get_main_loop() as SceneTree).process_frame
	var window := screen.find_child("CaseIssues", true, false) as Control
	assert_true(window.visible)
	var blob := _blob(window)
	assert_true(blob.contains("Сломанные примеры"))
	assert_true(blob.contains("Язык «en»"))
	assert_true(blob.contains("Время вне окна дела"))
	assert_true(blob.contains("Начало отметки позже конца"))
	assert_true(blob.contains("без номера дня"))
	assert_true(blob.contains("Пометка о снятой лжи пустая"))
	assert_true(blob.contains("Короткие имена персонажей совпадают"))
	assert_true(blob.contains("Нет следователя"))
	assert_true(blob.contains("когда открыть"))
	assert_true(blob.contains("тихого срыва"))
	assert_false(blob.contains("редактор"))
	screen.free()


func _write_case(index: int, text: String) -> String:
	var folder := "user://case_check/%03d" % index
	DirAccess.make_dir_recursive_absolute(folder)
	var rel := "%s/blue_siren.json" % folder
	var handle := FileAccess.open(rel, FileAccess.WRITE)
	handle.store_string(text)
	handle.close()
	return ProjectSettings.globalize_path(rel)


func _run_script(paths: PackedStringArray) -> Dictionary:
	var args := PackedStringArray([ProjectSettings.globalize_path("res://tools/check_case_v2.py")])
	args.append_array(paths)
	var output: Array = []
	var code := OS.execute("python3", args, output, true)
	var text := ""
	for part in output:
		text += str(part)
		if not str(part).ends_with("\n"):
			text += "\n"
	return {"code": code, "text": text, "error": "", "files": _parse_script(text)}


func _parse_script(text: String) -> Dictionary:
	var files := {}
	var current := ""
	var mode := ""
	for raw in text.split("\n"):
		var line := raw.strip_edges()
		if line.begins_with("FILE "):
			current = line.substr(5).strip_edges()
			files[current] = {"struct": [], "skip": false, "play": -1, "hash": ""}
			mode = ""
		elif current == "":
			continue
		elif line == "SKIP":
			files[current]["skip"] = true
		elif line.begins_with("STRUCT "):
			mode = "struct"
		elif line.begins_with("PLAY "):
			mode = "play"
			files[current]["play"] = int(line.substr(5).strip_edges())
		elif line.begins_with("WARN "):
			mode = "warn"
		elif line.begins_with("HASH"):
			mode = "hash"
			files[current]["hash"] = line.trim_prefix("HASH").strip_edges()
		elif mode == "struct" and line != "":
			files[current]["struct"].append(line)
	return files


func _place(data: Dictionary, character_id: String, place_id: String) -> Dictionary:
	for ch in data.get("characters", []):
		if not (ch is Dictionary) or str((ch as Dictionary).get("id")) != character_id:
			continue
		for place in (ch as Dictionary).get("timeline", []):
			if place is Dictionary and str((place as Dictionary).get("id")) == place_id:
				return place
	return {}


func _collect_named(node: Node, prefix: String, found: Array) -> void:
	if str(node.name).begins_with(prefix):
		found.append(node)
	for child in node.get_children():
		_collect_named(child, prefix, found)


func test_case_title_keeps_a_sane_width() -> void:
	_wipe_case()
	var tree := Engine.get_main_loop() as SceneTree
	var root := tree.root
	root.size = Vector2i(1280, 800)
	var picker: Node = load("res://ui/screens/case_picker.tscn").instantiate()
	root.add_child(picker)
	await tree.process_frame
	await tree.process_frame
	var card := picker.find_child("Case_blue_siren", true, false) as Control
	var title := card.find_child("CaseTitle", true, false) as Label
	var status := card.find_child("StatusLabel", true, false) as Label
	assert_true(title.size.x >= 200.0, "ширина названия %s" % title.size.x)
	assert_true(title.size.y < 80.0, "высота названия %s" % title.size.y)
	assert_eq(status.text, "не начато")
	assert_true(status.size.x >= 40.0, "ширина статуса %s" % status.size.x)
	assert_true(status.global_position.x > title.global_position.x)
	assert_true(_inside(title, card), "название вне карточки")
	assert_true(_inside(status, card), "статус вне карточки")
	var heading := picker.find_child("TitleLabel", true, false) as Label
	_assert_title(heading, "выбор дела")
	picker.free()
	await _screen_title("res://ui/screens/briefing.tscn", "CaseTitle", "брифинг")
	var briefing: Node = load("res://ui/screens/briefing.tscn").instantiate()
	root.add_child(briefing)
	await tree.process_frame
	await tree.process_frame
	var body := briefing.find_child("BriefingText", true, false) as Label
	assert_true(body.size.x >= 200.0, "текст брифинга %s" % body.size.x)
	briefing.free()
	var finale: Node = load("res://ui/screens/finale.tscn").instantiate()
	finale.set("case_path", "res://cases/blue_siren.json")
	root.add_child(finale)
	await tree.process_frame
	await tree.process_frame
	_assert_title(finale.find_child("TitleLabel", true, false) as Label, "финал")
	var ending := finale.find_child("FinalText", true, false) as Label
	assert_true(ending.size.x >= 200.0, "текст финала %s" % ending.size.x)
	finale.free()
	var damaged: Node = load("res://ui/screens/damaged_save.tscn").instantiate()
	damaged.set("reason", "corrupt")
	root.add_child(damaged)
	await tree.process_frame
	await tree.process_frame
	_assert_title(damaged.find_child("TitleLabel", true, false) as Label, "битое сохранение")
	var reason := damaged.find_child("ReasonLabel", true, false) as Label
	assert_true(reason.size.x >= 200.0, "причина %s" % reason.size.x)
	assert_true(reason.size.y < 160.0, "причина столбиком %s" % reason.size.y)
	damaged.free()
	await _screen_title("res://ui/screens/settings.tscn", "TitleLabel", "настройки")
	await _screen_title("res://ui/screens/service.tscn", "TitleLabel", "служебное")
	_wipe_case()


func _screen_title(path: String, node_name: String, where: String) -> void:
	var tree := Engine.get_main_loop() as SceneTree
	var screen: Node = load(path).instantiate()
	tree.root.add_child(screen)
	await tree.process_frame
	await tree.process_frame
	_assert_title(screen.find_child(node_name, true, false) as Label, where)
	screen.free()


func _assert_title(label: Label, where: String) -> void:
	assert_true(label != null, where)
	assert_true(label.size.x >= 120.0, "%s ширина %s" % [where, label.size.x])
	assert_true(label.size.y < 100.0, "%s высота %s" % [where, label.size.y])


func _inside(inner: Control, outer: Control) -> bool:
	var area := inner.get_global_rect()
	var host := outer.get_global_rect()
	return area.position.x >= host.position.x - 2.0 and area.position.y >= host.position.y - 2.0 and area.end.x <= host.end.x + 2.0 and area.end.y <= host.end.y + 2.0


func _wipe_case() -> void:
	Game.clear_party()
	SaveState.discard("blue_siren")


func _blob(node: Node) -> String:
	var text := ""
	if node is Label or node is Button:
		text += str((node as Control).get("text"))
	for child in node.get_children():
		text += _blob(child)
	return text
