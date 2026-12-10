extends SceneTree
## Запускается только из временной копии, в отдельном процессе.

const STAGED_CASE := "res://player_preview.json"

var _receipt := ConfigFile.new()
var _isolated := false


func _init() -> void:
	for key in ["DEEPSEEK_API_KEY", "INWORLD_US_API_KEY", "INWORLD_STT_API_KEY", "INWORLD_API_KEY"]:
		OS.unset_environment(key)
	var args := OS.get_cmdline_user_args()
	var actual := OS.get_user_data_dir().replace("\\", "/").simplify_path()
	if args.size() != 1 or not args[0].begins_with("DetectiveCasePreviews/") or not actual.ends_with("/" + args[0]):
		return
	_receipt.set_value("preview", "profile_path", actual)
	_isolated = _receipt.save("res://preview.cfg") == OK


func _initialize() -> void:
	if not _isolated:
		push_error("Не удалось открыть изолированный просмотр дела.")
		quit(1)
		return
	await process_frame
	# Зависимости импорта используют автозагрузки игры, уже готовые к первому кадру.
	var imports := load("res://src/core/test_case_import.gd")
	var id: String = imports.PREFIX + OS.get_cmdline_user_args()[0].get_file()
	var path: String = imports.ROOT.path_join(id + ".json")
	var loaded := CaseLoader.load_text(FileAccess.get_file_as_string(STAGED_CASE), id)
	if not loaded.get("ok") or str(loaded.data.id) != id \
			or DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(imports.ROOT)) != OK \
			or DirAccess.copy_absolute(ProjectSettings.globalize_path(STAGED_CASE), ProjectSettings.globalize_path(path)) != OK:
		push_error("Не удалось подготовить черновик к допросу.")
		quit(1)
		return
	var main := (load("res://src/main.tscn") as PackedScene).instantiate()
	root.add_child(main)
	current_scene = main
	main._case_path = path
	main._start_case()
	if main._place != "investigation":
		push_error("Не удалось начать тестовый допрос.")
		quit(1)
		return
	root.title = "Detective · Как видит игрок"
	_receipt.set_value("preview", "ready", true)
	_receipt.save("res://preview.cfg")
