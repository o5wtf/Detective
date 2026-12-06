class_name LLMConfig
extends RefCounted
## Ключи и модели. Ключи не пишутся в логи.
## Порядок каждого ключа: user://config.cfg, затем переменная окружения, затем res://config/dev.cfg только в отладочной сборке.

const SETTINGS_VERSION := 16
const DEFAULT_DIALOGUE_MODEL := "deepseek-flash"
const DIALOGUE_MODELS: PackedStringArray = [
	"deepseek-flash",
]
const DEFAULT_STT_MODEL := "inworld/inworld-stt-1"
const STT_MODELS: PackedStringArray = [
	DEFAULT_STT_MODEL,
	"gemini-3.5-flash-lite",
]
const DEFAULT_EDITOR_MODEL := "gemini-4-hydrogen"
const EDITOR_MODELS: PackedStringArray = [
	"gemini-4-hydrogen",
	"gemini-3.5-flash-lite",
]
const DEFAULT_THINKING := "MINIMAL"
## Выход с запасом: при 800 токенах ответ обрывался, когда рассуждения занимали 639.
const REPLY_MAX_OUTPUT_TOKENS := 16384

var provider: String = "deepseek"
var api_key: String = ""
var key_source: String = "none"
var deepseek_key: String = ""
var deepseek_key_source: String = "none"
var inworld_key: String = ""
var inworld_key_source: String = "none"
var inworld_stt_key: String = ""
var inworld_stt_key_source: String = "none"
var dialogue_model: String = DEFAULT_DIALOGUE_MODEL
var actor_model: String = DEFAULT_DIALOGUE_MODEL
var judge_model: String = DEFAULT_DIALOGUE_MODEL
var summary_model: String = DEFAULT_DIALOGUE_MODEL
var stt_model: String = DEFAULT_STT_MODEL
var editor_model: String = DEFAULT_EDITOR_MODEL
var thinking_level: String = DEFAULT_THINKING
var timeout_s: float = 45.0
var ping_timeout_s: float = 32.0
var min_interval_s: float = 0.0
var summary_after_reply: bool = true
var local_fixes: bool = true


static func live_smoke_enabled(env_key: String) -> bool:
	return env_key.strip_edges() != ""


static func is_dialogue_model(model: String) -> bool:
	return DIALOGUE_MODELS.has(model.strip_edges())


static func canonical_model(model: String) -> String:
	var name := model.strip_edges()
	if is_dialogue_model(name) or ModelCatalog.roles_of(name).has("actor"):
		return name
	return DEFAULT_DIALOGUE_MODEL


static func canonical_stt(model: String) -> String:
	var name := model.strip_edges()
	if STT_MODELS.has(name):
		return name
	return DEFAULT_STT_MODEL


static var _cached: LLMConfig
static var _cached_hash: String = ""
static var _cached_env: String = ""


static func invalidate_cache() -> void:
	_cached = null
	_cached_hash = ""
	_cached_env = ""


static func load_settings() -> LLMConfig:
	var env := _env_signature()
	var digest := _file_hash()
	if _cached != null and digest == _cached_hash and env == _cached_env:
		return _cached.detached()
	_migrate_saved_settings()
	var user_text := _read_text("user://config.cfg")
	var debug := OS.is_debug_build()
	var dev_text := _read_text("res://config/dev.cfg") if debug else ""
	var config := from_sources(user_text, OS.get_environment("GEMINI_API_KEY"), dev_text, debug)
	config.dialogue_model = canonical_model(config.actor_model if config.actor_model != "" else config.dialogue_model)
	config.actor_model = config.dialogue_model
	config.judge_model = canonical_model(config.judge_model)
	config.summary_model = canonical_model(config.summary_model)
	config.stt_model = canonical_stt(config.stt_model)
	if not EDITOR_MODELS.has(config.editor_model.strip_edges()):
		config.editor_model = DEFAULT_EDITOR_MODEL
	_cached = config
	_cached_hash = _file_hash()
	_cached_env = env
	return config.detached()


