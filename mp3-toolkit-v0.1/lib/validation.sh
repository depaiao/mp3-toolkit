#!/usr/bin/env bash

VALID_STATUS="ERROR"
VALID_DETAIL=""
VALID_MP3VAL=""
VALID_FFMPEG=""

validate_mp3_strict() {
  local file="$1"
  VALID_STATUS="ERROR"; VALID_DETAIL=""; VALID_MP3VAL=""; VALID_FFMPEG=""
  [[ -f "$file" && -s "$file" ]] || { VALID_DETAIL='arquivo ausente ou vazio'; return 1; }
  local m_error=false f_error=false

  if have_cmd mp3val; then
    VALID_MP3VAL="$(mp3val "$file" 2>&1)"; local mrc=$?
    if ((mrc != 0)) || grep -qE '(^|[[:space:]])ERROR:' <<<"$VALID_MP3VAL"; then
      m_error=true
    elif grep -qE '(^|[[:space:]])WARNING:' <<<"$VALID_MP3VAL"; then
      VALID_DETAIL='MP3Val apresentou WARNING; modo estrito rejeita'
      return 1
    fi
  fi

  if have_cmd ffmpeg; then
    VALID_FFMPEG="$(ffmpeg -hide_banner -v error -i "$file" -f null - 2>&1)"; local frc=$?
    if ((frc != 0)) || [[ -n "$VALID_FFMPEG" ]]; then f_error=true; fi
  fi

  if [[ "$m_error" == true ]]; then VALID_DETAIL='MP3Val encontrou ERROR'; return 1; fi
  if [[ "$f_error" == true ]]; then VALID_DETAIL='FFmpeg falhou na decodificação'; return 1; fi
  VALID_STATUS="OK"; VALID_DETAIL='validação estrita aprovada'; return 0
}

validate_mp3_usable() {
  local file="$1"
  VALID_STATUS="ERROR"; VALID_DETAIL=""; VALID_MP3VAL=""; VALID_FFMPEG=""
  [[ -f "$file" && -s "$file" ]] || { VALID_DETAIL='arquivo ausente ou vazio'; return 1; }
  local m_error=false f_error=false
  if have_cmd mp3val; then
    VALID_MP3VAL="$(mp3val "$file" 2>&1)"; local mrc=$?
    if ((mrc != 0)) || grep -qE '(^|[[:space:]])ERROR:' <<<"$VALID_MP3VAL"; then m_error=true; fi
  fi
  if have_cmd ffmpeg; then
    VALID_FFMPEG="$(ffmpeg -hide_banner -v error -i "$file" -f null - 2>&1)"; local frc=$?
    if ((frc != 0)) || [[ -n "$VALID_FFMPEG" ]]; then f_error=true; fi
  fi
  if [[ "$m_error" == true ]]; then VALID_DETAIL='MP3Val encontrou ERROR'; return 1; fi
  if [[ "$f_error" == true ]]; then VALID_DETAIL='FFmpeg falhou na decodificação'; return 1; fi
  VALID_STATUS="OK"; VALID_DETAIL='validação utilizável aprovada'; return 0
}
