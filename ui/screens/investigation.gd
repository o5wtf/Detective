extends Control
## Экран расследования: три колонки, лента, улики и блокнот для чтения.

signal menu_pressed
signal briefing_pressed
signal settings_pressed
signal solved

## Ширины для Pad 7 лёжа (около 1280×853). Вместе с доской (минимум 370) три колонки
## помещаются и на узком альбомном экране около 1000 точек. UI_V2 §5.1, §14.
const PEOPLE_WIDTH := 240.0
const SIDE_WIDTH := 340.0

var _body: HBoxContainer
var _people: VBoxContainer
var _list: VBoxContainer
var _chat: VBoxContainer
var _right: VBoxContainer
var _tabs: HBoxContainer
var _side_body: Control
var _feed_scroll: ScrollContainer
var _feed: VBoxContainer
var _timing: Label
var _tension: Label
var _field: ChatInput
var _send: Button
var _news: Button
var _header: Label
var _mute: Label
var _drawer: Control
var _drawer_bar: HBoxContainer
var _drawer_host: Control
var _panels: Button
var _menu: Control
var _card: Control
var _card_title: Label
var _card_role: Label
var _card_text: Label
var _accuse: Control
var _evidence_card: Control
var _evidence_kind: Label
var _evidence_title: Label
var _evidence_text: Label
var _evidence_mentions: Label
var _evidence_present: Button
var _evidence_picker: Control
var _statement_picker: Control
var _inconsistency_picker: Control
var _notice: Control
var _slot_left := ""
var _slot_right := ""
var _pair_message := ""
var _collapsed := {}
const SHOW_RECORD_NOTE := false
var _notice_text: Label
var _open_evidence_id := ""
var _side_scroll: ScrollContainer
var _wide := true
var _tab := "evidence"
var _stick := true
var _pinning := false
var _keyboard := -1
var _board: TimeBoardView
var _board_button: Button
var _board_dot: Label
var _board_open := false
var _board_snap: Dictionary = {}
var _mic: Button
var _mic_level: ProgressBar
var _mic_state: Label
var _mic_hint: Label
var _talk: PushToTalk
var _hands: HandsFreeListen
var _mic_retry: Button
var _stt: SttBackend
var _mic_input: MicInput
var _access: MicAccess
var _meter := LevelMeter.new()
var _space_down := false
var _button_down := false
var _arm_token := 0
var _limit_busy := false
var _hint_left := 0.0
var _mic_unfocused := false
var _mic_app_paused := false
var _mic_echo_until := 0
var _denied_once := false
var _view_size := Vector2.ZERO
var _hot_style: StyleBoxFlat


func _ready() -> void:
	UiWidgets.fill(self)
	var backdrop := ColorRect.new()
	backdrop.color = NoirTheme.INK
	UiWidgets.fill(backdrop)
	add_child(backdrop)
	var margin := MarginContainer.new()
	margin.name = "SafeMargin"
	UiWidgets.fill(margin)
	add_child(margin)
	var column := VBoxContainer.new()
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_theme_constant_override("separation", 8)
	margin.add_child(column)
	column.add_child(_top_bar())
	_body = HBoxContainer.new()
	_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_body.add_theme_constant_override("separation", 12)
	column.add_child(_body)
	_build_people()
	_build_chat()
	_build_side()
	_build_drawer()
	_build_menu()
	_build_card()
	_build_accuse()
	_build_evidence_card()
	_build_notice()
	_build_evidence_picker()
	_build_statement_picker()
	_build_inconsistency_picker()
	_body.add_child(_people)
	_body.add_child(_chat)
	_body.add_child(_right)
	_board = TimeBoardView.new()
	_board.name = "TimeBoard"
	_board.visible = false
	_board.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_board.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_board.order_changed.connect(_save_board_order)
	_body.add_child(_board)
	if not Game.turn_settled.is_connected(_on_turn):
		Game.turn_settled.connect(_on_turn)
	if not Speaker.voice_line_changed.is_connected(_on_voice):
		Speaker.voice_line_changed.connect(_on_voice)
	Speaker.is_speaking.connect(_on_mic_playback)
	if Game.case_id != "":
		Game.ensure_greeting()
		_restore_field()
		_refresh(true)
	_sync_send()
	resized.connect(_apply_layout)
	call_deferred("_apply_layout")
	call_deferred("_warm_links")
	_field.call_deferred("grab_focus")
	if not get_viewport().size_changed.is_connected(_on_view_size):
		get_viewport().size_changed.connect(_on_view_size)


func _warm_links() -> void:
	var config := LLMConfig.load_settings()
	if HttpSession.maker.is_valid() or (config.provider == "deepseek" and config.deepseek_key != ""):
		HttpSession.warm_pool(self, HttpSession.WARM_POOL)
	if HttpSession.maker.is_valid() or config.inworld_key != "":
		await HttpSession.warm_pool(self, HttpSession.INWORLD_IDLE, InworldStt.HOST)


func _process(delta: float) -> void:
	var keyboard := _keyboard_height()
	if keyboard != _keyboard:
		_keyboard = keyboard
		_apply_safe(keyboard)
	_pump_mic(delta)


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_WM_WINDOW_FOCUS_OUT:
		_mic_unfocused = true
		_cancel_mic()
	elif what == NOTIFICATION_APPLICATION_FOCUS_IN or what == NOTIFICATION_WM_WINDOW_FOCUS_IN:
		_mic_unfocused = false
	elif what == NOTIFICATION_APPLICATION_PAUSED:
		_mic_app_paused = true
		_cancel_mic()
	elif what == NOTIFICATION_APPLICATION_RESUMED:
		_mic_app_paused = false
	elif what == NOTIFICATION_VISIBILITY_CHANGED and not is_visible_in_tree():
		_cancel_mic()


func _on_mic_playback(active: bool) -> void:
	if active:
		if _talk != null:
			_talk.cancel()
	else:
		# Дать звуку динамика и входному буферу затихнуть после конца реплики.
		_mic_echo_until = Time.get_ticks_msec() + 200
	if _hands != null:
		_hands.set_echo(true)


func _mic_echo() -> bool:
	return Speaker.speaking or Time.get_ticks_msec() < _mic_echo_until


func _on_view_size() -> void:
	var size := get_viewport().get_visible_rect().size
	if _view_size == Vector2.ZERO:
		_view_size = size
		return
	if size == _view_size:
		return
	_view_size = size
	_cancel_mic()


func consume_back() -> bool:
	if _statement_picker != null and _statement_picker.visible:
		_statement_picker.visible = false
		_focus_field()
		return true
	if _inconsistency_picker != null and _inconsistency_picker.visible:
		_inconsistency_picker.visible = false
		_focus_field()
		return true
	var note_popup := find_child("NotePopup", true, false) as Control
	if note_popup != null and note_popup.visible:
		note_popup.visible = false
		_focus_field()
		return true
	if _evidence_picker != null and _evidence_picker.visible:
		_evidence_picker.visible = false
		_focus_field()
		return true
	if _notice != null and _notice.visible:
		_notice.visible = false
		_focus_field()
		return true
	if _evidence_card != null and _evidence_card.visible:
		_evidence_card.visible = false
		_open_evidence_id = ""
		_focus_field()
		return true
	if _card != null and _card.visible:
		_card.visible = false
		_focus_field()
		return true
	if _accuse != null and _accuse.visible:
		_accuse.visible = false
		_focus_field()
		return true
	if _menu != null and _menu.visible:
		_menu.visible = false
		_focus_field()
		return true
	if _board != null and _board.consume_popup():
		_focus_board()
		return true
	if _drawer != null and _drawer.visible:
		_drawer.visible = false
		_focus_field()
		return true
	if _board_open:
		_close_board()
		return true
	open_menu()
	return true


func open_menu() -> void:
	if _menu != null:
		_menu.visible = true


func _input(event: InputEvent) -> void:
	if not (event is InputEventKey) or not is_visible_in_tree():
		return
	var key := event as InputEventKey
	if _take_mic_key(key):
		return
	if not key.pressed or key.echo:
		return
	if key.ctrl_pressed and not key.alt_pressed and not key.shift_pressed:
		if _dialog_open():
			get_viewport().set_input_as_handled()
			return
		if key.keycode == KEY_UP:
			_shift_person(-1)
			get_viewport().set_input_as_handled()
		elif key.keycode == KEY_DOWN:
			_shift_person(1)
			get_viewport().set_input_as_handled()
		elif key.keycode == KEY_1 or key.keycode == KEY_KP_1:
			_show_tab("evidence")
			get_viewport().set_input_as_handled()
		elif key.keycode == KEY_2 or key.keycode == KEY_KP_2:
			_show_tab("notebook")
			get_viewport().set_input_as_handled()
		elif key.keycode == KEY_3 or key.keycode == KEY_KP_3:
			_toggle_board()
			get_viewport().set_input_as_handled()
		elif _board_open and (key.keycode == KEY_EQUAL or key.keycode == KEY_KP_ADD):
			_board.zoom_in()
			get_viewport().set_input_as_handled()
		elif _board_open and (key.keycode == KEY_MINUS or key.keycode == KEY_KP_SUBTRACT):
			_board.zoom_out()
			get_viewport().set_input_as_handled()
		elif _board_open and (key.keycode == KEY_0 or key.keycode == KEY_KP_0):
			_board.fit_view()
			get_viewport().set_input_as_handled()
		return
	if _board_open and not _dialog_open() and _board.handle_key(key):
		get_viewport().set_input_as_handled()


