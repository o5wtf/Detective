#!/usr/bin/env python3
"""Проверка живости диалогов. Не входит в тесты и CI.

Нужна переменная DEEPSEEK_API_KEY. GEMINI_API_KEY — только для запасного поставщика gemini.
Ключ в вывод не попадает.

    DEEPSEEK_API_KEY=ключ python3 tools/dialogue_probe.py
    python3 tools/dialogue_probe.py --character malone --pause 2

--character — id одного персонажа (malone, vivian, pratt, agnes).
--pause — пауза в секундах между запросами, по умолчанию 1.
--help — эта справка, без запросов и без ключа.
При лимите Gemini скрипт ждёт и продолжает. Если запросы всё же кончились,
в builds/dialogue_probe/latest.md остаётся отчёт по тому, что успело.
"""

import os
import shutil
import subprocess
import sys


def main() -> int:
    if "--help" in sys.argv[1:] or "-h" in sys.argv[1:]:
        print(__doc__.strip())
        return 0
    key = os.environ.get("DEEPSEEK_API_KEY", "").strip() or os.environ.get("GEMINI_API_KEY", "").strip()
    if not key:
        print(
            "Нужен ключ. Задайте DEEPSEEK_API_KEY для текста или GEMINI_API_KEY для запасного поставщика."
        )
        return 2
    godot = shutil.which("godot") or shutil.which("godot4")
    if not godot:
        print("Не найден исполняемый файл godot.")
        return 1
    root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
    command = [
        godot,
        "--headless",
        "--path",
        root,
        "-s",
        "res://tests/manual/dialogue_probe.gd",
        "--",
    ]
    command.extend(sys.argv[1:])
    return subprocess.call(command)


if __name__ == "__main__":
    sys.exit(main())
