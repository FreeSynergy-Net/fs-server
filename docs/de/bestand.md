# `fs-server-bestand` – Bestandsaufnahme eines Servers

Erster Schritt jedes Server-Workflows (ADR 0079, Entscheidung 6). **Nur lesend:** Das Skript verändert nichts am System, startet keine Dienste und keine Selbsttests, schreibt nur die Berichtsdatei. Es braucht kein root; ohne root meldet es, was nicht lesbar war.

## Starten (Mensch, lokal auf dem Ziel)
1. Ordner `scripts/` (Skript `fs-server-bestand` **und** Unterordner `bestand.d/`) auf den Server kopieren.
2. Starten, am besten als root (vollständigster Bericht), sonst als normaler Benutzer:

   ```
   sudo ./fs-server-bestand --out /tmp
   ```
3. Optionen: `--out VERZEICHNIS` (Standard: aktuelles Verzeichnis), `--net-check` (zusätzlich Erreichbarkeit nach außen und Auflösung des FQDN; ohne die Option wird kein Netzwerkverkehr erzeugt), `--jsonl` (zusätzlich Protokoll im JSON-Lines-Format von `fs-server-run`).
4. Zurückgeben: `bestand-<hostname>-<datum>.json` und `bestand-<hostname>-<datum>.json.sha256` (bei `--jsonl` auch die `.jsonl`). Prüfen: `sha256sum -c bestand-….json.sha256`.

## Inhalt
Die Datei ist ein JSON-Dokument: Kopf (Schema, Skript-Prüfsumme, Host, Zeit), `needs_root` (Abschnitte, die ohne root unvollständig blieben), `section_status`, `summary` (maschinenlesbar) und `sections` (je Abschnitt Befehl, Status, Exit-Code, Dauer, Roh-Ausgabe).

| Abschnitt | Inhalt |
|---|---|
| os | os-release, uname |
| boot | UEFI/BIOS, `efibootmgr -v`, ESP-Mount, `/proc/cmdline` |
| disks | lsblk, blkid, Partitionstabelle (MBR/GPT), NVMe/SATA, smartctl nur lesend (`-H -i`) |
| raid | `/proc/mdstat`, `mdadm --detail` je Gerät (inkl. Metadaten-Version) |
| filesystems, lvm, zfs, btrfs | findmnt, `df -hT`, fstab, pvs/vgs/lvs, zpool/zfs, btrfs |
| memory | Swap, `free -m`, meminfo-Auszug, lscpu |
| network, ports, firewall | Adressen, Routen, DNS; `ss -tulpn`; nft/iptables/ufw/firewalld (nur lesen) |
| domain | Hostname, FQDN, `/etc/hosts`; „Domain ja/nein/unbekannt“ |
| systemd, packages | fehlgeschlagene/laufende Dienste; Paketzahl, Paketquellen-Dateien |
| users_ssh | Zahl der Benutzer mit Login-Shell, nur `PermitRootLogin`/`PasswordAuthentication`, Rechte in `.ssh` |
| time, virt, methods | timedatectl; `systemd-detect-virt`, podman/docker; kexec, Platz in `/boot`, RAM, cloud-init |

Status je Abschnitt: `ok`, `unavailable` (Werkzeug/Datei fehlt – **kein** Fehler), `error`. Je Befehl zusätzlich `denied` (ohne root nicht erlaubt; Abschnitt trägt `partial_needs_root`).

„Domain ja“ heißt: FQDN enthält einen Punkt **und** die Auflösung zeigt auf eine eigene Adresse (nur mit `--net-check`; ohne die Option `unknown`). Die Auflösung nutzt auch `/etc/hosts`; ein öffentlicher DNS-Eintrag ist damit nicht bewiesen.

## Datenschutz
- Befehle laufen mit **leerer Umgebung** (`env -i`); Umgebungsvariablen werden nie ausgegeben.
- Nicht gelesen: private Schlüssel, Passwortdateien, `auth.conf`, WLAN-Zugangsdaten. SSH: nur Dateinamen und Rechte, vom sshd nur die zwei genannten Schlüsselwörter.
- Sicherheitsnetz: Werte wie `password=`, `token=`, `psk=`, `credentials=`, Zugangsdaten in URLs, PEM-Schlüsselblöcke und Werte von Umgebungsvariablen mit Namen wie `*PASS*`, `*TOKEN*`, `*KEY*` werden in der Ausgabe durch `***` ersetzt.
- **Nicht ausgeschlossen:** Der Bericht enthält Hostname, IP-Adressen, Benutzerzahl, Paketquellen, Platten-UUIDs und Dienstnamen. Vor dem Weitergeben ansehen; die Datei hat Modus 0600.

## Grenzen
- Gebaut für Debian/Fedora mit GNU-Werkzeugen und bash; Alpine/BusyBox ist nicht belegt.
- Jeder Befehl hat 30 s Zeitgrenze, Ausgabe je Befehl höchstens 200 kB.
- Der Selbsttest ist `scripts/test_bestand.sh` (lokal; Container nur mit lokal vorhandenem `debian:13` oder `debian:12`).
