#!/usr/bin/env bash
# Unit tests: individual functions with mocked binaries. No set -e (mirrors installer).
TEST_NAME=unit
source "$(dirname "$(readlink -f "$0")")/common.sh"
set -uo pipefail

source "$REPO/theme.sh"
LIB="$REPO/lib"

# ── load install.sh's functions: source it with empty state so the entry
#    point bails at validate(), leaving the function definitions behind.
#    Replicate gum.sh's globals block — install.sh depends on it under set -u.
DISK="" ROOT_PART="" BOOT_PART="" HOME_PART="" SWAP_PART=""
PART_MODE="auto" FS_KEY="" DE_KEY="minimal" GPU_KEY=""
HOSTNAME_="cgos" TIMEZONE="" LOCALE="" KEYMAP=""
USER_NAMES=() USER_PASSES=() USER_SUDO=()
NET_BACKEND="NetworkManager" NET_MODE="skip" WIFI_SSID="" WIFI_PASS=""
UEFI=true BOOTLOADER="systemd-boot"
load_install() { source "$REPO/lib/install.sh"; }
load_install < /dev/null > /dev/null 2>&1
rc=$?
assert_rc "install.sh entry bails on empty state (validate)" "$rc" 1
declare -F do_format > /dev/null && ok "install.sh functions loaded" || bad "install.sh functions loaded"

echo "--- part_prefix"
DISK=/dev/nvme0n1;  assert_eq "nvme gets p-suffix"    "$(part_prefix)" "/dev/nvme0n1p"
DISK=/dev/mmcblk0;  assert_eq "mmcblk gets p-suffix"  "$(part_prefix)" "/dev/mmcblk0p"
DISK=/dev/sda;      assert_eq "sda gets no suffix"    "$(part_prefix)" "/dev/sda"

echo "--- build_pkglist"
source "$REPO/lib/packages.sh"
haspkg() { [[ " ${PKGS[*]} " == *" $1 "* ]]; }
FS_KEY=btrfs DE_KEY=minimal GPU_KEY=vm BOOTLOADER=systemd-boot UEFI=true
build_pkglist
haspkg btrfs-progs  && ok "btrfs adds btrfs-progs"      || bad "btrfs adds btrfs-progs"
haspkg efibootmgr   && ok "systemd-boot adds efibootmgr" || bad "systemd-boot adds efibootmgr"
haspkg mesa         && ok "vm GPU adds mesa"             || bad "vm GPU adds mesa"
haspkg grub         && bad "minimal/sd-boot excludes grub" || ok "minimal/sd-boot excludes grub"
haspkg noto-fonts   && bad "minimal DE excludes fonts"     || ok "minimal DE excludes fonts"
FS_KEY=xfs DE_KEY=plasma GPU_KEY=amd BOOTLOADER=grub UEFI=false
build_pkglist
haspkg xfsprogs     && ok "xfs adds xfsprogs"            || bad "xfs adds xfsprogs"
haspkg grub         && ok "grub selected -> grub pkg"    || bad "grub selected -> grub pkg"
haspkg efibootmgr   && bad "BIOS grub excludes efibootmgr" || ok "BIOS grub excludes efibootmgr"
haspkg plasma-meta  && ok "plasma DE pkgs present"       || bad "plasma DE pkgs present"
haspkg noto-fonts   && ok "non-minimal DE adds fonts"    || bad "non-minimal DE adds fonts"
haspkg vulkan-radeon && ok "amd GPU pkgs present"        || bad "amd GPU pkgs present"

echo "--- step() runner"
STEP_TOTAL=8; STEP_N=0; LOG="$WORK/step.log"; : > "$LOG"
sets_global() { G=changed; }
G=orig
step "scope test" sets_global > /dev/null 2>&1
assert_eq "step(): global set inside step survives (no subshell)" "$G" "changed"
fails_rc3() { echo "boom"; return 3; }
q no   # "View the log?" -> no
step "fail test" fails_rc3 > /dev/null 2>&1
assert_rc "step(): failure rc propagates" "$?" 3
assert_file_has "step(): output reaches log" "$LOG" "boom"