func detached() -> LLMConfig:
	var copy := LLMConfig.new()
	copy.provider = provider
	copy.api_key = api_key
	copy.key_source = key_source
	copy.deepseek_key = deepseek_key
	copy.deepseek_key_source = deepseek_key_source
	copy.inworld_key = inworld_key
	copy.inworld_key_source = inworld_key_source
	copy.inworld_stt_key = inworld_stt_key
	copy.inworld_stt_key_source = inworld_stt_key_source
	copy.dialogue_model = dialogue_model
	copy.actor_model = actor_model
	copy.judge_model = judge_model
	copy.summary_model = summary_model
	copy.stt_model = stt_model
	copy.editor_model = editor_model
	copy.thinking_level = thinking_level
	copy.timeout_s = timeout_s
	copy.ping_timeout_s = ping_timeout_s
	copy.min_interval_s = min_interval_s
	copy.summary_after_reply = summary_after_reply
	copy.local_fixes = local_fixes
	return copy


static func from_sources(user_text: String, env_key: String, dev_text: String, debug: bool, extra_env: Dictionary = {}) -> LLMConfig:
	var config := LLMConfig.new()
	var user := _section(user_text)
	var dev := _section(dev_text) if debug else {}
	config.provider = _first_string(user, dev, "provider", "deepseek")
	var env := _env_map(extra_env)
	if not extra_env.has("GEMINI_API_KEY"):
		env["GEMINI_API_KEY"] = env_key
	var legacy_model := _first_string(user, dev, "dialogue_model", "")
	var actor := _first_string(user, dev, "actor_model", "")
	if actor == "":
		actor = legacy_model if legacy_model != "" else DEFAULT_DIALOGUE_MODEL
	config.dialogue_model = actor
	config.actor_model = actor
	config.judge_model = _first_string(user, dev, "judge_model", actor)
	config.summary_model = _first_string(user, dev, "summary_model", actor)
	config.stt_model = _first_string(user, dev, "stt_model", DEFAULT_STT_MODEL)
	config.editor_model = _first_string(user, dev, "editor_model", DEFAULT_EDITOR_MODEL)
	config.thinking_level = _thinking_level(_first_string(user, dev, "thinking_level", DEFAULT_THINKING))
	config.timeout_s = _first_number(user, dev, "timeout_s", 45.0)
	config.ping_timeout_s = _first_number(user, dev, "ping_timeout_s", 32.0)
	config.min_interval_s = 0.0
	config.summary_after_reply = _first_bool(user, dev, "summary_after_reply", true)
	config.local_fixes = _first_bool(user, dev, "local_fixes", true)
	_assign_key(config, "api_key", "key_source", user, dev, debug, str(env.get("GEMINI_API_KEY", "")), "api_key")
	_assign_key(config, "deepseek_key", "deepseek_key_source", user, dev, debug, str(env.get("DEEPSEEK_API_KEY", "")), "deepseek_api_key")
	_assign_key(config, "inworld_key", "inworld_key_source", user, dev, debug, str(env.get("INWORLD_API_KEY", "")), "inworld_api_key")
	_assign_key(config, "inworld_stt_key", "inworld_stt_key_source", user, dev, debug, str(env.get("INWORLD_STT_API_KEY", "")), "inworld_stt_api_key")
	return config


static func create_client(config: LLMConfig) -> LLMClient:
	if config.provider == "mock":
		return MockLLMClient.new()
	if config.provider == "gemini":
		var gemini := GeminiClient.new()
		gemini.apply_config(config)
		return gemini
	var client := DeepSeekClient.new()
	client.apply_config(config)
	return client


