# shellcheck shell=bash
# lib/bootloader.sh — selection only

while true; do
  if ! $UEFI; then
    BOOTLOADER="grub"
    gum style --foreground "$MUTED" --border normal --border-foreground "$BLUE_MID" \
      --padding "1 2" --width 56 \
      "BIOS/Legacy firmware detected." "" \
      "systemd-boot requires UEFI, so GRUB will be used."
    gum style --foreground "$MUTED" "Press any key..."; read -rsn1
    return 0
  fi

  choice=$(gum choose \
    --header "Bootloader — current: ${BOOTLOADER:-unset}" \
    --header.foreground "$BLUE" \
    --cursor.foreground "$BLUE_HI" \
    --selected.foreground "$BLUE_HI" \
    "systemd-boot — lightweight UEFI manager (recommended)" \
    "GRUB — traditional, universal" \
    "← Back")

  case "$choice" in
    "systemd-boot"*) BOOTLOADER="systemd-boot" ;;
    "GRUB"*)         BOOTLOADER="grub" ;;
    "← Back"|"")     return 0 ;;
  esac
done
