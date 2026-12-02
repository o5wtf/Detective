extends Control

signal back_pressed

var _status: Label
var _requests: Label
var _spend: Label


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
	_status = UiWidgets.label("", "ReportStatus")
	box.add_child(_status)
	var back := UiWidgets.button(UiStrings.BACK, "BackButton")
	back.pressed.connect(func() -> void: back_pressed.emit())
	box.add_child(back)
	_refresh_spend()


func _refresh_spend() -> void:
	var spend := SpendMeter.today()
	_requests.text = UiStrings.REQUESTS_TODAY % int(spend.get("requests", 0))
	_spend.text = UiStrings.SPEND_TODAY % SpendMeter.format_usd(float(spend.get("usd", 0.0)))


func _copy() -> void:
	DiagnosticReport.copy_to_clipboard()
	_status.text = UiStrings.REPORT_COPIED
