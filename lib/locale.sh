# shellcheck shell=bash
# lib/locale.sh — selection only

while true; do
  choice=$(gum choose \
    --header "Localization" \
    --header.foreground "$BLUE" \
    --cursor.foreground "$BLUE_HI" \
    --selected.foreground "$BLUE_HI" \
    "Timezone — ${TIMEZONE:-unset}" \
    "Keymap — ${KEYMAP:-unset}" \
    "Locale — ${LOCALE:-unset}" \
    "← Back")

  case "$choice" in
    "Timezone"*) source "$LIB/timezone.sh" ;;
    "Keymap"*)   source "$LIB/keymap.sh" ;;
    "Locale"*)   source "$LIB/locale-select.sh" ;;
    "← Back"|"") return 0 ;;
  esac
done
