extends Control

signal back_pressed
signal saved

var _key: LineEdit
var _show: Button
var _deepseek: LineEdit
var _deepseek_show: Button
var _status: Label
var _developer: CheckBox
var _developer_body: VBoxContainer
var _voice_left: Label
var _pause_value: Label
var _scale_value: Label
var _key_now: Label
var _tts_order: Label
var _spend_today: Label
var _spend_total: Label
var _role_spend: Label
var _capturing := false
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
	var scroll := ScrollContainer.new()
	scroll.name = "SettingsScroll"
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	margin.add_child(scroll)
	var box := VBoxContainer.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_theme_constant_override("separation", 12)
	scroll.add_child(box)
	UiWidgets.follow_width(scroll, box)
	var title := UiWidgets.label(UiStrings.SETTINGS, "TitleLabel")
	title.add_theme_font_size_override("font_size", 32)
	title.add_theme_color_override("font_color", NoirTheme.PAPER)
	var serif := NoirTheme.serif()
	if serif != null:
		title.add_theme_font_override("font", serif)
	box.add_child(title)
	var back := UiWidgets.button(UiStrings.BACK, "BackButton")
	back.custom_minimum_size = Vector2(160, 48)
	back.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	back.pressed.connect(func() -> void: back_pressed.emit())
	box.add_child(back)
	_build_voice(_section(box, UiStrings.GROUP_VOICE, "SectionVoice"))
	_build_input(_section(box, UiStrings.GROUP_INPUT, "SectionInput"))
	_build_screen(_section(box, UiStrings.GROUP_SCREEN, "SectionScreen"))
	_build_ai(_section(box, UiStrings.GROUP_AI, "SectionAi"))
	_build_spend(_section(box, UiStrings.GROUP_SPEND, "SectionSpend"))
	_build_developer(box)
	_load_fields()


func consume_back() -> bool:
	return false


func _input(event: InputEvent) -> void:
	if not _capturing or not (event is InputEventKey) or not is_visible_in_tree():
		return
	var key := event as InputEventKey
	if not key.pressed or key.echo:
		return
	if key.keycode == KEY_ESCAPE or key.keycode == KEY_BACK:
		return
	get_viewport().set_input_as_handled()
	if MicKey.accepted(key):
		SettingsStore.set_mic_key(key.keycode)
		_capturing = false
		_status.text = ""
	else:
		_status.text = UiStrings.MIC_KEY_REJECTED
	_paint_key()


func _section(parent: VBoxContainer, title: String, node_name: String) -> VBoxContainer:
	var head := UiWidgets.label(title, node_name)
	head.add_theme_font_size_override("font_size", 22)
	head.add_theme_color_override("font_color", NoirTheme.PAPER)
	var serif := NoirTheme.serif()
	if serif != null:
		head.add_theme_font_override("font", serif)
	parent.add_child(head)
	var body := VBoxContainer.new()
	body.name = "%sBody" % node_name
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 8)
	parent.add_child(body)
	return body


func _build_voice(body: VBoxContainer) -> void:
	var store := SettingsStore.load_current()
	body.add_child(_check("VoiceEnabled", UiStrings.VOICE_ENABLED, store.voice_enabled, _on_voice))
	body.add_child(_check("OnTapButton", UiStrings.VOICE_ON_TAP, store.on_tap, _on_tap))
	body.add_child(_check("FillersButton", GameLanguage.text("fillers_label"), store.fillers, _on_fillers))
	_voice_left = UiWidgets.label("", "VoiceLeftLabel")
	body.add_child(_voice_left)


func _build_input(body: VBoxContainer) -> void:
	var store := SettingsStore.load_current()
	body.add_child(_check("MicEnabledButton", UiStrings.MIC_ENABLED, store.mic_enabled, _on_mic))
	body.add_child(UiWidgets.label(_access_line(), "MicAccessLabel"))
	var mode := UiWidgets.button(UiStrings.mic_mode_label(store.mic_mode), "MicModeButton")
	mode.pressed.connect(_toggle_mode)
	body.add_child(mode)
	body.add_child(UiWidgets.label(UiStrings.MIC_KEY, "MicKeyCaption"))
	_key_now = UiWidgets.label("", "MicKeyValue")
	body.add_child(_key_now)
	var capture := UiWidgets.button(UiStrings.MIC_KEY_PRESS, "MicKeyButton")
	capture.pressed.connect(_begin_capture)
	body.add_child(capture)
	var reset := UiWidgets.button(UiStrings.MIC_KEY_RESET, "MicKeyReset")
	reset.pressed.connect(_reset_key)
	body.add_child(reset)
	_pause_value = UiWidgets.label("", "PauseValue")
	body.add_child(_pause_value)
	var pause := _slider(400, 2000, 50, store.mic_pause_ms, "PauseSlider")
	pause.value_changed.connect(_on_pause)
	body.add_child(pause)
	# Быстрый голос выключен: актёр DeepSeek не принимает звук.