func _top_bar() -> HBoxContainer:
	var bar := HBoxContainer.new()
	bar.add_theme_constant_override("separation", 8)
	var title := Label.new()
	title.name = "CaseTitle"
	title.text = Game.case_title
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	title.autowrap_mode = TextServer.AUTOWRAP_OFF
	title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	title.add_theme_font_size_override("font_size", 26)
	title.add_theme_color_override("font_color", NoirTheme.PAPER)
	var serif := NoirTheme.serif()
	if serif != null:
		title.add_theme_font_override("font", serif)
	bar.add_child(title)
	_board_button = UiWidgets.button(UiStrings.TIME_BOARD, "TimeBoardButton")
	_board_button.tooltip_text = UiStrings.TIME_BOARD_HINT
	_board_button.pressed.connect(_toggle_board)
	_board_dot = Label.new()
	_board_dot.name = "BoardFresh"
	_board_dot.text = " ●"
	_board_dot.visible = false
	_board_dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_board_dot.add_theme_color_override("font_color", NoirTheme.GOLD)
	_board_button.add_child(_board_dot)
	bar.add_child(_board_button)
	var accuse := UiWidgets.button(UiStrings.ACCUSE, "AccuseButton")
	accuse.pressed.connect(_open_accuse)
	bar.add_child(accuse)
	_panels = UiWidgets.button(UiStrings.PANELS, "PanelsButton")
	_panels.visible = false
	_panels.pressed.connect(func() -> void: _show_tab("people"))
	bar.add_child(_panels)
	var menu := UiWidgets.button(UiStrings.MENU, "MenuButton")
	menu.tooltip_text = UiStrings.MENU_HINT
	menu.pressed.connect(open_menu)
	bar.add_child(menu)
	return bar


func _build_people() -> void:
	_people = VBoxContainer.new()
	_people.name = "PeopleColumn"
	_people.custom_minimum_size = Vector2(PEOPLE_WIDTH, 0)
	_people.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_people.add_theme_constant_override("separation", 8)
	var heading := Label.new()
	heading.name = "PeopleHeading"
	heading.text = UiStrings.PEOPLE
	heading.add_theme_color_override("font_color", NoirTheme.MUTED)
	_people.add_child(heading)
	_list = VBoxContainer.new()
	_list.name = "PeopleList"
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list.add_theme_constant_override("separation", 6)
	var scroll := UiWidgets.scrolling(_list)
	_people.add_child(scroll)


func _build_chat() -> void:
	_chat = VBoxContainer.new()
	_chat.name = "ChatColumn"
	_chat.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_chat.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_chat.add_theme_constant_override("separation", 8)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 8)
	_header = Label.new()
	_header.name = "HeaderLabel"
	_header.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_header.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_header.autowrap_mode = TextServer.AUTOWRAP_OFF
	_header.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_header.gui_input.connect(_on_header_click)
	head.add_child(_header)
	_mute = Label.new()
	_mute.name = "VoiceMute"
	_mute.text = UiStrings.VOICE_MUTE
	_mute.tooltip_text = UiStrings.VOICE_LIMIT
	_mute.visible = false
	_mute.mouse_filter = Control.MOUSE_FILTER_STOP
	head.add_child(_mute)
	var info := UiWidgets.button("ⓘ", "InfoButton")
	info.tooltip_text = "Карточка"
	info.pressed.connect(func() -> void: _open_card(Game.current_character_id()))
	head.add_child(info)
	_chat.add_child(head)
	var host := Control.new()
	host.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	host.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_chat.add_child(host)
	_feed = VBoxContainer.new()
	_feed.name = "Feed"
	_feed.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_feed.add_theme_constant_override("separation", 10)
	_feed_scroll = UiWidgets.scrolling(_feed)
	_feed_scroll.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	host.add_child(_feed_scroll)
	_feed_scroll.get_v_scroll_bar().value_changed.connect(_remember_scroll)
	_news = UiWidgets.button(UiStrings.NEWS_BELOW, "NewsButton")
	_news.visible = false
	_news.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_news.offset_top = -56
	_news.offset_bottom = -8
	_news.pressed.connect(func() -> void: _pin_bottom())
	host.add_child(_news)
	var actions := HBoxContainer.new()
	actions.name = "PresentActions"
	actions.add_theme_constant_override("separation", 8)
	var evidence := UiWidgets.button(UiStrings.EVIDENCE_ACTION, "PresentEvidenceButton")
	evidence.pressed.connect(_open_evidence_picker)
	actions.add_child(evidence)
	var statement := UiWidgets.button(UiStrings.STATEMENT_ACTION, "PresentStatementButton")
	statement.pressed.connect(_open_statement_picker)
	actions.add_child(statement)
	var inconsistency := UiWidgets.button(UiStrings.INCONSISTENCY_ACTION, "PresentInconsistencyButton")
	inconsistency.pressed.connect(_open_inconsistency_picker)
	actions.add_child(inconsistency)
	_chat.add_child(actions)
	var input := HBoxContainer.new()
	input.add_theme_constant_override("separation", 8)
	_field = ChatInput.new()
	_field.name = "QuestionField"
	input.add_child(_field)
	_field.submit_pressed.connect(_submit)
	_field.text_changed.connect(func() -> void: _sync_send())
	_mic = UiWidgets.button("🎤", "MicButton")
	_mic.tooltip_text = UiStrings.MIC_PUSH
	_mic.focus_mode = Control.FOCUS_NONE
	_mic.custom_minimum_size = Vector2(64, 48)
	_mic.button_down.connect(_on_mic_down)
	_mic.button_up.connect(_on_mic_up)
	input.add_child(_mic)
	_mic_state = UiWidgets.label("", "MicState")
	_mic_state.add_theme_color_override("font_color", NoirTheme.MUTED)
	_mic_state.visible = false
	input.add_child(_mic_state)
	_mic_level = ProgressBar.new()
	_mic_level.name = "MicLevel"
	_mic_level.min_value = 0.0
	_mic_level.max_value = 1.0
	_mic_level.step = 0.01
	_mic_level.value = 0.0
	_mic_level.show_percentage = false
	_mic_level.visible = false
	_mic_level.custom_minimum_size = Vector2(72, 18)
	_mic_level.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	input.add_child(_mic_level)
	_stt = SttFactory.create()
	_stt.name = "CloudStt"
	add_child(_stt)
	_talk = PushToTalk.new()
	_talk.name = "PushToTalk"
	_talk.stt = _stt
	_talk.submit = _on_mic_submit
	_talk.hint_source = _stt_hint
	_talk.correct_names = _correct_names
	_talk.retry_visible.connect(_show_mic_retry)
	_talk.hint_changed.connect(_show_mic_hint)
	_talk.level_changed.connect(func(unit: float) -> void: _meter.push(unit))
	_talk.state_changed.connect(func(_state: String) -> void: _paint_mic())
	add_child(_talk)
	_hands = HandsFreeListen.new()
	_hands.name = "HandsFreeListen"
	_hands.stt = _stt
	_hands.submit = _on_mic_submit
	_hands.hint_source = _stt_hint
	_hands.correct_names = _correct_names
	_hands.retry_visible.connect(_show_mic_retry)
	_hands.hint_changed.connect(_show_mic_hint)
	_hands.level_changed.connect(func(unit: float) -> void: _meter.push(unit))
	_hands.state_changed.connect(func(_state: String) -> void: _paint_mic())
	add_child(_hands)
	_mic_input = MicInput.new()
	_mic_input.name = "MicCapture"
	add_child(_mic_input)
	_access = MicAccess.new()
	_access.name = "MicAccess"
	add_child(_access)
	_mic_hint = UiWidgets.label("", "MicHint")
	_mic_hint.add_theme_color_override("font_color", NoirTheme.MUTED)
	_mic_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_chat.add_child(_mic_hint)
	_mic_retry = UiWidgets.button(UiStrings.MIC_RETRY, "RetrySttButton")
	_mic_retry.hide()
	_mic_retry.pressed.connect(_retry_stt)
	_chat.add_child(_mic_retry)
	_timing = UiWidgets.label("", "TurnTimingLabel")
	_timing.add_theme_color_override("font_color", NoirTheme.MUTED)
	_timing.visible = false
	_chat.add_child(_timing)
	_tension = UiWidgets.label("", "TensionLabel")
	_tension.add_theme_color_override("font_color", NoirTheme.MUTED)
	_tension.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_tension.visible = false
	_chat.add_child(_tension)
	_send = UiWidgets.button(UiStrings.SEND, "SendButton")
	_send.tooltip_text = UiStrings.SEND_HINT
	_send.pressed.connect(_submit)
	input.add_child(_send)
	_chat.add_child(input)


func _build_side() -> void:
	_right = VBoxContainer.new()
	_right.name = "SideColumn"
	_right.custom_minimum_size = Vector2(SIDE_WIDTH, 0)
	_right.size_flags_horizontal = Control.SIZE_SHRINK_END
	_right.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_right.add_theme_constant_override("separation", 8)
	_tabs = HBoxContainer.new()
	_tabs.name = "SideTabs"
	_tabs.add_theme_constant_override("separation", 8)
	var evidence := UiWidgets.button(UiStrings.EVIDENCE, "EvidenceTab")
	evidence.tooltip_text = UiStrings.TAB_EVIDENCE_HINT
	evidence.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	evidence.pressed.connect(func() -> void: _show_tab("evidence"))
	_tabs.add_child(evidence)
	var notebook := UiWidgets.button(UiStrings.NOTEBOOK, "NotebookTab")
	notebook.tooltip_text = UiStrings.TAB_NOTEBOOK_HINT
	notebook.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	notebook.pressed.connect(func() -> void: _show_tab("notebook"))
	_tabs.add_child(notebook)
	_right.add_child(_tabs)
	_side_scroll = ScrollContainer.new()
	_side_scroll.name = "SideBody"
	_side_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_side_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_side_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_side_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_RESERVE
	_side_body = _side_scroll
	_right.add_child(_side_body)


func _build_drawer() -> void:
	_drawer = PanelContainer.new()
	_drawer.name = "Drawer"
	_drawer.visible = false
	_drawer.mouse_filter = Control.MOUSE_FILTER_STOP
	UiWidgets.fill(_drawer)
	add_child(_drawer)
	var box := VBoxContainer.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	box.add_theme_constant_override("separation", 8)
	_drawer.add_child(box)
	var margin := MarginContainer.new()
	margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	margin.size_flags_vertical = Control.SIZE_EXPAND_FILL
	margin.add_theme_constant_override("margin_left", 12)
	margin.add_theme_constant_override("margin_right", 12)
	margin.add_theme_constant_override("margin_top", 12)
	margin.add_theme_constant_override("margin_bottom", 12)
	box.add_child(margin)
	var inner := VBoxContainer.new()
	inner.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	inner.size_flags_vertical = Control.SIZE_EXPAND_FILL
	inner.add_theme_constant_override("separation", 8)
	margin.add_child(inner)
	_drawer_bar = HBoxContainer.new()
	_drawer_bar.add_theme_constant_override("separation", 8)
	var people := UiWidgets.button(UiStrings.PEOPLE, "DrawerPeople")
	people.pressed.connect(func() -> void: _show_tab("people"))
	_drawer_bar.add_child(people)
	var close := UiWidgets.button(UiStrings.TO_CHAT, "CloseDrawerButton")
	close.pressed.connect(func() -> void: _drawer.visible = false)
	_drawer_bar.add_child(close)
	inner.add_child(_drawer_bar)
	_drawer_host = MarginContainer.new()
	_drawer_host.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_drawer_host.size_flags_vertical = Control.SIZE_EXPAND_FILL
	inner.add_child(_drawer_host)