echo "--- ask_password (users.sh)"
load_users() { source "$REPO/lib/users.sh"; }
q "← Back"
USER_NAMES=() USER_PASSES=() USER_SUDO=()
load_users > /dev/null 2>&1
NASTY='pa$s wo\rd"quo'\''te`x`!'
reset_logs
TAB=$(printf 'a\tb')
q "<EMPTY>" "$TAB" "$NASTY" "wrong-confirm" "$NASTY" "$NASTY"
captured=$(ask_password "pw" 2> "$WORK/pw.err")
assert_rc "ask_password succeeds after retries" "$?" 0
assert_eq "password with \$ \\ ' \" space backtick survives byte-exact" "$captured" "$NASTY"
err=$(cat "$WORK/pw.err")
assert_contains "empty-password warning visible (stderr)" "$err" "cannot be empty"
assert_contains "tab-password warning visible (stderr)"   "$err" "tab"
assert_contains "mismatch warning visible (stderr)"       "$err" "do not match"

echo "--- add_user"
reset_logs
q "root"
add_user > /dev/null 2>&1
assert_eq "reserved username rejected" "${#USER_NAMES[@]}" "0"
reset_logs
q "Alice"
add_user > /dev/null 2>&1
assert_eq "uppercase username rejected" "${#USER_NAMES[@]}" "0"
reset_logs
q "alice" "$NASTY" "$NASTY"
add_user > /dev/null 2>&1
assert_eq "valid first user added"        "${USER_NAMES[0]:-}" "alice"
assert_eq "first user auto-admin"         "${USER_SUDO[0]:-}"  "yes"
assert_eq "stored password intact"        "${USER_PASSES[0]:-}" "$NASTY"
reset_logs
q "bob" "pw2" "pw2" "no"   # second user: sudo confirm -> no
add_user > /dev/null 2>&1
assert_eq "second user added"        "${USER_NAMES[1]:-}" "bob"
assert_eq "second user sudo=no"      "${USER_SUDO[1]:-}"  "no"
reset_logs
q "alice"
add_user > /dev/null 2>&1
assert_eq "duplicate username rejected" "${#USER_NAMES[@]}" "2"

echo "--- write_nm_conn"
WIFI_SSID='cafe/5G net' WIFI_PASS='p$k "q'\'' \x'
mkdir -p "$WORK/nm"
write_nm_conn "$WORK/nm"
[[ -f "$WORK/nm/cafe_5G net.nmconnection" ]] && ok "slash in SSID sanitized in filename" || bad "slash in SSID sanitized in filename"
assert_file_has "psk written byte-exact"  "$WORK/nm/cafe_5G net.nmconnection" "psk=$WIFI_PASS"
assert_file_has "ssid written byte-exact" "$WORK/nm/cafe_5G net.nmconnection" "ssid=cafe/5G net"

echo "--- do_format guards"
reset_logs
BOOT_PART="$WORK/not-a-blockdev" ROOT_PART="$WORK/also-not" SWAP_PART="" HOME_PART="" FS_KEY=ext4
touch "$BOOT_PART" "$ROOT_PART"
do_format > "$WORK/fmt.out" 2>&1
assert_rc "do_format rejects non-block-device targets" "$?" 1
assert_not_contains "no mkfs ran against bad targets" "$(cat "$CALLS")" "mkfs"

