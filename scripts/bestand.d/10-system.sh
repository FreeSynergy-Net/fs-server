# shellcheck shell=bash
# shellcheck disable=SC2034,SC2013,SC2153
# Abschnitte: OS, Boot, Speicher, Prozessor (nur lesend).
# shellcheck source=00-lib.sh

sec_os() {
  begin_section os "OS, Version, Kernel"
  rcf /etc/os-release
  local osr=$LAST_OUT
  rc uname "uname -a"
  rc uname "uname -m"
  local arch=$LAST_OUT
  rc uname "uname -r"
  s_str os_id "$(sed -n 's/^ID=//p' <<<"$osr" | tr -d '"' | head -1)"
  s_str os_version "$(sed -n 's/^VERSION_ID=//p' <<<"$osr" | tr -d '"' | head -1)"
  s_str os_pretty_name "$(sed -n 's/^PRETTY_NAME=//p' <<<"$osr" | tr -d '"' | head -1)"
  s_str arch "$arch"
  s_str kernel "$LAST_OUT"
  end_section
}

sec_boot() {
  local uefi=0
  begin_section boot "Boot-Modus (UEFI/BIOS)"
  [[ -d /sys/firmware/efi ]] && uefi=1
  rc test "if [ -d /sys/firmware/efi ]; then echo UEFI; else echo BIOS; fi"
  s_str boot_mode "$LAST_OUT"
  if ((uefi)); then
    rc efibootmgr "efibootmgr -v"
    rc findmnt "findmnt -rn -o TARGET,SOURCE,FSTYPE | grep -E '^(/boot/efi|/efi|/boot) ' || true"
    s_str esp_mount "$(awk '$1=="/boot/efi"||$1=="/efi"{print $1; exit}' <<<"$LAST_OUT")"
  else
    skip "efibootmgr -v" "BIOS-Start: keine EFI-Variablen"
    s_str esp_mount ""
  fi
  rc - "cat /proc/cmdline"
  end_section
}

sec_disks() {
  local line n=0 first=1 name size type rota tran pt
  local disks="" pts=""
  begin_section disks "Platten"
  rc lsblk "lsblk -o NAME,SIZE,TYPE,FSTYPE,MOUNTPOINTS,PTTYPE,ROTA,TRAN,MODEL"
  rc lsblk "lsblk -J -o NAME,PATH,SIZE,TYPE,FSTYPE,FSVER,LABEL,UUID,PARTUUID,PTTYPE,MOUNTPOINTS,ROTA,TRAN,MODEL,RO,RM"
  rc lsblk "lsblk -dnb -o NAME,SIZE,TYPE,ROTA,TRAN,PTTYPE -P"
  while IFS= read -r line; do
    [[ $line =~ NAME=\"([^\"]*)\"\ SIZE=\"([^\"]*)\"\ TYPE=\"([^\"]*)\"\ ROTA=\"([^\"]*)\"\ TRAN=\"([^\"]*)\"\ PTTYPE=\"([^\"]*)\" ]] || continue
    name=${BASH_REMATCH[1]} size=${BASH_REMATCH[2]} type=${BASH_REMATCH[3]}
    rota=${BASH_REMATCH[4]} tran=${BASH_REMATCH[5]} pt=${BASH_REMATCH[6]}
    [[ $type == disk && $name != zram* && $name != loop* && $name != ram* ]] || continue
    [[ $name == nvme* && -z $tran ]] && tran=nvme
    ((first)) || disks+=,
    first=0 n=$((n + 1))
    disks+="{\"name\":$(jstr "$name"),\"size_bytes\":${size:-0},\"rotational\":$([[ $rota == 1 ]] && echo true || echo false),\"transport\":$(jstr "$tran"),\"partition_table\":$(jstr "$pt")}"
    [[ -n $pt && " $pts " != *" $pt "* ]] && pts+=" $pt"
  done <<<"$LAST_OUT"
  s_raw disks "[$disks]"
  s_num disk_count "$n"
  s_str partition_tables "${pts# }"
  rc blkid "blkid || true"
  rc smartctl "smartctl --scan"
  if have smartctl; then
    for name in $(awk '{print $1}' <<<"$LAST_OUT"); do
      [[ $name == /dev/* ]] && rc smartctl "smartctl -H -i $name"
    done
  fi
  end_section
}

sec_raid() {
  local arrays=0 dev
  begin_section raid "RAID (mdadm)"
  rcf /proc/mdstat
  [[ $LAST_ST == ok ]] && arrays=$(grep -c '^md[0-9]' <<<"$LAST_OUT" || true)
  rc mdadm "mdadm --detail --scan"
  if have mdadm; then
    for dev in $(awk '/^ARRAY/{print $2}' <<<"$LAST_OUT"); do
      rc mdadm "mdadm --detail $dev"
    done
  fi
  s_num raid_arrays "$arrays"
  end_section
}

sec_fs() {
  begin_section filesystems "Dateisysteme"
  rc findmnt "findmnt"
  rc df "df -hT"
  rcf /etc/fstab
  rc findmnt "findmnt -n -o FSTYPE /"
  s_str root_fstype "$LAST_OUT"
  end_section
  begin_section lvm "LVM"
  rc pvs "pvs"
  rc vgs "vgs"
  rc lvs "lvs"
  s_bool lvm_present "$([[ $LAST_ST == ok && -n $LAST_OUT ]] && echo 1 || echo 0)"
  end_section
  begin_section zfs "ZFS"
  rc zpool "zpool list"
  rc zpool "zpool status"
  rc zfs "zfs list"
  s_bool zfs_present "$(have zpool && echo 1 || echo 0)"
  end_section
  begin_section btrfs "btrfs"
  rc btrfs "btrfs filesystem show"
  s_bool btrfs_tool "$(have btrfs && echo 1 || echo 0)"
  end_section
}

sec_memory() {
  begin_section memory "Swap, Speicher, Prozessor"
  rc swapon "swapon --show"
  rcf /proc/swaps
  rc free "free -m"
  rc - "grep -E '^(MemTotal|MemAvailable|SwapTotal|SwapFree|HugePages_Total):' /proc/meminfo"
  s_num ram_mb "$(awk '/^MemTotal/{printf "%d",$2/1024}' <<<"$LAST_OUT")"
  s_num swap_mb "$(awk '/^SwapTotal/{printf "%d",$2/1024}' <<<"$LAST_OUT")"
  rc lscpu "lscpu"
  s_num cpu_count "$(awk -F: '/^CPU\(s\):/{gsub(/ /,"",$2); print $2}' <<<"$LAST_OUT")"
  end_section
}
