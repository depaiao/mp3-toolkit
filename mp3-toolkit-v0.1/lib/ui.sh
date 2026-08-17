#!/usr/bin/env bash

# Flag global para rodar o equalizador só uma vez
HEADER_ANIMATED=false

play_equalizer_anim() {
  local w=34 i j
  local chars=(" " "▂" "▃" "▄" "▅" "▆" "▇" "█")
  printf '\033[?25l'

  for ((i=0; i<12; i++)); do
    printf '\r  %b▶ Inicializando MP3 Toolkit... [%b' "$C_CYAN" "$C_MAGENTA"

    # Este é o ciclo interno que desenha as barras
    for ((j=0; j<w; j++)); do
      printf "%s" "${chars[$((RANDOM % 8))]}"
    done # <--- Foi este 'done' que se perdeu e que agora adicionámos de volta!

    printf '%b]%b' "$C_CYAN" "$C_RESET"
    sleep 0.2
  done

  printf '\r\033[2K'
  printf '\033[?25h'
}

show_header() {
  clear 2>/dev/null || true
  printf '%b' "$C_CYAN$C_BOLD"
  cat <<'ART'
  ███╗   ███╗██████╗ ██████╗
  ████╗ ████║██╔══██╗╚════██╗
  ██╔████╔██║██████╔╝ █████╔╝
  ██║╚██╔╝██║██╔═══╝  ╚═══██╗
  ██║ ╚═╝ ██║██║     ██████╔╝
  ╚═╝     ╚═╝╚═╝     ╚═════╝
ART
  printf '%b\n' "$C_RESET"

  if [[ "$HEADER_ANIMATED" == false ]]; then
    play_equalizer_anim
    HEADER_ANIMATED=true
  fi

  printf '%b' "$C_CYAN"
  cat <<'ART'
╭──────────────────────────────────────────────────────────────────────────╮
ART
  printf '%b' "$C_RESET"

  # === CORREÇÃO: 11 marcadores para 11 variáveis, com bordas laterais incluídas ===
  printf '%b│%b  %b🎵 MP3 TOOLKIT v%s%b  %b◆%b  %bAuditoria • Reparo • Compressão • Normalização%b  %b│%b\n' \
    "$C_CYAN" "$C_RESET" \
    "$C_BOLD$C_WHITE" "$TOOLKIT_VERSION" "$C_RESET" \
    "$C_MAGENTA" "$C_RESET" \
    "$C_BOLD$C_WHITE" "$C_RESET" \
    "$C_CYAN" "$C_RESET"

  printf '%b' "$C_CYAN"
  cat <<'ART'
╰──────────────────────────────────────────────────────────────────────────╯
ART
  printf '%b\n' "$C_RESET"
}

print_section() {
  printf '\n%b╭──────────────────────────────────────────────────────────────────────────╮%b\n' "$C_CYAN" "$C_RESET"
  printf '%b│%b  %b%s%b\n' "$C_CYAN" "$C_RESET" "$C_BOLD$C_WHITE" "$1" "$C_RESET"
  printf '%b╰──────────────────────────────────────────────────────────────────────────╯%b\n' "$C_CYAN" "$C_RESET"
}

# === ANIMAÇÃO HÍBRIDA: ASCII + EMOJIS ===
spinner_frame() {
  # Recebemos o número do frame atual
  local frame="${1:-0}"

  # O operador % (módulo) garante que o índice volta a zero ao atingir o limite
  local b_idx=$(( frame % 10 )) # Para o array de braille que tem 10 itens
  local e_idx=$(( frame % 4 ))  # Para o array de emojis que tem 4 itens

  local braille=('⠋' '⠙' '⠹' '⠸' '⠼' '⠴' '⠦' '⠧' '⠇' '⠏')
  local emojis=('🎵' '🎶' '🎧' '📻')

  # Imprime o emoji a piscar (\033[5m) seguido de um espaço e do caractere em braille rotativo
  printf '\033[5m%s\033[25m %s' "${emojis[$e_idx]}" "${braille[$b_idx]}"
}

