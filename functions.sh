#!/usr/bin/env bash

adguardvpn_cli() {
  HOME=/config /usr/local/bin/adguardvpn-cli "$@"
}

vpn_status_tun_interface() {
  local status_line interface_candidate

  while IFS= read -r status_line; do
    case "$status_line" in
      *"Connected to "*" in TUN mode, running on "*)
        interface_candidate=${status_line##*' in TUN mode, running on '}
        interface_candidate=${interface_candidate%%[^[:alnum:]_.-]*}
        case "$interface_candidate" in
          ''|*[![:alnum:]_.-]*) continue ;;
          *) printf '%s\n' "$interface_candidate"; return 0 ;;
        esac
        ;;
    esac
  done
  return 1
}

vpn_is_connected() {
  local status_file
  local status_exit=0
  VPN_TUN_INTERFACE=
  status_file=$(mktemp)
  timeout 60 env HOME=/config /usr/local/bin/adguardvpn-cli status > "$status_file" 2>&1 || status_exit=$?
  if (( status_exit == 0 )); then
    if parsed_interface=$(vpn_status_tun_interface < "$status_file"); then
      VPN_TUN_INTERFACE=$parsed_interface
    fi
  fi
  if [[ -n $VPN_TUN_INTERFACE ]]; then
    rm -f "$status_file"
    return 0
  fi
  if (( status_exit == 124 )); then
    echo "AdGuard VPN status probe timed out after 60 seconds." >&2
  elif (( status_exit != 0 )); then
    echo "AdGuard VPN status probe failed with exit code $status_exit:" >&2
    cat "$status_file" >&2
  else
    echo "AdGuard VPN status did not report a connected TUN interface:" >&2
    cat "$status_file" >&2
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
