#!/usr/bin/env bash
# Full install flow inside `unshare -rm`: tmpfs over /mnt, fake /etc bound over
# the real one, real block-device nodes bind-mounted onto fake partition paths
# so the installer's [[ -b ]] checks pass. Every destructive binary is a stub.
TEST_NAME=install
source "$(dirname "$(readlink -f "$0")")/common.sh"
set -uo pipefail
RM=/usr/bin/mount   # real mount, used only for harness setup inside the ns

# ── sandboxed filesystem ─────────────────────────────────────────
$RM -t tmpfs tmpfs /mnt  || { echo "SKIP: cannot tmpfs /mnt in ns"; exit 2; }
$RM -t tmpfs tmpfs /root || { echo "SKIP: cannot tmpfs /root in ns"; exit 2; }

FE="$WORK/fakeetc"
mkdir -p "$FE"/{pacman.d,sudoers.d,NetworkManager/system-connections,default}
printf '#en_CA.UTF-8 UTF-8\n#en_US.UTF-8 UTF-8\n' > "$FE/locale.gen"
printf '[options]\n#ParallelDownloads = 5\n'       > "$FE/pacman.conf"
printf 'NAME=CGOS\n'                                > "$FE/os-release"
printf 'MODULES=()\nHOOKS=(base udev)\n'            > "$FE/mkinitcpio.conf"
printf '127.0.0.1 localhost\n'                      > "$FE/hosts"
: > "$FE/pacman.d/mirrorlist"
$RM --bind "$FE" /etc || { echo "SKIP: cannot bind fake /etc"; exit 2; }

BLK=$(ls /dev/nvme0n1 /dev/sda /dev/vda /dev/mmcblk0 /dev/loop0 2>/dev/null | head -1)
[[ -z $BLK ]] && { echo "SKIP: no block device available for -b checks"; exit 2; }
FD="$WORK/fakedev"; mkdir -p "$FD"
for n in "" 1 2 3 4; do
  touch "$FD/sda$n"
  $RM --bind "$BLK" "$FD/sda$n" || { echo "SKIP: cannot bind block dev"; exit 2; }
done

