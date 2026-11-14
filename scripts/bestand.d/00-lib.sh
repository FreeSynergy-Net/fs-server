# shellcheck shell=bash
# shellcheck disable=SC2034,SC2013,SC2153
# fs-server-bestand: Hilfsfunktionen. Wird nur eingelesen (source), fuehrt selbst nichts aus.
# Alles hier ist NUR LESEND: Befehle laufen mit leerer Umgebung (env -i), ohne Eingabe.

FS_BESTAND_VERSION="1"
TMP=""
SEQ=0
RUN_ID=""
JSONL=""
HOST_NAME=""
SEC_ID=""
SEC_TITLE=""
SEC_N_OK=0 SEC_N_UN=0 SEC_N_ERR=0 SEC_N_DEN=0
LAST_OUT="" LAST_RAW="" LAST_ST="" LAST_CODE=0
WITH_IDS=0
NEEDS_ROOT=()
SECRET_VALS=()
DENIED_RE='Permission denied|Operation not permitted|must be root|not permitted|Zugriff verweigert|root privileges|requires root|Must be run as root|insufficient permissions|Access denied|Keine Berechtigung|super-user|superuser'

have() { command -v "$1" >/dev/null 2>&1; }

now_us() {
  if [[ -n ${EPOCHREALTIME:-} ]]; then echo "${EPOCHREALTIME/./}"; else echo $(($(date +%s) * 1000000)); fi
}
stamp() { date -u +%Y-%m-%dT%H:%M:%S.%3NZ; }

# Standardeingabe -> Inhalt eines JSON-Strings (ohne Anfuehrungszeichen).
jesc() {
  if have iconv; then iconv -f UTF-8 -t UTF-8 -c 2>/dev/null; else LC_ALL=C tr -cd '\11\12\15\40-\176'; fi |
    LC_ALL=C tr -d '\000-\010\013\014\016-\037\177' |
    LC_ALL=C sed -e 's/\\/\\\\/g' -e 's/"/\\"/g' -e 's/\t/\\t/g' -e 's/\r/\\r/g' |
    LC_ALL=C awk 'NR>1{printf "\\n"} {printf "%s",$0}'
}
jstr() { printf '"'; printf '%s' "$1" | jesc; printf '"'; }

