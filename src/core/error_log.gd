class_name ErrorLog
extends RefCounted
## Ошибки игры: user://logs/errors.log, тот же предел 1 МБ, что у журнала ходов.

const PATH := "user://logs/errors.log"
const OLD_PATH := "user://logs/errors.old.log"
const LIMIT := 1024 * 1024

static var max_bytes: int = LIMIT
static var _logger: Logger = null
static var _writing := false


static func install() -> void:
	if _logger != null:
		return
	_logger = _FileLogger.new()
	OS.add_logger(_logger)


static func write_line(text: String) -> void:
	if _writing:
		return
	_writing = true
	var line := _redact(text).strip_edges()
	if line == "":
		_writing = false
		return
	DirAccess.make_dir_recursive_absolute("user://logs")
	_rotate_if_needed()
	var file := FileAccess.open(PATH, FileAccess.READ_WRITE)
	if file == null:
		file = FileAccess.open(PATH, FileAccess.WRITE)
	if file == null:
		_writing = false
		return
	file.seek_end()
	file.store_line(line)
	file.close()
	_writing = false


static func read_text() -> String:
	var parts: PackedStringArray = PackedStringArray()
	if FileAccess.file_exists(OLD_PATH):
		parts.append(FileAccess.get_file_as_string(OLD_PATH))
	if FileAccess.file_exists(PATH):
		parts.append(FileAccess.get_file_as_string(PATH))
	return "\n".join(parts).strip_edges()


static func _rotate_if_needed() -> void:
	if not FileAccess.file_exists(PATH):
		return
	if FileAccess.get_file_as_bytes(PATH).size() <= max_bytes:
		return
	if FileAccess.file_exists(OLD_PATH):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(OLD_PATH))
	DirAccess.rename_absolute(ProjectSettings.globalize_path(PATH), ProjectSettings.globalize_path(OLD_PATH))


static func _redact(text: String) -> String:
	var cleaned := text
	for secret in _secrets():
		cleaned = cleaned.replace(secret, "[redacted]")
	return cleaned


static func _secrets() -> PackedStringArray:
	var found := PackedStringArray()
	if SettingsStore != null:
		var store := SettingsStore.load_current()
		var keys := PackedStringArray([store.api_key, store.deepseek_key, store.groq_key, store.inworld_key])
		for key in keys:
			var secret := str(key).strip_edges()
			if secret != "" and not found.has(secret):
				found.append(secret)
	for env_name in ["GEMINI_API_KEY", "GEMINI_API_KEY_PAID", "DEEPSEEK_API_KEY", "GROQ_API_KEY", "INWORLD_API_KEY"]:
		var env := OS.get_environment(env_name).strip_edges()
		if env != "" and not found.has(env):
			found.append(env)
	return found


class _FileLogger:
	extends Logger

	func _log_error(function: String, file: String, line: int, code: String, rationale: String, _editor_notify: bool, _error_type: int, _script_backtraces: Array[ScriptBacktrace]) -> void:
		var where := file
		if function != "":
			where = "%s:%s" % [file, function]
		var text := rationale if rationale.strip_edges() != "" else code
		ErrorLog.write_line("%s:%d %s" % [where, line, text])
