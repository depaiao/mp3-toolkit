#!/usr/bin/env bash
set -o pipefail
BASE_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
source "$BASE_DIR/lib/common.sh"
source "$BASE_DIR/lib/ui.sh"
source "$BASE_DIR/lib/audit.sh"
source "$BASE_DIR/lib/validation.sh"
source "$BASE_DIR/lib/repair.sh"
source "$BASE_DIR/lib/compress.sh"
source "$BASE_DIR/lib/normalize.sh"
load_config

cleanup_ui() { [[ -t 1 ]] && printf '\033[?25h'; }
trap 'cleanup_ui; exit 130' INT TERM
trap cleanup_ui EXIT

AUDIT_ONLY() {
  require_directory || return 1
  require_cmds ffmpeg mp3val || return 1
  local -a files=(); mapfile -d '' files < <(find_mp3s "$ROOT_DIR"); ((${#files[@]})) || { info_line 'Nenhum MP3 encontrado.'; return 0; }
  local report="$LOG_ROOT/audit-$(date +%Y%m%d-%H%M%S).tsv"
  printf 'timestamp\tfile\tstatus\treason\n' > "$report" || return 1
  local ok=0 warn=0 err=0 i=0 file
  print_section '🔎 AUDITORIA HÍBRIDA — MP3Val + FFmpeg'
  printf '  %bArquivos encontrados:%b %d\n' "$C_CYAN" "$C_RESET" "${#files[@]}"
  printf '\n'
  for file in "${files[@]}"; do
    i=$((i+1)); progress_line "$i" "${#files[@]}" "$(relpath "$file")"
    audit_one "$file"
    printf '%s\t%s\t%s\t%s\n' "$(date '+%F %T')" "$(sanitize_log_field "$file")" "$AUDIT_STATUS" "$(sanitize_log_field "$AUDIT_REASON")" >> "$report"
    case "$AUDIT_STATUS" in
      OK) ok=$((ok+1));;
      WARNING) warn=$((warn+1)); warning_line 'WARNING' "$file — $AUDIT_REASON";;
      ERROR) err=$((err+1)); error_line 'ERROR' "$file — $AUDIT_REASON";;
    esac
  done
  printf '\n\n'
  print_section '📊 RESULTADO DA AUDITORIA'
  printf '  %b✅ OK%b: %d   %b⚠️ WARNING%b: %d   %b❌ ERROR%b: %d\n' "$C_GREEN" "$C_RESET" "$ok" "$C_YELLOW" "$C_RESET" "$warn" "$C_RED" "$C_RESET" "$err"
  printf '  📜 Relatório: %s\n' "$report"
}

show_info() {
  print_section '📋 STATUS E DEPENDÊNCIAS'
  printf '  Versão: %s\n  Origem: %s\n  Recursivo: %s\n  Backups: %s\n  Filtro mínimo: %s kbps\n  Saída: %s\n  Dados: %s\n\n' "$TOOLKIT_VERSION" "$ROOT_DIR" "$RECURSIVE" "$BACKUP_ENABLED" "$MIN_BITRATE_KBPS" "$COMPRESS_OUTPUT" "$DATA_DIR"
  local c; for c in ffmpeg mp3val lame mp3gain ffprobe; do if have_cmd "$c"; then printf '  %b✓%b %-8s OK\n' "$C_GREEN" "$C_RESET" "$c"; else printf '  %b✗%b %-8s ausente\n' "$C_RED" "$C_RESET" "$c"; fi; done
}

