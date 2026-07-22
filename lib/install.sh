# shellcheck shell=bash
# lib/install.sh — validation, summary, and execution
# NOTE: passwords live in USER_PASSES[] in RAM. Never add `set -x` or
# dump state to disk while debugging this file.

MNT="/mnt"
LOG="/tmp/cgos-install.log"
STEP_TOTAL=8

# ─── Helpers ──────────────────────────────────────────────────────
part_prefix() {
  if [[ $DISK =~ nvme|mmcblk|loop ]]; then echo "${DISK}p"; else echo "$DISK"; fi
}

pause() {
  gum style --foreground "$MUTED" "Press any key..."
  read -rsn1
}

# ─── Validation ───────────────────────────────────────────────────
validate() {
  local missing=()
  [[ -z ${DISK:-} ]]       && missing+=("target disk")
  [[ -z ${FS_KEY:-} ]]     && missing+=("filesystem")
  [[ -z ${BOOTLOADER:-} ]] && missing+=("bootloader")
  [[ -z ${GPU_KEY:-} ]]    && missing+=("GPU driver")
  [[ -z ${TIMEZONE:-} ]]   && missing+=("timezone")
  [[ -z ${LOCALE:-} ]]     && missing+=("locale")
  [[ -z ${KEYMAP:-} ]]     && missing+=("keymap")
  [[ -z ${HOSTNAME_:-} ]]  && missing+=("hostname")
  (( ${#USER_NAMES[@]} == 0 )) && missing+=("at least one user")
  [[ ${PART_MODE:-auto} == manual && -z ${ROOT_PART:-} ]] && missing+=("root partition")
  [[ ${PART_MODE:-auto} == manual && -z ${BOOT_PART:-} ]] && missing+=("boot/EFI partition")

  if (( ${#missing[@]} )); then
    clear
    gum style --border normal --border-foreground "$DANGER" \
      --foreground "$TEXT" --padding "1 2" --width 56 \
      "$(gum style --foreground "$DANGER" 'Not ready to install')" "" \
      "Still needed:" "$(printf '  • %s\n' "${missing[@]}")"
    pause
    return 1
  fi

  if ! ping -c1 -W3 archlinux.org &>/dev/null; then
    gum style --foreground "$DANGER" "No internet connection. Configure networking first."
    pause
    return 1
  fi
  return 0
}

# Configure repos in the LIVE environment's pacman.conf. Runs before
# validate_pkgs so -Sp resolves multilib and [cgos] packages; do_base
# later copies this pacman.conf onto the installed system.
prep_host_repos() {
  if [[ $GPU_KEY != vm ]]; then
    grep -q '^\[multilib\]' /etc/pacman.conf || \
      printf '\n[multilib]\nInclude = /etc/pacman.d/mirrorlist\n' >> /etc/pacman.conf
  fi

  grep -q '^\[cgos\]' /etc/pacman.conf || cat >> /etc/pacman.conf <<'CGOSREPO'

[cgos]
SigLevel = Never
Server = https://cgos-repo.canadian-gamer.com/x86_64
Server = https://cgos-repo-cd5cb0.gitlab.io/x86_64
CGOSREPO

  gum spin --spinner meter --title "Syncing package databases..." -- \
    pacman -Sy --noconfirm || {
    gum style --foreground "$DANGER" \
      "Failed to sync package databases — check network and [cgos] repo URLs."
    pause
    return 1
  }
  return 0
}

validate_pkgs() {
  build_pkglist
  local unknown
  unknown=$(pacman -Sp "${PKGS[@]}" 2>&1 >/dev/null | grep -oP 'target not found: \K.*' || true)
  if [[ -n $unknown ]]; then
    gum style --foreground "$DANGER" --border normal --border-foreground "$DANGER" \
      --padding "1 2" --width 56 "Unknown packages:" "$unknown"
    pause
    return 1
  fi
  return 0
}

# ─── Summary ──────────────────────────────────────────────────────
summary() {
  local net_desc root_desc
  case "${NET_MODE:-skip}" in
    copy) net_desc="copy '$WIFI_SSID' from ISO" ;;
    wifi) net_desc="WiFi: $WIFI_SSID" ;;
    *)    net_desc="wired / DHCP" ;;
  esac
  root_desc="${ROOT_PART:-<to be created>}"

  clear
  gum style --border double --border-foreground "$BLUE_MID" \
    --foreground "$TEXT" --padding "1 3" --width 62 \
    "$(gum style --foreground "$BLUE" 'Installation Summary')" "" \
    "Disk          $DISK  (${PART_MODE:-auto})" \
    "Firmware      $($UEFI && echo 'UEFI / GPT' || echo 'BIOS / MBR')" \
    "Root          $root_desc  ($FS_KEY)" \
    "Boot/EFI      ${BOOT_PART:-<to be created>}" \
    "Home          ${HOME_PART:-on root}" \
    "Swap          ${SWAP_PART:-none}" \
    "" \
    "Hostname      $HOSTNAME_" \
    "Users         $(IFS=,; echo "${USER_NAMES[*]}")" \
    "Root login    same password as ${USER_NAMES[0]}" \
    "Timezone      $TIMEZONE" \
    "Locale        $LOCALE" \
    "Keymap        $KEYMAP" \
    "" \
    "Desktop       $DE_KEY" \
    "GPU           $GPU_KEY" \
    "Bootloader    $BOOTLOADER" \
    "Network       $net_desc"
}

# ─── Step runner ──────────────────────────────────────────────────
# Uses process substitution, NOT a pipe — a pipeline would run the
# command in a subshell and discard the variables it sets.
STEP_N=0

step() {
  local desc=$1; shift
  STEP_N=$(( STEP_N + 1 ))
  clear
  gum style --border normal --border-foreground "$BLUE_MID" \
    --foreground "$BLUE" --padding "0 2" --width 62 \
    "[$STEP_N/$STEP_TOTAL]  $desc"
  echo
  echo "=== [$STEP_N/$STEP_TOTAL] $desc ===" >> "$LOG"

  "$@" > >(tee -a "$LOG") 2>&1
  local rc=$?
  wait 2>/dev/null

  if (( rc )); then
    echo
    gum style --foreground "$DANGER" --border normal --border-foreground "$DANGER" \
      --padding "1 2" --width 56 "FAILED (exit $rc)" "$desc" "" "Log: $LOG"
    if gum confirm "View the log?" --affirmative "View" --negative "Return to menu"; then
      gum pager < "$LOG"
    fi
    return "$rc"
  fi
  return 0
}


do_partition() {
  local PP; PP=$(part_prefix)

  if [[ ${PART_MODE:-auto} == manual ]]; then
    return 0   # partitions already created and assigned in partition.sh
  fi

  DESTRUCTIVE_DONE=1
  wipefs -af "$DISK"
  sgdisk -Z "$DISK" 2>/dev/null || true

  if $UEFI; then
    local args=(-n 1:0:+512M -t 1:ef00 -c 1:EFI) n=2
    BOOT_PART="${PP}1"

    if (( ${SWAP_GIB:-0} > 0 )); then
      args+=(-n "$n:0:+${SWAP_GIB}G" -t "$n:8200" -c "$n:swap")
      SWAP_PART="${PP}${n}"; (( n++ ))
    fi

    if [[ -n ${HOME_GIB:-} ]]; then
      args+=(-n "$n:0:+${ROOT_GIB:-30}G" -t "$n:8300" -c "$n:root")
      ROOT_PART="${PP}${n}"; (( n++ ))
      if (( HOME_GIB > 0 )); then
        args+=(-n "$n:0:+${HOME_GIB}G" -t "$n:8300" -c "$n:home")
      else
        args+=(-n "$n:0:0" -t "$n:8300" -c "$n:home")
      fi
      HOME_PART="${PP}${n}"
    else
      args+=(-n "$n:0:0" -t "$n:8300" -c "$n:root")
      ROOT_PART="${PP}${n}"
    fi

    sgdisk "${args[@]}" "$DISK" || return 1
  else
    parted -s "$DISK" mklabel msdos || return 1
    parted -s "$DISK" mkpart primary ext4 1MiB 513MiB
    parted -s "$DISK" set 1 boot on
    BOOT_PART="${PP}1"
    local cur=513 n=2 end

    if (( ${SWAP_GIB:-0} > 0 )); then
      end=$(( cur + SWAP_GIB * 1024 ))
      parted -s "$DISK" mkpart primary linux-swap "${cur}MiB" "${end}MiB"
      SWAP_PART="${PP}${n}"; cur=$end; (( n++ ))
    fi

    if [[ -n ${HOME_GIB:-} ]]; then
      end=$(( cur + ${ROOT_GIB:-30} * 1024 ))
      parted -s "$DISK" mkpart primary ext4 "${cur}MiB" "${end}MiB"
      ROOT_PART="${PP}${n}"; cur=$end; (( n++ ))
      if (( HOME_GIB > 0 )); then
        parted -s "$DISK" mkpart primary ext4 "${cur}MiB" "$(( cur + HOME_GIB * 1024 ))MiB"
      else
        parted -s "$DISK" mkpart primary ext4 "${cur}MiB" 100%
      fi
      HOME_PART="${PP}${n}"
    else
      parted -s "$DISK" mkpart primary ext4 "${cur}MiB" 100%
      ROOT_PART="${PP}${n}"
    fi
  fi

  partprobe "$DISK"; sleep 1
  [[ -b $ROOT_PART && -b $BOOT_PART ]] || { echo "Partitions did not appear."; return 1; }
  return 0
}

do_format() {
  # Guard every mkfs target — in manual mode these come from user selection,
  # not from do_partition's own verified output.
  [[ -b $BOOT_PART && -b $ROOT_PART ]] || { echo "Not a block device: boot='$BOOT_PART' root='$ROOT_PART'"; return 1; }
  if [[ -n ${SWAP_PART:-} && ! -b $SWAP_PART ]]; then echo "Not a block device: swap='$SWAP_PART'"; return 1; fi
  if [[ -n ${HOME_PART:-} && ! -b $HOME_PART ]]; then echo "Not a block device: home='$HOME_PART'"; return 1; fi

  DESTRUCTIVE_DONE=1

  if $UEFI; then
    mkfs.fat -F32 -n EFI "$BOOT_PART" || return 1
  else
    mkfs.ext4 -qF -L boot "$BOOT_PART" || return 1
  fi

  case "$FS_KEY" in
    ext4)  mkfs.ext4 -qF -L root "$ROOT_PART" || return 1 ;;
    btrfs) mkfs.btrfs -qf -L root "$ROOT_PART" || return 1 ;;
    xfs)   mkfs.xfs -f -L root "$ROOT_PART" || return 1 ;;
    *)     echo "Unknown filesystem: '$FS_KEY'"; return 1 ;;
  esac

  if [[ -n ${SWAP_PART:-} ]]; then
    mkswap -L swap "$SWAP_PART" || return 1
    swapon "$SWAP_PART" || return 1
  fi

  if [[ -n ${HOME_PART:-} ]]; then
    case "$FS_KEY" in
      ext4)  mkfs.ext4 -qF -L home "$HOME_PART" || return 1 ;;
      btrfs) mkfs.btrfs -qf -L home "$HOME_PART" || return 1 ;;
      xfs)   mkfs.xfs -f -L home "$HOME_PART" || return 1 ;;
      *)     echo "Unknown filesystem: '$FS_KEY'"; return 1 ;;
    esac
  fi
  return 0
}

