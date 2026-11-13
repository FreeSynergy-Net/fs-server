# shellcheck shell=bash
# shellcheck disable=SC2034,SC2013,SC2153
# Abschnitte: systemd, Pakete, Benutzer/SSH, Zeit, Virtualisierung, Verfahren (nur lesend).
# shellcheck source=00-lib.sh

sec_systemd() {
  begin_section systemd "systemd"
  rc systemctl "systemctl --failed --no-legend --no-pager"
  s_num failed_units "$(grep -c . <<<"$LAST_OUT" || true)"
  rc systemctl "systemctl list-units --type=service --state=running --no-legend --no-pager"
  s_num running_services "$(grep -c . <<<"$LAST_OUT" || true)"
  rc systemctl "systemctl list-unit-files --no-legend --no-pager | head -60"
  end_section
}

sec_packages() {
  local mgr=none count=""
  begin_section packages "Pakete und Paketquellen"
  if have dpkg; then
    mgr=apt
    rc dpkg "dpkg -l | grep -c '^ii'"
    count=$LAST_OUT
    rc - "ls -l /etc/apt/sources.list /etc/apt/sources.list.d 2>&1; cat /etc/apt/sources.list /etc/apt/sources.list.d/*.list /etc/apt/sources.list.d/*.sources 2>/dev/null; true"
  elif have rpm; then
    mgr=dnf
    rc rpm "rpm -qa | wc -l"
    count=$LAST_OUT
    rc - "ls -l /etc/yum.repos.d; grep -hvE '^(#|$)' /etc/yum.repos.d/*.repo 2>/dev/null | grep -E '^(\\[|name|baseurl|metalink|mirrorlist|enabled)' || true"
  else
    skip "dpkg -l / rpm -qa" "weder dpkg noch rpm vorhanden"
  fi
  s_str package_manager "$mgr"
  s_num package_count "$count"
  end_section
}

sec_users() {
  local n
  begin_section users_ssh "Benutzer und SSH"
  rc - "awk -F: '\$7 !~ /(nologin|false|sync|shutdown|halt)\$/ && \$7 != \"\" {n++} END{print n+0}' /etc/passwd"
  n=$LAST_OUT
  s_num login_users "$n"
  rc - "id -un; id -u"
  s_bool running_as_root "$([[ $(id -u) == 0 ]] && echo 1 || echo 0)"
  rc - "ls -l /etc/ssh /root/.ssh /home/*/.ssh 2>&1 | awk '{print \$1, \$3, \$4, \$NF}'"
  rc - "grep -hiE '^[[:space:]]*(PermitRootLogin|PasswordAuthentication)[[:space:]]' /etc/ssh/sshd_config /etc/ssh/sshd_config.d/*.conf 2>/dev/null || true"
  s_str sshd_PermitRootLogin "$(awk 'tolower($1)=="permitrootlogin"{v=$2} END{print v}' <<<"$LAST_OUT")"
  s_str sshd_PasswordAuthentication "$(awk 'tolower($1)=="passwordauthentication"{v=$2} END{print v}' <<<"$LAST_OUT")"
  # leer = nicht gesetzt (Standardwert des sshd gilt) oder Datei nicht lesbar
  end_section
}

sec_time() {
  begin_section time "Zeit und Zone"
  rc timedatectl "timedatectl"
  s_str timezone "$(sed -n 's/^ *Time zone: *\([^ ]*\).*/\1/p' <<<"$LAST_OUT")"
  rc date "date -u +%Y-%m-%dT%H:%M:%SZ"
  end_section
}

sec_virt() {
  begin_section virt "Container und Virtualisierung"
  rc systemd-detect-virt "systemd-detect-virt || true"
  s_str virtualization "$LAST_OUT"
  rc podman "podman --version"
  s_bool podman "$(have podman && echo 1 || echo 0)"
  rc docker "docker --version"
  s_bool docker "$(have docker && echo 1 || echo 0)"
  end_section
}

sec_methods() {
  local kx=0 pkg=0 cloud=0
  begin_section methods "Unterstuetzte Verfahren (kexec, Platz, Cloud-Init)"
  have kexec && kx=1
  rc - "command -v kexec || echo 'kexec nicht im Pfad'"
  if have dpkg; then rc dpkg "dpkg -s kexec-tools 2>&1 | head -3 || true"
  elif have rpm; then rc rpm "rpm -q kexec-tools 2>&1 || true"; fi
  [[ $LAST_OUT == *"install ok installed"* || $LAST_OUT == kexec-tools-* ]] && pkg=1
  rc - "ls -l /sys/kernel/kexec_loaded /proc/sys/kernel/kexec_load_disabled 2>&1; cat /proc/sys/kernel/kexec_load_disabled 2>&1 || true"
  rc df "df -Pm /boot"
  s_num boot_free_mb "$(awk 'NR==2{print $4}' <<<"$LAST_OUT")"
  rc - "grep -E '^(MemTotal):' /proc/meminfo"
  have cloud-init && cloud=1
  [[ -d /var/lib/cloud ]] && cloud=1
  rc - "command -v cloud-init; ls -d /var/lib/cloud /etc/cloud 2>&1 || true"
  s_bool kexec_tool "$kx"
  s_bool kexec_tools_package "$pkg"
  s_bool cloud_init "$cloud"
  end_section
}
