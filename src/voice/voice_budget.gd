class_name VoiceBudget
extends RefCounted
## Дневной счётчик озвучки и пометки исчерпанных моделей. config.cfg, DATA_MODEL §5.1.
## Цифра «примерно 100» — оценка из ARCHITECTURE §6, не жёсткий стоп: стоп ставит ответ сервиса.


const PER_MODEL := 100
const PROBE_S := 3600

static var store_path: String = "user://config.cfg"
static var now_override: int = -1


static func chain() -> PackedStringArray:
	var file := ConfigFile.new()
	if file.load(store_path) == OK:
		return SettingsStore._tts_models(file)
	return SettingsStore.TTS_MODELS


static func now() -> int:
	if now_override >= 0:
		return now_override
	return int(Time.get_unix_time_from_system())


static func roll_day() -> void:
	var file := _file()
	var day := PacificTime.local_day(now())
	var stored := str(file.get_value("voice", "tts_day", "")).strip_edges()
	if stored == day:
		return
	file.set_value("voice", "tts_day", day)
	file.set_value("voice", "tts_count", {})
	file.set_value("voice", "tts_exhausted", {})
	file.save(store_path)
	if TtsQuota.store_path == store_path:
		TtsQuota.reset()


static func pretend() -> bool:
	var file := ConfigFile.new()
	if file.load(store_path) != OK:
		return false
	return bool(file.get_value("voice", "force_exhausted", false))


static func counts() -> Dictionary:
	roll_day()
	return _map("tts_count")


static func exhausted_at() -> Dictionary:
	roll_day()
	return _map("tts_exhausted")


static func count_of(model: String) -> int:
	return int(counts().get(model, 0))


static func is_exhausted(model: String) -> bool:
	if pretend():
		return true
	return exhausted_at().has(model)


static func probe_due(model: String) -> bool:
	if not exhausted_at().has(model):
		return false
	return now() - int(exhausted_at().get(model, 0)) >= PROBE_S


static func mark_success(model: String) -> void:
	if model == "":
		return
	roll_day()
	var file := _file()
	var map := _read_map(file, "tts_count")
	map[model] = int(map.get(model, 0)) + 1
	var gone := _read_map(file, "tts_exhausted")
	gone.erase(model)
	file.set_value("voice", "tts_count", _clean(map))
	file.set_value("voice", "tts_exhausted", _clean(gone))
	file.save(store_path)
	TtsQuota.clear(model)


static func mark_exhausted(model: String) -> void:
	if model == "":
		return
	roll_day()
	var file := _file()
	var gone := _read_map(file, "tts_exhausted")
	gone[model] = now()
	file.set_value("voice", "tts_exhausted", _clean(gone))
	file.save(store_path)


static func note_probe(model: String) -> void:
	mark_exhausted(model)


## Порядок попыток этой реплики: сначала просроченная проба, потом живые модели.
static func plan() -> PackedStringArray:
	roll_day()
	var order := PackedStringArray()
	if pretend():
		return order
	var open := PackedStringArray()
	var probe := ""
	var oldest := 0
	for model in chain():
		if not is_exhausted(model):
			open.append(model)
			continue
		if not probe_due(model):
			continue
		var stamp := int(exhausted_at().get(model, 0))
		if probe == "" or stamp < oldest:
			probe = model
			oldest = stamp
	if probe != "":
		order.append(probe)
	for model in open:
		if model != probe:
			order.append(model)
	return order


static func blocked() -> bool:
	return plan().is_empty()


static func remaining() -> int:
	if pretend():
		return 0
	var total := 0
	var used := counts()
	for model in chain():
		if is_exhausted(model):
			continue
		total += maxi(PER_MODEL - int(used.get(model, 0)), 0)
	return total


static func _file() -> ConfigFile:
	var file := ConfigFile.new()
	file.load(store_path)
	return file


static func _map(key: String) -> Dictionary:
	return _read_map(_file(), key)


static func _read_map(file: ConfigFile, key: String) -> Dictionary:
	var raw: Variant = file.get_value("voice", key, {})
	var map := {}
	if raw is Dictionary:
		for item in (raw as Dictionary).keys():
			map[str(item)] = int((raw as Dictionary)[item])
		return map
	var text := str(raw).strip_edges()
	if text == "":
		return map
	for piece in text.split("|", false):
		var pair := piece.split("=", true, 1)
		if pair.size() != 2:
			continue
		map[pair[0]] = int(pair[1])
	return map


static func _clean(map: Dictionary) -> Dictionary:
	var clean := {}
	for key in map.keys():
		clean[str(key)] = int(map[key])
	return clean
