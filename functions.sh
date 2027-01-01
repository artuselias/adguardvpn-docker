#!/usr/bin/env bash

adguardvpn_cli() {
  HOME=/config /usr/local/bin/adguardvpn-cli "$@"
}

configure_vpn_dns() {
  local source_file=${1:-/config/.local/share/adguardvpn-cli/resolv.conf}
  local target_file=${2:-/etc/resolv.conf}
  local temp_file line directive server extra octet
  local nameserver_count=0

  if [[ ! -r $source_file ]]; then
    echo "AdGuard VPN DNS configuration is missing or unreadable: $source_file" >&2
    return 1
  fi

  temp_file=$(mktemp)
  while IFS= read -r line || [[ -n $line ]]; do
    read -r directive server extra <<<"$line"
    [[ $directive == nameserver ]] || continue
    if [[ -z ${server:-} || -n ${extra:-} ]]; then
      echo "Invalid nameserver entry in $source_file." >&2
      rm -f "$temp_file"
      return 1
    fi

    if [[ $server =~ ^[0-9]{1,3}(\.[0-9]{1,3}){3}$ ]]; then
      IFS=. read -r -a octets <<<"$server"
      for octet in "${octets[@]}"; do
        if (( 10#$octet > 255 )); then
          echo "Invalid IPv4 nameserver in $source_file: $server" >&2
          rm -f "$temp_file"
          return 1
        fi
      done
    elif [[ $server != *:* || ! $server =~ ^[[:xdigit:]:]+$ ]]; then
      echo "Invalid IP nameserver in $source_file: $server" >&2
      rm -f "$temp_file"
      return 1
    fi

    printf 'nameserver %s\n' "$server" >>"$temp_file"
    nameserver_count=$((nameserver_count + 1))
  done <"$source_file"

  if (( nameserver_count == 0 )); then
    echo "No nameserver entries found in $source_file." >&2
    rm -f "$temp_file"
    return 1
  fi

  if ! cat "$temp_file" >"$target_file"; then
    echo "Unable to configure AdGuard VPN DNS in $target_file." >&2
    rm -f "$temp_file"
    return 1
  fi
  rm -f "$temp_file"
  echo "Configured $nameserver_count AdGuard VPN DNS server(s) for container clients."
}

vpn_status_tun_interface() {
  local status_line interface_candidate

  while IFS= read -r status_line || [[ -n $status_line ]]; do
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

vpn_active_tun_interface() {
  local network_interfaces=${1:-/sys/class/net}
  local interface_path interface_candidate link_info
  local active_interface=

  for interface_path in "$network_interfaces"/tun*; do
    [[ -e $interface_path ]] || continue
    interface_candidate=${interface_path##*/}
    [[ $interface_candidate =~ ^[[:alnum:]_.-]+$ ]] || continue
    link_info=$(ip link show dev "$interface_candidate" 2>/dev/null) || continue
    grep -Eq '<([^>]*,)?UP([,>])' <<<"$link_info" || continue
    if [[ -n $active_interface ]]; then
      return 1
    fi
    active_interface=$interface_candidate
  done

  [[ -n $active_interface ]] || return 1
  printf '%s\n' "$active_interface"
}

vpn_is_connected() {
  local status_file normalized_status_file escape_char
  local parsed_interface
  local status_exit=0
  VPN_TUN_INTERFACE=
  status_file=$(mktemp)
  normalized_status_file=$(mktemp)
  timeout 60 env HOME=/config /usr/local/bin/adguardvpn-cli status > "$status_file" 2>&1 || status_exit=$?
  escape_char=$(printf '\033')
  if ! sed -E "s/${escape_char}\\[[0-9;]*m//g" "$status_file" > "$normalized_status_file"; then
    echo "Unable to remove terminal formatting from AdGuard VPN status output." >&2
    rm -f "$status_file" "$normalized_status_file"
    return 1
  fi
  if (( status_exit == 0 )) &&
    grep -Fq 'Connected to ' "$normalized_status_file" &&
    grep -Fq ' in TUN mode, running on ' "$normalized_status_file"; then
    if parsed_interface=$(vpn_status_tun_interface < "$normalized_status_file"); then
      VPN_TUN_INTERFACE=$parsed_interface
    elif parsed_interface=$(vpn_active_tun_interface); then
      VPN_TUN_INTERFACE=$parsed_interface
    else
      echo "AdGuard VPN reports TUN connected, but no unique active tun* interface was found." >&2
    fi
  fi
  if [[ -n $VPN_TUN_INTERFACE ]]; then
    rm -f "$status_file" "$normalized_status_file"
    return 0
  fi
  if (( status_exit == 124 )); then
    echo "AdGuard VPN status probe timed out after 60 seconds." >&2
  elif (( status_exit != 0 )); then
    echo "AdGuard VPN status probe failed with exit code $status_exit:" >&2
    cat "$normalized_status_file" >&2
  else
    echo "AdGuard VPN status did not report a connected TUN interface:" >&2
    cat "$normalized_status_file" >&2
  fi
  rm -f "$status_file" "$normalized_status_file"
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
