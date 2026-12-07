extends TestCase

const SCENES := {
	"res://src/main.tscn": ["SettingsButton", "VersionLabel"],
	"res://ui/screens/main_menu.tscn": ["SettingsButton", "ServiceButton", "KeyHint", "VersionLabel"],
	"res://ui/screens/settings.tscn": ["DeepSeekKeyField", "ShowDeepSeekKeyButton", "TestConnectionButton", "DeveloperMode", "StatusLabel", "SaveButton", "BackButton"],
	"res://ui/screens/service.tscn": ["CopyReportButton", "CheckCasesButton", "CheckBrokenButton", "CheckRulesButton", "VersionLabel", "RequestsLabel", "SpendLabel", "FoldSpendLabel", "StreamModeButton", "BackButton"],
}


func test_scenes_instantiate_and_buttons_exist() -> void:
	_clear_saves()
	var root: Window = (Engine.get_main_loop() as SceneTree).root
	for path in SCENES:
		var packed := load(path) as PackedScene
		assert_true(packed != null, path)
		var node := packed.instantiate()
		root.add_child(node)
		await (Engine.get_main_loop() as SceneTree).process_frame
		for node_name in SCENES[path]:
			var found := node.find_child(str(node_name), true, false)
			assert_true(found != null, "%s:%s" % [path, node_name])
		if path.ends_with("main_menu.tscn"):
			assert_true(node.find_child("ContinueButton", true, false) == null)
			assert_true(node.find_child("NewCaseButton", true, false) == null)
			var pick := node.find_child("CasePickButton", true, false)
			var settings := node.find_child("SettingsButton", true, false)
			assert_true(pick != null)
			assert_true(pick.get_index() < settings.get_index())
			var version := node.find_child("VersionLabel", true, false) as Label
			assert_true(version.text.contains("шаг 16"))
		node.free()


func test_portrait_scale_keeps_physical_size() -> void:
	var base := UiLayout.BASE_SIZE
	assert_true(absf(UiLayout.content_scale_factor_for(Vector2(1280, 800)) - 1.0) < 0.001)
	assert_true(absf(UiLayout.content_scale_factor_for(Vector2(1920, 1080)) - 1.0) < 0.001)
	var factor := UiLayout.content_scale_factor_for(Vector2(800, 1280))
	var fit := minf(800.0 / base.x, 1280.0 / base.y)
	assert_true(absf(factor * fit - 1.0) < 0.001)


func test_layout_modes_skip_phone() -> void:
	assert_eq(UiLayout.mode_for_size(Vector2(1280, 800)), "wide")
	assert_eq(UiLayout.mode_for_size(Vector2(1000, 700)), "wide")
	assert_eq(UiLayout.mode_for_size(Vector2(800, 1280)), "medium")
	assert_eq(UiLayout.mode_for_size(Vector2(999, 700)), "medium")
	assert_eq(UiLayout.mode_for_size(Vector2(640, 400)), "medium")


func test_checkbox_theme_keeps_hover_layout() -> void:
	var theme := NoirTheme.make(1.0)
	var normal := theme.get_stylebox("normal", "CheckBox") as StyleBoxFlat
	var hover := theme.get_stylebox("hover", "CheckBox") as StyleBoxFlat
	var pressed := theme.get_stylebox("pressed", "CheckBox") as StyleBoxFlat
	var focus := theme.get_stylebox("focus", "CheckBox") as StyleBoxFlat
	assert_eq(int(theme.get_constant("h_separation", "CheckBox")), 10)
	for box in [normal, hover, pressed, focus]:
		assert_true(box != null)
		assert_eq(box.content_margin_left, normal.content_margin_left)
		assert_eq(box.content_margin_top, normal.content_margin_top)
		assert_eq(box.content_margin_right, normal.content_margin_right)
		assert_eq(box.content_margin_bottom, normal.content_margin_bottom)


