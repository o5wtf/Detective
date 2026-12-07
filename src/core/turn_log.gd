class_name TurnLog
extends RefCounted
## Журнал ходов: одна JSON-строка, без ключа и без текстов (ARCHITECTURE §5.3).
## Сводка и серия замеров считаются по этим же строкам.

const ALLOWED: PackedStringArray = [
	"t", "turn_id", "speech_end", "model", "models", "role", "reply_ready_s", "requests", "retries", "ceiling",
	"error", "actor_repeat", "actor_first_byte_ms", "actor_reply_ms",
	"input", "audio_s", "series", "first_audio_ms", "transcript_mismatch",
	"judge", "judge_start_ms", "judge_reply_ms", "judge_wait_s", "judge_error", "judge_named", "repeat_reason",
	"rejected_marks",
	"character", "tension_before", "tension_after", "step_before", "step_after",
	"shield_before", "shield_after", "tactic", "impact", "code_hit", "mark_hit",
	"repeat", "cap", "decay", 	"emotion", "strength",
	"prompt_cache_hit_tokens", "prompt_cache_miss_tokens",
]

const LIMIT := 1024 * 1024
const LONG_S := 10.0
const JUDGE_SAMPLE := 20
const JUDGE_LIMIT_S := 0.3
const GROUPS: PackedStringArray = ["text", "voice", "long"]

static var path := "user://logs/turns.log"
static var max_bytes: int = LIMIT
static var series_label := ""


static func begin_series(vpn: bool, pause_ms: int) -> String:
	if pause_ms != 400 and pause_ms != 600 and pause_ms != 800:
		return ""
	series_label = "vpn=%s пауза=%d" % ["да" if vpn else "нет", pause_ms]
	return series_label


static func end_series() -> void:
	series_label = ""


static func write(row: Dictionary) -> void:
	var clean := _clean(row)
	if series_label != "":
		clean["series"] = series_label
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
	var rows := _rows_in(path)
	for index in range(rows.size() - 1, -1, -1):
		var row: Dictionary = rows[index]
		if row.has("reply_ready_s") and str(row.get("error", "")) == "":
			var waited := -1.0
			if row.has("judge_wait_s"):
				waited = float(row.get("judge_wait_s"))
			return ready_line(float(row.get("reply_ready_s")), int(row.get("requests", 1)), waited)
	return ""


static func developer_line() -> String:
	var rows := _rows_in(path)
	if rows.is_empty():
		return ""
	var row: Dictionary = rows[rows.size() - 1]
	_apply_playback_times([row], _timing_rows())
	if not row.has("speech_end"):
		return ""
	var sound := "—"
	if row.has("first_audio_ms"):
		sound = _secs(float(row.get("first_audio_ms")) / 1000.0)
	var again := "да" if row.get("actor_repeat") == true else "нет"
	return "конец речи %s, первый звук %s, повтор %s" % [_clock(float(row.get("speech_end"))), sound, again]


static func ready_line(seconds: float, requests: int = 1, judge_wait: float = -1.0) -> String:
	var base := "реплика готова через %s с" % str("%.1f" % seconds).replace(".", ",")
	if judge_wait >= 0.0:
		var waited := str("%.1f" % judge_wait).replace(".", ",")
		return "%s (запросов: %d, ждали судью: %s с)" % [base, requests, waited]
	if requests <= 1:
		return base
	return "%s (запросов: %d)" % [base, requests]


static func read_rows() -> Array:
	var rows := _rows_in(old_path())
	rows.append_array(_rows_in(path))
	_apply_playback_times(rows, _timing_rows())
	return rows


static func _timing_rows() -> Array:
	var events := _rows_in(_timing_path() + ".old")
	events.append_array(_rows_in(_timing_path()))
	return events


static func _apply_playback_times(rows: Array, events: Array) -> void:
	var origins := {}
	var first_sound := {}
	for event in events:
		var id := str(event.get("turn_id", ""))
		if id == "":
			continue
		var ms := int(event.get("ms", 0))
		match str(event.get("event", "")):
			"mic_release", "vad_end", "ptt_retry", "vad_retry", "turn_start":
				if not origins.has(id):
					origins[id] = ms
			"playback_start":
				if not first_sound.has(id):
					first_sound[id] = ms
	for row in rows:
		var id := str(row.get("turn_id", ""))
		if origins.has(id) and first_sound.has(id) and first_sound[id] >= origins[id]:
			row["first_audio_ms"] = int(first_sound[id]) - int(origins[id])