func _build_screen(body: VBoxContainer) -> void:
	var store := SettingsStore.load_current()
	_scale_value = UiWidgets.label("", "ScaleValue")
	body.add_child(_scale_value)
	var scale := _slider(0.85, 1.4, 0.05, store.text_scale, "ScaleSlider")
	scale.value_changed.connect(_on_scale)
	body.add_child(scale)


func _build_ai(body: VBoxContainer) -> void:
	body.add_child(UiWidgets.label(UiStrings.KEY_LABEL, "KeyCaption"))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	body.add_child(row)
	_key = LineEdit.new()
	_key.name = "KeyField"
	_key.secret = true
	_key.custom_minimum_size = Vector2(360, 48)
	_key.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_key.focus_exited.connect(_save_key_quietly)
	row.add_child(_key)
	_show = UiWidgets.button(UiStrings.SHOW_KEY, "ShowKeyButton")
	_show.pressed.connect(_toggle_secret)
	row.add_child(_show)
	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation", 8)
	body.add_child(actions)
	var save := UiWidgets.button(UiStrings.SAVE, "SaveButton")
	save.pressed.connect(_save_key)
	actions.add_child(save)
	var check := UiWidgets.button(UiStrings.TEST_LINK, "TestConnectionButton")
	check.pressed.connect(_test_connection)
	actions.add_child(check)
	_status = UiWidgets.label("", "StatusLabel")
	body.add_child(_status)
	body.add_child(UiWidgets.label(UiStrings.DEEPSEEK_KEY_LABEL, "DeepSeekKeyCaption"))
	var deep_row := HBoxContainer.new()
	deep_row.add_theme_constant_override("separation", 8)
	body.add_child(deep_row)
	_deepseek = LineEdit.new()
	_deepseek.name = "DeepSeekKeyField"
	_deepseek.secret = true
	_deepseek.custom_minimum_size = Vector2(360, 48)
	_deepseek.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_deepseek.focus_exited.connect(_save_deepseek_quietly)
	deep_row.add_child(_deepseek)
	_deepseek_show = UiWidgets.button(UiStrings.SHOW_KEY, "ShowDeepSeekKeyButton")
	_deepseek_show.pressed.connect(_toggle_deepseek)
	deep_row.add_child(_deepseek_show)
	_add_secret(body, "Ключ Inworld для озвучки (EU)", "InworldKeyCaption", "InworldKeyField", "ShowInworldKeyButton", "InworldCheckButton", "inworld_api_key")
	_add_secret(body, "Ключ Inworld для распознавания (US)", "InworldSttKeyCaption", "InworldSttKeyField", "ShowInworldSttKeyButton", "", "inworld_stt_api_key")
	body.add_child(UiWidgets.label(UiStrings.GAME_MODEL % LLMConfig.DEFAULT_DIALOGUE_MODEL, "GameModelLabel"))


func _build_spend(body: VBoxContainer) -> void:
	_spend_today = UiWidgets.label("", "SpendTodayLabel")
	body.add_child(_spend_today)
	_spend_total = UiWidgets.label("", "SpendTotalLabel")
	body.add_child(_spend_total)