func _build_menu() -> void:
	_menu = _overlay("GameMenu")
	var box := _overlay_box(_menu, 420)
	var briefing := UiWidgets.button(UiStrings.BRIEFING, "BriefingButton")
	briefing.pressed.connect(func() -> void: briefing_pressed.emit())
	box.add_child(briefing)
	var settings := UiWidgets.button(UiStrings.SETTINGS, "SettingsButton")
	settings.pressed.connect(func() -> void: settings_pressed.emit())
	box.add_child(settings)
	var leave := UiWidgets.button(UiStrings.TO_MAIN_MENU, "ToMenuButton")
	leave.pressed.connect(func() -> void: menu_pressed.emit())
	box.add_child(leave)


func _build_card() -> void:
	_card = _overlay("CharacterCard")
	var box := _overlay_box(_card, 640)
	_card_title = _serif_label("", "CardTitle")
	box.add_child(_card_title)
	_card_role = Label.new()
	_card_role.name = "CardRole"
	_card_role.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_card_role.add_theme_color_override("font_color", NoirTheme.MUTED)
	box.add_child(_card_role)
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(0, 220)
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_card_text = Label.new()
	_card_text.name = "CardText"
	_card_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_card_text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_card_text)
	UiWidgets.follow_width(scroll, _card_text)
	box.add_child(scroll)
	var close := UiWidgets.button(UiStrings.CLOSE, "CardClose")
	close.pressed.connect(func() -> void: _card.visible = false)
	box.add_child(close)


func _build_accuse() -> void:
	var view := preload("res://ui/screens/accusation.gd").new() as AccusationView
	view.name = "Accusation"
	view.visible = false
	UiWidgets.fill(view)
	add_child(view)
	view.closed.connect(_close_accuse)
	view.solved.connect(func() -> void: solved.emit())
	_accuse = view


func _open_accuse() -> void:
	var view := _accuse as AccusationView
	if view == null:
		return
	move_child(view, get_child_count() - 1)
	view.open_view()


func _close_accuse() -> void:
	if _accuse == null:
		return
	_accuse.visible = false
	_focus_field()


func _overlay(node_name: String) -> Control:
	var layer := PanelContainer.new()
	layer.name = node_name
	layer.visible = false
	layer.mouse_filter = Control.MOUSE_FILTER_STOP
	UiWidgets.fill(layer)
	add_child(layer)
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.45)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	UiWidgets.fill(dim)
	layer.add_child(dim)
	return layer


func _overlay_box(layer: Control, width: float) -> VBoxContainer:
	var center := CenterContainer.new()
	UiWidgets.fill(center)
	layer.add_child(center)
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(width, 0)
	center.add_child(panel)
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 20)
	margin.add_theme_constant_override("margin_right", 20)
	margin.add_theme_constant_override("margin_top", 16)
	margin.add_theme_constant_override("margin_bottom", 16)
	panel.add_child(margin)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 12)
	margin.add_child(box)
	return box


func _serif_label(text: String, node_name: String) -> Label:
	var label := Label.new()
	label.name = node_name
	label.text = text
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_font_size_override("font_size", 26)
	label.add_theme_color_override("font_color", NoirTheme.GOLD)
	var serif := NoirTheme.serif()
	if serif != null:
		label.add_theme_font_override("font", serif)
	return label


func _refresh(pin: bool) -> void:
	_fill_people()
	_fill_header()
	_refresh_feed(pin)
	_fill_timing()
	_fill_tension()
	_fill_side()
	_mark_tabs()
	_sync_actions()
	_sync_board()


func _fill_timing() -> void:
	if _timing == null:
		return
	var line := Game.developer_timing_line()
	_timing.text = line
	_timing.visible = line != "" and SettingsStore.load_current().developer


func _fill_tension() -> void:
	if _tension == null:
		return
	var line := Game.tension_line()
	_tension.text = line
	_tension.visible = line != "" and SettingsStore.load_current().developer


func _fill_people() -> void:
	for child in _list.get_children():
		child.free()
	for person in Game.people():
		if not (person is Dictionary):
			continue
		var body: Dictionary = person
		var id := str(body.get("id", ""))
		var line := HBoxContainer.new()
		line.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		line.add_theme_constant_override("separation", 6)
		var button := Button.new()
		button.name = "Person_%s" % id
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.custom_minimum_size = Vector2(0, 64)
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		button.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		var emotion := UiStrings.emotion_word(str(body.get("emotion", "")), str(body.get("gender", "male")))
		button.text = "%s\n%s · %s" % [str(body.get("name", id)), str(body.get("role", "")), emotion]
		UiWidgets.fit_text_height(button)
		if body.get("current") == true:
			_mark_current(button)
		button.pressed.connect(_on_person.bind(id))
		line.add_child(button)
		var info := UiWidgets.button("ⓘ", "Info_%s" % id)
		info.pressed.connect(_open_card.bind(id))
		line.add_child(info)
		_list.add_child(line)


func _mark_current(button: Button) -> void:
	var box := StyleBoxFlat.new()
	box.bg_color = NoirTheme.BUTTON_HOVER
	box.border_color = NoirTheme.GOLD
	box.set_border_width_all(1)
	box.border_width_left = 3
	box.set_corner_radius_all(6)
	box.content_margin_left = 10
	box.content_margin_top = 8
	box.content_margin_right = 8
	box.content_margin_bottom = 8
	button.add_theme_stylebox_override("normal", box)
	button.add_theme_stylebox_override("hover", box)
	button.add_theme_stylebox_override("pressed", box)
	button.add_theme_color_override("font_color", NoirTheme.PAPER)


func _fill_header() -> void:
	var current := _current_person()
	if current.is_empty():
		_header.text = ""
		return
	var emotion := UiStrings.emotion_word(str(current.get("emotion", "")), str(current.get("gender", "male")))
	_header.text = "%s · %s · %s" % [str(current.get("name", "")), str(current.get("role", "")), emotion]
	if _mute != null:
		_mute.visible = SettingsStore.load_current().voice_enabled and VoiceBudget.blocked()


func _current_person() -> Dictionary:
	for person in Game.people():
		if person is Dictionary and (person as Dictionary).get("current") == true:
			return person
	return {}


func _refresh_feed(pin: bool) -> void:
	for child in _feed.get_children():
		# ▶ может обновить ленту из собственного сигнала pressed.
		_feed.remove_child(child)
		child.queue_free()
	for entry in Game.log_lines():
		if entry is Dictionary:
			_add_entry(entry)
	if bool(Game.pending.get("typing", false)):
		var said := str(Game.pending.get("player", "")).strip_edges()
		if said != "":
			_bubble(said, true, "")
		_add_typing()
	elif str(Game.pending.get("notice", "")).strip_edges() != "":
		_add_turn_notice()
	if pin or _stick:
		_pin_bottom()
	else:
		_news.visible = true


func _add_typing() -> void:
	var row := HBoxContainer.new()
	row.name = "TypingRow"
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_theme_constant_override("separation", 8)
	var bubble := PanelContainer.new()
	bubble.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bubble.add_theme_stylebox_override("panel", _bubble_style(false))
	var line := _wrap(UiStrings.TYPING)
	line.name = "TypingLabel"
	bubble.add_child(line)
	row.add_child(bubble)
	var cancel := UiWidgets.button(UiStrings.CANCEL_TURN, "CancelTurnButton")
	cancel.pressed.connect(func() -> void: Game.cancel_turn())
	row.add_child(cancel)
	_feed.add_child(row)


func _add_turn_notice() -> void:
	var note := _wrap(str(Game.pending.get("notice", "")))
	note.name = "TurnNotice"
	note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	note.add_theme_color_override("font_color", NoirTheme.MUTED)
	_feed.add_child(note)
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 8)
	if Game.pending.get("retry") == true:
		var retry := UiWidgets.button(UiStrings.RETRY, "RetryTurnButton")
		retry.pressed.connect(_retry_turn)
		row.add_child(retry)
	if Game.pending.get("settings") == true:
		var settings := UiWidgets.button(UiStrings.SETTINGS, "TurnSettingsButton")
		settings.pressed.connect(func() -> void: settings_pressed.emit())
		row.add_child(settings)
	if row.get_child_count() > 0:
		_feed.add_child(row)


func _add_entry(entry: Dictionary) -> void:
	var kind := str(entry.get("kind", ""))
	var text := str(entry.get("text", ""))
	if text == "":
		return
	if kind == "player":
		_bubble(text, true, "")
	elif kind == "reply":
		_bubble(text, false, ReplyCheck.shown_remark(str(entry.get("remark", ""))), entry)
	else:
		var note := _wrap(text)
		note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		note.add_theme_font_size_override("font_size", _center_note_size())
		if kind == "lie_broken":
			note.add_theme_color_override("font_color", NoirTheme.GOLD)
		else:
			note.add_theme_color_override("font_color", NoirTheme.MUTED)
		_feed.add_child(note)