static func summarize(rows: Array) -> Dictionary:
	var groups := {}
	for name in GROUPS:
		groups[name] = _empty_group()
	var rejected := 0
	var voiced := 0
	var earliest := -1.0
	var latest := -1.0
	for item in rows:
		if not (item is Dictionary):
			continue
		var row := item as Dictionary
		var name := group_of(row)
		var bucket: Dictionary = groups[name]
		bucket["n"] = int(bucket["n"]) + 1
		var wait := wait_s(row)
		if wait >= 0.0:
			(bucket["waits"] as Array).append(wait)
		if row.get("judge") == true and row.has("judge_wait_s"):
			bucket["judge_n"] = int(bucket["judge_n"]) + 1
			(bucket["judge_waits"] as Array).append(float(row.get("judge_wait_s")))
		var reason := str(row.get("repeat_reason", ""))
		if reason == "judge_layer":
			bucket["layer_n"] = int(bucket["layer_n"]) + 1
		elif reason == "judge_show":
			bucket["show_n"] = int(bucket["show_n"]) + 1
		if row.get("transcript_mismatch") == true:
			bucket["mismatch_n"] = int(bucket["mismatch_n"]) + 1
		rejected += rejected_voiced(row)
		if row.has("first_audio_ms"):
			voiced += 1
		if row.has("speech_end"):
			var stamp := float(row.get("speech_end"))
			if earliest < 0.0 or stamp < earliest:
				earliest = stamp
			if stamp > latest:
				latest = stamp
		groups[name] = bucket
	var result := {}
	for name in GROUPS:
		result[name] = _close_group(groups[name])
	var per_hour := -1.0
	if voiced > 0 and earliest >= 0.0 and latest - earliest >= 1.0:
		per_hour = float(voiced) / ((latest - earliest) / 3600.0)
	return {
		"groups": result,
		"rejected": rejected,
		"voiced_lines": voiced,
		"voiced_per_hour": per_hour,
	}


static func summary_text() -> String:
	return summary_text_of(read_rows())


static func summary_text_of(rows: Array) -> String:
	if rows.is_empty():
		return _redact("Сводка замеров\nЖурнал пуст.")
	var report := summarize(rows)
	var lines: PackedStringArray = PackedStringArray()
	lines.append("Сводка замеров")
	lines.append("Ожидание — до первого звука, если он есть, иначе до готовой реплики.")
	var titles := {"text": "Текст", "voice": "Голос", "long": "Длинные фразы"}
	var groups: Dictionary = report.get("groups", {})
	for name in GROUPS:
		var bucket: Dictionary = groups.get(name, {})
		lines.append("")
		lines.append("%s: ходов %d" % [str(titles[name]), int(bucket.get("n", 0))])
		lines.append("ожидание: медиана %s, худшие 10%% %s" % [_secs(float(bucket.get("median", -1.0))), _secs(float(bucket.get("worst10", -1.0)))])
		lines.append("судья: %d ходов, ожидание медиана %s, худшие 10%% %s" % [
			int(bucket.get("judge_n", 0)),
			_secs(float(bucket.get("judge_median", -1.0))),
			_secs(float(bucket.get("judge_worst10", -1.0))),
		])
		lines.append(_threshold_line(str(bucket.get("threshold", "short")), int(bucket.get("judge_n", 0))))
		lines.append("повтор актёра: снятие слоя %s (%d), «потребуй показать» %s (%d)" % [
			_pct(float(bucket.get("layer_share", 0.0))),
			int(bucket.get("layer_n", 0)),
			_pct(float(bucket.get("show_share", 0.0))),
			int(bucket.get("show_n", 0)),
		])
		lines.append("расхождения расшифровок: %d" % int(bucket.get("mismatch_n", 0)))
	lines.append("")
	lines.append("Отклонённые отметки voiced: %d" % int(report.get("rejected", 0)))
	var rate := float(report.get("voiced_per_hour", -1.0))
	if rate < 0.0:
		lines.append("Озвучек в час: мало времени (озвучено строк %d)" % int(report.get("voiced_lines", 0)))
	else:
		lines.append("Озвучек в час: %s (озвучено строк %d)" % [_num(rate), int(report.get("voiced_lines", 0))])
	return _redact("\n".join(lines))


static func journal_text() -> String:
	var lines: PackedStringArray = PackedStringArray()
	lines.append("Журнал ходов (без реплик)")
	for row in read_rows():
		lines.append(JSON.stringify(_clean(row)))
	for event in _timing_rows():
		lines.append(JSON.stringify(event))
	if lines.size() == 1:
		lines.append("(пусто)")
	return _redact("\n".join(lines))


static func copy_summary() -> String:
	var text := summary_text()
	DisplayServer.clipboard_set(text)
	return text