do_mount() {
  local opts="noatime,compress=zstd:3,space_cache=v2"

  if [[ $FS_KEY == btrfs ]]; then
    mount "$ROOT_PART" "$MNT" || return 1
    btrfs subvolume create "$MNT/@" >/dev/null || return 1
    if [[ -z ${HOME_PART:-} ]]; then
      btrfs subvolume create "$MNT/@home" >/dev/null || return 1
    fi
    umount "$MNT"
    mount -o "$opts,subvol=@" "$ROOT_PART" "$MNT" || return 1
    if [[ -z ${HOME_PART:-} ]]; then
      mkdir -p "$MNT/home"
      mount -o "$opts,subvol=@home" "$ROOT_PART" "$MNT/home" || return 1
    fi
  else
    mount "$ROOT_PART" "$MNT" || return 1
  fi

  if [[ -n ${HOME_PART:-} ]]; then
    mkdir -p "$MNT/home"
    if [[ $FS_KEY == btrfs ]]; then
      mount -o "$opts" "$HOME_PART" "$MNT/home" || return 1
    else
      mount "$HOME_PART" "$MNT/home" || return 1
    fi
  fi

  mkdir -p "$MNT/boot"
  mount "$BOOT_PART" "$MNT/boot" || return 1

  mountpoint -q "$MNT" || return 1
  return 0
}


