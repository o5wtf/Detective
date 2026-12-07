extends TestCase
## Сводка замеров, ротация журнала и метка серии. Без ключа и без текстов реплик.


var _path := ""
var _max := 0
var _series := ""


func test_summary_median_worst_and_threshold() -> void:
	var rows: Array = []
	for index in 20:
		var wait_ms := 1000 if index < 10 else 3000
		var judge_wait := 0.25 if index < 18 else 0.5
		var row := {
			"input": "text",
			"error": "",
			"first_audio_ms": wait_ms,
			"judge": true,
			"judge_wait_s": judge_wait,
			"speech_end": 0.0 if index == 0 else 100.0,
		}
		if index == 0:
			row["repeat_reason"] = "judge_layer"
			row["rejected_marks"] = [{"id": "s1", "kind": "voiced", "reason": "нет в картине"}]
		elif index == 1:
			row["repeat_reason"] = "judge_show"
		elif index == 2:
			row["rejected_marks"] = [{"id": "e1", "kind": "gives_evidence", "reason": "не используется"}]
		rows.append(row)
	for index in 19:
		rows.append({
			"input": "voice",
			"error": "",
			"reply_ready_s": 1.5,
			"audio_s": 2.0,
			"judge": true,
			"judge_wait_s": 1.0,
			"transcript_mismatch": index < 2,
			"speech_end": 200.0,
		})
	for index in 20:
		rows.append({
			"input": "long",
			"error": "",
			"reply_ready_s": 4.0,
			"audio_s": 12.0,
			"judge": true,
			"judge_wait_s": 0.25,
			"speech_end": 3600.0 if index == 19 else 300.0,
		})
	var report := TurnLog.summarize(rows)
	var groups: Dictionary = report.get("groups", {})
	var text: Dictionary = groups.get("text", {})
	assert_eq(int(text.get("n", 0)), 20)
	assert_eq(float(text.get("median", -1.0)), 2.0)
	assert_eq(float(text.get("worst10", -1.0)), 3.0)
	assert_eq(int(text.get("judge_n", 0)), 20)
	assert_eq(float(text.get("judge_median", -1.0)), 0.25)
	assert_eq(float(text.get("judge_worst10", -1.0)), 0.5)
	assert_eq(str(text.get("threshold", "")), "passed")
	assert_eq(int(text.get("layer_n", 0)), 1)
	assert_eq(int(text.get("show_n", 0)), 1)
	assert_true(absf(float(text.get("layer_share", 0.0)) - 0.05) < 0.0001)
	assert_true(absf(float(text.get("show_share", 0.0)) - 0.05) < 0.0001)
	var voice: Dictionary = groups.get("voice", {})
	assert_eq(int(voice.get("n", 0)), 19)
	assert_eq(int(voice.get("judge_n", 0)), 19)
	assert_eq(str(voice.get("threshold", "")), "short")
	assert_eq(int(voice.get("mismatch_n", 0)), 2)
	assert_eq(float(voice.get("median", -1.0)), 1.5)
	var long_group: Dictionary = groups.get("long", {})
	assert_eq(int(long_group.get("judge_n", 0)), 20)
	assert_eq(float(long_group.get("judge_worst10", -1.0)), 0.25)
	assert_eq(str(long_group.get("threshold", "")), "clear")
	assert_eq(int(report.get("rejected", -1)), 1)
	assert_eq(int(report.get("voiced_lines", -1)), 20)
	assert_eq(float(report.get("voiced_per_hour", -1.0)), 20.0)
	var shown := TurnLog.summary_text_of(rows)
	assert_true(shown.contains("порог: пройден"))
	assert_true(shown.contains("порог: мало данных"))
	assert_true(shown.contains("порог: не пройден"))
	assert_true(shown.contains("Отклонённые отметки voiced: 1"))
	assert_false(shown.contains("gives_evidence"))
	assert_false(shown.contains("частота проверок"))


func test_log_has_no_key_and_no_dialogue() -> void:
	_keep()
	TurnLog.write({
		"t": 1,
		"speech_end": 1700000000,
		"model": "gemini-3.5-flash-lite",
		"role": "actor",
		"error": "",
		"requests": 1,
		"reply_ready_s": 1.2,
		"actor_repeat": true,
		"first_audio_ms": 1800,
		"reply": "секретная реплика про гардероб",
		"player": "Где ты был в полночь?",
		"heard": "я стоял у бара",
		"transcript": "я стоял у бара",
		"api_key": "SECRETKEY",
		"gemini_api_key": "SECRETKEY",
		"rejected_marks": [{
			"id": "s1",
			"kind": "voiced",
			"reason": "нет в картине",
			"text": "секретная реплика про гардероб",
			"quote": "Где ты был в полночь?",
		}],
	})
	var text := FileAccess.get_file_as_string(TurnLog.path)
	assert_false(text.contains("секретная реплика"))
	assert_false(text.contains("Где ты был"))
	assert_false(text.contains("я стоял у бара"))
	assert_false(text.contains("SECRETKEY"))
	assert_true(text.contains("gemini-3.5-flash-lite"))
	assert_true(text.contains("s1"))
	var line := TurnLog.developer_line()
	assert_true(line.contains("конец речи"))
	assert_true(line.contains("первый звук"))
	assert_true(line.contains("повтор да"))
	assert_false(line.contains("секретная"))
	var copied := TurnLog.journal_text()
	assert_false(copied.contains("секретная реплика"))
	assert_false(copied.contains("SECRETKEY"))
	assert_false(copied.contains("Где ты был"))
	_restore()