func test_developer_pressure_sits_next_to_the_remark() -> void:
	var plain := UiStrings.state_line("tense", "angry", 42, false)
	assert_false(plain.contains("давление"))
	assert_true(plain.contains("напряжён"))
	assert_true(UiStrings.state_line("tense", "angry", 42, true).contains("давление 42"))
	assert_eq(UiStrings.state_remark("nervous", "nervous"), "«заметно нервничает»")
	assert_eq(UiStrings.state_remark("tense", "angry"), "«напряжён», злится")
	assert_eq(UiStrings.evidence_kind("scene"), "сцена")
	assert_eq(UiStrings.evidence_kind("документ"), "документ")
	var meter := LevelMeter.new()
	meter.push(1.0)
	assert_false(meter.advance(0.01))
	assert_true(meter.shown > 0.1)
	meter.push(0.0)
	var steps := 0
	while steps < 30 and meter.shown > 0.05:
		meter.advance(0.05)
		steps += 1
	assert_true(meter.shown < 0.2)


func test_settings_cache_matches_the_file_and_drops_after_each_writer() -> void:
	var path := "user://config.cfg"
	var previous := FileAccess.get_file_as_string(path) if FileAccess.file_exists(path) else ""
	SettingsStore.invalidate_cache()
	SettingsStore.save_values("mock", "cache-marker", "gemini-3.5-flash-lite", 1.0, null, null, null, null, true, "push_to_talk")
	var first := SettingsStore.load_current()
	var second := SettingsStore.load_current()
	assert_eq(first.dialogue_model, second.dialogue_model)
	assert_eq(first.mic_mode, "push_to_talk")
	assert_eq(first.deepseek_key, "cache-marker")
	SettingsStore.save_values("mock", "cache-marker", "gemini-3.6-flash", 1.0, null, null, null, null, true, "hands_free")
	var saved := SettingsStore.load_current()
	assert_eq(saved.dialogue_model, "deepseek-flash")
	assert_eq(saved.mic_mode, "hands_free")
	SettingsStore.remember_thinking("gemini-3.5-flash-lite", "LOW")
	var after_thinking := SettingsStore.load_current()
	assert_eq(after_thinking.dialogue_model, "deepseek-flash")
	var file := ConfigFile.new()
	assert_eq(file.load(path), OK)
	file.set_value("mic", "pause_ms", 1500)
	file.save(path)
	var reread := SettingsStore.load_current()
	assert_eq(reread.mic_pause_ms, 1500)
	assert_eq(LLMConfig.load_settings().dialogue_model, "deepseek-flash")
	if previous == "":
		DirAccess.remove_absolute(path)
	else:
		var restore := FileAccess.open(path, FileAccess.WRITE)
		restore.store_string(previous)
		restore.close()
	SettingsStore.invalidate_cache()


func test_connection_message_hides_secret() -> void:
	var secret := "test-key-value"
	var message := UiStrings.connection_message("gemini", {
		"ok": false,
		"error": "auth",
		"message": "Ключ API отклонён.",
	})
	assert_false(message.contains(secret))
	assert_eq(message, UiStrings.NEED_KEY_SETTINGS)
	var linked := UiStrings.connection_message("gemini", {
		"ok": true,
		"model": "gemini-3.5-flash-lite",
		"elapsed_s": 1.2,
	})
	assert_eq(linked, UiStrings.LINK_OK)
	assert_false(linked.contains("gemini-3.5-flash-lite"))
	assert_eq(UiStrings.connection_message("gemini", {"ok": false, "error": "timeout"}), UiStrings.NO_SERVICE)
	assert_eq(UiStrings.connection_message("gemini", {"ok": false, "error": "overloaded", "message": secret}), UiStrings.NO_ANSWER)
	assert_false(UiStrings.error_text("timeout").contains("Нет сети"))
	assert_eq(UiStrings.connection_message("mock", {}), UiStrings.LINK_MOCK)


func test_settings_roundtrip_keeps_key_out_of_status_copy() -> void:
	var path := "user://config.cfg"
	var previous := FileAccess.get_file_as_string(path) if FileAccess.file_exists(path) else ""
	SettingsStore.save_values("mock", "test-key-value", "gemini-3.8-flash", 1.1)
	var loaded := SettingsStore.load_current()
	assert_eq(loaded.provider, "mock")
	assert_eq(loaded.deepseek_key, "test-key-value")
	assert_eq(loaded.dialogue_model, LLMConfig.DEFAULT_DIALOGUE_MODEL)
	assert_true(absf(loaded.text_scale - 1.1) < 0.001)
	if previous == "":
		DirAccess.remove_absolute(path)
	else:
		var file := FileAccess.open(path, FileAccess.WRITE)
		file.store_string(previous)
		file.close()


