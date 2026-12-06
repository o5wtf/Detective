class_name SettingsStore
extends RefCounted
## user://config.cfg. Ключ хранится в файле настроек и не печатается.
## Ключи — DATA_MODEL §5.1. dialogue_model остаётся именем модели для игры: так читает клиент v1.

const PATH := "user://config.cfg"
const TTS_MODELS: PackedStringArray = [
	"gemini-3.8-flash-lite-tts",
	"gemini-3.8-flash-tts",
]

var provider: String = "deepseek"
var api_key: String = ""
var deepseek_key: String = ""
var _legacy_groq_key: String = ""
var inworld_key: String = ""
var inworld_stt_key: String = ""
var dialogue_model: String = LLMConfig.DEFAULT_DIALOGUE_MODEL
var text_scale: float = 1.0
## Строка времени хода. Пока экран допроса не собран, флаг просто хранится.
var timing_debug: bool = true
var voice_enabled: bool = true
## inworld по умолчанию. gemini — запасной путь, если в файле явно написано gemini.
var voice_engine: String = "inworld"
## Первая модель цепочки озвучки.
var tts_model: String = TTS_MODELS[0]
## Цепочка озвучки всегда идёт вниз по списку. Старый переключатель tts_auto удалён.
var tts_auto: bool = true
var mic_enabled: bool = true
var mic_mode: String = "push_to_talk"
var mic_key: int = KEY_SPACE
var mic_pause_ms: int = 700
var developer: bool = false
var stt_backend: String:
	get:
		return voice_engine
var mic_merged: bool = false
var fillers: bool = true
## Реплики сами не звучат: только кнопка ▶. Приветствия и междометия тоже молчат.
var on_tap: bool = false
## Временный переключатель «Служебного»: не звонить в озвучку, будто дневные лимиты кончились.
var force_exhausted: bool = false

static var _cached: SettingsStore
static var _cached_hash: String = ""
static var _cached_env: String = ""


static func invalidate_cache() -> void:
	_cached = null
	_cached_hash = ""
	_cached_env = ""
	LLMConfig.invalidate_cache()


static func load_current() -> SettingsStore:
	var env := _env_signature()
	var digest := _file_hash()
	if _cached != null and digest == _cached_hash and env == _cached_env:
		return _cached.detached()
	var store := SettingsStore.new()
	var config := LLMConfig.load_settings()
	store.provider = config.provider
	store.api_key = config.api_key
	store.deepseek_key = config.deepseek_key
	store.inworld_key = config.inworld_key
	store.inworld_stt_key = config.inworld_stt_key
	store.dialogue_model = config.dialogue_model
	var file := ConfigFile.new()
	var loaded := file.load(PATH) == OK
	store._legacy_groq_key = str(file.get_value("llm", "groq_api_key", "")).strip_edges()
	if store._legacy_groq_key == "" and OS.is_debug_build() and FileAccess.file_exists("res://config/dev.cfg"):
		var dev := ConfigFile.new()
		if dev.load("res://config/dev.cfg") == OK:
			store._legacy_groq_key = str(dev.get_value("llm", "groq_api_key", "")).strip_edges()
	if loaded and file.has_section_key("ui", "text_scale"):
		store.text_scale = scale_of(file.get_value("ui", "text_scale"))
	if loaded and file.has_section_key("llm", "timing_debug"):
		store.timing_debug = flag_of(file.get_value("llm", "timing_debug"), true)
	if loaded and file.has_section_key("voice", "enabled"):
		store.voice_enabled = flag_of(file.get_value("voice", "enabled"), true)
	if loaded and file.has_section_key("voice", "engine"):
		store.voice_engine = canonical_engine(str(file.get_value("voice", "engine")))
	var models := _tts_models(file if loaded else null)
	store.tts_model = models[0]
	if loaded and file.has_section_key("mic", "enabled"):
		store.mic_enabled = flag_of(file.get_value("mic", "enabled"), true)
	if loaded and file.has_section_key("mic", "mode"):
		store.mic_mode = "hands_free" if str(file.get_value("mic", "mode")) == "hands_free" else "push_to_talk"
	if loaded and file.has_section_key("mic", "key"):
		store.mic_key = key_of(file.get_value("mic", "key"))
	if loaded and file.has_section_key("mic", "pause_ms"):
		store.mic_pause_ms = pause_of(file.get_value("mic", "pause_ms"))
	if loaded and file.has_section_key("llm", "developer"):
		store.developer = flag_of(file.get_value("llm", "developer"), false)
	if loaded and file.has_section_key("mic", "merged"):
		store.mic_merged = flag_of(file.get_value("mic", "merged"), false)
	if loaded and file.has_section_key("voice", "fillers"):
		store.fillers = flag_of(file.get_value("voice", "fillers"), true)
	if loaded and file.has_section_key("voice", "on_tap"):
		store.on_tap = flag_of(file.get_value("voice", "on_tap"), false)
	if loaded and file.has_section_key("voice", "force_exhausted"):
		store.force_exhausted = flag_of(file.get_value("voice", "force_exhausted"), false)
	_cached = store
	_cached_hash = _file_hash()
	_cached_env = env
	return store.detached()


