# shellcheck shell=bash
_pick=$(grep -E '^#?[a-z]{2,3}_[A-Z]{2}.*UTF-8' /etc/locale.gen \
  | sed 's/^#//' | awk '{print $1}' | sort -u \
  | gum filter \
      --header "Locale — type to search" \
      --header.foreground "$BLUE" \
      --indicator "> " --indicator.foreground "$BLUE_HI" \
      --match.foreground "$BLUE_HI" \
      --placeholder "en_US, en_CA, de_DE..." \
      --height 15 --value "${LOCALE:-en_US.UTF-8}")

[[ -n $_pick ]] && LOCALE=$_pick
return 0