progress_line() {
  local current="$1" total="$2" label="$3" detail="${4:-}" frame="${5:-$1}" elapsed="${6:-}"
  local width=25 pct=0 filled=0 bar='' rest='' i

  # 1. Cálculos da Barra
  (( total > 0 )) && pct=$((current*100/total))
  filled=$((width*current/(total>0?total:1)))
  ((filled>width)) && filled=$width

  local spin_char="$(spinner_frame "$frame")"

  # Constrói a transição ASCII ▓
  for ((i=0;i<filled;i++)); do bar+='█'; done
  if ((filled < width)); then
    bar+='▓'
    for ((i=filled+1;i<width;i++)); do rest+='░'; done
  fi

  # 2. Alinhamento do Nome do Arquivo (Linha 1)
  # Como tem uma linha só para ele, aumentámos o limite para 60 caracteres!
  local max_label=60
  local display_label="$label"
  if (( ${#display_label} > max_label )); then
    display_label="${display_label:0:$((max_label-3))}..."
  fi

  # 3. Formatação do Tempo do ficheiro atual
  local time_info="      "
  [[ -n "$elapsed" ]] && printf -v time_info "⏱ %3ds" "$elapsed"

  # 4. Cálculo do ETA (Tempo Restante Estimado global)
  local eta_str="--:--"
  if [[ -n "${start:-}" && "$current" -gt 0 ]]; then
      local global_elapsed=$(( $(date +%s) - start ))
      if (( global_elapsed > 0 )); then
          # Regra de 3 simples: tempo médio * itens restantes
          local time_per_item=$(( global_elapsed / current ))
          local remaining_items=$(( total - current ))
          local eta_sec=$(( time_per_item * remaining_items ))

          # Usa a função format_time do teu common.sh
          eta_str="$(format_time "$eta_sec")"
      fi
  fi

  # 5. Construção das DUAS LINHAS
  local line1 line2

  # Linha 1: Limpa linha atual (\r\033[2K), imprime status/nome
  printf -v line1 "\r\033[2K  %b%s%b %bProcessando:%b %s %b(%d/%d)%b" \
    "$C_CYAN" "$spin_char" "$C_RESET" \
    "$C_WHITE" "$C_RESET" "$display_label" \
    "$C_GRAY" "$current" "$total" "$C_RESET"

  # Linha 2: Abaixo do nome, barra e ETA
  printf -v line2 "\r\033[2K     %b[%s%s]%b %3d%%  %s  %b⏳ ETA: %s%b  %b%s%b" \
    "$C_CYAN" "$bar" "$rest" "$C_RESET" \
    "$pct" \
    "$time_info" \
    "$C_MAGENTA" "$eta_str" "$C_RESET" \
    "$C_YELLOW" "$detail" "$C_RESET"

  # 6. MÁGICA DO CURSOR: Imprime L1, desce (\n), imprime L2, sobe para L1 (\033[1A)
  printf '%s\n%s\033[1A' "$line1" "$line2"
}

# (O animate_task permanece exatamente como o tinhas, não precisas de alterar)
animate_task() {
  local pid="$1" current="$2" total="$3" label="$4" detail="${5:-}"
  local elapsed_dec=0 frame=0 elapsed_sec=0 rc=0
  printf '\033[?25l'
  while kill -0 "$pid" 2>/dev/null; do
    elapsed_sec=$((elapsed_dec / 10))
    progress_line "$current" "$total" "$label" "$detail" "$frame" "$elapsed_sec"
    frame=$((frame+1))
    elapsed_dec=$((elapsed_dec+1))
    sleep 0.1
  done
  wait "$pid"
  rc=$?
  printf '\033[?25h'
  progress_line "$current" "$total" "$label" "$detail" "$frame" "$elapsed_sec"
  return $rc
}

# === FUNÇÕES DE LOG CORRIGIDAS PARA BARRA DE 2 LINHAS ===
# O truque: limpar a Linha 1, escrever o Log (\n), e limpar a Linha 2 (onde estava a barra antiga)
success_line() { printf '\r\033[2K  %b✅ %s%b %s\n\r\033[2K' "$C_GREEN" "$1" "$C_RESET" "${2:-}"; }
warning_line() { printf '\r\033[2K  %b⚠️  %s%b %s\n\r\033[2K' "$C_YELLOW" "$1" "$C_RESET" "${2:-}"; }
error_line() {   printf '\r\033[2K  %b❌ %s%b %s\n\r\033[2K' "$C_RED" "$1" "$C_RESET" "${2:-}"; }
info_line() {    printf '\r\033[2K  %b💡 %s%b %s\n\r\033[2K' "$C_CYAN" "$1" "$C_RESET" "${2:-}"; }

# === FUNÇÃO DE PERCENTAGEM (CORES VERDE E VERMELHO) ===
format_size_diff() {
  local in_size="$1" out_size="$2"
  local pct_diff=0 diff_color="$C_GRAY" diff_sign=""

  (( in_size > 0 )) && pct_diff=$(( (out_size - in_size) * 100 / in_size ))

  if (( pct_diff > 0 )); then
    diff_color="$C_RED"      # FICOU MAIOR = VERMELHO (+)
    diff_sign="+"
  elif (( pct_diff < 0 )); then
    diff_color="$C_GREEN"    # FICOU MENOR = VERDE (-)
  fi

  printf '%s → %s %b[%s%d%%]%b' \
    "$(format_bytes "$in_size")" \
    "$(format_bytes "$out_size")" \
    "$diff_color" "$diff_sign" "$pct_diff" "$C_RESET"
}