func _bubble(text: String, player: bool, remark: String, entry: Dictionary = {}) -> void:
	var row := HBoxContainer.new()
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var gap := Control.new()
	gap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	gap.size_flags_stretch_ratio = 0.28
	gap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var bubble := PanelContainer.new()
	bubble.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bubble.size_flags_stretch_ratio = 0.72
	bubble.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bubble.add_theme_stylebox_override("panel", _bubble_style(player))
	var box := VBoxContainer.new()
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_theme_constant_override("separation", 4)
	var line := _wrap(text)
	if player:
		line.add_theme_color_override("font_color", NoirTheme.INK)
	box.add_child(line)
	if remark.strip_edges() != "":
		var aside := _wrap(remark)
		aside.add_theme_color_override("font_color", NoirTheme.MUTED)
		var italic := NoirTheme.italic()
		if italic != null:
			aside.add_theme_font_override("font", italic)
		box.add_child(aside)
	if not player and SHOW_RECORD_NOTE:
		var note := UiWidgets.button(UiStrings.RECORD_NOTE, "RecordNoteButton")
		note.pressed.connect(_ask_note.bind(text))
		box.add_child(note)
	if not player and SettingsStore.load_current().voice_enabled:
		box.add_child(_voice_button(text, entry))
	bubble.add_child(box)
	if player:
		row.add_child(gap)
		row.add_child(bubble)
	else:
		row.add_child(bubble)
		row.add_child(gap)
	_feed.add_child(row)


## Реплики ленты берут размер темы (16, на Android 18) и «Размер текста».
## Пометки по центру на 3 пункта мельче, но не ниже 14. UI_V2 §14.
func _center_note_size() -> int:
	var base := 18
	if theme != null and theme.default_font_size > 0:
		base = theme.default_font_size
	return maxi(14, base - 3)


func _wrap(text: String) -> Label:
	var label := Label.new()
	label.text = text
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.custom_minimum_size.x = 220
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return label


func _bubble_style(player: bool) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = NoirTheme.GOLD if player else NoirTheme.PANEL
	box.set_corner_radius_all(8)
	box.content_margin_left = 12
	box.content_margin_top = 8
	box.content_margin_right = 12
	box.content_margin_bottom = 8
	return box


func _on_voice() -> void:
	_fill_header()
	if is_inside_tree():
		_refresh(false)


func _voice_button(text: String, entry: Dictionary) -> Button:
	var style := str(entry.get("speech", ""))
	var voice := str(InworldVoices.resolve(Game._character_dict(Game.current_character_id())).id)
	var line_id := str(entry.get("vid", ""))
	if line_id == "":
		line_id = "replay:%d" % text.hash()
	var playing := line_id != "" and Speaker.playing_id() == line_id
	var button := UiWidgets.button(UiStrings.VOICE_STOP_MARK if playing else UiStrings.VOICE_PLAY, "VoiceButton")
	button.tooltip_text = UiStrings.VOICE_RETRY
	if playing:
		button.pressed.connect(func() -> void: Speaker.stop_and_clear(false))
	else:
		button.disabled = not Speaker.can_play(text, voice, style)
		button.pressed.connect(func() -> void:
			Speaker.stop_and_clear(false)
			Speaker.speak_line(line_id if line_id != "" else "replay", text, voice, style)
		)
	return button


func _on_person(character_id: String) -> void:
	if Game.is_busy:
		return
	var changed := character_id != Game.current_character_id()
	if changed:
		_cancel_mic()
		Speaker.stop_and_clear(false)
	if not Game.select_character(character_id):
		return
	if changed and _board_open:
		_close_board()
	if not _wide:
		_drawer.visible = false
	call_deferred("_refresh", true)


