#!/usr/bin/env bash

get_bitrate_kbps() {
  local f="$1" b
  b="$(ffprobe -v error -show_entries format=bit_rate -of default=nw=1:nk=1 "$f" 2>/dev/null | tr -d '[:space:]')"
  [[ "$b" =~ ^[0-9]+$ ]] || b="$(ffprobe -v error -select_streams a:0 -show_entries stream=bit_rate -of default=nw=1:nk=1 "$f" 2>/dev/null | tr -d '[:space:]')"
  [[ "$b" =~ ^[0-9]+$ ]] && printf '%d' "$((b/1000))" || printf '0'
}

select_lame_profile() {
  print_section '🎛 PERFIL DE COMPRESSÃO'
  printf '  %b1)%b 🎧 Alta qualidade    %b-V 2 -q 0 -p%b\n' "$C_GREEN" "$C_RESET" "$C_GRAY" "$C_RESET"
  printf '  %b2)%b ⚖️  Equilibrado       %b-V 4 -q 0%b\n' "$C_YELLOW" "$C_RESET" "$C_GRAY" "$C_RESET"
  printf '  %b3)%b 🗜️  Tamanho mínimo    %b-V 6 -q 0%b\n' "$C_RED" "$C_RESET" "$C_GRAY" "$C_RESET"
  printf '  %b4)%b 🧩 Personalizado\n' "$C_WHITE" "$C_RESET"
  read -r -p '  ▶ Escolha [1]: ' p; p="${p:-1}"
  case "$p" in
    1) LAME_OPTS=(-V 2 -q 0 -p); PROFILE='Alta qualidade';;
    2) LAME_OPTS=(-V 4 -q 0); PROFILE='Equilibrado';;
    3) LAME_OPTS=(-V 6 -q 0); PROFILE='Tamanho mínimo';;
    4)
      read -r -p '  ▶ Opções LAME (ex.: -b 128 ou -V 4 -q 2): ' raw
      read -r -a LAME_OPTS <<< "$raw"
      ((${#LAME_OPTS[@]})) || return 1
      PROFILE="Personalizado: $raw"
      ;;
    *) return 1;;
  esac
}

select_compress_filter() {
  printf '\n  %bFiltro de bitrate da origem:%b\n' "$C_CYAN" "$C_RESET"
  printf '  1) < 96 kbps   %bpadrão%b\n' "$C_GRAY" "$C_RESET"
  printf '  2) < 128 kbps\n  3) < 160 kbps\n  4) Desativado\n'
  read -r -p '  ▶ Escolha [1]: ' f; f="${f:-1}"
  case "$f" in
    1) MIN_BITRATE_KBPS=96;; 2) MIN_BITRATE_KBPS=128;; 3) MIN_BITRATE_KBPS=160;; 4) MIN_BITRATE_KBPS=0;; *) return 1;;
  esac
}