func detached() -> SettingsStore:
	var copy := SettingsStore.new()
	copy.provider = provider
	copy.api_key = api_key
	copy.deepseek_key = deepseek_key
	copy.inworld_key = inworld_key
	copy.inworld_stt_key = inworld_stt_key
	copy._legacy_groq_key = _legacy_groq_key
	copy.dialogue_model = dialogue_model
	copy.text_scale = text_scale
	copy.timing_debug = timing_debug
	copy.voice_enabled = voice_enabled
	copy.voice_engine = voice_engine
	copy.tts_model = tts_model
	copy.tts_auto = tts_auto
	copy.mic_enabled = mic_enabled
	copy.mic_mode = mic_mode
	copy.mic_key = mic_key
	copy.mic_pause_ms = mic_pause_ms
	copy.developer = developer
	copy.mic_merged = mic_merged
	copy.fillers = fillers
	copy.on_tap = on_tap
	copy.force_exhausted = force_exhausted
	return copy


func redaction_keys() -> PackedStringArray:
	return PackedStringArray([api_key, deepseek_key, inworld_key, inworld_stt_key, _legacy_groq_key, OS.get_environment("GROQ_API_KEY")])


static func _file_hash() -> String:
	if not FileAccess.file_exists(PATH):
		return ""
	return FileAccess.get_sha256(PATH)


static func canonical_engine(engine: String) -> String:
	if engine.strip_edges() == "gemini":
		return "gemini"
	return "inworld"


static func wants_merged_stt() -> bool:
	return load_current().mic_merged


## Быстрый режим: запись сразу актёру. Иначе сначала отдельное распознавание.
## Выключен в настройках или модель актёра не принимает звук (ARCHITECTURE §4.3).
static func wants_fast_voice() -> bool:
	var config := LLMConfig.load_settings()
	if config.provider == "deepseek":
		return false
	return fast_voice_on(load_current().mic_merged, config.actor_model)


static func fast_voice_on(merged: bool, actor_model: String) -> bool:
	return merged and ModelCatalog.supports(actor_model, "audio_in")


static func actor_streams() -> bool:
	var file := ConfigFile.new()
	if file.load(PATH) != OK:
		return true
	if not file.has_section_key("llm", "actor_stream"):
		return true
	return flag_of(file.get_value("llm", "actor_stream"), true)


static func mic_key_code() -> int:
	return load_current().mic_key


static func set_mic_key(code: int) -> bool:
	if not MicKey.allowed_code(code):
		return false
	save_value("mic", "key", code)
	return true


