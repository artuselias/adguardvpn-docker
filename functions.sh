#!/usr/bin/env bash

adguardvpn_cli() {
  HOME=/config /usr/local/bin/adguardvpn-cli "$@"
}

vpn_is_connected() {
  adguardvpn_cli status | grep -q '^Connected to '
}

vpn_tunnel_is_permitted() {
  local vpn_interfaces
  vpn_interfaces=$(nft list set inet adguardvpn vpn_interfaces 2>/dev/null) || return 1
  [[ $vpn_interfaces == *'elements = {'* ]]
}
