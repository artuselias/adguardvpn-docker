#!/usr/bin/env bash

adguardvpn_cli() {
  HOME=/config /usr/local/bin/adguardvpn-cli "$@"
}

vpn_is_connected() {
  local status_file
  local status_exit=0
  VPN_TUN_INTERFACE=
  status_file=$(mktemp)
  timeout 20 env HOME=/config /usr/local/bin/adguardvpn-cli status > "$status_file" 2>&1 || status_exit=$?
  if (( status_exit == 0 )); then
    VPN_TUN_INTERFACE=$(sed -nE 's/^Connected to .* in TUN mode, running on ([[:alnum:]_.-]+)$/\1/p' "$status_file")
  fi
  if [[ -n $VPN_TUN_INTERFACE ]]; then
    rm -f "$status_file"
    return 0
  fi
  rm -f "$status_file"
  return 1
}

vpn_tunnel_is_permitted() {
  local link_info

  [[ ${VPN_TUN_INTERFACE:-} =~ ^[[:alnum:]_.-]+$ ]] || return 1
  link_info=$(ip link show dev "$VPN_TUN_INTERFACE" 2>/dev/null) || return 1
  grep -Eq '<([^>]*,)?UP([,>])' <<<"$link_info" || return 1
  nft list set inet adguardvpn vpn_interfaces >/dev/null 2>&1 || return 1

  nft -f - <<EOF
flush set inet adguardvpn vpn_interfaces
add element inet adguardvpn vpn_interfaces { "$VPN_TUN_INTERFACE" }
EOF
}
