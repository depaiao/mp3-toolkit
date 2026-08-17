#!/usr/bin/env bash
set -o pipefail

export LC_ALL="${LC_ALL:-C.UTF-8}"
export LANG="${LANG:-C.UTF-8}"

TOOLKIT_VERSION="5.0"
BASE_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
DATA_DIR="${MP3_TOOLKIT_DATA_DIR:-$BASE_DIR/.mp3-toolkit}"
TMP_ROOT="$DATA_DIR/tmp"
BACKUP_ROOT="$DATA_DIR/backups"
QUARANTINE_ROOT="$DATA_DIR/quarantine"
LOG_ROOT="$DATA_DIR/logs"
CONFIG_FILE="$DATA_DIR/config.conf"

C_RED=$'\033[1;31m'
C_GREEN=$'\033[1;32m'
C_YELLOW=$'\033[1;33m'
C_CYAN=$'\033[1;36m'
C_WHITE=$'\033[1;37m'
C_GRAY=$'\033[1;30m'
C_MAGENTA=$'\033[1;35m'
C_BOLD=$'\033[1m'
C_DIM=$'\033[2m'
C_RESET=$'\033[0m'

ROOT_DIR="."
RECURSIVE=true
BACKUP_ENABLED=true
MIN_BITRATE_KBPS=96
COMPRESS_OUTPUT="comprimidos"
OVERWRITE_OUTPUT=false
MP3GAIN_REPLAYGAIN_TARGET=89


have_cmd() { command -v "$1" >/dev/null 2>&1; }

