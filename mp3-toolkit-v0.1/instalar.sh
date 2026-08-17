#!/usr/bin/env bash
set -e
BASE_DIR="$(cd -- "$(dirname -- "$0")" && pwd)"
chmod +x "$BASE_DIR/mp3_toolkit.sh" "$BASE_DIR"/lib/*.sh
printf '✅ MP3 Toolkit v5.0 pronto em: %s\n' "$BASE_DIR"
printf 'Execute: %s/mp3_toolkit.sh\n' "$BASE_DIR"