# Geheimnis-Schutz (Sicherheitsnetz; die Befehle selbst geben keine Geheimnisse aus).
collect_secret_values() {
  local n v
  for n in $(compgen -e); do
    [[ $n =~ [Pp][Aa][Ss][Ss]|[Ss][Ee][Cc][Rr][Ee][Tt]|[Tt][Oo][Kk][Ee][Nn]|KEY|[Cc][Rr][Ee][Dd]|AUTH|PSK ]] || continue
    v=${!n:-}
    ((${#v} >= 6)) && SECRET_VALS+=("$v")
  done
  return 0
}
redact() {
  local text v
  text=$(
    LC_ALL=C sed -E \
      -e '/-----BEGIN [A-Z ]*PRIVATE KEY-----/,/-----END [A-Z ]*PRIVATE KEY-----/c\***PRIVATE KEY ENTFERNT***' \
      -e 's#(://[^/@[:space:]:]+):[^/@[:space:]]+@#\1:***@#g' \
      -e "s/([A-Za-z0-9_.-]*(pass|secret|token|psk|apikey|api_key|private|credential|luks\\.key|cryptkey|auth)[A-Za-z0-9_.-]*[[:space:]]*[=:][[:space:]]*)[^[:space:],;\"']+/\\1***/Ig"
  )
  for v in "${SECRET_VALS[@]}"; do text=${text//"$v"/***}; done
  printf '%s' "$text"
}
# Ausgabe-Pipeline: Geheimnisse immer, Kennungen ausser mit --with-ids.
scrub() { if ((WITH_IDS)); then cat; else mask_ids; fi; }

# Kennungen maskieren (ausser --with-ids): MAC, Seriennummern/WWN, oeffentliche IPv4/IPv6.
mask_ids() {
  LC_ALL=C sed -E \
    -e 's/(^|[^0-9A-Fa-f:])([0-9A-Fa-f]{2}:){5}[0-9A-Fa-f]{2}([^0-9A-Fa-f:]|$)/\1***:MAC:***\3/g' \
    -e 's/(^|[^0-9A-Fa-f:])([0-9A-Fa-f]{2}:){5}[0-9A-Fa-f]{2}([^0-9A-Fa-f:]|$)/\1***:MAC:***\3/g' \
    -e 's/((serial|wwn|LU WWN Device Id)[A-Za-z0-9 _-]*[:=][[:space:]]*|SERIAL=")[^"]*/\1***/Ig' \
    -e 's/(^|[^0-9A-Fa-f:.])[23][0-9A-Fa-f]{3}(:[0-9A-Fa-f]{0,4}){2,7}/\1***IPv6***/g' |
    LC_ALL=C awk '{
      s=$0; out=""
      while (match(s, /[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+/)) {
        pre=substr(s,1,RSTART-1); ip=substr(s,RSTART,RLENGTH); rest=substr(s,RSTART+RLENGTH)
        n=split(ip,o,".")
        pub=(substr(pre,length(pre),1) !~ /[0-9.]/ && substr(rest,1,1) !~ /[0-9]/ && rest !~ /^\.[0-9]/ && o[1]<=255 && o[2]<=255 && o[3]<=255 && o[4]<=255)
        if (pub && !(o[1]==10 || o[1]==0 || o[1]==127 || o[1]>=224 || (o[1]==172 && o[2]>=16 && o[2]<=31) ||
            (o[1]==192 && o[2]==168) || (o[1]==169 && o[2]==254) || (o[1]==100 && o[2]>=64 && o[2]<=127))) pub=1; else pub=0
        out=out pre (pub ? "***IPv4***" : ip); s=rest
      }
      print out s }'
}

begin_section() {
  SEC_ID=$1 SEC_TITLE=$2
  SEC_N_OK=0 SEC_N_UN=0 SEC_N_ERR=0 SEC_N_DEN=0
  : >"$TMP/cmds"
}

# record CMD STATUS CODE DURATION_S STDOUT STDERR  (Text schon geschwaerzt)
record() {
  local cmd=$1 st=$2 code=$3 dur=$4 out=$5 err=$6 js
  SEQ=$((SEQ + 1))
  case $st in
    ok) SEC_N_OK=$((SEC_N_OK + 1)) ;;
    unavailable) SEC_N_UN=$((SEC_N_UN + 1)) ;;
    denied) SEC_N_DEN=$((SEC_N_DEN + 1)) ;;
    *) SEC_N_ERR=$((SEC_N_ERR + 1)) ;;
  esac
  [[ -s $TMP/cmds ]] && printf ',' >>"$TMP/cmds"
  {
    printf '{"command":%s,"status":"%s","exit":%s,"duration_s":%s,"stdout":%s,"stderr":%s}' \
      "$(jstr "$cmd")" "$st" "$code" "$dur" "$(jstr "$out")" "$(jstr "$err")"
  } >>"$TMP/cmds"
  if [[ -n $JSONL ]]; then
    case $st in ok) js=ok ;; unavailable) js=skipped ;; *) js=failed ;; esac
    printf '{"type":"step","run_id":"%s","seq":%s,"host":%s,"section":"%s","command":%s,"gate":"none","status":"%s","bestand_status":"%s","start":"%s","duration_s":%s,"exit_code":%s,"stdout":%s,"stderr":%s}\n' \
      "$RUN_ID" "$SEQ" "$(jstr "$HOST_NAME")" "$SEC_ID" "$(jstr "$cmd")" "$js" "$st" "$(stamp)" "$dur" "$code" \
      "$(jstr "$out")" "$(jstr "$err")" >>"$JSONL"
  fi
}