require_cmds() {
  local -a missing=()
  local c
  for c in "$@"; do have_cmd "$c" || missing+=("$c"); done
  if ((${#missing[@]})); then
    printf '%b❌ Dependências ausentes:%b %s\n' "$C_RED" "$C_RESET" "${missing[*]}"
    return 1
  fi
}

require_directory() {
  [[ -d "$ROOT_DIR" ]] || {
    printf '%b❌ Diretório inválido:%b %s\n' "$C_RED" "$C_RESET" "$ROOT_DIR"
    return 1
  }
}

sanitize_log_field() {
  local s="$1"
  s=${s//$'\t'/\\t}
  s=${s//$'\r'/\\r}
  s=${s//$'\n'/\\n}
  printf '%s' "$s"
}

log_event() {
  # Dry-run deve ser realmente sem alterações no filesystem, inclusive sem criar logs.
  [[ "${DRY_RUN:-false}" == true ]] && return 0
  local level="$1" operation="$2" file="$3" status="$4" detail="$5"
  local log="$LOG_ROOT/mp3-toolkit-$(date +%Y%m%d).tsv"
  mkdir -p -- "$LOG_ROOT" || return 1
  if [[ ! -f "$log" ]]; then
    printf 'timestamp\tlevel\toperation\tfile\tstatus\tdetail\n' > "$log" || return 1
  fi
  printf '%s\t%s\t%s\t%s\t%s\t%s\n' \
    "$(date '+%F %T')" \
    "$(sanitize_log_field "$level")" \
    "$(sanitize_log_field "$operation")" \
    "$(sanitize_log_field "$file")" \
    "$(sanitize_log_field "$status")" \
    "$(sanitize_log_field "$detail")" >> "$log"
}

pause() { read -r -p '  Enter para continuar...' _; }

confirm() {
  local prompt="$1" ans
  read -r -p "  ▶ $prompt [s/N]: " ans
  [[ "${ans,,}" == "s" || "${ans,,}" == "sim" ]]
}

abs_path() {
  local p="$1"
  if [[ "$p" = /* ]]; then
    printf '%s' "$p"
  else
    printf '%s/%s' "$PWD" "$p"
  fi
}

canonical_path() {
  realpath -m -- "$1"
}

relpath() {
  local p="$1"
  local root_abs
  root_abs="$(canonical_path "$ROOT_DIR")"
  p="$(canonical_path "$p")"
  if [[ "$p" == "$root_abs"/* ]]; then
    printf '%s' "${p#"$root_abs"/}"
  else
    printf '%s' "$p"
  fi
}

is_path_inside() {
  local child parent
  child="$(canonical_path "$1")"
  parent="$(canonical_path "$2")"
  [[ "$child" == "$parent" || "$child" == "$parent"/* ]]
}

find_mp3s() {
  local root="$1"
  if [[ "$RECURSIVE" == true ]]; then
    find "$root" -type f -iname '*.mp3' -print0
  else
    find "$root" -maxdepth 1 -type f -iname '*.mp3' -print0
  fi
}

format_bytes() {
  awk -v n="${1:-0}" 'BEGIN {
    if (n < 1024) printf "%.0f B", n;
    else if (n < 1048576) printf "%.2f KiB", n/1024;
    else if (n < 1073741824) printf "%.2f MiB", n/1048576;
    else printf "%.2f GiB", n/1073741824;
  }'
}

format_time() { printf '%02dm %02ds' "$(( ${1:-0}/60 ))" "$(( ${1:-0}%60 ))"; }

make_run_tmp() {
  mkdir -p -- "$TMP_ROOT" || return 1
  mktemp -d "$TMP_ROOT/run.XXXXXX"
}

make_same_dir_candidate() {
  local src="$1" suffix="${2:-mp3}"
  local dir base
  dir="$(dirname -- "$src")"
  base="$(basename -- "$src")"
  mktemp "$dir/.mp3-toolkit-${base}.XXXXXX.${suffix}"
}

sha256_file() {
  sha256sum -- "$1" | awk '{print $1}'
}

backup_external_file() {
  local src="$1" label="${2:-backup}" rel dest stamp
  rel="$(relpath "$src")"
  stamp="$(date +%Y%m%d-%H%M%S-%N)"
  dest="$BACKUP_ROOT/$rel.$stamp.$label.bak"
  mkdir -p -- "$(dirname -- "$dest")" || return 1
  cp -p -- "$src" "$dest" || return 1
  [[ -s "$dest" ]] || return 1
  printf '%s' "$dest"
}

backup_in_place_file() {
  local src="$1" label="${2:-backup}" rel dest stamp
  rel="$(relpath "$src")"
  stamp="$(date +%Y%m%d-%H%M%S-%N)"
  dest="$BACKUP_ROOT/$rel.$stamp.$label.bak"
  mkdir -p -- "$(dirname -- "$dest")" || return 1
  cp -p -- "$src" "$dest" || return 1
  [[ -s "$dest" ]] || return 1
  printf '%s' "$dest"
}

quarantine_file() {
  local src="$1" reason="$2" rel dest meta stamp
  rel="$(relpath "$src")"
  stamp="$(date +%Y%m%d-%H%M%S-%N)"
  dest="$QUARANTINE_ROOT/$rel.$stamp.quarantine.mp3"
  mkdir -p -- "$(dirname -- "$dest")" || return 1
  mv -- "$src" "$dest" || return 1
  meta="$dest.txt"
  {
    printf 'timestamp=%s\n' "$(date '+%F %T')"
    printf 'original=%s\n' "$src"
    printf 'reason=%s\n' "$reason"
    printf 'sha256=%s\n' "$(sha256_file "$dest")"
    printf 'size=%s\n' "$(wc -c < "$dest")"
  } > "$meta"
  printf '%s' "$dest"
}

config_encode() { printf '%s' "$1" | base64 -w0; }
config_decode() { printf '%s' "$1" | base64 -d 2>/dev/null; }

load_config() {
  [[ -f "$CONFIG_FILE" ]] || return 0
  local key value
  while IFS='=' read -r key value; do
    case "$key" in
      ROOT_DIR_B64) ROOT_DIR="$(config_decode "$value")" ;;
      RECURSIVE) [[ "$value" == true || "$value" == false ]] && RECURSIVE="$value" ;;
      BACKUP_ENABLED) [[ "$value" == true || "$value" == false ]] && BACKUP_ENABLED="$value" ;;
      MIN_BITRATE_KBPS) [[ "$value" =~ ^[0-9]+$ ]] && MIN_BITRATE_KBPS="$value" ;;
      COMPRESS_OUTPUT_B64) COMPRESS_OUTPUT="$(config_decode "$value")" ;;
      OVERWRITE_OUTPUT) [[ "$value" == true || "$value" == false ]] && OVERWRITE_OUTPUT="$value" ;;
      MP3GAIN_REPLAYGAIN_TARGET) [[ "$value" =~ ^[0-9]+([.][0-9]+)?$ ]] && MP3GAIN_REPLAYGAIN_TARGET="$value" ;;
    esac
  done < "$CONFIG_FILE"
}

save_config() {
  local tmp="$CONFIG_FILE.tmp.$$"
  {
    printf 'ROOT_DIR_B64=%s\n' "$(config_encode "$ROOT_DIR")"
    printf 'RECURSIVE=%s\n' "$RECURSIVE"
    printf 'BACKUP_ENABLED=%s\n' "$BACKUP_ENABLED"
    printf 'MIN_BITRATE_KBPS=%s\n' "$MIN_BITRATE_KBPS"
    printf 'COMPRESS_OUTPUT_B64=%s\n' "$(config_encode "$COMPRESS_OUTPUT")"
    printf 'OVERWRITE_OUTPUT=%s\n' "$OVERWRITE_OUTPUT"
    printf 'MP3GAIN_REPLAYGAIN_TARGET=%s\n' "$MP3GAIN_REPLAYGAIN_TARGET"
  } > "$tmp" && mv -- "$tmp" "$CONFIG_FILE"
}

validate_publish_target() {
  local candidate="$1" target="$2"
  [[ -f "$candidate" && -s "$candidate" ]] || return 1
  local cdir tdir
  cdir="$(canonical_path "$(dirname -- "$candidate")")"
  tdir="$(canonical_path "$(dirname -- "$target")")"
  [[ "$cdir" == "$tdir" ]]
}

publish_replace_same_dir() {
  # Publicação destrutiva centralizada.
  # O candidato precisa estar no mesmo diretório do alvo.
  # O alvo deve existir para operações de reparo/normalização.
  local candidate="$1" target="$2" operation="$3"
  local dir old=""
  [[ -f "$candidate" && -s "$candidate" ]] || { log_event ERROR "$operation" "$target" FAILED 'candidate ausente/vazio'; return 1; }
  validate_publish_target "$candidate" "$target" || { log_event ERROR "$operation" "$target" FAILED 'candidate não está no mesmo diretório do alvo'; return 1; }
  [[ -e "$target" ]] || { log_event ERROR "$operation" "$target" FAILED 'alvo original ausente'; return 1; }

  dir="$(dirname -- "$target")"
  old="$(mktemp "$dir/.mp3-toolkit-original.XXXXXX")" || return 1
  rm -f -- "$old"

  if ! mv -- "$target" "$old"; then
    rm -f -- "$candidate"
    log_event ERROR "$operation" "$target" FAILED 'não foi possível reservar original'
    return 1
  fi

  if ! mv -- "$candidate" "$target"; then
    mv -- "$old" "$target" 2>/dev/null || true
    rm -f -- "$candidate"
    log_event ERROR "$operation" "$target" FAILED 'publicação falhou; restauração tentada'
    return 1
  fi

  # Validação final do arquivo já publicado.
  if ! validate_mp3_strict "$target"; then
    rm -f -- "$target"
    if mv -- "$old" "$target" 2>/dev/null; then
      log_event ERROR "$operation" "$target" FAILED 'validação pós-publicação falhou; original restaurado'
    else
      log_event ERROR "$operation" "$target" FAILED 'validação pós-publicação falhou e restauração também falhou; backup externo deve ser usado'
    fi
    return 1
  fi

  rm -f -- "$old"
  return 0
}

publish_new_output() {
  local candidate="$1" target="$2" operation="$3" overwrite="${4:-false}"
  local backup=""
  [[ -f "$candidate" && -s "$candidate" ]] || { log_event ERROR "$operation" "$target" FAILED 'candidate ausente/vazio'; return 1; }
  local tdir cdir
  tdir="$(canonical_path "$(dirname -- "$target")")"
  cdir="$(canonical_path "$(dirname -- "$candidate")")"
  [[ "$tdir" == "$cdir" ]] || { log_event ERROR "$operation" "$target" FAILED 'candidate e destino devem estar no mesmo diretório'; return 1; }
  if [[ -e "$target" && "$overwrite" != true ]]; then return 2; fi
  if [[ -e "$target" && "$overwrite" == true ]]; then
    backup="$(backup_external_file "$target" "$operation-existing")" || return 1
  fi
  if mv -- "$candidate" "$target"; then
    printf '%s' "$backup"
    return 0
  fi
  if [[ -n "$backup" && ! -e "$target" ]]; then
    cp -p -- "$backup" "$target" 2>/dev/null || true
  fi
  log_event ERROR "$operation" "$target" FAILED 'publicação da saída falhou'
  return 1
}
