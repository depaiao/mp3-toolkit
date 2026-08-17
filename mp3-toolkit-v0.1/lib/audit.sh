#!/usr/bin/env bash

AUDIT_STATUS="ERROR"
AUDIT_REASON=""
AUDIT_MP3VAL=""
AUDIT_FFMPEG=""

classify_audit() {
  local mp3val_error="$1" mp3val_warning="$2" ffmpeg_error="$3"
  if [[ "$mp3val_error" == true || "$ffmpeg_error" == true ]]; then
    AUDIT_STATUS="ERROR"
    if [[ "$ffmpeg_error" == true ]]; then AUDIT_REASON='FFmpeg reportou falha de decodificação'; fi
    if [[ "$mp3val_error" == true ]]; then AUDIT_REASON="${AUDIT_REASON:+$AUDIT_REASON; }MP3Val reportou ERROR"; fi
  elif [[ "$mp3val_warning" == true ]]; then
    AUDIT_STATUS="WARNING"
    AUDIT_REASON='MP3Val reportou WARNING'
  else
    AUDIT_STATUS="OK"
    AUDIT_REASON='nenhum problema detectado'
  fi
}

audit_one() {
  local file="$1"
  AUDIT_STATUS="ERROR"; AUDIT_REASON=""; AUDIT_MP3VAL=""; AUDIT_FFMPEG=""
  [[ -r "$file" ]] || { AUDIT_REASON='sem permissão de leitura'; return 2; }
  [[ -s "$file" ]] || { AUDIT_REASON='arquivo vazio'; return 2; }

  local m_error=false m_warning=false f_error=false
  if have_cmd mp3val; then
    AUDIT_MP3VAL="$(mp3val "$file" 2>&1)"; local mrc=$?
    if ((mrc != 0)) || grep -qE '(^|[[:space:]])ERROR:' <<<"$AUDIT_MP3VAL"; then
      m_error=true
    elif grep -qE '(^|[[:space:]])WARNING:' <<<"$AUDIT_MP3VAL"; then
      m_warning=true
    fi
  fi

  if have_cmd ffmpeg; then
    AUDIT_FFMPEG="$(ffmpeg -hide_banner -v error -i "$file" -f null - 2>&1)"; local frc=$?
    if ((frc != 0)); then
      f_error=true
    elif [[ -n "$AUDIT_FFMPEG" ]]; then
      # stderr from -v error is treated as diagnostic text; non-empty at this level is still considered an error.
      f_error=true
    fi
  fi

  classify_audit "$m_error" "$m_warning" "$f_error"
  case "$AUDIT_STATUS" in
    OK) return 0;;
    WARNING) return 1;;
    ERROR) return 2;;
  esac
}

# Função para validação rigorosa de um candidato MP3 antes da publicação
validate_mp3_strict() {
  local candidate="$1"

  # Executa a auditoria no ficheiro candidato
  audit_one "$candidate"

  # A validação estrita só aprova se o status for OK (nenhum erro ou aviso grave)
  if [[ "$AUDIT_STATUS" == "OK" ]]; then
    return 0 # Sucesso
  else
    # Se o ficheiro vier com ERROR ou WARNING pós-processamento, chumba na validação
    return 1 # Falha
  fi
}
