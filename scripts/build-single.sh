#!/usr/bin/env bash
# Baut die Einzeldatei: fs-server-bestand mit allen bestand.d/-Teilen eingebettet.
# Deterministisch (keine Zeit, kein Pfad): gleicher Quellstand -> gleiche Bytes.
# Aufruf: build-single.sh [AUSGABEDATEI]   (Standard: ./dist/fs-server-bestand)
# Signieren (.asc) macht NICHT dieses Skript, sondern die CI (fs-release sign-files).
set -euo pipefail
HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
OUT=${1:-dist/fs-server-bestand}
mkdir -p "$(dirname "$OUT")"
TMPF=$(mktemp "${OUT}.XXXXXX")
trap 'rm -f "$TMPF"' EXIT

strip_part() { grep -vE '^# shellcheck (shell|disable|source)=' "$1"; }

{
  echo '#!/usr/bin/env bash'
  echo '# shellcheck disable=SC2034,SC2013,SC2153'
  echo '# EINZELDATEI, gebaut aus scripts/build-single.sh. Nicht von Hand aendern.'
  awk -v dir="$HERE/bestand.d" '
    NR==1 && /^#!/ { next }
    /^# shellcheck source=bestand\.d\// { next }
    /^source "\$PARTS\// {
      f=$0; sub(/^source "\$PARTS\//,"",f); sub(/"$/,"",f)
      printf "# ---- %s ----\n", f
      cmd="grep -vE \"^# shellcheck (shell|disable|source)=\" \"" dir "/" f "\""
      while ((cmd | getline line) > 0) print line
      close(cmd); next }
    { print }' "$HERE/fs-server-bestand"
} >"$TMPF"
bash -n "$TMPF"
chmod 755 "$TMPF"
mv "$TMPF" "$OUT"
trap - EXIT
echo "gebaut: $OUT"
