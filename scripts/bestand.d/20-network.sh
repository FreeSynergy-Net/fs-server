# shellcheck shell=bash
# shellcheck disable=SC2034,SC2013,SC2153
# Abschnitte: Netz, Ports, Firewall, Domain/Name (nur lesend).
# shellcheck source=00-lib.sh

NET_CHECK=0
LOCAL_IPS=""

sec_network() {
  begin_section network "Netz"
  rc ip "ip -br a"
  # LOCAL_IPS nur intern (unmaskiert) fuer den Vergleich; in den Bericht gehen nur maskierte Werte.
  LOCAL_IPS=$(awk '{for(i=3;i<=NF;i++){sub(/\/.*/,"",$i); print $i}}' <<<"$LAST_RAW" | tr '\n' ' ')
  s_raw addresses "[$(awk '{for(i=3;i<=NF;i++){sub(/\/.*/,"",$i); printf "\"%s\",", $i}}' <<<"$LAST_OUT" | sed 's/,$//')]"
  rc ip "ip -br link"
  rc ip "ip r"
  rc ip "ip -6 r"
  rc resolvectl "resolvectl status"
  rcf /etc/resolv.conf
  if ((NET_CHECK)); then
    rc getent "getent ahosts deb.debian.org || echo keine-aufloesung"
    rc - "timeout 5 bash -c 'exec 3<>/dev/tcp/deb.debian.org/443' 2>/dev/null && echo tcp-443-ok || echo tcp-443-nicht-erreichbar"
    s_bool net_outbound "$([[ $LAST_OUT == *tcp-443-ok* ]] && echo 1 || echo 0)"
  else
    skip "Erreichbarkeit nach aussen" "nur mit --net-check"
    s_raw net_outbound null
  fi
  end_section
}

sec_ports() {
  begin_section ports "Offene Ports / Listener"
  rc ss "ss -tulpn"
  s_num listener_count "$(awk 'NR>1 && /LISTEN|UNCONN/{n++} END{print n+0}' <<<"$LAST_OUT")"
  s_raw listen_ports "[$(awk 'NR>1{n=split($5,a,":"); print a[n]}' <<<"$LAST_OUT" | grep -E '^[0-9]+$' | sort -un | paste -sd, - || true)]"
  end_section
}

sec_firewall() {
  local kind=none
  begin_section firewall "Firewall (nur lesen)"
  rc nft "nft list ruleset"
  [[ $LAST_ST == ok && -n $LAST_OUT ]] && kind=nftables
  rc iptables "iptables -S"
  [[ $kind == none && $LAST_ST == ok && $(wc -l <<<"$LAST_OUT") -gt 3 ]] && kind=iptables
  rc ufw "ufw status"
  [[ $LAST_OUT == *"Status: active"* ]] && kind=ufw
  rc firewall-cmd "firewall-cmd --state"
  [[ $LAST_OUT == running* ]] && kind=firewalld
  s_str firewall "$kind"
  end_section
}

sec_domain() {
  local h f fq=0 self=null
  begin_section domain "Hostname, FQDN, Domain"
  rc hostname "hostname"
  h=$LAST_OUT
  rc hostname "hostname -f"
  f=$LAST_OUT
  [[ $f == *.* ]] && fq=1
  rc - "grep -vE '^[[:space:]]*(#|$)' /etc/hosts"
  s_str hostname "$h"
  s_str fqdn "$f"
  if ((NET_CHECK && fq)); then
    rc getent "getent ahosts '$f' || echo keine-aufloesung"
    self=false
    local ip
    for ip in $(awk '{print $1}' <<<"$LAST_RAW" | sort -u); do
      [[ " $LOCAL_IPS " == *" $ip "* ]] && self=true
    done
    s_raw fqdn_resolves_to_self "$self"
  else
    skip "Aufloesung des FQDN" "nur mit --net-check und FQDN mit Punkt"
    s_raw fqdn_resolves_to_self null
  fi
  s_bool fqdn_has_dot "$fq"
  # Domain ja = FQDN mit Punkt UND (Aufloesung zeigt auf eigene IP); ohne --net-check "unbekannt".
  if ((!fq)); then s_str domain no
  elif [[ $self == true ]]; then s_str domain yes
  elif [[ $self == false ]]; then s_str domain no
  else s_str domain unknown; fi
  end_section
}
