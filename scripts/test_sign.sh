#!/usr/bin/env bash
# Test des Signierschritts der Einzeldatei: baut dist/fs-server-bestand, signiert sie mit der Pipeline-Aktion
# (fs-release sign-files, Modus detached) mit einem WEGWERF-Schluessel in einem Wegwerf-GNUPGHOME und prueft
# die Signatur, danach eine Gegenprobe (veraenderte Datei -> Pruefung schlaegt fehl). Kein echter Schluessel.
# Aufruf: SIGN_SH=/Pfad/zu/actions/sign-files/sign.sh scripts/test_sign.sh   (ohne SIGN_SH: uebersprungen)
set -euo pipefail
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
sign_sh=${SIGN_SH:-}
[[ -n $sign_sh && -f $sign_sh ]] || { echo "uebersprungen: SIGN_SH (sign.sh der Pipeline-Aktion) nicht gesetzt"; exit 0; }
command -v gpg >/dev/null || { echo "uebersprungen: gpg fehlt"; exit 0; }
tmp=$(mktemp -d)
trap 'GNUPGHOME=$tmp/gk gpgconf --kill gpg-agent >/dev/null 2>&1 || true; rm -rf "$tmp"' EXIT
export GNUPGHOME="$tmp/gk" RUNNER_TEMP="$tmp"
mkdir -m 700 "$GNUPGHOME"
gpg --batch --pinentry-mode loopback --passphrase '' --quick-gen-key 'Wegwerf Test <test@invalid>' ed25519 sign never 2>/dev/null
fpr=$(gpg --batch --list-secret-keys --with-colons | awk -F: '/^fpr:/ {print $10; exit}')
key=$(gpg --batch --pinentry-mode loopback --passphrase '' --armor --export-secret-keys "$fpr")
gpg --batch --armor --export "$fpr" >"$tmp/pub.asc"
"$here/build-single.sh" "$tmp/dist/fs-server-bestand" >/dev/null
# die Aktion importiert den Schluessel in ihr EIGENES Wegwerf-GNUPGHOME; dieses hier dient nur der Pruefung
GPG_PRIVATE_KEY=$key GPG_PASSPHRASE='' "$sign_sh" detached "$tmp/dist" >/dev/null
fail=0
if [[ -s $tmp/dist/fs-server-bestand.asc ]]; then echo "  OK    .asc erzeugt"; else echo "  FEHLER .asc fehlt"; fail=1; fi
vh="$tmp/verify"; mkdir -m 700 "$vh"
GNUPGHOME=$vh gpg --batch --import "$tmp/pub.asc" 2>/dev/null
if GNUPGHOME=$vh gpg --batch --verify "$tmp/dist/fs-server-bestand.asc" "$tmp/dist/fs-server-bestand" 2>/dev/null; then
  echo "  OK    Signatur gueltig"; else echo "  FEHLER Signatur ungueltig"; fail=1; fi
echo '# manipuliert' >>"$tmp/dist/fs-server-bestand"
if GNUPGHOME=$vh gpg --batch --verify "$tmp/dist/fs-server-bestand.asc" "$tmp/dist/fs-server-bestand" 2>/dev/null; then
  echo "  FEHLER Gegenprobe: veraenderte Datei wurde akzeptiert"; fail=1; else echo "  OK    Gegenprobe: veraenderte Datei abgelehnt"; fi
GNUPGHOME=$vh gpgconf --kill gpg-agent >/dev/null 2>&1 || true
exit "$fail"
