class_name SttFactory
extends RefCounted
## Живой путь — Groq. Gemini остаётся, если озвучка переключена обратно на gemini.


static func create() -> SttBackend:
	if SettingsStore.load_current().voice_engine == "gemini":
		return GeminiStt.new()
	return GroqStt.new()
