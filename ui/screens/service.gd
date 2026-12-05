extends Control

signal back_pressed
signal damaged_requested(path: String, reason: String, slot: int)

var _status: Label
var _requests: Label
var _spend: Label
var _fold: Label
var _check_spend: Label
var _verdicts: Label
var _check: Label
var _save: Label
var _issues: CaseIssues
var _confirm: ConfirmBox
var _snapshot_slot := 0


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
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	margin.add_child(scroll)
	var box := VBoxContainer.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_theme_constant_override("separation", 12)
	scroll.add_child(box)
	UiWidgets.follow_width(scroll, box)
	var title := UiWidgets.label(UiStrings.SERVICE, "TitleLabel")
	title.add_theme_font_size_override("font_size", 32)
	title.add_theme_color_override("font_color", NoirTheme.GOLD)
	var serif := NoirTheme.serif()
	if serif != null:
		title.add_theme_font_override("font", serif)
	box.add_child(title)
	var version := UiWidgets.label(BuildInfo.version_line(), "VersionLabel")
	box.add_child(version)
	var last := UiWidgets.label("", "LastTurnLabel")
	box.add_child(last)
	var stream := UiWidgets.button(UiStrings.stream_mode(SettingsStore.actor_streams()), "StreamModeButton")
	stream.pressed.connect(_toggle_stream)
	box.add_child(stream)
	var store := SettingsStore.load_current()
	box.add_child(_option("VoiceEnabledButton", UiStrings.VOICE_ENABLED, store.voice_enabled, _toggle_voice))
	box.add_child(_option("MicEnabledButton", UiStrings.MIC_ENABLED, store.mic_enabled, _toggle_mic))
	var mode := UiWidgets.button(UiStrings.mic_mode_label(store.mic_mode), "MicModeButton")
	mode.pressed.connect(_toggle_mode)
	box.add_child(mode)
	box.add_child(_option("FastVoiceButton", UiStrings.MIC_FAST, store.mic_merged, _toggle_fast))
	var pause := UiWidgets.button(UiStrings.mic_pause_label(store.mic_pause_ms), "MicPauseButton")
	pause.pressed.connect(_cycle_pause)
	box.add_child(pause)
	box.add_child(_option("FillersButton", GameLanguage.text("fillers_label"), store.fillers, _toggle_fillers))
	box.add_child(_option("OnTapButton", UiStrings.VOICE_ON_TAP, store.on_tap, _toggle_on_tap))
	box.add_child(_option("ForceQuotaButton", UiStrings.VOICE_FORCE, store.force_exhausted, _toggle_force))
	var left := UiWidgets.label("", "VoiceLeftLabel")
	box.add_child(left)
	_requests = UiWidgets.label("", "RequestsLabel")
	box.add_child(_requests)
	_spend = UiWidgets.label("", "SpendLabel")
	box.add_child(_spend)
	_fold = UiWidgets.label("", "FoldSpendLabel")
	box.add_child(_fold)
	_check_spend = UiWidgets.label("", "CheckSpendLabel")
	box.add_child(_check_spend)
	_verdicts = UiWidgets.label("", "CheckVerdict")
	_verdicts.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(_verdicts)
	var copy := UiWidgets.button(UiStrings.COPY_REPORT, "CopyReportButton")
	copy.pressed.connect(_copy)
	box.add_child(copy)
	var check := UiWidgets.button(UiStrings.CHECK_CASES, "CheckCasesButton")
	check.pressed.connect(_check_cases)
	box.add_child(check)
	var broken := UiWidgets.button(UiStrings.CHECK_BROKEN, "CheckBrokenButton")
	broken.pressed.connect(_check_broken)
	box.add_child(broken)
	var rules := UiWidgets.button(UiStrings.CHECK_RULES, "CheckRulesButton")
	rules.pressed.connect(_check_rules)
	box.add_child(rules)
	_check = UiWidgets.label("", "CheckStatus")
	box.add_child(_check)
	box.add_child(_action(UiStrings.PLAY_MIDPOINT, "PlayMidpointButton", _play_midpoint))
	box.add_child(_action(UiStrings.EVIDENCE_OPEN_ALL, "OpenAllEvidenceButton", _open_all_evidence))
	box.add_child(_action(UiStrings.PARTS_EDITOR, "PartEditorButton", _open_parts))
	box.add_child(_action(UiStrings.SPOIL_SAVE, "SpoilSaveButton", _spoil.bind(false)))
	box.add_child(_action(UiStrings.SPOIL_BOTH, "SpoilBothButton", _spoil.bind(true)))
	for slot in [1, 2, 3]:
		box.add_child(_action(UiStrings.snapshot_save(slot), "SnapshotSave%d" % slot, _save_snapshot.bind(slot)))
		box.add_child(_action(UiStrings.snapshot_load(slot), "SnapshotLoad%d" % slot, _ask_snapshot.bind(slot)))
	_save = UiWidgets.label("", "SaveStatus")
	box.add_child(_save)
	_status = UiWidgets.label("", "ReportStatus")
	box.add_child(_status)
	var back := UiWidgets.button(UiStrings.BACK, "BackButton")
	back.pressed.connect(func() -> void: back_pressed.emit())
	box.add_child(back)
	_issues = CaseIssues.new()
	_issues.name = "CaseIssues"
	UiWidgets.fill(_issues)
	add_child(_issues)
	_confirm = ConfirmBox.new()
	_confirm.name = "SnapshotConfirm"
	UiWidgets.fill(_confirm)
	add_child(_confirm)
	_confirm.decided.connect(_on_snapshot)
	_refresh_spend()
	_refresh_voice()


