class_name SettingsStore
extends RefCounted
## user://config.cfg. Ключ хранится в файле настроек и не печатается.
## Ключи — DATA_MODEL §5.1. dialogue_model остаётся именем модели для игры: так читает клиент v1.

const PATH := "user://config.cfg"
const TTS_MODELS: PackedStringArray = [
	"gemini-3.8-flash-lite-tts",
	"gemini-3.8-flash-tts",
]

var provider: String = "gemini"
var api_key: String = ""
var dialogue_model: String = LLMConfig.DEFAULT_DIALOGUE_MODEL
var text_scale: float = 1.0
## Строка времени хода. Пока экран допроса не собран, флаг просто хранится.
var timing_debug: bool = true
var voice_enabled: bool = true
## Всегда gemini. Старый ключ voice/engine при переносе удаляется.
var voice_engine: String = "gemini"
## Первая модель цепочки озвучки.
var tts_model: String = TTS_MODELS[0]
## Цепочка озвучки всегда идёт вниз по списку. Старый переключатель tts_auto удалён.
var tts_auto: bool = true
var mic_enabled: bool = true
var mic_mode: String = "push_to_talk"
var mic_pause_ms: int = 700
var developer: bool = false
## Распознавание одно — Gemini. Старый ключ mic/stt при переносе удаляется.
var stt_backend: String = "gemini"
var mic_merged: bool = true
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
	var env := OS.get_environment("GEMINI_API_KEY")
	var digest := _file_hash()
	if _cached != null and digest == _cached_hash and env == _cached_env:
		return _cached.detached()
	var store := SettingsStore.new()
	var config := LLMConfig.load_settings()
	store.provider = config.provider
	store.api_key = config.api_key
	store.dialogue_model = config.dialogue_model
	var file := ConfigFile.new()
	var loaded := file.load(PATH) == OK
	if loaded and file.has_section_key("ui", "text_scale"):
		store.text_scale = clampf(float(file.get_value("ui", "text_scale")), 0.85, 1.4)
	if loaded and file.has_section_key("llm", "timing_debug"):
		store.timing_debug = bool(file.get_value("llm", "timing_debug"))
	if loaded and file.has_section_key("voice", "enabled"):
		store.voice_enabled = bool(file.get_value("voice", "enabled"))
	var models := _tts_models(file if loaded else null)
	store.tts_model = models[0]
	if loaded and file.has_section_key("mic", "enabled"):
		store.mic_enabled = bool(file.get_value("mic", "enabled"))
	if loaded and file.has_section_key("mic", "mode"):
		store.mic_mode = "hands_free" if str(file.get_value("mic", "mode")) == "hands_free" else "push_to_talk"
	if loaded and file.has_section_key("mic", "pause_ms"):
		store.mic_pause_ms = clampi(int(file.get_value("mic", "pause_ms")), 400, 2000)
	if loaded and file.has_section_key("llm", "developer"):
		store.developer = bool(file.get_value("llm", "developer"))
	if loaded and file.has_section_key("mic", "merged"):
		store.mic_merged = bool(file.get_value("mic", "merged"))
	if loaded and file.has_section_key("voice", "fillers"):
		var raw_fillers: Variant = file.get_value("voice", "fillers")
		store.fillers = typeof(raw_fillers) != TYPE_BOOL or raw_fillers
	if loaded and file.has_section_key("voice", "on_tap"):
		store.on_tap = bool(file.get_value("voice", "on_tap"))
	if loaded and file.has_section_key("voice", "force_exhausted"):
		store.force_exhausted = bool(file.get_value("voice", "force_exhausted"))
	_cached = store
	_cached_hash = _file_hash()
	_cached_env = env
	return store.detached()


func detached() -> SettingsStore:
	var copy := SettingsStore.new()
	copy.provider = provider
	copy.api_key = api_key
	copy.dialogue_model = dialogue_model
	copy.text_scale = text_scale
	copy.timing_debug = timing_debug
	copy.voice_enabled = voice_enabled
	copy.voice_engine = voice_engine
	copy.tts_model = tts_model
	copy.tts_auto = tts_auto
	copy.mic_enabled = mic_enabled
	copy.mic_mode = mic_mode
	copy.mic_pause_ms = mic_pause_ms
	copy.developer = developer
	copy.stt_backend = stt_backend
	copy.mic_merged = mic_merged
	copy.fillers = fillers
	copy.on_tap = on_tap
	copy.force_exhausted = force_exhausted
	return copy


static func _file_hash() -> String:
	if not FileAccess.file_exists(PATH):
		return ""
	return FileAccess.get_sha256(PATH)


static func canonical_engine(_engine: String) -> String:
	return "gemini"


static func wants_merged_stt() -> bool:
	return load_current().mic_merged


## Быстрый режим: запись сразу актёру. Иначе сначала отдельное распознавание.
## Выключен в настройках или модель актёра не принимает звук (ARCHITECTURE §4.3).
static func wants_fast_voice() -> bool:
	return fast_voice_on(load_current().mic_merged, LLMConfig.load_settings().actor_model)


static func fast_voice_on(merged: bool, actor_model: String) -> bool:
	return merged and ModelCatalog.supports(actor_model, "audio_in")


static func canonical_stt(_backend: String) -> String:
	return "gemini"


static func actor_streams() -> bool:
	var file := ConfigFile.new()
	if file.load(PATH) != OK:
		return true
	if not file.has_section_key("llm", "actor_stream"):
		return true
	return bool(file.get_value("llm", "actor_stream"))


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
	if section == "llm" and key == "api_key":
		value = str(value).strip_edges()
	file.set_value(section, key, value)
	invalidate_cache()
	file.save(PATH)


static func save_values(provider: String, api_key: String, dialogue_model: String, text_scale: float, timing_debug: Variant = null, voice_enabled: Variant = null, _voice_engine: Variant = null, _voice_intonation: Variant = null, mic_enabled: Variant = null, mic_mode: Variant = null, _stt_backend: Variant = null, _stt_offline: Variant = null, tts_model: Variant = null, _tts_auto: Variant = null, _chirp_key: Variant = null, mic_pause_ms: Variant = null, developer: Variant = null) -> void:
	var file := ConfigFile.new()
	file.load(PATH)
	file.set_value("llm", "provider", provider)
	file.set_value("llm", "api_key", api_key.strip_edges())
	var model := LLMConfig.canonical_model(dialogue_model)
	for key in ["actor_model", "judge_model", "summary_model", "stt_model"]:
		file.set_value("llm", key, model)
	if file.has_section_key("llm", "dialogue_model"):
		file.erase_section_key("llm", "dialogue_model")
	if not LLMConfig.EDITOR_MODELS.has(str(file.get_value("llm", "editor_model", "")).strip_edges()):
		file.set_value("llm", "editor_model", LLMConfig.DEFAULT_EDITOR_MODEL)
	file.set_value("llm", "settings_version", LLMConfig.SETTINGS_VERSION)
	file.set_value("ui", "text_scale", clampf(text_scale, 0.85, 1.4))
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
		file.set_value("mic", "pause_ms", clampi(int(mic_pause_ms), 400, 2000))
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
	return store.provider == "mock" or store.api_key.strip_edges() != ""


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
