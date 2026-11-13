# `fs-server-bestand` – server inventory

First step of every server workflow (ADR 0079, decision 6). **Read-only:** it changes nothing on the system, starts no services and no self-tests, and only writes its report file. It does not need root; without root it reports what could not be read.

## Running it (a human, locally on the target)
1. Copy the `scripts/` folder (the script `fs-server-bestand` **and** the `bestand.d/` subfolder) to the server.
2. Run it, preferably as root (most complete report), otherwise as a normal user:

   ```
   sudo ./fs-server-bestand --out /tmp
   ```
3. Options: `--out DIR` (default: current directory), `--net-check` (also test outbound reachability and FQDN resolution; without it no network traffic is generated), `--jsonl` (also write a log in the JSON Lines format of `fs-server-run`).
4. Hand back: `bestand-<hostname>-<date>.json` and `bestand-<hostname>-<date>.json.sha256` (plus the `.jsonl` with `--jsonl`). Verify with `sha256sum -c bestand-….json.sha256`.

## Contents
One JSON document: header (schema, script checksum, host, time), `needs_root` (sections left incomplete without root), `section_status`, `summary` (machine readable) and `sections` (per section: command, status, exit code, duration, raw output).

Sections: os, boot (UEFI/BIOS, efibootmgr, ESP, cmdline), disks (lsblk, blkid, MBR/GPT, NVMe/SATA, read-only smartctl), raid, filesystems, lvm, zfs, btrfs, memory (swap, RAM, CPU), network, ports, firewall (read only), domain, systemd, packages (count, source files), users_ssh (login-user count, only `PermitRootLogin`/`PasswordAuthentication`, `.ssh` permissions), time, virt (virtualization, podman/docker), methods (kexec, space in `/boot`, RAM, cloud-init).

Status per section: `ok`, `unavailable` (tool or file missing – **not** an error), `error`. Per command also `denied` (not permitted without root; the section carries `partial_needs_root`).

"Domain yes" means: the FQDN contains a dot **and** it resolves to one of the machine's own addresses (only with `--net-check`; otherwise `unknown`). Resolution also uses `/etc/hosts`, so a public DNS record is not proven.

## Privacy
- Commands run with an **empty environment** (`env -i`); environment variables are never printed.
- Not read: private keys, password files, `auth.conf`, Wi-Fi credentials. SSH: file names and permissions only; from sshd only the two named keywords.
- Safety net: values such as `password=`, `token=`, `psk=`, `credentials=`, credentials in URLs, PEM key blocks and the values of environment variables named like `*PASS*`, `*TOKEN*`, `*KEY*` are replaced by `***`.
- **Not excluded:** the report contains hostname, IP addresses, user count, package sources, disk UUIDs and service names. Look through it before handing it on; the file has mode 0600.

## Limits
- Built for Debian/Fedora with GNU tools and bash; Alpine/BusyBox is not verified.
- Each command has a 30 s limit and at most 200 kB of output.
- Self-test: `scripts/test_bestand.sh` (local; containers only with a locally present `debian:13` or `debian:12`).
