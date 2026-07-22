# shellcheck shell=bash
list_keymaps() {
  if localectl list-keymaps 2>/dev/null | grep -q .; then
    localectl list-keymaps
  else
    find /usr/share/kbd/keymaps -type f -name '*.map.gz' 2>/dev/null \
      | xargs -rn1 basename | sed 's/\.map\.gz$//' | sort -u
  fi
}

_pick=$(list_keymaps | gum filter \
  --header "Console keymap — type to search" \
  --header.foreground "$BLUE" \
  --indicator "> " --indicator.foreground "$BLUE_HI" \
  --match.foreground "$BLUE_HI" \
  --placeholder "us, uk, ca, de..." \
  --height 15 --value "${KEYMAP:-us}")

if [[ -n $_pick ]]; then
  KEYMAP=$_pick
  loadkeys "$KEYMAP" 2>/dev/null   # apply live so they can test it
fi
return 0
