#!/usr/bin/env python3
"""Список русских голосов Inworld. Ключ не печатается.

    INWORLD_US_API_KEY=ключ python3 tools/inworld_voices.py

Без ключа скрипт только сообщает, что его нет, и выходит.
"""

import json
import os
import sys
import urllib.request


def main() -> int:
    key = os.environ.get("INWORLD_US_API_KEY", "").strip() or os.environ.get("INWORLD_STT_API_KEY", "").strip()
    if not key:
        print("Нужен ключ. Задайте INWORLD_US_API_KEY и запустите скрипт снова.")
        return 2
    url = "https://api.inworld.ai/tts/v1/voices?filter=language%3Dru"
    request = urllib.request.Request(url, headers={"Authorization": "Basic " + key})
    try:
        with urllib.request.urlopen(request, timeout=30) as response:
            payload = json.loads(response.read().decode("utf-8"))
    except Exception as exc:
        print("Список голосов не открылся: %s" % type(exc).__name__)
        return 1
    voices = payload.get("voices", []) if isinstance(payload, dict) else payload
    if not isinstance(voices, list):
        print("Ответ без списка голосов.")
        return 1
    for voice in voices:
        if not isinstance(voice, dict):
            continue
        name = str(voice.get("voiceId", voice.get("name", voice.get("id", ""))))
        language = str(voice.get("language", voice.get("lang", "")))
        print("%s\t%s" % (name, language))
    return 0


if __name__ == "__main__":
    sys.exit(main())
