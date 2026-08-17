#!/usr/bin/env bash

repair_one() {
  local file="$1" dry_run="${2:-false}" work="$3" current_i="$4" total_files="$5"
  local candidate='' backup='' remux_log="$work/remux.log" reencode_log="$work/reencode.log"

  if [[ "$dry_run" == true ]]; then
    printf '  %b🧪 SIMULAÇÃO%b  %s  → remux → validação → reencode se necessário\n' "$C_CYAN" "$C_RESET" "$file"
    log_event INFO repair "$file" DRY_RUN 'nenhuma alteração no filesystem'
    return 0
  fi

  candidate="$(make_same_dir_candidate "$file" mp3)" || {
    log_event ERROR repair "$file" FAILED 'não foi possível criar candidate no mesmo diretório'
    return 1
  }
  rm -f -- "$candidate"

  # 🌟 MUDANÇA: REMUX ANIMADO
  ffmpeg -hide_banner -loglevel error -y -i "$file" -map 0:a:0 -c:a copy -id3v2_version 3 "$candidate" >"$remux_log" 2>&1 &
  animate_task "$!" "$current_i" "$total_files" "$(relpath "$file")" "🔄 Remuxing..."

  if (( $? == 0 )); then
    if validate_mp3_strict "$candidate"; then
      :
    else
      rm -f -- "$candidate"
    fi
  else
    rm -f -- "$candidate"
  fi

  if [[ ! -f "$candidate" ]]; then
    # 🌟 MUDANÇA: REENCODE ANIMADO
    ffmpeg -hide_banner -loglevel error -y -i "$file" -map 0:a:0 -c:a libmp3lame -q:a 2 -id3v2_version 3 "$candidate" >"$reencode_log" 2>&1 &
    animate_task "$!" "$current_i" "$total_files" "$(relpath "$file")" "⚙️ Re-encoding..."
    
    if (( $? == 0 )); then
      validate_mp3_strict "$candidate" || rm -f -- "$candidate"
    else
      rm -f -- "$candidate"
    fi
  fi

  if [[ ! -f "$candidate" ]]; then
    log_event ERROR repair "$file" FAILED 'nenhum candidato estrito validado; original preservado'
    return 1
  fi

  if [[ "$BACKUP_ENABLED" == true ]]; then
    backup="$(backup_in_place_file "$file" repair)" || {
      rm -f -- "$candidate"
      log_event ERROR repair "$file" FAILED 'backup não pôde ser criado; original preservado'
      return 1
    }
  fi

  if publish_replace_same_dir "$candidate" "$file" repair; then
    success_line 'REPARADO' "$file"
    log_event INFO repair "$file" REPAIRED "backup=${backup:-disabled};method=remux-or-reencode"
    return 0
  fi
  rm -f -- "$candidate"
  error_line 'Falha na publicação' "$file — original preservado/restaurado"
  return 1
}

repair_library() {
  require_directory || return 1
  require_cmds ffmpeg mp3val || return 1
  local dry_run=false
  [[ "${1:-}" == --dry-run ]] && dry_run=true
  local -a files=()
  mapfile -d '' files < <(find_mp3s "$ROOT_DIR")
  ((${#files[@]})) || { info_line 'Nenhum MP3 encontrado.'; return 0; }
  if [[ "$dry_run" == false && "$BACKUP_ENABLED" != true ]]; then error_line 'Backup obrigatório' 'habilite Backups antes de reparar arquivos'; return 1; fi
  [[ "$dry_run" == true ]] || confirm 'Iniciar reparo seguro? O original só será substituído após backup + validação.' || return 0
  local work; work="$(make_run_tmp)" || return 1
  local ok=0 fail=0 skip=0 i=0 file
  for file in "${files[@]}"; do
    i=$((i+1)); progress_line "$i" "${#files[@]}" "$(relpath "$file")"
    audit_one "$file"
    case "$AUDIT_STATUS" in
      OK) skip=$((skip+1));;
      WARNING|ERROR)
        printf '\n  %b🔧 Diagnóstico:%b %s — %s\n' "$C_YELLOW" "$C_RESET" "$file" "$AUDIT_REASON"
        # MUDANÇA: passandos $i e total_files
        if repair_one "$file" "$dry_run" "$work" "$i" "${#files[@]}"; then ok=$((ok+1)); else fail=$((fail+1)); fi
        ;;
    esac
  done
  rm -rf -- "$work"
  printf '\n\n%b╭──────────────────────────────────────────────────────────────────────────╮%b\n' "$C_CYAN" "$C_RESET"
  printf '  %b🛠 REPARO%b  planejados/reparados: %b%d%b  |  já OK: %b%d%b  |  falhas: %b%d%b\n' "$C_BOLD" "$C_RESET" "$C_GREEN" "$ok" "$C_RESET" "$C_CYAN" "$skip" "$C_RESET" "$C_RED" "$fail" "$C_RESET"
  printf '%b╰──────────────────────────────────────────────────────────────────────────╯%b\n' "$C_CYAN" "$C_RESET"
}

quarantine_library() {
  require_directory || return 1
  require_cmds ffmpeg mp3val || return 1
  local -a files=(); mapfile -d '' files < <(find_mp3s "$ROOT_DIR")
  local moved=0 i=0 file
  for file in "${files[@]}"; do
    i=$((i+1)); progress_line "$i" "${#files[@]}" "$(relpath "$file")"
    audit_one "$file"
    if [[ "$AUDIT_STATUS" == ERROR ]]; then
      printf '\n  %b☠️  ERRO:%b %s — %s\n' "$C_RED" "$C_RESET" "$file" "$AUDIT_REASON"
      if confirm 'Mover este arquivo para a quarentena?'; then
        if quarantine_file "$file" "$AUDIT_REASON" >/dev/null; then
          moved=$((moved+1)); log_event WARN quarantine "$file" QUARANTINED "$AUDIT_REASON"
          success_line 'QUARENTENA' "$file"
        fi
      fi
    fi
  done
  printf '\n\n%b🧊 Arquivos enviados à quarentena: %d%b\n' "$C_YELLOW" "$moved" "$C_RESET"
}