settings() {
  while true; do
    show_header; print_section '⚙️ CONFIGURAÇÕES'
    echo "  1) 📁 Diretório de origem : $ROOT_DIR"
    echo "  2) 🔁 Busca recursiva      : $RECURSIVE"
    echo "  3) 💾 Backups              : $BACKUP_ENABLED"
    echo "  4) 🎚️  Filtro mínimo       : $MIN_BITRATE_KBPS kbps"
    echo "  5) 📦 Pasta de compressão  : $COMPRESS_OUTPUT"
    echo "  6) ✏️  Sobrescrever saída   : $OVERWRITE_OUTPUT"
    echo "  7) 💾 Salvar configurações"
    echo "  0) ↩️  Voltar"
    read -r -p '  ▶ Opção: ' s
    case "$s" in
      1) read -r -p '  ▶ Diretório: ' ROOT_DIR; ROOT_DIR="${ROOT_DIR:-.}";;
      2) [[ "$RECURSIVE" == true ]] && RECURSIVE=false || RECURSIVE=true;;
      3) [[ "$BACKUP_ENABLED" == true ]] && BACKUP_ENABLED=false || BACKUP_ENABLED=true;;
      4) read -r -p '  ▶ kbps (0 desativa): ' x; [[ "$x" =~ ^[0-9]+$ ]] && MIN_BITRATE_KBPS="$x";;
      5) read -r -p '  ▶ Pasta: ' x; [[ -n "$x" ]] && COMPRESS_OUTPUT="$x";;
      6) [[ "$OVERWRITE_OUTPUT" == true ]] && OVERWRITE_OUTPUT=false || OVERWRITE_OUTPUT=true;;
      7) save_config && success_line 'Configuração salva' "$CONFIG_FILE"; pause;;
      0) return;;
    esac
  done
}

main_menu() {
  while true; do
    show_header
    printf '  %b📁 Origem:%b %s\n' "$C_CYAN" "$C_RESET" "$ROOT_DIR"
    printf '  %b💾 Backup:%b %s    %b🔁 Recursivo:%b %s    %b🎚️ Filtro:%b %s kbps\n\n' "$C_CYAN" "$C_RESET" "$BACKUP_ENABLED" "$C_CYAN" "$C_RESET" "$RECURSIVE" "$C_CYAN" "$C_RESET" "$MIN_BITRATE_KBPS"
    printf '  %b1)%b 🔎 Auditar biblioteca\n' "$C_GREEN" "$C_RESET"
    printf '  %b2)%b 🛠️  Reparar automaticamente com validação\n' "$C_GREEN" "$C_RESET"
    printf '  %b3)%b 🧪 Simular reparos — ZERO alterações\n' "$C_GREEN" "$C_RESET"
    printf '  %b4)%b 🎛️  Comprimir para outra pasta\n' "$C_GREEN" "$C_RESET"
    printf '  %b5)%b 🔊 Normalizar com MP3Gain\n' "$C_GREEN" "$C_RESET"
    printf '  %b6)%b 🧊 Quarentena manual de ERROR\n' "$C_GREEN" "$C_RESET"
    printf '  %b7)%b ⚙️  Configurações\n' "$C_GREEN" "$C_RESET"
    printf '  %b8)%b 📋 Status e dependências\n' "$C_GREEN" "$C_RESET"
    printf '  %b9)%b 📜 Diretórios de segurança\n' "$C_GREEN" "$C_RESET"
    printf '  %b0)%b 🚪 Sair\n\n' "$C_GREEN" "$C_RESET"
    read -r -p '  ▶ Escolha: ' choice
    case "$choice" in
      1) AUDIT_ONLY; pause;;
      2) repair_library normal; pause;;
      3) repair_library --dry-run; pause;;
      4) compress_library; pause;;
      5) normalize_library; pause;;
      6) quarantine_library; pause;;
      7) settings;;
      8) show_info; pause;;
      9) print_section '📜 DIRETÓRIOS DE SEGURANÇA'; printf '  🧰 Temporários: %s\n  💾 Backups:     %s\n  🧊 Quarentena:  %s\n  📜 Logs:        %s\n' "$TMP_ROOT" "$BACKUP_ROOT" "$QUARANTINE_ROOT" "$LOG_ROOT"; pause;;
      0) exit 0;;
      *) error_line 'Opção inválida'; sleep 1;;
    esac
  done
}

case "${1:-}" in
  --audit) AUDIT_ONLY; exit $?;;
  --repair) repair_library normal; exit $?;;
  --dry-run-repair) repair_library --dry-run; exit $?;;
  --compress) compress_library; exit $?;;
  --normalize) normalize_library; exit $?;;
  --quarantine-errors) quarantine_library; exit $?;;
  --version) echo "$TOOLKIT_VERSION"; exit 0;;
  --help|-h) echo 'Uso: ./mp3_toolkit.sh [--audit|--repair|--dry-run-repair|--compress|--normalize|--quarantine-errors]'; exit 0;;
esac
main_menu