func _build_developer(parent: VBoxContainer) -> void:
	var store := SettingsStore.load_current()
	_developer = CheckBox.new()
	_developer.name = "DeveloperMode"
	_developer.text = UiStrings.DEVELOPER
	_developer.custom_minimum_size = Vector2(0, 48)
	_paint_developer(_developer)
	_developer.toggled.connect(_on_developer)
	parent.add_child(_developer)
	_developer_body = VBoxContainer.new()
	_developer_body.name = "DeveloperBody"
	_developer_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_developer_body.add_theme_constant_override("separation", 8)
	parent.add_child(_developer_body)
	var config := LLMConfig.load_settings()
	_developer_body.add_child(UiWidgets.label("%s: %s" % [UiStrings.spend_role("actor"), config.actor_model], "ActorModelLabel"))
	_developer_body.add_child(UiWidgets.label("%s: %s" % [UiStrings.spend_role("judge"), config.judge_model], "JudgeModelLabel"))
	_developer_body.add_child(UiWidgets.label("%s: %s" % [UiStrings.spend_role("summary"), config.summary_model], "SummaryModelLabel"))
	_developer_body.add_child(UiWidgets.label("%s: %s" % [UiStrings.spend_role("stt"), GeminiStt.MODEL if store.voice_engine == "gemini" else InworldStt.MODEL], "SttModelLabel"))
	_developer_body.add_child(UiWidgets.label("Порядок озвучки", "TtsOrderCaption"))
	_tts_order = UiWidgets.label("", "TtsOrderLabel")
	_developer_body.add_child(_tts_order)
	var swap := UiWidgets.button(UiStrings.TTS_SWAP, "TtsSwapButton")
	swap.pressed.connect(_swap_tts)
	swap.visible = store.voice_engine != "inworld"
	_developer_body.add_child(swap)
	_role_spend = UiWidgets.label("", "RoleSpendLabel")
	_developer_body.add_child(_role_spend)
	_developer.set_pressed_no_signal(store.developer)
	_developer_body.visible = store.developer


func _load_fields() -> void:
	var store := SettingsStore.load_current()
	_key.text = ""
	_key.secret = true
	_key.placeholder_text = "сохранён" if store.api_key.strip_edges() != "" else ""
	_show.text = UiStrings.SHOW_KEY
	_deepseek.text = ""
	_deepseek.secret = true
	_deepseek.placeholder_text = "сохранён" if store.deepseek_key.strip_edges() != "" else ""
	_deepseek_show.text = UiStrings.SHOW_KEY
	_developer.set_pressed_no_signal(store.developer)
	_developer_body.visible = store.developer
	if store.provider == "deepseek" and store.deepseek_key.strip_edges() == "":
		_status.text = UiStrings.NEED_DEEPSEEK
	elif store.provider == "gemini" and store.api_key.strip_edges() == "":
		_status.text = UiStrings.NEED_KEY
	_paint_key()
	_paint_pause(store.mic_pause_ms)
	_paint_scale(store.text_scale)
	_paint_voice()
	_paint_spend()


func _check(node_name: String, text: String, pressed: bool, handler: Callable) -> CheckButton:
	var button := CheckButton.new()
	button.name = node_name
	button.text = text
	button.button_pressed = pressed
	button.custom_minimum_size = Vector2(0, 48)
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.toggled.connect(handler)
	return button


func _slider(from: float, to: float, step: float, value: float, node_name: String) -> HSlider:
	var slider := HSlider.new()
	slider.name = node_name
	slider.min_value = from
	slider.max_value = to
	slider.step = step
	slider.custom_minimum_size = Vector2(240, 48)
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slider.set_value_no_signal(value)
	return slider


func _paint_developer(box: CheckBox) -> void:
	var normal := NoirTheme.checkbox_style(false)
	var hover := NoirTheme.checkbox_style(true)
	box.add_theme_stylebox_override("normal", normal)
	box.add_theme_stylebox_override("focus", normal.duplicate())
	box.add_theme_stylebox_override("disabled", normal.duplicate())
	box.add_theme_stylebox_override("hover", hover)
	box.add_theme_stylebox_override("pressed", hover.duplicate())
	box.add_theme_stylebox_override("hover_pressed", hover.duplicate())


func _on_voice(on: bool) -> void:
	SettingsStore.save_value("voice", "enabled", on)
	Speaker.apply_settings()
	saved.emit()


func _on_tap(on: bool) -> void:
	SettingsStore.save_value("voice", "on_tap", on)
	saved.emit()


func _on_fillers(on: bool) -> void:
	SettingsStore.save_value("voice", "fillers", on)
	Speaker.apply_settings()
	saved.emit()


func _on_mic(on: bool) -> void:
	SettingsStore.save_value("mic", "enabled", on)
	saved.emit()


func _toggle_mode() -> void:
	var hands := SettingsStore.load_current().mic_mode != "hands_free"
	SettingsStore.save_value("mic", "mode", "hands_free" if hands else "push_to_talk")
	var button := find_child("MicModeButton", true, false) as Button
	if button != null:
		button.text = UiStrings.mic_mode_label(SettingsStore.load_current().mic_mode)
	saved.emit()


func _on_fast(on: bool) -> void:
	SettingsStore.save_value("mic", "merged", on)
	saved.emit()


func _on_pause(value: float) -> void:
	var ms := SettingsStore.pause_of(value)
	SettingsStore.save_value("mic", "pause_ms", ms)
	_paint_pause(ms)
	saved.emit()


