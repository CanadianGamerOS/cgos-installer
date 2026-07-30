#!/usr/bin/env bash
# Scenario 2: BIOS + GRUB + ext4 + PART_MODE=manual + minimal DE + wired network.
# Manual mode must never wipe/repartition; grub path; no DE services.
TEST_NAME=install2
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
for n in "" 1 2; do touch "$FD/sdb$n"; $RM --bind "$BLK" "$FD/sdb$n" || exit 2; done

source /home/canadiangamer/gum/theme.sh
source /home/canadiangamer/gum/lib/packages.sh
UEFI=false BOOTLOADER=grub
DISK="$FD/sdb" PART_MODE=manual
ROOT_PART="$FD/sdb2" BOOT_PART="$FD/sdb1" HOME_PART="" SWAP_PART=""
FS_KEY=ext4 DE_KEY=minimal GPU_KEY=vm
TIMEZONE=Europe/Berlin LOCALE=en_US.UTF-8 KEYMAP=de HOSTNAME_=bioshost
NET_MODE=skip WIFI_SSID="" WIFI_PASS=""
USER_NAMES=(solo) USER_PASSES=('only user pw$') USER_SUDO=(yes)
SWAP_GIB=0 HOME_GIB="" ROOT_GIB=30

run_install() { source /home/canadiangamer/gum/lib/install.sh; }
reset_logs
q yes "Drop to a shell"
run_install < /dev/null > "$WORK/install.out" 2>&1
assert_rc "manual/BIOS install completes" "$?" 0

calls=$(cat "$CALLS")
assert_not_contains "manual mode: disk NEVER wiped"        "$calls" "wipefs"
assert_not_contains "manual mode: no sgdisk"               "$calls" "sgdisk"
assert_not_contains "manual mode: no parted"               "$calls" "parted"
assert_not_contains "BIOS: bios_grub partition never formatted" "$calls" "mkfs.ext4 -qF -L boot $FD/sdb1"
assert_not_contains "BIOS: bios_grub partition never mounted"   "$calls" "mount $FD/sdb1"
assert_not_contains "no EFI vfat on BIOS"                  "$calls" "mkfs.fat"
assert_contains "root formatted ext4"                      "$calls" "mkfs.ext4 -qF -L root $FD/sdb2"
assert_not_contains "no swap ops when none configured"     "$calls" "mkswap"
assert_not_contains "no btrfs ops on ext4"                 "$calls" "btrfs subvolume"
assert_contains "grub-install BIOS target on disk"         "$calls" "arch-chroot /mnt grub-install --target=i386-pc $FD/sdb"
assert_contains "grub-mkconfig ran"                        "$calls" "grub-mkconfig -o /boot/grub/grub.cfg"
assert_not_contains "no bootctl on grub"                   "$calls" "bootctl"
[[ -d /mnt/boot/loader ]] && bad "no systemd-boot entries on grub" || ok "no systemd-boot entries on grub"
assert_not_contains "minimal DE: sddm not enabled"         "$calls" "systemctl enable sddm"
assert_contains "NetworkManager still enabled"             "$calls" "systemctl enable NetworkManager"
assert_not_contains "wired mode: no mkinitcpio rebuild"    "$calls" "mkinitcpio -P"
nm=$(ls /mnt/etc/NetworkManager/system-connections/ 2>/dev/null | wc -l)
assert_eq "wired mode: no connection files written" "$nm" "0"
assert_contains "pacstrap: grub + os-prober"               "$calls" "grub os-prober"
assert_not_contains "pacstrap: no efibootmgr on BIOS"      "$calls" "efibootmgr"
assert_not_contains "pacstrap: no multilib GPU pkgs for vm" "$calls" "lib32-"
assert_contains "pacstrap: cgos pkgs even on minimal DE"   "$calls" "cgos-defaults"
assert_not_contains "pacstrap: no plasma cgos pkgs on minimal" "$calls" "cgos-plasma-settings"
assert_file_has "[cgos] repo in live pacman.conf" /etc/pacman.conf "[cgos]"
grep -q '^\[multilib\]' /etc/pacman.conf && bad "vm GPU: multilib NOT enabled" || ok "vm GPU: multilib NOT enabled"
expected=$(printf 'solo:only user pw$\nroot:only user pw$\n')
assert_eq "single user: own + root password, no gpasswd" "$(cat "$WORK/chpasswd.captured")" "$expected"
assert_not_contains "sole admin kept in wheel" "$calls" "gpasswd -d solo"

finish
