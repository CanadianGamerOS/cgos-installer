# shellcheck shell=bash
# lib/desktop.sh — selection only

while true; do
  choice=$(gum choose \
    --header "Desktop Environment — current: ${DE_KEY:-minimal}" \
    --header.foreground "$BLUE" \
    --cursor.foreground "$BLUE_HI" \
    --selected.foreground "$BLUE_HI" \
    "Minimal — base system, TTY only" \
    "Hyprland — tiling WM (Wayland)" \
    "KDE Plasma — full desktop (Wayland)" \
    "← Back")

  case "$choice" in
    "Minimal"*)  DE_KEY=minimal ;;
    "Hyprland"*) DE_KEY=hyprland ;;
    "KDE"*)      DE_KEY=plasma ;;
    "← Back"|"") return 0 ;;
  esac
done
