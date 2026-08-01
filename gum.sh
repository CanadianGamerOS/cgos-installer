#!/usr/bin/env bash
set -uo pipefail 


#Vars

#art=$(figlet -f "ANSI Shadow" CGOS)

DIR="$(dirname "$(readlink -f "$0")")"
LIB="$DIR/lib"

source "$DIR/theme.sh"
source "$LIB/packages.sh"   # package data + build_pkglist, needed by install.sh

# ─── Globals ───────────────────────────────────────────
if [[ -d /sys/firmware/efi ]]; then UEFI=true; else UEFI=false; fi

DISK="" ROOT_PART="" BOOT_PART="" HOME_PART="" SWAP_PART=""
PART_MODE="auto"
FS_KEY="" DE_KEY="minimal" GPU_KEY=""
HOSTNAME_="cgos"
TIMEZONE="" LOCALE="" KEYMAP=""
USER_NAMES=() USER_PASSES=() USER_SUDO=()
NET_BACKEND="NetworkManager"
NET_MODE="skip"; WIFI_SSID=""; WIFI_PASS=""

if $UEFI; then BOOTLOADER="systemd-boot"; else BOOTLOADER="grub"; fi


clear



IFS= read -r -d '' art <<'EOF'
 ██████╗ ██████╗  ██████╗ ███████╗
██╔════╝██╔════╝ ██╔═══██╗██╔════╝
██║     ██║  ███╗██║   ██║███████╗
██║     ██║   ██║██║   ██║╚════██║
╚██████╗╚██████╔╝╚██████╔╝███████║
 ╚═════╝ ╚═════╝  ╚═════╝ ╚══════╝
EOF






# Welcome Screen
gum style \
  --foreground "$BLUE" --border-foreground "$BLUE_MID" --border double \
  --align center --width 60 --margin "2 4" --padding "2 4" \
  "$art" '' 'CanadianGamer OS Installer'

gum style --foreground "$MUTED" --align center --width 60 --margin "0 4" \
  'Press any key to continue...'
read -rsn1

gum spin --spinner meter --title "Pouring MapleSyrup on Pancakes" -- sleep 5

#menu

while true; do
  clear
  info=$(gum style --border normal --border-foreground "$BLUE_MID" \
    --padding "1 2" --width 40 \
    "Disk:   ${DISK:-not set}" \
    "Root:   ${ROOT_PART:-not set}" \
    "FS:     ${FS_KEY:-not set}" \
    "Boot:   ${BOOTLOADER:-not set}" \
    "DE:     ${DE_KEY:-not set}" \
    "GPU:   ${GPU_KEY:-no set}" \
    "Network ${WIFI_SSID:-not set}") 
  gum join --horizontal "$(gum style --width 30 ' ')" "$info"
  choice=$(gum choose \
    --header "Main Menu" \
    --header.foreground "$BLUE" \
    --cursor.foreground "$BLUE_HI" \
    --selected.foreground "$BLUE_HI" \
    --cursor "> " \
    "Disk Partitioning" \
    "Filesystem & Mounts" \
    "Locale (Keymap, tz, and locale)" \
    "Bootloader" \
    "Desktop Environment" \
    "GPU Drivers" \
    "Network Setup" \
    "System (Users & Hostname)" \
    "Install" \
    "Quit")

  case "$choice" in
    "Disk Partitioning")   source "$LIB/partition.sh" ;;
    "Filesystem & Mounts") source "$LIB/filesystem.sh" ;;
    "Locale (Keymap, tz, and locale)")        source "$LIB/locale.sh" ;;
    "Bootloader")          source "$LIB/bootloader.sh" ;;
    "Desktop Environment") source "$LIB/desktop.sh" ;;
    "GPU Drivers")         source "$LIB/gpu.sh" ;;
    "Network Setup")       source "$LIB/network.sh" ;;
    "System (Users & Hostname)") source "$LIB/system.sh" ;;
    "Install")             source "$LIB/install.sh" ;;
    "Quit"|"")             break ;;
  esac
done
