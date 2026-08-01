# shellcheck shell=bash
# lib/partition.sh — sourced from main, inherits theme + state
# Selection-only: cfdisk (user-driven) is the sole disk write here;
# everything else just sets PART_MODE / DISK for install.sh.

detect_root_boot() {   # $1 = --quiet to suppress gum output on success/failure
  local quiet=${1:-}
  local esp=c12a7328-f81f-11d2-ba4b-00a0c93ec93b
  local bios_boot=21686148-6449-6e6f-744e-656e64656e73
  local root=4f68bce3-e8cd-4db1-96e7-fbcaf984b709
  local want_boot=$esp boot_label="EFI System"
  $UEFI || { want_boot=$bios_boot; boot_label="BIOS boot"; }

  local dev type
  BOOT_PART="" ROOT_PART=""
  while read -r dev type; do
    [[ -z $dev ]] && continue
    case "${type,,}" in
      "$want_boot") BOOT_PART=$dev ;;
      "$root")      ROOT_PART=$dev ;;
    esac
  done < <(lsblk -pno NAME,PARTTYPE "$DISK" | tail -n +2)

  local missing=()
  [[ -z $BOOT_PART ]] && missing+=("no $boot_label partition found")
  [[ -z $ROOT_PART ]] && missing+=("no Linux root (x86-64) partition found")

  if (( ${#missing[@]} )); then
    if [[ $quiet != --quiet ]]; then
      gum style --foreground "$DANGER" --border normal --border-foreground "$DANGER" \
        --padding "1 2" --width 56 "${missing[@]}"
      sleep 2
    fi
    return 1
  fi

  if [[ $quiet != --quiet ]]; then
    gum style --foreground "$MUTED" "Detected: boot=$BOOT_PART  root=$ROOT_PART"
    sleep 1
  fi
  return 0
}

select_disk() {
  local disks
  disks=$(lsblk -dpno NAME,SIZE,MODEL | grep -Ev 'loop|sr0')
  [[ -z $disks ]] && { gum style --foreground "$DANGER" "No disks found." >&2; return 1; }

  local picked
  picked=$(gum choose --header "Select target disk" \
    --header.foreground "$BLUE" \
    --cursor.foreground "$BLUE_HI" \
    --selected.foreground "$BLUE_HI" \
    <<< "$disks") || return 1

  DISK=$(awk '{print $1}' <<< "$picked")
}

do_auto_partition() {
  PART_MODE=auto
  gum style --foreground "$MUTED" --border normal --border-foreground "$BLUE_MID" \
    --padding "1 2" --width 56 \
    "Auto layout selected." "" \
    "$DISK will be wiped and partitioned automatically when" \
    "you confirm the install — nothing is written yet." \
    "Set swap / home sizes under 'Filesystem & Mounts'."
  gum style --foreground "$MUTED" "Press any key..."; read -rsn1
}

while true; do
  choice=$(gum choose \
    --header "Disk Partitioning — current: ${DISK:-none selected} (${PART_MODE})" \
    --header.foreground "$BLUE" \
    --cursor.foreground "$BLUE_HI" \
    --selected.foreground "$BLUE_HI" \
    "Select disk" \
    "Auto partition (wipes disk)" \
    "Manual (cfdisk)" \
    "Show current layout" \
    "← Back")

  case "$choice" in
    "Select disk") select_disk ;;

    "Auto partition"*|"Manual (cfdisk)"|"Show current layout")
      if [[ -z $DISK ]]; then
        gum style --foreground "$DANGER" "Select a disk first."
        sleep 1.5
        continue
      fi
      case "$choice" in
        "Auto partition"*)     do_auto_partition ;;
        "Manual (cfdisk)")
          gum style --foreground "$MUTED" --border normal --border-foreground "$BLUE_MID" \
            --padding "1 2" --width 62 \
            "Manual mode — GPT only." "" \
            "Set each partition's type by name in cfdisk:" \
            "  EFI System            — the boot/ESP partition (UEFI)" \
            "  BIOS boot             — 2MiB unformatted (BIOS/GRUB)" \
            "  Linux root (x86-64)   — your root partition" \
            "Home/swap are assigned separately below."
          gum style --foreground "$MUTED" "Press any key..."; read -rsn1
          cfdisk "$DISK"
          PART_MODE=manual
          detect_root_boot
          ;;
        "Show current layout") lsblk -o NAME,SIZE,FSTYPE,MOUNTPOINT "$DISK" | gum pager ;;
      esac
      ;;

    "← Back"|"") return 0 ;;
  esac
done
