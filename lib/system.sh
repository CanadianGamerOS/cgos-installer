# shellcheck shell=bash
# lib/system.sh — selection only

while true; do
  choice=$(gum choose \
    --header "System — host: ${HOSTNAME_:-unset}  users: ${#USER_NAMES[@]}" \
    --header.foreground "$BLUE" \
    --cursor.foreground "$BLUE_HI" \
    --selected.foreground "$BLUE_HI" \
    "Users" \
    "Hostname" \
    "← Back")

  case "$choice" in
    "Users")     source "$LIB/users.sh" ;;
    "Hostname")  source "$LIB/hostname.sh" ;;
    "← Back"|"") return 0 ;;
  esac
done