static func copy_journal() -> String:
	var text := journal_text()
	DisplayServer.clipboard_set(text)
	return text


static func old_path() -> String:
	return path.get_basename() + ".old.log"


static func group_of(row: Dictionary) -> String:
	var input := str(row.get("input", ""))
	if GROUPS.has(input):
		return input
	if float(row.get("audio_s", 0.0)) > LONG_S:
		return "long"
	if float(row.get("audio_s", 0.0)) > 0.0:
		return "voice"
	return "text"


static func wait_s(row: Dictionary) -> float:
	if row.has("first_audio_ms"):
		return maxf(float(row.get("first_audio_ms")) / 1000.0, 0.0)
	if row.has("reply_ready_s") and str(row.get("error", "")) == "":
		return maxf(float(row.get("reply_ready_s")), 0.0)
	return -1.0


static func rejected_voiced(row: Dictionary) -> int:
	var marks: Variant = row.get("rejected_marks", [])
	if not (marks is Array):
		return 0
	var count := 0
	for item in marks:
		if item is Dictionary:
			var kind := str((item as Dictionary).get("kind", (item as Dictionary).get("field", "")))
			if kind == "gives_evidence":
				continue
		count += 1
	return count


static func median(values: Array) -> float:
	if values.is_empty():
		return -1.0
	var sorted: Array = values.duplicate()
	sorted.sort()
	var count := sorted.size()
	if count % 2 == 1:
		return float(sorted[count / 2])
	return (float(sorted[count / 2 - 1]) + float(sorted[count / 2])) / 2.0


static func worst_tenth(values: Array) -> float:
	if values.is_empty():
		return -1.0
	var sorted: Array = values.duplicate()
	sorted.sort()
	var count := sorted.size()
	var tail := maxi(1, ceili(float(count) * 0.1))
	return float(sorted[count - tail])


static func threshold_flag(judge_waits: Array) -> String:
	if judge_waits.size() < JUDGE_SAMPLE:
		return "short"
	if worst_tenth(judge_waits) > JUDGE_LIMIT_S:
		return "passed"
	return "clear"


static func _empty_group() -> Dictionary:
	return {
		"n": 0,
		"waits": [],
		"judge_n": 0,
		"judge_waits": [],
		"layer_n": 0,
		"show_n": 0,
		"mismatch_n": 0,
	}


static func _close_group(bucket: Dictionary) -> Dictionary:
	var count := int(bucket.get("n", 0))
	var judge_waits: Array = bucket.get("judge_waits", [])
	return {
		"n": count,
		"median": median(bucket.get("waits", [])),
		"worst10": worst_tenth(bucket.get("waits", [])),
		"judge_n": int(bucket.get("judge_n", 0)),
		"judge_median": median(judge_waits),
		"judge_worst10": worst_tenth(judge_waits),
		"threshold": threshold_flag(judge_waits),
		"layer_n": int(bucket.get("layer_n", 0)),
		"layer_share": float(bucket.get("layer_n", 0)) / float(count) if count > 0 else 0.0,
		"show_n": int(bucket.get("show_n", 0)),
		"show_share": float(bucket.get("show_n", 0)) / float(count) if count > 0 else 0.0,
		"mismatch_n": int(bucket.get("mismatch_n", 0)),
	}


static func _threshold_line(flag: String, judge_n: int) -> String:
	if flag == "passed":
		return "порог: пройден"
	if flag == "clear":
		return "порог: не пройден"
	return "порог: мало данных (%d из %d)" % [judge_n, JUDGE_SAMPLE]


static func _clean(row: Dictionary) -> Dictionary:
	var clean := {}
	for key in ALLOWED:
		if key == "series" or not row.has(key):
			continue
		if key == "rejected_marks":
			var marks := _marks(row[key])
			if not marks.is_empty():
				clean[key] = marks
			continue
		if key == "models":
			var models := _models_of(row[key])
			if not models.is_empty():
				clean[key] = models
			continue
		clean[key] = _scrub(row[key])
	if row.has("series"):
		var label := str(row.get("series", "")).strip_edges()
		if label.begins_with("vpn=") and label.contains("пауза="):
			clean["series"] = label
	return clean


static func _marks(value: Variant) -> Array:
	var found: Array = []
	if not (value is Array):
		return found
	for item in value:
		if item is Dictionary:
			var body := item as Dictionary
			var kind := str(body.get("kind", body.get("field", ""))).strip_edges()
			var mark := {}
			if body.has("id"):
				mark["id"] = str(body.get("id", ""))
			elif body.has("label"):
				mark["id"] = str(body.get("label", ""))
			if body.has("reason"):
				mark["reason"] = str(body.get("reason", ""))
			if kind != "":
				mark["kind"] = kind
			if not mark.is_empty():
				found.append(_scrub(mark))
		else:
			var label := str(item).strip_edges()
			if label != "":
				found.append(_scrub(label))
	return found