func _on_scale(value: float) -> void:
	var scale := SettingsStore.scale_of(value)
	SettingsStore.save_value("ui", "text_scale", scale)
	_paint_scale(scale)
	saved.emit()


func _begin_capture() -> void:
	_capturing = true
	_status.text = UiStrings.MIC_KEY_PRESS
	_paint_key()


func _reset_key() -> void:
	_capturing = false
	SettingsStore.set_mic_key(KEY_SPACE)
	_status.text = ""
	_paint_key()
	saved.emit()


func _paint_key() -> void:
	if _key_now == null:
		return
	var name := MicKey.label(SettingsStore.mic_key_code())
	_key_now.text = UiStrings.MIC_KEY_NOW % name
	var button := find_child("MicKeyButton", true, false) as Button
	if button != null:
		button.text = UiStrings.MIC_KEY_PRESS


func _paint_pause(ms: int) -> void:
	if _pause_value != null:
		_pause_value.text = UiStrings.mic_pause_label(ms)


func _paint_scale(scale: float) -> void:
	if _scale_value != null:
		_scale_value.text = UiStrings.TEXT_SCALE % str(snapped(scale, 0.01)).replace(".", ",")


func _paint_voice() -> void:
	if _voice_left != null:
		_voice_left.text = UiStrings.voice_left(VoiceBudget.remaining())
	_paint_tts()


func _paint_tts() -> void:
	if _tts_order == null:
		return
	if SettingsStore.load_current().voice_engine == "inworld":
		_tts_order.text = InworldTtsBackend.MODEL
		return
	var lines: PackedStringArray = PackedStringArray()
	for model in VoiceBudget.chain():
		var left := 0
		if not VoiceBudget.is_exhausted(model):
			left = maxi(VoiceBudget.PER_MODEL - VoiceBudget.count_of(model), 0)
		lines.append(UiStrings.TTS_LEFT % [model, left])
	_tts_order.text = "\n".join(lines)


func _paint_spend() -> void:
	if _spend_today != null:
		_spend_today.text = UiStrings.SPEND_SPAN % _span_args("Сегодня", SpendMeter.today())
	if _spend_total != null:
		_spend_total.text = UiStrings.SPEND_SPAN % _span_args("Всего", SpendMeter.totals())
	if _role_spend == null:
		return
	var roles := SpendMeter.roles()
	if roles.is_empty():
		_role_spend.text = UiStrings.SPEND_ROLES_EMPTY
		return
	var names: Array = roles.keys()
	names.sort()
	var lines: PackedStringArray = PackedStringArray()
	for role in names:
		var row: Variant = roles[role]
		if row is Dictionary:
			lines.append(UiStrings.SPEND_SPAN % _span_args(UiStrings.spend_role(str(role)), row))
	_role_spend.text = "\n".join(lines)


func _span_args(title: String, row: Dictionary) -> Array:
	return [
		title,
		int(row.get("requests", 0)),
		int(row.get("prompt_tokens", 0)),
		int(row.get("output_tokens", 0)),
		SpendMeter.format_usd(float(row.get("usd", 0.0))),
	]


func _swap_tts() -> void:
	var file := ConfigFile.new()
	file.load(SettingsStore.PATH)
	var models := SettingsStore._tts_models(file)
	if models.size() < 2:
		return
	var swapped := PackedStringArray()
	swapped.append(models[1])
	swapped.append(models[0])
	for index in range(2, models.size()):
		swapped.append(models[index])
	SettingsStore.save_value("voice", "tts_models", swapped)
	_paint_voice()
	saved.emit()


func _access_line() -> String:
	var access := MicAccess.new()
	var ok := access.allowed()
	access.free()
	return UiStrings.MIC_ACCESS_YES if ok else UiStrings.MIC_ACCESS_NO


func _toggle_secret() -> void:
	if _key.secret:
		if _key.text.strip_edges() == "":
			_key.text = SettingsStore.load_current().api_key
		_key.secret = false
		_show.text = UiStrings.HIDE_KEY
	else:
		_key.secret = true
		_show.text = UiStrings.SHOW_KEY


func _toggle_deepseek() -> void:
	if _deepseek.secret:
		if _deepseek.text.strip_edges() == "":
			_deepseek.text = SettingsStore.load_current().deepseek_key
		_deepseek.secret = false
		_deepseek_show.text = UiStrings.HIDE_KEY
	else:
		_deepseek.secret = true
		_deepseek_show.text = UiStrings.SHOW_KEY


