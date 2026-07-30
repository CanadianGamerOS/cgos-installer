#!/usr/bin/env bash
# Scenario 3: BIOS + GRUB + GPT auto-partitioning. The bios_grub partition
# (ef02, 2MiB) must be created but never formatted or mounted; root gets
# the distinct "Linux root (x86-64)" type (8304) so manual-mode detection
# (added in a later task) can find it unambiguously.
TEST_NAME=install3
source "$(dirname "$(readlink -f "$0")")/common.sh"
set -uo pipefail
RM=/usr/bin/mount

$RM -t tmpfs tmpfs /mnt  || { echo "SKIP: tmpfs"; exit 2; }
$RM -t tmpfs tmpfs /root || { echo "SKIP: tmpfs /root"; exit 2; }
FE="$WORK/fakeetc"
mkdir -p "$FE"/{pacman.d,sudoers.d,NetworkManager/system-connections}
printf '#en_US.UTF-8 UTF-8\n' > "$FE/locale.gen"
printf '[options]\n#ParallelDownloads = 5\n' > "$FE/pacman.conf"
printf 'NAME=CGOS\n' > "$FE/os-release"
printf 'MODULES=()\n' > "$FE/mkinitcpio.conf"
: > "$FE/pacman.d/mirrorlist"; : > "$FE/hosts"
$RM --bind "$FE" /etc || { echo "SKIP: bind etc"; exit 2; }

BLK=$(ls /dev/nvme0n1 /dev/sda /dev/vda /dev/mmcblk0 /dev/loop0 2>/dev/null | head -1)
[[ -z $BLK ]] && { echo "SKIP: no blockdev"; exit 2; }
FD="$WORK/fakedev"; mkdir -p "$FD"
# do_partition computes BOOT_PART=${DISK}1 (bios_grub), ROOT_PART=${DISK}2 (no swap/home)
for n in "" 1 2; do touch "$FD/sdd$n"; $RM --bind "$BLK" "$FD/sdd$n" || exit 2; done

source /home/canadiangamer/gum/theme.sh
source /home/canadiangamer/gum/lib/packages.sh
UEFI=false BOOTLOADER=grub
DISK="$FD/sdd" PART_MODE=auto ROOT_PART="" BOOT_PART="" HOME_PART="" SWAP_PART=""
FS_KEY=ext4 DE_KEY=minimal GPU_KEY=vm
TIMEZONE=Europe/Berlin LOCALE=en_US.UTF-8 KEYMAP=de HOSTNAME_=biosauto
NET_MODE=skip WIFI_SSID="" WIFI_PASS=""
USER_NAMES=(solo) USER_PASSES=('pw$') USER_SUDO=(yes)
SWAP_GIB=0 HOME_GIB="" ROOT_GIB=30

run_install() { source /home/canadiangamer/gum/lib/install.sh; }
reset_logs
q yes "Drop to a shell"
run_install < /dev/null > "$WORK/install.out" 2>&1
assert_rc "BIOS auto-partition install completes" "$?" 0

calls=$(cat "$CALLS")
sgline=$(grep -- 'sgdisk -n' "$CALLS")
assert_contains "sgdisk: bios_grub 2MiB first, type ef02" "$sgline" "1:0:+2M -t 1:ef02"
assert_contains "sgdisk: root typed 8304 (Linux root x86-64)" "$sgline" "2:0:0 -t 2:8304"
assert_not_contains "bios_grub partition never formatted" "$calls" "mkfs.ext4 -qF -L boot"
assert_not_contains "bios_grub partition never formatted (fat)" "$calls" "mkfs.fat"
assert_not_contains "bios_grub partition never mounted" "$calls" "mount $FD/sdd1"
assert_contains "root formatted ext4" "$calls" "mkfs.ext4 -qF -L root $FD/sdd2"
assert_contains "grub-install BIOS target on disk" "$calls" "arch-chroot /mnt grub-install --target=i386-pc $FD/sdd"
assert_contains "grub-mkconfig ran" "$calls" "grub-mkconfig -o /boot/grub/grub.cfg"

finish
