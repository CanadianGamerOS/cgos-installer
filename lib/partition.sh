# shellcheck shell=bash
# lib/partition.sh — sourced from main, inherits theme + state
# Selection-only: cfdisk (user-driven) is the sole disk write here;
# everything else just sets PART_MODE / DISK for install.sh.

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
          cfdisk "$DISK"
          PART_MODE=manual
          gum style --foreground "$MUTED" "Manual mode — now assign partitions under 'Filesystem & Mounts'."
          sleep 2
          ;;
        "Show current layout") lsblk -o NAME,SIZE,FSTYPE,MOUNTPOINT "$DISK" | gum pager ;;
      esac
      ;;

    "← Back"|"") return 0 ;;
  esac
done
