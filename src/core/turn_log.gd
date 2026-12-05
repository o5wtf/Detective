class_name TurnLog
extends RefCounted
## Журнал ходов: одна JSON-строка, без ключа и без текстов (ARCHITECTURE §5.3).

const ALLOWED: PackedStringArray = [
	"t", "model", "role", "reply_ready_s", "requests", "retries", "ceiling",
	"error", "actor_repeat",
	"judge", "judge_start_ms", "judge_reply_ms", "judge_wait_s", "judge_error", "judge_named", "repeat_reason",
	"rejected_marks",
	"character", "tension_before", "tension_after", "step_before", "step_after",
	"shield_before", "shield_after", "tactic", "impact", "code_hit", "mark_hit",
	"repeat", "cap", "decay", "emotion", "strength",
]

static var path := "user://logs/turns.log"


static func write(row: Dictionary) -> void:
	var clean := {}
	for key in ALLOWED:
		if row.has(key):
			clean[key] = row[key]
	var folder := path.get_base_dir()
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(folder))
	_rotate()
	var file := FileAccess.open(path, FileAccess.READ_WRITE)
	if file == null:
		file = FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return
	file.seek_end()
	file.store_line(JSON.stringify(clean))
	file.close()


static func last_ready_line() -> String:
	if not FileAccess.file_exists(path):
		return ""
	var text := FileAccess.get_file_as_string(path)
	var lines := text.split("\n", false)
	for index in range(lines.size() - 1, -1, -1):
		var line := str(lines[index]).strip_edges()
		if not line.begins_with("{"):
			continue
		var parsed: Variant = JSON.parse_string(line)
		if parsed is Dictionary and (parsed as Dictionary).has("reply_ready_s") and str((parsed as Dictionary).get("error", "")) == "":
			var row := parsed as Dictionary
			var waited := -1.0
			if row.has("judge_wait_s"):
				waited = float(row.get("judge_wait_s"))
			return ready_line(float(row.get("reply_ready_s")), int(row.get("requests", 1)), waited)
	return ""


static func ready_line(seconds: float, requests: int = 1, judge_wait: float = -1.0) -> String:
	var base := "реплика готова через %s с" % str("%.1f" % seconds).replace(".", ",")
	if judge_wait >= 0.0:
		var waited := str("%.1f" % judge_wait).replace(".", ",")
		return "%s (запросов: %d, ждали судью: %s с)" % [base, requests, waited]
	if requests <= 1:
		return base
	return "%s (запросов: %d)" % [base, requests]


static func _rotate() -> void:
	if not FileAccess.file_exists(path):
		return
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return
	var length := file.get_length()
	file.close()
	if length <= 1024 * 1024:
		return
	var old := path.replace("turns.log", "turns.old.log")
	var global_old := ProjectSettings.globalize_path(old)
	if FileAccess.file_exists(old):
		DirAccess.remove_absolute(global_old)
	DirAccess.rename_absolute(ProjectSettings.globalize_path(path), global_old)
