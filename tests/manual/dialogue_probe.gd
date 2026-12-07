extends SceneTree
## Живая проверка диалогов «Синей сирены». В обычные тесты не входит.
##   DEEPSEEK_API_KEY=ключ godot --headless --path . -s res://tests/manual/dialogue_probe.gd
## Без ключа выходит сразу. Ключ в отчёт и в консоль не попадает.
## Сам прогон грузится отдельным скриптом: иначе ссылка на клиента DeepSeek
## собирается раньше автозагрузки и не видит её.


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if ProbeReport.wants_help(args):
		print(ProbeReport.usage())
		quit(0)
		return
	var key := OS.get_environment("DEEPSEEK_API_KEY").strip_edges()
	if key == "":
		print("Нужен ключ DeepSeek API. Задайте переменную окружения DEEPSEEK_API_KEY и запустите скрипт снова.")
		quit(2)
		return
	var script := load("res://tests/manual/dialogue_probe_run.gd") as GDScript
	if script == null:
		print("Не удалось загрузить проверку диалогов.")
		quit(1)
		return
	var code: int = await script.new().run(self, key, OS.get_cmdline_user_args())
	quit(code)
