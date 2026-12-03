extends SceneTree
## Тонкий запуск набора. Сам скрипт не ссылается на классы игры:
## иначе Godot компилирует клиента раньше автозагрузки Speaker и набор не стартует.
## Тело набора подгружается, когда автозагрузки уже есть.
## Запуск: godot --headless --path . -s res://tools/eval_statement_check.gd


func _initialize() -> void:
	await process_frame
	var script: GDScript = load("res://tests/manual/eval_statement_check.gd") as GDScript
	if script == null:
		print("FAIL нет скрипта набора")
		quit(1)
		return
	var runner: RefCounted = script.new() as RefCounted
	if runner == null or not runner.has_method("run"):
		print("FAIL набор не загрузился")
		quit(1)
		return
	var code: int = await runner.call("run", self)
	quit(code)