static func scale_of(value: Variant) -> float:
	if typeof(value) == TYPE_FLOAT or typeof(value) == TYPE_INT:
		return clampf(float(value), 0.85, 1.4)
	if typeof(value) == TYPE_STRING:
		var text := str(value).strip_edges().replace(",", ".")
		if text.is_valid_float():
			return clampf(float(text), 0.85, 1.4)
	return 1.0


static func pause_of(value: Variant) -> int:
	if typeof(value) == TYPE_FLOAT or typeof(value) == TYPE_INT:
		return clampi(int(value), 400, 2000)
	if typeof(value) == TYPE_STRING and str(value).strip_edges().is_valid_int():
		return clampi(int(str(value).strip_edges()), 400, 2000)
	return 700


static func key_of(value: Variant) -> int:
	var code := KEY_SPACE
	if typeof(value) == TYPE_INT or typeof(value) == TYPE_FLOAT:
		code = int(value)
	elif typeof(value) == TYPE_STRING and str(value).strip_edges().is_valid_int():
		code = int(str(value).strip_edges())
	else:
		return KEY_SPACE
	if MicKey.allowed_code(code):
		return code
	return KEY_SPACE


static func flag_of(value: Variant, fallback: bool) -> bool:
	if typeof(value) == TYPE_BOOL:
		return bool(value)
	return fallback


static func last_case_id() -> String:
	var file := ConfigFile.new()
	if file.load(PATH) != OK:
		return ""
	return str(file.get_value("game", "last_case_id", "")).strip_edges()


static func set_last_case_id(case_id: String) -> void:
	save_value("game", "last_case_id", case_id.strip_edges())


static func save_value(section: String, key: String, value: Variant) -> void:
	var file := ConfigFile.new()
	file.load(PATH)
	if section == "llm" and (key == "api_key" or key == "deepseek_api_key" or key == "inworld_api_key" or key == "inworld_stt_api_key"):
		value = str(value).strip_edges()
	elif section == "ui" and key == "text_scale":
		value = scale_of(value)
	elif section == "mic" and key == "pause_ms":
		value = pause_of(value)
	elif section == "mic" and key == "key":
		var code := KEY_NONE
		if typeof(value) == TYPE_INT or typeof(value) == TYPE_FLOAT:
			code = int(value)
		if not MicKey.allowed_code(code):
			return
		value = code
	elif section == "mic" and key == "mode":
		value = "hands_free" if str(value) == "hands_free" else "push_to_talk"
	file.set_value(section, key, value)
	invalidate_cache()
	file.save(PATH)


static func save_values(provider: String, api_key: String, dialogue_model: String, text_scale: float, timing_debug: Variant = null, voice_enabled: Variant = null, _voice_engine: Variant = null, _voice_intonation: Variant = null, mic_enabled: Variant = null, mic_mode: Variant = null, _stt_backend: Variant = null, _stt_offline: Variant = null, tts_model: Variant = null, _tts_auto: Variant = null, _chirp_key: Variant = null, mic_pause_ms: Variant = null, developer: Variant = null) -> void:
	var file := ConfigFile.new()
	file.load(PATH)
	file.set_value("llm", "provider", provider)
	file.set_value("llm", "api_key", api_key.strip_edges())
	var model := LLMConfig.canonical_model(dialogue_model)
	for key in ["actor_model", "judge_model", "summary_model"]:
		file.set_value("llm", key, model)
	file.set_value("llm", "stt_model", LLMConfig.canonical_stt(str(file.get_value("llm", "stt_model", ""))))
	if file.has_section_key("llm", "dialogue_model"):
		file.erase_section_key("llm", "dialogue_model")
	if not LLMConfig.EDITOR_MODELS.has(str(file.get_value("llm", "editor_model", "")).strip_edges()):
		file.set_value("llm", "editor_model", LLMConfig.DEFAULT_EDITOR_MODEL)
	file.set_value("llm", "settings_version", LLMConfig.SETTINGS_VERSION)
	file.set_value("ui", "text_scale", scale_of(text_scale))
	if timing_debug != null:
		file.set_value("llm", "timing_debug", bool(timing_debug))
	if voice_enabled != null:
		file.set_value("voice", "enabled", bool(voice_enabled))
	if tts_model != null:
		file.set_value("voice", "tts_models", _ordered_tts(str(tts_model)))
	elif not file.has_section_key("voice", "tts_models"):
		file.set_value("voice", "tts_models", TTS_MODELS)
	if mic_enabled != null:
		file.set_value("mic", "enabled", bool(mic_enabled))
	if mic_mode != null:
		file.set_value("mic", "mode", "hands_free" if str(mic_mode) == "hands_free" else "push_to_talk")
	if mic_pause_ms != null:
		file.set_value("mic", "pause_ms", pause_of(mic_pause_ms))
	if developer != null:
		file.set_value("llm", "developer", bool(developer))
	invalidate_cache()
	file.save(PATH)