func consume_back() -> bool:
	var editor := find_child("PartEditorScreen", true, false)
	if editor != null:
		editor.queue_free()
		return true
	if _confirm != null and _confirm.consume():
		return true
	return _issues != null and _issues.consume()


func _action(text: String, node_name: String, handler: Callable) -> Button:
	var button := UiWidgets.button(text, node_name)
	button.pressed.connect(handler)
	return button


func _play_midpoint() -> void:
	_save.text = Game.play_midpoint()


func _open_all_evidence() -> void:
	_save.text = Game.dev_open_all_evidence()


func _open_parts() -> void:
	var screen := PartEditorScreen.new()
	screen.name = "PartEditorScreen"
	UiWidgets.fill(screen)
	add_child(screen)
	screen.closed.connect(func() -> void: screen.queue_free())


func _spoil(both: bool) -> void:
	_save.text = Game.spoil_save(both)


func _save_snapshot(slot: int) -> void:
	_save.text = Game.save_snapshot(slot)


func _ask_snapshot(slot: int) -> void:
	if not Game.snapshot_ready(slot):
		_save.text = UiStrings.snapshot_missing(slot)
		return
	_snapshot_slot = slot
	_confirm.ask(UiStrings.SNAPSHOT_CONFIRM, UiStrings.LOAD)


func _on_snapshot(accepted: bool) -> void:
	if not accepted:
		return
	var result := Game.load_snapshot(_snapshot_slot)
	if result.get("ok"):
		_save.text = UiStrings.snapshot_loaded(_snapshot_slot)
		return
	var reason := str(result.get("reason", "corrupt"))
	if reason == "missing":
		_save.text = UiStrings.snapshot_missing(_snapshot_slot)
		return
	var item := Game.primary_case()
	damaged_requested.emit(str(item.get("path", "")), reason, _snapshot_slot)


func _check_cases() -> void:
	var rows: Array = []
	for item in CaseLoader.list_builtin():
		if bool(item.get("ok", false)):
			continue
		for err in item.get("errors", []):
			rows.append(err)
	if rows.is_empty():
		_check.text = UiStrings.CASES_OK
		_check.add_theme_color_override("font_color", NoirTheme.GOOD)
		if _issues != null:
			_issues.hide_issues()
		return
	_check.text = ""
	_issues.open(rows)