compress_library() {
  require_directory || return 1
  require_cmds lame ffmpeg ffprobe mp3val || return 1
  select_lame_profile || return 1
  select_compress_filter || return 1
  local use_gain=false
  read -r -p '  ▶ Aplicar MP3Gain após comprimir? [s/N]: ' g
  if [[ "${g,,}" == s || "${g,,}" == sim ]]; then use_gain=true; fi
  if $use_gain; then require_cmds mp3gain || return 1; fi

  read -r -p "  ▶ Pasta de saída [$COMPRESS_OUTPUT]: " out
  COMPRESS_OUTPUT="${out:-$COMPRESS_OUTPUT}"
  local source_abs output_abs
  source_abs="$(canonical_path "$ROOT_DIR")"
  output_abs="$(canonical_path "$ROOT_DIR/$COMPRESS_OUTPUT")"
  if is_path_inside "$output_abs" "$source_abs"; then
    :
  fi
  if [[ "$output_abs" == "$source_abs" ]]; then
    error_line 'Pasta de saída inválida' 'ela coincide com a origem'
    return 1
  fi

  local dry_run=false
  read -r -p '  ▶ Modo simulação, sem criar nem modificar nada? [s/N]: ' dr
  [[ "${dr,,}" == s || "${dr,,}" == sim ]] && dry_run=true
  local overwrite=false
  if ! $dry_run; then
    read -r -p '  ▶ Permitir sobrescrever saídas existentes? [s/N]: ' ow
    [[ "${ow,,}" == s || "${ow,,}" == sim ]] && overwrite=true
  fi

  local -a files=(); mapfile -d '' files < <(find_mp3s "$ROOT_DIR")
  local filtered=() file absf
  for file in "${files[@]}"; do
    absf="$(canonical_path "$file")"
    [[ "$absf" == "$output_abs"/* ]] && continue
    filtered+=("$file")
  done
  files=("${filtered[@]}")
  ((${#files[@]})) || { info_line 'Nenhum MP3 elegível encontrado.'; return 0; }

  local work=''
  $dry_run || work="$(make_run_tmp)" || return 1
  local i=0 ok=0 skip=0 low=0 fail=0 total_in=0 total_out=0 start end file rel dest kbps in_size out_size candidate existing_backup
  start=$(date +%s)

  print_section '🚀 PROCESSAMENTO'
  printf '  %bPerfil:%b %s  |  %bFiltro:%b %s kbps  |  %bSaída:%b %s\n' "$C_CYAN" "$C_RESET" "$PROFILE" "$C_CYAN" "$C_RESET" "$MIN_BITRATE_KBPS" "$C_CYAN" "$C_RESET" "$COMPRESS_OUTPUT"
  $dry_run && printf '  %b🧪 DRY-RUN: nenhum arquivo ou diretório será criado.%b\n' "$C_YELLOW" "$C_RESET"

  for file in "${files[@]}"; do
    i=$((i+1)); rel="$(relpath "$file")"; dest="$ROOT_DIR/$COMPRESS_OUTPUT/$rel"
    progress_line "$i" "${#files[@]}" "$rel"
    if [[ -e "$dest" && "$overwrite" != true ]]; then
      skip=$((skip+1)); log_event INFO compress "$file" SKIPPED 'saída já existe'; continue
    fi
    kbps="$(get_bitrate_kbps "$file")"
    if ((MIN_BITRATE_KBPS>0 && kbps>0 && kbps<MIN_BITRATE_KBPS)); then
      low=$((low+1)); log_event INFO compress "$file" LOW_BITRATE "${kbps}kbps"; continue
    fi
    in_size=$(wc -c < "$file"); total_in=$((total_in+in_size))
    if $dry_run; then
      ok=$((ok+1)); info_line 'SIMULAÇÃO' "$rel → $COMPRESS_OUTPUT/$rel | perfil: $PROFILE"
      log_event INFO compress "$file" DRY_RUN 'nenhum arquivo/diretório criado'
      continue
    fi
    mkdir -p -- "$(dirname -- "$dest")" || { fail=$((fail+1)); continue; }
    candidate="$(make_same_dir_candidate "$dest" mp3)" || { fail=$((fail+1)); continue; }
    rm -f -- "$candidate"

    # 🌟 MUDANÇA LAME ANIMADO EM BACKGROUND
    lame "${LAME_OPTS[@]}" --silent "$file" "$candidate" >/dev/null 2>&1 &
    animate_task "$!" "$i" "${#files[@]}" "$rel" "🗜️ Comprimindo..."

    if (( $? == 0 )) && validate_mp3_strict "$candidate"; then
      if $use_gain; then
        # 🌟 MUDANÇA MP3GAIN ANIMADO EM BACKGROUND COM -t
        mp3gain -r -k -t -p "$candidate" >/dev/null 2>&1 &
        animate_task "$!" "$i" "${#files[@]}" "$rel" "🔊 Aplicando Gain..."

        if (( $? != 0 )) || ! validate_mp3_strict "$candidate"; then
          rm -f -- "$candidate"; fail=$((fail+1)); log_event ERROR compress "$file" FAILED 'mp3gain ou validação pós-gain falhou'; error_line 'Falha pós-MP3Gain' "$rel"; continue
        fi
      fi
      out_size=$(wc -c < "$candidate")
      if [[ -e "$dest" && "$overwrite" == true ]]; then
        existing_backup="$(backup_external_file "$dest" compress-existing)" || { rm -f -- "$candidate"; fail=$((fail+1)); continue; }
      else
        existing_backup=''
      fi
      if [[ -e "$dest" && "$overwrite" != true ]]; then
        rm -f -- "$candidate"
        skip=$((skip+1))
        log_event INFO compress "$file" SKIPPED 'saída apareceu durante processamento'
        continue
      fi
      if [[ "$overwrite" != true ]]; then
        if ln -- "$candidate" "$dest" 2>/dev/null; then
          if validate_mp3_strict "$dest"; then
            rm -f -- "$candidate"
            touch -r "$file" "$dest"
            total_out=$((total_out+out_size)); ok=$((ok+1))

            # --- Correção de Cores da Compressão Aplicada Aqui ---
            success_line 'OK' "$rel  $(format_size_diff "$in_size" "$out_size")"

            log_event INFO compress "$file" OK "${in_size}->${out_size};publish=hardlink+validated"
          else
            rm -f -- "$dest" "$candidate"
            fail=$((fail+1))
            error_line 'Validação pós-publicação falhou' "$rel"
            log_event ERROR compress "$file" FAILED 'validação pós-publicação falhou'
          fi
        else
          rm -f -- "$candidate"
          skip=$((skip+1))
          log_event INFO compress "$file" SKIPPED 'saída apareceu antes da publicação'
        fi
        continue
      fi
      if mv -- "$candidate" "$dest"; then
        if validate_mp3_strict "$dest"; then
          touch -r "$file" "$dest"
          total_out=$((total_out+out_size)); ok=$((ok+1))

          # --- Correção de Cores da Compressão Aplicada Aqui ---
          success_line 'OK' "$rel  $(format_size_diff "$in_size" "$out_size")"

          log_event INFO compress "$file" OK "${in_size}->${out_size};backup_existing=${existing_backup:-none}"
        else
          rm -f -- "$dest"
          if [[ -n "$existing_backup" ]]; then cp -p -- "$existing_backup" "$dest" 2>/dev/null || true; fi
          fail=$((fail+1)); error_line 'Validação pós-publicação falhou' "$rel"; log_event ERROR compress "$file" FAILED 'validação pós-publicação falhou; saída anterior restaurada quando possível'
        fi
      else
        rm -f -- "$candidate"; if [[ -n "$existing_backup" && ! -e "$dest" ]]; then cp -p -- "$existing_backup" "$dest" 2>/dev/null || true; fi; fail=$((fail+1)); error_line 'Falha ao publicar saída' "$rel"; log_event ERROR compress "$file" FAILED 'publicação da saída falhou'
      fi
    else
      rm -f -- "$candidate"; fail=$((fail+1)); error_line 'LAME ou validação falhou' "$rel"; log_event ERROR compress "$file" FAILED 'LAME ou validação estrita falhou'
    fi
  done

  end=$(date +%s); $dry_run || rm -rf -- "$work"
  local saved=$((total_in-total_out))
  print_section '📊 RESUMO FINAL'
  printf '  ✅ Sucesso: %d   ⏭️  Já existiam: %d   📉 Baixo bitrate: %d   ❌ Falhas: %d\n' "$ok" "$skip" "$low" "$fail"
  printf '  ⏱️  Tempo: %s\n' "$(format_time "$((end-start))")"
  printf '  💾 Entrada processada: %s   📦 Saída: %s\n' "$(format_bytes "$total_in")" "$(format_bytes "$total_out")"
  if ((saved>=0)); then printf '  %b📉 Economia estimada: %s%b\n' "$C_GREEN" "$(format_bytes "$saved")" "$C_RESET"; else printf '  %b📈 Aumento: %s%b\n' "$C_RED" "$(format_bytes "$((-saved))")" "$C_RESET"; fi
}