static func _migrate_saved_settings() -> void:
	var path := "user://config.cfg"
	if not FileAccess.file_exists(path):
		return
	var file := ConfigFile.new()
	if file.load(path) != OK:
		return
	var changed := false
	# Нет ключа версии — файл только что дописан (один ключ из настроек или теста).
	# Старые установки версию пишут явно, их и переносим.
	var has_version := file.has_section_key("llm", "settings_version")
	var version := int(file.get_value("llm", "settings_version", 0)) if has_version else SETTINGS_VERSION
	if not has_version:
		file.set_value("llm", "settings_version", SETTINGS_VERSION)
		changed = true
	elif version < 14:
		_transfer_from_v1(file)
		changed = true
	if has_version and version < 15:
		_migrate_v15(file)
		changed = true
	if has_version and version < 16:
		_migrate_v16(file)
		changed = true
	if has_version and version < SETTINGS_VERSION:
		file.set_value("llm", "settings_version", SETTINGS_VERSION)
		changed = true
	if _canon_role_models(file):
		changed = true
	if _canon_stt_model(file):
		changed = true
	if changed:
		invalidate_cache()
		file.save(path)


## DATA_MODEL §5.1. Старый файл отдаёт ключ и несколько переключателей, остальное стирается.
static func _transfer_from_v1(file: ConfigFile) -> void:
	var legacy := str(file.get_value("llm", "dialogue_model", "")).strip_edges()
	var model := legacy if is_dialogue_model(legacy) else DEFAULT_DIALOGUE_MODEL
	for key in ["actor_model", "judge_model", "summary_model", "stt_model"]:
		file.set_value("llm", key, model)
	if not EDITOR_MODELS.has(str(file.get_value("llm", "editor_model", "")).strip_edges()):
		file.set_value("llm", "editor_model", DEFAULT_EDITOR_MODEL)
	var key := str(file.get_value("llm", "api_key", ""))
	file.set_value("llm", "api_key", key.strip_edges())
	if file.has_section_key("llm", "dialogue_model"):
		file.erase_section_key("llm", "dialogue_model")
	if not file.has_section_key("voice", "enabled"):
		file.set_value("voice", "enabled", false)
	if not file.has_section_key("mic", "enabled"):
		file.set_value("mic", "enabled", false)
	if not file.has_section_key("mic", "mode"):
		file.set_value("mic", "mode", "push_to_talk")
	if not file.has_section_key("mic", "pause_ms"):
		file.set_value("mic", "pause_ms", 700)
	if not file.has_section_key("voice", "fillers"):
		file.set_value("voice", "fillers", true)
	if not file.has_section_key("llm", "developer"):
		file.set_value("llm", "developer", false)
	file.set_value("mic", "merged", true)
	if not file.has_section_key("voice", "tts_models"):
		file.set_value("voice", "tts_models", PackedStringArray([
			"gemini-3.8-flash-lite-tts",
			"gemini-3.8-flash-tts",
		]))
	for pair in [
		["voice", "engine"],
		["voice", "intonation"],
		["voice", "tts_auto"],
		["voice", "tts_model"],
		["voice", "chirp_key"],
		["mic", "stt"],
		["mic", "stt_offline"],
		["dialogue", "profanity"],
	]:
		if file.has_section_key(pair[0], pair[1]):
			file.erase_section_key(pair[0], pair[1])


static func _migrate_v16(file: ConfigFile) -> void:
	file.set_value("voice", "engine", "inworld")
	file.set_value("llm", "stt_model", DEFAULT_STT_MODEL)


static func _migrate_v15(file: ConfigFile) -> void:
	file.set_value("llm", "provider", "deepseek")
	for key in ["actor_model", "judge_model", "summary_model"]:
		file.set_value("llm", key, DEFAULT_DIALOGUE_MODEL)
	if file.has_section_key("llm", "dialogue_model"):
		file.erase_section_key("llm", "dialogue_model")
	file.set_value("mic", "merged", false)
	var stt := str(file.get_value("llm", "stt_model", "")).strip_edges()
	if not STT_MODELS.has(stt):
		file.set_value("llm", "stt_model", DEFAULT_STT_MODEL)


