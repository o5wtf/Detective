extends TestCase
## Шаг 6б: поток JSON на записанных кусках, без сети.


func test_fields_arrive_in_chunks_and_a_number_waits() -> void:
	var reader := ReplyStream.new()
	reader.push_text("{\"emotion\":\"neutral\",\"reply\":")
	assert_false(reader.closed("reply"))
	assert_false(reader.broken())
	reader.push_text("\"Я здесь, у стойки.\"}")
	assert_true(reader.closed("reply"))
	assert_true(reader.closed("emotion"))
	assert_true(reader.complete())
	assert_eq(str(reader.fields().get("reply", "")), "Я здесь, у стойки.")
	var numbers := ReplyStream.new()
	numbers.push_text("{\"impact\":1")
	assert_false(numbers.closed("impact"))
	numbers.push_text("2}")
	assert_eq(int(numbers.fields().get("impact", 0)), 12)


func test_string_and_unicode_escape_can_split() -> void:
	var reader := ReplyStream.new()
	reader.push_text("{\"reply\":\"при")
	assert_false(reader.closed("reply"))
	assert_false(reader.broken())
	reader.push_text("вет\"}")
	assert_eq(str(reader.fields().get("reply", "")), "привет")
	var coded := ReplyStream.new()
	coded.push_text("{\"reply\":\"\\u041")
	assert_false(coded.closed("reply"))
	assert_false(coded.broken())
	coded.push_text("f\"}")
	assert_true(coded.complete())
	assert_eq(str(coded.fields().get("reply", "")), "П")


func test_break_after_reply_keeps_the_reply() -> void:
	var reader := ReplyStream.new()
	reader.push_text("{\"reply\":\"Я стоял у стойки и молчал.\"")
	assert_true(reader.closed("reply"))
	assert_false(reader.complete())
	assert_false(reader.broken())
	reader.push_text(", \"remark\": ???")
	assert_true(reader.broken())
	assert_true(reader.closed("reply"))
	assert_false(reader.complete())
	assert_eq(str(reader.fields().get("reply", "")), "Я стоял у стойки и молчал.")


func test_garbage_before_the_object_is_broken() -> void:
	var reader := ReplyStream.new()
	reader.push_text("мусор {\"reply\":\"да\"}")
	assert_true(reader.broken())
	assert_false(reader.closed("reply"))
	var fenced := ReplyStream.new()
	fenced.push_text("```json\n{\"reply\":\"да\"}")
	assert_false(fenced.broken())
	assert_eq(str(fenced.fields().get("reply", "")), "да")


func test_sse_bytes_survive_a_split_character() -> void:
	var model := "{\"reply\":\"П\"}"
	var event := "data: %s\n\n" % JSON.stringify({
		"candidates": [{"content": {"parts": [{"text": model}]}, "finishReason": "STOP"}],
	})
	var bytes := event.to_utf8_buffer()
	var split := -1
	for index in bytes.size():
		if bytes[index] == 0xD0:
			split = index
			break
	var reader := ReplyStream.new()
	if split > 0:
		assert_eq(reader.push_bytes(bytes.slice(0, split)), "")
		reader.push_bytes(bytes.slice(split))
	else:
		reader.push_bytes(bytes)
	reader.finish()
	assert_false(reader.broken())
	assert_eq(str(reader.fields().get("reply", "")), "П")
	assert_eq(reader.finish_reason, "STOP")
