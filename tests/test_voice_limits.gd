extends TestCase
## Дневные лимиты озвучки, кэш без модели и реплика без ремарки. Сети нет.

var _saved_cache_root := ""
var _saved_cache_max := 0


func test_cache_key_ignores_the_model() -> void:
	var left := TtsCache.key_for("gemini-3.8-flash-lite-tts", "Algenib", "нервно, заметно", "Я был внизу.")
	var right := TtsCache.key_for("gemini-3.8-flash-tts", "Algenib", "нервно, заметно", "Я был внизу.")
	assert_eq(left, right)
	assert_false(left == TtsCache.key_for("gemini-3.8-flash-tts", "Kore", "нервно, заметно", "Я был внизу."))
	assert_false(left == TtsCache.key_for("gemini-3.8-flash-tts", "Algenib", "нервно, заметно", "Я был наверху."))


func test_lru_keeps_current_case_greetings_and_fillers() -> void:
	_begin()
	var previous_max := TtsCache.max_bytes
	TtsCache.max_bytes = 300
	var greeting := TtsCache.key_for("", "Algenib", "сухо", "Добрый вечер.")
	var filler := TtsCache.key_for("", "Algenib", "", "Хм…")
	TtsCache.set_pins(PackedStringArray([greeting, filler]))
	var blob := PackedByteArray()
	blob.resize(100)
	TtsCache.write(greeting, blob)
	TtsCache.write(filler, blob)
	var old := TtsCache.key_for("", "Kore", "", "старая реплика")
	TtsCache.write(old, blob)
	var fresh := PackedByteArray()
	fresh.resize(150)
	var newer := TtsCache.key_for("", "Kore", "", "новая реплика")
	TtsCache.write(newer, fresh)
	assert_eq(TtsCache.read(greeting).size(), 100)
	assert_eq(TtsCache.read(filler).size(), 100)
	assert_eq(TtsCache.read(old).size(), 0)
	assert_eq(TtsCache.read(newer).size(), 150)
	assert_eq(TtsCache.MAX_BYTES_DEFAULT, 50 * 1024 * 1024)
	TtsCache.max_bytes = previous_max
	_end()


func _begin() -> void:
	_saved_cache_root = TtsCache.root_path
	_saved_cache_max = TtsCache.max_bytes
	TtsCache.root_path = "user://voice-limits-cache"
	TtsCache.max_bytes = TtsCache.MAX_BYTES_DEFAULT
	TtsCache.erase_all()


func _end() -> void:
	TtsCache.erase_all()
	TtsCache.set_pins(PackedStringArray())
	TtsCache.root_path = _saved_cache_root
	TtsCache.max_bytes = _saved_cache_max