do_base() {
  mountpoint -q "$MNT" || { echo "$MNT not mounted — aborting."; return 1; }

  # repos already configured by prep_host_repos before the confirm
  sed -i 's/^#\?ParallelDownloads.*/ParallelDownloads = 5/' /etc/pacman.conf
  pacman -Sy --noconfirm || return 1

  build_pkglist
  echo "Packages: ${PKGS[*]}"
  pacstrap -K "$MNT" "${PKGS[@]}" || return 1

  # CGOS identity — written explicitly so installs are branded no matter
  # which ISO ran the installer. /etc/os-release is a symlink to the
  # pacman-owned /usr/lib/os-release; replace it with a regular file,
  # which takes precedence per os-release(5).
  rm -f "$MNT/etc/os-release"
  cat > "$MNT/etc/os-release" <<'OSREL'
NAME=CGOS
PRETTY_NAME="CGOS (Canadian Gamer OS)"
ID=cgos
ID_LIKE=arch
BUILD_ID=rolling
ANSI_COLOR="38;2;160;130;255"
HOME_URL="https://canadian-gamer.com"
LOGO=cgos-hello
OSREL

  cp /etc/pacman.conf "$MNT/etc/pacman.conf"

  genfstab -U "$MNT" >> "$MNT/etc/fstab"
  grep -q 'UUID=' "$MNT/etc/fstab" || { echo "genfstab produced nothing usable."; return 1; }
  return 0
}

