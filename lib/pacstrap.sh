# shellcheck shell=bash
# lib/pacstrap.sh — actions, called from install.sh

MNT="/mnt"
LOG="/tmp/cgos-install.log"

prep_host_pacman() {
  # lib32-* during pacstrap resolves against the HOST config
  if [[ $GPU_KEY != vm ]]; then
    grep -q '^\[multilib\]' /etc/pacman.conf || \
      printf '\n[multilib]\nInclude = /etc/pacman.d/mirrorlist\n' >> /etc/pacman.conf
  fi
  sed -i 's/^#\?ParallelDownloads.*/ParallelDownloads = 5/' /etc/pacman.conf
  pacman -Sy --noconfirm
}

rank_mirrors() {
  command -v reflector &>/dev/null || return 0
  [[ -n ${MIRROR_COUNTRY:-} ]] || return 0
  cp /etc/pacman.d/mirrorlist /etc/pacman.d/mirrorlist.bak
  reflector --country "$MIRROR_COUNTRY" --age 12 --protocol https \
    --sort rate --save /etc/pacman.d/mirrorlist 2>>"$LOG" \
    || cp /etc/pacman.d/mirrorlist.bak /etc/pacman.d/mirrorlist
}

do_pacstrap() {
  build_pkglist
  echo "Packages: ${PKGS[*]}" >> "$LOG"
  pacstrap -K "$MNT" "${PKGS[@]}" 2>&1 | tee -a "$LOG"
  return "${PIPESTATUS[0]}"
}

do_fstab() {
  genfstab -U "$MNT" >> "$MNT/etc/fstab"
  grep -q "$ROOT_PART\|UUID" "$MNT/etc/fstab" || return 1
}

copy_cgos_identity() {
  cp /etc/os-release   "$MNT/etc/os-release"
  cp /etc/pacman.conf  "$MNT/etc/pacman.conf"
  [[ -f /etc/lsb-release ]] && cp /etc/lsb-release "$MNT/etc/lsb-release"
  [[ -d /etc/pacman.d/cgos ]] && cp -r /etc/pacman.d/cgos "$MNT/etc/pacman.d/"
  return 0   # the [[ ]] && above must not decide this function's status
}
