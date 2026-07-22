# shellcheck shell=bash

ask_password() {   # $1 = prompt label; echoes password
  # Caller captures stdout — every message here must go to stderr,
  # or it ends up inside the stored password.
  local p1 p2
  while true; do
    p1=$(gum input --password --header "$1" --header.foreground "$BLUE" \
      --placeholder "password") || return 1
    [[ -z $p1 ]] && { gum style --foreground "$DANGER" "Password cannot be empty." >&2; sleep 1.5; continue; }
    [[ $p1 == *$'\t'* ]] && { gum style --foreground "$DANGER" "Password cannot contain tab characters." >&2; sleep 1.5; continue; }
    p2=$(gum input --password --header "Confirm password" --header.foreground "$BLUE" \
      --placeholder "repeat") || return 1
    [[ $p1 == "$p2" ]] && { printf '%s' "$p1"; return 0; }
    gum style --foreground "$DANGER" "Passwords do not match." >&2; sleep 1.5
  done
}

add_user() {
  local name pass sudo_flag
  name=$(gum input --header "Username" --header.foreground "$BLUE" \
    --placeholder "lowercase, no spaces") || return 0
  [[ -z $name ]] && return 0

  if [[ ! $name =~ ^[a-z_][a-z0-9_-]{0,31}$ ]]; then
    gum style --foreground "$DANGER" "Invalid username — must start with a lowercase letter or underscore."
    sleep 2; return 0
  fi
  case $name in
    root|bin|daemon|mail|ftp|http|nobody|dbus|polkitd|sddm|systemd-*)
      gum style --foreground "$DANGER" "'$name' is reserved by the system."
      sleep 2; return 0 ;;
  esac
  for u in "${USER_NAMES[@]}"; do
    [[ $u == "$name" ]] && { gum style --foreground "$DANGER" "'$name' already added."; sleep 1.5; return 0; }
  done

  pass=$(ask_password "Password for $name") || return 0

  if (( ${#USER_NAMES[@]} == 0 )); then
    sudo_flag=yes    # first user is always admin
  else
    gum confirm "Give '$name' sudo (wheel) access?" && sudo_flag=yes || sudo_flag=no
  fi

  USER_NAMES+=("$name")
  USER_PASSES+=("$pass")
  USER_SUDO+=("$sudo_flag")
  return 0
}

remove_user() {
  (( ${#USER_NAMES[@]} == 0 )) && return 0
  local pick i
  pick=$(printf '%s\n' "${USER_NAMES[@]}" | gum choose --header "Remove which user?" \
    --header.foreground "$BLUE" --cursor.foreground "$BLUE_HI") || return 0
  [[ -z $pick ]] && return 0

  for i in "${!USER_NAMES[@]}"; do
    if [[ ${USER_NAMES[i]} == "$pick" ]]; then
      unset 'USER_NAMES[i]' 'USER_PASSES[i]' 'USER_SUDO[i]'
      USER_NAMES=("${USER_NAMES[@]}")   # reindex
      USER_PASSES=("${USER_PASSES[@]}")
      USER_SUDO=("${USER_SUDO[@]}")
      break
    fi
  done
  # first remaining user must be admin
  (( ${#USER_SUDO[@]} )) && USER_SUDO[0]=yes
  return 0
}

user_list() {
  if (( ${#USER_NAMES[@]} == 0 )); then
    gum style --foreground "$MUTED" "No users defined."
    return 0
  fi
  local i out=()
  for i in "${!USER_NAMES[@]}"; do
    if (( i == 0 )); then
      out+=("${USER_NAMES[i]}  — admin, password also used for root")
    else
      out+=("${USER_NAMES[i]}  — $([[ ${USER_SUDO[i]} == yes ]] && echo 'sudo' || echo 'standard')")
    fi
  done
  gum style --border normal --border-foreground "$BLUE_MID" --padding "1 2" --width 56 "${out[@]}"
}

while true; do
  clear
  user_list
  echo
  choice=$(gum choose \
    --header "Users" \
    --header.foreground "$BLUE" \
    --cursor.foreground "$BLUE_HI" \
    --selected.foreground "$BLUE_HI" \
    "Add user" \
    "Remove user" \
    "← Back")

  case "$choice" in
    "Add user")    add_user ;;
    "Remove user") remove_user ;;
    "← Back"|"")   return 0 ;;
  esac
done