write_nm_conn() {
  local fn=${WIFI_SSID//\//_}   # SSIDs may contain '/', filenames may not
  cat > "$1/$fn.nmconnection" <<NMEOF
[connection]
id=$WIFI_SSID
type=wifi
autoconnect=true

[wifi]
mode=infrastructure
ssid=$WIFI_SSID

[wifi-security]
key-mgmt=wpa-psk
psk=$WIFI_PASS

[ipv4]
method=auto

[ipv6]
method=auto
NMEOF
}

do_network_files() {
  local target="$MNT/etc/NetworkManager/system-connections"
  mkdir -p "$target"

  case "${NET_MODE:-skip}" in
    copy)
      if [[ -f "/var/lib/iwd/$WIFI_SSID.psk" ]]; then
        WIFI_PASS=$(grep -oP '^Passphrase=\K.*' "/var/lib/iwd/$WIFI_SSID.psk" || true)
        if [[ -z $WIFI_PASS ]]; then
          mkdir -p "$MNT/var/lib/iwd"
          cp "/var/lib/iwd/$WIFI_SSID.psk" "$MNT/var/lib/iwd/" 2>/dev/null || true
        else
          write_nm_conn "$target"
        fi
      elif [[ -f "/etc/NetworkManager/system-connections/$WIFI_SSID.nmconnection" ]]; then
        cp "/etc/NetworkManager/system-connections/$WIFI_SSID.nmconnection" "$target/"
      fi
      ;;
    wifi) write_nm_conn "$target" ;;
  esac
  chmod 600 "$target"/*.nmconnection 2>/dev/null || true
  return 0
}

do_configure() {
  local i rc
  # NOTE: must NOT live under $MNT/tmp — arch-chroot mounts a fresh tmpfs
  # over /tmp inside the chroot, which would shadow the file.
  install -m600 /dev/null "$MNT/root/cgos-users"
  for i in "${!USER_NAMES[@]}"; do
    printf '%s\t%s\t%s\n' "${USER_NAMES[i]}" "${USER_PASSES[i]}" "${USER_SUDO[i]}" \
      >> "$MNT/root/cgos-users"
  done

  arch-chroot "$MNT" /bin/bash -s <<CHROOT
set -e

ln -sf "/usr/share/zoneinfo/$TIMEZONE" /etc/localtime
hwclock --systohc

sed -i "s/^#\s*\($LOCALE\s\+UTF-8\)/\1/" /etc/locale.gen
locale-gen
printf 'LANG=%s\n' "$LOCALE" > /etc/locale.conf
printf 'KEYMAP=%s\n' "$KEYMAP" > /etc/vconsole.conf

printf '%s\n' "$HOSTNAME_" > /etc/hostname
cat > /etc/hosts <<HOSTS
127.0.0.1   localhost
::1         localhost
127.0.1.1   $HOSTNAME_.localdomain $HOSTNAME_
HOSTS

first=1
while IFS=\$'\t' read -r name pass sudoflag; do
  useradd -m -G wheel -s /bin/bash "\$name"
  printf '%s:%s\n' "\$name" "\$pass" | chpasswd
  if [ "\$first" -eq 1 ]; then
    printf 'root:%s\n' "\$pass" | chpasswd
    first=0
  elif [ "\$sudoflag" != "yes" ]; then
    gpasswd -d "\$name" wheel >/dev/null
  fi
done < /root/cgos-users
unset name pass sudoflag

printf '%%wheel ALL=(ALL:ALL) ALL\n' > /etc/sudoers.d/wheel
chmod 440 /etc/sudoers.d/wheel

systemctl enable NetworkManager

if [ "$DE_KEY" != "minimal" ]; then
  systemctl enable sddm
fi

if [ "$DE_KEY" = "hyprland" ] && [ "$GPU_KEY" = "nvidia" ]; then
  sed -i 's/^MODULES=()/MODULES=(nvidia nvidia_modeset nvidia_uvm nvidia_drm)/' /etc/mkinitcpio.conf
  mkinitcpio -P
fi
CHROOT

  rc=$?
  shred -u "$MNT/root/cgos-users" 2>/dev/null || rm -f "$MNT/root/cgos-users"
  return $rc
}

do_bootloader() {
  local rootopts partuuid
  partuuid=$(blkid -s PARTUUID -o value "$ROOT_PART")
  [[ -z $partuuid ]] && { echo "Could not read PARTUUID for $ROOT_PART"; return 1; }

  rootopts="root=PARTUUID=$partuuid rw"
  [[ $FS_KEY == btrfs ]] && rootopts+=" rootflags=subvol=@"
  [[ $DE_KEY == hyprland && $GPU_KEY == nvidia ]] && rootopts+=" nvidia_drm.modeset=1"

  if [[ $BOOTLOADER == systemd-boot ]]; then
    arch-chroot "$MNT" bootctl install || return 1
    mkdir -p "$MNT/boot/loader/entries"
    cat > "$MNT/boot/loader/loader.conf" <<LOADER
default cgos.conf
timeout 5
console-mode max
editor no
LOADER
    cat > "$MNT/boot/loader/entries/cgos.conf" <<ENTRY
title   Canadian Gamer OS
linux   /vmlinuz-linux
initrd  /initramfs-linux.img
options $rootopts
ENTRY
    cat > "$MNT/boot/loader/entries/cgos-fallback.conf" <<ENTRY
title   Canadian Gamer OS (fallback)
linux   /vmlinuz-linux
initrd  /initramfs-linux-fallback.img
options $rootopts
ENTRY
  else
    if $UEFI; then
      arch-chroot "$MNT" grub-install --target=x86_64-efi --efi-directory=/boot --bootloader-id=CGOS || return 1
    else
      arch-chroot "$MNT" grub-install --target=i386-pc "$DISK" || return 1
    fi
    arch-chroot "$MNT" grub-mkconfig -o /boot/grub/grub.cfg || return 1
  fi
  return 0
}



teardown() {
  [[ -n ${SWAP_PART:-} ]] && swapoff "$SWAP_PART" 2>/dev/null
  umount -R "$MNT" 2>/dev/null
  return 0
}

post_install() {
  cp "$LOG" "$MNT/var/log/cgos-install.log" 2>/dev/null || true
  clear
  gum style --border double --border-foreground "$BLUE_MID" \
    --foreground "$TEXT" --padding "1 3" --width 56 \
    "$(gum style --foreground "$BLUE" 'Installation complete')" "" \
    "Target    $DISK" \
    "Users     $(IFS=,; echo "${USER_NAMES[*]}")" \
    "Desktop   $DE_KEY"
  echo

  local action
  action=$(gum choose --header "What now?" \
    --header.foreground "$BLUE" \
    --cursor.foreground "$BLUE_HI" \
    --selected.foreground "$BLUE_HI" \
    "Reboot — remove install media first" \
    "Chroot into the new system" \
    "Drop to a shell")

  case "$action" in
    "Chroot"*) clear; echo "Type 'exit' when done."; arch-chroot "$MNT"; teardown ;;
    "Reboot"*) teardown; reboot ;;
    *)         teardown; clear; echo "Done. Reboot when ready." ;;
  esac
}

# ─── Entry point ──────────────────────────────────────────────────
if [[ ${DESTRUCTIVE_DONE:-0} == 1 ]]; then
  gum style --foreground "$DANGER" --border normal --border-foreground "$DANGER" \
    --padding "1 2" --width 56 \
    "$DISK has already been modified by a previous run." "" \
    "Re-running will repartition and reformat it."
  gum confirm --default=false --selected.background "$DANGER" \
    --affirmative "Continue anyway" --negative "Back" "Proceed?" || return 0
fi

validate || return 1
prep_host_repos || return 1
validate_pkgs || return 1
summary
echo
gum confirm --default=false \
  --selected.background "$DANGER" \
  --affirmative "INSTALL — ERASE $DISK" --negative "Cancel" \
  "Everything on $DISK will be destroyed. Continue?" || return 0

teardown   # clear any mounts/swap left over from a previous failed attempt
: > "$LOG"
STEP_N=0

step "Partitioning $DISK"            do_partition     || return 1
step "Creating filesystems"          do_format        || return 1
step "Mounting"                      do_mount         || return 1
step "Installing base system"        do_base          || return 1
step "Writing network configuration" do_network_files || return 1
step "Configuring system"            do_configure     || return 1
step "Installing $BOOTLOADER"        do_bootloader    || return 1
step "Finishing up"                  sync             || return 1

post_install
return 0



