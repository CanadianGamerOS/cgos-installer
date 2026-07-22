# shellcheck shell=bash
list_timezones() {
  if timedatectl list-timezones 2>/dev/null | grep -q .; then
    timedatectl list-timezones
  else
    find /usr/share/zoneinfo -type f -o -type l 2>/dev/null \
      | sed 's|/usr/share/zoneinfo/||' \
      | grep -Ev '^(posix|right)/|leapseconds|\+VERSION|tzdata\.zi|\.tab$' \
      | sort
  fi
}

_pick=$(list_timezones | gum filter \
  --header "Timezone — type to search" \
  --header.foreground "$BLUE" \
  --indicator "> " \
  --indicator.foreground "$BLUE_HI" \
  --match.foreground "$BLUE_HI" \
  --placeholder "e.g. New_York, Toronto, Berlin" \
  --height 15 \
  --value "${TIMEZONE:-}")

[[ -n $_pick ]] && TIMEZONE=$_pick
return 0