static func remember_thinking(model: String, level: String, role: String = "dialogue") -> void:
	if not LLMConfig.is_dialogue_model(model) and role == "dialogue":
		return
	if model.strip_edges() == "":
		return
	var file := ConfigFile.new()
	file.load(PATH)
	var accepted := _thinking_map(str(file.get_value("llm", "thinking_accepted", "")))
	accepted["%s|%s" % [model, role]] = level
	file.set_value("llm", "thinking_accepted", _thinking_text(accepted))
	invalidate_cache()
	file.save(PATH)


static func load_thinking() -> Dictionary:
	var file := ConfigFile.new()
	if file.load(PATH) != OK:
		return {}
	return _thinking_map(str(file.get_value("llm", "thinking_accepted", "")))


static func _thinking_map(raw: String) -> Dictionary:
	var accepted := {}
	for piece in raw.split(",", false):
		var pair := piece.split("=", true, 1)
		if pair.size() != 2:
			continue
		var key := pair[0].strip_edges()
		var level := pair[1].strip_edges()
		if not key.contains("|") or level == "":
			continue
		accepted[key] = level
	return accepted


static func _thinking_text(accepted: Dictionary) -> String:
	var parts: PackedStringArray = PackedStringArray()
	for key in accepted.keys():
		parts.append("%s=%s" % [str(key), str(accepted[key])])
	parts.sort()
	return ",".join(parts)


static func has_playable_key() -> bool:
	var store := load_current()
	if store.provider == "mock":
		return true
	if store.provider == "gemini":
		return store.api_key.strip_edges() != ""
	return store.deepseek_key.strip_edges() != ""


static func text_key_missing() -> bool:
	return not has_playable_key()


static func _env_signature() -> String:
	return "%s|%s|%s|%s" % [
		OS.get_environment("GEMINI_API_KEY"),
		OS.get_environment("DEEPSEEK_API_KEY"),
		OS.get_environment("INWORLD_API_KEY"),
		OS.get_environment("INWORLD_STT_API_KEY"),
	]


static func _tts_models(file: ConfigFile) -> PackedStringArray:
	if file != null and file.has_section_key("voice", "tts_models"):
		var raw: Variant = file.get_value("voice", "tts_models")
		var ids := PackedStringArray()
		if raw is PackedStringArray:
			ids = raw
		elif raw is Array:
			for item in raw:
				ids.append(str(item))
		var kept := PackedStringArray()
		for id in ids:
			if TTS_MODELS.has(id) and not kept.has(id):
				kept.append(id)
		if not kept.is_empty():
			for id in TTS_MODELS:
				if not kept.has(id):
					kept.append(id)
			return kept
	return TTS_MODELS


static func _ordered_tts(first: String) -> PackedStringArray:
	var name := first.strip_edges()
	if not TTS_MODELS.has(name):
		return TTS_MODELS
	var ids := PackedStringArray()
	ids.append(name)
	for id in TTS_MODELS:
		if id != name:
			ids.append(id)
	return ids
