#!/usr/bin/env bash

normalize_library() {
  require_directory || return 1
  require_cmds mp3gain mp3val ffmpeg || return 1
  local dry_run=false
  read -r -p '  ▶ Modo simulação, sem alterar nada? [s/N]: ' dr
  [[ "${dr,,}" == s || "${dr,,}" == sim ]] && dry_run=true
  local -a files=(); mapfile -d '' files < <(find_mp3s "$ROOT_DIR"); ((${#files[@]})) || return 0
  if [[ "$dry_run" == false && "$BACKUP_ENABLED" != true ]]; then error_line 'Backup obrigatório' 'habilite Backups antes de normalizar arquivos'; return 1; fi
  $dry_run || confirm 'Normalizar os arquivos originais com MP3Gain após backup + validação?' || return 0
  local work=''; $dry_run || work="$(make_run_tmp)" || return 1
  local i=0 ok=0 fail=0 file candidate backup old
  for file in "${files[@]}"; do
    i=$((i+1)); progress_line "$i" "${#files[@]}" "$(relpath "$file")"
    audit_one "$file"
    if [[ "$AUDIT_STATUS" == ERROR ]]; then
      warning_line 'Ignorado por ERROR' "$file"
      fail=$((fail+1)); continue
    fi
    if $dry_run; then
      info_line 'SIMULAÇÃO' "$file → MP3Gain -r -k -p; nenhum arquivo será alterado"
      ok=$((ok+1)); log_event INFO normalize "$file" DRY_RUN 'nenhuma alteração no filesystem'; continue
    fi
    candidate="$(make_same_dir_candidate "$file" mp3)" || { fail=$((fail+1)); continue; }
    if ! cp -p -- "$file" "$candidate"; then rm -f -- "$candidate"; fail=$((fail+1)); continue; fi
    
    # 🌟 MUDANÇA: MP3GAIN ANIMADO
    mp3gain -r -k -p "$candidate" >/dev/null 2>&1 &
    animate_task "$!" "$i" "${#files[@]}" "$(relpath "$file")" "🔊 Analisando Gain..."
    
    if (( $? == 0 )) && validate_mp3_strict "$candidate"; then
      backup=''
      if [[ "$BACKUP_ENABLED" == true ]]; then
        backup="$(backup_in_place_file "$file" normalize)" || { rm -f -- "$candidate"; fail=$((fail+1)); continue; }
      fi
      if publish_replace_same_dir "$candidate" "$file" normalize; then
        ok=$((ok+1)); success_line 'NORMALIZADO' "$file"; log_event INFO normalize "$file" OK "backup=${backup:-disabled}"
      else
        rm -f -- "$candidate"; fail=$((fail+1)); error_line 'Falha na publicação' "$file"; log_event ERROR normalize "$file" FAILED 'publicação/validação pós-publicação falhou'
      fi
    else
      rm -f -- "$candidate"; fail=$((fail+1)); error_line 'MP3Gain ou validação falhou' "$file"; log_event ERROR normalize "$file" FAILED 'MP3Gain ou validação estrita falhou'
    fi
  done
  $dry_run || rm -rf -- "$work"
  printf '\n\n  %b🔊 Normalizados: %d%b | %bFalhas/ignorados: %d%b\n' "$C_GREEN" "$ok" "$C_RESET" "$C_RED" "$fail" "$C_RESET"
}
