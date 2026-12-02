class_name SpendMeter
extends RefCounted
## Расход по прайсу Gemini, paid tier. Ключ сюда не пишется.
## Цены за 1 млн токенов, USD, страница Google AI «Gemini API pricing» на 17 ноября 2026.
## Выход включает токены рассуждений. У gemini-3.6-flash до 31 декабря 2026 Introductory rate.

## Подменяется в тестах, чтобы не писать расход в настоящий user://config.cfg.
static var store_path: String = "user://config.cfg"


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


static func note(model: String, prompt_tokens: int, thought_tokens: int, output_tokens: int, role: String = "") -> void:
	var cost := cost_usd(model, prompt_tokens, thought_tokens, output_tokens)
	var counted := 1 if cost > 0.0 or prompt_tokens > 0 or thought_tokens > 0 or output_tokens > 0 else 0
	_add_today(counted, cost if cost > 0.0 else 0.0)
	if role != "":
		_add_int("role_%s_requests" % role, 1)
		if cost > 0.0:
			_add_named("role_%s_usd" % role, cost)
	if role == "summary":
		_add_fold(counted, cost if cost > 0.0 else 0.0)
	if role == "check":
		_add_check(counted, cost if cost > 0.0 else 0.0)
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
	}


static func note_stt(model: String, prompt_tokens: int, output_tokens: int) -> void:
	var cost := cost_usd(model, prompt_tokens, 0, output_tokens)
	var counted := 1 if cost > 0.0 or prompt_tokens > 0 or output_tokens > 0 else 0
	_add_today(counted, cost if cost > 0.0 else 0.0)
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
	var file := ConfigFile.new()
	if file.load(store_path) != OK:
		return 0.0
	return float(file.get_value("spend", "total_usd", 0.0))


static func format_usd(amount: float) -> String:
	return "$%.6f" % amount


static func _prices(model: String) -> Dictionary:
	match model:
		"gemini-3.5-flash-lite":
			return {"input": 0.30, "output": 2.50}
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


static func _add_today(requests: int, usd: float) -> void:
	if requests <= 0 and usd <= 0.0:
		return
	var file := ConfigFile.new()
	file.load(store_path)
	var day := _today_key()
	var same := str(file.get_value("spend", "today_day", "")) == day
	var count := int(file.get_value("spend", "today_requests", 0)) if same else 0
	var amount := float(file.get_value("spend", "today_usd", 0.0)) if same else 0.0
	file.set_value("spend", "today_day", day)
	file.set_value("spend", "today_requests", count + requests)
	file.set_value("spend", "today_usd", amount + usd)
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