func _on_header_click(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mouse := event as InputEventMouseButton
		if mouse.pressed and mouse.button_index == MOUSE_BUTTON_LEFT:
			_open_card(Game.current_character_id())


func _open_card(character_id: String) -> void:
	var person := {}
	for item in Game.people():
		if item is Dictionary and str((item as Dictionary).get("id", "")) == character_id:
			person = item
			break
	if person.is_empty():
		return
	_card_title.text = str(person.get("name", ""))
	_card_role.text = str(person.get("role", ""))
	var appearance := str(person.get("appearance", "")).strip_edges()
	var behavior := str(person.get("behavior", "")).strip_edges()
	_card_text.text = "%s\n\n%s" % [appearance, behavior]
	_card.visible = true


func _ask_note(reply: String) -> void:
	var popup := find_child("NotePopup", true, false) as PanelContainer
	if popup == null:
		popup = PanelContainer.new()
		popup.name = "NotePopup"
		popup.set_anchors_preset(Control.PRESET_CENTER)
		popup.custom_minimum_size = Vector2(420, 160)
		var box := VBoxContainer.new()
		box.add_theme_constant_override("separation", 8)
		var title := UiWidgets.label(UiStrings.NOTE_PROMPT, "NotePrompt")
		box.add_child(title)
		var field := LineEdit.new()
		field.name = "NoteField"
		box.add_child(field)
		var row := HBoxContainer.new()
		var save := UiWidgets.button(UiStrings.RECORD_NOTE, "SaveNoteButton")
		save.pressed.connect(_save_note)
		var cancel := UiWidgets.button(UiStrings.BACK, "CancelNoteButton")
		cancel.pressed.connect(func() -> void: popup.visible = false)
		row.add_child(save)
		row.add_child(cancel)
		box.add_child(row)
		popup.add_child(box)
		add_child(popup)
	popup.set_meta("reply", reply)
	var field := popup.find_child("NoteField", true, false) as LineEdit
	if field != null:
		field.text = ""
	popup.visible = true


func _save_note() -> void:
	var popup := find_child("NotePopup", true, false) as PanelContainer
	if popup == null:
		return
	var field := popup.find_child("NoteField", true, false) as LineEdit
	var note := "" if field == null else field.text
	var reply := str(popup.get_meta("reply", ""))
	popup.visible = false
	_show_notice(Game.record_manual_note(Game.current_character_id(), note, reply))


func _submit() -> bool:
	var text := _field.text
	var stick := _stick
	if not Game.submit_line(text):
		return false
	_cancel_mic()
	var typing := bool(Game.pending.get("typing", false))
	var restore := str(Game.pending.get("restore", ""))
	if typing or restore == "":
		_field.text = ""
	_sync_send()
	_stick = stick
	_refresh(false)
	return true


func _on_turn() -> void:
	_restore_field()
	_sync_send()
	if is_inside_tree():
		_refresh(false)


func _restore_field() -> void:
	if _field == null:
		return
	if str(Game.pending.get("notice", "")).strip_edges() == "":
		return
	var restore := str(Game.pending.get("restore", ""))
	if restore != "" and not bool(Game.pending.get("typing", false)) and _field.text.strip_edges() == "":
		_field.text = restore


func _retry_turn() -> void:
	var action: Dictionary = Game.pending.get("action", {}) if Game.pending.get("action") is Dictionary else {}
	var text := str(Game.pending.get("restore", ""))
	var wav := PackedByteArray()
	var stored: Variant = Game.pending.get("wav", PackedByteArray())
	if stored is PackedByteArray:
		wav = stored
	var spoken := bool(Game.pending.get("spoken", false))
	Game.pending = {}
	if not Game.apply_turn(action, text, wav, spoken):
		_refresh(false)
		return
	var typing := bool(Game.pending.get("typing", false))
	if typing or str(Game.pending.get("restore", "")) == "":
		_field.text = ""
	_sync_send()
	_refresh(false)


func _sync_send() -> void:
	if _send == null or _field == null:
		return
	_send.disabled = _field.text.strip_edges() == "" or Game.is_busy


func _sync_actions() -> void:
	var busy := Game.is_busy
	var evidence := find_child("PresentEvidenceButton", true, false) as Button
	var statement := find_child("PresentStatementButton", true, false) as Button
	var inconsistency := find_child("PresentInconsistencyButton", true, false) as Button
	if evidence != null:
		evidence.disabled = busy
	if statement != null:
		statement.disabled = busy
	if inconsistency != null:
		inconsistency.disabled = busy
	if _evidence_present != null:
		_evidence_present.disabled = busy
	_paint_mic()


func _take_mic_key(key: InputEventKey) -> bool:
	if SettingsStore.mic_key_code() == KEY_SPACE:
		return _take_space(key)
	return _take_bound_key(key)


func _take_bound_key(key: InputEventKey) -> bool:
	if not _matches_bound_key(key):
		return false
	var store := SettingsStore.load_current()
	if not store.mic_enabled or store.mic_mode == "hands_free":
		return false
	if _board_open and not _dialog_open():
		get_viewport().set_input_as_handled()
		return true
	if _dialog_open():
		return false
	if key.echo:
		if _space_down or _button_down:
			get_viewport().set_input_as_handled()
			return true
		return false
	if not key.pressed:
		if not _space_down:
			return false
		get_viewport().set_input_as_handled()
		_unwant_hold(true)
		return true
	get_viewport().set_input_as_handled()
	if _bound_starts_mic():
		_want_hold(true)
	return true


func _matches_bound_key(key: InputEventKey) -> bool:
	var code := SettingsStore.mic_key_code()
	if code == KEY_SPACE or key.keycode != code:
		return false
	if code == KEY_CTRL or code == KEY_ALT or code == KEY_SHIFT or code == KEY_META:
		return true
	return not key.ctrl_pressed and not key.alt_pressed and not key.shift_pressed and not key.meta_pressed


func _bound_starts_mic() -> bool:
	if _hands_free():
		return false
	return _mic_allowed()


func _take_space(key: InputEventKey) -> bool:
	if key.keycode != KEY_SPACE or key.ctrl_pressed or key.alt_pressed or key.meta_pressed:
		return false
	if _board_open and not _dialog_open():
		get_viewport().set_input_as_handled()
		return true
	if _dialog_open():
		var owner := get_viewport().gui_get_focus_owner()
		if owner is Button or owner == _field:
			get_viewport().set_input_as_handled()
			return true
		return false
	if key.echo:
		if _space_down or _button_down or _space_starts_mic():
			get_viewport().set_input_as_handled()
			return true
		return false
	if not key.pressed:
		if not _space_down:
			return false
		get_viewport().set_input_as_handled()
		_unwant_hold(true)
		return true
	var focus := get_viewport().gui_get_focus_owner()
	if focus is Button:
		get_viewport().set_input_as_handled()
		if _space_starts_mic():
			_want_hold(true)
		return true
	if _space_starts_mic():
		get_viewport().set_input_as_handled()
		_want_hold(true)
		return true
	return false


func _space_starts_mic() -> bool:
	if SettingsStore.mic_key_code() != KEY_SPACE:
		return false
	if _hands_free():
		return false
	if not _mic_allowed():
		return false
	if _field == null or _field.text.strip_edges() != "":
		return false
	var focus := get_viewport().gui_get_focus_owner()
	if focus is LineEdit:
		return false
	if focus is TextEdit and focus != _field:
		return false
	return true


func _mic_allowed() -> bool:
	if _mic_unfocused or _mic_app_paused:
		return false
	if not SettingsStore.load_current().mic_enabled:
		return false
	if Game.is_busy:
		return false
	if _dialog_open() or _board_open:
		return false
	return is_visible_in_tree()


func _want_hold(from_space: bool) -> void:
	if from_space:
		_space_down = true
	else:
		_button_down = true
	_begin_mic()


func _unwant_hold(from_space: bool) -> void:
	if from_space:
		_space_down = false
	else:
		_button_down = false
	if _space_down or _button_down:
		return
	_release_mic()


func _on_mic_down() -> void:
	if _hands_free():
		_on_hands_button()
		return
	_want_hold(false)


func _on_mic_up() -> void:
	if _hands_free():
		return
	_unwant_hold(false)


func _on_hands_button() -> void:
	if _hands == null or not _mic_allowed():
		return
	if _access != null and not _access.allowed():
		var ok: bool = await _arm_mic()
		if not ok:
			return
		_paint_mic()
		return
	_hands.toggle_pause()
	_paint_mic()


func _begin_mic() -> void:
	if _talk != null and (_talk._holding or _talk.locked):
		return
	_arm_token += 1
	var token := _arm_token
	var ok: bool = await _arm_mic()
	if token != _arm_token:
		return
	if not ok or not (_space_down or _button_down):
		return
	if _talk == null or not _mic_allowed():
		_space_down = false
		_button_down = false
		return
	_talk.enabled = true
	_talk.screen_active = true
	_talk.character_busy = false
	if not _talk.press():
		_space_down = false
		_button_down = false
		_paint_mic()
		return
	Speaker.stop_and_clear(false)
	_mic_input.begin_hold()
	_paint_mic()


func _arm_mic() -> bool:
	if _access == null or _mic_input == null:
		_show_mic_hint(UiStrings.MIC_UNAVAILABLE)
		return false
	var granted: bool = await _access.ensure()
	if not granted:
		_show_mic_hint(UiStrings.MIC_ANDROID if _denied_once else UiStrings.MIC_DENIED)
		_denied_once = true
		return false
	if not MicAccess.start_if_allowed(_access, _mic_input):
		_show_mic_hint(UiStrings.MIC_UNAVAILABLE)
		return false
	return true


func _release_mic() -> void:
	if _talk == null:
		return
	await _talk.release(false)
	_paint_mic()


func _release_limited() -> void:
	if _limit_busy or _talk == null:
		return
	_limit_busy = true
	_space_down = false
	_button_down = false
	await _talk.release(true)
	_limit_busy = false
	_paint_mic()


func _cancel_mic() -> void:
	_arm_token += 1
	_space_down = false
	_button_down = false
	_show_mic_retry(false)
	if _talk != null and (_talk._holding or _talk._tailing or _talk.state_name == PushToTalk.STATE_RECOGNIZING):
		_talk.cancel()
	if _hands != null and _hands.enabled:
		_hands.stop()
	_paint_mic()


func _on_mic_submit(text: String) -> void:
	var said := text.strip_edges()
	if said == "":
		return
	Game.submit_spoken(said, _hands.timing_id if _hands_free() else _talk.timing_id)


func _hands_free() -> bool:
	return SettingsStore.load_current().mic_mode == "hands_free"


func _stt_hint() -> String:
	var state: Dictionary = Game.state if Game.state is Dictionary else {}
	var who := Game.current_character_id()
	var last := ""
	var lines := ActorPrompt.own_lines(state, who, 1)
	if not lines.is_empty():
		last = str(lines[lines.size() - 1])
	return SttHint.build(Game.case_data, state, who, last)


func _correct_names(text: String) -> String:
	return SttNameCorrect.correct_current(text)


func _show_mic_retry(show_button: bool) -> void:
	if _mic_retry != null:
		_mic_retry.visible = show_button and _stt is InworldStt


func _retry_stt() -> void:
	if not _mic_allowed() or Speaker.speaking:
		return
	if _hands_free():
		await _hands.retry()
	else:
		await _talk.retry()


func _show_mic_hint(text: String) -> void:
	if _mic_hint == null:
		return
	_mic_hint.text = text
	_hint_left = 2.5 if text.strip_edges() != "" else 0.0


func _pump_mic(delta: float) -> void:
	if _hint_left > 0.0:
		_hint_left = maxf(_hint_left - delta, 0.0)
		if _hint_left == 0.0 and _mic_hint != null:
			_mic_hint.text = ""
	var hands := _hands_free()
	var live := is_visible_in_tree() and not (_mic_unfocused or _mic_app_paused or _dialog_open() or _board_open)
	var store := SettingsStore.load_current()
	if _talk != null:
		if _talk.enabled and (hands or not store.mic_enabled):
			_talk.cancel()
		_talk.enabled = store.mic_enabled and not hands
		_talk.screen_active = live and not hands
		_talk.character_busy = Game.is_busy or Speaker.speaking
	if _hands != null:
		var was_on := _hands.enabled and _hands.screen_active
		_hands.enabled = store.mic_enabled and hands
		_hands.screen_active = live and hands
		_hands.set_pause_ms(store.mic_pause_ms)
		var playing := _mic_echo()
		_hands.set_echo(playing)
		_hands.set_output_lock(hands and (Game.is_busy or playing))
		if was_on and not (_hands.enabled and _hands.screen_active):
			_hands.stop()
	if _mic_input == null:
		_paint_mic()
		return
	if hands:
		_pump_hands(delta)
	else:
		_pump_talk(delta)
	_paint_mic()


func _pump_talk(delta: float) -> void:
	if _talk == null:
		return
	if not _mic_allowed() and (_talk._holding or _talk._tailing):
		_cancel_mic()
		return
	var pcm := _mic_input.read_pcm()
	if _mic_echo():
		return
	if _talk.state_name == PushToTalk.STATE_LISTENING:
		_mic_input.observe_hold(pcm, delta * 1000.0)
	var status := _talk.push_pcm(pcm)
	if status == "limit":
		_release_limited()
	if _meter.advance(delta) and _mic_level != null and _mic_level.visible:
		_mic_level.value = _meter.shown


func _pump_hands(delta: float) -> void:
	if _hands == null or not _hands.enabled:
		return
	var quiet := _hands.paused or _hands.echo or _hands.output_lock or _hands.locked
	if _hands.screen_active and not quiet and _access != null and _access.allowed():
		MicAccess.start_if_allowed(_access, _mic_input)
	_hands.push_pcm(_mic_input.read_pcm())
	if _meter.advance(delta) and _mic_level != null and _mic_level.visible:
		_mic_level.value = _meter.shown


func _paint_mic() -> void:
	if _mic == null:
		return
	var hands := _hands_free()
	var listening := hands and _hands != null and _hands.enabled and not _hands.paused and not _hands.echo and not _hands.output_lock and not _hands.locked
	var hot := listening or (not hands and _talk != null and _talk.state_name == PushToTalk.STATE_LISTENING)
	if _mic_state != null:
		_mic_state.visible = hands and not _board_open
		if hands and _hands != null:
			_mic_state.text = UiStrings.MIC_HF_BOARD if _board_open else _hands.label()
		else:
			_mic_state.text = ""
	_paint_board_pause(hands)
	_mic.tooltip_text = UiStrings.MIC_HANDS_BUTTON if hands else UiStrings.MIC_PUSH
	if _mic_level != null:
		_mic_level.visible = hot
	if hot:
		_mic.add_theme_color_override("font_color", NoirTheme.GOLD)
		if _hot_style == null:
			_hot_style = StyleBoxFlat.new()
			_hot_style.bg_color = NoirTheme.INK
			_hot_style.border_color = NoirTheme.GOLD
			_hot_style.set_border_width_all(2)
			_hot_style.set_corner_radius_all(6)
			_hot_style.content_margin_left = 8
			_hot_style.content_margin_right = 8
			_hot_style.content_margin_top = 6
			_hot_style.content_margin_bottom = 6
		_mic.add_theme_stylebox_override("normal", _hot_style)
	else:
		_mic.remove_theme_color_override("font_color")
		_mic.remove_theme_stylebox_override("normal")
		if _mic_level != null:
			_mic_level.value = 0.0
	var holding := not hands and _talk != null and _talk._holding
	_mic.disabled = not _mic_allowed() and not holding


func _shift_person(step: int) -> void:
	if Game.is_busy or (not _wide and _drawer.visible):
		return
	var ids: Array = []
	var index := -1
	for person in Game.people():
		if not (person is Dictionary):
			continue
		ids.append(str((person as Dictionary).get("id", "")))
		if (person as Dictionary).get("current") == true:
			index = ids.size() - 1
	if index < 0 or ids.is_empty():
		return
	var next := clampi(index + step, 0, ids.size() - 1)
	if next == index:
		return
	_on_person(str(ids[next]))


func _show_tab(tab: String) -> void:
	if _tab == "notebook" and tab != "notebook":
		Game.clear_notebook_badges()
	_tab = tab
	_fill_side()
	_mark_tabs()
	if _wide:
		return
	_fill_drawer()
	_drawer.visible = true


func _mark_tabs() -> void:
	var evidence := find_child("EvidenceTab", true, false) as Button
	var notebook := find_child("NotebookTab", true, false) as Button
	var people := find_child("DrawerPeople", true, false) as Button
	_paint_tab(evidence, _tab == "evidence", not Game.evidence_badges().is_empty())
	_paint_tab(notebook, _tab == "notebook", not Game.notebook_badges().is_empty())
	_paint_tab(people, _tab == "people", false)


func _paint_tab(button: Button, on: bool, fresh: bool) -> void:
	if button == null:
		return
	button.add_theme_color_override("font_color", NoirTheme.GOLD if on else NoirTheme.PAPER)
	var box := StyleBoxFlat.new()
	box.bg_color = Color(0, 0, 0, 0)
	box.content_margin_left = 8
	box.content_margin_right = 8
	box.content_margin_top = 10
	box.content_margin_bottom = 10
	if on:
		box.border_color = NoirTheme.GOLD
		box.border_width_bottom = 2
	button.add_theme_stylebox_override("normal", box)
	button.add_theme_stylebox_override("hover", box)
	button.add_theme_stylebox_override("pressed", box)
	button.add_theme_stylebox_override("focus", box)
	var mark := button.get_node_or_null("FreshMark") as Label
	if fresh and not on:
		if mark == null:
			mark = Label.new()
			mark.name = "FreshMark"
			mark.text = " •"
			mark.mouse_filter = Control.MOUSE_FILTER_IGNORE
			mark.add_theme_color_override("font_color", NoirTheme.GOLD)
			button.add_child(mark)
		mark.visible = true
	elif mark != null:
		mark.visible = false


func _apply_layout() -> void:
	if _body == null:
		return
	var wide := size.x < 2.0 or UiLayout.mode_for_size(size) == "wide"
	_panels.visible = not wide
	_people.custom_minimum_size = Vector2(PEOPLE_WIDTH if wide else 0, 0)
	_right.custom_minimum_size = Vector2(SIDE_WIDTH if wide else 0, 0)
	var center: Control = _board if _board_open else _chat
	if _board != null:
		_board.visible = _board_open
	_chat.visible = not _board_open
	if wide:
		_drawer.visible = false
		_right.visible = true
		_park(_tabs, _right, 0)
		_park(_side_body, _right, 1)
		_park(_people, _body, 0)
		_park(center, _body, 1)
		_park(_right, _body, 2)
		_people.visible = true
		_side_body.visible = true
	else:
		_right.visible = false
		_park(center, _body, 0)
		_park(_tabs, _drawer_bar, 1)
		_fill_drawer()
	_wide = wide
	_apply_safe(_keyboard if _keyboard > 0 else 0)
	_mark_tabs()


func _fill_drawer() -> void:
	var page := _people if _tab == "people" else _side_body
	var other := _side_body if page == _people else _people
	_park(page, _drawer_host, 0)
	page.visible = true
	page.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	page.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_park(other, _drawer_host, 1)
	other.visible = false


func _park(node: Control, parent: Node, index: int) -> void:
	if parent == null or node == null:
		return
	if node.get_parent() != parent:
		if node.get_parent() == null:
			parent.add_child(node)
		else:
			node.reparent(parent)
	var last := parent.get_child_count() - 1
	var target := clampi(index, 0, last)
	if node.get_index() != target:
		parent.move_child(node, target)


func _remember_scroll(_value: float) -> void:
	if _pinning:
		return
	var near := _near_bottom()
	_stick = near
	if near:
		_news.visible = false


func _near_bottom() -> bool:
	var bar := _feed_scroll.get_v_scroll_bar()
	return bar.max_value - bar.page - bar.value < 24.0


func _pin_bottom() -> void:
	_stick = true
	_news.visible = false
	_pinning = true
	await get_tree().process_frame
	if not is_inside_tree() or _feed_scroll == null:
		_pinning = false
		return
	var bar := _feed_scroll.get_v_scroll_bar()
	bar.value = bar.max_value
	_pinning = false


func _focus_field() -> void:
	if _field != null:
		_field.grab_focus()


func _dialog_open() -> bool:
	var note_popup := find_child("NotePopup", true, false) as Control
	var window := (_card != null and _card.visible) or (_menu != null and _menu.visible) or (_accuse != null and _accuse.visible)
	window = window or (_evidence_card != null and _evidence_card.visible) or (_evidence_picker != null and _evidence_picker.visible) or (_notice != null and _notice.visible)
	window = window or (_statement_picker != null and _statement_picker.visible) or (_inconsistency_picker != null and _inconsistency_picker.visible)
	window = window or (note_popup != null and note_popup.visible)
	return window or (_board != null and _board.sheet_open())


func _toggle_board() -> void:
	if _board_open:
		_close_board()
	else:
		_open_board()


func _open_board() -> void:
	if _board == null:
		return
	_cancel_mic()
	_board_open = true
	_board_snap = _feed_snap()
	if _board_dot != null:
		_board_dot.visible = false
	_board_button.text = UiStrings.TO_INTERROGATION
	_board_button.tooltip_text = UiStrings.TO_INTERROGATION_HINT
	_apply_layout()
	_board.reload()
	_focus_board()
	_paint_board_pause(_hands_free())


func _close_board() -> void:
	if not _board_open:
		return
	if _board != null:
		_board.close_sheet()
	_board_open = false
	if _board_dot != null:
		_board_dot.visible = false
	if _board_button != null:
		_board_button.text = UiStrings.TIME_BOARD
		_board_button.tooltip_text = UiStrings.TIME_BOARD_HINT
	_paint_board_pause(false)
	_apply_layout()
	_focus_field()


func _focus_board() -> void:
	if _board != null:
		_board.grab_focus()


func _save_board_order(ids: Array) -> void:
	if Game.set_board_order(ids) and _board != null:
		_board.reload()


func _sync_board() -> void:
	if _board == null:
		return
	if _board_open:
		_board.reload()
		if _board_dot != null:
			_board_dot.visible = _feed_snap() != _board_snap


func _feed_snap() -> Dictionary:
	var reply := 0
	var broken := 0
	var clue := 0
	for entry in Game.log_lines():
		if not (entry is Dictionary):
			continue
		var kind := str((entry as Dictionary).get("kind", ""))
		if kind == "reply":
			reply += 1
		elif kind == "lie_broken":
			broken += 1
		elif kind == "new_evidence":
			clue += 1
	return {
		"reply": reply,
		"lie_broken": broken,
		"new_evidence": clue,
		"notice": str(Game.pending.get("notice", "")).strip_edges(),
		"retry": Game.pending.get("retry") == true,
	}


func _evidence_button(evidence_id: String, type_name: String, title: String, short: String) -> Button:
	var button := Button.new()
	button.name = "Evidence_%s" % evidence_id
	button.clip_contents = true
	button.focus_mode = Control.FOCUS_ALL
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.custom_minimum_size = Vector2(0, 48 if short.strip_edges() == "" else 72)
	var box := VBoxContainer.new()
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	box.offset_left = 10
	box.offset_top = 6
	box.offset_right = -10
	box.offset_bottom = -6
	box.add_theme_constant_override("separation", 2)
	var head := Label.new()
	head.mouse_filter = Control.MOUSE_FILTER_IGNORE
	head.text = "%s  %s" % [UiStrings.evidence_mark(type_name), title]
	head.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	head.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_child(head)
	var body := short.strip_edges()
	if body != "":
		var sub := Label.new()
		sub.mouse_filter = Control.MOUSE_FILTER_IGNORE
		sub.text = body
		sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		sub.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		sub.add_theme_color_override("font_color", NoirTheme.MUTED)
		sub.add_theme_font_size_override("font_size", _center_note_size())
		box.add_child(sub)
		button.resized.connect(func() -> void: _fit_evidence(button, head, sub))
	button.add_child(box)
	return button


func _fit_evidence(button: Button, head: Label, sub: Label) -> void:
	if int(button.get_meta("fit_depth", 0)) > 0 or not is_instance_valid(button) or button.size.x < 40.0:
		return
	var font := sub.get_theme_font("font")
	if font == null:
		return
	var width := maxf(40.0, button.size.x - 20.0)
	var wrapped := font.get_multiline_string_size(sub.text, HORIZONTAL_ALIGNMENT_LEFT, width, sub.get_theme_font_size("font_size"))
	var title_h := head.get_minimum_size().y
	if title_h < 8.0:
		title_h = 22.0
	var height := 16.0 + title_h + wrapped.y
	if absf(button.custom_minimum_size.y - height) <= 1.0:
		return
	button.set_meta("fit_depth", 1)
	button.custom_minimum_size.y = height
	button.set_meta("fit_depth", 0)


func _paper(box: VBoxContainer) -> void:
	var panel := box.get_parent().get_parent() as PanelContainer
	if panel == null:
		return
	var style := StyleBoxFlat.new()
	style.bg_color = NoirTheme.PAPER
	style.set_corner_radius_all(10)
	style.content_margin_left = 8
	style.content_margin_right = 8
	style.content_margin_top = 8
	style.content_margin_bottom = 8
	panel.add_theme_stylebox_override("panel", style)


func _fill_gold(button: Button) -> void:
	var style := StyleBoxFlat.new()
	style.bg_color = NoirTheme.GOLD
	style.set_corner_radius_all(6)
	style.content_margin_left = 14
	style.content_margin_right = 14
	style.content_margin_top = 8
	style.content_margin_bottom = 8
	button.add_theme_stylebox_override("normal", style)
	button.add_theme_stylebox_override("hover", style)
	button.add_theme_stylebox_override("pressed", style)
	button.add_theme_stylebox_override("focus", style)
	button.add_theme_color_override("font_color", NoirTheme.INK)
	button.add_theme_color_override("font_hover_color", NoirTheme.INK)
	button.add_theme_color_override("font_pressed_color", NoirTheme.INK)
	button.add_theme_color_override("font_focus_color", NoirTheme.INK)


func _ink_outline(button: Button) -> void:
	var style := StyleBoxFlat.new()
	style.bg_color = Color("efe6d4")
	style.border_color = NoirTheme.INK
	style.set_border_width_all(1)
	style.set_corner_radius_all(6)
	style.content_margin_left = 14
	style.content_margin_right = 14
	style.content_margin_top = 8
	style.content_margin_bottom = 8
	button.add_theme_stylebox_override("normal", style)
	button.add_theme_stylebox_override("hover", style)
	button.add_theme_stylebox_override("pressed", style)
	button.add_theme_stylebox_override("focus", style)
	button.add_theme_color_override("font_color", NoirTheme.INK)
	button.add_theme_color_override("font_hover_color", NoirTheme.INK)
	button.add_theme_color_override("font_pressed_color", NoirTheme.INK)


func _paint_board_pause(hands: bool) -> void:
	var label := find_child("BoardPause", true, false) as Label
	if label == null:
		return
	label.visible = hands and _board_open
	label.text = UiStrings.MIC_HF_BOARD


func _build_evidence_card() -> void:
	_evidence_card = _overlay("EvidenceDetailCard")
	var box := _overlay_box(_evidence_card, 640)
	_paper(box)
	_evidence_kind = UiWidgets.label("", "EvidenceKind")
	_evidence_kind.add_theme_color_override("font_color", Color("6b5a40"))
	box.add_child(_evidence_kind)
	_evidence_title = _serif_label("", "EvidenceTitle")
	_evidence_title.add_theme_color_override("font_color", NoirTheme.INK)
	box.add_child(_evidence_title)
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(0, 220)
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_evidence_text = Label.new()
	_evidence_text.name = "EvidenceText"
	_evidence_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_evidence_text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_evidence_text.add_theme_color_override("font_color", NoirTheme.INK)
	scroll.add_child(_evidence_text)
	UiWidgets.follow_width(scroll, _evidence_text)
	box.add_child(scroll)
	_evidence_mentions = UiWidgets.label("", "EvidenceMentions")
	_evidence_mentions.add_theme_color_override("font_color", Color("6b5a40"))
	box.add_child(_evidence_mentions)
	_evidence_present = UiWidgets.button(UiStrings.PRESENT, "EvidencePresentButton")
	_fill_gold(_evidence_present)
	_evidence_present.pressed.connect(_present_open_evidence)
	box.add_child(_evidence_present)
	var close := UiWidgets.button(UiStrings.CLOSE, "EvidenceClose")
	_ink_outline(close)
	close.pressed.connect(func() -> void:
		_evidence_card.visible = false
		_open_evidence_id = ""
	)
	box.add_child(close)


func _build_notice() -> void:
	_notice = _overlay("NoticeDialog")
	var box := _overlay_box(_notice, 480)
	_notice_text = UiWidgets.label("", "NoticeText")
	box.add_child(_notice_text)
	var close := UiWidgets.button(UiStrings.CLOSE, "NoticeClose")
	close.pressed.connect(func() -> void: _notice.visible = false)
	box.add_child(close)


func _build_evidence_picker() -> void:
	_evidence_picker = _overlay("EvidencePicker")
	var box := _overlay_box(_evidence_picker, 560)
	box.add_child(_serif_label(UiStrings.EVIDENCE_ACTION, "EvidencePickerTitle"))
	var list := VBoxContainer.new()
	list.name = "EvidencePickerList"
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var scroll := UiWidgets.scrolling(list)
	scroll.custom_minimum_size = Vector2(0, 280)
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	box.add_child(scroll)
	box.add_child(_with_text_label())
	var close := UiWidgets.button(UiStrings.CLOSE, "EvidencePickerClose")
	close.pressed.connect(func() -> void: _evidence_picker.visible = false)
	box.add_child(close)


func _build_statement_picker() -> void:
	_statement_picker = _overlay("StatementPicker")
	var box := _overlay_box(_statement_picker, 560)
	box.add_child(_serif_label(UiStrings.STATEMENT_ACTION, "StatementPickerTitle"))
	box.add_child(_with_text_label())
	var search := LineEdit.new()
	search.name = "StatementSearch"
	search.placeholder_text = UiStrings.QUESTION_PLACEHOLDER
	search.text_changed.connect(_on_statement_search)
	box.add_child(search)
	var list := VBoxContainer.new()
	list.name = "StatementPickerList"
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var scroll := UiWidgets.scrolling(list)
	scroll.custom_minimum_size = Vector2(0, 280)
	box.add_child(scroll)
	var close := UiWidgets.button(UiStrings.CLOSE, "StatementPickerClose")
	close.pressed.connect(_close_statement_picker)
	box.add_child(close)


func _build_inconsistency_picker() -> void:
	_inconsistency_picker = _overlay("InconsistencyPicker")
	var box := _overlay_box(_inconsistency_picker, 560)
	box.add_child(_serif_label(UiStrings.INCONSISTENCY_ACTION, "InconsistencyPickerTitle"))
	box.add_child(_with_text_label())
	var list := VBoxContainer.new()
	list.name = "InconsistencyPickerList"
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var scroll := UiWidgets.scrolling(list)
	scroll.custom_minimum_size = Vector2(0, 280)
	box.add_child(scroll)
	var close := UiWidgets.button(UiStrings.CLOSE, "InconsistencyPickerClose")
	close.pressed.connect(_close_inconsistency_picker)
	box.add_child(close)


func _with_text_label() -> Label:
	var label := UiWidgets.label("", "WithText")
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_color_override("font_color", NoirTheme.MUTED)
	label.visible = false
	return label


func _fill_side() -> void:
	if _side_scroll == null:
		return
	if _side_scroll.get_child_count() > 0:
		_side_scroll.get_child(0).free()
	var body := VBoxContainer.new()
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 8)
	body.custom_minimum_size = Vector2(_side_content_width(), 0)
	_side_scroll.add_child(body)
	if _tab == "notebook":
		_fill_notebook(body)
	else:
		_fill_evidence(body)