# rc NEED BEFEHL : NEED = Werkzeug, das vorhanden sein muss, oder "-".
rc() {
  local need=$1 cmd=$2 code=0 t0 t1 st err
  local -a tmo=()
  LAST_OUT="" LAST_RAW="" LAST_CODE=0
  if [[ $need != - ]] && ! have "$need"; then
    LAST_ST=unavailable LAST_CODE=127
    record "$cmd" unavailable 127 0 "" "Werkzeug nicht vorhanden: $need"
    return 0
  fi
  have timeout && tmo=(timeout 30)
  t0=$(now_us)
  env -i PATH="$PATH" LC_ALL=C LANG=C HOME="$TMP" "${tmo[@]}" bash -c "$cmd" \
    </dev/null >"$TMP/o" 2>"$TMP/e" || code=$?
  t1=$(now_us)
  LAST_RAW=$(LC_ALL=C tr -d '\000' <"$TMP/o" | head -c 200000 | redact)
  LAST_OUT=$(printf '%s' "$LAST_RAW" | scrub)
  err=$(LC_ALL=C tr -d '\000' <"$TMP/e" | head -c 20000 | redact | scrub)
  st=ok
  if ((code == 124)); then st=error err="Zeitueberschreitung (30 s)"
  elif ((code != 0)); then st=error
  fi
  if [[ $st != ok || -n $err ]] && printf '%s\n%s' "$LAST_OUT" "$err" | grep -qiE "$DENIED_RE"; then st=denied; fi
  LAST_ST=$st LAST_CODE=$code
  record "$cmd" "$st" "$code" "$(awk -v a="$t0" -v b="$t1" 'BEGIN{printf "%.3f",(b-a)/1000000}')" "$LAST_OUT" "$err"
}

# rcf DATEI : Datei lesen, fehlt sie -> nicht verfuegbar.
rcf() {
  if [[ -e $1 ]]; then rc - "cat -- '$1'"; else
    LAST_OUT="" LAST_RAW="" LAST_ST=unavailable LAST_CODE=1
    record "cat -- '$1'" unavailable 1 0 "" "Datei nicht vorhanden"
  fi
}
# skip BEFEHL GRUND : bewusst nicht ausgefuehrt.
skip() { LAST_OUT="" LAST_ST=unavailable LAST_CODE=0; record "$1" unavailable 0 0 "" "$2"; }

end_section() {
  local st=ok partial=false
  if ((SEC_N_ERR > 0)); then st=error
  elif ((SEC_N_OK == 0)); then st=unavailable
  fi
  if ((SEC_N_DEN > 0)); then partial=true; NEEDS_ROOT+=("$SEC_ID"); ((SEC_N_OK == 0 && SEC_N_ERR == 0)) && st=unavailable; fi
  [[ -s $TMP/sections ]] && printf ',' >>"$TMP/sections"
  printf '{"id":"%s","title":%s,"status":"%s","partial_needs_root":%s,"commands":[%s]}' \
    "$SEC_ID" "$(jstr "$SEC_TITLE")" "$st" "$partial" "$(cat "$TMP/cmds")" >>"$TMP/sections"
  printf '%s=%s\n' "$SEC_ID" "$st" >>"$TMP/status"
}

# Zusammenfassung: s_str KEY WERT, s_raw KEY JSON-WERT (Zahl, true/false, null, Liste)
s_str() { [[ -s $TMP/summary ]] && printf ',' >>"$TMP/summary"; printf '"%s":%s' "$1" "$(jstr "$2")" >>"$TMP/summary"; }
s_raw() { [[ -s $TMP/summary ]] && printf ',' >>"$TMP/summary"; printf '"%s":%s' "$1" "$2" >>"$TMP/summary"; }
s_num() { if [[ ${2:-} =~ ^[0-9]+$ ]]; then s_raw "$1" "$2"; else s_raw "$1" null; fi; }
s_bool() { s_raw "$1" "$([[ $2 == 1 ]] && echo true || echo false)"; }
