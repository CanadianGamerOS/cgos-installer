# shellcheck shell=bash
_h=$(gum input --header "Hostname" --header.foreground "$BLUE" \
  --placeholder "cgos" --value "${HOSTNAME_:-cgos}") || return 0

if [[ -z $_h ]]; then
  return 0
elif [[ ! $_h =~ ^[a-zA-Z0-9]([a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?$ ]]; then
  gum style --foreground "$DANGER" "Invalid hostname — letters, digits, and hyphens only; no leading/trailing hyphen."
  sleep 2
else
  HOSTNAME_=$_h
fi
return 0
