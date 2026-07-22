# shellcheck shell=bash
# lib/filesystem.sh — selection only, no disk writes
# sourced from main; inherits theme.sh + $DISK

pick_part() {   # $1 = prompt, echoes chosen partition
  local parts
  # tail skips the disk node itself, which lsblk lists first (-n = no header)
  parts=$(lsblk -pnro NAME,SIZE,FSTYPE "$DISK" | tail -n +2)
  [[ -z $parts ]] && { gum style --foreground "$DANGER" "No partitions on $DISK." >&2; return 1; }
  gum choose --header "$1" \
    --header.foreground "$BLUE" \
    --cursor.foreground "$BLUE_HI" \
    --selected.foreground "$BLUE_HI" \
    <<< "$parts" | awk '{print $1}'
}

set_root() {
  local p; p=$(pick_part "Root partition (/)") || return 1
  [[ -z $p ]] && return 1
  ROOT_PART=$p
}

set_efi() {
  [[ -d /sys/firmware/efi ]] || { gum style --foreground "$MUTED" "BIOS boot — no EFI partition needed."; sleep 1.5; return; }
  local p; p=$(pick_part "EFI system partition") || return 1
  [[ -z $p ]] && return 1
  BOOT_PART=$p
}

set_fs() {
  local f
  f=$(gum choose --header "Root filesystem" \
    --header.foreground "$BLUE" \
    --cursor.foreground "$BLUE_HI" \
    --selected.foreground "$BLUE_HI" \
    "ext4" "btrfs (with @ / @home subvolumes)" "xfs") || return 1
  [[ $f == btrfs* ]] && f=btrfs
  FS_KEY=$f
}

# In auto mode these collect sizes for install.sh's do_partition;
# in manual mode they assign existing partitions created via cfdisk.
set_home() {
  if [[ $PART_MODE == manual ]]; then
    local p; p=$(pick_part "Home partition (/home)") || return 1
    [[ -z $p ]] && return 1
    HOME_PART=$p
  else
    local g
    g=$(gum input --header "Home size in GiB (0 = rest of disk, empty = no separate /home)" \
      --header.foreground "$BLUE" --placeholder "e.g. 100" --value "${HOME_GIB:-}") || return 1
    if [[ -z $g ]]; then HOME_GIB=""; return 0; fi
    [[ $g =~ ^[0-9]+$ ]] || { gum style --foreground "$DANGER" "Enter a whole number of GiB." >&2; sleep 1.5; return 1; }
    HOME_GIB=$g
    g=$(gum input --header "Root size in GiB (rest goes to /home when home = 0)" \
      --header.foreground "$BLUE" --value "${ROOT_GIB:-30}") || return 1
    [[ $g =~ ^[0-9]+$ ]] || { gum style --foreground "$DANGER" "Enter a whole number of GiB." >&2; sleep 1.5; return 1; }
    ROOT_GIB=$g
  fi
}

set_swap() {
  if [[ $PART_MODE == manual ]]; then
    local p; p=$(pick_part "Swap partition") || return 1
    [[ -z $p ]] && return 1
    SWAP_PART=$p
  else
    local g
    g=$(gum input --header "Swap size in GiB (0 = no swap)" \
      --header.foreground "$BLUE" --value "${SWAP_GIB:-0}") || return 1
    [[ $g =~ ^[0-9]+$ ]] || { gum style --foreground "$DANGER" "Enter a whole number of GiB." >&2; sleep 1.5; return 1; }
    SWAP_GIB=$g
  fi
}

while true; do
  choice=$(gum choose \
    --header "Filesystem & Mounts — root: ${ROOT_PART:-unset}  fs: ${FS_KEY:-unset}" \
    --header.foreground "$BLUE" \
    --cursor.foreground "$BLUE_HI" \
    --selected.foreground "$BLUE_HI" \
    "Select root partition" \
    "Select EFI partition" \
    "Choose filesystem" \
    "Separate /home partition" \
    "Swap" \
    "← Back")

  case "$choice" in
    "Select root partition")    set_root ;;
    "Select EFI partition")     set_efi ;;
    "Choose filesystem")        set_fs ;;
    "Separate /home partition") set_home ;;
    "Swap")                     set_swap ;;
    "← Back"|"")                return 0 ;;
  esac
done
