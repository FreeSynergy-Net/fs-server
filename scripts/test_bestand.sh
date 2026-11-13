#!/usr/bin/env bash
# shellcheck disable=SC2016
# Selbsttest fuer fs-server-bestand. Nur lokal: Host nur lesend, Container wegwerfbar.
# Schreibt nur ins Temp-Verzeichnis. Bild: lokales debian:13 / debian:12 (podman, --pull=never).
set -euo pipefail
HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
BIN="$HERE/fs-server-bestand"
W=$(mktemp -d "${TMPDIR:-/tmp}/bestand-test.XXXXXX")
trap 'rm -rf "$W"' EXIT
FAIL=0
DUMMY_TOKEN="Zq9-dummy-token-4711-NICHT-ECHT"
DUMMY_PASS="hunter2-dummy-passwort-0815"

ok() { echo "  OK    $1"; }
bad() { echo "  FEHL  $1"; FAIL=$((FAIL + 1)); }
skipmsg() { echo "  SKIP  $1"; }
check() { local d=$1; shift; if "$@"; then ok "$d"; else bad "$d"; fi; }

valid_json() { python3 -I -c 'import json,sys; json.load(open(sys.argv[1], encoding="utf-8"))' "$1"; }
valid_jsonl() { python3 -I -c 'import json,sys
for l in open(sys.argv[1], encoding="utf-8"): json.loads(l)' "$1"; }
sha_ok() { (cd "$(dirname "$1")" && sha256sum -c --quiet "$(basename "$1").sha256" >/dev/null); }
no_secret() { ! grep -rqF -e "$DUMMY_TOKEN" -e "$DUMMY_PASS" "$1"; }
summary_has() { python3 -I -c 'import json,sys
d=json.load(open(sys.argv[1])); s=d["summary"]
sys.exit(0 if all(k in s for k in sys.argv[2:]) and "needs_root" in d and d["sections"] else 1)' "$@"; }
statuses_valid() { python3 -I -c 'import json,sys
d=json.load(open(sys.argv[1]))
sys.exit(0 if all(s["status"] in ("ok","unavailable","error") for s in d["sections"]) else 1)' "$1"; }

verify_dir() { # verify_dir NAME DIR [error_ok]
  local name=$1 dir=$2 j
  j=$(ls "$dir"/bestand-*.json)
  check "$name: JSON gueltig" valid_json "$j"
  check "$name: JSONL gueltig" valid_jsonl "${j%.json}.jsonl"
  check "$name: Pruefsumme stimmt" sha_ok "$j"
  check "$name: kein Geheimnis in der Ausgabe" no_secret "$dir"
  check "$name: Zusammenfassung vollstaendig" summary_has "$j" os_id boot_mode disks domain kexec_tool
  check "$name: Abschnittsstatus gueltig" statuses_valid "$j"
}

echo "== 1. Host, ohne root, nur lesend =="
if [[ $(id -u) == 0 ]]; then skipmsg "als root gestartet: Fall 'ohne root' nicht pruefbar"; fi
mkdir "$W/host"
SECRET_TOKEN=$DUMMY_TOKEN DB_PASSWORD=$DUMMY_PASS "$BIN" --out "$W/host" --jsonl --net-check >"$W/host.log"
verify_dir host "$W/host"
check "host: Konsolenausgabe ohne Geheimnis" no_secret "$W/host.log"
check "host: keine Temp-Reste fs-bestand.*" bash -c '! compgen -G "${TMPDIR:-/tmp}/fs-bestand.*" >/dev/null'

echo "== 2. Schwaerzung (Sicherheitsnetz) =="
# shellcheck source=bestand.d/00-lib.sh
source "$HERE/bestand.d/00-lib.sh"
SECRET_VALS=("$DUMMY_TOKEN")
red=$(printf '%s\n' '//srv/x /mnt cifs credentials=/root/c,password=geheim123,rw' \
  'deb http://user:pw123@host/debian stable main' \
  'wifi psk=abcdef12345' "ausserdem $DUMMY_TOKEN" '-----BEGIN OPENSSH PRIVATE KEY-----' 'b3BlbnNzaA==' \
  '-----END OPENSSH PRIVATE KEY-----' 'PermitRootLogin no' | redact)
for leak in geheim123 pw123 abcdef12345 "$DUMMY_TOKEN" b3BlbnNzaA==; do
  check "redact: '$leak' entfernt" bash -c '! grep -qF -- "$1" <<<"$2"' _ "$leak" "$red"
done
check "redact: harte Werte bleiben (PermitRootLogin no)" grep -q 'PermitRootLogin no' <<<"$red"

echo "== 3. Fehlende Werkzeuge =="
mkdir "$W/bin" "$W/min"
for t in bash sed awk tr date mktemp env cat head grep uname id od rm sha256sum wc sort paste dirname chmod ls iconv; do
  p=$(command -v "$t" 2>/dev/null || true); [[ -n $p ]] && ln -s "$p" "$W/bin/$t"
done
FS_BESTAND_PATH="$W/bin" SECRET_TOKEN=$DUMMY_TOKEN "$BIN" --out "$W/min" --jsonl >"$W/min.log"
verify_dir minimal "$W/min"
check "minimal: Werkzeuge fehlen -> nicht verfuegbar (kein Fehler-Abbruch)" \
  python3 -I -c 'import json,glob,sys
d=json.load(open(glob.glob(sys.argv[1]+"/bestand-*.json")[0]))
sys.exit(0 if d["section_status"]["lvm"]=="unavailable" and d["section_status"]["zfs"]=="unavailable" else 1)' "$W/min"

echo "== 4. Container (podman, ohne Netz, Dateisystem nur lesbar) =="
IMG=""
if command -v podman >/dev/null 2>&1; then
  for i in docker.io/library/debian:13 docker.io/library/debian:12; do
    podman image exists "$i" 2>/dev/null && { IMG=$i; break; }
  done
fi
if [[ -z $IMG ]]; then skipmsg "podman oder Image debian:13/12 nicht lokal vorhanden"; else
  for u in 0 65534; do
    d="$W/c$u"; mkdir "$d"; chmod 777 "$d"
    podman run --rm --pull=never --network none --read-only --tmpfs /tmp --user "$u" --security-opt label=disable \
      -e SECRET_TOKEN="$DUMMY_TOKEN" -e DB_PASSWORD="$DUMMY_PASS" \
      -v "$HERE:/opt/fsb:ro" -v "$d:/out" "$IMG" \
      bash -c '/opt/fsb/fs-server-bestand --out /out --jsonl --net-check; chmod a+r /out/*' >"$W/c$u.log" || { bad "container uid $u: Lauf fehlgeschlagen"; continue; }
    verify_dir "container uid $u ($IMG)" "$d"
    check "container uid $u: Konsolenausgabe ohne Geheimnis" no_secret "$W/c$u.log"
    check "container uid $u: fehlende Werkzeuge (ip/lsblk) nicht als Fehler" python3 -I -c 'import json,glob,sys
d=json.load(open(glob.glob(sys.argv[1]+"/bestand-*.json")[0]))
sys.exit(0 if d["section_status"]["network"] in ("ok","unavailable") and d["section_status"]["disks"] in ("ok","unavailable") else 1)' "$d"
  done
fi

echo
if ((FAIL)); then echo "ERGEBNIS: $FAIL Pruefung(en) fehlgeschlagen"; exit 1; fi
echo "ERGEBNIS: alle Pruefungen bestanden"