# ── installer state (as the menus would leave it) ────────────────
source /home/canadiangamer/gum/theme.sh
source /home/canadiangamer/gum/lib/packages.sh
UEFI=true BOOTLOADER=systemd-boot
DISK="$FD/sda" PART_MODE=auto ROOT_PART="" BOOT_PART="" HOME_PART="" SWAP_PART=""
FS_KEY=btrfs DE_KEY=hyprland GPU_KEY=nvidia
TIMEZONE=America/Toronto LOCALE=en_CA.UTF-8 KEYMAP=us HOSTNAME_=testhost
NET_MODE=wifi WIFI_SSID='Cafe/5G Net' WIFI_PASS='w!f\ p@$s "q'\'''
P1='A$"'\''\ pa`ss !'
P2='b0b pa\s$ `y`'
USER_NAMES=(alice bob) USER_PASSES=("$P1" "$P2") USER_SUDO=(yes no)
SWAP_GIB=2 HOME_GIB=0 ROOT_GIB=30

run_install() { source /home/canadiangamer/gum/lib/install.sh; }

# ── test 1: cancel at the final confirm -> zero destructive calls ─
reset_logs
q no
run_install < /dev/null > "$WORK/cancel.out" 2>&1
assert_rc "cancel at final confirm returns cleanly" "$?" 0
calls=$(cat "$CALLS")
for c in wipefs sgdisk parted mkfs mkswap "mount "; do
  assert_not_contains "cancel: no $c before/without confirm" "$calls" "$c"
done

# ── test 2: full install ─────────────────────────────────────────
reset_logs
q yes                  # ERASE confirm
q "Drop to a shell"    # post_install choice
run_install < /dev/null > "$WORK/install.out" 2>&1
assert_rc "full install flow completes" "$?" 0

calls=$(cat "$CALLS")
# destructive sequencing
pos() { grep -n -- "$1" "$CALLS" | head -1 | cut -d: -f1; }
p_wipe=$(pos "wipefs");         p_sgd=$(pos "sgdisk -n")
p_fat=$(pos "mkfs.fat");        p_btr=$(pos "mkfs.btrfs")
p_pac=$(pos "pacstrap");        p_chr=$(pos "bash-heredoc")
for v in p_wipe p_sgd p_fat p_btr p_pac p_chr; do
  [[ -n ${!v} ]] || { bad "missing call for $v"; continue; }
done
[[ -n $p_wipe && -n $p_sgd  && $p_wipe -lt $p_sgd ]] && ok "wipefs before sgdisk"      || bad "wipefs before sgdisk"
[[ -n $p_sgd  && -n $p_fat  && $p_sgd  -lt $p_fat ]] && ok "partition before format"   || bad "partition before format"
[[ -n $p_fat  && -n $p_pac  && $p_fat  -lt $p_pac ]] && ok "format before pacstrap"    || bad "format before pacstrap"
[[ -n $p_pac  && -n $p_chr  && $p_pac  -lt $p_chr ]] && ok "pacstrap before configure" || bad "pacstrap before configure"

# partition layout: EFI=1, swap=2 (2G), root=3 (30G), home=4 (rest)
sgline=$(grep -- 'sgdisk -n' "$CALLS")
assert_contains "sgdisk: EFI 512M first"      "$sgline" "1:0:+512M"
assert_contains "sgdisk: swap 2G second"      "$sgline" "2:0:+2G"
assert_contains "sgdisk: root 30G third"      "$sgline" "3:0:+30G"
assert_contains "sgdisk: home rest-of-disk"   "$sgline" "4:0:0"
assert_contains "swap formatted"              "$calls"  "mkswap -L swap $FD/sda2"
assert_contains "root formatted btrfs"        "$calls"  "mkfs.btrfs -qf -L root $FD/sda3"
assert_contains "home formatted btrfs"        "$calls"  "mkfs.btrfs -qf -L home $FD/sda4"
assert_contains "btrfs @ subvolume created"   "$calls"  "btrfs subvolume create /mnt/@"
assert_not_contains "no @home subvol when separate home part" "$calls" "subvolume create /mnt/@home"
assert_contains "pacstrap includes btrfs-progs" "$calls" "btrfs-progs"
assert_contains "pacstrap includes nvidia"      "$calls" "nvidia-open"
assert_contains "pacstrap includes hyprland"    "$calls" "hyprland"
assert_contains "pacstrap includes cgos base pkgs" "$calls" "fastfetch-cgos"
assert_contains "pacstrap includes cgos-defaults"  "$calls" "cgos-defaults"
assert_not_contains "no plasma-only cgos pkgs on hyprland" "$calls" "cgos-plasma-settings"
assert_file_has "[cgos] repo added to live pacman.conf" /etc/pacman.conf "[cgos]"
assert_file_has "[multilib] enabled for non-vm GPU"     /etc/pacman.conf "[multilib]"
assert_file_has "[cgos] repo propagated to target"      /mnt/etc/pacman.conf "cgos-repo.canadian-gamer.com"
assert_file_has "target os-release: NAME=CGOS"          /mnt/etc/os-release "NAME=CGOS"
assert_file_has "target os-release: ID=cgos"            /mnt/etc/os-release "ID=cgos"
assert_file_has "target os-release: fastfetch logo"     /mnt/etc/os-release "LOGO=cgos-hello"
[[ -L /mnt/etc/os-release ]] && bad "os-release is a regular file, not the pacman symlink" || ok "os-release is a regular file, not the pacman symlink"

# fstab
assert_file_has "fstab written with UUID" /mnt/etc/fstab "UUID="

# network file: sanitized name, byte-exact psk
NMF="/mnt/etc/NetworkManager/system-connections/Cafe_5G Net.nmconnection"
[[ -f $NMF ]] && ok "nmconnection written with sanitized filename" || bad "nmconnection written with sanitized filename"
assert_file_has "wifi psk byte-exact"  "$NMF" "psk=$WIFI_PASS"
assert_file_has "wifi ssid unmangled"  "$NMF" "ssid=Cafe/5G Net"

# chroot heredoc: captured script expansion correctness
CS="$WORK/chroot-script.sh"
assert_file_has "heredoc: TIMEZONE expanded installer-side" "$CS" "zoneinfo/America/Toronto"
assert_file_has "heredoc: hostname expanded"                "$CS" "testhost.localdomain testhost"
assert_file_has "heredoc: IFS tab escape survived as literal" "$CS" "IFS=\$'\\t'"
assert_file_has "heredoc: \$name NOT expanded installer-side" "$CS" 'useradd -m -G wheel -s /bin/bash "$name"'
assert_not_contains "heredoc: passwords never in script text" "$(cat "$CS")" "$P1"

# chroot execution effects (fake /etc)
assert_file_has "locale.gen line uncommented" /etc/locale.gen "en_CA.UTF-8 UTF-8"
grep -q '^#en_CA' /etc/locale.gen && bad "locale.gen: en_CA still commented" || ok "locale.gen: en_CA uncommented"
assert_file_has "locale.conf written"   /etc/locale.conf "LANG=en_CA.UTF-8"
assert_file_has "vconsole.conf written" /etc/vconsole.conf "KEYMAP=us"
assert_file_has "hostname written"      /etc/hostname "testhost"
assert_file_has "hosts written"         /etc/hosts "127.0.1.1   testhost.localdomain testhost"
assert_file_has "sudoers wheel rule (%% collapsed to %)" /etc/sudoers.d/wheel "%wheel ALL=(ALL:ALL) ALL"
assert_file_has "nvidia modules in mkinitcpio" /etc/mkinitcpio.conf "MODULES=(nvidia nvidia_modeset nvidia_uvm nvidia_drm)"
assert_contains "mkinitcpio -P ran"      "$calls" "mkinitcpio -P"
assert_contains "NetworkManager enabled" "$calls" "systemctl enable NetworkManager"
assert_contains "sddm enabled (non-minimal DE)" "$calls" "systemctl enable sddm"
assert_contains "bob dropped from wheel (sudo=no)" "$calls" "gpasswd -d bob wheel"
assert_not_contains "alice kept in wheel" "$calls" "gpasswd -d alice"

# passwords through chpasswd: byte-exact, root mirrors first user
expected=$(printf 'alice:%s\nroot:%s\nbob:%s\n' "$P1" "$P1" "$P2")
got=$(cat "$WORK/chpasswd.captured")
assert_eq "chpasswd input byte-exact (incl. \$ \\ ' \" space backtick)" "$got" "$expected"

# password file cleaned up (staged in /root — /tmp is shadowed by arch-chroot's tmpfs)
[[ -e /mnt/root/cgos-users ]] && bad "user/password file removed after configure" || ok "user/password file removed after configure"
[[ -e /mnt/tmp/cgos-users ]] && bad "nothing staged under /tmp (arch-chroot shadows it)" || ok "nothing staged under /tmp (arch-chroot shadows it)"

# bootloader
assert_contains "bootctl install via chroot" "$calls" "arch-chroot /mnt bootctl install"
E=/mnt/boot/loader/entries/cgos.conf
assert_file_has "loader entry: PARTUUID root" "$E" "root=PARTUUID=FAKE-PARTUUID-1234 rw"
assert_file_has "loader entry: btrfs rootflags" "$E" "rootflags=subvol=@"
assert_file_has "loader entry: nvidia modeset"  "$E" "nvidia_drm.modeset=1"
[[ -f /mnt/boot/loader/entries/cgos-fallback.conf ]] && ok "fallback entry written" || bad "fallback entry written"

# post-install: log copied, teardown ran, no reboot
[[ -f /mnt/var/log/cgos-install.log ]] && ok "install log copied to target" || bad "install log copied to target"
assert_contains "teardown: swapoff"   "$calls" "swapoff $FD/sda2"
assert_contains "teardown: umount -R" "$calls" "umount -R /mnt"
assert_not_contains "reboot NOT called (chose shell)" "$calls" "reboot"

# ── test 3: re-run guard ─────────────────────────────────────────
reset_logs
q no   # "Continue anyway?" -> Back
run_install < /dev/null > "$WORK/rerun.out" 2>&1
assert_rc "re-run guard: declining returns to menu" "$?" 0
assert_not_contains "re-run guard: nothing destructive ran" "$(cat "$CALLS")" "wipefs"
assert_contains "re-run guard: warning shown" "$(cat "$WORK/rerun.out")" "already been modified"

finish
