class_name SpendMeter
extends RefCounted
## Расход по прайсу Gemini, paid tier. Ключ сюда не пишется.
## Цены за 1 млн токенов, USD, страница Google AI «Gemini API pricing» на 17 ноября 2026.
## Выход включает токены рассуждений. У gemini-3.6-flash до 31 декабря 2026 Introductory rate.

## Подменяется в тестах, чтобы не писать расход в настоящий user://config.cfg.
static var store_path: String = "user://config.cfg"

## Доллары за 1 млн токенов. Когда Google меняет прайс, правится эта таблица.
## Озвучка берёт числа из GeminiTtsBackend: они же идут в запрос, оценка не расходится.
const PRICE_TABLE := {
	"gemini-3.5-flash-lite": {"input": 0.30, "output": 2.50},
	## Пик DeepSeek flash, USD за 1 млн. Попадание в кэш ≈ в 50 раз дешевле промаха. Вне пика цены ниже.
	"deepseek-flash": {"input": 0.30, "cache_hit": 0.006, "output": 1.20},
}


static var session_usd: float = 0.0
static var session_stt_usd: float = 0.0
static var now_override: int = -1

static func cost_usd(model: String, prompt_tokens: int, thought_tokens: int, output_tokens: int) -> float:
	var prices := _prices(model)
	if prices.is_empty():
		return 0.0
	var prompt := maxi(prompt_tokens, 0)
	var output := maxi(thought_tokens, 0) + maxi(output_tokens, 0)
	return (float(prompt) * float(prices["input"]) + float(output) * float(prices["output"])) / 1000000.0


## miss — токены без кэша, hit — prompt_cache_hit_tokens. Если сервер прислал только prompt_tokens, это промах.
static func note_deepseek(model: String, miss_tokens: int, hit_tokens: int, output_tokens: int, role: String = "") -> void:
	var prices := _prices(model)
	var miss := maxi(miss_tokens, 0)
	var hit := maxi(hit_tokens, 0)
	var output := maxi(output_tokens, 0)
	var cost := 0.0
	if not prices.is_empty():
		var hit_price := float(prices.get("cache_hit", prices.get("input", 0.0)))
		cost = (float(miss) * float(prices.get("input", 0.0)) + float(hit) * hit_price + float(output) * float(prices.get("output", 0.0))) / 1000000.0
	var prompt := miss + hit
	var counted := 1 if cost > 0.0 or prompt > 0 or output > 0 else 0
	var billed := cost if cost > 0.0 else 0.0
	_add_today(counted, billed, prompt, output)
	if role.strip_edges() != "":
		_add_role(role, counted, billed, prompt, output)
		_add_int("role_%s_requests" % role, 1)
	if cost <= 0.0:
		return
	session_usd += cost
	_add_total(cost)


static func note(model: String, prompt_tokens: int, thought_tokens: int, output_tokens: int, role: String = "") -> void:
	var cost := cost_usd(model, prompt_tokens, thought_tokens, output_tokens)
	var prompt := maxi(prompt_tokens, 0)
	var output := maxi(thought_tokens, 0) + maxi(output_tokens, 0)
	var counted := 1 if cost > 0.0 or prompt > 0 or output > 0 else 0
	var billed := cost if cost > 0.0 else 0.0
	_add_today(counted, billed, prompt, output)
	var named := role.strip_edges()
	if named == "" and SettingsStore.TTS_MODELS.has(model):
		named = "tts"
	if named != "":
		_add_role(named, counted, billed, prompt, output)
	if role != "":
		_add_int("role_%s_requests" % role, 1)
		if cost > 0.0:
			_add_named("role_%s_usd" % role, cost)
	if role == "summary":
		_add_fold(counted, billed)
	if role == "check":
		_add_check(counted, billed)
	if cost <= 0.0:
		return
	session_usd += cost
	_add_total(cost)


static func check_today() -> Dictionary:
	return _day_pair("check_day", "check_requests", "check_usd")


static func fold_today() -> Dictionary:
	var file := ConfigFile.new()
	if file.load(store_path) != OK:
		return {"requests": 0, "usd": 0.0}
	if str(file.get_value("spend", "fold_day", "")) != _today_key():
		return {"requests": 0, "usd": 0.0}
	return {
		"requests": int(file.get_value("spend", "fold_requests", 0)),
		"usd": float(file.get_value("spend", "fold_usd", 0.0)),
	}


static func today() -> Dictionary:
	var file := ConfigFile.new()
	if file.load(store_path) != OK:
		return {"requests": 0, "usd": 0.0}
	if str(file.get_value("spend", "today_day", "")) != _today_key():
		return {"requests": 0, "usd": 0.0}
	return {
		"requests": int(file.get_value("spend", "today_requests", 0)),
		"usd": float(file.get_value("spend", "today_usd", 0.0)),
		"prompt_tokens": int(file.get_value("spend", "today_prompt_tokens", 0)),
		"output_tokens": int(file.get_value("spend", "today_output_tokens", 0)),
	}


