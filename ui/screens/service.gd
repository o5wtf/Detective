extends Control

signal back_pressed

var _status: Label
var _requests: Label
var _spend: Label
var _check: Label
var _issues: CaseIssues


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
	var title := UiWidgets.label(UiStrings.SERVICE, "TitleLabel")
	title.add_theme_font_size_override("font_size", 32)
	title.add_theme_color_override("font_color", NoirTheme.GOLD)
	var serif := NoirTheme.serif()
	if serif != null:
		title.add_theme_font_override("font", serif)
	box.add_child(title)
	var version := UiWidgets.label(BuildInfo.version_line(), "VersionLabel")
	box.add_child(version)
	_requests = UiWidgets.label("", "RequestsLabel")
	box.add_child(_requests)
	_spend = UiWidgets.label("", "SpendLabel")
	box.add_child(_spend)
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
	_status = UiWidgets.label("", "ReportStatus")
	box.add_child(_status)
	var back := UiWidgets.button(UiStrings.BACK, "BackButton")
	back.pressed.connect(func() -> void: back_pressed.emit())
	box.add_child(back)
	_issues = CaseIssues.new()
	_issues.name = "CaseIssues"
	UiWidgets.fill(_issues)
	add_child(_issues)
	_refresh_spend()


func consume_back() -> bool:
	return _issues != null and _issues.consume()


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


func _refresh_spend() -> void:
	var spend := SpendMeter.today()
	_requests.text = UiStrings.REQUESTS_TODAY % int(spend.get("requests", 0))
	_spend.text = UiStrings.SPEND_TODAY % SpendMeter.format_usd(float(spend.get("usd", 0.0)))


func _copy() -> void:
	DiagnosticReport.copy_to_clipboard()
	_status.text = UiStrings.REPORT_COPIED