func _add_secret(body: VBoxContainer, caption: String, caption_name: String, field_name: String, show_name: String, check_name: String, config_key: String) -> void:
	body.add_child(UiWidgets.label(caption, caption_name))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	body.add_child(row)
	var field := LineEdit.new()
	field.name = field_name
	field.secret = true
	field.custom_minimum_size = Vector2(360, 48)
	field.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	field.focus_exited.connect(func() -> void: _save_named_quietly(field, config_key))
	field.text_submitted.connect(func(_value: String) -> void: _save_named_quietly(field, config_key))
	row.add_child(field)
	var show := UiWidgets.button(UiStrings.SHOW_KEY, show_name)
	show.pressed.connect(func() -> void: _toggle_named(field, show, config_key))
	row.add_child(show)
	if not check_name.is_empty():
		var check := UiWidgets.button("Проверить список голосов", check_name)
		check.pressed.connect(func() -> void: _ping_vendor(field, config_key))
		row.add_child(check)


func _save_named_quietly(field: LineEdit, config_key: String) -> void:
	var typed := field.text.strip_edges()
	if typed == "":
		return
	SettingsStore.save_value("llm", config_key, typed)
	field.text = ""
	field.placeholder_text = "сохранён"
	saved.emit()


func _toggle_named(field: LineEdit, show: Button, config_key: String) -> void:
	if field.secret:
		if field.text.strip_edges() == "":
			field.text = _stored_key(config_key)
		field.secret = false
		show.text = UiStrings.HIDE_KEY
	else:
		field.secret = true
		show.text = UiStrings.SHOW_KEY


func _stored_key(config_key: String) -> String:
	var store := SettingsStore.load_current()
	if config_key == "inworld_api_key":
		return store.inworld_key
	if config_key == "inworld_stt_api_key":
		return store.inworld_stt_key
	return ""


func _ping_vendor(field: LineEdit, config_key: String) -> void:
	if _testing:
		return
	_testing = true
	_status.text = UiStrings.CHECKING
	var typed := field.text.strip_edges()
	var key := typed if typed != "" else _stored_key(config_key)
	if key == "":
		_status.text = UiStrings.NEED_KEY
		_testing = false
		return
	SettingsStore.save_value("llm", config_key, key)
	field.text = ""
	field.placeholder_text = "сохранён"
	var url := "https://api.eu.inworld.ai/tts/v1/voices?filter=language%3Dru"
	var header := "Authorization: Basic %s" % key
	var http := HTTPRequest.new()
	add_child(http)
	var headers := PackedStringArray()
	headers.append(header)
	var err := http.request(url, headers, HTTPClient.METHOD_GET)
	if err != OK:
		_status.text = UiStrings.NO_LINK
		http.queue_free()
		_testing = false
		return
	var result: Array = await http.request_completed
	http.queue_free()
	var code := int(result[1]) if result.size() > 1 else 0
	if code >= 200 and code < 300:
		_status.text = "Список голосов Inworld доступен."
	elif code == 401 or code == 403:
		_status.text = UiStrings.NEED_KEY_SETTINGS
	else:
		_status.text = UiStrings.NO_LINK
	_testing = false
	saved.emit()


func _save_deepseek_quietly() -> void:
	var typed := _deepseek.text.strip_edges()
	if typed == "":
		return
	if typed == SettingsStore.load_current().deepseek_key.strip_edges():
		return
	SettingsStore.save_value("llm", "deepseek_api_key", typed)
	saved.emit()


func _save_key_quietly() -> void:
	var typed := _key.text.strip_edges()
	if typed == "":
		return
	var store := SettingsStore.load_current()
	if typed == store.api_key.strip_edges():
		return
	SettingsStore.save_value("llm", "api_key", typed)
	saved.emit()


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


func _on_developer(pressed: bool) -> void:
	SettingsStore.save_value("llm", "developer", pressed)
	_developer_body.visible = pressed
	_paint_spend()
	saved.emit()


func _test_connection() -> void:
	if _testing:
		return
	_testing = true
	_status.text = UiStrings.CHECKING
	var store := SettingsStore.load_current()
	var deepseek := store.provider == "deepseek"
	var typed := (_deepseek.text if deepseek else _key.text).strip_edges()
	var key := typed if typed != "" else (store.deepseek_key if deepseek else store.api_key).strip_edges()
	if store.provider != "mock" and key == "":
		_status.text = UiStrings.NEED_DEEPSEEK if deepseek else UiStrings.NEED_KEY_SETTINGS
		_testing = false
		return
	SettingsStore.save_value("llm", "deepseek_api_key" if deepseek else "api_key", key)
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
