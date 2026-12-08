extends SceneTree
## Условия и команда запуска описаны в docs/STABILITY_V2.md.

func _initialize() -> void:
	if not ProjectSettings.globalize_path("user://").begins_with("/tmp/detective-prefetch-"):
		push_error("Run this probe in a separate /tmp/detective-prefetch-* profile.")
		quit(2)
		return
	await process_frame
	var suite: TestCase = (load("res://tests/test_investigation.gd") as GDScript).new()
	await suite.call("probe_tts_prefetch_overlap")
	for failure in suite.failure_messages():
		print(failure)
	quit(1 if suite.has_failed() else 0)