static func _canon_role_models(file: ConfigFile) -> bool:
	var changed := false
	for key in ["actor_model", "judge_model", "summary_model"]:
		var name := str(file.get_value("llm", key, "")).strip_edges()
		if is_dialogue_model(name) or ModelCatalog.roles_of(name).has("actor"):
			continue
		var fallback := DEFAULT_DIALOGUE_MODEL
		if key == "actor_model":
			var legacy := str(file.get_value("llm", "dialogue_model", "")).strip_edges()
			if is_dialogue_model(legacy):
				fallback = legacy
		file.set_value("llm", key, fallback)
		changed = true
	var editor := str(file.get_value("llm", "editor_model", "")).strip_edges()
	if editor != "" and not EDITOR_MODELS.has(editor):
		file.set_value("llm", "editor_model", DEFAULT_EDITOR_MODEL)
		changed = true
	var legacy := str(file.get_value("llm", "dialogue_model", "")).strip_edges()
	if legacy != "" and not is_dialogue_model(legacy):
		file.erase_section_key("llm", "dialogue_model")
		changed = true
	return changed


static func _canon_stt_model(file: ConfigFile) -> bool:
	var name := str(file.get_value("llm", "stt_model", "")).strip_edges()
	if name == "" or STT_MODELS.has(name):
		return false
	file.set_value("llm", "stt_model", DEFAULT_STT_MODEL)
	return true


static func _assign_key(config: LLMConfig, field: String, source_field: String, user: Dictionary, dev: Dictionary, debug: bool, env_value: String, cfg_name: String) -> void:
	var user_key := str(user.get(cfg_name, "")).strip_edges()
	var env := env_value.strip_edges()
	var dev_key := str(dev.get(cfg_name, "")).strip_edges()
	if user_key != "":
		config.set(field, user_key)
		config.set(source_field, "user")
	elif env != "":
		config.set(field, env)
		config.set(source_field, "env")
	elif debug and dev_key != "":
		config.set(field, dev_key)
		config.set(source_field, "dev")


static func _env_map(extra: Dictionary) -> Dictionary:
	var found := {}
	for name in ["GEMINI_API_KEY", "DEEPSEEK_API_KEY", "INWORLD_API_KEY", "INWORLD_STT_API_KEY"]:
		if extra.has(name):
			found[name] = str(extra[name])
		else:
			found[name] = OS.get_environment(name)
	return found


static func _env_signature() -> String:
	return "%s|%s|%s|%s" % [
		OS.get_environment("GEMINI_API_KEY"),
		OS.get_environment("DEEPSEEK_API_KEY"),
		OS.get_environment("INWORLD_API_KEY"),
		OS.get_environment("INWORLD_STT_API_KEY"),
	]


static func _file_hash() -> String:
	var path := "user://config.cfg"
	if not FileAccess.file_exists(path):
		return ""
	return FileAccess.get_sha256(path)


static func _thinking_level(raw: String) -> String:
	var level := raw.strip_edges().to_upper()
	if level == "MINIMAL" or level == "LOW":
		return level
	return DEFAULT_THINKING


static func _read_text(path: String) -> String:
	if not FileAccess.file_exists(path):
		return ""
	return FileAccess.get_file_as_string(path)


static func _section(text: String) -> Dictionary:
	if text.strip_edges() == "":
		return {}
	var file := ConfigFile.new()
	if file.parse(text) != OK:
		return {}
	var values := {}
	if not file.has_section("llm"):
		return values
	for key in file.get_section_keys("llm"):
		values[key] = file.get_value("llm", key)
	return values


static func _first_string(user: Dictionary, dev: Dictionary, key: String, fallback: String) -> String:
	if user.has(key) and str(user[key]).strip_edges() != "":
		return str(user[key]).strip_edges()
	if dev.has(key) and str(dev[key]).strip_edges() != "":
		return str(dev[key]).strip_edges()
	return fallback


static func _first_number(user: Dictionary, dev: Dictionary, key: String, fallback: float) -> float:
	if user.has(key):
		return float(user[key])
	if dev.has(key):
		return float(dev[key])
	return fallback


static func _first_bool(user: Dictionary, dev: Dictionary, key: String, fallback: bool) -> bool:
	if user.has(key):
		return bool(user[key])
	if dev.has(key):
		return bool(dev[key])
	return fallback