## Inworld TTS-2: $25 за 1 млн символов. Список не сверялся живым ключом.
const INWORLD_USD_PER_MILLION_CHARS := 25.0
## Groq whisper-large-v3-turbo: $0.04 за час звука, минимум 10 секунд.
const GROQ_USD_PER_HOUR := 0.04
const GROQ_MIN_SECONDS := 10.0


static func chars_today() -> int:
	var file := ConfigFile.new()
	if file.load(store_path) != OK:
		return 0
	if str(file.get_value("spend", "tts_day", "")) != _today_key():
		return 0
	return int(file.get_value("spend", "tts_chars", 0))


static func note_chars(model: String, chars: int) -> void:
	var count := maxi(chars, 0)
	if count == 0:
		return
	var cost := 0.0
	if model == "inworld-tts-2":
		cost = float(count) * INWORLD_USD_PER_MILLION_CHARS / 1000000.0
	var file := ConfigFile.new()
	file.load(store_path)
	var day := _today_key()
	var same := str(file.get_value("spend", "tts_day", "")) == day
	var so_far := int(file.get_value("spend", "tts_chars", 0)) if same else 0
	file.set_value("spend", "tts_day", day)
	file.set_value("spend", "tts_chars", so_far + count)
	file.save(store_path)
	if cost <= 0.0:
		return
	session_usd += cost
	_add_total(cost)
	_add_role("tts", 1, cost, 0, 0)


static func note_audio_seconds(model: String, seconds: float) -> void:
	var heard := maxf(seconds, 0.0)
	if heard <= 0.0:
		return
	var billed := heard
	var cost := 0.0
	if model == "whisper-large-v3-turbo":
		billed = maxf(heard, GROQ_MIN_SECONDS)
		cost = billed / 3600.0 * GROQ_USD_PER_HOUR
	if cost <= 0.0:
		return
	session_usd += cost
	session_stt_usd += cost
	_add_total(cost)
	_add_named("stt_usd", cost)
	_add_role("stt", 1, cost, 0, 0)


static func note_stt(model: String, prompt_tokens: int, output_tokens: int) -> void:
	var cost := cost_usd(model, prompt_tokens, 0, output_tokens)
	var prompt := maxi(prompt_tokens, 0)
	var output := maxi(output_tokens, 0)
	var counted := 1 if cost > 0.0 or prompt > 0 or output > 0 else 0
	var billed := cost if cost > 0.0 else 0.0
	_add_today(counted, billed, prompt, output)
	_add_role("stt", counted, billed, prompt, output)
	if cost <= 0.0:
		return
	session_usd += cost
	session_stt_usd += cost
	_add_total(cost)
	_add_named("stt_usd", cost)


static func stt_total_usd() -> float:
	var file := ConfigFile.new()
	if file.load(store_path) != OK:
		return 0.0
	return float(file.get_value("spend", "stt_usd", 0.0))


static func total_usd() -> float:
	return float(totals().get("usd", 0.0))


static func totals() -> Dictionary:
	var file := ConfigFile.new()
	if file.load(store_path) != OK:
		return {"requests": 0, "usd": 0.0, "prompt_tokens": 0, "output_tokens": 0}
	return {
		"requests": int(file.get_value("spend", "total_requests", 0)),
		"usd": float(file.get_value("spend", "total_usd", 0.0)),
		"prompt_tokens": int(file.get_value("spend", "total_prompt_tokens", 0)),
		"output_tokens": int(file.get_value("spend", "total_output_tokens", 0)),
	}


static func roles() -> Dictionary:
	var file := ConfigFile.new()
	if file.load(store_path) != OK:
		return {}
	var raw: Variant = file.get_value("spend", "by_role", {})
	if raw is Dictionary:
		return (raw as Dictionary).duplicate(true)
	return {}


static func format_usd(amount: float) -> String:
	return "$%.6f" % amount


static func _prices(model: String) -> Dictionary:
	if PRICE_TABLE.has(model):
		return PRICE_TABLE[model]
	match model:
		"gemini-3.6-flash":
			if _after_introductory_rate():
				return {"input": 1.50, "output": 7.50}
			return {"input": 0.75, "output": 3.75}
		"gemini-3.8-flash-lite-tts":
			return {"input": GeminiTtsBackend.INPUT_USD_PER_MILLION, "output": GeminiTtsBackend.OUTPUT_USD_PER_MILLION}
		"gemini-3.8-flash-tts":
			return {"input": GeminiTtsBackend.FLASH_INPUT_USD_PER_MILLION, "output": GeminiTtsBackend.FLASH_OUTPUT_USD_PER_MILLION}
		_:
			return {}