func _side_content_width() -> float:
	var gutter := UiWidgets.v_gutter(_side_scroll)
	return maxf(SIDE_WIDTH - gutter, 160.0)


func _fill_evidence(host: VBoxContainer) -> void:
	var rows: Array = Game.evidence_rows()
	if rows.is_empty():
		var empty := UiWidgets.label(UiStrings.NO_EVIDENCE, "NoEvidence")
		empty.add_theme_color_override("font_color", NoirTheme.MUTED)
		host.add_child(empty)
		return
	var badges := Game.evidence_badges()
	for row in rows:
		if not (row is Dictionary):
			continue
		var info: Dictionary = row
		var id := str(info.get("id", ""))
		var line := HBoxContainer.new()
		line.add_theme_constant_override("separation", 6)
		line.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var button := _evidence_button(id, str(info.get("type", "")), str(info.get("title", "")), str(info.get("short_description", "")))
		button.pressed.connect(_open_evidence.bind(id))
		line.add_child(button)
		if badges.has(id):
			var mark := Label.new()
			mark.text = " •"
			mark.add_theme_color_override("font_color", NoirTheme.GOLD)
			line.add_child(mark)
		host.add_child(line)


func _fill_notebook(host: VBoxContainer) -> void:
	host.add_child(_heading(UiStrings.NOTEBOOK_STATEMENTS, "NotebookHeading"))
	_fill_slots(host)
	_fill_found(host)
	var rows: Array = Game.notebook_rows()
	if rows.is_empty():
		var empty := UiWidgets.label(UiStrings.NO_NOTES, "NoNotes")
		empty.add_theme_color_override("font_color", NoirTheme.MUTED)
		host.add_child(empty)
		Game.mark_notebook_visible()
		return
	var badges := Game.notebook_badges()
	var groups := {}
	for row in rows:
		if not (row is Dictionary):
			continue
		var owner := str((row as Dictionary).get("character_id", ""))
		if not groups.has(owner):
			groups[owner] = []
		(groups[owner] as Array).append(row)
	for person in Game.people():
		if not (person is Dictionary):
			continue
		var id := str((person as Dictionary).get("id", ""))
		if not groups.has(id):
			continue
		var open := not bool(_collapsed.get(id, false))
		var header := UiWidgets.button("%s %s" % ["▾" if open else "▸", str((person as Dictionary).get("name", id))], "Notebook_%s" % id)
		header.alignment = HORIZONTAL_ALIGNMENT_LEFT
		header.pressed.connect(_toggle_group.bind(id))
		host.add_child(header)
		if not open:
			continue
		for row in groups[id]:
			host.add_child(_note_card(row, badges, id))
	Game.mark_notebook_visible()