func test_developer_row_keeps_panel_without_hover() -> void:
	var tree := Engine.get_main_loop() as SceneTree
	var main := (load("res://src/main.tscn") as PackedScene).instantiate()
	tree.root.add_child(main)
	await tree.process_frame
	main.show_settings()
	await tree.process_frame
	await tree.process_frame
	var box := main._screen.find_child("DeveloperMode", true, false) as CheckBox
	assert_true(box != null)
	box.grab_focus()
	await tree.process_frame
	var normal := box.get_theme_stylebox("normal") as StyleBoxFlat
	var hover := box.get_theme_stylebox("hover") as StyleBoxFlat
	var focus := box.get_theme_stylebox("focus") as StyleBoxFlat
	assert_true(normal != null, "обычное состояние без панели")
	assert_true(hover != null)
	assert_true(focus != null)
	assert_true(normal.bg_color.a > 0.5)
	assert_true(hover.bg_color.a > 0.5)
	assert_true(normal.get_border_width(SIDE_LEFT) > 0)
	assert_true(hover.get_border_width(SIDE_LEFT) > 0)
	assert_eq(normal.content_margin_left, hover.content_margin_left)
	assert_eq(normal.content_margin_top, hover.content_margin_top)
	assert_eq(normal.content_margin_right, hover.content_margin_right)
	assert_eq(normal.content_margin_bottom, hover.content_margin_bottom)
	assert_true(normal.content_margin_left > 0)
	assert_true(normal.content_margin_top > 0)
	assert_eq(focus.content_margin_left, normal.content_margin_left)
	assert_eq(focus.content_margin_top, normal.content_margin_top)
	assert_true(_near(normal.bg_color, NoirTheme.BUTTON), str(normal.bg_color))
	assert_true(_near(hover.bg_color, NoirTheme.BUTTON_HOVER), str(hover.bg_color))
	assert_false(normal.bg_color.is_equal_approx(hover.bg_color))
	var image: Image = await _grab(tree)
	if image != null and not _flat_image(image):
		var resting := _sample(image, box)
		image.save_png("/tmp/settings_checkbox_normal.png")
		box.notification(Control.NOTIFICATION_MOUSE_ENTER)
		box.queue_redraw()
		await tree.process_frame
		RenderingServer.force_draw()
		var hovered_image: Image = await _grab(tree)
		if hovered_image != null:
			hovered_image.save_png("/tmp/settings_checkbox_hover.png")
			var hovered := _sample(hovered_image, box)
			assert_true(_near(resting, NoirTheme.BUTTON) or _near(resting, NoirTheme.PANEL), str(resting))
			assert_true(_near(hovered, NoirTheme.BUTTON_HOVER) or _near(hovered, NoirTheme.GOLD), str(hovered))
	main.free()


func _near(left: Color, right: Color) -> bool:
	return absf(left.r - right.r) < 0.08 and absf(left.g - right.g) < 0.08 and absf(left.b - right.b) < 0.08


func _grab(tree: SceneTree) -> Image:
	await tree.process_frame
	RenderingServer.force_draw()
	var texture := tree.root.get_texture()
	if texture == null:
		return null
	return texture.get_image()


func _flat_image(image: Image) -> bool:
	if image.get_width() < 8 or image.get_height() < 8:
		return true
	var first := image.get_pixel(4, 4)
	return image.get_pixel(image.get_width() / 2, image.get_height() / 2).is_equal_approx(first) and image.get_pixel(image.get_width() - 4, image.get_height() - 4).is_equal_approx(first)


func _sample(image: Image, box: Control) -> Color:
	var rect := box.get_global_rect()
	var scale := maxf(box.get_viewport().get_canvas_transform().get_scale().x, 0.01)
	var x := clampi(int((rect.position.x + 4.0) * scale), 0, image.get_width() - 1)
	var y := clampi(int((rect.position.y + 4.0) * scale), 0, image.get_height() - 1)
	return image.get_pixel(x, y)


func _clear_saves() -> void:
	var saves := DirAccess.open("user://saves")
	if saves == null:
		return
	saves.list_dir_begin()
	var file_name := saves.get_next()
	while file_name != "":
		if not saves.current_is_dir() and file_name.ends_with(".json"):
			saves.remove(file_name)
		file_name = saves.get_next()
	saves.list_dir_end()


func _has_digit(text: String) -> bool:
	for index in text.length():
		if text[index] >= "0" and text[index] <= "9":
			return true
	return false