static func _after_introductory_rate() -> bool:
	var date := Time.get_date_dict_from_system()
	return int(date.get("year", 2026)) >= 2027


static func _today_key() -> String:
	var now := now_override if now_override >= 0 else int(Time.get_unix_time_from_system())
	return PacificTime.local_day(now)


static func _add_today(requests: int, usd: float, prompt: int = 0, output: int = 0) -> void:
	if requests <= 0 and usd <= 0.0 and prompt <= 0 and output <= 0:
		return
	var file := ConfigFile.new()
	file.load(store_path)
	var day := _today_key()
	var same := str(file.get_value("spend", "today_day", "")) == day
	var count := int(file.get_value("spend", "today_requests", 0)) if same else 0
	var amount := float(file.get_value("spend", "today_usd", 0.0)) if same else 0.0
	var in_tokens := int(file.get_value("spend", "today_prompt_tokens", 0)) if same else 0
	var out_tokens := int(file.get_value("spend", "today_output_tokens", 0)) if same else 0
	file.set_value("spend", "today_day", day)
	file.set_value("spend", "today_requests", count + requests)
	file.set_value("spend", "today_usd", amount + usd)
	file.set_value("spend", "today_prompt_tokens", in_tokens + prompt)
	file.set_value("spend", "today_output_tokens", out_tokens + output)
	file.set_value("spend", "total_requests", int(file.get_value("spend", "total_requests", 0)) + requests)
	file.set_value("spend", "total_prompt_tokens", int(file.get_value("spend", "total_prompt_tokens", 0)) + prompt)
	file.set_value("spend", "total_output_tokens", int(file.get_value("spend", "total_output_tokens", 0)) + output)
	file.save(store_path)


static func _add_role(role: String, requests: int, usd: float, prompt: int, output: int) -> void:
	if role == "" or (requests <= 0 and usd <= 0.0 and prompt <= 0 and output <= 0):
		return
	var file := ConfigFile.new()
	file.load(store_path)
	var raw: Variant = file.get_value("spend", "by_role", {})
	var map: Dictionary = (raw as Dictionary).duplicate(true) if raw is Dictionary else {}
	var row: Variant = map.get(role, {})
	var current: Dictionary = (row as Dictionary).duplicate(true) if row is Dictionary else {}
	current["requests"] = int(current.get("requests", 0)) + requests
	current["usd"] = float(current.get("usd", 0.0)) + usd
	current["prompt_tokens"] = int(current.get("prompt_tokens", 0)) + prompt
	current["output_tokens"] = int(current.get("output_tokens", 0)) + output
	map[role] = current
	file.set_value("spend", "by_role", map)
	file.save(store_path)


static func _add_fold(requests: int, usd: float) -> void:
	_add_day("fold_day", "fold_requests", "fold_usd", requests, usd)


static func _add_check(requests: int, usd: float) -> void:
	_add_day("check_day", "check_requests", "check_usd", requests, usd)


static func _day_pair(day_key: String, count_key: String, usd_key: String) -> Dictionary:
	var file := ConfigFile.new()
	if file.load(store_path) != OK:
		return {"requests": 0, "usd": 0.0}
	if str(file.get_value("spend", day_key, "")) != _today_key():
		return {"requests": 0, "usd": 0.0}
	return {
		"requests": int(file.get_value("spend", count_key, 0)),
		"usd": float(file.get_value("spend", usd_key, 0.0)),
	}


static func _add_day(day_key: String, count_key: String, usd_key: String, requests: int, usd: float) -> void:
	if requests <= 0 and usd <= 0.0:
		return
	var file := ConfigFile.new()
	file.load(store_path)
	var day := _today_key()
	var same := str(file.get_value("spend", day_key, "")) == day
	var count := int(file.get_value("spend", count_key, 0)) if same else 0
	var amount := float(file.get_value("spend", usd_key, 0.0)) if same else 0.0
	file.set_value("spend", day_key, day)
	file.set_value("spend", count_key, count + requests)
	file.set_value("spend", usd_key, amount + usd)
	file.save(store_path)


static func _add_total(cost: float) -> void:
	var file := ConfigFile.new()
	file.load(store_path)
	var total := float(file.get_value("spend", "total_usd", 0.0)) + cost
	file.set_value("spend", "total_usd", total)
	file.save(store_path)


static func _add_int(key: String, amount: int) -> void:
	if amount == 0:
		return
	var file := ConfigFile.new()
	file.load(store_path)
	file.set_value("spend", key, int(file.get_value("spend", key, 0)) + amount)
	file.save(store_path)


static func _add_named(key: String, cost: float) -> void:
	var file := ConfigFile.new()
	file.load(store_path)
	var total := float(file.get_value("spend", key, 0.0)) + cost
	file.set_value("spend", key, total)
	file.save(store_path)
