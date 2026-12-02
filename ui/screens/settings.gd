extends Control

signal back_pressed
signal saved

var _key: LineEdit
var _show: Button
var _status: Label
var _developer: CheckBox
var _testing := false


func _ready() -> void:
	UiWidgets.fill(self)
	var backdrop := ColorRect.new()
	backdrop.color = NoirTheme.INK
	UiWidgets.fill(backdrop)
	add_child(backdrop)
	var margin := MarginContainer.new()
	UiWidgets.fill(margin)
	margin.add_theme_constant_override("margin_left", 48)
	margin.add_theme_constant_override("margin_right", 48)
	margin.add_theme_constant_override("margin_top", 32)
	margin.add_theme_constant_override("margin_bottom", 32)
	add_child(margin)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 12)
	margin.add_child(box)
	var title := UiWidgets.label(UiStrings.SETTINGS, "TitleLabel")
	title.add_theme_font_size_override("font_size", 32)
	title.add_theme_color_override("font_color", NoirTheme.GOLD)
	var serif := NoirTheme.serif()
	if serif != null:
		title.add_theme_font_override("font", serif)
	box.add_child(title)
	box.add_child(UiWidgets.label(UiStrings.KEY_LABEL, "KeyCaption"))
	var row := HBoxContainer.new()
	box.add_child(row)
	_key = LineEdit.new()
	_key.name = "KeyField"
	_key.secret = true
	_key.custom_minimum_size = Vector2(360, 48)
	_key.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(_key)
	_show = UiWidgets.button(UiStrings.SHOW_KEY, "ShowKeyButton")
	_show.pressed.connect(_toggle_secret)
	row.add_child(_show)
	var actions := HBoxContainer.new()
	box.add_child(actions)
	var save := UiWidgets.button(UiStrings.SAVE, "SaveButton")
	save.pressed.connect(_save_key)
	actions.add_child(save)
	var check := UiWidgets.button(UiStrings.TEST_LINK, "TestConnectionButton")
	check.pressed.connect(_test_connection)
	actions.add_child(check)
	_status = UiWidgets.label("", "StatusLabel")
	box.add_child(_status)
	_developer = CheckBox.new()
	_developer.name = "DeveloperMode"
	_developer.text = UiStrings.DEVELOPER
	_developer.custom_minimum_size = Vector2(0, 48)
	_paint_developer(_developer)
	_developer.toggled.connect(_on_developer)
	box.add_child(_developer)
	var back := UiWidgets.button(UiStrings.BACK, "BackButton")
	back.pressed.connect(func() -> void: back_pressed.emit())
	box.add_child(back)
	_load_fields()


func consume_back() -> bool:
	return false


func _load_fields() -> void:
	var store := SettingsStore.load_current()
	_key.text = ""
	_key.secret = true
	_key.placeholder_text = "сохранён" if store.api_key.strip_edges() != "" else ""
	_show.text = UiStrings.SHOW_KEY
	_developer.set_pressed_no_signal(store.developer)
	if store.provider != "mock" and store.api_key.strip_edges() == "":
		_status.text = UiStrings.NEED_KEY


func _toggle_secret() -> void:
	if _key.secret:
		if _key.text.strip_edges() == "":
			_key.text = SettingsStore.load_current().api_key
		_key.secret = false
		_show.text = UiStrings.HIDE_KEY
	else:
		_key.secret = true
		_show.text = UiStrings.SHOW_KEY


func _save_key() -> void:
	var store := SettingsStore.load_current()
	var typed := _key.text.strip_edges()
	var key := typed if typed != "" else store.api_key.strip_edges()
	SettingsStore.save_values(store.provider, key, store.dialogue_model, store.text_scale, store.timing_debug, store.voice_enabled, null, null, store.mic_enabled, store.mic_mode, null, null, null, null, null, store.mic_pause_ms, _developer.button_pressed)
	_key.text = ""
	_key.secret = true
	_show.text = UiStrings.SHOW_KEY
	_load_fields()
	_status.text = UiStrings.SAVED
	saved.emit()


func _paint_developer(box: CheckBox) -> void:
	var normal := NoirTheme.checkbox_style(false)
	var hover := NoirTheme.checkbox_style(true)
	box.add_theme_stylebox_override("normal", normal)
	box.add_theme_stylebox_override("focus", normal.duplicate())
	box.add_theme_stylebox_override("disabled", normal.duplicate())
	box.add_theme_stylebox_override("hover", hover)
	box.add_theme_stylebox_override("pressed", hover.duplicate())
	box.add_theme_stylebox_override("hover_pressed", hover.duplicate())


func _on_developer(pressed: bool) -> void:
	SettingsStore.save_value("llm", "developer", pressed)
	saved.emit()


func _test_connection() -> void:
	if _testing:
		return
	_testing = true
	_status.text = UiStrings.CHECKING
	var store := SettingsStore.load_current()
	var typed := _key.text.strip_edges()
	var key := typed if typed != "" else store.api_key.strip_edges()
	if store.provider != "mock" and key == "":
		_status.text = UiStrings.NEED_KEY_SETTINGS
		_testing = false
		return
	SettingsStore.save_values(store.provider, key, store.dialogue_model, store.text_scale, store.timing_debug, store.voice_enabled, null, null, store.mic_enabled, store.mic_mode, null, null, null, null, null, store.mic_pause_ms, _developer.button_pressed)
	LLM.reload_client()
	var message := UiStrings.LINK_MOCK
	if store.provider != "mock":
		var result: Dictionary = await LLM.client.generate(_ping_request())
		message = UiStrings.connection_message(store.provider, result)
		if key != "" and message.contains(key):
			message = message.replace(key, "")
	_status.text = message
	_testing = false
	saved.emit()


func _ping_request() -> Dictionary:
	var timeout := 32.0
	if LLM.client is GeminiClient:
		timeout = (LLM.client as GeminiClient).ping_timeout_s
	return {
		"system": "Верни короткий JSON.",
		"user": "ping",
		"probe": true,
		"timeout_s": timeout,
		"temperature": 0.0,
		"max_output_tokens": 64,
		"schema": {
			"type": "object",
			"properties": {"ok": {"type": "string"}},
			"required": ["ok"],
		},
	}