static func _models_of(value: Variant) -> Array:
	var found: Array = []
	if not (value is Array):
		return found
	for item in value:
		if not (item is Dictionary):
			continue
		var body := item as Dictionary
		var role := str(body.get("role", "")).strip_edges()
		var model := str(body.get("model", "")).strip_edges()
		if role == "" or model == "":
			continue
		found.append({"role": _scrub(role), "model": _scrub(model)})
	return found


static func _rows_in(file_path: String) -> Array:
	var rows: Array = []
	if not FileAccess.file_exists(file_path):
		return rows
	for line in FileAccess.get_file_as_string(file_path).split("\n", false):
		var parsed: Variant = JSON.parse_string(str(line).strip_edges())
		if parsed is Dictionary:
			rows.append(parsed)
	return rows


static func _lines_of(file_path: String) -> PackedStringArray:
	if not FileAccess.file_exists(file_path):
		return PackedStringArray()
	var lines := PackedStringArray()
	for line in FileAccess.get_file_as_string(file_path).split("\n", false):
		var trimmed := str(line).strip_edges()
		if trimmed != "":
			lines.append(trimmed)
	return lines


static func _rotate() -> void:
	if not FileAccess.file_exists(path):
		return
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return
	var length := file.get_length()
	file.close()
	if length <= max_bytes:
		return
	var old := old_path()
	var global_old := ProjectSettings.globalize_path(old)
	if FileAccess.file_exists(old):
		DirAccess.remove_absolute(global_old)
	DirAccess.rename_absolute(ProjectSettings.globalize_path(path), global_old)


static func _clock(unix_time: float) -> String:
	var bias_min := int(Time.get_time_zone_from_system().get("bias", 0))
	var date := Time.get_datetime_dict_from_unix_time(int(unix_time) - bias_min * 60)
	return "%02d:%02d:%02d" % [int(date.get("hour", 0)), int(date.get("minute", 0)), int(date.get("second", 0))]


static func _secs(value: float) -> String:
	if value < 0.0:
		return "—"
	return "%s с" % str("%.1f" % value).replace(".", ",")


static func _num(value: float) -> String:
	return str("%.1f" % value).replace(".", ",")


static func _pct(share: float) -> String:
	return "%s%%" % str("%.1f" % (share * 100.0)).replace(".", ",")


static func _scrub(value: Variant) -> Variant:
	if value is String:
		return _redact(value)
	if value is Dictionary:
		var copy := {}
		for key in value:
			copy[key] = _scrub(value[key])
		return copy
	if value is Array:
		var copy: Array = []
		for item in value:
			copy.append(_scrub(item))
		return copy
	return value


static func _redact(text: String) -> String:
	var cleaned := text
	var secrets: PackedStringArray = PackedStringArray()
	if SettingsStore != null:
		var store := SettingsStore.load_current()
		var keys := store.redaction_keys()
		for key in keys:
			var secret := str(key).strip_edges()
			if secret != "":
				secrets.append(secret)
	for env_name in ["GEMINI_API_KEY", "GEMINI_API_KEY_PAID", "DEEPSEEK_API_KEY", "INWORLD_US_API_KEY", "INWORLD_API_KEY", "INWORLD_STT_API_KEY"]:
		var env := OS.get_environment(env_name).strip_edges()
		if env != "":
			secrets.append(env)
	for secret in secrets:
		cleaned = cleaned.replace(secret, "[redacted]")
	return cleaned


## Хронология отдельно от сводки ходов. Поля событий задаются кодом.
static func timing(turn_id: String, line_id: String, event: String, value: Variant = null) -> void:
	var target := _timing_path()
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(target.get_base_dir()))
	if FileAccess.file_exists(target) and FileAccess.get_size(target) >= max_bytes:
		DirAccess.rename_absolute(ProjectSettings.globalize_path(target), ProjectSettings.globalize_path(target + ".old"))
	var file := FileAccess.open(target, FileAccess.READ_WRITE if FileAccess.file_exists(target) else FileAccess.WRITE)
	if file == null:
		return
	file.seek_end()
	var row := {"turn_id": turn_id, "line_id": line_id, "event": event, "ms": Time.get_ticks_msec()}
	if value != null:
		row["value"] = value
	if series_label != "":
		row["series"] = series_label
	file.store_line(JSON.stringify(row))


static func _timing_path() -> String:
	return path.get_basename() + "-timing.jsonl"
