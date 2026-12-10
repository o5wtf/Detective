#!/usr/bin/env bash
set -euo pipefail

project_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
godot_bin="${GODOT_BIN:-godot}"
author_profile="${XDG_DATA_HOME:-$HOME/.local/share}/detective-case-editor"
export XDG_DATA_HOME="$author_profile/data"
export XDG_CONFIG_HOME="$author_profile/config"
export XDG_CACHE_HOME="$author_profile/cache"
unset DEEPSEEK_API_KEY INWORLD_US_API_KEY INWORLD_STT_API_KEY INWORLD_API_KEY

"$godot_bin" --headless --path "$project_dir" --import
exec "$godot_bin" --path "$project_dir" "$@" res://author/editor.tscn