echo "--- validate"
set_full_state() {
  DISK=/dev/fakedisk FS_KEY=btrfs BOOTLOADER=systemd-boot GPU_KEY=amd
  TIMEZONE=America/Toronto LOCALE=en_CA.UTF-8 KEYMAP=us HOSTNAME_=host
  USER_NAMES=(alice) USER_PASSES=(x) USER_SUDO=(yes) PART_MODE=auto UEFI=true
}
set_full_state
validate < /dev/null > /dev/null 2>&1
assert_rc "validate passes with complete state" "$?" 0
TIMEZONE=""
out=$(validate < /dev/null 2>&1)
assert_rc "validate fails with missing timezone" "$?" 1
assert_contains "missing item named in output" "$out" "timezone"
set_full_state
PART_MODE=manual ROOT_PART="" BOOT_PART=""
out=$(validate < /dev/null 2>&1)
assert_rc "manual mode requires explicit partitions" "$?" 1
assert_contains "manual: root partition flagged" "$out" "root partition"
assert_contains "manual: boot partition flagged" "$out" "boot/EFI partition"

echo "--- detect_root_boot"
# lib/partition.sh's while-loop tail requires a queued "← Back" to exit —
# same trick load_install/load_users already use elsewhere in this file.
load_partition() { source "$REPO/lib/partition.sh"; }
DISK=/dev/fakedisk

UEFI=true
q "← Back"
reset_logs
( load_partition > /dev/null 2>&1; detect_root_boot --quiet; declare -p BOOT_PART ROOT_PART ) > "$WORK/detect1.out" 2>&1
source "$WORK/detect1.out"
assert_eq "UEFI: BOOT_PART detected from EFI System GUID"  "${BOOT_PART:-}" "/dev/fakedisk1"
assert_eq "UEFI: ROOT_PART detected from root GUID"        "${ROOT_PART:-}" "/dev/fakedisk2"

FIXTURE="$WORK/parttypes-bios.txt"
printf '/dev/fakedisk1 21686148-6449-6e6f-744e-656e64656e73\n/dev/fakedisk2 4f68bce3-e8cd-4db1-96e7-fbcaf984b709\n' > "$FIXTURE"
UEFI=false
q "← Back"
reset_logs
( load_partition > /dev/null 2>&1; LSBLK_PARTTYPES="$FIXTURE" detect_root_boot --quiet; declare -p BOOT_PART ROOT_PART ) > "$WORK/detect2.out" 2>&1
source "$WORK/detect2.out"
assert_eq "BIOS: BOOT_PART detected from BIOS boot GUID"   "${BOOT_PART:-}" "/dev/fakedisk1"
assert_eq "BIOS: ROOT_PART detected from root GUID"        "${ROOT_PART:-}" "/dev/fakedisk2"

FIXTURE2="$WORK/parttypes-missing-root.txt"
printf '/dev/fakedisk1 c12a7328-f81f-11d2-ba4b-00a0c93ec93b\n/dev/fakedisk2 0fc63daf-8483-4772-8e79-3d69d8477de4\n' > "$FIXTURE2"
UEFI=true
BOOT_PART="" ROOT_PART=""
reset_logs
out=$( load_partition > /dev/null 2>&1; LSBLK_PARTTYPES="$FIXTURE2" detect_root_boot 2>&1 )
rc=$?
assert_rc "missing root type: detect_root_boot fails" "$rc" 1
assert_contains "missing root named in warning" "$out" "Linux root (x86-64)"

FIXTURE3="$WORK/parttypes-missing-root-bios.txt"
printf '/dev/fakedisk1 21686148-6449-6e6f-744e-656e64656e73\n/dev/fakedisk2 0fc63daf-8483-4772-8e79-3d69d8477de4\n' > "$FIXTURE3"
UEFI=false
BOOT_PART="" ROOT_PART=""
reset_logs
out=$( load_partition > /dev/null 2>&1; LSBLK_PARTTYPES="$FIXTURE3" detect_root_boot 2>&1 )
rc=$?
assert_rc "BIOS missing root type: detect_root_boot fails" "$rc" 1
assert_contains "BIOS missing root named in warning (firmware-independent)" "$out" "Linux root (x86-64)"

finish