func test_log_rotates_past_one_megabyte() -> void:
	_keep()
	assert_eq(TurnLog.max_bytes, TurnLog.LIMIT)
	assert_eq(TurnLog.LIMIT, 1024 * 1024)
	TurnLog.max_bytes = 32
	TurnLog.write({"t": 1, "model": "first-model", "role": "actor", "reply_ready_s": 1.0, "error": ""})
	TurnLog.write({"t": 2, "model": "second-model", "role": "actor", "reply_ready_s": 2.0, "error": ""})
	assert_true(FileAccess.file_exists(TurnLog.old_path()))
	var fresh := FileAccess.get_file_as_string(TurnLog.path)
	var old := FileAccess.get_file_as_string(TurnLog.old_path())
	assert_true(fresh.contains("second-model"))
	assert_false(fresh.contains("first-model"))
	assert_true(old.contains("first-model"))
	assert_false(old.contains("second-model"))
	_restore()


func test_series_label_is_written_into_rows() -> void:
	_keep()
	assert_eq(TurnLog.begin_series(true, 500), "")
	assert_eq(TurnLog.series_label, "")
	var label := TurnLog.begin_series(true, 400)
	assert_eq(label, "vpn=да пауза=400")
	TurnLog.write({"t": 1, "model": "gemini-3.5-flash-lite", "role": "actor", "error": "", "reply_ready_s": 1.0})
	TurnLog.end_series()
	TurnLog.write({"t": 2, "model": "gemini-3.5-flash-lite", "role": "actor", "error": "", "reply_ready_s": 1.1})
	var quiet := TurnLog.begin_series(false, 800)
	assert_eq(quiet, "vpn=нет пауза=800")
	TurnLog.write({"t": 3, "model": "gemini-3.5-flash-lite", "role": "actor", "error": "", "reply_ready_s": 1.2, "reply": "нельзя писать реплику"})
	TurnLog.end_series()
	var rows := TurnLog.read_rows()
	assert_eq(rows.size(), 3)
	assert_eq(str((rows[0] as Dictionary).get("series", "")), "vpn=да пауза=400")
	assert_false((rows[1] as Dictionary).has("series"))
	assert_eq(str((rows[2] as Dictionary).get("series", "")), "vpn=нет пауза=800")
	var text := FileAccess.get_file_as_string(TurnLog.path)
	assert_false(text.contains("нельзя писать реплику"))
	_restore()


func _keep() -> void:
	_path = TurnLog.path
	_max = TurnLog.max_bytes
	_series = TurnLog.series_label
	TurnLog.series_label = ""
	TurnLog.path = "user://logs/measure_turns.log"
	var old := TurnLog.old_path()
	if FileAccess.file_exists(TurnLog.path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(TurnLog.path))
	if FileAccess.file_exists(old):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(old))


func _restore() -> void:
	TurnLog.end_series()
	TurnLog.series_label = _series
	TurnLog.max_bytes = _max
	TurnLog.path = _path


func test_latency_events_keep_line_correlation_after_another_turn() -> void:
	var previous := TurnLog.path
	TurnLog.path = "user://test-latency-events.log"
	var timing_path := TurnLog.path.get_basename() + "-timing.jsonl"
	DirAccess.remove_absolute(timing_path)
	TurnTiming.link_line("turn-a", "line-a")
	TurnTiming.link_line("turn-b", "line-b")
	TurnTiming.voice_event("line-a", "first_pcm")
	TurnTiming.voice_event("line-b", "tts_cache", true)
	var lines := FileAccess.get_file_as_string(timing_path).split("\n", false)
	assert_eq(lines.size(), 2)
	var first: Dictionary = JSON.parse_string(lines[0])
	var second: Dictionary = JSON.parse_string(lines[1])
	assert_eq(first.turn_id, "turn-a")
	assert_eq(first.line_id, "line-a")
	assert_eq(second.turn_id, "turn-b")
	assert_eq(second.value, true)
	DirAccess.remove_absolute(timing_path)
	TurnLog.path = previous


func test_playback_time_joins_nested_audio_events_to_the_right_turn() -> void:
	var rows := [{"turn_id": "a"}, {"turn_id": "b"}]
	TurnLog._apply_playback_times(rows, [
		{"turn_id": "a", "event": "vad_end", "ms": 10},
		{"turn_id": "a", "event": "turn_start", "ms": 50},
		{"turn_id": "b", "event": "turn_start", "ms": 60},
		{"turn_id": "a", "event": "playback_start", "ms": 90},
		{"turn_id": "a", "event": "playback_start", "ms": 100},
	])
	assert_eq(rows[0].first_audio_ms, 80)
	assert_false(rows[1].has("first_audio_ms"))
