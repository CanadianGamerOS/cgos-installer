#!/usr/bin/env bash
# Integration: drive gum.sh through every menu module via the scripted gum stub,
# then dump the resulting globals and assert the wiring end-to-end.
TEST_NAME=menu
source "$(dirname "$(readlink -f "$0")")/common.sh"
set -uo pipefail

# stdin feed for the raw `read -rsn1` prompts (welcome screen, pauses)
KEYS="$WORK/keys"; printf '\n%.0s' {1..100} > "$KEYS"

FIXTURE="$WORK/parttypes.txt"
if [[ -d /sys/firmware/efi ]]; then
  printf '/dev/fakedisk1 c12a7328-f81f-11d2-ba4b-00a0c93ec93b\n/dev/fakedisk2 4f68bce3-e8cd-4db1-96e7-fbcaf984b709\n' > "$FIXTURE"
else
  printf '/dev/fakedisk1 21686148-6449-6e6f-744e-656e64656e73\n/dev/fakedisk2 4f68bce3-e8cd-4db1-96e7-fbcaf984b709\n' > "$FIXTURE"
fi
export LSBLK_PARTTYPES="$FIXTURE"

PW='S3cr(t pa$s "x'\'''
q "Desktop Environment" \
  "KDE Plasma — full desktop (Wayland)" \
  "← Back" \
  "GPU Drivers" \
  "AMD — open source (mesa)" \
  "← Back" \
  "Locale (Keymap, tz, and locale)" \
  "Timezone — unset" \
  "America/Toronto" \
  "Keymap — unset" \
  "us" \
  "Locale — unset" \
  "en_CA.UTF-8" \
  "← Back" \
  "System (Users & Hostname)" \
  "Users" \
  "Add user" \
  "tester" \
  "$PW" \
  "$PW" \
  "← Back" \
  "Hostname" \
  "myhost" \
  "← Back" \
  "Disk Partitioning" \
  "Select disk" \
  "/dev/fakedisk 100G FakeDisk" \
  "Manual (cfdisk)" \
  "← Back" \
  "Filesystem & Mounts" \
  "Choose filesystem" \
  "btrfs (with @ / @home subvolumes)" \
  "Swap" \
  "/dev/fakedisk1 512M vfat" \
  "← Back" \
  "<ESC>"

ST="$WORK/state"
# bash -c with explicit $0 so gum.sh's DIR=$(dirname $(readlink -f $0)) resolves to the repo
( cd "$REPO" && bash -c '
    source ./gum.sh > "$1" 2>&1
    declare -p DISK PART_MODE FS_KEY DE_KEY GPU_KEY TIMEZONE LOCALE KEYMAP \
      HOSTNAME_ USER_NAMES USER_PASSES USER_SUDO SWAP_PART BOOTLOADER ROOT_PART BOOT_PART 2>>"$1"
  ' ./gum.sh "$WORK/ui.log" < "$KEYS" > "$ST" )
rc=$?
assert_rc "gum.sh full menu walk exits cleanly (Escape=Quit)" "$rc" 0

# load the dumped state in this shell and assert
source "$ST" 2>/dev/null
assert_eq "DE_KEY set by desktop menu"        "${DE_KEY:-}"    "plasma"
assert_eq "GPU_KEY set by gpu menu"           "${GPU_KEY:-}"   "amd"
assert_eq "TIMEZONE set via locale menu"      "${TIMEZONE:-}"  "America/Toronto"
assert_eq "KEYMAP set via locale menu"        "${KEYMAP:-}"    "us"
assert_eq "LOCALE set via locale menu"        "${LOCALE:-}"    "en_CA.UTF-8"
assert_eq "HOSTNAME_ set via system menu"     "${HOSTNAME_:-}" "myhost"
assert_eq "user added via system menu"        "${USER_NAMES[0]:-}" "tester"
assert_eq "first user is admin"               "${USER_SUDO[0]:-}"  "yes"
assert_eq "password survives menu round-trip" "${USER_PASSES[0]:-}" "$PW"
assert_eq "DISK set by partition menu"        "${DISK:-}"      "/dev/fakedisk"
assert_eq "manual (cfdisk) sets PART_MODE"    "${PART_MODE:-}" "manual"
assert_eq "manual mode: ROOT_PART auto-detected"  "${ROOT_PART:-}"  "/dev/fakedisk2"
assert_eq "manual mode: BOOT_PART auto-detected"  "${BOOT_PART:-}"  "/dev/fakedisk1"
assert_eq "FS_KEY set by filesystem menu"     "${FS_KEY:-}"    "btrfs"
assert_eq "SWAP_PART assigned via manual pick_part"  "${SWAP_PART:-}"  "/dev/fakedisk1"

# queue fully consumed = no menu desync
left=$(wc -l < "$GUM_QUEUE")
assert_eq "gum queue fully consumed (no desync)" "$left" "0"
# nothing destructive ran during selection-only navigation
calls=$(cat "$CALLS")
for c in wipefs sgdisk parted mkfs mkswap mount pacstrap arch-chroot; do
  assert_not_contains "menus never invoke $c" "$calls" "$c"
done

finish
