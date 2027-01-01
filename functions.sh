#!/usr/bin/env bash

adguardvpn_cli() {
  HOME=/config /usr/local/bin/adguardvpn-cli "$@"
}

vpn_is_connected() {
  local status_file
  local status_exit=0
  status_file=$(mktemp)
  timeout 20 env HOME=/config /usr/local/bin/adguardvpn-cli status > "$status_file" 2>&1 || status_exit=$?
  if (( status_exit == 0 )) && grep -q '^Connected to ' "$status_file"; then
    rm -f "$status_file"
    return 0
  fi
  rm -f "$status_file"
  return 1
}

vpn_tunnel_is_permitted() {
  local vpn_interfaces
  vpn_interfaces=$(nft list set inet adguardvpn vpn_interfaces 2>/dev/null) || return 1
  [[ $vpn_interfaces == *'elements = {'* ]]
}
