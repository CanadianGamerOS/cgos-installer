# shellcheck shell=bash
# lib/network.sh — selection only

IWD_DIR="/var/lib/iwd"
NM_DIR="/etc/NetworkManager/system-connections"

list_live_conns() {
  { ls "$IWD_DIR"/*.psk 2>/dev/null | xargs -rn1 basename | sed 's/\.psk$//'
    ls "$NM_DIR"/*.nmconnection 2>/dev/null | xargs -rn1 basename | sed 's/\.nmconnection$//'
  } | sort -u
}

pick_live_conn() {
  local conns
  conns=$(list_live_conns)
  if [[ -z $conns ]]; then
    gum style --foreground "$DANGER" "No saved connections on the live ISO."
    gum style --foreground "$MUTED" "Connect with iwctl first, or enter credentials manually."
    gum style --foreground "$MUTED" "Press any key..."; read -rsn1
    return 1
  fi
  WIFI_SSID=$(gum choose --header "Copy which connection?" \
    --header.foreground "$BLUE" \
    --cursor.foreground "$BLUE_HI" \
    --selected.foreground "$BLUE_HI" <<< "$conns") || return 1
  [[ -z $WIFI_SSID ]] && return 1
  NET_MODE="copy"
}

enter_wifi() {
  local ssid pass
  ssid=$(gum input --header "WiFi SSID" --header.foreground "$BLUE" \
    --placeholder "network name" --value "${WIFI_SSID:-}") || return 1
  [[ -z $ssid ]] && { gum style --foreground "$DANGER" "SSID cannot be empty."; sleep 1.5; return 1; }
  pass=$(gum input --header "WiFi password for $ssid" --header.foreground "$BLUE" \
    --password --placeholder "password") || return 1
  [[ -z $pass ]] && { gum style --foreground "$DANGER" "Empty password — open networks are not supported here."; sleep 2; return 1; }
  WIFI_SSID=$ssid; WIFI_PASS=$pass; NET_MODE="wifi"
}


while true; do
  case "$NET_MODE" in
    copy) _cur="copy '$WIFI_SSID' from ISO" ;;
    wifi) _cur="manual: $WIFI_SSID" ;;
    *)    _cur="wired / DHCP" ;;
  esac

  choice=$(gum choose \
    --header "Network — current: $_cur" \
    --header.foreground "$BLUE" \
    --cursor.foreground "$BLUE_HI" \
    --selected.foreground "$BLUE_HI" \
    "Copy connection from live ISO" \
    "Enter WiFi credentials manually" \
    "Wired / DHCP — no config needed" \
    "Network backend: ${NET_BACKEND:-NetworkManager}" \
    "← Back")

  case "$choice" in
    "Copy connection"*) pick_live_conn ;;
    "Enter WiFi"*)      enter_wifi ;;
    "Wired"*)           NET_MODE="skip"; WIFI_SSID=""; WIFI_PASS="" ;;
    "Network backend"*) 
      NET_BACKEND=$(gum choose --header "Network backend for installed system" \
        --header.foreground "$BLUE" "NetworkManager" "iwd + systemd-networkd") ;;
    "← Back"|"")        return 0 ;;
  esac
done