func _heading(text: String, node_name: String) -> Label:
	var label := UiWidgets.label(text, node_name)
	label.add_theme_color_override("font_color", NoirTheme.PAPER)
	label.add_theme_font_size_override("font_size", 18)
	return label


func _fill_slots(host: VBoxContainer) -> void:
	host.add_child(_heading(UiStrings.INCONSISTENCY_ACTION, "PairHeading"))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	row.add_child(_slot_button(_slot_left, "SlotLeft"))
	row.add_child(_slot_button(_slot_right, "SlotRight"))
	host.add_child(row)
	var check := UiWidgets.button(UiStrings.CHECK_PAIR, "CheckPairButton")
	check.disabled = not Game.pair_allowed(_slot_left, _slot_right)
	check.pressed.connect(_check_pair)
	host.add_child(check)
	if _pair_message != "":
		var message := UiWidgets.label(_pair_message, "PairMessage")
		message.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		host.add_child(message)


func _fill_found(host: VBoxContainer) -> void:
	for row in Game.inconsistency_rows():
		if not (row is Dictionary):
			continue
		var body: Dictionary = row
		var id := str(body.get("id", ""))
		var card := PanelContainer.new()
		card.name = "Found_%s" % id
		var box := VBoxContainer.new()
		var text := UiWidgets.label(str(body.get("description", "")), "FoundText_%s" % id)
		text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		box.add_child(text)
		var present := UiWidgets.button(UiStrings.PRESENT, "PresentConflict_%s" % id)
		present.pressed.connect(_present_inconsistency.bind(id))
		box.add_child(present)
		card.add_child(box)
		host.add_child(card)


func _slot_button(item_id: String, node_name: String) -> Button:
	var caption := UiStrings.SLOT_EMPTY if item_id == "" else _side_caption(item_id)
	var button := UiWidgets.button(caption, node_name)
	button.clip_text = true
	button.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	button.custom_minimum_size = Vector2(0, 48)
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	button.pressed.connect(_clear_slot.bind(node_name))
	return button


func _side_caption(item_id: String) -> String:
	for row in Game.notebook_rows():
		if row is Dictionary and str((row as Dictionary).get("id", "")) == item_id:
			return str((row as Dictionary).get("text", item_id)).strip_edges()
	for row in Game.evidence_rows():
		if row is Dictionary and str((row as Dictionary).get("id", "")) == item_id:
			return str((row as Dictionary).get("title", item_id)).strip_edges()
	return item_id


