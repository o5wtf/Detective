#!/usr/bin/env python3
"""Пишет res://build_info.cfg. Файл в git не входит.

all_resources не кладёт обычный cfg в APK — только ресурсы и include_filter.
Без фильтра в меню остаётся «сборка — · локально». Писать до `godot --import`,
чтобы файл уже лежал в проекте к скану экспорта.
"""

import sys
from pathlib import Path


def main() -> None:
    number = sys.argv[1].strip()
    sha = sys.argv[2].strip()
    short = sha[:7]
    Path("build_info.cfg").write_text(
        "[build]\nnumber=%s\ncommit=\"%s\"\n" % (number, short),
        encoding="utf-8",
    )


if __name__ == "__main__":
    if len(sys.argv) != 3:
        print("usage: write_build_info.py RUN_NUMBER COMMIT_SHA", file=sys.stderr)
        sys.exit(2)
    main()