func _check_rules() -> void:
	var report := RulesCheck.run()
	var errors := int((report.get("errors", []) as Array).size())
	_check.text = str(report.get("summary", UiStrings.rules_status(int(report.get("checks", 0)), errors)))
	if errors == 0:
		_check.add_theme_color_override("font_color", NoirTheme.GOOD)
	else:
		_check.add_theme_color_override("font_color", Color("c47a6a"))
	if _issues != null:
		_issues.hide_issues()


func _check_broken() -> void:
	var rows: Array = []
	for sample in CaseSamples.broken():
		var loaded := CaseSamples.load_sample(sample)
		for err in loaded.get("errors", []):
			rows.append(err)
	_issues.open(rows, UiStrings.BROKEN_SAMPLES)


func _option(node_name: String, text: String, pressed: bool, handler: Callable) -> CheckButton:
	var button := CheckButton.new()
	button.name = node_name
	button.text = text
	button.button_pressed = pressed
	button.toggled.connect(handler)
	return button


func _toggle_voice(on: bool) -> void:
	SettingsStore.save_value("voice", "enabled", on)
	Speaker.apply_settings()


func _toggle_mic(on: bool) -> void:
	SettingsStore.save_value("mic", "enabled", on)


func _toggle_mode() -> void:
	var hands := SettingsStore.load_current().mic_mode != "hands_free"
	SettingsStore.save_value("mic", "mode", "hands_free" if hands else "push_to_talk")
	var button := find_child("MicModeButton", true, false) as Button
	if button != null:
		button.text = UiStrings.mic_mode_label(SettingsStore.load_current().mic_mode)


func _toggle_fast(on: bool) -> void:
	SettingsStore.save_value("mic", "merged", on)


func _cycle_pause() -> void:
	var current := SettingsStore.load_current().mic_pause_ms
	var next := current + 100
	if next > 2000:
		next = 400
	SettingsStore.save_value("mic", "pause_ms", next)
	var button := find_child("MicPauseButton", true, false) as Button
	if button != null:
		button.text = UiStrings.mic_pause_label(SettingsStore.load_current().mic_pause_ms)


func _toggle_fillers(on: bool) -> void:
	SettingsStore.save_value("voice", "fillers", on)
	Speaker.apply_settings()


func _toggle_on_tap(on: bool) -> void:
	SettingsStore.save_value("voice", "on_tap", on)


func _toggle_force(on: bool) -> void:
	SettingsStore.save_value("voice", "force_exhausted", on)
	_refresh_voice()


func _refresh_voice() -> void:
	var label := find_child("VoiceLeftLabel", true, false) as Label
	if label != null:
		label.text = UiStrings.voice_left(VoiceBudget.remaining())


func _toggle_stream() -> void:
	var next := not SettingsStore.actor_streams()
	SettingsStore.save_value("llm", "actor_stream", next)
	var button := find_child("StreamModeButton", true, false) as Button
	if button != null:
		button.text = UiStrings.stream_mode(next)


func _refresh_spend() -> void:
	var spend := SpendMeter.today()
	var last := find_child("LastTurnLabel", true, false) as Label
	if last != null:
		last.text = Game.last_turn_line()
	_requests.text = UiStrings.REQUESTS_TODAY % int(spend.get("requests", 0))
	_spend.text = UiStrings.SPEND_TODAY % SpendMeter.format_usd(float(spend.get("usd", 0.0)))
	var fold := SpendMeter.fold_today()
	_fold.text = UiStrings.SPEND_FOLD % [int(fold.get("requests", 0)), SpendMeter.format_usd(float(fold.get("usd", 0.0)))]
	var checked := SpendMeter.check_today()
	if _check_spend != null:
		_check_spend.text = UiStrings.SPEND_CHECK % [int(checked.get("requests", 0)), SpendMeter.format_usd(float(checked.get("usd", 0.0)))]
	if _verdicts != null:
		_verdicts.text = Game.check_verdict_text()


func _copy() -> void:
	DiagnosticReport.copy_to_clipboard()
	_status.text = UiStrings.REPORT_COPIED