func _note_card(body: Dictionary, badges: Array, owner_id: String) -> Control:
	var id := str(body.get("id", ""))
	var card := PanelContainer.new()
	card.name = "Note_%s" % id
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.custom_minimum_size = Vector2(0, 48)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 4)
	var line := RichTextLabel.new()
	line.bbcode_enabled = true
	line.fit_content = true
	line.scroll_active = false
	line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	line.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	line.custom_minimum_size = Vector2(180, 24)
	line.mouse_filter = Control.MOUSE_FILTER_STOP
	var text := _escape_bbcode(str(body.get("text", "")))
	line.text = "[s]%s[/s]" % text if body.get("refuted") == true else text
	if not bool(body.get("player_note", false)):
		line.gui_input.connect(_note_click.bind(id))
	box.add_child(line)
	for detail in body.get("details", []):
		if not (detail is Dictionary):
			continue
		var row := detail as Dictionary
		var caption := "%s: %s" % [str(row.get("name", "")), str(row.get("text", ""))]
		var detail_line := Label.new()
		detail_line.text = caption
		detail_line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		if row.get("empty") == true:
			detail_line.add_theme_color_override("font_color", NoirTheme.MUTED)
		box.add_child(detail_line)
	var marks := HBoxContainer.new()
	marks.add_theme_constant_override("separation", 8)
	if badges.has(id):
		marks.add_child(_mark(UiStrings.NEW_MARK, NoirTheme.GOLD))
	var mark := str(body.get("mark", "")).strip_edges()
	if mark != "":
		marks.add_child(_mark(mark, NoirTheme.MUTED))
	var source := str(body.get("source", "")).strip_edges()
	if source != "":
		marks.add_child(_mark(source, NoirTheme.MUTED))
	if marks.get_child_count() > 0:
		box.add_child(marks)
	if not bool(body.get("player_note", false)) and owner_id != Game.current_character_id():
		var who := Game.character_form(Game.current_character_id(), "dat")
		var caption := UiStrings.RETELL_TO % who if who != "" else UiStrings.STATEMENT_ACTION
		var retell := UiWidgets.button(caption, "Retell_%s" % id)
		retell.pressed.connect(_present_statement.bind(id))
		box.add_child(retell)
	card.add_child(box)
	return card


func _mark(text: String, color: Color) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_color_override("font_color", color)
	return label


func _escape_bbcode(text: String) -> String:
	return text.replace("[", "[lb]")


func _note_click(event: InputEvent, statement_id: String) -> void:
	if event is InputEventMouseButton:
		var mouse := event as InputEventMouseButton
		if mouse.pressed and mouse.button_index == MOUSE_BUTTON_LEFT:
			_offer_slot(statement_id)


func _toggle_group(character_id: String) -> void:
	_collapsed[character_id] = not bool(_collapsed.get(character_id, false))
	_fill_side()


func _offer_slot(item_id: String) -> void:
	if Game.side_kind(item_id) == "":
		return
	if _slot_left == "":
		_slot_left = item_id
	elif _slot_right == "" and item_id != _slot_left:
		_slot_right = item_id
	else:
		return
	_pair_message = ""
	if _tab == "notebook":
		_fill_side()


func _clear_slot(node_name: String) -> void:
	if node_name == "SlotLeft":
		_slot_left = ""
	else:
		_slot_right = ""
	_pair_message = ""
	_fill_side()


func _check_pair() -> void:
	var result := Game.assemble_inconsistency(_slot_left, _slot_right)
	if str(result.get("status", "")) == "assembled":
		_pair_message = str(result.get("description", ""))
		_slot_left = ""
		_slot_right = ""
	else:
		_pair_message = str(result.get("message", ""))
	_fill_side()


func _open_evidence(evidence_id: String) -> void:
	_offer_slot(evidence_id)
	_show_evidence_card(evidence_id)


func _show_evidence_card(evidence_id: String) -> void:
	var rows: Array = Game.evidence_rows()
	var info := {}
	for row in rows:
		if row is Dictionary and str((row as Dictionary).get("id", "")) == evidence_id:
			info = row
			break
	if info.is_empty():
		return
	Game.mark_evidence_seen(evidence_id)
	_open_evidence_id = evidence_id
	_evidence_kind.text = UiStrings.evidence_kind(str(info.get("type", "")))
	_evidence_title.text = str(info.get("title", ""))
	_evidence_text.text = str(info.get("full_text", ""))
	_fill_side()
	_mark_tabs()
	var audience: Array = Game.evidence_audience(evidence_id)
	if audience.is_empty():
		_evidence_mentions.text = ""
	else:
		var packed := PackedStringArray()
		for name in audience:
			packed.append(str(name))
		_evidence_mentions.text = "%s%s" % [UiStrings.MENTIONED_OR_SHOWN, ", ".join(packed)]
	_evidence_present.text = Game.present_label()
	_evidence_card.visible = true


func _show_notice(text: String) -> void:
	_notice_text.text = text
	_notice.visible = true


func _open_evidence_picker() -> void:
	var list := _evidence_picker.find_child("EvidencePickerList", true, false) as VBoxContainer
	if list == null:
		return
	for child in list.get_children():
		child.free()
	var rows: Array = Game.evidence_rows()
	if rows.is_empty():
		list.add_child(UiWidgets.label(UiStrings.NO_EVIDENCE, "NoEvidencePicker"))
	else:
		for row in rows:
			if not (row is Dictionary):
				continue
			var info: Dictionary = row
			var id := str(info.get("id", ""))
			var button := UiWidgets.button(str(info.get("title", "")), "Pick_%s" % id)
			button.alignment = HORIZONTAL_ALIGNMENT_LEFT
			button.pressed.connect(func() -> void:
				_evidence_picker.visible = false
				_present_evidence(id)
			)
			list.add_child(button)
	_show_with_text(_evidence_picker)
	_evidence_picker.visible = true


func _present_open_evidence() -> void:
	if _open_evidence_id != "":
		_present_evidence(_open_evidence_id)


func _present_evidence(evidence_id: String) -> void:
	_send_presentation(Game.present_evidence(evidence_id, _turn_text()))


func _present_statement(statement_id: String) -> void:
	if _statement_picker != null:
		_statement_picker.visible = false
	_send_presentation(Game.present_statement(statement_id, _turn_text()))


func _present_inconsistency(conflict_id: String) -> void:
	if _inconsistency_picker != null:
		_inconsistency_picker.visible = false
	_send_presentation(Game.present_inconsistency(conflict_id, _turn_text()))


func _turn_text() -> String:
	if _board_open or _field == null:
		return ""
	return _field.text


func _close_statement_picker() -> void:
	_statement_picker.visible = false


func _close_inconsistency_picker() -> void:
	_inconsistency_picker.visible = false


func _on_statement_search(value: String) -> void:
	_fill_statement_picker(value)


func _send_presentation(accepted: bool) -> void:
	var stick := _stick
	var from_board := _board_open
	if not accepted:
		return
	_cancel_mic()
	if not from_board and _field != null:
		_field.text = ""
	_evidence_card.visible = false
	_open_evidence_id = ""
	if from_board:
		_close_board()
	_sync_send()
	_stick = stick
	_refresh(false)


func _open_statement_picker() -> void:
	var search := _statement_picker.find_child("StatementSearch", true, false) as LineEdit
	if search != null:
		search.text = ""
	_fill_statement_picker("")
	_show_with_text(_statement_picker)
	_statement_picker.visible = true


func _fill_statement_picker(query: String) -> void:
	var list := _statement_picker.find_child("StatementPickerList", true, false) as VBoxContainer
	if list == null:
		return
	for child in list.get_children():
		child.free()
	var needle := query.strip_edges().to_lower()
	var found := false
	for row in Game.notebook_rows():
		if not (row is Dictionary) or bool((row as Dictionary).get("player_note", false)):
			continue
		var body: Dictionary = row
		var text := str(body.get("text", ""))
		if needle != "" and not text.to_lower().contains(needle):
			continue
		found = true
		var id := str(body.get("id", ""))
		var button := UiWidgets.button(text, "PickStatement_%s" % id)
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		button.pressed.connect(_present_statement.bind(id))
		list.add_child(button)
	if not found:
		list.add_child(UiWidgets.label(UiStrings.NO_TESTIMONY, "NoTestimony"))


func _open_inconsistency_picker() -> void:
	var list := _inconsistency_picker.find_child("InconsistencyPickerList", true, false) as VBoxContainer
	if list == null:
		return
	for child in list.get_children():
		child.free()
	var rows: Array = Game.inconsistency_rows()
	if rows.is_empty():
		list.add_child(UiWidgets.label(UiStrings.NO_INCONSISTENCIES, "NoInconsistencies"))
	else:
		for row in rows:
			if not (row is Dictionary):
				continue
			var body: Dictionary = row
			var id := str(body.get("id", ""))
			var button := UiWidgets.button(str(body.get("description", "")), "PickConflict_%s" % id)
			button.alignment = HORIZONTAL_ALIGNMENT_LEFT
			button.pressed.connect(_present_inconsistency.bind(id))
			list.add_child(button)
	_show_with_text(_inconsistency_picker)
	_inconsistency_picker.visible = true


func _show_with_text(layer: Control) -> void:
	var label := layer.find_child("WithText", true, false) as Label
	if label == null:
		return
	var text := _field.text.strip_edges()
	label.visible = text != ""
	if text != "":
		label.text = UiStrings.WITH_TEXT % text


func _keyboard_height() -> int:
	if OS.get_name() != "Android":
		return 0
	return DisplayServer.virtual_keyboard_get_height()


func _apply_safe(keyboard: int) -> void:
	var margin := get_node_or_null("SafeMargin") as MarginContainer
	if margin == null:
		return
	var left := 12
	var top := 12
	var right := 12
	var bottom := 12 + maxi(keyboard, 0)
	var screen := DisplayServer.screen_get_size()
	if screen.x > 0 and screen.y > 0:
		var safe := DisplayServer.get_display_safe_area()
		left = maxi(left, safe.position.x)
		top = maxi(top, safe.position.y)
		right = maxi(right, screen.x - safe.position.x - safe.size.x)
		bottom = maxi(bottom, screen.y - safe.position.y - safe.size.y + maxi(keyboard, 0))
	margin.add_theme_constant_override("margin_left", left)
	margin.add_theme_constant_override("margin_top", top)
	margin.add_theme_constant_override("margin_right", right)
	margin.add_theme_constant_override("margin_bottom", bottom)
