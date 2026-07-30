#!/usr/bin/env bash
# Generates stub binaries so the installer can run without touching the system.
set -e
BIN="$(dirname "$(readlink -f "$0")")/bin"
rm -rf "$BIN"; mkdir -p "$BIN"

# Plain loggers: record invocation, succeed.
for c in wipefs sgdisk parted partprobe mkfs.fat mkfs.ext4 mkfs.btrfs mkfs.xfs \
         mkswap swapon swapoff umount useradd gpasswd hwclock locale-gen \
         systemctl mkinitcpio cfdisk loadkeys reboot sync sleep ln clear; do
  cat > "$BIN/$c" <<'EOF'
#!/usr/bin/env bash
echo "$(basename "$0") $*" >> "$CALLS"
exit 0
EOF
done
# ln must actually work (chroot script makes /etc/localtime symlink) - use real ln but log
cat > "$BIN/ln" <<'EOF'
#!/usr/bin/env bash
echo "ln $*" >> "$CALLS"
exec /usr/bin/ln "$@"
EOF

cat > "$BIN/mount" <<'EOF'
#!/usr/bin/env bash
echo "mount $*" >> "$CALLS"
exit 0
EOF
cat > "$BIN/mountpoint" <<'EOF'
#!/usr/bin/env bash
echo "mountpoint $*" >> "$CALLS"
exit 0
EOF
cat > "$BIN/btrfs" <<'EOF'
#!/usr/bin/env bash
echo "btrfs $*" >> "$CALLS"
[[ $1 == subvolume && $2 == create ]] && mkdir -p "$3"
exit 0
EOF
cat > "$BIN/ping" <<'EOF'
#!/usr/bin/env bash
echo "ping $*" >> "$CALLS"; exit 0
EOF
cat > "$BIN/pacman" <<'EOF'
#!/usr/bin/env bash
echo "pacman $*" >> "$CALLS"; exit 0
EOF
cat > "$BIN/pacstrap" <<'EOF'
#!/usr/bin/env bash
echo "pacstrap $*" >> "$CALLS"
# simulate base install: create target skeleton ($2 is the mountpoint after -K)
mkdir -p "$2"/etc "$2"/tmp "$2"/var/log "$2"/boot "$2"/var/lib "$2"/root
exit 0
EOF
cat > "$BIN/genfstab" <<'EOF'
#!/usr/bin/env bash
echo "genfstab $*" >> "$CALLS"
echo "UUID=FAKE-ROOT-UUID / btrfs rw,noatime,subvol=@ 0 0"
exit 0
EOF
cat > "$BIN/blkid" <<'EOF'
#!/usr/bin/env bash
echo "blkid $*" >> "$CALLS"
echo "FAKE-PARTUUID-1234"
exit 0
EOF
cat > "$BIN/shred" <<'EOF'
#!/usr/bin/env bash
echo "shred $*" >> "$CALLS"
[[ $1 == -u ]] && rm -f -- "${@: -1}"
exit 0
EOF
cat > "$BIN/lsblk" <<'EOF'
#!/usr/bin/env bash
echo "lsblk $*" >> "$CALLS"
case "$*" in
  "-dpno NAME,SIZE,MODEL")
    echo "/dev/fakedisk 100G FakeDisk" ;;
  -pno\ NAME,PARTTYPE*)
    d="${@: -1}"
    if [[ -n ${LSBLK_PARTTYPES:-} && -f $LSBLK_PARTTYPES ]]; then
      echo "$d "
      cat "$LSBLK_PARTTYPES"
    else
      echo "$d "
      echo "${d}1 c12a7328-f81f-11d2-ba4b-00a0c93ec93b"
      echo "${d}2 4f68bce3-e8cd-4db1-96e7-fbcaf984b709"
    fi ;;
  -pnro*)  # partition list: disk node first (real lsblk behavior), then parts
    d="${@: -1}"
    echo "$d 100G"
    echo "${d}1 512M vfat"
    echo "${d}2 99.5G" ;;
  *) echo "NAME SIZE"; echo "/dev/fakedisk 100G" ;;
esac
exit 0
EOF
cat > "$BIN/lspci" <<'EOF'
#!/usr/bin/env bash
echo "01:00.0 VGA compatible controller: Advanced Micro Devices, Inc. [AMD/ATI] Navi"
exit 0
EOF
cat > "$BIN/timedatectl" <<'EOF'
#!/usr/bin/env bash
[[ $1 == list-timezones ]] && printf '%s\n' America/Toronto America/New_York Europe/Berlin
exit 0
EOF
cat > "$BIN/localectl" <<'EOF'
#!/usr/bin/env bash
[[ $1 == list-keymaps ]] && printf '%s\n' us uk ca de
exit 0
EOF
cat > "$BIN/chpasswd" <<'EOF'
#!/usr/bin/env bash
echo "chpasswd $*" >> "$CALLS"
cat >> "$CAPTURE_DIR/chpasswd.captured"
exit 0
EOF
cat > "$BIN/arch-chroot" <<'EOF'
#!/usr/bin/env bash
mnt=$1; shift
case "${1:-}" in
  */bash)  # heredoc mode: capture the expanded script, then run it with stubs
    echo "arch-chroot $mnt bash-heredoc" >> "$CALLS"
    cat > "$CAPTURE_DIR/chroot-script.sh"
    # translate chroot file visibility. Real arch-chroot mounts a fresh
    # tmpfs over /tmp, so files staged at $mnt/tmp are INVISIBLE inside
    # the chroot — deliberately do not translate that path.
    cp "$mnt/root/cgos-users" /root/cgos-users 2>/dev/null || true
    bash "$CAPTURE_DIR/chroot-script.sh"; rc=$?
    rm -f /root/cgos-users
    exit $rc ;;
  "")  echo "arch-chroot $mnt (interactive)" >> "$CALLS"; exit 0 ;;
  *)   echo "arch-chroot $mnt $*" >> "$CALLS"; exit 0 ;;
esac
EOF
cat > "$BIN/gum" <<'EOF'
#!/usr/bin/env bash
cmd=$1; shift
pop() {
  local line
  IFS= read -r line < "$GUM_QUEUE" || { echo "POP[$cmd]: <QUEUE-EMPTY -> esc>" >> "$POPLOG"; exit 1; }
  sed -i '1d' "$GUM_QUEUE"
  echo "POP[$cmd]: $line" >> "$POPLOG"
  [[ $line == "<ESC>" ]] && exit 1
  [[ $line == "<EMPTY>" ]] && line=""
  printf '%s\n' "$line"
}
case $cmd in
  choose|input|filter|write) pop; exit 0 ;;
  confirm)
    IFS= read -r line < "$GUM_QUEUE" || exit 1
    sed -i '1d' "$GUM_QUEUE"
    echo "POP[confirm]: $line" >> "$POPLOG"
    [[ $line == yes ]] && exit 0 || exit 1 ;;
  style|join)
    out=()
    while (($#)); do
      case $1 in
        --foreground|--border-foreground|--border|--align|--width|--margin|--padding|--horizontal)
          [[ $1 == --horizontal ]] && shift || shift 2 ;;
        --*) shift ;;
        *) out+=("$1"); shift ;;
      esac
    done
    ((${#out[@]})) && printf '%s\n' "${out[@]}"
    exit 0 ;;
  spin) exit 0 ;;
  pager|format) cat > /dev/null; exit 0 ;;
  *) exit 0 ;;
esac
EOF

chmod +x "$BIN"/*
echo "stubs ready: $BIN"
