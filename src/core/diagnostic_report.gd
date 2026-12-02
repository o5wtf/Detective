class_name DiagnosticReport
extends RefCounted
## «Скопировать отчёт»: версия, ошибки, строки журнала ходов. Без ключа и без текстов реплик.

const TURN_LOG := "user://logs/turns.log"
const TURN_OLD := "user://logs/turns.old.log"
const TAIL := 40


static func text() -> String:
	var blocks: PackedStringArray = PackedStringArray()
	blocks.append(BuildInfo.version_line())
	var spend := SpendMeter.today()
	blocks.append("Запросов сегодня: %d" % int(spend.get("requests", 0)))
	blocks.append("Расходы сегодня: %s" % SpendMeter.format_usd(float(spend.get("usd", 0.0))))
	var fold := SpendMeter.fold_today()
	blocks.append(UiStrings.SPEND_FOLD % [int(fold.get("requests", 0)), SpendMeter.format_usd(float(fold.get("usd", 0.0)))])
	var check := SpendMeter.check_today()
	blocks.append(UiStrings.SPEND_CHECK % [int(check.get("requests", 0)), SpendMeter.format_usd(float(check.get("usd", 0.0)))])
	blocks.append("")
	blocks.append("Ошибки:")
	var errors := _tail(ErrorLog.read_text())
	blocks.append(errors if errors != "" else "(пусто)")
	blocks.append("")
	blocks.append("Журнал ходов:")
	var turns := _tail(_turns())
	blocks.append(turns if turns != "" else "(пусто)")
	if RulesCheck.last_summary.strip_edges() != "":
		blocks.append("")
		blocks.append("Самопроверка правил:")
		blocks.append(RulesCheck.last_summary)
	return _redact("\n".join(blocks))


static func copy_to_clipboard() -> String:
	var report := text()
	DisplayServer.clipboard_set(report)
	return report


static func _turns() -> String:
	var parts: PackedStringArray = PackedStringArray()
	if FileAccess.file_exists(TURN_OLD):
		parts.append(FileAccess.get_file_as_string(TURN_OLD))
	if FileAccess.file_exists(TURN_LOG):
		parts.append(FileAccess.get_file_as_string(TURN_LOG))
	return "\n".join(parts).strip_edges()


static func _tail(raw: String) -> String:
	var lines := raw.split("\n", false)
	if lines.size() <= TAIL:
		return "\n".join(lines).strip_edges()
	var kept: PackedStringArray = PackedStringArray()
	for index in range(lines.size() - TAIL, lines.size()):
		kept.append(lines[index])
	return "\n".join(kept).strip_edges()


static func _redact(text: String) -> String:
	var cleaned := text
	var key := SettingsStore.load_current().api_key.strip_edges()
	if key != "":
		cleaned = cleaned.replace(key, "[redacted]")
	var env := OS.get_environment("GEMINI_API_KEY").strip_edges()
	if env != "":
		cleaned = cleaned.replace(env, "[redacted]")
	return cleaned
